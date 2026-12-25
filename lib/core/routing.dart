import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'models.dart';

typedef _RankNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _FreeNative = Void Function(Pointer<Utf8>);

class KeyHealth {
  int lastUsed = 0, inFlight = 0, failures = 0;
  DateTime? cooldown;
  bool get cooling => cooldown?.isAfter(DateTime.now()) ?? false;
}

class Router {
  final Map<String, KeyHealth> health = {};
  int _clock = 0;
  DynamicLibrary? _library;
  Router() {
    if (Platform.isAndroid) {
      try {
        _library = DynamicLibrary.open('libflux_router.so');
      } catch (_) {}
    }
  }
  bool get nativeReady => _library != null;
  KeyHealth of(String id) => health.putIfAbsent(id, KeyHealth.new);
  List<KeyRef> rank(Provider p, Set<String> excluded) {
    final keys = p.enabledKeys
        .where(
          (k) => k.enabled && !excluded.contains(k.id) && !of(k.id).cooling,
        )
        .toList();
    final lib = _library;
    if (lib != null) {
      final input = jsonEncode({
        'strategy': p.strategy,
        'candidates': [
          for (final k in keys)
            {
              'id': k.id,
              'enabled': true,
              'cooling': false,
              'priority': p.keys.indexOf(k),
              'last_used': of(k.id).lastUsed,
              'in_flight': of(k.id).inFlight,
              'failures': of(k.id).failures,
            },
        ],
      }).toNativeUtf8();
      Pointer<Utf8>? output;
      try {
        final rank = lib.lookupFunction<_RankNative, _RankNative>('flux_rank');
        output = rank(input);
        if (output.address != 0) {
          final ids = List<String>.from(jsonDecode(output.toDartString()));
          return ids.map((id) => keys.firstWhere((k) => k.id == id)).toList();
        }
      } finally {
        calloc.free(input);
        if (output != null && output.address != 0)
          lib.lookupFunction<_FreeNative, void Function(Pointer<Utf8>)>(
            'flux_free',
          )(output);
      }
    }
    keys.sort((a, b) {
      final x = of(a.id), y = of(b.id);
      int n = 0;
      if (p.strategy == 'smart') n = x.failures.compareTo(y.failures);
      if (n == 0 && (p.strategy == 'smart' || p.strategy == 'least_busy'))
        n = x.inFlight.compareTo(y.inFlight);
      if (n == 0 && (p.strategy == 'priority' || p.strategy == 'smart'))
        n = p.keys.indexOf(a).compareTo(p.keys.indexOf(b));
      if (n == 0) n = x.lastUsed.compareTo(y.lastUsed);
      return n == 0 ? a.id.compareTo(b.id) : n;
    });
    return keys;
  }

  void start(String id) {
    final h = of(id);
    h.lastUsed = ++_clock;
    h.inFlight++;
  }

  void end(String id, {int? status, int? retryAfter, bool success = false}) {
    final h = of(id);
    h.inFlight = (h.inFlight - 1).clamp(0, 10000);
    if (success) {
      h.failures = 0;
      return;
    }
    if (status != null) {
      h.failures++;
      if (status == 429 || status == 401 || status == 403) {
        h.cooldown = DateTime.now().add(
          Duration(
            seconds: status == 429 ? (retryAfter ?? 60).clamp(1, 3600) : 300,
          ),
        );
      }
    }
  }
}
