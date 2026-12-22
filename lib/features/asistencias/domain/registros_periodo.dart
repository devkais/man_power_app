import 'package:flutter/foundation.dart';

import '../../../core/utils/dates.dart';
import 'asistencia.dart';

/// Todos los registros de un periodo, reunidos de las páginas que entrega
/// `GET /mis-asistencias/marcaciones` (hasta 100 por página).
///
/// Quien lo recibe puede fiarse de [marcas] solo si [completo]. Si faltan
/// páginas o las páginas se contradicen, [inconsistencias] lo explica y
/// ningún cálculo debe presentarse como completo.
@immutable
class RegistrosPeriodo {
  const RegistrosPeriodo({
    required this.periodo,
    required this.marcas,
    required this.total,
    this.inconsistencias = const [],
    this.esperaPedida,
  });

  /// Reúne [paginas] (en el orden pedido) comprobando que:
  /// * llegaron todas las que anuncia `totalPages`;
  /// * cada una es la que se pidió y repite el mismo `total`;
  /// * sus marcas pertenecen al [periodo] solicitado;
  /// * ninguna se repite de una página a otra (la lista se movió entre una
  ///   petición y la siguiente: la repetida desplazó a otra que falta);
  /// * al final hay tantas marcas como el servidor informa.
  factory RegistrosPeriodo.consolidar(
    PeriodoAsistencia periodo,
    List<PaginaMarcaciones> paginas, {
    int? paginasAnunciadas,
    Duration? esperaPedida,
  }) {
    if (paginas.isEmpty) {
      return RegistrosPeriodo(
        periodo: periodo,
        marcas: const [],
        total: 0,
        inconsistencias: const ['No se recibió ninguna página.'],
        esperaPedida: esperaPedida,
      );
    }
    final problemas = <String>[];
    final total = paginas.first.total;
    final anunciadas = paginasAnunciadas ?? paginas.first.totalPages;
    if (paginas.length < anunciadas) {
      problemas.add('Faltan páginas: ${paginas.length} de $anunciadas.');
    }
    final marcas = <Marcacion>[];
    final anteriores = <Object>{};
    var fuera = 0;
    var repetidas = 0;
    for (final (i, p) in paginas.indexed) {
      if (p.page != i + 1) {
        problemas.add('La página ${i + 1} llegó como la ${p.page}.');
      }
      if (p.total != total || p.totalPages != paginas.first.totalPages) {
        problemas.add('Las páginas informan totales distintos.');
      }
      final deEstaPagina = <Object>{};
      for (final m in p.data) {
        final clave = (m.instante, m.fuenteCodigo, m.dispositivo, m.sucursal);
        if (anteriores.contains(clave)) {
          repetidas++;
          continue;
        }
        deEstaPagina.add(clave);
        final dia = Dates.dateOnly(m.fecha);
        if (dia.isBefore(periodo.inicio) || dia.isAfter(periodo.fin)) {
          fuera++;
        } else {
          marcas.add(m);
        }
      }
      anteriores.addAll(deEstaPagina);
    }
    if (repetidas > 0) {
      problemas.add('$repetidas marcas se repiten entre páginas.');
    }
    if (fuera > 0) {
      problemas.add('$fuera marcas son de fuera del periodo consultado.');
    }
    if (problemas.isEmpty && marcas.length != total) {
      problemas.add('Llegaron ${marcas.length} marcas de $total.');
    }
    // Más reciente primero; el orden entre iguales se conserva.
    final ordenadas = [...marcas]
      ..sort((a, b) => b.instante.compareTo(a.instante));
    return RegistrosPeriodo(
      periodo: periodo,
      marcas: ordenadas,
      total: total,
      inconsistencias: problemas.toSet().toList(),
      esperaPedida: esperaPedida,
    );
  }

  final PeriodoAsistencia periodo;

  /// Más reciente primero.
  final List<Marcacion> marcas;

  /// Cantidad que informó el servidor.
  final int total;
  final List<String> inconsistencias;

  /// Si faltan páginas porque el servidor pidió esperar: cuánto, desde que se
  /// recibió este resultado, antes de repetir la consulta.
  final Duration? esperaPedida;

  bool get completo => inconsistencias.isEmpty;

  /// Marcas de un día de Bolivia (más reciente primero).
  List<Marcacion> delDia(DateTime dia) => [
    for (final m in marcas)
      if (Dates.isSameDay(m.fecha, dia)) m,
  ];

  /// Marcas del celular que esperan revisión de RRHH.
  int get enRevision => marcas.where((m) => m.enRevision).length;
}
