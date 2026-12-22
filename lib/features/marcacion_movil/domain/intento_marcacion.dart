import 'package:flutter/foundation.dart';

import '../../../core/utils/business_clock.dart';
import '../../../core/utils/dates.dart';
import '../../asistencias/public/domain.dart' show Marcacion;
import 'ubicacion_marcacion.dart';

/// Datos de un envío, preparados **una sola vez**: lo que se firma y lo que
/// se envía salen de aquí y no pueden diferir. Otro desafío es otro envío y
/// exige preparar otra petición.
@immutable
class PeticionMarcacion {
  const PeticionMarcacion._({
    required this.nonce,
    required this.installationId,
    required this.latitudTexto,
    required this.longitudTexto,
    required this.precisionMetros,
    required this.fechaHoraTelefono,
    required this.ubicacionSimulada,
    required this.verificacionBiometrica,
  });

  /// [fechaHoraDispositivo] es la hora REAL del teléfono, sin corregir: el
  /// servidor la usa para detectar relojes desfasados.
  factory PeticionMarcacion.preparar({
    required String nonce,
    required String installationId,
    required UbicacionMarcacion ubicacion,
    required DateTime fechaHoraDispositivo,
    required bool biometriaVerificada,
  }) => PeticionMarcacion._(
    nonce: nonce,
    installationId: installationId,
    latitudTexto: coordenadaCanonica(ubicacion.latitud),
    longitudTexto: coordenadaCanonica(ubicacion.longitud),
    precisionMetros: ubicacion.precisionMetros,
    fechaHoraTelefono: _isoUtc(fechaHoraDispositivo),
    ubicacionSimulada: ubicacion.simulada,
    verificacionBiometrica: biometriaVerificada ? 'LOCAL' : 'NINGUNA',
  );

  /// Exactamente 6 decimales y punto decimal en cualquier idioma
  /// (`toStringAsFixed` no depende del `Locale`). Sin `-0.000000`, que el
  /// servidor reescribiría como `0.000000` y rompería la firma.
  static String coordenadaCanonica(double valor) {
    final texto = valor.toStringAsFixed(6);
    return double.parse(texto) == 0 ? '0.000000' : texto;
  }

  /// `AAAA-MM-DDTHH:mm:ssZ`, como el ejemplo del contrato.
  static String _isoUtc(DateTime instante) {
    final u = instante.toUtc();
    String dos(int n) => n.toString().padLeft(2, '0');
    return '${u.year.toString().padLeft(4, '0')}-${dos(u.month)}-${dos(u.day)}'
        'T${dos(u.hour)}:${dos(u.minute)}:${dos(u.second)}Z';
  }

  final String nonce;
  final String installationId;

  /// Coordenadas ya redondeadas, tal como se firman.
  final String latitudTexto;
  final String longitudTexto;

  /// Tal como la informa el sistema: no forma parte de lo firmado.
  final double precisionMetros;
  final String fechaHoraTelefono;
  final bool ubicacionSimulada;
  final String verificacionBiometrica;

  /// Cadena UTF-8 que se firma: `nonce|latitud|longitud|fechaHoraTelefono`.
  /// También es la base de la prueba de integridad.
  String get cadenaCanonica =>
      '$nonce|$latitudTexto|$longitudTexto|$fechaHoraTelefono';
}

/// Cuerpo de `POST /movil/marcaciones`: la petición firmada.
@immutable
class SolicitudMarcacion {
  const SolicitudMarcacion({
    required this.peticion,
    required this.firma,
    this.tokenIntegridad,
  });

  final PeticionMarcacion peticion;

  /// Firma DER en base64 estándar.
  final String firma;

  /// Android: token de Play Integrity; iOS: aserción de App Attest. Sin él la
  /// marca queda pendiente.
  final String? tokenIntegridad;

  /// Solo los campos del contrato (el servidor rechaza los desconocidos). Las
  /// coordenadas se leen del texto firmado: el número enviado, escrito con 6
  /// decimales, es ese mismo texto.
  Map<String, Object> toJson() => {
    'nonce': peticion.nonce,
    'installationId': peticion.installationId,
    'latitud': double.parse(peticion.latitudTexto),
    'longitud': double.parse(peticion.longitudTexto),
    'precisionMetros': peticion.precisionMetros,
    'fechaHoraTelefono': peticion.fechaHoraTelefono,
    'ubicacionSimulada': peticion.ubicacionSimulada,
    if (tokenIntegridad case final token? when token.isNotEmpty)
      'tokenIntegridad': token,
    'verificacionBiometrica': peticion.verificacionBiometrica,
    'firma': firma,
  };
}

/// Referencia mínima de un envío sin respuesta, para comprobarlo después.
/// Vive solo en memoria y **no** guarda coordenadas, firma, token ni desafío.
@immutable
class IntentoMarcacion {
  const IntentoMarcacion({
    required this.sesion,
    required this.referenciaServidor,
    required this.duracion,
    this.ultimaMarcaConocida,
  });

  /// Identificador de la sesión que envió la marca.
  final Object sesion;

  /// `horaServidor` del contexto consultado justo antes de enviar.
  final DateTime referenciaServidor;

  /// Tiempo desde que se pidió la referencia hasta perder la respuesta. Es
  /// una duración medida en el teléfono: que su hora esté desfasada no influye.
  final Duration duracion;

  /// Última marca que existía antes de enviar.
  final Marcacion? ultimaMarcaConocida;

  /// Día de Bolivia en que se intentó.
  DateTime get diaDeNegocio =>
      Dates.dateOnly(BusinessClock.fromUtc(referenciaServidor));

  /// Intervalo en que pudo registrarse, en la hora **del servidor** (la misma
  /// de `fechaMarcacion`).
  DateTime get desde => referenciaServidor;
  DateTime get hasta => referenciaServidor.add(duracion);
}
