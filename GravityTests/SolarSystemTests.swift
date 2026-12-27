import SpriteKit
import XCTest
import simd
@testable import By_Pass

@MainActor
final class SolarSystemTests: XCTestCase {

  private let au = SolarSystem.astronomicalUnit
  /// 26 December 2026, 00:00.
  private let days = 2_461_400.5 - 2_451_545.0

  // MARK: - Positions

  /// Reference: JPL Horizons, ecliptic of J2000, kilometres from the sun.
  func test_planets_areWhereJPLHorizonsSeesThem() {
    let reference: [(SolarBody, Double, Double)] = [
      (.mercury, -9.829066e6, -6.890145e7), (.venus, -7.145389e7, 8.011864e7),
      (.earth, -9.833356e6, 1.4680000e8), (.mars, -1.4370780e8, 1.9922972e8),
      (.jupiter, -5.924995e8, 5.343658e8), (.saturn, 1.3659165e9, 3.342351e8),
      (.uranus, 1.2904283e9, 2.6038018e9), (.neptune, 4.4612532e9, 2.470047e8),
    ]
    for (body, x, y) in reference {
      let expected = SIMD2(x, y)
      let error = simd_distance(body.position(at: days), expected) / simd_length(expected)
      XCTAssertLessThan(error, 0.002, "\(body)")
    }
  }

  func test_moons_areCloseToWhereJPLHorizonsSeesThem() {
    let reference: [(SolarBody, Double, Double)] = [
      (.moon, -1.869057e5, 3.066769e5), (.io, 2.317926e5, -3.502050e5),
      (.europa, 4.487695e5, -5.071184e5), (.ganymede, 7.501983e5, 7.611319e5),
    ]
    for (body, x, y) in reference {
      let expected = SIMD2(x, y)
      let position = body.position(at: days) - body.parent!.position(at: days)
      XCTAssertLessThan(simd_distance(position, expected) / simd_length(expected), 0.05, "\(body)")
    }
  }

  func test_date_convertsToDaysSinceJ2000AndBack() {
    let date = Date(timeIntervalSince1970: 1_798_243_200) // 26 December 2026
    XCTAssertEqual(SolarSystem.days(of: date), days, accuracy: 1e-6)
    XCTAssertEqual(SolarSystem.date(ofDays: days).timeIntervalSince(date), 0, accuracy: 0.01)
  }

  func test_eccentricAnomaly_solvesKeplersEquation() {
    for mean in stride(from: -3.0, through: 3.0, by: 0.5) {
      let anomaly = SolarSystem.eccentricAnomaly(mean: mean, eccentricity: 0.2)
      XCTAssertEqual(anomaly - 0.2 * sin(anomaly), mean, accuracy: 1e-12)
    }
  }

  // MARK: - Light and warmth

  func test_habitableZone_movesOutwardsWithTheSquareRootOfTheBrightness() {
    let zone = SolarSystem.habitableZone(luminosity: 4)
    XCTAssertEqual(zone.lowerBound, 2 * SolarSystem.habitableZone.lowerBound, accuracy: 1e-9)
    XCTAssertEqual(zone.upperBound, 2 * SolarSystem.habitableZone.upperBound, accuracy: 1e-9)
  }

  func test_temperature_onEarthIsJustAboveFreezing() {
    XCTAssertEqual(SolarSystem.temperature(distance: au, luminosity: 1), 5, accuracy: 0.5)
    // four times the light has the same effect as half the distance
    XCTAssertEqual(SolarSystem.temperature(distance: au, luminosity: 4),
                   SolarSystem.temperature(distance: au / 2, luminosity: 1), accuracy: 1e-9)
  }

  func test_lightTime_toEarthIsEightMinutesNineteen() {
    XCTAssertEqual(SolarSystem.lightTime(au), 499, accuracy: 0.1)
  }

  func test_scale_picksRoundNumbers() {
    XCTAssertEqual(SolarScale.roundValue(below: 7_300), 5_000, accuracy: 1e-6)
    XCTAssertEqual(SolarScale.roundValue(below: 0.23), 0.2, accuracy: 1e-9)
    XCTAssertEqual(SolarScale.lightStep(spacing: 4 * 60 * SolarSystem.speedOfLight), 300)
  }

  // MARK: - Camera

  func test_flight_arrivesAtThePlanetWithTheRequestedWidth() {
    let start = SolarBody.neptune.position(at: days)
    var flight = SolarFlight(to: .earth, startOffset: start, startWidth: 1e5, endWidth: 2e4)
    var widest = 0.0
    var last = (offset: start, width: 1e5)
    var steps = 0
    while !flight.isFinished, steps < 1_000 {
      last = flight.advance(by: 1.0 / 60)
      widest = max(widest, last.width)
      XCTAssertTrue(last.width.isFinite && last.offset.x.isFinite && last.offset.y.isFinite)
      steps += 1
    }
    XCTAssertEqual(last.width, 2e4, accuracy: 1e-6)
    XCTAssertEqual(simd_length(last.offset), 0)
    XCTAssertGreaterThan(widest, 10 * au, "zooms out on the way")
  }

  func test_flight_hasNoJumpBeforeArrival() {
    var flight = SolarFlight(to: .earth, startOffset: SIMD2(5 * au, 0), startWidth: 66 * au, endWidth: 2e4)
    var last = (offset: SIMD2(5 * au, 0), width: 66 * au)
    while !flight.isFinished {
      let next = flight.advance(by: 1.0 / 120)
      XCTAssertLessThan(simd_distance(next.offset, last.offset), 0.3 * last.width)
      last = next
    }
  }

  func test_orbitPath_passesThroughThePlanetAtEveryZoom() {
    for body in [SolarBody.earth, .neptune, .mercury] {
      let orbit = body.orbit(at: days)!
      for kmPerPoint in [30.0, 1e4, 1e6, 2e7] {
        var camera = SolarCamera()
        camera.center = orbit.position
        camera.kmPerPoint = kmPerPoint
        let line = camera.path(of: orbit, around: .zero)
          .copy(strokingWithWidth: 2, lineCap: .round, lineJoin: .round, miterLimit: 1)
        XCTAssertTrue(line.contains(.zero), "\(body) at \(kmPerPoint) km per point")
      }
    }
  }

  // MARK: - Scene

  private func makeScene() -> SolarSystemScene {
    let scene = SolarSystemScene(size: CGSize(width: 400, height: 800))
    scene.layout(size: CGSize(width: 400, height: 800), clearArea: CGRect(x: 0, y: 100, width: 400, height: 500))
    return scene
  }

  func test_scene_followsThePlanetAndKeepsTheScale() {
    let scene = makeScene()
    scene.rate = .month
    scene.show(.body(.mars), animated: false)
    let scale = scene.camera2D.kmPerPoint

    for _ in 0..<30 { scene.advance(by: 1.0 / 60) }

    XCTAssertEqual(simd_distance(scene.camera2D.center, scene.positions[.mars]!), 0, accuracy: 1e-3)
    XCTAssertEqual(scene.camera2D.kmPerPoint, scale)
  }

  func test_scene_panningLetsGoOfThePlanet() {
    let scene = makeScene()
    scene.show(.body(.earth), animated: false)

    scene.pan(by: CGPoint(x: 10, y: 0))

    XCTAssertNil(scene.followed)
    XCTAssertNil(scene.target)
  }

  func test_scene_zoomKeepsThePointUnderTheFingers() {
    let scene = makeScene()
    scene.show(.innerPlanets, animated: false)
    scene.pan(by: CGPoint(x: 1, y: 1))
    let finger = CGPoint(x: 80, y: -50)
    let before = scene.camera2D.unproject(finger)

    scene.zoom(by: 3, around: finger)

    XCTAssertEqual(simd_distance(scene.camera2D.unproject(finger), before), 0, accuracy: 1)
  }

  func test_scene_isNoLongerFittedAfterZoomAndPan() {
    let scene = makeScene()
    scene.show(.body(.earth), animated: false)
    XCTAssertTrue(scene.isFitted)
    scene.zoom(by: 2, around: .zero)
    XCTAssertFalse(scene.isFitted)
    XCTAssertEqual(scene.target, .body(.earth))
    scene.show(.innerPlanets, animated: false)
    scene.pan(by: CGPoint(x: 1, y: 1))
    XCTAssertFalse(scene.isFitted)
  }

  func test_scene_tapInTheCrowdOpensTheInnerPlanetsFirst() {
    let scene = makeScene()
    scene.show(.allPlanets, animated: false)
    scene.advance(by: 0.01)
    XCTAssertEqual(scene.target(at: .zero), .innerPlanets)
    let neptune = scene.camera2D.project(scene.positions[.neptune]!)
    XCTAssertEqual(scene.target(at: neptune), .body(.neptune))
    XCTAssertNil(scene.target(at: CGPoint(x: 0, y: 5_000)))
  }

  func test_scene_drawsEveryTargetWithAllLayers() {
    let scene = makeScene()
    scene.showsLightRings = true
    scene.showsHeliopause = true
    let targets: [SolarSystemScene.Target] = [.allPlanets, .innerPlanets, .heliosphere]
      + ([.sun] + SolarBody.planets).map { .body($0) }
    for target in targets {
      scene.show(target, animated: false)
      scene.advance(by: 1.0 / 60)
      XCTAssertFalse(scene.children.isEmpty)
    }
  }

  func test_names_neverOverlap() {
    let scene = makeScene()
    for target in [SolarSystemScene.Target.allPlanets, .innerPlanets, .heliosphere, .body(.jupiter)] {
      scene.show(target, animated: false)
      scene.rate = .month
      for _ in 0..<600 {
        scene.advance(by: 1.0 / 15)
        let frames = scene.children.compactMap { ($0 as? SolarBodyNode)?.labelFrame }
        for (index, frame) in frames.enumerated() {
          XCTAssertFalse(frames[(index + 1)...].contains { $0.intersects(frame) }, "\(target)")
        }
      }
    }
  }

  @MainActor
  func test_music_playsOnlyWhenSoundIsOn() throws {
    let defaults = UserDefaults.standard
    let before = defaults.object(forKey: "soundEnabled")
    defer { defaults.set(before, forKey: "soundEnabled") }
    for isOn in [false, true] {
      defaults.set(isOn, forKey: "soundEnabled")
      let controller = SolarSystemViewController {}
      controller.loadViewIfNeeded()
      let skView = try XCTUnwrap(controller.view.subviews.lazy.compactMap { $0 as? SKView }.first)
      let music = try XCTUnwrap(skView.scene).children.filter { $0 is SKAudioNode }
      XCTAssertEqual(music.count, isOn ? 1 : 0)
    }
  }
}
