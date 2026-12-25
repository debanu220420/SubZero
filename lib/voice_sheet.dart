import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/platform.dart';
import 'symbols.dart';
import 'motion.dart';

typedef VoiceResult = ({String? text, bool send, bool realtime});

class VoiceSheet extends StatefulWidget {
  const VoiceSheet({
    super.key,
    required this.native,
    required this.offline,
    required this.readAloud,
    required this.canStartRealtime,
    required this.onPreferences,
  });

  final NativePlatform native;
  final bool offline, readAloud, canStartRealtime;
  final void Function(bool offline, bool readAloud) onPreferences;

  @override
  State<VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends State<VoiceSheet> {
  late bool offline = widget.offline;
  late bool readAloud = widget.readAloud;
  bool send = false, listening = false, preparing = true, finishing = false;
  Map<Object?, Object?>? capabilities;
  String? error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(prepare()));
  }

  Future<void> prepare() async {
    if (!mounted) return;
    try {
      capabilities = await widget.native.voiceStatus();
    } catch (_) {
      if (mounted)
        setState(() => error = 'Could not check Android speech services.');
    }
    if (!mounted) return;
    setState(() => preparing = false);
    // Opening Voice starts offline listening. Network speech always needs an explicit tap.
    if (offline && available) await start();
  }

  bool get available => capabilities?[offline ? 'offline' : 'system'] == true;

  String get status {
    if (error != null) return error!;
    if (preparing) return 'Checking Android speech services…';
    if (finishing) return 'Finishing transcript…';
    if (listening) return 'Listening…';
    if (!available) {
      return offline
          ? 'Android has no on-device speech service available for this app.'
          : 'Android has no system speech service available.';
    }
    return offline
        ? 'Ready for on-device speech.'
        : 'Android may send audio to your system speech provider.';
  }

  Future<void> start() async {
    if (preparing || listening || !available) return;
    setState(() {
      error = null;
      listening = true;
    });
    try {
      final text = await widget.native
          .listen(offline: offline)
          .timeout(
            const Duration(seconds: 45),
            onTimeout: () async {
              await widget.native.stopVoice();
              throw const FormatException('Listening timed out. Try again.');
            },
          );
      if (!mounted) return;
      if (text != null && text.trim().isNotEmpty) {
        Navigator.pop(context, (
          text: text.trim(),
          send: send,
          realtime: false,
        ));
      } else {
        setState(() => error = 'No speech was received. Try again.');
      }
    } on PlatformException catch (e) {
      if (mounted)
        setState(() => error = e.message ?? 'Android speech could not start.');
    } on FormatException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Android speech could not start.');
    } finally {
      if (mounted)
        setState(() {
          listening = false;
          finishing = false;
        });
    }
  }

  Future<void> finish() async {
    setState(() => finishing = true);
    try {
      await widget.native.finishVoice();
    } catch (_) {
      if (mounted)
        setState(() {
          finishing = false;
          error = 'Could not finish listening. Close Voice and retry.';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final motion = fluxMotion(context, const Duration(milliseconds: 150));
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: motion,
              curve: Curves.easeOutCubic,
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: listening
                    ? theme.colorScheme.primary
                    : theme.colorScheme.primaryContainer,
              ),
              child: Icon(
                FluxIcons.mic,
                size: 32,
                color: listening
                    ? theme.colorScheme.onPrimary
                    : theme.colorScheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: 12),
            Text('Voice', style: theme.textTheme.headlineSmall),
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: AnimatedSwitcher(
                duration: motion,
                child: Text(
                  status,
                  key: ValueKey(status),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: finishing || preparing
                  ? null
                  : listening
                  ? finish
                  : available
                  ? start
                  : null,
              icon: Icon(listening ? FluxIcons.check : FluxIcons.mic),
              label: Text(
                listening
                    ? 'Finish Speaking'
                    : offline
                    ? 'Start Listening'
                    : 'Use System Speech',
              ),
            ),
            ExpansionTile(
              title: const Text('Voice Options'),
              initiallyExpanded: !preparing && !available,
              children: [
                SwitchListTile(
                  title: const Text('On-Device Speech Only'),
                  subtitle: const Text(
                    'If off, Android may use a network service for speech recognition and playback.',
                  ),
                  value: offline,
                  onChanged: listening
                      ? null
                      : (value) {
                          setState(() {
                            offline = value;
                            error = null;
                          });
                          widget.onPreferences(offline, readAloud);
                        },
                ),
                SwitchListTile(
                  title: const Text('Read Responses Aloud'),
                  value: readAloud,
                  onChanged: (value) {
                    setState(() => readAloud = value);
                    widget.onPreferences(offline, readAloud);
                  },
                ),
                SwitchListTile(
                  title: const Text('Send Transcript Automatically'),
                  subtitle: const Text(
                    'Cloud AI requests still require confirmation.',
                  ),
                  value: send,
                  onChanged: (value) => setState(() => send = value),
                ),
              ],
            ),
            if (!preparing &&
                offline &&
                !available &&
                capabilities?['system'] == true)
              TextButton(
                onPressed: () {
                  setState(() {
                    offline = false;
                    error = null;
                  });
                  widget.onPreferences(false, readAloud);
                },
                child: const Text('Show System Speech Option'),
              ),
            if (widget.canStartRealtime)
              TextButton.icon(
                onPressed: listening
                    ? null
                    : () => Navigator.pop(context, (
                        text: null,
                        send: false,
                        realtime: true,
                      )),
                icon: const Icon(FluxIcons.graphicEq),
                label: const Text('Realtime Cloud Voice'),
              ),
          ],
        ),
      ),
    );
  }
}
