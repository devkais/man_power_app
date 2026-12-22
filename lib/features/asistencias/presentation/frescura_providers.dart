import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/network/network_providers.dart';
import '../../../core/utils/business_clock.dart';
import '../domain/asistencias_repository.dart';
import '../domain/registros_periodo.dart';

/// Al volver a Asistencias, una consulta correcta sirve durante este tiempo.
const vigenciaConsultaAsistencias = Duration(seconds: 60);

/// Cuándo respondió por última vez cada consulta de asistencia de la sesión.
/// Único lugar que decide si una consulta está vencida y que hace cumplir la
/// espera de un 429, venga de donde venga la recarga.
class FrescuraConsultas {
  final _correctas = <Object, DateTime>{};
  final _esperas = <Object, _Espera>{};

  /// Ejecuta [pedir] y anota el resultado. Durante la espera de un 429 no sale
  /// a la red: repite lo último, sea el error o los registros parciales.
  Future<T> consultar<T>(Object clave, Future<T> Function() pedir) async {
    if (enEspera(clave)) return _esperas[clave]!.repetir() as T;
    // Se quita aquí y no al responder: una respuesta anterior que llegue tarde
    // no debe anular la espera que pidió otra más nueva.
    _esperas.remove(clave);
    try {
      final respuesta = await pedir();
      if (respuesta is RegistrosPeriodo && !respuesta.completo) {
        _correctas.remove(clave);
        if (respuesta.esperaPedida case final espera?) {
          _esperar(clave, espera, () => respuesta);
        }
      } else {
        _correctas[clave] = BusinessClock.nowUtc();
      }
      return respuesta;
    } on Object catch (e) {
      _correctas.remove(clave);
      if (e is ApiException && e.statusCode == 429) {
        _esperar(clave, e.retryAfter ?? esperaSinIndicar, () => throw e);
      }
      rethrow;
    }
  }

  void _esperar(Object clave, Duration espera, Object? Function() repetir) =>
      _esperas[clave] = (
        desde: BusinessClock.deviceNowUtc(),
        duracion: espera,
        repetir: repetir,
      );

  /// Si conviene repetirla: falló, llegó incompleta o pasó la vigencia. Un
  /// salto del reloj hacia atrás también la da por vencida.
  bool vencida(Object clave) {
    if (enEspera(clave)) return false;
    final ultima = _correctas[clave];
    if (ultima == null) return true;
    final edad = BusinessClock.nowUtc().difference(ultima);
    return edad.isNegative || edad >= vigenciaConsultaAsistencias;
  }

  /// Si lo último que se obtuvo fue un error o un resultado incompleto.
  bool fallida(Object clave) => !_correctas.containsKey(clave);

  /// Si aún corre la espera de un 429. Se mide con el reloj del teléfono sin
  /// corregir: cada respuesta puede ajustar la hora de negocio y eso alargaría
  /// o acortaría la espera. Si la persona atrasa el teléfono, se da por
  /// cumplida.
  bool enEspera(Object clave) {
    final espera = _esperas[clave];
    if (espera == null) return false;
    final pasado = BusinessClock.deviceNowUtc().difference(espera.desde);
    return !pasado.isNegative && pasado < espera.duracion;
  }
}

typedef _Espera = ({
  DateTime desde,
  Duration duracion,
  Object? Function() repetir,
});

/// Se descarta con la sesión: otra cuenta empieza de cero.
final frescuraConsultasProvider = Provider<FrescuraConsultas>((ref) {
  ref.watch(sesionIdProvider);
  return FrescuraConsultas();
});
