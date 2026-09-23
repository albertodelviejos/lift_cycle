import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lift_cycle/models/nutrition.dart';
import 'package:lift_cycle/services/nutrition_service.dart';
import 'package:lift_cycle/screens/nutrition_screen.dart';

class _Recorder extends NutritionService {
  final saved = <NutritionEntry>[];
  bool fail = false;
  @override
  Future<void> saveEntry(NutritionEntry entry) async {
    saved.add(entry);
    if (fail) throw StateError('Lost response');
  }
}

void main() {
  const food = NutritionFood(
      id: 'food',
      name: 'Arroz',
      unit: 'g',
      baseQuantity: 100,
      nutrients: Nutrients(calories: 130, protein: 2.7, carbs: 28, fat: .3));

  test('quantities, snapshots and totals preserve fractional nutrients', () {
    final nutrients = food.forQuantity(250);
    expect(nutrients.calories, 325);
    expect(nutrients.protein, closeTo(6.75, .000001));
    final entry = NutritionEntry(
        id: 'entry',
        date: '2026-09-23',
        meal: 'Comida',
        name: food.name,
        unit: 'g',
        quantity: 250,
        nutrients: nutrients);
    expect(entry.withQuantity(100).nutrients.calories, 130);
    expect(NutritionEntry.fromJson(entry.toJson()).nutrients.carbs, 70);
    final service = NutritionService()
      ..entries = [entry, entry.withQuantity(100)];
    expect(service.total.calories, 455);
    expect(() => food.forQuantity(0), throwsArgumentError);
    expect(() => food.forQuantity(double.nan), throwsArgumentError);
    expect(const Nutrients(calories: double.infinity).isValid, isFalse);
    expect(nutritionNumber('12,5'), 12.5);
    expect(nutritionNumber('-1'), isNull);
    expect(nutritionNumber('NaN'), isNull);
    expect(nutritionDate(DateTime(2026, 9, 23, 23, 59)), '2026-09-23');
  });

  Future<void> openEditor(WidgetTester tester, _Recorder service,
      {NutritionEntry? entry}) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: NutritionEditor(
                service: service,
                date: '2026-09-23',
                food: entry == null ? food : null,
                entry: entry))));
    await tester.pumpAndSettle();
  }

  testWidgets('food quantity scales and retry reuses the same entry ID',
      (tester) async {
    final service = _Recorder()..fail = true;
    await openEditor(tester, service);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Cantidad consumida'), '250,5');
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.pumpAndSettle();
    expect(service.saved.single.quantity, 250.5);
    expect(service.saved.single.nutrients.calories, closeTo(325.65, .000001));
    expect(find.textContaining('Puedes reintentar'), findsOneWidget);
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.pumpAndSettle();
    expect(service.saved.length, 2);
    expect(service.saved[1].id, service.saved[0].id);
  });

  testWidgets(
      'editing quantity scales snapshot and allows nutrient corrections',
      (tester) async {
    final service = _Recorder()..fail = true;
    await openEditor(tester, service,
        entry: const NutritionEntry(
            id: 'existing',
            date: '2026-09-23',
            meal: 'Cena',
            name: 'Plato',
            unit: 'porción',
            quantity: 1,
            nutrients:
                Nutrients(calories: 400, protein: 20, carbs: 50, fat: 10)));
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Cantidad consumida'), '2');
    await tester
        .ensureVisible(find.widgetWithText(TextFormField, 'Calorías (kcal)'));
    expect(
        tester
            .widget<TextFormField>(
                find.widgetWithText(TextFormField, 'Calorías (kcal)'))
            .controller!
            .text,
        '800.0');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Calorías (kcal)'), '850');
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.pumpAndSettle();
    expect(service.saved.single.id, 'existing');
    expect(service.saved.single.nutrients.calories, 850);
    expect(service.saved.single.nutrients.protein, 40);
  });
}
