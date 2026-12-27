import Foundation
import simd

/// The satellites that can be shown around the Earth.
enum SatelliteGroup: String, CaseIterable, Sendable {
  case iss, gps, geostationary, starlink

  /// Switched on together. Starlink outnumbers all others and has its own switch.
  static let basic: Set<SatelliteGroup> = [.iss, .gps, .geostationary]
}

// MARK: - Satellite

/// Orbit of a satellite around the centre of the Earth.
///
/// A Kepler ellipse that turns slowly because the Earth is flattened. Compared
/// with the full SGP4 model it is off by less than 60 km in the first week,
/// which is a fraction of a point on screen, and it is fast enough to move
/// thousands of satellites in every frame.
struct ArtificialSatellite: Sendable, Equatable {
  let name: String
  /// Days since J2000 at which the elements are exact.
  let epoch: Double
  let eccentricity: Double
  let semiMajorAxis: Double
  /// Radians, as are all other angles.
  let inclination: Double
  let node: Double
  let perigee: Double
  let meanAnomaly: Double
  /// Radians per day, and half of its change per day.
  let meanMotion: Double
  let meanMotionChange: Double
  /// Radians per day by which the flattened Earth turns the orbit.
  private let nodeRate: Double
  private let perigeeRate: Double

  /// - Parameters:
  ///   - revolutions: Per day.
  ///   - revolutionsChange: Half the change of `revolutions` per day.
  init(name: String, epoch: Double, revolutions: Double, revolutionsChange: Double = 0, eccentricity: Double,
       inclination: Double, node: Double, perigee: Double, meanAnomaly: Double) {
    func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
    self.name = name
    self.epoch = epoch
    self.eccentricity = eccentricity
    self.inclination = radians(inclination)
    self.node = radians(node)
    self.perigee = radians(perigee)
    self.meanAnomaly = radians(meanAnomaly)
    meanMotion = revolutions * 2 * .pi
    meanMotionChange = revolutionsChange * 2 * .pi

    // WGS 72, the constants the published elements are made for
    let gravity = 398_600.8 * 86_400 * 86_400, earthRadius = 6_378.135, flattening = 1.082616e-3
    semiMajorAxis = cbrt(gravity / (meanMotion * meanMotion))
    let ratio = earthRadius / (semiMajorAxis * (1 - eccentricity * eccentricity))
    let turn = 1.5 * flattening * ratio * ratio * meanMotion
    let sine = sin(self.inclination)
    nodeRate = -turn * cos(self.inclination)
    perigeeRate = turn * (2 - 2.5 * sine * sine)
  }

  /// Axes of the ellipse at a certain time, in kilometres. x and y lie in the
  /// plane of the Earth's orbit like all of the solar system, z points north.
  struct Ellipse {
    let major: SIMD3<Double>
    let minor: SIMD3<Double>
    let eccentricity: Double

    func point(at anomaly: Double) -> SIMD3<Double> {
      major * (cos(anomaly) - eccentricity) + minor * sin(anomaly)
    }
  }

  func ellipse(at days: Double) -> Ellipse {
    let node = self.node + nodeRate * (days - epoch), perigee = self.perigee + perigeeRate * (days - epoch)
    let (cw, sw, cn, sn) = (cos(perigee), sin(perigee), cos(node), sin(node))
    let (ci, si) = (cos(inclination), sin(inclination))
    let major = SIMD3(cw * cn - sw * sn * ci, cw * sn + sw * cn * ci, sw * si)
    let minor = SIMD3(-sw * cn - cw * sn * ci, -sw * sn + cw * cn * ci, cw * si)
    return Ellipse(major: ArtificialSatellite.toEcliptic(major, at: days) * semiMajorAxis,
                   minor: ArtificialSatellite.toEcliptic(minor, at: days)
                     * (semiMajorAxis * (1 - eccentricity * eccentricity).squareRoot()),
                   eccentricity: eccentricity)
  }

  /// Angle from the centre of the ellipse.
  func anomaly(at days: Double) -> Double {
    let time = days - epoch
    // the change only holds for a while, over months it would lead to absurd speeds
    let limit = SolarSystem.satelliteDays
    let changing = min(max(time, -limit), limit)
    let mean = meanAnomaly + meanMotion * time + meanMotionChange * changing * (2 * time - changing)
    return SolarSystem.eccentricAnomaly(mean: mean.remainder(dividingBy: 2 * .pi), eccentricity: eccentricity)
  }

  /// Position relative to the centre of the Earth.
  func position(at days: Double) -> SIMD3<Double> { ellipse(at: days).point(at: anomaly(at: days)) }

  /// Satellite orbits refer to the equator and the equinox of date, the planets
  /// to the ecliptic and the equinox of J2000.
  private static func toEcliptic(_ p: SIMD3<Double>, at days: Double) -> SIMD3<Double> {
    let tilt = 23.4393 * Double.pi / 180
    let y = p.y * cos(tilt) + p.z * sin(tilt)
    let z = p.z * cos(tilt) - p.y * sin(tilt)
    let precession = -1.397 * days / 36_525 * .pi / 180
    return SIMD3(p.x * cos(precession) - y * sin(precession), p.x * sin(precession) + y * cos(precession), z)
  }
}

// MARK: - CSV

extension ArtificialSatellite {

  /// Reads orbital elements in the CSV format of CelesTrak. Lines that cannot be
  /// read are left out.
  static func parse(csv: String) -> [ArtificialSatellite] {
    var lines = csv.split(whereSeparator: \.isNewline)[...]
    guard let header = lines.popFirst().map(fields) else { return [] }
    let columns = ["OBJECT_NAME", "EPOCH", "MEAN_MOTION", "ECCENTRICITY", "INCLINATION", "RA_OF_ASC_NODE",
                   "ARG_OF_PERICENTER", "MEAN_ANOMALY", "MEAN_MOTION_DOT"].compactMap { header.firstIndex(of: $0) }
    guard columns.count == 9 else { return [] }

    return lines.compactMap { line in
      let values = fields(line)
      guard values.count == header.count, let epoch = days(ofEpoch: values[columns[1]]) else { return nil }
      let numbers = columns[2...].compactMap { Double(values[$0]) }.filter(\.isFinite)
      guard numbers.count == 7, numbers[0] > 0, (0..<1).contains(numbers[1]) else { return nil }
      return ArtificialSatellite(name: values[columns[0]], epoch: epoch, revolutions: numbers[0], revolutionsChange: numbers[6],
                       eccentricity: numbers[1], inclination: numbers[2], node: numbers[3], perigee: numbers[4],
                       meanAnomaly: numbers[5])
    }
  }

  /// Fields of a line; quoted ones may contain commas.
  private static func fields(_ line: Substring) -> [String] {
    guard line.contains("\"") else {
      return line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
    }
    var fields = [""]
    var isQuoted = false
    for character in line {
      if character == "\"" {
        isQuoted.toggle()
      } else if character == ",", !isQuoted {
        fields.append("")
      } else {
        fields[fields.count - 1].append(character)
      }
    }
    return fields
  }

  /// "2026-12-26T04:12:33.123456" in UTC as days since J2000.
  private static func days(ofEpoch text: String) -> Double? {
    let parts = text.split { "-T:Z".contains($0) }.compactMap { Double($0) }
    guard parts.count == 6, parts.allSatisfy({ $0 >= 0 && $0 < 10_000 }) else { return nil }
    // Julian day number (Fliegel & Van Flandern 1968)
    let (year, month, day) = (Int(parts[0]), Int(parts[1]), Int(parts[2]))
    let shift = (month - 14) / 12
    let julian = (1_461 * (year + 4_800 + shift)) / 4 + (367 * (month - 2 - 12 * shift)) / 12
      - (3 * ((year + 4_900 + shift) / 100)) / 4 + day - 32_075
    return Double(julian - 2_451_545) - 0.5 + (parts[3] + (parts[4] + parts[5] / 60) / 60) / 24
  }
}

// MARK: - SatelliteFeed

/// Loads orbital elements from our server and keeps them on the device.
///
/// They come from CelesTrak, which is free, not always there, and blocks whoever
/// asks too often. Therefore only our server asks CelesTrak, once a day for all
/// copies of the app (`by-pass/satellites.php` in the repository of the
/// website). The app never does, not even when our server is down.
///
/// While CelesTrak is away, the server sends its last copy and says how old it
/// is. Every version of the app also brings orbits along
/// (`scripts/update-satellites.sh`), so that there is always something to see.
actor SatelliteFeed {

  struct Elements: Sendable {
    let satellites: [ArtificialSatellite]
    /// From CelesTrak, by our server.
    let downloaded: Date

    /// Orbits without a date of their download are as old as their elements.
    init(satellites: [ArtificialSatellite], downloaded: Date? = nil) {
      self.satellites = satellites
      self.downloaded = downloaded ?? SolarSystem.date(ofDays: satellites.map(\.epoch).max() ?? 0)
    }
  }

  enum Failure: Error { case unavailable }

  /// One for the whole app, so that reopening the solar system neither repeats a
  /// download that is still running nor forgets a pause.
  static let shared = SatelliteFeed()

  typealias Load = @Sendable (URL) async throws -> (data: Data, status: Int, modified: Date?)

  /// CSV that the app brings along.
  typealias Bundled = @Sendable (SatelliteGroup) -> String?

  static let refreshInterval: TimeInterval = 86_400
  static let pauseAfterRefusal: TimeInterval = 2 * 3_600
  /// Our server had nothing newer, CelesTrak is probably away.
  static let pauseAfterOldOrbits: TimeInterval = 2 * 3_600
  /// Spares the other groups from waiting for the same silent server.
  static let pauseWithoutConnection: TimeInterval = 60

  private let folder: URL
  private let bundled: Bundled
  private let load: Load
  private let now: @Sendable () -> Date
  // kept in memory as well, in case the device has no room for the files
  private var silentUntil = Date.distantPast
  private var recent: [SatelliteGroup: Elements] = [:]
  private var patientUntil: [SatelliteGroup: Date] = [:]
  private var running: [SatelliteGroup: Task<Elements, Error>] = [:]

  init(folder: URL = SatelliteFeed.defaultFolder, bundled: @escaping Bundled = SatelliteFeed.readBundle,
       now: @escaping @Sendable () -> Date = { Date() },
       load: @escaping Load = SatelliteFeed.download) {
    self.folder = folder
    self.bundled = bundled
    self.now = now
    self.load = load
  }

  #if DEBUG
  /// Tests bring their own orbits, with them the app never asks the server.
  private static var testFolder: URL? {
    UserDefaults.standard.string(forKey: "satellites.folder").map { URL(filePath: $0) }
  }
  #endif

  static var defaultFolder: URL {
    #if DEBUG
    if let testFolder { return testFolder }
    #endif
    return URL.cachesDirectory.appending(path: "satellites")
  }

  /// The newest orbits on the device, without asking the server.
  func storedElements(of group: SatelliteGroup) -> Elements? {
    let bundled = bundled(group).map { Elements(satellites: ArtificialSatellite.parse(csv: $0)) }
    return [downloaded(group), bundled].compactMap(\.self).max { $0.downloaded < $1.downloaded }
  }

  private func downloaded(_ group: SatelliteGroup) -> Elements? {
    [stored(group), recent[group]].compactMap(\.self).max { $0.downloaded < $1.downloaded }
  }

  /// Orbits from today if there are any, from our server if necessary.
  func elements(of group: SatelliteGroup) async throws -> Elements {
    if let task = running[group] { return try await task.value }
    let task = Task { try await fetch(group) }
    running[group] = task
    defer { running[group] = nil }
    return try await task.value
  }

  private func fetch(_ group: SatelliteGroup) async throws -> Elements {
    if let stored = downloaded(group),
       now().timeIntervalSince(stored.downloaded) < SatelliteFeed.refreshInterval
         || now() < patientUntil[group, default: .distantPast] { return stored }
    return try await refresh(group)
  }

  private func refresh(_ group: SatelliteGroup) async throws -> Elements {
    guard now() >= max(pausedUntil, silentUntil) else { throw Failure.unavailable }
    var address = URLComponents(string: "https://www.appnoe.de/by-pass/satellites.php")!
    address.queryItems = [URLQueryItem(name: "group", value: group.rawValue)]
    let data: Data, status: Int, modified: Date?
    do {
      (data, status, modified) = try await load(address.url!)
    } catch {
      silentUntil = now().addingTimeInterval(SatelliteFeed.pauseWithoutConnection)
      throw error
    }
    let satellites = status == 200 ? ArtificialSatellite.parse(csv: String(decoding: data, as: UTF8.self)) : []
    guard !satellites.isEmpty else {
      silentUntil = now().addingTimeInterval(SatelliteFeed.pauseAfterRefusal)
      try? save(Data(), as: "pause", date: silentUntil)
      throw Failure.unavailable
    }
    let downloaded = min(modified ?? now(), now())
    if now().timeIntervalSince(downloaded) >= SatelliteFeed.refreshInterval {
      patientUntil[group] = now().addingTimeInterval(SatelliteFeed.pauseAfterOldOrbits)
    }
    // earlier versions of the app asked CelesTrak themselves and may have got newer ones
    if let known = self.downloaded(group), known.downloaded > downloaded { return known }
    try? save(data, as: group.rawValue + ".csv", date: downloaded)
    let elements = Elements(satellites: satellites, downloaded: downloaded)
    recent[group] = elements
    return elements
  }

  private static let readBundle: Bundled = { group in
    Bundle.main.url(forResource: "satellites-" + group.rawValue, withExtension: "csv")
      .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
  }

  private static let download: Load = { url in
    #if DEBUG
    if testFolder != nil { throw Failure.unavailable }
    #endif
    let configuration = URLSessionConfiguration.ephemeral
    // our server may have to ask CelesTrak first, for 12 seconds at most
    configuration.timeoutIntervalForRequest = 20
    let session = URLSession(configuration: configuration)
    defer { session.finishTasksAndInvalidate() }
    let (data, response) = try await session.data(from: url)
    let answer = response as? HTTPURLResponse
    return (data, answer?.statusCode ?? 0, answer?.value(forHTTPHeaderField: "Last-Modified").flatMap(date(ofHeader:)))
  }

  /// "Sat, 26 Dec 2026 12:00:00 GMT"
  static func date(ofHeader text: String) -> Date? {
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.timeZone = .gmt
    format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
    return format.date(from: text)
  }

  // MARK: Files

  // The modification date of a file says when it was downloaded from CelesTrak,
  // or for the pause when it is over.

  private var pausedUntil: Date { date(of: folder.appending(path: "pause")) ?? .distantPast }

  private func stored(_ group: SatelliteGroup) -> Elements? {
    let file = folder.appending(path: group.rawValue + ".csv")
    guard let date = date(of: file), let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
    let satellites = ArtificialSatellite.parse(csv: text)
    return satellites.isEmpty ? nil : Elements(satellites: satellites, downloaded: date)
  }

  private func date(of file: URL) -> Date? {
    try? FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))[.modificationDate] as? Date
  }

  private func save(_ data: Data, as name: String, date: Date) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: name)
    try data.write(to: file, options: .atomic)
    try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path(percentEncoded: false))
  }
}
