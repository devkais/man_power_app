import 'package:flutter/foundation.dart';

import '../../../core/utils/business_clock.dart';
import '../../../core/utils/dates.dart';
import '../../../core/utils/dias_habiles.dart';
import '../../../core/utils/json_reader.dart';

// ── Enumeraciones ──────────────────────────────────────────────────────────

enum EstadoSolicitud {
  pendiente('PENDIENTE', 'Pendiente'),
  aprobada('APROBADA', 'Aprobada'),
  rechazada('RECHAZADA', 'Rechazada'),
  anulada('ANULADA', 'Anulada'),
  reprogramada('REPROGRAMADA', 'Reprogramada'),

  /// La API no lo informó o no es del contrato. No se toma por ninguno de los
  /// demás: no confirma una escritura ni permite acciones.
  desconocido('DESCONOCIDO', 'Desconocido');

  const EstadoSolicitud(this.codigo, this.etiqueta);

  final String codigo;
  final String etiqueta;

  static EstadoSolicitud fromCodigo(String c) =>
      values.firstWhere((e) => e.codigo == c, orElse: () => desconocido);

  /// Estados que ocupan fechas (no se pueden solapar).
  bool get activa => this == pendiente || this == aprobada;
}

enum OrigenSolicitud {
  solicitada('SOLICITADA'),
  asignada('ASIGNADA'),
  migrada('MIGRADA');

  const OrigenSolicitud(this.codigo);
  final String codigo;

  static OrigenSolicitud fromCodigo(String c) =>
      values.firstWhere((e) => e.codigo == c, orElse: () => solicitada);
}

/// Jornada de un día solicitado. La API usa `MANANA`, sin ñ.
enum JornadaVacacion {
  completa('COMPLETA', 'Completa', 1),
  manana('MANANA', 'Mañana', 0.5),
  tarde('TARDE', 'Tarde', 0.5);

  const JornadaVacacion(this.codigo, this.etiqueta, this.cantidad);

  final String codigo;
  final String etiqueta;

  /// 1 para completa, 0.5 para media jornada.
  final double cantidad;

  bool get esMedia => cantidad < 1;

  static JornadaVacacion fromCodigo(String c) =>
      values.firstWhere((e) => e.codigo == c, orElse: () => completa);
}

enum TipoMovimiento {
  adquisicion('ADQUISICION', 'Adquisición anual'),
  ajusteCredito('AJUSTE_CREDITO', 'Ajuste de crédito'),
  ajusteDebito('AJUSTE_DEBITO', 'Ajuste de débito'),
  vacacionGozada('VACACION_GOZADA', 'Vacación gozada'),
  compensacionEconomica('COMPENSACION_ECONOMICA', 'Compensación económica'),
  reversa('REVERSA', 'Reversa'),
  desconocido('', 'Movimiento');

  const TipoMovimiento(this.codigo, this.etiqueta);

  final String codigo;
  final String etiqueta;

  static TipoMovimiento fromCodigo(String c) =>
      values.firstWhere((e) => e.codigo == c, orElse: () => desconocido);
}

// ── Cuenta de vacaciones (GET /vacaciones/mi-cuenta) ──────────────────────

@immutable
class PeriodoVacaciones {
  const PeriodoVacaciones({
    required this.id,
    required this.aniversario,
    required this.fechaAdquisicion,
    required this.diasOtorgados,
    required this.diasConsumidos,
    required this.diasDisponibles,
  });

  factory PeriodoVacaciones.fromJson(Map<String, dynamic> j) =>
      PeriodoVacaciones(
        id: j.integer('periodoId'),
        aniversario: j.integer('aniversario'),
        fechaAdquisicion: BusinessClock.parseDate(j.str('fechaAdquisicion')),
        diasOtorgados: j.number('diasOtorgados'),
        diasConsumidos: j.number('diasConsumidos'),
        diasDisponibles: j.number('diasDisponibles'),
      );

  final int id;
  final int aniversario;
  final DateTime fechaAdquisicion;
  final double diasOtorgados;
  final double diasConsumidos;
  final double diasDisponibles;
}

@immutable
class MovimientoVacaciones {
  const MovimientoVacaciones({
    required this.id,
    required this.tipo,
    required this.dias,
    required this.saldoAnterior,
    required this.saldoPosterior,
    required this.fechaEfectiva,
    required this.motivo,
    required this.fechaCreacion,
    required this.revertido,
    required this.puedeReversar,
    this.registradoPor,
    this.movimientoReversadoId,
  });

  factory MovimientoVacaciones.fromJson(Map<String, dynamic> j) =>
      MovimientoVacaciones(
        id: j.integer('id'),
        tipo: TipoMovimiento.fromCodigo(j.str('tipo')),
        dias: j.number('dias'),
        saldoAnterior: j.number('saldoAnterior'),
        saldoPosterior: j.number('saldoPosterior'),
        fechaEfectiva: BusinessClock.parseDate(j.str('fechaEfectiva')),
        motivo: j.str('motivo'),
        registradoPor: j.strOrNull('registradoPor'),
        fechaCreacion: BusinessClock.fromInstant(j.str('fechaCreacion')),
        movimientoReversadoId: j.intOrNull('movimientoReversadoId'),
        revertido: j.boolean('revertido'),
        puedeReversar: j.boolean('puedeReversar'),
      );

  final int id;
  final TipoMovimiento tipo;

  /// Firmado: crédito positivo, débito negativo.
  final double dias;
  final double saldoAnterior;
  final double saldoPosterior;
  final DateTime fechaEfectiva;
  final String motivo;
  final String? registradoPor;
  final DateTime fechaCreacion;
  final int? movimientoReversadoId;
  final bool revertido;

  /// Informativo: no habilita ninguna acción en la app.
  final bool puedeReversar;
}

@immutable
class CuentaVacaciones {
  const CuentaVacaciones({
    required this.cuentaId,
    required this.empleadoId,
    required this.empleadoNombre,
    required this.saldo,
    required this.saldoNegativo,
    required this.deudaAnticipada,
    required this.totalAdquirido,
    required this.totalAjustes,
    this.periodos = const [],
    this.movimientos = const [],
  });

  /// Recibe el objeto raíz `{ "saldo": {...} }`.
  factory CuentaVacaciones.fromJson(Map<String, dynamic> root) {
    final j = root['saldo'] as Map<String, dynamic>;
    return CuentaVacaciones(
      cuentaId: j.integer('cuentaId'),
      empleadoId: j.integer('empleadoId'),
      empleadoNombre: j.str('empleadoNombre'),
      saldo: j.number('saldo'),
      saldoNegativo: j.boolean('saldoNegativo'),
      deudaAnticipada: j.number('deudaAnticipada'),
      totalAdquirido: j.number('totalAdquirido'),
      totalAjustes: j.number('totalAjustes'),
      periodos: j.objects('periodos').map(PeriodoVacaciones.fromJson).toList(),
      movimientos: j
          .objects('movimientos')
          .map(MovimientoVacaciones.fromJson)
          .toList(),
    );
  }

  final int cuentaId;
  final int empleadoId;
  final String empleadoNombre;

  /// Suma de todos los movimientos (admite fracciones y negativos).
  final double saldo;
  final bool saldoNegativo;
  final double deudaAnticipada;
  final double totalAdquirido;
  final double totalAjustes;
  final List<PeriodoVacaciones> periodos;

  /// Ordenados por ID descendente.
  final List<MovimientoVacaciones> movimientos;

  /// Días ya consumidos o ajustados (adquirido − saldo).

  PeriodoVacaciones? get periodoActual =>
      periodos.isEmpty ? null : periodos.last;
}

// ── Solicitudes ────────────────────────────────────────────────────────────

/// Día elegido en una solicitud (`dias[]`).
@immutable
class DiaSolicitud {
  const DiaSolicitud({required this.fecha, required this.jornada, this.id});

  factory DiaSolicitud.fromJson(Map<String, dynamic> j) => DiaSolicitud(
    id: j.intOrNull('id'),
    fecha: BusinessClock.parseDate(j.str('fecha')),
    jornada: JornadaVacacion.fromCodigo(j.str('jornada')),
  );

  /// ID del detalle guardado; no se envía al crear o editar.
  final int? id;
  final DateTime fecha;
  final JornadaVacacion jornada;

  double get cantidad => jornada.cantidad;

  Map<String, dynamic> toJson() => {
    'fecha': BusinessClock.formatDate(fecha),
    'cantidad': cantidad == 1 ? 1 : 0.5,
    'jornada': jornada.codigo,
  };
}

@immutable
class SolicitudVacaciones {
  const SolicitudVacaciones({
    required this.id,
    required this.cuentaId,
    required this.empleadoId,
    required this.empleadoNombre,
    required this.tipoVacacionId,
    required this.tipoVacacionCodigo,
    required this.tipoVacacionNombre,
    required this.descuentaSaldo,
    required this.origen,
    required this.estado,
    required this.cantidadDias,
    required this.fechaDesde,
    required this.fechaHasta,
    required this.fechaCreacion,
    this.departamentoId,
    this.departamento,
    this.motivoSolicitud,
    this.motivoResolucion,
    this.resueltoPor,
    this.fechaResolucion,
    this.movimientoId,
    this.reprogramadaDesdeId,
    this.reprogramadaAId,
    this.dias = const [],
  });

  factory SolicitudVacaciones.fromJson(Map<String, dynamic> j) =>
      SolicitudVacaciones(
        id: j.integer('id'),
        cuentaId: j.integer('cuentaId'),
        empleadoId: j.integer('empleadoId'),
        empleadoNombre: j.str('empleadoNombre'),
        departamentoId: j.intOrNull('departamentoId'),
        departamento: j.strOrNull('departamento'),
        tipoVacacionId: j.integer('tipoVacacionId'),
        tipoVacacionCodigo: j.str('tipoVacacionCodigo'),
        tipoVacacionNombre: j.str('tipoVacacionNombre'),
        descuentaSaldo: j.boolean('descuentaSaldo'),
        origen: OrigenSolicitud.fromCodigo(j.str('origen')),
        estado: EstadoSolicitud.fromCodigo(j.str('estado')),
        cantidadDias: j.number('cantidadDias'),
        fechaDesde: BusinessClock.parseDate(j.str('fechaDesde')),
        fechaHasta: BusinessClock.parseDate(j.str('fechaHasta')),
        motivoSolicitud: j.strOrNull('motivoSolicitud'),
        motivoResolucion: j.strOrNull('motivoResolucion'),
        resueltoPor: j.strOrNull('resueltoPor'),
        fechaResolucion: BusinessClock.fromInstantOrNull(
          j.strOrNull('fechaResolucion'),
        ),
        movimientoId: j.intOrNull('movimientoId'),
        reprogramadaDesdeId: j.intOrNull('reprogramadaDesdeId'),
        reprogramadaAId: j.intOrNull('reprogramadaAId'),
        fechaCreacion: BusinessClock.fromInstant(j.str('fechaCreacion')),
        dias: j.objects('dias').map(DiaSolicitud.fromJson).toList(),
      );

  final int id;
  final int cuentaId;
  final int empleadoId;
  final String empleadoNombre;
  final int? departamentoId;
  final String? departamento;
  final int tipoVacacionId;

  /// `VA` para la vacación anual.
  final String tipoVacacionCodigo;
  final String tipoVacacionNombre;
  final bool descuentaSaldo;
  final OrigenSolicitud origen;
  final EstadoSolicitud estado;

  /// Suma de `dias[].cantidad` (admite medios días).
  final double cantidadDias;
  final DateTime fechaDesde;
  final DateTime fechaHasta;
  final String? motivoSolicitud;
  final String? motivoResolucion;
  final String? resueltoPor;
  final DateTime? fechaResolucion;
  final int? movimientoId;
  final int? reprogramadaDesdeId;
  final int? reprogramadaAId;
  final DateTime fechaCreacion;

  /// Ordenados por fecha ascendente.
  final List<DiaSolicitud> dias;

  String get folioVisible => '#$id';

  /// La vacación aún no inició (hoy es anterior a `fechaDesde`).
  bool noIniciada(DateTime hoy) => Dates.dateOnly(hoy).isBefore(fechaDesde);

  bool puedeEditarse(DateTime hoy) =>
      estado == EstadoSolicitud.pendiente && noIniciada(hoy);

  bool puedeAnularse(DateTime hoy) => estado.activa && noIniciada(hoy);

  bool puedeReprogramarse(DateTime hoy) => estado.activa && noIniciada(hoy);

  /// Días que hoy reserva o consume del saldo.
  double get diasComprometidos =>
      descuentaSaldo && estado.activa ? cantidadDias : 0;
}

/// Saldo calculado para la UI a partir de la cuenta y las solicitudes.
@immutable
class SaldoVacaciones {
  const SaldoVacaciones({required this.cuenta, required this.pendientes});

  final CuentaVacaciones cuenta;

  /// Días en solicitudes pendientes que descuentan saldo.
  final double pendientes;

  double get anual => cuenta.totalAdquirido;

  /// Saldo oficial de la cuenta (puede ser negativo si hubo anticipos). Las
  /// solicitudes pendientes no lo descuentan: el consumo se registra al
  /// aprobar.
  double get saldo => cuenta.saldo;

  /// Estimación: saldo menos lo pendiente de aprobar (solo informativa).
  double get disponibles {
    final d = cuenta.saldo - pendientes;
    return d < 0 ? 0 : d;
  }

  double get porcentajeSaldo =>
      anual <= 0 ? 0 : (saldo / anual).clamp(0, 1).toDouble();
}

/// Días a enviar para el rango [inicio]–[fin]: solo de lunes a viernes
/// (sábados y domingos no se piden ni se descuentan), todos completos salvo
/// el último día hábil, que usa [jornadaUltimoDia].
List<DiaSolicitud> diasDelRango(
  DateTime inicio,
  DateTime fin, {
  JornadaVacacion jornadaUltimoDia = JornadaVacacion.completa,
}) {
  final a = Dates.dateOnly(inicio);
  final b = Dates.dateOnly(fin);
  if (b.isBefore(a)) return const [];
  final total = b.difference(a).inDays + 1;
  final habiles = [
    for (var i = 0; i < total; i++)
      if (DateTime(a.year, a.month, a.day + i).esHabil)
        DateTime(a.year, a.month, a.day + i),
  ];
  return [
    for (final (i, fecha) in habiles.indexed)
      DiaSolicitud(
        fecha: fecha,
        jornada: i == habiles.length - 1
            ? jornadaUltimoDia
            : JornadaVacacion.completa,
      ),
  ];
}

/// Suma de cantidades (1 o 0.5 por día).
double totalDias(List<DiaSolicitud> dias) =>
    dias.fold(0, (s, d) => s + d.cantidad);
