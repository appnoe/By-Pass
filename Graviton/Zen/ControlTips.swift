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
  static let brightness = ControlTip(
    id: "solar.brightness", titleText: "Change the Sun",
    messageText: "Make the Sun brighter or dimmer and watch the habitable zone move.")
  static let lightTime = ControlTip(
    id: "solar.light", titleText: "Follow the light",
    messageText: "Rings show how long sunlight travels to the planets.")
  static let satellites = ControlTip(
    id: "solar.satellites", titleText: "Real satellites",
    messageText: "See where the ISS, GPS and Starlink satellites are right now.")
}

/// Shows the tips of a screen one after another next to their controls. A tip
/// stays until it is closed or its control is used, and never comes back then.
@MainActor
final class TipPresenter {

  struct Step {
    let tip: ControlTip
    let anchor: UIControl
  }

  private static let firstDelay = Duration.seconds(2)
  private static let pause = Duration.seconds(6)

  private weak var controller: UIViewController?
  private let steps: [Step]
  /// No tip is on screen while this returns false.
  private let canShow: () -> Bool
  private var task: Task<Void, Never>?
  private var current: (tip: ControlTip, popover: TipUIPopoverViewController)?
  private var nextTip = ContinuousClock.now

  init(controller: UIViewController, steps: [Step], canShow: @escaping () -> Bool = { true }) {
    self.controller = controller
    self.steps = steps
    self.canShow = canShow
    for step in steps {
      let used = UIAction { _ in step.tip.invalidate(reason: .actionPerformed) }
      step.anchor.addAction(used, for: [.touchUpInside, .menuActionTriggered])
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
    nextTip = .now + TipPresenter.pause
    guard let popover = current?.popover, popover.presentingViewController != nil else {
      current = nil
      present()
      return
    }
    current = nil
    popover.dismiss(animated: false, completion: present)
  }

  private func update() {
    if let (tip, popover) = current {
      if case .invalidated = tip.status {
        popover.presentingViewController?.dismiss(animated: true)
      } else if popover.presentingViewController == nil {
        // closed without the button, for example with the VoiceOver gesture
        tip.invalidate(reason: .tipClosed)
      } else if !canShow() {
        popover.presentingViewController?.dismiss(animated: true)
      } else {
        return
      }
      current = nil
      nextTip = .now + TipPresenter.pause
      return
    }
    guard ContinuousClock.now >= nextTip, canShow(), let controller, controller.presentedViewController == nil,
          !controller.isBeingPresented, !controller.isBeingDismissed, controller.view.window != nil,
          let step = steps.first(where: { $0.tip.shouldDisplay && $0.anchor.window != nil }) else { return }
    show(step, in: controller)
  }

  private func show(_ step: Step, in controller: UIViewController) {
    let popover = TipUIPopoverViewController(step.tip, sourceItem: step.anchor)
    // dark like the controls, although the app runs in light appearance
    popover.overrideUserInterfaceStyle = .dark
    popover.view.tintColor = HUDStyle.ember
    popover.popoverPresentationController?.permittedArrowDirections = .down
    // the simulation and the controls that the tip does not cover stay usable
    popover.popoverPresentationController?.passthroughViews = [controller.view]
    controller.present(popover, animated: true)
    guard controller.presentedViewController === popover else { return }
    current = (step.tip, popover)
  }
}
