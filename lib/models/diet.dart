import 'package:lift_cycle/models/nutrition.dart';

class DietProposal {
  final String id, reply;
  final List<NutritionRecipe> recipes;
  final List<Map<String, dynamic>> changes;
  final Nutrients? goal;
  DietProposal(Map<String, dynamic> data, this.id)
      : reply = data['reply'] as String,
        recipes = (data['recipes'] as List)
            .asMap()
            .entries
            .map((e) => NutritionRecipe.fromJson({
                  ...Map<String, dynamic>.from(e.value),
                  'id': 'draft:${e.key}',
                  'servings': 1
                }))
            .toList(),
        changes = (data['changes'] as List)
            .map((c) => Map<String, dynamic>.from(c))
            .toList(),
        goal = data['goal'] == null
            ? null
            : Nutrients.fromJson(Map<String, dynamic>.from(data['goal']));
  bool get hasChanges => changes.isNotEmpty || goal != null;
  PlannedMeal? replacement(Map<String, dynamic> change) {
    final index = change['recipe'] as int;
    if (index < 0) return null;
    final recipe = recipes[index];
    final servings = (change['servings'] as num).toDouble();
    return PlannedMeal(
        id: 'draft:${change['date']}:${change['meal']}',
        date: change['date'] as String,
        meal: change['meal'] as String,
        name: recipe.name,
        instructions: recipe.instructions,
        servings: servings,
        ingredients: recipe.ingredients.map((i) => i.scale(servings)).toList());
  }

  List<PlannedMeal> preview(List<PlannedMeal> current) {
    final result = [...current];
    for (final change in changes) {
      result.removeWhere(
          (p) => p.date == change['date'] && p.meal == change['meal']);
      final next = replacement(change);
      if (next != null) result.add(next);
    }
    result.sort((a, b) => a.date.compareTo(b.date));
    return result;
  }
}
