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

  /// Inserts an exercise and returns the stored representation.
  Future<Exercise> addExercise(Exercise exercise) async {
    try {
      final results = await SupabaseService.insert('exercises', exercise.toJson());
      final stored = Exercise.fromJson(results.single);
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

      final stored = Exercise.fromJson(results.single);
      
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
