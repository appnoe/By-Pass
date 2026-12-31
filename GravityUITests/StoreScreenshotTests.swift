import XCTest

/// Produces the App Store screenshots. Skipped in normal test runs; enable with
///
///     TEST_RUNNER_BYPASS_SCREENSHOTS=1 xcodebuild test -only-testing:GravityUITests/StoreScreenshotTests …
///
/// Runs in German, the store's primary language. `TEST_RUNNER_BYPASS_LANGUAGE=en`
/// takes the English set. The numbers give the order in the store.
@MainActor
final class StoreScreenshotTests: XCTestCase {

  var app: XCUIApplication!
  private var isEnglish = false

  override func setUp() async throws {
    let environment = ProcessInfo.processInfo.environment
    try XCTSkipUnless(environment["BYPASS_SCREENSHOTS"] == "1", "Store screenshots are only taken on request")
    continueAfterFailure = false
    isEnglish = environment["BYPASS_LANGUAGE"] == "en"
    XCUIDevice.shared.orientation = .portrait
    app = XCUIApplication()
    app.launchArguments += ["-soundEnabled", "NO", "-com.apple.TipKit.HideAllTips", "1"]
    app.launchArguments += isEnglish
      ? ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
      : ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
  }

  func test_01_satellites() {
    openSolarSystem()
    app.buttons[label("Ansicht", "View")].tap()
    let satellites = viewTile("ISS, GPS, geostationär", "ISS, GPS, geostationary")
    XCTAssertTrue(satellites.waitForExistence(timeout: 5))
    satellites.tap()
    viewTile("Starlink", "Starlink").tap()
    app.buttons[label("Ansicht", "View")].tap()
    sleep(6)
    takeScreenshot(named: "01_satellites")
  }

  func test_02_solarSystem() {
    app.launchArguments += ["-solar.temperature", "YES"]
    openSolarSystem()
    app.buttons[label("Innere Planeten", "Inner planets")].tap()
    sleep(5)
    takeScreenshot(named: "02_solar_system")
  }

  func test_03_supernova() {
    launchToDock(effects: ["supernova"])
    clear()
    launchPlanets([(200, 1.57, 1.0), (330, 4.7, 0.95), (440, 1.45, 1.0)], centralMass: 1)
    develop(seconds: 2)
    // the sun explodes after 1.4 s, the shock wave is on its way when the finger lifts
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 2)
    takeScreenshot(named: "03_supernova")
  }

  func test_04_blackHole() {
    launchToDock(effects: ["blackHole"])
    clear()
    launchPlanets([(190, 1.57, 1.0), (290, 4.7, 0.95), (430, 1.45, 1.0)], centralMass: 1)
    develop(seconds: 10)
    takeScreenshot(named: "04_black_hole")
  }

  func test_05_gravitationalWaves() {
    launchToDock(effects: ["gravitationalWaves"])
    clear()
    // choosing the suns restarts their 35 s inspiral
    app.buttons[label("2 Sonnen", "2 suns")].tap()
    launchPlanets([(340, 1.57, 0.95), (400, 4.7, 0.95), (470, 1.45, 0.9)], centralMass: 2)
    // short enough that no planet has reached the dock yet
    develop(seconds: 3)
    takeScreenshot(named: "05_gravitational_waves")
  }

  func test_06_threeSuns() {
    launchToDock()
    app.buttons[label("3 Sonnen", "3 suns")].tap()
    clear()
    // well outside the sun triangle the three suns act like one central mass
    launchPlanets([(430, 1.57, 1.0), (480, 4.71, 0.95), (540, 1.5, 0.9), (600, 4.6, 0.92)], centralMass: 3)
    develop(seconds: 6)
    takeScreenshot(named: "06_three_suns")
  }

  func test_07_curvedSpacetime() {
    launchToDock(effects: ["spacetimeGrid"])
    app.buttons[label("2 Sonnen", "2 suns")].tap()
    clear()
    launchPlanets([(330, 1.57, 0.9), (400, 4.7, 0.9), (480, 1.4, 0.85)], centralMass: 2)
    develop(seconds: 8)
    takeScreenshot(named: "07_curved_spacetime")
  }

  func test_08_effectsMenu() {
    launchToDock(effects: ["collisions", "comets", "blackHole"])
    clear()
    // the sheet covers the lower half, so fill the upper one
    launchPlanets([(230, 1.57, 1.0), (300, 4.7, 1.0), (430, 1.45, 1.0)], centralMass: 1)
    develop(seconds: 6)
    app.buttons[label("Effekte", "Effects")].tap()
    XCTAssertTrue(app.buttons[label("Alle aus", "All off")].waitForExistence(timeout: 5))
    sleep(1)
    takeScreenshot(named: "08_effects_menu")
  }

  func test_09_learningMode() {
    app.launchArguments += ["-learningMode", "YES"]
    launchToDock()
    clear()
    // narrow enough that the period of the outer planet fits next to it on iPhone
    launchPlanets([(150, 1.57, 1.0), (240, 4.7, 0.95)], centralMass: 1)
    develop(seconds: 8)
    takeScreenshot(named: "09_learning_mode")
  }

  func test_10_onboarding() {
    app.launchArguments += ["-hasSeenOnboarding", "NO"]
    app.launch()
    XCTAssertTrue(app.staticTexts[label("Tippen, ziehen & loslassen", "Tap, drag & release")].waitForExistence(timeout: 15))
    // let the demo hand reach the middle of its drag
    sleep(5)
    takeScreenshot(named: "10_onboarding")
  }

  // MARK: - Helper

  private func label(_ german: String, _ english: String) -> String {
    isEnglish ? english : german
  }

  private func launchToDock(effects: [String] = []) {
    app.launchArguments += ["-hasSeenOnboarding", "YES"]
    app.launchArguments += effects.flatMap { ["-effect.\($0)", "YES"] }
    app.launch()
    XCTAssertTrue(app.buttons[label("Löschen", "Clear")].waitForExistence(timeout: 15))
  }

  /// The orbits that the app brings along: with a folder of its own it never asks CelesTrak.
  private func openSolarSystem() {
    app.launchArguments += ["-satellites.folder", FileManager.default.temporaryDirectory.appending(path: "no-satellites").path()]
    launchToDock()
    app.buttons[label("Sonnensystem", "Solar system")].tap()
    XCTAssertTrue(app.staticTexts["solar.title"].waitForExistence(timeout: 5))
    sleep(5)
  }

  /// Tile in the view menu of the solar system.
  private func viewTile(_ german: String, _ english: String) -> XCUIElement {
    app.descendants(matching: .any)[label(german, english)].firstMatch
  }

  private func clear() {
    app.buttons[label("Löschen", "Clear")].tap()
    XCTAssertTrue(app.staticTexts[label("0 Planeten", "0 planets")].waitForExistence(timeout: 5))
  }

  /// Fast forward for a while so that the trails build up, then back to normal speed.
  private func develop(seconds: UInt32) {
    let fastForward = app.buttons[label("Vorspulen", "Fast forward")]
    fastForward.tap()
    sleep(seconds)
    fastForward.tap()
    sleep(1)
  }

  private func launchPlanets(_ planets: [(radius: Double, angle: Double, speedFactor: Double)], centralMass: Double) {
    for planet in planets {
      launchPlanet(radius: planet.radius, angle: planet.angle, centralMass: centralMass, speedFactor: planet.speedFactor)
    }
  }

  /// Places a planet at `radius` (scene points) from the centre and launches it
  /// counter-clockwise with roughly circular-orbit speed around `centralMass` suns.
  /// Angles near ±π/2 keep start and release point on screen (horizontal drag).
  private func launchPlanet(radius: Double, angle: Double, centralMass: Double, speedFactor: Double) {
    // GameScene: 750×1334 scene, .aspectFill, launch velocity = (position − release) × 0.6,
    // circular speed v = √(GM/r) with GM = 3 375 000 per sun
    let size = app.frame.size
    let scale = max(size.width / 750, size.height / 1334)
    // stay well inside the visible area: a drag starting under the window
    // controls would move the app window on iPad
    let radius = min(radius, 0.8 * (size.height / 2) / scale)
    let speed = (3_375_000 * centralMass / radius).squareRoot() * speedFactor
    let dragLength = speed / 0.6

    let start = CGPoint(x: radius * cos(angle), y: radius * sin(angle))
    // counter-clockwise tangent is (−sin, cos); release point lies opposite to it
    let release = CGPoint(x: start.x + dragLength * sin(angle), y: start.y - dragLength * cos(angle))

    func screen(_ p: CGPoint) -> XCUICoordinate {
      let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
      return origin.withOffset(CGVector(dx: size.width / 2 + p.x * scale, dy: size.height / 2 - p.y * scale))
    }
    screen(start).press(forDuration: 0.1, thenDragTo: screen(release), withVelocity: .default, thenHoldForDuration: 0.05)
  }

  private func takeScreenshot(named name: String) {
    let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
