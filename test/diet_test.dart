import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lift_cycle/models/diet.dart';
import 'package:lift_cycle/models/nutrition.dart';
import 'package:lift_cycle/screens/diet_screen.dart';
import 'package:lift_cycle/services/diet_service.dart';
import 'package:lift_cycle/theme.dart';

final proposalData = <String, dynamic>{
  'reply': 'Cambio la cena por arroz rápido.',
  'recipes': [
    {
      'name': 'Arroz rápido',
      'instructions': 'Cocer el arroz.',
      'ingredients': [
        {
          'name': 'Arroz crudo',
          'unit': 'g',
          'quantity': 100,
          'calories': 360,
          'protein': 7,
          'carbs': 80,
          'fat': 1
        }
      ]
    }
  ],
  'changes': [
    {'date': '2026-09-21', 'meal': 'Cena', 'recipe': 0, 'servings': 2}
  ],
  'goal': null
};
const original = PlannedMeal(
    id: 'old',
    date: '2026-09-21',
    meal: 'Cena',
    name: 'Cena anterior',
    servings: 1,
    ingredients: [
      RecipeIngredient(
          name: 'Otro arroz',
          unit: 'g',
          quantity: 100,
          nutrients: Nutrients(calories: 130))
    ]);
const untouched = PlannedMeal(
    id: 'keep',
    date: '2026-09-22',
    meal: 'Comida',
    name: 'Comida intacta',
    servings: 1,
    ingredients: [
      RecipeIngredient(
          name: 'Pasta',
          unit: 'g',
          quantity: 100,
          nutrients: Nutrients(calories: 350))
    ]);

class FakeDiet extends DietService {
  int accepted = 0;
  int adaptations = 0;
  FakeDiet({bool profile = true}) : super(DateTime(2026, 9, 21)) {
    if (profile) {
      preferences = {'objective': 'Mantener', 'allergies': 'Ninguna'};
    }
    plans = [original, untouched];
    currentGoal =
        const Nutrients(calories: 2200, protein: 150, carbs: 250, fat: 67);
  }
  @override
  Future<void> load() async {
    loaded = true;
    notifyListeners();
  }

  @override
  Future<void> send(String text) async {
    messages = [
      {'role': 'user', 'text': text},
      {'role': 'assistant', 'text': proposalData['reply']}
    ];
    proposal = DietProposal(proposalData, 'draft');
    notifyListeners();
  }

  @override
  Future<void> adaptToProgress() async {
    adaptations++;
    await send("Adapta mi dieta");
  }

  @override
  Future<void> apply() async {
    accepted++;
    plans = proposal!.preview(plans);
    proposal = null;
    notifyListeners();
  }

  @override
  Future<void> savePreferences(Map<String, dynamic> values) async {
    preferences = values;
    notifyListeners();
  }
}

void main() {
  test('diet preview replaces only requested slots and scales ingredients', () {
    final draft = DietProposal(proposalData, 'draft');
    final plans = draft.preview([original, untouched]);
    expect(plans.length, 2);
    expect(plans.last.id, 'keep');
    expect(plans.first.total.calories, 720);
    expect(plans.first.ingredients.first.quantity, 200);
    expect(original.total.calories, 130);
    final removed = DietProposal({
      ...proposalData,
      'changes': [
        {'date': '2026-09-21', 'meal': 'Cena', 'recipe': -1, 'servings': 1}
      ]
    }, 'remove');
    expect(removed.preview([original, untouched]).single.id, 'keep');
  });
  testWidgets('chat proposes without applying, then acceptance updates menu',
      (tester) async {
    tester.view.physicalSize = const Size(320, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = FakeDiet();
    await tester.pumpWidget(MaterialApp(
        theme: darkTheme,
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!),
        home: DietScreen(week: service.week, service: service)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Cambia la cena');
    await tester.tap(find.byTooltip('Enviar petición'));
    await tester.pumpAndSettle();
    expect(service.accepted, 0);
    expect(service.plans.first.name, 'Cena anterior');
    await tester.ensureVisible(find.text('Aplicar al menú'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aplicar al menú'));
    await tester.pumpAndSettle();
    expect(service.accepted, 1);
    expect(service.plans.first.name, 'Arroz rápido');
    expect(tester.takeException(), isNull);
  });
  testWidgets('first visit starts with needs form and requires allergies',
      (tester) async {
    final service = FakeDiet(profile: false);
    await tester.pumpWidget(MaterialApp(
        theme: lightTheme,
        home: DietScreen(week: service.week, service: service)));
    await tester.pumpAndSettle();
    expect(find.text('Mis necesidades'), findsOneWidget);
    await tester.tap(find.text('Guardar necesidades'));
    await tester.pumpAndSettle();
    expect(find.text('Completa este dato'), findsWidgets);
    expect(service.preferences, isEmpty);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets('progress action previews changes without applying them',
      (tester) async {
    final service = FakeDiet();
    service.coaching = {
      'automatic': true,
      'calculated_on': '2026-09-24',
      'calculation': {'source': 'intake_trend', 'observed_weekly_rate_kg': -.2}
    };
    await tester.pumpWidget(
        MaterialApp(home: DietScreen(week: service.week, service: service)));
    await tester.pumpAndSettle();
    expect(find.text('Ritmo observado: -0.20 kg/semana'), findsOneWidget);
    await tester.ensureVisible(find.text('Adaptar menú a mi progreso'));
    await tester.tap(find.text('Adaptar menú a mi progreso'));
    await tester.pumpAndSettle();
    expect(service.adaptations, 1);
    expect(service.accepted, 0);
    expect(service.proposal, isNotNull);
    expect(tester.takeException(), isNull);
  });
}
