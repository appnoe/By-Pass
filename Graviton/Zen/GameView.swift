//  Created by Dominik Hauser on 28.12.21.
//  Copyright © 2021 dasdom. All rights reserved.
//

import UIKit
import SpriteKit

// MARK: - GravitySKView

/// SKView subclass that opts out of UIKit focus navigation.
class GravitySKView: SKView {
  override func focusItems(in rect: CGRect) -> [any UIFocusItem] { [] }
}

// MARK: - DockButton

/// Icon-only button for the control dock (40×44, 34×44 when compact). Inactive icons are dimmed.
final class DockButton: UIButton {

  private var widthConstraint: NSLayoutConstraint!

  init(icon: String, accessibilityLabel label: String.LocalizationValue) {
    super.init(frame: .zero)
    var config = UIButton.Configuration.plain()
    config.image = UIImage(systemName: icon)?.withConfiguration(
      UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)
    )
    config.baseForegroundColor = DockButton.inactiveColor
    configuration = config
    accessibilityLabel = String(localized: label)
    translatesAutoresizingMaskIntoConstraints = false
    widthConstraint = widthAnchor.constraint(equalToConstant: 40)
    NSLayoutConstraint.activate([
      widthConstraint,
      heightAnchor.constraint(equalToConstant: 44),
    ])
  }

  required init?(coder: NSCoder) { fatalError() }

  var isCompact = false {
    didSet { widthConstraint.constant = isCompact ? 34 : 40 }
  }

  static let inactiveColor = UIColor.white.withAlphaComponent(0.6)

  func setIcon(_ icon: String) {
    var config = configuration ?? .plain()
    config.image = UIImage(systemName: icon)?.withConfiguration(
      UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)
    )
    configuration = config
  }

  func setActive(_ active: Bool) {
    var config = configuration ?? .plain()
    config.baseForegroundColor = active ? .white : DockButton.inactiveColor
    configuration = config
    UIView.animate(withDuration: 0.2) {
      self.backgroundColor = active ? UIColor.white.withAlphaComponent(0.18) : .clear
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    layer.cornerRadius = bounds.height / 2
  }
}

// MARK: - SunPickerView

/// Segmented 1 | 2 | 3 selector for the number of gravity centres.
/// Has no background of its own; it lives inside a glass group of the dock.
final class SunPickerView: UIView {

  let button1: UIButton
  let button2: UIButton
  let button3: UIButton

  var selectedIndex: Int = 0 {
    didSet { positionSelection(animated: true) }
  }

  private let selectionView = UIView()
  private let stackView: UIStackView
  private var segmentWidth: NSLayoutConstraint!

  var isCompact = false {
    didSet { segmentWidth.constant = isCompact ? 30 : 36 }
  }

  override init(frame: CGRect) {
    button1 = SunPickerView.makeSegment("1", accessibilityLabel: "1 sun")
    button2 = SunPickerView.makeSegment("2", accessibilityLabel: "2 suns")
    button3 = SunPickerView.makeSegment("3", accessibilityLabel: "3 suns")

    stackView = UIStackView(arrangedSubviews: [button1, button2, button3])
    stackView.axis = .horizontal
    stackView.distribution = .fillEqually
    stackView.translatesAutoresizingMaskIntoConstraints = false

    super.init(frame: frame)
    translatesAutoresizingMaskIntoConstraints = false

    selectionView.backgroundColor = UIColor.white.withAlphaComponent(0.18)
    selectionView.isUserInteractionEnabled = false
    addSubview(selectionView)
    addSubview(stackView)

    segmentWidth = button1.widthAnchor.constraint(equalToConstant: 36)
    NSLayoutConstraint.activate([
      stackView.topAnchor.constraint(equalTo: topAnchor),
      stackView.leadingAnchor.constraint(equalTo: leadingAnchor),
      stackView.bottomAnchor.constraint(equalTo: bottomAnchor),
      stackView.trailingAnchor.constraint(equalTo: trailingAnchor),
      segmentWidth,
      button1.heightAnchor.constraint(equalToConstant: 44),
    ])
  }

  required init?(coder: NSCoder) { fatalError() }

  override func layoutSubviews() {
    super.layoutSubviews()
    positionSelection(animated: false)
  }

  private static func makeSegment(_ title: String, accessibilityLabel label: String.LocalizationValue) -> UIButton {
    var config = UIButton.Configuration.plain()
    config.title = title
    config.contentInsets = .zero
    config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
      var out = incoming
      out.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
      return out
    }
    let btn = UIButton(configuration: config)
    btn.accessibilityLabel = String(localized: label)
    btn.translatesAutoresizingMaskIntoConstraints = false
    return btn
  }

  private func positionSelection(animated: Bool) {
    let buttons = [button1, button2, button3]
    for (i, btn) in buttons.enumerated() {
      var config = btn.configuration ?? .plain()
      config.baseForegroundColor = i == selectedIndex ? .white : DockButton.inactiveColor
      btn.configuration = config
      btn.accessibilityTraits = i == selectedIndex ? [.button, .selected] : .button
    }
    guard stackView.frame.width > 0 else { return }
    stackView.layoutIfNeeded()

    let frame = buttons[selectedIndex].frame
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

/// Floating Liquid-Glass dock that bundles all HUD controls:
/// [ 1 | 2 | 3 ]  [ speed · capture · clear ]  [ learning · sound · info ]
///
/// The groups are separate glass capsules inside one UIGlassContainerEffect,
/// so they are rendered together with consistent lighting and refraction.
final class ControlDock: UIView {

  let sunPickerView = SunPickerView()
  let speedButton   = DockButton(icon: "forward.fill",   accessibilityLabel: "Fast forward")
  let captureButton = DockButton(icon: "camera.fill",    accessibilityLabel: "Capture")
  let clearButton   = DockButton(icon: "trash.fill",     accessibilityLabel: "Clear")
  let learningButton = DockButton(icon: "graduationcap.fill", accessibilityLabel: "Learning mode")
  let soundButton   = DockButton(icon: "speaker.wave.2.fill", accessibilityLabel: "Sound")
  let infoButton    = DockButton(icon: "info.circle",    accessibilityLabel: "Info")

  override init(frame: CGRect) {
    super.init(frame: frame)
    translatesAutoresizingMaskIntoConstraints = false

    let containerEffect = UIGlassContainerEffect()
    // Merge distance below the gap between groups: rendered together, shapes stay separate
    containerEffect.spacing = 4
    let container = UIVisualEffectView(effect: containerEffect)
    container.translatesAutoresizingMaskIntoConstraints = false
    addSubview(container)

    let groups = [
      ControlDock.glassGroup(containing: [sunPickerView]),
      ControlDock.glassGroup(containing: [speedButton, captureButton, clearButton]),
      ControlDock.glassGroup(containing: [learningButton, soundButton, infoButton]),
    ]
    row = UIStackView(arrangedSubviews: groups)
    row.axis = .horizontal
    row.spacing = 8
    row.translatesAutoresizingMaskIntoConstraints = false
    container.contentView.addSubview(row)

    NSLayoutConstraint.activate([
      container.topAnchor.constraint(equalTo: topAnchor),
      container.leadingAnchor.constraint(equalTo: leadingAnchor),
      container.bottomAnchor.constraint(equalTo: bottomAnchor),
      container.trailingAnchor.constraint(equalTo: trailingAnchor),

      row.topAnchor.constraint(equalTo: container.contentView.topAnchor),
      row.leadingAnchor.constraint(equalTo: container.contentView.leadingAnchor),
      row.bottomAnchor.constraint(equalTo: container.contentView.bottomAnchor),
      row.trailingAnchor.constraint(equalTo: container.contentView.trailingAnchor),
    ])
  }

  required init?(coder: NSCoder) { fatalError() }

  private var row: UIStackView!

  /// Narrower buttons so that the dock fits on 375–402 point wide iPhones.
  var isCompact = false {
    didSet {
      guard isCompact != oldValue else { return }
      sunPickerView.isCompact = isCompact
      for button in [speedButton, captureButton, clearButton, learningButton, soundButton, infoButton] {
        button.isCompact = isCompact
      }
      row.spacing = isCompact ? 6 : 8
    }
  }

  /// Width of the dock with regular (non-compact) buttons.
  static let regularWidth: CGFloat = 3 * 36 + 6 + 2 * (3 * 40 + 2 * 2 + 6) + 2 * 8

  /// One interactive glass capsule with the given controls laid out in a row.
  static func glassGroup(containing views: [UIView]) -> UIVisualEffectView {
    let effect = UIGlassEffect()
    effect.tintColor = UIColor.white.withAlphaComponent(0.06)
    effect.isInteractive = true
    let glass = UIVisualEffectView(effect: effect)
    glass.translatesAutoresizingMaskIntoConstraints = false
    glass.cornerConfiguration = .capsule()

    let stack = UIStackView(arrangedSubviews: views)
    stack.axis = .horizontal
    stack.spacing = 2
    stack.translatesAutoresizingMaskIntoConstraints = false
    glass.contentView.addSubview(stack)

    let inset: CGFloat = 3
    NSLayoutConstraint.activate([
      stack.topAnchor.constraint(equalTo: glass.contentView.topAnchor, constant: inset),
      stack.leadingAnchor.constraint(equalTo: glass.contentView.leadingAnchor, constant: inset),
      stack.bottomAnchor.constraint(equalTo: glass.contentView.bottomAnchor, constant: -inset),
      stack.trailingAnchor.constraint(equalTo: glass.contentView.trailingAnchor, constant: -inset),
    ])
    return glass
  }
}

// MARK: - GameView

class GameView: UIView {

  let skView: GravitySKView
  let satellitesCountLabel: UILabel
  let controlDock = ControlDock()
  let learningLegend = LearningLegendView()
  let effectsButton = DockButton(icon: "sparkles", accessibilityLabel: "Effects")
  /// Only visible while the time reversal effect is switched on.
  let rewindButton = DockButton(icon: "backward.fill", accessibilityLabel: "Hold to rewind")

  var sunPickerView: SunPickerView { controlDock.sunPickerView }
  var speedButton:   DockButton    { controlDock.speedButton }
  var captureButton: DockButton    { controlDock.captureButton }
  var clearButton:   DockButton    { controlDock.clearButton }
  var learningButton: DockButton   { controlDock.learningButton }
  var soundButton:   DockButton    { controlDock.soundButton }
  var infoButton:    DockButton    { controlDock.infoButton }

  override init(frame: CGRect) {

    skView = GravitySKView(frame: frame)
    skView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    skView.isMultipleTouchEnabled = true

    satellitesCountLabel = UILabel()
    satellitesCountLabel.translatesAutoresizingMaskIntoConstraints = false
    satellitesCountLabel.text = "0"
    satellitesCountLabel.textColor = UIColor.white.withAlphaComponent(0.4)
    satellitesCountLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)

    super.init(frame: frame)

    skView.ignoresSiblingOrder = true
    skView.preferredFramesPerSecond = 120

    addSubview(skView)
    addSubview(controlDock)
    addSubview(satellitesCountLabel)
    addSubview(learningLegend)
    rewindButton.isHidden = true
    let effectsGroup = ControlDock.glassGroup(containing: [rewindButton, effectsButton])
    addSubview(effectsGroup)

    NSLayoutConstraint.activate([
      // ── Bottom-centre: control dock ───────────────────────────
      controlDock.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -12),
      controlDock.centerXAnchor.constraint(equalTo: centerXAnchor),
      controlDock.leadingAnchor.constraint(greaterThanOrEqualTo: safeAreaLayoutGuide.leadingAnchor, constant: 10),

      // ── Planet count, just above the dock ─────────────────────
      satellitesCountLabel.bottomAnchor.constraint(equalTo: controlDock.topAnchor, constant: -8),
      satellitesCountLabel.centerXAnchor.constraint(equalTo: controlDock.centerXAnchor),

      // ── Effects, above the right end of the dock ──────────────
      effectsGroup.bottomAnchor.constraint(equalTo: controlDock.topAnchor, constant: -8),
      effectsGroup.trailingAnchor.constraint(equalTo: controlDock.trailingAnchor),

      // ── Top-centre: learning mode legend ──────────────────────
      learningLegend.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 12),
      learningLegend.centerXAnchor.constraint(equalTo: centerXAnchor),
      learningLegend.leadingAnchor.constraint(greaterThanOrEqualTo: safeAreaLayoutGuide.leadingAnchor, constant: 16),
    ])
  }

  required init?(coder: NSCoder) { fatalError() }

  override func layoutSubviews() {
    controlDock.isCompact = safeAreaLayoutGuide.layoutFrame.width - 20 < ControlDock.regularWidth
    super.layoutSubviews()
  }
}

// MARK: - LearningLegendView

/// Glass capsule at the top that explains what the learning mode shows.
final class LearningLegendView: UIVisualEffectView {

  private let label = UILabel()

  init() {
    let effect = UIGlassEffect()
    effect.tintColor = UIColor.white.withAlphaComponent(0.06)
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
