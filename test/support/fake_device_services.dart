import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/misc.dart';
import 'package:man_power_app/features/marcacion_movil/domain/resultado_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/servicios_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/ubicacion_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/presentation/marcacion_providers.dart';

/// Sustituye GPS, biometría, firma e integridad en las pruebas de la pantalla
/// Marcar. Por defecto: en Sucursal Centro, con permiso y todo disponible.
class FakeDeviceServices
    implements
        ServicioUbicacion,
        ServicioBiometria,
        ServicioFirma,
        ServicioIntegridad {
  double latitud = -17.7833;
  double longitud = -63.1821;
  double precision = 10;

  /// Si no es `null`, no se puede leer la ubicación por esta causa.
  CausaUbicacion? bloqueo;

  /// Lo que queda tras el diálogo del permiso ([bloqueo] pasa a valer esto).
  CausaUbicacion? respuestaPermiso;

  /// Retiene la respuesta del diálogo del permiso.
  Completer<void>? esperaPermiso;

  /// Veces que se mostró el diálogo del permiso.
  int dialogosPermiso = 0;

  /// Sin señal: el GPS se enciende pero no entrega posiciones.
  bool sinSenal = false;

  /// Antigüedad de las posiciones en vivo (para que el envío pida otra).
  Duration edadEnVivo = Duration.zero;

  /// Retiene la posición nueva que pide el envío.
  Completer<void>? esperaPosicion;

  /// Escuchas activas de `observar`: con el GPS apagado es 0.
  int escuchas = 0;

  /// Veces que se encendió el GPS.
  int encendidos = 0;
  int posicionesPedidas = 0;
  final _abiertas = <StreamController<UbicacionMarcacion>>{};

  ResultadoBiometria biometriaDa = ResultadoBiometria.verificada;
  Completer<void>? esperaBiometria;
  int biometrias = 0;

  Completer<void>? esperaFirma;
  final firmadas = <String>[];
  int preparaciones = 0;

  /// `simulado-ok` para que el backend falso dé la marca por válida.
  String? tokenIntegridad = 'simulado-ok';

  final ajustesAbiertos = <CausaUbicacion>[];

  UbicacionMarcacion posicion([Duration edad = Duration.zero]) =>
      UbicacionMarcacion(
        latitud: latitud,
        longitud: longitud,
        precisionMetros: precision,
        recibidaEn: const RelojDeNegocio().momento(),
        edadAlRecibir: edad,
        simulada: false,
      );

  /// Entrega la posición actual a quien esté escuchando.
  void emitir() {
    for (final c in [..._abiertas]) {
      c.add(posicion(edadEnVivo));
    }
  }

  /// El sistema deja de entregar posiciones por [causa].
  void fallar(CausaUbicacion causa) {
    bloqueo = causa;
    for (final c in [..._abiertas]) {
      c.addError(UbicacionNoDisponible(causa));
    }
  }

  @override
  Future<CausaUbicacion?> estadoPermiso() async => bloqueo;

  @override
  Future<CausaUbicacion?> pedirPermiso() async {
    dialogosPermiso++;
    await esperaPermiso?.future;
    return bloqueo = respuestaPermiso;
  }

  @override
  Stream<UbicacionMarcacion> observar() {
    late final StreamController<UbicacionMarcacion> salida;
    salida = StreamController<UbicacionMarcacion>(
      onListen: () {
        if (bloqueo case final causa?) {
          salida.addError(UbicacionNoDisponible(causa));
          return;
        }
        escuchas++;
        encendidos++;
        _abiertas.add(salida);
        if (!sinSenal) salida.add(posicion(edadEnVivo));
      },
      onCancel: () {
        if (_abiertas.remove(salida)) escuchas--;
      },
    );
    return salida.stream;
  }

  @override
  Future<UbicacionMarcacion> obtenerPosicion() async {
    posicionesPedidas++;
    await esperaPosicion?.future;
    if (bloqueo case final causa?) throw UbicacionNoDisponible(causa);
    return posicion();
  }

  Future<bool> abrirAjustes(CausaUbicacion causa) async {
    ajustesAbiertos.add(causa);
    return true;
  }

  @override
  Future<ResultadoBiometria> verificar() async {
    biometrias++;
    await esperaBiometria?.future;
    return biometriaDa;
  }

  @override
  Future<String> installationId() async =>
      '1b4e28ba-2fa1-4d3b-a3f5-000000000001';

  @override
  Future<String> firmar(String cadena) async {
    await esperaFirma?.future;
    firmadas.add(cadena);
    return firmaDe(cadena);
  }

  /// La firma simulada identifica lo firmado: el backend falso puede comprobar
  /// que es la misma cadena que se envía (`FakeMarcacion.firmaValida`).
  static String firmaDe(String cadena) => base64Encode(utf8.encode(cadena));

  @override
  Future<void> preparar() async => preparaciones++;

  @override
  Future<String?> token(String cadenaFirmada) async => tokenIntegridad;

  /// Los providers del equipo apuntando a este doble.
  List<Override> get overrides => [
    servicioUbicacionProvider.overrideWithValue(this),
    abrirAjustesUbicacionProvider.overrideWithValue(abrirAjustes),
    servicioBiometriaProvider.overrideWithValue(this),
    servicioFirmaProvider.overrideWithValue(this),
    servicioIntegridadProvider.overrideWithValue(this),
  ];
}
