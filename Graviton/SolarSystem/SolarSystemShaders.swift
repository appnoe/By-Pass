import SpriteKit

/// Surfaces are computed instead of painted, so they stay sharp however far one
/// zooms in. Colours and structure are modelled on the real bodies, the exact
/// position of continents and craters is not.
enum SolarShaders {

  private static let noise = """
  float bpHash(vec3 p) {
    vec3 q = fract(p * 0.3183099 + vec3(0.71, 0.113, 0.419));
    q *= 17.0;
    return fract(q.x * q.y * q.z * (q.x + q.y + q.z));
  }

  float bpNoise(vec3 x) {
    vec3 i = floor(x);
    vec3 f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(mix(bpHash(i), bpHash(i + vec3(1.0, 0.0, 0.0)), f.x),
                   mix(bpHash(i + vec3(0.0, 1.0, 0.0)), bpHash(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
               mix(mix(bpHash(i + vec3(0.0, 0.0, 1.0)), bpHash(i + vec3(1.0, 0.0, 1.0)), f.x),
                   mix(bpHash(i + vec3(0.0, 1.0, 1.0)), bpHash(i + vec3(1.0, 1.0, 1.0)), f.x), f.y), f.z);
  }

  float bpFbm(vec3 p) {
    return bpNoise(p) * 0.5 + bpNoise(p * 2.03 + 3.1) * 0.25 + bpNoise(p * 4.01 + 7.7) * 0.125
         + bpNoise(p * 8.05 + 1.3) * 0.0625 + bpNoise(p * 16.1 + 5.9) * 0.0625;
  }
  """

  /// Planets and moons.
  static let body = noise + "\n" + """
  // x and y in planet radii, z points at the viewer. The sprite is rotated so
  // that the north pole leans straight down.
  void main() {
    vec2 p = (v_tex_coord - 0.5) * 2.0 * u_extent;
    float r = length(p);
    float edge = u_pixel;
    float disc = 1.0 - smoothstep(1.0 - edge, 1.0 + edge * 0.5, r);
    vec3 n = vec3(p, sqrt(max(1.0 - r * r, 0.0)));

    // into the frame of the planet's own axis: tilt about x, then spin
    float ct = cos(u_tilt);
    float st = sin(u_tilt);
    vec3 q = vec3(n.x, n.y * ct + n.z * st, n.z * ct - n.y * st);
    float cs = cos(u_spin);
    float ss = sin(u_spin);
    q = vec3(q.x * cs + q.y * ss, q.y * cs - q.x * ss, q.z);

    float rough = bpFbm(q * u_detail.x + 11.0);
    float lat = asin(clamp(q.z, -1.0, 1.0)) * u_detail.y + (rough - 0.5) * u_detail.w;
    float bands = smoothstep(0.25, 0.75, bpNoise(vec3(lat * 0.42, 3.0, 8.0)) * 0.7 + bpNoise(vec3(lat * 1.1, 6.0, 1.0)) * 0.3);
    float fine = bpFbm(q * u_detail.x * 3.0 + 4.0);
    float pattern = mix(smoothstep(0.32, 0.68, rough), bands * 0.8 + fine * 0.25, u_detail.z);
    vec3 color = mix(u_dark, u_light, pattern);
    color *= 0.82 + 0.36 * fine;

    // polar cap and clouds
    float cap = smoothstep(u_cover.x, u_cover.x + 0.04, q.z + (rough - 0.5) * 0.16 + (fine - 0.5) * 0.12);
    color = mix(color, vec3(0.93, 0.96, 1.0), cap);
    float cloud = smoothstep(0.5, 0.72, bpFbm(q * 3.2 + vec3(rough * 1.5, 2.0, 9.0)));
    color = mix(color, vec3(1.0), cloud * u_cover.y);

    float light = dot(n, u_sun);
    color *= 0.05 + 1.05 * smoothstep(-0.08, 0.85, light);
    float rim = pow(1.0 - n.z, 3.0) * smoothstep(-0.2, 0.5, light);
    color += u_air * rim * 0.9;
    vec4 result = vec4(color * disc, disc);

    // thin glow of an atmosphere outside the disc
    float halo = exp(-max(r - 1.0, 0.0) * 28.0) * (1.0 - disc) * smoothstep(-0.3, 0.6, dot(p / max(r, 0.001), u_sun.xy));
    result += vec4(u_air * halo * 0.6, 0.0);

    // Saturn's rings: C, B, Cassini division, A
    if (u_cover.z > 0.5) {
      float ry = p.y / ct;
      float d = length(vec2(p.x, ry));
      float c = smoothstep(1.239, 1.25, d) * (1.0 - smoothstep(1.52, 1.53, d)) * 0.25;
      float b = smoothstep(1.52, 1.53, d) * (1.0 - smoothstep(1.945, 1.955, d)) * 0.92;
      float a = smoothstep(2.022, 2.032, d) * (1.0 - smoothstep(2.262, 2.27, d)) * 0.68;
      a *= 1.0 - 0.8 * smoothstep(0.012, 0.004, abs(d - 2.214));
      float grain = 0.74 + 0.3 * bpNoise(vec3(d * 26.0, 1.0, 1.0));
      float opacity = (a + b + c) * grain;
      // the planet's shadow falls on the rings
      vec3 ring = vec3(p, p.y * st / ct);
      float along = dot(ring, u_sun);
      float across = length(ring - along * u_sun);
      float shadow = along < 0.0 ? 1.0 - smoothstep(0.97, 1.03, across) : 0.0;
      vec3 ice = vec3(0.86, 0.78, 0.64) * grain * (1.0 - 0.94 * shadow);
      // seen at an angle, the near half of the rings crosses the disc
      float front = opacity * (1.0 - disc * (1.0 - step(0.0, ring.z)));
      result = vec4(result.rgb * (1.0 - front) + ice * front, max(result.a, front));
    }
    gl_FragColor = result;
  }
  """

  static let sun = noise + "\n" + """
  void main() {
    vec2 p = (v_tex_coord - 0.5) * 2.0 * u_extent;
    float r = length(p);
    float disc = 1.0 - smoothstep(1.0 - u_pixel, 1.0 + u_pixel, r);
    float z = sqrt(max(1.0 - r * r, 0.0));
    float ct = cos(u_tilt);
    float st = sin(u_tilt);
    vec3 n = vec3(p.x, p.y * ct + z * st, z * ct - p.y * st);
    float flow = bpFbm(n * 4.0 + vec3(0.0, 0.0, u_time * 0.03));
    float grain = bpFbm(n * 14.0 + vec3(flow * 2.0, u_time * 0.05, 0.0));
    float heat = 0.55 + 0.75 * (0.6 * grain + 0.4 * flow);
    float limb = 0.42 + 0.58 * pow(z, 0.55);
    vec3 color = mix(vec3(1.0, 0.42, 0.06), vec3(1.0, 0.93, 0.66), clamp((heat - 0.62) * 2.2, 0.0, 1.0));
    // the rim is not only darker but also redder
    color *= vec3(pow(limb, 0.45), pow(limb, 1.1), pow(limb, 1.9)) * 1.15;
    // corona
    float streams = 0.75 + 0.5 * bpFbm(vec3(p / max(r, 0.001) * 2.5, u_time * 0.04));
    float corona = exp(-max(r - 1.0, 0.0) * 3.2 / streams) * 0.75 * (1.0 - smoothstep(u_extent * 0.55, u_extent, r));
    vec3 glow = vec3(1.0, 0.55, 0.16) * corona;
    gl_FragColor = vec4(mix(glow, color, disc), max(disc, corona * 0.6));
  }
  """

  /// Warmth of the sunlight, habitable zone and heliopause.
  static let space = """
  float bpDither(vec2 p) {
    return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715)))) - 0.5;
  }

  // u_view: middle and size of the visible part of the ecliptic in AU, relative
  // to the sun. u_star.w: how much the tilt of the camera foreshortens it
  void main() {
    vec2 p = u_view.xy + (v_tex_coord - 0.5) * u_view.zw;
    float r = max(length(p), 0.00001);
    // distance at which the present sun would give the same warmth
    float s = r / u_star.x;
    float t = log2(s);

    vec3 color = vec3(1.0, 0.90, 0.70);
    color = mix(color, vec3(1.0, 0.58, 0.20), smoothstep(-6.0, -2.4, t));
    color = mix(color, vec3(0.95, 0.40, 0.13), smoothstep(-2.6, -0.7, t));
    color = mix(color, vec3(0.13, 0.42, 0.72), smoothstep(-0.45, 0.75, t));
    color = mix(color, vec3(0.13, 0.30, 0.86), smoothstep(1.5, 4.0, t));

    float glow = mix(0.36, 0.20, smoothstep(-3.0, 1.5, t));
    // right at the sun its corona is the light, not the tint
    glow *= mix(0.12, 1.0, smoothstep(-6.5, -3.2, log2(r)));
    float rim = 1.0 - smoothstep(29.5, 42.0, r);

    // habitable zone, with soft edges
    float zone = smoothstep(u_zone.x * 0.86, u_zone.x * 1.10, s) * (1.0 - smoothstep(u_zone.y * 0.88, u_zone.y * 1.14, s));
    color = mix(color, vec3(0.22, 0.84, 0.46), zone * 0.9);
    vec3 result = color * glow * (1.0 + 0.15 * zone) * rim * rim * u_star.y;

    // heliopause: a shell seen from outside is brightest at its rim, and it is
    // round from every side
    float h = length(vec2(p.x, p.y * u_star.w)) / u_zone.z;
    float width = max(u_view.z / u_zone.z * 0.006, 0.004);
    float inside = 1.0 - smoothstep(1.0 - width, 1.0 + width, h);
    float shell = inside * (0.05 + 0.34 * pow(min(h, 1.0), 14.0)) + 0.30 * exp(-pow((h - 1.0) / (width * 1.5), 2.0));
    result += mix(vec3(0.35, 0.52, 1.0), vec3(0.72, 0.52, 1.0), smoothstep(0.7, 1.0, h)) * shell * u_star.z;

    result += bpDither(v_tex_coord * u_pixels) / 170.0 * step(0.004, result.r + result.g + result.b);
    gl_FragColor = vec4(max(result, vec3(0.0)), 1.0);
  }
  """
}

/// Look of a planet or moon, see `SolarShaders.body`.
struct SolarSurface {
  let dark: SIMD3<Float>
  let light: SIMD3<Float>
  var air = SIMD3<Float>.zero
  /// Size of the structures, number of bands, bands instead of patches (0–1), turbulence.
  let detail: SIMD4<Float>
  /// Edge of the polar cap (above 1: none), cloud cover, rings (1: Saturn), unused.
  var cover = SIMD4<Float>(2, 0, 0, 0)

  init?(of body: SolarBody) {
    switch body {
    case .sun:
      return nil
    case .mercury:
      dark = [0.30, 0.27, 0.25]; light = [0.66, 0.61, 0.56]; detail = [4.5, 0, 0, 0]
    case .venus:
      dark = [0.78, 0.60, 0.34]; light = [0.97, 0.88, 0.66]; air = [0.9, 0.7, 0.35]
      detail = [1.6, 7, 0.75, 7]; cover = [2, 0.12, 0, 0]
    case .earth:
      dark = [0.03, 0.15, 0.38]; light = [0.24, 0.40, 0.16]; air = [0.35, 0.62, 1.0]
      detail = [1.9, 0, 0, 0]; cover = [0.93, 0.75, 0, 0]
    case .mars:
      dark = [0.42, 0.19, 0.10]; light = [0.80, 0.44, 0.24]; air = [0.55, 0.32, 0.20]
      detail = [2.3, 0, 0, 0]; cover = [0.965, 0.04, 0, 0]
    case .jupiter:
      dark = [0.58, 0.38, 0.24]; light = [0.92, 0.84, 0.70]; air = [0.50, 0.42, 0.32]
      detail = [2.6, 26, 0.85, 5]
    case .saturn:
      dark = [0.74, 0.60, 0.38]; light = [0.93, 0.84, 0.62]; air = [0.45, 0.38, 0.25]
      detail = [1.8, 22, 0.92, 1.5]; cover = [2, 0, 1, 0]
    case .uranus:
      dark = [0.55, 0.79, 0.82]; light = [0.70, 0.90, 0.90]; air = [0.40, 0.65, 0.70]
      detail = [1.2, 5, 0.95, 0.8]
    case .neptune:
      dark = [0.40, 0.63, 0.84]; light = [0.60, 0.81, 0.93]; air = [0.32, 0.55, 0.85]
      detail = [1.6, 8, 0.9, 2]; cover = [2, 0.1, 0, 0]
    case .moon:
      dark = [0.30, 0.30, 0.31]; light = [0.70, 0.69, 0.67]; detail = [2.6, 0, 0, 0]
    case .io:
      dark = [0.62, 0.42, 0.12]; light = [0.95, 0.88, 0.48]; detail = [4, 0, 0, 0]
    case .europa:
      dark = [0.62, 0.50, 0.40]; light = [0.94, 0.92, 0.87]; detail = [3, 0, 0, 0]
    case .ganymede:
      dark = [0.36, 0.32, 0.28]; light = [0.72, 0.68, 0.62]; detail = [3.2, 0, 0, 0]
    case .callisto:
      dark = [0.22, 0.19, 0.17]; light = [0.52, 0.47, 0.42]; detail = [6, 0, 0, 0]
    case .phobos:
      dark = [0.24, 0.21, 0.19]; light = [0.50, 0.44, 0.40]; detail = [3, 0, 0, 0]
    case .deimos:
      dark = [0.34, 0.29, 0.25]; light = [0.56, 0.50, 0.44]; detail = [2, 0, 0, 0]
    case .mimas, .tethys:
      dark = [0.55, 0.54, 0.53]; light = [0.86, 0.85, 0.83]; detail = [5, 0, 0, 0]
    case .enceladus:
      dark = [0.78, 0.84, 0.88]; light = [0.97, 0.98, 1.0]; detail = [2.6, 0, 0, 0]
    case .dione, .rhea:
      dark = [0.44, 0.43, 0.42]; light = [0.82, 0.81, 0.79]; detail = [3.4, 0, 0, 0]
    case .titan:
      // nothing but haze can be seen
      dark = [0.78, 0.52, 0.20]; light = [0.88, 0.64, 0.30]; air = [0.55, 0.42, 0.60]
      detail = [0.8, 2, 0.9, 0.4]
    case .iapetus:
      // one half is as dark as coal
      dark = [0.13, 0.10, 0.08]; light = [0.80, 0.76, 0.68]; detail = [0.9, 0, 0, 0]
    case .miranda, .ariel:
      dark = [0.42, 0.42, 0.42]; light = [0.78, 0.77, 0.75]; detail = [3.6, 0, 0, 0]
    case .umbriel:
      dark = [0.22, 0.22, 0.23]; light = [0.42, 0.42, 0.42]; detail = [4, 0, 0, 0]
    case .titania, .oberon:
      dark = [0.36, 0.33, 0.31]; light = [0.66, 0.62, 0.58]; detail = [4, 0, 0, 0]
    case .triton:
      dark = [0.62, 0.55, 0.52]; light = [0.92, 0.84, 0.80]; detail = [2.4, 0, 0, 0]
    }
  }
}
