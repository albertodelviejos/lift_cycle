import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:lift_cycle/models/nutrition.dart';
import 'package:lift_cycle/models/user.dart' as model;
import 'package:lift_cycle/screens/meal_plan_screen.dart';
import 'package:lift_cycle/services/meal_plan_service.dart';
import 'package:lift_cycle/services/nutrition_service.dart';
import 'package:lift_cycle/services/user_service.dart';
import 'package:lift_cycle/theme.dart';

class _User extends UserService {
  @override
  model.User get currentUser => model.User(
      id: 'test',
      name: 'Test',
      email: 'test@example.test',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026));
}

class _Diary extends NutritionService {
  @override
  Future<void> saveEntry(NutritionEntry entry) async {
    entries = [entry];
    notifyListeners();
  }
}

class _Plan extends MealPlanService {
  final _Diary diary;
  _Plan(this.diary);
  @override
  Future<void> load(String user, DateTime selected) async {
    week = DateTime(2026, 9, 21);
    plans = [
      const PlannedMeal(
          id: 'plan',
          date: '2026-09-21',
          meal: 'Comida',
          name: 'Arroz con pollo',
          servings: 2,
          instructions: '1. Cocer el arroz.\n2. Escurrir y servir.',
          ingredients: [
            RecipeIngredient(
                name: 'Arroz',
                unit: 'g',
                quantity: 200,
                nutrients:
                    Nutrients(calories: 400, protein: 20, carbs: 60, fat: 5))
          ])
    ];
    consumed = diary.entries.map((e) => e.id).toSet();
    notifyListeners();
  }
}

void main() {
  testWidgets('planned meal counts only after confirming the actual serving',
      (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final diary = _Diary();
    final plan = _Plan(diary);
    await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<UserService>(create: (_) => _User()),
          ChangeNotifierProvider<NutritionService>.value(value: diary)
        ],
        child: MaterialApp(
            theme: darkTheme,
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.5)),
                child: child!),
            home: MealPlanScreen(service: plan))));
    await tester.pumpAndSettle();
    expect(diary.entries, isEmpty);
    await tester.scrollUntilVisible(
        find.text('Comida · Arroz con pollo').hitTestable(), 200,
        scrollable: find
            .descendant(
                of: find.byType(ListView).first,
                matching: find.byType(Scrollable))
            .first);
    await tester.tap(find.text('Comida · Arroz con pollo'));
    await tester.pumpAndSettle();
    expect(find.text('Detalle de la comida'), findsOneWidget);

    expect(find.text('200 g'), findsOneWidget);

    expect(
        find.text('1. Cocer el arroz.\n2. Escurrir y servir.'), findsOneWidget);
    expect(find.text('Trucos para que quede más rico'), findsOneWidget);
    expect(find.textContaining('déjalo reposar tapado'), findsOneWidget);
    expect(diary.entries, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
        find.text('Registrar lo comido').hitTestable(), 200,
        scrollable: find
            .descendant(
                of: find.byType(ListView).first,
                matching: find.byType(Scrollable))
            .first);
    await tester.tap(find.text('Registrar lo comido'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Cantidad consumida'), '1');
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.pumpAndSettle();
    expect(diary.entries.single.id, 'plan');
    expect(diary.entries.single.nutrients.calories, 200);
    expect(find.text('Registrado'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Compra'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Compra'));
    await tester.pumpAndSettle();
    expect(find.text('200 g'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
