import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:lift_cycle/models/set_log.dart';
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
      await request.response.close();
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
      'workout retry uses a single RPC and refreshes without duplicate cached sets',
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
    final service = WorkoutService();
    var rpcCalls = 0;
    handle = (request) async {
      request.response.headers.contentType = ContentType.json;
      switch (request.uri.path) {
        case '/rest/v1/rpc/complete_workout':
          rpcCalls++;
          final payload = jsonDecode(await utf8.decoder.bind(request).join());
          expect(payload['p_sets'], [set.toJson()]);
          expect(payload['p_use_kg'], true);
          expect(payload['p_workout_id'], 'workout');
          request.response.write('null');
        case '/rest/v1/workout_logs':
          request.response.write(jsonEncode({
            'id': 'workout',
            'user_id': 'user',
            'session_type_id': 'session',
            'program_id': 'program',
            'start_time': now.toIso8601String(),
            'end_time': now.toIso8601String(),
            'is_completed': true,
            'created_at': now.toIso8601String(),
            'updated_at': now.toIso8601String(),
          }));
        case '/rest/v1/set_logs':
          expect(request.method, 'GET');
          request.response.write(jsonEncode([set.toJson()]));
        default:
          fail('Unexpected request ${request.method} ${request.uri}');
      }
    };
    await service.completeWorkout('workout', sets: [set], useKg: true);
    await service.completeWorkout('workout', sets: [set], useKg: true);
    expect(rpcCalls, 2);
    expect(service.setLogs.map((s) => s.id), ['set']);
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
