// Renders the main screens with demo data. With
// `--dart-define=SCREENSHOTS=true` (`make screenshots`) it also saves them to
// docs/screenshots/ for the README; without it this is a smoke test that the
// screens build with a realistic amount of data.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:lift_cycle/models/body_metric.dart';
import 'package:lift_cycle/models/exercise.dart';
import 'package:lift_cycle/models/nutrition.dart';
import 'package:lift_cycle/models/program.dart';
import 'package:lift_cycle/models/session_type.dart';
import 'package:lift_cycle/models/set_log.dart';
import 'package:lift_cycle/models/user.dart' as model;
import 'package:lift_cycle/models/workout_log.dart';
import 'package:lift_cycle/screens/main_navigation.dart';
import 'package:lift_cycle/screens/workout_session_screen.dart';
import 'package:lift_cycle/services/body_metrics_service.dart';
import 'package:lift_cycle/services/exercise_service.dart';
import 'package:lift_cycle/services/nutrition_service.dart';
import 'package:lift_cycle/services/program_service.dart';
import 'package:lift_cycle/services/rest_timer_service.dart';
import 'package:lift_cycle/services/streak_service.dart';
import 'package:lift_cycle/services/user_service.dart';
import 'package:lift_cycle/services/workout_service.dart';
import 'package:lift_cycle/theme.dart';

const _save = bool.fromEnvironment('SCREENSHOTS');
const _user = 'demo';
final _now = DateTime.now();
final _today = DateTime(_now.year, _now.month, _now.day);

class _User extends UserService {
  @override
  model.User get currentUser => model.User(
      id: _user,
      name: 'Alex',
      email: 'alex@example.test',
      createdAt: _today,
      updatedAt: _today);
}

class _Nutrition extends NutritionService {
  @override
  Future<void> loadDay(String userId, DateTime date) async {
    selectedDate = nutritionDate(date);
    goal = NutritionGoal(
        date: selectedDate,
        nutrients:
            const Nutrients(calories: 2450, protein: 165, carbs: 270, fat: 75));
    NutritionEntry entry(String meal, String name, String unit, double quantity,
            double kcal, double p, double c, double f) =>
        NutritionEntry(
            id: name,
            date: selectedDate,
            meal: meal,
            name: name,
            unit: unit,
            quantity: quantity,
            nutrients: Nutrients(calories: kcal, protein: p, carbs: c, fat: f));
    entries = [
      entry('Desayuno', 'Greek yogurt', 'g', 250, 240, 25, 10, 10),
      entry('Desayuno', 'Oats with berries', 'g', 80, 330, 11, 56, 6),
      entry('Comida', 'Chicken rice bowl', 'porción', 1, 690, 52, 82, 14),
      entry('Snacks', 'Banana', 'porción', 1, 105, 1, 27, 0),
      entry('Snacks', 'Whey shake', 'ml', 300, 160, 30, 4, 2),
    ];
    notifyListeners();
  }
}

/// Demo program: four sessions with two months of progressing history.
class _Demo {
  final programs = ProgramService();
  final exercises = ExerciseService();
  final workouts = WorkoutService();
  final metrics = BodyMetricsService();
  final random = Random(7);

  static const _sessions = {
    'Upper A': [
      ('Bench Press', 'Chest', 'Barbell', 6, 8, 150, 80.0),
      ('Chest-Supported Row', 'Back', 'Machine', 8, 10, 120, 70.0),
      ('Overhead Press', 'Shoulders', 'Barbell', 6, 8, 120, 50.0),
      ('Lat Pulldown', 'Back', 'Cable', 10, 12, 90, 65.0),
      ('Incline Dumbbell Curl', 'Biceps', 'Dumbbell', 10, 12, 60, 14.0),
      ('Triceps Pushdown', 'Triceps', 'Cable', 10, 12, 60, 30.0),
    ],
    'Lower A': [
      ('Back Squat', 'Quads', 'Barbell', 5, 7, 180, 110.0),
      ('Romanian Deadlift', 'Hamstrings', 'Barbell', 8, 10, 150, 100.0),
      ('Leg Press', 'Quads', 'Machine', 10, 12, 120, 200.0),
      ('Lying Leg Curl', 'Hamstrings', 'Machine', 10, 12, 90, 45.0),
      ('Standing Calf Raise', 'Calves', 'Machine', 10, 15, 60, 90.0),
    ],
    'Upper B': [
      ('Incline Dumbbell Press', 'Chest', 'Dumbbell', 8, 10, 120, 30.0),
      ('Weighted Pull-Up', 'Back', 'Bodyweight', 6, 8, 150, 15.0),
      ('Seated Dumbbell Press', 'Shoulders', 'Dumbbell', 8, 10, 120, 24.0),
      ('Seated Cable Row', 'Back', 'Cable', 10, 12, 90, 70.0),
      ('Lateral Raise', 'Shoulders', 'Dumbbell', 12, 15, 60, 10.0),
    ],
    'Lower B': [
      ('Deadlift', 'Back', 'Barbell', 4, 6, 180, 150.0),
      ('Bulgarian Split Squat', 'Quads', 'Dumbbell', 8, 10, 120, 24.0),
      ('Leg Extension', 'Quads', 'Machine', 10, 12, 90, 60.0),
      ('Seated Leg Curl', 'Hamstrings', 'Machine', 10, 12, 90, 55.0),
      ('Hanging Leg Raise', 'Core', 'Bodyweight', 10, 15, 60, 0.0),
    ],
  };

  late final Program program;
  late final SessionType upperA;

  _Demo() {
    final sessions = <SessionType>[];
    final starts = <String, double>{};
    var index = 0;
    for (final MapEntry(key: name, value: list) in _sessions.entries) {
      final ids = <String>[];
      for (final (exercise, muscle, equipment, min, max, rest, start) in list) {
        final id = exercise.toLowerCase().replaceAll(' ', '-');
        ids.add(id);
        starts[id] = start;
        exercises.exercises.add(Exercise(
            id: id,
            userId: _user,
            name: exercise,
            muscleGroup: muscle,
            equipment: equipment,
            warmupSets: ids.length == 1 || equipment == 'Barbell' ? 1 : 0,
            workingSets: 3,
            repsMin: min,
            repsMax: max,
            restSeconds: rest,
            earlySetRpe: 8,
            lastSetRpe: 9,
            createdAt: _today,
            updatedAt: _today));
      }
      sessions.add(SessionType(
          id: 'session-$index',
          userId: _user,
          programId: 'program',
          name: name,
          label: '${index + 1}',
          exerciseIds: ids,
          createdAt: _today,
          updatedAt: _today));
      index++;
    }
    upperA = sessions.first;
    program = Program(
        id: 'program',
        userId: _user,
        name: 'Upper / Lower · 4 days',
        sessionTypeIds: sessions.map((s) => s.id).toList(),
        createdAt: _today,
        updatedAt: _today);
    programs.programs.add(program);
    programs.sessionTypes.addAll(sessions);

    // Four days a week for eight weeks, the latest yesterday. It was Lower B,
    // so the next session in the cycle is Upper A.
    final days = [
      for (var offset = 56; offset >= 1; offset--)
        if (const {1, 2, 4, 5}.contains(offset % 7))
          _today.subtract(Duration(days: offset)),
    ];
    for (var i = 0; i < days.length; i++) {
      final session = sessions[(i - days.length) % 4];
      final start =
          days[i].add(Duration(hours: 18, minutes: random.nextInt(40)));
      final workoutId = 'workout-$i';
      workouts.workoutLogs.add(WorkoutLog(
          id: workoutId,
          userId: _user,
          sessionTypeId: session.id,
          programId: program.id,
          isCompleted: true,
          startTime: start,
          endTime: start.add(Duration(minutes: 55 + random.nextInt(20))),
          createdAt: start,
          updatedAt: start));
      final progress = i / days.length;
      for (final id in session.exerciseIds) {
        final base = starts[id]!;
        final step = base >= 60 ? 2.5 : (base >= 20 ? 2.0 : 1.0);
        final weight = base == 0
            ? 0.0
            : ((base * (1 + 0.12 * progress)) / step).round() * step;
        for (var set = 1; set <= 3; set++) {
          workouts.setLogs.add(SetLog(
              id: '$workoutId-$id-$set',
              workoutLogId: workoutId,
              exerciseId: id,
              setNumber: set,
              weight: weight,
              reps: 8 - (set == 3 ? 1 : 0) + random.nextInt(2),
              rpe: set == 3 ? 9 : 8,
              createdAt: start,
              updatedAt: start));
        }
      }
    }
    workouts.workoutLogs.sort((a, b) => b.startTime.compareTo(a.startTime));

    for (var d = 60; d >= 0; d -= 1) {
      if (d % 3 == 1) continue;
      final date = _today.subtract(Duration(days: d));
      final weight =
          82.6 - 2.3 * (60 - d) / 60 + (random.nextDouble() - 0.5) * 0.6;
      metrics.metrics.add(BodyMetric(
          id: 'metric-$d',
          userId: _user,
          date: date,
          weight: double.parse(weight.toStringAsFixed(1)),
          steps: 7000 + random.nextInt(5000),
          source: 'healthkit',
          createdAt: date,
          updatedAt: date));
    }
  }
}

/// Today's planned menu, served from the fake backend.
List<Map<String, Object>> _plans(String date) {
  Map<String, Object> plan(
          String meal, String name, List<List<Object>> items) =>
      {
        'id': '$meal-$name',
        'date': date,
        'meal': meal,
        'name': name,
        'servings': 1,
        'instructions': '',
        'ingredients': [
          for (final [ingredient, unit, quantity, kcal, p, c, f] in items)
            {
              'name': ingredient,
              'unit': unit,
              'quantity': quantity,
              'calories': kcal,
              'protein': p,
              'carbs': c,
              'fat': f,
            }
        ],
      };
  return [
    plan('Desayuno', 'Yogurt, oats & berries', [
      ['Greek yogurt', 'g', 250, 240, 25, 10, 10],
      ['Oats', 'g', 60, 230, 8, 40, 4],
      ['Blueberries', 'g', 100, 57, 1, 14, 0],
    ]),
    plan('Comida', 'Chicken rice bowl', [
      ['Chicken breast', 'g', 180, 297, 56, 0, 6],
      ['Basmati rice', 'g', 90, 315, 7, 70, 1],
      ['Avocado', 'g', 50, 80, 1, 4, 7],
    ]),
    plan('Cena', 'Salmon, potatoes & greens', [
      ['Salmon', 'g', 160, 330, 33, 0, 21],
      ['Potatoes', 'g', 300, 231, 6, 51, 0],
      ['Green beans', 'g', 150, 47, 3, 10, 0],
    ]),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  late HttpServer server;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    final root = Platform.environment['FLUTTER_ROOT'];
    if (root != null) {
      final fonts = '$root/bin/cache/artifacts/material_fonts';
      Future<void> load(String family, List<String> files) async {
        final loader = FontLoader(family);
        for (final file in files) {
          final bytes = File('$fonts/$file').readAsBytesSync();
          loader.addFont(Future.value(ByteData.sublistView(bytes)));
        }
        await loader.load();
      }

      await load('MaterialIcons', ['MaterialIcons-Regular.otf']);
      await load('Roboto', [
        'Roboto-Regular.ttf',
        'Roboto-Medium.ttf',
        'Roboto-Bold.ttf',
        'Roboto-Black.ttf',
        'Roboto-Light.ttf',
      ]);
    }
    // Roboto lacks a few symbols the app uses (→); phones have them.
    const symbols = '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';
    if (File(symbols).existsSync()) {
      await (FontLoader('Symbols')
            ..addFont(Future.value(
                ByteData.sublistView(File(symbols).readAsBytesSync()))))
          .load();
    }
    // A local stand-in for Supabase: today's menu, empty everything else.
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final query = request.uri.queryParameters;
      Object body = [];
      if (request.uri.path == '/rest/v1/nutrition_plans' &&
          (query['date'] ?? '').startsWith('eq.')) {
        body = _plans(query['date']!.substring(3));
      }
      // No keep-alive: its idle timer would outlive the test's fake time.
      request.response.persistentConnection = false;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(body));
      await request.response.close();
    });
    await Supabase.initialize(
      url: 'http://127.0.0.1:${server.port}',
      anonKey: 'demo',
      authOptions: const FlutterAuthClientOptions(
          autoRefreshToken: false, detectSessionInUri: false),
    );
  });
  tearDownAll(() async {
    await Supabase.instance.dispose();
    await server.close(force: true);
  });

  /// The fake backend is real I/O, which only advances outside fake time.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
    }
    await tester.pumpAndSettle();
  }

  Future<void> capture(WidgetTester tester, String name) async {
    if (!_save) return;
    final boundary = tester.firstRenderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('capture')));
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory('docs/screenshots').create(recursive: true);
      await File('docs/screenshots/$name.png')
          .writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
  }

  for (final dark in [false, true]) {
    testWidgets('main screens with demo data, dark=$dark', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
      addTearDown(tester.view.reset);
      final demo = _Demo();
      StreakService.instance
        ..workoutStreak = 12
        ..mealStreak = 23;
      final theme = _withSymbols(dark ? darkTheme : lightTheme);

      Widget app(Widget home) => MultiProvider(
            providers: [
              ChangeNotifierProvider<UserService>(create: (_) => _User()),
              ChangeNotifierProvider.value(value: demo.programs),
              ChangeNotifierProvider.value(value: demo.workouts),
              ChangeNotifierProvider.value(value: demo.exercises),
              ChangeNotifierProvider.value(value: demo.metrics),
              ChangeNotifierProvider<NutritionService>(
                  create: (_) => _Nutrition()),
              ChangeNotifierProvider.value(value: StreakService.instance),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme,
              builder: (context, child) => MediaQuery(
                  data:
                      MediaQuery.of(context).copyWith(disableAnimations: true),
                  child: child!),
              home: RepaintBoundary(
                  key: const ValueKey('capture'),
                  child: Stack(children: [
                    Positioned.fill(child: home),
                    _StatusBar(color: theme.colorScheme.onSurface),
                    Positioned(
                        bottom: 8,
                        left: 128,
                        right: 128,
                        child: Container(
                            height: 5,
                            decoration: BoxDecoration(
                                color: theme.colorScheme.onSurface,
                                borderRadius: BorderRadius.circular(3)))),
                  ])),
            ),
          );

      final suffix = dark ? '-dark' : '';
      const tabs = ['home', 'programs', 'history', 'progress', 'nutrition'];
      for (var tab = 0; tab < tabs.length; tab++) {
        await tester.pumpWidget(app(MainNavigation(initialIndex: tab)));
        await settle(tester);
        if (tabs[tab] == 'progress') {
          await tester.tap(find.text('Select Exercise'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Bench Press').last);
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
        await capture(tester, '${tabs[tab]}$suffix');
      }

      await tester
          .pumpWidget(app(WorkoutSessionScreen(sessionTypeId: demo.upperA.id)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // Warm-up and the first working set done, the second in progress.
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '40');
      await tester.enterText(fields.at(1), '10');
      await tester.enterText(fields.at(2), '90');
      await tester.enterText(fields.at(3), '8');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      await capture(tester, 'workout$suffix');

      await RestTimerService.instance.skip();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }
}

/// Adds the symbol font as a fallback wherever the theme sets text styles.
ThemeData _withSymbols(ThemeData theme) {
  const fallback = ['Symbols'];
  ButtonStyle? patch(ButtonStyle? style) {
    final text = style?.textStyle?.resolve({});
    return text == null
        ? style
        : style!.copyWith(
            textStyle: WidgetStatePropertyAll(
                text.copyWith(fontFamilyFallback: fallback)));
  }

  return theme.copyWith(
    textTheme: theme.textTheme.apply(fontFamilyFallback: fallback),
    filledButtonTheme:
        FilledButtonThemeData(style: patch(theme.filledButtonTheme.style)),
    outlinedButtonTheme:
        OutlinedButtonThemeData(style: patch(theme.outlinedButtonTheme.style)),
    elevatedButtonTheme:
        ElevatedButtonThemeData(style: patch(theme.elevatedButtonTheme.style)),
    textButtonTheme:
        TextButtonThemeData(style: patch(theme.textButtonTheme.style)),
  );
}

/// iOS-style status bar so the captures read as phone screens.
class _StatusBar extends StatelessWidget {
  final Color color;
  const _StatusBar({required this.color});

  @override
  Widget build(BuildContext context) => Material(
      type: MaterialType.transparency,
      child: SizedBox(
        height: 47,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(44, 14, 28, 0),
          child: Row(children: [
            Text('9:41',
                style: TextStyle(
                    color: color,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    fontFamily: 'Roboto')),
            const Spacer(),
            Icon(Icons.signal_cellular_alt, size: 17, color: color),
            const SizedBox(width: 5),
            Icon(Icons.wifi, size: 17, color: color),
            const SizedBox(width: 5),
            Icon(Icons.battery_full, size: 19, color: color),
          ]),
        ),
      ));
}
