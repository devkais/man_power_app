import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../core/utils/clock_time.dart';
import 'asistencia.dart';

/// Color de una marca en la tarjeta "Hoy" de Inicio.
enum TonoMarca {
  /// Sin marcar: conserva el estilo neutro.
  pendiente,

  /// A tiempo / registrada sin observaciones.
  bien,

  /// Entrada dentro de la tolerancia (naranja).
  tolerancia,

  /// Salida que aún falta marcar (amarillo).
  falta,

  /// Entrada fuera de tolerancia o salida sin completar la jornada.
  mal,
}

/// Minutos después de la entrada esperada que aún no cuentan como atraso
/// (07:30 → hasta 07:45).
const toleranciaEntradaMin = 15;

/// Marcas dentro de esta ventana cuentan como una sola (p. ej. marcar en el
/// reloj y en el celular al llegar). Es el valor por defecto de ManPower.
const ventanaMarcasRepetidasMin = 15;

/// Jornada mínima cuando no se conocen los minutos exigibles del día.
const jornadaPorDefectoMin = 8 * 60;

int minutoDelDia(DateTime d) => d.hour * 60 + d.minute;

/// Situación de la jornada de hoy según cuántas marcas hay de las esperadas.
enum EstadoJornadaHoy {
  sinMarcas('Sin marcar'),
  enJornada('En jornada'),
  enPausa('En almuerzo'),
  completa('Jornada completa');

  const EstadoJornadaHoy(this.etiqueta);

  final String etiqueta;

  static EstadoJornadaHoy de(List<int?> marcas) {
    final n = marcas.where((m) => m != null).length;
    if (n == 0) return sinMarcas;
    if (n >= marcas.length) return completa;
    return n.isOdd ? enJornada : enPausa;
  }
}

/// Minutos que exige la jornada: los que informa la API ([exigibles]); si
/// no los informa, la duración de los [tramos]; si tampoco hay tramos, 8 h.
int minutosRequeridos({
  required int exigibles,
  required List<TramoJornada> tramos,
}) {
  if (exigibles > 0) return exigibles;
  final duracion = tramos.fold<int>(
    0,
    (s, t) =>
        s + minutoDeHora(t.finEsperado)! - minutoDeHora(t.inicioEsperado)!,
  );
  return duracion > 0 ? duracion : jornadaPorDefectoMin;
}

/// Minutos esperados de cada marca (entrada y salida de cada tramo). La
/// primera usa la [entradaEsperada] del día si la API la informa.
List<int?> marcasEsperadas(
  List<TramoJornada> tramos, {
  ClockTime? entradaEsperada,
}) {
  final esperadas = <int?>[
    for (final t in tramos) ...[
      minutoDeHora(t.inicioEsperado),
      minutoDeHora(t.finEsperado),
    ],
  ];
  if (esperadas.isNotEmpty) {
    esperadas[0] = minutoDeHora(entradaEsperada) ?? esperadas[0];
  }
  return esperadas;
}

int? minutoDeHora(ClockTime? t) => t == null ? null : t.hour * 60 + t.minute;

/// Minutos trabajados con las marcas del día en orden (minuto del día;
/// `null` = sin marcar), tomadas por pares entrada → salida. Si la última
/// marca abre un par y se da [ahora], ese tramo cuenta hasta [ahora].
int minutosTrabajados(List<int?> marcas, {int? ahora}) {
  final ultima = marcas.lastIndexWhere((m) => m != null);
  var total = 0;
  for (var i = 0; i < marcas.length; i += 2) {
    final entrada = marcas[i];
    if (entrada == null) continue;
    final salida = i + 1 < marcas.length ? marcas[i + 1] : null;
    if (salida != null) {
      total += math.max(0, salida - entrada);
    } else if (ahora != null && i == ultima) {
      total += math.max(0, ahora - entrada);
    }
  }
  return total;
}

/// Tono de cada marca por posición (entrada, salida a almorzar, regreso…,
/// salida). [esperadas] es la hora prevista de cada posición (minuto del
/// día) y [ahora] la hora actual.
///
/// * Entrada: verde a tiempo, naranja dentro de [toleranciaEntradaMin],
///   roja después.
/// * Almuerzo: verde al marcarse. Sin marcar, roja cuando ya pasó su
///   horario (la salida a almorzar al terminar la pausa; el regreso tras la
///   misma tolerancia).
/// * Salida: roja si no se completan [minutosRequeridos], verde si sí;
///   amarilla mientras falte, si la jornada ya empezó.
List<TonoMarca> tonosDeMarcas(
  List<int?> marcas, {
  List<int?> esperadas = const [],
  int? ahora,
  int minutosRequeridos = jornadaPorDefectoMin,
}) {
  final ultima = marcas.length - 1;
  final empezo = marcas.any((m) => m != null);
  int? esperada(int i) => i < esperadas.length ? esperadas[i] : null;

  TonoMarca intermedia(int i) {
    // Salida a almorzar (impar): vence al terminar la pausa (la hora del
    // regreso). Regreso (par): vence tras la tolerancia.
    final vence = i.isOdd
        ? esperada(i + 1)
        : (esperada(i) == null ? null : esperada(i)! + toleranciaEntradaMin);
    if (ahora != null && vence != null && ahora > vence) return TonoMarca.mal;
    return TonoMarca.pendiente;
  }

  return [
    for (final (i, m) in marcas.indexed)
      if (i == 0)
        m == null ? TonoMarca.pendiente : _tonoEntrada(m, esperada(0))
      else if (i == ultima && i.isOdd)
        m == null
            ? (empezo ? TonoMarca.falta : TonoMarca.pendiente)
            : minutosTrabajados(marcas) < minutosRequeridos
            ? TonoMarca.mal
            : TonoMarca.bien
      else if (m == null)
        intermedia(i)
      else
        TonoMarca.bien,
  ];
}

TonoMarca _tonoEntrada(int marca, int? esperada) {
  if (esperada == null || marca <= esperada) return TonoMarca.bien;
  return marca - esperada <= toleranciaEntradaMin
      ? TonoMarca.tolerancia
      : TonoMarca.mal;
}

/// `4h 05m`: horas y minutos, siempre con dos dígitos en los minutos.
String horasMinutos(int minutos) =>
    '${minutos ~/ 60}h ${(minutos % 60).toString().padLeft(2, '0')}m';

// ── Jornada de hoy como un solo resultado ───────────────────────────────────

/// De dónde sale el tiempo trabajado de hoy.
enum OrigenJornada {
  /// Tramos que calculó ManPower. Manda siempre que existan y tengan marcas.
  oficial,

  /// Cálculo local con las marcas candidatas del día (reloj y celular
  /// válidas o aprobadas) porque ManPower aún no entrega tramos con marcas.
  estimacion,

  /// No hay información suficiente ni coherente para calcular (faltan
  /// registros o no se pudieron leer): no se muestra una cifra.
  insuficiente,
}

/// Resultado inmutable de interpretar la jornada de hoy. Inicio, el detalle
/// de la jornada y Perfil lo usan todos, para no contradecirse.
///
/// Jerarquía (README → "Jornada en vivo"):
/// 1. Si ManPower entrega tramos con alguna marca, esos tramos mandan
///    ([OrigenJornada.oficial]); solo el tramo aún abierto se cuenta en vivo
///    con la hora actual y se identifica como provisional.
/// 2. Si no, se estima con las marcas candidatas ([OrigenJornada.estimacion]),
///    siempre que los registros del día estén completos.
/// 3. Si faltan registros, [OrigenJornada.insuficiente].
///
/// Una marca `VALIDA` del celular puede no figurar aún en los tramos
/// (vigencia de la marcación móvil): lo oficial manda. Las `PENDIENTE`,
/// `RECHAZADA` o desconocidas nunca suman tiempo.
@immutable
class JornadaEnVivo {
  const JornadaEnVivo({
    required this.origen,
    this.marcas = const [],
    this.fuentes = const [],
    this.registros = const [],
    this.minutosCerrados = 0,
    this.inicioTramoAbierto,
    this.marcasEnRevision = 0,
  });

  /// Interpreta la jornada de [dia] (la de ManPower, `null` si aún no existe)
  /// y los registros de hoy.
  ///
  /// [registrosDeHoy] es `null` si no se pudieron leer;
  /// [registrosCompletos] indica que no falta ninguna página ni hubo
  /// inconsistencias. [posiciones] reserva huecos para las marcas esperadas
  /// de la estimación (2 por tramo de la plantilla).
  factory JornadaEnVivo.calcular({
    DiaAsistencia? dia,
    List<Marcacion>? registrosDeHoy,
    bool registrosCompletos = true,
    int posiciones = 2,
  }) {
    final enRevision = registrosDeHoy?.where((m) => m.enRevision).length ?? 0;
    final tramos = dia?.tramos ?? const <TramoJornada>[];
    if (tieneTramosOficiales(dia)) {
      return JornadaEnVivo._oficial(tramos, enRevision);
    }
    if (registrosDeHoy == null || !registrosCompletos) {
      return JornadaEnVivo(
        origen: OrigenJornada.insuficiente,
        marcasEnRevision: enRevision,
      );
    }
    final candidatas = [
      for (final m in registrosDeHoy)
        if (m.candidataParaEstimacion) m,
    ]..sort((a, b) => a.instante.compareTo(b.instante));
    final usadas = _sinRepetidas(candidatas);
    final minutos = <int?>[for (final m in usadas) minutoDelDia(m.fecha)];
    final fuentes = <FuenteMarca?>[for (final m in usadas) m.fuente];
    while (minutos.length < posiciones) {
      minutos.add(null);
      fuentes.add(null);
    }
    final marcadas = usadas.length;
    return JornadaEnVivo(
      origen: OrigenJornada.estimacion,
      marcas: minutos,
      fuentes: fuentes,
      registros: usadas,
      minutosCerrados: minutosTrabajados(minutos),
      inicioTramoAbierto: marcadas.isOdd ? minutos[marcadas - 1] : null,
      marcasEnRevision: enRevision,
    );
  }

  /// Una marca por cada grupo de [ventanaMarcasRepetidasMin] desde la primera
  /// del grupo, como hace ManPower: la más temprana si el grupo abre un par y
  /// la más tardía si lo cierra. [ordenadas] va de la más antigua a la más
  /// reciente.
  static List<Marcacion> _sinRepetidas(List<Marcacion> ordenadas) {
    const ventana = Duration(minutes: ventanaMarcasRepetidasMin);
    final grupos = <(Marcacion, Marcacion)>[];
    for (final m in ordenadas) {
      if (grupos.isNotEmpty &&
          m.instante.difference(grupos.last.$1.instante) <= ventana) {
        grupos.last = (grupos.last.$1, m);
      } else {
        grupos.add((m, m));
      }
    }
    return [
      for (final (i, (primera, ultima)) in grupos.indexed)
        i.isEven ? primera : ultima,
    ];
  }

  /// Si ManPower ya entrega tramos con alguna marca: entonces son los que
  /// mandan. Tramos sin ninguna marca no son utilizables todavía.
  static bool tieneTramosOficiales(DiaAsistencia? dia) =>
      dia != null &&
      dia.tramos.any(
        (t) => t.entradaRegistrada != null || t.salidaRegistrada != null,
      );

  factory JornadaEnVivo._oficial(List<TramoJornada> tramos, int enRevision) {
    var ultimo = -1;
    for (final (i, t) in tramos.indexed) {
      if (t.entradaRegistrada != null || t.salidaRegistrada != null) {
        ultimo = i;
      }
    }
    final abierto =
        tramos[ultimo].entradaRegistrada != null &&
        tramos[ultimo].salidaRegistrada == null;
    var cerrados = 0;
    for (final (i, t) in tramos.indexed) {
      if (!(abierto && i == ultimo)) cerrados += t.minutosTrabajados;
    }
    return JornadaEnVivo(
      origen: OrigenJornada.oficial,
      marcas: [
        for (final t in tramos) ...[
          minutoDeHora(t.entradaRegistrada),
          minutoDeHora(t.salidaRegistrada),
        ],
      ],
      fuentes: [
        for (final t in tramos) ...[t.entradaFuente, t.salidaFuente],
      ],
      minutosCerrados: cerrados,
      inicioTramoAbierto: abierto
          ? minutoDeHora(tramos[ultimo].entradaRegistrada)
          : null,
      marcasEnRevision: enRevision,
    );
  }

  final OrigenJornada origen;

  /// Minuto del día de cada marca por posición (`null` = sin marcar).
  final List<int?> marcas;

  /// Fuente de cada marca de [marcas] (misma posición).
  final List<FuenteMarca?> fuentes;

  /// Registros usados en la estimación, del más antiguo al más reciente y sin
  /// repetidos; vacío si manda lo oficial o no hay información suficiente.
  final List<Marcacion> registros;

  /// Minutos de los tramos ya cerrados.
  final int minutosCerrados;

  /// Minuto del día en que empezó el tramo que sigue abierto.
  final int? inicioTramoAbierto;

  /// Marcas del celular de hoy que esperan revisión de RRHH. No suman.
  final int marcasEnRevision;

  bool get tieneTramoAbierto => inicioTramoAbierto != null;

  /// Situación de la jornada; `null` si no hay información suficiente (no es
  /// lo mismo que "Sin marcar").
  EstadoJornadaHoy? get estado {
    if (origen == OrigenJornada.insuficiente) return null;
    return tieneTramoAbierto
        ? EstadoJornadaHoy.enJornada
        : EstadoJornadaHoy.de(marcas);
  }

  /// El tiempo mostrado es una suma local. Sin marcas no hay nada estimado.
  bool get esEstimada => origen == OrigenJornada.estimacion && hayMarcas;

  bool get hayMarcas => marcas.any((m) => m != null);

  int get marcasRegistradas => marcas.where((m) => m != null).length;

  /// El cálculo no es el definitivo de ManPower: es una estimación local o
  /// incluye un tramo todavía abierto.
  bool get esProvisional =>
      origen == OrigenJornada.estimacion ||
      (origen == OrigenJornada.oficial && tieneTramoAbierto);

  /// Tiempo trabajado a la hora [ahora] (minuto del día); `null` si no hay
  /// información suficiente.
  int? minutosEn(int ahora) => origen == OrigenJornada.insuficiente
      ? null
      : minutosCerrados +
            (tieneTramoAbierto ? math.max(0, ahora - inicioTramoAbierto!) : 0);

  /// Parte de [minutosEn] que no es definitiva: el tramo abierto, o todo si
  /// es una estimación.
  int? minutosProvisionalesEn(int ahora) {
    final total = minutosEn(ahora);
    if (total == null) return null;
    if (origen == OrigenJornada.estimacion) return total;
    return tieneTramoAbierto ? math.max(0, ahora - inicioTramoAbierto!) : 0;
  }
}
