import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/extensions/context_extensions.dart';
import '../../../core/theme/tokens/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import 'auth_view_model.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _loading = false;
  String? _error;
  String? _success;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref
          .read(authViewModelProvider.notifier)
          .signIn(_username.text, _password.text);
      if (mounted) setState(() => _success = 'Sesión iniciada correctamente.');
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final variant = colors.onSurfaceVariant;

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.pageMargin,
              vertical: AppSpacing.xl,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: constraints.maxHeight - AppSpacing.xl * 2,
              ),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Barra superior mínima con selector de tema
                    Row(
                      children: [
                        const Spacer(),
                        CaptionText(
                          context.isDark ? 'Oscuro' : 'Claro',
                          color: variant,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        const ThemeToggle(),
                      ],
                    ),
                    const Spacer(),
                    const SizedBox(height: AppSpacing.section),
                    // Logo y bienvenida
                    const Center(child: AppLogo(width: 240)),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'Bienvenido',
                      textAlign: TextAlign.center,
                      style: context.text.displayMedium,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Inicia sesión para consultar tus vacaciones y asistencias.',
                      textAlign: TextAlign.center,
                      style: context.text.bodyMedium?.copyWith(color: variant),
                    ),
                    const SizedBox(height: AppSpacing.section),
                    // Formulario agrupado
                    AutofillGroup(
                      child: GroupedList(
                        children: [
                          GroupedTextField(
                            controller: _username,
                            hint: 'Usuario',
                            icon: Icons.person_outline_rounded,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.username],
                            onSubmitted: (_) => _passwordFocus.requestFocus(),
                          ),
                          GroupedTextField(
                            controller: _password,
                            focusNode: _passwordFocus,
                            hint: 'Contraseña',
                            icon: Icons.lock_outline_rounded,
                            obscure: true,
                            textInputAction: TextInputAction.done,
                            autofillHints: const [AutofillHints.password],
                            onSubmitted: (_) => _submit(),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    FeedbackBanner(message: _error, type: FeedbackType.error),
                    FeedbackBanner(
                      message: _success,
                      type: FeedbackType.success,
                    ),
                    if (_error != null || _success != null)
                      const SizedBox(height: AppSpacing.lg),
                    PrimaryButton(
                      label: 'Iniciar sesión',
                      loading: _loading,
                      onPressed: _submit,
                    ),
                    const SizedBox(height: AppSpacing.lg + AppSpacing.xs),
                    Text(
                      '¿Problemas para entrar? Contacta a Recursos Humanos.',
                      textAlign: TextAlign.center,
                      style: context.text.bodyMedium?.copyWith(color: variant),
                    ),
                    const SizedBox(height: AppSpacing.section),
                    const Spacer(),
                    CaptionText(
                      'KAIS · Bienestar Laboral',
                      color: variant,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
