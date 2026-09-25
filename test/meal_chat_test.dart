import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:lift_cycle/models/nutrition.dart';
import 'package:lift_cycle/screens/meal_chat_screen.dart';
import 'package:lift_cycle/services/nutrition_capture_service.dart';
import 'package:lift_cycle/services/nutrition_service.dart';
import 'package:lift_cycle/theme.dart';

class _FakeCapture extends NutritionCaptureService {
  final sent = <List<Map<String, String>>>[];
  bool fail = false;
  @override
  Future<Map<String, dynamic>> chat(List<Map<String, String>> messages) async {
    sent.add(messages.map((m) => Map<String, String>.from(m)).toList());
    if (fail) throw StateError('Servicio caído');
    final grams = messages.length == 1 ? 100 : 200;
    return {
      'reply': 'Anoto $grams g de arroz cocido.',
      'note': 'Anoto $grams g de arroz cocido.',
      'meal': 'Cena',
      'items': [
        {
          'name': 'Arroz cocido',
          'unit': 'g',
          'quantity': grams,
          'calories': grams * 1.3,
          'protein': 2.7,
          'carbs': 28,
          'fat': .3
        }
      ]
    };
  }
}

class _Recorder extends NutritionService {
  final saved = <NutritionEntry>[];
  @override
  Future<void> saveEntries(List<NutritionEntry> values) async =>
      saved.addAll(values);
}

void main() {
  testWidgets('chat keeps corrections, then saves reviewed food as chat_ai',
      (tester) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final capture = _FakeCapture();
    final nutrition = _Recorder();
    bool? closedWith;
    Future<void> open(BuildContext context) async {
      closedWith = await Navigator.push<bool>(
          context,
          MaterialPageRoute(
              builder: (_) =>
                  MealChatScreen(date: '2026-09-25', service: capture)));
    }

    await tester.pumpWidget(ChangeNotifierProvider<NutritionService>.value(
      value: nutrition,
      child: MaterialApp(
        theme: darkTheme,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
                onPressed: () => open(context), child: const Text('abrir')),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    // A failed send gives the text back instead of losing it.
    capture.fail = true;
    await tester.enterText(find.byType(TextField), 'He cenado arroz');
    await tester.tap(find.byTooltip('Enviar'));
    await tester.pumpAndSettle();
    expect(find.text('Servicio caído'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'He cenado arroz'), findsOneWidget);

    capture.fail = false;
    await tester.tap(find.byTooltip('Enviar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('130 kcal'), findsWidgets);

    await tester.enterText(find.byType(TextField), 'eran 200 g');
    await tester.tap(find.byTooltip('Enviar'));
    await tester.pumpAndSettle();
    expect(
        capture.sent.last.map((m) => m['role']), ['user', 'assistant', 'user']);
    expect(capture.sent.last.first['text'], 'He cenado arroz');
    expect(find.textContaining('260 kcal'), findsWidgets);

    await tester.ensureVisible(find.text('Revisar y registrar'));
    await tester.tap(find.text('Revisar y registrar'));
    await tester.pumpAndSettle();
    expect(find.text('Cena'), findsOneWidget, reason: 'meal preselected');
    await tester.ensureVisible(find.text('Confirmar y registrar'));
    await tester.tap(find.text('Confirmar y registrar'));
    await tester.pumpAndSettle();

    expect(nutrition.saved, hasLength(1));
    expect(nutrition.saved.single.source, 'chat_ai');
    expect(nutrition.saved.single.meal, 'Cena');
    expect(nutrition.saved.single.quantity, 200);
    expect(closedWith, isTrue);
    expect(find.byType(MealChatScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a photo estimate opens in the chat ready to correct',
      (tester) async {
    final capture = _FakeCapture();
    await tester.pumpWidget(ChangeNotifierProvider<NutritionService>.value(
      value: _Recorder(),
      child: MaterialApp(
        home: MealChatScreen(
          date: '2026-09-25',
          service: capture,
          initialResult: const {
            'note': 'Plato de arroz.',
            'items': [
              {
                'name': 'Arroz cocido',
                'unit': 'g',
                'quantity': 100,
                'calories': 130,
                'protein': 2.7,
                'carbs': 28,
                'fat': .3
              }
            ]
          },
        ),
      ),
    ));
    expect(find.textContaining('De la foto he estimado'), findsOneWidget);
    expect(find.text('Revisar y registrar'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'eran 200 g');
    await tester.tap(find.byTooltip('Enviar'));
    await tester.pumpAndSettle();
    expect(capture.sent.single.map((m) => m['role']), ['assistant', 'user']);
  });
}
