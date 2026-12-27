import Foundation
import SpriteKit
import simd

/// The path of the James Webb Space Telescope. It does not orbit the Earth but
/// a point beyond it, L2, which moves around the Sun together with the Earth.
/// The app brings the path along (NASA/JPL Horizons, see
/// `scripts/update-satellites.sh`): from its arrival on, flown until the
/// download, planned afterwards.
struct WebbPath {

  /// Distance of L2 from the Earth, as a part of the distance of the Earth from
  /// the Sun: 1.5 million km.
  static let l2Share = 0.01008

  /// Days since J2000 that the path is known for.
  let days: ClosedRange<Double>
  /// Days between two places.
  private let step: Double
  /// Kilometres from the Earth: away from the Sun, along the Earth's motion and
  /// north. Seen like this, the path is a loop around L2.
  private let places: [SIMD3<Double>]

  static let bundled = Bundle.main.url(forResource: "webb", withExtension: "csv")
    .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    .flatMap(WebbPath.init(csv:))

  /// Rows of days since J2000 and kilometres from the Earth in the ecliptic of
  /// J2000, at regular intervals.
  init?(csv: String) {
    let rows = csv.split(whereSeparator: \.isNewline).dropFirst()
      .map { $0.split(separator: ",").compactMap { Double($0) } }
    guard rows.count > 3, rows.allSatisfy({ $0.count == 4 }) else { return nil }
    let step = rows[1][0] - rows[0][0]
    guard step > 0, zip(rows, rows.dropFirst()).allSatisfy({ abs($1[0] - $0[0] - step) < 1e-6 }) else { return nil }
    self.step = step
    days = rows[0][0]...rows[rows.count - 1][0]
    places = rows.map { row in
      let away = WebbPath.awayFromSun(at: row[0])
      return SIMD3(row[1] * away.x + row[2] * away.y, row[2] * away.x - row[1] * away.y, row[3])
    }
  }

  /// Kilometres relative to the Earth, nil when the path is not known.
  func position(at days: Double) -> SIMD3<Double>? {
    place(at: days).map { WebbPath.turned($0, at: days) }
  }

  /// One round about L2 in kilometres relative to the Earth, the way it lies at
  /// the given time.
  func loop(at days: Double) -> [SIMD3<Double>] {
    // half a year is one round, give or take a few days
    stride(from: -90.0, through: 90, by: 2).compactMap { place(at: days + $0) }.map { WebbPath.turned($0, at: days) }
  }

  /// L2 in kilometres relative to the Earth.
  static func l2(at days: Double) -> SIMD3<Double> {
    awayFromSun(at: days) * (l2Share * simd_length(SolarBody.earth.position(at: days)))
  }

  /// A smooth curve through the known places.
  private func place(at days: Double) -> SIMD3<Double>? {
    guard self.days.contains(days) else { return nil }
    let place = (days - self.days.lowerBound) / step
    let index = min(Int(place), places.count - 2)
    let t = place - Double(index)
    let (start, end) = (places[index], places[index + 1])
    let leaving = index > 0 ? (end - places[index - 1]) / 2 : end - start
    let arriving = index + 2 < places.count ? (places[index + 2] - start) / 2 : end - start
    let (t2, t3) = (t * t, t * t * t)
    let ends: SIMD3<Double> = start * (2 * t3 - 3 * t2 + 1) + end * (3 * t2 - 2 * t3)
    return ends + leaving * (t3 - 2 * t2 + t) + arriving * (t3 - t2)
  }

  private static func awayFromSun(at days: Double) -> SIMD3<Double> {
    let earth = SolarBody.earth.position(at: days)
    return simd_normalize(SIMD3(earth.x, earth.y, 0))
  }

  private static func turned(_ place: SIMD3<Double>, at days: Double) -> SIMD3<Double> {
    let away = awayFromSun(at: days)
    return SIMD3(place.x * away.x - place.y * away.y, place.x * away.y + place.y * away.x, place.z)
  }
}

// MARK: - WebbLayer

/// Draws the telescope, its path and L2 around the Earth. The distances are true
/// to scale, the telescope is not: it is as large as a tennis court.
@MainActor
final class WebbLayer: SKNode {

  static let color = UIColor(red: 1.00, green: 0.78, blue: 0.30, alpha: 1)

  private let path: WebbPath?
  private let telescope = SKShapeNode()
  private let line = SKShapeNode()
  private let cross = SKShapeNode()
  private let telescopeName = WebbLayer.label("James Webb", color: WebbLayer.color)
  private let pointName = WebbLayer.label("L2", color: UIColor.white.withAlphaComponent(0.7))
  /// Fades the layer in and out, 0 is invisible.
  private var visibility: CGFloat = 0
  /// Part of the layer that no controls cover.
  private var labelArea = CGRect.null

  init(path: WebbPath? = .bundled) {
    self.path = path
    super.init()
    // above the surface of the Earth, below the names
    zPosition = 7.45
    isHidden = true

    line.strokeColor = WebbLayer.color
    line.lineWidth = 1
    line.alpha = 0.5
    let arms = CGMutablePath()
    arms.addLines(between: [CGPoint(x: -4, y: 0), CGPoint(x: 4, y: 0)])
    arms.addLines(between: [CGPoint(x: 0, y: -4), CGPoint(x: 0, y: 4)])
    cross.path = arms
    cross.strokeColor = UIColor.white.withAlphaComponent(0.7)
    cross.lineWidth = 1
    // six corners like its mirrors
    let corners = (0..<6).map { index in
      let angle = Double(index) * .pi / 3
      return CGPoint(x: 5 * sin(angle), y: 5 * cos(angle))
    }
    let hexagon = CGMutablePath()
    hexagon.addLines(between: corners)
    hexagon.closeSubpath()
    telescope.path = hexagon
    telescope.fillColor = WebbLayer.color
    telescope.lineWidth = 0
    telescope.zPosition = 0.02
    for node in [line, cross, telescope, telescopeName, pointName] { addChild(node) }
  }

  required init?(coder aDecoder: NSCoder) { fatalError() }

  /// Whether the path is known at this time.
  func isKnown(at days: Double) -> Bool { path?.days.contains(days) == true }

  /// Days since J2000 that the path is known for.
  var knownDays: ClosedRange<Double>? { path?.days }

  /// Kilometres between the Earth and the telescope.
  func distance(at days: Double) -> Double? { path?.position(at: days).map(simd_length) }

  func update(camera: SolarCamera, earth: SIMD3<Double>, days: Double, isVisible: Bool, clearArea: CGRect, dt: Double) {
    let l2 = WebbPath.l2(at: days)
    // from far away it would sit on the dot that marks the Earth
    let closeness = min(max((camera.points(simd_length(l2)) - 12) / 8, 0), 1)
    let step = CGFloat(dt * 3)
    visibility += min(max((isVisible ? 1 : 0) - visibility, -step), step)
    alpha = visibility * closeness
    position = camera.project(earth)
    isHidden = alpha <= 0
    guard !isHidden else { return }

    func point(_ place: SIMD3<Double>) -> CGPoint {
      let turned = camera.turned(place) / camera.kmPerPoint
      return CGPoint(x: turned.x, y: turned.y)
    }
    let visible = camera.viewport.offsetBy(dx: -position.x, dy: -position.y)
    cross.position = point(l2)
    cross.isHidden = !visible.insetBy(dx: -4, dy: -4).contains(cross.position)

    let place = path?.position(at: days)
    if let place { telescope.position = point(place) }
    telescope.isHidden = place == nil || !visible.insetBy(dx: -5, dy: -5).contains(telescope.position)

    let loop = CGMutablePath()
    if place != nil { loop.addLines(between: path?.loop(at: days).map(point) ?? []) }
    // SpriteKit cannot draw it when only a tiny part of it fills the screen
    line.isHidden = loop.isEmpty || camera.points(simd_length(l2)) > 20_000 || !loop.boundingBox.intersects(visible)
    if !line.isHidden { line.path = loop }
    labelArea = clearArea.offsetBy(dx: -position.x, dy: -position.y)
  }

  /// The names give way to other names and markers, given in the coordinates of the scene,
  /// and to each other. Returns the places they take there.
  func placeLabels(avoiding names: [CGRect]) -> [CGRect] {
    telescopeName.isHidden = true
    pointName.isHidden = true
    guard !isHidden else { return [] }
    var taken = names.map { $0.offsetBy(dx: -position.x, dy: -position.y) }
    var places: [CGRect] = []
    for (label, marker, other) in [(telescopeName, telescope, cross), (pointName, cross, telescope)] where !marker.isHidden {
      let size = label.frame.size
      let around = other.isHidden ? [] : [CGRect(x: other.position.x - 5, y: other.position.y - 5, width: 10, height: 10)]
      // rather on the side that faces away from the Earth
      let side: CGFloat = marker.position.x < 0 ? -1 : 1
      let offsets = [CGPoint(x: side * (9 + size.width / 2), y: 0), CGPoint(x: -side * (9 + size.width / 2), y: 0),
                     CGPoint(x: 0, y: -9 - size.height / 2), CGPoint(x: 0, y: 9 + size.height / 2)]
      for offset in offsets {
        let center = CGPoint(x: marker.position.x + offset.x, y: marker.position.y + offset.y)
        let frame = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
        guard labelArea.contains(frame),
              !(taken + around).contains(where: { $0.intersects(frame.insetBy(dx: -3, dy: -2)) }) else { continue }
        label.position = center
        label.isHidden = false
        taken.append(frame)
        places.append(frame.offsetBy(dx: position.x, dy: position.y))
        break
      }
    }
    return places
  }

  /// Places of the telescope and of L2 in the scene that can be seen.
  var markerFrames: [CGRect] {
    guard !isHidden else { return [] }
    return [telescope, cross].filter { !$0.isHidden }.map {
      CGRect(x: position.x + $0.position.x - 5, y: position.y + $0.position.y - 5, width: 10, height: 10)
    }
  }

  /// Place of the telescope in the scene, nil while it cannot be seen.
  var telescopePoint: CGPoint? {
    isHidden || telescope.isHidden ? nil
      : CGPoint(x: position.x + telescope.position.x, y: position.y + telescope.position.y)
  }

  private static func label(_ text: String, color: UIColor) -> SKLabelNode {
    let label = SKLabelNode()
    label.attributedText = NSAttributedString(string: text, attributes: [
      .font: UIFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: color,
    ])
    label.verticalAlignmentMode = .center
    label.horizontalAlignmentMode = .center
    label.zPosition = 0.04
    // the tile and the panel already say it
    label.isAccessibilityElement = false
    return label
  }
}
