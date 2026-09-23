import 'package:flutter_test/flutter_test.dart';
import 'package:lift_cycle/models/nutrition.dart';
import 'package:lift_cycle/models/nutrition_review.dart';
import 'package:lift_cycle/services/nutrition_capture_service.dart';

void main() {
  test('recipe portions, cooked grams, and shopping units stay consistent', () {
    const rice = RecipeIngredient(
        name: 'Rice',
        unit: 'g',
        quantity: 200,
        nutrients: Nutrients(calories: 720));
    const recipe = NutritionRecipe(
        id: 'r',
        name: 'Rice dish',
        servings: 4,
        cookedWeight: 600,
        ingredients: [rice]);
    expect(recipe.asFood.forQuantity(1).calories, 180);
    expect(recipe.asGrams.forQuantity(150).calories, 180);
    final plan = PlannedMeal(
        id: 'p',
        date: '2026-09-23',
        meal: 'Comida',
        name: recipe.name,
        servings: 2,
        ingredients: recipe.ingredients.map((i) => i.scale(.5)).toList());
    const other = PlannedMeal(
        id: 'q',
        date: '2026-09-24',
        meal: 'Cena',
        name: 'Other',
        servings: 1,
        ingredients: [
          RecipeIngredient(
              name: 'Rice',
              unit: 'porción',
              quantity: 1,
              nutrients: Nutrients(calories: 180))
        ]);
    final list = shoppingIngredients([plan, plan, other]);
    expect(list.length, 2);
    expect(list.firstWhere((i) => i.unit == 'g').quantity, 200);
    expect(list.firstWhere((i) => i.unit == 'porción').quantity, 1);
    expect(plan.entry.nutrients.calories, 360);
    expect(shoppingKey(rice), isNot(shoppingKey(rice.scale(2))));
  });
  test('catalog excludes missing macros instead of silently logging zero', () {
    expect(
        NutritionCaptureService.catalogFood({
          'product_name': 'Incomplete',
          'nutriments': {'energy-kcal_100g': 100}
        }),
        isNull);
    final food = NutritionCaptureService.catalogFood({
      'product_name': 'Milk',
      'nutrition_data_per': '100ml',
      'nutriments': {
        'energy-kcal_100g': 60,
        'proteins_100g': 3,
        'carbohydrates_100g': 5,
        'fat_100g': 3
      }
    })!;
    expect(food.unit, 'ml');
    expect(food.forQuantity(250).calories, 150);
  });
  test('weekly estimate uses full days, pauses for gaps and bounds changes',
      () {
    final today = DateTime(2026, 9, 23);
    final calories = <String, double>{};
    final weights = <String, double>{};
    for (var i = 0; i < 21; i++) {
      final date = nutritionDate(DateTime(2026, 9, 2 + i));
      calories[date] = 2200;
      weights[date] = 80;
    }
    NutritionReview? review(Set<String> complete) => calculateNutritionReview(
        today: today,
        calories: calories,
        completeDays: complete,
        weightsKg: weights,
        currentGoal:
            const Nutrients(calories: 2000, protein: 150, carbs: 200, fat: 60),
        targetWeightKg: 80,
        weeklyRateKg: .25);
    final result = review(calories.keys.toSet())!;
    expect(result.expenditure, closeTo(2200, .0001));
    expect(result.proposed.calories, 2150);
    expect(result.proposed.protein, 150);
    expect(
        result.proposed.carbs * 4 +
            result.proposed.protein * 4 +
            result.proposed.fat * 9,
        result.proposed.calories);
    expect(review(calories.keys.skip(1).toSet()), isNull);
    weights['2026-09-22'] = 90;
    expect(review(calories.keys.toSet()), isNull);
  });
}
