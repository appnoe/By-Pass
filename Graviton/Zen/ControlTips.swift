import SwiftUI
import TipKit
import UIKit

/// Explains a control whose icon alone does not tell what it can do.
struct ControlTip: Tip {
  let id: String
  let titleText: LocalizedStringResource
  let messageText: LocalizedStringResource

  var title: Text { Text(titleText) }
  /// Brighter than TipKit's grey, which is hard to read on the dark glass.
  var message: Text? { Text(messageText).foregroundStyle(.white.opacity(0.8)) }

  static let effects = ControlTip(
    id: "effects", titleText: "Try cosmic effects",
    messageText: "Black holes, supernovas, comets: switch on whatever you like, also several at once.")
  static let solarSystem = ControlTip(
    id: "solarSystem", titleText: "Visit our solar system",
    messageText: "Fly to the planets and see how far apart they really are.")
  static let capture = ControlTip(
    id: "capture", titleText: "Photo or video",
    messageText: "Tap for a photo. Touch and hold to record a video.")
  static let learningMode = ControlTip(
    id: "learningMode", titleText: "See the physics",
    messageText: "Learning mode shows velocities, orbital periods and Kepler's areas.")

  static let time = ControlTip(
    id: "solar.time", titleText: "Speed up time",
    messageText: "Up to a year per second. Here you also get back to today.")
  static let view = ControlTip(
    id: "solar.view", titleText: "See more",
    messageText: "Habitable zone, light travel time, real satellites: show whatever interests you.")
  // on the tiles behind the view button
  static let satellites = ControlTip(
    id: "solar.view.satellites", titleText: "Real satellites",
    messageText: "See where the ISS and the GPS satellites are right now. Starlink is right next to it.")
  static let webb = ControlTip(
    id: "solar.view.webb", titleText: "Visit James Webb",
    messageText: "The space telescope circles a point far behind the Moon.")
  static let lightTime = ControlTip(
    id: "solar.view.lightTime", titleText: "Follow the light",
    messageText: "Rings show how long sunlight travels to the planets.")
  static let heliopause = ControlTip(
    id: "solar.view.heliopause", titleText: "Where the Sun's realm ends",
    messageText: "See how far the solar wind reaches, far beyond Neptune.")
  static let temperature = ControlTip(
    id: "solar.view.temperature", titleText: "Where life could exist",
    messageText: "Colors show how warm it is. In the green band water can be liquid.")
  static let brightness = ControlTip(
    id: "solar.view.brightness", titleText: "Change the Sun",
    messageText: "Make the Sun brighter or dimmer and watch the habitable zone move.")
}

/// Shows the tips of a screen one after another next to their controls. A tip
/// stays until it is closed or its control is used, and never comes back then.
@MainActor
final class TipPresenter {

  struct Step {
    let tip: ControlTip
    let anchor: UIControl
    /// What the tip points at, unless it is the middle of the control.
    var target: UIView?
  }

  private static let firstDelay = Duration.seconds(2)
  private static let pause = Duration.seconds(3)

  private weak var controller: UIViewController?
  private let steps: [Step]
  /// No tip is on screen while this returns false.
  private let canShow: () -> Bool
  /// A menu within the screen. While it is open, only its own controls get
  /// tips: others would cover it.
  private let openMenu: () -> UIView?
  private var isMenuOpen = false
  private var task: Task<Void, Never>?
  private var current: (step: Step, popover: TipUIPopoverViewController)?
  private var nextTip = ContinuousClock.now
  /// A tip is fading in or out, UIKit cannot present anything else meanwhile.
  private var isInTransition = false
  private var waiting: [() -> Void] = []

  init(controller: UIViewController, steps: [Step], canShow: @escaping () -> Bool = { true },
       openMenu: @escaping () -> UIView? = { nil }) {
    self.controller = controller
    self.steps = steps
    self.canShow = canShow
    self.openMenu = openMenu
    for step in steps {
      let tip = step.tip
      step.anchor.addAction(UIAction { _ in tip.invalidate(reason: .actionPerformed) }, for: .touchUpInside)
      if let slider = step.anchor as? UISlider {
        slider.addAction(UIAction { _ in tip.invalidate(reason: .actionPerformed) }, for: [.touchUpOutside, .touchCancel])
        // VoiceOver changes the value without a touch
        slider.addAction(UIAction { [weak slider] _ in
          if slider?.isTracking == false { tip.invalidate(reason: .actionPerformed) }
        }, for: .valueChanged)
      }
      // not when the menu opens: dismissing the tip would take the menu along
      (step.anchor as? MenuButton)?.onMenuClosed = { tip.invalidate(reason: .actionPerformed) }
    }
  }

  func start() {
    guard task == nil else { return }
    nextTip = .now + TipPresenter.firstDelay
    task = Task { [weak self] in
      while !Task.isCancelled {
        guard let self else { return }
        update()
        try? await Task.sleep(for: .milliseconds(250))
      }
    }
  }

  func stop() {
    task?.cancel()
    task = nil
  }

  /// Only one screen can be presented at a time: takes the tip away and then
  /// calls `present`. The tip returns later unless its control was used.
  func makeWay(then present: @escaping () -> Void) {
    guard isInTransition || current?.popover.presentingViewController != nil else {
      current = nil
      present()
      return
    }
    waiting.append(present)
    if !isInTransition { close(animated: false) }
  }

  private func close(animated: Bool) {
    guard let presenting = current?.popover.presentingViewController else { return }
    current = nil
    isInTransition = true
    presenting.dismiss(animated: animated) { [self] in
      isInTransition = false
      nextTip = .now + TipPresenter.pause
      let actions = waiting
      waiting = []
      actions.forEach { $0() }
    }
  }

  private func update() {
    guard !isInTransition, let controller,
          !steps.contains(where: { ($0.anchor as? MenuButton)?.isShowingMenu == true }) else { return }
    let menu = openMenu()
    if (menu != nil) != isMenuOpen {
      isMenuOpen = menu != nil
      // first a look at the menu, then the tips
      nextTip = max(nextTip, .now + TipPresenter.firstDelay)
    }
    if let (step, popover) = current {
      let tip = step.tip
      if popover.presentingViewController == nil {
        // closed without the button, for example with the VoiceOver gesture
        tip.invalidate(reason: .tipClosed)
        current = nil
        nextTip = .now + TipPresenter.pause
      } else if case .invalidated = tip.status {
        close(animated: true)
      } else if !canShow() || !TipPresenter.isReachable(step.anchor, menu: menu) {
        close(animated: true)
      }
      return
    }
    guard canShow(), controller.presentedViewController == nil else {
      // gives the user a moment after another screen has gone
      nextTip = max(nextTip, .now + TipPresenter.firstDelay)
      return
    }
    guard ContinuousClock.now >= nextTip, !controller.isBeingPresented, !controller.isBeingDismissed,
          controller.view.window != nil,
          let step = steps.first(where: { $0.tip.shouldDisplay && TipPresenter.isReachable($0.anchor, menu: menu) }) else { return }
    show(step, in: controller)
  }

  /// Controls in a closed menu keep their window, only the menu is hidden.
  private static func isReachable(_ anchor: UIView, menu: UIView?) -> Bool {
    if let menu, !anchor.isDescendant(of: menu) { return false }
    return anchor.window != nil && !sequence(first: anchor, next: \.superview).contains(where: \.isHidden)
  }

  private func show(_ step: Step, in controller: UIViewController) {
    let popover = TipUIPopoverViewController(step.tip, sourceItem: step.target ?? step.anchor)
    // dark like the controls, although the app runs in light appearance
    popover.overrideUserInterfaceStyle = .dark
    popover.view.tintColor = HUDStyle.ember
    popover.popoverPresentationController?.permittedArrowDirections = .down
    // the simulation and the controls that the tip does not cover stay usable
    popover.popoverPresentationController?.passthroughViews = [controller.view]
    isInTransition = true
    controller.present(popover, animated: true) { [self] in
      isInTransition = false
      if !waiting.isEmpty { close(animated: false) }
    }
    guard controller.presentedViewController === popover else {
      isInTransition = false
      return
    }
    current = (step, popover)
  }
}
