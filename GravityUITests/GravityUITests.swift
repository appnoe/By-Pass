//  Created by Dominik Hauser on 31.12.21.
//  Copyright © 2021 dasdom. All rights reserved.
//

import XCTest

@MainActor
final class GravityUITests: XCTestCase {

  var app: XCUIApplication!

  override func setUp() async throws {
    continueAfterFailure = false
    XCUIDevice.shared.orientation = .portrait

    app = XCUIApplication()
    // Skip onboarding, keep the test run silent and in English
    app.launchArguments += [
      "-hasSeenOnboarding", "YES",
      "-soundEnabled", "NO",
      "-com.apple.TipKit.HideAllTips", "1",
      "-AppleLanguages", "(en)",
      "-AppleLocale", "en_US",
    ]
    app.launch()
  }

  override func tearDown() async throws {
    XCUIDevice.shared.orientation = .portrait
  }

  func test_dock_switchesSunsAndFastForward() throws {
    let threeSuns = app.buttons["3 suns"]
    XCTAssertTrue(threeSuns.waitForExistence(timeout: 15), "Dock did not appear after the splash screen")
    XCTAssertTrue(app.buttons["1 sun"].isSelected)

    threeSuns.tap()

    XCTAssertTrue(threeSuns.isSelected)
    XCTAssertFalse(app.buttons["1 sun"].isSelected)

    for label in ["Fast forward", "Capture", "Clear", "Learning mode", "Sound", "Info", "Effects"] {
      XCTAssertTrue(app.buttons[label].isHittable, "\(label) not reachable")
    }
    app.buttons["Fast forward"].tap()
    takeScreenshot(named: "dock_active")
    app.buttons["Fast forward"].tap()

    takeScreenshot(named: "dock_portrait")
  }

  /// Tips point at controls. What they do not cover stays usable meanwhile.
  /// Waits for every tip before the next tap: a tap while a tip fades in can get lost.
  func test_tips_appearGiveWayAndStayAway() throws {
    app.terminate()
    let index = try XCTUnwrap(app.launchArguments.firstIndex(of: "-com.apple.TipKit.HideAllTips"))
    app.launchArguments[index] = "-resetTips"
    app.launch()
    func waitForTip(_ title: String) -> XCUIElement {
      let tip = app.staticTexts[title]
      XCTAssertTrue(tip.waitForExistence(timeout: 20), "\(title) did not appear")
      sleep(1)
      return tip
    }
    let solarSystem = app.buttons["Solar system"], back = app.buttons["Back to the simulation"]

    let effectsTip = waitForTip("Try cosmic effects")
    takeScreenshot(named: "tip_effects")
    // a tap that did not reach the button would close the tip; on an iPhone the
    // tip covers the row above, so this has to be a button in the lower one
    app.buttons["Fast forward"].tap()
    sleep(1)
    XCTAssertTrue(effectsTip.exists)
    app.buttons["Effects"].tap()
    XCTAssertTrue(effectTile("fixedSuns").waitForExistence(timeout: 5))
    XCTAssertFalse(effectsTip.exists)
    app.buttons["Done"].tap()

    _ = waitForTip("Visit our solar system")
    solarSystem.tap()
    let viewTip = waitForTip("See more")
    takeScreenshot(named: "tip_view")
    // closing the screen takes the tip along
    back.tap()
    XCTAssertTrue(back.waitForNonExistence(timeout: 5))
    XCTAssertFalse(viewTip.exists)

    let captureTip = waitForTip("Photo or video")
    app.buttons["Close"].tap()
    XCTAssertTrue(captureTip.waitForNonExistence(timeout: 5))
    solarSystem.tap()
    // the view menu opens although a tip points at its button
    _ = waitForTip("See more")
    app.buttons["View"].tap()
    XCTAssertTrue(viewTip.waitForNonExistence(timeout: 5))

    // the tips on the tiles come and go with the menu
    let satellitesTip = waitForTip("Real satellites")
    takeScreenshot(named: "tip_satellites")
    app.buttons["View"].tap()
    XCTAssertTrue(satellitesTip.waitForNonExistence(timeout: 5))
    let timeTip = waitForTip("Speed up time")
    app.buttons["Speed of time"].tap()
    let rate = app.buttons["1 day per second"]
    XCTAssertTrue(rate.waitForExistence(timeout: 3))
    // the menu stays open although its tip goes
    sleep(2)
    XCTAssertTrue(rate.isHittable)
    rate.tap()
    XCTAssertTrue(timeTip.waitForNonExistence(timeout: 5))
    app.buttons["View"].tap()
    for title in ["Real satellites", "Visit James Webb", "Follow the light", "Where the Sun's realm ends", "Where life could exist", "Change the Sun"] {
      let tip = waitForTip(title)
      takeScreenshot(named: "tip_\(title)")
      app.buttons["Close"].tap()
      XCTAssertTrue(tip.waitForNonExistence(timeout: 5))
    }
    XCTAssertTrue(viewTile("Light travel time").isHittable)
    back.tap()
    XCTAssertTrue(back.waitForNonExistence(timeout: 5))
    // used and closed tips never come back
    app.terminate()
    app.launchArguments.removeSubrange(index...index + 1)
    app.launch()
    _ = waitForTip("See the physics")
    XCTAssertFalse(effectsTip.exists)
  }

  func test_dock_isReachableInLandscape() throws {
    XCTAssertTrue(app.buttons["Info"].waitForExistence(timeout: 15))

    rotateToLandscape()

    for label in ["1 sun", "2 suns", "3 suns", "Fast forward", "Capture", "Clear", "Learning mode", "Sound", "Info", "Effects"] {
      XCTAssertTrue(app.buttons[label].isHittable, "\(label) not reachable in landscape")
    }
    takeScreenshot(named: "dock_landscape")
  }

  func test_soundButton_togglesState() throws {
    // A launch argument would override the stored setting, so relaunch without it
    app.terminate()
    app.launchArguments.removeAll { $0 == "-soundEnabled" || $0 == "NO" }
    app.launch()
    let sound = app.buttons["Sound"]
    XCTAssertTrue(sound.waitForExistence(timeout: 15))
    let before = sound.value as? String

    sound.tap()

    XCTAssertNotEqual(sound.value as? String, before)
    sound.tap()
    XCTAssertEqual(sound.value as? String, before)
  }

  func test_learningMode_togglesLegend() throws {
    let learning = app.buttons["Learning mode"]
    XCTAssertTrue(learning.waitForExistence(timeout: 15))
    if learning.value as? String == "On" {
      learning.tap()
    }
    let legend = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Arrow: velocity'")).firstMatch
    XCTAssertFalse(legend.exists)

    learning.tap()

    XCTAssertEqual(learning.value as? String, "On")
    XCTAssertTrue(legend.waitForExistence(timeout: 2))
    takeScreenshot(named: "learning_mode")

    learning.tap()

    XCTAssertEqual(learning.value as? String, "Off")
    XCTAssertFalse(legend.exists)
  }

  func test_infoSheet_imprintIsScrollableInLandscape() throws {
    let info = app.buttons["Info"]
    XCTAssertTrue(info.waitForExistence(timeout: 15))
    rotateToLandscape()

    info.tap()

    let imprint = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'HRB 74943'")).firstMatch
    XCTAssertTrue(imprint.waitForExistence(timeout: 5))
    let sheet = app.scrollViews.firstMatch
    sheet.swipeUp()
    sheet.swipeUp()
    XCTAssertLessThanOrEqual(imprint.frame.maxY, app.frame.maxY, "end of the imprint is cut off")
    takeScreenshot(named: "info_landscape")
  }

  func test_clear_removesAllPlanets() throws {
    let clear = app.buttons["Clear"]
    XCTAssertTrue(clear.waitForExistence(timeout: 15))

    clear.tap()

    let emptyCount = app.staticTexts["0 planets"]
    XCTAssertTrue(emptyCount.waitForExistence(timeout: 5))
  }

  /// Tile in the view menu of the solar system.
  private func viewTile(_ label: String) -> XCUIElement {
    app.descendants(matching: .any)[label].firstMatch
  }

  private func effectTile(_ effect: String) -> XCUIElement {
    app.descendants(matching: .any)["effect.\(effect)"].firstMatch
  }

  /// The app once hung on an iPad while the menu was laid out.
  func test_effectsMenu_opensAgainAndAfterRotation() throws {
    let effects = app.buttons["Effects"]
    XCTAssertTrue(effects.waitForExistence(timeout: 15))
    let firstSwitch = effectTile("fixedSuns")

    for isLandscape in [false, true] {
      if isLandscape { rotateToLandscape() }
      for _ in 0..<3 {
        effects.tap()
        XCTAssertTrue(firstSwitch.waitForExistence(timeout: 5))
        let hittable = expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: firstSwitch)
        wait(for: [hittable], timeout: 5)
        app.buttons["Done"].tap()
        XCTAssertTrue(firstSwitch.waitForNonExistence(timeout: 5))
      }
    }
  }

  /// On an iPad the dock stays usable beside the menu.
  func test_effectsMenu_givesWayToOtherScreens() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
    let effects = app.buttons["Effects"]
    XCTAssertTrue(effects.waitForExistence(timeout: 15))
    let firstSwitch = effectTile("fixedSuns")

    effects.tap()
    XCTAssertTrue(firstSwitch.waitForExistence(timeout: 5))
    rotateToLandscape()
    XCTAssertTrue(firstSwitch.exists)
    effects.tap()
    XCTAssertTrue(firstSwitch.waitForNonExistence(timeout: 5))

    effects.tap()
    XCTAssertTrue(firstSwitch.waitForExistence(timeout: 5))
    app.buttons["Info"].tap()
    let imprint = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'HRB 74943'")).firstMatch
    XCTAssertTrue(imprint.waitForExistence(timeout: 5))
    XCTAssertFalse(firstSwitch.exists)
  }

  func test_effectsSheet_switchesEffectsIndividually() throws {
    let effects = app.buttons["Effects"]
    XCTAssertTrue(effects.waitForExistence(timeout: 15))
    XCTAssertFalse(app.buttons["Hold to rewind"].exists)

    effects.tap()
    let allOff = app.buttons["All off"]
    XCTAssertTrue(allOff.waitForExistence(timeout: 5))
    if allOff.isEnabled { allOff.tap() }
    takeScreenshot(named: "effects_sheet")

    for effect in ["fixedSuns", "collisions", "gravitationalWaves", "impactFeedback"] {
      XCTAssertTrue(effectTile(effect).isHittable, "\(effect) is not in view")
    }
    let rewindTile = effectTile("timeReversal")
    XCTAssertEqual(rewindTile.value as? String, "Off")
    rewindTile.tap()
    XCTAssertEqual(rewindTile.value as? String, "On")
    XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Time reversal'")).firstMatch.exists)
    takeScreenshot(named: "effects_menu_on")
    XCTAssertTrue(allOff.isEnabled)
    app.buttons["Done"].tap()

    let rewind = app.buttons["Hold to rewind"]
    XCTAssertTrue(rewind.waitForExistence(timeout: 5))
    rewind.press(forDuration: 1)
    XCTAssertTrue(app.buttons["Clear"].isHittable)

    effects.tap()
    XCTAssertTrue(allOff.waitForExistence(timeout: 5))
    allOff.tap()
    XCTAssertFalse(allOff.isEnabled)
    app.buttons["Done"].tap()
    XCTAssertFalse(rewind.exists)
  }

  func test_solarSystem_opensFliesAndCloses() throws {
    app.terminate()
    app.launchArguments += ["-solar.temperature", "YES"]
    app.launch()
    let open = app.buttons["Solar system"]
    XCTAssertTrue(open.waitForExistence(timeout: 15))
    XCTAssertTrue(open.isHittable)

    open.tap()

    let title = app.staticTexts["solar.title"]
    XCTAssertTrue(title.waitForExistence(timeout: 5))
    XCTAssertEqual(title.label, "Solar system to scale")
    sleep(5)
    takeScreenshot(named: "solar_all")

    app.buttons["Inner planets"].tap()
    sleep(3)
    takeScreenshot(named: "solar_inner")

    let view = app.buttons["View"], light = viewTile("Light travel time")
    XCTAssertFalse(light.exists)
    view.tap()
    XCTAssertTrue(light.waitForExistence(timeout: 3))
    light.tap()
    XCTAssertEqual(light.value as? String, "On")
    sleep(1)
    takeScreenshot(named: "solar_light")
    light.tap()

    let bubble = viewTile("Solar wind bubble")
    bubble.tap()
    sleep(4)
    takeScreenshot(named: "solar_bubble")
    bubble.tap()
    view.tap()
    XCTAssertTrue(light.waitForNonExistence(timeout: 3))

    for name in ["Sun", "Mercury", "Venus", "Earth", "Mars", "Jupiter", "Saturn", "Uranus", "Neptune"] {
      app.buttons[name].tap()
      sleep(5)
      XCTAssertEqual(title.label, name)
      takeScreenshot(named: "solar_\(name)")
    }

    for (planet, moon) in [("Earth", "Moon"), ("Mars", "Phobos"), ("Saturn", "Titan"), ("Uranus", "Miranda"), ("Neptune", "Triton")] {
      app.buttons[planet].tap()
      let overview = app.buttons[planet == "Mars" || planet == "Saturn" || planet == "Uranus" ? "With moons" : "With moon"]
      XCTAssertTrue(overview.waitForExistence(timeout: 3))
      overview.tap()
      sleep(4)
      XCTAssertTrue(title.label.hasPrefix("\(planet) and its moon"))
      takeScreenshot(named: "solar_\(planet)_moons")
      app.buttons[moon].tap()
      sleep(4)
      XCTAssertEqual(title.label, moon)
      takeScreenshot(named: "solar_\(moon)")
    }

    app.buttons["Info"].tap()
    let imprint = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'HRB 74943'")).firstMatch
    XCTAssertTrue(imprint.waitForExistence(timeout: 5))
    app.swipeDown(velocity: .fast)
    XCTAssertTrue(imprint.waitForNonExistence(timeout: 5))

    app.buttons["Back to the simulation"].tap()
    XCTAssertTrue(open.waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Clear"].isHittable)
  }

  /// Made up orbits, so that tests do not ask CelesTrak: it blocks whoever asks too often.
  private func writeSatellites() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "bypass-satellites")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let epoch = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false).timeZone(separator: .omitted))
      .replacingOccurrences(of: "Z", with: ".000000")
    func write(_ name: String, count: Int, motion: Double, inclination: Double, planes: Int) throws {
      var csv = "OBJECT_NAME,EPOCH,MEAN_MOTION,ECCENTRICITY,INCLINATION,RA_OF_ASC_NODE,ARG_OF_PERICENTER,MEAN_ANOMALY,MEAN_MOTION_DOT\n"
      for index in 0..<count {
        let node = Double(index % planes) * 360 / Double(planes)
        let anomaly = (Double(index) * 360 / Double(count) * 7).truncatingRemainder(dividingBy: 360)
        csv += "\(name) \(index),\(epoch),\(motion),.0002,\(inclination),\(node),0,\(anomaly),0\n"
      }
      try csv.write(to: folder.appending(path: name + ".csv"), atomically: true, encoding: .utf8)
    }
    try write("iss", count: 1, motion: 15.49, inclination: 51.64, planes: 1)
    try write("gps", count: 31, motion: 2.0056, inclination: 55, planes: 6)
    try write("geostationary", count: 560, motion: 1.0027, inclination: 0.05, planes: 1)
    try write("starlink", count: 9_000, motion: 15.06, inclination: 53, planes: 72)
    return folder
  }

  func test_solarSystem_satellites() throws {
    let folder = try writeSatellites()
    app.terminate()
    app.launchArguments += ["-satellites.folder", folder.path()]
    app.launch()
    let open = app.buttons["Solar system"]
    XCTAssertTrue(open.waitForExistence(timeout: 15))
    open.tap()
    let title = app.staticTexts["solar.title"]
    XCTAssertTrue(title.waitForExistence(timeout: 5))
    sleep(5)

    app.buttons["View"].tap()
    let satellites = viewTile("ISS, GPS, geostationary"), starlink = viewTile("Starlink")
    XCTAssertTrue(satellites.waitForExistence(timeout: 3))
    takeScreenshot(named: "satellites_menu")
    satellites.tap()
    XCTAssertEqual(title.label, "Satellites around the Earth")
    XCTAssertTrue((app.buttons["Speed of time"].value as? String ?? "").hasSuffix("1 minute per second"))
    XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '31 GPS and 560'")).firstMatch
      .waitForExistence(timeout: 5))
    sleep(5)
    takeScreenshot(named: "satellites_basic")

    starlink.tap()
    sleep(5)
    takeScreenshot(named: "satellites_starlink")

    rotateToLandscape(watching: "Back to the simulation")
    sleep(2)
    takeScreenshot(named: "satellites_landscape")
    XCTAssertTrue(satellites.isHittable)
    let firstTile = viewTile("Temperature and habitable zone")
    XCTAssertTrue(!title.exists || !title.frame.intersects(firstTile.frame), "the panel covers the menu")
    XCUIDevice.shared.orientation = .portrait
    sleep(2)

    app.buttons["Back to the simulation"].tap()
    XCTAssertTrue(app.buttons["Clear"].waitForExistence(timeout: 5))
  }

  func test_solarSystem_jamesWebb() throws {
    let open = app.buttons["Solar system"]
    XCTAssertTrue(open.waitForExistence(timeout: 15))
    open.tap()
    let title = app.staticTexts["solar.title"]
    XCTAssertTrue(title.waitForExistence(timeout: 5))
    sleep(5)

    let view = app.buttons["View"], webb = viewTile("James Webb")
    view.tap()
    XCTAssertTrue(webb.waitForExistence(timeout: 3))
    webb.tap()
    XCTAssertEqual(webb.value as? String, "On")
    XCTAssertEqual(title.label, "James Webb Space Telescope")
    XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'from the Earth, signals take'")).firstMatch.exists)
    sleep(4)
    takeScreenshot(named: "webb_menu")
    view.tap()
    sleep(4)
    takeScreenshot(named: "webb")
    view.tap()
    rotateToLandscape(watching: "Back to the simulation")
    sleep(3)
    takeScreenshot(named: "webb_landscape")
    XCTAssertTrue(webb.isHittable)
    XCUIDevice.shared.orientation = .portrait
    sleep(2)

    webb.tap()
    XCTAssertEqual(webb.value as? String, "Off")
    XCTAssertEqual(title.label, "Earth")
  }

  func test_solarSystem_landscapeAndBrightness() throws {
    let open = app.buttons["Solar system"]
    XCTAssertTrue(open.waitForExistence(timeout: 15))
    open.tap()
    XCTAssertTrue(app.staticTexts["solar.title"].waitForExistence(timeout: 5))
    rotateToLandscape(watching: "Back to the simulation")
    app.buttons["Inner planets"].tap()
    sleep(4)
    takeScreenshot(named: "solar_landscape")
    for label in ["Speed of time", "Sound", "Back to the simulation"] {
      XCTAssertTrue(app.buttons[label].isHittable, "\(label) not reachable in landscape")
    }
    app.buttons["All planets"].tap()
    sleep(5)
    takeScreenshot(named: "solar_landscape_all")
    XCUIDevice.shared.orientation = .portrait
    sleep(2)

    app.buttons["View"].tap()
    app.sliders.firstMatch.adjust(toNormalizedSliderPosition: 0.55)
    sleep(4)
    takeScreenshot(named: "solar_brighter")

    app.buttons["Back to the simulation"].tap()
    XCTAssertTrue(open.waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Clear"].isHittable)
  }

  func test_solarSystem_gesturesAndTime() throws {
    let open = app.buttons["Solar system"]
    XCTAssertTrue(open.waitForExistence(timeout: 15))
    let count = app.staticTexts.matching(identifier: "planet.count").firstMatch
    sleep(2)
    func number() throws -> Int { try XCTUnwrap(Int(count.label.prefix { $0.isNumber })) }
    let planets = try number()
    open.tap()
    let title = app.staticTexts["solar.title"], time = app.buttons["Speed of time"]
    XCTAssertTrue(title.waitForExistence(timeout: 5))
    sleep(5)

    // the sun lies in the middle between the panel and the controls
    let top = app.staticTexts["solar.scale"].frame.maxY + 19, bottom = app.buttons["Inner planets"].frame.minY - 5
    let sun = app.coordinate(withNormalizedOffset: .zero)
      .withOffset(CGVector(dx: app.frame.midX, dy: (top + bottom) / 2))
    sun.tap()
    XCTAssertTrue(app.buttons["Inner planets"].isSelected)
    sleep(4)
    sun.tap()
    XCTAssertEqual(title.label, "Sun")
    sleep(5)

    sun.press(forDuration: 0.05, thenDragTo: sun.withOffset(CGVector(dx: 80, dy: 60)))
    XCTAssertEqual(title.label, "Solar system to scale")
    let canvas = app.windows.firstMatch
    canvas.pinch(withScale: 0.3, velocity: -2)
    canvas.pinch(withScale: 2, velocity: 2)
    takeScreenshot(named: "solar_moved")

    func reading() -> String { time.value as? String ?? "" }
    for rate in ["1 minute per second", "1 hour per second", "1 day per second", "1 month per second", "1 year per second", "Real time"] {
      time.tap()
      let item = app.buttons[rate]
      XCTAssertTrue(item.waitForExistence(timeout: 3), "\(rate) missing")
      if rate == "1 hour per second" { takeScreenshot(named: "solar_time_menu") }
      item.tap()
      sleep(2)
      XCTAssertTrue(reading().hasSuffix(rate), "\(reading()) instead of \(rate)")
    }
    let later = reading()
    time.tap()
    app.buttons["Back to today"].tap()
    sleep(1)
    XCTAssertNotEqual(reading(), later)
    let today = Date().formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: "en_US")))
    XCTAssertTrue(reading().hasPrefix(today), "\(reading()) is not \(today)")

    app.buttons["Back to the simulation"].tap()
    XCTAssertTrue(app.buttons["Clear"].waitForExistence(timeout: 5))
    XCTAssertLessThanOrEqual(try number(), planets, "closing must not add planets")
  }

  /// Runs every effect on its own for a few seconds and keeps a picture of it.
  func test_everyEffect_runsOnItsOwn() throws {
    let names = ["fixedSuns", "collisions", "tides", "comets", "asteroids", "blackHole", "supernova", "gravitationalWaves",
                 "spacetimeGrid", "wormhole", "antigravity", "fingerGravity", "timeReversal", "impactFeedback"]
    let baseArguments = app.launchArguments
    for name in names {
      app.terminate()
      app.launchArguments = baseArguments + ["-effect.\(name)", "YES"]
      app.launch()
      XCTAssertTrue(app.buttons["Effects"].waitForExistence(timeout: 15))
      let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
      switch name {
      case "supernova":
        center.press(forDuration: 2)
      case "fixedSuns":
        app.buttons["3 suns"].tap()
        sleep(4)
      case "gravitationalWaves":
        app.buttons["2 suns"].tap()
        app.buttons["Fast forward"].tap()
        sleep(6)
      case "fingerGravity":
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.3)).press(forDuration: 2)
      default:
        sleep(4)
      }
      takeScreenshot(named: "effect_\(name)")
      XCTAssertEqual(app.state, .runningForeground, "\(name) crashed")
    }
  }
}

extension GravityUITests {
  /// Rotates and waits for the end of the animation: until then buttons have no
  /// valid tap point and swallow taps.
  func rotateToLandscape(watching label: String = "Info") {
    XCUIDevice.shared.orientation = .landscapeLeft
    let button = app.buttons[label]
    var lastFrame = CGRect.null
    let settled = XCTNSPredicateExpectation(predicate: NSPredicate { [app] _, _ in
      MainActor.assumeIsolated {
        guard let app, app.frame.width > app.frame.height else { return false }
        defer { lastFrame = button.frame }
        return button.frame == lastFrame
      }
    }, object: nil)
    XCTAssertEqual(XCTWaiter().wait(for: [settled], timeout: 10), .completed, "rotation did not finish")
  }

  func takeScreenshot(named name: String) {
    let screenshot = XCUIScreen.main.screenshot()
    let attachment = XCTAttachment(
      uniformTypeIdentifier: "public.png",
      name: "Screenshot-\(name).png",
      payload: screenshot.pngRepresentation,
      userInfo: nil)
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
