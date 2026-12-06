import CoreGraphics

/// Orbital mechanics used by the learning mode.
enum OrbitMath {

  /// Period of a bound two-body orbit (Kepler's third law), or nil when the
  /// body is on an escape trajectory.
  ///
  /// Specific orbital energy ε = v²/2 − GM/r, semi-major axis a = −GM/2ε,
  /// period T = 2π·√(a³/GM).
  static func period(relativePosition r: CGVector, velocity v: CGVector, gm: CGFloat) -> CGFloat? {
    guard let a = semiMajorAxis(relativePosition: r, velocity: v, gm: gm) else { return nil }
    return 2 * .pi * (a * a * a / gm).squareRoot()
  }

  /// Semi-major axis of a bound two-body orbit, or nil on an escape trajectory.
  static func semiMajorAxis(relativePosition r: CGVector, velocity v: CGVector, gm: CGFloat) -> CGFloat? {
    let distance = hypot(r.dx, r.dy)
    guard distance > 0 else { return nil }
    let energy = (v.dx * v.dx + v.dy * v.dy) / 2 - gm / distance
    guard energy < 0 else { return nil }
    return -gm / (2 * energy)
  }

  /// Signed change from angle `a` to angle `b`, normalised to (−π, π].
  static func angleDelta(from a: CGFloat, to b: CGFloat) -> CGFloat {
    var delta = (b - a).truncatingRemainder(dividingBy: 2 * .pi)
    if delta > .pi { delta -= 2 * .pi }
    if delta <= -.pi { delta += 2 * .pi }
    return delta
  }

  /// Area of a simple polygon (shoelace formula).
  static func polygonArea(_ points: [CGPoint]) -> CGFloat {
    guard points.count >= 3 else { return 0 }
    var sum: CGFloat = 0
    for (p, q) in zip(points, points.dropFirst() + [points[0]]) {
      sum += p.x * q.y - q.x * p.y
    }
    return abs(sum) / 2
  }
}

/// Measures the orbital period by counting how far a body has swept around a centre.
/// Works for any number of suns, since it only needs positions over time.
struct RevolutionTracker {
  private var lastAngle: CGFloat
  private var swept: CGFloat = 0
  private var elapsed: CGFloat = 0
  /// Duration of the last completed revolution, nil until the first one is complete.
  private(set) var period: CGFloat?

  init(angle: CGFloat) {
    lastAngle = angle
  }

  mutating func update(angle: CGFloat, dt: CGFloat) {
    let step = OrbitMath.angleDelta(from: lastAngle, to: angle)
    swept += step
    lastAngle = angle
    elapsed += dt
    let full = 2 * CGFloat.pi
    if abs(swept) >= full, step != 0 {
      // interpolate the moment the full turn was reached within this step
      let overshoot = (abs(swept) - full) / abs(step)
      let revolution = elapsed - overshoot * dt
      period = revolution
      elapsed -= revolution
      swept -= swept > 0 ? full : -full
    }
  }
}
