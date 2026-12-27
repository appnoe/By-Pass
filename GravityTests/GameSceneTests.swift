//  Created by Dominik Hauser on 02.01.22.
//  Copyright © 2022 dasdom. All rights reserved.
//

import XCTest
@testable import By_Pass
import SpriteKit

@MainActor
final class GameSceneTests: XCTestCase {

  var sut: GameScene!
  var skView: SKView!

  override func setUp() async throws {
    skView = SKView(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
    sut = GameScene()
    skView.presentScene(sut)
  }

  override func tearDown() async throws {
    skView = nil
    sut = nil
  }

  func test_random_addsFiveSatellitesToScene() {
    sut.random(direction: .clockWise)

    XCTAssertEqual(sut.model.satelliteNodes.count, 5)
    XCTAssertEqual(sut.children.compactMap { $0 as? Satellite }.count, 5)
  }

  func test_setSimulationSpeed_scalesPhysics() {
    sut.setSimulationSpeed(3)
    XCTAssertEqual(sut.physicsWorld.speed, 3)

    sut.setSimulationSpeed(1)
    XCTAssertEqual(sut.physicsWorld.speed, 1)
  }

  // MARK: - Touches

  func test_twoFingerTapWithoutPinch_doesNotBlockPlacingPlanets() {
    let first = FakeTouch(at: CGPoint(x: 100, y: 0))
    let second = FakeTouch(at: CGPoint(x: -100, y: 0))
    sut.touchesBegan([first], with: FakeEvent([first]))
    sut.touchesBegan([second], with: FakeEvent([first, second]))
    XCTAssertTrue(sut.model.satelliteNodes.isEmpty)

    first.fakePhase = .ended
    sut.touchesEnded([first], with: FakeEvent([first, second]))
    XCTAssertTrue(sut.isPinching, "one finger is still down")
    second.fakePhase = .ended
    sut.touchesEnded([second], with: FakeEvent([second]))

    XCTAssertFalse(sut.isPinching)
    let next = FakeTouch(at: CGPoint(x: 200, y: 0))
    sut.touchesBegan([next], with: FakeEvent([next]))
    XCTAssertEqual(sut.model.satelliteNodes.count, 1)
  }

  func test_orbitPreview_withSeveralSunsOnlyWhileTheyAreFixed() {
    sut.model.setNumberOfBlackHoles(to: 2, in: sut)
    // a drag always adds the velocity indicator, the preview is a second node
    func dragShowsPreview() -> Bool {
      let touch = FakeTouch(at: CGPoint(x: 250, y: 0))
      sut.touchesBegan([touch], with: FakeEvent([touch]))
      let before = sut.children.count
      touch.point = CGPoint(x: 250, y: -150)
      sut.touchesMoved([touch], with: FakeEvent([touch]))
      let added = sut.children.count - before
      sut.touchesCancelled([touch], with: FakeEvent([touch]))
      return added == 2
    }

    XCTAssertFalse(dragShowsPreview())
    sut.setEffects([.fixedSuns])
    XCTAssertTrue(dragShowsPreview())
  }

  func test_zoomedOut_sameDragLaunchesSlower() throws {
    func launchSpeed(zoom: CGFloat) throws -> CGFloat {
      sut.applyPinchScale(zoom)
      let touch = FakeTouch(at: CGPoint(x: 200 * zoom, y: 0))
      sut.touchesBegan([touch], with: FakeEvent([touch]))
      touch.point.y = -100 * zoom
      touch.fakePhase = .ended
      sut.touchesEnded([touch], with: FakeEvent([touch]))
      return try XCTUnwrap(sut.model.satelliteNodes.last?.physicsBody?.velocity.dy)
    }

    XCTAssertEqual(try launchSpeed(zoom: 1), 60, accuracy: 0.01)
    XCTAssertEqual(try launchSpeed(zoom: 4), 30, accuracy: 0.01)
  }

  func test_cancelledTouch_discardsPlanetInsteadOfLaunchingIt() {
    let touch = FakeTouch(at: CGPoint(x: 100, y: 0))
    sut.touchesBegan([touch], with: FakeEvent([touch]))
    XCTAssertEqual(sut.model.satelliteNodes.count, 1)

    touch.fakePhase = .cancelled
    sut.touchesCancelled([touch], with: FakeEvent([touch]))

    XCTAssertTrue(sut.model.satelliteNodes.isEmpty)
    XCTAssertTrue(sut.model.temporaryNodes.isEmpty)
    XCTAssertFalse(sut.isPinching)
  }
}

@MainActor
final class OrbitTrailTests: XCTestCase {

  private let layer = OrbitTrailLayer()
  private let frame: CGFloat = 1.0 / 60.0

  /// Circle of 200 points radius, 2 radians per second.
  private func place(_ planet: Satellite, at time: CGFloat) {
    planet.position = CGPoint(x: 200 * cos(2 * time), y: 200 * sin(2 * time))
    planet.physicsBody?.velocity = CGVector(dx: -400 * sin(2 * time), dy: 400 * cos(2 * time))
  }

  private func makePlanet() -> Satellite {
    let planet = Satellite(position: .zero)
    planet.addPhysicsBody(with: .zero)
    return planet
  }

  private func fly(_ planet: Satellite, frames: ClosedRange<Int>, displayScale: CGFloat = 1) {
    for index in frames {
      place(planet, at: CGFloat(index) * frame)
      layer.update(planets: [planet], time: CGFloat(index) * frame, realTime: frame,
                   isRewinding: false, displayScale: displayScale)
    }
  }

  private func paths(of planet: Satellite) -> [CGPath] {
    planet.trail.children.compactMap { ($0 as? SKShapeNode)?.path }
  }

  func test_line_followsTheOrbitWithoutGaps() {
    let planet = makePlanet()
    fly(planet, frames: 0...120)

    var points: [CGPoint] = []
    for path in paths(of: planet) {
      path.applyWithBlock { points.append($0.pointee.points[0]) }
    }
    XCTAssertGreaterThan(planet.trail.pieceCount, 1)
    for point in points { XCTAssertEqual(hypot(point.x, point.y), 200, accuracy: 0.05) }
    for (a, b) in zip(points, points.dropFirst()) { XCTAssertLessThan(hypot(a.x - b.x, a.y - b.y), 14) }
    XCTAssertEqual(points.last?.x ?? 0, planet.position.x, accuracy: 0.01)
    XCTAssertEqual(points.last?.y ?? 0, planet.position.y, accuracy: 0.01)
  }

  func test_line_staysRoundWhenSamplesAreFarApart() {
    // fast forward at a low frame rate: 20 points and 0.1 radians per frame
    let planet = makePlanet()
    for index in 0...30 {
      place(planet, at: CGFloat(index) * 0.05)
      layer.update(planets: [planet], time: CGFloat(index) * 0.05, realTime: frame,
                   isRewinding: false, displayScale: 1)
    }

    for path in paths(of: planet) {
      var last: CGPoint?
      path.applyWithBlock { element in
        let point = element.pointee.points[0]
        if let last { XCTAssertEqual(hypot(point.x + last.x, point.y + last.y) / 2, 200, accuracy: 0.1) }
        last = point
      }
    }
  }

  func test_line_isEquallyThinOnEveryDisplay() throws {
    let planet = makePlanet()
    for scale in [0.65, 1.83] {
      fly(planet, frames: 0...10, displayScale: scale)
      for case let node as SKShapeNode in planet.trail.children {
        XCTAssertEqual(node.lineWidth * scale, OrbitTrailLayer.lineWidth, accuracy: 0.001)
      }
    }
  }

  func test_line_disappearsAfterItsLifetime() throws {
    let planet = makePlanet()
    fly(planet, frames: 0...(60 * 40))

    let oldest = try XCTUnwrap(planet.trail.samples.first)
    XCTAssertEqual(oldest.time, 40 - OrbitTrail.lifetime, accuracy: 0.1)
    XCTAssertEqual(planet.trail.children.count, planet.trail.pieceCount)
    XCTAssertLessThan(planet.trail.pieceCount, planet.trail.samples.count / 60)

    // still one line from the oldest sample to the planet
    var points: [CGPoint] = []
    for case let node as SKShapeNode in planet.trail.children {
      node.path?.applyWithBlock { points.append($0.pointee.points[0]) }
    }
    for point in points { XCTAssertEqual(hypot(point.x, point.y), 200, accuracy: 0.1) }
    let times = planet.trail.samples.map(\.time)
    for (a, b) in zip(times, times.dropFirst()) { XCTAssertTrue(b >= a && b - a < 0.05) }
  }

  func test_line_isNotDrawnThroughAWormhole() {
    let planet = makePlanet()
    fly(planet, frames: 0...30)
    planet.trail.interrupt()
    fly(planet, frames: 90...120)

    for path in paths(of: planet) {
      var last: CGPoint?
      path.applyWithBlock { element in
        let point = element.pointee.points[0]
        if let last { XCTAssertLessThan(hypot(point.x - last.x, point.y - last.y), 14) }
        last = point
      }
    }
  }

  func test_rewind_takesTheLineBack() throws {
    let planet = makePlanet()
    fly(planet, frames: 0...240)
    place(planet, at: 1)
    layer.update(planets: [planet], time: 1, realTime: frame, isRewinding: true, displayScale: 1)

    XCTAssertLessThan(try XCTUnwrap(planet.trail.samples.last).time, 1)
    XCTAssertEqual(try XCTUnwrap(paths(of: planet).last).currentPoint.x, planet.position.x, accuracy: 0.01)
  }

  func test_rewind_ontoTheJump_drawsNoLineThroughTheWormhole() {
    let planet = makePlanet()
    fly(planet, frames: 0...30)
    planet.trail.interrupt()
    fly(planet, frames: 90...120)

    place(planet, at: 90 * frame)
    layer.update(planets: [planet], time: 90 * frame, realTime: frame, isRewinding: true, displayScale: 1)
    fly(planet, frames: 91...100)

    for path in paths(of: planet) {
      var last: CGPoint?
      path.applyWithBlock { element in
        let point = element.pointee.points[0]
        if let last { XCTAssertLessThan(hypot(point.x - last.x, point.y - last.y), 14) }
        last = point
      }
    }
  }

  func test_line_goesWithItsPlanetAndComesBackWithIt() {
    let planet = makePlanet()
    fly(planet, frames: 0...30)
    layer.update(planets: [], time: 0.6, realTime: frame, isRewinding: false, displayScale: 1)
    XCTAssertTrue(layer.children.isEmpty)

    layer.update(planets: [planet], time: 0.4, realTime: frame, isRewinding: true, displayScale: 1)
    XCTAssertEqual(layer.children, [planet.trail])
    XCTAssertFalse(planet.trail.samples.isEmpty)
  }
}

private final class FakeTouch: UITouch {
  var fakePhase: UITouch.Phase = .began
  var point: CGPoint

  init(at point: CGPoint) {
    self.point = point
    super.init()
  }

  override var phase: UITouch.Phase { fakePhase }
  override func location(in node: SKNode) -> CGPoint { point }
}

private final class FakeEvent: UIEvent {
  private let touches: Set<UITouch>

  init(_ touches: Set<UITouch>) {
    self.touches = touches
    super.init()
  }

  override var allTouches: Set<UITouch>? { touches }
}
