// Authentication Manager - Base interface for auth implementations
//
// This abstract class and mixins define the contract for authentication systems.
// Implement this with concrete classes for Firebase, Supabase, or local auth.
//
// Usage:
// 1. Create a concrete class extending AuthManager
// 2. Mix in the required authentication provider mixins
// 3. Implement all abstract methods with your auth provider logic

import 'package:flutter/material.dart';
import 'package:lift_cycle/models/user.dart' as app;

// Core authentication operations that all auth implementations must provide
abstract class AuthManager {
  Stream<app.User?> get authStateChanges;
  app.User? get currentUser;
  
  Future<void> signOut();
  Future<void> deleteUser(BuildContext context);
  Future<void> updateEmail({required String email, required BuildContext context});
  Future<void> resetPassword({required String email, required BuildContext context});
}

// Email/password authentication mixin
mixin EmailSignInManager on AuthManager {
  Future<app.User?> signInWithEmail(
    BuildContext context,
    String email,
    String password,
  );

  Future<app.User?> createAccountWithEmail(
    BuildContext context,
    String email,
    String password,
  );
}
