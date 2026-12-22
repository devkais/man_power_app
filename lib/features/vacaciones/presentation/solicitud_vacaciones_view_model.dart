import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/business_clock.dart';
import '../../../core/utils/business_day.dart';
import '../../auth/public/domain.dart';
import '../../auth/public/providers.dart';
import '../domain/borrador_solicitud.dart';
import '../domain/vacaciones.dart';
import 'vacaciones_view_model.dart';

/// Qué formulario se abre: el modo y, al editar o reprogramar, la solicitud
/// original.
typedef FormularioSolicitud = ({
  ModoSolicitud modo,
  SolicitudVacaciones? original,
});

// ── Envío ──────────────────────────────────────────────────────────────────

/// Fase del envío: sin enviar → enviando → confirmada, rechazada o por
/// confirmar (se perdió la respuesta) → comprobando → confirmada o sigue por
/// confirmar.
sealed class EnvioSolicitud {
  const EnvioSolicitud();
}

/// Todavía no se envía (o se puede volver a enviar tras un rechazo).
final class SinEnviar extends EnvioSolicitud {
  const SinEnviar();
}

final class Enviando extends EnvioSolicitud {
  const Enviando();
}

/// El servidor rechazó la escritura: se puede corregir y reenviar.
final class EnvioRechazado extends EnvioSolicitud {
  const EnvioRechazado(this.mensaje);
  final String mensaje;
}

/// Por qué no se pudo confirmar todavía una escritura incierta.
enum SinConfirmar {
  /// Sin `vacaciones.personales.ver` no se puede consultar el historial.
  sinHistorial,

  /// El historial todavía no la muestra.
  noAparece,

  /// No hubo conexión para comprobarlo.
  sinConexion,
}

/// Se envió pero se perdió la respuesta: puede haberse registrado. Se
/// conserva el borrador y, antes de ofrecer otro envío, se consulta el
/// historial.
final class PorConfirmar extends EnvioSolicitud {
  const PorConfirmar({required this.comprobando, this.motivo});

  final bool comprobando;

  /// `null` mientras se hace la primera comprobación.
  final SinConfirmar? motivo;
}

/// Registrada en el servidor (por respuesta o al comprobar el historial).
final class Confirmada extends EnvioSolicitud {
  const Confirmada(this.solicitud);
  final SolicitudVacaciones solicitud;
}

// ── Estado ─────────────────────────────────────────────────────────────────

@immutable
class SolicitudVacacionesState {
  const SolicitudVacacionesState({
    required this.borrador,
    this.envio = const SinEnviar(),
  });

  final BorradorSolicitud borrador;
  final EnvioSolicitud envio;

  /// Mientras se envía, se comprueba o ya se confirmó, no se acepta otro
  /// envío (evita envíos dobles).
  bool get ocupado => switch (envio) {
    Enviando() || Confirmada() => true,
    PorConfirmar(:final comprobando) => comprobando,
    SinEnviar() || EnvioRechazado() => false,
  };

  SolicitudVacacionesState copyWith({
    BorradorSolicitud? borrador,
    EnvioSolicitud? envio,
  }) => SolicitudVacacionesState(
    borrador: borrador ?? this.borrador,
    envio: envio ?? this.envio,
  );
}

/// Por qué no se puede enviar.
enum BloqueoSolicitud {
  sinPermiso,
  sinCuenta,

  /// Con el cambio de día (p. ej. a medianoche), las fechas elegidas ya no se
  /// pueden pedir. Los días elegidos no se cambian solos.
  fechaPasada,

  /// La vacación que se edita o reprograma ya empezó.
  yaIniciada,

  /// La solicitud cambió de estado y ya no admite la operación.
  noDisponible,
}

/// Sin el permiso del [modo] no se envía; tampoco sin cuenta activa (solo
/// se sabe si el usuario puede ver su cuenta). Con [borrador] se revalida
/// además la fecha (el día de negocio avanza solo): fechas ya pasadas, o una
/// solicitud [original] que, con su estado actual, ya no admite la operación.
BloqueoSolicitud? bloqueoSolicitud(
  ModoSolicitud modo,
  Usuario usuario,
  VacacionesState? vacaciones, {
  BorradorSolicitud? borrador,
  SolicitudVacaciones? original,
}) {
  if (!usuario.puede(modo.permiso)) return BloqueoSolicitud.sinPermiso;
  if (vacaciones != null && vacaciones.visible && vacaciones.cuenta == null) {
    return BloqueoSolicitud.sinCuenta;
  }
  if (borrador == null) return null;
  final hoy = borrador.hoy;
  if (original != null) {
    // Estado vigente de la solicitud (puede haber cambiado desde que se abrió).
    final actual = vacaciones?.porId(original.id) ?? original;
    if (!actual.noIniciada(hoy)) return BloqueoSolicitud.yaIniciada;
    final admite = switch (modo) {
      ModoSolicitud.nueva => true,
      ModoSolicitud.editar => actual.puedeEditarse(hoy),
      ModoSolicitud.reprogramar => actual.puedeReprogramarse(hoy),
    };
    if (!admite) return BloqueoSolicitud.noDisponible;
    if (!borrador.conservaDias && borrador.inicioVencido) {
      return BloqueoSolicitud.fechaPasada;
    }
    return null;
  }
  return borrador.inicioVencido ? BloqueoSolicitud.fechaPasada : null;
}

/// Datos del formulario que dependen del saldo y de los permisos.
@immutable
class ContextoSolicitud {
  const ContextoSolicitud({this.proyeccion, this.bloqueo});

  /// `null` si no se conoce el saldo (sin permiso de lectura, sin cuenta o
  /// cargando).
  final ProyeccionSaldo? proyeccion;
  final BloqueoSolicitud? bloqueo;
}

// ── ViewModel ──────────────────────────────────────────────────────────────

/// Formulario para crear, editar o reprogramar una solicitud de vacaciones.
class SolicitudVacacionesViewModel extends Notifier<SolicitudVacacionesState> {
  SolicitudVacacionesViewModel(this.formulario);

  final FormularioSolicitud formulario;

  /// Solicitudes que ya existían al enviar (para reconocer la nueva).
  Set<int> _idsPrevios = const {};
  List<DiaSolicitud> _diasEnviados = const [];
  String _motivoEnviado = '';

  @override
  SolicitudVacacionesState build() {
    // A medianoche (o si el reloj se corrige) cambian los límites de los
    // selectores, pero se conservan el borrador, el motivo y los días
    // elegidos; si ya no se pueden pedir, el bloqueo lo explica.
    ref.listen(businessDayProvider, (_, hoy) {
      state = state.copyWith(borrador: state.borrador.conHoy(hoy));
    });
    return SolicitudVacacionesState(
      borrador: BorradorSolicitud.inicial(
        hoy: BusinessClock.today(),
        original: formulario.original,
      ),
    );
  }

  // Al cambiar el borrador se descarta un rechazo anterior.
  void _editar(BorradorSolicitud borrador) => state = state.copyWith(
    borrador: borrador,
    envio: state.envio is EnvioRechazado ? const SinEnviar() : null,
  );

  void elegirRango(DateTime inicio, DateTime fin) =>
      _editar(state.borrador.conRango(inicio, fin));

  void elegirInicio(DateTime inicio) =>
      _editar(state.borrador.conInicio(inicio));

  void elegirFin(DateTime fin) => _editar(state.borrador.conFin(fin));

  void ajustarJornada() => _editar(state.borrador.ajustarJornada());

  void elegirJornada(JornadaVacacion jornada) =>
      _editar(state.borrador.conJornada(jornada));

  /// El usuario editó el motivo: se descarta un rechazo anterior.
  void descartarRechazo() {
    if (state.envio is EnvioRechazado) {
      state = state.copyWith(envio: const SinEnviar());
    }
  }

  /// Envía el borrador con [motivo] (ya validado por la View).
  Future<void> enviar(String motivo) async {
    if (state.ocupado) return;
    final dias = state.borrador.dias;
    if (dias.isEmpty) return;
    final vacaciones = ref.read(vacacionesViewModelProvider);
    final usuario = ref.read(usuarioActualProvider);
    // Revalida con el día de negocio de este instante: el formulario pudo
    // quedar abierto a medianoche.
    ref.read(businessDayProvider.notifier).check();
    final borrador = state.borrador.conHoy(ref.read(businessDayProvider));
    if (borrador != state.borrador) state = state.copyWith(borrador: borrador);
    if (bloqueoSolicitud(
          formulario.modo,
          usuario,
          vacaciones.value,
          borrador: borrador,
          original: formulario.original,
        ) !=
        null) {
      return;
    }
    _idsPrevios = {
      for (final s
          in vacaciones.value?.solicitudes ?? const <SolicitudVacaciones>[])
        s.id,
    };
    _diasEnviados = dias;
    _motivoEnviado = motivo.trim();
    state = state.copyWith(envio: const Enviando());
    final controller = ref.read(vacacionesViewModelProvider.notifier);
    final original = formulario.original;
    try {
      final resultado = switch (formulario.modo) {
        ModoSolicitud.nueva => await controller.solicitarVacaciones(
          dias: dias,
          motivo: _motivoEnviado,
        ),
        ModoSolicitud.editar => await controller.editarSolicitud(
          original!.id,
          dias: dias,
          motivo: _motivoEnviado,
        ),
        ModoSolicitud.reprogramar => await controller.reprogramarSolicitud(
          original!.id,
          dias: dias,
          motivo: _motivoEnviado,
        ),
      };
      if (!ref.mounted) return;
      state = state.copyWith(envio: Confirmada(resultado));
    } on NetworkException {
      // Sin respuesta: no se sabe si se guardó.
      if (!ref.mounted) return;
      state = state.copyWith(envio: const PorConfirmar(comprobando: false));
      await comprobar();
    } on AppException catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(envio: EnvioRechazado(e.message));
    }
  }

  /// Busca en el historial la escritura cuya respuesta se perdió.
  Future<void> comprobar() async {
    final envio = state.envio;
    if (envio is! PorConfirmar || envio.comprobando) return;
    state = state.copyWith(
      envio: PorConfirmar(comprobando: true, motivo: envio.motivo),
    );
    SinConfirmar motivo;
    try {
      ref.invalidate(vacacionesViewModelProvider);
      final estado = await ref.read(vacacionesViewModelProvider.future);
      if (!ref.mounted) return;
      if (!estado.visible) {
        motivo = SinConfirmar.sinHistorial;
      } else {
        final registrada = solicitudRegistrada(
          estado.solicitudes,
          modo: formulario.modo,
          dias: _diasEnviados,
          motivo: _motivoEnviado,
          idsPrevios: _idsPrevios,
          original: formulario.original,
        );
        if (registrada != null) {
          state = state.copyWith(envio: Confirmada(registrada));
          return;
        }
        motivo = SinConfirmar.noAparece;
      }
    } on AppException {
      motivo = SinConfirmar.sinConexion;
    }
    if (!ref.mounted) return;
    state = state.copyWith(
      envio: PorConfirmar(comprobando: false, motivo: motivo),
    );
  }
}

/// Vive mientras la hoja esté abierta.
final solicitudVacacionesViewModelProvider = NotifierProvider.autoDispose
    .family<
      SolicitudVacacionesViewModel,
      SolicitudVacacionesState,
      FormularioSolicitud
    >(SolicitudVacacionesViewModel.new);

/// Saldo proyectado y bloqueos del formulario: combina el borrador con el
/// saldo de vacaciones y los permisos del usuario.
final contextoSolicitudProvider = Provider.autoDispose
    .family<ContextoSolicitud, FormularioSolicitud>((ref, formulario) {
      final borrador = ref.watch(
        solicitudVacacionesViewModelProvider(formulario)
            .select((s) => s.borrador),
      );
      final total = borrador.total;
      final vacaciones = ref.watch(vacacionesViewModelProvider).value;
      final usuario = ref.watch(usuarioActualProvider);
      final saldo = vacaciones?.saldo;
      return ContextoSolicitud(
        proyeccion: saldo == null
            ? null
            : ProyeccionSaldo.calcular(
                saldo: saldo,
                total: total,
                original: formulario.original,
              ),
        bloqueo: bloqueoSolicitud(
          formulario.modo,
          usuario,
          vacaciones,
          borrador: borrador,
          original: formulario.original,
        ),
      );
    });
