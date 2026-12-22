import Flutter
import Foundation

/// Canal `kais/device`: identidad e integridad del celular (iOS).
/// Los métodos de Android (`requestIntegrityToken`, `prepareIntegrity`) se
/// resuelven aquí: `prepareIntegrity` no hace nada y el token es incompatible.
final class DeviceChannel {
  static let name = "kais/device"

  private let identity = DeviceIdentityService()
  private let integrity = DeviceIntegrityService()
  private let queue = DispatchQueue(label: "kais.device", qos: .userInitiated)

  init(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: DeviceChannel.name, binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result)
    }
  }

  private func fail(_ result: @escaping FlutterResult, _ error: DeviceError) {
    DispatchQueue.main.async {
      result(FlutterError(code: error.code, message: error.message, details: nil))
    }
  }

  private func succeed(_ result: @escaping FlutterResult, _ value: Any?) {
    DispatchQueue.main.async { result(value) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let alias = args["alias"] as? String
    let keyId = args["keyId"] as? String
    let hash = (args["clientDataHash"] as? FlutterStandardTypedData)?.data

    switch call.method {
    case "getOrCreateSigningKey", "sign", "deleteKey", "keyStatus", "keySecurityLevel":
      guard let alias = alias, !alias.isEmpty else {
        return fail(result, DeviceError("invalidArguments", "Falta alias"))
      }
      queue.async { [self] in
        do {
          switch call.method {
          case "getOrCreateSigningKey":
            succeed(result, try identity.getOrCreateSigningKey(alias))
          case "sign":
            guard let data = (args["data"] as? FlutterStandardTypedData)?.data else {
              return fail(result, DeviceError("invalidArguments", "Faltan datos"))
            }
            succeed(result, FlutterStandardTypedData(bytes: try identity.sign(alias, data: data)))
          case "deleteKey":
            try identity.deleteKey(alias)
            succeed(result, nil)
          case "keyStatus":
            succeed(result, identity.status(alias))
          default:
            succeed(result, try identity.securityLevel(alias))
          }
        } catch let error as DeviceError {
          fail(result, error)
        } catch {
          fail(result, DeviceError("internal", error.localizedDescription))
        }
      }
    case "deviceInfo":
      succeed(result, identity.deviceInfo())
    case "prepareIntegrity":
      succeed(result, nil)
    case "requestIntegrityToken":
      fail(result, DeviceError("unsupported", "Play Integrity solo existe en Android"))
    case "appAttestGenerateKey":
      integrity.generateKey { [self] outcome in respond(result, outcome) }
    case "appAttestAttest", "appAttestAssert":
      guard let keyId = keyId, let hash = hash else {
        return fail(result, DeviceError("invalidArguments", "Faltan keyId o clientDataHash"))
      }
      if call.method == "appAttestAttest" {
        integrity.attest(keyId: keyId, clientDataHash: hash) { [self] in
          respond(result, $0.map { FlutterStandardTypedData(bytes: $0) })
        }
      } else {
        integrity.assert(keyId: keyId, clientDataHash: hash) { [self] in
          respond(result, $0.map { FlutterStandardTypedData(bytes: $0) })
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func respond<T>(_ result: @escaping FlutterResult, _ outcome: Result<T, DeviceError>) {
    switch outcome {
    case .success(let value): succeed(result, value)
    case .failure(let error): fail(result, error)
    }
  }
}
