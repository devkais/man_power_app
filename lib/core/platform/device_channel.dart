import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Códigos de error que devuelven los servicios nativos de `kais/device`.
enum DeviceErrorCode {
  /// El almacén de llaves no responde ahora (equipo bloqueado, Keystore
  /// reiniciándose…). La llave puede seguir existiendo: se conserva todo.
  keyUnavailableTemporarily,

  /// La llave dejó de ser utilizable para siempre (cambio de biometría o de
  /// bloqueo de pantalla, restauración en otro equipo).
  keyPermanentlyInvalidated,

  /// No existe una llave con ese alias.
  keyNotFound,

  /// El equipo o la versión del sistema no soporta la capacidad.
  unsupported,

  /// No se pudo preparar o pedir la prueba de integridad (sin Play Services,
  /// sin número de proyecto, App Attest no disponible…). No es un rechazo.
  integrityUnavailable,

  /// La plataforma rechazó la operación de integridad (entrada inválida).
  /// Es un fallo del cliente, no un veredicto: el servidor decide.
  integrityFailed,

  /// iOS: la llave de App Attest ya no sirve (invalidada o ya atestiguada).
  /// La identidad del celular (id y llave de firma) no se toca.
  integrityKeyInvalid,

  /// Argumentos inválidos enviados al canal.
  invalidArguments,

  /// Cualquier otro fallo nativo.
  internal,
}

/// Error nativo tipado del canal `kais/device`.
class DeviceException implements Exception {
  const DeviceException(this.code, [this.message]);

  factory DeviceException.fromPlatform(PlatformException e) => DeviceException(
    DeviceErrorCode.values.firstWhere(
      (c) => c.name == e.code,
      orElse: () => DeviceErrorCode.internal,
    ),
    e.message,
  );

  final DeviceErrorCode code;
  final String? message;

  @override
  String toString() => 'DeviceException(${code.name}: ${message ?? '-'})';
}

/// Estado de una llave de firma, según el almacén nativo.
enum KeyStatus {
  available,
  missing,
  temporarilyUnavailable,
  permanentlyInvalidated;

  static KeyStatus parse(String? value) => KeyStatus.values.firstWhere(
    (s) => s.name == value,
    orElse: () => throw DeviceException(
      DeviceErrorCode.internal,
      'Estado de llave desconocido: $value',
    ),
  );
}

/// Dónde vive la llave privada.
enum KeySecurityLevel {
  /// Android: chip de seguridad dedicado.
  strongBox,

  /// Android: entorno de ejecución de confianza.
  trustedEnvironment,

  /// iOS: Secure Enclave.
  secureEnclave,

  /// Respaldada solo por software (emuladores, equipos sin hardware).
  software,
  unknown;

  static KeySecurityLevel parse(String? value) =>
      KeySecurityLevel.values.firstWhere(
        (s) => s.name == value,
        orElse: () => KeySecurityLevel.unknown,
      );

  bool get isHardwareBacked =>
      this == strongBox || this == trustedEnvironment || this == secureEnclave;
}

/// Datos del equipo que pide el contrato.
@immutable
class DeviceInfo {
  const DeviceInfo({
    required this.name,
    required this.manufacturer,
    required this.model,
    required this.systemVersion,
  });

  factory DeviceInfo.fromMap(Map<Object?, Object?> map) {
    // Límites del contrato: nombre, fabricante y modelo 100; sistema 50.
    String text(String key, int max) {
      final value = (map[key] as String?)?.trim() ?? '';
      return value.length <= max ? value : value.substring(0, max);
    }

    return DeviceInfo(
      name: text('name', 100),
      manufacturer: text('manufacturer', 100),
      model: text('model', 100),
      systemVersion: text('systemVersion', 50),
    );
  }

  final String name;
  final String manufacturer;
  final String model;
  final String systemVersion;
}

/// Atestación inicial de App Attest (iOS).
@immutable
class AppAttestAttestation {
  const AppAttestAttestation({required this.keyId, required this.attestation});

  /// Identificador de la llave de App Attest, tal cual lo devolvió Apple.
  final String keyId;

  /// Objeto de atestación en base64 estándar.
  final String attestation;
}

/// Capacidades nativas de identidad e integridad del equipo (canal
/// `kais/device`). Es técnico y genérico: no conoce la sesión ni la Marcación.
///
/// Formatos del contrato:
/// - clave pública: base64 estándar; Android `SubjectPublicKeyInfo` DER
///   (91 bytes), iOS punto sin comprimir `04‖X‖Y` (65 bytes).
/// - firma: ECDSA P-256 con SHA-256, DER.
abstract interface class DeviceChannel {
  /// Crea la llave si no existe y devuelve su clave pública (base64).
  Future<String> getOrCreateSigningKey(String alias);

  /// Firma [data] con la llave [alias]. Devuelve la firma DER.
  Future<Uint8List> sign(String alias, Uint8List data);

  /// Borra la llave. Si no existe no hace nada.
  Future<void> deleteKey(String alias);

  /// Estado de la llave sin crearla ni usarla.
  Future<KeyStatus> keyStatus(String alias);

  /// Dónde está respaldada la llave [alias].
  Future<KeySecurityLevel> keySecurityLevel(String alias);

  Future<DeviceInfo> deviceInfo();

  /// Android: prepara el proveedor de Play Integrity (al abrir Marcación).
  /// Sin número de proyecto de Google Cloud lanza `integrityUnavailable`.
  /// En iOS no hace nada.
  Future<void> prepareIntegrity();

  /// Android: token de Play Integrity (petición estándar) ligado a
  /// [requestHash] (SHA-256 hexadecimal en minúsculas).
  Future<String> requestIntegrityToken(String requestHash);

  /// iOS: crea una llave de App Attest y devuelve su `keyId`.
  Future<String> appAttestGenerateKey();

  /// iOS: atestación de [keyId] sobre [clientDataHash] (SHA-256, 32 bytes).
  Future<Uint8List> appAttestAttest(String keyId, Uint8List clientDataHash);

  /// iOS: aserción de [keyId] sobre [clientDataHash] (SHA-256, 32 bytes).
  Future<Uint8List> appAttestAssert(String keyId, Uint8List clientDataHash);
}

/// Implementación con `MethodChannel('kais/device')`.
class PlatformDeviceChannel implements DeviceChannel {
  PlatformDeviceChannel([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel(channelName);

  static const channelName = 'kais/device';

  final MethodChannel _channel;

  Future<T> _invoke<T>(String method, [Map<String, Object?>? args]) async {
    try {
      final result = await _channel.invokeMethod<T>(method, args);
      if (result == null) {
        throw DeviceException(
          DeviceErrorCode.internal,
          'Respuesta vacía de $method',
        );
      }
      return result;
    } on PlatformException catch (e) {
      throw DeviceException.fromPlatform(e);
    } on MissingPluginException {
      throw const DeviceException(
        DeviceErrorCode.unsupported,
        'Canal kais/device no disponible en esta plataforma',
      );
    }
  }

  @override
  Future<String> getOrCreateSigningKey(String alias) async {
    final key = await _invoke<String>('getOrCreateSigningKey', {
      'alias': alias,
    });
    _validatePublicKey(key);
    return key;
  }

  @override
  Future<Uint8List> sign(String alias, Uint8List data) async {
    final signature = await _invoke<Uint8List>('sign', {
      'alias': alias,
      'data': data,
    });
    if (!isEcdsaSignatureFormat(signature)) {
      throw const DeviceException(
        DeviceErrorCode.internal,
        'Formato de firma inesperado',
      );
    }
    return signature;
  }

  @override
  Future<void> deleteKey(String alias) async {
    try {
      await _channel.invokeMethod<void>('deleteKey', {'alias': alias});
    } on PlatformException catch (e) {
      throw DeviceException.fromPlatform(e);
    } on MissingPluginException {
      throw const DeviceException(DeviceErrorCode.unsupported);
    }
  }

  @override
  Future<KeyStatus> keyStatus(String alias) async =>
      KeyStatus.parse(await _invoke<String>('keyStatus', {'alias': alias}));

  @override
  Future<KeySecurityLevel> keySecurityLevel(String alias) async =>
      KeySecurityLevel.parse(
        await _invoke<String>('keySecurityLevel', {'alias': alias}),
      );

  @override
  Future<DeviceInfo> deviceInfo() async =>
      DeviceInfo.fromMap(await _invoke<Map<Object?, Object?>>('deviceInfo'));

  @override
  Future<void> prepareIntegrity() async {
    try {
      await _channel.invokeMethod<void>('prepareIntegrity');
    } on PlatformException catch (e) {
      throw DeviceException.fromPlatform(e);
    } on MissingPluginException {
      throw const DeviceException(DeviceErrorCode.unsupported);
    }
  }

  @override
  Future<String> requestIntegrityToken(String requestHash) =>
      _invoke<String>('requestIntegrityToken', {'requestHash': requestHash});

  @override
  Future<String> appAttestGenerateKey() =>
      _invoke<String>('appAttestGenerateKey');

  @override
  Future<Uint8List> appAttestAttest(String keyId, Uint8List clientDataHash) =>
      _invoke<Uint8List>('appAttestAttest', {
        'keyId': keyId,
        'clientDataHash': clientDataHash,
      });

  @override
  Future<Uint8List> appAttestAssert(String keyId, Uint8List clientDataHash) =>
      _invoke<Uint8List>('appAttestAssert', {
        'keyId': keyId,
        'clientDataHash': clientDataHash,
      });
}

/// Cabecera DER de `SubjectPublicKeyInfo` para EC P-256 (`id-ecPublicKey` +
/// `secp256r1`) seguida del inicio del BIT STRING. Es la que muestra el
/// ejemplo del contrato (`MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE…`).
const _spkiP256Header = [
  0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, //
  0x01, 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07, 0x03,
  0x42, 0x00,
];

/// Comprueba que [publicKey] sea una clave P-256 en uno de los dos formatos
/// del contrato (máx. 500 caracteres en base64): Android SPKI DER (91 bytes)
/// o iOS punto sin comprimir `04‖X‖Y` (65 bytes).
@visibleForTesting
void validatePublicKeyFormat(String publicKey) => _validatePublicKey(publicKey);

void _validatePublicKey(String publicKey) {
  final Uint8List bytes;
  try {
    bytes = base64Decode(publicKey);
  } on FormatException {
    throw const DeviceException(
      DeviceErrorCode.internal,
      'Clave pública no es base64',
    );
  }
  bool uncompressedPoint(int offset) =>
      bytes.length == offset + 65 && bytes[offset] == 0x04;
  final spki =
      bytes.length == 91 &&
      Iterable<int>.generate(_spkiP256Header.length)
          .every((i) => bytes[i] == _spkiP256Header[i]) &&
      uncompressedPoint(_spkiP256Header.length);
  final raw = uncompressedPoint(0);
  if ((!spki && !raw) || publicKey.length > 500) {
    throw const DeviceException(
      DeviceErrorCode.internal,
      'Formato de clave pública inesperado',
    );
  }
}

/// `true` si [signature] es una firma ECDSA P-256 en un formato que acepta el
/// contrato: DER (`SEQUENCE { INTEGER r, INTEGER s }`, lo que devuelven
/// `SHA256withECDSA` y `.ecdsaSignatureMessageX962SHA256`) o crudo `r‖s` de
/// 64 bytes. Solo revisa la forma; la validez la decide el servidor.
@visibleForTesting
bool isEcdsaSignatureFormat(Uint8List signature) {
  if (signature.length == 64) return true;
  // DER: 30 len 02 lenR R 02 lenS S, con R y S de 1 a 33 bytes.
  if (signature.length < 8 || signature.length > 72) return false;
  if (signature[0] != 0x30 || signature[1] != signature.length - 2) {
    return false;
  }
  var i = 2;
  for (var n = 0; n < 2; n++) {
    if (i + 2 > signature.length || signature[i] != 0x02) return false;
    final len = signature[i + 1];
    if (len < 1 || len > 33) return false;
    i += 2 + len;
  }
  return i == signature.length;
}
