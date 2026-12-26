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

  func test_setSimulationSpeed_scalesPhysicsAndTrails() {
    sut.random(direction: .random)
    let emitter = try! XCTUnwrap(sut.model.satelliteNodes.first?.children.compactMap { $0 as? SKEmitterNode }.first)
    let baseRate = emitter.particleBirthRate

    sut.setSimulationSpeed(3)

    XCTAssertEqual(sut.physicsWorld.speed, 3)
    XCTAssertEqual(emitter.particleBirthRate, baseRate * 3, accuracy: 0.001)

    sut.setSimulationSpeed(1)

    XCTAssertEqual(emitter.particleBirthRate, baseRate, accuracy: 0.001)
  }

  func test_newSatelliteDuringFastForward_getsScaledTrail() {
    sut.setSimulationSpeed(3)

    sut.random(direction: .random)

    let emitter = try! XCTUnwrap(sut.model.satelliteNodes.first?.children.compactMap { $0 as? SKEmitterNode }.first)
    XCTAssertEqual(emitter.particleBirthRate, 60 * 3, accuracy: 0.001)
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
