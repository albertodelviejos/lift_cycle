import 'package:flutter/foundation.dart';
import 'package:lift_cycle/models/exercise.dart';
import 'package:lift_cycle/supabase/supabase_config.dart';

class ExerciseService extends ChangeNotifier {
  List<Exercise> _exercises = [];
  bool _isLoading = false;

  List<Exercise> get exercises => _exercises;
  bool get isLoading => _isLoading;

  void clear() {
    _exercises = [];
    _isLoading = false;
    notifyListeners();
  }

  Future<void> loadExercises(String userId) async {
    _isLoading = true;
    notifyListeners();

    try {
      final data = await SupabaseService.select(
        'exercises',
        filters: {'user_id': userId},
        orderBy: 'name',
        ascending: true,
      );

      _exercises = data.map((json) => Exercise.fromJson(json)).toList();
    } catch (e) {
      debugPrint('Failed to load exercises: $e');
      _exercises = [];
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void _warnIfExerciseNotPersisted(Exercise intended, Exercise stored) {
    final missing = <String>[];
    if (intended.videoUrl != null && stored.videoUrl == null) missing.add('video_url');
    if (intended.lastSetIntensityTechnique != null && stored.lastSetIntensityTechnique == null) {
      missing.add('last_set_intensity_technique');
    }
    if (intended.warmupSets != null && stored.warmupSets == null) missing.add('warmup_sets');
    if (intended.workingSets != null && stored.workingSets == null) missing.add('working_sets');
    if (intended.repsMin != null && stored.repsMin == null) missing.add('reps_min');
    if (intended.repsMax != null && stored.repsMax == null) missing.add('reps_max');
    if (intended.earlySetRpe != null && stored.earlySetRpe == null) missing.add('early_set_rpe');
    if (intended.lastSetRpe != null && stored.lastSetRpe == null) missing.add('last_set_rpe');
    if (intended.restSeconds != null && stored.restSeconds == null) missing.add('rest_seconds');
    if (intended.notes != null && stored.notes == null) missing.add('notes');

    if (missing.isNotEmpty) {
      debugPrint(
        'ExerciseService: some exercise fields were not persisted. Likely missing columns in Supabase table "exercises": $missing',
      );
    }
  }

  /// Inserts an exercise and returns the stored representation from Supabase.
  ///
  /// Note: SupabaseService may drop unknown columns if your table schema is
  /// missing fields. Returning the stored row helps keep the app state aligned
  /// with what is actually persisted.
  Future<Exercise> addExercise(Exercise exercise) async {
    try {
      final results = await SupabaseService.insert('exercises', exercise.toJson());
      final stored = results.isNotEmpty ? Exercise.fromJson(results.first) : exercise;
      _warnIfExerciseNotPersisted(exercise, stored);
      _exercises.add(stored);
      notifyListeners();
      return stored;
    } catch (e) {
      debugPrint('Failed to add exercise: $e');
      rethrow;
    }
  }

  /// Updates an exercise and returns the stored representation from Supabase.
  Future<Exercise> updateExercise(Exercise exercise) async {
    try {
      final results = await SupabaseService.update(
        'exercises',
        exercise.toJson(),
        filters: {'id': exercise.id},
      );

      final stored = results.isNotEmpty ? Exercise.fromJson(results.first) : exercise;
      _warnIfExerciseNotPersisted(exercise, stored);
      
      final index = _exercises.indexWhere((e) => e.id == exercise.id);
      if (index != -1) {
        _exercises[index] = stored;
        notifyListeners();
      }
      return stored;
    } catch (e) {
      debugPrint('Failed to update exercise: $e');
      rethrow;
    }
  }

  Future<void> deleteExercise(String exerciseId) async {
    try {
      await SupabaseService.delete('exercises', filters: {'id': exerciseId});
      _exercises.removeWhere((e) => e.id == exerciseId);
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to delete exercise: $e');
      rethrow;
    }
  }

  Exercise? getExerciseById(String id) => _exercises.where((e) => e.id == id).firstOrNull;

  /// Returns exercises in the same order as [ids].
  ///
  /// Any unknown ids are skipped (e.g., exercise deleted).
  List<Exercise> getExercisesByIds(List<String> ids) {
    if (ids.isEmpty || _exercises.isEmpty) return const [];
    final map = <String, Exercise>{for (final e in _exercises) e.id: e};
    final out = <Exercise>[];
    for (final id in ids) {
      final e = map[id];
      if (e != null) out.add(e);
    }
    return out;
  }
}
