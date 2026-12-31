//  Created by Dominik Hauser on 02.01.22.
//
//

import SpriteKit

enum SunKind {
  case star, blackHole, neutronStar
}

/// Arrangement of the suns. They rotate rigidly around the origin, and move
/// closer together once `inspiralTime` runs.
struct SunSystem {
  let startPositions: [CGPoint]
  let angularVelocity: CGFloat
  var angle: CGFloat = 0
  var inspiralTime: CGFloat = 0
  /// In units of one normal sun.
  var masses: [CGFloat]
  var kinds: [SunKind]

  init(startPositions: [CGPoint], angularVelocity: CGFloat) {
    self.startPositions = startPositions
    self.angularVelocity = angularVelocity
    masses = startPositions.map { _ in 1 }
    kinds = startPositions.map { _ in .star }
  }

  static let single = SunSystem(startPositions: [CGPoint(x: 4, y: 4)], angularVelocity: 0)

  var count: Int { startPositions.count }
  var separation: CGFloat { EffectMath.inspiralSeparation(time: inspiralTime) }

  var positions: [CGPoint] {
    guard count > 1 else { return startPositions }
    let scale = separation
    let transform = CGAffineTransform(rotationAngle: angle).scaledBy(x: scale, y: scale)
    return startPositions.map { $0.applying(transform) }
  }
}

@MainActor
public class GravityModel {
  public var satelliteNodes: [Satellite] = []
  var temporaryNodes: [Int:Satellite] = [:]
  var velocityNodes: [Int:SKShapeNode] = [:]
  public var backgroundEmitter: SKNode?
  let explosionEmitter: SKEmitterNode
  public private(set) var gravityNode: SKFieldNode
  public private(set) var secondGravityNode: SKFieldNode
  public private(set) var thirdGravityNode: SKFieldNode

  public private(set) var center: SKShapeNode
  public private(set) var secondCenter: SKShapeNode
  public private(set) var thirdCenter: SKShapeNode

  public var musicAudioNode: SKAudioNode?

  /// Upper bound for planets: their mutual attraction costs O(n²) per frame.
  static let maxSatellites = 50

  // Sun orbit (two-body / Lagrange equilateral-triangle solution).
  // The suns rotate rigidly around the origin with the angular velocity of
  // the analytic circular-orbit solution. Integrating them numerically would
  // let the (inherently unstable) triangle drift apart over time.
  private let sunOrbitStrength: CGFloat = 73_000
  /// Everything that changes about the suns over time; restored as a whole
  /// when time runs backwards.
  var suns = SunSystem.single
  /// The first sun repels instead of attracting.
  var isAntigravityOn = false
  /// Two or three suns stay where they are instead of orbiting each other.
  var areSunsFixed = false
  /// All suns are shown as black holes.
  var showsBlackHoles = false
  private weak var scene: SKScene?
  var soundEnabled = true

  /// Seconds of simulated time; goes back when time runs backwards.
  var simulationTime: CGFloat = 0
  let trails = OrbitTrailLayer()

  // MARK: - Setup
  public init() {
    explosionEmitter = ExplosionEmitter()
    gravityNode = SKFieldNode.radialGravityField()

    secondGravityNode = SKFieldNode.radialGravityField()
    secondGravityNode.isEnabled = false

    thirdGravityNode = SKFieldNode.radialGravityField()
    thirdGravityNode.isEnabled = false

    center = NodeFactory.center()

    secondCenter = NodeFactory.center()
    secondCenter.isHidden = true

    thirdCenter = NodeFactory.center()
    thirdCenter.isHidden = true
  }

  public func setup(scene: SKScene) {
    self.scene = scene
    scene.addChild(trails)

    backgroundEmitter = NodeFactory.backgroundEmitter(size: scene.size)
    if let backgroundEmitter = backgroundEmitter {
      scene.addChild(backgroundEmitter)
    }
    center.position = .init(x: 4, y: 4)
    scene.addChild(center)
    gravityNode.falloff = 2.0
    scene.addChild(gravityNode)

    secondGravityNode.falloff = 2.0
    secondGravityNode.isEnabled = false
    scene.addChild(secondGravityNode)

    thirdGravityNode.falloff = 2.0
    thirdGravityNode.isEnabled = false
    scene.addChild(thirdGravityNode)
  }

  public func addSound(node: SKAudioNode) {
    musicAudioNode = node
  }

  func setNumberOfBlackHoles(to number: Int, in scene: SKScene) {
    self.scene = scene
    let distance: CGFloat = 224
    switch number {
      case 2:
        // Two-body circular orbit (CW): both suns on the x-axis, equal speed
        // v = √(G / 2d) on radius d/2
        let v2 = sqrt(sunOrbitStrength / (2 * distance))
        suns = SunSystem(startPositions: [
          CGPoint(x: -distance/2, y: 0),
          CGPoint(x:  distance/2, y: 0)
        ], angularVelocity: -v2 / (distance / 2))
      case 3:
        // Lagrange equilateral-triangle solution: three suns orbit their common
        // centre of mass. Side length = distance, circumradius R = distance/√3.
        let R = distance / sqrt(3.0)
        let v = sqrt(sunOrbitStrength / distance)   // orbital speed (px/s)

        // Equilateral triangle centred at (0,0), CW rotation
        suns = SunSystem(startPositions: [
          CGPoint(x: 0,          y:  R),
          CGPoint(x: -distance/2, y: -R/2),
          CGPoint(x:  distance/2, y: -R/2)
        ], angularVelocity: -v / R)
      default:
        suns = .single
    }
    applySuns()
  }

  /// All suns become one with their total mass, so distant orbits survive.
  func mergeSuns() {
    let kind: SunKind = suns.kinds.contains { $0 != .star } ? .blackHole : .star
    var merged = SunSystem(startPositions: [.zero], angularVelocity: 0)
    merged.masses = [suns.masses.reduce(0, +)]
    merged.kinds = [kind]
    suns = merged
    applySuns()
  }

  var sunNodes: [SKShapeNode] { Array([center, secondCenter, thirdCenter].prefix(suns.count)) }

  func displayedKind(at index: Int) -> SunKind {
    showsBlackHoles ? .blackHole : suns.kinds[index]
  }

  /// Brings visual nodes and gravity fields in line with `suns`.
  func applySuns() {
    let nodes = [center, secondCenter, thirdCenter]
    let fields = [gravityNode, secondGravityNode, thirdGravityNode]
    let positions = suns.positions
    for index in nodes.indices {
      let isActive = index < positions.count
      fields[index].isEnabled = isActive
      if isActive {
        nodes[index].isHidden = displayedKind(at: index) != .star
        nodes[index].position = positions[index]
        fields[index].position = positions[index]
        fields[index].strength = Float(signedMass(at: index))
        if nil == nodes[index].parent { scene?.addChild(nodes[index]) }
      } else {
        nodes[index].isHidden = true
        nodes[index].setScale(1)
        nodes[index].removeFromParent()
      }
    }
  }

  private func signedMass(at index: Int) -> CGFloat {
    isAntigravityOn && index == 0 ? -suns.masses[index] : suns.masses[index]
  }

  // MARK: - Satellites
  public func satellite(with position: CGPoint, id: Int) -> SKNode {
    let node = Satellite(position: position)
    satelliteNodes.append(node)
    temporaryNodes[id] = node
    return node
  }

  /// Removes all satellites that are still being placed (no velocity yet),
  /// e.g. when a second finger turns the touch into a pinch.
  public func cancelPendingSatellites() {
    clear(nodes: Array(temporaryNodes.values))
  }

  public func cancelPendingSatellite(id: Int) {
    guard let satellite = temporaryNodes[id] else { return }
    clear(nodes: [satellite])
  }

  /// Brings a planet back that had been removed (time reversal).
  func restore(_ satellite: Satellite, in scene: SKScene) {
    satelliteNodes.append(satellite)
    scene.addChild(satellite)
  }

  /// Drops placement state (touch mapping, velocity indicator) of a satellite
  /// that leaves the scene.
  private func forgetPlacement(of satellite: Satellite) {
    for (id, node) in temporaryNodes where node == satellite {
      temporaryNodes.removeValue(forKey: id)
      velocityNodes.removeValue(forKey: id)?.removeFromParent()
    }
  }

  public func remove(_ node: SKNode, explosionIn target: SKScene) {
    guard let satellite = node as? Satellite else {
      return
    }
    satelliteNodes.removeAll(where: { $0 == satellite })
    forgetPlacement(of: satellite)

    if satelliteNodes.count < 1 {
      musicAudioNode?.removeFromParent()
    }

    explosion(at: satellite.position, inNode: target)
    satellite.removeFromParent()
  }

  // MARK: - Sound

  public func sound() -> SKAudioNode? {
    guard let musicAudioNode = musicAudioNode,
          musicAudioNode.parent == nil,
          soundEnabled,
          satelliteNodes.count > 0
    else {
      return nil
    }
    musicAudioNode.autoplayLooped = true
    musicAudioNode.isPositional = false
    musicAudioNode.run(SKAction.changeVolume(to: 0.5, duration: 0))
    return musicAudioNode
  }

  public func enableSound() {
    soundEnabled = true
  }

  public func disableSound() {
    musicAudioNode?.removeFromParent()
    soundEnabled = false
  }

  // MARK: - Velocity

  public func updateVelocity(id: Int, input: CGPoint, zoom: CGFloat = 1) -> SKNode? {
    if let velocityNode = velocityNodes[id] {
      velocityNode.removeFromParent()
    }

    guard let satellite = temporaryNodes[id] else {
      return nil
    }

    satellite.addColor(forInput: input, zoom: zoom)

    let velocityNode = NodeFactory.velocity(from: satellite.position, to: input)
    velocityNodes[id] = velocityNode
    return velocityNode
  }

  public func addVelocityToSatellite(id: Int, input: CGPoint, zoom: CGFloat = 1) {
    if let velocityNode = velocityNodes[id] {
      velocityNode.removeFromParent()
    }

    velocityNodes.removeValue(forKey: id)

    guard let satellite = temporaryNodes.removeValue(forKey: id) else {
      return
    }

    satellite.addPhysicsBody(with: launchVelocity(from: satellite.position, to: input, zoom: zoom))
  }

  /// Velocity for a drag from `position` to `input`, both in scene points.
  /// The same drag on the display leads to the same shape of orbit on the display
  /// at every zoom: with all distances `zoom` times as large, an orbit keeps its
  /// shape at 1/√zoom of the speed, but the drag is `zoom` times as long.
  func launchVelocity(from position: CGPoint, to input: CGPoint, zoom: CGFloat) -> CGVector {
    let scale = 0.6 / (zoom * zoom.squareRoot())
    return CGVector(dx: (position.x - input.x) * scale, dy: (position.y - input.y) * scale)
  }

  // MARK: - Emitter

  func explosion(at position: CGPoint, inNode node: SKNode) {
    guard let emitter = explosionEmitter.copy() as? SKEmitterNode else { return }
    emitter.position = position
    node.addChild(emitter)
    emitter.run(.sequence([.wait(forDuration: 1), .removeFromParent()]))
  }

  // MARK: - Sun orbit

  /// Advances the orbiting suns by `dt` seconds of simulation time.
  /// Call once per frame; updates both visual nodes and gravity-field positions.
  public func updateSunOrbit(dt: CGFloat) {
    guard suns.count >= 2, !areSunsFixed else { return }
    let spinUp = suns.inspiralTime > 0 ? EffectMath.inspiralSpinUp(separation: suns.separation) : 1
    suns.angle = (suns.angle + suns.angularVelocity * spinUp * dt).truncatingRemainder(dividingBy: 2 * .pi)

    let nodes = [center, secondCenter, thirdCenter]
    let fields = [gravityNode, secondGravityNode, thirdGravityNode]
    for (index, position) in suns.positions.enumerated() {
      nodes[index].position = position
      fields[index].position = position
    }
  }

  // MARK: - Trajectory Preview

  // SpriteKit default: 150 pts/meter; radialGravityField strength=1 → a = 1/r_m² m/s²
  // In pts/s²: a = 150³ / r_pts² = 3_375_000 / r_pts²
  nonisolated static let gravityStrength: CGFloat = 3_375_000

  /// Planet on planet: a = 1000·m / r² (10 000 / r² for a planet of normal mass).
  nonisolated static let planetGravityPerMass: CGFloat = 1_000

  func activeSunPositions() -> [CGPoint] { suns.positions }

  var attractors: [EffectMath.Attractor] {
    suns.positions.enumerated().map { index, position in
      EffectMath.Attractor(position: position, gm: GravityModel.gravityStrength * signedMass(at: index))
    }
  }

  func trajectoryPoints(
    from startPosition: CGPoint,
    velocity startVelocity: CGVector,
    steps: Int = 360,
    zoom: CGFloat = 1
  ) -> [CGPoint] {
    // Orbits that look alike take zoom^1.5 times as long. Several calculation
    // steps per point keep the preview accurate next to the sun.
    let interval = zoom * zoom.squareRoot() / 60
    let substeps = max(1, Int((interval * 60).rounded(.up)))
    let dt = interval / CGFloat(substeps)
    let suns = attractors
    var pos = startPosition
    var vel = startVelocity
    var points = [CGPoint]()
    points.reserveCapacity(steps)

    for step in 1...(steps * substeps) {
      var ax: CGFloat = 0
      var ay: CGFloat = 0

      for sun in suns {
        let dx = sun.position.x - pos.x
        let dy = sun.position.y - pos.y
        let r2 = dx * dx + dy * dy
        guard r2 > 200 else { return points }
        let r = sqrt(r2)
        let a = sun.gm / r2
        ax += (dx / r) * a
        ay += (dy / r) * a
      }

      vel.dx += ax * dt
      vel.dy += ay * dt
      pos.x  += vel.dx * dt
      pos.y  += vel.dy * dt

      guard pos.x * pos.x + pos.y * pos.y < 3000 * 3000 else { break }
      if step.isMultiple(of: substeps) { points.append(pos) }
    }

    return points
  }

  // MARK: - Misc

  public var canAddSatellite: Bool {
    satelliteNodes.count < GravityModel.maxSatellites
  }

  public func random(size: CGSize, direction: Direction) -> [Satellite] {
    let free = GravityModel.maxSatellites - satelliteNodes.count
    guard free > 0 else { return [] }
    let satellites = Satellite.random(amount: min(5, free), sceneSize: size, direction: direction)
    self.satelliteNodes.append(contentsOf: satellites)
    return satellites
  }

  public func clear(nodes: [Satellite]? = nil) {
    let satellitesToRemove = nodes ?? satelliteNodes
    for node in satellitesToRemove {
      node.removeFromParent()
      satelliteNodes.removeAll(where: { node == $0 })
      forgetPlacement(of: node)
    }
    if satelliteNodes.count < 1 {
      musicAudioNode?.removeFromParent()
    }
  }
}
