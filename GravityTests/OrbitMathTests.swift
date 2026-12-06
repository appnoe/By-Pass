import XCTest
@testable import By_Pass
import SpriteKit

final class OrbitMathTests: XCTestCase {

  let gm = GravityModel.gravityStrength

  func test_period_circularOrbit_matchesKeplersThirdLaw() throws {
    let r: CGFloat = 200
    let v = (gm / r).squareRoot()

    let period = try XCTUnwrap(OrbitMath.period(relativePosition: CGVector(dx: r, dy: 0), velocity: CGVector(dx: 0, dy: v), gm: gm))

    XCTAssertEqual(period, 2 * .pi * (r * r * r / gm).squareRoot(), accuracy: 1e-6)
  }

  func test_period_isNilOnEscapeTrajectory() {
    let r: CGFloat = 200
    let escape = (2 * gm / r).squareRoot()

    XCTAssertNil(OrbitMath.period(relativePosition: CGVector(dx: r, dy: 0), velocity: CGVector(dx: 0, dy: escape * 1.01), gm: gm))
    XCTAssertNotNil(OrbitMath.period(relativePosition: CGVector(dx: r, dy: 0), velocity: CGVector(dx: 0, dy: escape * 0.99), gm: gm))
  }

  func test_angleDelta_wrapsAcrossMinusPi() {
    XCTAssertEqual(OrbitMath.angleDelta(from: 3.0, to: -3.0), 2 * .pi - 6, accuracy: 1e-9)
    XCTAssertEqual(OrbitMath.angleDelta(from: -3.0, to: 3.0), 6 - 2 * .pi, accuracy: 1e-9)
    XCTAssertEqual(OrbitMath.angleDelta(from: 0.1, to: 0.3), 0.2, accuracy: 1e-9)
  }

  func test_polygonArea_square() {
    let square = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10), CGPoint(x: 0, y: 10)]
    XCTAssertEqual(OrbitMath.polygonArea(square), 100, accuracy: 1e-9)
    XCTAssertEqual(OrbitMath.polygonArea(Array(square.reversed())), 100, accuracy: 1e-9)
  }

  // MARK: - Against a numerically integrated ellipse

  /// Integrates an eccentric orbit (velocity Verlet, small steps) and checks that
  /// the measured period matches the analytic one and that equal times sweep
  /// equal areas.
  func test_ellipse_measuredPeriodAndEqualAreas() throws {
    var pos = CGPoint(x: 250, y: 0)
    var vel = CGVector(dx: 0, dy: (gm / 250).squareRoot() * 0.8)   // apoapsis of an ellipse
    let analytic = try XCTUnwrap(OrbitMath.period(relativePosition: CGVector(dx: pos.x, dy: pos.y), velocity: vel, gm: gm))

    func acceleration(_ p: CGPoint) -> CGVector {
      let r2 = p.x * p.x + p.y * p.y
      let r = r2.squareRoot()
      return CGVector(dx: -gm * p.x / (r2 * r), dy: -gm * p.y / (r2 * r))
    }

    let dt: CGFloat = 1.0 / 2000
    var tracker = RevolutionTracker(angle: atan2(pos.y, pos.x))
    let sectorTime = analytic / 8
    var sectorPoints = [pos]
    var sectorElapsed: CGFloat = 0
    var areas: [CGFloat] = []
    var acc = acceleration(pos)

    while tracker.period == nil {
      pos.x += vel.dx * dt + acc.dx * dt * dt / 2
      pos.y += vel.dy * dt + acc.dy * dt * dt / 2
      let next = acceleration(pos)
      vel.dx += (acc.dx + next.dx) * dt / 2
      vel.dy += (acc.dy + next.dy) * dt / 2
      acc = next

      tracker.update(angle: atan2(pos.y, pos.x), dt: dt)
      sectorPoints.append(pos)
      sectorElapsed += dt
      if sectorElapsed >= sectorTime {
        areas.append(OrbitMath.polygonArea([.zero] + sectorPoints))
        sectorPoints = [pos]
        sectorElapsed -= sectorTime
      }
    }

    let measured = try XCTUnwrap(tracker.period)
    XCTAssertEqual(measured, analytic, accuracy: analytic * 0.002)
    XCTAssertGreaterThanOrEqual(areas.count, 7)
    let first = areas[0]
    for area in areas {
      XCTAssertEqual(area, first, accuracy: first * 0.01, "Kepler's second law")
    }
  }
}

@MainActor
final class LearningOverlayTests: XCTestCase {

  func test_overlay_drawsAndCleansUpPerPlanet() throws {
    let scene = SKScene(size: CGSize(width: 750, height: 1334))
    let model = GravityModel()
    model.setup(scene: scene)
    model.setNumberOfBlackHoles(to: 1, in: scene)
    let overlay = LearningOverlay()
    scene.addChild(overlay)
    let sun = model.activeSunPositions()[0]
    let gm = GravityModel.gravityStrength

    // a bound planet (circular speed) and an escaping one (1.5 × escape speed)
    let bound = launch(model, scene, at: CGPoint(x: sun.x + 200, y: sun.y), velocity: CGVector(dx: 0, dy: (gm / 200).squareRoot()))
    let escaping = launch(model, scene, at: CGPoint(x: sun.x - 300, y: sun.y), velocity: CGVector(dx: 0, dy: 1.5 * (2 * gm / 300).squareRoot()))

    // advance the bound planet along its circle for a few seconds so that Kepler sectors are completed
    let dt: CGFloat = 1.0 / 60
    for step in 0..<300 {
      let angle = CGFloat(step) * dt * (gm / 200).squareRoot() / 200
      bound.position = CGPoint(x: sun.x + 200 * cos(angle), y: sun.y + 200 * sin(angle))
      bound.physicsBody?.velocity = CGVector(dx: -sin(angle), dy: cos(angle)) * (gm / 200).squareRoot()
      overlay.update(model: model, dt: dt)
    }

    let arrows = overlay.children.compactMap { $0 as? SKShapeNode }.filter { $0.zPosition == 25 }
    let texts = overlay.children.compactMap { ($0 as? SKLabelNode)?.attributedText?.string }
    XCTAssertEqual(arrows.count, 2)
    XCTAssertEqual(texts.filter { $0.hasPrefix("T ≈ ") }.count, 1, "\(texts)")
    XCTAssertEqual(texts.filter { $0.hasPrefix("A = ") }.count, 6, "six Kepler sectors are kept, \(texts)")
    let areas = texts.filter { $0.hasPrefix("A = ") }
    // decimal separator depends on the simulator's language
    XCTAssertTrue(areas.allSatisfy { $0 == "A = 1.00" || $0 == "A = 1,00" }, "equal times, equal areas: \(areas)")
    _ = escaping

    model.clear()
    overlay.update(model: model, dt: dt)

    XCTAssertTrue(overlay.children.isEmpty)
  }

  private func launch(_ model: GravityModel, _ scene: SKScene, at position: CGPoint, velocity: CGVector) -> Satellite {
    let id = Int.random(in: 0..<Int.max)
    let node = model.satellite(with: position, id: id) as! Satellite
    scene.addChild(node)
    model.addVelocityToSatellite(id: id, input: position)
    node.physicsBody?.velocity = velocity
    return node
  }

}

private func * (v: CGVector, k: CGFloat) -> CGVector { CGVector(dx: v.dx * k, dy: v.dy * k) }
