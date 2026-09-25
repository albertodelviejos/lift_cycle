import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:lift_cycle/models/set_log.dart';
import 'package:lift_cycle/models/workout_log.dart';
import 'package:lift_cycle/services/workout_service.dart';
import 'package:lift_cycle/services/nutrition_service.dart';
import 'package:lift_cycle/supabase/supabase_config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  late HttpServer server;
  late Future<void> Function(HttpRequest) handle;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      await handle(request);
      try {
        await request.response.close();
      } catch (_) {} // The handler may drop the connection on purpose.
    });
    await Supabase.initialize(
      url: 'http://127.0.0.1:${server.port}',
      anonKey: 'local-test',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
  });
  tearDownAll(() async {
    await Supabase.instance.dispose();
    await server.close(force: true);
  });

  test('history beyond the API row cap still supplies previous workout marks',
      () async {
    final now = DateTime.utc(2026, 9, 23);
    final workouts = List.generate(
        1002,
        (i) => {
              'id': 'workout-$i',
              'user_id': 'user',
              'session_type_id': i == 0 || i == 1001 ? 'pull' : 'other',
              'program_id': 'program',
              'start_time': now.subtract(Duration(days: i)).toIso8601String(),
              'is_completed': true,
              'created_at': now.toIso8601String(),
              'updated_at': now.toIso8601String(),
            });
    final sets = List.generate(
        2140,
        (i) => SetLog(
              id: 'set-$i',
              workoutLogId:
                  i >= 1045 && i < 1065 ? 'workout-1001' : 'workout-0',
              exerciseId: i >= 1045 && i < 1065 ? 'exercise' : 'other',
              setNumber: i >= 1045 && i < 1065 ? i - 1044 : i + 1,
              weight: 60,
              reps: 8,
              createdAt: now,
              updatedAt: now,
            ).toJson());
    handle = (request) async {
      final params = request.uri.queryParameters;
      final isWorkouts = request.uri.path == '/rest/v1/workout_logs';
      expect(
          params[isWorkouts ? 'user_id' : 'workout_logs.user_id'], 'eq.user');
      expect(params['order'], contains('id'));
      final rows = isWorkouts ? workouts : sets;
      final offset = int.parse(params['offset'] ?? '0');
      final limit = int.parse(params['limit'] ?? '1000').clamp(0, 1000);
      request.response.headers.contentType = ContentType.json;
      request.response
          .write(jsonEncode(rows.skip(offset).take(limit).toList()));
    };
    final service = WorkoutService();
    await service.loadWorkouts('user');
    expect(service.workoutLogs, hasLength(1002));
    expect(service.setLogs, hasLength(2140));
    final suggested = service.getSuggestedSetsForExercise('pull', 'exercise');
    expect(suggested, hasLength(20));
    expect(suggested.first.weight, 60);
    expect(suggested.first.reps, 8);
    service.dispose();
  });

  test('missing schema fields fail once instead of silently discarding data',
      () async {
    var calls = 0;
    handle = (request) async {
      calls++;
      final payload = jsonDecode(await utf8.decoder.bind(request).join());
      expect(payload['working_sets'], 3);
      request.response.statusCode = 400;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'code': 'PGRST204',
        'message':
            "Could not find the 'working_sets' column of 'exercises' in the schema cache",
      }));
    };
    await expectLater(SupabaseService.insert('exercises', {'working_sets': 3}),
        throwsA(isA<String>()));
    expect(calls, 1);
  });

  test('updates send explicit nulls so fields can be cleared', () async {
    handle = (request) async {
      final payload =
          jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      expect(payload.containsKey('notes'), true);
      expect(payload['notes'], null);
      request.response.headers.contentType = ContentType.json;
      request.response.write('[{"id":"exercise","notes":null}]');
    };
    await SupabaseService.update('exercises', {'notes': null},
        filters: {'id': 'exercise'});
  });

  test(
      'finished workout is sent once per attempt and retries do not duplicate sets',
      () async {
    final now = DateTime.utc(2026, 9, 23);
    final set = SetLog(
        id: 'set',
        workoutLogId: 'workout',
        exerciseId: 'exercise',
        setNumber: 1,
        weight: 60,
        reps: 8,
        createdAt: now,
        updatedAt: now);
    final workout = WorkoutLog(
        id: 'workout',
        userId: 'user',
        sessionTypeId: 'session',
        programId: 'program',
        startTime: now,
        isCompleted: false,
        createdAt: now,
        updatedAt: now);
    final service = WorkoutService();
    var rpcCalls = 0;
    handle = (request) async {
      request.response.headers.contentType = ContentType.json;
      expect(request.uri.path, '/rest/v1/rpc/save_workout');
      rpcCalls++;
      final payload = jsonDecode(await utf8.decoder.bind(request).join());
      expect(payload['p_sets'], [set.toJson()]);
      expect(payload['p_use_kg'], true);
      expect(payload['p_workout_id'], 'workout');
      expect(payload['p_session_type_id'], 'session');
      expect(payload.containsKey('user_id'), isFalse);
      request.response.write('null');
    };
    expect(await service.completeWorkout(workout, sets: [set], useKg: true),
        isTrue);
    expect(await service.completeWorkout(workout, sets: [set], useKg: true),
        isTrue);
    expect(rpcCalls, 2);
    expect(service.setLogs.map((s) => s.id), ['set']);
    expect(service.workoutLogs.single.isCompleted, isTrue);
    expect(service.pendingCount, 0);
    service.dispose();
  });

  test(
      'without connection the workout is queued, kept in history and synced later',
      () async {
    SharedPreferences.setMockInitialValues({});
    final now = DateTime.utc(2026, 9, 23);
    final set = SetLog(
        id: 'offline-set',
        workoutLogId: 'offline',
        exerciseId: 'exercise',
        setNumber: 1,
        weight: 80,
        reps: 5,
        createdAt: now,
        updatedAt: now);
    final workout = WorkoutLog(
        id: 'offline',
        userId: 'user',
        sessionTypeId: 'session',
        programId: 'program',
        startTime: now,
        isCompleted: false,
        createdAt: now,
        updatedAt: now);
    var online = false;
    var saved = 0;
    handle = (request) async {
      if (!online) {
        (await request.response.detachSocket()).destroy();
        return;
      }
      expect(request.uri.path, '/rest/v1/rpc/save_workout');
      saved++;
      request.response.headers.contentType = ContentType.json;
      request.response.write('null');
    };
    final service = WorkoutService();
    expect(await service.completeWorkout(workout, sets: [set], useKg: true),
        isFalse);
    expect(service.pendingCount, 1);
    expect(service.workoutLogs.single.id, 'offline');

    // A fresh app start still knows about the queued workout.
    final restarted = WorkoutService();
    await restarted.syncPending('user');
    expect(restarted.pendingCount, 1);
    expect(saved, 0);

    online = true;
    await restarted.syncPending('user');
    expect(saved, 1);
    expect(restarted.pendingCount, 0);
    service.dispose();
    restarted.dispose();
  });

  test('server rejections are not queued as if offline', () async {
    SharedPreferences.setMockInitialValues({});
    final now = DateTime.utc(2026, 9, 23);
    handle = (request) async {
      request.response.statusCode = 400;
      request.response.headers.contentType = ContentType.json;
      request.response
          .write(jsonEncode({'message': 'units_changed', 'code': 'P0001'}));
    };
    final service = WorkoutService();
    await expectLater(
        service.completeWorkout(
            WorkoutLog(
                id: 'w',
                userId: 'user',
                sessionTypeId: 's',
                programId: 'p',
                startTime: now,
                isCompleted: false,
                createdAt: now,
                updatedAt: now),
            sets: [],
            useKg: false),
        throwsA(isA<PostgrestException>()));
    expect(service.pendingCount, 0);
    expect(service.workoutLogs, isEmpty);
    service.dispose();
  });

  test('nutrition paginates foods and ignores responses after logout',
      () async {
    final foods = List.generate(
        501,
        (i) => {
              'id': 'food-$i',
              'name': 'Food $i',
              'unit': 'g',
              'base_quantity': 100,
              'calories': 100,
              'protein': 10,
              'carbs': 10,
              'fat': 2,
            });
    handle = (request) async {
      final query = request.uri.queryParameters;
      expect(query['user_id'], 'eq.user');
      request.response.headers.contentType = ContentType.json;
      final table = request.uri.path.split('/').last;
      if (table == 'nutrition_foods') {
        final offset = int.parse(query['offset'] ?? '0');
        request.response
            .write(jsonEncode(foods.skip(offset).take(500).toList()));
      } else if (table == 'nutrition_goals') {
        expect(query['date'], 'lte.2026-09-23');
        request.response.write(jsonEncode([
          {
            'date': '2026-09-20',
            'calories': 2200,
            'protein': 150,
            'carbs': 250,
            'fat': 60
          }
        ]));
      } else if (table == 'nutrition_days') {
        request.response.write('[{"is_complete":true}]');
      } else {
        expect(query['date'], 'eq.2026-09-23');
        request.response.write('[]');
      }
    };
    final service = NutritionService();
    await service.loadDay('user', DateTime(2026, 9, 23));
    expect(service.foods.length, 501);
    expect(service.goal!.nutrients.calories, 2200);
    expect(service.isComplete, isTrue);
    final pending = service.loadDay('user', DateTime(2026, 9, 23));
    service.clear();
    await pending;
    expect(service.foods, isEmpty);
    expect(service.goal, isNull);
    expect(service.isComplete, isFalse);
    service.dispose();
  });
}
