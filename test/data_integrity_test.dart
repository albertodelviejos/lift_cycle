import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:lift_cycle/models/set_log.dart';
import 'package:lift_cycle/services/workout_service.dart';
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
}
