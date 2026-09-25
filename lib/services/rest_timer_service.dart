import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Rest countdown between sets. A local notification fires when the rest ends,
/// so it also works with the phone locked or the app in the background.
class RestTimerService extends ChangeNotifier {
  static final instance = RestTimerService();
  static const _notificationId = 424242;

  final _notifications = FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  bool _permissionAsked = false;
  Timer? _ticker;
  DateTime? _endsAt;
  String? label;
  int total = 0;

  /// Seconds left, or 0 when no rest is running.
  int get remaining {
    final end = _endsAt;
    if (end == null) return 0;
    final left = end.difference(DateTime.now()).inMilliseconds;
    return left <= 0 ? 0 : (left / 1000).ceil();
  }

  bool get running => remaining > 0;

  /// When the current rest ends, or null when not resting.
  DateTime? get endsAt => running ? _endsAt : null;

  Future<void> start(int seconds, {required String exercise}) async {
    if (seconds <= 0) return;
    _endsAt = DateTime.now().add(Duration(seconds: seconds));
    total = seconds;
    label = exercise;
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!running) {
        _ticker?.cancel();
        _endsAt = null;
      }
      notifyListeners();
    });
    notifyListeners();
    await _schedule(seconds, exercise);
  }

  void add(int seconds) {
    final end = _endsAt;
    if (end == null) return;
    _endsAt = end.add(Duration(seconds: seconds));
    total += seconds;
    notifyListeners();
    unawaited(_schedule(remaining, label ?? ''));
  }

  Future<void> skip() async {
    _ticker?.cancel();
    _endsAt = null;
    notifyListeners();
    if (_initialized) await _notifications.cancel(_notificationId);
  }

  Future<void> _schedule(int seconds, String exercise) async {
    if (kIsWeb) return;
    try {
      if (!_initialized) {
        await _notifications.initialize(const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ));
        tz_data.initializeTimeZones();
        final zone = await FlutterTimezone.getLocalTimezone();
        tz.setLocalLocation(tz.getLocation(zone.identifier));
        _initialized = true;
      }
      if (!_permissionAsked) {
        _permissionAsked = true;
        await _notifications
            .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin>()
            ?.requestPermissions(alert: true, sound: true);
        await _notifications
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission();
      }
      await _notifications.cancel(_notificationId);
      await _notifications.zonedSchedule(
        _notificationId,
        'Descanso terminado',
        exercise.isEmpty
            ? 'A por la siguiente serie.'
            : 'Siguiente serie: $exercise',
        tz.TZDateTime.now(tz.local).add(Duration(seconds: seconds)),
        const NotificationDetails(
          android: AndroidNotificationDetails('rest_timer', 'Descanso',
              channelDescription: 'Aviso al terminar el descanso entre series',
              importance: Importance.high,
              priority: Priority.high),
          iOS: DarwinNotificationDetails(
              presentSound: true,
              interruptionLevel: InterruptionLevel.timeSensitive),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    } catch (e) {
      // The on-screen countdown still works without notification permission.
      debugPrint('Rest notification not scheduled: $e');
    }
  }
}
