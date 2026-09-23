import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:lift_cycle/auth/supabase_auth_manager.dart';
import 'package:lift_cycle/nav.dart';
import 'package:lift_cycle/theme.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _password2Controller = TextEditingController();
  bool _isLoading = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _password2Controller.dispose();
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
      final user = await auth.createAccountWithEmail(context, _emailController.text.trim(), _passwordController.text);
      if (mounted) {
        context.go(user == null ? AppRoutes.login : AppRoutes.home);
        if (user == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Revisa tu email para confirmar la cuenta antes de iniciar sesión.')),
          );
        }
      }
    } catch (e) {
      debugPrint('Register failed: $e');
      if (mounted) {
        setState(() => _error = 'No se pudo crear la cuenta. Prueba con otro email.');
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Crear cuenta'),
        leading: IconButton(
          onPressed: _isLoading ? null : () => context.pop(),
          icon: Icon(Icons.arrow_back, color: cs.onSurface),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: AppSpacing.paddingLg,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Card(
                child: Padding(
                  padding: AppSpacing.paddingLg,
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Empieza tu ciclo', style: context.textStyles.headlineSmall?.semiBold),
                        const SizedBox(height: AppSpacing.xs),
                        Text('Crea tu cuenta y guarda tus entrenos en la nube.', style: context.textStyles.bodyMedium?.withColor(cs.onSurfaceVariant)),
                        const SizedBox(height: AppSpacing.lg),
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
                            if (value.isEmpty) return 'Introduce tu email';
                            if (!value.contains('@')) return 'Email inválido';
                            return null;
                          },
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextFormField(
                          controller: _passwordController,
                          obscureText: _obscure,
                          autofillHints: const [AutofillHints.newPassword],
                          decoration: InputDecoration(
                            labelText: 'Contraseña',
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              onPressed: () => setState(() => _obscure = !_obscure),
                              icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                            ),
                          ),
                          validator: (v) {
                            if ((v ?? '').isEmpty) return 'Introduce una contraseña';
                            if ((v ?? '').length < 6) return 'Mínimo 6 caracteres';
                            return null;
                          },
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextFormField(
                          controller: _password2Controller,
                          obscureText: _obscure,
                          autofillHints: const [AutofillHints.newPassword],
                          decoration: const InputDecoration(
                            labelText: 'Repite la contraseña',
                            prefixIcon: Icon(Icons.lock_reset_outlined),
                          ),
                          validator: (v) {
                            if ((v ?? '').isEmpty) return 'Repite la contraseña';
                            if (v != _passwordController.text) return 'Las contraseñas no coinciden';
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
                            icon: Icon(Icons.person_add_alt_1, color: cs.onPrimary),
                            label: _isLoading
                                ? SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: cs.onPrimary),
                                  )
                                : Text('Crear cuenta', style: TextStyle(color: cs.onPrimary)),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextButton(
                          onPressed: _isLoading ? null : () => context.go(AppRoutes.login),
                          child: Text('Ya tengo cuenta', style: TextStyle(color: cs.primary)),
                        ),
                        if (kIsWeb) ...[
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            'Nota: si activas confirmación de email en Supabase, tendrás que verificarlo antes de entrar.',
                            style: context.textStyles.bodySmall?.withColor(cs.onSurfaceVariant),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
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
