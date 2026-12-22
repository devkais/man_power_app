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
import 'widgets/logo_acceso.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  final _logo = GlobalKey(debugLabel: 'logo-acceso');

  @override
  void dispose() {
    // La contraseña solo vive en este campo: se descarta al abandonar.
    _password.clear();
    _username.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  /// Arriba, el mismo margen que la barra de las pestañas.
  static const _margen = EdgeInsets.fromLTRB(
    AppSpacing.pageMargin,
    PageScaffold.headerVerticalPadding,
    AppSpacing.pageMargin,
    AppSpacing.xl,
  );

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
    final exito = estado is LoginCompletado ? 'Sesión iniciada.' : null;
    // Los avisos sobre el celular ocupan el lugar del formulario.
    final avisoEquipo = switch (estado) {
      EquipoBloqueado(:final mensaje) => EquipoBloqueadoView(
        mensaje: mensaje,
        onCambiarUsuario: _cambiarUsuario,
      ),
      LoginState(desdePendiente: true) => EquipoPendienteView(
        estado: estado,
        onReintentar: _submit,
        onCambiarUsuario: _cambiarUsuario,
      ),
      _ => null,
    };

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: _margen,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: constraints.maxHeight - _margen.vertical,
              ),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Barra superior mínima, a la altura de la de Inicio: así
                    // el logo no se mueve al entrar.
                    SizedBox(
                      height: PageScaffold.headerHeightOf(context),
                      child: Row(
                        children: [
                          if (avisoEquipo != null)
                            LogoAcceso(key: _logo, enEncabezado: true),
                          const Spacer(),
                          CaptionText(
                            context.isDark ? 'Oscuro' : 'Claro',
                            color: variant,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          const ThemeToggle(),
                        ],
                      ),
                    ),
                    const Spacer(),
                    const SizedBox(height: AppSpacing.section),
                    if (avisoEquipo != null)
                      _Entrada(child: avisoEquipo)
                    else ...[
                      // Logo y bienvenida
                      Center(
                        child: LogoAcceso(key: _logo, enEncabezado: false),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        'Bienvenido',
                        textAlign: TextAlign.center,
                        style: context.text.displayMedium,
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
                        '¿Problemas para entrar? Contacta a RRHH.',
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

/// Aparición del aviso que sustituye al formulario: cuando el logo deja libre
/// el centro, sube un poco mientras se hace visible. Con movimiento reducido
/// aparece sin más.
class _Entrada extends StatelessWidget {
  const _Entrada({required this.child});

  final Widget child;

  static final _duracion = LogoAcceso.despeje + AppMotion.stageEnter;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(
      begin: MediaQuery.disableAnimationsOf(context) ? 1 : 0,
      end: 1,
    ),
    duration: _duracion,
    curve: Interval(
      LogoAcceso.despeje.inMilliseconds / _duracion.inMilliseconds,
      1,
      curve: AppMotion.enterCurve,
    ),
    child: child,
    builder: (_, t, child) => IgnorePointer(
      ignoring: t == 0,
      child: Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 10 * (1 - t)),
          child: Transform.scale(scale: 0.98 + 0.02 * t, child: child),
        ),
      ),
    ),
  );
}
