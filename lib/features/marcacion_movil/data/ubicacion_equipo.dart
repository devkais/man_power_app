import 'dart:async';

import 'package:flutter/services.dart';

import '../domain/resultado_marcacion.dart';
import '../domain/servicios_marcacion.dart';
import '../domain/ubicacion_marcacion.dart';

/// Ubicación precisa del teléfono mediante el servicio nativo propio
/// (`kais/ubicacion`: `LocationChannel` en Kotlin y Swift).
///
/// No se usa un plugin porque en Android solo entregan la hora del GPS de cada
/// posición, y la antigüedad debe medirse con un único reloj
/// (`elapsedRealtimeNanos`).
///
/// El GPS está encendido solo mientras alguien escuche [observar] o haya un
/// [obtenerPosicion] en curso; ambos comparten una sola escucha nativa. Solo
/// hay permiso «mientras se usa»: nada en segundo plano.
class UbicacionEquipo implements ServicioUbicacion {
  UbicacionEquipo({
    this._metodos = const MethodChannel(canalMetodos),
    this._eventos = const EventChannel(canalPosiciones),
    this._reloj = const RelojDeNegocio(),
    this.limite = const Duration(seconds: 15),
    this.esperaPrecision = const Duration(seconds: 4),
  });

  static const canalMetodos = 'kais/ubicacion';
  static const canalPosiciones = 'kais/ubicacion/posiciones';

  /// Una lectura más antigua no cuenta como «posición nueva».
  static const edadMaximaNueva = Duration(seconds: 10);

  /// Con esta precisión ya no se espera una mejor.
  static const precisionSuficienteMetros = 20.0;

  /// Cuánto se prefiere una posición precisa a otra peor que llega después
  /// (el GPS y la red se intercalan).
  static const _vigenciaMejor = Duration(seconds: 5);

  final MethodChannel _metodos;
  final EventChannel _eventos;
  final RelojMarcacion _reloj;

  /// Tiempo máximo de [obtenerPosicion].
  final Duration limite;

  /// Cuánto se espera a que mejore la precisión desde la primera posición.
  final Duration esperaPrecision;

  StreamSubscription<dynamic>? _nativa;
  UbicacionMarcacion? _ultima;

  late final _posiciones = StreamController<UbicacionMarcacion>.broadcast(
    onListen: _encender,
    onCancel: _apagar,
  );

  @override
  Future<CausaUbicacion?> estadoPermiso() => _permiso('estadoPermiso');

  @override
  Future<CausaUbicacion?> pedirPermiso() => _permiso('pedirPermiso');

  Future<CausaUbicacion?> _permiso(String metodo) async {
    try {
      final estado = await _metodos.invokeMethod<String>(metodo);
      return estado == 'ok' ? null : _causa(estado);
    } on PlatformException {
      return CausaUbicacion.sinPosicion;
    } on MissingPluginException {
      return CausaUbicacion.sinPosicion;
    }
  }

  /// Si falta algo, el lado nativo responde con el error y no enciende el GPS.
  @override
  Stream<UbicacionMarcacion> observar() => _posiciones.stream;

  @override
  Future<UbicacionMarcacion> obtenerPosicion() async {
    if (await estadoPermiso() case final causa?) {
      throw UbicacionNoDisponible(causa);
    }
    final respuesta = Completer<UbicacionMarcacion>();
    UbicacionMarcacion? mejor;
    var antigua = false;
    Timer? afinado;

    void terminar() {
      if (respuesta.isCompleted) return;
      if (mejor case final posicion?) {
        respuesta.complete(posicion);
      } else {
        respuesta.completeError(
          UbicacionNoDisponible(
            CausaUbicacion.sinPosicion,
            problemas: [if (antigua) ProblemaUbicacion.antigua],
          ),
        );
      }
    }

    final maximo = Timer(limite, terminar);
    final escucha = _posiciones.stream.listen(
      (posicion) {
        if (posicion.edadAlRecibir.abs() > edadMaximaNueva) {
          antigua = true;
          return;
        }
        if (mejor == null || _precision(posicion) < _precision(mejor!)) {
          mejor = posicion;
        }
        if (_precision(posicion) <= precisionSuficienteMetros) {
          terminar();
        } else {
          afinado ??= Timer(esperaPrecision, terminar);
        }
      },
      onError: (Object error) {
        if (!respuesta.isCompleted) respuesta.completeError(error);
      },
    );
    try {
      return await respuesta.future;
    } finally {
      maximo.cancel();
      afinado?.cancel();
      await escucha.cancel();
    }
  }

  /// Abre los ajustes donde se resuelve [causa]: los de ubicación del sistema
  /// si está apagada (solo Android; iOS no lo permite) o los de la app.
  /// `false` si no se pudieron abrir.
  Future<bool> abrirAjustes(CausaUbicacion causa) async {
    try {
      return await _metodos.invokeMethod<bool>('abrirAjustes', {
            'destino': causa == CausaUbicacion.gpsApagado ? 'ubicacion' : 'app',
          }) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Los códigos nativos son los nombres de [CausaUbicacion].
  static CausaUbicacion _causa(String? codigo) =>
      CausaUbicacion.values.firstWhere(
        (c) => c.name == codigo,
        orElse: () => CausaUbicacion.sinPosicion,
      );

  void _encender() {
    _nativa = _eventos.receiveBroadcastStream().listen(
      _alRecibir,
      onError: (Object error) => _posiciones.addError(
        UbicacionNoDisponible(
          _causa(error is PlatformException ? error.code : null),
        ),
      ),
    );
  }

  Future<void> _apagar() async {
    final nativa = _nativa;
    _nativa = null;
    _ultima = null;
    await nativa?.cancel();
  }

  void _alRecibir(Object? evento) {
    // Sin algún dato (incluido si es simulada) la lectura no sirve: nunca se
    // rellena con un valor supuesto.
    if (evento case {
      'latitud': final num latitud,
      'longitud': final num longitud,
      'precisionMetros': final num precision,
      'edadMs': final num edad,
      'simulada': final bool simulada,
    }) {
      final posicion = UbicacionMarcacion(
        latitud: latitud.toDouble(),
        longitud: longitud.toDouble(),
        precisionMetros: precision.toDouble(),
        recibidaEn: _reloj.momento(),
        edadAlRecibir: Duration(milliseconds: edad.toInt()),
        simulada: simulada,
      );
      final ultima = _ultima;
      // Una peor no tapa a una reciente, salvo que sea simulada: eso se avisa.
      if (ultima != null &&
          !simulada &&
          _precision(posicion) > _precision(ultima) * 2 &&
          ultima.edad(posicion.recibidaEn) < _vigenciaMejor) {
        return;
      }
      _ultima = posicion;
      _posiciones.add(posicion);
    }
  }

  /// Para comparar: una precisión desconocida (negativa) es la peor.
  static double _precision(UbicacionMarcacion p) =>
      p.precisionMetros >= 0 ? p.precisionMetros : double.infinity;
}
