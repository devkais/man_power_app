import CoreLocation
import Flutter
import UIKit

/// Canales `kais/ubicacion` (permiso y ajustes) y `kais/ubicacion/posiciones`
/// (lecturas) de la marcación. Solo permiso «al usar la app» y solo mientras
/// Dart escucha: nada en segundo plano.
final class LocationChannel: NSObject, CLLocationManagerDelegate, FlutterStreamHandler {
  private let manager = CLLocationManager()
  private let methods: FlutterMethodChannel
  private let events: FlutterEventChannel
  private var sink: FlutterEventSink?

  /// Llamadas a `pedirPermiso` que esperan la respuesta del diálogo.
  private var pending: [FlutterResult] = []

  init(messenger: FlutterBinaryMessenger) {
    methods = FlutterMethodChannel(name: "kais/ubicacion", binaryMessenger: messenger)
    events = FlutterEventChannel(
      name: "kais/ubicacion/posiciones",
      binaryMessenger: messenger
    )
    super.init()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyBest
    manager.distanceFilter = kCLDistanceFilterNone
    methods.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    events.setStreamHandler(self)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "estadoPermiso":
      // Nunca muestra un diálogo.
      permission(ask: false, result: result)
    case "pedirPermiso":
      permission(ask: true, result: result)
    case "abrirAjustes":
      // iOS solo permite abrir los ajustes de la propia app.
      guard let url = URL(string: UIApplication.openSettingsURLString) else {
        result(false)
        return
      }
      UIApplication.shared.open(url, options: [:]) { result($0) }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func permission(ask: Bool, result: @escaping FlutterResult) {
    // `locationServicesEnabled` puede bloquear: fuera del hilo principal.
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let enabled = CLLocationManager.locationServicesEnabled()
      DispatchQueue.main.async {
        guard let self = self else {
          result("sinPosicion")
          return
        }
        if !enabled {
          result("gpsApagado")
        } else if self.manager.authorizationStatus == .notDetermined && ask {
          self.pending.append(result)
          self.manager.requestWhenInUseAuthorization()
        } else if ask && self.state() == "soloAproximada" {
          // Precisión completa mientras se use la app; la elección permanente
          // sigue en Ajustes.
          self.manager.requestTemporaryFullAccuracyAuthorization(
            withPurposeKey: "MarcarAsistencia"
          ) { [weak self] _ in
            DispatchQueue.main.async { result(self?.state() ?? "soloAproximada") }
          }
        } else {
          result(self.state())
        }
      }
    }
  }

  /// Nombres de `CausaUbicacion` de Dart, u `ok`.
  private func state() -> String {
    switch manager.authorizationStatus {
    case .authorizedWhenInUse, .authorizedAlways:
      return manager.accuracyAuthorization == .fullAccuracy ? "ok" : "soloAproximada"
    case .notDetermined:
      return "permisoDenegado"
    default:
      // iOS no vuelve a preguntar: solo se cambia en Ajustes.
      return "permisoBloqueado"
    }
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    // Se llama también al crear el gestor, todavía sin decisión.
    guard manager.authorizationStatus != .notDetermined else { return }
    let results = pending
    pending = []
    let current = state()
    results.forEach { $0(current) }
    if sink != nil && current != "ok" {
      sink?(FlutterError(code: current, message: nil, details: nil))
    }
  }

  func onListen(
    withArguments arguments: Any?,
    eventSink: @escaping FlutterEventSink
  ) -> FlutterError? {
    let current = state()
    guard current == "ok" else {
      // Por el propio flujo: un error devuelto aquí no llega a quien escucha.
      eventSink(FlutterError(code: current, message: nil, details: nil))
      return nil
    }
    sink = eventSink
    manager.startUpdatingLocation()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    manager.stopUpdatingLocation()
    sink = nil
    return nil
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard let location = locations.last else { return }
    sink?([
      "latitud": location.coordinate.latitude,
      "longitud": location.coordinate.longitude,
      // Negativa si el sistema no la conoce.
      "precisionMetros": location.horizontalAccuracy,
      // Las dos horas son del reloj del iPhone.
      "edadMs": Int(Date().timeIntervalSince(location.timestamp) * 1000),
      "simulada": location.sourceInformation?.isSimulatedBySoftware ?? false,
    ] as [String: Any])
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    // `locationUnknown` es pasajero: Core Location sigue intentando.
    if (error as? CLError)?.code == .denied {
      sink?(FlutterError(code: "permisoBloqueado", message: nil, details: nil))
    }
  }
}
