import SpriteKit
import UIKit

// MARK: - Black hole

/// Horizon, glowing disc and bent starlight. The shader draws its own stars
/// and looks them up at the position their light really comes from
/// (β = θ − θE²/θ), which produces the arcs around the hole.
final class BlackHoleNode: SKSpriteNode {
  init() {
    super.init(texture: nil, color: .black, size: CGSize(width: 300, height: 300))
    shader = SKShader(source: BlackHoleNode.source)
    zPosition = 10
  }

  required init?(coder aDecoder: NSCoder) { fatalError() }

  private static let source = """
  float bpHash(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
  }

  float bpStars(vec2 p) {
    vec2 cell = floor(p);
    vec2 offset = vec2(17.0, 17.0);
    float seed = bpHash(cell);
    vec2 spot = vec2(bpHash(cell + offset), bpHash(cell + offset * 2.0)) * 0.6 + 0.2;
    float d = length(fract(p) - spot);
    return step(0.6, seed) * (1.0 - smoothstep(0.0, 0.13, d)) * seed;
  }

  void main() {
    vec2 p = (v_tex_coord - 0.5) * 2.0;
    float r = max(length(p), 0.001);
    vec2 dir = p / r;

    // starlight, bent around the mass
    float beta = r - 0.1 / r;
    vec2 source = dir * beta * 13.0 + vec2(u_time * 0.05, 40.0);
    float light = bpStars(source);
    float ring = exp(-pow((r - 0.316) / 0.05, 2.0)) * 0.16;
    vec3 color = vec3(0.85, 0.92, 1.0) * (light + ring);

    // horizon
    float outside = smoothstep(0.125, 0.14, r);
    color *= outside;

    // light of the far side of the disc, bent over the horizon
    float photon = exp(-pow((r - 0.155) / 0.02, 2.0));
    color += vec3(1.0, 0.72, 0.38) * photon * 0.9;

    // tilted accretion disc, brighter on the side that moves towards us
    vec2 q = vec2(p.x, p.y * 3.6);
    float rd = length(q);
    float angle = atan(q.y, q.x);
    float swirl = 0.75 + 0.25 * sin(angle * 3.0 + rd * 26.0 - u_time * 3.5);
    float band = smoothstep(0.17, 0.24, rd) * (1.0 - smoothstep(0.34, 0.62, rd));
    float doppler = 1.0 - 0.55 * q.x / max(rd, 0.001);
    float hidden = p.y > 0.0 ? outside : 1.0;
    float disc = band * swirl * doppler * hidden;
    color += mix(vec3(1.0, 0.38, 0.08), vec3(1.0, 0.9, 0.7), clamp(1.3 - rd * 2.6, 0.0, 1.0)) * disc;

    float edge = 1.0 - smoothstep(0.6, 0.98, r);
    float cover = 1.0 - smoothstep(0.3, 0.75, r);
    color = clamp(color * edge, 0.0, 1.0);
    float alpha = clamp(max(cover, max(color.r, max(color.g, color.b))), 0.0, 1.0);
    gl_FragColor = vec4(color, alpha);
  }
  """
}

// MARK: - Neutron star

final class NeutronStarNode: SKNode {
  override init() {
    super.init()
    zPosition = 10
    let blue = UIColor(red: 0.55, green: 0.75, blue: 1, alpha: 1)

    let glow = SKSpriteNode(texture: ChunkTextures.glow, size: CGSize(width: 90, height: 90))
    glow.color = blue
    glow.colorBlendFactor = 1
    glow.blendMode = .add
    glow.run(.repeatForever(.sequence([.scale(to: 1.25, duration: 0.25), .scale(to: 1, duration: 0.25)])))
    addChild(glow)

    let core = SKShapeNode(circleOfRadius: 7)
    core.fillColor = .white
    core.strokeColor = blue
    core.lineWidth = 2
    addChild(core)

    let beams = SKNode()
    for direction: CGFloat in [1, -1] {
      let path = CGMutablePath()
      path.move(to: .zero)
      path.addLine(to: CGPoint(x: direction * 190, y: 16))
      path.addLine(to: CGPoint(x: direction * 190, y: -16))
      path.closeSubpath()
      let beam = SKShapeNode(path: path)
      beam.fillColor = blue.withAlphaComponent(0.22)
      beam.lineWidth = 0
      beam.blendMode = .add
      beam.zPosition = -1
      beams.addChild(beam)
    }
    beams.run(.repeatForever(.rotate(byAngle: 2 * .pi, duration: 1.4)))
    addChild(beams)
  }

  required init?(coder aDecoder: NSCoder) { fatalError() }
}

// MARK: - Portal

final class PortalNode: SKNode {
  static let radius: CGFloat = 24

  init(color: UIColor) {
    super.init()
    zPosition = 15

    let glow = SKSpriteNode(texture: ChunkTextures.glow, size: CGSize(width: 110, height: 110))
    glow.color = color
    glow.colorBlendFactor = 1
    glow.alpha = 0.7
    glow.blendMode = .add
    addChild(glow)

    let hole = SKShapeNode(circleOfRadius: PortalNode.radius)
    hole.fillColor = .black
    hole.strokeColor = color
    hole.lineWidth = 3
    hole.glowWidth = 2
    hole.zPosition = 1
    addChild(hole)

    // spiral arms that seem to run into the centre
    let path = CGMutablePath()
    for arm in 0..<3 {
      let start = CGFloat(arm) / 3 * 2 * .pi
      for step in 0...16 {
        let progress = CGFloat(step) / 16
        let radius = (1 - progress) * (PortalNode.radius - 2)
        let angle = start + progress * 3.5
        let point = CGPoint(x: cos(angle) * radius, y: sin(angle) * radius)
        step == 0 ? path.move(to: point) : path.addLine(to: point)
      }
    }
    let spiral = SKShapeNode(path: path)
    spiral.strokeColor = color.withAlphaComponent(0.8)
    spiral.lineWidth = 2
    spiral.zPosition = 2
    spiral.run(.repeatForever(.rotate(byAngle: 2 * .pi, duration: 2.5)))
    addChild(spiral)
  }

  required init?(coder aDecoder: NSCoder) { fatalError() }
}

// MARK: - Rings

/// Pulsing rings that run outwards (repelling sun) or inwards (finger gravity).
final class PulseNode: SKNode {
  init(color: UIColor, radius: CGFloat, inwards: Bool) {
    super.init()
    zPosition = 9
    for index in 0..<3 {
      let ring = SKShapeNode(circleOfRadius: radius)
      ring.strokeColor = color
      ring.lineWidth = 2
      ring.blendMode = .add
      let from: CGFloat = inwards ? 1 : 0.2
      let to: CGFloat = inwards ? 0.1 : 1
      ring.setScale(from)
      ring.alpha = 0
      let pulse = SKAction.sequence([
        .group([.scale(to: from, duration: 0), .fadeAlpha(to: 0.7, duration: 0)]),
        .group([.scale(to: to, duration: 1.5), .fadeOut(withDuration: 1.5)]),
      ])
      ring.run(.sequence([.wait(forDuration: Double(index) * 0.5), .repeatForever(pulse)]))
      addChild(ring)
    }
  }

  required init?(coder aDecoder: NSCoder) { fatalError() }
}

// MARK: - Spacetime grid

final class SpacetimeGridNode: SKShapeNode {
  private static let spacing: CGFloat = 60
  private static let step: CGFloat = 30
  private static let columns = 12  // lines on each side of the centre
  private static let rows = 16

  override init() {
    super.init()
    strokeColor = UIColor(red: 0.4, green: 0.6, blue: 1, alpha: 0.38)
    lineWidth = 1
    // above the disc that hides stars behind a sun, below everything else
    zPosition = -79
  }

  required init?(coder aDecoder: NSCoder) { fatalError() }

  func update(masses: [(position: CGPoint, weight: CGFloat)], waves: [EffectsEngine.Wave]) {
    let width = CGFloat(SpacetimeGridNode.columns) * SpacetimeGridNode.spacing
    let height = CGFloat(SpacetimeGridNode.rows) * SpacetimeGridNode.spacing
    let step = SpacetimeGridNode.step

    func displaced(_ point: CGPoint) -> CGPoint {
      var offset = EffectMath.gridOffset(at: point, masses: masses)
      for wave in waves where wave.radius > 0 {
        let dx = point.x - wave.center.x
        let dy = point.y - wave.center.y
        let r = max(hypot(dx, dy), 1)
        let distance = (r - wave.radius) / 28
        guard abs(distance) < 3 else { continue }
        let push = 16 * exp(-distance * distance) * wave.fade
        offset.dx += dx / r * push
        offset.dy += dy / r * push
      }
      return CGPoint(x: point.x + offset.dx, y: point.y + offset.dy)
    }

    let path = CGMutablePath()
    for x in stride(from: -width, through: width, by: SpacetimeGridNode.spacing) {
      path.addLines(between: stride(from: -height, through: height, by: step).map { displaced(CGPoint(x: x, y: $0)) })
    }
    for y in stride(from: -height, through: height, by: SpacetimeGridNode.spacing) {
      path.addLines(between: stride(from: -width, through: width, by: step).map { displaced(CGPoint(x: $0, y: y)) })
    }
    self.path = path
  }
}
