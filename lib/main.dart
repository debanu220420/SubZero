import 'dart:async';
import 'dart:ui' show FontVariation;

import 'package:flutter/rendering.dart' show ScrollDirection;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import 'symbols.dart';
import 'motion.dart';

import 'core/models.dart';
import 'core/platform.dart';
import 'core/routing.dart' as routing;
import 'core/engine.dart';
import 'glass_effort_selector.dart';
import 'providers.dart';
import 'live_voice.dart';
import 'voice_sheet.dart';
import 'report_dialog.dart';

const _logoAsset = "android/app/src/main/res/drawable-nodpi/subzero_logo.png";

void main() => runApp(const FluxApp());

class FluxApp extends StatefulWidget {
  const FluxApp({super.key});
  @override
  State<FluxApp> createState() => _FluxAppState();
}

class _FluxAppState extends State<FluxApp> {
  ThemeMode mode = ThemeMode.system;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Subzero',
    debugShowCheckedModeBanner: false,
    themeMode: mode,
    theme: fluxTheme(false),
    darkTheme: fluxTheme(true),
    home: Home(onTheme: (v) => setState(() => mode = v)),
  );
}

ThemeData fluxTheme(bool dark) {
  const light = ColorScheme.light(
    primary: Color(0xff004541),
    onPrimary: Colors.white,
    primaryContainer: Color(0xff0F5E59),
    onPrimaryContainer: Colors.white,
    secondary: Color(0xff8B5000),
    surface: Color(0xffF3FBF8),
    onSurface: Color(0xff161D1C),
    onSurfaceVariant: Color(0xff3F4947),
    outline: Color(0xff6F7977),
    outlineVariant: Color(0xffBEC9C7),
    surfaceContainerLow: Color(0xffEDF5F2),
    surfaceContainer: Color(0xffE8F0ED),
    surfaceContainerHigh: Color(0xffE2EAE7),
    surfaceContainerHighest: Color(0xffDCE4E1),
  );
  const night = ColorScheme.dark(
    primary: Color(0xff8FD3CC),
    onPrimary: Color(0xff003734),
    primaryContainer: Color(0xff0F5E59),
    onPrimaryContainer: Color(0xffD2F9F3),
    secondary: Color(0xffFFB870),
    surface: Color(0xff0D1513),
    onSurface: Color(0xffDCE4E1),
    onSurfaceVariant: Color(0xffBEC9C7),
    outline: Color(0xff899391),
    outlineVariant: Color(0xff3F4947),
    surfaceContainerLow: Color(0xff161D1C),
    surfaceContainer: Color(0xff1A2120),
    surfaceContainerHigh: Color(0xff242B2A),
    surfaceContainerHighest: Color(0xff2F3635),
  );
  final colors = dark ? night : light;
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    fontFamily: 'Work Sans',
    scaffoldBackgroundColor: colors.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
    ),
    dividerTheme: DividerThemeData(
      color: colors.outlineVariant.withValues(alpha: .55),
      space: 1,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceContainerLow,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide.none,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        padding: const EdgeInsets.all(15),
      ),
    ),
    cardTheme: CardThemeData(
      color: colors.surfaceContainerLow,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
  );
  final text = base.textTheme;
  TextStyle? type(
    TextStyle? style,
    String family,
    double size,
    int weight,
    double lineHeight,
    double spacing,
  ) => style?.copyWith(
    fontFamily: family,
    fontSize: size,
    fontWeight: FontWeight.values[weight ~/ 100 - 1],
    fontVariations: [FontVariation('wght', weight.toDouble())],
    height: lineHeight / size,
    letterSpacing: spacing,
  );
  const outfit = 'Outfit';
  const workSans = 'Work Sans';
  return base.copyWith(
    textTheme: text.copyWith(
      displayLarge: type(text.displayLarge, outfit, 40, 600, 46, -.5),
      displayMedium: type(text.displayMedium, outfit, 34, 600, 40, -.25),
      displaySmall: type(text.displaySmall, outfit, 30, 600, 36, -.25),
      headlineLarge: type(text.headlineLarge, outfit, 34, 600, 40, -.25),
      headlineMedium: type(text.headlineMedium, outfit, 24, 600, 30, -.2),
      headlineSmall: type(text.headlineSmall, outfit, 20, 600, 26, 0),
      titleLarge: type(text.titleLarge, outfit, 20, 600, 26, 0),
      titleMedium: type(text.titleMedium, workSans, 16, 600, 22, .1),
      titleSmall: type(text.titleSmall, workSans, 14, 600, 20, .1),
      bodyLarge: type(text.bodyLarge, workSans, 16, 400, 24, 0),
      bodyMedium: type(text.bodyMedium, workSans, 14, 400, 20, .1),
      bodySmall: type(text.bodySmall, workSans, 12, 400, 16, .2),
      labelLarge: type(text.labelLarge, workSans, 14, 500, 20, .1),
      labelMedium: type(text.labelMedium, workSans, 12, 500, 16, .2),
      labelSmall: type(text.labelSmall, workSans, 12, 500, 14, .3),
    ),
  );
}

class Home extends StatefulWidget {
  const Home({super.key, required this.onTheme});
  final ValueChanged<ThemeMode> onTheme;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  final native = NativePlatform();
  final router = routing.Router();
  late final Engine engine = Engine(native, router);
  final composer = TextEditingController(), scroll = ScrollController();
  final composerSurface = GlobalKey();
  final List<Attachment> attachments = [];
  List<Provider> providers = [];
  List<Conversation> history = [];
  Conversation chat = Conversation.fresh();
  Selection selection = Selection.local;
  GenerationOptions options = const GenerationOptions();
  bool temporary = false,
      busy = false,
      cancelling = false,
      saving = false,
      voiceMode = false,
      initialized = false,
      offlineVoice = true;
  String status = '', route = '', problem = '';
  Map local = {};
  ({String chat, String provider, String url, Protocol protocol, String model})?
  _approvedCloud;
  final _streamText = ValueNotifier<String>('');
  Timer? _paint;
  StreamSubscription? _localSub;
  Provider? get selectedProvider =>
      providers.where((p) => p.id == selection.providerId).firstOrNull;
  ColorScheme get colors => Theme.of(context).colorScheme;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (busy) stop();
      unawaited(native.stopVoice().catchError((_) {}));
    }
  }

  Future<void> _load() async {
    try {
      final p = await native.providers().catchError((_) => <Provider>[]);
      final h = await native.history().catchError((_) => <Conversation>[]);
      final l = await native.localStatus().catchError(
        (_) => <String, dynamic>{},
      );
      if (mounted)
        setState(() {
          providers = p;
          history = h;
          local = l;
          initialized = true;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          initialized = true;
          problem = 'Native storage is unavailable on this platform.';
        });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    engine.dispose();
    _localSub?.cancel();
    _paint?.cancel();
    _streamText.dispose();
    composer.dispose();
    scroll.dispose();
    super.dispose();
  }

  void toast(String text) {
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  String safeError(Object e) => e is GenerationError
      ? e.message
      : e is PlatformException
      ? e.message ?? 'Android operation failed.'
      : 'Operation failed. Check settings and try again.';
  Future<void> saveCurrentChat() async {
    if (temporary || busy || saving || chat.messages.isEmpty) return;
    final saved = Conversation.fromJson(chat.toJson());
    saved.updated = DateTime.now().millisecondsSinceEpoch;
    setState(() => saving = true);
    try {
      await native.saveChat(saved);
      if (!mounted) return;
      setState(() {
        history = [
          saved,
          ...history.where((entry) => entry.id != saved.id),
        ].take(200).toList();
      });
      toast('Chat saved on this device.');
    } catch (_) {
      toast('Could not save this chat. It is still open here.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void publishDelta(Message answer) {
    if (!mounted) return;
    if (status != 'Generating') setState(() => status = 'Generating');
    void publish() {
      if (mounted &&
          answer.status == 'streaming' &&
          _streamText.value != answer.text) {
        _streamText.value = answer.text;
        _bottom(streaming: true);
      }
    }

    // Paint the first token immediately and batch later tokens into the reply body.
    if (_streamText.value.isEmpty) {
      publish();
    } else {
      _paint ??= Timer(const Duration(milliseconds: 45), () {
        _paint = null;
        publish();
      });
    }
  }

  void _bottom({bool streaming = false}) {
    if (!scroll.hasClients || scroll.position.extentAfter > 240) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !scroll.hasClients ||
          scroll.position.userScrollDirection != ScrollDirection.idle)
        return;
      final target = scroll.position.maxScrollExtent;
      if ((target - scroll.offset).abs() < 1) return;
      if (MediaQuery.disableAnimationsOf(context) || streaming) {
        scroll.jumpTo(target);
      } else {
        unawaited(
          scroll.animateTo(
            target,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
          ),
        );
      }
    });
  }

  void fresh({bool temp = false}) {
    if (busy) {
      toast('Stop generation before switching chats.');
      return;
    }
    setState(() {
      chat = Conversation.fresh();
      _approvedCloud = null;
      temporary = temp;
      problem = '';
      status = '';
      route = '';
      attachments.clear();
      composer.clear();
    });
  }

  Future<void> selectModel() async {
    final chosen = await showModalBottomSheet<Selection>(
      context: context,
      sheetAnimationStyle: fluxSheetMotion(context),
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(c).height * .65,
          child: ListView(
            children: [
              const Padding(
                padding: EdgeInsets.all(22),
                child: Text(
                  'Choose a model',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
                ),
              ),
              ListTile(
                leading: const Icon(FluxIcons.memory),
                title: const Text('Qwen2.5 0.5B'),
                subtitle: Text(
                  local['ready'] == true
                      ? 'On device · no network'
                      : 'On device · runtime not ready',
                ),
                trailing: selection.isLocal
                    ? const Icon(FluxIcons.checkCircle)
                    : null,
                onTap: () => Navigator.pop(c, Selection.local),
              ),
              if (providers.any(
                (p) =>
                    p.enabled &&
                    p.models.isNotEmpty &&
                    p.enabledKeys.isNotEmpty,
              ))
                ListTile(
                  leading: const Icon(FluxIcons.altRoute),
                  title: const Text('Auto Cloud'),
                  subtitle: const Text(
                    'Select an eligible gateway per request',
                  ),
                  trailing: selection.providerId == 'auto'
                      ? const Icon(FluxIcons.checkCircle)
                      : null,
                  onTap: () =>
                      Navigator.pop(c, const Selection('auto', 'Auto Cloud')),
                ),
              for (final p in providers.where((p) => p.enabled)) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                  child: Text(
                    p.name,
                    style: TextStyle(
                      color: colors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                for (final m in p.models)
                  ListTile(
                    leading: const Icon(FluxIcons.cloudOutlined),
                    title: Text(m),
                    subtitle: Text('${p.enabledKeys.length} enabled keys'),
                    trailing:
                        selection.providerId == p.id && selection.model == m
                        ? const Icon(FluxIcons.checkCircle)
                        : null,
                    onTap: () => Navigator.pop(c, Selection(p.id, m)),
                  ),
              ],
              if (providers.isEmpty)
                ListTile(
                  leading: const Icon(FluxIcons.add),
                  title: const Text('Add a provider'),
                  onTap: () {
                    Navigator.pop(c);
                    openProviders();
                  },
                ),
            ],
          ),
        ),
      ),
    );
    if (chosen != null && mounted)
      setState(() {
        final changed =
            selection.providerId != chosen.providerId ||
            selection.model != chosen.model;
        if (changed) {
          _approvedCloud = null;
        }
        selection = chosen;
        options = GenerationOptions(
          effort: changed
              ? (selectedProvider?.supportsEffort(chosen.model) == true
                    ? Effort.medium
                    : null)
              : options.effort,
          temperature: options.temperature,
          maxTokens: options.maxTokens,
          system: options.system,
        );
        problem = '';
      });
  }

  Future<void> attach() async {
    try {
      final a = await native.pickAttachment();
      if (a == null || !mounted) return;
      if (a.bytes.isEmpty) {
        toast('This file is empty.');
        return;
      }
      if (!a.isImage && !a.isText && !a.isPdf) {
        toast('Choose an image, text, code, JSON or a supported PDF.');
        return;
      }
      if (a.isText && a.bytes.length > 65536) {
        toast('Text files are limited to 64 KiB.');
        return;
      }
      if (attachments.length >= 3 ||
          attachments.fold<int>(0, (sum, a) => sum + a.bytes.length) >
              6 * 1024 * 1024 - a.bytes.length) {
        toast('Up to 3 attachments and 6 MiB total.');
        return;
      }
      setState(() => attachments.add(a));
    } catch (e) {
      toast(safeError(e));
    }
  }

  String localPrompt(List<Message> messages) {
    String escape(String text) => text
        .replaceAll('<|im_start|>', '[im_start]')
        .replaceAll('<|im_end|>', '[im_end]')
        .replaceAll('<|endoftext|>', '[endoftext]');
    final out = StringBuffer(
      '<|im_start|>system\n${escape(options.system.isEmpty ? 'You are a helpful assistant.' : options.system)}<|im_end|>\n',
    );
    for (final m in messages) {
      if (m.text.isEmpty && m.attachments.isEmpty) continue;
      out.write('<|im_start|>${m.role}\n${escape(m.text)}');
      for (final a in m.attachments) {
        if (!a.isText) throw const GenerationError('Local model is text-only.');
        out.write('\n[Attachment: ${escape(a.name)}]\n${escape(a.text())}');
      }
      out.write('<|im_end|>\n');
    }
    out.write('<|im_start|>assistant\n');
    return out.toString();
  }

  Future<void> localGenerate(List<Message> messages, Message answer) async {
    final prompt = localPrompt(messages);
    final ready = Completer<void>();
    final outcome = Completer<Object?>();
    void finish(Object? error) {
      if (!ready.isCompleted) ready.complete();
      if (!outcome.isCompleted) outcome.complete(error);
    }

    _localSub = native.localEvents().listen(
      (event) {
        final data = Map.from(event as Map);
        switch (data['type']) {
          case 'ready':
            if (!ready.isCompleted) ready.complete();
          case 'delta':
            answer.text += data['text'] as String;
            publishDelta(answer);
          case 'status':
            if (mounted) setState(() => status = data['text'] as String);
          case 'done':
            finish(null);
          case 'cancelled':
            finish(const Cancelled());
          case 'error':
            finish(
              GenerationError(
                data['text']?.toString() ?? 'Local inference failed.',
              ),
            );
        }
      },
      onError: (Object error) => finish(error),
      onDone: () =>
          finish(const GenerationError('The local inference stream closed.')),
    );
    try {
      await ready.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () {
          throw const GenerationError(
            'Could not connect to the local inference service.',
          );
        },
      );
      if (outcome.isCompleted) {
        final error = await outcome.future;
        if (error != null) throw error;
      }
      if (cancelling) throw const Cancelled();
      await native.startLocal(prompt, options);
      final error = await outcome.future;
      if (error != null) throw error;
    } finally {
      final subscription = _localSub;
      _localSub = null;
      // The terminal event resolves the UI even if Android takes time to detach the stream.
      if (subscription != null)
        unawaited(subscription.cancel().catchError((_) {}));
    }
  }

  Future<void> send() async {
    final value = composer.text.trim();
    if (busy || (value.isEmpty && attachments.isEmpty)) return;
    if (!initialized || value.length > 24000) {
      toast('Wait for initialization or shorten your message.');
      return;
    }
    final input = Message('user', value, attachments: List.of(attachments));
    final contextMessages = [...chat.messages, input];
    final requestAttachments = contextMessages.expand(
      (message) => message.attachments,
    );
    final hasImages = requestAttachments.any(
      (attachment) => attachment.isImage,
    );
    var provider = selectedProvider;
    var requestModel = selection.model;
    if (selection.providerId == 'auto') {
      final candidates = providers
          .where(
            (p) =>
                p.enabled &&
                p.models.isNotEmpty &&
                (!hasImages || p.models.any(p.supportsImages)) &&
                (!requestAttachments.any((a) => a.isPdf) || p.pdf) &&
                router.rank(p, {}).isNotEmpty,
          )
          .toList();
      candidates.sort((a, b) {
        final x = router.of(router.rank(a, {}).first.id);
        final y = router.of(router.rank(b, {}).first.id);
        final f = x.failures.compareTo(y.failures);
        return f == 0 ? x.lastUsed.compareTo(y.lastUsed) : f;
      });
      if (candidates.isEmpty) {
        toast('No eligible cloud route.');
        return;
      }
      provider = candidates.first;
      requestModel = hasImages
          ? provider.models.firstWhere(provider.supportsImages)
          : provider.models.first;
    }
    if (!selection.isLocal &&
        (provider == null || provider.enabledKeys.isEmpty)) {
      toast('Add a provider and an API key first.');
      return;
    }
    if (requestAttachments.any((a) => a.isPdf) &&
        (provider?.pdf != true || provider?.protocol != Protocol.responses)) {
      toast('Choose a Responses model configured for PDF input.');
      return;
    }
    if (hasImages &&
        (selection.isLocal || provider?.supportsImages(requestModel) != true)) {
      toast('Select a vision-capable cloud model before sending an image.');
      return;
    }
    final conversation = chat;
    final destination = provider;
    if (destination != null && !selection.isLocal) {
      final target = (
        chat: conversation.id,
        provider: destination.id,
        url: destination.base.toString(),
        protocol: destination.protocol,
        model: requestModel,
      );
      final includesAttachments = requestAttachments.isNotEmpty;
      if (_approvedCloud != target) _approvedCloud = null;
      if (includesAttachments || _approvedCloud != target) {
        var allowFollowUps = false;
        final approved = await showDialog<bool>(
          context: context,
          builder: (c) => StatefulBuilder(
            builder: (context, update) => AlertDialog(
              title: const Text('Send to cloud?'),
              scrollable: true,
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'This chat context${includesAttachments ? ' and attachments' : ''} will be sent to ${destination.base.origin} using $requestModel.',
                  ),
                  if (!includesAttachments)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Allow text-only follow-ups in this chat',
                      ),
                      subtitle: const Text('Only for this gateway and model.'),
                      value: allowFollowUps,
                      onChanged: (value) =>
                          update(() => allowFollowUps = value == true),
                    ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('Send'),
                ),
              ],
            ),
          ),
        );
        if (approved != true || !mounted || !identical(conversation, chat))
          return;
        if (allowFollowUps) _approvedCloud = target;
      }
    }
    if (busy) return;
    final answer = Message(
      'assistant',
      '',
      status: 'streaming',
      source: selection.isLocal
          ? 'On device · ${selection.model}'
          : '${provider!.name} · $requestModel',
    );
    final elapsed = Stopwatch()..start();
    _streamText.value = '';
    setState(() {
      chat.messages.addAll([input, answer]);
      if (chat.messages.length == 2)
        chat.title = value.isNotEmpty
            ? (value.length > 48 ? value.substring(0, 48) : value)
            : 'Attachment chat';
      composer.clear();
      attachments.clear();
      busy = true;
      cancelling = false;
      problem = '';
      route = selection.isLocal ? 'On device' : provider!.name;
      status = selection.isLocal ? 'Preparing local inference' : 'Connecting';
    });
    try {
      if (selection.isLocal) {
        await localGenerate(contextMessages, answer);
      } else {
        await engine.generate(
          provider!,
          requestModel,
          contextMessages,
          options,
          onDelta: (delta) {
            answer.text += delta;
            publishDelta(answer);
          },
          onUsage: (input, output) {
            answer.inputTokens = input ?? answer.inputTokens;
            answer.outputTokens = output ?? answer.outputTokens;
          },
          onRoute: (key) {
            if (mounted)
              setState(() => route = '${provider!.name} · ${key.label}');
          },
        );
      }
      answer.status = 'complete';
      status = 'Complete';
      if (voiceMode && answer.text.isNotEmpty) {
        try {
          await native.speak(answer.text, offline: offlineVoice);
        } catch (e) {
          toast(safeError(e));
        }
      }
    } on Cancelled {
      answer.status = 'cancelled';
      status = 'Stopped';
    } catch (e) {
      answer.status = 'interrupted';
      problem = safeError(e);
      status = 'Interrupted';
    } finally {
      answer.elapsedMs = elapsed.elapsedMilliseconds;
      _paint?.cancel();
      _paint = null;
      if (mounted) {
        setState(() {
          busy = false;
          cancelling = false;
        });
        _bottom();
      }
    }
  }

  void stop() {
    if (!busy || cancelling) return;
    setState(() => cancelling = true);
    engine.cancel();
    unawaited(native.stopLocal().catchError((_) {}));
  }

  Future<void> openProviders() async {
    if (busy) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProviderScreen(
          native: native,
          router: router,
          engine: engine,
          providers: providers,
        ),
      ),
    );
    try {
      final list = await native.providers();
      if (mounted)
        setState(() {
          providers = list;
          if (!selection.isLocal &&
              selection.providerId != 'auto' &&
              selectedProvider == null)
            selection = Selection.local;
          final current = selectedProvider;
          if (options.effort != null &&
              (current == null ||
                  !current.acceptsEffort(selection.model, options.effort))) {
            options = GenerationOptions(
              system: options.system,
              maxTokens: options.maxTokens,
              temperature: options.temperature,
            );
          }
        });
    } catch (e) {
      toast(safeError(e));
    }
  }

  Future<void> openVoice() async {
    if (busy) return;
    final destination = selectedProvider;
    final result = await showModalBottomSheet<VoiceResult>(
      context: context,
      sheetAnimationStyle: fluxSheetMotion(context),
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => VoiceSheet(
        native: native,
        offline: offlineVoice,
        readAloud: voiceMode,
        canStartRealtime:
            const bool.fromEnvironment('FLUX_REALTIME') &&
            destination != null &&
            destination.enabled &&
            destination.protocol.openAiFamily &&
            destination.realtimeModel.isNotEmpty,
        onPreferences: (offline, readAloud) {
          offlineVoice = offline;
          voiceMode = readAloud;
        },
      ),
    );
    await native.stopVoice().catchError((_) {});
    if (!mounted || result == null) return;
    if (result.realtime && destination != null) {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => LiveVoice(destination, native, router),
        ),
      );
    } else if (result.text case final text?) {
      composer.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      if (result.send) await send();
    }
  }

  Future<void> showPlayground() async {
    final system = TextEditingController(text: options.system);
    double temp = options.temperature;
    int tokens = options.maxTokens;
    final value = await showModalBottomSheet<GenerationOptions>(
      context: context,
      sheetAnimationStyle: fluxSheetMotion(context),
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (context, change) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              0,
              24,
              MediaQuery.viewInsetsOf(context).bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Playground',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: system,
                    maxLines: 3,
                    maxLength: 4000,
                    decoration: const InputDecoration(
                      labelText: 'System instructions',
                    ),
                  ),
                  Text('Temperature · ${temp.toStringAsFixed(1)}'),
                  Slider(
                    value: temp,
                    min: 0,
                    max: 1.5,
                    divisions: 15,
                    onChanged: (v) => change(() => temp = v),
                  ),
                  Text('Output limit · $tokens tokens'),
                  Slider(
                    value: tokens.toDouble(),
                    min: 64,
                    max: 512,
                    divisions: 7,
                    onChanged: (v) => change(() => tokens = v.round()),
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(
                        c,
                        GenerationOptions(
                          system: system.text,
                          temperature: temp,
                          maxTokens: tokens,
                          effort: options.effort,
                        ),
                      ),
                      child: const Text('Apply'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    system.dispose();
    if (value != null && mounted) setState(() => options = value);
  }

  void showEffort(BuildContext anchor) {
    final provider = selectedProvider;
    if (provider == null || !provider.supportsEffort(selection.model)) {
      toast('Reasoning effort is unavailable for the selected model.');
      return;
    }
    final levels = provider.effortLevels(selection.model);
    final surface =
        composerSurface.currentContext!.findRenderObject()! as RenderBox;
    final button = anchor.findRenderObject()! as RenderBox;
    final width = surface.size.width;
    final origin = surface.localToGlobal(Offset.zero);
    final center = button.localToGlobal(button.size.center(Offset.zero));
    final allowOff = provider.usesNimThinking(selection.model);
    final reset = allowOff ? Effort.off : null;

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close reasoning effort',
      barrierColor: Colors.transparent,
      requestFocus: false,
      transitionDuration: fluxMotion(
        context,
        const Duration(milliseconds: 280),
      ),
      pageBuilder: (dialog, _, _) => StatefulBuilder(
        builder: (dialog, update) {
          final colors = Theme.of(dialog).colorScheme;
          final top = (origin.dy - 92).clamp(
            MediaQuery.paddingOf(dialog).top,
            double.infinity,
          );
          void select(Effort? effort) {
            if (!mounted) return;
            setState(() {
              options = GenerationOptions(
                effort: effort,
                system: options.system,
                maxTokens: options.maxTokens,
                temperature: options.temperature,
              );
            });
            update(() {});
          }

          return Stack(
            children: [
              Positioned(
                top: top,
                left: origin.dx,
                width: width,
                child: Material(
                  color: Colors.transparent,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GlassEffortSelector(
                        options: [for (final effort in levels) effort.label],
                        selectedIndex: levels.indexOf(
                          options.effort ?? Effort.off,
                        ),
                        onChanged: (index) => select(levels[index]),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          style: TextButton.styleFrom(
                            backgroundColor: colors.surfaceContainerHigh,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () {
                            select(reset);
                            Navigator.of(dialog).pop();
                          },
                          child: Text(allowOff ? 'Off' : 'Model default'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
      transitionBuilder: (dialog, animation, _, child) {
        final viewport = MediaQuery.sizeOf(dialog);
        final scale = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutBack,
        );
        return FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween(begin: .87, end: 1.0).animate(scale),
            alignment: Alignment(
              center.dx / viewport.width * 2 - 1,
              center.dy / viewport.height * 2 - 1,
            ),
            child: child,
          ),
        );
      },
    );
  }

  void diagnostics() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (c) => Scaffold(
          appBar: AppBar(title: const Text('Routing diagnostics')),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              InfoCard(
                icon: FluxIcons.altRoute,
                title: router.nativeReady
                    ? 'Rust router active'
                    : 'Dart router fallback',
                body: 'Key selection is local. No secret or chat content is passed to the router.',
              ),
              InfoCard(
                icon: FluxIcons.memory,
                title: local['ready'] == true
                    ? 'Qwen2.5 0.5B ready'
                    : 'Local runtime not ready',
                body: 'Bundled GGUF · CPU-only · 2K context · up to 512 output tokens.',
              ),
              for (final p in providers) ...[
                const SizedBox(height: 16),
                Text(p.name, style: Theme.of(c).textTheme.titleLarge),
                for (final k in p.keys)
                  ListTile(
                    leading: Icon(
                      router.of(k.id).cooling
                          ? FluxIcons.timerOutlined
                          : FluxIcons.keyOutlined,
                    ),
                    title: Text(k.label),
                    subtitle: Text(
                      k.enabled
                          ? (router.of(k.id).cooling
                                ? 'Cooling down'
                                : 'Eligible')
                          : 'Disabled',
                    ),
                    trailing: Text('•••• ${k.suffix}'),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void settings() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (c) => Scaffold(
          appBar: AppBar(title: const Text('Settings')),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                'Appearance',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              for (final mode in ThemeMode.values)
                ListTile(
                  leading: Icon(
                    mode == ThemeMode.dark
                        ? FluxIcons.darkModeOutlined
                        : mode == ThemeMode.light
                        ? FluxIcons.lightModeOutlined
                        : FluxIcons.settingsSuggestOutlined,
                  ),
                  title: Text(optionTitle(mode.name)),
                  onTap: () {
                    widget.onTheme(mode);
                    Navigator.pop(c);
                  },
                ),
              const Divider(),
              const SizedBox(height: 16),
              const InfoCard(
                icon: FluxIcons.shieldOutlined,
                title: 'Private by Design',
                body: 'Keys are encrypted using Android Keystore. Save This Chat keeps a local copy when you choose it. Temporary chats cannot be saved. Cloud providers have their own retention policies.',
              ),
              ListTile(
                leading: const Icon(FluxIcons.deleteOutline),
                title: const Text('Delete Chat History'),
                onTap: () async {
                  final yes = await showDialog<bool>(
                    context: c,
                    builder: (d) => AlertDialog(
                      title: const Text('Delete all local chats?'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(d, false),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(d, true),
                          child: const Text('Delete'),
                        ),
                      ],
                    ),
                  );
                  if (yes == true && !busy) {
                    try {
                      await native.clearHistory();
                      if (mounted) {
                        setState(() => history = []);
                        fresh();
                      }
                      if (c.mounted) Navigator.pop(c);
                    } catch (e) {
                      toast(safeError(e));
                    }
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget drawer() => Drawer(
    child: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
            child: Row(
              children: [
                Image.asset(
                  _logoAsset,
                  width: 32,
                  height: 32,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 10),
                Text(
                  'Subzero',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  fresh();
                },
                icon: const Icon(FluxIcons.add),
                label: const Text('New chat'),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(FluxIcons.visibilityOffOutlined),
            title: const Text('Temporary chat'),
            onTap: () {
              Navigator.pop(context);
              fresh(temp: true);
            },
          ),
          if (!temporary && chat.messages.isNotEmpty)
            ListTile(
              enabled: !busy && !saving,
              title: const Text('Save This Chat'),
              subtitle: const Text('Keep a copy on this device'),
              onTap: busy || saving
                  ? null
                  : () {
                      Navigator.pop(context);
                      unawaited(saveCurrentChat());
                    },
            ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'RECENT CHATS',
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: 12,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: history.isEmpty
                ? const Center(child: Text('No saved chats'))
                : ListView.builder(
                    itemCount: history.length,
                    itemBuilder: (c, i) {
                      final h = history[i];
                      return ListTile(
                        title: Text(
                          h.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        selected: !temporary && chat.id == h.id,
                        onTap: () {
                          Navigator.pop(context);
                          if (!busy)
                            setState(() {
                              chat = Conversation.fromJson(h.toJson());
                              _approvedCloud = null;
                              temporary = false;
                              attachments.clear();
                              composer.clear();
                              problem = '';
                              route = '';
                              status = '';
                            });
                        },
                        trailing: IconButton(
                          icon: const Icon(FluxIcons.deleteOutline, size: 19),
                          tooltip: 'Delete chat',
                          onPressed: () async {
                            if (busy) return;
                            await native.deleteChat(h.id);
                            if (mounted) {
                              setState(
                                () => history.removeWhere((c) => c.id == h.id),
                              );
                              if (chat.id == h.id) fresh();
                            }
                          },
                        ),
                      );
                    },
                  ),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(FluxIcons.dnsOutlined),
            title: const Text('Providers & keys'),
            onTap: () {
              Navigator.pop(context);
              openProviders();
            },
          ),
          ListTile(
            leading: const Icon(FluxIcons.tune),
            title: const Text('Routing diagnostics'),
            onTap: () {
              Navigator.pop(context);
              diagnostics();
            },
          ),
          ListTile(
            leading: const Icon(FluxIcons.settingsOutlined),
            title: const Text('Settings'),
            onTap: () {
              Navigator.pop(context);
              settings();
            },
          ),
        ],
      ),
    ),
  );
  Widget empty() => ListView(
    padding: const EdgeInsets.fromLTRB(24, 34, 24, 16),
    children: [
      Align(
        alignment: Alignment.centerLeft,
        child: Image.asset(
          _logoAsset,
          width: 58,
          height: 58,
          excludeFromSemantics: true,
        ),
      ),
      const SizedBox(height: 26),
      Text(
        temporary ? 'Temporary chat' : 'What would you\nlike to explore?',
        style: Theme.of(context).textTheme.displaySmall?.copyWith(
          fontWeight: FontWeight.w600,
          height: 1.16,
          letterSpacing: -1,
        ),
      ),
      const SizedBox(height: 14),
      Text(
        temporary
            ? 'This conversation won’t be saved to your chat history. Remote providers may retain requests.'
            : 'One workspace for your models. Start a conversation or connect your own AI gateway.',
        style: Theme.of(context).textTheme.bodyLarge
            ?.copyWith(color: colors.onSurfaceVariant, height: 1.5),
      ),
      const SizedBox(height: 28),
      for (final item in [
        (
          FluxIcons.lightbulbOutline,
          'Explain a Concept',
          'Break down a difficult idea',
        ),
        (FluxIcons.code, 'Write and Debug Code', 'Solve a programming problem'),
        (FluxIcons.editNote, 'Draft Something', 'Find the right words'),
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(18),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 6,
              ),
              leading: Icon(item.$1, color: colors.primary),
              title: Text(
                item.$2,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(item.$3),
              trailing: const Icon(FluxIcons.arrowOutward, size: 18),
              onTap: () {
                composer.text = item.$2 + ': ';
              },
            ),
          ),
        ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ActionChip(
            avatar: const Icon(FluxIcons.tune, size: 18),
            label: const Text('Playground'),
            onPressed: showPlayground,
          ),
          ActionChip(
            avatar: const Icon(FluxIcons.dnsOutlined, size: 18),
            label: const Text('Providers'),
            onPressed: openProviders,
          ),
          ActionChip(
            avatar: const Icon(FluxIcons.altRoute, size: 18),
            label: const Text('Routing'),
            onPressed: diagnostics,
          ),
        ],
      ),
    ],
  );
  Widget message(Message m) {
    final user = m.role == 'user';
    return Padding(
      padding: EdgeInsets.fromLTRB(user ? 48 : 20, 12, 20, 12),
      child: Align(
        alignment: user ? Alignment.centerRight : Alignment.centerLeft,
        child: Column(
          crossAxisAlignment: user
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            if (!user)
              Row(
                children: [
                  Image.asset(
                    _logoAsset,
                    width: 21,
                    height: 21,
                    excludeFromSemantics: true,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Subzero',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: colors.primary,
                    ),
                  ),
                  if (m.status == 'streaming')
                    const Padding(
                      padding: EdgeInsets.only(left: 8),
                      child: Icon(
                        FluxIcons.graphicEq,
                        size: 14,
                        semanticLabel: 'Generating reply',
                      ),
                    ),
                ],
              ),
            if (!user && m.source != null)
              Text(
                [
                  m.source!,
                  if (m.elapsedMs != null)
                    '${(m.elapsedMs! / 1000).toStringAsFixed(1)} s',
                  if (m.inputTokens != null) '${m.inputTokens} input tokens',
                  if (m.outputTokens != null) '${m.outputTokens} output tokens',
                ].join(' · '),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (user)
              Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: SelectableText(
                  m.text.isEmpty ? 'Attached files' : m.text,
                  style: const TextStyle(fontSize: 16, height: 1.45),
                ),
              )
            else if (m.status == 'streaming')
              ValueListenableBuilder<String>(
                valueListenable: _streamText,
                builder: (context, text, _) => text.isEmpty
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: SelectableText(
                          text,
                          style: TextStyle(
                            fontSize: 16,
                            height: 1.55,
                            color: colors.onSurface,
                          ),
                        ),
                      ),
              )
            else if (m.text.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: MarkdownBody(
                  data: m.text,
                  selectable: true,
                  onTapLink: (text, url, title) =>
                      toast('Links are not opened automatically.'),
                  imageBuilder: (uri, title, alt) => Text(alt ?? 'Image link'),
                  styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context))
                      .copyWith(
                        blockquote: TextStyle(color: colors.onSurface),
                        blockquoteDecoration: BoxDecoration(
                          color: colors.surfaceContainerHigh,
                          border: Border(
                            left: BorderSide(color: colors.outline, width: 3),
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        code: TextStyle(
                          fontFamily: 'Fira Code',
                          fontSize: 13,
                          height: 1.38,
                          color: colors.onSurface,
                          backgroundColor: colors.surfaceContainerHighest,
                        ),
                        p: TextStyle(
                          fontSize: 16,
                          height: 1.55,
                          color: colors.onSurface,
                        ),
                        codeblockDecoration: BoxDecoration(
                          color: colors.surfaceContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                ),
              ),
            for (final a in [
              ...m.attachmentNames,
              ...m.attachments.map((a) => a.name),
            ])
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Chip(
                  avatar: const Icon(FluxIcons.attachFile, size: 16),
                  label: Text(a, overflow: TextOverflow.ellipsis),
                ),
              ),
            if (!user && m.status != 'streaming')
              Row(
                children: [
                  if (m.status != 'complete')
                    Text(
                      optionTitle(m.status),
                      style: TextStyle(color: colors.secondary, fontSize: 12),
                    ),
                  IconButton(
                    icon: const Icon(FluxIcons.copyOutlined, size: 18),
                    tooltip: 'Copy response',
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: m.text));
                      toast('Copied');
                    },
                  ),
                  IconButton(
                    icon: const Icon(FluxIcons.volumeUpOutlined, size: 19),
                    tooltip: 'Read Aloud',
                    onPressed: () async {
                      try {
                        await native.speak(m.text, offline: offlineVoice);
                      } catch (e) {
                        toast(safeError(e));
                      }
                    },
                  ),
                  if (m.text.trim().isNotEmpty)
                    IconButton(
                      icon: const Icon(FluxIcons.flagOutlined, size: 19),
                      tooltip: 'Report response',
                      onPressed: () => showResponseReport(context, m.text),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget dock() => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (problem.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Icon(FluxIcons.infoOutline, color: colors.error, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      problem,
                      style: TextStyle(color: colors.error, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          if (busy || route.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Icon(
                    selection.isLocal
                        ? FluxIcons.memory
                        : FluxIcons.cloudOutlined,
                    size: 15,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '$route · $status',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Container(
            key: composerSurface,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  colors.surfaceContainerLowest,
                  Color.alphaBlend(
                    colors.primary.withValues(alpha: .085),
                    colors.surfaceContainer,
                  ),
                  colors.surfaceContainerHigh,
                ],
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: colors.primary.withValues(alpha: .30)),
              boxShadow: [
                BoxShadow(
                  color: colors.primary.withValues(alpha: .10),
                  blurRadius: 15,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            padding: const EdgeInsets.fromLTRB(10, 6, 8, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (attachments.isNotEmpty)
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final a in attachments)
                        InputChip(
                          label: Text(a.name, overflow: TextOverflow.ellipsis),
                          onDeleted: () =>
                              setState(() => attachments.remove(a)),
                        ),
                    ],
                  ),
                TextField(
                  controller: composer,
                  minLines: 1,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText: 'Message Subzero…',
                    filled: false,
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.fromLTRB(12, 12, 12, 4),
                  ),
                ),
                Row(
                  children: [
                    IconButton(
                      onPressed: busy ? null : attach,
                      tooltip: 'Attach file',
                      icon: const Icon(FluxIcons.attachFile),
                    ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Builder(
                          builder: (anchor) => Tooltip(
                            message: 'Reasoning Effort',
                            child: OutlinedButton(
                              onPressed: busy ? null : () => showEffort(anchor),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: colors.surfaceContainerLowest,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                side: BorderSide(color: colors.outlineVariant),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.bolt,
                                    size: 18,
                                    color: colors.primary,
                                  ),
                                  const SizedBox(width: 3),
                                  const Text('Effort'),
                                  if (options.effort case final effort?) ...[
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: AnimatedSwitcher(
                                        duration: fluxMotion(
                                          context,
                                          const Duration(milliseconds: 190),
                                        ),
                                        child: DecoratedBox(
                                          key: ValueKey(effort),
                                          decoration: BoxDecoration(
                                            color: colors.primaryContainer,
                                            borderRadius: BorderRadius.circular(
                                              20,
                                            ),
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 5,
                                              vertical: 2,
                                            ),
                                            child: Text(
                                              effort.label,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color:
                                                    colors.onPrimaryContainer,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: busy ? null : openVoice,
                      tooltip: 'Voice',
                      icon: const Icon(FluxIcons.mic),
                    ),
                    ValueListenableBuilder(
                      valueListenable: composer,
                      builder: (context, draft, _) => IconButton.filled(
                        onPressed: busy
                            ? (cancelling ? null : stop)
                            : (draft.text.trim().isNotEmpty ||
                                      attachments.isNotEmpty
                                  ? send
                                  : null),
                        tooltip: busy ? 'Stop' : 'Send',
                        style: IconButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        icon: AnimatedSwitcher(
                          duration: fluxMotion(
                            context,
                            const Duration(milliseconds: 140),
                          ),
                          switchInCurve: Curves.easeOut,
                          switchOutCurve: Curves.easeIn,
                          child: Icon(
                            busy
                                ? FluxIcons.stopRounded
                                : FluxIcons.arrowUpwardRounded,
                            key: ValueKey(busy),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 7),
          Text(
            temporary
                ? 'Temporary · not saved on this device'
                : selection.isLocal
                ? 'On device · save from the menu'
                : 'Cloud · save locally from the menu',
            style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
          ),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    drawer: drawer(),
    appBar: AppBar(
      leading: Builder(
        builder: (context) => IconButton(
          tooltip: MaterialLocalizations.of(context).openAppDrawerTooltip,
          onPressed: () => Scaffold.of(context).openDrawer(),
          icon: const Icon(FluxIcons.menu),
        ),
      ),
      titleSpacing: 0,
      title: InkWell(
        onTap: busy ? null : selectModel,
        borderRadius: BorderRadius.circular(12),
        child: Row(
          children: [
            Icon(
              selection.isLocal ? FluxIcons.memory : FluxIcons.cloudOutlined,
              color: colors.primary,
              size: 23,
            ),
            const SizedBox(width: 9),
            Flexible(
              child: Text(
                selection.model,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const Icon(FluxIcons.keyboardArrowDown, size: 20),
          ],
        ),
      ),
      actions: [
        IconButton(
          tooltip: temporary ? 'Exit temporary chat' : 'Temporary chat',
          onPressed: busy ? null : () => fresh(temp: !temporary),
          icon: Icon(
            temporary
                ? FluxIcons.visibilityOff
                : FluxIcons.visibilityOffOutlined,
          ),
        ),
        IconButton(
          tooltip: 'New chat',
          onPressed: busy ? null : () => fresh(),
          icon: const Icon(FluxIcons.editSquare),
        ),
        const SizedBox(width: 4),
      ],
    ),
    body: Column(
      children: [
        Expanded(
          child: chat.messages.isEmpty
              ? empty()
              : ListView.builder(
                  controller: scroll,
                  itemCount: chat.messages.length,
                  itemBuilder: (_, i) => message(chat.messages[i]),
                ),
        ),
        dock(),
      ],
    ),
  );
}
