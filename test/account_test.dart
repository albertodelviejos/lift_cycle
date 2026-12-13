import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:lift_cycle/auth/supabase_auth_manager.dart';
import 'package:lift_cycle/models/user.dart' as app;
import 'package:lift_cycle/services/user_service.dart';
import 'package:lift_cycle/services/workout_service.dart';
import 'package:lift_cycle/supabase/supabase_config.dart';

const _userId = '11111111-1111-1111-1111-111111111111';
const _otherId = '22222222-2222-2222-2222-222222222222';

/// deleteUser takes a context from the AuthManager interface but never uses it.
class _UnusedContext implements BuildContext {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

String _jwt(String sub) {
  String part(Map<String, Object> value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  final exp =
      DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
          1000;
  return '${part({'alg': 'HS256', 'typ': 'JWT'})}.'
      '${part({'sub': sub, 'exp': exp, 'role': 'authenticated'})}.signature';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  late HttpServer server;
  late Future<void> Function(HttpRequest) handle;
  final requests = <String>[];

  Future<void> json(HttpRequest request, Object? body, {int status = 200}) async {
    request.response.statusCode = status;
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode(body));
  }

  /// Answers sign-in and profile reads; [extra] handles everything else.
  Future<void> Function(HttpRequest) backend(
          Future<void> Function(HttpRequest) extra) =>
      (request) async {
        requests.add('${request.method} ${request.uri.path}');
        final now = DateTime.now().toUtc().toIso8601String();
        if (request.uri.path == '/auth/v1/token') {
          return json(request, {
            'access_token': _jwt(_userId),
            'token_type': 'bearer',
            'expires_in': 3600,
            'refresh_token': 'refresh',
            'user': {
              'id': _userId,
              'aud': 'authenticated',
              'email': 'me@example.test',
              'app_metadata': {},
              'user_metadata': {},
              'created_at': now,
            },
          });
        }
        if (request.method == 'GET' && request.uri.path == '/rest/v1/users') {
          return json(request, {
            'id': _userId,
            'name': 'Me',
            'email': 'me@example.test',
            'use_kg': true,
            'created_at': now,
            'updated_at': now,
          });
        }
        return extra(request);
      };

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      await handle(request);
      try {
        await request.response.close();
      } catch (_) {}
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
  setUp(requests.clear);

  test('profile saves never send the email or the weight unit', () async {
    Map<String, dynamic>? sent;
    handle = (request) async {
      sent = jsonDecode(await utf8.decoder.bind(request).join())
          as Map<String, dynamic>;
      await json(request, [sent]);
    };
    final now = DateTime.utc(2026, 12, 13);
    await UserService().updateUser(app.User(
        id: _userId,
        name: 'Renamed',
        email: 'me@example.test',
        useKg: false,
        heightCm: null,
        createdAt: now,
        updatedAt: now));
    expect(sent!.keys.toSet(), UserService.editableColumns.toSet());
    expect(sent!['name'], 'Renamed');
    // Explicit nulls still clear optional fields.
    expect(sent!.containsKey('height_cm'), true);
  });

  test('a failed deletion keeps the session and everything on the phone',
      () async {
    handle = backend((request) async {
      if (request.uri.path == '/auth/v1/logout') {
        request.response.statusCode = 204;
        return;
      }
      await json(request, {'message': 'boom'}, status: 500);
    });
    final auth = SupabaseAuthManager(UserService());
    await SupabaseConfig.auth
        .signInWithPassword(email: 'me@example.test', password: 'secret');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('reminder_workout:$_userId', true);

    await expectLater(auth.deleteUser(_UnusedContext()), throwsA(anything));
    expect(requests, contains('POST /rest/v1/rpc/delete_user'));
    expect(SupabaseConfig.auth.currentSession, isNotNull);
    expect(prefs.getBool('reminder_workout:$_userId'), true);
    await SupabaseConfig.auth.signOut();
  });

  test('deleting the account removes it on the server, then on the phone',
      () async {
    String? deleteAuthorization;
    handle = backend((request) async {
      if (request.uri.path == '/rest/v1/rpc/delete_user') {
        deleteAuthorization = request.headers.value('authorization');
        request.response.statusCode = 204;
        return;
      }
      if (request.uri.path == '/auth/v1/logout') {
        // The account is gone: the server no longer knows its token.
        return json(request, {'msg': 'User not found'}, status: 404);
      }
      await json(request, {'message': 'unexpected'}, status: 500);
    });
    final auth = SupabaseAuthManager(UserService());
    await SupabaseConfig.auth
        .signInWithPassword(email: 'me@example.test', password: 'secret');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('reminder_workout:$_userId', true);
    await prefs.setString('workout_draft_v1:$_userId:session', '{}');
    await prefs.setBool('reminder_workout:$_otherId', true);
    await prefs.setString(
        'pending_workouts_v1',
        jsonEncode([
          {'user_id': _userId, 'p_workout_id': 'mine'},
          {'user_id': _otherId, 'p_workout_id': 'theirs'},
        ]));

    await auth.deleteUser(_UnusedContext());
    await WorkoutService().forgetUser(_userId);

    // The RPC runs as the signed-in user: delete_user deletes auth.uid().
    final token = deleteAuthorization!.substring('Bearer '.length);
    final claims = jsonDecode(utf8.decode(
        base64Url.decode(base64Url.normalize(token.split('.')[1])))) as Map;
    expect(claims['sub'], _userId);
    expect(SupabaseConfig.auth.currentSession, isNull);
    expect(prefs.getKeys().where((k) => k.contains(_userId)), isEmpty);
    expect(prefs.getBool('reminder_workout:$_otherId'), true);
    final pending = jsonDecode(prefs.getString('pending_workouts_v1')!) as List;
    expect(pending.map((p) => p['p_workout_id']), ['theirs']);
  });
}
