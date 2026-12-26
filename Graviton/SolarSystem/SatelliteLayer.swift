import SpriteKit
import simd

/// Draws satellites around the Earth: their distances are true to scale, the
/// dots are not, a real satellite would be far too small to see.
@MainActor
final class SatelliteLayer: SKNode {

  private var swarms: [SatelliteGroup: Swarm] = [:]
  /// Fades the satellites in and out, 0 is invisible.
  private var visibility: CGFloat = 0

  override init() {
    super.init()
    // above the surface of the Earth, below the names
    zPosition = 7.4
    isHidden = true
  }

  required init?(coder aDecoder: NSCoder) { fatalError() }

  func setSatellites(_ satellites: [SatelliteGroup: [Satellite]]) {
    for (group, swarm) in swarms where satellites[group] != swarm.satellites {
      swarm.removeFromParent()
      swarms[group] = nil
    }
    for (group, list) in satellites where swarms[group] == nil {
      let swarm = Swarm(group: group, satellites: list)
      swarms[group] = swarm
      addChild(swarm)
    }
  }

  func update(camera: SolarCamera, earth: SIMD2<Double>, days: Double, isVisible: Bool, dt: Double) {
    // from far away all of them would sit on the dot that marks the Earth
    let reach = camera.points(42_164)
    let closeness = min(max((reach - 24) / 24, 0), 1)
    let step = CGFloat(dt * 3)
    visibility += min(max((isVisible ? 1 : 0) - visibility, -step), step)
    alpha = visibility * closeness
    position = camera.project(earth)
    isHidden = swarms.isEmpty || alpha <= 0
      || !camera.viewport.insetBy(dx: -1.2 * reach, dy: -1.2 * reach).contains(position)
    guard !isHidden else { return }
    let visible = camera.viewport.offsetBy(dx: -position.x, dy: -position.y).insetBy(dx: -6, dy: -6)
    for swarm in swarms.values {
      swarm.update(kmPerPoint: camera.kmPerPoint, visible: visible, days: days)
    }
  }

  /// Names of satellites give way to names of planets and moons, given in the
  /// coordinates of the scene.
  func hideLabels(covering names: [CGRect]) {
    guard !isHidden else { return }
    for swarm in swarms.values {
      swarm.hideLabel(covering: names.map { $0.offsetBy(dx: -position.x, dy: -position.y) })
    }
  }

  /// Places of the dots in the layer that can be seen.
  func dots(of group: SatelliteGroup) -> [CGPoint] {
    swarms[group]?.dots.lazy.filter { !$0.isHidden }.map(\.position) ?? []
  }

  /// Whether the Earth covers a point given relative to its centre in kilometres.
  static func isBehindEarth(_ point: SIMD3<Double>) -> Bool {
    let radius = SolarBody.earth.radius
    return point.z < 0 && point.x * point.x + point.y * point.y < radius * radius
  }
}

// MARK: - Swarm

/// All satellites of a group.
@MainActor
private final class Swarm: SKNode {

  let satellites: [Satellite]
  let dots: [SKSpriteNode]
  private let group: SatelliteGroup
  private var ellipses: [Satellite.Ellipse] = []
  /// Time the ellipses were computed for. They turn by a few degrees per day.
  private var ellipseDays = -Double.infinity
  private let orbitLine = SKShapeNode()
  private let label = SKLabelNode()
  /// Satellite that carries the name.
  private var labelled = 0

  init(group: SatelliteGroup, satellites: [Satellite]) {
    self.group = group
    self.satellites = satellites
    let texture = Swarm.texture(for: group)
    dots = satellites.map { _ in SKSpriteNode(texture: texture) }
    super.init()
    // the few important ones lie above the many
    zPosition = switch group {
    case .starlink: 0
    case .geostationary: 0.1
    case .gps: 0.2
    case .iss: 0.3
    }
    dots.forEach(addChild)

    guard let name = group.label else { return }
    label.attributedText = NSAttributedString(string: name, attributes: [
      .font: UIFont.systemFont(ofSize: 11, weight: .semibold),
      .foregroundColor: group.color,
    ])
    label.verticalAlignmentMode = .center
    label.horizontalAlignmentMode = .left
    addChild(label)
    if group == .iss {
      orbitLine.strokeColor = group.color
      orbitLine.lineWidth = 1
      orbitLine.alpha = 0.6
      orbitLine.zPosition = -0.01
      addChild(orbitLine)
    }
  }

  required init?(coder aDecoder: NSCoder) { fatalError() }

  func update(kmPerPoint: Double, visible: CGRect, days: Double) {
    if abs(days - ellipseDays) > 0.02 {
      ellipseDays = days
      ellipses = satellites.map { $0.ellipse(at: days) }
    }
    for index in satellites.indices {
      let place = ellipses[index].point(at: satellites[index].anomaly(at: days))
      let point = CGPoint(x: place.x / kmPerPoint, y: place.y / kmPerPoint)
      let dot = dots[index]
      let isHidden = SatelliteLayer.isBehindEarth(place) || !visible.contains(point)
      if dot.isHidden != isHidden { dot.isHidden = isHidden }
      guard !isHidden else { continue }
      dot.position = point
    }

    // one name for the whole group, it stays with a satellite until that vanishes
    if dots.indices.contains(labelled), dots[labelled].isHidden {
      labelled = dots.firstIndex { !$0.isHidden } ?? labelled
    }
    label.isHidden = !dots.indices.contains(labelled) || dots[labelled].isHidden
    if !label.isHidden {
      let place = dots[labelled].position
      let gap: CGFloat = 8
      let fits = place.x + gap + label.frame.width < visible.maxX - 6
      label.horizontalAlignmentMode = fits ? .left : .right
      label.position = CGPoint(x: place.x + (fits ? gap : -gap), y: place.y)
    }
    if group == .iss, let ellipse = ellipses.first {
      orbitLine.path = Swarm.path(of: ellipse, kmPerPoint: kmPerPoint)
    }
  }

  func hideLabel(covering names: [CGRect]) {
    if names.contains(where: { $0.intersects(label.frame) }) { label.isHidden = true }
  }

  /// The part of an orbit that is not behind the Earth.
  private static func path(of ellipse: Satellite.Ellipse, kmPerPoint: Double) -> CGPath {
    let path = CGMutablePath()
    var isDrawing = false
    let pieces = 360
    for index in 0...pieces {
      let place = ellipse.point(at: Double(index) / Double(pieces) * 2 * .pi)
      guard !SatelliteLayer.isBehindEarth(place) else {
        isDrawing = false
        continue
      }
      let point = CGPoint(x: place.x / kmPerPoint, y: place.y / kmPerPoint)
      if isDrawing { path.addLine(to: point) } else { path.move(to: point) }
      isDrawing = true
    }
    return path
  }

  /// Shared by all dots of a group, so that they are drawn in one go.
  private static func texture(for group: SatelliteGroup) -> SKTexture {
    let size = CGSize(width: group.dotSize + 1, height: group.dotSize + 1)
    let image = UIGraphicsImageRenderer(size: size).image { renderer in
      let circle = CGRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5)
      if group != .starlink {
        // a dark rim keeps them visible in front of clouds
        UIColor.black.withAlphaComponent(0.55).setFill()
        renderer.cgContext.fillEllipse(in: circle.insetBy(dx: -0.5, dy: -0.5))
      }
      group.color.setFill()
      renderer.cgContext.fillEllipse(in: circle)
    }
    return SKTexture(image: image)
  }
}

extension SatelliteGroup {
  var color: UIColor {
    switch self {
    case .iss:           UIColor(red: 1.00, green: 0.86, blue: 0.40, alpha: 1)
    case .gps:           UIColor(red: 0.50, green: 0.95, blue: 0.62, alpha: 1)
    case .geostationary: UIColor(red: 1.00, green: 0.62, blue: 0.45, alpha: 1)
    case .starlink:      UIColor(red: 0.78, green: 0.88, blue: 1.00, alpha: 0.85)
    }
  }

  /// Name next to the dots. Starlink is everywhere, a name would have no place.
  fileprivate var label: String? {
    switch self {
    case .iss:           "ISS"
    case .gps:           "GPS"
    case .geostationary: String(localized: "Geostationary")
    case .starlink:      nil
    }
  }

  fileprivate var dotSize: CGFloat {
    switch self {
    case .iss: 7
    case .gps: 5
    case .geostationary: 3.5
    case .starlink: 1.8
    }
  }
}
