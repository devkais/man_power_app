import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/tokens/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import 'acceso_biometrico_providers.dart';
import 'auth_view_model.dart';

/// Pantalla breve mientras se restaura la sesión guardada. Si no se pudo
/// comprobar (sin conexión, servicio caído), la sesión no se pierde: ofrece
/// reintentar o ir al inicio de sesión.
class SplashPage extends ConsumerWidget {
  const SplashPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sesion = ref.watch(authViewModelProvider);
    final error = sesion.isLoading ? null : sesion.error;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.pageMargin,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Center(child: AppLogo(width: 120, height: 64)),
                const SizedBox(height: AppSpacing.xl),
                if (error == null)
                  // Tapado por el desbloqueo no tiene sentido que gire.
                  Center(
                    child: ref.watch(appBloqueadaProvider)
                        ? null
                        : const CircularProgressIndicator.adaptive(),
                  )
                else ...[
                  FeedbackBanner(
                    message: error is AppException
                        ? error.message
                        : 'No se pudo restaurar tu sesión.',
                    type: FeedbackType.error,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  PrimaryButton(
                    label: 'Reintentar',
                    onPressed: () => ref.invalidate(authViewModelProvider),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextButton(
                    onPressed: () => ref
                        .read(authViewModelProvider.notifier)
                        .omitirRestauracion(),
                    child: const Text('Ir al inicio de sesión'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
