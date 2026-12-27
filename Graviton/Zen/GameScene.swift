//  Created by Dominik Hauser on 22.12.21.
//
//

import SpriteKit

class GameScene: SKScene {

  static let baseSize = CGSize(width: 750, height: 1334)

  let model = GravityModel()
  var isPinching: Bool = false
  var numberOfSatellites = 0
  var updateSatellitesHandler: ((Int) -> Void)?
  private var trajectoryNodes: [Int: SKShapeNode] = [:]
  private var lastUpdateTime: TimeInterval?
  /// Real time of the current frame, clamped after pauses.
  private var realTime: CGFloat = 0
  private let learningOverlay = LearningOverlay()
  private(set) lazy var effects = EffectsEngine(scene: self, model: model)
  private var simulationSpeed: CGFloat = 1
  /// Fingers that have not moved yet, candidates for finger gravity.
  private var heldTouches: [Int: (position: CGPoint, elapsed: CGFloat)] = [:]

  /// Shows velocity arrows, orbital periods and Kepler's areas.
  var isLearningModeOn = false {
    didSet {
      guard isLearningModeOn != oldValue else { return }
      if isLearningModeOn {
        addChild(learningOverlay)
      } else {
        learningOverlay.reset()
        learningOverlay.removeFromParent()
      }
    }
  }

  override init() {
    super.init(size: GameScene.baseSize)

    anchorPoint = CGPoint(x: 0.5, y: 0.5)
    physicsWorld.gravity = .zero
  }

  required init?(coder aDecoder: NSCoder) {
    super.init(coder: aDecoder)
  }

  override func didMove(to view: SKView) {
    physicsWorld.contactDelegate = self

    model.setup(scene: self)

    if nil == model.musicAudioNode {
      let musicAudioNode = SKAudioNode(fileNamed: "gravity.m4a")
      model.addSound(node: musicAudioNode)
    }

    backgroundColor = .black
  }

  // https://stackoverflow.com/a/31502698/498796
  override func update(_ currentTime: TimeInterval) {
    // Real frame time (60 or 120 Hz), clamped after pauses, scaled like the
    // SpriteKit physics so fast-forward affects all simulated motion equally.
    let frameTime = lastUpdateTime.map { currentTime - $0 } ?? 1.0/60.0
    lastUpdateTime = currentTime
    realTime = CGFloat(min(max(frameTime, 0), 1.0/30.0))
    if effects.isRewinding {
      effects.rewind(by: realTime * 1.5)
      reportSatelliteCount()
      return
    }
    let dt = realTime * physicsWorld.speed

    model.simulationTime += dt
    model.updateSunOrbit(dt: dt)
    if isLearningModeOn {
      learningOverlay.update(model: model, dt: dt)
    }

    for node1 in model.satelliteNodes {
      let distance = sqrt(node1.position.x*node1.position.x+node1.position.y*node1.position.y)
      if distance > 3000 {
        model.clear(nodes: [node1])
        continue
      }
      for node2 in model.satelliteNodes {
        guard let body1 = node1.physicsBody, node2.physicsBody != nil else {
          continue
        }
        let disp = CGVector(dx: node2.position.x-node1.position.x, dy: node2.position.y-node1.position.y)
        let radius = sqrt(disp.dx*disp.dx+disp.dy*disp.dy)
        if radius < node1.radius*1.3 { //Radius lower-bound.
          continue
        }
        let force = GravityModel.planetGravityPerMass*node2.mass/(radius*radius)
        let normal = CGVector(dx: disp.dx/radius, dy: disp.dy/radius)
        let impulse = CGVector(dx: normal.dx*force*dt, dy: normal.dy*force*dt)

        body1.velocity = CGVector(dx: body1.velocity.dx + impulse.dx, dy: body1.velocity.dy + impulse.dy)
      }
    }

    updateHeldTouches(realTime: realTime)
    effects.update(dt: dt, realTime: realTime)
    reportSatelliteCount()
  }

  override func didFinishUpdate() {
    // after the physics, so that the lines end exactly at the planets
    model.trails.update(planets: model.satelliteNodes, time: model.simulationTime, realTime: realTime,
                        isRewinding: effects.isRewinding, displayScale: displayScale)
  }

  /// Points of the display per scene point (.aspectFill).
  private var displayScale: CGFloat {
    guard let view, view.bounds.width > 0 else { return 1 }
    return max(view.bounds.width / size.width, view.bounds.height / size.height)
  }

  private func reportSatelliteCount() {
    guard model.satelliteNodes.count != numberOfSatellites else { return }
    updateSatellitesHandler?(model.satelliteNodes.count)
    numberOfSatellites = model.satelliteNodes.count
    // Music plays while there is something in orbit (model stops it at zero)
    if let music = model.sound() {
      addChild(music)
    }
  }

  // MARK: - Effects

  func setEffects(_ active: Set<Effect>) {
    model.showsBlackHoles = active.contains(.blackHole)
    effects.setActive(active)
    if !effects.isRewinding { physicsWorld.speed = simulationSpeed }
  }

  /// Runs time backwards until `endRewind()`.
  func beginRewind() {
    cancelAllPendingSatellites()
    effects.beginRewind()
    guard effects.isRewinding else { return }
    physicsWorld.speed = 0
    learningOverlay.reset()
  }

  func endRewind() {
    effects.endRewind()
    physicsWorld.speed = simulationSpeed
  }

  /// A finger that rests in one place turns into a centre of gravity.
  private func updateHeldTouches(realTime: CGFloat) {
    guard effects.isOn(.fingerGravity) else {
      heldTouches.removeAll()
      return
    }
    for (id, touch) in heldTouches {
      let elapsed = touch.elapsed + realTime
      if elapsed < 0.4 {
        heldTouches[id]?.elapsed = elapsed
      } else {
        heldTouches[id] = nil
        trajectoryNodes.removeValue(forKey: id)?.removeFromParent()
        model.cancelPendingSatellite(id: id)
        effects.startWell(touch: id, at: touch.position)
      }
    }
  }

  func touchDown(_ touch: UITouch) {
    guard !isPinching, !effects.isRewinding else { return }
    let position = touch.location(in: self)
    if effects.touchBegan(touch.hash, at: position) { return }
    if effects.isOn(.fingerGravity) {
      heldTouches[touch.hash] = (position, 0)
    }
    guard model.canAddSatellite else {
      UINotificationFeedbackGenerator().notificationOccurred(.warning)
      return
    }
    let node = model.satellite(with: position, id: touch.hash)
    addChild(node)
  }

  func touchMoved(_ touch: UITouch) {
    let movePosition = touch.location(in: self)
    if effects.touchMoved(touch.hash, to: movePosition) { return }
    if let held = heldTouches[touch.hash],
       hypot(movePosition.x - held.position.x, movePosition.y - held.position.y) > 14 {
      heldTouches[touch.hash] = nil
    }

    if let velocityNode = model.updateVelocity(id: touch.hash, input: movePosition) {
      insertChild(velocityNode, at: 0)
    }

    updateTrajectoryPreview(for: touch)
  }

  func touchUp(_ touch: UITouch) {
    let endPosition = touch.location(in: self)
    heldTouches[touch.hash] = nil
    effects.touchEnded(touch.hash)

    removeTrajectoryPreview(for: touch)
    model.addVelocityToSatellite(id: touch.hash, input: endPosition)
  }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    let totalTouches = event?.allTouches?.count ?? touches.count
    if totalTouches >= 2 {
      // Two or more fingers — this is a pinch. Remove any nodes that were
      // created by the first finger before the gesture recognizer fired.
      cancelAllPendingSatellites()
      isPinching = true
      return
    }
    for touch in touches {
      touchDown(touch)
    }
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard !isPinching else { return }
    for touch in touches {
      touchMoved(touch)
    }
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    defer { endPinchIfNoTouchesRemain(in: event) }
    guard !isPinching else { return }
    for touch in touches {
      touchUp(touch)
    }
  }

  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    // The system (or the pinch recognizer) took over: discard the planet
    // instead of launching it from wherever the finger happened to be.
    cancelAllPendingSatellites()
    endPinchIfNoTouchesRemain(in: event)
  }

  /// A two-finger tap sets `isPinching` without the pinch recognizer ever
  /// firing, so the flag also has to be cleared when the last finger lifts.
  private func endPinchIfNoTouchesRemain(in event: UIEvent?) {
    let touches = event?.allTouches ?? []
    if touches.allSatisfy({ $0.phase == .ended || $0.phase == .cancelled }) {
      isPinching = false
    }
  }

  private func cancelAllPendingSatellites() {
    for (_, node) in trajectoryNodes {
      node.removeFromParent()
    }
    trajectoryNodes.removeAll()
    heldTouches.removeAll()
    effects.cancelTouches()
    model.cancelPendingSatellites()
  }

  // MARK: - Trajectory Preview

  private func updateTrajectoryPreview(for touch: UITouch) {
    trajectoryNodes[touch.hash]?.removeFromParent()

    // the preview does not know where moving suns will be
    guard model.suns.count == 1 || model.areSunsFixed else { return }
    guard let satellite = model.temporaryNodes[touch.hash] else { return }

    let input = touch.location(in: self)
    let velocityScale: CGFloat = 0.6
    let predictedVelocity = CGVector(
      dx: (satellite.position.x - input.x) * velocityScale,
      dy: (satellite.position.y - input.y) * velocityScale
    )

    let points = model.trajectoryPoints(from: satellite.position, velocity: predictedVelocity)
    guard points.count > 1 else { return }

    let path = CGMutablePath()
    path.move(to: points[0])
    for pt in points.dropFirst() {
      path.addLine(to: pt)
    }

    let node = SKShapeNode(path: path)
    node.strokeColor = .white
    node.alpha = 0.35
    node.lineWidth = 1.5
    node.lineCap = .round
    node.zPosition = 5
    insertChild(node, at: 0)
    trajectoryNodes[touch.hash] = node
  }

  private func removeTrajectoryPreview(for touch: UITouch) {
    trajectoryNodes[touch.hash]?.removeFromParent()
    trajectoryNodes.removeValue(forKey: touch.hash)
  }

  func setSimulationSpeed(_ speed: CGFloat) {
    simulationSpeed = speed
    if !effects.isRewinding { physicsWorld.speed = speed }
  }

  /// 1 shows the scene in its base size, larger values show more of space.
  var zoom: CGFloat { size.width / GameScene.baseSize.width }

  /// Called continuously during a pinch gesture with the cumulative scale.
  /// Resizes the scene instead of scaling a camera: with a scene shader SpriteKit
  /// only draws what lies within the scene's size and leaves the rest black.
  func applyPinchScale(_ scale: CGFloat) {
    let clamped = max(0.25, min(scale, 4.0))
    size = CGSize(width: GameScene.baseSize.width * clamped, height: GameScene.baseSize.height * clamped)
  }

  func setSound(enabled: Bool) {
    effects.feedback.isSoundEnabled = enabled
    if enabled {
      model.enableSound()
      if let sound = model.sound() {
        addChild(sound)
      }
    } else {
      model.disableSound()
    }
  }

  func random(direction: Direction) {
    for node in model.random(size: GameScene.baseSize, direction: direction) {
      addChild(node)
    }
  }
}

extension GameScene: @preconcurrency SKPhysicsContactDelegate {
  func didBegin(_ contact: SKPhysicsContact) {
    guard !effects.isRewinding else { return }
    let planets = [contact.bodyA, contact.bodyB].compactMap { $0.node as? Satellite }
    if planets.count == 2 {
      effects.planetsTouched(planets[0], planets[1])
    } else if let planet = planets.first, planet.parent != nil, !effects.swallow(planet) {
      model.remove(planet, explosionIn: self)
      effects.feedback.impact(strength: 0.4)
    }
  }
}
