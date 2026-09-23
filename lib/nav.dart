import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lift_cycle/screens/main_navigation.dart';
import 'package:lift_cycle/screens/settings_screen.dart';
import 'package:lift_cycle/screens/workout_session_screen.dart';
import 'package:lift_cycle/screens/history_screen.dart';
import 'package:lift_cycle/screens/login_screen.dart';
import 'package:lift_cycle/screens/register_screen.dart';
import 'package:lift_cycle/screens/exercises_screen.dart';
import 'package:lift_cycle/supabase/supabase_config.dart';

class GoRouterAuthRefresh extends ChangeNotifier {
  GoRouterAuthRefresh() {
    _sub =
        SupabaseConfig.auth.onAuthStateChange.listen((_) => notifyListeners());
  }

  late final StreamSubscription<dynamic> _sub;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

class AppRouter {
  static final GoRouterAuthRefresh _authRefresh = GoRouterAuthRefresh();

  static final GoRouter router = GoRouter(
    initialLocation: AppRoutes.home,
    refreshListenable: _authRefresh,
    redirect: (context, state) {
      final isLoggedIn = SupabaseConfig.auth.currentSession != null;
      final isGoingToAuth = state.matchedLocation == AppRoutes.login ||
          state.matchedLocation == AppRoutes.register;
      if (!isLoggedIn && !isGoingToAuth) return AppRoutes.login;
      if (isLoggedIn && isGoingToAuth) return AppRoutes.home;
      return null;
    },
    routes: [
      GoRoute(
        path: AppRoutes.login,
        name: 'login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: AppRoutes.register,
        name: 'register',
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(
        path: AppRoutes.home,
        name: 'home',
        pageBuilder: (context, state) =>
            const NoTransitionPage(child: MainNavigation(initialIndex: 0)),
      ),
      GoRoute(
        path: AppRoutes.programs,
        name: 'programs',
        pageBuilder: (context, state) =>
            const NoTransitionPage(child: MainNavigation(initialIndex: 1)),
      ),
      GoRoute(
        path: AppRoutes.history,
        name: 'history',
        pageBuilder: (context, state) =>
            const NoTransitionPage(child: MainNavigation(initialIndex: 2)),
        routes: [
          GoRoute(
            path: ':workoutId',
            name: 'workout-detail',
            builder: (context, state) {
              final workoutId = state.pathParameters['workoutId']!;
              return WorkoutDetailScreen(workoutId: workoutId);
            },
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.progress,
        name: 'progress',
        pageBuilder: (context, state) =>
            const NoTransitionPage(child: MainNavigation(initialIndex: 3)),
      ),
      GoRoute(
        path: AppRoutes.nutrition,
        name: 'nutrition',
        pageBuilder: (context, state) =>
            const NoTransitionPage(child: MainNavigation(initialIndex: 4)),
      ),
      GoRoute(
        path: AppRoutes.settings,
        name: 'settings',
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: '${AppRoutes.workout}/:sessionTypeId',
        name: 'workout-session',
        builder: (context, state) {
          final sessionTypeId = state.pathParameters['sessionTypeId']!;
          return WorkoutSessionScreen(sessionTypeId: sessionTypeId);
        },
      ),
      GoRoute(
        path: AppRoutes.exercises,
        name: 'exercises',
        builder: (context, state) => const ExercisesScreen(),
      ),
    ],
  );
}

class AppRoutes {
  static const String home = '/';
  static const String login = '/login';
  static const String register = '/register';
  static const String programs = '/programs';
  static const String history = '/history';
  static const String progress = '/progress';
  static const String settings = '/settings';
  static const String nutrition = '/nutrition';
  static const String workout = '/workout';
  static const String exercises = '/exercises';
}
