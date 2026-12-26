import CoreGraphics
import Foundation
import simd

/// Looks down on the solar system. Everything is computed in double precision
/// relative to the camera: between the heliopause and a planet's surface lie
/// seven orders of magnitude, too much for the single precision of SpriteKit.
struct SolarCamera {
  /// Kilometres relative to the sun.
  var center = SIMD2<Double>.zero
  var kmPerPoint = 1.0
  /// Visible part of the scene; the camera's centre is at its origin.
  var viewport = CGRect(x: -200, y: -400, width: 400, height: 800)

  func project(_ point: SIMD2<Double>) -> CGPoint {
    let p = (point - center) / kmPerPoint
    return CGPoint(x: p.x, y: p.y)
  }

  func unproject(_ point: CGPoint) -> SIMD2<Double> {
    center + SIMD2(Double(point.x), Double(point.y)) * kmPerPoint
  }

  func points(_ kilometres: Double) -> CGFloat { CGFloat(kilometres / kmPerPoint) }

  /// Outline of an orbit in scene coordinates, reduced to what is visible.
  /// Splits the curve until it looks round, but only where it crosses the view.
  func path(of orbit: SolarOrbit, around origin: SIMD2<Double>) -> CGPath {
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
    let corners = (0...pieces).map { Double($0) / Double(pieces) * 2 * .pi }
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
  private let startOffset: SIMD2<Double>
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
  init(to body: SolarBody, startOffset: SIMD2<Double>, startWidth: Double, endWidth: Double) {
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
  mutating func advance(by dt: Double) -> (offset: SIMD2<Double>, width: Double) {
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
