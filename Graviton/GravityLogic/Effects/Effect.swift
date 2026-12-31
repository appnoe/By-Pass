import Foundation

/// The optional cosmic effects. Each one is switched on and off separately in
/// the effects menu; all of them are off by default.
enum Effect: String, CaseIterable, Sendable {
  case fixedSuns
  case collisions
  case tides
  case comets
  case asteroids
  case blackHole
  case supernova
  case gravitationalWaves
  case spacetimeGrid
  case wormhole
  case antigravity
  case fingerGravity
  case timeReversal
  case impactFeedback

  var defaultsKey: String { "effect.\(rawValue)" }

  /// In the order in which the menu shows them, four in a row.
  static var groups: [(title: String, effects: [Effect])] {
    [
      (String(localized: "Suns"), [.fixedSuns, .blackHole, .supernova, .antigravity]),
      (String(localized: "Planets"), [.collisions, .tides, .comets, .asteroids]),
      (String(localized: "Space and time"), [.gravitationalWaves, .spacetimeGrid, .wormhole, .timeReversal]),
      (String(localized: "Controls"), [.fingerGravity, .impactFeedback]),
    ]
  }

  var title: String { tileTitle.replacing("\u{AD}", with: "") }

  /// With soft hyphens where a long word may be divided.
  var tileTitle: String {
    switch self {
    case .fixedSuns:          String(localized: "Stationary suns")
    case .collisions:         String(localized: "Shattering planets")
    case .tides:              String(localized: "Tidal forces")
    case .comets:             String(localized: "Comets")
    case .asteroids:          String(localized: "Asteroid showers")
    case .blackHole:          String(localized: "Black hole")
    case .supernova:          String(localized: "Supernova")
    case .gravitationalWaves: String(localized: "Gravitational waves")
    case .spacetimeGrid:      String(localized: "Curved spacetime")
    case .wormhole:           String(localized: "Wormhole")
    case .antigravity:        String(localized: "Antigravity")
    case .fingerGravity:      String(localized: "Finger gravity")
    case .timeReversal:       String(localized: "Time reversal")
    case .impactFeedback:     String(localized: "Impact sound and vibration")
    }
  }

  var explanation: String {
    switch self {
    case .fixedSuns:          String(localized: "Two or three suns stay in place instead of orbiting each other. They send out no gravitational waves meanwhile.")
    case .collisions:         String(localized: "Colliding planets merge, lose chunks or shatter, depending on their speed.")
    case .tides:              String(localized: "Planets too close to a sun are stretched and torn into a stream of debris.")
    case .comets:             String(localized: "Comets pass by. Their tails point away from the sun and grow near it.")
    case .asteroids:          String(localized: "Every now and then a swarm of asteroids crosses the system.")
    case .blackHole:          String(localized: "Suns become black holes that bend starlight and swallow planets.")
    case .supernova:          String(localized: "Touch and hold a sun until it explodes. Does not work on black holes.")
    case .gravitationalWaves: String(localized: "Two or three suns spiral inwards, send out waves that bend space and merge.")
    case .spacetimeGrid:      String(localized: "A grid shows how suns and planets dent space.")
    case .wormhole:           String(localized: "Two linked portals. Drag them to where you want them.")
    case .antigravity:        String(localized: "One sun repels instead of attracting.")
    case .fingerGravity:      String(localized: "Hold a finger still and everything is pulled towards it.")
    case .timeReversal:       String(localized: "Adds a button. Hold it to run up to 15 seconds backwards.")
    case .impactFeedback:     String(localized: "Deep rumble and vibration when something explodes.")
    }
  }

  var symbolName: String {
    switch self {
    case .fixedSuns:          "pin.fill"
    case .collisions:         "burst.fill"
    case .tides:              "water.waves"
    case .comets:             "moon.stars.fill"
    case .asteroids:          "cloud.hail.fill"
    case .blackHole:          "circle.circle.fill"
    case .supernova:          "sun.max.fill"
    case .gravitationalWaves: "dot.radiowaves.left.and.right"
    case .spacetimeGrid:      "grid"
    case .wormhole:           "tornado"
    case .antigravity:        "arrow.up.left.and.arrow.down.right"
    case .fingerGravity:      "hand.point.up.left.fill"
    case .timeReversal:       "backward.fill"
    case .impactFeedback:     "iphone.radiowaves.left.and.right"
    }
  }

  static func enabled(in defaults: UserDefaults = .standard) -> Set<Effect> {
    Set(allCases.filter { defaults.bool(forKey: $0.defaultsKey) })
  }

  func setEnabled(_ enabled: Bool, in defaults: UserDefaults = .standard) {
    defaults.set(enabled, forKey: defaultsKey)
  }
}
