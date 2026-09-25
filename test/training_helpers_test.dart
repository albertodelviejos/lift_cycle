import 'package:flutter_test/flutter_test.dart';
import 'package:lift_cycle/models/set_log.dart';
import 'package:lift_cycle/screens/workout_session_screen.dart';
import 'package:lift_cycle/services/rest_timer_service.dart';

SetLog _set(double weight, int reps) => SetLog(
    id: '$weight-$reps',
    workoutLogId: 'w',
    exerciseId: 'e',
    setNumber: 1,
    weight: weight,
    reps: reps,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('suggests the next weight only when every working set hit the top', () {
    expect(
        suggestedWeight(
            previousWorking: [_set(60, 10), _set(60, 10)],
            repsMax: 10,
            useKg: true),
        62.5);
    expect(
        suggestedWeight(
            previousWorking: [_set(60, 10), _set(60, 8)],
            repsMax: 10,
            useKg: true),
        isNull);
    expect(
        suggestedWeight(
            previousWorking: [_set(135, 12)], repsMax: 12, useKg: false),
        140);
    expect(
        suggestedWeight(previousWorking: [], repsMax: 10, useKg: true), isNull);
    expect(
        suggestedWeight(
            previousWorking: [_set(60, 10)], repsMax: null, useKg: true),
        isNull);
  });

  test('rest timer counts down, extends and can be skipped', () async {
    final timer = RestTimerService();
    await timer.start(90, exercise: 'Bench Press');
    expect(timer.running, isTrue);
    expect(timer.remaining, inInclusiveRange(89, 90));
    timer.add(30);
    expect(timer.remaining, inInclusiveRange(119, 120));
    await timer.skip();
    expect(timer.running, isFalse);
    await timer.start(0, exercise: 'x');
    expect(timer.running, isFalse, reason: 'no rest configured');
  });
}
