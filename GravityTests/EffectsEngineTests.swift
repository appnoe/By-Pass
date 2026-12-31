import XCTest
@testable import By_Pass
import SpriteKit

@MainActor
final class EffectsEngineTests: XCTestCase {

  var scene: GameScene!
  var skView: SKView!
  var sut: EffectsEngine { scene.effects }
  var model: GravityModel { scene.model }
  private let frame: CGFloat = 1.0 / 60.0

  override func setUp() async throws {
    skView = SKView(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
    scene = GameScene()
    skView.presentScene(scene)
    // the tests advance time themselves
    scene.isPaused = true
  }

  override func tearDown() async throws {
    skView = nil
    scene = nil
  }

  // MARK: - Settings

  func test_effectGroups_containEveryEffectOnce() {
    let grouped = Effect.groups.flatMap(\.effects)
    XCTAssertEqual(grouped.count, Effect.allCases.count)
    XCTAssertEqual(Set(grouped), Set(Effect.allCases))
  }

  func test_effectTitles_containNoSoftHyphens() {
    XCTAssertFalse(Effect.allCases.contains { $0.title.contains("\u{AD}") })
  }

  func test_effects_areOffByDefaultAndSwitchedIndividually() throws {
    let name = "EffectsEngineTests"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
    defaults.removePersistentDomain(forName: name)
    defer { defaults.removePersistentDomain(forName: name) }

    XCTAssertTrue(Effect.enabled(in: defaults).isEmpty)
    for effect in Effect.allCases {
      effect.setEnabled(true, in: defaults)
      XCTAssertEqual(Effect.enabled(in: defaults), [effect])
      effect.setEnabled(false, in: defaults)
    }
  }

  func test_allEffects_canBeSwitchedOnTogetherAndOffAgain() {
    let nodesBefore = scene.children.count

    scene.setEffects(Set(Effect.allCases))
    run(seconds: 5)
    scene.setEffects([])
    run(seconds: 60)

    XCTAssertTrue(sut.bodies.isEmpty)
    XCTAssertTrue(sut.waves.isEmpty)
    XCTAssertFalse(model.center.isHidden)
    XCTAssertEqual(model.gravityNode.strength, 1)
    let transient = scene.children.filter { $0 is SKSpriteNode || $0 is SKEmitterNode }.count
    XCTAssertLessThanOrEqual(scene.children.count, nodesBefore + transient)
  }

  // MARK: - Stationary suns

  func test_fixedSuns_stopTheOrbitWhereItIsAndLetItContinue() {
    for count in [2, 3] {
      model.setNumberOfBlackHoles(to: count, in: scene)
      model.updateSunOrbit(dt: 0.5)
      let stopped = model.activeSunPositions()

      scene.setEffects([.fixedSuns])
      model.updateSunOrbit(dt: 0.5)
      XCTAssertEqual(model.activeSunPositions(), stopped)
      // SpriteKit stores positions in single precision
      for position in [model.secondCenter.position, model.secondGravityNode.position] {
        XCTAssertEqual(position.x, stopped[1].x, accuracy: 0.001)
        XCTAssertEqual(position.y, stopped[1].y, accuracy: 0.001)
      }

      scene.setEffects([])
      model.updateSunOrbit(dt: 0.5)
      XCTAssertNotEqual(model.activeSunPositions(), stopped)
    }
  }

  func test_fixedSuns_doNotSpiralInwards() {
    model.setNumberOfBlackHoles(to: 2, in: scene)
    scene.setEffects([.fixedSuns, .gravitationalWaves])
    let before = model.activeSunPositions()

    run(seconds: EffectMath.inspiralDuration + 5)

    XCTAssertEqual(model.activeSunPositions(), before)
    XCTAssertTrue(sut.waves.isEmpty)
  }

  // MARK: - Collisions

  func test_collisionsOff_planetsKeepBouncing() {
    let (a, b) = pair(speed: 300)
    sut.planetsTouched(a, b)
    sut.update(dt: frame, realTime: frame)

    XCTAssertEqual(model.satelliteNodes.count, 2)
    XCTAssertTrue(sut.bodies.isEmpty)
  }

  func test_slowCollision_mergesPlanets() {
    scene.setEffects([.collisions])
    let (a, b) = pair(speed: 40)
    sut.planetsTouched(a, b)
    sut.update(dt: frame, realTime: frame)

    XCTAssertEqual(model.satelliteNodes.count, 1)
    let merged = model.satelliteNodes[0]
    XCTAssertEqual(merged.mass, 20)
    XCTAssertGreaterThan(merged.radius, Satellite.normalRadius)
    XCTAssertEqual(merged.physicsBody?.velocity.dx ?? .nan, 0, accuracy: 0.1)
  }

  func test_merging_doesNotMakeThePlanetJump() {
    scene.setEffects([.collisions])
    let (a, b) = pair(speed: 40)
    let positions = [a.position, b.position]
    sut.planetsTouched(a, b)
    sut.update(dt: frame, realTime: frame)

    let merged = model.satelliteNodes[0]
    let shift = positions.map { hypot($0.x - merged.position.x, $0.y - merged.position.y) }.min() ?? .infinity
    XCTAssertEqual(shift, 0, accuracy: 0.001)
  }

  func test_mediumCollision_chipsBothPlanets() {
    scene.setEffects([.collisions])
    let (a, b) = pair(speed: 140)
    sut.planetsTouched(a, b)
    sut.update(dt: frame, realTime: frame)

    XCTAssertEqual(model.satelliteNodes, [a, b])
    XCTAssertEqual(a.mass, 8.5, accuracy: 0.001)
    XCTAssertEqual(b.mass, 8.5, accuracy: 0.001)
    XCTAssertEqual(sut.bodies.count, 14)
  }

  func test_planetsFlyingApart_areNotDamagedAgain() {
    scene.setEffects([.collisions])
    let (a, b) = pair(speed: -140)
    sut.planetsTouched(a, b)
    sut.update(dt: frame, realTime: frame)

    XCTAssertEqual(a.mass, Satellite.normalMass)
    XCTAssertEqual(b.mass, Satellite.normalMass)
    XCTAssertTrue(sut.bodies.isEmpty)
  }

  func test_fastCollision_shattersBothPlanets() {
    scene.setEffects([.collisions])
    let (a, b) = pair(speed: 300)
    sut.planetsTouched(a, b)
    sut.update(dt: frame, realTime: frame)

    XCTAssertTrue(model.satelliteNodes.isEmpty)
    XCTAssertEqual(sut.bodies.count, 32)
  }

  func test_debris_isLimitedAndDisappears() {
    scene.setEffects([.collisions])
    for _ in 0..<10 {
      let (a, b) = pair(speed: 300)
      sut.collide(a, b)
    }
    XCTAssertEqual(sut.bodies.count, EffectsEngine.maxBodies)

    run(seconds: 15)

    XCTAssertTrue(sut.bodies.isEmpty)
  }

  // MARK: - Suns

  func test_tides_tearPlanetApartNearTheSun() {
    scene.setEffects([.tides])
    planet(at: CGPoint(x: 60, y: 0), velocity: CGVector(dx: 0, dy: 200))
    planet(at: CGPoint(x: 300, y: 0), velocity: CGVector(dx: 0, dy: 100))
    sut.update(dt: frame, realTime: frame)

    XCTAssertEqual(model.satelliteNodes.count, 1)
    XCTAssertEqual(sut.bodies.count, 22)
  }

  func test_gravitationalWaves_mergeSunsAndKeepTheirMass() {
    scene.setEffects([.gravitationalWaves])
    model.setNumberOfBlackHoles(to: 3, in: scene)
    var reported: Int?
    sut.sunCountChanged = { reported = $0 }

    run(seconds: 10)
    XCTAssertEqual(model.suns.count, 3)
    XCTAssertFalse(sut.waves.isEmpty)
    run(seconds: 30)

    XCTAssertEqual(reported, 1)
    XCTAssertEqual(model.suns.count, 1)
    XCTAssertEqual(model.gravityNode.strength, 3)
    XCTAssertNil(model.secondCenter.parent)
  }

  func test_gravitationalWaves_bendThePictureWithoutTheGrid() {
    XCTAssertFalse(scene.shouldEnableEffects)
    scene.setEffects([.gravitationalWaves])
    model.setNumberOfBlackHoles(to: 2, in: scene)

    run(seconds: 1)
    XCTAssertTrue(scene.shouldEnableEffects)
    XCTAssertNotNil(scene.shader)

    scene.setEffects([])
    run(seconds: 5)
    XCTAssertTrue(sut.waves.isEmpty)
    XCTAssertFalse(scene.shouldEnableEffects)
  }

  func test_gravitationalWaves_keepTheirDistance() {
    scene.setEffects([.gravitationalWaves])
    model.setNumberOfBlackHoles(to: 2, in: scene)
    for _ in 0..<360 {
      run(seconds: 0.1)
      for speed in Set(sut.waves.map(\.speed)) {
        let radii = sut.waves.filter { $0.speed == speed }.map(\.radius).sorted()
        for (inner, outer) in zip(radii, radii.dropFirst()) {
          XCTAssertGreaterThan(outer - inner, EffectMath.waveSpacing * 0.9)
        }
      }
    }
  }

  func test_pinch_resizesTheSceneSoThatTheWarpCoversTheScreen() {
    scene.applyPinchScale(2)
    XCTAssertEqual(scene.zoom, 2)
    XCTAssertEqual(scene.size.height, 2 * GameScene.baseSize.height)
    XCTAssertNil(scene.camera)

    scene.applyPinchScale(10)
    XCTAssertEqual(scene.zoom, 4)
  }

  func test_gravitationalWaves_fadeBeforeTheSceneOutgrowsTheTexture() {
    XCTAssertEqual(SpacetimeWarp.strength(sceneHeight: GameScene.baseSize.height), 1)
    XCTAssertEqual(SpacetimeWarp.strength(sceneHeight: 4_096), 0)

    scene.setEffects([.gravitationalWaves])
    model.setNumberOfBlackHoles(to: 2, in: scene)
    run(seconds: 1)
    scene.applyPinchScale(4)
    run(seconds: 0.1)
    XCTAssertFalse(scene.shouldEnableEffects)

    scene.applyPinchScale(1)
    run(seconds: 0.1)
    XCTAssertTrue(scene.shouldEnableEffects)
  }

  func test_gravitationalWaves_neverExceedTheShader() {
    scene.setEffects([.gravitationalWaves])
    model.setNumberOfBlackHoles(to: 2, in: scene)
    var most = 0
    for _ in 0..<400 {
      run(seconds: 0.1)
      most = max(most, sut.waves.count)
    }
    XCTAssertGreaterThan(most, 5)
    XCTAssertLessThanOrEqual(most, SpacetimeWarp.maxWaves)
  }

  func test_supernova_shockWaveDoesNotBendThePicture() {
    scene.setEffects([.supernova])
    sut.explodeSun(at: 0)
    run(seconds: 0.5)

    XCTAssertFalse(sut.waves.isEmpty)
    XCTAssertFalse(scene.shouldEnableEffects)
  }

  func test_supernova_needsLongPressAndLeavesRemnant() {
    scene.setEffects([.supernova])
    let sun = model.activeSunPositions()[0]
    XCTAssertTrue(sut.touchBegan(1, at: sun))
    run(seconds: 0.5)
    sut.touchEnded(1)
    run(seconds: 2)
    XCTAssertEqual(model.suns.kinds, [.star])

    planet(at: CGPoint(x: 100, y: 0), velocity: .zero)
    let far = planet(at: CGPoint(x: 304, y: 4), velocity: .zero)
    XCTAssertTrue(sut.touchBegan(2, at: sun))
    run(seconds: 1.5)

    XCTAssertNotEqual(model.suns.kinds, [.star])
    XCTAssertTrue(model.center.isHidden)
    XCTAssertEqual(model.satelliteNodes, [far])
    run(seconds: 1)
    XCTAssertGreaterThan(far.physicsBody?.velocity.dx ?? 0, 50, "shock wave did not push the planet")
  }

  func test_blackHole_swallowsPlanetButStarDoesNot() {
    let node = planet(at: CGPoint(x: 20, y: 0), velocity: .zero)
    XCTAssertFalse(sut.swallow(node))

    scene.setEffects([.blackHole])

    XCTAssertTrue(sut.swallow(node))
    XCTAssertTrue(model.satelliteNodes.isEmpty)
  }

  func test_antigravity_flipsOnlyTheFirstSun() {
    model.setNumberOfBlackHoles(to: 2, in: scene)
    scene.setEffects([.antigravity])

    XCTAssertEqual(model.gravityNode.strength, -1)
    XCTAssertEqual(model.secondGravityNode.strength, 1)
  }

  // MARK: - Wormhole, finger, comets, asteroids

  func test_wormhole_teleportsWithSameVelocityAndNotStraightBack() {
    scene.setEffects([.wormhole])
    let entrance = CGPoint(x: -190, y: 120), exit = CGPoint(x: 190, y: -120)
    let node = planet(at: entrance, velocity: CGVector(dx: 80, dy: 0))

    sut.update(dt: frame, realTime: frame)

    XCTAssertEqual(node.position.x, exit.x + PortalNode.radius + 2, accuracy: 0.5)
    XCTAssertEqual(node.position.y, exit.y, accuracy: 0.5)
    XCTAssertEqual(node.physicsBody?.velocity.dx ?? 0, 80, accuracy: 0.5)
    sut.update(dt: frame, realTime: frame)
    XCTAssertGreaterThan(node.position.x, 0)
  }

  func test_wormhole_portalCanBeDragged() {
    scene.setEffects([.wormhole])
    let target = CGPoint(x: -100, y: 300)

    XCTAssertTrue(sut.touchBegan(1, at: CGPoint(x: -190, y: 120)))
    XCTAssertTrue(sut.touchMoved(1, to: target))
    sut.touchEnded(1)

    XCTAssertNotNil(sut.wormholeExit(from: target, velocity: CGVector(dx: 1, dy: 0)))
    XCTAssertNil(sut.wormholeExit(from: CGPoint(x: -190, y: 120), velocity: CGVector(dx: 1, dy: 0)))
    XCTAssertFalse(sut.touchMoved(1, to: .zero))
  }

  func test_fingerGravity_pullsPlanetsUntilReleased() {
    scene.setEffects([.fingerGravity])
    let node = planet(at: CGPoint(x: 300, y: 0), velocity: .zero)
    sut.startWell(touch: 1, at: CGPoint(x: 300, y: 200))
    run(seconds: 0.2)
    let speed = node.physicsBody?.velocity.dy ?? 0
    XCTAssertGreaterThan(speed, 5)

    sut.touchEnded(1)
    run(seconds: 0.2)
    XCTAssertEqual(node.physicsBody?.velocity.dy ?? 0, speed, accuracy: 0.1)
  }

  func test_cometsAndAsteroids_appearOnlyWhenSwitchedOn() {
    run(seconds: 3)
    XCTAssertTrue(sut.bodies.isEmpty)

    scene.setEffects([.comets, .asteroids])
    run(seconds: 2)

    XCTAssertTrue(sut.bodies.contains { $0.kind == .comet })
    XCTAssertTrue(sut.bodies.contains { $0.kind == .asteroid })
    scene.setEffects([.comets])
    XCTAssertFalse(sut.bodies.contains { $0.kind == .asteroid })
  }

  func test_comet_startsJustOutsideTheVisibleArea() throws {
    scene.setEffects([.comets])
    sut.update(dt: frame, realTime: frame)
    let comet = try XCTUnwrap(sut.bodies.first { $0.kind == .comet })
    let halfWidth = 402 / (874 / scene.size.height) / 2

    let overshoot = max(abs(comet.position.x) - halfWidth, abs(comet.position.y) - scene.size.height / 2)
    XCTAssertLessThan(overshoot, 30)
    XCTAssertGreaterThan(hypot(comet.position.x, comet.position.y), 290)
  }

  // MARK: - Time reversal

  func test_rewind_putsShatteredPlanetsBackTogether() {
    scene.setEffects([.collisions, .timeReversal])
    let (a, b) = pair(speed: 300)
    let start = a.position
    run(seconds: 0.5)
    sut.collide(a, b)
    run(seconds: 1)
    XCTAssertTrue(model.satelliteNodes.isEmpty)

    scene.beginRewind()
    for _ in 0..<120 { sut.rewind(by: frame) }
    scene.endRewind()

    XCTAssertEqual(Set(model.satelliteNodes), [a, b])
    XCTAssertNotNil(a.parent)
    XCTAssertTrue(sut.bodies.isEmpty)
    XCTAssertEqual(a.position.x, start.x, accuracy: 0.5)
    XCTAssertEqual(a.physicsBody?.velocity.dx ?? 0, 150, accuracy: 0.5)
  }

  func test_rewind_needsItsSwitch() {
    scene.beginRewind()

    XCTAssertFalse(sut.isRewinding)
    XCTAssertEqual(scene.physicsWorld.speed, 1)
  }

  // MARK: - Helper

  private func run(seconds: CGFloat) {
    for _ in 0..<Int((seconds / frame).rounded()) {
      model.updateSunOrbit(dt: frame)
      sut.update(dt: frame, realTime: frame)
    }
  }

  @discardableResult
  private func planet(at position: CGPoint, velocity: CGVector) -> Satellite {
    let node = Satellite(position: position)
    node.addPhysicsBody(with: velocity)
    model.satelliteNodes.append(node)
    scene.addChild(node)
    return node
  }

  /// Two planets that move towards each other with the given relative speed.
  private func pair(speed: CGFloat) -> (Satellite, Satellite) {
    (planet(at: CGPoint(x: 292, y: 0), velocity: CGVector(dx: speed / 2, dy: 0)),
     planet(at: CGPoint(x: 308, y: 0), velocity: CGVector(dx: -speed / 2, dy: 0)))
  }
}
