import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A "set done" or "skip rest" event sent from the Apple Watch.
class WatchEvent {
  final String type, workoutId;
  final String? exerciseId, setId;
  final double? weight;
  final int? reps;
  const WatchEvent(
      {required this.type,
      required this.workoutId,
      this.exerciseId,
      this.setId,
      this.weight,
      this.reps});

  static WatchEvent? parse(Object? raw) {
    if (raw is! Map) return null;
    final type = raw['type'], workoutId = raw['workoutId'];
    if (type is! String || workoutId is! String) return null;
    final weight = raw['weight'], reps = raw['reps'];
    return WatchEvent(
        type: type,
        workoutId: workoutId,
        exerciseId: raw['exerciseId'] as String?,
        setId: raw['setId'] as String?,
        weight: weight is num ? weight.toDouble() : null,
        reps: reps is num ? reps.toInt() : null);
  }
}

/// Talks to the watch app through the iOS WatchConnectivity bridge. On other
/// platforms (and in tests) every call is a harmless no-op.
class WatchBridge {
  static final instance = WatchBridge();
  static const _channel = MethodChannel('liftcycle/watch');
  final _events = StreamController<WatchEvent>.broadcast();
  bool _listening = false;
  String? _last;

  Stream<WatchEvent> get events {
    if (!_listening) {
      _listening = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method != 'fromWatch') return;
        final event = WatchEvent.parse(call.arguments);
        if (event != null) _events.add(event);
      });
    }
    return _events.stream;
  }

  Future<void> publish(Map<String, Object?> state) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    final clean = _withoutNulls(state);
    final encoded = jsonEncode(clean);
    if (encoded == _last) return;
    _last = encoded;
    try {
      await _channel.invokeMethod('update', clean);
    } on MissingPluginException {
      // Older builds without the watch bridge.
    } catch (e) {
      debugPrint('Watch update failed: $e');
    }
  }

  Future<void> clear() => publish({'active': false});

  static Map<String, Object?> _withoutNulls(Map<String, Object?> value) => {
        for (final entry in value.entries)
          if (entry.value != null)
            entry.key: entry.value is Map<String, Object?>
                ? _withoutNulls(entry.value as Map<String, Object?>)
                : entry.value,
      };
}
