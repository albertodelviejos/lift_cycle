import 'package:flutter_test/flutter_test.dart';
import 'package:lift_cycle/models/nutrition_target.dart';
import 'package:lift_cycle/models/nutrition.dart';
import 'package:lift_cycle/models/user.dart';

void main() {
  final today = DateTime(2026, 9, 23);
  final user = User(
      id: 'test',
      name: 'Test',
      email: 'test@example.com',
      sex: 'male',
      birthDate: DateTime(1996, 9, 23),
      heightCm: 180,
      createdAt: today,
      updatedAt: today);
  List<Map<String, dynamic>> energy(int days) => List.generate(
      days,
      (i) => {
            'date': nutritionDate(DateTime(2026, 9, 22 - i)),
            'basal': 1800,
            'active': 700,
            'coverage': .95,
          });
  NutritionTarget calculate(
          {List<Map<String, dynamic>>? rows,
          double target = 75,
          double rate = .25,
          User? profile}) =>
      calculateNutritionTarget(
          today: today,
          user: profile ?? user,
          weightKg: 80,
          targetKg: target,
          weeklyRate: rate,
          activityFactor: 1.4,
          energy: rows ?? []);

  test('profile estimate, weight direction, maintenance, coherent macros', () {
    final loss = calculate();
    expect(loss.source, 'profile');
    expect(loss.expenditure, closeTo(2492, .01));
    expect(loss.nutrients.calories, 2220);
    expect(calculate(target: 85).nutrients.calories, 2770);
    expect(calculate(target: 80).nutrients.calories, 2490);
    expect(calculate(rate: 0).nutrients.calories, 2490);
    final n = loss.nutrients;
    expect(n.protein * 4 + n.carbs * 4 + n.fat * 9, closeTo(n.calories, .01));
  });
  test(
      'Health uses basal plus active without activity multiplier; excludes today and missing values',
      () {
    final rows = energy(7)
      ..add({'date': '2026-09-23', 'basal': 1000, 'active': 0, 'coverage': 1});
    final health = calculate(rows: rows);
    expect(health.source, 'apple_health');
    expect(health.expenditure, 2500);
    expect(health.healthDays, 7);
    expect(health.nutrients.calories, 2230);
    rows[0]['active'] = null;
    expect(calculate(rows: rows).source, 'profile');
  });
  test('reject partial, stale, duplicate and nonfinite Health days', () {
    final rows = energy(7);
    rows[0]['coverage'] = .5;
    expect(calculate(rows: rows).source, 'profile');
    rows[0]['coverage'] = 1;
    rows[0]['basal'] = double.nan;
    expect(calculate(rows: rows).source, 'profile');
    expect(calculate(rows: List.filled(7, energy(1).first)).source, 'profile');
    final stale = energy(14).skip(4).toList();
    expect(calculate(rows: stale).source, 'profile');
  });
  test('unknown sex is not guessed; adults only; finite target; rate bounded',
      () {
    expect(() => calculate(profile: user.copyWith(sex: 'other')),
        throwsStateError);
    expect(
        calculate(profile: user.copyWith(sex: 'other'), rows: energy(7)).source,
        'apple_health');
    expect(() => calculate(profile: user.copyWith(birthDate: DateTime(2010))),
        throwsStateError);
    expect(() => calculate(target: double.nan), throwsStateError);
    expect(calculate(rate: 1).weeklyRate, -.4);
  });
  test('coverage unions overlapping sources and clips samples to local day',
      () {
    final start = DateTime(2026, 9, 22), end = DateTime(2026, 9, 23);
    expect(
        healthCoverage(start, end, [
          (
            start: start.subtract(const Duration(hours: 2)),
            end: start.add(const Duration(hours: 12))
          ),
          (start: start, end: start.add(const Duration(hours: 12))),
          (
            start: start.add(const Duration(hours: 10)),
            end: end.add(const Duration(hours: 2))
          ),
        ]),
        1);
    expect(
        healthCoverage(start, end, [
          (start: start, end: start.add(const Duration(hours: 12))),
        ]),
        .5);
  });
}
