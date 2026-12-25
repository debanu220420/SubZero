import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'models.dart';
import 'platform.dart';
import 'routing.dart';
import 'transport.dart';

class GenerationError implements Exception {
  const GenerationError(this.message);
  final String message;
  @override
  String toString() => message;
}

class Cancelled implements Exception {
  const Cancelled();
}

class _HttpFailure implements Exception {
  const _HttpFailure(this.status, this.retryAfter);
  final int status;
  final int? retryAfter;
}

class SseDecoder {
  static Stream<String> events(Stream<List<int>> bytes) async* {
    final pending = <String>[];
    int size = 0;
    await for (final line
        in bytes.transform(utf8.decoder).transform(const LineSplitter())) {
      if (line.isEmpty) {
        if (pending.isNotEmpty) {
          yield pending.join('\n');
          pending.clear();
          size = 0;
        }
      } else if (line.startsWith('data:')) {
        final value = line.substring(5).replaceFirst(RegExp(r'^ '), '');
        size += value.length;
        if (size > 1048576)
          throw const GenerationError(
            'Provider event exceeds the safety limit.',
          );
        pending.add(value);
      }
    }
    if (pending.isNotEmpty) yield pending.join('\n');
  }
}

class Engine {
  Engine(this.native, this.router);
  final NativePlatform native;
  final Router router;
  HttpClient _client = _makeClient();
  bool _cancelled = false;
  static HttpClient _makeClient() => secureHttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..idleTimeout = const Duration(seconds: 20)
    ..maxConnectionsPerHost = 2;
  void cancel() {
    _cancelled = true;
    _client.close(force: true);
    _client = _makeClient();
  }

  void dispose() => _client.close(force: true);
  void _check() {
    if (_cancelled) throw const Cancelled();
  }

  static List<Map<String, dynamic>> _messageParts(
    Message m,
    Protocol protocol,
  ) {
    final text = StringBuffer(m.text);
    for (final a in m.attachments.where((a) => a.isText)) {
      text.write(
        '\n\n[Attached document: ${a.name}]\n${a.text()}\n[End attached document]',
      );
    }
    final result = <Map<String, dynamic>>[];
    if (text.isNotEmpty) {
      result.add(
        protocol == Protocol.gemini
            ? {'text': text.toString()}
            : {'type': 'text', 'text': text.toString()},
      );
    }
    if (protocol == Protocol.responses) {
      if (result.isNotEmpty)
        result.first['type'] = m.role == 'assistant'
            ? 'output_text'
            : 'input_text';
      for (final a in m.attachments.where((a) => a.isPdf)) {
        result.add({
          'type': 'input_file',
          'filename': a.name,
          'file_data': 'data:application/pdf;base64,${base64Encode(a.bytes)}',
        });
      }
    }
    for (final a in m.attachments.where((a) => a.isImage)) {
      final encoded = base64Encode(a.bytes);
      result.add(switch (protocol) {
        Protocol.responses => {
          'type': 'input_image',
          'image_url': 'data:${a.mime};base64,$encoded',
        },
        Protocol.openai => {
          'type': 'image_url',
          'image_url': {'url': 'data:${a.mime};base64,$encoded'},
        },
        Protocol.anthropic => {
          'type': 'image',
          'source': {'type': 'base64', 'media_type': a.mime, 'data': encoded},
        },
        Protocol.gemini => {
          'inline_data': {'mime_type': a.mime, 'data': encoded},
        },
      });
    }
    return result;
  }

  static Map<String, dynamic> buildBody(
    Provider p,
    String model,
    List<Message> messages,
    GenerationOptions o,
  ) {
    final usable = messages
        .where((m) => m.text.isNotEmpty || m.attachments.isNotEmpty)
        .toList();
    if (usable.any(
      (m) => m.attachments.any(
        (a) =>
            !a.isText &&
            !a.isImage &&
            !(a.isPdf && p.pdf && p.protocol == Protocol.responses),
      ),
    ))
      throw const GenerationError('Unsupported attachment type.');
    if (!p.supportsImages(model) &&
        usable.any((m) => m.attachments.any((a) => a.isImage)))
      throw const GenerationError('This model is not configured for images.');
    final nim = p.usesNimThinking(model);
    if (!p.acceptsEffort(model, o.effort)) {
      throw const GenerationError(
        'Effort is not supported by this configuration.',
      );
    }
    final thinking = nim && o.effort != null && o.effort != Effort.off;
    final reserve = switch (o.effort) {
      Effort.low => o.maxTokens ~/ 8,
      Effort.medium => o.maxTokens ~/ 4,
      Effort.high => o.maxTokens ~/ 2,
      Effort.veryHigh => o.maxTokens * 5 ~/ 8,
      Effort.max => o.maxTokens * 3 ~/ 4,
      _ => 0,
    };
    List<Map<String, dynamic>> content() => [
      for (final m in usable)
        {
          'role': p.protocol == Protocol.gemini && m.role == 'assistant'
              ? 'model'
              : m.role,
          if (p.protocol == Protocol.gemini)
            'parts': _messageParts(m, p.protocol)
          else
            'content': p.protocol == Protocol.responses && m.role == 'assistant'
                ? m.text
                : _messageParts(m, p.protocol),
        },
    ];
    return switch (p.protocol) {
      Protocol.responses => {
        'model': model,
        'stream': true,
        'store': false,
        'input': content(),
        'max_output_tokens': o.maxTokens,
        if (o.system.isNotEmpty) 'instructions': o.system,
        if (!p.effort) 'temperature': o.temperature,
        if (o.effort != null) 'reasoning': {'effort': o.effort!.name},
      },
      Protocol.openai => {
        'model': model,
        'stream': true,
        'messages': [
          if (o.system.isNotEmpty) {'role': 'system', 'content': o.system},
          ...content(),
        ],
        'max_tokens': o.maxTokens,
        if (nim || o.effort == null) 'temperature': o.temperature,
        if (nim) 'chat_template_kwargs': {'enable_thinking': thinking},
        if (thinking) 'reasoning_budget': reserve.clamp(1, o.maxTokens),
        if (!nim && o.effort != null) 'reasoning_effort': o.effort!.name,
      },
      Protocol.anthropic => {
        'model': model,
        'stream': true,
        'messages': content(),
        'max_tokens': o.maxTokens,
        'temperature': o.temperature,
        if (o.system.isNotEmpty) 'system': o.system,
      },
      Protocol.gemini => {
        'contents': content(),
        'generationConfig': {
          'temperature': o.temperature,
          'maxOutputTokens': o.maxTokens,
        },
        if (o.system.isNotEmpty)
          'systemInstruction': {
            'parts': [
              {'text': o.system},
            ],
          },
      },
    };
  }

  Uri _uri(Provider p, String model) => switch (p.protocol) {
    Protocol.responses => p.endpoint('responses'),
    Protocol.openai => p.endpoint('chat/completions'),
    Protocol.anthropic => p.endpoint('messages'),
    Protocol.gemini =>
      p
          .endpoint(
            'models/${Uri.encodeComponent(model)}:streamGenerateContent',
          )
          .replace(queryParameters: {'alt': 'sse'}),
  };
  void _headers(HttpClientRequest r, Provider p, String key) {
    r.followRedirects = false;
    r.headers.contentType = ContentType.json;
    r.headers.set(
      HttpHeaders.acceptHeader,
      'text/event-stream, application/json',
    );
    if (key.isEmpty) return;
    switch (p.protocol) {
      case Protocol.responses:
      case Protocol.openai:
        r.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
      case Protocol.anthropic:
        r.headers.set('x-api-key', key);
        r.headers.set('anthropic-version', '2023-06-01');
      case Protocol.gemini:
        r.headers.set('x-goog-api-key', key);
    }
  }

  static ({String text, bool done}) extract(
    Protocol protocol,
    Map<String, dynamic> event,
  ) {
    if (event['error'] != null || event['type'] == 'error')
      throw const GenerationError('The provider returned an error event.');
    switch (protocol) {
      case Protocol.responses:
        final type = event['type'];
        if (type == 'response.failed' ||
            type == 'response.incomplete' ||
            (type == null && event['status'] != 'completed')) {
          throw const GenerationError(
            'Response incomplete or failed. Partial text retained.',
          );
        }
        if (type == 'response.output_text.delta' ||
            type == 'response.refusal.delta') {
          return (text: event['delta'] as String, done: false);
        }
        if (type == null || type == 'response.completed') {
          final response = type == null ? event : event['response'];
          final text = StringBuffer();
          for (final item in response?['output'] as List? ?? []) {
            if (item['type'] != 'message') continue;
            for (final part in item['content'] as List? ?? []) {
              if (part['type'] == 'output_text')
                text.write(part['text'] as String);
              if (part['type'] == 'refusal')
                text.write(part['refusal'] as String);
            }
          }
          return (text: text.toString(), done: true);
        }
        return (text: '', done: false);
      case Protocol.openai:
        final choices = event['choices'] as List? ?? [];
        if (choices.isEmpty) return (text: '', done: false);
        final choice = choices.first as Map;
        final content =
            choice['delta']?['content'] ?? choice['message']?['content'];
        final text = switch (content) {
          String value => value,
          List parts =>
            parts
                .whereType<Map>()
                .where((part) => part['type'] == 'text')
                .map((part) => part['text'])
                .whereType<String>()
                .join(),
          _ => '',
        };
        return (text: text, done: choice['finish_reason'] != null);
      case Protocol.anthropic:
        final type = event['type'];
        return (
          text: type == 'message'
              ? (event['content'] as List)
                    .where((v) => v['type'] == 'text')
                    .map((v) => v['text'])
                    .join()
              : type == 'content_block_delta'
              ? (event['delta']?['text'] ?? '').toString()
              : '',
          done: type == 'message_stop' || type == 'message',
        );
      case Protocol.gemini:
        final candidates = event['candidates'] as List? ?? [];
        if (candidates.isEmpty) return (text: '', done: false);
        final c = candidates.first as Map;
        final parts = c['content']?['parts'] as List? ?? [];
        return (
          text: parts
              .where((p) => p['thought'] != true)
              .map((p) => p['text'] ?? '')
              .join(),
          done: c['finishReason'] != null,
        );
    }
  }

  // An empty key explicitly requests public discovery. Every call uses one key
  // and one destination and sends no chat content.
  Future<List<String>> discover(Provider p, String key) async {
    final client = secureHttpClient()
      ..connectionTimeout = const Duration(seconds: 8);
    try {
      Future<List<String>> fetch() async {
        final req = await client.getUrl(p.endpoint('models'));
        _headers(req, p, key);
        req.headers.set(HttpHeaders.acceptHeader, 'application/json');
        final response = await req.close();
        if (response.statusCode != 200) {
          final message = switch (response.statusCode) {
            401 || 403 =>
              key.isEmpty
                  ? 'This model-list endpoint requires an API key or permission.'
                  : 'The gateway rejected this API key or its permissions.',
            404 ||
            405 => 'The gateway does not offer a model list at this URL.',
            429 => 'The model-list endpoint is rate limited. Try again later.',
            >= 300 && < 400 =>
              'The gateway redirected model discovery. Check the base URL.',
            final status => 'Model discovery failed (HTTP $status).',
          };
          throw GenerationError(message);
        }
        final buffer = BytesBuilder();
        await for (final b in response) {
          if (buffer.length + b.length > 2097152) {
            throw const GenerationError('The model list is too large.');
          }
          buffer.add(b);
        }
        final data = jsonDecode(utf8.decode(buffer.takeBytes()));
        final list = data is Map ? data['data'] ?? data['models'] : null;
        if (list is! List) throw const FormatException();
        return [
          for (final value in list)
            if (value is Map && (value['id'] ?? value['name']) is String)
              ((value['id'] ?? value['name']) as String).trim().replaceFirst(
                RegExp(r'^models/'),
                '',
              ),
        ].where((id) => id.isNotEmpty).toSet().toList();
      }

      return await fetch().timeout(const Duration(seconds: 15));
    } on HandshakeException {
      throw const GenerationError(
        'Could not verify the gateway TLS certificate.',
      );
    } on SocketException {
      throw const GenerationError(
        'Could not reach the gateway. Check the HTTPS URL and connection.',
      );
    } on TimeoutException {
      throw const GenerationError('The gateway did not respond in time.');
    } on FormatException {
      throw const GenerationError(
        'The gateway returned an invalid model list.',
      );
    } on HttpException {
      throw const GenerationError(
        'The gateway closed the model-list connection.',
      );
    } finally {
      client.close(force: true);
    }
  }

  static String? _finishReason(Protocol protocol, Map<String, dynamic> data) {
    final reason = switch (protocol) {
      Protocol.openai =>
        (data['choices'] as List?)?.firstOrNull?['finish_reason'],
      Protocol.anthropic =>
        data['delta']?['stop_reason'] ?? data['stop_reason'],
      Protocol.gemini =>
        (data['candidates'] as List?)?.firstOrNull?['finishReason'],
      Protocol.responses =>
        data['response']?['incomplete_details']?['reason'] ??
            data['incomplete_details']?['reason'],
    };
    return reason is String ? reason.toLowerCase() : null;
  }

  static String _emptyAnswer(String? reason) => switch (reason) {
    'length' || 'max_tokens' || 'max_output_tokens' => 'The provider reached its token limit before returning an answer. Try lower reasoning effort or a larger output limit.',
    'content_filter' ||
    'safety' ||
    'blocked' => 'The provider stopped because of a content filter.',
    'tool_calls' || 'tool_use' || 'function_call' =>
      'The provider requested a tool instead of returning a text answer.',
    'stop' || 'end_turn' || 'stop_sequence' =>
      'The provider stopped before returning any visible text.',
    _ => 'The provider completed without visible text.',
  };

  Future<void> generate(
    Provider p,
    String model,
    List<Message> messages,
    GenerationOptions o, {
    required void Function(String) onDelta,
    required void Function(KeyRef) onRoute,
    void Function(int?, int?)? onUsage,
  }) async {
    _cancelled = false;
    if (!p.enabled || !p.models.contains(model))
      throw const GenerationError('Select an enabled provider and model.');
    final body = utf8.encode(jsonEncode(buildBody(p, model, messages, o)));
    if (body.length > 12 * 1024 * 1024)
      throw const GenerationError(
        'Request exceeds 12 MiB. Remove attachments or start a new chat.',
      );
    final tried = <String>{};
    for (var attempt = 0; attempt < 3; attempt++) {
      _check();
      final eligible = router.rank(p, tried);
      if (eligible.isEmpty)
        throw const GenerationError(
          'No eligible API keys. Add a key or wait for cooldown.',
        );
      final ref = eligible.first;
      tried.add(ref.id);
      final key = await native.readKey(ref.id);
      _check();
      if (key == null || key.isEmpty) continue;
      router.start(ref.id);
      onRoute(ref);
      int? status, retryAfter;
      bool success = false, emitted = false;
      try {
        final request = await _client.postUrl(_uri(p, model));
        _check();
        _headers(request, p, key);
        request.add(body);
        final response = await request.close().timeout(
          const Duration(seconds: 60),
        );
        if (response.statusCode < 200 || response.statusCode >= 300) {
          status = response.statusCode;
          retryAfter = int.tryParse(
            response.headers.value('retry-after') ?? '',
          );
          // Never follow a redirect or echo an upstream error that may contain secrets.
          unawaited(
            response
                .timeout(const Duration(seconds: 10))
                .drain<void>()
                .catchError((_) {}),
          );
          throw _HttpFailure(status, retryAfter);
        }
        void usage(Map<String, dynamic> event) {
          if (onUsage == null) return;
          final counts = switch (p.protocol) {
            Protocol.responses => (event['response'] ?? event)['usage'],
            Protocol.anthropic => (event['message'] ?? event)['usage'],
            Protocol.gemini => event['usageMetadata'],
            Protocol.openai => event['usage'],
          };
          if (counts is! Map) return;
          final input =
              counts['input_tokens'] ??
              counts['prompt_tokens'] ??
              counts['promptTokenCount'];
          final output =
              counts['output_tokens'] ??
              counts['completion_tokens'] ??
              counts['candidatesTokenCount'];
          onUsage(
            input is int && input >= 0 ? input : null,
            output is int && output >= 0 ? output : null,
          );
        }

        var done = false;
        var visible = false;
        String? finishReason;
        var outputLength = 0;
        if (response.headers.contentType?.mimeType == 'application/json') {
          final chunks = StringBuffer();
          await for (final text
              in response
                  .transform(utf8.decoder)
                  .timeout(const Duration(seconds: 60))) {
            _check();
            chunks.write(text);
            if (chunks.length > 2097152)
              throw const GenerationError('Response too large.');
          }
          final data = Map<String, dynamic>.from(jsonDecode(chunks.toString()));
          finishReason = _finishReason(p.protocol, data) ?? finishReason;
          final e = extract(p.protocol, data);
          usage(data);
          if (e.text.isNotEmpty) {
            visible = visible || e.text.trim().isNotEmpty;
            onDelta(e.text);
            emitted = true;
          }
          done = true;
        } else {
          await for (final raw in SseDecoder.events(
            response.timeout(const Duration(seconds: 60)),
          )) {
            _check();
            if (raw == '[DONE]') {
              if (p.protocol == Protocol.responses) break;
              done = true;
              break;
            }
            final data = Map<String, dynamic>.from(jsonDecode(raw));
            finishReason = _finishReason(p.protocol, data) ?? finishReason;
            final e = extract(p.protocol, data);
            usage(data);
            if (e.text.isNotEmpty &&
                !(e.done && emitted && p.protocol == Protocol.responses)) {
              outputLength += e.text.length;
              if (outputLength > 262144)
                throw const GenerationError('Output safety limit reached.');
              emitted = true;
              visible = visible || e.text.trim().isNotEmpty;
              onDelta(e.text);
            }
            if (e.done) {
              done = true;
              if (p.protocol == Protocol.responses) break;
            }
          }
        }
        _check();
        if (!done)
          throw const GenerationError(
            'Stream closed before completion. Partial response retained.',
          );
        if (!visible) throw GenerationError(_emptyAnswer(finishReason));
        success = true;
        return;
      } on _HttpFailure catch (e) {
        if (e.status == 429 && !p.independentQuotas) {
          final until = DateTime.now().add(
            Duration(seconds: (e.retryAfter ?? 60).clamp(1, 3600)),
          );
          for (final ref in p.enabledKeys) {
            router.of(ref.id).cooldown = until;
          }
        }
        if (!emitted &&
            (e.status == 401 ||
                e.status == 403 ||
                (e.status == 429 && p.independentQuotas)) &&
            attempt < 2) {
          continue;
        }
        throw GenerationError(
          'Provider HTTP ${e.status}. Check your configuration or quota.',
        );
      } on Cancelled {
        rethrow;
      } on GenerationError {
        rethrow;
      } on HandshakeException {
        _check();
        throw const GenerationError(
          'A verified TLS connection to the provider could not be established.',
        );
      } catch (_) {
        _check();
        throw const GenerationError(
          'Connection interrupted or invalid provider response. No automatic paid request replay.',
        );
      } finally {
        router.end(
          ref.id,
          status: status,
          retryAfter: retryAfter,
          success: success,
        );
      }
    }
    throw const GenerationError('No usable credential after three attempts.');
  }
}
