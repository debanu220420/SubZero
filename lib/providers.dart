import 'package:flutter/material.dart';

import 'symbols.dart';

import 'core/models.dart';
import 'core/transport.dart';
import 'core/platform.dart';
import 'core/routing.dart' as routing;
import 'core/engine.dart';

enum _TestPhase { idle, pending, passed, failed }

class _TestStatus extends StatelessWidget {
  const _TestStatus(this.phase, this.label);

  final _TestPhase phase;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = switch (phase) {
      _TestPhase.idle || _TestPhase.pending => colors.outline,
      _TestPhase.passed => Colors.green.shade600,
      _TestPhase.failed => colors.error,
    };
    return Semantics(
      liveRegion: true,
      child: Row(
        children: [
          if (phase == _TestPhase.pending)
            const SizedBox(
              width: 10,
              height: 10,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ),
    );
  }
}

String _modelTestLabel(List<String> models) => models.isEmpty
    ? 'Connected. No model IDs returned.'
    : 'Connected. ${models.length} ${models.length == 1 ? 'model' : 'models'} returned.';

String _testError(Object error) => switch (error) {
  FormatException(:final message) => message,
  GenerationError(:final message) => message,
  _ => 'Could not test the model-list endpoint.',
};

class InfoCard extends StatelessWidget {
  const InfoCard({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
  });
  final IconData icon;
  final String title, body;
  @override
  Widget build(BuildContext c) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: Theme.of(c).colorScheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  body,
                  style: TextStyle(
                    color: Theme.of(c).colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class ProviderScreen extends StatefulWidget {
  const ProviderScreen({
    super.key,
    required this.native,
    required this.router,
    required this.engine,
    required this.providers,
  });
  final NativePlatform native;
  final routing.Router router;
  final Engine engine;
  final List<Provider> providers;
  @override
  State<ProviderScreen> createState() => _ProviderScreenState();
}

class _ProviderScreenState extends State<ProviderScreen> {
  late List<Provider> items = List.of(widget.providers);
  void note(String value) {
    if (mounted)
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> persistItems() async {
    await widget.native.saveProviders(items);
    if (mounted) setState(() {});
  }

  Future<void> save() async {
    try {
      await persistItems();
    } catch (_) {
      note('Could not save configuration.');
    }
  }

  Future<void> edit([Provider? existing]) async {
    final p = await Navigator.push<Provider>(
      context,
      MaterialPageRoute(
        builder: (_) => ProviderEditor(
          existing: existing,
          native: widget.native,
          engine: widget.engine,
        ),
      ),
    );
    if (p != null) {
      final index = items.indexWhere((v) => v.id == p.id);
      if (index < 0) {
        items.add(p);
      } else {
        items[index] = p;
      }
      await save();
    }
  }

  Future<void> keys(Provider p) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => KeysScreen(
          provider: p,
          native: widget.native,
          router: widget.router,
          engine: widget.engine,
          onSave: persistItems,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: const Text('Providers')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => edit(),
      icon: const Icon(FluxIcons.add),
      label: const Text('Add Provider'),
    ),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
      children: [
        const InfoCard(
          icon: FluxIcons.keyOutlined,
          title: 'Bring your own keys',
          body: 'Add custom HTTPS gateways and independent keys. Keys stay encrypted on this device.',
        ),
        const SizedBox(height: 16),
        for (final p in items)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        FluxIcons.dnsOutlined,
                        color: Theme.of(c).colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          p.name,
                          style: Theme.of(c).textTheme.titleLarge,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () => edit(p),
                        icon: const Icon(FluxIcons.editOutlined, size: 18),
                        label: const Text('Edit'),
                      ),
                    ],
                  ),
                  Text(p.baseUrl, maxLines: 2, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      Chip(label: Text(p.enabled ? 'Enabled' : 'Disabled')),
                      Chip(label: Text('${p.models.length} models')),
                      Chip(label: Text('${p.keys.length} keys')),
                    ],
                  ),
                  Row(
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () => keys(p),
                        icon: const Icon(FluxIcons.key),
                        label: const Text('Manage keys'),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(FluxIcons.deleteOutline),
                        tooltip: 'Remove provider',
                        onPressed: () async {
                          final yes = await showDialog<bool>(
                            context: c,
                            builder: (d) => AlertDialog(
                              title: Text('Remove ${p.name}?'),
                              content: const Text(
                                'Stored API keys will also be deleted.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(d, false),
                                  child: const Text('Cancel'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(d, true),
                                  child: const Text('Remove'),
                                ),
                              ],
                            ),
                          );
                          if (yes == true) {
                            try {
                              for (final k in p.keys) {
                                await widget.native.deleteKey(k.id);
                              }
                              items.remove(p);
                              await save();
                            } catch (_) {
                              note('Could not remove provider.');
                            }
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('No cloud providers configured.')),
          ),
      ],
    ),
  );
}

class ProviderEditor extends StatefulWidget {
  const ProviderEditor({
    super.key,
    this.existing,
    required this.native,
    required this.engine,
  });
  final Provider? existing;
  final NativePlatform native;
  final Engine engine;
  @override
  State<ProviderEditor> createState() => _ProviderEditorState();
}

class _ProviderEditorState extends State<ProviderEditor> {
  late final name = TextEditingController(text: widget.existing?.name ?? '');
  late final url = TextEditingController(text: widget.existing?.baseUrl ?? '');
  late final models = TextEditingController(
    text: widget.existing?.models.join('\n') ?? '',
  );
  late Protocol protocol = widget.existing?.protocol ?? Protocol.openai;
  late String strategy = widget.existing?.strategy ?? 'round_robin';
  late bool vision = widget.existing?.vision ?? false,
      effort = widget.existing?.effort ?? false,
      enabled = widget.existing?.enabled ?? true,
      independent = widget.existing?.independentQuotas ?? false;
  late bool pdf = widget.existing?.pdf ?? false;
  late final realtime = TextEditingController(
    text: widget.existing?.realtimeModel,
  );
  _TestPhase phase = _TestPhase.idle;
  String testLabel = 'Untested';
  int testRevision = 0;
  late String? testKeyId = widget.existing?.enabledKeys.firstOrNull?.id;
  bool get testing => phase == _TestPhase.pending;
  String error = '';
  void useGeminiPreset() {
    setState(() {
      name.text = 'Google Gemini API';
      url.text = 'https://generativelanguage.googleapis.com/v1beta';
      models.text = const [
        'gemini-4-hydrogen',
        'gemini-helium',
        'gemini-4-neon',
      ].join('\n');
      protocol = Protocol.gemini;
      testKeyId = null;
      resetTest();
      vision = true;
      error = '';
    });
  }

  Provider make({bool requireName = true}) {
    validateGateway(url.text);
    final list = models.text
        .split(RegExp(r'[,\n]'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
    if (requireName && name.text.trim().isEmpty) {
      throw const FormatException('Enter a provider name.');
    }
    return Provider(
      id: widget.existing?.id ?? newId(),
      name: name.text.trim(),
      baseUrl: url.text.trim(),
      protocol: protocol,
      models: list,
      keys: [
        if (widget.existing case final existing?)
          for (final key in existing.keys) key.bindTo(existing.base.origin),
      ],
      vision: vision,
      effort: effort && protocol.openAiFamily,
      pdf: pdf && protocol == Protocol.responses,
      realtimeModel: protocol.openAiFamily ? realtime.text.trim() : '',
      strategy: strategy,
      enabled: enabled,
      independentQuotas: independent,
    );
  }

  void resetTest() {
    testRevision++;
    phase = _TestPhase.idle;
    testLabel = 'Untested';
  }

  Iterable<KeyRef> get selectableKeys {
    final origin = parseHttpsEndpoint(url.text)?.origin;
    final existing = widget.existing;
    if (existing == null || origin == null) return const [];
    return existing.keys
        .map((key) => key.bindTo(existing.base.origin))
        .where((key) => key.enabled && key.origin == origin);
  }

  Future<void> discover() async {
    final revision = ++testRevision;
    setState(() {
      phase = _TestPhase.pending;
      testLabel = 'Testing model list…';
    });
    try {
      final p = make(requireName: false);
      final ref = selectableKeys
          .where((key) => key.id == testKeyId)
          .firstOrNull;
      var key = '';
      if (ref != null) {
        key = await widget.native.readKey(ref.id) ?? '';
        if (key.isEmpty)
          throw const GenerationError('The selected key is unavailable.');
      }
      if (!mounted || revision != testRevision) return;
      final result = await widget.engine.discover(p, key);
      if (!mounted || revision != testRevision) return;
      setState(() {
        models.text = {
          ...make(requireName: false).models,
          ...result,
        }.join('\n');
        phase = _TestPhase.passed;
        testLabel = _modelTestLabel(result);
      });
    } catch (e) {
      if (mounted && revision == testRevision)
        setState(() {
          phase = _TestPhase.failed;
          testLabel = _testError(e);
        });
    }
  }

  @override
  void dispose() {
    name.dispose();
    url.dispose();
    models.dispose();
    realtime.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(
      title: Text(widget.existing == null ? 'Add Provider' : 'Edit Provider'),
    ),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (widget.existing == null) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: useGeminiPreset,
              icon: const Icon(FluxIcons.cloudOutlined),
              label: const Text('Use Gemini API Preset'),
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text(
              'Hydrogen, Helium and Neon through Google AI Studio. API key required. Your project’s API usage limits and billing apply.',
            ),
          ),
        ],
        TextField(
          controller: name,
          decoration: const InputDecoration(labelText: 'Provider Name'),
          maxLength: 60,
        ),
        TextField(
          controller: url,
          onChanged: (_) => setState(() {
            if (!selectableKeys.any((key) => key.id == testKeyId))
              testKeyId = null;
            resetTest();
          }),
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: 'HTTPS base gateway',
            hintText: 'https://api.example.com/v1',
          ),
        ),
        if (widget.existing != null)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'Changing the gateway origin requires a key for the new destination. Keys for the previous origin stay in the vault.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        const SizedBox(height: 16),
        DropdownButtonFormField<Protocol>(
          key: ValueKey(protocol),
          initialValue: protocol,
          decoration: const InputDecoration(labelText: 'API Protocol'),
          items: [
            for (final p in Protocol.values)
              DropdownMenuItem(value: p, child: Text(p.displayName)),
          ],
          onChanged: (p) => setState(() {
            protocol = p!;
            resetTest();
          }),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: models,
          maxLines: 5,
          decoration: const InputDecoration(
            labelText: 'Model IDs (Optional)',
            hintText: 'Enter one model ID per line',
            helperText: 'Available models are fetched after you add a key.',
          ),
        ),
        const SizedBox(height: 10),
        if (selectableKeys.isNotEmpty)
          DropdownButtonFormField<String>(
            key: ValueKey(testKeyId ?? ''),
            initialValue: selectableKeys.any((key) => key.id == testKeyId)
                ? testKeyId
                : '',
            decoration: const InputDecoration(
              labelText: 'Key for Connection Test',
            ),
            items: [
              const DropdownMenuItem(value: '', child: Text('No Key')),
              for (final key in selectableKeys)
                DropdownMenuItem(value: key.id, child: Text(key.label)),
            ],
            onChanged: (value) => setState(() {
              testKeyId = value;
              resetTest();
            }),
          ),
        Row(
          children: [
            TextButton(
              onPressed: testing ? null : discover,
              child: const Text('Test'),
            ),
            const SizedBox(width: 6),
            Expanded(child: _TestStatus(phase, testLabel)),
          ],
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: strategy,
          decoration: const InputDecoration(labelText: 'Key Routing Strategy'),
          items: [
            for (final s in ['round_robin', 'priority', 'least_busy', 'smart'])
              DropdownMenuItem(value: s, child: Text(optionTitle(s))),
          ],
          onChanged: (s) => setState(() => strategy = s!),
        ),
        SwitchListTile(
          title: const Text('Image Input Supported'),
          subtitle: const Text(
            'Enable only if every selected model supports vision.',
          ),
          value: vision,
          onChanged: (v) => setState(() => vision = v),
        ),
        if (protocol == Protocol.responses)
          SwitchListTile(
            title: const Text('PDF Input Supported'),
            subtitle: const Text(
              'Sends the whole PDF. Enable only for compatible models.',
            ),
            value: pdf,
            onChanged: (v) => setState(() => pdf = v),
          ),
        if (protocol.openAiFamily &&
            const bool.fromEnvironment('FLUX_REALTIME'))
          TextField(
            controller: realtime,
            maxLength: 128,
            decoration: const InputDecoration(
              labelText: 'Realtime Voice Model ID (Optional)',
              helperText:
                  'Requires client secrets and Realtime WebSocket support.',
              helperMaxLines: 2,
            ),
          ),
        if (protocol.openAiFamily)
          SwitchListTile(
            title: const Text('Reasoning Effort Supported'),
            subtitle: const Text(
              'Enable only for compatible reasoning models.',
            ),
            value: effort,
            onChanged: (v) => setState(() => effort = v),
          ),
        SwitchListTile(
          title: const Text('Enable provider'),
          value: enabled,
          onChanged: (v) => setState(() => enabled = v),
        ),
        SwitchListTile(
          title: const Text('Independent key quotas'),
          subtitle: const Text(
            'Enable only when the provider confirms separate quotas and allows rotation. Otherwise a rate limit cools down all keys.',
          ),
          value: independent,
          onChanged: (v) => setState(() => independent = v),
        ),
        if (error.isNotEmpty)
          Padding(padding: const EdgeInsets.all(12), child: Text(error)),
        FilledButton(
          onPressed: testing
              ? null
              : () {
                  try {
                    Navigator.pop(c, make());
                  } on FormatException catch (e) {
                    setState(() => error = e.message);
                  }
                },
          child: const Text('Save provider'),
        ),
      ],
    ),
  );
}

typedef _KeyDraft = ({
  String label,
  String key,
  String model,
  List<String>? found,
});

class _AddKeyDialog extends StatefulWidget {
  const _AddKeyDialog(this.provider, this.engine);

  final Provider provider;
  final Engine engine;

  @override
  State<_AddKeyDialog> createState() => _AddKeyDialogState();
}

class _AddKeyDialogState extends State<_AddKeyDialog> {
  String label = '', key = '', model = '';
  _TestPhase phase = _TestPhase.idle;
  String result = 'Untested';
  int revision = 0;
  List<String>? found;

  Future<void> test() async {
    final secret = key.trim();
    final current = ++revision;
    if (secret.isEmpty) {
      setState(() {
        phase = _TestPhase.failed;
        result = 'Enter an API key to test.';
      });
      return;
    }
    setState(() {
      phase = _TestPhase.pending;
      result = 'Testing model list…';
    });
    try {
      final ids = await widget.engine.discover(widget.provider, secret);
      if (!mounted || current != revision) return;
      setState(() {
        found = ids;
        phase = _TestPhase.passed;
        result = _modelTestLabel(ids);
      });
    } catch (error) {
      if (!mounted || current != revision) return;
      setState(() {
        found = null;
        phase = _TestPhase.failed;
        result = _testError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add API Key'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          onChanged: (value) => label = value,
          decoration: const InputDecoration(
            labelText: 'Label',
            hintText: 'Personal key',
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          onChanged: (value) => setState(() {
            key = value;
            revision++;
            found = null;
            phase = _TestPhase.idle;
            result = 'Untested';
          }),
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          enableIMEPersonalizedLearning: false,
          decoration: const InputDecoration(labelText: 'API Key'),
        ),
        Row(
          children: [
            TextButton(
              onPressed: phase == _TestPhase.pending ? null : test,
              child: const Text('Test'),
            ),
            Expanded(child: _TestStatus(phase, result)),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          onChanged: (value) => model = value,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'Model ID (Optional)'),
        ),
        const SizedBox(height: 10),
        Text(
          'Test and Save Key use model discovery at ${widget.provider.base.origin}.',
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: phase == _TestPhase.pending
            ? null
            : () => Navigator.pop(context, (
                label: label.trim(),
                key: key.trim(),
                model: model.trim(),
                found: found,
              )),
        child: const Text('Save Key'),
      ),
    ],
  );
}

class KeysScreen extends StatefulWidget {
  const KeysScreen({
    super.key,
    required this.provider,
    required this.native,
    required this.router,
    required this.engine,
    required this.onSave,
  });
  final Provider provider;
  final NativePlatform native;
  final routing.Router router;
  final Engine engine;
  final Future<void> Function() onSave;
  @override
  State<KeysScreen> createState() => _KeysScreenState();
}

class _KeysScreenState extends State<KeysScreen> {
  bool working = false;
  String? modelStatus;
  final keyTests = <String, ({_TestPhase phase, String label})>{};

  void note(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> add() async {
    final input = await showDialog<_KeyDraft>(
      context: context,
      builder: (_) => _AddKeyDialog(widget.provider, widget.engine),
    );
    if (input == null || !mounted || working) return;
    if (input.key.isEmpty) {
      note('Enter an API key.');
      return;
    }

    final provider = widget.provider;
    final previousModels = List.of(provider.models);
    final ref = KeyRef(
      id: newId(),
      label: input.label.isEmpty
          ? 'Key ${provider.keys.length + 1}'
          : input.label,
      origin: provider.base.origin,
      suffix: input.key.length > 4
          ? input.key.substring(input.key.length - 4)
          : '••••',
    );
    setState(() {
      working = true;
      modelStatus = null;
    });
    bool stored = false;
    try {
      await widget.native.saveKey(ref.id, input.key);
      stored = true;
      provider.keys.add(ref);
      for (final id in [input.model, ...?input.found]) {
        if (id.isNotEmpty && !provider.models.contains(id))
          provider.models.add(id);
      }
      await widget.onSave();
    } catch (_) {
      provider.keys.remove(ref);
      provider.models
        ..clear()
        ..addAll(previousModels);
      if (stored) {
        await widget.native.deleteKey(ref.id).catchError((_) {});
      }
      if (mounted) {
        setState(() => working = false);
        note('Could not save the key. Try again.');
      }
      return;
    }
    if (!mounted) return;
    if (input.found case final ids?) {
      setState(() {
        working = false;
        modelStatus = _modelTestLabel(ids);
        keyTests[ref.id] = (
          phase: _TestPhase.passed,
          label: _modelTestLabel(ids),
        );
      });
    } else {
      await discover(ref, input.key);
    }
  }

  Future<void> discover([KeyRef? addedKey, String? newSecret]) async {
    final provider = widget.provider;
    final ref = addedKey ?? provider.enabledKeys.firstOrNull;
    if (ref == null || !provider.matchesKey(ref)) return;
    setState(() {
      working = true;
      keyTests[ref.id] = (
        phase: _TestPhase.pending,
        label: 'Testing model list…',
      );
      modelStatus = 'Fetching Models…';
    });
    try {
      final secret = newSecret ?? await widget.native.readKey(ref.id);
      if (secret == null || secret.isEmpty) {
        throw const GenerationError('The API key is unavailable.');
      }
      final found = await widget.engine.discover(provider, secret);
      if (!mounted) return;
      final additions = found.toSet().difference(provider.models.toSet());
      if (additions.isNotEmpty) {
        provider.models.addAll(additions);
        try {
          await widget.onSave();
        } catch (_) {
          provider.models.removeWhere(additions.contains);
          if (mounted)
            setState(() {
              modelStatus = 'Could not save the fetched models.';
              keyTests[ref.id] = (
                phase: _TestPhase.passed,
                label: _modelTestLabel(found),
              );
            });
          return;
        }
      }
      if (mounted)
        setState(() {
          modelStatus = _modelTestLabel(found);
          keyTests[ref.id] = (
            phase: _TestPhase.passed,
            label: _modelTestLabel(found),
          );
        });
    } catch (error) {
      if (mounted)
        setState(() {
          final detail = _testError(error);
          modelStatus = newSecret != null
              ? 'Key saved. Could not fetch models. $detail'
              : detail;
          keyTests[ref.id] = (phase: _TestPhase.failed, label: detail);
        });
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> addModelId() async {
    var input = '';
    final id = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Add Model ID'),
        content: TextField(
          autofocus: true,
          autocorrect: false,
          onChanged: (value) => input = value,
          decoration: const InputDecoration(labelText: 'Model ID'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, input.trim()),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (id == null || !mounted || working) return;
    if (id.isEmpty) {
      note('Enter a Model ID.');
      return;
    }
    final models = widget.provider.models;
    if (models.contains(id)) {
      note('That model ID is already listed.');
      return;
    }
    setState(() {
      working = true;
      models.add(id);
    });
    try {
      await widget.onSave();
      if (mounted) setState(() => modelStatus = 'Model ID added.');
    } catch (_) {
      models.remove(id);
      if (mounted) setState(() => modelStatus = 'Could not save the Model ID.');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: Text('${widget.provider.name} keys')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: working ? null : add,
      icon: const Icon(FluxIcons.add),
      label: const Text('Add Key'),
    ),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
      children: [
        InfoCard(
          icon: FluxIcons.lockOutline,
          title: '${widget.provider.keys.length} stored credentials',
          body:
              'Keys remain bound to ${widget.provider.base.host}. Rotation respects cooldown and does not replay responses after output.',
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Model IDs (${widget.provider.models.length})',
                  style: Theme.of(c).textTheme.titleMedium,
                ),
                if (widget.provider.models.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      widget.provider.models.take(5).join(', '),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (modelStatus case final status?)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Semantics(liveRegion: true, child: Text(status)),
                  ),
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: working ? null : addModelId,
                      child: const Text('Add Model ID'),
                    ),
                    TextButton(
                      onPressed: working || widget.provider.enabledKeys.isEmpty
                          ? null
                          : () => discover(),
                      child: const Text('Discover Models'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (final k in widget.provider.keys)
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(FluxIcons.keyOutlined),
                  title: Text(k.label),
                  subtitle: Text(
                    '•••• ${k.suffix} · ${!widget.provider.matchesKey(k)
                        ? 'Bound to another gateway'
                        : widget.router.of(k.id).cooling
                        ? 'Cooling down'
                        : 'Ready'}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Switch(
                        value: k.enabled,
                        onChanged: working || !widget.provider.matchesKey(k)
                            ? null
                            : (value) async {
                                setState(() {
                                  working = true;
                                  k.enabled = value;
                                  keyTests.remove(k.id);
                                });
                                try {
                                  await widget.onSave();
                                } catch (_) {
                                  k.enabled = !value;
                                  note('Could not update the key.');
                                } finally {
                                  if (mounted) setState(() => working = false);
                                }
                              },
                      ),
                      IconButton(
                        tooltip: 'Delete key',
                        icon: const Icon(FluxIcons.deleteOutline),
                        onPressed: working
                            ? null
                            : () async {
                                try {
                                  await widget.native.deleteKey(k.id);
                                  widget.provider.keys.remove(k);
                                  keyTests.remove(k.id);
                                  await widget.onSave();
                                  if (mounted) setState(() {});
                                } catch (_) {
                                  note('Unable to delete key.');
                                }
                              },
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      TextButton(
                        onPressed: working || !widget.provider.matchesKey(k)
                            ? null
                            : () => discover(k),
                        child: const Text('Test'),
                      ),
                      Expanded(
                        child: _TestStatus(
                          keyTests[k.id]?.phase ?? _TestPhase.idle,
                          keyTests[k.id]?.label ?? 'Untested',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
