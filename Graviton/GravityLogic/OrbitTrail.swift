import SpriteKit

/// The line a planet leaves behind. It is drawn as vector paths, so it stays as
/// fine as the display allows, whatever size the scene is shown at.
///
/// The line consists of pieces, because SpriteKit cuts a path into triangles anew
/// whenever it changes. Only the short pieces at both ends change from frame to
/// frame. The long ones in between take up a short piece now and then, so that
/// there are few nodes to draw.
@MainActor
final class OrbitTrail: SKNode {

  struct Sample {
    let position: CGPoint
    /// Unit vector of the direction of flight, the tangent of the curve.
    let direction: CGVector
    /// Simulation time, runs backwards together with the planets.
    let time: CGFloat
    /// Real time, decides when the line disappears.
    let birth: CGFloat

    init(position: CGPoint, velocity: CGVector, time: CGFloat, birth: CGFloat) {
      let speed = hypot(velocity.dx, velocity.dy)
      self.position = position
      direction = speed > 0 ? CGVector(dx: velocity.dx / speed, dy: velocity.dy / speed) : .zero
      self.time = time
      self.birth = birth
    }
  }

  private struct Piece {
    let node: SKShapeNode
    let color: UIColor
    /// Nothing connects it with the piece before.
    let isAfterJump: Bool
    var samples: [Sample]
  }

  /// In seconds of real time.
  static let lifetime: CGFloat = 30
  /// Distance between two samples in scene points; the curve between them follows
  /// the direction of flight.
  static let spacing: CGFloat = 6
  static let samplesPerPiece = 128
  static let samplesAtTheEnds = 8
  /// How far the drawn line may stray from the curve, in scene points.
  static let tolerance: CGFloat = 0.05

  private var pieces: [Piece] = []
  /// Where the planet is now, ahead of the last sample.
  private var head: Sample?
  private var isInterrupted = false

  var lineWidth: CGFloat = 1 {
    didSet {
      guard lineWidth != oldValue else { return }
      for piece in pieces { piece.node.lineWidth = lineWidth }
    }
  }

  var samples: [Sample] { pieces.flatMap(\.samples) }
  var pieceCount: Int { pieces.count }

  /// The planet jumps to another place, no line connects both.
  func interrupt() { isInterrupted = true }

  /// Extends the line to where the planet is now.
  func advance(to position: CGPoint, velocity: CGVector, color: UIColor, time: CGFloat, now: CGFloat) {
    let sample = Sample(position: position, velocity: velocity, time: time, birth: now)
    head = sample

    if let last = pieces.last, let previous = last.samples.last, !isInterrupted {
      let isFarEnough = hypot(position.x - previous.position.x, position.y - previous.position.y) >= OrbitTrail.spacing
      if isFarEnough { pieces[pieces.count - 1].samples.append(sample) }
      redraw(pieces.count - 1)
      if last.color != color || pieces[pieces.count - 1].samples.count >= OrbitTrail.samplesAtTheEnds {
        // the new piece starts where the old one ends
        if !isFarEnough { pieces[pieces.count - 1].samples.append(sample) }
        mergeLastPiece()
        addPiece(color: color, start: sample)
      }
    } else {
      isInterrupted = false
      addPiece(color: color, start: sample, isAfterJump: true)
    }
    removeExpired(now: now)
  }

  /// Takes back what was drawn at `time` or later and ends the line at the planet.
  func rewind(to position: CGPoint, velocity: CGVector, time: CGFloat, now: CGFloat) {
    isInterrupted = false
    let head = Sample(position: position, velocity: velocity, time: time, birth: now)
    self.head = head
    while let last = pieces.last {
      let kept = last.samples.filter { $0.time < time }
      if kept.count == last.samples.count { break }
      if kept.isEmpty, last.isAfterJump, last.samples[0].time == time {
        // the planet has just jumped, it is not back at the piece before yet
        pieces[pieces.count - 1].samples = [head]
        break
      } else if kept.isEmpty {
        last.node.removeFromParent()
        pieces.removeLast()
      } else {
        pieces[pieces.count - 1].samples = kept
        break
      }
    }
    if !pieces.isEmpty { redraw(pieces.count - 1) }
    removeExpired(now: now)
  }

  /// Joins the last piece with the one before, unless that would get too long.
  private func mergeLastPiece() {
    guard pieces.count > 1, let last = pieces.last, !last.isAfterJump else { return }
    let index = pieces.count - 2
    guard pieces[index].color == last.color,
          pieces[index].samples.count + last.samples.count <= OrbitTrail.samplesPerPiece else { return }
    pieces[index].samples += last.samples.dropFirst()
    last.node.removeFromParent()
    pieces.removeLast()
    redraw(index)
  }

  /// Cuts a short piece off the old end, so that only this one has to be redrawn
  /// while it disappears.
  private func splitFirstPiece() {
    let first = pieces[0]
    let cut = OrbitTrail.samplesAtTheEnds
    guard first.samples.count > 2 * cut else { return }
    let end = Piece(node: makeNode(color: first.color), color: first.color, isAfterJump: first.isAfterJump,
                    samples: Array(first.samples[...cut]))
    pieces[0] = Piece(node: first.node, color: first.color, isAfterJump: false, samples: Array(first.samples[cut...]))
    pieces.insert(end, at: 0)
    redraw(1)
  }

  private func addPiece(color: UIColor, start: Sample, isAfterJump: Bool = false) {
    pieces.append(Piece(node: makeNode(color: color), color: color, isAfterJump: isAfterJump, samples: [start]))
  }

  private func makeNode(color: UIColor) -> SKShapeNode {
    let node = SKShapeNode()
    node.strokeColor = color
    node.lineWidth = lineWidth
    node.lineJoin = .miter // the bends are tiny, round joins would only cost triangles
    node.miterLimit = 2
    node.alpha = 0.7
    addChild(node)
    return node
  }

  private func removeExpired(now: CGFloat) {
    var isChanged = false
    while let sample = pieces.first?.samples.first, now - sample.birth > OrbitTrail.lifetime {
      splitFirstPiece()
      if pieces[0].samples.count > 2 || (pieces.count == 1 && pieces[0].samples.count == 2) {
        pieces[0].samples.removeFirst()
        isChanged = true
      } else if pieces.count > 1 {
        pieces.removeFirst().node.removeFromParent()
        isChanged = false
      } else {
        break
      }
    }
    if isChanged { redraw(0) }
  }

  private func redraw(_ index: Int) {
    let samples = pieces[index].samples
    let path = CGMutablePath()
    path.move(to: samples[0].position)
    for (start, end) in zip(samples, samples.dropFirst()) {
      OrbitTrail.addCurve(from: start, to: end, on: path)
    }
    if index == pieces.count - 1, let head, let last = samples.last {
      OrbitTrail.addCurve(from: last, to: head, on: path)
    }
    pieces[index].node.path = path
  }

  /// Hermite curve through both samples along their directions, as a polyline that
  /// is only as fine as the bend requires.
  static func addCurve(from start: Sample, to end: Sample, on path: CGMutablePath) {
    let a = start.position, b = end.position
    let distance = hypot(b.x - a.x, b.y - a.y)
    guard distance > 0.01 else { return }
    let u = start.direction, v = end.direction
    let bend = abs(atan2(u.dx * v.dy - u.dy * v.dx, u.dx * v.dx + u.dy * v.dy))
    // a chord strays from its arc by distance * bend / 8, n chords by 1 / n² of that
    let steps = min(max(Int((distance * bend / 8 / tolerance).squareRoot().rounded(.up)), 1), 16)
    for step in 1..<steps {
      let t = CGFloat(step) / CGFloat(steps)
      let s = 1 - t
      let c1 = CGPoint(x: a.x + u.dx * distance / 3, y: a.y + u.dy * distance / 3)
      let c2 = CGPoint(x: b.x - v.dx * distance / 3, y: b.y - v.dy * distance / 3)
      path.addLine(to: CGPoint(
        x: s * s * s * a.x + 3 * s * s * t * c1.x + 3 * s * t * t * c2.x + t * t * t * b.x,
        y: s * s * s * a.y + 3 * s * s * t * c1.y + 3 * s * t * t * c2.y + t * t * t * b.y))
    }
    path.addLine(to: b)
  }
}

/// Holds the lines of all planets in the scene. The planets own their lines, so a
/// planet that time reversal brings back has its line again.
@MainActor
final class OrbitTrailLayer: SKNode {

  /// In points of the display, not of the scene.
  static let lineWidth: CGFloat = 1.25

  private var now: CGFloat = 0

  override init() {
    super.init()
    zPosition = 18 // above the suns, below the planets
  }

  required init?(coder aDecoder: NSCoder) {
    super.init(coder: aDecoder)
  }

  /// Call once per frame after the physics.
  /// - Parameters:
  ///   - time: simulation time, smaller than before while time runs backwards
  ///   - displayScale: points of the display per scene point
  func update(planets: [Satellite], time: CGFloat, realTime: CGFloat, isRewinding: Bool, displayScale: CGFloat) {
    now += realTime
    let flying = planets.filter { $0.physicsBody != nil }
    let current = Set(flying.map { ObjectIdentifier($0.trail) })
    for trail in children where !current.contains(ObjectIdentifier(trail)) { trail.removeFromParent() }

    for planet in flying {
      let trail = planet.trail
      if trail.parent == nil { addChild(trail) }
      trail.lineWidth = OrbitTrailLayer.lineWidth / max(displayScale, 0.01)
      let velocity = planet.physicsBody?.velocity ?? .zero
      if isRewinding {
        trail.rewind(to: planet.position, velocity: velocity, time: time, now: now)
      } else {
        trail.advance(to: planet.position, velocity: velocity, color: planet.trailColor, time: time, now: now)
      }
    }
  }
}
