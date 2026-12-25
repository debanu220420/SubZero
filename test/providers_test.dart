import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:subzero/core/engine.dart';
import 'package:subzero/core/models.dart';
import 'package:subzero/core/platform.dart';
import 'package:subzero/core/routing.dart' as routing;
import 'package:subzero/providers.dart';

class _Vault extends NativePlatform {
  final values = <String, String>{};

  @override
  Future<String?> readKey(String id) async => values[id];

  @override
  Future<void> saveKey(String id, String key) async {
    values[id] = key;
  }
}

class _Catalog extends Engine {
  _Catalog(super.native, super.router, this.discoverModels);
  final Future<List<String>> Function(Provider, String) discoverModels;

  @override
  Future<List<String>> discover(Provider provider, String key) =>
      discoverModels(provider, key);
}

Provider _provider() => Provider(
  id: 'provider',
  name: 'Test Provider',
  baseUrl: 'https://gateway.example/v1',
  protocol: Protocol.openai,
  models: [],
  keys: [],
);

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

void main() {
  testWidgets(
    'saved key Test uses precisely that key and merges the returned IDs',
    (tester) async {
      final p = _provider()
        ..keys.addAll([
          KeyRef(
            id: 'first',
            label: 'First key',
            suffix: '0001',
            origin: 'https://gateway.example',
          ),
          KeyRef(
            id: 'second',
            label: 'Second key',
            suffix: '0002',
            origin: 'https://gateway.example',
          ),
        ]);
      final vault = _Vault()
        ..values.addAll({'first': 'first-fixture', 'second': 'second-fixture'});
      final router = routing.Router();
      final calls = <String>[];
      final engine = _Catalog(vault, router, (_, secret) async {
        calls.add(secret);
        return ['new-model'];
      });
      addTearDown(engine.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: KeysScreen(
            provider: p,
            native: vault,
            router: router,
            engine: engine,
            onSave: () async {},
          ),
        ),
      );
      final secondCard = find
          .ancestor(of: find.text('Second key'), matching: find.byType(Card))
          .first;
      final testButton = find.descendant(
        of: secondCard,
        matching: find.text('Test'),
      );
      await tester.ensureVisible(testButton);
      await tester.tap(testButton);
      await tester.pumpAndSettle();
      expect(calls, ['second-fixture']);
      expect(p.models, ['new-model']);
      expect(
        find.descendant(
          of: secondCard,
          matching: find.text('Connected. 1 model returned.'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('editing a gateway tests the new origin without the old key', (
    tester,
  ) async {
    final p = _provider()
      ..keys.add(KeyRef(id: 'old', label: 'Old Key', suffix: '1234'));
    final vault = _Vault()..values['old'] = 'old-key-fixture';
    final router = routing.Router();
    var tested = false;
    final engine = _Catalog(vault, router, (destination, key) async {
      expect(destination.base.origin, 'https://other.example');
      expect(key, isEmpty);
      expect(router.rank(destination, {}), isEmpty);
      expect(destination.keys.single.origin, 'https://gateway.example');
      tested = true;
      return [];
    });
    addTearDown(engine.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ProviderEditor(existing: p, native: vault, engine: engine),
      ),
    );
    await tester.enterText(
      _field('HTTPS base gateway'),
      'https://other.example/v1',
    );
    await tester.ensureVisible(find.text('Test'));
    await tester.tap(find.text('Test'));
    await tester.pumpAndSettle();
    expect(tested, true);
    expect(find.text('Connected. No model IDs returned.'), findsOneWidget);
    await tester.enterText(
      _field('HTTPS base gateway'),
      'https://another.example/v1',
    );
    await tester.pumpAndSettle();
    expect(find.text('Untested'), findsOneWidget);
  });

  testWidgets('Test inside Add Key sends the typed key and waits to save', (
    tester,
  ) async {
    final vault = _Vault();
    final router = routing.Router();
    final p = _provider();
    final calls = <String>[];
    final engine = _Catalog(vault, router, (_, key) async {
      expect(vault.values, isEmpty);
      calls.add(key);
      return ['discovered'];
    });
    addTearDown(engine.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: KeysScreen(
          provider: p,
          native: vault,
          router: router,
          engine: engine,
          onSave: () async {},
        ),
      ),
    );
    await tester.tap(find.text('Add Key'));
    await tester.pumpAndSettle();
    await tester.enterText(_field('API Key'), 'typed-fixture');
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Test'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Connected. 1 model returned.'), findsOneWidget);
    expect(p.keys, isEmpty);
    await tester.tap(find.text('Save Key'));
    await tester.pumpAndSettle();
    expect(calls, ['typed-fixture']);
    expect(p.models, ['discovered']);
    expect(vault.values.values.single, 'typed-fixture');
  });

  for (final preset in [false, true]) {
    testWidgets('provider editor saves with Gemini preset: $preset', (
      tester,
    ) async {
      final vault = _Vault();
      final router = routing.Router();
      final engine = _Catalog(vault, router, (_, _) async => []);
      addTearDown(engine.dispose);
      Provider? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  saved = await Navigator.push<Provider>(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          ProviderEditor(native: vault, engine: engine),
                    ),
                  );
                },
                child: const Text('Open editor'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open editor'));
      await tester.pumpAndSettle();
      if (preset) {
        await tester.tap(find.text('Use Gemini API Preset'));
        await tester.pumpAndSettle();
        expect(find.text('Gemini'), findsOneWidget);
      } else {
        await tester.enterText(_field('Provider Name'), 'Test Provider');
        await tester.enterText(
          _field('HTTPS base gateway'),
          'https://gateway.example/v1',
        );
      }
      expect(_field('Model IDs (Optional)'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Save provider'),
        240,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.text('Save provider'));
      await tester.pumpAndSettle();
      expect(saved, isNotNull);
      if (preset) {
        expect(saved!.protocol, Protocol.gemini);
        expect(
          saved!.base.toString(),
          'https://generativelanguage.googleapis.com/v1beta',
        );
        expect(saved!.models, [
          'gemini-4-hydrogen',
          'gemini-helium',
          'gemini-4-neon',
        ]);
        expect(saved!.keys, isEmpty);
      } else {
        expect(saved!.models, isEmpty);
      }
    });
  }

  testWidgets('adding a key fetches and merges models on its bound gateway', (
    tester,
  ) async {
    final vault = _Vault();
    final router = routing.Router();
    final provider = _provider()..models.add('keep-this');
    final snapshots = <List<String>>[];
    final engine = _Catalog(vault, router, (destination, key) async {
      expect(destination.base.origin, 'https://gateway.example');
      expect(vault.values[destination.keys.single.id], key);
      expect(snapshots.single, ['keep-this', 'typed-model']);
      return ['fetched-model', 'typed-model', 'fetched-model'];
    });
    addTearDown(engine.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: KeysScreen(
          provider: provider,
          native: vault,
          router: router,
          engine: engine,
          onSave: () async => snapshots.add(List.of(provider.models)),
        ),
      ),
    );
    await tester.tap(find.text('Add Key'));
    await tester.pumpAndSettle();
    await tester.enterText(_field('API Key'), 'fixture-key');
    await tester.enterText(_field('Model ID (Optional)'), 'typed-model');
    await tester.tap(find.text('Save Key'));
    await tester.pumpAndSettle();
    expect(provider.models, ['keep-this', 'typed-model', 'fetched-model']);
    expect(snapshots, hasLength(2));
    expect(find.textContaining('models returned.'), findsWidgets);
    await tester.tap(find.text('Add Model ID'));
    await tester.pumpAndSettle();
    await tester.enterText(_field('Model ID'), 'another-manual-model');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(provider.models, [
      'keep-this',
      'typed-model',
      'fetched-model',
      'another-manual-model',
    ]);
    expect(snapshots, hasLength(3));
  });

  testWidgets(
    'a failed auto-fetch keeps the new key and optional manual model',
    (tester) async {
      final vault = _Vault();
      final router = routing.Router();
      final provider = _provider();
      final engine = _Catalog(
        vault,
        router,
        (_, _) async => throw const GenerationError('Fixture offline'),
      );
      addTearDown(engine.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: KeysScreen(
            provider: provider,
            native: vault,
            router: router,
            engine: engine,
            onSave: () async {},
          ),
        ),
      );
      await tester.tap(find.text('Add Key'));
      await tester.pumpAndSettle();
      await tester.enterText(_field('API Key'), 'fixture-key');
      await tester.enterText(_field('Model ID (Optional)'), 'manual');
      await tester.tap(find.text('Save Key'));
      await tester.pumpAndSettle();
      expect(vault.values[provider.keys.single.id], 'fixture-key');
      expect(provider.models, ['manual']);
      expect(
        find.textContaining('Key saved. Could not fetch models.'),
        findsOneWidget,
      );
    },
  );
}
