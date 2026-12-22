import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/network_providers.dart';
import '../../../core/storage/preferences.dart';
import '../../../core/utils/business_clock.dart';
import '../../../core/utils/business_day.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/domain/avisos/aviso.dart';
import '../../auth/public/providers.dart';
import '../data/eventos_vacaciones_store.dart';
import '../domain/cambios_solicitudes.dart';
import '../domain/vacaciones.dart';
import 'vacaciones_view_model.dart';

final eventosVacacionesStoreProvider = Provider<EventosVacacionesStore>(
  (ref) => EventosVacacionesStore(ref.watch(sharedPreferencesProvider)),
);

/// Cambios recientes de las solicitudes de la cuenta actual (el más nuevo
/// primero), guardados en el teléfono.
///
/// Cada carga de Vacaciones se compara con los últimos estados conocidos.
/// El cambio se guarda (con los datos para rehacer su aviso) ANTES de
/// publicarse, así nunca se pierde ni se repite si la app se cierra.
/// - Un error de carga o la falta de permiso no cuentan como "sin
///   solicitudes": no se toca nada.
/// - Un resultado que llega de otra cuenta o de otra sesión se descarta.
/// - Las cargas se procesan una por una (en orden de llegada).
class CambiosVacacionesController extends Notifier<List<EventoSolicitud>> {
  int? _cuenta;
  int _sesion = 0;

  EventosVacacionesStore get _store => ref.read(eventosVacacionesStoreProvider);

  @override
  List<EventoSolicitud> build() {
    final sesion = _sesion = ref.watch(sesionIdProvider);
    final cuenta = _cuenta = ref.watch(
      authViewModelProvider.select((s) => s.value?.id),
    );
    if (cuenta == null) return const [];

    ref.listen(vacacionesViewModelProvider, (_, next) {
      final lista = _solicitudesDe(next);
      if (lista == null) return;
      if (!ref.mounted || cuenta != _cuenta || sesion != _sesion) return;
      if (ref.read(sesionIdProvider) != sesion) return;
      final (cambios, eventos) = _registrar(cuenta, lista);
      if (cambios || eventos.length != state.length) state = eventos;
    });

    // La carga que ya estaba lista se procesa aquí mismo.
    final lista = _solicitudesDe(ref.read(vacacionesViewModelProvider));
    if (lista != null) return _registrar(cuenta, lista).$2;
    return _store.leer(cuenta).eventos;
  }

  /// Solo datos reales y visibles: un error, una carga o "sin permiso" no
  /// son una lista vacía.
  static List<SolicitudVacaciones>? _solicitudesDe(
    AsyncValue<VacacionesState> v,
  ) => switch (v) {
    AsyncData(:final value) when value.visible => value.solicitudes,
    _ => null,
  };

  // Síncrono de punta a punta (SharedPreferences actualiza su copia en
  // memoria al instante): dos cargas seguidas nunca se intercalan. Devuelve
  // si hubo cambios nuevos y los eventos vigentes.
  (bool, List<EventoSolicitud>) _registrar(
    int cuenta,
    List<SolicitudVacaciones> lista,
  ) {
    // Hora de negocio (Bolivia): la misma con que vencen los avisos.
    final ahora = BusinessClock.now();
    final registro = _store.leer(cuenta);
    final cambios = detectarCambios(
      conocidos: registro.conocidos,
      solicitudes: lista,
      previos: registro.eventos,
      ahora: ahora,
    );
    final guardado = _store.guardar(
      cuenta,
      RegistroVacaciones(
        // Se conservan las solicitudes que ya no vinieron: su estado
        // conocido no se olvida.
        conocidos: {...?registro.conocidos, ...estadosDe(lista)},
        eventos: [...cambios, ...registro.eventos],
      ),
      ahora: ahora,
    );
    return (cambios.isNotEmpty, guardado.eventos);
  }

  /// Marca el evento como ya anunciado (por la mascota o el teléfono).
  void marcarNotificado(EventoSolicitud evento) {
    final cuenta = _cuenta;
    if (cuenta == null) return;
    final registro = _store.leer(cuenta);
    final guardado = _store.guardar(
      cuenta,
      RegistroVacaciones(
        conocidos: registro.conocidos,
        eventos: [
          for (final e in registro.eventos)
            if (e.evento == evento.evento && e.revision == evento.revision)
              e.conNotificado()
            else
              e,
        ],
      ),
      ahora: BusinessClock.now(),
    );
    state = guardado.eventos;
  }
}

final cambiosVacacionesProvider =
    NotifierProvider<CambiosVacacionesController, List<EventoSolicitud>>(
      CambiosVacacionesController.new,
    );

/// Estados que la mascota anuncia.
bool esAvisoDeVacaciones(EventoSolicitud e) =>
    e.estado == EstadoSolicitud.aprobada ||
    e.estado == EstadoSolicitud.rechazada;

/// Aviso de un cambio (aprobada o no aprobada). Sin datos de quién resolvió.
Aviso avisoDeEvento(EventoSolicitud e) {
  final aprobada = e.estado == EstadoSolicitud.aprobada;
  return Aviso(
    fuente: 'vacaciones',
    evento: e.evento,
    revision: e.revision,
    nivel: NivelAviso.importante,
    tono: aprobada ? TonoAviso.exito : TonoAviso.atencion,
    frase: aprobada
        ? '¡Aprobaron tu solicitud de vacaciones!'
        : 'Tu solicitud ${e.folioVisible} no fue aprobada',
    titulo: aprobada
        ? 'Solicitud ${e.folioVisible} aprobada'
        : 'Solicitud ${e.folioVisible} no fue aprobada',
    resumen:
        '${Fmt.dateRange(e.fechaDesde, e.fechaHasta)} · '
        '${Fmt.dias(e.cantidadDias)}',
    creado: e.detectado,
    vence: e.detectado.add(EventosVacacionesStore.retencion),
    accion: AbrirSolicitud(e.solicitudId),
  );
}

/// Aviso previo al inicio de unas vacaciones aprobadas: "mañana" o, si
/// empiezan el lunes y hoy es viernes a domingo, "el lunes". `null` si no
/// corresponde. [hoy] es la fecha de negocio (America/La_Paz).
Aviso? avisoInicioVacaciones(SolicitudVacaciones s, DateTime hoy) {
  if (s.estado != EstadoSolicitud.aprobada) return null;
  final inicio = DateTime(
    s.fechaDesde.year,
    s.fechaDesde.month,
    s.fechaDesde.day,
  );
  final faltan = inicio
      .difference(DateTime(hoy.year, hoy.month, hoy.day))
      .inDays;
  final finDeSemana = hoy.weekday >= DateTime.friday;
  final cuando = switch (faltan) {
    1 => 'Mañana',
    2 || 3 when inicio.weekday == DateTime.monday && finDeSemana => 'El lunes',
    _ => null,
  };
  if (cuando == null) return null;
  return Aviso(
    fuente: 'vacaciones',
    evento: 'inicio-${s.id}-${EventoSolicitud.fechaClave(inicio)}',
    nivel: NivelAviso.importante,
    tono: TonoAviso.exito,
    frase: '¡$cuando empiezan tus vacaciones!',
    titulo: '$cuando empiezan tus vacaciones',
    resumen:
        '${Fmt.dateRange(s.fechaDesde, s.fechaHasta)} · '
        '${Fmt.dias(s.cantidadDias)}',
    creado: hoy,
    // Desaparece cuando empiezan.
    vence: inicio,
    accion: AbrirSolicitud(s.id),
  );
}

/// Fuente de avisos de Vacaciones para la bandeja y la mascota.
final avisosVacacionesProvider = Provider.autoDispose<List<Aviso>>((ref) {
  // Se recalcula al cambiar el día de negocio (no por segundo).
  final hoy = ref.watch(businessDayProvider);
  final solicitudes = switch (ref.watch(vacacionesViewModelProvider)) {
    AsyncData(:final value) when value.visible => value.solicitudes,
    _ => const <SolicitudVacaciones>[],
  };
  return [
    for (final e in ref.watch(cambiosVacacionesProvider))
      if (esAvisoDeVacaciones(e)) avisoDeEvento(e),
    for (final s in solicitudes) ?avisoInicioVacaciones(s, hoy),
  ];
});
