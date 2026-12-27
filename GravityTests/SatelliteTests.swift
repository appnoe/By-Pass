import SpriteKit
import XCTest
import simd
@testable import By_Pass

@MainActor
final class SatelliteTests: XCTestCase {

  private nonisolated static let header = "OBJECT_NAME,OBJECT_ID,EPOCH,MEAN_MOTION,ECCENTRICITY,INCLINATION,RA_OF_ASC_NODE,ARG_OF_PERICENTER,MEAN_ANOMALY,EPHEMERIS_TYPE,CLASSIFICATION_TYPE,NORAD_CAT_ID,ELEMENT_SET_NO,REV_AT_EPOCH,BSTAR,MEAN_MOTION_DOT,MEAN_MOTION_DDOT\r\n"
  private nonisolated static let iss = "ISS (ZARYA),1998-067A,2026-12-26T06:00:00.000000,15.49000000,.0006000,51.6400,120.5000,77.2500,210.7500,0,U,25544,999,10000,.25E-3,.14E-3,0\r\n"
  private nonisolated static let gps = "NAVSTAR,2020-001A,2026-12-26T12:30:15.500000,2.00563000,.0100000,55.2000,200.0000,45.0000,300.0000,0,U,40000,999,1000,0,-.5E-6,0\r\n"
  private nonisolated static let geo = "GEO,2015-001A,2026-12-25T18:00:00.000000,1.00271000,.0003000,.0500,80.0000,150.0000,20.0000,0,U,41000,999,1000,0,.1E-6,0\r\n"
  private nonisolated static let csv = header + iss + gps + geo

  /// 26 December 2026, 12:00 UTC.
  private let days = 9_856.0
  private let noon = Date(timeIntervalSince1970: 1_798_286_400)

  // MARK: - Orbits

  /// Reference: SGP4 (Vallado), turned into the ecliptic of J2000.
  func test_positions_areCloseToSGP4() throws {
    let satellites = ArtificialSatellite.parse(csv: Self.csv)
    XCTAssertEqual(satellites.map(\.name), ["ISS (ZARYA)", "NAVSTAR", "GEO"])
    let reference: [(Double, [SIMD3<Double>])] = [
      (0, [[4775.4, -2699.6, -4028.8], [-23991.9, -4662.5, -10238.0], [-39708.6, 13056.2, -5498.2]]),
      (3, [[-4383.5, 3733.8, 3594.1], [-24755.5, -5448.7, -7627.4], [-40385.6, 11162.4, -4670.1]]),
    ]
    for (later, positions) in reference {
      for (satellite, expected) in zip(satellites, positions) {
        let error = simd_distance(satellite.position(at: days + later), expected)
        XCTAssertLessThan(error, 60, "\(satellite.name) after \(later) days")
      }
    }
  }

  func test_epoch_isReadAsUTC() throws {
    let satellite = try XCTUnwrap(ArtificialSatellite.parse(csv: Self.csv).first)
    XCTAssertEqual(satellite.epoch, 9_855.75, accuracy: 1e-9)
    XCTAssertEqual(SolarSystem.days(of: noon), days, accuracy: 1e-9)
  }

  func test_parse_leavesOutWhatItCannotRead() {
    XCTAssertTrue(ArtificialSatellite.parse(csv: "").isEmpty)
    XCTAssertTrue(ArtificialSatellite.parse(csv: "No GP data found").isEmpty)
    XCTAssertTrue(ArtificialSatellite.parse(csv: "<html>\n<body>403</body>").isEmpty)
    let broken = Self.header + "X,1,soon,1,0,0,0,0,0,0,U,1,1,1,0,0,0\n" + Self.geo.replacingOccurrences(of: "1.00271000", with: "0")
    XCTAssertTrue(ArtificialSatellite.parse(csv: broken).isEmpty)
    let quoted = Self.header + Self.iss.replacingOccurrences(of: "ISS (ZARYA)", with: "\"A, B\"")
    XCTAssertEqual(ArtificialSatellite.parse(csv: quoted).map(\.name), ["A, B"])
  }

  func test_earthCoversOnlyWhatIsBehindIt() {
    XCTAssertTrue(SatelliteLayer.isBehindEarth([1_000, 0, -7_000]))
    XCTAssertFalse(SatelliteLayer.isBehindEarth([1_000, 0, 7_000]))
    XCTAssertFalse(SatelliteLayer.isBehindEarth([7_000, 0, -1_000]))
  }

  // MARK: - Feed

  /// Answers like our server and counts the questions.
  private actor Server {
    var status = 200
    var isOffline = false
    var modified: Date?
    private(set) var urls: [URL] = []

    func set(status: Int = 200, isOffline: Bool = false, modified: Date? = nil) {
      self.modified = modified
      self.status = status
      self.isOffline = isOffline
    }

    func answer(_ url: URL) async throws -> (data: Data, status: Int, modified: Date?) {
      urls.append(url)
      // long enough for a second question to arrive meanwhile
      try await Task.sleep(for: .milliseconds(50))
      if isOffline { throw URLError(.notConnectedToInternet) }
      return (Data(SatelliteTests.csv.utf8), status, modified)
    }
  }

  private let folder = FileManager.default.temporaryDirectory.appending(path: "satellites-\(UUID().uuidString)")

  override func tearDown() async throws {
    try? FileManager.default.removeItem(at: folder)
  }

  private func feed(_ server: Server, hoursLater: Double = 0, bundled: String? = nil) -> SatelliteFeed {
    let date = noon.addingTimeInterval(hoursLater * 3_600)
    return SatelliteFeed(folder: folder, bundled: { _ in bundled }, now: { date }, load: { try await server.answer($0) })
  }

  func test_feed_asksOncePerDay() async throws {
    let server = Server()
    let first = try await feed(server).elements(of: .gps)
    let stored = try await feed(server, hoursLater: 23).elements(of: .gps)
    XCTAssertEqual(first.satellites, stored.satellites)
    XCTAssertEqual(stored.downloaded.timeIntervalSince(noon), 0, accuracy: 1)
    var urls = await server.urls
    XCTAssertEqual(urls.map(\.absoluteString), ["https://www.appnoe.de/by-pass/satellites.php?group=gps"])

    _ = try await feed(server, hoursLater: 25).elements(of: .gps)
    urls = await server.urls
    XCTAssertEqual(urls.count, 2)
  }

  func test_feed_knowsHowOldTheCopyOfTheServerIs() async throws {
    let server = Server()
    let threeDaysAgo = noon.addingTimeInterval(-3 * 86_400)
    await server.set(modified: threeDaysAgo)
    let feed = feed(server)
    for _ in 0..<2 {
      let elements = try await feed.elements(of: .gps)
      XCTAssertEqual(elements.downloaded.timeIntervalSince(threeDaysAgo), 0, accuracy: 1)
    }
    var urls = await server.urls
    XCTAssertEqual(urls.count, 1, "asks again only after a while")

    // the next day begins when the copy of the server is a day old
    await server.set(modified: noon.addingTimeInterval(-20 * 3_600))
    _ = try await self.feed(server, hoursLater: 3).elements(of: .gps)
    _ = try await self.feed(server, hoursLater: 3.5).elements(of: .gps)
    urls = await server.urls
    XCTAssertEqual(urls.count, 2)
    _ = try await self.feed(server, hoursLater: 4.5).elements(of: .gps)
    urls = await server.urls
    XCTAssertEqual(urls.count, 3)
  }

  func test_feed_keepsNewerOrbitsThanThoseOfTheServer() async throws {
    let server = Server()
    _ = try await feed(server).elements(of: .gps)
    await server.set(modified: noon.addingTimeInterval(-5 * 86_400))
    let later = feed(server, hoursLater: 48)
    for _ in 0..<2 {
      let elements = try await later.elements(of: .gps)
      XCTAssertEqual(elements.downloaded.timeIntervalSince(noon), 0, accuracy: 1)
    }
    let stored = await later.storedElements(of: .gps)
    XCTAssertEqual(try XCTUnwrap(stored).downloaded.timeIntervalSince(noon), 0, accuracy: 1)
    let urls = await server.urls
    XCTAssertEqual(urls.count, 2, "the old copy is not asked for again at once")
  }

  func test_feed_doesNotTrustADateInTheFuture() async throws {
    let server = Server()
    await server.set(modified: noon.addingTimeInterval(30 * 86_400))
    let elements = try await feed(server).elements(of: .gps)
    XCTAssertEqual(elements.downloaded, noon)
  }

  func test_feed_readsTheDateOfTheServer() {
    XCTAssertEqual(SatelliteFeed.date(ofHeader: "Sat, 26 Dec 2026 12:00:00 GMT"), noon)
    XCTAssertNil(SatelliteFeed.date(ofHeader: "soon"))
  }

  func test_feed_sharesADownloadThatIsRunning() async throws {
    let server = Server()
    let feed = feed(server)
    async let one = feed.elements(of: .iss)
    async let two = feed.elements(of: .iss)
    _ = try await (one, two)
    let urls = await server.urls
    XCTAssertEqual(urls.count, 1)
  }

  func test_feed_staysSilentAfterARefusal() async throws {
    let server = Server()
    await server.set(status: 403)
    for (group, hours) in [(SatelliteGroup.gps, 0.0), (.starlink, 0.1), (.gps, 1.9)] {
      do {
        _ = try await feed(server, hoursLater: hours).elements(of: group)
        XCTFail("must fail")
      } catch {}
    }
    var urls = await server.urls
    XCTAssertEqual(urls.count, 1)

    await server.set()
    _ = try await feed(server, hoursLater: 2.1).elements(of: .gps)
    urls = await server.urls
    XCTAssertEqual(urls.count, 2)
  }

  func test_feed_keepsThePauseWithoutRoomForFiles() async throws {
    try Data().write(to: folder)  // a file where the folder should be
    let server = Server()
    await server.set(status: 403)
    let feed = feed(server)
    for _ in 0..<2 { _ = try? await feed.elements(of: .gps) }
    let urls = await server.urls
    XCTAssertEqual(urls.count, 1)
  }

  func test_feed_waitsOnlyOnceForAServerThatIsDown() async throws {
    let server = Server()
    await server.set(isOffline: true)
    let feed = feed(server)
    for group in SatelliteGroup.allCases {
      do {
        _ = try await feed.elements(of: group)
        XCTFail("must fail")
      } catch {}
    }
    let urls = await server.urls
    XCTAssertEqual(urls.count, 1)
  }

  func test_app_bringsOrbitsOfAllGroups() async throws {
    let expected: [SatelliteGroup: ClosedRange<Int>] = [.iss: 1...1, .gps: 24...40, .geostationary: 400...800,
                                                        .starlink: 5_000...50_000]
    for (group, count) in expected {
      let stored = await SatelliteFeed(folder: folder).storedElements(of: group)
      let elements = try XCTUnwrap(stored)
      XCTAssertTrue(count.contains(elements.satellites.count), "\(group): \(elements.satellites.count)")
      XCTAssertGreaterThan(elements.downloaded, Date(timeIntervalSince1970: 1_798_156_800), "24 December 2026")
      for satellite in elements.satellites where group == .gps {
        XCTAssertEqual(satellite.semiMajorAxis, 26_560, accuracy: 100)
      }
    }
  }

  func test_feed_prefersTheNewerOfDownloadedAndBundledOrbits() async throws {
    let old = Self.header + Self.geo
    let new = old.replacingOccurrences(of: "2026-12-25", with: "2027-02-25")
    let server = Server()
    let before = await feed(server, bundled: old).storedElements(of: .gps)
    XCTAssertEqual(before?.satellites.count, 1, "bundled ones without any download")
    _ = try await feed(server, bundled: old).elements(of: .gps)
    let downloaded = await feed(server, bundled: old).storedElements(of: .gps)
    XCTAssertEqual(downloaded?.satellites.count, 3)
    let updated = await feed(server, bundled: new).storedElements(of: .gps)
    XCTAssertEqual(updated?.satellites.count, 1, "an update of the app brought newer ones")
  }

  func test_feed_asksOncePerDayWithoutRoomForFiles() async throws {
    try Data().write(to: folder)  // a file where the folder should be
    let server = Server()
    let feed = feed(server)
    for _ in 0..<2 { _ = try await feed.elements(of: .gps) }
    let urls = await server.urls
    XCTAssertEqual(urls.count, 1)
  }

  func test_oldElements_doNotLeadToAbsurdSpeeds() {
    let satellite = ArtificialSatellite(name: "", epoch: 0, revolutions: 15, revolutionsChange: -0.03, eccentricity: 0,
                                        inclination: 53, node: 0, perigee: 0, meanAnomaly: 0)
    let second = 1 / 86_400.0
    let speed = simd_distance(satellite.position(at: 365), satellite.position(at: 365 + second))
    XCTAssertTrue((6...9).contains(speed), "\(speed) km/s")
  }

  func test_feed_keepsStoredOrbitsOffline() async throws {
    let server = Server()
    _ = try await feed(server).elements(of: .geostationary)
    await server.set(isOffline: true)
    let later = feed(server, hoursLater: 10 * 24)
    do {
      _ = try await later.elements(of: .geostationary)
      XCTFail("must fail")
    } catch {}
    let stored = await later.storedElements(of: .geostationary)
    XCTAssertEqual(stored?.satellites.count, 3)
  }

  // MARK: - Scene

  private func makeScene() -> SolarSystemScene {
    let scene = SolarSystemScene(size: CGSize(width: 400, height: 800))
    scene.layout(size: CGSize(width: 400, height: 800), clearArea: CGRect(x: 0, y: 100, width: 400, height: 500))
    let geo = ArtificialSatellite.parse(csv: Self.csv).filter { $0.name == "GEO" }
    scene.satellites = [.geostationary: .init(satellites: geo, downloaded: Date())]
    return scene
  }

  func test_scene_showsSatellitesInTheirTrueDistance() throws {
    let scene = makeScene()
    scene.rate = .minute
    scene.show(.satellites, animated: false)
    for _ in 0..<60 { scene.advance(by: 1.0 / 60) }

    let dot = try XCTUnwrap(scene.satelliteLayer.dots(of: .geostationary).first)
    XCTAssertFalse(scene.satelliteLayer.isHidden)
    XCTAssertEqual(scene.satelliteLayer.alpha, 1, accuracy: 1e-3)
    let distance = Double(hypot(dot.x, dot.y)) * scene.camera2D.kmPerPoint
    // seen from the ecliptic pole the equator is tilted by 23.4°
    XCTAssertTrue((38_600...42_300).contains(distance), "\(distance)")
  }

  func test_scene_hidesSatellitesWhenTimeIsTooFastOrFarAway() {
    let scene = makeScene()
    scene.show(.satellites, animated: false)
    scene.rate = .minute
    XCTAssertNil(scene.satelliteObstacle)
    scene.rate = .day
    XCTAssertEqual(scene.satelliteObstacle, .tooFast)
    for _ in 0..<(20 * 15) { scene.advance(by: 1.0 / 15) }
    XCTAssertTrue(scene.satelliteLayer.isHidden)
    scene.rate = .minute
    XCTAssertEqual(scene.satelliteObstacle, .wrongDate)
    scene.returnToToday()
    XCTAssertNil(scene.satelliteObstacle)
  }

  func test_names_overlapNeitherEachOtherNorTheEdge() {
    let scene = makeScene()
    func ring(_ count: Int, revolutions: Double, inclination: Double) -> SatelliteFeed.Elements {
      let satellites = (0..<count).map {
        ArtificialSatellite(name: "", epoch: scene.days, revolutions: revolutions, eccentricity: 0,
                            inclination: inclination, node: 0, perigee: 0, meanAnomaly: Double($0 * 360 / count))
      }
      return .init(satellites: satellites, downloaded: Date())
    }
    scene.satellites = [.iss: ring(1, revolutions: 15.49, inclination: 51.6), .gps: ring(30, revolutions: 2, inclination: 55),
                        .geostationary: ring(90, revolutions: 1, inclination: 0)]
    scene.rate = .hour
    scene.show(.satellites, animated: false)
    var mostNames = 0
    for _ in 0..<300 {
      scene.advance(by: 1.0 / 30)
      let frames = scene.satelliteLayer.labelFrames
      mostNames = max(mostNames, frames.count)
      for (index, frame) in frames.enumerated() {
        XCTAssertFalse(frames[(index + 1)...].contains { $0.intersects(frame) })
        XCTAssertTrue(CGRect(x: -200, y: -250, width: 400, height: 500).insetBy(dx: -0.5, dy: -0.5).contains(frame))
      }
    }
    XCTAssertEqual(mostNames, 3)
  }

  func test_scene_hidesSatellitesFromFarAway() {
    let scene = makeScene()
    scene.rate = .minute
    scene.show(.innerPlanets, animated: false)
    for _ in 0..<60 { scene.advance(by: 1.0 / 60) }
    XCTAssertTrue(scene.satelliteLayer.isHidden)
  }

  /// All of Starlink has to move within a fraction of a frame.
  func test_thousandsOfSatellites_moveQuickly() {
    let scene = makeScene()
    let many = (0..<10_000).map { index in
      ArtificialSatellite(name: "S", epoch: scene.days, revolutions: 15.06, eccentricity: 0.0001, inclination: 53,
                node: Double(index % 72) * 5, perigee: 90, meanAnomaly: Double(index) * 2.6)
    }
    scene.satellites = [.starlink: .init(satellites: many, downloaded: Date())]
    scene.rate = .minute
    scene.show(.starlink, animated: false)
    scene.advance(by: 1)
    measure { for _ in 0..<60 { scene.advance(by: 1.0 / 60) } }
  }
}
