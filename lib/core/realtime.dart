import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'models.dart';
import 'transport.dart';

// WebSocket.connect uses HttpClient.openUrl for its upgrade. Never forward
// credentials to a redirect, including redirects within the same domain.
class _Upgrade implements HttpClient {
  _Upgrade(this.client, this.origin);
  final HttpClient client;
  final String origin;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    if (method != 'GET' || url.origin != origin) throw const FormatException();
    return (await client.openUrl(method, url))..followRedirects = false;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Realtime {
  Realtime(this.provider);
  final Provider provider;
  final _client = secureHttpClient()
    ..connectionTimeout = const Duration(seconds: 10);
  WebSocket? _socket;
  bool _closed = false;
  int? status;
  Uri get endpoint => provider
      .endpoint('realtime')
      .replace(
        scheme: 'wss',
        port: provider.base.port,
        queryParameters: {'model': provider.realtimeModel},
      );
  static const format = {'type': 'audio/pcm', 'rate': 24000};
  Map<String, dynamic> get session => {
    'type': 'realtime',
    'model': provider.realtimeModel,
    'output_modalities': ['audio'],
    'max_output_tokens': 1024,
    'audio': {
      'input': {
        'format': format,
        'turn_detection': {
          'type': 'server_vad',
          'interrupt_response': true,
          'create_response': true,
        },
      },
      'output': {'format': format},
    },
  };

  Future<WebSocket> connect(String key) async {
    if (!provider.enabled ||
        !provider.protocol.openAiFamily ||
        provider.realtimeModel.trim().isEmpty)
      throw const FormatException();
    final req = await _client.postUrl(
      provider.endpoint('realtime/client_secrets'),
    );
    req.followRedirects = false;
    req.headers.contentType = ContentType.json;
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
    req.add(
      utf8.encode(
        jsonEncode({
          'session': session,
          'expires_after': {'anchor': 'created_at', 'seconds': 60},
        }),
      ),
    );
    final reply = await req.close();
    status = reply.statusCode;
    if (status! < 200 || status! >= 300) throw const FormatException();
    final buf = BytesBuilder();
    await for (final chunk in reply) {
      if (buf.length + chunk.length > 65536) throw const FormatException();
      buf.add(chunk);
    }
    final secret = jsonDecode(utf8.decode(buf.takeBytes()))['value'] as String;
    if (secret.isEmpty || _closed) throw const FormatException();
    final ws = await WebSocket.connect(
      endpoint.toString(),
      customClient: _Upgrade(_client, provider.base.origin),
      headers: {HttpHeaders.authorizationHeader: 'Bearer $secret'},
      compression: CompressionOptions.compressionOff,
      maxPayloadLength: 1048576,
    );
    if (_closed) {
      await ws.close();
      throw const FormatException();
    }
    _socket = ws..pingInterval = const Duration(seconds: 15);
    return ws;
  }

  void send(Map<String, dynamic> data) => _socket?.add(jsonEncode(data));
  void close() {
    _closed = true;
    _socket?.close();
    _client.close(force: true);
  }
}

class VoiceTurn {
  String? response, item;
  bool generating = false;
  String transcript = '';
  int pending = 0, epoch = 0, sent = 0, start = 0;
  void begin(String id) {
    response = id;
    item = null;
    generating = true;
    transcript = '';
    start = sent;
  }

  bool accepts(Map e) => response != null && response == e['response_id'];
  Uint8List? audio(Map e) {
    if (!accepts(e)) return null;
    final bytes = base64Decode(e['delta'] as String);
    if (bytes.isEmpty ||
        bytes.length.isOdd ||
        pending + bytes.length > 48000 * 12)
      throw const FormatException();
    item = e['item_id'] as String;
    pending += bytes.length;
    sent += bytes.length;
    return bytes;
  }

  Map<String, dynamic>? interrupt(int playedMs) {
    final current = item;
    final elapsed = (playedMs - start ~/ 48).clamp(0, (sent - start) ~/ 48);
    epoch++;
    pending = sent = start = 0;
    generating = false;
    item = response = null;
    if (current == null) return null;
    return {
      'type': 'conversation.item.truncate',
      'item_id': current,
      'content_index': 0,
      'audio_end_ms': elapsed,
    };
  }
}
