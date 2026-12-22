import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../../shared/domain/tono_estado.dart';
import '../../../../shared/presentation/tono_estado_style.dart';
import '../../../asistencias/public/domain.dart';
import '../../../asistencias/public/ui.dart';
import '../marcacion_state.dart';
import 'indicador_progreso.dart';

/// Cómo va o cómo terminó el envío. Sin nada que contar no ocupa espacio.
class ResultadoEnvio extends StatelessWidget {
  const ResultadoEnvio({
    super.key,
    required this.envio,
    required this.onComprobar,
    required this.onVerRegistros,
    required this.onDescartar,
  });

  final EnvioMarcacion envio;
  final VoidCallback onComprobar;
  final VoidCallback onVerRegistros;

  /// Pide confirmar que la marca no aparece en los registros.
  final VoidCallback onDescartar;

  @override
  Widget build(BuildContext context) => switch (envio) {
    SinEnviar(aviso: null) => const SizedBox.shrink(),
    SinEnviar(:final aviso) => FeedbackBanner(
      message: aviso,
      type: FeedbackType.warning,
    ),
    Preparando() => const _Caja(IndicadorProgreso('Preparando tu marca…')),
    VerificandoBiometria() => const _Caja(
      IndicadorProgreso('Confirma tu huella o rostro…'),
    ),
    Enviando() => const _Caja(IndicadorProgreso('Enviando tu marca…')),
    Comprobando() => const _Caja(
      IndicadorProgreso('Comprobando si se registró…'),
    ),
    PorConfirmar(:final aviso, :final puedeDescartar) => _Caja(
      _Mensaje(
        tono: TonoEstado.advertencia,
        icono: Icons.help_outline_rounded,
        titulo: 'Por confirmar',
        lineas: [
          aviso ??
              'Se perdió la respuesta: la marca pudo registrarse. No marques '
                  'otra vez.',
        ],
        acciones: [
          ('Comprobar de nuevo', onComprobar),
          ('Ver mis registros', onVerRegistros),
          if (puedeDescartar) ('Mi marca no aparece', onDescartar),
        ],
      ),
    ),
    Registrada(:final resultado?) => _Caja(
      _Mensaje(
        tono: resultado.estado.tono,
        icono: iconoEstadoMarca(resultado.estado),
        titulo: switch (resultado.estado) {
          EstadoMarca.valida => 'Marca registrada',
          EstadoMarca.pendiente => 'Marca en revisión',
          EstadoMarca.rechazada => 'Marca rechazada',
          EstadoMarca.aprobada => 'Marca aprobada',
          EstadoMarca.desconocido => 'Marca: ${resultado.estadoCodigo}',
        },
        lineas: [
          resultado.mensaje,
          if (resultado.estado != EstadoMarca.valida)
            for (final m in resultado.motivos) textoMotivoMarca(m),
        ],
      ),
    ),
    Registrada(:final recuperada?) => _Caja(
      _Mensaje(
        tono: recuperada.estado?.tono ?? TonoEstado.neutro,
        icono: iconoEstadoMarca(recuperada.estado ?? EstadoMarca.desconocido),
        titulo: 'Tu marca sí se registró',
        lineas: [
          'A las ${Fmt.clock(recuperada.fecha)}'
              '${recuperada.etiquetaEstado == null ? '' : ' · ${recuperada.etiquetaEstado}'}.',
        ],
      ),
    ),
    Registrada() => const SizedBox.shrink(),
    EnvioFallido(:final error) => FeedbackBanner(
      message: error.message,
      type: FeedbackType.error,
    ),
  };
}

class _Caja extends StatelessWidget {
  const _Caja(this.child);
  final Widget child;

  @override
  Widget build(BuildContext context) => GroupedList(
    children: [
      Padding(padding: const EdgeInsets.all(AppSpacing.lg), child: child),
    ],
  );
}

class _Mensaje extends StatelessWidget {
  const _Mensaje({
    required this.tono,
    required this.icono,
    required this.titulo,
    required this.lineas,
    this.acciones = const [],
  });

  final TonoEstado tono;
  final IconData icono;
  final String titulo;
  final List<String> lineas;
  final List<(String, VoidCallback)> acciones;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(
        liveRegion: true,
        child: MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icono, color: tono.color(context)),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(titulo, style: context.text.titleMedium),
                  ),
                ],
              ),
              for (final linea in lineas)
                if (linea.isNotEmpty)
                  Text(linea, style: context.text.bodyMedium),
            ],
          ),
        ),
      ),
      if (acciones.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.xl,
          children: [
            for (final (texto, accion) in acciones)
              LinkButton(label: texto, onPressed: accion),
          ],
        ),
      ],
    ],
  );
}
