import 'dart:math' as math;
import 'package:lift_cycle/models/nutrition.dart';

class NutritionReview {
  final double trendKg, weeklyChangeKg, meanCalories, expenditure;
  final Nutrients proposed;
  const NutritionReview(
      {required this.trendKg,
      required this.weeklyChangeKg,
      required this.meanCalories,
      required this.expenditure,
      required this.proposed});
}

/// Experimental short-window estimator, not a reproduction of MacroFactor.
/// Requires a complete 21-day interval; missing intake is never imputed as zero.
/// ponytail: 7700 kcal/kg is a coarse energy-balance approximation, not a dynamic
/// physiological model. Validate against real longitudinal data before treating
/// the estimate as calibrated. Manual mode requires weekly acceptance; automatic
/// mode is opt-in and applies the same weekly change limits.
NutritionReview? calculateNutritionReview(
    {required DateTime today,
    required Map<String, double> calories,
    required Set<String> completeDays,
    required Map<String, double> weightsKg,
    required Nutrients currentGoal,
    required double targetWeightKg,
    required double weeklyRateKg}) {
  if (!currentGoal.isValid ||
      currentGoal.calories < 1500 ||
      !targetWeightKg.isFinite ||
      targetWeightKg < 30 ||
      targetWeightKg > 350 ||
      !weeklyRateKg.isFinite ||
      weeklyRateKg < 0 ||
      weeklyRateKg > 1) {
    return null;
  }
  final points = <({double x, double y})>[];
  var intake = 0.0;
  for (var i = 0; i < 21; i++) {
    final day =
        nutritionDate(DateTime(today.year, today.month, today.day - 21 + i));
    final kcal = calories[day];
    if (!completeDays.contains(day) ||
        kcal == null ||
        !kcal.isFinite ||
        kcal < 500 ||
        kcal > 10000) {
      return null;
    }
    intake += kcal;
    final weight = weightsKg[day];
    if (weight != null && weight.isFinite && weight >= 30 && weight <= 350) {
      points.add((x: i.toDouble(), y: weight));
    }
  }
  if (points.length < 10 || points.last.x - points.first.x < 18) return null;
  final meanX = points.fold(0.0, (s, p) => s + p.x) / points.length;
  final meanY = points.fold(0.0, (s, p) => s + p.y) / points.length;
  final covariance =
      points.fold(0.0, (s, p) => s + (p.x - meanX) * (p.y - meanY));
  final variance = points.fold(0.0, (s, p) => s + math.pow(p.x - meanX, 2));
  final slope = covariance / variance;
  final intercept = meanY - slope * meanX;
  final trend = intercept + slope * 20;
  // Large shifts/noisy weigh-ins are unsuitable for a simple estimator.
  if (slope.abs() * 7 > meanY * .01 ||
      points
          .any((p) => (p.y - (intercept + slope * p.x)).abs() > meanY * .03)) {
    return null;
  }
  final expenditure = intake / 21 - slope * 7700;
  if (!expenditure.isFinite || expenditure < 1500 || expenditure > 5000) {
    return null;
  }
  final difference = targetWeightKg - trend;
  final rate = difference.abs() < .25
      ? 0.0
      : difference.sign *
          math.min(weeklyRateKg, math.min(trend * .005, difference.abs()));
  final desired = expenditure + rate * 7700 / 7;
  final bounded = desired
      .clamp(currentGoal.calories - 150, currentGoal.calories + 150)
      .clamp(1500, 5000);
  final proposedCalories = (bounded / 10).round() * 10.0;
  final carbs =
      (proposedCalories - currentGoal.protein * 4 - currentGoal.fat * 9) / 4;
  if (carbs < 0 || !carbs.isFinite) return null;
  return NutritionReview(
      trendKg: trend,
      weeklyChangeKg: slope * 7,
      meanCalories: intake / 21,
      expenditure: expenditure,
      proposed: Nutrients(
          calories: proposedCalories,
          protein: currentGoal.protein,
          carbs: carbs,
          fat: currentGoal.fat));
}
