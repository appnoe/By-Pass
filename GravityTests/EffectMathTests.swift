import XCTest
@testable import By_Pass

final class EffectMathTests: XCTestCase {

  func test_collisionOutcome_dependsOnSpeed() {
    XCTAssertEqual(EffectMath.collisionOutcome(relativeSpeed: 20), .merge)
    XCTAssertEqual(EffectMath.collisionOutcome(relativeSpeed: 140), .chip)
    XCTAssertEqual(EffectMath.collisionOutcome(relativeSpeed: 300), .shatter)
  }

  func test_mergedVelocity_conservesMomentum() {
    let v = EffectMath.mergedVelocity(CGVector(dx: 30, dy: 0), mass: 10, CGVector(dx: -10, dy: 20), mass: 30)

    XCTAssertEqual(v.dx * 40, 30 * 10 - 10 * 30, accuracy: 0.001)
    XCTAssertEqual(v.dy * 40, 20 * 30, accuracy: 0.001)
  }

  func test_tidalStretch_growsTowardsTheSun() {
    let far = EffectMath.tidalStretch(distance: 400, limit: 75, range: 150, maximum: 1.9)
    let near = EffectMath.tidalStretch(distance: 100, limit: 75, range: 150, maximum: 1.9)

    XCTAssertEqual(far, 1)
    XCTAssertGreaterThan(near, 1)
    XCTAssertEqual(EffectMath.tidalStretch(distance: 10, limit: 75, range: 150, maximum: 1.9), 1.9, accuracy: 0.001)
  }

  func test_inspiral_startsAtFullDistanceAndEndsAtZero() {
    XCTAssertEqual(EffectMath.inspiralSeparation(time: 0), 1)
    XCTAssertEqual(EffectMath.inspiralSeparation(time: EffectMath.inspiralDuration + 1), 0)
    XCTAssertEqual(EffectMath.inspiralSpinUp(separation: 1), 1)
  }

  func test_acceleration_pointsTowardsMassAndAwayFromAntigravity() {
    let mass = EffectMath.Attractor(position: CGPoint(x: 100, y: 0), gm: 10_000)
    let repeller = EffectMath.Attractor(position: CGPoint(x: 100, y: 0), gm: -10_000)

    XCTAssertEqual(EffectMath.acceleration(at: .zero, towards: [mass]).dx, 1, accuracy: 0.001)
    XCTAssertEqual(EffectMath.acceleration(at: .zero, towards: [repeller]).dx, -1, accuracy: 0.001)
  }

  func test_waveProfile_pushesBothWaysAndFadesOut() {
    XCTAssertEqual(EffectMath.waveProfile(distance: 0), 1)
    XCTAssertLessThan(EffectMath.waveProfile(distance: EffectMath.waveWidth), 0)
    XCTAssertEqual(EffectMath.waveProfile(distance: 4 * EffectMath.waveWidth), 0, accuracy: 0.001)
  }

  func test_gridOffset_neverPassesTheMass() {
    for x in stride(from: CGFloat(5), through: 600, by: 5) {
      let offset = EffectMath.gridOffset(at: CGPoint(x: x, y: 0), masses: [(position: .zero, weight: 3)])
      XCTAssertLessThan(offset.dx, 0)
      XCTAssertGreaterThan(x + offset.dx, 0)
    }
  }
}
