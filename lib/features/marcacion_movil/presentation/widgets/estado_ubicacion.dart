import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../core/widgets/widgets.dart';
import '../../domain/resultado_marcacion.dart';
import '../marcacion_state.dart';
import 'indicador_progreso.dart';
import 'tarjeta_sucursal.dart';

/// «Tu ubicación»: la sucursal más cercana o lo que falta para saberlo, con
/// la acción que lo resuelve.
class SeccionUbicacion extends StatelessWidget {
  const SeccionUbicacion({
    super.key,
    required this.estado,
    required this.onPermitir,
    required this.onReintentar,
    required this.onAjustes,
  });

  final EstadoUbicacion estado;

  /// Muestra el diálogo del sistema: solo desde un aviso que explique para qué.
  final VoidCallback onPermitir;

  /// Vuelve a buscar la posición sin preguntar nada.
  final VoidCallback onReintentar;
  final void Function(CausaUbicacion causa) onAjustes;

  @override
  Widget build(BuildContext context) => GroupedList(
    header: 'Tu ubicación',
    children: [
      Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: switch (estado) {
          final UbicacionLista lista => TarjetaSucursal(ubicacion: lista),
          UbicacionSinComprobar() || BuscandoUbicacion() =>
            const IndicadorProgreso('Buscando tu posición…'),
          PermisoPendiente() => _Aviso(
            icono: Icons.location_searching_rounded,
            titulo: 'Permiso de ubicación',
            detalle: _paraQue,
            acciones: [('Permitir ubicación', onPermitir)],
          ),
          UbicacionSinSenal() => _Aviso(
            icono: Icons.gps_not_fixed_rounded,
            titulo: 'Sin señal de ubicación',
            detalle: 'Acércate a una ventana o sal al exterior.',
            acciones: [('Reintentar', onReintentar)],
          ),
          UbicacionBloqueada(:final causa) => _bloqueada(causa),
        },
      ),
    ],
  );

  static const _paraQue =
      'Para marcar necesitamos tu ubicación precisa. Solo se usa mientras '
      'marcas, nunca en segundo plano.';

  Widget _bloqueada(CausaUbicacion causa) {
    final ajustes = ('Abrir Ajustes', () => onAjustes(causa));
    final reintentar = ('Reintentar', onReintentar);
    final (icono, titulo, detalle, acciones) = switch (causa) {
      CausaUbicacion.permisoDenegado => (
        Icons.location_disabled_rounded,
        'Permiso de ubicación denegado',
        _paraQue,
        [('Permitir ubicación', onPermitir)],
      ),
      CausaUbicacion.permisoBloqueado => (
        Icons.location_disabled_rounded,
        'Permiso de ubicación bloqueado',
        'Activa la ubicación precisa para marcar. Permítela en los Ajustes de '
            'KAIS.',
        [ajustes],
      ),
      CausaUbicacion.gpsApagado => (
        Icons.location_off_outlined,
        'Ubicación desactivada',
        'Activa la ubicación precisa para marcar.',
        [('Activar ubicación', () => onAjustes(causa)), reintentar],
      ),
      CausaUbicacion.soloAproximada => (
        Icons.location_searching_rounded,
        'Falta la ubicación precisa',
        'Activa la ubicación precisa para marcar: la aproximada no alcanza '
            'para saber si estás en la sucursal.',
        [('Permitir precisa', onPermitir), ajustes],
      ),
      CausaUbicacion.sinPosicion => (
        Icons.gps_not_fixed_rounded,
        'Sin señal de ubicación',
        'Inténtalo de nuevo.',
        [reintentar],
      ),
    };
    return _Aviso(
      icono: icono,
      titulo: titulo,
      detalle: detalle,
      acciones: acciones,
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso({
    required this.icono,
    required this.titulo,
    required this.detalle,
    required this.acciones,
  });

  final IconData icono;
  final String titulo;
  final String detalle;
  final List<(String, VoidCallback)> acciones;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(
        liveRegion: true,
        child: Row(
          children: [
            Icon(icono, size: 20, color: context.colors.primary),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: Text(titulo, style: context.text.titleMedium)),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.xs),
      Text(
        detalle,
        style: context.text.bodyMedium?.copyWith(
          color: context.colors.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: AppSpacing.sm),
      Wrap(
        spacing: AppSpacing.xl,
        children: [
          for (final (texto, accion) in acciones)
            LinkButton(label: texto, onPressed: accion),
        ],
      ),
    ],
  );
}
