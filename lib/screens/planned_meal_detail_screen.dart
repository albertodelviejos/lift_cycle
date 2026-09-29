import 'package:flutter/material.dart';
import 'package:lift_cycle/models/nutrition.dart';

String _number(double v) => v.toStringAsFixed(v == v.roundToDouble() ? 0 : 1);

/// Read only: quantities already describe the full planned serving, not a recipe
/// base. Opening a meal must never rescale or record it as eaten.
class PlannedMealDetailScreen extends StatelessWidget {
  final PlannedMeal plan;
  const PlannedMealDetailScreen({super.key, required this.plan});

  List<String> get _tips {
    final names = plan.ingredients.map((i) => i.name.toLowerCase()).join(' ');
    final tips = <String>[];
    if (RegExp(r'\b(arroz|rice)\b').hasMatch(names)) {
      tips.add(
          'After cooking the rice, let it rest covered for a few minutes and fluff it with a fork for a better texture.');
    }
    if (RegExp(r'\b(pasta|espaguetis|macarrones|tallarines|spaghetti|macaroni|noodles)\b')
        .hasMatch(names)) {
      tips.add(
          'If the pasta has a sauce, save a little of the cooking water and use it to bind the sauce before serving.');
    }
    if (RegExp(r'\b(pollo|pavo|ternera|cerdo|salmón|merluza|tofu|chicken|turkey|beef|pork|salmon|hake)\b')
        .hasMatch(names)) {
      tips.add(
          'If you\'re pan-searing, pat the surface dry and leave space between pieces so they brown instead of steaming.');
    }
    if (RegExp(r'\b(patata|patatas|potato|potatoes)\b').hasMatch(names)) {
      tips.add(
          'If you\'re roasting the potatoes, cut them to a similar size and spread them in a single layer so they cook evenly.');
    }
    if (RegExp(r'\b(pan|bread|toast)\b(?!-)').hasMatch(names)) {
      tips.add(
          'For crispy bread, toast it just before plating and add the moist ingredients last.');
    }
    if (tips.isEmpty) {
      tips.add(
          'Prep all the ingredients before you start and cut pieces to a similar size for an even texture.');
    }
    tips.add(
        'Plate just before eating to keep the different textures. Use the listed quantities; these tips don\'t add ingredients.');
    return tips.take(4).toList();
  }

  @override
  Widget build(BuildContext context) {
    final total = plan.total;
    final heading = Theme.of(context).textTheme.titleLarge;
    final preparation = plan.instructions.trim();
    return Scaffold(
      appBar: AppBar(title: const Text('Meal details')),
      body: SafeArea(
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(plan.name,
                        style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 8),
                    Text('${plan.date} · ${mealLabel(plan.meal)}'),
                    Text('${_number(plan.servings)} servings planned'),
                    const SizedBox(height: 16),
                    Card(
                        child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('${_number(total.calories)} kcal',
                                      style: heading),
                                  Text(
                                      'Protein ${_number(total.protein)} g · Carbs ${_number(total.carbs)} g · Fat ${_number(total.fat)} g'),
                                  const Text(
                                      'Estimated totals for the quantities in this meal.'),
                                ]))),
                    const SizedBox(height: 24),
                    Text('Ingredients', style: heading),
                    const Text(
                        'Total quantities for the planned servings.'),
                    for (final ingredient in plan.ingredients)
                      ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(ingredient.name),
                          subtitle: Text(
                              '${_number(ingredient.quantity)} ${unitLabel(ingredient.unit)}')),
                    const SizedBox(height: 24),
                    Text('How to cook it', style: heading),
                    const SizedBox(height: 8),
                    SelectableText(preparation.isEmpty
                        ? 'This meal has no saved preparation. You can add it to the recipe in the Recipes tab and plan the meal again.'
                        : preparation),
                    if (preparation.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      const Text(
                          'Use the quantities from this meal\'s ingredient list.'),
                    ],
                    const SizedBox(height: 24),
                    Text('Tips for a tastier result', style: heading),
                    const SizedBox(height: 8),
                    const Text(
                        'Technique tips based on the ingredients; use them when they suit the preparation.'),
                    for (final tip in _tips)
                      Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text('• $tip')),
                    const SizedBox(height: 20),
                  ]))),
    );
  }
}
