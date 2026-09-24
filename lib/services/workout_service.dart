import 'package:flutter/foundation.dart';
import 'package:lift_cycle/models/program.dart';
import 'package:lift_cycle/models/workout_log.dart';
import 'package:lift_cycle/models/set_log.dart';
import 'package:lift_cycle/models/session_type.dart';
import 'package:lift_cycle/models/exercise.dart';
import 'package:lift_cycle/supabase/supabase_config.dart';
import 'package:lift_cycle/services/streak_service.dart';

class WorkoutService extends ChangeNotifier {
  List<WorkoutLog> _workoutLogs = [];
  List<SetLog> _setLogs = [];
  bool _isLoading = false;

  List<WorkoutLog> get workoutLogs => _workoutLogs;
  List<SetLog> get setLogs => _setLogs;
  bool get isLoading => _isLoading;

  void clear() {
    _workoutLogs = [];
    _setLogs = [];
    _isLoading = false;
    notifyListeners();
  }

  Future<void> loadWorkouts(String userId) async {
    _isLoading = true;
    notifyListeners();

    try {
      debugPrint('WorkoutService: loading workouts for userId=$userId');
      // PostgREST caps each response. Read every page in a stable order.
      const pageSize = 500;
      final workouts = <WorkoutLog>[];
      for (var offset = 0;;) {
        final page = await SupabaseConfig.client
            .from('workout_logs')
            .select()
            .eq('user_id', userId)
            .order('start_time', ascending: false)
            .order('id')
            .range(offset, offset + pageSize - 1);
        if (page.isEmpty) break;
        workouts.addAll(page.map(WorkoutLog.fromJson));
        offset += page.length;
      }

      final sets = <SetLog>[];
      if (workouts.isNotEmpty) {
        for (var offset = 0;;) {
          final page = await SupabaseConfig.client
              .from('set_logs')
              .select('*, workout_logs!inner(user_id)')
              .eq('workout_logs.user_id', userId)
              .order('id')
              .range(offset, offset + pageSize - 1);
          if (page.isEmpty) break;
          sets.addAll(page.map(SetLog.fromJson));
          offset += page.length;
        }
      }
      _workoutLogs = workouts;
      _setLogs = sets;
    } catch (e) {
      debugPrint('Failed to load workouts: $e');
      _workoutLogs = [];
      _setLogs = [];
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<WorkoutLog> startWorkout({
    required String userId,
    required String sessionTypeId,
    required String programId,
  }) async {
    try {
      final now = DateTime.now();
      final workout = WorkoutLog(
        id: '',
        userId: userId,
        sessionTypeId: sessionTypeId,
        programId: programId,
        startTime: now,
        isCompleted: false,
        createdAt: now,
        updatedAt: now,
      );

      final results = await SupabaseService.insert('workout_logs', workout.toJson());
      final created = WorkoutLog.fromJson(results.first);
      _workoutLogs.insert(0, created);
      notifyListeners();
      return created;
    } catch (e) {
      debugPrint('Failed to start workout: $e');
      rethrow;
    }
  }

  Future<void> completeWorkout(String workoutId, {
    required List<SetLog> sets,
    required bool useKg,
  }) async {
    await SupabaseConfig.client.rpc('complete_workout', params: {
      'p_workout_id': workoutId,
      'p_sets': sets.map((s) => s.toJson()).toList(),
      'p_use_kg': useKg,
    });
    // Reload the server result, including its authoritative completion time.
    final data = await SupabaseService.selectSingle('workout_logs', filters: {'id': workoutId});
    if (data == null) throw StateError('Workout not found');
    final index = _workoutLogs.indexWhere((w) => w.id == workoutId);
    if (index != -1) _workoutLogs[index] = WorkoutLog.fromJson(data);
    final savedSets = await SupabaseService.select('set_logs', filters: {'workout_log_id': workoutId});
    _setLogs.removeWhere((s) => s.workoutLogId == workoutId);
    _setLogs.addAll(savedSets.map(SetLog.fromJson));
    notifyListeners();
    final userId = SupabaseConfig.auth.currentUser?.id;
    if (userId != null) await StreakService.instance.refresh(userId);
  }

  Future<void> deleteWorkout(String workoutId) async {
    try {
      await SupabaseService.delete('set_logs', filters: {'workout_log_id': workoutId});
      await SupabaseService.delete('workout_logs', filters: {'id': workoutId});
      
      _workoutLogs.removeWhere((w) => w.id == workoutId);
      _setLogs.removeWhere((s) => s.workoutLogId == workoutId);
      notifyListeners();
      final userId = SupabaseConfig.auth.currentUser?.id;
      if (userId != null) await StreakService.instance.refresh(userId);
    } catch (e) {
      debugPrint('Failed to delete workout: $e');
      rethrow;
    }
  }

  Future<void> addSet(SetLog setLog) async {
    try {
      final results = await SupabaseService.insert('set_logs', setLog.toJson());
      final created = SetLog.fromJson(results.first);
      _setLogs.add(created);
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to add set: $e');
      rethrow;
    }
  }

  Future<void> updateSet(SetLog setLog) async {
    try {
      await SupabaseService.update(
        'set_logs',
        setLog.toJson(),
        filters: {'id': setLog.id},
      );
      
      final index = _setLogs.indexWhere((s) => s.id == setLog.id);
      if (index != -1) {
        _setLogs[index] = setLog;
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Failed to update set: $e');
      rethrow;
    }
  }

  Future<void> deleteSet(String setId) async {
    try {
      await SupabaseService.delete('set_logs', filters: {'id': setId});
      _setLogs.removeWhere((s) => s.id == setId);
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to delete set: $e');
      rethrow;
    }
  }

  List<SetLog> getSetsForWorkout(String workoutId) => 
    _setLogs.where((s) => s.workoutLogId == workoutId).toList()
      ..sort((a, b) => a.setNumber.compareTo(b.setNumber));

  List<SetLog> getSetsForExerciseInWorkout(String workoutId, String exerciseId) => 
    _setLogs.where((s) => s.workoutLogId == workoutId && s.exerciseId == exerciseId).toList()
      ..sort((a, b) => a.setNumber.compareTo(b.setNumber));

  WorkoutLog? getLastWorkoutForSessionType(String sessionTypeId) {
    final filtered = _workoutLogs.where((w) => w.sessionTypeId == sessionTypeId && w.isCompleted).toList();
    if (filtered.isEmpty) return null;
    filtered.sort((a, b) => b.startTime.compareTo(a.startTime));
    return filtered.first;
  }

  List<SetLog> getSuggestedSetsForExercise(String sessionTypeId, String exerciseId) {
    final completed = _workoutLogs
        .where((w) => w.sessionTypeId == sessionTypeId && w.isCompleted)
        .toList()
      ..sort((a, b) => b.startTime.compareTo(a.startTime));
    for (final workout in completed) {
      final sets = getSetsForExerciseInWorkout(workout.id, exerciseId);
      if (sets.isNotEmpty) return sets;
    }
    return [];
  }

  /// Returns the next session template id for a given program.
  ///
  /// If the program has `maxCycles`, this returns `null` once the max number
  /// of sessions has been completed.
  String? getNextSessionForProgram(Program program, List<SessionType> cycle) {
    if (cycle.isEmpty) return null;

    final completedForProgram = _workoutLogs
        .where((w) => w.isCompleted && w.programId == program.id)
        .toList()
      ..sort((a, b) => b.startTime.compareTo(a.startTime));

    final completedCount = completedForProgram.length;
    final maxCycles = program.maxCycles;
    if (maxCycles != null && maxCycles > 0) {
      final totalAllowedSessions = maxCycles * cycle.length;
      if (completedCount >= totalAllowedSessions) return null;
    }

    if (completedForProgram.isEmpty) return cycle.first.id;

    final lastWorkout = completedForProgram.first;
    final lastIndex = cycle.indexWhere((s) => s.id == lastWorkout.sessionTypeId);
    if (lastIndex == -1) return cycle.first.id;

    final nextIndex = (lastIndex + 1) % cycle.length;
    return cycle[nextIndex].id;
  }

  /// Backwards-compatible helper: infinite cycles.
  String? getNextSessionInCycle(List<SessionType> cycle) {
    if (cycle.isEmpty) return null;
    if (_workoutLogs.isEmpty) return cycle.first.id;

    final completedWorkouts = _workoutLogs.where((w) => w.isCompleted).toList();
    if (completedWorkouts.isEmpty) return cycle.first.id;

    completedWorkouts.sort((a, b) => b.startTime.compareTo(a.startTime));
    final lastWorkout = completedWorkouts.first;

    final lastIndex = cycle.indexWhere((s) => s.id == lastWorkout.sessionTypeId);
    if (lastIndex == -1) return cycle.first.id;

    final nextIndex = (lastIndex + 1) % cycle.length;
    return cycle[nextIndex].id;
  }

  List<WorkoutLog> getWorkoutsInDateRange(DateTime start, DateTime end) => 
    _workoutLogs.where((w) => w.isCompleted && _isWithinInclusive(w.startTime, start, end)).toList()
      ..sort((a, b) => b.startTime.compareTo(a.startTime));

  static bool _isWithinInclusive(DateTime value, DateTime start, DateTime end) {
    final v = value.toUtc();
    final s = start.toUtc();
    final e = end.toUtc();
    if (v.isAtSameMomentAs(s) || v.isAtSameMomentAs(e)) return true;
    return v.isAfter(s) && v.isBefore(e);
  }

  List<WorkoutLog> getCompletedWorkouts({DateTime? start, DateTime? end, String? sessionTypeId}) {
    final completed = _workoutLogs.where((w) => w.isCompleted).toList();
    final filtered = completed.where((w) {
      if (sessionTypeId != null && w.sessionTypeId != sessionTypeId) return false;
      if (start != null && end != null && !_isWithinInclusive(w.startTime, start, end)) return false;
      return true;
    }).toList();
    filtered.sort((a, b) => a.startTime.compareTo(b.startTime));
    return filtered;
  }

  /// Time series points (date + value), returned in ascending date order.
  ///
  /// Uses a record type to avoid extra models.
  List<({DateTime date, double value})> getExerciseTopSetWeightSeries({
    required String exerciseId,
    DateTime? start,
    DateTime? end,
    String? sessionTypeId,
  }) {
    final workouts = getCompletedWorkouts(start: start, end: end, sessionTypeId: sessionTypeId);
    final points = <({DateTime date, double value})>[];
    for (final w in workouts) {
      final sets = getSetsForExerciseInWorkout(w.id, exerciseId);
      if (sets.isEmpty) continue;
      sets.sort((a, b) => b.weight.compareTo(a.weight));
      points.add((date: w.startTime, value: sets.first.weight));
    }
    return points;
  }

  List<({DateTime date, double value})> getExerciseEstimatedOneRmSeries({
    required String exerciseId,
    DateTime? start,
    DateTime? end,
    String? sessionTypeId,
  }) {
    final workouts = getCompletedWorkouts(start: start, end: end, sessionTypeId: sessionTypeId);
    final points = <({DateTime date, double value})>[];
    for (final w in workouts) {
      final sets = getSetsForExerciseInWorkout(w.id, exerciseId);
      if (sets.isEmpty) continue;
      sets.sort((a, b) => b.estimatedOneRepMax.compareTo(a.estimatedOneRepMax));
      points.add((date: w.startTime, value: sets.first.estimatedOneRepMax));
    }
    return points;
  }

  List<({DateTime date, double value})> getExerciseTonnageSeries({
    required String exerciseId,
    DateTime? start,
    DateTime? end,
    String? sessionTypeId,
  }) {
    final workouts = getCompletedWorkouts(start: start, end: end, sessionTypeId: sessionTypeId);
    final points = <({DateTime date, double value})>[];
    for (final w in workouts) {
      final sets = getSetsForExerciseInWorkout(w.id, exerciseId);
      if (sets.isEmpty) continue;
      final tonnage = sets.fold<double>(0, (sum, s) => sum + s.volume);
      points.add((date: w.startTime, value: tonnage));
    }
    return points;
  }

  List<({DateTime date, double value})> getExerciseRpeTrendSeries({
    required String exerciseId,
    DateTime? start,
    DateTime? end,
    String? sessionTypeId,
  }) {
    final workouts = getCompletedWorkouts(start: start, end: end, sessionTypeId: sessionTypeId);
    final points = <({DateTime date, double value})>[];
    for (final w in workouts) {
      final sets = getSetsForExerciseInWorkout(w.id, exerciseId).where((s) => (s.rpe ?? 0) > 0).toList();
      if (sets.isEmpty) continue;
      final avg = sets.fold<double>(0, (sum, s) => sum + (s.rpe ?? 0)) / sets.length;
      points.add((date: w.startTime, value: avg));
    }
    return points;
  }

  /// Rep PRs at a fixed weight over time.
  ///
  /// `toleranceKg` allows matching weights within +/- tolerance.
  List<({DateTime date, double value})> getExerciseRepPrAtWeightSeries({
    required String exerciseId,
    required double targetWeightKg,
    double toleranceKg = 0.5,
    DateTime? start,
    DateTime? end,
    String? sessionTypeId,
  }) {
    if (targetWeightKg <= 0) return const [];
    final workouts = getCompletedWorkouts(start: start, end: end, sessionTypeId: sessionTypeId);
    final points = <({DateTime date, double value})>[];
    for (final w in workouts) {
      final sets = getSetsForExerciseInWorkout(w.id, exerciseId)
          .where((s) => (s.weight - targetWeightKg).abs() <= toleranceKg)
          .toList();
      if (sets.isEmpty) continue;
      sets.sort((a, b) => b.reps.compareTo(a.reps));
      points.add((date: w.startTime, value: sets.first.reps.toDouble()));
    }
    return points;
  }

  List<({DateTime date, double value})> getWorkoutRpeTrendSeries({
    DateTime? start,
    DateTime? end,
    String? sessionTypeId,
  }) {
    final workouts = getCompletedWorkouts(start: start, end: end, sessionTypeId: sessionTypeId);
    final points = <({DateTime date, double value})>[];
    for (final w in workouts) {
      final sets = getSetsForWorkout(w.id).where((s) => (s.rpe ?? 0) > 0).toList();
      if (sets.isEmpty) continue;
      final avg = sets.fold<double>(0, (sum, s) => sum + (s.rpe ?? 0)) / sets.length;
      points.add((date: w.startTime, value: avg));
    }
    return points;
  }

  /// Optional fatigue index derived from workout volume and RPE.
  ///
  /// Simple model: fatigue = totalTonnage * avgRpe.
  List<({DateTime date, double value})> getWorkoutFatigueIndexSeries({
    DateTime? start,
    DateTime? end,
    String? sessionTypeId,
  }) {
    final workouts = getCompletedWorkouts(start: start, end: end, sessionTypeId: sessionTypeId);
    final points = <({DateTime date, double value})>[];
    for (final w in workouts) {
      final sets = getSetsForWorkout(w.id);
      if (sets.isEmpty) continue;
      final total = sets.fold<double>(0, (sum, s) => sum + s.volume);
      final rpeSets = sets.where((s) => (s.rpe ?? 0) > 0).toList();
      final avgRpe = rpeSets.isEmpty
          ? 7.0
          : rpeSets.fold<double>(0, (sum, s) => sum + (s.rpe ?? 0)) / rpeSets.length;
      points.add((date: w.startTime, value: total * avgRpe));
    }
    return points;
  }

  List<({DateTime date, double value})> getWorkoutTonnageSeries({
    DateTime? start,
    DateTime? end,
    String? sessionTypeId,
  }) {
    final workouts = getCompletedWorkouts(start: start, end: end, sessionTypeId: sessionTypeId);
    final points = <({DateTime date, double value})>[];
    for (final w in workouts) {
      final sets = getSetsForWorkout(w.id);
      if (sets.isEmpty) continue;
      final total = sets.fold<double>(0, (sum, s) => sum + s.volume);
      points.add((date: w.startTime, value: total));
    }
    return points;
  }

  /// Weekly volume (tonnage) per muscle group.
  ///
  /// Returns a map keyed by the week's Monday (local time), with per-muscle volume totals.
  Map<DateTime, Map<String, double>> getWeeklyVolumeByMuscleGroup({
    required Map<String, String> exerciseIdToMuscleGroup,
    DateTime? start,
    DateTime? end,
    String? sessionTypeId,
  }) {
    final workouts = getCompletedWorkouts(start: start, end: end, sessionTypeId: sessionTypeId);
    final result = <DateTime, Map<String, double>>{};

    DateTime weekStartMonday(DateTime dt) {
      final local = dt.toLocal();
      final monday = local.subtract(Duration(days: local.weekday - DateTime.monday));
      return DateTime(monday.year, monday.month, monday.day);
    }

    for (final w in workouts) {
      final ws = weekStartMonday(w.startTime);
      final byMuscle = result.putIfAbsent(ws, () => <String, double>{});
      final sets = getSetsForWorkout(w.id);
      for (final s in sets) {
        final mg = exerciseIdToMuscleGroup[s.exerciseId] ?? 'General';
        byMuscle[mg] = (byMuscle[mg] ?? 0) + s.volume;
      }
    }
    return result;
  }

  List<WorkoutLog> getRecentWorkouts({int limit = 10}) {
    final completed = _workoutLogs.where((w) => w.isCompleted).toList();
    completed.sort((a, b) => b.startTime.compareTo(a.startTime));
    return completed.take(limit).toList();
  }

  Map<String, double> getExerciseProgressionData(String exerciseId, {int daysBack = 90}) {
    final cutoffDate = DateTime.now().subtract(Duration(days: daysBack));
    final relevantWorkouts = _workoutLogs.where((w) => w.isCompleted && w.startTime.isAfter(cutoffDate)).toList();
    relevantWorkouts.sort((a, b) => a.startTime.compareTo(b.startTime));

    final Map<String, double> progressionData = {};

    for (final workout in relevantWorkouts) {
      final sets = getSetsForExerciseInWorkout(workout.id, exerciseId);
      if (sets.isEmpty) continue;

      sets.sort((a, b) => b.estimatedOneRepMax.compareTo(a.estimatedOneRepMax));
      final topSet = sets.first;
      
      final dateKey = workout.startTime.toIso8601String().split('T')[0];
      progressionData[dateKey] = topSet.estimatedOneRepMax;
    }

    return progressionData;
  }

  double getTotalVolumeForDateRange(DateTime start, DateTime end, {String? exerciseId}) {
    final workouts = getWorkoutsInDateRange(start, end);
    double totalVolume = 0;

    for (final workout in workouts) {
      final sets = exerciseId != null 
        ? getSetsForExerciseInWorkout(workout.id, exerciseId)
        : getSetsForWorkout(workout.id);
      
      for (final set in sets) {
        totalVolume += set.volume;
      }
    }

    return totalVolume;
  }

  /// Estimates calories for a workout session without needing per-exercise calorie math.
  ///
  /// Model:
  /// - Base MET for resistance training
  /// - Adjust MET using an intensity factor derived from perceived exertion targets
  ///   (early RPE and last RPE from the exercise templates)
  /// - Calories = MET * 3.5 * weightKg / 200 * minutes
  ///
  /// Returns `null` if required inputs are missing.
  double? estimateCaloriesForWorkout({
    required WorkoutLog workout,
    required List<Exercise> exercises,
    required double? weightKg,
  }) {
    final duration = workout.duration;
    if (duration == null) return null;
    if (weightKg == null || weightKg <= 0) return null;

    final minutes = duration.inSeconds / 60.0;
    if (minutes <= 0.1) return null;

    final (earlyAvg, lastAvg) = _averageEarlyAndLastRpe(exercises);
    final intensityFactor = _rpeIntensityFactor(earlyAvg: earlyAvg, lastAvg: lastAvg);

    // Resistance training general: ~3.5 MET (moderate). We refine it via RPE.
    const baseMet = 3.5;
    final met = baseMet * intensityFactor;

    // Standard MET kcal equation.
    final kcal = met * 3.5 * weightKg / 200.0 * minutes;
    if (kcal.isNaN || kcal.isInfinite || kcal <= 0) return null;
    return kcal;
  }

  (double? earlyAvg, double? lastAvg) _averageEarlyAndLastRpe(List<Exercise> exercises) {
    final early = <double>[];
    final last = <double>[];

    for (final e in exercises) {
      final er = e.earlySetRpe;
      final lr = e.lastSetRpe;
      if (er != null && er > 0) early.add(er);
      if (lr != null && lr > 0) last.add(lr);
    }

    double? avg(List<double> values) {
      if (values.isEmpty) return null;
      return values.reduce((a, b) => a + b) / values.length;
    }

    return (avg(early), avg(last));
  }

  double _rpeIntensityFactor({required double? earlyAvg, required double? lastAvg}) {
    // RPE scale is typically 1–10.
    // If missing, assume a fairly typical hypertrophy effort.
    final e = (earlyAvg ?? lastAvg ?? 7.0).clamp(1.0, 10.0);
    final l = (lastAvg ?? earlyAvg ?? 7.0).clamp(1.0, 10.0);
    final mid = (e + l) / 2.0;

    // Base around 1.0 at ~RPE 7.
    // - Lower mid RPE reduces MET
    // - Higher mid RPE increases MET
    // - A positive slope (last > early) adds a small bump (fatigue/effort ramp)
    final midAdj = (mid - 7.0) * 0.06; // +/- ~0.18 across 4 RPE points
    final slopeAdj = (l - e) * 0.02; // +/- ~0.10 max typical

    final raw = 1.0 + midAdj + slopeAdj;
    return raw.clamp(0.75, 1.30);
  }
}
