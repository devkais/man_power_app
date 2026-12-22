import 'package:flutter/foundation.dart';

import '../../../core/utils/business_clock.dart';
import '../../../core/utils/dates.dart';
import '../../asistencias/public/domain.dart'
    show FuenteMarca, Marcacion, PeriodoAsistencia;
import 'intento_marcacion.dart';
import 'marcacion_repository.dart';
import 'servicios_marcacion.dart';

/// Conclusión sobre un envío que quedó sin respuesta.
///
/// El historial no trae el identificador de cada marca, así que la
/// correspondencia es por fuente e instante: ante la duda, incierto.
@immutable
sealed class Comprobacion {
  const Comprobacion();
}

/// Hay una única marca del celular nueva y coherente con el intento.
final class MarcacionRecuperada extends Comprobacion {
  const MarcacionRecuperada(this.marca);
  final Marcacion marca;
}

/// No apareció ninguna marca nueva: se permite un nuevo intento explícito.
final class MarcacionSinRegistro extends Comprobacion {
  const MarcacionSinRegistro();
}

/// Con el historial **completo** hay varias candidatas o una de origen
/// desconocido: no se atribuye ninguna ni se afirma que no exista.
final class MarcacionIncierta extends Comprobacion {
  const MarcacionIncierta();
}

/// Faltan registros del periodo: no se concluye nada. A diferencia de
/// [MarcacionIncierta], no permite olvidar el intento.
final class HistorialIncompleto extends Comprobacion {
  const HistorialIncompleto();
}

/// No se pudo comprobar: se puede volver a intentar la comprobación.
final class ComprobacionFallida extends Comprobacion {
  const ComprobacionFallida([this.causa]);
  final Object? causa;
}

/// La sesión ya no es la del intento.
final class ComprobacionDescartada extends Comprobacion {
  const ComprobacionDescartada();
}

class ComprobarMarcacion {
  ComprobarMarcacion({
    required this.repositorio,
    required this.consultarRegistros,
    required this.sesionActual,
  });

  /// Holgura antes del intento (redondeos del servidor). El intervalo y las
  /// marcas están en la hora del servidor: no cubre desfases del teléfono.
  static const margenAnterior = Duration(seconds: 5);

  /// Holgura después: el servidor puede recibir tarde una petición en vuelo.
  /// No confunde marcas: exige un minuto entre una y otra.
  static const margenPosterior = Duration(minutes: 1);

  /// Los días en que pudo registrarse [intento]: dos si cruza la medianoche, y
  /// nunca uno futuro (el servidor lo rechaza).
  static PeriodoAsistencia periodoDe(
    IntentoMarcacion intento, {
    required DateTime hoy,
  }) {
    final dia = intento.diaDeNegocio;
    if (!hoy.isAfter(dia)) return PeriodoAsistencia(dia, dia);
    final limite = Dates.dateOnly(
      BusinessClock.fromUtc(intento.hasta.add(margenPosterior)),
    );
    return PeriodoAsistencia(dia, limite.isBefore(hoy) ? limite : hoy);
  }

  final MarcacionRepository repositorio;
  final ConsultarRegistros consultarRegistros;
  final SesionActual sesionActual;

  Future<Comprobacion> call(IntentoMarcacion intento) async {
    bool vigente() => sesionActual() == intento.sesion;
    if (!vigente()) return const ComprobacionDescartada();
    try {
      final resultado = await _comprobar(intento, vigente);
      return vigente() ? resultado : const ComprobacionDescartada();
    } on Object catch (e) {
      return vigente()
          ? ComprobacionFallida(e)
          : const ComprobacionDescartada();
    }
  }

  Future<Comprobacion> _comprobar(
    IntentoMarcacion intento,
    bool Function() vigente,
  ) async {
    final contexto = await repositorio.obtenerContexto();
    if (!vigente()) return const ComprobacionDescartada();
    final ultima = contexto.ultimaMarca;
    final anterior = intento.ultimaMarcaConocida;

    // La misma aunque cambie su estado (p. ej. pendiente → aprobada). Se
    // compara el instante UTC; el segundo de holgura solo cubre que una
    // consulta omita los milisegundos, y no confunde marcas: el servidor exige
    // un minuto entre una y otra.
    bool misma(Marcacion a, Marcacion b) =>
        a.fuente == b.fuente &&
        a.instante.difference(b.instante).abs() < const Duration(seconds: 1);
    bool esAnterior(Marcacion m) => anterior != null && misma(m, anterior);
    bool coherente(Marcacion m) =>
        !m.instante.isBefore(intento.desde.subtract(margenAnterior)) &&
        !m.instante.isAfter(intento.hasta.add(margenPosterior));
    bool candidata(Marcacion m) =>
        m.fuente == FuenteMarca.movil && !esAnterior(m) && coherente(m);

    DateTime dia(DateTime instante) =>
        Dates.dateOnly(BusinessClock.fromUtc(instante));
    // `ultimaMarca` es solo «de hoy»: si el servidor ya cambió de día no basta.
    final hoy = dia(contexto.horaServidor);
    final cruzaMedianoche = hoy.isAfter(intento.diaDeNegocio);

    if (!cruzaMedianoche) {
      if (ultima == null && anterior == null) {
        return const MarcacionSinRegistro();
      }
      if (ultima != null && ultima.fuente == FuenteMarca.movil) {
        if (candidata(ultima)) return MarcacionRecuperada(ultima);
        if (esAnterior(ultima)) return const MarcacionSinRegistro();
      }
    }

    // Última del reloj, cruce de medianoche o algo que no cuadra: historial.
    final registros = await consultarRegistros(periodoDe(intento, hoy: hoy));
    // Con páginas faltantes no encontrarla no prueba que no exista, y una
    // encontrada podría no ser la única.
    if (!registros.completo) return const HistorialIncompleto();

    final marcas = [...registros.marcas];
    if (ultima != null && !marcas.any((m) => misma(m, ultima))) {
      marcas.add(ultima);
    }
    final candidatas = marcas.where(candidata).toList();
    if (candidatas.length == 1) {
      return MarcacionRecuperada(candidatas.single);
    }
    final dudosas = marcas.any(
      (m) =>
          m.fuente == FuenteMarca.desconocida && !esAnterior(m) && coherente(m),
    );
    return candidatas.isEmpty && !dudosas
        ? const MarcacionSinRegistro()
        : const MarcacionIncierta();
  }
}
