import Foundation
import Security
import UIKit

/// Error con código para Dart (`DeviceErrorCode`).
struct DeviceError: Error {
  let code: String
  let message: String?

  init(_ code: String, _ message: String? = nil) {
    self.code = code
    self.message = message
  }
}

/// Llave de firma del celular en Secure Enclave (contrato: ECDSA P-256,
/// `kSecAttrKeyTypeECSECPrimeRandom`, 256 bits, `kSecAttrTokenIDSecureEnclave`).
///
/// Nunca destruye una llave por una duda: solo `errSecItemNotFound` es
/// "no existe"; cualquier otro fallo del Keychain (equipo bloqueado, servicio
/// no disponible…) es `keyUnavailableTemporarily`.
final class DeviceIdentityService {
  private func tag(_ alias: String) -> Data { Data(alias.utf8) }

  private func query(_ alias: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassKey,
      kSecAttrApplicationTag as String: tag(alias),
      kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
    ]
  }

  private func load(_ alias: String) -> (key: SecKey?, status: OSStatus) {
    var q = query(alias)
    q[kSecReturnRef as String] = true
    var item: CFTypeRef?
    let status = SecItemCopyMatching(q as CFDictionary, &item)
    guard status == errSecSuccess, let item = item else { return (nil, status) }
    return ((item as! SecKey), status)
  }

  /// Punto sin comprimir `04‖X‖Y` (65 bytes) en base64 estándar.
  func getOrCreateSigningKey(_ alias: String) throws -> String {
    let (existing, status) = load(alias)
    if let key = existing { return try publicKeyBase64(of: key) }
    guard status == errSecItemNotFound else {
      throw DeviceError("keyUnavailableTemporarily", "Keychain: \(status)")
    }
    return try publicKeyBase64(of: try create(alias))
  }

  private func create(_ alias: String) throws -> SecKey {
    #if targetEnvironment(simulator)
      throw DeviceError("unsupported", "El simulador no tiene Secure Enclave")
    #else
      var error: Unmanaged<CFError>?
      guard
        let access = SecAccessControlCreateWithFlags(
          kCFAllocatorDefault,
          kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
          .privateKeyUsage,
          &error
        )
      else {
        throw DeviceError("internal", error?.takeRetainedValue().localizedDescription)
      }
      let attributes: [String: Any] = [
        kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
        kSecAttrKeySizeInBits as String: 256,
        kSecAttrTokenID as String: kSecAttrTokenIDSecureEnclave,
        kSecPrivateKeyAttrs as String: [
          kSecAttrIsPermanent as String: true,
          kSecAttrApplicationTag as String: tag(alias),
          kSecAttrAccessControl as String: access,
        ],
      ]
      var createError: Unmanaged<CFError>?
      guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &createError) else {
        let cfError = createError?.takeRetainedValue()
        let code = cfError.map { CFErrorGetCode($0) } ?? 0
        // Todo iPhone con iOS 15 o posterior tiene Secure Enclave: solo "no
        // implementado" es incompatibilidad. El resto (Keychain bloqueado,
        // servicio ocupado…) es recuperable y se puede reintentar.
        if code == Int(errSecUnimplemented) {
          throw DeviceError("unsupported", cfError?.localizedDescription)
        }
        throw DeviceError("keyUnavailableTemporarily", cfError?.localizedDescription)
      }
      return key
    #endif
  }

  private func publicKeyBase64(of privateKey: SecKey) throws -> String {
    guard let publicKey = SecKeyCopyPublicKey(privateKey) else {
      throw DeviceError("internal", "Sin clave pública")
    }
    var error: Unmanaged<CFError>?
    guard let data = SecKeyCopyExternalRepresentation(publicKey, &error) as Data? else {
      throw DeviceError("internal", error?.takeRetainedValue().localizedDescription)
    }
    return data.base64EncodedString()
  }

  /// ECDSA P-256 con SHA-256 sobre el mensaje, firma DER.
  func sign(_ alias: String, data: Data) throws -> Data {
    let (existing, status) = load(alias)
    guard let key = existing else {
      if status == errSecItemNotFound { throw DeviceError("keyNotFound", "La llave no existe") }
      throw DeviceError("keyUnavailableTemporarily", "Keychain: \(status)")
    }
    var error: Unmanaged<CFError>?
    guard
      let signature = SecKeyCreateSignature(
        key, .ecdsaSignatureMessageX962SHA256, data as CFData, &error
      ) as Data?
    else {
      let cfError = error?.takeRetainedValue()
      throw DeviceError("keyUnavailableTemporarily", cfError?.localizedDescription)
    }
    return signature
  }

  func deleteKey(_ alias: String) throws {
    let status = SecItemDelete(query(alias) as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else {
      throw DeviceError("keyUnavailableTemporarily", "Keychain: \(status)")
    }
  }

  func status(_ alias: String) -> String {
    let (key, status) = load(alias)
    if key != nil { return "available" }
    return status == errSecItemNotFound ? "missing" : "temporarilyUnavailable"
  }

  func securityLevel(_ alias: String) throws -> String {
    let (key, status) = load(alias)
    guard key != nil else {
      if status == errSecItemNotFound { throw DeviceError("keyNotFound", "La llave no existe") }
      throw DeviceError("keyUnavailableTemporarily", "Keychain: \(status)")
    }
    return "secureEnclave"
  }

  func deviceInfo() -> [String: String] {
    var system = utsname()
    uname(&system)
    let machine = withUnsafePointer(to: &system.machine) {
      $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
    }
    let device = UIDevice.current
    return [
      "name": device.name,
      "manufacturer": "Apple",
      "model": machine.isEmpty ? device.model : machine,
      "systemVersion": device.systemVersion,
    ]
  }
}
