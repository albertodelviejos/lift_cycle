import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:lift_cycle/auth/supabase_auth_manager.dart';
import 'package:lift_cycle/nav.dart';
import 'package:lift_cycle/theme.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _error = null;
      _isLoading = true;
    });

    try {
      if (!_formKey.currentState!.validate()) return;
      final auth = context.read<SupabaseAuthManager>();
      await auth.signInWithEmail(context, _emailController.text.trim(), _passwordController.text);
      if (mounted) context.go(AppRoutes.home);
    } catch (e) {
      debugPrint('Login failed: $e');
      if (mounted) {
        setState(() => _error = 'Couldn\'t sign in. Check your email and password.');
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: AppSpacing.paddingLg,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _AuthHeader(
                    title: 'Lift Cycle',
                    subtitle: 'Your training. Your records. Your next step.',
                    icon: Icons.fitness_center,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Card(
                    child: Padding(
                      padding: AppSpacing.paddingLg,
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('Welcome back', style: context.textStyles.titleLarge?.semiBold),
                            const SizedBox(height: AppSpacing.md),
                            TextFormField(
                              controller: _emailController,
                              keyboardType: TextInputType.emailAddress,
                              autofillHints: const [AutofillHints.email],
                              decoration: const InputDecoration(
                                labelText: 'Email',
                                prefixIcon: Icon(Icons.email_outlined),
                              ),
                              validator: (v) {
                                final value = (v ?? '').trim();
                                if (value.isEmpty) return 'Enter your email';
                                if (!value.contains('@')) return 'Invalid email';
                                return null;
                              },
                            ),
                            const SizedBox(height: AppSpacing.md),
                            TextFormField(
                              controller: _passwordController,
                              obscureText: _obscure,
                              autofillHints: const [AutofillHints.password],
                              decoration: InputDecoration(
                                labelText: 'Password',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  onPressed: () => setState(() => _obscure = !_obscure),
                                  icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                                ),
                              ),
                              validator: (v) {
                                if ((v ?? '').isEmpty) return 'Enter your password';
                                if ((v ?? '').length < 6) return 'At least 6 characters';
                                return null;
                              },
                            ),
                            if (_error != null) ...[
                              const SizedBox(height: AppSpacing.md),
                              _InlineError(text: _error!),
                            ],
                            const SizedBox(height: AppSpacing.lg),
                            SizedBox(
                              height: 50,
                              child: ElevatedButton.icon(
                                onPressed: _isLoading ? null : _submit,
                                icon: Icon(Icons.login, color: cs.onPrimary),
                                label: _isLoading
                                    ? SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(strokeWidth: 2, color: cs.onPrimary),
                                      )
                                    : Text('Sign in', style: TextStyle(color: cs.onPrimary)),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            TextButton(
                              onPressed: _isLoading ? null : () => context.push(AppRoutes.register),
                              child: Text('Create account', style: TextStyle(color: cs.primary)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (kIsWeb) ...[
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'Tip: if you\'re testing on the web, also check your spam folder when resetting your password.',
                      style: context.textStyles.bodySmall?.withColor(cs.onSurfaceVariant),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AuthHeader extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;

  const _AuthHeader({required this.title, required this.subtitle, required this.icon});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: AppSpacing.paddingLg,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        gradient: LinearGradient(
          colors: [cs.primaryContainer, cs.secondary.withValues(alpha: 0.18)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: cs.surface.withValues(alpha: 0.75),
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: Icon(icon, color: cs.primary),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.textStyles.headlineSmall?.semiBold),
                const SizedBox(height: AppSpacing.xs),
                Text(subtitle, style: context.textStyles.bodyMedium?.withColor(cs.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  final String text;

  const _InlineError({required this.text});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      decoration: BoxDecoration(
        color: cs.errorContainer.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: cs.onErrorContainer, size: 18),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(text, style: context.textStyles.bodySmall?.withColor(cs.onErrorContainer))),
        ],
      ),
    );
  }
}
