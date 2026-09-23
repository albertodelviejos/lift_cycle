import 'package:flutter/foundation.dart';
import 'package:lift_cycle/models/nutrition.dart';
import 'package:lift_cycle/supabase/supabase_config.dart';

class MealPlanService extends ChangeNotifier {
  List<NutritionRecipe> recipes = [];
  List<PlannedMeal> plans = [];
  Set<String> consumed = {};
  Set<String> checked = {};
  List<Map<String, dynamic>> manualItems = [];
  bool loading = false;
  String? error;
  int _generation = 0;
  String? _user;
  DateTime week = DateTime.now();

  void clear() {
    _generation++;
    _user = null;
    recipes = [];
    plans = [];
    consumed = {};
    checked = {};
    manualItems = [];
    loading = false;
    error = null;
    notifyListeners();
  }

  Future<List<Map<String, dynamic>>> _all(String table, String user,
      {String? start, String? end}) async {
    final rows = <Map<String, dynamic>>[];
    for (var offset = 0;; offset += 500) {
      var query =
          SupabaseConfig.client.from(table).select().eq('user_id', user);
      if (start != null) query = query.gte('date', start);
      if (end != null) query = query.lte('date', end);
      final page = await query.order('id').range(offset, offset + 499);
      rows.addAll(page);
      if (page.length < 500) return rows;
    }
  }

  Future<void> load(String user, DateTime selected) async {
    final generation = ++_generation;
    _user = user;
    week = DateTime(
        selected.year, selected.month, selected.day - selected.weekday + 1);
    loading = true;
    error = null;
    recipes = [];
    plans = [];
    consumed = {};
    checked = {};
    manualItems = [];
    notifyListeners();
    try {
      final start = nutritionDate(week);
      final end = nutritionDate(DateTime(week.year, week.month, week.day + 6));
      final result = await Future.wait([
        _all('nutrition_recipes', user),
        _all('nutrition_plans', user, start: start, end: end),
        _all('nutrition_entries', user, start: start, end: end),
        SupabaseConfig.client
            .from('nutrition_shopping')
            .select()
            .eq('user_id', user)
            .eq('week', start),
      ]);
      if (generation != _generation) return;
      recipes = result[0].map(NutritionRecipe.fromJson).toList()
        ..sort((a, b) => a.name.compareTo(b.name));
      plans = result[1].map(PlannedMeal.fromJson).toList()
        ..sort((a, b) => a.date.compareTo(b.date));
      consumed = result[2].map((e) => e['id'] as String).toSet();
      checked = result[3]
          .where((i) => i['checked'] == true)
          .map((i) => i['item_key'] as String)
          .toSet();
      manualItems = result[3].where((i) => i['manual_name'] != null).toList();
    } catch (_) {
      if (generation == _generation) {
        error = 'No se pudo cargar el menú. Reintenta cuando tengas conexión.';
      }
    } finally {
      if (generation == _generation) {
        loading = false;
        notifyListeners();
      }
    }
  }

  String get owner {
    final id = SupabaseConfig.auth.currentUser?.id;
    if (id == null || id != _user) throw StateError('Session changed');
    return id;
  }

  Future<void> saveRecipe(NutritionRecipe recipe) async {
    final user = owner;
    await SupabaseConfig.client
        .from('nutrition_recipes')
        .upsert({...recipe.toJson(), 'user_id': user});
    if (_user == user) await load(user, week);
  }

  Future<void> deleteRecipe(String id) async {
    final user = owner;
    await SupabaseConfig.client
        .from('nutrition_recipes')
        .delete()
        .eq('user_id', user)
        .eq('id', id);
    if (_user == user) await load(user, week);
  }

  Future<void> savePlan(PlannedMeal plan) async {
    final user = owner;
    await SupabaseConfig.client
        .from('nutrition_plans')
        .upsert({...plan.toJson(), 'user_id': user});
    if (_user == user) await load(user, week);
  }

  Future<void> copyWeek(DateTime target) async {
    owner; // Check that this service still belongs to the signed-in account.
    await SupabaseConfig.client.rpc('copy_nutrition_week', params: {
      'p_source': nutritionDate(week),
      'p_target': nutritionDate(target),
    });
  }

  Future<void> deletePlan(String id) async {
    final user = owner;
    await SupabaseConfig.client
        .from('nutrition_plans')
        .delete()
        .eq('user_id', user)
        .eq('id', id);
    if (_user == user) await load(user, week);
  }

  Future<void> checkItem(String key, bool value, {String? manualName}) async {
    final user = owner;
    await SupabaseConfig.client.from('nutrition_shopping').upsert({
      'user_id': user,
      'week': nutritionDate(week),
      'item_key': key,
      'checked': value,
      if (manualName != null) 'manual_name': manualName,
    }, onConflict: 'user_id,week,item_key');
    if (_user == user) await load(user, week);
  }

  Future<void> deleteManualItem(String key) async {
    final user = owner;
    await SupabaseConfig.client
        .from('nutrition_shopping')
        .delete()
        .eq('user_id', user)
        .eq('week', nutritionDate(week))
        .eq('item_key', key);
    if (_user == user) await load(user, week);
  }
}
