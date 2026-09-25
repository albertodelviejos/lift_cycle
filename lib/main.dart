import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'dart:async';
import 'package:lift_cycle/theme.dart';
import 'package:lift_cycle/nav.dart';
import 'package:lift_cycle/services/user_service.dart';
import 'package:lift_cycle/services/exercise_service.dart';
import 'package:lift_cycle/services/program_service.dart';
import 'package:lift_cycle/services/workout_service.dart';
import 'package:lift_cycle/services/body_metrics_service.dart';
import 'package:lift_cycle/services/nutrition_service.dart';
import 'package:lift_cycle/services/streak_service.dart';
import 'package:lift_cycle/supabase/supabase_config.dart';
import 'package:lift_cycle/auth/supabase_auth_manager.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SupabaseConfig.initialize();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => UserService()),
        ChangeNotifierProvider(create: (_) => ExerciseService()),
        ChangeNotifierProvider(create: (_) => ProgramService()),
        ChangeNotifierProvider(create: (_) => WorkoutService()),
        ChangeNotifierProvider(create: (_) => BodyMetricsService()),
        ChangeNotifierProvider(create: (_) => NutritionService()),
        ChangeNotifierProvider.value(value: StreakService.instance),
        Provider(create: (context) => SupabaseAuthManager(context.read<UserService>())),
      ],
      child: const AppInitializer(),
    );
  }
}

class AppInitializer extends StatefulWidget {
  const AppInitializer({super.key});

  @override
  State<AppInitializer> createState() => _AppInitializerState();
}

class _AppInitializerState extends State<AppInitializer>
    with WidgetsBindingObserver {
  bool _isInitialized = false;
  StreamSubscription<dynamic>? _authSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeApp();

    // Keep app data in sync with auth state changes (login/logout) without
    // requiring a full restart.
    _authSub = SupabaseConfig.auth.onAuthStateChange.listen((data) async {
      final userId = data.session?.user.id;
      if (userId == null) {
        // Logged out
        if (!mounted) return;
        context.read<UserService>().clear();
        context.read<ExerciseService>().clear();
        context.read<ProgramService>().clear();
        context.read<WorkoutService>().clear();
        context.read<BodyMetricsService>().clear();
        context.read<NutritionService>().clear();
        await context.read<StreakService>().clear();
      } else {
        await _loadAllForUser(userId);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the gym: upload workouts that were finished without signal.
    final userId = SupabaseConfig.auth.currentUser?.id;
    if (state == AppLifecycleState.resumed && userId != null) {
      context.read<WorkoutService>().syncPending(userId);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSub?.cancel();
    super.dispose();
  }

  Future<void> _loadAllForUser(String userId) async {
    try {
      // Read every service before the first await: the context may change.
      final authManager = context.read<SupabaseAuthManager>();
      final exercises = context.read<ExerciseService>();
      final programs = context.read<ProgramService>();
      final workouts = context.read<WorkoutService>();
      final metrics = context.read<BodyMetricsService>();
      final streaks = context.read<StreakService>();
      await authManager.userService.loadUser(userId);
      await exercises.loadExercises(userId);
      await programs.loadPrograms(userId);
      // A brand-new account gets a starter catalog and program (server checks
      // that the account is really empty, so this is safe to call every time).
      if (exercises.exercises.isEmpty && programs.programs.isEmpty) {
        try {
          final seeded = await SupabaseConfig.client.rpc('seed_starter_training');
          if (seeded == true) {
            await exercises.loadExercises(userId);
            await programs.loadPrograms(userId);
          }
        } catch (e) {
          debugPrint('AppInitializer: starter training not created: $e');
        }
      }
      await workouts.loadWorkouts(userId);
      await metrics.loadMetrics(userId);
      await streaks.load(userId);
    } catch (e) {
      // Don't block app usage; screens will show their own errors when needed.
      debugPrint('AppInitializer: failed to load data after auth change: $e');
    }
  }

  Future<void> _initializeApp() async {
    final userId = SupabaseConfig.auth.currentUser?.id;

    if (userId != null) {
      await _loadAllForUser(userId);
    }

    setState(() => _isInitialized = true);
  }

  @override
  Widget build(BuildContext context) {
    if (!_isInitialized) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: lightTheme,
        darkTheme: darkTheme,
        themeMode: ThemeMode.system,
        home: Scaffold(body: Center(child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.fitness_center_rounded, size: 44),
            const SizedBox(height: 20),
            Text('LIFT CYCLE', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: 4)),
            const SizedBox(height: 24),
            const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
          ],
        ))),
      );
    }

    return MaterialApp.router(
      title: 'Lift Cycle',
      debugShowCheckedModeBanner: false,
      theme: lightTheme,
      darkTheme: darkTheme,
      themeMode: ThemeMode.system,
      routerConfig: AppRouter.router,
    );
  }
}
