import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../platform/device_channel.dart';

/// Alias de la llave de firma del equipo en el almacén nativo.
const installationKeyAlias = 'kais.installation.signing';

/// Identidad de esta instalación: el UUID v4 que ve el servidor y la clave
/// pública de la llave que lo acompaña. Siempre forman una pareja coherente.
@immutable
class InstallationIdentity {
  const InstallationIdentity({
    required this.installationId,
    required this.publicKey,
    required this.securityLevel,
  });

  final String installationId;

  /// Base64 estándar, en el formato del contrato (`clavePublica`).
  final String publicKey;
  final KeySecurityLevel securityLevel;
}

/// Atestación de App Attest guardada (iOS). Apple solo permite atestiguar una
/// llave una vez: se conserva y se reenvía tal cual en logins posteriores.
@immutable
class AppAttestRecord {
  const AppAttestRecord({required this.keyId, this.attestation});

  final String keyId;

  /// `null` mientras la llave existe pero aún no se atestiguó.
  final String? attestation;
}

enum InstallationFailure {
  /// El almacén no responde ahora. Nada se tocó: se puede reintentar.
  temporarilyUnavailable,

  /// No se pudo saber qué hay guardado. No se regenera nada automáticamente.
  indeterminate,

  /// La plataforma no puede guardar una identidad válida.
  unsupported,
}

class InstallationException implements Exception {
  const InstallationException(this.failure, [this.cause]);

  final InstallationFailure failure;
  final Object? cause;

  @override
  String toString() => 'InstallationException(${failure.name}: $cause)';
}

/// Valores pequeños en almacenamiento seguro (Keychain / Keystore).
/// [read] devuelve `null` solo cuando se confirma que no hay valor; cualquier
/// problema de lectura lanza.
abstract interface class InstallationValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Almacenamiento seguro propio de la identidad, separado del token:
/// - Android: espacio de nombres aparte y `resetOnError: false`. Con el valor
///   por defecto, un fallo al descifrar (aunque sea pasajero) borra los datos
///   y devuelve `null`, y eso se confundiría con "id ausente confirmado" y
///   regeneraría la identidad. Así el fallo llega como error (indeterminado).
///   El espacio aparte evita además que el borrado de recuperación del token
///   arrastre el id.
/// - iOS: `first_unlock_this_device`: legible con el equipo bloqueado tras el
///   primer desbloqueo y sin viajar a otro iPhone en copias de seguridad.
class SecureInstallationValueStore implements InstallationValueStore {
  SecureInstallationValueStore([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(
              resetOnError: false,
              storageNamespace: 'kais_installation',
            ),
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
          );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Almacenamiento en memoria (pruebas).
class MemoryInstallationValueStore implements InstallationValueStore {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// Marca local que desaparece al desinstalar la app. En iOS el Keychain
/// sobrevive a la reinstalación: sin marca, el id guardado es de una
/// instalación anterior y la identidad debe ser nueva.
abstract interface class InstallationMarkerStore {
  /// `null` si no hay marca (lanza si no se pudo leer).
  Future<String?> read();
  Future<void> write(String installationId);
  Future<void> clear();
}

class PreferencesInstallationMarkerStore implements InstallationMarkerStore {
  PreferencesInstallationMarkerStore(this._prefs);

  static const _key = 'kais-installation-marker';
  final SharedPreferences _prefs;

  @override
  Future<String?> read() async {
    // iOS puede arrancar la app antes del primer desbloqueo: ahí las
    // preferencias se ven vacías y quedan en caché. Se releen del disco para
    // no confundir eso con una reinstalación.
    await _prefs.reload();
    return _prefs.getString(_key);
  }

  @override
  Future<void> write(String installationId) async {
    if (!await _prefs.setString(_key, installationId)) {
      throw StateError('No se pudo guardar la marca de instalación');
    }
  }

  @override
  Future<void> clear() => _prefs.remove(_key);
}

class MemoryInstallationMarkerStore implements InstallationMarkerStore {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String installationId) async => value = installationId;

  @override
  Future<void> clear() async => value = null;
}

/// Identidad técnica de la instalación, independiente de la sesión: cerrar
/// sesión o cambiar de empleado no la toca; solo una reinstalación o la
/// pérdida definitiva de la llave la reemplazan (README §8.4).
///
/// | id | llave | resultado |
/// |---|---|---|
/// | ausente | ausente | identidad inicial |
/// | presente | operativa | se reutiliza |
/// | presente | perdida / invalidada | identidad nueva |
/// | ausente (confirmado) | existe | identidad nueva coherente |
/// | presente | temporalmente inaccesible | se conserva; error recuperable |
/// | lectura indeterminada | — | error; no se regenera |
///
/// Una firma rechazada por el servidor no pasa por aquí: no demuestra
/// pérdida de llave y nunca regenera.
class InstallationStorage {
  InstallationStorage({
    required this._values,
    required this._channel,
    this._marker,
    String Function()? newId,
  }) : _newId = newId ?? (() => const Uuid().v4());

  static const _idKey = 'kais-installation-id';
  static const _attestKeyIdKey = 'kais-app-attest-key-id';
  static const _attestationKey = 'kais-app-attest-attestation';
  static final _uuidV4 = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  final InstallationValueStore _values;

  /// Detector de reinstalación (iOS). `null` donde desinstalar ya borra todo
  /// (Android): ahí perder las preferencias no debe costar la identidad.
  final InstallationMarkerStore? _marker;
  final DeviceChannel _channel;
  final String Function() _newId;

  Future<InstallationIdentity>? _inFlight;

  /// Devuelve la identidad vigente, creándola o reparándola si hace falta.
  /// Las llamadas simultáneas comparten una sola operación.
  Future<InstallationIdentity> ensureIdentity() =>
      _inFlight ??= _ensure().whenComplete(() => _inFlight = null);

  /// El `installationId` guardado, **sin** crear ni reparar nada: para quien
  /// actúa con la identidad ya registrada (marcar). `null` si no hay ninguno;
  /// lanza [InstallationException] si no se pudo leer.
  Future<String?> currentInstallationId() => _readId();

  /// `true` solo si consta que lo guardado es de una instalación anterior: en
  /// iOS el Keychain sobrevive y la marca no. No crea ni repara nada. Lanza
  /// [InstallationException] si no se pudo leer (p. ej. antes del primer
  /// desbloqueo del teléfono).
  Future<bool> isFromPreviousInstall() async {
    if (_marker == null) return false;
    final id = await _readId();
    return id != null && !await _markerMatches(id);
  }

  Future<InstallationIdentity> _ensure() async {
    final storedId = await _readId();
    final status = await _readKeyStatus();

    switch (status) {
      case KeyStatus.temporarilyUnavailable:
        // Puede que la llave exista: no se destruye nada.
        throw const InstallationException(
          InstallationFailure.temporarilyUnavailable,
        );
      case KeyStatus.available:
        if (storedId != null && await _markerMatches(storedId)) {
          return _identity(storedId);
        }
        // Id ausente con llave huérfana, o id de una instalación anterior.
        return _regenerate(deleteKey: true);
      case KeyStatus.missing:
      case KeyStatus.permanentlyInvalidated:
        return _regenerate(deleteKey: status != KeyStatus.missing);
    }
  }

  Future<String?> _readId() async {
    try {
      final value = await _values.read(_idKey);
      if (value == null) return null;
      // Un valor que no es un UUID v4 es basura confirmada, no una lectura
      // dudosa: se trata como ausente.
      return _uuidV4.hasMatch(value) ? value : null;
    } on Object catch (e) {
      throw InstallationException(InstallationFailure.indeterminate, e);
    }
  }

  Future<KeyStatus> _readKeyStatus() async {
    try {
      return await _channel.keyStatus(installationKeyAlias);
    } on DeviceException catch (e) {
      throw InstallationException(_failureOf(e.code), e);
    }
  }

  InstallationFailure _failureOf(DeviceErrorCode code) => switch (code) {
    DeviceErrorCode.keyUnavailableTemporarily =>
      InstallationFailure.temporarilyUnavailable,
    DeviceErrorCode.unsupported => InstallationFailure.unsupported,
    _ => InstallationFailure.indeterminate,
  };

  /// `false` solo cuando se confirma que la marca falta o es de otro id. Si
  /// no se puede leer, se asume vigente: nunca se regenera por una duda.
  Future<bool> _markerMatches(String id) async {
    final marker = _marker;
    if (marker == null) return true;
    try {
      return await marker.read() == id;
    } on Object {
      return true;
    }
  }

  Future<InstallationIdentity> _identity(String id) async {
    try {
      final publicKey = await _channel.getOrCreateSigningKey(
        installationKeyAlias,
      );
      return InstallationIdentity(
        installationId: id,
        publicKey: publicKey,
        securityLevel: await _securityLevel(),
      );
    } on DeviceException catch (e) {
      throw InstallationException(_failureOf(e.code), e);
    }
  }

  Future<KeySecurityLevel> _securityLevel() async {
    try {
      return await _channel.keySecurityLevel(installationKeyAlias);
    } on DeviceException {
      return KeySecurityLevel.unknown;
    }
  }

  /// Crea una identidad nueva. El orden hace que cualquier interrupción deje
  /// un estado que el siguiente arranque repara: primero se borra lo viejo
  /// (marca, id, App Attest, llave) y el id nuevo se escribe al final, así
  /// nunca queda un id con la llave de otra identidad.
  Future<InstallationIdentity> _regenerate({required bool deleteKey}) async {
    try {
      await _marker?.clear();
      await _values.delete(_idKey);
      await _values.delete(_attestKeyIdKey);
      await _values.delete(_attestationKey);
      if (deleteKey) await _channel.deleteKey(installationKeyAlias);
      final publicKey = await _channel.getOrCreateSigningKey(
        installationKeyAlias,
      );
      final id = _newId();
      await _values.write(_idKey, id);
      await _marker?.write(id);
      return InstallationIdentity(
        installationId: id,
        publicKey: publicKey,
        securityLevel: await _securityLevel(),
      );
    } on DeviceException catch (e) {
      throw InstallationException(_failureOf(e.code), e);
    } on Object catch (e) {
      throw InstallationException(InstallationFailure.indeterminate, e);
    }
  }

  /// Datos de App Attest de esta identidad (iOS), si existen.
  Future<AppAttestRecord?> readAppAttest() async {
    final keyId = await _values.read(_attestKeyIdKey);
    if (keyId == null) return null;
    return AppAttestRecord(
      keyId: keyId,
      attestation: await _values.read(_attestationKey),
    );
  }

  /// Guarda el registro de App Attest. Sin atestación se borra la anterior,
  /// para que nunca quede la atestación de otra llave junto a este `keyId`.
  Future<void> writeAppAttest(AppAttestRecord record) async {
    final attestation = record.attestation;
    if (attestation == null) await _values.delete(_attestationKey);
    await _values.write(_attestKeyIdKey, record.keyId);
    if (attestation != null) {
      await _values.write(_attestationKey, attestation);
    }
  }

  /// Descarta una llave de App Attest que no llegó a quedar atestiguada. No
  /// toca el `installationId` ni la llave de firma.
  Future<void> clearAppAttest() async {
    await _values.delete(_attestationKey);
    await _values.delete(_attestKeyIdKey);
  }
}
