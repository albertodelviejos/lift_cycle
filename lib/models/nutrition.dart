/// Calendar dates deliberately stay local: a meal must not move days in UTC.
String nutritionDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

double? nutritionNumber(String value) {
  final number = double.tryParse(value.trim().replaceAll(',', '.'));
  return number != null && number.isFinite && number >= 0 ? number : null;
}

class Nutrients {
  final double calories, protein, carbs, fat;
  const Nutrients(
      {this.calories = 0, this.protein = 0, this.carbs = 0, this.fat = 0});
  bool get isValid => [calories, protein, carbs, fat]
      .every((v) => v.isFinite && v >= 0 && v <= 1000000);
  Nutrients scale(double factor) => Nutrients(
      calories: calories * factor,
      protein: protein * factor,
      carbs: carbs * factor,
      fat: fat * factor);
  Nutrients operator +(Nutrients other) => Nutrients(
      calories: calories + other.calories,
      protein: protein + other.protein,
      carbs: carbs + other.carbs,
      fat: fat + other.fat);
  Map<String, dynamic> toJson() => {
        'calories': calories,
        'protein': protein,
        'carbs': carbs,
        'fat': fat,
      };
  factory Nutrients.fromJson(Map<String, dynamic> json) => Nutrients(
      calories: (json['calories'] as num).toDouble(),
      protein: (json['protein'] as num).toDouble(),
      carbs: (json['carbs'] as num).toDouble(),
      fat: (json['fat'] as num).toDouble());
}

/// A user's reusable food. Nutrients describe [baseQuantity] of [unit].
/// Volume and weight are never implicitly converted into one another.
class NutritionFood {
  final String id, name, unit;
  final double baseQuantity;
  final Nutrients nutrients;
  const NutritionFood(
      {required this.id,
      required this.name,
      required this.unit,
      required this.baseQuantity,
      required this.nutrients});
  Nutrients forQuantity(double quantity) {
    if (!baseQuantity.isFinite ||
        baseQuantity <= 0 ||
        !quantity.isFinite ||
        quantity <= 0 ||
        !nutrients.isValid) {
      throw ArgumentError('Invalid food quantity');
    }
    return nutrients.scale(quantity / baseQuantity);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'unit': unit,
        'base_quantity': baseQuantity,
        ...nutrients.toJson(),
      };
  factory NutritionFood.fromJson(Map<String, dynamic> json) => NutritionFood(
        id: json['id'] as String,
        name: json['name'] as String,
        unit: json['unit'] as String,
        baseQuantity: (json['base_quantity'] as num).toDouble(),
        nutrients: Nutrients.fromJson(json),
      );
}

class NutritionEntry {
  final String id, date, meal, name, unit;
  final String source;
  final double quantity;

  /// Snapshot for the entire logged quantity, independent of the food catalog.
  final Nutrients nutrients;
  const NutritionEntry(
      {required this.id,
      required this.date,
      required this.meal,
      required this.name,
      required this.unit,
      required this.quantity,
      required this.nutrients,
      this.source = 'manual'});
  NutritionEntry withQuantity(double value) {
    if (!value.isFinite || value <= 0 || quantity <= 0) {
      throw ArgumentError('Invalid entry quantity');
    }
    return NutritionEntry(
        id: id,
        date: date,
        meal: meal,
        name: name,
        unit: unit,
        quantity: value,
        nutrients: nutrients.scale(value / quantity),
        source: source);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'meal': meal,
        'name': name,
        'unit': unit,
        'quantity': quantity,
        'source': source,
        ...nutrients.toJson(),
      };
  factory NutritionEntry.fromJson(Map<String, dynamic> json) => NutritionEntry(
        id: json['id'] as String,
        date: json['date'] as String,
        meal: json['meal'] as String,
        name: json['name'] as String,
        unit: json['unit'] as String,
        quantity: (json['quantity'] as num).toDouble(),
        source: json['source'] as String? ?? 'manual',
        nutrients: Nutrients.fromJson(json),
      );
}

class NutritionGoal {
  final String date;
  final Nutrients nutrients;
  const NutritionGoal({required this.date, required this.nutrients});
  factory NutritionGoal.fromJson(Map<String, dynamic> json) => NutritionGoal(
      date: json['date'] as String, nutrients: Nutrients.fromJson(json));
}

const nutritionMeals = ['Desayuno', 'Comida', 'Cena', 'Snacks'];
const nutritionUnits = ['g', 'ml', 'porción'];

// The stored values above are part of the database contract (CHECK
// constraints, the nutrition assistant schema); only their labels are shown.
const _mealLabels = {
  'Desayuno': 'Breakfast',
  'Comida': 'Lunch',
  'Cena': 'Dinner',
  'Snacks': 'Snacks',
};
const _unitLabels = {'porción': 'serving'};

String mealLabel(String meal) => _mealLabels[meal] ?? meal;
String unitLabel(String unit) => _unitLabels[unit] ?? unit;

class RecipeIngredient {
  final String name, unit;
  final double quantity;
  final Nutrients nutrients;
  const RecipeIngredient(
      {required this.name,
      required this.unit,
      required this.quantity,
      required this.nutrients});
  RecipeIngredient scale(double factor) => RecipeIngredient(
      name: name,
      unit: unit,
      quantity: quantity * factor,
      nutrients: nutrients.scale(factor));
  Map<String, dynamic> toJson() =>
      {'name': name, 'unit': unit, 'quantity': quantity, ...nutrients.toJson()};
  factory RecipeIngredient.fromJson(Map<String, dynamic> json) =>
      RecipeIngredient(
          name: json['name'] as String,
          unit: json['unit'] as String,
          quantity: (json['quantity'] as num).toDouble(),
          nutrients: Nutrients.fromJson(json));
}

class NutritionRecipe {
  final String id, name, instructions;
  final double servings;
  final double? cookedWeight;
  final List<RecipeIngredient> ingredients;
  const NutritionRecipe(
      {required this.id,
      required this.name,
      required this.servings,
      required this.ingredients,
      this.instructions = '',
      this.cookedWeight});
  Nutrients get total =>
      ingredients.fold(const Nutrients(), (sum, i) => sum + i.nutrients);
  NutritionFood get asFood => NutritionFood(
      id: id,
      name: name,
      unit: 'porción',
      baseQuantity: 1,
      nutrients: total.scale(1 / servings));
  NutritionFood get asGrams => NutritionFood(
      id: id,
      name: name,
      unit: 'g',
      baseQuantity: 100,
      nutrients: total.scale(100 / cookedWeight!));
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'servings': servings,
        'instructions': instructions,
        'cooked_weight': cookedWeight,
        'ingredients': ingredients.map((i) => i.toJson()).toList()
      };
  factory NutritionRecipe.fromJson(Map<String, dynamic> json) =>
      NutritionRecipe(
          id: json['id'] as String,
          name: json['name'] as String,
          servings: (json['servings'] as num).toDouble(),
          instructions: json['instructions'] as String? ?? '',
          cookedWeight: (json['cooked_weight'] as num?)?.toDouble(),
          ingredients: (json['ingredients'] as List)
              .map((i) =>
                  RecipeIngredient.fromJson(Map<String, dynamic>.from(i)))
              .toList());
}

class PlannedMeal {
  final String id, date, meal, name, instructions;
  final double servings;
  final List<RecipeIngredient> ingredients;
  const PlannedMeal(
      {required this.id,
      required this.date,
      required this.meal,
      required this.name,
      required this.servings,
      required this.ingredients,
      this.instructions = ''});
  Nutrients get total =>
      ingredients.fold(const Nutrients(), (sum, i) => sum + i.nutrients);
  NutritionEntry get entry => NutritionEntry(
      id: id,
      date: date,
      meal: meal,
      name: name,
      unit: 'porción',
      quantity: servings,
      nutrients: total);
  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'meal': meal,
        'name': name,
        'servings': servings,
        'instructions': instructions,
        'ingredients': ingredients.map((i) => i.toJson()).toList()
      };
  factory PlannedMeal.fromJson(Map<String, dynamic> json) => PlannedMeal(
      id: json['id'] as String,
      date: json['date'] as String,
      meal: json['meal'] as String,
      name: json['name'] as String,
      instructions: json['instructions'] as String? ?? '',
      servings: (json['servings'] as num).toDouble(),
      ingredients: (json['ingredients'] as List)
          .map((i) => RecipeIngredient.fromJson(Map<String, dynamic>.from(i)))
          .toList());
}

/// Only identical names and units are combined. No guessed density/portion size.
List<RecipeIngredient> shoppingIngredients(Iterable<PlannedMeal> plans) {
  final grouped = <String, RecipeIngredient>{};
  for (final plan in plans) {
    for (final ingredient in plan.ingredients) {
      final key = '${ingredient.name.trim().toLowerCase()}|${ingredient.unit}';
      final previous = grouped[key];
      grouped[key] = previous == null
          ? ingredient
          : RecipeIngredient(
              name: previous.name,
              unit: previous.unit,
              quantity: previous.quantity + ingredient.quantity,
              nutrients: previous.nutrients + ingredient.nutrients);
    }
  }
  return grouped.values.toList()..sort((a, b) => a.name.compareTo(b.name));
}

String shoppingKey(RecipeIngredient item) =>
    '${item.name.trim().toLowerCase()}|${item.unit}|${item.quantity.toStringAsFixed(3)}';
