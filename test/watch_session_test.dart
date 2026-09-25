import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lift_cycle/models/exercise.dart';
import 'package:lift_cycle/models/session_type.dart';
import 'package:lift_cycle/models/user.dart' as model;
import 'package:lift_cycle/screens/workout_session_screen.dart';
import 'package:lift_cycle/services/exercise_service.dart';
import 'package:lift_cycle/services/program_service.dart';
import 'package:lift_cycle/services/rest_timer_service.dart';
import 'package:lift_cycle/services/user_service.dart';
import 'package:lift_cycle/services/workout_service.dart';

final _now = DateTime(2026);

class _User extends UserService {
  @override
  model.User get currentUser => model.User(
      id: 'user',
      name: 'Test',
      email: 'test@example.test',
      createdAt: _now,
      updatedAt: _now);
}

final _session = SessionType(
    id: 'session',
    userId: 'user',
    programId: 'program',
    name: 'Full Body A',
    label: 'A',
    exerciseIds: const ['bench'],
    createdAt: _now,
    updatedAt: _now);

final _bench = Exercise(
    id: 'bench',
    userId: 'user',
    name: 'Bench Press',
    muscleGroup: 'Chest',
    workingSets: 2,
    repsMin: 6,
    repsMax: 10,
    restSeconds: 90,
    createdAt: _now,
    updatedAt: _now);

class _Programs extends ProgramService {
  @override
  SessionType? getSessionTypeById(String id) =>
      id == 'session' ? _session : null;
}

class _Exercises extends ExerciseService {
  @override
  List<Exercise> getExercisesByIds(List<String> ids) =>
      ids.contains('bench') ? [_bench] : const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the watch sees the next set and can complete it',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final published = <Map>[];
    const channel = MethodChannel('liftcycle/watch');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      if (call.method == 'update') published.add(call.arguments as Map);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<UserService>(create: (_) => _User()),
        ChangeNotifierProvider<ProgramService>(create: (_) => _Programs()),
        ChangeNotifierProvider<ExerciseService>(create: (_) => _Exercises()),
        ChangeNotifierProvider<WorkoutService>(create: (_) => WorkoutService()),
      ],
      child: const MaterialApp(
          home: WorkoutSessionScreen(sessionTypeId: 'session')),
    ));
    await tester.pumpAndSettle();

    final first = published.last;
    expect(first['active'], isTrue);
    expect(first['session'], 'Full Body A');
    expect(first['total'], 2);
    final exercise = first['exercise'] as Map;
    expect(exercise['name'], 'Bench Press');
    expect(exercise['setNumber'], 1);
    expect(exercise.containsKey('previousWeight'), isFalse,
        reason: 'nulls are stripped');

    // "Serie hecha" on the watch fills the set on the phone and starts the rest.
    final message =
        const StandardMethodCodec().encodeMethodCall(MethodCall('fromWatch', {
      'type': 'completeSet',
      'workoutId': first['workoutId'],
      'exerciseId': 'bench',
      'setId': exercise['setId'],
      'weight': 60.0,
      'reps': 8,
    }));
    await tester.binding.defaultBinaryMessenger
        .handlePlatformMessage('liftcycle/watch', message, (_) {});
    await tester.pump();

    expect(find.widgetWithText(TextField, '60.0'), findsOneWidget);
    expect(find.widgetWithText(TextField, '8'), findsOneWidget);
    expect(RestTimerService.instance.running, isTrue);
    final next = published.last;
    expect(next['done'], 1);
    expect((next['exercise'] as Map)['setNumber'], 2);
    expect(next['restEndsAt'], greaterThan(0));

    await RestTimerService.instance.skip();
    await tester.pumpWidget(const SizedBox());
    expect(published.last, {'active': false});
    debugDefaultTargetPlatformOverride = null;
  });
}
