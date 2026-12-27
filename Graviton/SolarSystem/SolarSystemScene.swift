import SpriteKit
import UIKit
import simd

/// Our solar system with one common scale for sizes and distances. One scene
/// unit is one point on screen; the camera is part of the model.
///
/// At most zoom levels the planets are far smaller than a pixel. They are never
/// enlarged: a dot with a ring marks where they are, and fades as soon as the
/// planet itself is large enough to be seen.
final class SolarSystemScene: SKScene {

  /// What the camera shows. All of them follow the motion of the body.
  enum Target: Equatable {
    case allPlanets, innerPlanets, heliosphere, body(SolarBody)
    /// A planet with the orbits of its large moons.
    case moons(SolarBody)
    /// The Earth with room for the geostationary satellites, or for Starlink.
    case satellites, starlink
    /// The Earth with room for the path of the James Webb Space Telescope.
    case webb

    var body: SolarBody {
      switch self {
      case .body(let body), .moons(let body): body
      case .satellites, .starlink, .webb: .earth
      default: .sun
      }
    }

    /// Kilometres that have to fit onto the screen.
    var width: Double {
      switch self {
      case .allPlanets:   66 * SolarSystem.astronomicalUnit
      case .innerPlanets: 3.9 * SolarSystem.astronomicalUnit
      case .heliosphere:  275 * SolarSystem.astronomicalUnit
      case .satellites:   97_000
      case .starlink:     17_500
      case .webb:         3_900_000
      case .body(let body): body.extent * (body == .saturn ? 2.5 : 3.2)
      case .moons(let planet):
        // Iapetus is so far out that the inner moons of Saturn would not be seen
        2.15 * (planet.moons.last { $0 != .iapetus }?.orbit(at: 0)?.semiMajorAxis ?? planet.extent)
      }
    }

    /// At most this fast one can follow what is shown with the eyes.
    var fastestRate: SolarTimeRate {
      switch self {
      case .moons(.mars), .body(.phobos), .body(.deimos): .hour
      case .moons: .day
      case .body(let body) where body.isMoon: .day
      case .webb: .month
      default: .year
      }
    }
  }

  private(set) var days = SolarSystem.days(of: Date())
  var rate = SolarTimeRate.day
  var luminosity = 1.0
  var showsTemperature = true
  var showsLightRings = false
  var showsHeliopause = false
  var showsWebb = false

  /// Orbital elements of the satellites that are switched on.
  var satellites: [SatelliteGroup: SatelliteFeed.Elements] = [:] {
    didSet {
      satelliteLayer.setSatellites(satellites.mapValues(\.satellites))
      // the name of the Earth would get lost in the shell of Starlink
      bodyNodes[.earth]?.surroundings = satellites[.starlink] == nil ? 0 : 7_100
    }
  }

  private(set) var camera2D = SolarCamera()
  /// Body the camera moves along with, nil after panning.
  private(set) var followed: SolarBody? = .sun
  private(set) var target: Target?
  /// The target fills the free area; false once the user has zoomed or panned.
  private(set) var isFitted = false
  private var flight: SolarFlight?
  /// Side of the square that is not covered by controls.
  private var clearSide: CGFloat = 400
  /// Area without controls in the coordinates of the scene.
  private var clearArea = CGRect(x: -200, y: -200, width: 400, height: 400)

  /// Called several times per second to refresh the readings.
  var onUpdate: (() -> Void)?
  var onTargetChange: (() -> Void)?
  private var sinceUpdate = 0.0

  private var lastUpdateTime: TimeInterval?
  private(set) var positions: [SolarBody: SIMD3<Double>] = [:]
  private var spin: [SolarBody: Double] = [:]

  private let space = SKSpriteNode(color: .black, size: .zero)
  private let stars = SKSpriteNode()
  private let sunGlow = SKSpriteNode()
  private var bodyNodes: [SolarBody: SolarBodyNode] = [:]
  private var lightRings: [LightRing] = []
  let satelliteLayer = SatelliteLayer()
  let webbLayer = WebbLayer()

  private let viewUniform = SKUniform(name: "u_view", vectorFloat4: .zero)
  private let starUniform = SKUniform(name: "u_star", vectorFloat4: .zero)
  private let zoneUniform = SKUniform(name: "u_zone", vectorFloat4: .zero)
  private let pixelsUniform = SKUniform(name: "u_pixels", vectorFloat2: .zero)
  /// Fade the layers in and out instead of switching them.
  private var temperatureAlpha = 1.0
  private var heliopauseAlpha = 0.0

  override init(size: CGSize) {
    super.init(size: size)
    scaleMode = .resizeFill
    backgroundColor = .black

    space.zPosition = -100
    space.shader = SKShader(source: SolarShaders.space,
                            uniforms: [viewUniform, starUniform, zoneUniform, pixelsUniform])
    addChild(space)
    stars.zPosition = -90
    stars.blendMode = .add
    addChild(stars)
    sunGlow.texture = SolarSystemScene.glowTexture
    sunGlow.blendMode = .add
    sunGlow.zPosition = 2
    addChild(sunGlow)

    for body in SolarBody.allCases {
      let node = SolarBodyNode(body: body)
      bodyNodes[body] = node
      addChild(node)
    }
    addChild(satelliteLayer)
    addChild(webbLayer)
    updatePositions()
  }

  required init?(coder aDecoder: NSCoder) { fatalError() }

  // MARK: - Layout

  /// The camera's centre goes to the middle of the area without controls.
  func layout(size: CGSize, clearArea: CGRect) {
    guard size.width > 0, size.height > 0, clearArea.width > 0, clearArea.height > 0 else { return }
    let oldSide = clearSide
    clearSide = min(clearArea.width, clearArea.height)
    self.clearArea = CGRect(x: -clearArea.width / 2, y: -clearArea.height / 2,
                            width: clearArea.width, height: clearArea.height)
    anchorPoint = CGPoint(x: clearArea.midX / size.width, y: 1 - clearArea.midY / size.height)
    let viewport = CGRect(x: -anchorPoint.x * size.width, y: -anchorPoint.y * size.height,
                          width: size.width, height: size.height)
    if viewport.size != camera2D.viewport.size || stars.texture == nil {
      stars.texture = SKTexture(image: SolarSystemScene.starImage(size: size))
      stars.size = size
      // the same section of space stays visible after a rotation
      camera2D.kmPerPoint *= Double(oldSide / clearSide)
    }
    camera2D.viewport = viewport
    let middle = CGPoint(x: viewport.midX, y: viewport.midY)
    stars.position = middle
    space.position = middle
    space.size = size
  }

  // MARK: - Camera

  func show(_ target: Target, animated: Bool) {
    self.target = target
    isFitted = true
    let body = target.body
    followed = body
    let center = positions[body] ?? .zero
    if animated {
      // a difference in height that cannot be seen must not lengthen the flight
      camera2D.moveCenter(toHeight: center.z)
      flight = SolarFlight(to: body, startOffset: camera2D.center - center,
                           startWidth: camera2D.kmPerPoint * Double(clearSide), endWidth: target.width)
    } else {
      flight = nil
      camera2D.center = center
      camera2D.kmPerPoint = target.width / Double(clearSide)
    }
    onTargetChange?()
  }

  func pan(by translation: CGPoint) {
    flight = nil
    followed = nil
    isFitted = false
    camera2D.center -= camera2D.unproject(translation) - camera2D.center
    let limit = 200 * SolarSystem.astronomicalUnit
    let distance = simd_length(camera2D.center)
    if distance > limit { camera2D.center *= limit / distance }
    if target != nil {
      target = nil
      onTargetChange?()
    }
  }

  /// Zooms around a point of the scene, or around the body the camera follows.
  func zoom(by factor: CGFloat, around point: CGPoint) {
    guard factor > 0 else { return }
    flight = nil
    isFitted = false
    let anchor = camera2D.unproject(point)
    let widest = 330 * SolarSystem.astronomicalUnit / Double(clearSide)
    camera2D.kmPerPoint = min(max(camera2D.kmPerPoint / Double(factor), closestZoom), widest)
    if followed == nil {
      camera2D.center += anchor - camera2D.unproject(point)
    }
  }

  /// Tilts the view around the body the camera follows, or around the middle of
  /// the screen.
  func tilt(by angle: Double) {
    if followed == nil {
      // orbits are inclined, so what is in the middle can be far above or below
      // the camera's centre and would leave the screen
      func distance(_ position: SIMD3<Double>) -> CGFloat {
        let point = camera2D.project(position)
        return hypot(point.x, point.y)
      }
      if let nearest = positions.values.min(by: { distance($0) < distance($1) }) {
        camera2D.moveCenter(toHeight: nearest.z)
      }
    }
    camera2D.tilt = min(max(camera2D.tilt + angle, 0), SolarCamera.steepestTilt)
  }

  /// Bodies may fill the screen, but not much more than that.
  private var closestZoom: Double {
    let side = Double(clearSide)
    // moons can be right next to a planet that is a thousand times as large
    if let followed, followed != .sun { return followed.radius / side }
    func distance(_ body: SolarBody) -> CGFloat {
      let point = camera2D.project(positions[body] ?? .zero)
      return hypot(point.x, point.y)
    }
    let near = SolarBody.allCases.filter { distance($0) < max(3 * camera2D.points($0.radius), 30) }
    return (near.min { distance($0) < distance($1) }?.radius ?? 2_000) / side
  }

  /// What a tap at this place means. In the crowd around the sun a tap shows the
  /// inner planets first.
  func target(at point: CGPoint) -> Target? {
    let webb = webbLayer.telescopePoint.map { hypot($0.x - point.x, $0.y - point.y) } ?? .infinity
    var best: (body: SolarBody, distance: CGFloat)?
    for body in SolarBody.allCases {
      guard let node = bodyNodes[body], !node.isHidden, !node.isCovered else { continue }
      let radius = camera2D.points(body.radius)
      // a moon in front of its planet is hit before the large disc
      let least = body.isMoon ? 0 : min(radius, 14)
      let distance = max(hypot(node.position.x - point.x, node.position.y - point.y) - radius, least)
      if distance < 30, distance < best?.distance ?? .infinity { best = (body, distance) }
    }
    if webb < 30, webb < best?.distance ?? .infinity { return .webb }
    guard let best else { return nil }
    let isCrowded = camera2D.points(SolarSystem.astronomicalUnit) < SolarBodyNode.labelDistance
    if isCrowded, [.sun, .mercury, .venus, .earth, .mars].contains(best.body) { return .innerPlanets }
    return .body(best.body)
  }

  /// Whether a moon is behind its planet.
  func isCovered(_ body: SolarBody) -> Bool { bodyNodes[body]?.isCovered == true }

  // MARK: - Time

  /// Why satellites that are switched on cannot be seen right now.
  enum SatelliteObstacle { case tooFast, wrongDate }

  var satelliteObstacle: SatelliteObstacle? {
    if rate.daysPerSecond > SolarTimeRate.hour.daysPerSecond { return .tooFast }
    return abs(SolarSystem.days(of: Date()) - days) < SolarSystem.satelliteDays ? nil : .wrongDate
  }

  func returnToToday() {
    days = SolarSystem.days(of: Date())
    updatePositions()
  }

  override func update(_ currentTime: TimeInterval) {
    let frameTime = min(max(lastUpdateTime.map { currentTime - $0 } ?? 0, 0), 1.0 / 15)
    lastUpdateTime = currentTime
    advance(by: frameTime)
  }

  /// One frame of `dt` real seconds.
  func advance(by dt: Double) {
    let range = SolarSystem.days
    days = min(max(days + dt * rate.daysPerSecond, range.lowerBound), range.upperBound)
    updatePositions()
    // faster than an hour per second the rotation would only flicker
    let turned = dt * min(rate.daysPerSecond, SolarTimeRate.hour.daysPerSecond) * 24
    for body in SolarBody.allCases {
      spin[body] = (spin[body, default: 0] + turned / body.rotationHours * 2 * .pi)
        .truncatingRemainder(dividingBy: 2 * .pi)
    }

    moveCamera(dt: dt)
    draw(dt: dt)

    sinceUpdate += dt
    if sinceUpdate >= 0.1 {
      sinceUpdate = 0
      onUpdate?()
    }
  }

  private func updatePositions() {
    for body in SolarBody.allCases {
      positions[body] = body.position(at: days)
    }
  }

  private func moveCamera(dt: Double) {
    guard let followed, let center = positions[followed] else { return }
    guard var flight else {
      camera2D.center = center
      return
    }
    let view = flight.advance(by: dt)
    camera2D.center = center + view.offset
    camera2D.kmPerPoint = view.width / Double(clearSide)
    self.flight = flight.isFinished ? nil : flight
  }

  // MARK: - Drawing

  private func draw(dt: Double) {
    drawSpace(dt: dt)
    let pixel = 1 / (view?.contentScaleFactor ?? 2)
    for body in SolarBody.allCases {
      guard let node = bodyNodes[body], let position = positions[body] else { continue }
      let origin = body.parent.flatMap { positions[$0] } ?? .zero
      node.update(camera: camera2D, position: position, origin: origin, orbit: body.orbit(at: days),
                  spin: spin[body] ?? 0, pixel: pixel)
    }
    satelliteLayer.update(camera: camera2D, earth: positions[.earth] ?? .zero, days: days,
                          isVisible: satelliteObstacle == nil, clearArea: clearArea, dt: dt)
    webbLayer.update(camera: camera2D, earth: positions[.earth] ?? .zero, days: days,
                     isVisible: showsWebb, clearArea: clearArea, dt: dt)
    hideCrowdedLabels()
    drawSunGlow()
    drawLightRings()
  }

  /// A name only appears where it covers neither another marker nor another name.
  private func hideCrowdedLabels() {
    let nodes = SolarBody.allCases.compactMap { bodyNodes[$0] }
    let webb = webbLayer.markerFrames
    var names: [CGRect] = []
    for node in nodes {
      guard let frame = node.labelFrame else { continue }
      let isCovering = names.contains { $0.intersects(frame) }
        || nodes.contains { $0 !== node && $0.markerFrame?.intersects(frame) == true }
        || webb.contains { $0.intersects(frame) }
      if isCovering { node.hideLabel() } else { names.append(frame) }
    }
    names += webbLayer.placeLabels(avoiding: names + nodes.compactMap(\.markerFrame))
    satelliteLayer.placeLabels(avoiding: names)
  }

  private func drawSpace(dt: Double) {
    let step = dt * 3
    temperatureAlpha += min(max((showsTemperature ? 1 : 0) - temperatureAlpha, -step), step)
    heliopauseAlpha += min(max((showsHeliopause ? 1 : 0) - heliopauseAlpha, -step), step)

    let au = SolarSystem.astronomicalUnit
    let plane = camera2D.visiblePlane
    let width = Double(plane.width) / au
    viewUniform.vectorFloat4Value = SIMD4(Float(plane.midX / au), Float(plane.midY / au),
                                          Float(width), Float(plane.height / au))
    // close to a planet the tint steps back, space around it should look dark
    let closeness = min(max((log10(width) + 3.5) / 2.5, 0), 1)
    starUniform.vectorFloat4Value = SIMD4(Float(luminosity.squareRoot()),
                                          Float(temperatureAlpha * (0.4 + 0.6 * closeness)),
                                          Float(heliopauseAlpha), Float(camera2D.cosine))
    let zone = SolarSystem.habitableZone
    zoneUniform.vectorFloat4Value = SIMD4(Float(zone.lowerBound), Float(zone.upperBound),
                                          Float(SolarSystem.heliopause), 0)
    let scale = view?.contentScaleFactor ?? 2
    pixelsUniform.vectorFloat2Value = SIMD2(Float(camera2D.viewport.width * scale),
                                            Float(camera2D.viewport.height * scale))
  }

  /// Glare that keeps the sun visible while its disc is smaller than a pixel.
  private func drawSunGlow() {
    let disc = camera2D.points(SolarBody.sun.radius)
    sunGlow.position = camera2D.project(.zero)
    let brightness = 1 + 0.16 * CGFloat(log10(luminosity))
    let side = min(max(20 + 5 * camera2D.points(SolarSystem.astronomicalUnit) / 12, 20), 56) * brightness
    sunGlow.size = CGSize(width: side, height: side)
    sunGlow.alpha = 1 - min(max((disc - 3) / 8, 0), 1)
    sunGlow.isHidden = sunGlow.alpha <= 0 || !camera2D.viewport.insetBy(dx: -side, dy: -side).contains(sunGlow.position)
  }

  private func drawLightRings() {
    var used = 0
    if showsLightRings {
      // tilted, more of the plane is in view and the rings move closer together
      let step = SolarScale.lightStep(spacing: 64 * camera2D.kmPerPoint / camera2D.cosine.squareRoot())
      let spacing = step * SolarSystem.speedOfLight
      let plane = camera2D.visiblePlane
      let nearest = hypot(max(plane.minX, 0, -plane.maxX), max(plane.minY, 0, -plane.maxY))
      let farthest = hypot(max(abs(plane.minX), abs(plane.maxX)), max(abs(plane.minY), abs(plane.maxY)))
      let first = max(Int(Double(nearest) / spacing), 1)
      let last = Int(Double(farthest) / spacing)
      // labels run from the sun to the upper left, or towards the camera
      let side = Double(clearSide) * camera2D.kmPerPoint
      var ground = camera2D
      ground.moveCenter(toHeight: 0)
      let direction = simd_normalize(ground.center + SIMD3(-0.34, 0.6, 0) * side)
      if first <= last {
        for index in first...min(last, first + 47) {
          if used == lightRings.count {
            let ring = LightRing()
            lightRings.append(ring)
            addChild(ring)
          }
          lightRings[used].update(camera: camera2D, seconds: Double(index) * step, direction: direction)
          used += 1
        }
      }
    }
    for ring in lightRings[used...] { ring.isHidden = true }
  }

  // MARK: - Textures

  private static let glowTexture: SKTexture = {
    let size = CGSize(width: 128, height: 128)
    return SKTexture(image: UIGraphicsImageRenderer(size: size).image { renderer in
      let colors = [UIColor(red: 1, green: 0.97, blue: 0.85, alpha: 1),
                    UIColor(red: 1, green: 0.86, blue: 0.5, alpha: 0.85),
                    UIColor(red: 1, green: 0.6, blue: 0.2, alpha: 0.22),
                    UIColor(red: 1, green: 0.5, blue: 0.1, alpha: 0)].map(\.cgColor)
      guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
                                      locations: [0, 0.16, 0.42, 1]) else { return }
      let center = CGPoint(x: 64, y: 64)
      renderer.cgContext.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                                            endCenter: center, endRadius: 64, options: [])
    })
  }()

  /// Stars are so far away that they do not move with the camera.
  private static func starImage(size: CGSize) -> UIImage {
    UIGraphicsImageRenderer(size: size).image { renderer in
      for _ in 0..<Int(size.width * size.height / 1_500) {
        let radius = CGFloat.random(in: 0.25...0.7)
        let tint = CGFloat.random(in: 0.8...1)
        UIColor(red: tint, green: 0.92, blue: 1, alpha: .random(in: 0.15...0.65)).setFill()
        renderer.cgContext.fillEllipse(in: CGRect(x: .random(in: 0...size.width), y: .random(in: 0...size.height),
                                                  width: 2 * radius, height: 2 * radius))
      }
    }
  }
}

// MARK: - SolarBodyNode

/// A body in its true size, its orbit and the marker that shows where it is.
@MainActor
final class SolarBodyNode: SKNode {

  /// Radius an orbit needs on screen before its body gets a ring and a name.
  static let labelDistance: CGFloat = 24
  /// The same for moons: there is no crowd as around the sun.
  static let moonDistance: CGFloat = 16

  /// Kilometres around the centre that the name keeps clear of.
  var surroundings = 0.0

  let body: SolarBody
  /// Behind the disc of its planet.
  private(set) var isCovered = false
  private let color: UIColor
  private let pole: SIMD3<Double>?
  private let orbitLine = SKShapeNode()
  /// The part of a moon's orbit that passes in front of the planet.
  private let nearLine = SKShapeNode()
  private let ring = SKShapeNode(circleOfRadius: 8)
  private let dot = SKShapeNode(circleOfRadius: 1.6)
  private let label = SKLabelNode()

  /// Created when the body is large enough to be seen for the first time.
  private lazy var surface = makeSurface()
  private let pixelUniform = SKUniform(name: "u_pixel", float: 0.01)
  private let spinUniform = SKUniform(name: "u_spin", float: 0)
  private let sunUniform = SKUniform(name: "u_sun", vectorFloat3: .zero)
  private let tiltUniform = SKUniform(name: "u_tilt", float: 0)
  private lazy var look = SolarSurface(of: body)

  /// Size of the drawn square in body radii.
  private var extent: Double {
    switch body {
    case .sun: 2.2
    case .saturn: 2.35
    case .titan: 1.3
    default: 1.15
    }
  }

  init(body: SolarBody) {
    self.body = body
    color = body.markerColor
    pole = body.pole
    super.init()
    zPosition = body.isMoon ? 5 : 6

    for line in [orbitLine, nearLine] {
      line.strokeColor = color
      line.lineWidth = 1
      line.alpha = 0.4
    }
    // the orbit is drawn in scene coordinates below all bodies
    orbitLine.zPosition = -10
    ring.strokeColor = color
    ring.lineWidth = 1.2
    ring.fillColor = .clear
    dot.fillColor = color
    dot.lineWidth = 0
    label.attributedText = NSAttributedString(string: body.name, attributes: [
      .font: UIFont.systemFont(ofSize: 12, weight: .semibold),
      .foregroundColor: UIColor.white.withAlphaComponent(0.85),
    ])
    label.verticalAlignmentMode = .top
    label.zPosition = 2
    if body != .sun {
      for node in [orbitLine, nearLine, ring, dot] { addChild(node) }
    }
    addChild(label)
  }

  required init?(coder aDecoder: NSCoder) { fatalError() }

  func update(camera: SolarCamera, position worldPosition: SIMD3<Double>, origin: SIMD3<Double>,
              orbit: SolarOrbit?, spin: Double, pixel: CGFloat) {
    let radius = camera.points(body.radius)
    let orbitRadius = orbit.map { camera.points($0.semiMajorAxis) } ?? .infinity
    // moons only show up once they are clear of their planet
    let nearest = body.isMoon ? SolarBodyNode.moonDistance : SolarBodyNode.labelDistance
    isHidden = body.isMoon && orbitRadius < nearest
    guard !isHidden else { return }
    position = camera.project(worldPosition)
    if body.isMoon, let parent = body.parent {
      // in front of the planet's surface or behind it, and in order among each other
      let place = camera.turned(worldPosition - origin)
      zPosition = (place.z > 0 ? 7.1 : 5.2) + 0.1 * CGFloat(place.z / 5e6)
      isCovered = place.z < 0 && hypot(place.x, place.y) < parent.radius
    }

    if let orbit {
      if let parent = body.parent, body.isMoon, camera.points(parent.radius) > 1 {
        let near = camera.nearPart(of: orbit)
        nearLine.path = camera.path(of: orbit, around: origin, in: near)
        orbitLine.path = camera.path(of: orbit, around: origin, in: near.upperBound...(near.lowerBound + 2 * .pi))
      } else {
        nearLine.path = nil
        orbitLine.path = camera.path(of: orbit, around: origin)
      }
      orbitLine.position = CGPoint(x: -position.x, y: -position.y)
      nearLine.position = orbitLine.position
      // above the surface of the planet, below the moons in front of it
      nearLine.zPosition = 7.05 - zPosition
      // the line would run across the disc
      orbitLine.alpha = 0.4 * (1 - min(max((radius - 20) / 60, 0), 0.75))
      nearLine.alpha = orbitLine.alpha
    }

    let reach = radius * CGFloat(extent) + 40
    let isInView = camera.viewport.insetBy(dx: -reach, dy: -reach).contains(position)
    drawSurface(camera: camera, radius: radius, isInView: isInView, worldPosition: worldPosition,
                pole: pole ?? orbit?.normal ?? SIMD3(0, 0, 1), spin: spin, pixel: pixel)

    let isSeparate = orbitRadius >= nearest
    let marker = 1 - min(max((radius - 2) / 6, 0), 1)
    ring.isHidden = !isInView || !isSeparate || marker <= 0
    ring.alpha = marker * 0.9
    dot.isHidden = !isInView || marker <= 0
    dot.alpha = marker
    // a name without its marker would be a riddle
    let isOnScreen = camera.viewport.insetBy(dx: -radius, dy: -radius).contains(position)
    label.isHidden = !isOnScreen || isCovered || (body == .sun ? camera.points(SolarSystem.astronomicalUnit) < 60 : !isSeparate)
    placeLabel(camera: camera, origin: origin, marker: marker)
  }

  /// Places on screen, nil while not visible.
  var labelFrame: CGRect? {
    isHidden || label.isHidden ? nil : label.frame.offsetBy(dx: position.x, dy: position.y)
  }
  var markerFrame: CGRect? {
    isHidden || ring.isHidden ? nil : CGRect(x: position.x - 9, y: position.y - 9, width: 18, height: 18)
  }
  func hideLabel() { label.isHidden = true }

  /// Markers carry their name on the side facing away from the centre of their
  /// orbit, where it covers no other body. A visible body has it underneath.
  private func placeLabel(camera: SolarCamera, origin: SIMD3<Double>, marker: CGFloat) {
    guard !label.isHidden else { return }
    let size = label.frame.size
    let edge = body == .sun ? max(camera.points(body.radius), 14) : max(camera.points(max(body.extent, surroundings)), 9 * marker)
    let below = -edge - 5
    var y = below
    if body != .sun, position.y > camera.project(origin).y {
      y += (edge + 5 + size.height - below) * marker
    }
    // stays on screen as long as the body does
    let half = size.width / 2 + 6
    let x = min(max(position.x, camera.viewport.minX + half), camera.viewport.maxX - half) - position.x
    label.position = CGPoint(x: x, y: y)
  }

  private func drawSurface(camera: SolarCamera, radius: CGFloat, isInView: Bool, worldPosition: SIMD3<Double>,
                           pole: SIMD3<Double>, spin: Double, pixel: CGFloat) {
    guard isInView, radius > pixel / 2 else {
      if surface.parent != nil { surface.removeFromParent() }
      return
    }
    if surface.parent == nil { addChild(surface) }
    let side = 2 * radius * CGFloat(extent)
    surface.size = CGSize(width: side, height: side)
    pixelUniform.floatValue = Float(min(pixel / radius, 0.5))
    let axis = SolarAxis(pole: camera.turned(pole))
    surface.zRotation = CGFloat(axis.roll)
    tiltUniform.floatValue = Float(axis.tilt)
    // counted from a direction that is fixed in space, not on the screen
    let start = simd_normalize(simd_cross(pole, SIMD3(1, 0, 0)))
    spinUniform.floatValue = Float((spin + axis.angle(of: camera.turned(start))).remainder(dividingBy: 2 * .pi))
    let toSun = simd_length(worldPosition) > 0 ? -simd_normalize(camera.turned(worldPosition)) : .zero
    // the sprite is rotated, the light is not
    let (c, s) = (cos(axis.roll), sin(axis.roll))
    sunUniform.vectorFloat3Value = SIMD3<Float>(SIMD3(toSun.x * c + toSun.y * s, toSun.y * c - toSun.x * s, toSun.z))
  }

  private func makeSurface() -> SKSpriteNode {
    let sprite = SKSpriteNode(color: .white, size: .zero)
    let extentUniform = SKUniform(name: "u_extent", float: Float(extent))
    if let look {
      sprite.shader = SKShader(source: SolarShaders.body, uniforms: [
        extentUniform, pixelUniform, spinUniform, sunUniform, tiltUniform,
        SKUniform(name: "u_dark", vectorFloat3: look.dark),
        SKUniform(name: "u_light", vectorFloat3: look.light),
        SKUniform(name: "u_air", vectorFloat3: look.air),
        SKUniform(name: "u_detail", vectorFloat4: look.detail),
        SKUniform(name: "u_cover", vectorFloat4: look.cover),
      ])
    } else {
      sprite.shader = SKShader(source: SolarShaders.sun, uniforms: [extentUniform, pixelUniform, tiltUniform])
    }
    sprite.zPosition = 1
    return sprite
  }
}

/// How the axis of a body lies on the screen, in the terms of `SolarShaders.body`.
struct SolarAxis {
  /// Rotation in the plane of the screen after which the pole leans straight down.
  let roll: Double
  /// Angle between the pole and the viewer, never exactly 90°: rings seen from
  /// the edge would have no height at all.
  let tilt: Double

  /// - Parameter pole: x and y on the screen, z points at the viewer.
  init(pole: SIMD3<Double>) {
    let side = hypot(pole.x, pole.y)
    roll = side > 1e-9 ? atan2(pole.x, -pole.y) : 0
    let height = abs(pole.z) < 0.01 ? (pole.z < 0 ? -0.01 : 0.01) : pole.z
    tilt = atan2(side, height)
  }

  /// Where a direction points around the axis, as the shader counts it.
  func angle(of v: SIMD3<Double>) -> Double {
    let x = v.x * cos(roll) + v.y * sin(roll), y = v.y * cos(roll) - v.x * sin(roll)
    return atan2(y * cos(tilt) + v.z * sin(tilt), x)
  }
}

extension SolarBody {
  var markerColor: UIColor {
    switch self {
    case .sun:      HUDStyle.sun
    case .mercury:  UIColor(red: 0.74, green: 0.69, blue: 0.64, alpha: 1)
    case .venus:    UIColor(red: 0.97, green: 0.84, blue: 0.56, alpha: 1)
    case .earth:    UIColor(red: 0.42, green: 0.72, blue: 1.00, alpha: 1)
    case .mars:     UIColor(red: 0.96, green: 0.50, blue: 0.32, alpha: 1)
    case .jupiter:  UIColor(red: 0.92, green: 0.74, blue: 0.55, alpha: 1)
    case .saturn:   UIColor(red: 0.94, green: 0.83, blue: 0.58, alpha: 1)
    case .uranus:   UIColor(red: 0.60, green: 0.90, blue: 0.92, alpha: 1)
    case .neptune:  UIColor(red: 0.48, green: 0.68, blue: 1.00, alpha: 1)
    case .io:       UIColor(red: 0.93, green: 0.84, blue: 0.45, alpha: 1)
    case .titan:    UIColor(red: 0.95, green: 0.70, blue: 0.36, alpha: 1)
    case .triton:   UIColor(red: 0.92, green: 0.80, blue: 0.77, alpha: 1)
    default:        UIColor(white: 0.78, alpha: 1)
    }
  }
}

// MARK: - LightRing

/// How far light from the sun gets in a certain time.
@MainActor
private final class LightRing: SKNode {

  private let line = SKShapeNode()
  private let label = SKLabelNode()
  private var seconds = 0.0

  override init() {
    super.init()
    zPosition = -20
    line.strokeColor = UIColor(red: 1, green: 0.93, blue: 0.72, alpha: 1)
    line.lineWidth = 0.7
    line.alpha = 0.38
    addChild(line)
    label.verticalAlignmentMode = .center
    addChild(label)
  }

  required init?(coder aDecoder: NSCoder) { fatalError() }

  func update(camera: SolarCamera, seconds: Double, direction: SIMD3<Double>) {
    isHidden = false
    let radius = seconds * SolarSystem.speedOfLight
    line.path = camera.path(of: .circle(radius: radius), around: .zero)
    label.position = camera.project(direction * radius)
    label.position.y += 8
    guard seconds != self.seconds else { return }
    self.seconds = seconds
    label.attributedText = NSAttributedString(string: SolarFormat.lightTime(seconds), attributes: [
      .font: UIFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium),
      .foregroundColor: UIColor(red: 1, green: 0.93, blue: 0.72, alpha: 0.8),
    ])
  }
}
