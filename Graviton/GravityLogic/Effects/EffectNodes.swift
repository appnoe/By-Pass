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
      let beam = SKSpriteNode(texture: ChunkTextures.beam)
      beam.anchorPoint = CGPoint(x: 0, y: 0.5)
      beam.xScale = direction
      beam.color = blue
      beam.colorBlendFactor = 1
      beam.alpha = 0.55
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

// MARK: - Gravitational waves

/// Bends the finished picture, so that gravitational waves move everything in
/// space: stars, orbits, planets and the grid.
///
/// A wave stretches space along one axis and squeezes it along the other. At
/// the angle φ that displaces a point by (cos(2a − φ), sin(2a − φ)), where a is
/// the axis of the wave. All gravitational waves start at the centre of the scene.
@MainActor
final class SpacetimeWarp {
  /// Four waves per vector.
  static let maxWaves = 16
  private static let groups = maxWaves / 4
  /// SpriteKit draws at most 4096 scene points into the texture and leaves the
  /// rest of the screen black. Zoomed out that far, the waves fade before.
  private static let fadeHeights: ClosedRange<CGFloat> = 3_000...3_900

  private let size = SKUniform(name: "u_size", vectorFloat2: .zero)
  private let pixels = SKUniform(name: "u_pixels", vectorFloat2: .zero)
  private let radii = (0..<groups).map { SKUniform(name: "u_radius\($0)", vectorFloat4: .zero) }
  private let cosines = (0..<groups).map { SKUniform(name: "u_cos\($0)", vectorFloat4: .zero) }
  private let sines = (0..<groups).map { SKUniform(name: "u_sin\($0)", vectorFloat4: .zero) }
  private lazy var shader = SKShader(source: SpacetimeWarp.source,
                                     uniforms: [size, pixels] + radii + cosines + sines)

  func update(scene: SKScene, waves: [EffectsEngine.Wave]) {
    let visible = waves.filter { $0.isGravitational && $0.radius > -2 * EffectMath.waveWidth }
      .suffix(SpacetimeWarp.maxWaves)
    let fade = SpacetimeWarp.strength(sceneHeight: scene.size.height)
    guard let view = scene.view, fade > 0, !visible.isEmpty else {
      // drawing the scene into a texture first costs time, so only do it for waves
      if scene.shouldEnableEffects { scene.shouldEnableEffects = false }
      return
    }

    let strength = fade * EffectMath.waveAmplitude * (UIAccessibility.isReduceMotionEnabled ? 0.3 : 1)
    var values = Array(repeating: (radius: SIMD4<Float>.zero, cos: SIMD4<Float>.zero, sin: SIMD4<Float>.zero),
                       count: SpacetimeWarp.groups)
    for (index, wave) in visible.enumerated() {
      let amplitude = strength * wave.fade.squareRoot()
      values[index / 4].radius[index % 4] = Float(wave.radius)
      values[index / 4].cos[index % 4] = Float(amplitude * cos(2 * wave.axis))
      values[index / 4].sin[index % 4] = Float(amplitude * sin(2 * wave.axis))
    }
    for (group, value) in values.enumerated() {
      radii[group].vectorFloat4Value = value.radius
      cosines[group].vectorFloat4Value = value.cos
      sines[group].vectorFloat4Value = value.sin
    }
    size.vectorFloat2Value = SIMD2(Float(scene.size.width), Float(scene.size.height))
    let scale = view.contentScaleFactor * max(view.bounds.width / scene.size.width, view.bounds.height / scene.size.height)
    pixels.vectorFloat2Value = SIMD2(Float(scene.size.width * scale), Float(scene.size.height * scale))

    if scene.shader !== shader { scene.shader = shader }
    if !scene.shouldEnableEffects { scene.shouldEnableEffects = true }
  }

  /// 1 at normal zoom, 0 where the scene no longer fits into the texture.
  static func strength(sceneHeight: CGFloat) -> CGFloat {
    let range = fadeHeights
    return min(max((range.upperBound - sceneHeight) / (range.upperBound - range.lowerBound), 0), 1)
  }

  private static let source: String = {
    let sum = (0..<groups).map { group in
      """
          d = (vec4(r) - u_radius\(group)) / \(Double(EffectMath.waveWidth));
          d = d * d;
          profile = (vec4(1.0) - 2.0 * d) * exp(-d);
          wave += vec2(dot(profile, u_cos\(group)), dot(profile, u_sin\(group)));
      """
    }.joined(separator: "\n")
    return """
    void main() {
      // the texture holds the whole scene, also the part that .aspectFill cuts off
      // SpriteKit keeps the largest texture it needed so far. After zooming in the
      // scene fills only a part of it, which the step from pixel to pixel reveals.
      vec2 used = fwidth(v_tex_coord) * u_pixels;
      vec2 p = (v_tex_coord / used - 0.5) * u_size;
      float r = max(length(p), 0.001);
      vec2 dir = p / r;
      vec2 wave = vec2(0.0);
      vec4 d;
      vec4 profile;
    \(sum)
      // the suns themselves keep their shape
      wave *= smoothstep(110.0, 280.0, r);
      vec2 offset = vec2(wave.x * dir.x + wave.y * dir.y, wave.y * dir.x - wave.x * dir.y);
      // calm at the edges of the scene, where there is nothing to look up
      vec2 margin = u_size * 0.5 - abs(p);
      offset *= smoothstep(0.0, 120.0, min(margin.x, margin.y));
      vec2 source = (p - offset) / u_size + 0.5;
      source = clamp(source, 0.0, 1.0);
      gl_FragColor = vec4(texture2D(u_texture, source * used).rgb, 1.0);
    }
    """
  }()
}

// MARK: - Spacetime grid

final class SpacetimeGridNode: SKShapeNode {
  private static let spacing: CGFloat = 60
  private static let step: CGFloat = 30
  private static let columns = 12  // lines on each side of the centre
  private static let rows = 16

  override init() {
    super.init()
    strokeColor = UIColor(red: 0.4, green: 0.6, blue: 1, alpha: 0.5)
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
      // gravitational waves already bend the whole picture, see `SpacetimeWarp`
      for wave in waves where wave.radius > 0 && !wave.isGravitational {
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
