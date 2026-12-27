import SpriteKit
import UIKit

/// Runs the optional cosmic effects on top of the planet simulation.
/// `GameScene` calls `update(dt:)` once per frame and forwards touches.
@MainActor
final class EffectsEngine {

  /// Expanding ring: the shock wave of a supernova or a gravitational wave.
  struct Wave {
    let id: Int
    let center: CGPoint
    /// Negative until a delayed ring starts to show.
    var radius: CGFloat
    let speed: CGFloat
    let maxRadius: CGFloat
    /// Speed given to a planet right at the centre; 0 for gravitational waves.
    let kick: CGFloat
    /// Direction in which a gravitational wave stretches space at its crest,
    /// while it squeezes it at right angles to that.
    var axis: CGFloat = 0

    var isGravitational: Bool { kick == 0 }
    var fade: CGFloat { min(max(1 - radius / maxRadius, 0), 1) }
  }

  private struct PlanetState {
    let node: Satellite
    let position: CGPoint
    let velocity: CGVector
    let mass: CGFloat
  }

  private struct BodyState {
    let node: MinorBody
    let position: CGPoint
    let velocity: CGVector
    let age: CGFloat
  }

  private struct Snapshot {
    let planets: [PlanetState]
    let bodies: [BodyState]
    let waves: [Wave]
    let suns: SunSystem
    let time: CGFloat
  }

  static let maxBodies = 160
  static let historyStep: CGFloat = 1.0 / 60.0
  static let historyLength = 15 * 60
  static let chargeDuration: CGFloat = 1.4
  private static let maxComets = 2

  private(set) var active: Set<Effect> = []
  private(set) var bodies: [MinorBody] = []
  private(set) var waves: [Wave] = []
  private(set) var isRewinding = false
  let feedback = ImpactFeedback()
  /// The suns merged, or time ran back to a different number of suns.
  var sunCountChanged: ((Int) -> Void)?

  private unowned let scene: SKScene
  private let model: GravityModel

  private var touchedPairs: [(Satellite, Satellite)] = []
  private var waveNodes: [Int: SKShapeNode] = [:]
  private let warp = SpacetimeWarp()
  private var nextWaveID = 0
  private var cometTimer: CGFloat = 0
  private var asteroidTimer: CGFloat = 0
  private var waveTimer: CGFloat = 0
  private var remnantNodes: [Int: (kind: SunKind, node: SKNode)] = [:]
  private var grid: SpacetimeGridNode?
  private var gridAge = 0
  private var antigravityNode: SKNode?
  private var portals: [PortalNode] = []
  private var portalPositions = [CGPoint(x: -190, y: 120), CGPoint(x: 190, y: -120)]
  private var portalTouches: [Int: Int] = [:]
  private var charge: (touch: Int, sun: Int, progress: CGFloat)?
  private var wells: [Int: (position: CGPoint, node: SKNode)] = [:]
  private var history: [Snapshot] = []
  private var historyElapsed: CGFloat = 0
  private var rewindElapsed: CGFloat = 0

  init(scene: SKScene, model: GravityModel) {
    self.scene = scene
    self.model = model
  }

  func isOn(_ effect: Effect) -> Bool { active.contains(effect) }

  // MARK: - Switching

  func setActive(_ effects: Set<Effect>) {
    let switchedOn = effects.subtracting(active)
    let switchedOff = active.subtracting(effects)
    active = effects

    if switchedOn.contains(.comets) { cometTimer = 0 }
    if switchedOn.contains(.asteroids) { asteroidTimer = 1 }
    if switchedOff.contains(.comets) { removeBodies { $0.kind == .comet } }
    if switchedOff.contains(.asteroids) { removeBodies { $0.kind == .asteroid } }

    if switchedOff.contains(.supernova) {
      cancelCharge()
      model.suns.kinds = model.suns.kinds.map { _ in .star }
    }
    model.isAntigravityOn = isOn(.antigravity)
    model.areSunsFixed = isOn(.fixedSuns)
    model.applySuns()

    if switchedOn.contains(.wormhole) {
      let colors = [UIColor(red: 0.35, green: 0.7, blue: 1, alpha: 1), UIColor(red: 1, green: 0.6, blue: 0.25, alpha: 1)]
      portals = colors.map(PortalNode.init(color:))
      for (portal, position) in zip(portals, portalPositions) {
        portal.position = position
        scene.addChild(portal)
      }
    } else if switchedOff.contains(.wormhole) {
      portals.forEach { $0.removeFromParent() }
      portals.removeAll()
      portalTouches.removeAll()
    }

    if switchedOn.contains(.spacetimeGrid) {
      let node = SpacetimeGridNode()
      scene.addChild(node)
      grid = node
      gridAge = 0
    } else if switchedOff.contains(.spacetimeGrid) {
      grid?.removeFromParent()
      grid = nil
    }

    if switchedOff.contains(.fingerGravity) { endAllWells() }
    if switchedOff.contains(.timeReversal) {
      endRewind()
      history.removeAll()
    }
    if !isOn(.blackHole) && !isOn(.tides) {
      model.satelliteNodes.forEach { $0.stretch(1, towards: 0) }
    }
    feedback.isEnabled = isOn(.impactFeedback)
    syncSunNodes()
  }

  // MARK: - Frame

  /// - Parameters:
  ///   - dt: simulation time since the last frame
  ///   - realTime: wall-clock time since the last frame, for holding a sun
  func update(dt: CGFloat, realTime: CGFloat) {
    updateCharge(realTime: realTime)
    resolveCollisions()
    updateInspiral(dt: dt)
    updateSpawning(dt: dt)
    applyWells(dt: dt)
    updateTides()
    updateWormhole(dt: dt)
    moveBodies(dt: dt)
    advanceWaves(dt: dt)
    syncSunNodes()
    updateGrid()
    for planet in model.satelliteNodes {
      // contacts are reported after the bounce, so remember the speed before
      planet.velocityBeforeContact = planet.physicsBody?.velocity ?? .zero
    }
    if isOn(.timeReversal) { record(dt: dt) }
  }

  // MARK: - Collisions

  /// Called from the physics contact callback; handled in the next frame,
  /// because bodies must not be replaced inside the callback.
  func planetsTouched(_ a: Satellite, _ b: Satellite) {
    guard isOn(.collisions), !isRewinding else { return }
    touchedPairs.append((a, b))
  }

  private func resolveCollisions() {
    let pairs = touchedPairs
    touchedPairs.removeAll()
    for (a, b) in pairs where a.parent != nil && b.parent != nil && a !== b {
      // A planet that lost a chunk gets a new physics body, which can report the
      // same contact again while both already fly apart.
      let va = a.velocityBeforeContact, vb = b.velocityBeforeContact
      let closing = (b.position.x - a.position.x) * (va.dx - vb.dx) + (b.position.y - a.position.y) * (va.dy - vb.dy)
      if closing <= 0, hypot(va.dx - vb.dx, va.dy - vb.dy) >= EffectMath.mergeSpeed { continue }
      collide(a, b)
    }
  }

  func collide(_ a: Satellite, _ b: Satellite) {
    let va = a.velocityBeforeContact
    let vb = b.velocityBeforeContact
    let speed = hypot(va.dx - vb.dx, va.dy - vb.dy)
    let contact = CGPoint(x: (a.position.x + b.position.x) / 2, y: (a.position.y + b.position.y) / 2)

    switch EffectMath.collisionOutcome(relativeSpeed: speed) {
    case .merge:
      let (big, small) = a.mass >= b.mass ? (a, b) : (b, a)
      let velocity = EffectMath.mergedVelocity(va, mass: a.mass, vb, mass: b.mass)
      let total = a.mass + b.mass
      big.position = CGPoint(x: (a.position.x * a.mass + b.position.x * b.mass) / total,
                             y: (a.position.y * a.mass + b.position.y * b.mass) / total)
      model.clear(nodes: [small])
      big.setMass(total)
      big.physicsBody?.velocity = velocity
      flash(at: contact, size: 60, duration: 0.3)
      feedback.impact(strength: 0.3)
    case .chip:
      for planet in [a, b] {
        let velocity = planet.physicsBody?.velocity ?? .zero
        if planet.mass * 0.85 < 5 {
          shatter(planet, velocity: velocity, spread: speed * 0.35)
        } else {
          planet.setMass(planet.mass * 0.85)
          planet.physicsBody?.velocity = velocity
          scatterFragments(of: planet, count: 7, velocity: velocity, spread: speed * 0.5, lifetime: 7)
        }
      }
      flash(at: contact, size: 80, duration: 0.3)
      feedback.impact(strength: 0.5)
    case .shatter:
      shatter(a, velocity: va, spread: speed * 0.35)
      shatter(b, velocity: vb, spread: speed * 0.35)
      flash(at: contact, size: 170, duration: 0.45)
      feedback.impact(strength: 0.8)
    }
  }

  private func shatter(_ planet: Satellite, velocity: CGVector, spread: CGFloat) {
    scatterFragments(of: planet, count: 16, velocity: velocity, spread: spread, lifetime: 10)
    model.explosion(at: planet.position, inNode: scene)
    model.clear(nodes: [planet])
  }

  /// Fragments fly apart evenly in all directions, so together they keep the
  /// momentum of the planet.
  private func scatterFragments(of planet: Satellite, count: Int, velocity: CGVector, spread: CGFloat, lifetime: CGFloat) {
    let start = CGFloat.random(in: 0...(2 * .pi))
    for index in 0..<count {
      let angle = start + CGFloat(index) / CGFloat(count) * 2 * .pi
      let speed = spread * .random(in: 0.4...1)
      let offset = planet.radius * .random(in: 0.3...1.1)
      add(.fragment(of: planet.planetType,
                    position: CGPoint(x: planet.position.x + cos(angle) * offset, y: planet.position.y + sin(angle) * offset),
                    velocity: CGVector(dx: velocity.dx + cos(angle) * speed, dy: velocity.dy + sin(angle) * speed),
                    lifetime: lifetime * .random(in: 0.7...1.2)))
    }
  }

  // MARK: - Tides and black holes

  private func updateTides() {
    let tides = isOn(.tides)
    guard tides || isOn(.blackHole) || model.suns.kinds.contains(.blackHole) else { return }
    for planet in model.satelliteNodes {
      guard let velocity = planet.physicsBody?.velocity,
            let (index, sun, distance) = nearestSun(to: planet.position), sun.gm > 0 else { continue }
      if tides, distance < EffectMath.rocheLimit {
        tearApart(planet, velocity: velocity, sun: sun)
        continue
      }
      var stretch: CGFloat = 1
      if tides {
        stretch = EffectMath.tidalStretch(distance: distance, limit: EffectMath.rocheLimit,
                                          range: EffectMath.tidalRange, maximum: 1.9)
      } else if model.displayedKind(at: index) == .blackHole {
        stretch = EffectMath.tidalStretch(distance: distance, limit: 25, range: 130, maximum: 3.5)
      }
      planet.stretch(stretch, towards: atan2(sun.position.y - planet.position.y, sun.position.x - planet.position.x))
    }
  }

  /// The planet becomes a stream of debris that spreads along its orbit.
  private func tearApart(_ planet: Satellite, velocity: CGVector, sun: EffectMath.Attractor) {
    let dx = planet.position.x - sun.position.x
    let dy = planet.position.y - sun.position.y
    let r = max(hypot(dx, dy), 1)
    let direction: CGFloat = dx * velocity.dy - dy * velocity.dx >= 0 ? 1 : -1
    let count = 22
    for index in 0..<count {
      let offset = (CGFloat(index) / CGFloat(count - 1) - 0.5) * 2.6 * planet.radius
      let distance = r + offset
      let circular = (sun.gm / max(distance, 20)).squareRoot() * direction
      let share = CGFloat.random(in: 0.35...0.75)
      let jitter = CGFloat.random(in: 0.92...1.08)
      add(.fragment(of: planet.planetType,
                    position: CGPoint(x: sun.position.x + dx / r * distance, y: sun.position.y + dy / r * distance),
                    velocity: CGVector(dx: (velocity.dx * (1 - share) - dy / r * circular * share) * jitter,
                                       dy: (velocity.dy * (1 - share) + dx / r * circular * share) * jitter),
                    lifetime: .random(in: 10...18)))
    }
    model.clear(nodes: [planet])
    feedback.impact(strength: 0.5)
  }

  /// Returns true when a black hole swallowed the planet.
  func swallow(_ planet: Satellite) -> Bool {
    guard let (index, sun, _) = nearestSun(to: planet.position), model.displayedKind(at: index) == .blackHole else { return false }
    let noodle = SKSpriteNode(texture: planet.texture, size: CGSize(width: planet.radius * 2, height: planet.radius * 2))
    noodle.position = planet.position
    noodle.zPosition = 21
    noodle.zRotation = atan2(sun.position.y - planet.position.y, sun.position.x - planet.position.x)
    scene.addChild(noodle)
    noodle.run(.sequence([
      .group([.scaleX(to: 4, duration: 0.35), .scaleY(to: 0.08, duration: 0.35),
              .move(to: sun.position, duration: 0.35), .fadeOut(withDuration: 0.35)]),
      .removeFromParent(),
    ]))
    model.clear(nodes: [planet])
    feedback.impact(strength: 0.4)
    return true
  }

  private func nearestSun(to point: CGPoint) -> (index: Int, sun: EffectMath.Attractor, distance: CGFloat)? {
    model.attractors.enumerated()
      .map { ($0.offset, $0.element, hypot($0.element.position.x - point.x, $0.element.position.y - point.y)) }
      .min { $0.2 < $1.2 }
  }

  // MARK: - Supernova

  private func updateCharge(realTime: CGFloat) {
    guard var current = charge else { return }
    guard current.sun < model.sunNodes.count, model.displayedKind(at: current.sun) == .star else {
      cancelCharge()
      return
    }
    current.progress += realTime / EffectsEngine.chargeDuration
    charge = current
    if current.progress >= 1 {
      charge = nil
      explodeSun(at: current.sun)
    } else {
      let swelling = 1 + 1.8 * current.progress * current.progress
      model.sunNodes[current.sun].setScale(swelling + .random(in: -0.04...0.04))
    }
  }

  private func cancelCharge() {
    guard let current = charge else { return }
    charge = nil
    if current.sun < model.sunNodes.count {
      model.sunNodes[current.sun].run(.scale(to: 1, duration: 0.25))
    }
  }

  func explodeSun(at index: Int) {
    guard index < model.suns.count else { return }
    let center = model.activeSunPositions()[index]
    model.sunNodes[index].removeAllActions()
    model.sunNodes[index].setScale(1)
    model.suns.kinds[index] = Bool.random() ? .blackHole : .neutronStar
    for planet in model.satelliteNodes where planet.physicsBody != nil {
      let dx = planet.position.x - center.x
      let dy = planet.position.y - center.y
      let r = max(hypot(dx, dy), 1)
      if r < 130, let velocity = planet.physicsBody?.velocity {
        let outward = CGVector(dx: velocity.dx + dx / r * 200, dy: velocity.dy + dy / r * 200)
        shatter(planet, velocity: outward, spread: 90)
      }
    }
    addWave(at: center, speed: 480, maxRadius: 1_300, kick: 170)
    flash(at: center, size: 1_500, duration: 1.1, color: UIColor(red: 1, green: 0.72, blue: 0.4, alpha: 1))
    for _ in 0..<3 { model.explosion(at: center, inNode: scene) }
    feedback.impact(strength: 1)
    syncSunNodes()
  }

  // MARK: - Waves

  private func addWave(at center: CGPoint, radius: CGFloat = 1, speed: CGFloat, maxRadius: CGFloat, kick: CGFloat, axis: CGFloat = 0) {
    nextWaveID += 1
    waves.append(Wave(id: nextWaveID, center: center, radius: radius, speed: speed, maxRadius: maxRadius, kick: kick, axis: axis))
  }

  private func advanceWaves(dt: CGFloat) {
    for index in waves.indices {
      let wave = waves[index]
      let front = wave.radius + wave.speed * dt
      waves[index].radius = front
      guard wave.kick > 0 else { continue }

      func shove(at position: CGPoint) -> CGVector? {
        let dx = position.x - wave.center.x
        let dy = position.y - wave.center.y
        let r = hypot(dx, dy)
        guard r > 1, r >= wave.radius, r < front else { return nil }
        return CGVector(dx: dx / r * wave.kick * wave.fade, dy: dy / r * wave.kick * wave.fade)
      }
      for planet in model.satelliteNodes {
        guard let body = planet.physicsBody, let push = shove(at: planet.position) else { continue }
        body.velocity = CGVector(dx: body.velocity.dx + push.dx, dy: body.velocity.dy + push.dy)
      }
      for body in bodies {
        guard let push = shove(at: body.position) else { continue }
        body.velocity.dx += push.dx * 1.4
        body.velocity.dy += push.dy * 1.4
      }
    }
    waves.removeAll { $0.radius >= $0.maxRadius }
    drawWaves()
  }

  private func drawWaves() {
    let alive = Set(waves.map(\.id))
    for (id, node) in waveNodes where !alive.contains(id) {
      node.removeFromParent()
      waveNodes[id] = nil
    }
    for wave in waves {
      let node = waveNodes[wave.id] ?? {
        let node = SKShapeNode()
        node.position = wave.center
        node.zPosition = 6
        node.blendMode = .add
        let isShock = !wave.isGravitational
        node.strokeColor = isShock ? UIColor(red: 1, green: 0.8, blue: 0.55, alpha: 1)
                                   : UIColor(red: 0.55, green: 0.7, blue: 1, alpha: 1)
        node.lineWidth = isShock ? 7 : 2.5
        node.glowWidth = isShock ? 8 : 2
        scene.addChild(node)
        waveNodes[wave.id] = node
        return node
      }()
      node.isHidden = wave.radius <= 1
      if wave.radius > 1 {
        node.path = CGPath(ellipseIn: CGRect(x: -wave.radius, y: -wave.radius, width: wave.radius * 2, height: wave.radius * 2), transform: nil)
        node.alpha = wave.fade * (wave.isGravitational ? 0.35 : 0.9)
      }
    }
    warp.update(scene: scene, waves: waves)
  }

  private func updateInspiral(dt: CGFloat) {
    guard isOn(.gravitationalWaves), model.suns.count > 1, !model.areSunsFixed else { return }
    model.suns.inspiralTime += dt
    let separation = model.suns.separation
    if separation <= EffectMath.mergeSeparation {
      cancelCharge()
      let axis = model.suns.angle
      model.mergeSuns()
      for ring in 0..<5 {
        // the rings stretch and squeeze in turns
        addWave(at: .zero, radius: -EffectMath.waveSpacing * CGFloat(ring), speed: 420, maxRadius: 1_400, kick: 0,
                axis: axis + CGFloat(ring) * .pi / 2)
      }
      flash(at: .zero, size: 700, duration: 0.8)
      feedback.impact(strength: 1)
      syncSunNodes()
      sunCountChanged?(1)
      return
    }
    // two rings per revolution, faster and faster like the real chirp
    waveTimer -= dt
    if waveTimer <= 0 {
      let speed: CGFloat = 260
      waveTimer = max(1.8 * separation * separation, EffectMath.waveSpacing / speed)
      addWave(at: .zero, speed: speed, maxRadius: 1_000, kick: 0, axis: model.suns.angle)
    }
  }

  // MARK: - Comets and asteroids

  private func updateSpawning(dt: CGFloat) {
    if isOn(.comets) {
      cometTimer -= dt
      if cometTimer <= 0 {
        cometTimer = 14
        if bodies.count(where: { $0.kind == .comet }) < EffectsEngine.maxComets { launchComet() }
      }
    }
    if isOn(.asteroids) {
      asteroidTimer -= dt
      if asteroidTimer <= 0 {
        asteroidTimer = 20
        launchAsteroids()
      }
    }
  }

  private func launchComet() {
    let angle = CGFloat.random(in: 0...(2 * .pi))
    let distance = distanceToEdge(at: angle) + 25
    let gm = max(abs(model.attractors.map(\.gm).reduce(0, +)), GravityModel.gravityStrength)
    // well below circular speed: a long ellipse that dives towards the sun
    let speed = (gm / distance).squareRoot() * .random(in: 0.56...0.7) * (Bool.random() ? 1 : -1)
    add(.comet(position: CGPoint(x: cos(angle) * distance, y: sin(angle) * distance),
               velocity: CGVector(dx: -sin(angle) * speed, dy: cos(angle) * speed)))
  }

  /// How far the visible area reaches from the origin in the given direction.
  /// Starting right behind the edge brings a comet into view within seconds.
  private func distanceToEdge(at angle: CGFloat) -> CGFloat {
    guard let size = visibleSize else { return 600 }
    let edge = min(size.width / 2 / max(abs(cos(angle)), 0.001),
                   size.height / 2 / max(abs(sin(angle)), 0.001))
    return min(max(edge, 300), 600)
  }

  /// The part of the scene that is on screen, in scene points.
  private var visibleSize: CGSize? {
    guard let view = scene.view, view.bounds.width > 0, view.bounds.height > 0 else { return nil }
    let fill = max(view.bounds.width / scene.size.width, view.bounds.height / scene.size.height)
    return CGSize(width: view.bounds.width / fill, height: view.bounds.height / fill)
  }

  private func launchAsteroids() {
    let angle = CGFloat.random(in: 0...(2 * .pi))
    let direction = CGVector(dx: -cos(angle), dy: -sin(angle))
    let miss = CGFloat.random(in: 120...260) * (Bool.random() ? 1 : -1)
    for _ in 0..<18 {
      let along = CGFloat.random(in: 720...980)
      let across = miss + .random(in: -90...90)
      let speed = CGFloat.random(in: 210...260)
      add(.asteroid(position: CGPoint(x: -direction.dx * along - direction.dy * across, y: -direction.dy * along + direction.dx * across),
                    velocity: CGVector(dx: direction.dx * speed, dy: direction.dy * speed)))
    }
  }

  // MARK: - Minor bodies

  private func add(_ body: MinorBody) {
    if bodies.count >= EffectsEngine.maxBodies {
      // the oldest piece of debris makes room
      let index = bodies.firstIndex { $0.kind == .fragment } ?? 0
      bodies.remove(at: index).removeFromParent()
    }
    bodies.append(body)
    scene.addChild(body)
  }

  func removeBodies(where condition: (MinorBody) -> Bool = { _ in true }) {
    for body in bodies where condition(body) { body.removeFromParent() }
    bodies.removeAll(where: condition)
  }

  private func moveBodies(dt: CGFloat) {
    guard !bodies.isEmpty, dt > 0 else { return }
    let suns = model.attractors
    let planets = model.satelliteNodes.filter { $0.physicsBody != nil }
    let weak = planets.map {
      EffectMath.Attractor(position: $0.position, gm: $0.mass * GravityModel.planetGravityPerMass, softening: 10)
    } + wellAttractors
    let steps = max(1, Int((dt * 120).rounded(.up)))
    let step = dt / CGFloat(steps)

    var gone = Set<ObjectIdentifier>()
    for body in bodies {
      let pull = EffectMath.acceleration(at: body.position, towards: weak)
      var position = body.position
      var hitSun = false
      for _ in 0..<steps where !hitSun {
        let a = EffectMath.acceleration(at: position, towards: suns)
        body.velocity.dx += (a.dx + pull.dx) * step
        body.velocity.dy += (a.dy + pull.dy) * step
        position.x += body.velocity.dx * step
        position.y += body.velocity.dy * step
        hitSun = suns.contains { hypot($0.position.x - position.x, $0.position.y - position.y) < 16 }
      }
      body.position = position
      body.age += dt
      body.portalCooldown -= dt
      let hitPlanet = body.age > 0.4 && planets.contains {
        hypot($0.position.x - position.x, $0.position.y - position.y) < $0.radius
      }
      if hitPlanet, body.kind != .fragment { model.explosion(at: position, inNode: scene) }
      if hitSun || hitPlanet || body.age >= body.lifetime || hypot(position.x, position.y) > 2_500 {
        gone.insert(ObjectIdentifier(body))
      } else {
        body.updateAppearance(nearestSun: body.kind == .comet ? nearestSun(to: position)?.sun.position : nil)
      }
    }
    if !gone.isEmpty { removeBodies { gone.contains(ObjectIdentifier($0)) } }
  }

  // MARK: - Wormhole

  private func updateWormhole(dt: CGFloat) {
    guard portals.count == 2 else { return }
    for planet in model.satelliteNodes {
      planet.portalCooldown -= dt
      guard let velocity = planet.physicsBody?.velocity, planet.portalCooldown <= 0,
            let exit = wormholeExit(from: planet.position, velocity: velocity) else { continue }
      planet.position = exit
      planet.trail.interrupt()
      planet.physicsBody?.velocity = velocity
      planet.portalCooldown = 0.5
      planet.popOut()
    }
    for body in bodies where body.portalCooldown <= 0 {
      guard let exit = wormholeExit(from: body.position, velocity: body.velocity) else { continue }
      body.position = exit
      body.portalCooldown = 0.5
    }
  }

  /// Where a body that enters a portal comes out, or nil if it is not inside one.
  func wormholeExit(from position: CGPoint, velocity: CGVector) -> CGPoint? {
    guard portals.count == 2,
          let entrance = portals.firstIndex(where: {
            hypot($0.position.x - position.x, $0.position.y - position.y) < PortalNode.radius - 4
          }) else { return nil }
    let exit = portals[1 - entrance].position
    let speed = max(hypot(velocity.dx, velocity.dy), 1)
    return CGPoint(x: exit.x + velocity.dx / speed * (PortalNode.radius + 2),
                   y: exit.y + velocity.dy / speed * (PortalNode.radius + 2))
  }

  // MARK: - Finger gravity

  private var wellAttractors: [EffectMath.Attractor] {
    wells.values.map { EffectMath.Attractor(position: $0.position, gm: 2_600_000, softening: 60) }
  }

  func startWell(touch: Int, at position: CGPoint) {
    let node = PulseNode(color: UIColor(red: 0.6, green: 0.85, blue: 1, alpha: 1), radius: 130, inwards: true)
    node.position = position
    scene.addChild(node)
    wells[touch] = (position, node)
    feedback.impact(strength: 0.2)
  }

  private func applyWells(dt: CGFloat) {
    guard !wells.isEmpty else { return }
    let attractors = wellAttractors
    for planet in model.satelliteNodes {
      guard let body = planet.physicsBody else { continue }
      let a = EffectMath.acceleration(at: planet.position, towards: attractors)
      body.velocity = CGVector(dx: body.velocity.dx + a.dx * dt, dy: body.velocity.dy + a.dy * dt)
    }
  }

  private func endAllWells() {
    wells.values.forEach { $0.node.removeFromParent() }
    wells.removeAll()
  }

  // MARK: - Touches

  /// Returns true when the touch belongs to a portal or a sun, so that no planet is placed.
  func touchBegan(_ touch: Int, at position: CGPoint) -> Bool {
    if let index = portals.firstIndex(where: { hypot($0.position.x - position.x, $0.position.y - position.y) < 48 }) {
      portalTouches[touch] = index
      return true
    }
    if isOn(.supernova), charge == nil, let (index, _, distance) = nearestSun(to: position), distance < 48,
       model.displayedKind(at: index) == .star {
      charge = (touch, index, 0)
      return true
    }
    return false
  }

  func touchMoved(_ touch: Int, to position: CGPoint) -> Bool {
    if let index = portalTouches[touch], index < portals.count {
      portals[index].position = position
      portalPositions[index] = position
      return true
    }
    if let well = wells[touch] {
      well.node.position = position
      wells[touch] = (position, well.node)
      return true
    }
    return charge?.touch == touch
  }

  func touchEnded(_ touch: Int) {
    portalTouches[touch] = nil
    if let well = wells.removeValue(forKey: touch) { well.node.removeFromParent() }
    if charge?.touch == touch { cancelCharge() }
  }

  func cancelTouches() {
    portalTouches.removeAll()
    endAllWells()
    cancelCharge()
  }

  // MARK: - Time reversal

  private func record(dt: CGFloat) {
    historyElapsed += dt
    guard historyElapsed >= EffectsEngine.historyStep else { return }
    historyElapsed.formTruncatingRemainder(dividingBy: EffectsEngine.historyStep)
    history.append(Snapshot(
      planets: model.satelliteNodes.compactMap { node in
        node.physicsBody.map { PlanetState(node: node, position: node.position, velocity: $0.velocity, mass: node.mass) }
      },
      bodies: bodies.map { BodyState(node: $0, position: $0.position, velocity: $0.velocity, age: $0.age) },
      waves: waves,
      suns: model.suns,
      time: model.simulationTime))
    // drop in blocks, removing the first element every frame would be O(n)
    if history.count > EffectsEngine.historyLength + 120 {
      history.removeFirst(history.count - EffectsEngine.historyLength)
    }
  }

  func beginRewind() {
    guard isOn(.timeReversal), !isRewinding else { return }
    cancelTouches()
    touchedPairs.removeAll()
    rewindElapsed = 0
    isRewinding = true
  }

  func endRewind() {
    isRewinding = false
  }

  /// Runs the recorded past backwards by `time` seconds.
  func rewind(by time: CGFloat) {
    rewindElapsed += time
    let steps = Int(rewindElapsed / EffectsEngine.historyStep)
    guard steps > 0 else { return }
    rewindElapsed -= CGFloat(steps) * EffectsEngine.historyStep
    guard let last = history.last else { return }
    // the oldest snapshot stays, time stands still there
    let target = history.count > steps ? history[history.count - 1 - steps] : (history.first ?? last)
    history.removeLast(min(steps, history.count - 1))
    restore(target)
  }

  private func restore(_ snapshot: Snapshot) {
    let past = Set(snapshot.planets.map { ObjectIdentifier($0.node) })
    model.clear(nodes: model.satelliteNodes.filter { $0.physicsBody != nil && !past.contains(ObjectIdentifier($0)) })
    for state in snapshot.planets {
      if state.node.parent == nil { model.restore(state.node, in: scene) }
      if state.node.mass != state.mass { state.node.setMass(state.mass) }
      state.node.position = state.position
      state.node.physicsBody?.velocity = state.velocity
      state.node.stretch(1, towards: 0)
    }

    let pastBodies = Set(snapshot.bodies.map { ObjectIdentifier($0.node) })
    removeBodies { !pastBodies.contains(ObjectIdentifier($0)) }
    for state in snapshot.bodies {
      if state.node.parent == nil { scene.addChild(state.node) }
      state.node.position = state.position
      state.node.velocity = state.velocity
      state.node.age = state.age
      state.node.updateAppearance(nearestSun: nearestSun(to: state.position)?.sun.position)
    }
    bodies = snapshot.bodies.map(\.node)

    waves = snapshot.waves
    drawWaves()

    let count = model.suns.count
    model.suns = snapshot.suns
    model.simulationTime = snapshot.time
    model.applySuns()
    syncSunNodes()
    if model.suns.count != count { sunCountChanged?(model.suns.count) }
    updateGrid()
  }

  // MARK: - Drawing

  /// Shows black holes and neutron stars instead of the normal suns.
  private func syncSunNodes() {
    let positions = model.activeSunPositions()
    for (index, position) in positions.enumerated() {
      let kind = model.displayedKind(at: index)
      model.sunNodes[index].isHidden = kind != .star
      if remnantNodes[index]?.kind != kind {
        remnantNodes[index]?.node.removeFromParent()
        remnantNodes[index] = nil
        if kind != .star {
          let node: SKNode = kind == .blackHole ? BlackHoleNode() : NeutronStarNode()
          scene.addChild(node)
          remnantNodes[index] = (kind, node)
        }
      }
      remnantNodes[index]?.node.position = position
    }
    for index in remnantNodes.keys where index >= positions.count {
      remnantNodes[index]?.node.removeFromParent()
      remnantNodes[index] = nil
    }

    if isOn(.antigravity) {
      let node = antigravityNode ?? {
        let node = PulseNode(color: UIColor(red: 0.4, green: 1, blue: 0.85, alpha: 1), radius: 120, inwards: false)
        scene.addChild(node)
        antigravityNode = node
        return node
      }()
      node.position = positions[0]
    } else {
      antigravityNode?.removeFromParent()
      antigravityNode = nil
    }
  }

  private func updateGrid() {
    guard let grid else { return }
    // every other frame is enough and halves the cost
    gridAge += 1
    guard gridAge % 2 == 1 else { return }
    let unit = GravityModel.gravityStrength
    var masses = model.attractors.map { (position: $0.position, weight: $0.gm / unit) }
    for planet in model.satelliteNodes where planet.physicsBody != nil {
      masses.append((planet.position, planet.mass * 0.006))
    }
    for well in wellAttractors { masses.append((well.position, 0.7)) }
    grid.update(masses: masses, waves: waves)
  }

  private func flash(at position: CGPoint, size: CGFloat, duration: TimeInterval, color: UIColor = .white) {
    let flash = SKSpriteNode(texture: ChunkTextures.glow, size: CGSize(width: size, height: size))
    flash.position = position
    flash.zPosition = 30
    flash.blendMode = .add
    flash.color = color
    flash.colorBlendFactor = 1
    flash.alpha = UIAccessibility.isReduceMotionEnabled ? 0.25 : 1
    flash.setScale(0.2)
    scene.addChild(flash)
    let grow = SKAction.scale(to: 1, duration: duration * 0.25)
    grow.timingMode = .easeOut
    flash.run(.sequence([grow, .fadeOut(withDuration: duration * 0.75), .removeFromParent()]))
  }
}
