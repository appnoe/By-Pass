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
      let position = body.position(at: days)
      let error = simd_distance(SIMD2(position.x, position.y), expected) / simd_length(expected)
      XCTAssertLessThan(error, 0.002, "\(body)")
    }
  }

  func test_moons_areCloseToWhereJPLHorizonsSeesThem() {
    let reference: [(SolarBody, SIMD3<Double>)] = [
      (.moon, SIMD3(-186_906, 306_677, 10_873)),
      (.phobos, SIMD3(-7_333, 4_590, 3_750)),
      (.deimos, SIMD3(-20_906, -5_861, 8_872)),
      (.io, SIMD3(232_795, -349_539, -9_316)),
      (.europa, SIMD3(449_475, -506_495, -6_171)),
      (.ganymede, SIMD3(749_662, 761_661, 40_105)),
      (.callisto, SIMD3(68_694, -1_882_383, -58_040)),
      (.mimas, SIMD3(-85_338, 145_350, -72_616)),
      (.enceladus, SIMD3(-236_232, -17_566, 32_050)),
      (.tethys, SIMD3(-292_988, -11_479, 29_123)),
      (.dione, SIMD3(130_379, -319_535, 154_690)),
      (.rhea, SIMD3(348_636, 334_569, -209_985)),
      (.titan, SIMD3(-1_214_207, 321_727, -45_114)),
      (.iapetus, SIMD3(1_692_637, -3_074_313, 366_560)),
      (.ariel, SIMD3(-135_621, 11_078, -133_893)),
      (.umbriel, SIMD3(-144_817, 504, -223_617)),
      (.titania, SIMD3(-195_308, -11_592, -389_693)),
      (.oberon, SIMD3(-570_858, 122_337, -14_406)),
      (.miranda, SIMD3(107_564, -22_795, 69_023)),
      (.triton, SIMD3(-190_157, 125_243, 271_993)),
    ]
    XCTAssertEqual(Set(reference.map(\.0)), Set(SolarBody.planets.flatMap(\.moons)))
    for (body, expected) in reference {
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
    var flight = SolarFlight(to: .earth, startOffset: SIMD3(5 * au, 0, 0), startWidth: 66 * au, endWidth: 2e4)
    var last = (offset: SIMD3(5 * au, 0, 0), width: 66 * au)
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

  // MARK: - Tilt

  func test_orbits_areInclinedToThePlaneOfTheEarth() {
    let orbit = SolarBody.mercury.orbit(at: days)!
    let normal = simd_normalize(simd_cross(orbit.major, orbit.minor))
    XCTAssertEqual(acos(normal.z) * 180 / .pi, 7.0, accuracy: 0.05)
    XCTAssertEqual(simd_dot(orbit.major, orbit.minor) / simd_length_squared(orbit.major), 0, accuracy: 1e-9)
    XCTAssertEqual(SolarBody.earth.position(at: days).z / au, 0, accuracy: 1e-4)
  }

  func test_tilt_foreshortensThePlaneButNotTheScale() {
    var camera = SolarCamera()
    camera.tilt = .pi / 3
    XCTAssertEqual(camera.project(SIMD3(100, 0, 0)).x, 100, accuracy: 1e-9)
    XCTAssertEqual(camera.project(SIMD3(0, 100, 0)).y, 50, accuracy: 1e-9)
    XCTAssertGreaterThan(camera.project(SIMD3(0, 0, 100)).y, 0, "north is up")
    XCTAssertLessThan(camera.turned(SIMD3(0, 100, 0)).z, 0, "the upper edge leans away")
    let finger = CGPoint(x: 30, y: -70)
    XCTAssertEqual(camera.project(camera.unproject(finger)).y, finger.y, accuracy: 1e-9)
  }

  func test_visiblePlane_isWhatLiesUnderTheEdgesOfTheScreen() {
    var camera = SolarCamera()
    camera.center = SIMD3(300, -200, 90)
    camera.kmPerPoint = 2
    camera.tilt = 1
    let plane = camera.visiblePlane
    let corner = camera.project(SIMD3(plane.maxX, plane.maxY, 0))
    XCTAssertEqual(corner.x, camera.viewport.maxX, accuracy: 1e-6)
    XCTAssertEqual(corner.y, camera.viewport.maxY, accuracy: 1e-6)
  }

  func test_scene_tiltStaysWithinItsLimits() {
    let scene = makeScene()
    scene.show(.innerPlanets, animated: false)
    scene.tilt(by: 10)
    XCTAssertEqual(scene.camera2D.tilt, SolarCamera.steepestTilt)
    XCTAssertEqual(scene.target, .innerPlanets)
    scene.tilt(by: -10)
    XCTAssertEqual(scene.camera2D.tilt, 0)
  }

  func test_scene_tiltKeepsThePlanetInTheMiddle() {
    let scene = makeScene()
    scene.rate = .realTime
    scene.show(.body(.mercury), animated: false)
    // lets go of the planet, and leaves the height of the camera to chance
    scene.pan(by: CGPoint(x: 5, y: 5))
    scene.show(.body(.sun), animated: false)
    let away = scene.camera2D.project(scene.positions[.mercury]!)
    scene.pan(by: CGPoint(x: -away.x, y: -away.y))
    scene.zoom(by: 200, around: .zero)

    scene.tilt(by: 1)

    let point = scene.camera2D.project(scene.positions[.mercury]!)
    XCTAssertLessThan(hypot(point.x, point.y), 5)
  }

  func test_scene_flightToAPlanetInViewStaysClose() {
    let scene = makeScene()
    scene.rate = .realTime
    scene.show(.body(.sun), animated: false)
    let away = scene.camera2D.project(scene.positions[.saturn]!)
    scene.pan(by: CGPoint(x: -away.x, y: -away.y))
    scene.zoom(by: 2, around: .zero)
    let start = scene.camera2D.kmPerPoint

    scene.show(.body(.saturn), animated: true)

    var widest = 0.0
    for _ in 0..<300 {
      scene.advance(by: 1.0 / 60)
      widest = max(widest, scene.camera2D.kmPerPoint)
    }
    XCTAssertLessThan(widest, 1.05 * start)
  }

  func test_scene_panAndZoomFollowTheFingersWhileTilted() {
    let scene = makeScene()
    scene.show(.innerPlanets, animated: false)
    scene.tilt(by: 1)
    let before = scene.camera2D.project(.zero)
    scene.pan(by: CGPoint(x: 20, y: 30))
    let after = scene.camera2D.project(.zero)
    XCTAssertEqual(after.x - before.x, 20, accuracy: 1e-6)
    XCTAssertEqual(after.y - before.y, 30, accuracy: 1e-6)

    let place = scene.camera2D.unproject(CGPoint(x: 60, y: 90))
    scene.zoom(by: 2, around: CGPoint(x: 60, y: 90))
    XCTAssertEqual(scene.camera2D.project(place).y, 90, accuracy: 1e-6)
  }

  func test_tiltGesture_needsBothFingersToMoveTheSameWay() {
    func isTilt(_ a: (Double, Double), _ b: (Double, Double)) -> Bool {
      TiltGestureRecognizer.isTilt([CGVector(dx: a.0, dy: a.1), CGVector(dx: b.0, dy: b.1)])
    }
    XCTAssertTrue(isTilt((0, -10), (1, -10)))
    XCTAssertTrue(isTilt((0, 16), (0, 5)), "one finger may lag behind")
    XCTAssertFalse(isTilt((0, -20), (0, 0)), "one finger rests")
    XCTAssertFalse(isTilt((0, -20), (0, -1)), "a resting finger trembles")
    XCTAssertFalse(isTilt((0, -20), (0, 8)), "moving apart")
    XCTAssertFalse(isTilt((12, 5), (12, 5)), "sideways")
  }

  func test_planets_neverHideBehindTheSun() {
    var camera = SolarCamera()
    camera.tilt = SolarCamera.steepestTilt
    for body in SolarBody.planets {
      let orbit = body.orbit(at: days)!
      for step in 0..<360 {
        let point = camera.project(orbit.point(at: Double(step) * .pi / 180))
        XCTAssertGreaterThan(hypot(point.x, point.y), SolarBody.sun.radius, "\(body)")
      }
    }
  }

  // MARK: - Moons

  func test_moons_areListedFromTheInsideOut() {
    XCTAssertEqual(SolarBody.planets.map(\.moons.count), [0, 0, 1, 2, 4, 7, 5, 1])
    XCTAssertTrue(SolarBody.sun.moons.isEmpty)
    for planet in SolarBody.planets {
      let distances = planet.moons.map { $0.orbit(at: days)!.semiMajorAxis }
      XCTAssertEqual(distances, distances.sorted())
    }
  }

  /// Kepler's third law ties distances and speeds together: every moon has to
  /// yield the same mass for its planet.
  func test_moons_ofAPlanetAgreeOnItsMass() {
    for planet in SolarBody.planets {
      let masses = planet.moons.map { pow($0.orbit(at: days)!.semiMajorAxis, 3) / pow($0.rotationHours, 2) }
      for mass in masses { XCTAssertEqual(mass / masses[0], 1, accuracy: 0.02, "\(planet)") }
    }
  }

  func test_moons_circleAboveTheEquatorOfTheirPlanet() {
    for moon in SolarBody.planets.flatMap(\.moons) where ![.moon, .iapetus, .triton].contains(moon) {
      let along = simd_dot(moon.orbit(at: days)!.normal, moon.parent!.pole!)
      // Uranus and its moons turn clockwise seen from what counts as its north pole
      let sign: Double = moon.parent == .uranus ? -1 : 1
      XCTAssertGreaterThan(along * sign, cos(5 * Double.pi / 180), "\(moon)")
    }
  }

  func test_axis_leansTheWayThePoleDoes() {
    for pole in [SIMD3(0.3, 0.4, 0.866), SIMD3(-0.6, -0.1, -0.79), SIMD3(0, -0.5, 0.866)].map(simd_normalize) {
      let axis = SolarAxis(pole: pole)
      // what the shader takes for the pole, turned like the sprite
      let x = sin(axis.roll) * sin(axis.tilt), y = -cos(axis.roll) * sin(axis.tilt)
      XCTAssertEqual(x, pole.x, accuracy: 1e-3)
      XCTAssertEqual(y, pole.y, accuracy: 1e-3)
      XCTAssertEqual(cos(axis.tilt), pole.z, accuracy: 1e-3)
    }
    XCTAssertGreaterThan(abs(cos(SolarAxis(pole: SIMD3(1, 0, 0)).tilt)), 0.005, "rings keep a height")
  }

  func test_scene_showsAllMoonsOfAPlanetAtOnce() {
    let scene = makeScene()
    scene.rate = .realTime
    for planet in SolarBody.planets where !planet.moons.isEmpty {
      scene.show(.moons(planet), animated: false)
      scene.advance(by: 1.0 / 60)
      XCTAssertEqual(scene.followed, planet)
      for moon in planet.moons where moon != .iapetus {
        let point = scene.camera2D.project(scene.positions[moon]!)
        XCTAssertLessThan(max(abs(point.x), abs(point.y)), 200, "\(moon)")
        XCTAssertNotNil(scene.target(at: point), "\(moon)")
        XCTAssertNotEqual(scene.target(at: point), .innerPlanets)
      }
    }
  }

  func test_axis_countsTheRotationFromTheSameDirectionAtEveryTilt() {
    let pole = SolarBody.jupiter.pole!
    let start = simd_normalize(simd_cross(pole, SIMD3(1, 0, 0))), other = simd_cross(pole, start)
    var camera = SolarCamera()
    for step in 0...15 {
      camera.tilt = Double(step) * 5 * .pi / 180
      let axis = SolarAxis(pole: camera.turned(pole))
      let turn = axis.angle(of: camera.turned(other)) - axis.angle(of: camera.turned(start))
      XCTAssertEqual(cos(turn), 0, accuracy: 0.02)
      XCTAssertEqual(sin(turn), 1, accuracy: 0.02)
    }
  }

  func test_scene_zoomsIntoPhobosDespiteMars() {
    let scene = makeScene()
    scene.show(.body(.phobos), animated: false)
    let before = scene.camera2D.kmPerPoint
    scene.zoom(by: 0.5, around: .zero)
    scene.zoom(by: 1.8, around: .zero)
    XCTAssertEqual(scene.camera2D.kmPerPoint, before / 0.9, accuracy: before * 1e-6)
  }

  func test_scene_tapHitsAMoonInFrontOfItsPlanet() {
    let scene = makeScene()
    scene.rate = .hour
    scene.show(.body(.uranus), animated: false)
    scene.zoom(by: 0.5, around: .zero)
    var hits = 0
    for _ in 0..<900 {
      scene.advance(by: 1.0 / 15)
      let place = scene.camera2D.turned(scene.positions[.miranda]! - scene.positions[.uranus]!)
      guard hypot(place.x, place.y) < SolarBody.uranus.radius * 0.9 else { continue }
      let point = scene.camera2D.project(scene.positions[.miranda]!)
      XCTAssertEqual(scene.target(at: point) == .body(.miranda), place.z > 0)
      XCTAssertEqual(scene.isCovered(.miranda), place.z < 0)
      hits += 1
    }
    XCTAssertGreaterThan(hits, 0)
  }

  func test_orbit_isSplitWhereItPassesThePlaneOfThePlanet() {
    var camera = SolarCamera()
    for moon in [SolarBody.miranda, .mimas, .triton, .moon] {
      for tilt in [0.0, 0.6, 1.3] {
        camera.tilt = tilt
        let orbit = moon.orbit(at: days)!
        let near = camera.nearPart(of: orbit)
        for step in 1..<20 {
          let part = Double(step) / 20
          let inside = near.lowerBound + part * (near.upperBound - near.lowerBound)
          let outside = near.upperBound + part * (near.lowerBound + 2 * .pi - near.upperBound)
          XCTAssertGreaterThan(camera.turned(orbit.point(at: inside)).z, 0, "\(moon)")
          XCTAssertLessThan(camera.turned(orbit.point(at: outside)).z, 0, "\(moon)")
        }
      }
    }
  }

  func test_scene_drawsMoonsInFrontOfAndBehindTheirPlanet() {
    let scene = makeScene()
    scene.rate = .hour
    scene.show(.moons(.uranus), animated: false)
    var depths: Set<Bool> = []
    let node = scene.children.compactMap { $0 as? SolarBodyNode }.first { $0.body == .miranda }!
    for _ in 0..<600 {
      scene.advance(by: 1.0 / 15)
      let place = scene.camera2D.turned(scene.positions[.miranda]! - scene.positions[.uranus]!)
      XCTAssertEqual(node.zPosition > 7, place.z > 0)
      depths.insert(place.z > 0)
    }
    XCTAssertEqual(depths.count, 2)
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
      + SolarBody.allCases.map { .body($0) } + SolarBody.planets.filter { !$0.moons.isEmpty }.map { .moons($0) }
    for target in targets {
      scene.show(target, animated: false)
      scene.advance(by: 1.0 / 60)
      XCTAssertFalse(scene.children.isEmpty)
    }
  }

  func test_names_neverOverlap() {
    let scene = makeScene()
    for target in [SolarSystemScene.Target.allPlanets, .innerPlanets, .heliosphere, .body(.jupiter), .moons(.saturn)] {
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
