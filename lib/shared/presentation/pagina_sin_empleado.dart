import 'package:flutter/material.dart';

import '../../core/extensions/context_extensions.dart';
import '../../core/theme/tokens/app_spacing.dart';
import '../../core/widgets/widgets.dart';
import 'empleado_header.dart';

/// Una pestaña de una cuenta sin empleado vinculado: no hay nada que consultar
/// ni que hacer en ella, y el motivo ya lo dice la franja del shell.
class PaginaSinEmpleado extends StatelessWidget {
  const PaginaSinEmpleado({super.key, required this.titulo});

  final String titulo;

  @override
  Widget build(BuildContext context) => PageScaffold(
    header: const EmpleadoHeader(),
    body: PageScrollView(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(titulo, style: context.text.headlineLarge),
            const SizedBox(height: AppSpacing.md),
            const CaptionText('Sin registros'),
          ],
        ),
      ],
    ),
  );
}
