import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:lift_cycle/auth/auth_manager.dart';
import 'package:lift_cycle/models/user.dart' as app;
import 'package:lift_cycle/supabase/supabase_config.dart';
import 'package:lift_cycle/services/user_service.dart';

class SupabaseAuthManager extends AuthManager with EmailSignInManager {
  final UserService userService;
  final StreamController<app.User?> _authStateController = StreamController<app.User?>.broadcast();
  
  SupabaseAuthManager(this.userService) {
    SupabaseConfig.auth.onAuthStateChange.listen((data) async {
      final session = data.session;
      if (session?.user != null) {
        await userService.loadUser(session!.user.id);
        _authStateController.add(userService.currentUser);
      } else {
        _authStateController.add(null);
      }
    });
  }

  @override
  Stream<app.User?> get authStateChanges => _authStateController.stream;

  @override
  app.User? get currentUser => userService.currentUser;

  @override
  Future<app.User?> signInWithEmail(
    BuildContext context,
    String email,
    String password,
  ) async {
    try {
      final response = await SupabaseConfig.auth.signInWithPassword(
        email: email,
        password: password,
      );

      if (response.user != null) {
        await userService.loadUser(response.user!.id);
        return userService.currentUser;
      }
      return null;
    } catch (e) {
      debugPrint('Sign in error: $e');
      rethrow;
    }
  }

  @override
  Future<app.User?> createAccountWithEmail(
    BuildContext context,
    String email,
    String password,
  ) async {
    try {
      final response = await SupabaseConfig.auth.signUp(
        email: email,
        password: password,
      );

      if (response.user != null) {
        final now = DateTime.now();
        final newUser = app.User(
          id: response.user!.id,
          name: email.split('@').first,
          email: email,
          useKg: true,
          createdAt: now,
          updatedAt: now,
        );
        
        await userService.createUser(newUser);
        return newUser;
      }
      return null;
    } catch (e) {
      debugPrint('Sign up error: $e');
      rethrow;
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await SupabaseConfig.auth.signOut();
    } catch (e) {
      debugPrint('Sign out error: $e');
      rethrow;
    }
  }

  @override
  Future<void> deleteUser(BuildContext context) async {
    try {
      final user = SupabaseConfig.auth.currentUser;
      if (user != null) {
        await SupabaseConfig.client.rpc('delete_user');
      }
    } catch (e) {
      debugPrint('Delete user error: $e');
      rethrow;
    }
  }

  @override
  Future<void> updateEmail({
    required String email,
    required BuildContext context,
  }) async {
    try {
      await SupabaseConfig.auth.updateUser(UserAttributes(
        email: email,
      ));
    } catch (e) {
      debugPrint('Update email error: $e');
      rethrow;
    }
  }

  @override
  Future<void> resetPassword({
    required String email,
    required BuildContext context,
  }) async {
    try {
      await SupabaseConfig.auth.resetPasswordForEmail(email);
    } catch (e) {
      debugPrint('Reset password error: $e');
      rethrow;
    }
  }

  void dispose() {
    _authStateController.close();
  }
}
