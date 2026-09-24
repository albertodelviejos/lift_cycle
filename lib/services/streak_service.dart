import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import 'package:lift_cycle/supabase/supabase_config.dart';

class StreakService extends ChangeNotifier {
  static final instance = StreakService();
  final _notifications = FlutterLocalNotificationsPlugin();
  String? _userId;
  int workoutStreak = 0;
  int mealStreak = 0;
  bool workoutReminder = false;
  bool mealReminder = false;
  bool _initialized = false;

  Future<void> _initialize() async {
    if (_initialized) return;
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );
    await _notifications.initialize(settings);
    tz_data.initializeTimeZones();
    final zone = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(zone.identifier));
    _initialized = true;
  }

  String _date(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

  int _streak(Set<String> days) {
    final today = DateTime.now();
    var cursor = DateTime(today.year, today.month, today.day);
    if (!days.contains(_date(cursor))) {
      cursor = cursor.subtract(const Duration(days: 1));
    }
    if (!days.contains(_date(cursor))) return 0;
    var count = 0;
    while (days.contains(_date(cursor))) {
      count++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return count;
  }

  Future<void> load(String userId) async {
    _userId = userId;
    final prefs = await SharedPreferences.getInstance();
    workoutReminder = prefs.getBool('reminder_workout:$userId') ?? false;
    mealReminder = prefs.getBool('reminder_meals:$userId') ?? false;
    notifyListeners();
    await refresh(userId);
  }

  Future<void> refresh(String userId) async {
    if (_userId != userId) return;
    try {
      final now = DateTime.now();
      final from = _date(now.subtract(const Duration(days: 400)));
      final workouts = await SupabaseConfig.client
          .from('workout_logs')
          .select('start_time')
          .eq('user_id', userId)
          .eq('is_completed', true)
          .gte('start_time', '${from}T00:00:00')
          .order('start_time', ascending: false);
      final meals = await SupabaseConfig.client
          .from('nutrition_entries')
          .select('date')
          .eq('user_id', userId)
          .gte('date', from)
          .order('date', ascending: false);
      final workoutDays = workouts.map((row) {
        final d = DateTime.parse(row['start_time'] as String).toLocal();
        return _date(d);
      }).toSet();
      final mealDays = meals.map((row) => row['date'] as String).toSet();
      workoutStreak = _streak(workoutDays);
      mealStreak = _streak(mealDays);
      await _schedule(workoutDays, mealDays);
      notifyListeners();
    } catch (e) {
      debugPrint('StreakService refresh failed: $e');
    }
  }

  Future<bool> setReminder(String userId,
      {required bool meals, required bool enabled}) async {
    if (kIsWeb && enabled) return false;
    if (enabled) await _initialize();
    if (enabled) {
      final ios = _notifications.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      final android = _notifications.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final granted = defaultTargetPlatform == TargetPlatform.iOS
          ? await ios?.requestPermissions(alert: true, sound: true) ?? false
          : defaultTargetPlatform == TargetPlatform.android
              ? await android?.requestNotificationsPermission() ?? false
              : true;
      if (!granted) return false;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(
        meals ? 'reminder_meals:$userId' : 'reminder_workout:$userId', enabled);
    if (meals) {
      mealReminder = enabled;
    } else {
      workoutReminder = enabled;
    }
    await refresh(userId);
    notifyListeners();
    return true;
  }

  Future<void> _schedule(Set<String> workoutDays, Set<String> mealDays) async {
    if (!_initialized && !workoutReminder && !mealReminder) return;
    await _initialize();
    final today = DateTime.now();
    final start = DateTime(today.year, today.month, today.day);
    // Reconcile reserved reminder IDs, including dates whose reminder was turned off.
    for (var offset = -2; offset <= 22; offset++) {
      final day = start.add(Duration(days: offset));
      final base =
          DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/
              Duration.millisecondsPerDay *
              2;
      await _notifications.cancel(base);
      await _notifications.cancel(base + 1);
    }
    if (!workoutReminder && !mealReminder) return;
    for (var offset = 0; offset < 21; offset++) {
      final day = start.add(Duration(days: offset));
      final key = _date(day);
      if (workoutReminder && !workoutDays.contains(key)) {
        final at = tz.TZDateTime(tz.local, day.year, day.month, day.day, 20);
        if (at.isAfter(tz.TZDateTime.now(tz.local))) {
          await _notifications.zonedSchedule(
            DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/
                Duration.millisecondsPerDay *
                2,
            '¿Entrenaste hoy?',
            'Registra tu entrenamiento para mantener tu racha.',
            at,
            const NotificationDetails(
                android: AndroidNotificationDetails(
                    'activity_reminders', 'Recordatorios',
                    channelDescription:
                        'Recordatorios de entrenamiento y comidas')),
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          );
        }
      }
      if (mealReminder && !mealDays.contains(key)) {
        final at = tz.TZDateTime(tz.local, day.year, day.month, day.day, 21);
        if (at.isAfter(tz.TZDateTime.now(tz.local))) {
          await _notifications.zonedSchedule(
            DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/
                    Duration.millisecondsPerDay *
                    2 +
                1,
            'Registra tus comidas',
            'Añade lo que has comido para completar tu seguimiento.',
            at,
            const NotificationDetails(
                android: AndroidNotificationDetails(
                    'activity_reminders', 'Recordatorios',
                    channelDescription:
                        'Recordatorios de entrenamiento y comidas')),
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          );
        }
      }
    }
  }

  Future<void> clear() async {
    _userId = null;
    workoutStreak = mealStreak = 0;
    workoutReminder = mealReminder = false;
    try {
      await _notifications.cancelAll();
    } catch (_) {}
    notifyListeners();
  }
}
