import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:lift_cycle/models/user.dart';
import 'package:lift_cycle/services/user_service.dart';
import 'package:lift_cycle/services/body_metrics_service.dart';
import 'package:lift_cycle/screens/nutrition_target_screen.dart';
import 'package:lift_cycle/theme.dart';

class _Profile extends UserService {
  @override
  User get currentUser => User(
      id: 'preview',
      name: 'Test',
      email: 'test@example.com',
      birthDate: DateTime(1990),
      heightCm: 180,
      sex: 'male',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026));
}

void main() {
  testWidgets(
      'weight target form fits a small phone and validates missing weight',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<UserService>(create: (_) => _Profile()),
          ChangeNotifierProvider<BodyMetricsService>(
              create: (_) => BodyMetricsService()),
        ],
        child: MaterialApp(
            theme: lightTheme, home: const NutritionTargetScreen())));
    await tester.pumpAndSettle();
    expect(find.text('The app calculates your calories'), findsOneWidget);
    expect(find.text('Daily kcal target'), findsNothing);
    final submit = find.text('Calculate and use my target');
    await tester.scrollUntilVisible(submit, 250,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
        find.text('Enter a weight between 30 and 350 kg'), -250,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Enter a weight between 30 and 350 kg'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
