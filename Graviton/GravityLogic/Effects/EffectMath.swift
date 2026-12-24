import CoreGraphics

/// Physics behind the effects, free of SpriteKit so that it can be tested.
enum EffectMath {

  // MARK: - Collisions

  enum CollisionOutcome: Equatable {
    case merge, chip, shatter
  }

  static let mergeSpeed: CGFloat = 90
  static let shatterSpeed: CGFloat = 200

  static func collisionOutcome(relativeSpeed: CGFloat) -> CollisionOutcome {
    if relativeSpeed < mergeSpeed { return .merge }
    return relativeSpeed < shatterSpeed ? .chip : .shatter
  }

  /// Velocity after a perfectly inelastic collision (momentum is conserved).
  static func mergedVelocity(_ v1: CGVector, mass m1: CGFloat, _ v2: CGVector, mass m2: CGFloat) -> CGVector {
    let total = m1 + m2
    return CGVector(dx: (v1.dx * m1 + v2.dx * m2) / total, dy: (v1.dy * m1 + v2.dy * m2) / total)
  }

  // MARK: - Tides

  /// Inside this distance a planet is torn apart (Roche limit).
  static let rocheLimit: CGFloat = 75
  static let tidalRange: CGFloat = 150

  /// How far a planet is stretched towards a mass at `distance`: 1 = round.
  static func tidalStretch(distance: CGFloat, limit: CGFloat, range: CGFloat, maximum: CGFloat) -> CGFloat {
    let progress = min(max((range - distance) / (range - limit), 0), 1)
    return 1 + progress * progress * (maximum - 1)
  }

  // MARK: - Inspiral

  /// Time until two or three suns merge, in seconds of simulation time.
  static let inspiralDuration: CGFloat = 35
  /// Relative separation at which the suns touch.
  static let mergeSeparation: CGFloat = 0.2

  /// Shrinking separation of masses that lose energy to gravitational waves:
  /// a(t) = a₀·(1 − t/T)^¼ (Peters 1964).
  static func inspiralSeparation(time: CGFloat) -> CGFloat {
    let remaining = max(1 - time / inspiralDuration, 0)
    return remaining.squareRoot().squareRoot()
  }

  /// Spin-up factor. Kepler gives an exponent of −1.5; the steeper one makes
  /// the final chirp visible at this scale.
  static func inspiralSpinUp(separation: CGFloat) -> CGFloat {
    pow(max(separation, mergeSeparation), -2.4)
  }

  // MARK: - Gravity

  struct Attractor {
    var position: CGPoint
    /// Gravitational parameter G·M; negative values repel.
    var gm: CGFloat
    /// Smooths the force close to the centre.
    var softening: CGFloat = 0
  }

  static func acceleration(at point: CGPoint, towards attractors: [Attractor]) -> CGVector {
    var result = CGVector.zero
    for attractor in attractors {
      let dx = attractor.position.x - point.x
      let dy = attractor.position.y - point.y
      let r2 = dx * dx + dy * dy + attractor.softening * attractor.softening
      guard r2 > 1 else { continue }
      let factor = attractor.gm / (r2 * r2.squareRoot())
      result.dx += dx * factor
      result.dy += dy * factor
    }
    return result
  }

  // MARK: - Gravitational waves

  /// Half the width of a wave packet, in scene points.
  static let waveWidth: CGFloat = 64
  static let waveAmplitude: CGFloat = 18
  /// Closest distance between two waves. Any closer, their displacements add up
  /// until the picture folds over itself.
  static let waveSpacing: CGFloat = 120

  /// Displacement at `distance` from the wave front, 1 at its crest. Space is
  /// pushed one way at the front and the other way before and behind it.
  /// `SpacetimeWarp` calculates the same on the GPU.
  static func waveProfile(distance: CGFloat) -> CGFloat {
    let d2 = distance * distance / (waveWidth * waveWidth)
    return (1 - 2 * d2) * exp(-d2)
  }

  // MARK: - Spacetime grid

  /// Displacement of a grid point towards the masses, never past their centre.
  static func gridOffset(at point: CGPoint, masses: [(position: CGPoint, weight: CGFloat)]) -> CGVector {
    var offset = CGVector.zero
    for mass in masses {
      let dx = mass.position.x - point.x
      let dy = mass.position.y - point.y
      let r = hypot(dx, dy)
      guard r > 0.5 else { continue }
      let pull = min(4_500 * abs(mass.weight) / (r + 40), r * 0.8) * (mass.weight < 0 ? -1 : 1)
      offset.dx += dx / r * pull
      offset.dy += dy / r * pull
    }
    return offset
  }
}
