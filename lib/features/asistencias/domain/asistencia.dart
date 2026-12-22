import 'package:flutter/foundation.dart';

import '../../../core/utils/business_clock.dart';
import '../../../core/utils/clock_time.dart';
import '../../../core/utils/dates.dart';
import '../../../core/utils/json_reader.dart';
import '../../../shared/domain/tono_estado.dart';
import 'fuente_estado_marca.dart';

export '../../../shared/domain/tono_estado.dart';
export 'fuente_estado_marca.dart';

/// Rango de fechas consultado (`fechaInicio` / `fechaFin`, máximo 62 días y
/// sin fechas futuras).
@immutable
class PeriodoAsistencia {
  const PeriodoAsistencia(this.inicio, this.fin);

  /// Del día 1 del mes de [dia] hasta [dia].
  factory PeriodoAsistencia.mesHasta(DateTime dia) =>
      PeriodoAsistencia(DateTime(dia.year, dia.month), Dates.dateOnly(dia));

  /// Mes completo de [mes], del día 1 al último.
  factory PeriodoAsistencia.mesCompleto(DateTime mes) => PeriodoAsistencia(
    DateTime(mes.year, mes.month),
    DateTime(mes.year, mes.month + 1, 0),
  );

  /// Últimos [dias] días hasta [dia], ambos incluidos.
  factory PeriodoAsistencia.ultimosDias(DateTime dia, int dias) =>
      PeriodoAsistencia(
        // Por calendario: restar horas falla si el teléfono cambia de horario.
        DateTime(dia.year, dia.month, dia.day - (dias - 1)),
        Dates.dateOnly(dia),
      );

  final DateTime inicio;
  final DateTime fin;

  Map<String, String> toQuery() => {
    'fechaInicio': BusinessClock.formatDate(inicio),
    'fechaFin': BusinessClock.formatDate(fin),
  };

  @override
  bool operator ==(Object other) =>
      other is PeriodoAsistencia && other.inicio == inicio && other.fin == fin;

  @override
  int get hashCode => Object.hash(inicio, fin);
}

/// Estado de una jornada (`dias[].estado`).
enum EstadoAsistencia {
  pendiente('PENDIENTE', 'Pendiente', TonoEstado.neutro),
  enCurso('EN_CURSO', 'En curso', TonoEstado.informativo),
  completa('COMPLETA', 'A tiempo', TonoEstado.positivo),
  conAtraso('CON_ATRASO', 'Retardo', TonoEstado.negativo),
  salidaAnticipada(
    'SALIDA_ANTICIPADA',
    'Salida anticipada',
    TonoEstado.negativo,
  ),
  conIncidencias('CON_INCIDENCIAS', 'Incidencias', TonoEstado.advertencia),
  marcacionIncompleta(
    'MARCACION_INCOMPLETA',
    'Incompleta',
    TonoEstado.advertencia,
  ),
  ausencia('AUSENCIA', 'Ausencia', TonoEstado.negativo),
  vacacion('VACACION', 'Vacación', TonoEstado.informativo),
  feriado('FERIADO', 'Feriado', TonoEstado.neutro),
  diaLibre('DIA_LIBRE', 'Día libre', TonoEstado.neutro),
  sinHorario('SIN_HORARIO', 'Sin horario', TonoEstado.neutro),
  regularizada('REGULARIZADA', 'Regularizada', TonoEstado.positivo),
  excepcionJustificada(
    'EXCEPCION_JUSTIFICADA',
    'Justificada',
    TonoEstado.informativo,
  ),
  excepcionConMarcacion(
    'EXCEPCION_CON_MARCACION',
    'Excepción',
    TonoEstado.informativo,
  ),
  parcialmenteJustificada(
    'PARCIALMENTE_JUSTIFICADA',
    'Parcial',
    TonoEstado.advertencia,
  ),

  /// Sin cálculo diario: NO es una ausencia.
  sinCalcular('SIN_CALCULAR', 'Sin calcular', TonoEstado.neutro),
  fueraVinculacion('FUERA_VINCULACION', 'Fuera de vínculo', TonoEstado.neutro),

  /// Valor que la app aún no conoce (se muestra tal cual llega).
  desconocido('', 'Desconocido', TonoEstado.neutro);

  const EstadoAsistencia(this.codigo, this.etiqueta, this.tono);

  final String codigo;
  final String etiqueta;
  final TonoEstado tono;

  static EstadoAsistencia fromCodigo(String codigo) =>
      values.firstWhere((e) => e.codigo == codigo, orElse: () => desconocido);
}

/// Estado de un tramo (`detalleTramos[].estado`).
enum EstadoTramo {
  completo('COMPLETO', 'Completo', TonoEstado.positivo),
  conAtraso('CON_ATRASO', 'Con atraso', TonoEstado.negativo),
  salidaAnticipada(
    'SALIDA_ANTICIPADA',
    'Salida anticipada',
    TonoEstado.negativo,
  ),
  conIncidencias('CON_INCIDENCIAS', 'Con incidencias', TonoEstado.advertencia),
  incompleto('INCOMPLETO', 'Incompleto', TonoEstado.advertencia),
  ausencia('AUSENCIA', 'Ausencia', TonoEstado.negativo),
  desconocido('', 'Desconocido', TonoEstado.neutro);

  const EstadoTramo(this.codigo, this.etiqueta, this.tono);

  final String codigo;
  final String etiqueta;
  final TonoEstado tono;

  static EstadoTramo fromCodigo(String codigo) =>
      values.firstWhere((e) => e.codigo == codigo, orElse: () => desconocido);
}

/// Tramo de una jornada (`detalleTramos[]`), p. ej. "Mañana" 08:00–12:00.
@immutable
class TramoJornada {
  const TramoJornada({
    required this.numero,
    required this.nombre,
    required this.inicioEsperado,
    required this.finEsperado,
    required this.minutosEsperados,
    required this.minutosTrabajados,
    required this.minutosAtraso,
    required this.minutosSalidaAnticipada,
    required this.estado,
    this.entradaRegistrada,
    this.salidaRegistrada,
    this.entradaFuente,
    this.salidaFuente,
  });

  factory TramoJornada.fromJson(Map<String, dynamic> j) {
    final entrada = BusinessClock.parseTimeOrNull(
      j.strOrNull('entradaRegistrada'),
    );
    final salida = BusinessClock.parseTimeOrNull(
      j.strOrNull('salidaRegistrada'),
    );
    return TramoJornada(
      numero: j.integer('numeroTramo'),
      nombre: j.str('nombreTramo'),
      inicioEsperado: BusinessClock.parseTime(j.str('horaInicioEsperada')),
      finEsperado: BusinessClock.parseTime(j.str('horaFinEsperada')),
      entradaRegistrada: entrada,
      salidaRegistrada: salida,
      entradaFuente: _fuenteDeTramo(j, 'entradaFuente', entrada != null),
      salidaFuente: _fuenteDeTramo(j, 'salidaFuente', salida != null),
      minutosEsperados: j.integer('minutosEsperados'),
      minutosTrabajados: j.integer('minutosTrabajados'),
      minutosAtraso: j.integer('minutosAtraso'),
      minutosSalidaAnticipada: j.integer('minutosSalidaAnticipada'),
      estado: EstadoTramo.fromCodigo(j.str('estado')),
    );
  }

  /// Sin marca no hay fuente. El contrato original no trae el campo: sus
  /// marcas se interpretan como del reloj. Presente pero vacío con una marca
  /// registrada es una fuente desconocida.
  static FuenteMarca? _fuenteDeTramo(
    Map<String, dynamic> j,
    String campo,
    bool hayMarca,
  ) {
    if (!hayMarca) return null;
    if (!j.containsKey(campo)) return FuenteMarca.biometrico;
    final codigo = j.strOrNull(campo);
    return codigo == null
        ? FuenteMarca.desconocida
        : FuenteMarca.fromCodigo(codigo);
  }

  final int numero;
  final String nombre;
  final ClockTime inicioEsperado;
  final ClockTime finEsperado;

  /// Horas locales registradas; `null` si falta la marca.
  final ClockTime? entradaRegistrada;
  final ClockTime? salidaRegistrada;

  /// De dónde viene cada marca del tramo; `null` si falta la marca.
  final FuenteMarca? entradaFuente;
  final FuenteMarca? salidaFuente;
  final int minutosEsperados;
  final int minutosTrabajados;
  final int minutosAtraso;
  final int minutosSalidaAnticipada;
  final EstadoTramo estado;
}

/// Marcas que faltan en los tramos de un día.
int marcasFaltantes(List<TramoJornada> tramos) => tramos.fold(
  0,
  (n, t) =>
      n +
      (t.entradaRegistrada == null ? 1 : 0) +
      (t.salidaRegistrada == null ? 1 : 0),
);

/// Pausa entre el primer y el segundo tramo (p. ej. almuerzo 12:00–13:00).
(ClockTime, ClockTime)? pausaEntreTramos(List<TramoJornada> tramos) {
  if (tramos.length < 2) return null;
  final fin = tramos[0].finEsperado;
  final inicio = tramos[1].inicioEsperado;
  if (fin == inicio) return null;
  return (fin, inicio);
}

/// Jornada de un día (`dias[]`).
@immutable
class DiaAsistencia {
  const DiaAsistencia({
    required this.fecha,
    required this.estado,
    required this.estadoCodigo,
    this.horarioNombre,
    this.entradaEsperada,
    this.salidaEsperada,
    this.entradaRegistrada,
    this.salidaRegistrada,
    this.minutosExigibles,
    this.minutosTrabajados,
    this.minutosAtraso,
    this.minutosSalidaAnticipada,
    this.minutosJustificados,
    this.cantidadMarcaciones,
    this.tramos = const [],
    this.observaciones = const [],
  });

  factory DiaAsistencia.fromJson(Map<String, dynamic> j) => DiaAsistencia(
    fecha: BusinessClock.parseDate(j.str('fecha')),
    estado: EstadoAsistencia.fromCodigo(j.str('estado')),
    estadoCodigo: j.str('estado'),
    horarioNombre: j.strOrNull('horarioNombre'),
    entradaEsperada: BusinessClock.parseTimeOrNull(
      j.strOrNull('entradaEsperada'),
    ),
    salidaEsperada: BusinessClock.parseTimeOrNull(
      j.strOrNull('salidaEsperada'),
    ),
    entradaRegistrada: _instanteLocal(j.strOrNull('entradaRegistrada')),
    salidaRegistrada: _instanteLocal(j.strOrNull('salidaRegistrada')),
    minutosExigibles: j.intOrNull('minutosExigibles'),
    minutosTrabajados: j.intOrNull('minutosTrabajados'),
    minutosAtraso: j.intOrNull('minutosAtraso'),
    minutosSalidaAnticipada: j.intOrNull('minutosSalidaAnticipada'),
    minutosJustificados: j.intOrNull('minutosJustificados'),
    cantidadMarcaciones: j.intOrNull('cantidadMarcaciones'),
    tramos: j.objects('detalleTramos').map(TramoJornada.fromJson).toList(),
    observaciones: j.strings('observaciones'),
  );

  /// Instante → hora de pared de Bolivia. Sin zona explícita es un formato
  /// inválido: interpretarlo dependería de la zona del teléfono.
  static DateTime? _instanteLocal(String? iso) => iso == null || iso.isEmpty
      ? null
      : BusinessClock.fromUtc(BusinessClock.parseInstant(iso));

  final DateTime fecha;
  final EstadoAsistencia estado;

  /// Código original (para estados que la app no conoce).
  final String estadoCodigo;
  final String? horarioNombre;
  final ClockTime? entradaEsperada;
  final ClockTime? salidaEsperada;

  /// Entrada y salida generales, ya en hora de Bolivia.
  final DateTime? entradaRegistrada;
  final DateTime? salidaRegistrada;
  final int? minutosExigibles;
  final int? minutosTrabajados;
  final int? minutosAtraso;
  final int? minutosSalidaAnticipada;
  final int? minutosJustificados;
  final int? cantidadMarcaciones;
  final List<TramoJornada> tramos;
  final List<String> observaciones;

  /// Si se muestra en las listas: días hábiles siempre; sábados y domingos
  /// solo si hay algo que ver (jornada exigible, marcas u horario asignado,
  /// aunque su cálculo siga pendiente). Así una ausencia en sábado no se
  /// oculta y un fin de semana libre sí.
  bool get visibleEnListas {
    if (fecha.weekday != DateTime.saturday &&
        fecha.weekday != DateTime.sunday) {
      return true;
    }
    if ((minutosExigibles ?? 0) > 0 || (cantidadMarcaciones ?? 0) > 0) {
      return true;
    }
    return horarioNombre != null &&
        estado != EstadoAsistencia.diaLibre &&
        estado != EstadoAsistencia.sinHorario &&
        estado != EstadoAsistencia.feriado;
  }

  String get etiquetaEstado =>
      estado == EstadoAsistencia.desconocido ? estadoCodigo : estado.etiqueta;
}

/// Totales del periodo (`resumen`). Los conteos `null` no se convierten en 0.
/// El contrato original repite aquí los datos del empleado; el nuevo no los
/// menciona, así que son opcionales. Siempre están en [EmpleadoAsistencia].
@immutable
class ResumenAsistencias {
  const ResumenAsistencias({
    required this.diasExigibles,
    required this.diasSinMarcacion,
    required this.diasMarcacionIncompleta,
    required this.diasConAtraso,
    required this.cantidadAtrasos,
    required this.minutosAtraso,
    required this.minutosTrabajados,
    required this.diasSinCalcular,
    required this.diasSinHorario,
    required this.diasEnCurso,
    required this.diasNoLaborables,
    this.promedioMinutosDiarios,
    this.empleadoId,
    this.nombre,
    this.apellido,
    this.ci,
  });

  factory ResumenAsistencias.fromJson(Map<String, dynamic> j) =>
      ResumenAsistencias(
        diasExigibles: j.integer('diasExigibles'),
        diasSinMarcacion: j.integer('diasSinMarcacion'),
        diasMarcacionIncompleta: j.integer('diasMarcacionIncompleta'),
        diasConAtraso: j.integer('diasConAtraso'),
        cantidadAtrasos: j.integer('cantidadAtrasos'),
        minutosAtraso: j.integer('minutosAtraso'),
        minutosTrabajados: j.integer('minutosTrabajados'),
        diasSinCalcular: j.integer('diasSinCalcular'),
        diasSinHorario: j.integer('diasSinHorario'),
        diasEnCurso: j.integer('diasEnCurso'),
        diasNoLaborables: j.integer('diasNoLaborables'),
        promedioMinutosDiarios: j.numberOrNull('promedioMinutosDiarios'),
        empleadoId: j.intOrNull('empleadoId'),
        nombre: j.strOrNull('nombre'),
        apellido: j.strOrNull('apellido'),
        ci: j.strOrNull('ci'),
      );

  final int diasExigibles;
  final int diasSinMarcacion;
  final int diasMarcacionIncompleta;
  final int diasConAtraso;
  final int cantidadAtrasos;
  final int minutosAtraso;
  final int minutosTrabajados;
  final int diasSinCalcular;
  final int diasSinHorario;
  final int diasEnCurso;
  final int diasNoLaborables;

  /// `null` si faltan cálculos, horarios o días exigibles.
  final double? promedioMinutosDiarios;

  /// Identidad del empleado; `null` si el servidor no la repite aquí.
  final int? empleadoId;
  final String? nombre;
  final String? apellido;
  final String? ci;
}

/// Empleado de la consulta (`empleado`).
@immutable
class EmpleadoAsistencia {
  const EmpleadoAsistencia({
    required this.id,
    required this.nombre,
    required this.apellido,
    required this.ci,
  });

  factory EmpleadoAsistencia.fromJson(Map<String, dynamic> j) =>
      EmpleadoAsistencia(
        id: j.integer('id'),
        nombre: j.str('nombre'),
        apellido: j.str('apellido'),
        ci: j.str('ci'),
      );

  final int id;
  final String nombre;
  final String apellido;
  final String ci;
}

/// Respuesta completa de `GET /mis-asistencias`.
@immutable
class ReporteAsistencias {
  const ReporteAsistencias({
    required this.periodo,
    required this.diasPeriodo,
    required this.empleado,
    required this.resumen,
    required this.dias,
    required this.controlAsistencia,
    required this.dispositivoVinculado,
    this.marcasPendientes,
  });

  factory ReporteAsistencias.fromJson(Map<String, dynamic> j) =>
      ReporteAsistencias(
        periodo: PeriodoAsistencia(
          BusinessClock.parseDate(j.str('fechaInicio')),
          BusinessClock.parseDate(j.str('fechaFin')),
        ),
        diasPeriodo: j.integer('diasPeriodo'),
        empleado: EmpleadoAsistencia.fromJson(
          j['empleado'] as Map<String, dynamic>,
        ),
        resumen: ResumenAsistencias.fromJson(
          j['resumen'] as Map<String, dynamic>,
        ),
        dias: j.objects('dias').map(DiaAsistencia.fromJson).toList(),
        controlAsistencia: j.boolean('controlAsistencia', fallback: true),
        dispositivoVinculado: j.boolean('dispositivoVinculado', fallback: true),
        marcasPendientes: j.intOrNull('marcasPendientes'),
      );

  final PeriodoAsistencia periodo;
  final int diasPeriodo;
  final EmpleadoAsistencia empleado;
  final ResumenAsistencias resumen;

  /// Orden cronológico ascendente (como llega de la API).
  final List<DiaAsistencia> dias;
  final bool controlAsistencia;

  /// Solo indica si hay un reloj biométrico asociado al empleado. NO significa
  /// que no tenga marcaciones: un empleado sin reloj puede marcar desde el
  /// celular.
  final bool dispositivoVinculado;

  /// Marcas del celular del periodo que esperan revisión de RRHH. `null` en
  /// el contrato original (no la informa). Es del periodo consultado, no de
  /// hoy.
  final int? marcasPendientes;

  /// Días del más reciente al más antiguo.
  List<DiaAsistencia> get diasRecientes => dias.reversed.toList();

  DiaAsistencia? dia(DateTime fecha) {
    for (final d in dias) {
      if (Dates.isSameDay(d.fecha, fecha)) return d;
    }
    return null;
  }
}

/// Registro original de `GET /mis-asistencias/marcaciones`: una marca del
/// reloj biométrico o del celular. No dice cuál fue entrada o salida (eso lo
/// resuelven los tramos de la jornada).
@immutable
class Marcacion {
  const Marcacion({
    required this.instante,
    this.fuente = FuenteMarca.biometrico,
    this.fuenteCodigo = 'BIOMETRICO',
    this.estado,
    this.estadoCodigo,
    this.dispositivo,
    this.sucursal,
    this.motivos = const [],
  });

  factory Marcacion.fromJson(Map<String, dynamic> j) {
    final fuenteCodigo = j.strOrNull('fuente');
    final estadoCodigo = j.strOrNull('estado');
    return Marcacion(
      instante: BusinessClock.parseInstant(j.str('fechaMarcacion')),
      fuente: FuenteMarca.deMarcacion(fuenteCodigo),
      fuenteCodigo: fuenteCodigo ?? FuenteMarca.biometrico.codigo,
      estado: estadoCodigo == null
          ? null
          : EstadoMarca.fromCodigo(estadoCodigo),
      estadoCodigo: estadoCodigo,
      dispositivo: j.strOrNull('dispositivo'),
      sucursal: j.strOrNull('sucursal'),
      motivos: j.strings('motivos'),
    );
  }

  /// Instante original en UTC, con toda su precisión.
  final DateTime instante;

  final FuenteMarca fuente;

  /// Texto original de `fuente` (para fuentes que la app no conoce).
  final String fuenteCodigo;

  /// Solo marcas del celular; `null` para el reloj.
  final EstadoMarca? estado;

  /// Texto original de `estado`.
  final String? estadoCodigo;
  final String? dispositivo;
  final String? sucursal;
  final List<String> motivos;

  /// Hora de pared de Bolivia (sin milisegundos), para mostrar y agrupar.
  DateTime get fecha => BusinessClock.fromUtc(instante);

  bool get enRevision => estado == EstadoMarca.pendiente;

  bool get rechazada => estado == EstadoMarca.rechazada;

  /// Texto del estado; un estado desconocido se muestra como llegó.
  String? get etiquetaEstado =>
      estado == EstadoMarca.desconocido ? estadoCodigo : estado?.etiqueta;

  /// Si puede usarse para estimar la jornada cuando ManPower no entrega
  /// tramos: las del reloj y las del celular válidas o aprobadas. Nunca las
  /// pendientes, rechazadas ni de estado o fuente desconocidos.
  bool get candidataParaEstimacion => switch (fuente) {
    FuenteMarca.biometrico => true,
    FuenteMarca.movil =>
      estado == EstadoMarca.valida || estado == EstadoMarca.aprobada,
    FuenteMarca.manual || FuenteMarca.desconocida => false,
  };
}

/// Página de `GET /mis-asistencias/marcaciones`.
@immutable
class PaginaMarcaciones {
  const PaginaMarcaciones({
    required this.data,
    required this.total,
    required this.page,
    required this.limit,
    required this.totalPages,
  });

  factory PaginaMarcaciones.fromJson(Map<String, dynamic> j) =>
      PaginaMarcaciones(
        data: j.objects('data').map(Marcacion.fromJson).toList(),
        total: j.integer('total'),
        page: j.integer('page'),
        limit: j.integer('limit'),
        totalPages: j.integer('totalPages'),
      );

  /// Orden descendente (la más reciente primero).
  final List<Marcacion> data;
  final int total;
  final int page;
  final int limit;
  final int totalPages;

  bool get tieneAnterior => page > 1;
  bool get tieneSiguiente => page < totalPages;
}
