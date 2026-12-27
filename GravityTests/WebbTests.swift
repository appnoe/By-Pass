import SpriteKit
import XCTest
import simd
@testable import By_Pass

@MainActor
final class WebbTests: XCTestCase {

  /// Reference: NASA/JPL Horizons, target -170 seen from the Earth, on days that
  /// lie between those in the file.
  func test_path_isWhereJPLHorizonsSeesIt() throws {
    let path = try XCTUnwrap(WebbPath.bundled)
    let reference: [(Double, SIMD3<Double>)] = [
      (9_399.5, [1_168_961, 259_401, 281_355]),
      (9_859.5, [199_068, 1_647_198, -313_292]),
      (11_030.5, [-1_251_391, -357_501, 196_715]),
    ]
    for (days, expected) in reference {
      let position = try XCTUnwrap(path.position(at: days))
      XCTAssertLessThan(simd_distance(position, expected), 500, "day \(days)")
    }
  }

  func test_path_staysAroundL2BeyondTheEarth() throws {
    let path = try XCTUnwrap(WebbPath.bundled)
    for days in stride(from: path.days.lowerBound, through: path.days.upperBound, by: 5) {
      let position = try XCTUnwrap(path.position(at: days))
      let l2 = WebbPath.l2(at: days)
      XCTAssertEqual(simd_length(l2), 1_508_000, accuracy: 30_000)
      XCTAssertLessThan(simd_distance(position, l2), 1_000_000)
      XCTAssertGreaterThan(simd_distance(position, l2), 200_000)
      XCTAssertGreaterThan(simd_dot(position, l2), 0)
    }
  }

  func test_path_endsWhereNothingIsKnown() throws {
    let path = try XCTUnwrap(WebbPath.bundled)
    XCTAssertNotNil(path.position(at: path.days.lowerBound))
    XCTAssertNotNil(path.position(at: path.days.upperBound))
    XCTAssertNil(path.position(at: path.days.lowerBound - 0.1))
    XCTAssertNil(path.position(at: path.days.upperBound + 0.1))
    XCTAssertTrue(path.days.contains(SolarSystem.days(of: Date())))
  }

  func test_loop_passesThroughTheTelescope() throws {
    let path = try XCTUnwrap(WebbPath.bundled)
    let position = try XCTUnwrap(path.position(at: 9_857.3))
    let loop = path.loop(at: 9_857.3)
    XCTAssertEqual(loop.count, 91)
    XCTAssertEqual(simd_distance(loop[45], position), 0, accuracy: 1e-3)
    // closed but for a small gap
    XCTAssertLessThan(simd_distance(loop[0], loop[90]), 250_000)
  }

  func test_path_refusesWhatItCannotRead() {
    let header = "DAYS,X,Y,Z\n"
    XCTAssertNil(WebbPath(csv: ""))
    XCTAssertNil(WebbPath(csv: header + "0,1,2,3\n"))
    XCTAssertNil(WebbPath(csv: header + "0,1,2,3\n4,1,2,3\n8,1,2,3\n13,1,2,3\n"))
    XCTAssertNil(WebbPath(csv: header + "0,1,2,3\n4,1,2,3\n8,1,2\n12,1,2,3\n"))
    XCTAssertNotNil(WebbPath(csv: header + "0,1,2,3\n4,1,2,3\n8,1,2,3\n12,1,2,3\n"))
  }

  // MARK: - Scene

  private func makeScene() -> SolarSystemScene {
    let scene = SolarSystemScene(size: CGSize(width: 400, height: 800))
    scene.layout(size: CGSize(width: 400, height: 800), clearArea: CGRect(x: 0, y: 100, width: 400, height: 500))
    scene.rate = .minute
    scene.showsWebb = true
    return scene
  }

  private func run(_ scene: SolarSystemScene) {
    for _ in 0..<60 { scene.advance(by: 1.0 / 60) }
  }

  func test_scene_showsTheTelescopeInItsTrueDistance() throws {
    let scene = makeScene()
    scene.show(.webb, animated: false)
    run(scene)
    XCTAssertEqual(scene.webbLayer.alpha, 1, accuracy: 1e-3)
    let point = try XCTUnwrap(scene.webbLayer.telescopePoint)
    // seen from above, without its height above the orbit of the Earth
    let position = try XCTUnwrap(WebbPath.bundled?.position(at: scene.days))
    XCTAssertEqual(Double(hypot(point.x, point.y)) * scene.camera2D.kmPerPoint, hypot(position.x, position.y), accuracy: 5_000)
    XCTAssertEqual(scene.target(at: point), .webb)

    scene.showsWebb = false
    run(scene)
    XCTAssertTrue(scene.webbLayer.isHidden)
    XCTAssertNotEqual(scene.target(at: point), .webb)
  }

  func test_scene_hidesTheTelescopeFromFarAwayAndOutsideTheKnownDays() throws {
    let scene = makeScene()
    scene.show(.innerPlanets, animated: false)
    run(scene)
    XCTAssertTrue(scene.webbLayer.isHidden)

    scene.show(.webb, animated: false)
    scene.rate = .year
    for _ in 0..<(8 * 15) { scene.advance(by: 1.0 / 15) }
    XCTAssertFalse(scene.webbLayer.isKnown(at: scene.days))
    XCTAssertNil(scene.webbLayer.telescopePoint)
    XCTAssertNil(scene.webbLayer.distance(at: scene.days))
  }

  func test_names_stayInTheFreeAreaAndOverlapNothing() {
    let scene = makeScene()
    scene.show(.webb, animated: false)
    scene.rate = .month
    var count = 0
    for _ in 0..<(12 * 15) {
      scene.advance(by: 1.0 / 15)
      let planet = CGRect(x: -9, y: -9, width: 18, height: 18)
      let names = scene.webbLayer.placeLabels(avoiding: [planet])
      XCTAssertFalse(names.contains { $0.intersects(planet) })
      count += names.count
      XCTAssertTrue(names.allSatisfy { CGRect(x: -200, y: -250, width: 400, height: 500).contains($0) })
      if names.count == 2 { XCTAssertFalse(names[0].intersects(names[1])) }
    }
    XCTAssertGreaterThan(count, 300)
  }
}
