import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:subzero/core/engine.dart';
import 'package:subzero/core/models.dart';
import 'package:subzero/core/platform.dart';
import 'package:subzero/core/realtime.dart';
import 'package:subzero/core/reporting.dart';
import 'package:subzero/core/transport.dart';
import 'package:subzero/core/routing.dart';

Provider gateway({bool pdf = false}) => Provider(
  id: 'test',
  name: 'Test',
  baseUrl: 'https://gateway.invalid/custom/v1',
  protocol: Protocol.responses,
  models: ['text'],
  effort: true,
  vision: true,
  pdf: pdf,
  realtimeModel: 'voice',
  keys: [
    for (final id in ['a', 'b']) KeyRef(id: id, label: id, suffix: '0000'),
  ],
);

class Vault extends NativePlatform {
  @override
  Future<String?> readKey(String id) async => 'fixture-$id';
}

// Only the test client translates the configured URL to loopback.
class Fixture implements HttpClient {
  Fixture(this.port, this.client);
  final int port;
  final HttpClient client;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri uri) {
    expect(uri.origin, 'https://gateway.invalid');
    return client.openUrl(
      method,
      uri.replace(scheme: 'http', host: '127.0.0.1', port: port),
    );
  }

  @override
  Future<HttpClientRequest> getUrl(Uri uri) => openUrl('GET', uri);
  @override
  Future<HttpClientRequest> postUrl(Uri uri) => openUrl('POST', uri);
  @override
  void close({bool force = false}) => client.close(force: force);
  @override
  set connectionTimeout(Duration? d) => client.connectionTimeout = d;
  @override
  set idleTimeout(Duration d) => client.idleTimeout = d;
  @override
  set maxConnectionsPerHost(int? n) => client.maxConnectionsPerHost = n;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Future<void> fixture(
  Future<void> Function(HttpRequest) serve,
  Future<void> Function() test,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen(serve);
  final client = HttpClient();
  try {
    await HttpOverrides.runZoned(
      test,
      createHttpClient: (_) => Fixture(server.port, client),
    ).timeout(const Duration(seconds: 6));
  } finally {
    client.close(force: true);
    await server.close(force: true);
  }
}

void main() {
  test('an unauthenticated model-list test sends no key and accepts an empty catalog', () async {
    await fixture(
      (request) async {
        expect(request.method, 'GET');
        expect(request.uri.path, '/custom/v1/models');
        expect(request.headers.value('authorization'), isNull);
        expect(request.headers.value('x-api-key'), isNull);
        request.response.write('{"data":[]}');
        await request.response.close();
      },
      () async {
        final engine = Engine(Vault(), Router());
        try {
          expect(await engine.discover(gateway(), ''), isEmpty);
        } finally {
          engine.dispose();
        }
      },
    );
  });

  test('an empty OpenAI-style stream explains a thinking token limit without replay', () async {
    var requests = 0;
    await fixture(
      (request) async {
        requests++;
        await request.drain<void>();
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        request.response.write(
          'data: {"choices":[{"delta":{"reasoning_content":"internal"}}]}\n\n',
        );
        request.response.write(
          'data: {"choices":[{"delta":{},"finish_reason":"length"}]}\n\n',
        );
        request.response.write('data: [DONE]\n\n');
        await request.response.close();
      },
      () async {
        final engine = Engine(Vault(), Router());
        final p = Provider.fromJson(
          gateway().toJson()..['protocol'] = 'openai',
        );
        try {
          await expectLater(
            engine.generate(
              p,
              'text',
              [Message('user', 'hello')],
              const GenerationOptions(),
              onDelta: (_) => fail('Unexpected visible text'),
              onRoute: (_) {},
            ),
            throwsA(
              isA<GenerationError>().having(
                (e) => e.message,
                'message',
                contains('token limit'),
              ),
            ),
          );
          expect(requests, 1);
        } finally {
          engine.dispose();
        }
      },
    );
  });

  test(
    'production TLS client rejects an untrusted loopback certificate',
    () async {
      const password = 'fixture-only';
      final directory = await Directory.systemTemp.createTemp('flux-tls-');
      addTearDown(() => directory.delete(recursive: true));
      final file = '${directory.path}${Platform.pathSeparator}loopback.p12';
      final javaHome = Platform.environment['JAVA_HOME'];
      final executable = Platform.isWindows ? 'keytool.exe' : 'keytool';
      final separator = Platform.pathSeparator;
      final keytool = javaHome == null
          ? executable
          : '$javaHome${separator}bin$separator$executable';
      final certificate = await Process.run(keytool, [
        '-genkeypair',
        '-alias',
        'loopback',
        '-keyalg',
        'RSA',
        '-dname',
        'CN=localhost',
        '-ext',
        'SAN=ip:127.0.0.1',
        '-validity',
        '1',
        '-storetype',
        'PKCS12',
        '-keystore',
        file,
        '-storepass',
        password,
        '-noprompt',
      ]);
      expect(certificate.exitCode, 0, reason: '${certificate.stderr}');
      final tls = SecurityContext()
        ..useCertificateChain(file, password: password)
        ..usePrivateKey(file, password: password);
      final server = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        tls,
      );
      var requests = 0;
      server.listen((request) async {
        requests++;
        await request.response.close();
      }, onError: (_) {});
      final client = secureHttpClient();
      try {
        await expectLater(
          client.getUrl(Uri.parse('https://127.0.0.1:${server.port}/')),
          throwsA(isA<HandshakeException>()),
        );
        expect(requests, 0);
      } finally {
        client.close(force: true);
        await server.close(force: true);
      }
    },
  );

  for (final (protocol, path, auth, value) in [
    (Protocol.openai, 'chat/completions', 'authorization', 'Bearer fixture-a'),
    (Protocol.responses, 'responses', 'authorization', 'Bearer fixture-a'),
    (Protocol.anthropic, 'messages', 'x-api-key', 'fixture-a'),
    (
      Protocol.gemini,
      'models/text:streamGenerateContent',
      'x-goog-api-key',
      'fixture-a',
    ),
  ]) {
    test(
      '${protocol.name} sends auth only to the configured route and rejects redirects',
      () async {
        final original = gateway();
        final provider = Provider.fromJson(
          original.toJson()..['protocol'] = protocol.name,
        );
        var requests = 0;
        await fixture(
          (request) async {
            requests++;
            expect(request.method, 'POST');
            expect(request.uri.path, '/custom/v1/$path');
            expect(request.headers.value(auth), value);
            expect(
              request.uri.queryParameters.containsValue('fixture-a'),
              false,
            );
            if (protocol == Protocol.gemini)
              expect(request.uri.queryParameters['alt'], 'sse');
            await request.drain<void>();
            request.response.statusCode = 307;
            request.response.headers.set('location', '/forbidden');
            await request.response.close();
          },
          () async {
            final engine = Engine(Vault(), Router());
            try {
              await expectLater(
                engine.generate(
                  provider,
                  'text',
                  [Message('user', 'sample')],
                  const GenerationOptions(),
                  onDelta: (_) {},
                  onRoute: (_) {},
                ),
                throwsA(isA<GenerationError>()),
              );
              expect(requests, 1);
            } finally {
              engine.dispose();
            }
          },
        );
      },
    );
  }

  test(
    'model discovery authenticates the configured route and refuses redirects',
    () async {
      var requests = 0;
      await fixture(
        (request) async {
          requests++;
          expect(request.method, 'GET');
          expect(request.uri.path, '/custom/v1/models');
          expect(request.headers.value('authorization'), 'Bearer fixture');
          request.response.statusCode = 302;
          request.response.headers.set('location', '/other');
          await request.response.close();
        },
        () async {
          final engine = Engine(Vault(), Router());
          try {
            await expectLater(
              engine.discover(gateway(), 'fixture'),
              throwsA(isA<GenerationError>()),
            );
            expect(requests, 1);
          } finally {
            engine.dispose();
          }
        },
      );
    },
  );

  test('reporting validates the build endpoint before network access', () {
    for (final url in [
      '',
      'http://gateway.invalid/report',
      'https://key@gateway.invalid/report',
      'https://@gateway.invalid/report',
      'https://gateway.invalid/report?test',
      'https://gateway.invalid/report#',
    ]) {
      expect(Reporting(url).endpoint, isNull, reason: url);
    }
    expect(Reporting('https://gateway.invalid/report').endpoint, isNotNull);
  });

  for (final status in [204, 200, 302, 503]) {
    test(
      'report delivery with HTTP $status sends only the approved payload',
      () async {
        var requests = 0;
        await fixture(
          (request) async {
            requests++;
            expect(request.method, 'POST');
            expect(request.uri.path, '/moderation/report');
            expect(request.headers.value('authorization'), isNull);
            expect(request.headers.value('x-api-key'), isNull);
            expect(request.headers.contentType!.mimeType, 'application/json');
            final data = jsonDecode(await utf8.decoder.bind(request).join());
            expect(data, {'reason': 'privacy', 'excerpt': 'Reviewed text'});
            request.response.statusCode = status;
            if (status == 302)
              request.response.headers.set('location', '/other');
            await request.response.close();
          },
          () async {
            final reporting = Reporting(
              'https://gateway.invalid/moderation/report',
            );
            final sent = reporting.send(
              ReportReason.privacy,
              ' Reviewed text ',
            );
            if (status == 204) {
              await sent;
            } else {
              await expectLater(sent, throwsA(isA<HttpException>()));
            }
            expect(requests, 1);
          },
        );
      },
    );
  }

  test('Responses maps effort, history, instructions, PDF and images without persistence', () {
    final pdf = Attachment(
      'x.pdf',
      'application/pdf',
      Uint8List.fromList(utf8.encode('%PDF-1.7')),
    );
    final msg = [
      Message('assistant', 'prior'),
      Message(
        'user',
        'read',
        attachments: [pdf, Attachment('a.png', 'image/png', Uint8List(2))],
      ),
    ];
    const opts = GenerationOptions(system: 'brief', effort: Effort.medium);
    expect(
      () => Engine.buildBody(gateway(), 'text', msg, opts),
      throwsA(isA<GenerationError>()),
    );
    final body = Engine.buildBody(gateway(pdf: true), 'text', msg, opts);
    expect(body['store'], false);
    expect(body['instructions'], 'brief');
    expect(body['reasoning'], {'effort': 'medium'});
    expect(body.containsKey('temperature'), false);
    expect(body['input'][0]['content'], 'prior');
    expect(body['input'][1]['content'].map((dynamic v) => v['type']), [
      'input_text',
      'input_file',
      'input_image',
    ]);
    expect(
      jsonEncode(msg.last.toJson()),
      isNot(contains(base64Encode(pdf.bytes))),
    );
    expect(
      Attachment('fake.txt', 'application/pdf', Uint8List(6)).isText,
      false,
    );
  });
  test('legacy provider records default to disabled PDF and realtime', () {
    final json = gateway().toJson()
      ..remove('pdf')
      ..remove('realtimeModel');
    final old = Provider.fromJson(json);
    expect(old.pdf, false);
    expect(old.realtimeModel, isEmpty);
  });
  test('non-streaming responses, refusals and Anthropic content', () {
    expect(
      Engine.extract(Protocol.responses, {
        'status': 'completed',
        'output': [
          {
            'type': 'message',
            'content': [
              {'type': 'refusal', 'refusal': 'declined'},
            ],
          },
        ],
      }).text,
      'declined',
    );
    expect(
      Engine.extract(Protocol.anthropic, {
        'type': 'message',
        'content': [
          {'type': 'thinking', 'text': 'hidden'},
          {'type': 'text', 'text': 'yes'},
        ],
      }).text,
      'yes',
    );
  });
  for (final terminal in ['completed', 'failed', 'incomplete', 'missing']) {
    test('Responses SSE $terminal retains one delta and never replays', () async {
      int requests = 0;
      await fixture(
        (r) async {
          requests++;
          expect(r.uri.path, '/custom/v1/responses');
          expect(r.headers.value('authorization'), 'Bearer fixture-a');
          await r.drain<void>();
          r.response.headers.contentType = ContentType('text', 'event-stream');
          r.response.write(
            'data: {"type":"response.output_text.delta","delta":"hello"}\n\n',
          );
          if (terminal != 'missing')
            r.response.write(
              'data: {"type":"response.$terminal","response":{"usage":{"input_tokens":12,"output_tokens":3},"output":[{"type":"message","content":[{"type":"output_text","text":"hello"}]}]}}\n\n',
            );
          r.response.write('data: [DONE]\n\n');
          await r.response.close();
        },
        () async {
          final engine = Engine(Vault(), Router());
          final deltas = <String>[];
          final usage = <(int?, int?)>[];
          try {
            final future = engine.generate(
              gateway(),
              'text',
              [Message('user', 'test')],
              const GenerationOptions(),
              onDelta: deltas.add,
              onUsage: (input, output) => usage.add((input, output)),
              onRoute: (_) {},
            );
            if (terminal == 'completed') {
              await future;
            } else {
              await expectLater(future, throwsA(isA<GenerationError>()));
            }
            expect(deltas, ['hello']);
            expect(usage, terminal == 'completed' ? [(12, 3)] : []);
            expect(requests, 1);
          } finally {
            engine.dispose();
          }
        },
      );
    });
  }
  test(
    'Realtime exchanges key for session-only credential and streams PCM',
    () async {
      await fixture(
        (r) async {
          if (r.method == 'POST') {
            expect(r.uri.path, '/custom/v1/realtime/client_secrets');
            expect(r.headers.value('authorization'), 'Bearer fixture');
            final body = jsonDecode(await utf8.decoder.bind(r).join());
            expect(body['session']['audio']['input']['format']['rate'], 24000);
            r.response.write('{"value":"temporary"}');
            await r.response.close();
          } else {
            expect(r.uri.path, '/custom/v1/realtime');
            expect(r.uri.queryParameters['model'], 'voice');
            expect(r.headers.value('authorization'), 'Bearer temporary');
            final ws = await WebSocketTransformer.upgrade(r);
            final data = jsonDecode(await ws.first as String);
            expect(data['type'], 'input_audio_buffer.append');
            ws.add(
              '{"type":"response.output_audio.delta","response_id":"one","item_id":"reply","delta":"AAAAAA=="}',
            );
            await ws.close();
          }
        },
        () async {
          final live = Realtime(gateway());
          try {
            final socket = await live.connect('fixture');
            live.send({'type': 'input_audio_buffer.append', 'audio': 'AAA='});
            final event = jsonDecode(await socket.first as String);
            final turn = VoiceTurn()..begin('one');
            expect(turn.audio(event), hasLength(4));
            expect(turn.interrupt(100)!['item_id'], 'reply');
            expect(turn.audio(event), isNull);
          } finally {
            live.close();
          }
        },
      );
    },
  );
  test('upgrade never follows redirects', () async {
    int count = 0;
    await fixture(
      (r) async {
        count++;
        await r.drain<void>();
        if (r.method == 'POST') {
          r.response.write('{"value":"temporary"}');
        } else {
          r.response.statusCode = 302;
          r.response.headers.set('location', '/forbidden');
        }
        await r.response.close();
      },
      () async {
        final live = Realtime(gateway());
        try {
          await expectLater(
            live.connect('fixture'),
            throwsA(isA<WebSocketException>()),
          );
          expect(count, 2);
        } finally {
          live.close();
        }
      },
    );
  });
  test(
    'voice interruption truncates to played frames and bounds pending audio',
    () {
      final turn = VoiceTurn()..begin('a');
      Map event(int size) => {
        'response_id': 'a',
        'item_id': 'one',
        'delta': base64Encode(Uint8List(size)),
      };
      turn.audio(event(48000));
      expect(turn.interrupt(230)!['audio_end_ms'], 230);
      expect(turn.pending, 0);
      turn.begin('a');
      expect(() => turn.audio(event(1)), throwsFormatException);
      expect(() => turn.audio(event(48000 * 13)), throwsFormatException);
    },
  );
}
