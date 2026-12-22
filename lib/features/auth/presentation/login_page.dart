import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/extensions/context_extensions.dart';
import '../../../core/theme/tokens/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import 'auth_providers.dart';
import 'login_state.dart';
import 'login_view_model.dart';
import 'widgets/equipo_bloqueado.dart';
import 'widgets/equipo_pendiente.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();

  @override
  void dispose() {
    // La contraseña solo vive en este campo: se descarta al abandonar.
    _password.clear();
    _username.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  LoginViewModel get _vm => ref.read(loginViewModelProvider.notifier);

  Future<void> _submit() {
    FocusScope.of(context).unfocus();
    return _vm.entrar(_username.text, _password.text);
  }

  void _cambiarUsuario() {
    _username.clear();
    _password.clear();
    _vm.reiniciar();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final variant = colors.onSurfaceVariant;
    final estado = ref.watch(loginViewModelProvider);
    // Con el celular bloqueado no hay reintento: la contraseña ya no se usa.
    ref.listen(loginViewModelProvider, (_, actual) {
      if (actual is EquipoBloqueado) _password.clear();
    });
    // El resultado del intento o, antes, el motivo por el que terminó la
    // sesión anterior (bloqueo, vencimiento…).
    final aviso =
        estado.mensaje ?? ref.watch(motivoCierreSesionProvider)?.mensaje;
    final exito = estado is LoginCompletado
        ? 'Sesión iniciada correctamente.'
        : null;
    // Los avisos sobre el celular ocupan el lugar del formulario.
    final avisoEquipo = switch (estado) {
      EquipoBloqueado(:final mensaje) => EquipoBloqueadoView(
        mensaje: mensaje,
        onCambiarUsuario: _cambiarUsuario,
      ),
      LoginState(desdePendiente: true) => EquipoPendienteView(
        cargando: estado.ocupado,
        error: estado.mensaje,
        onReintentar: _submit,
        onCambiarUsuario: _cambiarUsuario,
      ),
      _ => null,
    };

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
                    if (avisoEquipo != null)
                      avisoEquipo
                    else ...[
                      Text(
                        'Bienvenido',
                        textAlign: TextAlign.center,
                        style: context.text.displayMedium,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Inicia sesión para consultar tus vacaciones y asistencias.',
                        textAlign: TextAlign.center,
                        style: context.text.bodyMedium?.copyWith(
                          color: variant,
                        ),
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
                      FeedbackBanner(message: aviso, type: FeedbackType.error),
                      FeedbackBanner(
                        message: exito,
                        type: FeedbackType.success,
                      ),
                      if (aviso != null || exito != null)
                        const SizedBox(height: AppSpacing.lg),
                      PrimaryButton(
                        label: 'Iniciar sesión',
                        loading: estado.ocupado,
                        onPressed: _submit,
                      ),
                      const SizedBox(height: AppSpacing.lg + AppSpacing.xs),
                      Text(
                        '¿Problemas para entrar? Contacta a Recursos Humanos.',
                        textAlign: TextAlign.center,
                        style: context.text.bodyMedium?.copyWith(
                          color: variant,
                        ),
                      ),
                    ],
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
