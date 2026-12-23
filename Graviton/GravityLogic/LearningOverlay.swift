import SpriteKit
import UIKit

/// Learning mode: velocity arrows, orbital periods and Kepler's second law,
/// drawn on top of the running simulation.
///
/// - Every launched planet gets an arrow showing where it would be in 0.4 s
///   at its current speed, and a label with its orbital period.
/// - With one sun the period follows from the orbital energy (Kepler's third
///   law, ignoring the planets' pull on each other, hence "≈"); with two or
///   three suns it is measured, one revolution at a time.
/// - With one sun the overlay also shades the area swept by one planet in
///   equal time steps and labels each area relative to the first one.
@MainActor
final class LearningOverlay: SKNode {

  private struct Track {
    let arrow: SKShapeNode
    let label: OverlayLabel
    var revolution: RevolutionTracker
  }

  private struct Sector {
    let shape: SKShapeNode
    let label: OverlayLabel
  }

  private static let arrowTime: CGFloat = 0.4
  private static let maxArrowLength: CGFloat = 220
  private static let sectorsShown = 6
  private static let minimumKeplerRadius: CGFloat = 150
  private static let sectorColors = [
    UIColor(red: 0.45, green: 0.80, blue: 1.00, alpha: 1),
    UIColor(red: 1.00, green: 0.75, blue: 0.35, alpha: 1),
  ]

  private var tracks: [ObjectIdentifier: Track] = [:]
  private var sunCount = 0
  private var gm = GravityModel.gravityStrength

  // Kepler's second law, single-sun mode only
  private weak var keplerPlanet: Satellite?
  private var sectorInterval: CGFloat = 1
  private var sectorElapsed: CGFloat = 0
  private var sectorPoints: [CGPoint] = []
  private var sectorCount = 0
  private var referenceArea: CGFloat?
  private var growingSector: SKShapeNode?
  private var sectors: [Sector] = []

  /// Called once per frame with the elapsed simulation time.
  func update(model: GravityModel, dt: CGFloat) {
    let suns = model.activeSunPositions()
    let strength = model.attractors[0].gm
    if suns.count != sunCount || strength != gm {
      // different gravity field: all measured orbits are void
      reset()
      sunCount = suns.count
      gm = strength
    }
    // one sun: its position; several equal suns: their centre of mass
    var centre = CGPoint.zero
    for sun in suns {
      centre.x += sun.x / CGFloat(suns.count)
      centre.y += sun.y / CGFloat(suns.count)
    }

    let planets = model.satelliteNodes.filter { $0.physicsBody != nil && $0.parent != nil }
    let alive = Set(planets.map(ObjectIdentifier.init))
    for (id, track) in tracks where !alive.contains(id) {
      track.arrow.removeFromParent()
      track.label.removeFromParent()
      tracks.removeValue(forKey: id)
    }

    for planet in planets {
      guard let velocity = planet.physicsBody?.velocity else { continue }
      let position = planet.position
      let angle = atan2(position.y - centre.y, position.x - centre.x)
      let id = ObjectIdentifier(planet)
      var track = tracks[id] ?? makeTrack(angle: angle)
      track.revolution.update(angle: angle, dt: dt)
      tracks[id] = track

      track.arrow.path = LearningOverlay.arrowPath(from: position, velocity: velocity)
      track.label.position = CGPoint(x: position.x + 14, y: position.y + 14)
      if suns.count == 1 {
        let r = CGVector(dx: position.x - centre.x, dy: position.y - centre.y)
        let period = OrbitMath.period(relativePosition: r, velocity: velocity, gm: gm)
        track.label.setText(period.map(LearningOverlay.periodText) ?? String(localized: "escapes"))
      } else {
        track.label.setText(track.revolution.period.map(LearningOverlay.periodText) ?? String(localized: "T ≈ …"))
      }
    }

    if suns.count == 1 {
      updateKepler(planets: planets, sun: centre, dt: dt)
    }
  }

  /// Removes everything drawn and forgets all measurements.
  func reset() {
    removeAllChildren()
    tracks.removeAll()
    resetKepler()
    keplerPlanet = nil
  }

  // MARK: - Arrows and labels

  private func makeTrack(angle: CGFloat) -> Track {
    let arrow = SKShapeNode()
    arrow.strokeColor = UIColor.white.withAlphaComponent(0.85)
    arrow.lineWidth = 2
    arrow.lineCap = .round
    arrow.lineJoin = .round
    arrow.zPosition = 25
    addChild(arrow)

    let label = OverlayLabel()
    label.textFont = .monospacedDigitSystemFont(ofSize: 20, weight: .semibold)
    label.textColor = UIColor.white.withAlphaComponent(0.9)
    label.horizontalAlignmentMode = .left
    label.verticalAlignmentMode = .bottom
    label.zPosition = 26
    addChild(label)

    return Track(arrow: arrow, label: label, revolution: RevolutionTracker(angle: angle))
  }

  private static func arrowPath(from start: CGPoint, velocity: CGVector) -> CGPath {
    var dx = velocity.dx * arrowTime
    var dy = velocity.dy * arrowTime
    let length = hypot(dx, dy)
    if length > maxArrowLength {
      dx *= maxArrowLength / length
      dy *= maxArrowLength / length
    }
    let end = CGPoint(x: start.x + dx, y: start.y + dy)
    let path = CGMutablePath()
    path.move(to: start)
    path.addLine(to: end)
    guard length > 4 else { return path }
    // arrow head, 12 points long, ±25°
    let direction = atan2(dy, dx)
    for side in [CGFloat.pi * 25 / 180, -CGFloat.pi * 25 / 180] {
      path.move(to: end)
      path.addLine(to: CGPoint(x: end.x - 12 * cos(direction + side), y: end.y - 12 * sin(direction + side)))
    }
    return path
  }

  private static func periodText(_ period: CGFloat) -> String {
    let seconds = Double(period).formatted(.number.precision(.fractionLength(1)))
    return String(localized: "T ≈ \(seconds) s")
  }

  // MARK: - Kepler's second law

  private func updateKepler(planets: [Satellite], sun: CGPoint, dt: CGFloat) {
    if keplerPlanet == nil || !planets.contains(where: { $0 === keplerPlanet }) {
      resetKepler()
      keplerPlanet = nil
      // the most recently launched planet on a closed orbit that is wide
      // enough for the sectors and their labels to be readable
      for planet in planets.reversed() {
        guard let velocity = planet.physicsBody?.velocity else { continue }
        let r = CGVector(dx: planet.position.x - sun.x, dy: planet.position.y - sun.y)
        guard hypot(r.dx, r.dy) >= LearningOverlay.minimumKeplerRadius,
              let a = OrbitMath.semiMajorAxis(relativePosition: r, velocity: velocity, gm: gm),
              a >= LearningOverlay.minimumKeplerRadius,
              let period = OrbitMath.period(relativePosition: r, velocity: velocity, gm: gm) else { continue }
        keplerPlanet = planet
        // twelve sectors per orbit, but never too thin or too slow to watch
        sectorInterval = min(max(period / 12, 0.25), 2)
        break
      }
    }
    guard let planet = keplerPlanet else { return }

    let position = planet.position
    guard !sectorPoints.isEmpty else {
      // the first sector starts here, at time zero
      sectorPoints = [position]
      return
    }
    sectorPoints.append(position)
    sectorElapsed += dt

    if growingSector == nil {
      let shape = SKShapeNode()
      shape.lineWidth = 0
      shape.zPosition = 4
      addChild(shape)
      growingSector = shape
    }
    let color = LearningOverlay.sectorColors[sectorCount % 2]
    growingSector?.fillColor = color.withAlphaComponent(0.28)
    growingSector?.path = LearningOverlay.sectorPath(sun: sun, points: sectorPoints)

    guard sectorElapsed >= sectorInterval, let finished = growingSector else { return }
    // end the sector exactly at the interval boundary, which usually lies
    // between this frame and the previous one, so all sectors span equal time
    sectorElapsed -= sectorInterval
    if sectorPoints.count >= 2, dt > 0 {
      let previous = sectorPoints[sectorPoints.count - 2]
      let back = min(sectorElapsed / dt, 1)
      let boundary = CGPoint(x: position.x - (position.x - previous.x) * back,
                             y: position.y - (position.y - previous.y) * back)
      sectorPoints[sectorPoints.count - 1] = boundary
      finished.path = LearningOverlay.sectorPath(sun: sun, points: sectorPoints)
    }
    let area = OrbitMath.polygonArea([sun] + sectorPoints)
    let reference = referenceArea ?? area
    referenceArea = reference

    let label = OverlayLabel()
    label.textFont = .monospacedDigitSystemFont(ofSize: 18, weight: .medium)
    label.textColor = color
    label.verticalAlignmentMode = .center
    label.zPosition = 26
    let ratio = Double(area / max(reference, 1)).formatted(.number.precision(.fractionLength(2)))
    label.setText(String(localized: "A = \(ratio)"))
    // label at the centroid of the sector triangle (sun, first and last point)
    let first = sectorPoints[0], last = sectorPoints[sectorPoints.count - 1]
    label.position = CGPoint(x: (sun.x + first.x + last.x) / 3, y: (sun.y + first.y + last.y) / 3)
    addChild(label)

    sectors.append(Sector(shape: finished, label: label))
    growingSector = nil
    sectorCount += 1
    sectorPoints = [sectorPoints[sectorPoints.count - 1], position]

    while sectors.count > LearningOverlay.sectorsShown {
      let old = sectors.removeFirst()
      old.shape.removeFromParent()
      old.label.removeFromParent()
    }
    // older sectors fade out
    for (index, sector) in sectors.reversed().enumerated() {
      let alpha = 1 - CGFloat(index) / CGFloat(LearningOverlay.sectorsShown)
      sector.shape.alpha = alpha
      sector.label.alpha = alpha
    }
  }

  private func resetKepler() {
    growingSector?.removeFromParent()
    growingSector = nil
    for sector in sectors {
      sector.shape.removeFromParent()
      sector.label.removeFromParent()
    }
    sectors.removeAll()
    sectorPoints.removeAll()
    sectorElapsed = 0
    sectorCount = 0
    referenceArea = nil
  }

  private static func sectorPath(sun: CGPoint, points: [CGPoint]) -> CGPath {
    let path = CGMutablePath()
    path.move(to: sun)
    for point in points {
      path.addLine(to: point)
    }
    path.closeSubpath()
    return path
  }
}

// MARK: - OverlayLabel

/// SKLabelNode only takes font names; the system font (with tabular digits)
/// is set through an attributed string instead.
@MainActor
private final class OverlayLabel: SKLabelNode {
  var textFont: UIFont = .systemFont(ofSize: 18)
  var textColor: UIColor = .white

  func setText(_ text: String) {
    guard attributedText?.string != text else { return }
    attributedText = NSAttributedString(string: text, attributes: [.font: textFont, .foregroundColor: textColor])
  }
}
