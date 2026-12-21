import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/extensions/context_extensions.dart';
import '../../core/theme/tokens/app_spacing.dart';
import '../../core/widgets/widgets.dart';

/// Nombre y subtítulo del empleado que muestra el encabezado.
@immutable
class DatosEmpleado {
  const DatosEmpleado({required this.nombre, required this.subtitulo});

  final String nombre;

  /// "Contabilidad · #1042".
  final String subtitulo;
}

/// Lo conecta `app/` (ver `encabezadoOverrides`): `shared/` no conoce a los
/// módulos que tienen estos datos.
final datosEmpleadoProvider = Provider.autoDispose<DatosEmpleado>(
  (ref) => throw UnimplementedError(
    'datosEmpleadoProvider se conecta en app/ (appOverrides).',
  ),
);

/// Acceso a los avisos junto al nombre; `null` si no hay. Lo conecta `app/`.
final campanaEncabezadoProvider = Provider<Widget?>((ref) => null);

/// Barra superior de las pestañas principales: logo, empleado y tema.
class EmpleadoHeader extends ConsumerWidget {
  const EmpleadoHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final datos = ref.watch(datosEmpleadoProvider);
    final campana = ref.watch(campanaEncabezadoProvider);
    final variant = context.colors.onSurfaceVariant;

    return Row(
      children: [
        const AppLogo(width: 56, height: 32),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                datos.nombre,
                style: context.text.titleMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                datos.subtitulo,
                style: context.text.labelMedium?.copyWith(
                  color: variant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        // Con la mascota apagada, los avisos se abren desde aquí.
        if (campana != null) ...[campana, const SizedBox(width: AppSpacing.md)],
        const ThemeToggle(),
      ],
    );
  }
}
