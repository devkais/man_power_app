import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../storage/installation_storage.dart';
import 'device_channel.dart';

/// Cómo se obtiene la prueba de integridad.
enum IntegrityMode {
  /// Play Integrity (Android) o App Attest (iOS). Es el valor por defecto.
  real,

  /// Envía `simulado-ok` sin consultar a Google ni a Apple. Solo para un
  /// servidor de pruebas con `INTEGRIDAD_MODO=simulado`.
  simulated,
}

/// El entorno y la simulación elegidos no pueden combinarse.
class IntegrityConfigException implements Exception {
  const IntegrityConfigException(this.message);

  final String message;

  @override
  String toString() => 'IntegrityConfigException: $message';
}

/// Configuración de la integridad, resuelta al compilar.
///
/// La integridad simulada exige TODO lo siguiente; si falta algo, la
/// configuración es un error ([IntegrityConfigException]):
/// - `--dart-define=INTEGRITY_SIMULATED=true` (opción explícita),
/// - `--dart-define=APP_ENVIRONMENT=pruebas` (entorno autorizado),
/// - una compilación de depuración (nunca `release` ni `profile`),
/// - `--dart-define=INTEGRITY_SIMULATED_HOST=<host>` igual al host de
///   `API_BASE_URL`: el servidor de pruebas se nombra a propósito, así un
///   `.env` del servidor operativo olvidado no se convierte en simulado.
///
/// Sin esas opciones se usa la integración real.
@immutable
class IntegrityConfig {
  const IntegrityConfig._(this.mode);

  /// Integración real (predeterminada).
  static const real = IntegrityConfig._(IntegrityMode.real);

  /// Token que el servidor de pruebas acepta como integridad correcta.
  static const simulatedToken = 'simulado-ok';

  /// Único entorno que autoriza la simulación.
  static const authorizedEnvironment = 'pruebas';

  factory IntegrityConfig.resolve({
    bool simulated = false,
    String environment = '',
    bool isProductionBuild = false,
    String apiBaseUrl = '',
    String simulatedHost = '',
  }) {
    if (!simulated) return real;
    if (isProductionBuild) {
      throw const IntegrityConfigException(
        'La integridad simulada solo existe en compilaciones de depuración.',
      );
    }
    if (environment.trim().toLowerCase() != authorizedEnvironment) {
      throw IntegrityConfigException(
        'La integridad simulada exige APP_ENVIRONMENT=$authorizedEnvironment '
        '(recibido: "${environment.isEmpty ? 'sin definir' : environment}").',
      );
    }
    final uri = Uri.tryParse(apiBaseUrl.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw const IntegrityConfigException(
        'La integridad simulada exige API_BASE_URL del servidor de pruebas.',
      );
    }
    final host = simulatedHost.trim().toLowerCase();
    if (host.isEmpty || host != uri.host.toLowerCase()) {
      throw IntegrityConfigException(
        'La integridad simulada exige INTEGRITY_SIMULATED_HOST igual al host '
        'de API_BASE_URL (${uri.host}).',
      );
    }
    return const IntegrityConfig._(IntegrityMode.simulated);
  }

  /// Lee `INTEGRITY_SIMULATED`, `APP_ENVIRONMENT` e
  /// `INTEGRITY_SIMULATED_HOST` de `--dart-define`.
  factory IntegrityConfig.fromEnvironment({String apiBaseUrl = ''}) =>
      IntegrityConfig.resolve(
        simulated: const bool.fromEnvironment('INTEGRITY_SIMULATED'),
        environment: const String.fromEnvironment('APP_ENVIRONMENT'),
        isProductionBuild: !kDebugMode,
        apiBaseUrl: apiBaseUrl,
        simulatedHost: const String.fromEnvironment('INTEGRITY_SIMULATED_HOST'),
      );

  final IntegrityMode mode;

  bool get isSimulated => mode == IntegrityMode.simulated;
}

/// Pruebas de integridad del equipo: `atestacionIntegridad` del login y
/// `tokenIntegridad` de la marcación. Este último ([prepare] y [tokenFor]) está
/// en pausa: las marcas no lo envían (README → 8.4).
///
/// Un fallo de integridad en el cliente nunca es un veredicto: sin token el
/// servidor deja la marca `PENDIENTE` (`INTEGRIDAD_NO_DISPONIBLE`) y sin
/// atestación el login sigue. Por eso los códigos de integridad devuelven
/// `null`; solo los errores de programación (`internal`, `invalidArguments`)
/// se propagan.
class DeviceIntegrity {
  DeviceIntegrity({
    required this._channel,
    required this._storage,
    required this._config,
    required this._platform,
  });

  final DeviceChannel _channel;
  final InstallationStorage _storage;
  final IntegrityConfig _config;
  final TargetPlatform _platform;

  static bool _isProgrammingError(DeviceException e) =>
      e.code == DeviceErrorCode.internal ||
      e.code == DeviceErrorCode.invalidArguments;

  /// Android: prepara Play Integrity (al abrir Marcación). En iOS o en modo
  /// simulado no hace nada. Si no se puede preparar no falla: el token se
  /// pedirá igual y, sin él, la marca queda pendiente.
  Future<void> prepare() async {
    if (_config.isSimulated || _platform != TargetPlatform.android) return;
    try {
      await _channel.prepareIntegrity();
    } on DeviceException catch (e) {
      if (_isProgrammingError(e)) rethrow;
    }
  }

  /// `tokenIntegridad` para la cadena firmada `nonce|lat|lng|fechaHora`.
  /// Android: Play Integrity con `requestHash` = SHA-256 hexadecimal en
  /// minúsculas. iOS: aserción de App Attest sobre el SHA-256 (base64).
  Future<String?> tokenFor(String signedString) async {
    if (_config.isSimulated) return IntegrityConfig.simulatedToken;
    final digest = sha256.convert(utf8.encode(signedString));
    try {
      switch (_platform) {
        case TargetPlatform.android:
          return await _channel.requestIntegrityToken(digest.toString());
        case TargetPlatform.iOS:
          // Sin atestación guardada el servidor no podría verificar nada.
          final record = await _readAppAttest();
          if (record?.attestation == null) return null;
          // Si Apple da por inválida una llave ya atestiguada NO se cambia:
          // el servidor valida la atestación una sola vez por celular, y una
          // aserción de otra llave sería `INTEGRIDAD_FALLIDA` (rechazada).
          // Sin token la marca queda `PENDIENTE`, que RRHH puede aprobar.
          final assertion = await _channel.appAttestAssert(
            record!.keyId,
            Uint8List.fromList(digest.bytes),
          );
          return base64Encode(assertion);
        default:
          return null;
      }
    } on DeviceException catch (e) {
      if (_isProgrammingError(e)) rethrow;
      return null;
    }
  }

  /// `atestacionIntegridad` del login (solo iOS; `null` en Android).
  /// La llave de App Attest se crea una vez por identidad y su atestación se
  /// conserva: Apple solo permite atestiguar cada llave una vez, y el
  /// contrato admite reenviar la misma en cada login. Si Apple rechaza una
  /// llave cuya atestación nunca se guardó ni se envió (p. ej. la app se cerró
  /// justo después de atestiguarla) se crea otra, una sola vez.
  Future<AppAttestAttestation?> loginAttestation(
    InstallationIdentity identity,
  ) async {
    if (_platform != TargetPlatform.iOS) return null;
    if (_config.isSimulated) {
      return AppAttestAttestation(
        keyId: 'simulado',
        attestation: base64Encode(utf8.encode(IntegrityConfig.simulatedToken)),
      );
    }
    try {
      try {
        return await _attest(identity);
      } on DeviceException catch (e) {
        if (e.code != DeviceErrorCode.integrityKeyInvalid) rethrow;
        await _clearAppAttest();
        return await _attest(identity);
      }
    } on DeviceException catch (e) {
      if (_isProgrammingError(e)) rethrow;
      return null;
    }
  }

  Future<AppAttestAttestation?> _attest(InstallationIdentity identity) async {
    var record = await _readAppAttest();
    if (record == null) {
      record = AppAttestRecord(keyId: await _channel.appAttestGenerateKey());
      await _writeAppAttest(record);
    }
    final saved = record.attestation;
    if (saved != null) {
      return AppAttestAttestation(keyId: record.keyId, attestation: saved);
    }
    // clientDataHash = SHA-256 de "installationId|clavePublica" (la misma
    // clavePublica en base64 que va en el login).
    final hash = sha256.convert(
      utf8.encode('${identity.installationId}|${identity.publicKey}'),
    );
    final attestation = base64Encode(
      await _channel.appAttestAttest(
        record.keyId,
        Uint8List.fromList(hash.bytes),
      ),
    );
    // Se guarda antes de devolverla: una atestación enviada pero no guardada
    // dejaría al servidor con una llave que la app ya no reconoce.
    await _writeAppAttest(
      AppAttestRecord(keyId: record.keyId, attestation: attestation),
    );
    return AppAttestAttestation(keyId: record.keyId, attestation: attestation);
  }

  /// Un almacén ilegible equivale a "sin App Attest": la integridad queda no
  /// disponible, sin romper el login ni la marca.
  Future<AppAttestRecord?> _readAppAttest() async {
    try {
      return await _storage.readAppAttest();
    } on Object {
      throw const DeviceException(DeviceErrorCode.integrityUnavailable);
    }
  }

  Future<void> _writeAppAttest(AppAttestRecord record) async {
    try {
      await _storage.writeAppAttest(record);
    } on Object {
      throw const DeviceException(DeviceErrorCode.integrityUnavailable);
    }
  }

  Future<void> _clearAppAttest() async {
    try {
      await _storage.clearAppAttest();
    } on Object {
      // Si no se pudo borrar, el próximo intento volverá a detectarlo.
    }
  }
}
