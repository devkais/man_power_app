import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// Canal `kais/device` (identidad e integridad). Se retiene aquí.
  private var deviceChannel: DeviceChannel?

  /// Canales `kais/ubicacion` (posición para marcar). Se retiene aquí.
  private var locationChannel: LocationChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Recordatorios: mostrar las notificaciones también con la app abierta.
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    registerAppearanceChannel(engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "KaisDevice") {
      deviceChannel = DeviceChannel(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "KaisLocation") {
      locationChannel = LocationChannel(messenger: registrar.messenger())
    }
  }

  /// Modo elegido en la app → ventanas de ESTA app (overrideUserInterfaceStyle,
  /// ver "Choosing a specific interface style for your iOS app" de Apple).
  /// Las vistas nativas (barra Liquid Glass de iOS 26) siguen el estilo de la
  /// ventana, no el tema de Flutter. No toca el ajuste del sistema ni otras
  /// apps. "system" quita el forzado y la app vuelve a seguir al iPhone.
  private func registerAppearanceChannel(_ registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "KaisAppearance") else { return }
    let channel = FlutterMethodChannel(
      name: "kais/appearance",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "setStyle", let mode = call.arguments as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      let style: UIUserInterfaceStyle
      switch mode {
      case "dark": style = .dark
      case "light": style = .light
      default: style = .unspecified
      }
      for scene in UIApplication.shared.connectedScenes {
        (scene as? UIWindowScene)?.windows.forEach { $0.overrideUserInterfaceStyle = style }
      }
      result(nil)
    }
  }
}
