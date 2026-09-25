import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import 'package:lift_cycle/models/nutrition.dart';
import 'package:lift_cycle/supabase/supabase_config.dart';
import 'package:lift_cycle/services/streak_service.dart';

class NutritionService extends ChangeNotifier {
  String? _userId;
  int _generation = 0;
  bool isLoading = false;
  String? error;
  List<NutritionFood> foods = [];
  List<NutritionEntry> entries = [];
  NutritionGoal? goal;
  bool isComplete = false;
  String selectedDate = nutritionDate(DateTime.now());

  Nutrients get total =>
      entries.fold(const Nutrients(), (sum, e) => sum + e.nutrients);

  void clear() {
    _generation++;
    _userId = null;
    foods = [];
    entries = [];
    goal = null;
    isComplete = false;
    isLoading = false;
    error = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _all(String table, String userId,
      {String? date}) async {
    final rows = <Map<String, dynamic>>[];
    for (var offset = 0;; offset += 500) {
      var query =
          SupabaseConfig.client.from(table).select().eq('user_id', userId);
      if (date != null) query = query.eq('date', date);
      final page = await query.order('id').range(offset, offset + 499);
      rows.addAll(page);
      if (page.length < 500) return rows;
    }
  }

  Future<void> loadDay(String userId, DateTime date) async {
    final generation = ++_generation;
    _userId = userId;
    selectedDate = nutritionDate(date);
    entries = [];
    foods = [];
    goal = null;
    isComplete = false;
    error = null;
    isLoading = true;
    notifyListeners();
    try {
      final client = SupabaseConfig.client;
      final results = await Future.wait([
        _all('nutrition_entries', userId, date: selectedDate),
        _all('nutrition_foods', userId),
        client
            .from('nutrition_goals')
            .select()
            .eq('user_id', userId)
            .lte('date', selectedDate)
            .order('date', ascending: false)
            .limit(1),
        client
            .from('nutrition_days')
            .select()
            .eq('user_id', userId)
            .eq('date', selectedDate),
      ]);
      if (generation != _generation) return;
      entries = results[0].map(NutritionEntry.fromJson).toList();
      foods = results[1].map(NutritionFood.fromJson).toList()
        ..sort((a, b) => a.name.compareTo(b.name));
      goal =
          results[2].isEmpty ? null : NutritionGoal.fromJson(results[2].first);
      isComplete =
          results[3].isNotEmpty && results[3].first['is_complete'] == true;
    } catch (_) {
      if (generation == _generation) {
        error =
            'No se pudo cargar la alimentación. Comprueba la conexión e inténtalo de nuevo.';
      }
    } finally {
      if (generation == _generation) {
        isLoading = false;
        notifyListeners();
      }
    }
  }

  String get _owner {
    final owner = SupabaseConfig.auth.currentUser?.id;
    if (owner == null || owner != _userId) throw StateError('Session changed');
    return owner;
  }

  Future<void> _reload(String owner, String date) async {
    if (_userId == owner && selectedDate == date) {
      await loadDay(owner, DateTime.parse(date));
    }
  }

  Future<void> saveEntry(NutritionEntry entry) async {
    if (entry.name.trim().isEmpty ||
        !entry.nutrients.isValid ||
        !entry.quantity.isFinite ||
        entry.quantity <= 0 ||
        !nutritionMeals.contains(entry.meal) ||
        !nutritionUnits.contains(entry.unit)) {
      throw ArgumentError('Invalid nutrition entry');
    }
    final owner = _owner;
    // The editor keeps its UUID across retries after a lost response.
    await SupabaseConfig.client
        .from('nutrition_entries')
        .upsert({...entry.toJson(), 'user_id': owner});
    await _reload(owner, entry.date);
    await StreakService.instance.refresh(owner);
  }

  Future<void> saveEntries(List<NutritionEntry> values) async {
    if (values.isEmpty ||
        values.any((e) =>
            !e.nutrients.isValid || e.quantity <= 0 || !e.quantity.isFinite)) {
      throw ArgumentError('Invalid entries');
    }
    final owner = _owner;
    final date = selectedDate;
    await SupabaseConfig.client
        .from('nutrition_entries')
        .upsert(values.map((e) => {...e.toJson(), 'user_id': owner}).toList());
    await _reload(owner, date);
    await StreakService.instance.refresh(owner);
  }

  /// Entries logged on another day, for repeating a meal.
  Future<List<NutritionEntry>> entriesOn(String date) async =>
      (await _all('nutrition_entries', _owner, date: date))
          .map(NutritionEntry.fromJson)
          .toList();

  /// Copies entries into the selected day as new rows, keeping their meal.
  Future<void> repeatEntries(List<NutritionEntry> from) => saveEntries(from
      .map((e) => NutritionEntry(
          id: const Uuid().v4(),
          date: selectedDate,
          meal: e.meal,
          name: e.name,
          unit: e.unit,
          quantity: e.quantity,
          nutrients: e.nutrients,
          source: e.source))
      .toList());

  Future<void> deleteEntry(NutritionEntry entry) async {
    final owner = _owner;
    await SupabaseConfig.client
        .from('nutrition_entries')
        .delete()
        .eq('id', entry.id)
        .eq('user_id', owner);
    await _reload(owner, entry.date);
    await StreakService.instance.refresh(owner);
  }

  Future<void> saveFood(NutritionFood food) async {
    if (food.name.trim().isEmpty ||
        !food.nutrients.isValid ||
        !food.baseQuantity.isFinite ||
        food.baseQuantity <= 0 ||
        !nutritionUnits.contains(food.unit)) {
      throw ArgumentError('Invalid food');
    }
    final owner = _owner;
    final date = selectedDate;
    await SupabaseConfig.client
        .from('nutrition_foods')
        .upsert({...food.toJson(), 'user_id': owner});
    await _reload(owner, date);
  }

  Future<void> deleteFood(NutritionFood food) async {
    final owner = _owner;
    final date = selectedDate;
    await SupabaseConfig.client
        .from('nutrition_foods')
        .delete()
        .eq('id', food.id)
        .eq('user_id', owner);
    await _reload(owner, date);
  }

  Future<void> saveGoal(NutritionGoal value) async {
    if (!value.nutrients.isValid || value.nutrients.calories <= 0) {
      throw ArgumentError('Invalid goal');
    }
    final owner = _owner;
    await SupabaseConfig.client.from('nutrition_goals').upsert({
      'user_id': owner,
      'date': value.date,
      ...value.nutrients.toJson(),
    }, onConflict: 'user_id,date');
    await _reload(owner, value.date);
  }

  Future<void> setComplete(bool value) async {
    final owner = _owner;
    final date = selectedDate;
    await SupabaseConfig.client.from('nutrition_days').upsert({
      'user_id': owner,
      'date': date,
      'is_complete': value,
    }, onConflict: 'user_id,date');
    await _reload(owner, date);
  }
}
