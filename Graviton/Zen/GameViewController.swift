//  Created by Dominik Hauser on 22.12.21.
//

import UIKit
import SpriteKit
import GameplayKit
import ReplayKit
import Photos

class GameViewController: UIViewController {

  var gameScene: GameScene?
  private var pinchBaseScale: CGFloat = 1.0
  private var isFastForward = false
  private var isRecording = false
  private var recordingIndicator: UIView?

  var contentView: GameView { view as! GameView }
  private var onboardingOverlay: OnboardingOverlayView?

  override func loadView() {
    let contentView = GameView(frame: .zero)

    // Sun picker
    contentView.sunPickerView.button1.addTarget(self, action: #selector(sun1Tapped), for: .touchUpInside)
    contentView.sunPickerView.button2.addTarget(self, action: #selector(sun2Tapped), for: .touchUpInside)
    contentView.sunPickerView.button3.addTarget(self, action: #selector(sun3Tapped), for: .touchUpInside)

    // Dock buttons
    contentView.speedButton.addTarget(self, action: #selector(fastForwardToggled), for: .touchUpInside)
    contentView.clearButton.addTarget(self, action: #selector(clear), for: .touchUpInside)
    contentView.learningButton.addTarget(self, action: #selector(learningModeToggled), for: .touchUpInside)
    contentView.soundButton.addTarget(self, action: #selector(soundToggled), for: .touchUpInside)
    contentView.infoButton.addTarget(self, action: #selector(infoTapped), for: .touchUpInside)

    // Effects
    contentView.effectsButton.addTarget(self, action: #selector(effectsTapped), for: .touchUpInside)
    contentView.rewindButton.addTarget(self, action: #selector(rewindPressed), for: .touchDown)
    contentView.rewindButton.addTarget(self, action: #selector(rewindReleased),
                                       for: [.touchUpInside, .touchUpOutside, .touchCancel])

    // Capture (tap = screenshot, long press = video)
    contentView.captureButton.addTarget(self, action: #selector(cameraTapped), for: .touchUpInside)
    let longPress = UILongPressGestureRecognizer(target: self, action: #selector(cameraLongPressed(_:)))
    contentView.captureButton.addGestureRecognizer(longPress)

    view = contentView
  }

  override func viewDidLoad() {
    super.viewDidLoad()

    let skView = contentView.skView
    let scene  = GameScene()
    scene.scaleMode = .aspectFill
    scene.updateSatellitesHandler = { [weak self] _ in self?.updateCountLabel() }

    gameScene = scene
    skView.presentScene(scene)
    applySoundSetting()
    applyLearningMode()
    scene.effects.sunCountChanged = { [weak self] count in
      self?.contentView.sunPickerView.selectedIndex = count - 1
      self?.updateLearningLegend()
    }
    applyEffects()

    let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
    skView.addGestureRecognizer(pinch)
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    if shouldShowOnboarding() {
      showOnboarding()
    } else {
      gameScene?.random(direction: .random)
    }
  }

  private func shouldShowOnboarding() -> Bool {
    !UserDefaults.standard.bool(forKey: "hasSeenOnboarding")
  }

  private func showOnboarding() {
    let overlay = OnboardingOverlayView(frame: view.bounds)
    overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    overlay.onDismiss = { [weak self] in
      self?.onboardingOverlay = nil
      UserDefaults.standard.set(true, forKey: "hasSeenOnboarding")
      self?.gameScene?.random(direction: .random)
    }
    view.addSubview(overlay)
    onboardingOverlay = overlay
    overlay.startAnimation()
  }

  override var shouldAutorotate: Bool { true }
  override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
    UIDevice.current.userInterfaceIdiom == .phone ? .allButUpsideDown : .all
  }
  override var prefersStatusBarHidden: Bool { true }
}

// MARK: - Actions
extension GameViewController {

  @objc func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
    guard let scene = gameScene else { return }
    switch recognizer.state {
    case .began:
      scene.isPinching = true
      pinchBaseScale = scene.camera?.xScale ?? 1.0
    case .changed:
      scene.applyPinchScale(pinchBaseScale / recognizer.scale)
    case .ended, .cancelled, .failed:
      scene.isPinching = false
    default:
      break
    }
  }

  @objc func fastForwardToggled(_ sender: UIButton) {
    guard let gameScene else { return }
    isFastForward.toggle()
    gameScene.setSimulationSpeed(isFastForward ? 3 : 1)
    contentView.speedButton.setActive(isFastForward)
  }

  @objc func learningModeToggled(_ sender: UIButton) {
    let defaults = UserDefaults.standard
    defaults.set(!defaults.bool(forKey: "learningMode"), forKey: "learningMode")
    applyLearningMode()
  }

  private func applyLearningMode() {
    let enabled = UserDefaults.standard.bool(forKey: "learningMode")
    gameScene?.isLearningModeOn = enabled
    contentView.learningButton.setActive(enabled)
    contentView.learningButton.accessibilityValue = enabled ? String(localized: "On") : String(localized: "Off")
    updateLearningLegend()
  }

  private func updateLearningLegend() {
    guard UserDefaults.standard.bool(forKey: "learningMode") else {
      contentView.learningLegend.hide()
      return
    }
    contentView.learningLegend.show(sunCount: contentView.sunPickerView.selectedIndex + 1)
  }

  @objc func effectsTapped(_ sender: UIButton) {
    let navigation = UINavigationController(rootViewController: EffectsViewController { [weak self] in
      self?.applyEffects()
    })
    navigation.overrideUserInterfaceStyle = .dark
    if let sheet = navigation.sheetPresentationController {
      sheet.detents = [.medium(), .large()]
      sheet.prefersGrabberVisible = true
      // keep the simulation visible while trying out effects
      sheet.largestUndimmedDetentIdentifier = .medium
    }
    present(navigation, animated: true)
  }

  private func applyEffects() {
    let active = Effect.enabled()
    gameScene?.setEffects(active)
    contentView.effectsButton.setActive(!active.isEmpty)
    contentView.rewindButton.isHidden = !active.contains(.timeReversal)
  }

  @objc func rewindPressed(_ sender: UIButton) {
    gameScene?.beginRewind()
    contentView.rewindButton.setActive(true)
  }

  @objc func rewindReleased(_ sender: UIButton) {
    gameScene?.endRewind()
    contentView.rewindButton.setActive(false)
  }

  @objc func soundToggled(_ sender: UIButton) {
    let defaults = UserDefaults.standard
    defaults.set(!defaults.bool(forKey: "soundEnabled"), forKey: "soundEnabled")
    applySoundSetting()
  }

  private func applySoundSetting() {
    let enabled = UserDefaults.standard.bool(forKey: "soundEnabled")
    gameScene?.setSound(enabled: enabled)
    contentView.soundButton.setIcon(enabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
    contentView.soundButton.accessibilityValue = enabled ? String(localized: "On") : String(localized: "Off")
  }

  @objc func infoTapped(_ sender: UIButton) {
    let infoVC = InfoSheetViewController()
    infoVC.modalPresentationStyle = .pageSheet
    if let sheet = infoVC.sheetPresentationController {
      sheet.detents = [.large()]
      sheet.prefersGrabberVisible = true
      sheet.preferredCornerRadius = 24
    }
    present(infoVC, animated: true)
  }

  @objc func sun1Tapped(_ sender: UIButton) { setSunCount(1) }
  @objc func sun2Tapped(_ sender: UIButton) { setSunCount(2) }
  @objc func sun3Tapped(_ sender: UIButton) { setSunCount(3) }

  private func setSunCount(_ count: Int) {
    guard let scene = gameScene else { return }
    contentView.sunPickerView.selectedIndex = count - 1
    scene.model.setNumberOfBlackHoles(to: count, in: scene)
    updateLearningLegend()
  }

  @objc func clear(_ sender: UIButton) {
    guard let scene = gameScene else { return }
    scene.effects.removeBodies()
    for (index, satellite) in scene.model.satelliteNodes.enumerated() {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.03 * Double(index)) {
        scene.model.remove(satellite, explosionIn: scene)
      }
    }
  }

  func updateCountLabel() {
    guard let gameScene else { return }
    contentView.satellitesCountLabel.text = "\(gameScene.model.satelliteNodes.count)"
  }

  func getScreenshot(scene: SKScene) -> UIImage? {
    guard let view = scene.view else { return nil }
    let renderer = UIGraphicsImageRenderer(bounds: view.bounds)
    return renderer.image { _ in
      view.drawHierarchy(in: view.bounds, afterScreenUpdates: true)
    }
  }
}

// MARK: - Capture
extension GameViewController: @preconcurrency RPPreviewViewControllerDelegate {

  @objc func cameraTapped(_ sender: UIButton) {
    isRecording ? stopVideoRecording() : takeScreenshot()
  }

  @objc func cameraLongPressed(_ gesture: UILongPressGestureRecognizer) {
    guard gesture.state == .began, !isRecording else { return }
    startVideoRecording()
  }

  private func takeScreenshot() {
    guard let scene = gameScene, let image = getScreenshot(scene: scene) else { return }
    flashScreen()
    Task { [weak self] in
      let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
      guard status == .authorized || status == .limited else {
        self?.showPhotoAccessDeniedAlert()
        return
      }
      let success = await GameViewController.saveToPhotos(image)
      UINotificationFeedbackGenerator().notificationOccurred(success ? .success : .error)
    }
  }

  /// Photos runs the change block on its own queue. It must not inherit the
  /// main actor from this class, or Swift 6 traps at runtime.
  private nonisolated static func saveToPhotos(_ image: UIImage) async -> Bool {
    do {
      try await PHPhotoLibrary.shared().performChanges { @Sendable in
        _ = PHAssetChangeRequest.creationRequestForAsset(from: image)
      }
      return true
    } catch {
      return false
    }
  }

  private func showPhotoAccessDeniedAlert() {
    UINotificationFeedbackGenerator().notificationOccurred(.error)
    let alert = UIAlertController(
      title: String(localized: "No access to Photos"),
      message: String(localized: "Allow By-Pass to add photos in Settings to save screenshots."),
      preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
    alert.addAction(UIAlertAction(title: String(localized: "Settings"), style: .default) { _ in
      if let url = URL(string: UIApplication.openSettingsURLString) {
        UIApplication.shared.open(url)
      }
    })
    present(alert, animated: true)
  }

  private func startVideoRecording() {
    guard RPScreenRecorder.shared().isAvailable else { return }
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    RPScreenRecorder.shared().startRecording { @Sendable [weak self] error in
      DispatchQueue.main.async { [weak self] in
        guard error == nil else { return }
        self?.isRecording = true
        self?.updateCaptureButton(recording: true)
        self?.showRecordingIndicator()
      }
    }
  }

  private func stopVideoRecording() {
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    RPScreenRecorder.shared().stopRecording { @Sendable [weak self] previewVC, _ in
      DispatchQueue.main.async { [weak self] in
        self?.isRecording = false
        self?.updateCaptureButton(recording: false)
        self?.hideRecordingIndicator()
        if let previewVC = previewVC {
          previewVC.previewControllerDelegate = self
          self?.present(previewVC, animated: true)
        }
      }
    }
  }

  private func updateCaptureButton(recording: Bool) {
    let button = contentView.captureButton
    var config = button.configuration ?? .plain()
    config.image = UIImage(systemName: recording ? "stop.fill" : "camera.fill")?.withConfiguration(
      UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)
    )
    config.baseForegroundColor = recording ? .systemRed : DockButton.inactiveColor
    button.configuration = config
    button.accessibilityLabel = recording ? String(localized: "Stop recording") : String(localized: "Capture")
  }

  private func flashScreen() {
    let flash = UIView(frame: view.bounds)
    flash.backgroundColor = .white
    flash.alpha = 0
    flash.isUserInteractionEnabled = false
    view.addSubview(flash)
    UIView.animate(withDuration: 0.08) { flash.alpha = 1 } completion: { _ in
      UIView.animate(withDuration: 0.28) { flash.alpha = 0 } completion: { _ in
        flash.removeFromSuperview()
      }
    }
  }

  private func showRecordingIndicator() {
    // Pulsing badge on the capture button inside the dock
    let dot = UIView()
    dot.backgroundColor = .systemRed
    dot.layer.cornerRadius = 4
    dot.translatesAutoresizingMaskIntoConstraints = false
    dot.isUserInteractionEnabled = false
    view.addSubview(dot)
    NSLayoutConstraint.activate([
      dot.topAnchor.constraint(equalTo: contentView.captureButton.topAnchor, constant: 6),
      dot.trailingAnchor.constraint(equalTo: contentView.captureButton.trailingAnchor, constant: -6),
      dot.widthAnchor.constraint(equalToConstant: 8),
      dot.heightAnchor.constraint(equalToConstant: 8),
    ])
    UIView.animate(withDuration: 0.7, delay: 0,
                   options: [.repeat, .autoreverse, .curveEaseInOut]) { dot.alpha = 0.2 }
    recordingIndicator = dot
  }

  private func hideRecordingIndicator() {
    recordingIndicator?.removeFromSuperview()
    recordingIndicator = nil
  }

  func previewControllerDidFinish(_ previewController: RPPreviewViewController) {
    previewController.dismiss(animated: true)
  }
}
