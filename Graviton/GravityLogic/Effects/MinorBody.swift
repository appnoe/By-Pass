import SpriteKit
import UIKit

/// Debris, asteroids and comets: too light to pull on planets. They are moved by
/// `EffectsEngine` instead of the SpriteKit physics, which keeps hundreds of
/// them cheap and makes them easy to run backwards.
final class MinorBody: SKSpriteNode {

  enum Kind {
    case fragment, asteroid, comet
  }

  let kind: Kind
  var velocity: CGVector
  var age: CGFloat = 0
  var portalCooldown: CGFloat = 0
  let lifetime: CGFloat
  private var ionTail: SKEmitterNode?
  private var dustTail: SKEmitterNode?

  private init(kind: Kind, texture: SKTexture, size: CGSize, position: CGPoint, velocity: CGVector, lifetime: CGFloat) {
    self.kind = kind
    self.velocity = velocity
    self.lifetime = lifetime
    super.init(texture: texture, color: .clear, size: size)
    self.position = position
    zPosition = 19
  }

  required init?(coder aDecoder: NSCoder) { fatalError() }

  static func fragment(of type: PlanetType, position: CGPoint, velocity: CGVector, lifetime: CGFloat) -> MinorBody {
    let side = CGFloat.random(in: 6...12)
    let node = MinorBody(kind: .fragment, texture: ChunkTextures.random(for: type),
                         size: CGSize(width: side, height: side),
                         position: position, velocity: velocity, lifetime: lifetime)
    if type == .lava { node.blendMode = .add }
    node.spin()
    return node
  }

  static func asteroid(position: CGPoint, velocity: CGVector) -> MinorBody {
    let side = CGFloat.random(in: 5...11)
    let node = MinorBody(kind: .asteroid, texture: ChunkTextures.random(for: .rocky),
                         size: CGSize(width: side, height: side),
                         position: position, velocity: velocity, lifetime: 25)
    node.spin()
    return node
  }

  static func comet(position: CGPoint, velocity: CGVector) -> MinorBody {
    let node = MinorBody(kind: .comet, texture: ChunkTextures.glow,
                         size: CGSize(width: 20, height: 20),
                         position: position, velocity: velocity, lifetime: 120)
    node.blendMode = .add
    let ion = makeTail(color: UIColor(red: 0.45, green: 0.75, blue: 1, alpha: 1), spread: 0.06)
    let dust = makeTail(color: UIColor(red: 1, green: 0.92, blue: 0.75, alpha: 1), spread: 0.35)
    node.addChild(ion)
    node.addChild(dust)
    node.ionTail = ion
    node.dustTail = dust
    return node
  }

  private func spin() {
    zRotation = .random(in: 0...(2 * .pi))
    run(.repeatForever(.rotate(byAngle: Bool.random() ? 2 * .pi : -2 * .pi, duration: .random(in: 0.8...3))))
  }

  private static func makeTail(color: UIColor, spread: CGFloat) -> SKEmitterNode {
    let tail = SKEmitterNode()
    tail.particleTexture = ChunkTextures.glow
    tail.particleSize = CGSize(width: 9, height: 9)
    tail.particleColor = color
    tail.particleColorBlendFactor = 1
    tail.particleBlendMode = .add
    tail.particleAlpha = 0.5
    tail.particleSpeed = 130
    tail.particleSpeedRange = 50
    tail.particleScaleSpeed = -0.35
    tail.emissionAngleRange = spread
    tail.particleBirthRate = 0
    tail.zPosition = -1
    return tail
  }

  /// Fades old bodies out and turns comet tails away from the nearest sun.
  func updateAppearance(nearestSun: CGPoint?) {
    alpha = min(max((lifetime - age) / 1.5, 0), 1)
    guard kind == .comet, let sun = nearestSun else { return }
    let dx = position.x - sun.x
    let dy = position.y - sun.y
    let closeness = min(180 / max(hypot(dx, dy), 60), 2)
    for tail in [ionTail, dustTail].compactMap({ $0 }) {
      tail.emissionAngle = atan2(dy, dx)
      tail.particleBirthRate = 60 + 90 * closeness
      let lifetime = 0.35 + 0.75 * closeness
      tail.particleLifetime = lifetime
      tail.particleAlphaSpeed = -0.5 / lifetime
    }
  }
}

/// Small irregular pieces, drawn once per planet type and then shared.
@MainActor
enum ChunkTextures {
  private static var cache: [PlanetType: [SKTexture]] = [:]

  static let glow: SKTexture = {
    let size = CGSize(width: 32, height: 32)
    let image = UIGraphicsImageRenderer(size: size).image { context in
      let colors = [UIColor.white.cgColor, UIColor.white.withAlphaComponent(0.35).cgColor,
                    UIColor.white.withAlphaComponent(0).cgColor]
      let gradient = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: [0, 0.35, 1])!
      let center = CGPoint(x: 16, y: 16)
      context.cgContext.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                                           endCenter: center, endRadius: 16, options: [])
    }
    return SKTexture(image: image)
  }()

  /// Light cone from the left edge, fading out to the right.
  static let beam: SKTexture = {
    let size = CGSize(width: 190, height: 32)
    let image = UIGraphicsImageRenderer(size: size).image { context in
      let path = UIBezierPath()
      path.move(to: CGPoint(x: 0, y: 16))
      path.addLine(to: CGPoint(x: 190, y: 0))
      path.addLine(to: CGPoint(x: 190, y: 32))
      path.close()
      path.addClip()
      let colors = [UIColor.white.cgColor, UIColor.white.withAlphaComponent(0).cgColor]
      let gradient = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: [0, 1])!
      context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 190, y: 0), options: [])
    }
    return SKTexture(image: image)
  }()

  static func random(for type: PlanetType) -> SKTexture {
    if let textures = cache[type] { return textures.randomElement()! }
    let textures = (0..<4).map { _ in draw(type) }
    cache[type] = textures
    return textures.randomElement()!
  }

  private static func draw(_ type: PlanetType) -> SKTexture {
    let (fill, edge): (UIColor, UIColor) = switch type {
    case .rocky: (UIColor(red: 0.50, green: 0.44, blue: 0.37, alpha: 1), UIColor(white: 0.75, alpha: 1))
    case .lava:  (UIColor(red: 1.00, green: 0.42, blue: 0.05, alpha: 1), UIColor(red: 1, green: 0.85, blue: 0.4, alpha: 1))
    case .gas:   (UIColor(red: 0.92, green: 0.70, blue: 0.42, alpha: 0.8), UIColor(red: 1, green: 0.9, blue: 0.7, alpha: 0.6))
    case .ocean: (UIColor(red: 0.18, green: 0.48, blue: 0.78, alpha: 1), UIColor(red: 0.6, green: 0.85, blue: 1, alpha: 1))
    case .icy:   (UIColor(red: 0.80, green: 0.93, blue: 1.00, alpha: 0.9), .white)
    }
    // ice breaks into long splinters, everything else into lumps
    let corners = type == .icy ? 3 : 7
    let flatness: CGFloat = type == .icy ? 0.4 : 0.85
    let size = CGSize(width: 24, height: 24)
    let image = UIGraphicsImageRenderer(size: size).image { _ in
      let path = UIBezierPath()
      for corner in 0..<corners {
        let angle = CGFloat(corner) / CGFloat(corners) * 2 * .pi
        let radius = CGFloat.random(in: 6.5...11)
        let point = CGPoint(x: 12 + cos(angle) * radius, y: 12 + sin(angle) * radius * flatness)
        corner == 0 ? path.move(to: point) : path.addLine(to: point)
      }
      path.close()
      fill.setFill()
      path.fill()
      edge.setStroke()
      path.lineWidth = 1.5
      path.stroke()
    }
    return SKTexture(image: image)
  }
}
