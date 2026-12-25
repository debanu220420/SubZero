import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_markdown/flutter_markdown.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:subzero/main.dart';
import 'package:subzero/glass_effort_selector.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flux_ai/native');
  setUp(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'readProviders':
              return '[]';
            case 'history':
              return [
                '{"id":"history","title":"Example history","updated":0,'
                    '"messages":[{"role":"user","text":"User prompt"},'
                    '{"role":"assistant","text":"Assistant output"}]}',
              ];
            case 'localStatus':
              return {'ready': true, 'runtime': true, 'bundled': true};
            default:
              return null;
          }
        }),
  );
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );
  testWidgets('new chat displays bundled local model and temporary chat', (
    tester,
  ) async {
    await tester.pumpWidget(const FluxApp());
    await tester.pumpAndSettle();
    expect(find.text('Qwen2.5 0.5B'), findsOneWidget);
    expect(find.text('Message Subzero…'), findsOneWidget);
    await tester.tap(find.byTooltip('Temporary chat'));
    await tester.pumpAndSettle();
    expect(find.text('Temporary chat'), findsOneWidget);
    expect(find.text('Temporary · not saved on this device'), findsOneWidget);
  });

  testWidgets('glass effort switcher defaults to Medium and adjusts to Max', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const model = 'nvidia/nemotron-3.5-lightning-30b-a3b';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (call) async => switch (call.method) {
            'readProviders' =>
              '[{"id":"nim","name":"NVIDIA NIM",'
                  '"baseUrl":"https://integrate.api.nvidia.com/v1",'
                  '"protocol":"openai","models":["$model"],'
                  '"keys":[{"id":"key","label":"NIM","suffix":"0000"}]}]',
            'history' => [],
            'localStatus' => {'ready': true},
            _ => null,
          },
        );
    await tester.pumpWidget(const FluxApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Qwen2.5 0.5B'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(model));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Reasoning Effort'));
    await tester.pumpAndSettle();
    final selector = find.byType(GlassEffortSelector);
    expect(tester.widget<GlassEffortSelector>(selector).selectedIndex, 1);
    expect(
      find.descendant(of: selector, matching: find.text('Very High')),
      findsOneWidget,
    );
    final track = tester.getRect(selector);
    await tester.dragFrom(track.center, Offset(track.width * .8, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<GlassEffortSelector>(selector).selectedIndex, 4);
    await tester.tapAt(const Offset(10, 80));
    await tester.pumpAndSettle();
    expect(selector, findsNothing);
    expect(find.text('Max'), findsOneWidget);
  });

  testWidgets('restored assistant reply opens the in-app report dialog', (
    tester,
  ) async {
    await tester.pumpWidget(const FluxApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Example history'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Report response'), findsOneWidget);
    await tester.tap(find.byTooltip('Report response'));
    await tester.pumpAndSettle();
    expect(
      find.text('This build has no reporting service configured.'),
      findsOneWidget,
    );
    expect(find.text('Send report'), findsNothing);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Assistant output'), findsOneWidget);
  });

  testWidgets('Voice button starts on-device recognition from the first tap', (
    tester,
  ) async {
    final speech = Completer<String>();
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          switch (call.method) {
            case 'history':
              return [];
            case 'voiceStatus':
              return {'offline': true, 'system': true};
            case 'listen':
              return speech.future;
            default:
              return null;
          }
        });
    await tester.pumpWidget(const FluxApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Voice'));
    await tester.pumpAndSettle();
    expect(find.text('Listening…'), findsOneWidget);
    expect(calls.where((call) => call.method == 'listen').single.arguments, {
      'offline': true,
    });
    speech.complete('A short offline test');
    await tester.pumpAndSettle();
    expect(find.text('A short offline test'), findsOneWidget);
  });

  testWidgets('Voice never switches to system speech automatically', (
    tester,
  ) async {
    var listenRequests = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'voiceStatus')
            return {'offline': false, 'system': true};
          if (call.method == 'listen') listenRequests++;
          return null;
        });
    await tester.pumpWidget(const FluxApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Voice'));
    await tester.pumpAndSettle();
    expect(find.textContaining('no on-device speech service'), findsOneWidget);
    await tester.tap(find.text('Show System Speech Option'));
    await tester.pumpAndSettle();
    expect(find.text('Use System Speech'), findsOneWidget);
    expect(listenRequests, 0);
  });

  testWidgets(
    'local chat uses the current Android service even after storage load fails',
    (tester) async {
      const events = EventChannel('flux_ai/local');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      MockStreamHandlerEventSink? sink;
      messenger.setMockStreamHandler(
        events,
        MockStreamHandler.inline(
          onListen: (_, events) {
            sink = events;
            events.success({'type': 'ready'});
          },
        ),
      );
      addTearDown(() => messenger.setMockStreamHandler(events, null));
      var started = false;
      var stopRequested = false;
      final saves = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'readProviders':
            throw PlatformException(code: 'STORAGE');
          case 'history':
            return [];
          case 'localStatus':
            return {'ready': false};
          case 'startLocal':
            started = true;
            expect(sink, isNotNull);
            return null;
          case 'stopLocal':
            stopRequested = true;
            return null;
          case 'saveChat':
            saves.add((call.arguments as Map)['json'] as String);
            return null;
          default:
            return null;
        }
      });
      await tester.pumpWidget(const FluxApp());
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Hi');
      await tester.pump();
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(started, true);
      sink!.success({'type': 'delta', 'text': 'Local reply'});
      sink!.success({'type': 'done'});
      await tester.pumpAndSettle();
      expect(find.byTooltip('Stop'), findsNothing);
      expect(find.text('Local reply', findRichText: true), findsOneWidget);

      started = false;
      await tester.enterText(find.byType(TextField).last, 'Long answer');
      await tester.pump();
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();
      expect(started, true);
      sink!.success({'type': 'delta', 'text': 'Partial answer'});
      await tester.pump();
      expect(find.text('Partial answer'), findsOneWidget);
      sink!.success({'type': 'delta', 'text': ' stays'});
      sink!.success({'type': 'delta', 'text': ' visible'});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 44));
      expect(find.text('Partial answer'), findsOneWidget);
      expect(find.text('Partial answer stays visible'), findsNothing);
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.text('Partial answer stays visible'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(tester.binding.transientCallbackCount, 0);
      await tester.tap(find.byTooltip('Stop'));
      await tester.pump();
      expect(stopRequested, true);
      sink!.success({'type': 'cancelled'});
      await tester.pumpAndSettle();
      expect(
        find.text('Partial answer stays visible', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Cancelled'), findsOneWidget);
      expect(saves, isEmpty);
      expect(find.text('Could not save chat locally.'), findsNothing);

      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save This Chat'));
      await tester.pumpAndSettle();
      expect(saves, hasLength(1));
      expect(saves.single, contains('Partial answer stays visible'));
      expect(find.text('Chat saved on this device.'), findsOneWidget);

      await tester.tap(find.byTooltip('Temporary chat'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      expect(find.text('Save This Chat'), findsNothing);
      expect(saves, hasLength(1));
    },
  );

  for (final dark in [false, true]) {
    testWidgets('quotes and inline code have readable contrast, dark=$dark', (
      tester,
    ) async {
      if (dark)
        tester.binding.platformDispatcher.platformBrightnessTestValue =
            Brightness.dark;
      addTearDown(
        tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'history')
              return [
                '{"id":"quote","title":"Quote check","updated":0,"messages":['
                    '{"role":"assistant","text":"> **Warning.** The *model* can reach the `max_tokens` limit."}]}',
              ];
            return null;
          });
      await tester.pumpWidget(const FluxApp());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quote check'));
      await tester.pumpAndSettle();
      final markdown = tester.widget<MarkdownBody>(find.byType(MarkdownBody));
      final style = markdown.styleSheet!;
      double contrast(Color a, Color b) {
        final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
        return x > y ? x / y : y / x;
      }

      expect(
        contrast(
          style.blockquote!.color!,
          (style.blockquoteDecoration as BoxDecoration).color!,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(style.code!.color!, style.code!.backgroundColor!),
        greaterThanOrEqualTo(4.5),
      );
      expect(style.strong!.fontWeight, FontWeight.bold);
      expect(style.em!.fontStyle, FontStyle.italic);
    });
  }

  testWidgets(
    'cloud follow-up consent is text-only and scoped to the destination',
    (tester) async {
      const provider =
          '{"id":"test","name":"Fixture","baseUrl":"https://gateway.invalid/v1",'
          '"protocol":"openai","models":["first-model","second-model"],"vision":true,'
          '"keys":[{"id":"key","label":"Fixture","suffix":"1234"}]}';
      var keyReads = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'readProviders') return '[$provider]';
            if (call.method == 'history') return [];
            if (call.method == 'readKey') {
              keyReads++;
              return null;
            }
            if (call.method == 'pickAttachment')
              return {
                'name': 'screenshot.png',
                'mime': 'application/octet-stream',
                'bytes': Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]),
              };
            return null;
          });
      Future<void> choose(String current, String next) async {
        await tester.tap(find.text(current));
        await tester.pumpAndSettle();
        await tester.tap(find.text(next).last);
        await tester.pumpAndSettle();
      }

      Future<void> draft(String text) async {
        await tester.enterText(find.byType(TextField).last, text);
        await tester.pump();
        await tester.tap(find.byTooltip('Send'));
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(const FluxApp());
      await tester.pumpAndSettle();
      await choose('Qwen2.5 0.5B', 'first-model');
      await draft('first turn');
      expect(find.text('Send to cloud?'), findsOneWidget);
      expect(find.textContaining('and attachments will'), findsNothing);
      await tester.tap(find.text('Allow text-only follow-ups in this chat'));
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Send'),
        ),
      );
      await tester.pumpAndSettle();
      expect(keyReads, 1);
      await draft('text follow-up');
      expect(find.text('Send to cloud?'), findsNothing);
      expect(keyReads, 2);
      await tester.tap(find.byTooltip('Attach file'));
      await tester.pumpAndSettle();
      expect(find.text('screenshot.png'), findsOneWidget);
      await draft('with attachment');
      expect(find.textContaining('and attachments will'), findsOneWidget);
      expect(
        find.text('Allow text-only follow-ups in this chat'),
        findsNothing,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('New chat'));
      await tester.pumpAndSettle();
      await choose('first-model', 'second-model');
      await draft('new destination');
      expect(find.text('Send to cloud?'), findsOneWidget);
      expect(find.textContaining('and attachments will'), findsNothing);
      expect(keyReads, 2);
    },
  );
}
