import XCTest

/// Plays the scenes of the App Store previews while `scripts/record-store-videos.sh`
/// records the simulator screen. Skipped in normal test runs.
///
/// One test per scene, so that a single scene can be repeated: comets, asteroids
/// and the remnant of a supernova are random.
@MainActor
final class StoreVideoTests: XCTestCase {

  var app: XCUIApplication!
  private var isEnglish = false

  override func setUp() async throws {
    let environment = ProcessInfo.processInfo.environment
    try XCTSkipUnless(environment["BYPASS_VIDEOS"] == "1", "Store videos are only recorded on request")
    continueAfterFailure = false
    isEnglish = environment["BYPASS_LANGUAGE"] == "en"
    XCUIDevice.shared.orientation = .portrait
    app = XCUIApplication()
    app.launchArguments += ["-soundEnabled", "NO", "-learningMode", "NO", "-hasSeenOnboarding", "YES", "-showTouches"]
    app.launchArguments += isEnglish
      ? ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
      : ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
  }

  // MARK: - Basics

  func test_launch() {
    launchApp()
    orbit(radius: 200, angle: .pi / 2, velocity: 220)
    orbit(radius: 320, angle: -.pi / 2, speedFactor: 0.95, velocity: 300)
    orbit(radius: 400, angle: .pi / 2, speedFactor: 0.9, velocity: 300)
    wait(2)
    fastForward(seconds: 6)
    wait(2)
  }

  func test_twoSuns() {
    launchApp()
    app.buttons[label("2 Sonnen", "2 suns")].tap()
    for (radius, angle) in [(330.0, 1.57), (400, -1.57), (450, 1.5)] {
      orbit(radius: radius, angle: angle, centralMass: 2, speedFactor: 0.95)
    }
    fastForward(seconds: 5)
    wait(4)
  }

  func test_threeSuns() {
    launchApp()
    app.buttons[label("3 Sonnen", "3 suns")].tap()
    for (radius, angle) in [(400.0, 1.57), (430, -1.57), (480, 1.5)] {
      orbit(radius: radius, angle: angle, centralMass: 3, speedFactor: 0.95)
    }
    fastForward(seconds: 5)
    wait(4)
  }

  func test_learningMode() {
    // launch arguments win over stored settings, the button would do nothing
    if let index = app.launchArguments.firstIndex(of: "-learningMode") {
      app.launchArguments.removeSubrange(index...index + 1)
    }
    launchApp()
    // far enough apart not to capture each other
    orbit(radius: 130, angle: .pi / 2)
    orbit(radius: 300, angle: -.pi / 2, speedFactor: 0.92)
    app.buttons[label("Lernmodus", "Learning mode")].tap()
    wait(12)
  }

  func test_effectsMenu() {
    launchApp()
    orbit(radius: 200, angle: .pi / 2)
    orbit(radius: 290, angle: -.pi / 2)
    orbit(radius: 400, angle: .pi / 2)
    wait(2)
    app.buttons[label("Effekte", "Effects")].tap()
    XCTAssertTrue(app.buttons[label("Alle aus", "All off")].waitForExistence(timeout: 5))
    wait(1)
    let blackHole = app.switches[label("Schwarzes Loch", "Black hole")].firstMatch
    if !blackHole.isHittable { app.tables.firstMatch.swipeUp(velocity: .slow) }
    // the trailing end is the switch itself, wherever the element's frame starts
    blackHole.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
    wait(4)
    if UIDevice.current.userInterfaceIdiom == .pad {
      // the sheet covers only the lower half: a swipe from the centre of the screen
      // starts at its edge and doesn't scroll the list
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92))
      let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
      start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
    } else {
      app.swipeUp(velocity: .slow)
    }
    wait(2)
  }

  // MARK: - Destruction

  func test_collisions() {
    launchApp(effects: ["collisions"])
    collide()
    wait(8)
  }

  func test_tides() {
    launchApp(effects: ["tides"])
    orbit(radius: 340, angle: .pi / 2, speedFactor: 0.5)
    orbit(radius: 300, angle: -.pi / 2, speedFactor: 0.5)
    wait(9)
  }

  func test_comets() {
    launchApp(effects: ["comets"])
    orbit(radius: 170, angle: .pi / 2)
    orbit(radius: 260, angle: -.pi / 2)
    wait(30)
  }

  func test_asteroids() {
    launchApp(effects: ["asteroids"])
    orbit(radius: 170, angle: .pi / 2)
    orbit(radius: 260, angle: -.pi / 2)
    orbit(radius: 340, angle: .pi / 2)
    wait(42)
  }

  func test_supernova() {
    launchApp(effects: ["supernova"])
    orbit(radius: 180, angle: .pi / 2)
    orbit(radius: 280, angle: -.pi / 2)
    orbit(radius: 380, angle: .pi / 2)
    wait(2)
    // the sun explodes after 1.4 s
    point(0, 0).press(forDuration: 1.8)
    wait(6)
  }

  // MARK: - Extreme gravity

  func test_blackHole() {
    launchApp(effects: ["blackHole"])
    orbit(radius: 200, angle: .pi / 2)
    orbit(radius: 290, angle: -.pi / 2)
    fastForward(seconds: 3)
    // slow enough to fall in
    orbit(radius: 340, angle: .pi / 2, speedFactor: 0.2)
    orbit(radius: 300, angle: -.pi / 2, speedFactor: 0.2)
    wait(6)
  }

  func test_gravitationalWaves() {
    launchApp(effects: ["gravitationalWaves"])
    // choosing the suns restarts their 35 s inspiral
    app.buttons[label("2 Sonnen", "2 suns")].tap()
    orbit(radius: 360, angle: .pi / 2, centralMass: 2, speedFactor: 0.95)
    orbit(radius: 400, angle: -.pi / 2, centralMass: 2, speedFactor: 0.95)
    // the merger itself has to happen at normal speed; with two suns the simulator
    // draws only 20 fps and the inspiral takes about 52 s instead of 35
    wait(60)
  }

  func test_spacetimeGrid() {
    launchApp(effects: ["spacetimeGrid"])
    app.buttons[label("2 Sonnen", "2 suns")].tap()
    for (radius, angle) in [(330.0, 1.57), (400, -1.57)] {
      orbit(radius: radius, angle: angle, centralMass: 2, speedFactor: 0.9)
    }
    wait(10)
  }

  func test_wormhole() {
    launchApp(effects: ["wormhole"])
    // keeps its direction and so circles the other way round after the jump:
    // a second planet on this orbit would run into it
    orbit(radius: 225, angle: .pi / 2)
    wait(14)
  }

  func test_antigravity() {
    launchApp(effects: ["antigravity"])
    shoot(from: CGPoint(x: 130, y: 260), velocity: CGVector(dx: -45, dy: -130))
    shoot(from: CGPoint(x: -130, y: -170), velocity: CGVector(dx: 40, dy: 120))
    shoot(from: CGPoint(x: -120, y: 300), velocity: CGVector(dx: 50, dy: -130))
    wait(6)
  }

  func test_fingerGravity() {
    launchApp(effects: ["fingerGravity"])
    orbit(radius: 150, angle: .pi / 2)
    orbit(radius: 220, angle: -.pi / 2)
    orbit(radius: 290, angle: .pi / 2)
    orbit(radius: 350, angle: -.pi / 2)
    wait(1)
    point(140, 260).press(forDuration: 6)
    wait(3)
  }

  func test_timeReversal() {
    launchApp(effects: ["collisions", "timeReversal"])
    collide()
    wait(4)
    app.buttons[label("Zum Zurückspulen halten", "Hold to rewind")].press(forDuration: 3)
    // back to before the collision, which then happens again
    wait(5)
  }

  // MARK: - Helper

  private func label(_ german: String, _ english: String) -> String {
    isEnglish ? english : german
  }

  private func launchApp(effects: [String] = []) {
    app.launchArguments += effects.flatMap { ["-effect.\($0)", "YES"] }
    app.launch()
    let clear = app.buttons[label("Löschen", "Clear")]
    XCTAssertTrue(clear.waitForExistence(timeout: 20))
    clear.tap()
    XCTAssertTrue(app.staticTexts["0"].waitForExistence(timeout: 5))
    wait(1.5)
  }

  private func wait(_ seconds: TimeInterval) {
    Thread.sleep(forTimeInterval: seconds)
  }

  private func fastForward(seconds: TimeInterval) {
    let button = app.buttons[label("Vorspulen", "Fast forward")]
    button.tap()
    wait(seconds)
    button.tap()
  }

  /// Two planets on the same orbit in opposite directions.
  private func collide() {
    orbit(radius: 330, angle: .pi / 2)
    orbit(radius: 240, angle: .pi / 2)
    orbit(radius: 240, angle: -.pi / 2, speedFactor: -1)
  }

  /// Launches a planet at `radius` from the centre with a share of the speed of
  /// a circular orbit, counter-clockwise if positive.
  /// Angles near ±π/2 keep start and release point on screen (horizontal drag).
  private func orbit(radius: Double, angle: Double, centralMass: Double = 1, speedFactor: Double = 1,
                     velocity: XCUIGestureVelocity = .default) {
    let radius = min(radius, 0.8 * app.frame.height / 2 / scale)
    let speed = (3_375_000 * centralMass / radius).squareRoot() * speedFactor
    // a single sun sits at (4, 4)
    let sun = centralMass == 1 ? 4.0 : 0
    shoot(from: CGPoint(x: sun + radius * cos(angle), y: sun + radius * sin(angle)),
          velocity: CGVector(dx: -speed * sin(angle), dy: speed * cos(angle)), dragVelocity: velocity)
  }

  /// `start` and `velocity` in scene coordinates.
  private func shoot(from start: CGPoint, velocity: CGVector, dragVelocity: XCUIGestureVelocity = .default) {
    // GameScene: launch velocity = (position − release) × 0.6
    point(start.x, start.y)
      .press(forDuration: 0.1, thenDragTo: point(start.x - velocity.dx / 0.6, start.y - velocity.dy / 0.6),
             withVelocity: dragVelocity, thenHoldForDuration: 0.1)
  }

  /// GameScene: 750×1334, .aspectFill
  private var scale: Double {
    max(app.frame.width / 750, app.frame.height / 1334)
  }

  private func point(_ x: Double, _ y: Double) -> XCUICoordinate {
    let size = app.frame.size
    return app.coordinate(withNormalizedOffset: .zero)
      .withOffset(CGVector(dx: size.width / 2 + x * scale, dy: size.height / 2 - y * scale))
  }
}
