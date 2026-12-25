import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart' hide Router;
import 'package:flutter/services.dart';

import 'symbols.dart';

import 'core/models.dart';
import 'core/platform.dart';
import 'core/realtime.dart';
import 'core/routing.dart';
import 'report_dialog.dart';

class LiveVoice extends StatefulWidget {
  const LiveVoice(this.provider, this.native, this.router, {super.key});
  final Provider provider;
  final NativePlatform native;
  final Router router;
  @override
  State<LiveVoice> createState() => _LiveVoiceState();
}

class _LiveVoiceState extends State<LiveVoice> with WidgetsBindingObserver {
  static const channel = MethodChannel('flux_ai/duplex');
  late final Realtime connection = Realtime(widget.provider);
  final turn = VoiceTurn();
  bool started = false, active = false, ended = false;
  String state = 'Microphone off';
  KeyRef? ref;
  Timer? deadline;
  Future<void> queue = Future.value();
  Future<void>? flushing;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    channel.setMethodCallHandler((call) async {
      if (call.method == 'interrupted') end('Audio interrupted');
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused ||
        s == AppLifecycleState.detached ||
        (active && s != AppLifecycleState.resumed))
      end('Session ended');
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    channel.setMethodCallHandler(null);
    end('Session ended', refresh: false);
    super.dispose();
  }

  void end(String reason, {bool refresh = true}) {
    if (ended) return;
    ended = true;
    deadline?.cancel();
    connection.close();
    unawaited(channel.invokeMethod<void>('stop').catchError((_) {}));
    if (ref != null) {
      if (connection.status == 429 && !widget.provider.independentQuotas) {
        for (final k in widget.provider.keys) {
          widget.router.of(k.id).cooldown = DateTime.now().add(
            const Duration(minutes: 1),
          );
        }
      }
      widget.router.end(ref!.id, status: connection.status, success: active);
    }
    active = false;
    state = '$reason · Microphone off';
    if (refresh && mounted) setState(() {});
  }

  Future<void> start() async {
    if (started || ended) return;
    setState(() {
      started = true;
      state = 'Connecting · Microphone off';
    });
    try {
      final selected = widget.router.rank(widget.provider, {}).firstOrNull;
      if (selected == null) return end('No eligible key');
      if (await channel.invokeMethod<bool>('permission') != true)
        return end('Microphone permission required');
      if (ended) return;
      final key = await widget.native.readKey(selected.id);
      if (ended) return;
      if (key == null || key.isEmpty) return end('Key unavailable');
      ref = selected;
      widget.router.start(selected.id);
      deadline = Timer(
        const Duration(seconds: 20),
        () => end('Connection timed out'),
      );
      final socket = await connection.connect(key);
      await for (final raw in socket) {
        if (ended) break;
        if (raw is! String || raw.length > 1048576)
          throw const FormatException();
        final e = jsonDecode(raw) as Map;
        if (e['type'] == 'error') return end('Provider rejected the session');
        if (!active) {
          if (e['type'] == 'session.created') {
            connection.send({
              'type': 'session.update',
              'session': connection.session..remove('model'),
            });
            continue;
          }
          if (e['type'] != 'session.updated') continue;
          final audio = e['session']['audio'];
          for (final side in ['input', 'output']) {
            final fmt = audio[side]['format'];
            if (fmt['type'] != 'audio/pcm' || fmt['rate'] != 24000)
              return end('Unsupported audio format');
          }
          if (audio['input']['turn_detection']?['type'] != 'server_vad')
            return end('Turn detection unavailable');
          await channel.invokeMethod<void>('start');
          if (ended) return;
          active = true;
          deadline?.cancel();
          deadline = Timer(
            const Duration(minutes: 5),
            () => end('Five-minute limit reached'),
          );
          setState(() => state = 'Listening');
          unawaited(capture());
          continue;
        }
        await flushing;
        if (ended) return;
        switch (e['type']) {
          case 'response.created':
            setState(() {
              turn.begin(e['response']['id'] as String);
              state = 'Thinking';
            });
          case 'input_audio_buffer.speech_started':
            if (turn.item != null || turn.generating) await interrupt(false);
          case 'response.output_audio.delta':
            final bytes = turn.audio(e);
            if (bytes == null) continue;
            if (state != 'Speaking') setState(() => state = 'Speaking');
            final epoch = turn.epoch;
            queue = queue
                .then((_) async {
                  if (ended || epoch != turn.epoch) return;
                  final ok = await channel.invokeMethod<bool>('write', bytes);
                  if (ended || epoch != turn.epoch) return;
                  if (ok != true) return end('Playback interrupted');
                  turn.pending -= bytes.length;
                  if (turn.pending == 0 && !turn.generating)
                    setState(() => state = 'Listening');
                })
                .catchError((_) {
                  end('Playback unavailable');
                });
          case 'response.output_audio_transcript.delta':
            if (turn.accepts(e)) {
              if (turn.transcript.length > 32768)
                return end('Transcript limit reached');
              setState(() => turn.transcript += e['delta'] as String);
            }
          case 'response.done':
            if (e['response']['id'] == turn.response) {
              if (!['completed', 'cancelled'].contains(e['response']['status']))
                return end('Response interrupted');
              turn.generating = false;
              if (turn.pending == 0) setState(() => state = 'Listening');
            }
        }
      }
      end('Disconnected');
    } catch (_) {
      end('Check provider, model and audio availability');
    }
  }

  Future<void> capture() async {
    try {
      while (active) {
        final frame = await channel.invokeMethod<Uint8List>('read');
        if (!active) return;
        connection.send({
          'type': 'input_audio_buffer.append',
          'audio': base64Encode(frame!),
        });
      }
    } catch (_) {
      end('Microphone unavailable');
    }
  }

  Future<void> interrupt(bool manual) =>
      flushing ??= flushTurn(manual).whenComplete(() => flushing = null);
  Future<void> flushTurn(bool manual) async {
    try {
      if (manual && turn.generating)
        connection.send({
          'type': 'response.cancel',
          'response_id': turn.response,
        });
      turn.epoch++;
      final ms = await channel.invokeMethod<int>('flush');
      if (ended) return;
      final truncate = turn.interrupt(ms!);
      if (truncate != null) connection.send(truncate);
      setState(() => state = 'Listening');
    } catch (_) {
      end('Playback interrupted');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Realtime Voice')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Icon(
            active ? FluxIcons.mic : FluxIcons.micOff,
            size: 56,
            color: Theme.of(context).colorScheme.primary,
          ),
          Semantics(
            liveRegion: true,
            child: Text(
              active ? '$state · Microphone on' : state,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '${widget.provider.realtimeModel} · ${widget.provider.base}',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          const Text(
            'Starting sends live microphone audio to this gateway for up to five minutes. Provider charges and retention may apply. This separate session has no chat history. Use headphones to reduce echo.',
          ),
          const SizedBox(height: 16),
          if (!started && !ended)
            FilledButton(
              onPressed: start,
              child: const Text('Start and Share Audio'),
            ),
          if (active)
            OutlinedButton(
              onPressed: turn.generating || turn.item != null
                  ? () => interrupt(true)
                  : null,
              child: const Text('Interrupt Reply'),
            ),
          if (started && !ended)
            FilledButton(
              onPressed: () => end('Session ended'),
              child: const Text('End Session'),
            ),
          if (ended)
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Return to Chat'),
            ),
          const SizedBox(height: 24),
          SelectableText(turn.transcript),
          if (ended && turn.transcript.trim().isNotEmpty)
            TextButton.icon(
              onPressed: () => showResponseReport(context, turn.transcript),
              icon: const Icon(FluxIcons.flagOutlined),
              label: const Text('Report response'),
            ),
        ],
      ),
    ),
  );
}
