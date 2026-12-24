//  SceneDelegate.swift

import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {

  var window: UIWindow?

  func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
    guard let windowScene = scene as? UIWindowScene else { return }
    let window = SceneDelegate.makeWindow(for: windowScene)
    window.rootViewController = SplashViewController()
    window.makeKeyAndVisible()
    self.window = window
  }

  /// Debug builds show the touches when launched with `-showTouches`.
  static func makeWindow(for windowScene: UIWindowScene) -> UIWindow {
    #if DEBUG
    if ProcessInfo.processInfo.arguments.contains("-showTouches") {
      return TouchIndicatorWindow(windowScene: windowScene)
    }
    #endif
    return UIWindow(windowScene: windowScene)
  }
}

#if DEBUG
/// Shows a ring under every finger, for the App Store previews.
private final class TouchIndicatorWindow: UIWindow {

  private var rings: [ObjectIdentifier: UIView] = [:]

  override func sendEvent(_ event: UIEvent) {
    super.sendEvent(event)
    guard event.type == .touches else { return }
    for touch in event.allTouches ?? [] {
      let id = ObjectIdentifier(touch)
      switch touch.phase {
      case .began, .moved, .stationary:
        let ring = rings[id] ?? makeRing()
        rings[id] = ring
        ring.center = touch.location(in: self)
        bringSubviewToFront(ring)
      default:
        guard let ring = rings.removeValue(forKey: id) else { continue }
        UIView.animate(withDuration: 0.25) {
          ring.alpha = 0
          ring.transform = CGAffineTransform(scaleX: 1.5, y: 1.5)
        } completion: { _ in ring.removeFromSuperview() }
      }
    }
  }

  private func makeRing() -> UIView {
    let ring = UIView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
    ring.isUserInteractionEnabled = false
    ring.backgroundColor = UIColor(white: 1, alpha: 0.25)
    ring.layer.cornerRadius = 22
    ring.layer.borderWidth = 2
    ring.layer.borderColor = UIColor(white: 1, alpha: 0.8).cgColor
    addSubview(ring)
    return ring
  }
}
#endif
