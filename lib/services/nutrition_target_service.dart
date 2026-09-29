import 'package:lift_cycle/models/nutrition.dart';
import 'package:lift_cycle/models/nutrition_target.dart';
import 'package:lift_cycle/models/nutrition_review.dart';
import 'package:lift_cycle/models/user.dart';
import 'package:lift_cycle/services/body_metrics_service.dart';
import 'package:lift_cycle/supabase/supabase_config.dart';

class NutritionTargetService {
  static Future<Map<String, dynamic>?> settings(String user) async =>
      await SupabaseConfig.client
          .from('nutrition_coaching')
          .select()
          .eq('user_id', user)
          .maybeSingle();

  static Future<NutritionTarget> calculate(
      User user, BodyMetricsService metrics,
      {required double targetKg,
      required double rate,
      required double activity,
      List<Map<String, dynamic>>? energy}) async {
    final today = DateTime.now();
    await metrics.loadMetrics(user.id);
    final weights = metrics.metrics
        .where((m) =>
            m.weight != null &&
            !m.date.isAfter(today) &&
            m.date.isAfter(today.subtract(const Duration(days: 30))))
        .toList()
      ..sort((a, b) {
        final byDate = b.date.compareTo(a.date);
        return byDate == 0 ? b.updatedAt.compareTo(a.updatedAt) : byDate;
      });
    if (weights.isEmpty) {
      throw StateError(
          'Log a recent weight in Progress or sync Apple Health.');
    }
    final rows = energy ??
        await SupabaseConfig.client
            .from('nutrition_health_energy')
            .select()
            .eq('user_id', user.id)
            .gte(
                'date',
                nutritionDate(
                    DateTime(today.year, today.month, today.day - 14)));
    final goal = await SupabaseConfig.client
        .from('nutrition_goals')
        .select()
        .eq('user_id', user.id)
        .lte('date', nutritionDate(today))
        .order('date', ascending: false)
        .limit(1);
    NutritionTarget initial() => calculateNutritionTarget(
        today: today,
        user: user,
        weightKg: weights.first.weight! * (user.useKg ? 1 : .45359237),
        targetKg: targetKg,
        weeklyRate: rate,
        activityFactor: activity,
        energy: rows,
        previous: goal.isEmpty ? null : Nutrients.fromJson(goal.first));
    if (goal.isEmpty) return initial();
    final start =
        nutritionDate(DateTime(today.year, today.month, today.day - 21));
    final entries = await _rows('nutrition_entries', user.id, start);
    final days = await _rows('nutrition_days', user.id, start);
    final calories = <String, double>{};
    for (final e in entries) {
      calories[e['date']] =
          (calories[e['date']] ?? 0) + (e['calories'] as num).toDouble();
    }
    final weightsKg = <String, double>{};
    // Newest daily measurement wins; no forward fill.
    for (final m in weights.reversed) {
      weightsKg[nutritionDate(m.date.toLocal())] =
          m.weight! * (user.useKg ? 1 : .45359237);
    }
    final review = calculateNutritionReview(
        today: today,
        calories: calories,
        completeDays: days
            .where((d) => d['is_complete'] == true)
            .map((d) => d['date'] as String)
            .toSet(),
        weightsKg: weightsKg,
        currentGoal: Nutrients.fromJson(goal.first),
        targetWeightKg: targetKg,
        weeklyRateKg: rate);
    if (review == null) {
      final config = await settings(user.id);
      if (config?['calculation']?['source'] == 'intake_trend') {
        throw StateError(
            'Your target was kept: there aren\'t enough complete logs or stable weigh-ins to review the trend.');
      }
      return initial();
    }
    return NutritionTarget(
        review.proposed,
        review.expenditure,
        review.trendKg,
        (targetKg - review.trendKg).abs() < .25
            ? 0
            : (targetKg - review.trendKg).sign *
                rate.clamp(0, review.trendKg * .005),
        'intake_trend',
        0,
        observedWeeklyRate: review.weeklyChangeKg,
        meanCalories: review.meanCalories);
  }

  static Future<List<Map<String, dynamic>>> _rows(
      String table, String user, String start) async {
    final result = <Map<String, dynamic>>[];
    for (var offset = 0;; offset += 500) {
      final page = await SupabaseConfig.client
          .from(table)
          .select()
          .eq('user_id', user)
          .gte('date', start)
          .order('date')
          .order(table == 'nutrition_days' ? 'user_id' : 'id')
          .range(offset, offset + 499);
      result.addAll(page);
      if (page.length < 500) return result;
    }
  }

  static Future<void> sync(User user, BodyMetricsService metrics) async {
    if (!await metrics.requestHealthPermissions()) {
      throw StateError(
          'Apple Health isn\'t available. You can calculate your target from your profile.');
    }
    await metrics.syncFromHealth(user.id, userUsesKg: user.useKg);
    final energy = await metrics.readNutritionEnergy();
    if (SupabaseConfig.auth.currentUser?.id != user.id) {
      throw StateError('You signed in with a different account. Please try again.');
    }
    if (energy.isNotEmpty) {
      await SupabaseConfig.client.from('nutrition_health_energy').upsert(
          energy.map((e) => {...e, 'user_id': user.id}).toList(),
          onConflict: 'user_id,date');
    }
  }

  static Future<void> save(User user, NutritionTarget target,
      {required double targetKg,
      required double rate,
      required double activity,
      bool configure = true}) async {
    if (SupabaseConfig.auth.currentUser?.id != user.id) {
      throw StateError('You signed in with a different account. Please try again.');
    }
    await SupabaseConfig.client.rpc('save_nutrition_target', params: {
      'p_date': nutritionDate(DateTime.now()),
      'p_target': targetKg,
      'p_rate': rate,
      'p_activity': activity,
      'p_nutrients': target.nutrients.toJson(),
      'p_calculation': target.toJson(),
      'p_configure': configure,
    });
  }

  /// Foreground refresh, at most weekly. No background Health access is claimed.
  static Future<void> refresh(User user, BodyMetricsService metrics) async {
    final config = await settings(user.id);
    if (config == null ||
        config['automatic'] != true ||
        config['eligible'] != true) {
      return;
    }
    final last = DateTime.tryParse(config['calculated_on'] ?? '');
    if (last != null && DateTime.now().difference(last).inDays < 7) return;
    // Permissions are requested only from the explicit Health button.
    if (await metrics.restoreHealthConnection(user.id)) {
      await metrics.syncFromHealth(user.id, userUsesKg: user.useKg);
      final energy = await metrics.readNutritionEnergy();
      if (SupabaseConfig.auth.currentUser?.id != user.id) return;
      if (energy.isNotEmpty) {
        await SupabaseConfig.client.from('nutrition_health_energy').upsert(
            energy.map((e) => {...e, 'user_id': user.id}).toList(),
            onConflict: 'user_id,date');
      }
    }
    final target = await calculate(user, metrics,
        targetKg: (config['target_weight_kg'] as num).toDouble(),
        rate: (config['weekly_rate_kg'] as num).toDouble(),
        activity: (config['activity_factor'] as num).toDouble());
    await save(user, target,
        targetKg: (config['target_weight_kg'] as num).toDouble(),
        rate: (config['weekly_rate_kg'] as num).toDouble(),
        activity: (config['activity_factor'] as num).toDouble(),
        configure: false);
  }
}
