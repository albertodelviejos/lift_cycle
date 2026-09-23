import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:lift_cycle/screens/home_screen.dart';
import 'package:lift_cycle/widgets/entrance.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lift_cycle/models/program.dart';
import 'package:lift_cycle/models/exercise.dart';
import 'package:lift_cycle/models/session_type.dart';
import 'package:lift_cycle/models/workout_log.dart';
import 'package:lift_cycle/models/set_log.dart';
import 'package:lift_cycle/models/user.dart' as model;
import 'package:lift_cycle/screens/main_navigation.dart';
import 'package:lift_cycle/screens/workout_session_screen.dart';
import 'package:lift_cycle/services/user_service.dart';
import 'package:lift_cycle/services/program_service.dart';
import 'package:lift_cycle/services/workout_service.dart';
import 'package:lift_cycle/services/exercise_service.dart';
import 'package:lift_cycle/services/body_metrics_service.dart';
import 'package:lift_cycle/services/nutrition_service.dart';
import 'package:lift_cycle/theme.dart';

class _User extends UserService {
  @override
  model.User get currentUser => model.User(
        id: 'preview',
        name: 'Alberto',
        email: 'preview@example.test',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
}

class _Nutrition extends NutritionService {
  @override
  Future<void> loadDay(String userId, DateTime date) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    final root = Platform.environment['FLUTTER_ROOT'];
    if (root != null) {
      final icons = File(
          '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      final iconLoader = FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
      await iconLoader.load();
      final font =
          File('$root/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf');
      if (font.existsSync()) {
        final loader = FontLoader('Roboto')
          ..addFont(Future.value(ByteData.sublistView(font.readAsBytesSync())));
        await loader.load();
      }
    }
  });

  Future<void> capture(WidgetTester tester, String name) async {
    if (!const bool.fromEnvironment('UI_CAPTURE')) return;
    final boundary = tester.firstRenderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('capture')));
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory('build/ui').create(recursive: true);
      await File('build/ui/$name.png').writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
  }

  for (final dark in [false, true]) {
    for (final width in [390.0, 320.0]) {
      testWidgets('main screens dark=$dark at $width', (tester) async {
        final previousHandler = FlutterError.onError;
        FlutterError.onError = (details) {
          FlutterError.dumpErrorToConsole(details, forceReport: true);
          previousHandler?.call(details);
        };
        addTearDown(() => FlutterError.onError = previousHandler);
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final programs = ProgramService();
        final workouts = WorkoutService();
        final now = DateTime.now();
        programs.programs.add(Program(
            id: 'program',
            userId: 'preview',
            name: 'Jeff Nippard - Pure Bodybuilding 2',
            sessionTypeIds: ['pull'],
            createdAt: now,
            updatedAt: now));
        programs.sessionTypes.add(SessionType(
            id: 'pull',
            programId: 'program',
            userId: 'preview',
            name: 'Pull #1',
            label: '1',
            exerciseIds: const ['one', 'two', 'three', 'four', 'five', 'six'],
            createdAt: now,
            updatedAt: now));
        for (final days in [1, 3, 5]) {
          workouts.workoutLogs.add(WorkoutLog(
              id: 'workout-$days',
              userId: 'preview',
              sessionTypeId: 'pull',
              programId: 'program',
              isCompleted: true,
              startTime: now.subtract(Duration(days: days)),
              endTime: now
                  .subtract(Duration(days: days))
                  .add(const Duration(minutes: 54)),
              createdAt: now,
              updatedAt: now));
        }
        for (var tab = 0; tab < 5; tab++) {
          await tester.pumpWidget(MultiProvider(
              providers: [
                ChangeNotifierProvider<UserService>(create: (_) => _User()),
                ChangeNotifierProvider.value(value: programs),
                ChangeNotifierProvider.value(value: workouts),
                ChangeNotifierProvider(create: (_) => ExerciseService()),
                ChangeNotifierProvider(create: (_) => BodyMetricsService()),
                ChangeNotifierProvider<NutritionService>(create: (_) => _Nutrition()),
              ],
              child: MaterialApp(
                theme: dark ? darkTheme : lightTheme,
                builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context).copyWith(
                        textScaler: TextScaler.linear(width == 320 ? 1.5 : 1),
                        disableAnimations: true),
                    child: child!),
                home: RepaintBoundary(
                    key: const ValueKey('capture'),
                    child: MainNavigation(initialIndex: tab)),
              )));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (width == 390 && tab == 4) {
            await capture(tester, dark ? 'nutrition-dark' : 'nutrition-light');
          }
          if (width == 390 && tab == 0) {
            await capture(tester, dark ? 'home-dark' : 'home-light');
          }
        }
      });
    }
  }

  testWidgets('start action opens the right session with reduced motion',
      (tester) async {
    final now = DateTime(2026);
    final router = GoRouter(routes: [
      GoRoute(
          path: '/',
          builder: (_, __) => Scaffold(
              body: Entrance(
                  child: NextSessionCard(
                      session: SessionType(
                          id: 'pull-1',
                          userId: 'preview',
                          programId: 'program',
                          name: 'Pull #1',
                          label: '1',
                          exerciseIds: const [],
                          createdAt: now,
                          updatedAt: now))))),
      GoRoute(
          path: '/workout/:id',
          builder: (_, state) =>
              Scaffold(body: Text('Session: ${state.pathParameters['id']}'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
        theme: lightTheme,
        routerConfig: router,
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!)));
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: find.byType(Entrance),
            matching: find.byType(TweenAnimationBuilder<double>)),
        findsNothing);
    await tester.tap(find.text('Start session'));
    await tester.pumpAndSettle();
    expect(find.text('Session: pull-1'), findsOneWidget);
  });

  testWidgets('exercise card stays usable with large text', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime(2026);
    final sets = List.generate(
        3,
        (i) => SetLog(
            id: 'set-$i',
            workoutLogId: 'workout',
            exerciseId: 'exercise',
            setNumber: i + 1,
            weight: 0,
            reps: 0,
            createdAt: now,
            updatedAt: now));
    for (final scale in [1.0, 1.5]) {
      await tester.pumpWidget(ChangeNotifierProvider<UserService>(
          create: (_) => _User(),
          child: MaterialApp(
            theme: darkTheme,
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!),
            home: RepaintBoundary(
                key: const ValueKey('capture'),
                child: Scaffold(
                  appBar: AppBar(title: const Text('Pull #1')),
                  body: SingleChildScrollView(
                      padding: const EdgeInsets.all(20),
                      child: ExerciseBlock(
                        exercise: Exercise(
                            id: 'exercise',
                            userId: 'preview',
                            name: 'Half-Kneeling 1-Arm Lat Pulldown',
                            muscleGroup: 'Back',
                            equipment: 'Cable',
                            warmupSets: 1,
                            workingSets: 2,
                            repsMin: 8,
                            repsMax: 12,
                            restSeconds: 120,
                            earlySetRpe: 8,
                            lastSetRpe: 9,
                            createdAt: now,
                            updatedAt: now),
                        sets: sets,
                        setHints: sets
                            .map((s) => s.copyWith(weight: 32.5, reps: 10))
                            .toList(),
                        onUpdateSet: (_) {},
                      )),
                )),
          )));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (scale == 1) await capture(tester, 'workout-dark');
    }
  });

  testWidgets('previous marks remain hints and comma decimals record correctly',
      (tester) async {
    final now = DateTime(2026);
    var set = SetLog(
        id: 'new',
        workoutLogId: 'new',
        exerciseId: 'exercise',
        setNumber: 1,
        weight: 0,
        reps: 0,
        createdAt: now,
        updatedAt: now);
    final hint = set.copyWith(weight: 62.5, reps: 10);
    await tester.pumpWidget(MaterialApp(
      theme: darkTheme,
      home: RepaintBoundary(
          key: const ValueKey('capture'),
          child: Scaffold(
            body: Center(
                child: SizedBox(
                    width: 350,
                    child: StatefulBuilder(
                      builder: (context, update) => SetRow(
                          setNumber: 1,
                          set: set,
                          hintSet: hint,
                          isWarmup: false,
                          onUpdate: (value) => update(() => set = value)),
                    ))),
          )),
    ));
    expect(find.text('Previous: 62.5 × 10'), findsOneWidget);
    expect(set.weight, 0);
    expect(set.reps, 0);
    await tester.enterText(find.byType(TextField).first, '62,5');
    await tester.enterText(find.byType(TextField).last, '10');
    await tester.pumpAndSettle();
    expect(set.weight, 62.5);
    expect(set.reps, 10);
    expect(tester.takeException(), isNull);
    await capture(tester, 'set-entry');
  });
}
