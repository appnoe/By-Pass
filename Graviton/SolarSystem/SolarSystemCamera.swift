import CoreGraphics
import Foundation
import simd

/// Looks down on the solar system, straight from the north or at an angle. There
/// is no perspective, so the scale is the same everywhere. Everything is computed in double precision
/// relative to the camera: between the heliopause and a planet's surface lie
/// seven orders of magnitude, too much for the single precision of SpriteKit.
struct SolarCamera {
  /// Kilometres relative to the sun.
  var center = SIMD3<Double>.zero
  var kmPerPoint = 1.0
  /// Angle between the line of sight and the north in radians. The upper edge of
  /// the screen leans away from the viewer.
  var tilt = 0.0 {
    didSet { (sine, cosine) = (sin(tilt), cos(tilt)) }
  }
  private(set) var sine = 0.0
  /// How much the plane of the Earth's orbit is foreshortened.
  private(set) var cosine = 1.0

  /// At this angle the Sun still never covers a planet.
  static let steepestTilt = 75 * Double.pi / 180

  /// Visible part of the scene; the camera's centre is at its origin.
  var viewport = CGRect(x: -200, y: -400, width: 400, height: 800)

  /// Turns a direction so that x and y lie on the screen and z points at the viewer.
  func turned(_ v: SIMD3<Double>) -> SIMD3<Double> {
    SIMD3(v.x, v.y * cosine + v.z * sine, v.z * cosine - v.y * sine)
  }

  func project(_ point: SIMD3<Double>) -> CGPoint {
    let p = turned(point - center) / kmPerPoint
    return CGPoint(x: p.x, y: p.y)
  }

  /// The place under a point of the screen, at the height of the camera's centre
  /// above the plane of the Earth's orbit.
  func unproject(_ point: CGPoint) -> SIMD3<Double> {
    center + SIMD3(Double(point.x), Double(point.y) / cosine, 0) * kmPerPoint
  }

  /// Moves the centre along the line of sight to another height above the plane
  /// of the Earth's orbit. Nothing moves on screen.
  mutating func moveCenter(toHeight z: Double) {
    center += SIMD3(0, -sine, cosine) * ((z - center.z) / cosine)
  }

  /// The visible part of the plane of the Earth's orbit, kilometres from the sun.
  var visiblePlane: CGRect {
    var camera = self
    camera.moveCenter(toHeight: 0)
    let corner = camera.unproject(viewport.origin)
    return CGRect(x: corner.x, y: corner.y, width: Double(viewport.width) * kmPerPoint,
                  height: Double(viewport.height) * kmPerPoint / cosine)
  }

  func points(_ kilometres: Double) -> CGFloat { CGFloat(kilometres / kmPerPoint) }

  /// The part of an orbit that is closer to the viewer than its centre of gravity.
  func nearPart(of orbit: SolarOrbit) -> ClosedRange<Double> {
    let (a, b) = (turned(orbit.major).z, turned(orbit.minor).z)
    let height = hypot(a, b)
    guard height > 0 else { return 0...0 }
    // the height above the centre is a · (cos E − e) + b · sin E
    let middle = atan2(b, a), half = acos(min(max(a * orbit.eccentricity / height, -1), 1))
    return (middle - half)...(middle + half)
  }

  /// Outline of an orbit in scene coordinates, reduced to what is visible.
  /// Splits the curve until it looks round, but only where it crosses the view.
  /// - Parameter range: The part of the orbit to draw, as angles from the centre
  ///   of the ellipse. All of it by default.
  func path(of orbit: SolarOrbit, around origin: SIMD3<Double>,
            in range: ClosedRange<Double> = 0...(2 * .pi)) -> CGPath {
    let path = CGMutablePath()
    let frame = viewport.insetBy(dx: -8, dy: -8)
    let longest = 2 * (frame.width + frame.height)
    var pen: CGPoint?

    func point(_ anomaly: Double) -> CGPoint { project(origin + orbit.point(at: anomaly)) }

    func add(_ a: Double, _ start: CGPoint, _ b: Double, _ end: CGPoint, depth: Int) {
      let half = (a + b) / 2
      let middle = point(half)
      let bulge = hypot(middle.x - (start.x + end.x) / 2, middle.y - (start.y + end.y) / 2)
      let margin = bulge + 1
      let xs = [start.x, middle.x, end.x], ys = [start.y, middle.y, end.y]
      guard xs.max()! + margin > frame.minX, xs.min()! - margin < frame.maxX,
            ys.max()! + margin > frame.minY, ys.min()! - margin < frame.maxY else { return }
      if depth == 0 || (bulge < 0.15 && hypot(end.x - start.x, end.y - start.y) < longest) {
        if pen != start { path.move(to: start) }
        path.addLine(to: end)
        pen = end
        return
      }
      add(a, start, half, middle, depth: depth - 1)
      add(half, middle, b, end, depth: depth - 1)
    }

    let pieces = 24
    let length = range.upperBound - range.lowerBound
    let corners = (0...pieces).map { range.lowerBound + Double($0) / Double(pieces) * length }
    let points = corners.map(point)
    for index in 0..<pieces {
      add(corners[index], points[index], corners[index + 1], points[index + 1], depth: 32)
    }
    return path
  }
}

/// Smooth flight between two views: zooms out far enough to see where it goes,
/// moves there and zooms in again (van Wijk & Nuij, "Smooth and efficient
/// zooming and panning", 2003).
struct SolarFlight {
  let body: SolarBody
  let duration: Double
  private let startOffset: SIMD3<Double>
  private let distance: Double
  private let startWidth: Double
  private let endWidth: Double
  private let length: Double
  private let r0: Double
  private var elapsed = 0.0

  private static let rho = 1.4

  /// - Parameters:
  ///   - startOffset: Camera centre relative to the body at take-off.
  ///   - startWidth: Visible kilometres at take-off, `endWidth` on arrival.
  init(to body: SolarBody, startOffset: SIMD3<Double>, startWidth: Double, endWidth: Double) {
    self.body = body
    self.startOffset = startOffset
    self.startWidth = startWidth
    self.endWidth = endWidth
    distance = simd_length(startOffset)
    let rho2 = SolarFlight.rho * SolarFlight.rho
    if distance > 1e-3 * min(startWidth, endWidth) {
      let change = endWidth * endWidth - startWidth * startWidth
      let reach = rho2 * rho2 * distance * distance
      let b0 = (change + reach) / (2 * startWidth * rho2 * distance)
      let b1 = (change - reach) / (2 * endWidth * rho2 * distance)
      r0 = -asinh(b0)
      length = (-asinh(b1) - r0) / SolarFlight.rho
    } else {
      r0 = 0
      length = abs(log(endWidth / startWidth)) / SolarFlight.rho
    }
    duration = min(max(length * 0.28, 0.6), 4)
  }

  var isFinished: Bool { elapsed >= duration }

  /// Advances the flight; returns the camera centre relative to the body and
  /// the visible width.
  mutating func advance(by dt: Double) -> (offset: SIMD3<Double>, width: Double) {
    elapsed += dt
    guard !isFinished else { return (.zero, endWidth) }
    let t = elapsed / duration
    let s = t * t * (3 - 2 * t) * length
    let rho = SolarFlight.rho
    guard distance > 1e-3 * min(startWidth, endWidth) else {
      return (startOffset * (1 - s / max(length, 1e-9)), startWidth * exp((endWidth < startWidth ? -1 : 1) * rho * s))
    }
    let covered = startWidth / (rho * rho) * (cosh(r0) * tanh(rho * s + r0) - sinh(r0))
    return (startOffset * (1 - min(max(covered / distance, 0), 1)), startWidth * cosh(r0) / cosh(rho * s + r0))
  }
}

/// Picks round numbers for the scale bar and the light rings.
enum SolarScale {
  /// Largest 1, 2 or 5 times a power of ten that is not above `limit`.
  static func roundValue(below limit: Double) -> Double {
    guard limit > 0 else { return 0 }
    let power = pow(10, floor(log10(limit)))
    let digit = limit / power
    return (digit >= 5 ? 5 : digit >= 2 ? 2 : 1) * power
  }

  private static let lightSteps: [Double] = [
    1, 2, 5, 10, 30, 60, 120, 300, 600, 1_800, 3_600, 7_200, 18_000, 36_000, 86_400,
  ]

  /// Seconds of light travel between two rings, at least `spacing` kilometres apart.
  static func lightStep(spacing: Double) -> Double {
    lightSteps.first { $0 * SolarSystem.speedOfLight >= spacing } ?? lightSteps[lightSteps.count - 1]
  }
}
