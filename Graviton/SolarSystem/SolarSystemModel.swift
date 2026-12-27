import Foundation
import simd

/// Sun, planets and a few large moons with their true sizes and orbits.
/// Lengths are kilometres, times are days since J2000 (1 January 2000, 12:00).
enum SolarBody: String, CaseIterable, Sendable {
  case sun
  case mercury, venus, earth, mars, jupiter, saturn, uranus, neptune
  case moon, io, europa, ganymede, callisto

  static let planets: [SolarBody] = [.mercury, .venus, .earth, .mars, .jupiter, .saturn, .uranus, .neptune]

  /// The body this one revolves around.
  var parent: SolarBody? {
    switch self {
    case .sun: nil
    case .moon: .earth
    case .io, .europa, .ganymede, .callisto: .jupiter
    default: .sun
    }
  }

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
    }
  }

  /// Equatorial radius: the solar system is seen from the north, above the poles.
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
    case .io:       1_821.6
    case .europa:   1_560.8
    case .ganymede: 2_631.2
    case .callisto: 2_410.3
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
    case .moon:     655.7
    case .io:       42.46
    case .europa:   85.23
    case .ganymede: 171.7
    case .callisto: 400.5
    }
  }

  /// Planets: E. M. Standish, "Approximate Positions of the Planets", JPL,
  /// table 1. Moons: mean elements, good enough to a few degrees.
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
    case .io:       .moon(a: 421_800, l: (17.460, 203.488955790))
    case .europa:   .moon(a: 671_100, l: (212.067, 101.374724735))
    case .ganymede: .moon(a: 1_070_400, l: (219.371, 50.317609207))
    case .callisto: .moon(a: 1_882_700, l: (78.462, 21.571071177))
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

  static func planet(a: Element, e: Element, i: Element, l: Element, peri: Element, node: Element) -> OrbitalElements {
    let km = (a.start * SolarSystem.astronomicalUnit, a.rate * SolarSystem.astronomicalUnit)
    return OrbitalElements(a: km, e: e, i: i, l: l, peri: peri, node: node, unit: 36_525)
  }

  static func moon(a: Double, e: Double = 0, i: Double = 0, l: Element,
                   peri: Element = (0, 0), node: Element = (0, 0)) -> OrbitalElements {
    OrbitalElements(a: (a, 0), e: (e, 0), i: (i, 0), l: l, peri: peri, node: node, unit: 1)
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
    return SolarOrbit(major: major, minor: minor, eccentricity: e, semiMajorAxis: a, anomaly: anomaly)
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
