import 'dart:convert';

import 'package:flutter/services.dart';

import 'models.dart';

class NativePlatform {
  static const _channel = MethodChannel('flux_ai/native');
  static const _localChannel = EventChannel('flux_ai/local');
  Future<dynamic> call(String method, [Object? args]) =>
      _channel.invokeMethod(method, args);
  Future<List<Provider>> providers() async {
    final content = await call('readProviders') as String? ?? '[]';
    return (jsonDecode(content) as List)
        .map((v) => Provider.fromJson(Map<String, dynamic>.from(v)))
        .toList();
  }

  Future<void> saveProviders(List<Provider> v) async =>
      call('writeProviders', jsonEncode(v.map((p) => p.toJson()).toList()));
  Future<void> saveKey(String id, String key) async =>
      call('saveKey', {'id': id, 'value': key});
  Future<String?> readKey(String id) async =>
      await call('readKey', id) as String?;
  Future<void> deleteKey(String id) async => call('deleteKey', id);
  Future<List<Conversation>> history() async {
    final raw = await call('history') as List? ?? [];
    return raw
        .map(
          (v) => Conversation.fromJson(
            Map<String, dynamic>.from(jsonDecode(v as String)),
          ),
        )
        .toList();
  }

  Future<void> saveChat(Conversation c) async => call('saveChat', {
    'id': c.id,
    'updated': c.updated,
    'json': jsonEncode(c.toJson()),
  });
  Future<void> deleteChat(String id) async => call('deleteChat', id);
  Future<void> clearHistory() async => call('clearHistory');
  Future<Attachment?> pickAttachment() async {
    final v = await call('pickAttachment') as Map?;
    if (v == null) return null;
    return Attachment.fromPicker(v['name'], v['mime'], v['bytes']);
  }

  Future<Map<Object?, Object?>> voiceStatus() async =>
      await call('voiceStatus') as Map<Object?, Object?>;
  Future<void> finishVoice() async => call('finishVoice');
  Future<String?> listen({required bool offline}) async =>
      await call('listen', {'offline': offline}) as String?;
  Future<void> stopVoice() async => call('stopVoice');
  Future<void> speak(String text, {bool offline = true}) async =>
      call('speak', {'text': text, 'offline': offline});
  Future<Map> localStatus() async => await call('localStatus') as Map;
  Stream<dynamic> localEvents() => _localChannel.receiveBroadcastStream();
  Future<void> startLocal(String prompt, GenerationOptions options) async =>
      call('startLocal', {
        'prompt': prompt,
        'maxTokens': options.maxTokens,
        'temperature': options.temperature,
      });
  Future<void> stopLocal() async => call('stopLocal');
}
