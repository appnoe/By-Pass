import Foundation
import simd

/// Sun, planets, all moons that are large enough to be round, and the two of
/// Mars, with their true sizes and orbits.
/// Lengths are kilometres, times are days since J2000 (1 January 2000, 12:00).
enum SolarBody: String, CaseIterable, Sendable {
  case sun
  case mercury, venus, earth, mars, jupiter, saturn, uranus, neptune
  case moon
  case phobos, deimos
  case io, europa, ganymede, callisto
  case mimas, enceladus, tethys, dione, rhea, titan, iapetus
  case miranda, ariel, umbriel, titania, oberon
  case triton

  static let planets: [SolarBody] = [.mercury, .venus, .earth, .mars, .jupiter, .saturn, .uranus, .neptune]

  /// The body this one revolves around.
  var parent: SolarBody? {
    switch self {
    case .sun: nil
    case .moon: .earth
    case .phobos, .deimos: .mars
    case .io, .europa, .ganymede, .callisto: .jupiter
    case .mimas, .enceladus, .tethys, .dione, .rhea, .titan, .iapetus: .saturn
    case .miranda, .ariel, .umbriel, .titania, .oberon: .uranus
    case .triton: .neptune
    default: .sun
    }
  }

  /// From the innermost to the outermost, empty for moons and the sun.
  var moons: [SolarBody] { self == .sun ? [] : SolarBody.allCases.filter { $0.parent == self } }

  /// The planet a moon belongs to, or the body itself.
  var center: SolarBody { isMoon ? parent ?? self : self }

  var isMoon: Bool { parent != nil && parent != .sun }

  var name: String {
    switch self {
    case .sun:      String(localized: "Sun")
    case .mercury:  String(localized: "Mercury")
    case .venus:    String(localized: "Venus")
    case .earth:    String(localized: "Earth")
    case .mars:     String(localized: "Mars")
    case .jupiter:  String(localized: "Jupiter")
    case .saturn:   String(localized: "Saturn")
    case .uranus:   String(localized: "Uranus")
    case .neptune:  String(localized: "Neptune")
    case .moon:     String(localized: "Moon")
    case .io:       String(localized: "Io")
    case .europa:   String(localized: "Europa")
    case .ganymede: String(localized: "Ganymede")
    case .callisto: String(localized: "Callisto")
    // the same in every language of the app
    default:        rawValue.capitalized
    }
  }

  /// Equatorial radius of the sun and the planets, mean radius of the moons.
  var radius: Double {
    switch self {
    case .sun:      695_700
    case .mercury:  2_440.5
    case .venus:    6_051.8
    case .earth:    6_378.1
    case .mars:     3_396.2
    case .jupiter:  71_492
    case .saturn:   60_268
    case .uranus:   25_559
    case .neptune:  24_764
    case .moon:     1_738.1
    case .phobos:   11.1
    case .deimos:   6.2
    case .io:       1_821.6
    case .europa:   1_560.8
    case .ganymede: 2_631.2
    case .callisto: 2_410.3
    case .mimas:    198.2
    case .enceladus: 252.1
    case .tethys:   531.1
    case .dione:    561.4
    case .rhea:     763.5
    case .titan:    2_574.8
    case .iapetus:  734.3
    case .miranda:  235.8
    case .ariel:    578.9
    case .umbriel:  584.7
    case .titania:  788.9
    case .oberon:   761.4
    case .triton:   1_352.6
    }
  }

  /// Outer edge of what belongs to the body: for Saturn the A ring.
  var extent: Double { self == .saturn ? 136_775 : radius }

  /// Hours per rotation, negative when the body turns clockwise seen from the north.
  var rotationHours: Double {
    switch self {
    case .sun:      609.1
    case .mercury:  1_407.6
    case .venus:    -5_832.5
    case .earth:    23.934
    case .mars:     24.623
    case .jupiter:  9.925
    case .saturn:   10.656
    case .uranus:   -17.24
    case .neptune:  16.11
    // moons always turn the same side to their planet
    default:        24 * 360 / (elements?.l.rate ?? 1)
    }
  }

  /// North pole of the axis at J2000, relative to the plane of the Earth's orbit
  /// (IAU Working Group on Cartographic Coordinates). Nil for moons: their axes
  /// are perpendicular to their orbits, apart from a few degrees.
  var pole: SIMD3<Double>? {
    let (ascension, declination): (Double, Double)
    switch self {
    case .sun:     (ascension, declination) = (286.13, 63.87)
    case .mercury: (ascension, declination) = (281.01, 61.41)
    case .venus:   (ascension, declination) = (272.76, 67.16)
    case .earth:   (ascension, declination) = (0, 90)
    case .mars:    (ascension, declination) = (317.68, 52.89)
    case .jupiter: (ascension, declination) = (268.06, 64.50)
    case .saturn:  (ascension, declination) = (40.59, 83.54)
    case .uranus:  (ascension, declination) = (257.31, -15.18)
    case .neptune: (ascension, declination) = (299.33, 42.95)
    default: return nil
    }
    return SolarSystem.direction(ascension: ascension, declination: declination)
  }

  /// Planets: E. M. Standish, "Approximate Positions of the Planets", JPL,
  /// table 1. Moons other than ours: precessing ellipses fitted to JPL Horizons for
  /// 2012–2042, off by less than two degrees. Mimas swings back and forth by
  /// 44° in 70 years and is only right in the years around 2028.
  fileprivate var elements: OrbitalElements? {
    switch self {
    case .sun: nil
    case .mercury: .planet(a: (0.38709927, 0.00000037), e: (0.20563593, 0.00001906), i: (7.00497902, -0.00594749),
                           l: (252.25032350, 149472.67411175), peri: (77.45779628, 0.16047689),
                           node: (48.33076593, -0.12534081))
    case .venus:   .planet(a: (0.72333566, 0.00000390), e: (0.00677672, -0.00004107), i: (3.39467605, -0.00078890),
                           l: (181.97909950, 58517.81538729), peri: (131.60246718, 0.00268329),
                           node: (76.67984255, -0.27769418))
    // strictly the common centre of mass of Earth and Moon, which lies inside the Earth
    case .earth:   .planet(a: (1.00000261, 0.00000562), e: (0.01671123, -0.00004392), i: (-0.00001531, -0.01294668),
                           l: (100.46457166, 35999.37244981), peri: (102.93768193, 0.32327364), node: (0, 0))
    case .mars:    .planet(a: (1.52371034, 0.00001847), e: (0.09339410, 0.00007882), i: (1.84969142, -0.00813131),
                           l: (-4.55343205, 19140.30268499), peri: (-23.94362959, 0.44441088),
                           node: (49.55953891, -0.29257343))
    case .jupiter: .planet(a: (5.20288700, -0.00011607), e: (0.04838624, -0.00013253), i: (1.30439695, -0.00183714),
                           l: (34.39644051, 3034.74612775), peri: (14.72847983, 0.21252668),
                           node: (100.47390909, 0.20469106))
    case .saturn:  .planet(a: (9.53667594, -0.00125060), e: (0.05386179, -0.00050991), i: (2.48599187, 0.00193609),
                           l: (49.95424423, 1222.49362201), peri: (92.59887831, -0.41897216),
                           node: (113.66242448, -0.28867794))
    case .uranus:  .planet(a: (19.18916464, -0.00196176), e: (0.04725744, -0.00004397), i: (0.77263783, -0.00242939),
                           l: (313.23810451, 428.48202785), peri: (170.95427630, 0.40805281),
                           node: (74.01692503, 0.04240589))
    case .neptune: .planet(a: (30.06992276, 0.00026291), e: (0.00859048, 0.00005105), i: (1.77004347, 0.00035372),
                           l: (-55.12002969, 218.45945325), peri: (44.96476227, -0.32241464),
                           node: (131.78422574, -0.00508664))
    case .moon:     .moon(a: 384_400, e: 0.0549, i: 5.145, l: (218.316, 13.17639648), peri: (83.353, 0.11140353),
                          node: (125.045, -0.05295377))
    case .phobos:   .moon(a: 9_375, e: 0.0151, i: 1.077, l: (215.226, 1128.8449441),
                          peri: (25.63, 0.435181), node: (169.47, -0.435846), pole: (317.7, 52.9))
    case .deimos:   .moon(a: 23_458, e: 0, i: 1.786, l: (260.311, 285.1618262),
                          peri: (0, 0), node: (54.35, -0.0181), pole: (316.6, 53.5))
    case .io:       .moon(a: 421_762, e: 0, i: 0, l: (20.070, 203.4889583),
                          peri: (0, 0), node: (0, 0), pole: (268.1, 64.5))
    case .europa:   .moon(a: 671_030, e: 0, i: 0.461, l: (214.537, 101.3747253),
                          peri: (0, 0), node: (185.92, -0.032751), pole: (268.1, 64.5))
    case .ganymede: .moon(a: 1_070_430, e: 0.002, i: 0.238, l: (221.690, 50.3176077),
                          peri: (287.31, 0.005489), node: (45.6, -0.006265), pole: (268.2, 64.6))
    case .callisto: .moon(a: 1_882_744, e: 0.0072, i: 0.217, l: (80.400, 21.5710729),
                          peri: (354.58, 0.001756), node: (296.88, -0.001592), pole: (268.7, 64.8))
    case .mimas:    .moon(a: 185_520, e: 0.0197, i: 1.575, l: (98.059, 381.9966101),
                          peri: (145.35, 1.00094), node: (172.19, -0.999395), pole: (40.6, 83.5))
    case .enceladus: .moon(a: 238_034, e: 0.0047, i: 0, l: (182.530, 262.7318894),
                          peri: (171.78, 0.337931), node: (0, 0), pole: (40.6, 83.5))
    case .tethys:   .moon(a: 294_664, e: 0, i: 1.091, l: (190.640, 190.6978516),
                          peri: (0, 0), node: (259.92, -0.197858), pole: (40.6, 83.5))
    case .dione:    .moon(a: 377_415, e: 0.0022, i: 0, l: (177.003, 131.5349313),
                          peri: (214.41, 0.084245), node: (0, 0), pole: (40.6, 83.5))
    case .rhea:     .moon(a: 527_068, e: 0.001, i: 0.329, l: (52.226, 79.6900462),
                          peri: (193.87, 0.002222), node: (6.12, -0.028977), pole: (40.6, 83.5))
    case .titan:    .moon(a: 1_221_865, e: 0.0287, i: 0.348, l: (11.743, 22.5769762),
                          peri: (208.18, 0.001415), node: (22.97, -0.001256), pole: (36.4, 84.0))
    case .iapetus:  .moon(a: 3_560_842, e: 0.0284, i: 7.581, l: (200.299, 4.5379424),
                          peri: (352.01, 0.000212), node: (74.55, -0.000291), pole: (288.7, 78.9))
    case .miranda:  .moon(a: 129_827, e: 0.0014, i: 4.427, l: (329.120, 254.6906418),
                          peri: (254.43, 0.054991), node: (100.82, -0.05541), pole: (77.31, 15.18))
    case .ariel:    .moon(a: 190_929, e: 0, i: 0, l: (203.228, 142.8356499),
                          peri: (0, 0), node: (0, 0), pole: (77.31, 15.18))
    case .umbriel:  .moon(a: 265_981, e: 0.0038, i: 0.076, l: (251.311, 86.8688747),
                          peri: (344, 0.008664), node: (168.8, -0.007277), pole: (77.31, 15.18))
    case .titania:  .moon(a: 436_281, e: 0.0016, i: 0.053, l: (281.570, 41.3514176),
                          peri: (225.23, 0.003807), node: (316.97, 0.005209), pole: (77.31, 15.18))
    case .oberon:   .moon(a: 583_448, e: 0.0016, i: 0.202, l: (352.539, 26.7394863),
                          peri: (170.74, 0.002359), node: (38.52, -0.001618), pole: (77.31, 15.18))
    case .triton:   .moon(a: 354_759, e: 0, i: 157.376, l: (236.253, 61.2601969),
                          peri: (0, 0), node: (177.73, 0.001467), pole: (299.4, 42.9))
    }
  }

  /// Orbit around the parent at the given time, nil for the sun.
  func orbit(at days: Double) -> SolarOrbit? { elements?.orbit(at: days) }

  /// Position relative to the sun. x and y lie in the plane of the Earth's orbit,
  /// z points north.
  func position(at days: Double) -> SIMD3<Double> {
    guard let parent, let orbit = orbit(at: days) else { return .zero }
    return parent.position(at: days) + orbit.position
  }
}

// MARK: - Orbits

/// Value at J2000 and its change per unit of time.
private typealias Element = (start: Double, rate: Double)

private struct OrbitalElements {
  let a: Element, e: Element, i: Element
  let l: Element, peri: Element, node: Element
  /// Days per unit of time of the rates.
  let unit: Double
  /// Axes of the plane the angles refer to, nil for the Earth's orbit.
  var plane: simd_double3x3?

  static func planet(a: Element, e: Element, i: Element, l: Element, peri: Element, node: Element) -> OrbitalElements {
    let km = (a.start * SolarSystem.astronomicalUnit, a.rate * SolarSystem.astronomicalUnit)
    return OrbitalElements(a: km, e: e, i: i, l: l, peri: peri, node: node, unit: 36_525)
  }

  static func moon(a: Double, e: Double = 0, i: Double = 0, l: Element,
                   peri: Element = (0, 0), node: Element = (0, 0)) -> OrbitalElements {
    OrbitalElements(a: (a, 0), e: (e, 0), i: (i, 0), l: l, peri: peri, node: node, unit: 1)
  }

  /// Angles relative to the plane around which the orbit precesses, counted from
  /// where that plane crosses the Earth's equator. All in degrees and days.
  static func moon(a: Double, e: Double, i: Double, l: Element, peri: Element, node: Element,
                   pole: (ascension: Double, declination: Double)) -> OrbitalElements {
    var elements = moon(a: a, e: e, i: i, l: l, peri: peri, node: node)
    let z = SolarSystem.direction(ascension: pole.ascension, declination: pole.declination)
    let x = SolarSystem.direction(ascension: pole.ascension + 90, declination: 0)
    elements.plane = simd_double3x3(x, simd_cross(z, x), z)
    return elements
  }

  func orbit(at days: Double) -> SolarOrbit {
    let t = days / unit
    func value(_ element: Element) -> Double { element.start + element.rate * t }
    func radians(_ degrees: Double) -> Double { degrees.truncatingRemainder(dividingBy: 360) * .pi / 180 }

    let a = value(self.a), e = value(self.e)
    let inclination = radians(value(i)), node = radians(value(self.node))
    let argument = radians(value(peri) - value(self.node))
    let anomaly = SolarSystem.eccentricAnomaly(mean: radians(value(l) - value(peri)), eccentricity: e)

    // axes of the ellipse, relative to the ecliptic
    let (cw, sw, cn, sn) = (cos(argument), sin(argument), cos(node), sin(node))
    let (ci, si) = (cos(inclination), sin(inclination))
    let major = SIMD3(cw * cn - sw * sn * ci, cw * sn + sw * cn * ci, sw * si) * a
    let minor = SIMD3(-sw * cn - cw * sn * ci, -sw * sn + cw * cn * ci, cw * si) * (a * (1 - e * e).squareRoot())
    return SolarOrbit(major: plane.map { $0 * major } ?? major, minor: plane.map { $0 * minor } ?? minor,
                      eccentricity: e, semiMajorAxis: a, anomaly: anomaly)
  }
}

/// Kepler ellipse around a parent in the origin.
struct SolarOrbit {
  let major: SIMD3<Double>
  let minor: SIMD3<Double>
  let eccentricity: Double
  let semiMajorAxis: Double
  /// Where on the ellipse the body is right now.
  let anomaly: Double

  var position: SIMD3<Double> { point(at: anomaly) }

  /// Perpendicular to the orbit. Seen from here the body moves anticlockwise.
  var normal: SIMD3<Double> { simd_normalize(simd_cross(major, minor)) }

  func point(at anomaly: Double) -> SIMD3<Double> {
    major * (cos(anomaly) - eccentricity) + minor * sin(anomaly)
  }

  static func circle(radius: Double) -> SolarOrbit {
    SolarOrbit(major: SIMD3(radius, 0, 0), minor: SIMD3(0, radius, 0), eccentricity: 0, semiMajorAxis: radius, anomaly: 0)
  }
}

// MARK: - Physics

enum SolarSystem {
  static let astronomicalUnit = 149_597_870.7
  /// Kilometres per second.
  static let speedOfLight = 299_792.458
  /// Mean of the two crossings: Voyager 1 at 121.6 AU, Voyager 2 at 119 AU.
  static let heliopause = 120.0
  /// Conservative limits for an Earth-sized planet in AU (Kopparapu et al. 2014).
  static let habitableZone = 0.95...1.68
  /// Brightness of the sun that can be tried out, 1 is the present one.
  static let luminosities = 0.1...300.0

  /// Direction given by its place in the sky (equator of J2000, degrees),
  /// relative to the plane of the Earth's orbit.
  static func direction(ascension: Double, declination: Double) -> SIMD3<Double> {
    let (alpha, delta) = (ascension * .pi / 180, declination * .pi / 180)
    let (x, y, z) = (cos(delta) * cos(alpha), cos(delta) * sin(alpha), sin(delta))
    let tilt = 23.4393 * Double.pi / 180
    return SIMD3(x, y * cos(tilt) + z * sin(tilt), z * cos(tilt) - y * sin(tilt))
  }

  /// Solves Kepler's equation M = E − e·sin E.
  static func eccentricAnomaly(mean: Double, eccentricity e: Double) -> Double {
    var anomaly = mean + e * sin(mean)
    for _ in 0..<12 {
      let step = (anomaly - e * sin(anomaly) - mean) / (1 - e * cos(anomaly))
      anomaly -= step
      if abs(step) < 1e-14 { break }
    }
    return anomaly
  }

  /// Limits of the habitable zone in AU. Light thins out with the square of the
  /// distance, so the zone moves with the square root of the brightness.
  static func habitableZone(luminosity: Double) -> ClosedRange<Double> {
    let shift = luminosity.squareRoot()
    return habitableZone.lowerBound * shift ... habitableZone.upperBound * shift
  }

  /// Temperature in °C of a black, rotating sphere heated by sunlight alone.
  static func temperature(distance: Double, luminosity: Double) -> Double {
    278.3 * luminosity.squareRoot().squareRoot() / (distance / astronomicalUnit).squareRoot() - 273.15
  }

  /// Seconds light needs for a distance in kilometres.
  static func lightTime(_ distance: Double) -> Double { distance / speedOfLight }

  // MARK: Dates

  /// 1 January 2000, 12:00 UTC.
  private static let epoch = Date(timeIntervalSince1970: 946_728_000)
  /// Satellites are only shown this many days before and after today, and orbits
  /// that are older are called approximate: the air and small forces change them.
  static let satelliteDays = 14.0
  /// The orbital elements are fitted to 1800–2050 and drift slowly afterwards.
  static let days = date(year: 1800)...date(year: 3000)

  private static func date(year: Double) -> Double { (year - 2000) * 365.25 }
  static func days(of date: Date) -> Double { date.timeIntervalSince(epoch) / 86_400 }
  static func date(ofDays days: Double) -> Date { epoch.addingTimeInterval(days * 86_400) }
}

/// How fast time passes in the solar system.
enum SolarTimeRate: CaseIterable, Sendable {
  case realTime, minute, hour, day, month, year

  var daysPerSecond: Double {
    switch self {
    case .realTime: 1 / 86_400
    case .minute:   1 / 1_440
    case .hour:     1 / 24
    case .day:      1
    case .month:    30.4375
    case .year:     365.25
    }
  }

  var title: String {
    switch self {
    case .realTime: String(localized: "Real time")
    case .minute:   String(localized: "1 minute per second")
    case .hour:     String(localized: "1 hour per second")
    case .day:      String(localized: "1 day per second")
    case .month:    String(localized: "1 month per second")
    case .year:     String(localized: "1 year per second")
    }
  }
}
