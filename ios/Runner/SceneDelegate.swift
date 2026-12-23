import Flutter
import UIKit

/// Tapa la app al pasar a segundo plano, para que iOS no guarde datos privados
/// en la vista del selector de apps (README → 6.9). Flutter también se cubre,
/// pero su último fotograma podría no llegar a tiempo.
class SceneDelegate: FlutterSceneDelegate {
  /// Espera al volver: deja que Flutter dibuje antes su bloqueo.
  private static let espera: TimeInterval = 0.3
  private static let fundido: TimeInterval = 0.2

  /// Pase lo que pase, la cubierta no dura más que esto con la app abierta.
  private static let maximo: TimeInterval = 1

  private var cubierta: UIView?
  private var retiradas: [DispatchWorkItem] = []

  override func sceneDidEnterBackground(_ scene: UIScene) {
    cubrir()
    super.sceneDidEnterBackground(scene)
  }

  override func sceneWillEnterForeground(_ scene: UIScene) {
    super.sceneWillEnterForeground(scene)
    programarRetirada()
  }

  private func cubrir() {
    cancelarRetiradas()
    quitar()
    guard let window = window else { return }
    let vista = UIView(frame: window.bounds)
    vista.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    vista.backgroundColor = .systemBackground
    vista.accessibilityViewIsModal = true

    let oscuro = window.traitCollection.userInterfaceStyle == .dark
    let archivo = FlutterDartProject.lookupKey(
      forAsset: "assets/images/kais_logo_\(oscuro ? "dark" : "light").png"
    )
    let logo = UIImageView(image: UIImage(named: archivo))
    logo.contentMode = .scaleAspectFit
    logo.translatesAutoresizingMaskIntoConstraints = false
    vista.addSubview(logo)
    NSLayoutConstraint.activate([
      logo.centerXAnchor.constraint(equalTo: vista.centerXAnchor),
      logo.centerYAnchor.constraint(equalTo: vista.centerYAnchor),
      logo.widthAnchor.constraint(equalToConstant: 160),
      logo.heightAnchor.constraint(equalToConstant: 92),
    ])
    window.addSubview(vista)
    vista.layoutIfNeeded()
    cubierta = vista
  }

  /// No espera ninguna señal de Flutter: la app nunca se queda tapada.
  private func programarRetirada() {
    cancelarRetiradas()
    guard let vista = cubierta else { return }
    vista.isUserInteractionEnabled = false
    let fundir = DispatchWorkItem {
      UIView.animate(withDuration: SceneDelegate.fundido) { vista.alpha = 0 }
    }
    let retirar = DispatchWorkItem { [weak self] in self?.quitar() }
    retiradas = [fundir, retirar]
    DispatchQueue.main.asyncAfter(deadline: .now() + SceneDelegate.espera, execute: fundir)
    DispatchQueue.main.asyncAfter(deadline: .now() + SceneDelegate.maximo, execute: retirar)
  }

  private func cancelarRetiradas() {
    retiradas.forEach { $0.cancel() }
    retiradas = []
  }

  private func quitar() {
    cubierta?.removeFromSuperview()
    cubierta = nil
  }
}
