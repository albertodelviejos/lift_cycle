import 'package:flutter_test/flutter_test.dart';
import 'package:lift_cycle/models/set_log.dart';

SetLog _buildSetLog({required double weight, required int reps}) {
  final now = DateTime(2026, 1, 1);
  return SetLog(
    id: 'set-1',
    workoutLogId: 'workout-1',
    exerciseId: 'exercise-1',
    setNumber: 1,
    weight: weight,
    reps: reps,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('SetLog.volume', () {
    test('multiplies weight by reps', () {
      final setLog = _buildSetLog(weight: 100, reps: 5);

      expect(setLog.volume, 500);
    });

    test('is zero when reps is zero', () {
      final setLog = _buildSetLog(weight: 80, reps: 0);

      expect(setLog.volume, 0);
    });
  });

  group('SetLog.estimatedOneRepMax', () {
    test('equals the weight itself for a single rep', () {
      final setLog = _buildSetLog(weight: 120, reps: 1);

      expect(setLog.estimatedOneRepMax, 120);
    });

    test('grows with rep count using the Epley-style formula', () {
      final setLog = _buildSetLog(weight: 100, reps: 10);

      expect(setLog.estimatedOneRepMax, closeTo(133.33, 0.01));
    });
  });
}
