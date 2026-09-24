import 'dart:math' as math;
import 'package:lift_cycle/models/nutrition.dart';
import 'package:lift_cycle/models/user.dart';

class NutritionTarget {
  final Nutrients nutrients;
  final double expenditure, weightKg, weeklyRate;
  final String source;
  final int healthDays;
  final double? observedWeeklyRate, meanCalories;
  const NutritionTarget(this.nutrients, this.expenditure, this.weightKg,
      this.weeklyRate, this.source, this.healthDays,
      {this.observedWeeklyRate, this.meanCalories});
  Map<String, dynamic> toJson() => {
        'source': source,
        'expenditure': expenditure,
        'weight_kg': weightKg,
        'weekly_rate_kg': weeklyRate,
        'health_days': healthDays,
        if (observedWeeklyRate != null)
          'observed_weekly_rate_kg': observedWeeklyRate,
        if (meanCalories != null) 'mean_calories': meanCalories,
      };
}

/// Initial estimate, not a metabolic measurement. HealthKit supplies cumulative
/// basal + active energy; steps and workout calories are NEVER added again.
NutritionTarget calculateNutritionTarget(
    {required DateTime today,
    required User user,
    required double weightKg,
    required double targetKg,
    required double weeklyRate,
    required double activityFactor,
    required List<Map<String, dynamic>> energy,
    Nutrients? previous}) {
  final birth = user.birthDate;
  if (birth == null) {
    throw StateError('Completa tu fecha de nacimiento en Perfil.');
  }
  final age = today.year -
      birth.year -
      (today.month < birth.month ||
              (today.month == birth.month && today.day < birth.day)
          ? 1
          : 0);
  if (age < 18 || age > 100) {
    throw StateError(
        'El cálculo automático está disponible para adultos de 18 a 100 años.');
  }
  if (![weightKg, targetKg].every((v) => v.isFinite && v >= 30 && v <= 350) ||
      !weeklyRate.isFinite ||
      weeklyRate < 0 ||
      weeklyRate > 1 ||
      ![1.2, 1.4, 1.6, 1.8].contains(activityFactor)) {
    throw StateError('Revisa tu peso, objetivo y ritmo de cambio.');
  }
  final start =
      nutritionDate(DateTime(today.year, today.month, today.day - 14));
  final end = nutritionDate(today);
  final valid = <String, double>{};
  for (final row in energy) {
    final date = row['date'] as String;
    final basal = (row['basal'] as num?)?.toDouble();
    final active = (row['active'] as num?)?.toDouble();
    final coverage = (row['coverage'] as num?)?.toDouble() ?? 0;
    if (date.compareTo(start) < 0 ||
        date.compareTo(end) >= 0 ||
        basal == null ||
        active == null ||
        !basal.isFinite ||
        !active.isFinite ||
        !coverage.isFinite ||
        coverage < .85 ||
        coverage > 1 ||
        basal < 800 ||
        basal > 4000 ||
        active < 0 ||
        active > 3000 ||
        basal + active < 1500 ||
        basal + active > 5000) {
      continue;
    }
    valid[date] = basal + active;
  }
  double expenditure;
  String source;
  if (valid.length >= 7 &&
      valid.keys.any((d) =>
          d.compareTo(nutritionDate(
              DateTime(today.year, today.month, today.day - 3))) >=
          0)) {
    expenditure = valid.values.reduce((a, b) => a + b) / valid.length;
    source = 'apple_health';
  } else {
    final height = user.heightCm;
    if (height == null ||
        !height.isFinite ||
        height < 100 ||
        height > 250 ||
        !['male', 'female'].contains(user.sex)) {
      throw StateError(
          'Faltan 7 días recientes de energía en Apple Health. Completa altura y sexo para el cálculo en Perfil, o sincroniza más datos.');
    }
    // Mifflin–St Jeor (1990), PMID 2305711. Activity factor is user selected.
    expenditure = (10 * weightKg +
            6.25 * height -
            5 * age +
            (user.sex == 'male' ? 5 : -161)) *
        activityFactor;
    source = 'profile';
  }
  if (expenditure < 1500 || expenditure > 5000) {
    throw StateError(
        'El gasto estimado queda fuera del rango del cálculo automático. Revisa tus datos.');
  }
  final difference = targetKg - weightKg;
  final rate = difference.abs() < .25
      ? 0.0
      : difference.sign *
          math.min(weeklyRate, math.min(weightKg * .005, difference.abs()));
  // Coarse starting approximation, as in the existing experimental review.
  // Product bounds are not individualized clinical limits.
  final calories =
      ((expenditure + rate * 7700 / 7).clamp(1500, 5000) / 10).round() * 10.0;
  final protein = math.min(
      (previous?.protein ?? 0) > 0
          ? previous!.protein
          : (weightKg * 1.6).roundToDouble(),
      calories * .35 / 4);
  final fat = math.min(
      (previous?.fat ?? 0) > 0
          ? previous!.fat
          : (weightKg * .8).roundToDouble(),
      calories * .35 / 9);
  return NutritionTarget(
      Nutrients(
          calories: calories,
          protein: protein,
          fat: fat,
          carbs: (calories - protein * 4 - fat * 9) / 4),
      expenditure,
      weightKg,
      rate,
      source,
      valid.length);
}

/// Union of sample intervals: overlapping sources cannot inflate wear coverage.
double healthCoverage(DateTime start, DateTime end,
    Iterable<({DateTime start, DateTime end})> samples) {
  final intervals = samples
      .where((s) => s.end.isAfter(start) && s.start.isBefore(end))
      .map((s) => (
            start: s.start.isBefore(start) ? start : s.start,
            end: s.end.isAfter(end) ? end : s.end
          ))
      .toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  var cursor = start;
  var millis = 0;
  for (final s in intervals) {
    final from = s.start.isAfter(cursor) ? s.start : cursor;
    if (s.end.isAfter(from)) millis += s.end.difference(from).inMilliseconds;
    if (s.end.isAfter(cursor)) cursor = s.end;
  }
  return millis / end.difference(start).inMilliseconds;
}
