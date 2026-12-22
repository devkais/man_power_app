import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/network_providers.dart';
import '../../../core/utils/business_clock.dart';
import '../../../core/utils/business_day.dart';
import '../../auth/public/domain.dart';
import '../../auth/public/providers.dart';
import '../domain/borrador_solicitud.dart';
import '../domain/vacaciones.dart';
import '../domain/vacaciones_repository.dart';
import 'vacaciones_providers.dart';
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
///
/// Lo usan el formulario y la anulación.
sealed class EnvioSolicitud {
  const EnvioSolicitud();

  /// Mientras se envía, se comprueba o ya se confirmó, no se acepta otro
  /// envío (evita envíos dobles).
  bool get ocupado => switch (this) {
    Enviando() || Confirmada() => true,
    PorConfirmar(:final comprobando) => comprobando,
    SinEnviar() || EnvioRechazado() => false,
  };
}

/// Todavía no se envía (o se puede volver a enviar tras un rechazo).
final class SinEnviar extends EnvioSolicitud {
  const SinEnviar();
}

final class Enviando extends EnvioSolicitud {
  const Enviando();
}

/// No se guardó (la rechazó el servidor o, al anular, la revalidación previa):
/// se puede corregir y reenviar.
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

  /// Al anular: el historial la muestra, pero sin anular.
  sinCambios,

  /// No se pudo consultar el historial (sin conexión, error del servidor o
  /// respuesta ilegible) o no se entiende el estado que muestra.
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
  const Confirmada(
    this.solicitud, {
    this.pudoExistir = false,
    this.cambiosSinEnviar = false,
  });
  final SolicitudVacaciones solicitud;

  /// Se encontró en el historial sin saber qué había antes de enviar, o ya
  /// resuelta por RRHH: no se afirma que este envío la creó en PENDIENTE.
  final bool pudoExistir;

  /// Es el envío anterior, pero el formulario se editó después: esos cambios
  /// no se enviaron.
  final bool cambiosSinEnviar;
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

  bool get ocupado => envio.ocupado;

  /// Si se puede ofrecer otro envío con uno por confirmar: solo cuando se leyó
  /// el historial y no aparece, o cuando nunca se podrá leer (ver
  /// [reenvioSinComprobar]). [SolicitudVacacionesViewModel.enviar] lo vuelve a
  /// comprobar.
  bool get puedeReenviar => switch (envio) {
    PorConfirmar(motivo: SinConfirmar.noAparece || SinConfirmar.sinHistorial) =>
      true,
    _ => false,
  };

  /// Quien no puede ver el historial tiene que aceptar que el envío anterior
  /// quizá ya se registró.
  bool get reenvioSinComprobar => switch (envio) {
    PorConfirmar(motivo: SinConfirmar.sinHistorial) => true,
    _ => false,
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

  /// Las fechas no cumplen [validarFechas].
  sinFechas,
  demasiadasFechas,
  fechasRepetidas,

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
/// además las fechas (el día de negocio avanza solo): que no hayan pasado ni
/// superen el máximo, y que la solicitud [original], con su estado actual, admita la operación.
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
  }
  if (!borrador.conservaDias && borrador.inicioVencido) {
    return BloqueoSolicitud.fechaPasada;
  }
  return switch (validarFechas(borrador.dias)) {
    ErrorFechas.ninguna => BloqueoSolicitud.sinFechas,
    ErrorFechas.demasiadas => BloqueoSolicitud.demasiadasFechas,
    ErrorFechas.repetidas => BloqueoSolicitud.fechasRepetidas,
    null => null,
  };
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

/// Lo que se envió, para reconocerlo después en el historial.
typedef _Escritura = ({
  /// Solo esta sesión puede comprobarlo.
  int sesion,

  /// Solicitudes que ya existían (para reconocer la nueva); `null` si no se
  /// había podido cargar el historial.
  Set<int>? idsPrevios,
  List<DiaSolicitud> dias,
  String motivo,
});

// ── ViewModel ──────────────────────────────────────────────────────────────

/// Formulario para crear, editar o reprogramar una solicitud de vacaciones.
class SolicitudVacacionesViewModel extends Notifier<SolicitudVacacionesState> {
  SolicitudVacacionesViewModel(this.formulario);

  final FormularioSolicitud formulario;

  /// Escritura de la que no se conoce el resultado. Mientras exista, no se
  /// escribe otra sin buscarla antes, aunque el reenvío fuera rechazado.
  _Escritura? _incierta;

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

  /// Envía el borrador con [motivo] (ya validado por la View). Si un envío
  /// anterior sigue sin resultado, primero lo busca en el historial.
  ///
  /// [sinComprobar]: la persona aceptó reenviar sin poder ver el historial
  /// (ver [SolicitudVacacionesState.reenvioSinComprobar]).
  Future<void> enviar(String motivo, {bool sinComprobar = false}) async {
    if (state.ocupado) return;
    // Desde aquí un segundo toque no hace nada, aunque haya que esperar.
    final enviado = state.borrador;
    final anterior = _incierta;
    // Lo que seguiría sin resolver si este envío se rechaza.
    _Escritura? sinResolver = anterior;
    // Cómo queda el formulario si no se llega a un resultado: libre y como
    // estaba (un envío anterior por confirmar lo sigue estando).
    EnvioSolicitud sinResultado = state.envio;
    state = state.copyWith(envio: const Enviando());
    final sesion = ref.read(sesionIdProvider);
    try {
      // Una renovación en curso puede cambiar los permisos: se valida con los
      // vigentes. Sin renovación no se cede el turno.
      final espera = ref.read(esperarRenovacionProvider)();
      if (espera != null) {
        await espera;
        if (!ref.mounted) return;
        if (ref.read(sesionIdProvider) != sesion) {
          sinResultado = const SinEnviar();
          return;
        }
      }
      // El envío anterior pudo guardarse después de comprobarlo.
      if (anterior != null) {
        final encontrado = await _buscarEnHistorial(anterior, motivo);
        if (!ref.mounted) return;
        sinResultado = encontrado;
        switch (encontrado) {
          case PorConfirmar(motivo: SinConfirmar.noAparece):
            break;
          case PorConfirmar(motivo: SinConfirmar.sinHistorial)
              when sinComprobar:
            sinResolver = null;
          // El anterior se guardó; editar otra vez la misma solicitud solo la
          // deja con los datos de ahora.
          case Confirmada(cambiosSinEnviar: true)
              when formulario.modo == ModoSolicitud.editar:
            sinResolver = null;
          default:
            return;
        }
      }
      final vacaciones = ref.read(vacacionesViewModelProvider).value;
      // Revalida con el día de negocio de este instante: el formulario pudo
      // quedar abierto a medianoche.
      ref.read(businessDayProvider.notifier).check();
      final hoy = ref.read(businessDayProvider);
      state = state.copyWith(borrador: state.borrador.conHoy(hoy));
      final bloqueo = bloqueoSolicitud(
        formulario.modo,
        ref.read(usuarioActualProvider),
        vacaciones,
        borrador: enviado.conHoy(hoy),
        original: formulario.original,
      );
      if (bloqueo != null) return;

      final escritura = (
        sesion: sesion,
        // Al reenviar no se recalculan: la lista de ahora puede incluir ya la
        // solicitud perdida.
        idsPrevios: anterior != null
            ? anterior.idsPrevios
            : vacaciones != null && vacaciones.visible
            ? {for (final s in vacaciones.solicitudes) s.id}
            : null,
        dias: enviado.dias,
        motivo: motivo.trim(),
      );
      // Desde que sale la petición, un fallo imprevisto no descarta que se
      // haya guardado.
      _incierta = escritura;
      sinResultado = const PorConfirmar(
        comprobando: false,
        motivo: SinConfirmar.sinConexion,
      );
      final resultado = await _escribir(escritura);
      if (!ref.mounted) return;
      _incierta = null;
      state = state.copyWith(envio: Confirmada(resultado));
    } on SessionChangedException {
      sinResultado = const SinEnviar();
    } on EscrituraSinConfirmar {
      if (!ref.mounted) return;
      state = state.copyWith(envio: const PorConfirmar(comprobando: false));
      await comprobar(motivo);
    } on AppException catch (e) {
      if (!ref.mounted) return;
      _incierta = sinResolver;
      state = state.copyWith(envio: EnvioRechazado(e.message));
    } finally {
      if (ref.mounted && state.envio is Enviando) _publicar(sinResultado);
    }
  }

  Future<SolicitudVacaciones> _escribir(_Escritura e) {
    final vacaciones = ref.read(vacacionesViewModelProvider.notifier);
    return switch (formulario.modo) {
      ModoSolicitud.nueva => vacaciones.solicitarVacaciones(
        dias: e.dias,
        motivo: e.motivo,
      ),
      ModoSolicitud.editar => vacaciones.editarSolicitud(
        formulario.original!.id,
        dias: e.dias,
        motivo: e.motivo,
      ),
      ModoSolicitud.reprogramar => vacaciones.reprogramarSolicitud(
        formulario.original!.id,
        dias: e.dias,
        motivo: e.motivo,
      ),
    };
  }

  /// Busca en el historial la escritura cuya respuesta se perdió. No necesita
  /// el saldo y nunca reenvía. [motivo] es el texto de ahora: dice si el
  /// formulario cambió desde el envío.
  Future<void> comprobar(String motivo) async {
    final envio = state.envio;
    final incierta = _incierta;
    if (incierta == null || envio is! PorConfirmar || envio.comprobando) return;
    state = state.copyWith(
      envio: PorConfirmar(comprobando: true, motivo: envio.motivo),
    );
    final resultado = await _buscarEnHistorial(incierta, motivo);
    if (ref.mounted) _publicar(resultado);
  }

  void _publicar(EnvioSolicitud resultado) {
    // Resuelta, o de otra sesión: ya no hay nada que comprobar.
    if (resultado is Confirmada || resultado is SinEnviar) _incierta = null;
    state = state.copyWith(envio: resultado);
    if (resultado is Confirmada) ref.invalidate(vacacionesViewModelProvider);
  }

  /// No lanza: lo que no se pueda consultar sigue por confirmar.
  Future<EnvioSolicitud> _buscarEnHistorial(_Escritura e, String motivo) async {
    PorConfirmar sin(SinConfirmar motivo) =>
        PorConfirmar(comprobando: false, motivo: motivo);
    bool otraSesion() => ref.read(sesionIdProvider) != e.sesion;

    if (otraSesion()) return const SinEnviar();
    if (!ref.read(usuarioActualProvider).puede(PermisoVacaciones.ver)) {
      return sin(SinConfirmar.sinHistorial);
    }
    final List<SolicitudVacaciones> historial;
    try {
      historial = await ref
          .read(vacacionesRepositoryProvider)
          .obtenerSolicitudes();
    } on Object catch (error) {
      if (ref.mounted && otraSesion()) return const SinEnviar();
      // Con un 403, repetir la consulta no serviría.
      return sin(
        error is ApiException && error.statusCode == 403
            ? SinConfirmar.sinHistorial
            : SinConfirmar.sinConexion,
      );
    }
    // Con otra sesión, ni el envío ni lo encontrado son de esta cuenta.
    if (!ref.mounted || otraSesion()) return const SinEnviar();
    final registrada = solicitudRegistrada(
      historial,
      modo: formulario.modo,
      dias: e.dias,
      motivo: e.motivo,
      idsPrevios: e.idsPrevios,
      original: formulario.original,
    );
    if (registrada == null) return sin(SinConfirmar.noAparece);
    return Confirmada(
      registrada,
      pudoExistir:
          formulario.modo == ModoSolicitud.nueva &&
          (e.idsPrevios == null ||
              registrada.estado != EstadoSolicitud.pendiente),
      cambiosSinEnviar:
          !mismosDias(state.borrador.dias, e.dias) || motivo.trim() != e.motivo,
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
