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
  private var isRecordingStarting = false
  /// Height in which the effects menu shows everything at once.
  private var menuHeight: CGFloat = 0
  private var isMenuVisible = false

  var contentView: GameView { view as! GameView }
  private var onboardingOverlay: OnboardingOverlayView?
  private lazy var tips = TipPresenter(controller: self, steps: [
    .init(tip: .effects, anchor: contentView.effectsButton),
    .init(tip: .solarSystem, anchor: contentView.solarSystemButton),
    .init(tip: .capture, anchor: contentView.captureButton),
    .init(tip: .learningMode, anchor: contentView.learningButton),
  ], canShow: { [weak self] in
    // not over the introduction and not in the user's video
    guard let self else { return false }
    return onboardingOverlay == nil && !isRecording && !isRecordingStarting
  })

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

    contentView.solarSystemButton.addTarget(self, action: #selector(solarSystemTapped), for: .touchUpInside)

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

    registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: GameViewController, _: UITraitCollection) in
      controller.refitMenu()
    }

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

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    tips.start()
  }

  override func viewWillLayoutSubviews() {
    super.viewWillLayoutSubviews()
    updateSceneShift()
  }

  override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
    super.viewWillTransition(to: size, with: coordinator)
    coordinator.animate(alongsideTransition: nil) { [weak self] _ in self?.refitMenu() }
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
      pinchBaseScale = scene.zoom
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
    // the dock stays usable while the menu is open
    if let menu = presentedViewController as? EffectsViewController {
      menu.dismiss(animated: true)
      return
    }
    let menu = EffectsViewController { [weak self] in self?.applyEffects() }
    menu.overrideUserInterfaceStyle = .dark
    menu.view.tintColor = HUDStyle.ember
    let isPad = UIDevice.current.userInterfaceIdiom == .pad
    menuHeight = menu.fittingHeight(width: menuWidth)
    menu.onVisibilityChange = { [weak self] isVisible in
      self?.isMenuVisible = isVisible
      self?.animateSceneShift()
    }
    if isPad {
      menu.preferredContentSize = CGSize(width: EffectsViewController.popoverWidth, height: menuHeight)
      menu.modalPresentationStyle = .popover
      menu.popoverPresentationController?.sourceView = sender
      menu.popoverPresentationController?.backgroundColor = EffectsViewController.backgroundColor
      menu.popoverPresentationController?.passthroughViews = [contentView]
    }
    // in a narrow window on iPad the popover turns into a sheet
    if let sheet = menu.popoverPresentationController?.adaptiveSheetPresentationController
      ?? menu.sheetPresentationController {
      let fitting = UISheetPresentationController.Detent.Identifier("fitting")
      // just high enough for all tiles; in landscape only the large size exists
      sheet.detents = [.custom(identifier: fitting) { [weak self] context in
        guard let self, context.containerTraitCollection.verticalSizeClass != .compact else { return nil }
        return min(menuHeight, context.maximumDetentValue)
      }, .large()]
      sheet.prefersGrabberVisible = true
      // keep the simulation visible while trying out effects
      sheet.largestUndimmedDetentIdentifier = fitting
    }
    tips.makeWay { [weak self] in self?.present(menu, animated: true) }
  }

  private func animateSceneShift() {
    let old = contentView.sceneShift
    updateSceneShift()
    guard contentView.sceneShift != old else { return }
    UIView.animate(withDuration: 0.4, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
      self.contentView.layoutIfNeeded()
    }
  }

  /// In a narrow window on iPad the menu is a sheet as well.
  private var menuWidth: CGFloat {
    let isSheet = traitCollection.horizontalSizeClass == .compact || UIDevice.current.userInterfaceIdiom == .phone
    return isSheet ? view.bounds.width : EffectsViewController.popoverWidth
  }

  /// Fits the open sheet to a new width or text size. Never called during layout.
  private func refitMenu() {
    guard let menu = presentedViewController as? EffectsViewController, !menu.isBeingDismissed else { return }
    let height = menu.fittingHeight(width: menuWidth)
    guard height != menuHeight else { return }
    menuHeight = height
    if UIDevice.current.userInterfaceIdiom == .pad {
      menu.preferredContentSize = CGSize(width: EffectsViewController.popoverWidth, height: height)
    }
    let sheet = menu.popoverPresentationController?.adaptiveSheetPresentationController ?? menu.sheetPresentationController
    sheet?.animateChanges { sheet?.invalidateDetents() }
    animateSceneShift()
  }

  /// Moves the suns into the middle of the part that the sheet leaves free. The
  /// popover does not span the screen, beside it the end of the scene would show.
  private func updateSceneShift() {
    let isSheet = traitCollection.horizontalSizeClass == .compact && traitCollection.verticalSizeClass == .regular
    let covered = min(menuHeight + view.safeAreaInsets.bottom, view.bounds.height * 0.7)
    contentView.sceneShift = isMenuVisible && isSheet ? (covered / 2).rounded() : 0
  }

  /// The dock works while the effects menu is open, but only one screen can be
  /// presented at a time.
  private func presentReplacingMenu(_ controller: UIViewController) {
    guard let menu = presentedViewController as? EffectsViewController else {
      tips.makeWay { [weak self] in self?.present(controller, animated: true) }
      return
    }
    menu.dismiss(animated: true) { [weak self] in self?.present(controller, animated: true) }
  }

  private func applyEffects() {
    let active = Effect.enabled()
    gameScene?.setEffects(active)
    contentView.effectsButton.setActive(!active.isEmpty)
    contentView.controlDock.isRewindVisible = active.contains(.timeReversal)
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
    contentView.soundButton.setIcon(enabled ? "speaker.wave.2" : "speaker.slash")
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
    presentReplacingMenu(infoVC)
  }

  /// The simulation rests while the solar system is on screen.
  @objc func solarSystemTapped(_ sender: UIButton) {
    tips.makeWay { [weak self] in self?.showSolarSystem() }
  }

  private func showSolarSystem() {
    guard presentedViewController == nil || presentedViewController is EffectsViewController else { return }
    gameScene?.setSound(enabled: false)
    contentView.skView.isPaused = true
    // VoiceOver would still find the controls behind the new screen
    contentView.accessibilityElementsHidden = true
    presentReplacingMenu(SolarSystemViewController { [weak self] in
      self?.contentView.skView.isPaused = false
      self?.contentView.accessibilityElementsHidden = false
      self?.applySoundSetting()
    })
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
    contentView.controlDock.planetCount = gameScene.model.satelliteNodes.count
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
    presentReplacingMenu(alert)
  }

  private func startVideoRecording() {
    guard RPScreenRecorder.shared().isAvailable, !isRecordingStarting else { return }
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    ControlTip.capture.invalidate(reason: .actionPerformed)
    isRecordingStarting = true
    tips.makeWay { [weak self] in self?.recordScreen() }
  }

  private func recordScreen() {
    RPScreenRecorder.shared().startRecording { @Sendable [weak self] error in
      DispatchQueue.main.async { [weak self] in
        self?.isRecordingStarting = false
        guard error == nil else { return }
        self?.isRecording = true
        self?.contentView.captureButton.setRecording(true)
      }
    }
  }

  private func stopVideoRecording() {
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    RPScreenRecorder.shared().stopRecording { @Sendable [weak self] previewVC, _ in
      DispatchQueue.main.async { [weak self] in
        self?.isRecording = false
        self?.contentView.captureButton.setRecording(false)
        if let previewVC = previewVC {
          previewVC.previewControllerDelegate = self
          self?.presentReplacingMenu(previewVC)
        }
      }
    }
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

  func previewControllerDidFinish(_ previewController: RPPreviewViewController) {
    previewController.dismiss(animated: true)
  }
}
