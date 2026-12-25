import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:subzero/core/models.dart';
import 'package:subzero/core/engine.dart';
import 'package:subzero/core/routing.dart';

Provider provider({
  Protocol protocol = Protocol.openai,
  bool vision = false,
  bool effort = false,
  String strategy = 'round_robin',
}) => Provider(
  id: 'p',
  name: 'Gateway',
  baseUrl: 'https://example.com/v1/',
  protocol: protocol,
  models: ['model'],
  vision: vision,
  effort: effort,
  strategy: strategy,
  keys: List.generate(
    10,
    (i) => KeyRef(id: 'k$i', label: 'Key $i', suffix: '000$i'),
  ),
);
void main() {
  test(
    'NVIDIA Lightning maps Off, Low, Medium and High to bounded thinking',
    () {
      const model = 'nvidia/nemotron-3.5-lightning-30b-a3b';
      final p = Provider(
        id: 'nim',
        name: 'NVIDIA NIM',
        baseUrl: 'https://integrate.api.nvidia.com/v1',
        protocol: Protocol.openai,
        models: [model],
        keys: [],
      );
      expect(p.supportsEffort(model), true);
      expect(
        Provider.fromJson(p.toJson()..['vision'] = true).supportsImages(model),
        false,
      );
      for (final (effort, budget) in [
        (Effort.off, null),
        (Effort.low, 64),
        (Effort.medium, 128),
        (Effort.high, 256),
        (Effort.veryHigh, 320),
        (Effort.max, 384),
      ]) {
        final body = Engine.buildBody(p, model, [
          Message('user', 'hello'),
        ], GenerationOptions(effort: effort));
        expect(body['chat_template_kwargs'], {
          'enable_thinking': budget != null,
        });
        expect(body['reasoning_budget'], budget);
        expect(body.containsKey('reasoning_effort'), false);
      }
    },
  );

  test('picker recognizes a PNG with an unhelpful MIME type', () {
    final a = Attachment.fromPicker(
      'screenshot',
      'application/octet-stream',
      Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]),
    );
    expect(a.mime, 'image/png');
    expect(a.isImage, true);
  });

  test('valid gateway origin and paths', () {
    expect(
      provider().endpoint('chat/completions').toString(),
      'https://example.com/v1/chat/completions',
    );
    for (final input in [
      'http://example.com',
      'https://a:b@example.com',
      'https://',
      'https://example.com/?key=x',
      'https://example.com/#x',
    ]) {
      expect(() => validateGateway(input), throwsFormatException);
    }
  });
  test('metadata supports ten keys without storing key values', () {
    final p = Provider.fromJson(jsonDecode(jsonEncode(provider().toJson())));
    expect(p.keys.length, 10);
    expect(p.keys.first.toJson().containsKey('value'), false);
    expect(p.independentQuotas, false);
  });
  test('key rotation excludes cooldown and disabled keys', () {
    final p = provider();
    final r = Router();
    r.start('k0');
    r.end('k0', status: 429, retryAfter: 10);
    p.keys[1].enabled = false;
    expect(r.rank(p, {}).map((k) => k.id), isNot(contains('k0')));
    expect(r.rank(p, {}).map((k) => k.id), isNot(contains('k1')));
    final first = r.rank(p, {}).first.id;
    r.start(first);
    r.end(first, success: true);
    expect(r.rank(p, {}).first.id, isNot(first));
  });
  test('SSE parses split UTF8, events and done', () async {
    final bytes = utf8.encode(
      'data: {"text":"வணக்கம்"}\r\n\r\ndata: one\ndata: two\n\ndata: [DONE]\n\n',
    );
    final chunks = Stream<List<int>>.fromIterable(bytes.map((b) => [b]));
    final events = await SseDecoder.events(chunks).toList();
    expect(events, ['{"text":"வணக்கம்"}', 'one\ntwo', '[DONE]']);
  });
  test('OpenAI streaming event', () {
    final result = Engine.extract(Protocol.openai, {
      'choices': [
        {
          'delta': {'content': 'hello'},
          'finish_reason': null,
        },
      ],
    });
    expect(result.text, 'hello');
    expect(result.done, false);
    expect(
      Engine.extract(Protocol.openai, {
        'choices': [
          {'delta': {}, 'finish_reason': 'stop'},
        ],
      }).done,
      true,
    );
  });
  test('Anthropic and Gemini streaming event normalization', () {
    expect(
      Engine.extract(Protocol.anthropic, {
        'type': 'content_block_delta',
        'delta': {'text': 'hello'},
      }).text,
      'hello',
    );
    expect(
      Engine.extract(Protocol.anthropic, {'type': 'message_stop'}).done,
      true,
    );
    expect(
      Engine.extract(Protocol.gemini, {
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': 'hey'},
              ],
            },
            'finishReason': 'STOP',
          },
        ],
      }).text,
      'hey',
    );
  });
  test('effort is capability-gated', () {
    final msg = [Message('user', 'hello')];
    expect(
      () => Engine.buildBody(
        provider(),
        'model',
        msg,
        const GenerationOptions(effort: Effort.high),
      ),
      throwsA(isA<GenerationError>()),
    );
    expect(
      Engine.buildBody(
        provider(effort: true),
        'model',
        msg,
        const GenerationOptions(effort: Effort.high),
      )['reasoning_effort'],
      'high',
    );
  });
  test('text attachments are included; image support requires declaration', () {
    final txt = Attachment(
      'document.txt',
      'text/plain',
      Uint8List.fromList(utf8.encode('content')),
    );
    final body = Engine.buildBody(provider(), 'model', [
      Message('user', 'summarize', attachments: [txt]),
    ], const GenerationOptions());
    expect(jsonEncode(body), contains('content'));
    final img = Attachment('a.png', 'image/png', Uint8List.fromList([1, 2, 3]));
    expect(
      () => Engine.buildBody(provider(), 'model', [
        Message('user', 'image', attachments: [img]),
      ], const GenerationOptions()),
      throwsA(isA<GenerationError>()),
    );
  });
  test('history serialization omits raw attachments and restores interrupted state', () {
    final msg = Message(
      'user',
      'hello',
      attachments: [
        Attachment('test.txt', 'text/plain', Uint8List.fromList([1, 2, 3])),
      ],
    );
    expect(msg.toJson()['attachments'], ['test.txt']);
    expect(
      Message.fromJson({
        'role': 'assistant',
        'text': 'hello',
        'status': 'streaming',
      }).status,
      'interrupted',
    );
  });
}
