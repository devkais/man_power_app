import 'package:flutter/foundation.dart';

import '../../../core/utils/dias_habiles.dart';
import '../../auth/public/domain.dart';
import 'vacaciones.dart';

/// Qué hace el formulario: crear, editar (PATCH) o reprogramar.
enum ModoSolicitud {
  nueva(PermisoVacaciones.crear),
  editar(PermisoVacaciones.editar),
  reprogramar(PermisoVacaciones.programar);

  const ModoSolicitud(this.permiso);
  final PermisoVacaciones permiso;

  /// Reprogramar exige explicar el cambio; crear y editar no.
  bool get motivoObligatorio => this == ModoSolicitud.reprogramar;
}

DateTime _soloFecha(DateTime d) => DateTime(d.year, d.month, d.day);

/// Máximo de fechas (`dias.length`) por solicitud, según el contrato.
const maxFechasSolicitud = 366;

/// Por qué ManPower no aceptaría las fechas de una solicitud.
enum ErrorFechas { ninguna, demasiadas, repetidas }

/// Entre 1 y [maxFechasSolicitud] fechas, sin repetir ninguna. Cuenta fechas,
/// no días descontados: una media jornada también es una fecha.
ErrorFechas? validarFechas(List<DiaSolicitud> dias) {
  if (dias.isEmpty) return ErrorFechas.ninguna;
  if (dias.length > maxFechasSolicitud) return ErrorFechas.demasiadas;
  final fechas = {for (final d in dias) _soloFecha(d.fecha)};
  return fechas.length < dias.length ? ErrorFechas.repetidas : null;
}

/// Fechas y jornada elegidas en el formulario de solicitud, y los días que
/// se enviarían con ellas.
@immutable
class BorradorSolicitud {
  const BorradorSolicitud._({
    required this.hoy,
    required this.inicio,
    required this.fin,
    required this.jornadaFinal,
    required this.original,
    this.fechasCambiadas = false,
  });

  /// Borrador inicial. Sin [original]: hoy y el siguiente día hábil. Al
  /// editar o reprogramar: las fechas de la solicitud, sin empezar antes del
  /// primer día que se puede pedir.
  factory BorradorSolicitud.inicial({
    required DateTime hoy,
    SolicitudVacaciones? original,
  }) {
    final dia = _soloFecha(hoy);
    final primerDia = dia.habilSiguiente;
    if (original == null) {
      return BorradorSolicitud._(
        hoy: dia,
        inicio: primerDia,
        fin: primerDia.sumarHabiles(1),
        jornadaFinal: JornadaVacacion.completa,
        original: null,
      )._jornadaSegunDias();
    }
    final inicio = original.fechaDesde.isAfter(dia)
        ? original.fechaDesde.habilSiguiente
        : primerDia;
    return BorradorSolicitud._(
      hoy: dia,
      inicio: inicio,
      fin: original.fechaHasta.isBefore(inicio)
          ? inicio
          : _ultimoHabilHasta(original.fechaHasta, desde: inicio),
      jornadaFinal: original.dias.isEmpty
          ? JornadaVacacion.completa
          : original.dias.last.jornada,
      original: original,
    )._jornadaSegunDias();
  }

  final DateTime hoy;
  final DateTime inicio;
  final DateTime fin;

  /// Jornada elegida para el último día (solo cuenta con un único día).
  final JornadaVacacion jornadaFinal;

  /// Solicitud que se edita o reprograma.
  final SolicitudVacaciones? original;

  /// Al editar o reprogramar, mientras no se toquen fechas ni jornada se
  /// envían exactamente los días registrados (el PATCH reemplaza el conjunto
  /// completo: fechas sueltas y medias jornadas se conservan).
  final bool fechasCambiadas;

  /// [d] si es hábil; si no, el viernes anterior (sin bajar de [desde]).
  static DateTime _ultimoHabilHasta(DateTime d, {required DateTime desde}) {
    var r = _soloFecha(d);
    while (r.esFinDeSemana && r.isAfter(desde)) {
      r = DateTime(r.year, r.month, r.day - 1);
    }
    return r;
  }

  /// Primer día que se puede pedir: hoy, o el lunes si hoy es fin de semana.
  DateTime get primerDia => hoy.habilSiguiente;

  /// Último día elegible: fin del año siguiente, ampliado si la solicitud
  /// guardada llega más lejos (si no, el selector no podría abrirse).
  DateTime get ultimaFecha {
    final limite = DateTime(hoy.year + 1, 12, 31);
    final guardada = original?.fechaHasta;
    final hasta = guardada != null && guardada.isAfter(limite)
        ? guardada
        : limite;
    return fin.isAfter(hasta) ? fin : hasta;
  }

  /// Sin cambios de fecha ni jornada se conservan los días registrados.
  bool get conservaDias =>
      original != null && original!.dias.isNotEmpty && !fechasCambiadas;

  /// Media jornada solo si es un único día; con varios días, completa.
  bool get variosDias => conservaDias
      ? original!.dias.length > 1
      : diasDelRango(inicio, fin).length > 1;

  JornadaVacacion get jornada =>
      variosDias ? JornadaVacacion.completa : jornadaFinal;

  /// Días que se enviarían.
  List<DiaSolicitud> get dias => conservaDias
      ? original!.dias
      : diasDelRango(inicio, fin, jornadaUltimoDia: jornada);

  double get total => totalDias(dias);

  /// Fechas que se muestran: las registradas mientras se conservan.
  DateTime get fechaDesde => conservaDias ? original!.fechaDesde : inicio;
  DateTime get fechaHasta => conservaDias ? original!.fechaHasta : fin;

  /// El día de negocio cambió (p. ej. el formulario seguía abierto a
  /// medianoche): se actualizan los límites de los selectores, pero las
  /// fechas, la jornada y lo ya elegido no se tocan nunca.
  BorradorSolicitud conHoy(DateTime nuevoHoy) {
    final dia = _soloFecha(nuevoHoy);
    if (dia == hoy) return this;
    return BorradorSolicitud._(
      hoy: dia,
      inicio: inicio,
      fin: fin,
      jornadaFinal: jornadaFinal,
      original: original,
      fechasCambiadas: fechasCambiadas,
    );
  }

  /// Las fechas elegidas ya no se pueden pedir: el primer día quedó antes del
  /// primer día que hoy se acepta.
  bool get inicioVencido => inicio.isBefore(primerDia);

  /// Elige las dos fechas a la vez.
  BorradorSolicitud conRango(DateTime inicio, DateTime fin) => _copiar(
    inicio: _soloFecha(inicio),
    fin: _soloFecha(fin),
  )._jornadaSegunDias();

  /// Elige el primer día; si el último quedaba antes, se mueve con él. La
  /// jornada se ajusta al elegir el último día (o con [ajustarJornada]).
  BorradorSolicitud conInicio(DateTime inicio) {
    final a = _soloFecha(inicio);
    return _copiar(inicio: a, fin: fin.isBefore(a) ? a : fin);
  }

  BorradorSolicitud conFin(DateTime fin) =>
      _copiar(fin: _soloFecha(fin))._jornadaSegunDias();

  /// Con varios días se descarta la media jornada elegida.
  BorradorSolicitud ajustarJornada() => _jornadaSegunDias();

  /// Cambia la jornada del único día; con varios días no hace nada.
  BorradorSolicitud conJornada(JornadaVacacion jornada) =>
      variosDias ? this : _copiar(jornadaFinal: jornada);

  BorradorSolicitud _jornadaSegunDias() =>
      diasDelRango(inicio, fin).length > 1 &&
          jornadaFinal != JornadaVacacion.completa
      ? BorradorSolicitud._(
          hoy: hoy,
          inicio: inicio,
          fin: fin,
          jornadaFinal: JornadaVacacion.completa,
          original: original,
          fechasCambiadas: fechasCambiadas,
        )
      : this;

  BorradorSolicitud _copiar({
    DateTime? inicio,
    DateTime? fin,
    JornadaVacacion? jornadaFinal,
  }) => BorradorSolicitud._(
    hoy: hoy,
    inicio: inicio ?? this.inicio,
    fin: fin ?? this.fin,
    jornadaFinal: jornadaFinal ?? this.jornadaFinal,
    original: original,
    fechasCambiadas: true,
  );
}

/// Cómo quedaría el saldo si se aprueba la solicitud. Solo informa:
/// ManPower registra la solicitud aunque lo supere y el validador decide al
/// aprobar.
@immutable
class ProyeccionSaldo {
  const ProyeccionSaldo({
    required this.saldoActual,
    required this.otrosPendientes,
    required this.trasAprobar,
  });

  /// Al editar o reprogramar, la solicitud original deja de contar: si
  /// estaba pendiente, sale de los pendientes; si estaba aprobada, su
  /// consumo vuelve al saldo.
  factory ProyeccionSaldo.calcular({
    required SaldoVacaciones saldo,
    required double total,
    SolicitudVacaciones? original,
  }) {
    final liberadoPendiente = original?.estado == EstadoSolicitud.pendiente
        ? original!.diasComprometidos
        : 0.0;
    final liberadoSaldo = original?.estado == EstadoSolicitud.aprobada
        ? original!.diasComprometidos
        : 0.0;
    final saldoActual = saldo.saldo + liberadoSaldo;
    final otrosPendientes = saldo.pendientes - liberadoPendiente;
    return ProyeccionSaldo(
      saldoActual: saldoActual,
      otrosPendientes: otrosPendientes,
      trasAprobar: saldoActual - otrosPendientes - total,
    );
  }

  final double saldoActual;
  final double otrosPendientes;
  final double trasAprobar;

  bool get excede => trasAprobar < 0;
}

/// Si [a] y [b] piden las mismas fechas con las mismas jornadas, en cualquier
/// orden.
bool mismosDias(List<DiaSolicitud> a, List<DiaSolicitud> b) {
  String clave(List<DiaSolicitud> dias) => ([
    for (final d in dias)
      '${d.fecha.year}-${d.fecha.month}-${d.fecha.day}:${d.jornada.codigo}',
  ]..sort()).join(',');
  return clave(a) == clave(b);
}

/// Busca en [historial] la escritura cuya respuesta se perdió. Compara todo
/// lo enviado (no hay clave de idempotencia):
/// - nueva: una solicitud que no existía antes ([idsPrevios]) con los mismos
///   días, pendiente, ya resuelta por RRHH o en un estado que no se entiende.
///   Sin conocer lo anterior (`null`), solo una pendiente;
/// - editar: la misma solicitud con los mismos días y el mismo motivo (puede
///   ser lo único que cambió);
/// - reprogramar: la nueva solicitud que viene de la original con los mismos
///   días.
SolicitudVacaciones? solicitudRegistrada(
  List<SolicitudVacaciones> historial, {
  required ModoSolicitud modo,
  required List<DiaSolicitud> dias,
  required String motivo,
  required Set<int>? idsPrevios,
  SolicitudVacaciones? original,
}) {
  for (final s in historial) {
    final coincide = switch (modo) {
      ModoSolicitud.nueva =>
        switch (s.estado) {
              EstadoSolicitud.pendiente =>
                !(idsPrevios?.contains(s.id) ?? false),
              EstadoSolicitud.aprobada ||
              EstadoSolicitud.rechazada ||
              EstadoSolicitud.desconocido =>
                idsPrevios != null && !idsPrevios.contains(s.id),
              EstadoSolicitud.anulada || EstadoSolicitud.reprogramada => false,
            } &&
            mismosDias(s.dias, dias),
      ModoSolicitud.editar =>
        s.id == original!.id &&
            mismosDias(s.dias, dias) &&
            (s.motivoSolicitud ?? '').trim() == motivo,
      ModoSolicitud.reprogramar =>
        s.reprogramadaDesdeId == original!.id && mismosDias(s.dias, dias),
    };
    if (coincide) return s;
  }
  return null;
}
