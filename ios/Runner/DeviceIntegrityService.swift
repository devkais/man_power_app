import DeviceCheck
import Foundation

/// App Attest (DeviceCheck). La llave de App Attest es distinta de la llave
/// de firma de Secure Enclave. Dart guarda el `keyId` y la atestación.
///
/// Requiere el entitlement `com.apple.developer.devicecheck.appattest-environment`
/// (`development` o `production`) en el perfil de la app; sin él, App Attest
/// responde con error y aquí se informa como `integrityUnavailable`.
final class DeviceIntegrityService {
  private let service = DCAppAttestService.shared

  func generateKey(completion: @escaping (Result<String, DeviceError>) -> Void) {
    guard service.isSupported else {
      return completion(.failure(DeviceError("integrityUnavailable", "App Attest no soportado")))
    }
    service.generateKey { keyId, error in
      if let keyId = keyId {
        completion(.success(keyId))
      } else {
        completion(.failure(Self.map(error)))
      }
    }
  }

  func attest(
    keyId: String, clientDataHash: Data,
    completion: @escaping (Result<Data, DeviceError>) -> Void
  ) {
    guard service.isSupported else {
      return completion(.failure(DeviceError("integrityUnavailable", "App Attest no soportado")))
    }
    service.attestKey(keyId, clientDataHash: clientDataHash) { attestation, error in
      if let attestation = attestation {
        completion(.success(attestation))
      } else {
        completion(.failure(Self.map(error)))
      }
    }
  }

  func assert(
    keyId: String, clientDataHash: Data,
    completion: @escaping (Result<Data, DeviceError>) -> Void
  ) {
    guard service.isSupported else {
      return completion(.failure(DeviceError("integrityUnavailable", "App Attest no soportado")))
    }
    service.generateAssertion(keyId, clientDataHash: clientDataHash) { assertion, error in
      if let assertion = assertion {
        completion(.success(assertion))
      } else {
        completion(.failure(Self.map(error)))
      }
    }
  }

  private static func map(_ error: Error?) -> DeviceError {
    guard let error = error as NSError?, error.domain == DCError.errorDomain,
      let code = DCError.Code(rawValue: error.code)
    else {
      return DeviceError("integrityUnavailable", error?.localizedDescription)
    }
    switch code {
    case .invalidKey:
      // Llave perdida (reinstalación, restauración) o ya atestiguada.
      return DeviceError("integrityKeyInvalid", error.localizedDescription)
    case .invalidInput:
      return DeviceError("integrityFailed", error.localizedDescription)
    default:
      // serverUnavailable, featureUnsupported, unknownSystemFailure…
      return DeviceError("integrityUnavailable", error.localizedDescription)
    }
  }
}
