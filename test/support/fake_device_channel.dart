import 'dart:convert';
import 'dart:typed_data';

import 'package:man_power_app/core/platform/device_channel.dart';

/// Canal nativo falso en memoria. Simula el almacén de llaves (con fallos
/// temporales o pérdidas) y App Attest/Play Integrity sin tocar nada real.
class FakeDeviceChannel implements DeviceChannel {
  /// alias → clave pública (base64).
  final keys = <String, String>{};

  /// Estado forzado por alias (invalidada, inaccesible…); si falta se deduce.
  final forcedStatus = <String, KeyStatus>{};

  /// Si no es `null`, toda operación de llaves falla con este código.
  DeviceErrorCode? keyError;

  /// Si no es `null`, `keyStatus` falla con este código.
  DeviceErrorCode? statusError;

  /// Error de integridad a devolver (Android y App Attest).
  DeviceErrorCode? integrityError;

  var created = 0;
  var deleted = 0;
  final calls = <String>[];
  String integrityToken = 'token-play-integrity';
  var attestCalls = 0;

  /// Llaves de App Attest creadas y las que Apple daría por inválidas.
  var attestKeys = 0;
  final invalidAttestKeys = <String>{};

  /// `clientDataHash` recibidos (hexadecimal).
  String? attestedHash;
  String? assertedHash;

  var prepareCalls = 0;

  static String _hex(Uint8List b) =>
      b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

  void _checkAttestKey(String keyId) {
    if (integrityError != null) throw DeviceException(integrityError!);
    if (invalidAttestKeys.contains(keyId)) {
      throw const DeviceException(DeviceErrorCode.integrityKeyInvalid);
    }
  }

  String _newPublicKey() {
    created++;
    final bytes = Uint8List(91)..[0] = 0x30;
    bytes[90] = created; // distingue cada llave generada
    return base64Encode(bytes);
  }

  @override
  Future<String> getOrCreateSigningKey(String alias) async {
    calls.add('create');
    if (keyError != null) throw DeviceException(keyError!);
    return keys.putIfAbsent(alias, _newPublicKey);
  }

  @override
  Future<void> deleteKey(String alias) async {
    calls.add('delete');
    if (keyError != null) throw DeviceException(keyError!);
    if (keys.remove(alias) != null) deleted++;
    forcedStatus.remove(alias);
  }

  @override
  Future<KeyStatus> keyStatus(String alias) async {
    if (statusError != null) throw DeviceException(statusError!);
    return forcedStatus[alias] ??
        (keys.containsKey(alias) ? KeyStatus.available : KeyStatus.missing);
  }

  @override
  Future<KeySecurityLevel> keySecurityLevel(String alias) async =>
      KeySecurityLevel.trustedEnvironment;

  @override
  Future<Uint8List> sign(String alias, Uint8List data) async =>
      Uint8List.fromList([0x30, ...data.take(8)]);

  @override
  Future<DeviceInfo> deviceInfo() async => const DeviceInfo(
    name: 'Prueba',
    manufacturer: 'Fab',
    model: 'M1',
    systemVersion: '14',
  );

  @override
  Future<void> prepareIntegrity() async {
    prepareCalls++;
    if (integrityError != null) throw DeviceException(integrityError!);
  }

  @override
  Future<String> requestIntegrityToken(String requestHash) async {
    calls.add('token:$requestHash');
    if (integrityError != null) throw DeviceException(integrityError!);
    return integrityToken;
  }

  @override
  Future<String> appAttestGenerateKey() async {
    calls.add('appAttestGenerateKey');
    if (integrityError != null) throw DeviceException(integrityError!);
    return 'key-id-${++attestKeys}';
  }

  @override
  Future<Uint8List> appAttestAttest(String keyId, Uint8List hash) async {
    attestCalls++;
    calls.add('attest:${hash.length}');
    _checkAttestKey(keyId);
    attestedHash = _hex(hash);
    return Uint8List.fromList(utf8.encode('attestation-$attestCalls'));
  }

  @override
  Future<Uint8List> appAttestAssert(String keyId, Uint8List hash) async {
    calls.add('assert:$keyId');
    _checkAttestKey(keyId);
    assertedHash = _hex(hash);
    return Uint8List.fromList(utf8.encode('assertion'));
  }
}
