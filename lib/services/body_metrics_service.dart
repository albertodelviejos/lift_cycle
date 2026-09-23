import 'package:flutter/foundation.dart';
import 'package:health/health.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lift_cycle/models/nutrition.dart';
import 'package:lift_cycle/models/nutrition_target.dart';
import 'package:lift_cycle/models/body_metric.dart';
import 'package:lift_cycle/supabase/supabase_config.dart';

class BodyMetricsService extends ChangeNotifier {
  List<BodyMetric> _metrics = [];
  bool _isLoading = false;
  bool _isHealthConnected = false;

  List<BodyMetric> get metrics => _metrics;
  bool get isLoading => _isLoading;
  bool get isHealthConnected => _isHealthConnected;

  void clear() {
    _metrics = [];
    _isLoading = false;
    _isHealthConnected = false;
    notifyListeners();
  }

  final Health _health = Health();

  /// Apple Health (HealthKit) is only available on iOS devices.
  /// Dreamflow preview runs on web, where native plugins are unavailable.
  bool get isAppleHealthSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  Future<void> loadMetrics(String userId) async {
    _isLoading = true;
    notifyListeners();

    try {
      final data = await SupabaseService.select(
        'body_metrics',
        filters: {'user_id': userId},
        orderBy: 'date',
        ascending: false,
      );

      _metrics = data.map((json) => BodyMetric.fromJson(json)).toList();
    } catch (e) {
      debugPrint('Failed to load body metrics: $e');
      _metrics = [];
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> requestHealthPermissions() async {
    if (!isAppleHealthSupported) {
      debugPrint(
          'Apple Health not supported on this platform (kIsWeb=$kIsWeb, platform=$defaultTargetPlatform)');
      _isHealthConnected = false;
      notifyListeners();
      return false;
    }
    try {
      final types = [
        HealthDataType.WEIGHT,
        HealthDataType.BODY_FAT_PERCENTAGE,
        HealthDataType.STEPS,
        HealthDataType.BASAL_ENERGY_BURNED,
        HealthDataType.ACTIVE_ENERGY_BURNED,
      ];

      final permissions = types.map((type) => HealthDataAccess.READ).toList();
      final granted =
          await _health.requestAuthorization(types, permissions: permissions);

      _isHealthConnected = granted;
      final owner = SupabaseConfig.auth.currentUser?.id;
      if (granted && owner != null) {
        await (await SharedPreferences.getInstance())
            .setBool('health_requested_$owner', true);
      }
      notifyListeners();
      return granted;
    } catch (e) {
      debugPrint('Failed to request health permissions: $e');
      return false;
    }
  }

  Future<bool> restoreHealthConnection(String userId) async {
    if (!isAppleHealthSupported) return false;
    _isHealthConnected = (await SharedPreferences.getInstance())
            .getBool('health_requested_$userId') ==
        true;
    return _isHealthConnected;
  }

  double? _numericValueToDouble(HealthDataPoint p) {
    final v = p.value;
    if (v is NumericHealthValue) return v.numericValue.toDouble();
    return null;
  }

  DateTime _startOfDay(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  DateTime _endOfDay(DateTime dt) =>
      DateTime(dt.year, dt.month, dt.day, 23, 59, 59, 999);

  Future<void> syncFromHealth(String userId, {required bool userUsesKg}) async {
    if (!isAppleHealthSupported) {
      debugPrint(
          'syncFromHealth skipped: Apple Health not supported on this platform.');
      return;
    }
    if (!_isHealthConnected) return;

    try {
      final now = DateTime.now();
      final startDate = now.subtract(const Duration(days: 90));

      // 1) Weight + body fat points.
      final types = [
        HealthDataType.WEIGHT,
        HealthDataType.BODY_FAT_PERCENTAGE,
      ];
      final healthData = await _health.getHealthDataFromTypes(
          types: types, startTime: startDate, endTime: now);
      healthData.sort((a, b) => a.dateTo.compareTo(b.dateTo));

      // 2) Daily steps (aggregated).
      final Map<String, int> stepsByDateKey = {};
      // Build an inclusive list of dates to query.
      for (var d = _startOfDay(startDate);
          !d.isAfter(_startOfDay(now));
          d = DateTime(d.year, d.month, d.day + 1)) {
        try {
          final steps = await _health.getTotalStepsInInterval(
              _startOfDay(d), _endOfDay(d));
          if (steps != null) {
            stepsByDateKey[_startOfDay(d).toIso8601String()] = steps;
          }
        } catch (e) {
          // On some devices/configs, steps might not be available; don't fail whole sync.
          debugPrint('Failed to read steps for $d: $e');
        }
      }

      final Map<String, BodyMetric> metricsByDate = {};
      final syncNow = DateTime.now();

      for (final data in healthData) {
        final day = _startOfDay(data.dateTo);
        final dateKey = day.toIso8601String();

        final existingMetric = metricsByDate[dateKey] ??
            BodyMetric(
              id: '',
              userId: userId,
              date: day,
              source: 'apple_health',
              createdAt: syncNow,
              updatedAt: syncNow,
            );

        if (data.type == HealthDataType.WEIGHT) {
          final v = _numericValueToDouble(data);
          if (v != null) {
            metricsByDate[dateKey] = existingMetric.copyWith(
                weight: userUsesKg ? v : v / 0.45359237,
                updatedAt: DateTime.now());
          }
        } else if (data.type == HealthDataType.BODY_FAT_PERCENTAGE) {
          final v = _numericValueToDouble(data);
          if (v != null) {
            // HealthKit returns body fat percentage as a fraction for some sources (0.18).
            // Normalize to percentage if it looks like a fraction.
            final normalized = (v > 0 && v <= 1.0) ? (v * 100.0) : v;
            metricsByDate[dateKey] = existingMetric.copyWith(
                bodyFat: normalized, updatedAt: DateTime.now());
          }
        }
      }

      // Merge steps onto the same daily metric object.
      for (final entry in stepsByDateKey.entries) {
        final day = DateTime.parse(entry.key);
        final dateKey = _startOfDay(day).toIso8601String();
        final existingMetric = metricsByDate[dateKey] ??
            BodyMetric(
              id: '',
              userId: userId,
              date: _startOfDay(day),
              source: 'apple_health',
              createdAt: syncNow,
              updatedAt: syncNow,
            );
        metricsByDate[dateKey] = existingMetric.copyWith(
            steps: entry.value, updatedAt: DateTime.now());
      }

      // Upsert into Supabase.
      for (final metric in metricsByDate.values) {
        final existingIndex = _metrics.indexWhere(
          (m) =>
              m.date.year == metric.date.year &&
              m.date.month == metric.date.month &&
              m.date.day == metric.date.day,
        );

        if (existingIndex != -1) {
          await updateMetric(_metrics[existingIndex].copyWith(
            weight: metric.weight,
            bodyFat: metric.bodyFat,
            steps: metric.steps,
            source: metric.source,
            updatedAt: syncNow,
          ));
        } else {
          await addMetric(metric);
        }
      }

      notifyListeners();
    } catch (e) {
      debugPrint('Failed to sync from health: $e');
      rethrow;
    }
  }

  /// Read completed local days only. Statistics merge HealthKit sources; raw
  /// basal intervals are used solely to reject days with poor recording coverage.
  Future<List<Map<String, dynamic>>> readNutritionEnergy() async {
    if (!isAppleHealthSupported || !_isHealthConnected) return [];
    final now = DateTime.now();
    final today = _startOfDay(now);
    final start = DateTime(today.year, today.month, today.day - 14);
    final samples = await _health.getHealthDataFromTypes(
        types: [HealthDataType.BASAL_ENERGY_BURNED],
        startTime: start,
        endTime: today,
        recordingMethodsToFilter: [RecordingMethod.manual]);
    final result = <Map<String, dynamic>>[];
    for (var day = start;
        day.isBefore(today);
        day = DateTime(day.year, day.month, day.day + 1)) {
      final end = DateTime(day.year, day.month, day.day + 1);
      // One query per local day also handles 23/25-hour DST days.
      final points = await _health.getHealthIntervalDataFromTypes(
          startDate: day,
          endDate: end.subtract(const Duration(milliseconds: 1)),
          interval: end.difference(day).inSeconds,
          types: [
            HealthDataType.BASAL_ENERGY_BURNED,
            HealthDataType.ACTIVE_ENERGY_BURNED
          ],
          recordingMethodsToFilter: [
            RecordingMethod.manual
          ]);
      double? value(HealthDataType type) {
        final matches = points.where((p) =>
            p.type == type &&
            !p.dateFrom.isBefore(day) &&
            p.dateFrom.isBefore(end));
        return matches.length == 1
            ? _numericValueToDouble(matches.single)
            : null;
      }

      result.add({
        'date': nutritionDate(day),
        'basal': value(HealthDataType.BASAL_ENERGY_BURNED),
        'active': value(HealthDataType.ACTIVE_ENERGY_BURNED),
        'coverage': healthCoverage(
            day, end, samples.map((p) => (start: p.dateFrom, end: p.dateTo)))
      });
    }
    return result;
  }

  Future<void> addMetric(BodyMetric metric) async {
    try {
      final results =
          await SupabaseService.insert('body_metrics', metric.toJson());
      final created = BodyMetric.fromJson(results.first);
      _metrics.add(created);
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to add metric: $e');
      rethrow;
    }
  }

  Future<void> updateMetric(BodyMetric metric) async {
    try {
      await SupabaseService.update(
        'body_metrics',
        metric.toJson(),
        filters: {'id': metric.id},
      );

      final index = _metrics.indexWhere((m) => m.id == metric.id);
      if (index != -1) {
        _metrics[index] = metric;
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Failed to update metric: $e');
      rethrow;
    }
  }

  Future<void> deleteMetric(String metricId) async {
    try {
      await SupabaseService.delete('body_metrics', filters: {'id': metricId});
      _metrics.removeWhere((m) => m.id == metricId);
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to delete metric: $e');
      rethrow;
    }
  }

  /// Creates or updates today's body metric entry (manual source).
  ///
  /// If an entry already exists for today's date (any source), it will be updated.
  /// Otherwise, a new row is inserted.
  Future<void> upsertTodayMetric({
    required String userId,
    double? weight,
    double? bodyFat,
    int? steps,
  }) async {
    try {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);

      final existing = _metrics
          .where((m) =>
              m.date.year == today.year &&
              m.date.month == today.month &&
              m.date.day == today.day)
          .toList();
      final existingRow = existing.isNotEmpty
          ? (existing..sort((a, b) => b.updatedAt.compareTo(a.updatedAt))).first
          : null;

      if (existingRow != null) {
        await updateMetric(
          existingRow.copyWith(
            weight: weight,
            bodyFat: bodyFat,
            steps: steps,
            source: 'manual',
            updatedAt: DateTime.now(),
          ),
        );
        return;
      }

      await addMetric(
        BodyMetric(
          id: '',
          userId: userId,
          date: today,
          weight: weight,
          bodyFat: bodyFat,
          steps: steps,
          source: 'manual',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );
    } catch (e) {
      debugPrint('Failed to upsert today metric: $e');
      rethrow;
    }
  }

  Map<String, double> getStepsTrend({int daysBack = 90}) {
    final cutoffDate = DateTime.now().subtract(Duration(days: daysBack));
    final relevant = _metrics
        .where((m) => m.date.isAfter(cutoffDate) && (m.steps ?? 0) > 0)
        .toList();
    relevant.sort((a, b) => a.date.compareTo(b.date));

    final Map<String, double> trendData = {};
    for (final metric in relevant) {
      final dateKey = metric.date.toIso8601String().split('T')[0];
      trendData[dateKey] = (metric.steps ?? 0).toDouble();
    }
    return trendData;
  }

  double _stepLengthMeters({double? heightCm, String? sex}) {
    if (heightCm == null || heightCm <= 0) return 0.75; // reasonable default
    final s = (sex ?? '').toLowerCase();
    // Common approximations based on height.
    final factor =
        (s == 'female' || s == 'mujer' || s == 'woman') ? 0.413 : 0.415;
    return (heightCm * factor) / 100.0;
  }

  /// Estimates active calories from walking steps.
  ///
  /// We estimate distance via step length and apply a typical walking
  /// energy cost ~0.9 kcal/kg/km.
  double? estimateKcalFromSteps(
      {required int steps,
      required bool userUsesKg,
      double? weight,
      double? heightCm,
      String? sex}) {
    if (steps <= 0) return null;
    if (weight == null || weight <= 0) return null;
    final weightKg = userUsesKg ? weight : (weight * 0.45359237);
    final stepLenM = _stepLengthMeters(heightCm: heightCm, sex: sex);
    final distanceKm = steps * stepLenM / 1000.0;
    final kcal = distanceKm * weightKg * 0.9;
    if (kcal.isNaN || kcal.isInfinite || kcal <= 0) return null;
    return kcal;
  }

  Map<String, double> getKcalFromStepsTrend({
    int daysBack = 90,
    required bool userUsesKg,
    double? heightCm,
    String? sex,
  }) {
    final cutoffDate = DateTime.now().subtract(Duration(days: daysBack));
    final relevant = _metrics
        .where((m) => m.date.isAfter(cutoffDate) && (m.steps ?? 0) > 0)
        .toList();
    relevant.sort((a, b) => a.date.compareTo(b.date));

    final Map<String, double> trendData = {};
    for (final metric in relevant) {
      // Prefer weight for that day, fallback to latest known.
      final wKg = getWeightKgForDate(metric.date, userUsesKg: userUsesKg);
      if (wKg == null) continue;
      final stepLenM = _stepLengthMeters(heightCm: heightCm, sex: sex);
      final distanceKm = (metric.steps ?? 0) * stepLenM / 1000.0;
      final kcal = distanceKm * wKg * 0.9;
      if (kcal.isNaN || kcal.isInfinite || kcal <= 0) continue;
      final dateKey = metric.date.toIso8601String().split('T')[0];
      trendData[dateKey] = kcal;
    }
    return trendData;
  }

  BodyMetric? getLatestMetric() {
    if (_metrics.isEmpty) return null;
    final sorted = List<BodyMetric>.from(_metrics);
    sorted.sort((a, b) => b.date.compareTo(a.date));
    return sorted.first;
  }

  /// Returns the best-guess body weight in KG for a given date.
  ///
  /// Strategy:
  /// - Prefer the newest metric with a non-null weight at or before [date]
  /// - Fallback to the newest metric overall with a non-null weight
  /// - If [userUsesKg] is false, stored weight is treated as lbs and converted.
  double? getWeightKgForDate(DateTime date, {required bool userUsesKg}) {
    if (_metrics.isEmpty) return null;
    final withWeight =
        _metrics.where((m) => m.weight != null && (m.weight ?? 0) > 0).toList();
    if (withWeight.isEmpty) return null;

    BodyMetric? candidate;
    for (final m in withWeight) {
      if (!m.date.isAfter(date)) {
        if (candidate == null || m.date.isAfter(candidate!.date)) candidate = m;
      }
    }
    candidate ??=
        (withWeight.toList()..sort((a, b) => b.date.compareTo(a.date))).first;

    final w = candidate.weight;
    if (w == null) return null;
    if (userUsesKg) return w;
    // lbs -> kg
    return w * 0.45359237;
  }

  List<BodyMetric> getMetricsInDateRange(DateTime start, DateTime end) {
    return _metrics
        .where((m) => m.date.isAfter(start) && m.date.isBefore(end))
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));
  }

  Map<String, double> getWeightTrend({int daysBack = 90}) {
    final cutoffDate = DateTime.now().subtract(Duration(days: daysBack));
    final relevantMetrics = _metrics
        .where((m) => m.date.isAfter(cutoffDate) && m.weight != null)
        .toList();
    relevantMetrics.sort((a, b) => a.date.compareTo(b.date));

    final Map<String, double> trendData = {};
    for (final metric in relevantMetrics) {
      final dateKey = metric.date.toIso8601String().split('T')[0];
      trendData[dateKey] = metric.weight!;
    }

    return trendData;
  }

  Map<String, double> getBodyFatTrend({int daysBack = 90}) {
    final cutoffDate = DateTime.now().subtract(Duration(days: daysBack));
    final relevantMetrics = _metrics
        .where((m) => m.date.isAfter(cutoffDate) && m.bodyFat != null)
        .toList();
    relevantMetrics.sort((a, b) => a.date.compareTo(b.date));

    final Map<String, double> trendData = {};
    for (final metric in relevantMetrics) {
      final dateKey = metric.date.toIso8601String().split('T')[0];
      trendData[dateKey] = metric.bodyFat!;
    }

    return trendData;
  }
}
