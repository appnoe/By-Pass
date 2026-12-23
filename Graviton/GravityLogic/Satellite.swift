//  Created by Dominik Hauser on 27.12.21.
//  Copyright © 2021 dasdom. All rights reserved.
//

import SpriteKit

public enum Direction {
  case random
  case clockWise
  case counterClockWise
}

public class Satellite: SKShapeNode {

  static let normalRadius: CGFloat = 8
  static let normalMass: CGFloat = 10

  public private(set) var radius = Satellite.normalRadius
  private(set) var mass = Satellite.normalMass
  /// Speed in the last frame before a collision changed it.
  var velocityBeforeContact = CGVector.zero
  var portalCooldown: CGFloat = 0
  var colorRatio: CGFloat = 0
  private(set) var planetType: PlanetType = .rocky
  private var spriteNode: SKSpriteNode?
  /// Holds the sprite, so that it can be stretched while it keeps spinning.
  private let spriteHolder = SKNode()

  var texture: SKTexture? { spriteNode?.texture }

  class func random(amount: Int = 5, sceneSize: CGSize, direction: Direction) -> [Satellite] {
    var satellites: [Satellite] = []
    let clockWise: Bool
    switch direction {
      case .random:
        clockWise = Bool.random()
      case .clockWise:
        clockWise = true
      case .counterClockWise:
        clockWise = false
    }
    for _ in 0..<amount {
      let maxValue = sceneSize.width/2 - 10
      var randomX = CGFloat.random(in: 50..<maxValue)
      let randomYVelocity = CGFloat.random(in: 50..<180)
      if clockWise {
        randomX *= -1
      }
      let position = CGPoint(x: randomX, y: 0)

      let satellite = Satellite(position: position)
      let randomXVelocity = CGFloat.random(in: -40...40)
      let length = sqrt(pow(randomXVelocity, 2) + pow(randomYVelocity, 2))
      satellite.colorRatio = min(length/150, 0.9)
      satellite.updateColor()
      let velocity = CGVector(dx: randomXVelocity, dy: randomYVelocity)
      satellite.addPhysicsBody(with: velocity)

      satellites.append(satellite)
    }
    return satellites
  }

  init(position: CGPoint) {
    super.init()

    // Invisible shape centred on the node, like the physics body (transparent, no stroke)
    path = CGPath(ellipseIn: .init(x: -radius, y: -radius, width: radius * 2, height: radius * 2), transform: nil)
    lineWidth = 0
    fillColor = .clear

    self.position = position
    zPosition = 20
    addChild(spriteHolder)

    // Pick a random planet type and build the textured sprite
    planetType = PlanetType.random()
    applyPlanetTexture()
  }

  required init?(coder aDecoder: NSCoder) {
    super.init(coder: aDecoder)
  }

  private func applyPlanetTexture() {
    spriteNode?.removeFromParent()
    let baseColor: UIColor
    switch planetType {
    case .rocky: baseColor = UIColor(red: 0.55, green: 0.50, blue: 0.42, alpha: 1)
    case .lava:  baseColor = UIColor(red: 0.55, green: 0.10, blue: 0.02, alpha: 1)
    case .gas:   baseColor = UIColor(red: 0.90, green: 0.68, blue: 0.38, alpha: 1)
    case .ocean: baseColor = UIColor(red: 0.10, green: 0.42, blue: 0.72, alpha: 1)
    case .icy:   baseColor = UIColor(white: 0.88, alpha: 1)
    }
    let texture = NodeFactory.planetTexture(type: planetType, radius: radius, baseColor: baseColor)
    let sprite = SKSpriteNode(texture: texture, size: CGSize(width: radius * 2, height: radius * 2))
    sprite.position = .zero
    sprite.zPosition = 1
    spriteHolder.addChild(sprite)
    spriteNode = sprite

    // Slow self-rotation for all planet types
    sprite.run(SKAction.repeatForever(SKAction.rotate(byAngle: -.pi * 2, duration: Double.random(in: 12...28))))
  }

  func addColor(forInput input: CGPoint) {
    let length = sqrt(pow(input.x - position.x, 2) + pow(input.y - position.y, 2))
    colorRatio = min(length/150, 0.9)
    updateColor()
  }

  func updateColor() {
    // Tint the planet sprite according to the launch speed
    spriteNode?.color = UIColor(hue: colorRatio, saturation: 0.55, brightness: 1.0, alpha: 1)
    spriteNode?.colorBlendFactor = 0.25
    let trailColor = UIColor(hue: colorRatio, saturation: 0.8, brightness: 1.0, alpha: 1)
    let emitters = children.compactMap({ $0 as? SKEmitterNode })
    for emitter in emitters {
      emitter.particleColor = trailColor
    }
  }

  func addPhysicsBody(with velocity: CGVector) {
    velocityBeforeContact = velocity
    self.physicsBody = SKPhysicsBody(circleOfRadius: radius)
    physicsBody?.friction = 0
    physicsBody?.linearDamping = 0
    physicsBody?.angularDamping = 0
    physicsBody?.categoryBitMask = PhysicsCategory.satellite
    physicsBody?.contactTestBitMask = PhysicsCategory.center | PhysicsCategory.satellite
    physicsBody?.velocity = velocity
    physicsBody?.mass = mass
  }

  /// Changes the mass; the radius follows at constant density.
  func setMass(_ newMass: CGFloat) {
    mass = newMass
    radius = Satellite.normalRadius * pow(newMass / Satellite.normalMass, 1 / 3)
    path = CGPath(ellipseIn: .init(x: -radius, y: -radius, width: radius * 2, height: radius * 2), transform: nil)
    spriteNode?.size = CGSize(width: radius * 2, height: radius * 2)
    if let velocity = physicsBody?.velocity {
      addPhysicsBody(with: velocity)
    }
  }

  /// Stretches the drawn planet (not its physics body) along `angle`.
  func stretch(_ factor: CGFloat, towards angle: CGFloat) {
    spriteHolder.xScale = factor
    spriteHolder.yScale = 1 / factor.squareRoot()
    spriteHolder.zRotation = factor == 1 ? 0 : angle - zRotation
  }

  /// Grows from a point to full size, e.g. at the exit of a wormhole.
  func popOut() {
    guard let spriteNode else { return }
    spriteNode.setScale(0.1)
    spriteNode.run(.scale(to: 1, duration: 0.3))
  }

  func addEmitter(emitterBox: SKEmitterNode?) {

    guard let emitterCopy = emitterBox?.copy() as? SKEmitterNode else {
      return
    }

    // Center the emitter on the planet sprite
    emitterCopy.position = .zero

    // Use the current tint color from the sprite, falling back to a visible default
    let trailColor: UIColor
    if let sprite = spriteNode, sprite.colorBlendFactor > 0 {
      trailColor = sprite.color
    } else {
      trailColor = UIColor(hue: colorRatio, saturation: 0.8, brightness: 1.0, alpha: 1)
    }
    emitterCopy.particleColor = trailColor
    addChild(emitterCopy)
  }
}
