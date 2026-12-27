//  Created by Dominik Hauser on 28.12.21.
//  Copyright © 2021 dasdom. All rights reserved.
//

import UIKit
import SpriteKit

// MARK: - GravitySKView

/// SKView subclass that opts out of UIKit focus navigation.
class GravitySKView: SKView {

  /// A sheet that leaves the scene usable still watches for swipes in the whole
  /// window, which would take the touch away from the planet being launched.
  override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
    if gestureRecognizer is UIPanGestureRecognizer, gestureRecognizer.view !== self { return false }
    return super.gestureRecognizerShouldBegin(gestureRecognizer)
  }

  override func focusItems(in rect: CGRect) -> [any UIFocusItem] { [] }
}

// MARK: - HUDStyle

/// Colours and glass shared by all controls that float above the simulation.
enum HUDStyle {
  static let idle = UIColor.white.withAlphaComponent(0.82)
  /// Same warm light as the suns: everything that is switched on glows in it.
  static let sun = UIColor(red: 1.0, green: 0.78, blue: 0.36, alpha: 1)
  static let ember = UIColor(red: 1.0, green: 0.48, blue: 0.10, alpha: 1)

  static let glassTint = UIColor(red: 0.05, green: 0.06, blue: 0.13, alpha: 0.6)

  /// Dark glass panel around the given content.
  @MainActor
  static func glassPanel(containing content: UIView, inset: CGFloat = 5, radius: CGFloat = 28) -> UIVisualEffectView {
    let effect = UIGlassEffect()
    effect.tintColor = glassTint
    effect.isInteractive = true
    let glass = UIVisualEffectView(effect: effect)
    // the app runs in light appearance, which would turn the glass milky grey
    glass.overrideUserInterfaceStyle = .dark
    glass.translatesAutoresizingMaskIntoConstraints = false
    glass.cornerConfiguration = .uniformCorners(radius: .fixed(radius))

    content.translatesAutoresizingMaskIntoConstraints = false
    glass.contentView.addSubview(content)
    NSLayoutConstraint.activate([
      content.topAnchor.constraint(equalTo: glass.contentView.topAnchor, constant: inset),
      content.leadingAnchor.constraint(equalTo: glass.contentView.leadingAnchor, constant: inset),
      content.bottomAnchor.constraint(equalTo: glass.contentView.bottomAnchor, constant: -inset),
      content.trailingAnchor.constraint(equalTo: glass.contentView.trailingAnchor, constant: -inset),
    ])
    return glass
  }

  /// Thin line that separates groups of controls within a panel.
  @MainActor
  static func divider(isVertical: Bool) -> UIView {
    let line = UIView()
    line.backgroundColor = UIColor.white.withAlphaComponent(0.14)
    if isVertical {
      line.widthAnchor.constraint(equalToConstant: 1).isActive = true
      line.heightAnchor.constraint(equalToConstant: 26).isActive = true
    } else {
      let height = line.heightAnchor.constraint(equalToConstant: 1)
      // gives way while the line is hidden in a stack
      height.priority = UILayoutPriority(999)
      height.isActive = true
    }
    return line
  }

  /// Springy feedback while a control is held down.
  @MainActor
  static func animatePress(of view: UIView, pressed: Bool) {
    UIView.animate(withDuration: pressed ? 0.12 : 0.4, delay: 0,
                   usingSpringWithDamping: pressed ? 1 : 0.5, initialSpringVelocity: 0,
                   options: [.allowUserInteraction, .beginFromCurrentState]) {
      view.transform = pressed ? CGAffineTransform(scaleX: 0.86, y: 0.86) : .identity
    }
  }
}

// MARK: - DockButton

/// Icon-only button of the HUD. Outlined while idle; when active the icon is
/// filled and lights up like a small sun.
final class DockButton: UIButton {

  static let regularWidth: CGFloat = 46
  static let compactWidth: CGFloat = 38

  private var icon: String
  private let activeIcon: String
  /// Drawn icon for things that have no system symbol.
  private let customImage: UIImage?
  private var isActive = false
  private let glow = CAGradientLayer()
  private var widthConstraint: NSLayoutConstraint!

  init(icon: String = "", activeIcon: String? = nil, image: UIImage? = nil,
       accessibilityLabel label: String.LocalizationValue) {
    self.icon = icon
    self.activeIcon = activeIcon ?? icon
    customImage = image
    super.init(frame: .zero)
    accessibilityLabel = String(localized: label)
    translatesAutoresizingMaskIntoConstraints = false

    glow.type = .radial
    glow.startPoint = CGPoint(x: 0.5, y: 0.5)
    glow.endPoint = CGPoint(x: 1, y: 1)
    glow.colors = [
      HUDStyle.ember.withAlphaComponent(0.55).cgColor,
      HUDStyle.ember.withAlphaComponent(0.22).cgColor,
      HUDStyle.ember.withAlphaComponent(0).cgColor,
    ]
    glow.locations = [0, 0.4, 1]
    glow.opacity = 0
    layer.insertSublayer(glow, at: 0)

    widthConstraint = widthAnchor.constraint(equalToConstant: DockButton.regularWidth)
    NSLayoutConstraint.activate([
      widthConstraint,
      heightAnchor.constraint(equalToConstant: 46),
    ])
    updateIcon()
  }

  required init?(coder: NSCoder) { fatalError() }

  var isCompact = false {
    didSet { widthConstraint.constant = isCompact ? DockButton.compactWidth : DockButton.regularWidth }
  }

  override var isHighlighted: Bool {
    didSet {
      guard isHighlighted != oldValue else { return }
      HUDStyle.animatePress(of: self, pressed: isHighlighted)
    }
  }

  func setIcon(_ icon: String) {
    self.icon = icon
    updateIcon()
  }

  func setActive(_ active: Bool) {
    isActive = active
    updateIcon()
    // implicit layer animation
    glow.opacity = active ? 1 : 0
  }

  private func updateIcon() {
    var config = UIButton.Configuration.plain()
    config.contentInsets = .zero
    config.image = customImage ?? UIImage(systemName: isActive ? activeIcon : icon)?.withConfiguration(
      UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)
    )
    config.baseForegroundColor = isActive ? HUDStyle.sun : HUDStyle.idle
    configuration = config
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let side = min(bounds.width, bounds.height)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    glow.frame = CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
    glow.cornerRadius = side / 2
    CATransaction.commit()
  }

  /// A sun with two planets on their orbits.
  static func solarSystemIcon() -> UIImage {
    UIGraphicsImageRenderer(size: CGSize(width: 26, height: 26)).image { renderer in
      let context = renderer.cgContext
      func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> CGRect {
        CGRect(x: 13 + x - radius, y: 13 + y - radius, width: 2 * radius, height: 2 * radius)
      }
      UIColor.black.set()
      context.fillEllipse(in: circle(0, 0, 3))
      context.setLineWidth(1.4)
      context.strokeEllipse(in: circle(0, 0, 6.6))
      context.strokeEllipse(in: circle(0, 0, 11))
      for planet in [circle(4.7, -4.7, 1.9), circle(-9.5, 5.5, 2.3)] {
        context.setBlendMode(.clear)
        context.fillEllipse(in: planet.insetBy(dx: -1.4, dy: -1.4))
        context.setBlendMode(.normal)
        context.fillEllipse(in: planet)
      }
    }.withRenderingMode(.alwaysTemplate)
  }

  /// A satellite with two solar panels, flying to the upper right.
  static func satelliteIcon() -> UIImage {
    UIGraphicsImageRenderer(size: CGSize(width: 26, height: 26)).image { renderer in
      let context = renderer.cgContext
      context.translateBy(x: 13, y: 13)
      context.rotate(by: -.pi / 4)
      UIColor.black.set()
      UIBezierPath(roundedRect: CGRect(x: -2.6, y: -3.8, width: 5.2, height: 7.6), cornerRadius: 1.4).fill()
      context.setLineWidth(1.4)
      for side in [-1.0, 1.0] {
        context.move(to: CGPoint(x: side * 2.6, y: 0))
        context.addLine(to: CGPoint(x: side * 5, y: 0))
        context.stroke(CGRect(x: side * 8.2 - 3.2, y: -2.8, width: 6.4, height: 5.6))
        context.move(to: CGPoint(x: side * 8.2, y: -2.8))
        context.addLine(to: CGPoint(x: side * 8.2, y: 2.8))
        context.strokePath()
      }
    }.withRenderingMode(.alwaysTemplate)
  }
}

// MARK: - MenuButton

/// Button that knows whether its menu is open.
class MenuButton: UIButton {

  /// True from opening the button's menu until it has faded out.
  private(set) var isShowingMenu = false
  var onMenuClosed: (() -> Void)?

  override func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                       willDisplayMenuFor configuration: UIContextMenuConfiguration,
                                       animator: (any UIContextMenuInteractionAnimating)?) {
    super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
    isShowingMenu = true
  }

  override func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                       willEndFor configuration: UIContextMenuConfiguration,
                                       animator: (any UIContextMenuInteractionAnimating)?) {
    super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
    let closed = { [weak self] in
      self?.isShowingMenu = false
      self?.onMenuClosed?()
    }
    if let animator { animator.addCompletion { closed() } } else { closed() }
  }
}

// MARK: - ShutterButton

/// Camera shutter in the middle of the dock. The white core turns into a
/// pulsing red stop square while a video is being recorded.
final class ShutterButton: UIButton {

  private static let diameter: CGFloat = 46
  private let ring = UIView()
  private let core = UIView()
  private var isRecording = false

  init() {
    super.init(frame: .zero)
    accessibilityLabel = String(localized: "Capture")
    translatesAutoresizingMaskIntoConstraints = false

    ring.layer.borderColor = UIColor.white.cgColor
    ring.layer.borderWidth = 2.5
    ring.layer.cornerRadius = ShutterButton.diameter / 2
    for view in [ring, core] {
      view.isUserInteractionEnabled = false
      addSubview(view)
    }
    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: ShutterButton.diameter),
      heightAnchor.constraint(equalToConstant: ShutterButton.diameter),
    ])
    ring.frame = CGRect(x: 0, y: 0, width: ShutterButton.diameter, height: ShutterButton.diameter)
    layoutCore(recording: false)
    // UIKit drops running animations when the app goes to the background
    NotificationCenter.default.addObserver(self, selector: #selector(updatePulse),
                                           name: UIApplication.willEnterForegroundNotification, object: nil)
  }

  required init?(coder: NSCoder) { fatalError() }

  override var isHighlighted: Bool {
    didSet {
      guard isHighlighted != oldValue else { return }
      HUDStyle.animatePress(of: core, pressed: isHighlighted)
    }
  }

  func setRecording(_ recording: Bool) {
    accessibilityLabel = recording ? String(localized: "Stop recording") : String(localized: "Capture")
    isRecording = recording
    UIView.animate(withDuration: 0.3) { self.layoutCore(recording: recording) }
    updatePulse()
  }

  /// A view animation on purpose: the glass around the dock does not show
  /// explicit layer animations.
  @objc private func updatePulse() {
    core.layer.removeAnimation(forKey: "opacity")
    core.alpha = 1
    guard isRecording, !UIAccessibility.isReduceMotionEnabled else { return }
    // not from the current state: back from the background that would still be 0.45
    UIView.animate(withDuration: 0.7, delay: 0, options: [.repeat, .autoreverse, .allowUserInteraction]) {
      self.core.alpha = 0.45
    }
  }

  private func layoutCore(recording: Bool) {
    let side: CGFloat = recording ? 18 : 35
    // bounds and center stay valid while the press transform is applied
    core.bounds = CGRect(x: 0, y: 0, width: side, height: side)
    core.center = CGPoint(x: ShutterButton.diameter / 2, y: ShutterButton.diameter / 2)
    core.layer.cornerRadius = recording ? 5 : side / 2
    core.backgroundColor = recording ? .systemRed : .white
  }
}

// MARK: - SunPickerView

/// Selector for the number of gravity centres. Every segment shows its suns
/// instead of a digit; the chosen ones shine.
/// Has no background of its own; it lives inside the control dock.
final class SunPickerView: UIView {

  let button1: UIButton
  let button2: UIButton
  let button3: UIButton

  var selectedIndex: Int = 0 {
    didSet {
      updateSegments()
      positionSelection(animated: true)
    }
  }

  private let selectionView = UIView()
  private let stackView: UIStackView

  override init(frame: CGRect) {
    button1 = SunPickerView.makeSegment(accessibilityLabel: "1 sun")
    button2 = SunPickerView.makeSegment(accessibilityLabel: "2 suns")
    button3 = SunPickerView.makeSegment(accessibilityLabel: "3 suns")

    stackView = UIStackView(arrangedSubviews: [button1, button2, button3])
    stackView.axis = .horizontal
    stackView.distribution = .fillEqually
    stackView.translatesAutoresizingMaskIntoConstraints = false

    super.init(frame: frame)
    translatesAutoresizingMaskIntoConstraints = false

    selectionView.backgroundColor = HUDStyle.ember.withAlphaComponent(0.2)
    selectionView.layer.borderColor = HUDStyle.sun.withAlphaComponent(0.35).cgColor
    selectionView.layer.borderWidth = 1
    selectionView.isUserInteractionEnabled = false
    addSubview(selectionView)
    addSubview(stackView)

    NSLayoutConstraint.activate([
      stackView.topAnchor.constraint(equalTo: topAnchor),
      stackView.leadingAnchor.constraint(equalTo: leadingAnchor),
      stackView.bottomAnchor.constraint(equalTo: bottomAnchor),
      stackView.trailingAnchor.constraint(equalTo: trailingAnchor),
      button1.widthAnchor.constraint(equalToConstant: 46),
      button1.heightAnchor.constraint(equalToConstant: 38),
    ])
    updateSegments()
  }

  required init?(coder: NSCoder) { fatalError() }

  override func layoutSubviews() {
    super.layoutSubviews()
    positionSelection(animated: false)
  }

  /// The capsule is slimmer than the recommended 44 points, so accept touches slightly outside.
  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    bounds.insetBy(dx: 0, dy: -3).contains(point)
  }

  private static func makeSegment(accessibilityLabel label: String.LocalizationValue) -> UIButton {
    var config = UIButton.Configuration.plain()
    config.contentInsets = .zero
    let btn = UIButton(configuration: config)
    btn.accessibilityLabel = String(localized: label)
    btn.translatesAutoresizingMaskIntoConstraints = false
    return btn
  }

  private func updateSegments() {
    for (i, btn) in [button1, button2, button3].enumerated() {
      let selected = i == selectedIndex
      btn.configuration?.image = SunPickerView.sunImage(count: i + 1, shining: selected)
      btn.accessibilityTraits = selected ? [.button, .selected] : .button
    }
  }

  /// One to three little suns, glowing or as pale discs.
  private static func sunImage(count: Int, shining: Bool) -> UIImage {
    let size = CGSize(width: 44, height: 36)
    let radius: CGFloat = [7, 5.5, 4.8][count - 1]
    let offsets: [CGPoint]
    switch count {
    case 1: offsets = [.zero]
    case 2: offsets = [CGPoint(x: -7.5, y: 0), CGPoint(x: 7.5, y: 0)]
    default: offsets = [CGPoint(x: 0, y: -6), CGPoint(x: -7, y: 5.5), CGPoint(x: 7, y: 5.5)]
    }

    func fill(_ colors: [UIColor], radius: CGFloat, at center: CGPoint, in context: CGContext) {
      guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: colors.map(\.cgColor) as CFArray, locations: nil) else { return }
      context.saveGState()
      context.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
      context.clip()
      context.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                                 endCenter: center, endRadius: radius, options: [])
      context.restoreGState()
    }

    let image = UIGraphicsImageRenderer(size: size).image { renderer in
      let context = renderer.cgContext
      let centers = offsets.map { CGPoint(x: size.width / 2 + $0.x, y: size.height / 2 + $0.y) }
      if shining {
        for center in centers {
          fill([HUDStyle.ember.withAlphaComponent(0.6), HUDStyle.ember.withAlphaComponent(0)],
               radius: radius * 2, at: center, in: context)
        }
      }
      for center in centers {
        let colors = shining
          ? [UIColor(red: 1, green: 0.98, blue: 0.86, alpha: 1), HUDStyle.sun, HUDStyle.ember]
          : [UIColor(white: 0.85, alpha: 1), UIColor(white: 0.55, alpha: 1)]
        fill(colors, radius: radius, at: center, in: context)
      }
    }
    return image.withRenderingMode(.alwaysOriginal)
  }

  private func positionSelection(animated: Bool) {
    guard stackView.frame.width > 0 else { return }
    stackView.layoutIfNeeded()

    let frame = [button1, button2, button3][selectedIndex].frame
    let update = {
      self.selectionView.frame = frame
      self.selectionView.layer.cornerRadius = frame.height / 2
    }
    if animated {
      UIView.animate(withDuration: 0.35, delay: 0,
                     usingSpringWithDamping: 0.75, initialSpringVelocity: 0,
                     animations: update)
    } else {
      update()
    }
  }
}

// MARK: - ControlDock

/// One dark glass panel with all controls. A single row where there is room:
/// suns | speed · learning · effects · (capture) · sound · info | planets · clear | solar system
/// On a narrow screen suns and planets move into a row above the tools.
final class ControlDock: UIView {

  let sunPickerView  = SunPickerView()
  let rewindButton   = DockButton(icon: "backward", activeIcon: "backward.fill", accessibilityLabel: "Hold to rewind")
  let speedButton    = DockButton(icon: "forward", activeIcon: "forward.fill", accessibilityLabel: "Fast forward")
  let learningButton = DockButton(icon: "graduationcap", activeIcon: "graduationcap.fill",
                                  accessibilityLabel: "Learning mode")
  let effectsButton  = DockButton(icon: "sparkles", accessibilityLabel: "Effects")
  let captureButton  = ShutterButton()
  let soundButton    = DockButton(icon: "speaker.wave.2", accessibilityLabel: "Sound")
  let infoButton     = DockButton(icon: "info.circle", accessibilityLabel: "Info")
  let clearButton    = DockButton(icon: "trash", accessibilityLabel: "Clear")
  let solarSystemButton = DockButton(image: DockButton.solarSystemIcon(), accessibilityLabel: "Solar system")

  private let countLabel = UILabel()
  private let rows = UIStackView()
  private let upperRow = UIStackView()
  private let lowerRow = UIStackView()
  private var narrowWidth: NSLayoutConstraint!

  private enum Arrangement { case oneRow, twoRows, compact }
  private var arrangement: Arrangement?

  private static let inset: CGFloat = 5
  private static let spacing: CGFloat = 2
  /// Seven controls side by side with regular (non-compact) buttons.
  private static let regularWidth: CGFloat = 7 * DockButton.regularWidth + 6 * spacing + 2 * inset

  var planetCount = 0 { didSet { if planetCount != oldValue { updateCount() } } }

  /// Only visible while the time reversal effect is switched on.
  var isRewindVisible = false {
    didSet {
      rewindButton.isHidden = !isRewindVisible
      arrange()
    }
  }

  /// Width that the dock may take up at most.
  var availableWidth: CGFloat = 0 { didSet { if availableWidth != oldValue { arrange() } } }

  override init(frame: CGRect) {
    super.init(frame: frame)
    translatesAutoresizingMaskIntoConstraints = false
    rewindButton.isHidden = true

    countLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
    countLabel.textColor = HUDStyle.idle
    countLabel.textAlignment = .right
    countLabel.adjustsFontSizeToFitWidth = true
    countLabel.minimumScaleFactor = 0.6
    countLabel.accessibilityIdentifier = "planet.count"
    countLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    // room for two digits, so that nothing moves while planets come and go
    let widest = (ControlDock.countText(88) as NSString).size(withAttributes: [.font: countLabel.font!]).width
    let countWidth = countLabel.widthAnchor.constraint(equalToConstant: widest.rounded(.up) + 6)
    countWidth.priority = .defaultHigh
    updateCount()

    rows.axis = .vertical
    for row in [upperRow, lowerRow] {
      row.alignment = .center
      row.spacing = ControlDock.spacing
    }
    let glass = HUDStyle.glassPanel(containing: rows, inset: ControlDock.inset)
    addSubview(glass)
    narrowWidth = widthAnchor.constraint(equalToConstant: 0)
    NSLayoutConstraint.activate([
      countWidth,
      glass.topAnchor.constraint(equalTo: topAnchor),
      glass.leadingAnchor.constraint(equalTo: leadingAnchor),
      glass.bottomAnchor.constraint(equalTo: bottomAnchor),
      glass.trailingAnchor.constraint(equalTo: trailingAnchor),
    ])
  }

  required init?(coder: NSCoder) { fatalError() }

  private static func countText(_ count: Int) -> String { String(localized: "\(count) planets") }

  private func updateCount() { countLabel.text = ControlDock.countText(planetCount) }

  /// Width of the single row, which has to fit without squeezing anything.
  private var oneRowWidth: CGFloat {
    let buttons: CGFloat = isRewindVisible ? 12 : 11
    let count = (ControlDock.countText(88) as NSString).size(withAttributes: [.font: countLabel.font!]).width + 7
    // buttons (three of them suns), count, three dividers with their margins
    return buttons * DockButton.regularWidth + count + 3 * 13 + buttons * ControlDock.spacing + 2 * ControlDock.inset
  }

  private func arrange() {
    guard availableWidth > 0 else { return }
    let new: Arrangement = availableWidth >= oneRowWidth ? .oneRow
      : availableWidth >= ControlDock.regularWidth ? .twoRows : .compact
    guard new != arrangement else {
      narrowWidth.constant = min(availableWidth, 380)
      return
    }
    arrangement = new
    // the buttons may still be too wide for the new width
    narrowWidth.isActive = false

    for row in [rows, upperRow, lowerRow] { row.arrangedSubviews.forEach { $0.removeFromSuperview() } }
    for button in [rewindButton, speedButton, learningButton, effectsButton, soundButton, infoButton, clearButton,
                   solarSystemButton] {
      button.isCompact = new == .compact
    }
    let tools = [speedButton, learningButton, effectsButton, captureButton, soundButton, infoButton]
    if new == .oneRow {
      fill(lowerRow, [sunPickerView, HUDStyle.divider(isVertical: true), rewindButton] + tools
        + [HUDStyle.divider(isVertical: true), countLabel, clearButton, HUDStyle.divider(isVertical: true),
           solarSystemButton])
      for (index, view) in lowerRow.arrangedSubviews.enumerated() where view is DockButton == false {
        guard view !== captureButton, view !== countLabel, view !== sunPickerView else { continue }
        lowerRow.setCustomSpacing(6, after: view)
        lowerRow.setCustomSpacing(6, after: lowerRow.arrangedSubviews[index - 1])
      }
      lowerRow.distribution = .fill
      rows.spacing = 0
      rows.addArrangedSubview(lowerRow)
    } else {
      // the empty view takes the room between suns and planets
      fill(upperRow, [sunPickerView, UIView(), rewindButton, countLabel, clearButton])
      fill(lowerRow, tools + [solarSystemButton])
      lowerRow.distribution = .equalSpacing
      rows.spacing = 3
      [upperRow, HUDStyle.divider(isVertical: false), lowerRow].forEach(rows.addArrangedSubview)
    }
    narrowWidth.constant = min(availableWidth, 380)
    narrowWidth.isActive = new != .oneRow
  }

  private func fill(_ row: UIStackView, _ views: [UIView]) { views.forEach(row.addArrangedSubview) }
}

// MARK: - GameView

class GameView: UIView {

  let skView: GravitySKView
  let controlDock = ControlDock()
  let learningLegend = LearningLegendView()

  /// Moves the simulation up by this many points, away from a sheet.
  var sceneShift: CGFloat = 0 {
    didSet { if sceneShift != oldValue { setNeedsLayout() } }
  }

  var speedButton:   DockButton    { controlDock.speedButton }
  var captureButton: ShutterButton { controlDock.captureButton }
  var clearButton:   DockButton    { controlDock.clearButton }
  var learningButton: DockButton   { controlDock.learningButton }
  var soundButton:   DockButton    { controlDock.soundButton }
  var infoButton:    DockButton    { controlDock.infoButton }
  var effectsButton: DockButton    { controlDock.effectsButton }
  var rewindButton:  DockButton    { controlDock.rewindButton }
  var sunPickerView: SunPickerView { controlDock.sunPickerView }
  var solarSystemButton: DockButton { controlDock.solarSystemButton }

  override init(frame: CGRect) {

    skView = GravitySKView(frame: frame)
    skView.isMultipleTouchEnabled = true

    super.init(frame: frame)
    backgroundColor = .black

    skView.ignoresSiblingOrder = true
    skView.preferredFramesPerSecond = 120

    addSubview(skView)
    addSubview(controlDock)
    addSubview(learningLegend)
    NSLayoutConstraint.activate([
      // ── Bottom-centre: control dock ───────────────────────────
      controlDock.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -12),
      controlDock.centerXAnchor.constraint(equalTo: centerXAnchor),

      // ── Top-centre: learning mode legend ──────────────────────
      learningLegend.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 12),
      learningLegend.centerXAnchor.constraint(equalTo: centerXAnchor),
      learningLegend.leadingAnchor.constraint(greaterThanOrEqualTo: safeAreaLayoutGuide.leadingAnchor, constant: 16),
    ])
  }

  required init?(coder: NSCoder) { fatalError() }

  override func layoutSubviews() {
    controlDock.availableWidth = safeAreaLayoutGuide.layoutFrame.width - 20
    super.layoutSubviews()
    if skView.bounds.size != bounds.size { skView.bounds.size = bounds.size }
    skView.center = CGPoint(x: bounds.midX, y: bounds.midY - sceneShift)
  }
}

// MARK: - LearningLegendView

/// Glass capsule at the top that explains what the learning mode shows.
final class LearningLegendView: UIVisualEffectView {

  private let label = UILabel()

  init() {
    let effect = UIGlassEffect()
    effect.tintColor = HUDStyle.glassTint
    super.init(effect: effect)
    translatesAutoresizingMaskIntoConstraints = false
    cornerConfiguration = .uniformCorners(radius: 18)
    // dark glass like the dock, although the app runs in light appearance
    overrideUserInterfaceStyle = .dark
    isHidden = true

    label.translatesAutoresizingMaskIntoConstraints = false
    label.numberOfLines = 0
    label.textAlignment = .center
    label.textColor = UIColor.white.withAlphaComponent(0.85)
    label.font = UIFont.preferredFont(forTextStyle: .footnote)
    label.adjustsFontForContentSizeCategory = true
    contentView.addSubview(label)

    NSLayoutConstraint.activate([
      label.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
      label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
      label.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
      label.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
    ])
  }

  required init?(coder: NSCoder) { fatalError() }

  func show(sunCount: Int) {
    label.text = sunCount == 1
      ? String(localized: "Arrow: velocity · T: orbital period\nAreas: equal times, equal areas (Kepler)")
      : String(localized: "Arrow: velocity · T: measured orbital period\nKepler's areas need a single sun")
    isHidden = false
  }

  func hide() {
    isHidden = true
  }
}
