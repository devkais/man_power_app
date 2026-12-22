import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../asistencias/public/domain.dart';
import '../../../asistencias/public/ui.dart';
import '../marcacion_state.dart';
import '../marcacion_view_model.dart';
import 'aviso_central.dart';
import 'fila_dato.dart';
import 'indicador_progreso.dart';

/// Un envío sin respuesta: comprobarlo, mirar los registros y, si la marca no
/// aparece, poder marcar otra vez.
class IntentoPorConfirmar extends StatelessWidget {
  const IntentoPorConfirmar({
    super.key,
    required this.envio,
    required this.vm,
    required this.registros,
    required this.onAlternarRegistros,
    required this.onDescartar,
  });

  /// [PorConfirmar] o [Comprobando].
  final EnvioMarcacion envio;
  final MarcacionViewModel vm;

  /// `null` = plegados.
  final AsyncValue<RegistrosPeriodo>? registros;
  final VoidCallback onAlternarRegistros;

  /// Pide confirmar que la marca no aparece en los registros.
  final VoidCallback onDescartar;

  @override
  Widget build(BuildContext context) {
    final (aviso, puedeDescartar) = switch (envio) {
      PorConfirmar(:final aviso, :final puedeDescartar) => (
        aviso,
        puedeDescartar,
      ),
      _ => (null, false),
    };
    final comprobando = envio is Comprobando;
    final visibles = registros;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AvisoCentral(
          icono: Icons.help_outline_rounded,
          color: context.kais.warning,
          titulo: 'Por confirmar',
          texto: aviso ?? 'Tu marca podría haberse guardado.',
          alto: visibles == null ? 168 : 0,
        ),
        const SizedBox(height: AppSpacing.md),
        Center(
          child: Semantics(
            expanded: visibles != null,
            child: LinkButton(
              label: visibles == null ? 'Ver mis registros' : 'Mis registros',
              trailingIcon: visibles == null
                  ? Icons.expand_more_rounded
                  : Icons.expand_less_rounded,
              onPressed: onAlternarRegistros,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (visibles != null) ...[
          _Registros(consulta: visibles, onReintentar: vm.recargarRegistros),
          const SizedBox(height: AppSpacing.md),
        ],
        const SizedBox(height: AppSpacing.sm),
        PrimaryButton(
          label: comprobando ? 'Comprobando…' : 'Comprobar de nuevo',
          icon: comprobando
              ? Icons.hourglass_top_rounded
              : Icons.refresh_rounded,
          loading: comprobando && !MediaQuery.disableAnimationsOf(context),
          onPressed: comprobando ? null : vm.comprobar,
        ),
        // Con los registros a la vista: sin ellos no se puede afirmar nada.
        if (puedeDescartar && registrosMostrados(visibles) != null) ...[
          const SizedBox(height: AppSpacing.md),
          Center(
            child: LinkButton(
              label: 'Mi marca no aparece',
              trailingIcon: null,
              onPressed: onDescartar,
            ),
          ),
        ],
      ],
    );
  }
}

/// Lo que se ve de [consulta] si es un historial recién pedido y completo; si
/// carga, falló o le faltan páginas, `null`.
RegistrosPeriodo? registrosMostrados(AsyncValue<RegistrosPeriodo>? consulta) {
  if (consulta == null || consulta.isLoading || consulta.hasError) return null;
  final registros = consulta.value;
  return registros != null && registros.completo ? registros : null;
}

class _Registros extends StatelessWidget {
  const _Registros({required this.consulta, required this.onReintentar});

  final AsyncValue<RegistrosPeriodo> consulta;
  final VoidCallback onReintentar;

  @override
  Widget build(BuildContext context) {
    final registros = consulta.value;
    final cargando = consulta.isLoading;
    if (registros == null && cargando) {
      return const GroupedList(children: [FilaProgreso('Cargando…')]);
    }
    if (registros == null || (consulta.hasError && !cargando)) {
      return _Fallo('No pudimos cargar tus registros.', onReintentar);
    }
    // Las del reloj no dicen nada de un envío del celular. Las de una fuente
    // que la app no conoce sí pueden ser la causa de la duda.
    final marcas = [
      for (final m in registros.marcas)
        if (m.fuente == FuenteMarca.movil ||
            m.fuente == FuenteMarca.desconocida)
          m,
    ];
    final dosDias = registros.periodo.inicio != registros.periodo.fin;
    return AnimatedOpacity(
      duration: AppMotion.stateChange,
      // Atenuados mientras llegan los nuevos: así la hoja no salta.
      opacity: cargando ? 0.5 : 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!registros.completo && !cargando) ...[
            _Fallo('Información incompleta.', onReintentar),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (marcas.isNotEmpty)
            GroupedList(
              children: [
                for (final m in marcas) MarcaFila(marca: m, conFecha: dosDias),
              ],
            )
          else if (registros.completo)
            const GroupedList(
              children: [
                GroupedTile(
                  icon: Icons.smartphone_rounded,
                  title: 'Sin marcas del celular',
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Fallo extends StatelessWidget {
  const _Fallo(this.texto, this.onReintentar);

  final String texto;
  final VoidCallback onReintentar;

  @override
  Widget build(BuildContext context) => GroupedList(
    children: [
      FilaDato(
        icono: Icons.error_outline_rounded,
        color: context.kais.warning,
        titulo: texto,
        dato: LinkButton(
          label: 'Reintentar',
          trailingIcon: null,
          onPressed: onReintentar,
        ),
      ),
    ],
  );
}
