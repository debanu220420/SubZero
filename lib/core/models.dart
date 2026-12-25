import 'dart:convert';
import 'dart:typed_data';

import 'transport.dart';

String newId() => DateTime.now().microsecondsSinceEpoch.toString();

enum Protocol {
  openai,
  anthropic,
  gemini,
  responses;

  String get displayName => switch (this) {
    openai => 'OpenAI Chat Completions',
    responses => 'OpenAI Responses',
    anthropic => 'Anthropic',
    gemini => 'Gemini',
  };

  bool get openAiFamily => this == openai || this == responses;
}

enum Effort {
  off,
  low,
  medium,
  high,
  veryHigh,
  max;

  String get label => switch (this) {
    off => 'Off',
    low => 'Low',
    medium => 'Medium',
    high => 'High',
    veryHigh => 'Very High',
    max => 'Max',
  };

  static const regulatorLevels = [low, medium, high, veryHigh, max];
}

class KeyRef {
  KeyRef({
    required this.id,
    required this.label,
    required this.suffix,
    this.enabled = true,
    this.origin,
  });
  final String id, label, suffix;
  final String? origin;

  KeyRef bindTo(String gatewayOrigin) => origin != null
      ? this
      : KeyRef(
          id: id,
          label: label,
          suffix: suffix,
          enabled: enabled,
          origin: gatewayOrigin,
        );
  bool enabled;
  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'suffix': suffix,
    if (origin != null) 'origin': origin,
    'enabled': enabled,
  };
  factory KeyRef.fromJson(Map<String, dynamic> v) => KeyRef(
    id: v['id'],
    label: v['label'],
    suffix: v['suffix'],
    origin: v['origin'],
    enabled: v['enabled'] ?? true,
  );
}

class Provider {
  Provider({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.protocol,
    required this.models,
    required this.keys,
    this.vision = false,
    this.realtimeModel = '',
    this.pdf = false,
    this.effort = false,
    this.enabled = true,
    this.independentQuotas = false,
    this.strategy = 'round_robin',
  });
  final String id, name, baseUrl;
  final Protocol protocol;
  final List<String> models;
  final List<KeyRef> keys;
  final String realtimeModel;
  final bool pdf;
  final bool vision, effort, enabled, independentQuotas;
  final String strategy;
  Uri get base => validateGateway(baseUrl);
  bool matchesKey(KeyRef key) =>
      key.origin == null || key.origin == base.origin;
  Iterable<KeyRef> get enabledKeys =>
      keys.where((key) => key.enabled && matchesKey(key));
  bool usesNimThinking(String model) =>
      protocol == Protocol.openai &&
      base.origin == 'https://integrate.api.nvidia.com' &&
      model == 'nvidia/nemotron-3.5-lightning-30b-a3b';
  bool supportsImages(String model) => vision && !usesNimThinking(model);
  bool supportsEffort(String model) =>
      usesNimThinking(model) || effort && protocol.openAiFamily;
  List<Effort> effortLevels(String model) {
    if (usesNimThinking(model)) return Effort.regulatorLevels;
    if (supportsEffort(model))
      return const [Effort.low, Effort.medium, Effort.high];
    return const [];
  }

  bool acceptsEffort(String model, Effort? level) =>
      level == null ||
      (level == Effort.off && usesNimThinking(model)) ||
      effortLevels(model).contains(level);
  Uri endpoint(String path) =>
      base.replace(path: '${base.path.replaceFirst(RegExp(r"/+$"), "")}/$path');
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'baseUrl': baseUrl,
    'protocol': protocol.name,
    'models': models,
    'keys': keys.map((k) => k.toJson()).toList(),
    'vision': vision,
    'pdf': pdf,
    'realtimeModel': realtimeModel,
    'effort': effort,
    'enabled': enabled,
    'independentQuotas': independentQuotas,
    'strategy': strategy,
  };
  factory Provider.fromJson(Map<String, dynamic> v) => Provider(
    id: v['id'],
    name: v['name'],
    baseUrl: v['baseUrl'],
    protocol: Protocol.values.byName(v['protocol']),
    models: List<String>.from(v['models']),
    keys: (v['keys'] as List)
        .map((k) => KeyRef.fromJson(Map<String, dynamic>.from(k)))
        .toList(),
    pdf: v['pdf'] ?? false,
    realtimeModel: v['realtimeModel'] ?? '',
    vision: v['vision'] ?? false,
    effort: v['effort'] ?? false,
    enabled: v['enabled'] ?? true,
    independentQuotas: v['independentQuotas'] ?? false,
    strategy: v['strategy'] ?? 'round_robin',
  );
}

Uri validateGateway(String input) {
  final uri = parseHttpsEndpoint(input);
  if (uri == null) {
    throw const FormatException(
      'Enter an HTTPS base URL without credentials, query or fragment.',
    );
  }
  return uri;
}

class Selection {
  const Selection(this.providerId, this.model);
  static const local = Selection('local', 'Qwen2.5 0.5B');
  final String providerId, model;
  bool get isLocal => providerId == 'local';
}

class Attachment {
  Attachment(this.name, this.mime, this.bytes);

  factory Attachment.fromPicker(String name, String mime, Uint8List bytes) {
    bool starts(List<int> signature) =>
        bytes.length >= signature.length &&
        List.generate(
          signature.length,
          (i) => bytes[i] == signature[i],
        ).every((match) => match);
    final detected = switch (true) {
      _ when starts([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]) =>
        'image/png',
      _ when starts([0xff, 0xd8, 0xff]) => 'image/jpeg',
      _ when starts([0x47, 0x49, 0x46, 0x38]) => 'image/gif',
      _
          when starts([0x52, 0x49, 0x46, 0x46]) &&
              bytes.length >= 12 &&
              String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP' =>
        'image/webp',
      _ when starts([0x25, 0x50, 0x44, 0x46, 0x2d]) => 'application/pdf',
      _ => null,
    };
    return Attachment(
      name,
      detected ?? mime.split(';').first.trim().toLowerCase(),
      bytes,
    );
  }
  final String name, mime;
  final Uint8List bytes;
  bool get isImage => const [
    'image/png',
    'image/jpeg',
    'image/webp',
    'image/gif',
  ].contains(mime);
  bool get isPdf =>
      mime == 'application/pdf' &&
      bytes.length >= 5 &&
      String.fromCharCodes(bytes.take(5)) == '%PDF-';
  bool get isText =>
      !isImage &&
      mime != 'application/pdf' &&
      (mime.startsWith('text/') ||
          const ['application/json', 'application/xml'].contains(mime) ||
          RegExp(
            r'\.(txt|md|csv|json|xml|log|py|dart|js|kt|rs|html)$',
            caseSensitive: false,
          ).hasMatch(name));
  String text() => utf8.decode(bytes, allowMalformed: true);
}

class Message {
  Message(
    this.role,
    this.text, {
    this.attachments = const [],
    this.attachmentNames = const [],
    this.status = 'complete',
    this.source,
    this.elapsedMs,
    this.inputTokens,
    this.outputTokens,
  });
  final String role;
  String text, status;
  String? source;
  int? elapsedMs, inputTokens, outputTokens;
  final List<Attachment> attachments;
  final List<String> attachmentNames;
  Map<String, dynamic> toJson() => {
    'role': role,
    'text': text,
    'status': status,
    if (source != null) 'source': source,
    if (elapsedMs != null) 'elapsedMs': elapsedMs,
    if (inputTokens != null) 'inputTokens': inputTokens,
    if (outputTokens != null) 'outputTokens': outputTokens,
    'attachments': [...attachmentNames, ...attachments.map((a) => a.name)],
  };
  factory Message.fromJson(Map<String, dynamic> v) => Message(
    v['role'],
    v['text'],
    source: v['source'],
    elapsedMs: v['elapsedMs'],
    inputTokens: v['inputTokens'],
    outputTokens: v['outputTokens'],
    status: v['status'] == 'streaming'
        ? 'interrupted'
        : v['status'] ?? 'complete',
    attachmentNames: List<String>.from(v['attachments'] ?? []),
  );
}

class Conversation {
  Conversation({
    required this.id,
    required this.messages,
    required this.updated,
    this.title = 'New chat',
  });
  factory Conversation.fresh() => Conversation(
    id: newId(),
    messages: [],
    updated: DateTime.now().millisecondsSinceEpoch,
  );
  final String id;
  final List<Message> messages;
  int updated;
  String title;
  Map<String, dynamic> toJson() => {
    'id': id,
    'messages': messages.map((m) => m.toJson()).toList(),
    'updated': updated,
    'title': title,
  };
  factory Conversation.fromJson(Map<String, dynamic> v) => Conversation(
    id: v['id'],
    title: v['title'],
    updated: v['updated'],
    messages: (v['messages'] as List)
        .map((m) => Message.fromJson(Map<String, dynamic>.from(m)))
        .toList(),
  );
}

class GenerationOptions {
  const GenerationOptions({
    this.effort,
    this.temperature = 0.7,
    this.maxTokens = 512,
    this.system = '',
  });
  final Effort? effort;
  final double temperature;
  final int maxTokens;
  final String system;
}
