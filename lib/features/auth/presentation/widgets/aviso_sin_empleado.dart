import 'package:flutter/material.dart';

import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../core/widgets/widgets.dart';

/// Franja fija para una cuenta sin empleado vinculado (`empleadoId: null`):
/// entra a la app, pero no tiene datos personales que consultar.
class AvisoSinEmpleado extends StatelessWidget {
  const AvisoSinEmpleado({super.key});

  @override
  Widget build(BuildContext context) => const SafeArea(
    bottom: false,
    child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal: AppSpacing.pageMargin,
        vertical: AppSpacing.sm,
      ),
      child: FeedbackBanner(
        message:
            'Tu usuario no está vinculado a un empleado. Comunícate con '
            'Recursos Humanos.',
        type: FeedbackType.warning,
      ),
    ),
  );
}
