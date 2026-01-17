import 'package:flutter/foundation.dart';
import 'package:health/health.dart';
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
    try {
      final types = [
        HealthDataType.WEIGHT,
        HealthDataType.BODY_FAT_PERCENTAGE,
      ];

      final permissions = types.map((type) => HealthDataAccess.READ).toList();
      final granted = await _health.requestAuthorization(types, permissions: permissions);
      
      _isHealthConnected = granted;
      notifyListeners();
      return granted;
    } catch (e) {
      debugPrint('Failed to request health permissions: $e');
      return false;
    }
  }

  Future<void> syncFromHealth(String userId) async {
    if (!_isHealthConnected) return;

    try {
      final now = DateTime.now();
      final startDate = now.subtract(const Duration(days: 90));

      final types = [
        HealthDataType.WEIGHT,
        HealthDataType.BODY_FAT_PERCENTAGE,
      ];

      final healthData = await _health.getHealthDataFromTypes(types: types, startTime: startDate, endTime: now);

      final Map<String, BodyMetric> metricsByDate = {};

      for (final data in healthData) {
        final dateKey = DateTime(data.dateTo.year, data.dateTo.month, data.dateTo.day).toIso8601String();
        
        final existingMetric = metricsByDate[dateKey] ?? BodyMetric(
          id: '',
          userId: userId,
          date: DateTime(data.dateTo.year, data.dateTo.month, data.dateTo.day),
          source: 'apple_health',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        if (data.type == HealthDataType.WEIGHT) {
          metricsByDate[dateKey] = existingMetric.copyWith(
            weight: (data.value as num).toDouble(),
            updatedAt: DateTime.now(),
          );
        } else if (data.type == HealthDataType.BODY_FAT_PERCENTAGE) {
          metricsByDate[dateKey] = existingMetric.copyWith(
            bodyFat: (data.value as num).toDouble(),
            updatedAt: DateTime.now(),
          );
        }
      }

      for (final metric in metricsByDate.values) {
        final existingIndex = _metrics.indexWhere(
          (m) => m.date.year == metric.date.year && 
                 m.date.month == metric.date.month && 
                 m.date.day == metric.date.day,
        );

        if (existingIndex != -1) {
          await updateMetric(metric.copyWith(id: _metrics[existingIndex].id));
        } else {
          await addMetric(metric);
        }
      }

      notifyListeners();
    } catch (e) {
      debugPrint('Failed to sync from health: $e');
    }
  }

  Future<void> addMetric(BodyMetric metric) async {
    try {
      final results = await SupabaseService.insert('body_metrics', metric.toJson());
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
  }) async {
    try {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);

      final existing = _metrics.where((m) => m.date.year == today.year && m.date.month == today.month && m.date.day == today.day).toList();
      final existingRow = existing.isNotEmpty ? (existing..sort((a, b) => b.updatedAt.compareTo(a.updatedAt))).first : null;

      if (existingRow != null) {
        await updateMetric(
          existingRow.copyWith(
            weight: weight,
            bodyFat: bodyFat,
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
    final withWeight = _metrics.where((m) => m.weight != null && (m.weight ?? 0) > 0).toList();
    if (withWeight.isEmpty) return null;

    BodyMetric? candidate;
    for (final m in withWeight) {
      if (!m.date.isAfter(date)) {
        if (candidate == null || m.date.isAfter(candidate!.date)) candidate = m;
      }
    }
    candidate ??= (withWeight.toList()..sort((a, b) => b.date.compareTo(a.date))).first;

    final w = candidate.weight;
    if (w == null) return null;
    if (userUsesKg) return w;
    // lbs -> kg
    return w * 0.45359237;
  }

  List<BodyMetric> getMetricsInDateRange(DateTime start, DateTime end) {
    return _metrics.where((m) => m.date.isAfter(start) && m.date.isBefore(end)).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
  }

  Map<String, double> getWeightTrend({int daysBack = 90}) {
    final cutoffDate = DateTime.now().subtract(Duration(days: daysBack));
    final relevantMetrics = _metrics.where((m) => m.date.isAfter(cutoffDate) && m.weight != null).toList();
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
    final relevantMetrics = _metrics.where((m) => m.date.isAfter(cutoffDate) && m.bodyFat != null).toList();
    relevantMetrics.sort((a, b) => a.date.compareTo(b.date));

    final Map<String, double> trendData = {};
    for (final metric in relevantMetrics) {
      final dateKey = metric.date.toIso8601String().split('T')[0];
      trendData[dateKey] = metric.bodyFat!;
    }

    return trendData;
  }
}
