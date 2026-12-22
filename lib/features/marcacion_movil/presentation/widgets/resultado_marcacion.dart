import 'package:flutter/material.dart';

import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../core/utils/business_clock.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../../shared/domain/tono_estado.dart';
import '../../../../shared/presentation/tono_estado_style.dart';
import '../../../asistencias/public/domain.dart';
import '../../../asistencias/public/ui.dart';
import '../../domain/resultado_marcacion.dart';
import '../marcacion_state.dart';
import '../marcacion_view_model.dart';
import 'aviso_central.dart';

/// Cómo terminó el envío, en lugar de la preparación.
class ResultadoEnvio extends StatelessWidget {
  const ResultadoEnvio({
    super.key,
    required this.envio,
    required this.vm,
    required this.onListo,
  });

  /// [Registrada], [EnvioFallido] o [SinEnviar] con aviso.
  final EnvioMarcacion envio;
  final MarcacionViewModel vm;
  final VoidCallback onListo;

  @override
  Widget build(BuildContext context) {
    final (tono, icono, texto) = switch (envio) {
      Registrada(:final resultado?) => (
        resultado.estado.tono,
        iconoEstadoMarca(resultado.estado),
        _texto(resultado),
      ),
      Registrada(:final recuperada?) => (
        recuperada.estado?.tono ?? TonoEstado.neutro,
        iconoEstadoMarca(recuperada.estado ?? EstadoMarca.desconocido),
        _textoLocal(
          recuperada.estado,
          recuperada.estadoCodigo,
          recuperada.fecha,
        ),
      ),
      EnvioFallido(:final error) => (
        TonoEstado.advertencia,
        Icons.error_outline_rounded,
        error.message,
      ),
      SinEnviar(:final aviso?) => (
        TonoEstado.informativo,
        Icons.info_outline_rounded,
        aviso,
      ),
      _ => (TonoEstado.neutro, Icons.info_outline_rounded, ''),
    };
    final (boton, iconoBoton, accion) = switch (envio) {
      EnvioFallido(:final error) when _seReintenta(error) => (
        'Reintentar',
        Icons.refresh_rounded,
        vm.volverAMarcar,
      ),
      SinEnviar() => (
        'Marcar asistencia',
        Icons.smartphone_rounded,
        vm.volverAMarcar,
      ),
      _ => ('Listo', null, onListo),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AvisoCentral(icono: icono, color: tono.color(context), texto: texto),
        const SizedBox(height: AppSpacing.lg),
        PrimaryButton(label: boton, icon: iconoBoton, onPressed: accion),
      ],
    );
  }

  /// Volver a pulsar enseguida no serviría.
  static bool _seReintenta(ErrorMarcacion error) => switch (error) {
    MarcaMuySeguida() ||
    MarcacionDeshabilitada() ||
    SinGeocercas() ||
    FirmaInvalida() ||
    EquipoNoAutorizado() ||
    IdentidadPerdida() => false,
    _ => true,
  };

  /// El mensaje de ManPower tal cual; si llega vacío, uno propio con el motivo.
  static String _texto(ResultadoMarcacion r) {
    if (r.mensaje.trim().isNotEmpty) return r.mensaje;
    final base = _textoLocal(
      r.estado,
      r.estadoCodigo,
      BusinessClock.fromUtc(r.instante),
    );
    if (r.estado == EstadoMarca.valida) return base;
    return [base, ...r.motivos.map(textoMotivoMarca)].join('. ');
  }

  /// Hora y estado cuando no hay mensaje de ManPower (p. ej. una marca
  /// encontrada en el historial). Un estado nuevo no se da por bueno.
  static String _textoLocal(
    EstadoMarca? estado,
    String? codigo,
    DateTime fecha,
  ) {
    final hora = Fmt.clock(fecha);
    return switch (estado) {
      EstadoMarca.valida => 'Marca registrada a las $hora',
      EstadoMarca.aprobada => 'Marca aprobada, de las $hora',
      EstadoMarca.pendiente => 'Marca de las $hora en revisión',
      EstadoMarca.rechazada => 'Marca de las $hora rechazada',
      EstadoMarca.desconocido ||
      null => 'Marca de las $hora: ${codigo ?? 'sin estado'}',
    };
  }
}
