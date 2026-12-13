import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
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

      if (response.session != null && response.user != null) {
        await userService.loadUser(response.user!.id);
        return userService.currentUser;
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

  /// Deletes the account on the server (every table cascades from it), then
  /// forgets this account's preferences on the phone and ends the session.
  /// If the server call fails nothing local is touched and the error is
  /// rethrown, so the user can retry.
  @override
  Future<void> deleteUser(BuildContext context) async {
    final user = SupabaseConfig.auth.currentUser;
    if (user == null) return;
    try {
      await SupabaseConfig.client.rpc('delete_user');
    } catch (e) {
      debugPrint('Delete user error: $e');
      rethrow;
    }
    // Reminders, drafts, Health and shortcut flags are keyed by user id.
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().where((k) => k.contains(user.id)).toList()) {
      await prefs.remove(key);
    }
    try {
      // The session is removed locally first; the server may already reject
      // the token of a deleted account.
      await SupabaseConfig.auth.signOut();
    } catch (e) {
      debugPrint('Sign out after account deletion: $e');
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
