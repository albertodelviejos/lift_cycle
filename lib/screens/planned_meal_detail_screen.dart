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
    if (RegExp(r'\barroz\b').hasMatch(names)) {
      tips.add(
          'Después de cocer el arroz, déjalo reposar tapado unos minutos y suéltalo con un tenedor para mejorar la textura.');
    }
    if (RegExp(r'\b(pasta|espaguetis|macarrones|tallarines)\b')
        .hasMatch(names)) {
      tips.add(
          'Si la pasta lleva salsa, reserva un poco de su agua de cocción y úsala para ligar la salsa antes de servir.');
    }
    if (RegExp(r'\b(pollo|pavo|ternera|cerdo|salmón|merluza|tofu)\b')
        .hasMatch(names)) {
      tips.add(
          'Si lo cocinas a la plancha, seca la superficie y deja espacio entre las piezas: así se doran mejor en lugar de cocerse en su propio vapor.');
    }
    if (RegExp(r'\b(patata|patatas)\b').hasMatch(names)) {
      tips.add(
          'Si haces las patatas al horno, córtalas de tamaño parecido y colócalas en una sola capa para que se cocinen de forma uniforme.');
    }
    if (RegExp(r'\bpan\b').hasMatch(names)) {
      tips.add(
          'Si prefieres el pan crujiente, tuéstalo justo antes de montar el plato y añade los ingredientes húmedos al final.');
    }
    if (tips.isEmpty) {
      tips.add(
          'Prepara todos los ingredientes antes de empezar y procura que los trozos tengan un tamaño parecido para conseguir una textura uniforme.');
    }
    tips.add(
        'Monta el plato justo antes de comer para conservar las distintas texturas. Usa las cantidades de la lista; estos consejos no añaden ingredientes.');
    return tips.take(4).toList();
  }

  @override
  Widget build(BuildContext context) {
    final total = plan.total;
    final heading = Theme.of(context).textTheme.titleLarge;
    final preparation = plan.instructions.trim();
    return Scaffold(
      appBar: AppBar(title: const Text('Detalle de la comida')),
      body: SafeArea(
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(plan.name,
                        style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 8),
                    Text('${plan.date} · ${plan.meal}'),
                    Text('${_number(plan.servings)} raciones planificadas'),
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
                                      'Proteína ${_number(total.protein)} g · Carbohidratos ${_number(total.carbs)} g · Grasa ${_number(total.fat)} g'),
                                  const Text(
                                      'Totales estimados para las cantidades de esta comida.'),
                                ]))),
                    const SizedBox(height: 24),
                    Text('Ingredientes', style: heading),
                    const Text(
                        'Cantidades totales para las raciones planificadas.'),
                    for (final ingredient in plan.ingredients)
                      ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(ingredient.name),
                          subtitle: Text(
                              '${_number(ingredient.quantity)} ${ingredient.unit}')),
                    const SizedBox(height: 24),
                    Text('Cómo cocinarla', style: heading),
                    const SizedBox(height: 8),
                    SelectableText(preparation.isEmpty
                        ? 'Esta comida no tiene una preparación guardada. Puedes añadirla a la receta en la pestaña Recetas y volver a planificarla.'
                        : preparation),
                    if (preparation.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      const Text(
                          'Usa las cantidades de la lista de ingredientes de esta comida.'),
                    ],
                    const SizedBox(height: 24),
                    Text('Trucos para que quede más rico', style: heading),
                    const SizedBox(height: 8),
                    const Text(
                        'Consejos de técnica según los ingredientes; aplícalos cuando encajen con la preparación.'),
                    for (final tip in _tips)
                      Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text('• $tip')),
                    const SizedBox(height: 20),
                  ]))),
    );
  }
}
