import SpriteKit
import UIKit
import UIKit.UIGestureRecognizerSubclass
import simd

/// Texts with numbers for the solar system mode.
enum SolarFormat {

  /// "8 min", "4 h 10 min" — the two largest units.
  static func lightTime(_ seconds: Double) -> String {
    let rounded = seconds >= 3_600 ? (seconds / 60).rounded() * 60 : seconds.rounded()
    return Duration.seconds(rounded).formatted(
      .units(allowed: [.days, .hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2))
  }

  /// Three significant digits, without exponent.
  static func number(_ value: Double, digits: Int = 3) -> String {
    value.formatted(.number.precision(.significantDigits(1...digits)))
  }

  /// Kilometres for short, astronomical units for long distances.
  static func length(_ kilometres: Double) -> String {
    let au = kilometres / SolarSystem.astronomicalUnit
    return au >= 0.0995 ? String(localized: "\(number(au)) AU") : String(localized: "\(number(kilometres)) km")
  }
}

/// Full screen mode with our solar system, true to scale.
final class SolarSystemViewController: UIViewController {

  private enum Setting: String {
    case temperature = "solar.temperature"
    case lightRings = "solar.lightRings"
    case heliopause = "solar.heliopause"

    var isOn: Bool {
      get {
        let defaults = UserDefaults.standard
        return defaults.object(forKey: rawValue) == nil ? self == .temperature : defaults.bool(forKey: rawValue)
      }
      nonmutating set { UserDefaults.standard.set(newValue, forKey: rawValue) }
    }
  }

  private let skView = GravitySKView()
  private let scene = SolarSystemScene(size: CGSize(width: 400, height: 800))
  private let onClose: () -> Void

  private let closeButton = DockButton(icon: "chevron.backward", accessibilityLabel: "Back to the simulation")
  private let timeButton = DockButton(icon: "clock", activeIcon: "clock.fill", accessibilityLabel: "Speed of time")
  private let temperatureButton = DockButton(icon: "thermometer.medium", accessibilityLabel: "Temperature and habitable zone")
  private let brightnessButton = DockButton(icon: "sun.max", activeIcon: "sun.max.fill",
                                            accessibilityLabel: "Brightness of the Sun")
  private let lightButton = DockButton(icon: "dot.radiowaves.left.and.right", accessibilityLabel: "Light travel time")
  private let heliopauseButton = DockButton(icon: "circle.dashed", activeIcon: "circle.dashed.inset.filled",
                                            accessibilityLabel: "Solar wind bubble")
  private let satelliteButton = DockButton(image: DockButton.satelliteIcon(), accessibilityLabel: "Satellites")
  private let soundButton = DockButton(icon: "speaker.wave.2", accessibilityLabel: "Sound")

  private let infoPanel = SolarInfoPanel()
  private let picker = SolarTargetPicker()
  private let scaleBar = SolarScaleBar()
  private let dateLabel = UILabel()
  private let slider = UISlider()
  private let brightnessLabel = UILabel()
  private var brightnessGroup: UIVisualEffectView!
  private var bottomArea = UIStackView()
  private var portraitPanel: [NSLayoutConstraint] = []
  private var landscapePanel: [NSLayoutConstraint] = []
  /// As wide as the dock on a narrow screen, otherwise as wide as its content.
  private var narrowPicker: NSLayoutConstraint!
  private var music: SKAudioNode?
  private var hasAppeared = false
  private lazy var tips = TipPresenter(controller: self, steps: [
    .init(tip: .time, anchor: timeButton),
    .init(tip: .brightness, anchor: brightnessButton),
    .init(tip: .lightTime, anchor: lightButton),
    .init(tip: .satellites, anchor: satelliteButton),
  ])

  private let satelliteFeed = SatelliteFeed.shared
  /// Always starts empty: only tapping the switch contacts CelesTrak.
  private var satelliteGroups: Set<SatelliteGroup> = []
  private var satelliteTask: Task<Void, Never>?

  init(onClose: @escaping () -> Void) {
    self.onClose = onClose
    super.init(nibName: nil, bundle: nil)
    // the game stays loaded behind this screen and does not appear anew afterwards
    modalPresentationStyle = .overFullScreen
    modalTransitionStyle = .crossDissolve
  }

  required init?(coder: NSCoder) { fatalError() }

  override var prefersStatusBarHidden: Bool { true }
  override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
    UIDevice.current.userInterfaceIdiom == .phone ? .allButUpsideDown : .all
  }

  // MARK: - Setup

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .black
    skView.frame = view.bounds
    skView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    skView.ignoresSiblingOrder = true
    skView.preferredFramesPerSecond = 120
    view.addSubview(skView)

    setupControls()
    setupLayout()
    setupGestures()

    scene.onUpdate = { [weak self] in self?.updateReadings() }
    scene.onTargetChange = { [weak self] in
      guard let self else { return }
      picker.select(scene.target)
      updateReadings()
    }
    skView.presentScene(scene)
    applySettings()
    applySound()
  }

  private func setupControls() {
    closeButton.addAction(UIAction { [weak self] _ in self?.close() }, for: .touchUpInside)
    soundButton.addAction(UIAction { [weak self] _ in
      let defaults = UserDefaults.standard
      defaults.set(!defaults.bool(forKey: "soundEnabled"), forKey: "soundEnabled")
      self?.applySound()
    }, for: .touchUpInside)

    for (button, setting) in [(temperatureButton, Setting.temperature), (lightButton, .lightRings),
                              (heliopauseButton, .heliopause)] {
      button.addAction(UIAction { [weak self] _ in self?.toggle(setting) }, for: .touchUpInside)
    }

    timeButton.showsMenuAsPrimaryAction = true
    updateTimeMenu()
    satelliteButton.showsMenuAsPrimaryAction = true
    satelliteButton.preferredMenuElementOrder = .fixed
    updateSatelliteMenu()

    slider.minimumValue = Float(log10(SolarSystem.luminosities.lowerBound))
    slider.maximumValue = Float(log10(SolarSystem.luminosities.upperBound))
    slider.value = 0
    slider.minimumTrackTintColor = HUDStyle.ember
    slider.accessibilityLabel = String(localized: "Brightness of the Sun")
    slider.addAction(UIAction { [weak self] _ in self?.brightnessChanged() }, for: .valueChanged)
    brightnessLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
    brightnessLabel.textColor = HUDStyle.idle
    brightnessLabel.textAlignment = .right
    brightnessButton.addAction(UIAction { [weak self] _ in self?.toggleBrightness() }, for: .touchUpInside)
    updateBrightnessLabel()

    picker.onSelect = { [weak self] target in self?.fly(to: target) }

    dateLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    dateLabel.textColor = HUDStyle.idle
    dateLabel.accessibilityIdentifier = "solar.date"
    for label in [dateLabel, scaleBar.label] {
      label.layer.shadowColor = UIColor.black.cgColor
      label.layer.shadowOpacity = 1
      label.layer.shadowRadius = 3
      label.layer.shadowOffset = .zero
    }
  }

  private func setupLayout() {
    let dockButtons = [closeButton, timeButton, temperatureButton, brightnessButton, lightButton, heliopauseButton,
                       satelliteButton, soundButton]
    if min(view.bounds.width, view.bounds.height) < 8 * DockButton.regularWidth + 44 {
      dockButtons.forEach { $0.isCompact = true }
    }
    let dock = HUDStyle.glassGroup(containing: dockButtons, inset: 5)

    brightnessGroup = HUDStyle.glassGroup(containing: [slider, brightnessLabel], inset: 4)
    brightnessGroup.isHidden = true
    let readings = UIStackView(arrangedSubviews: [scaleBar, UIView(), dateLabel])
    readings.alignment = .bottom
    readings.isUserInteractionEnabled = false

    bottomArea = UIStackView(arrangedSubviews: [brightnessGroup, readings, picker, dock])
    bottomArea.axis = .vertical
    bottomArea.alignment = .center
    bottomArea.spacing = 9
    bottomArea.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(bottomArea)
    view.addSubview(infoPanel)

    let safeArea = view.safeAreaLayoutGuide
    let wide = infoPanel.widthAnchor.constraint(equalToConstant: 370)
    wide.priority = .defaultHigh
    portraitPanel = [infoPanel.centerXAnchor.constraint(equalTo: view.centerXAnchor), wide]
    // beside the planet, there is no room for both on top of each other
    landscapePanel = [infoPanel.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor, constant: 10),
                      infoPanel.widthAnchor.constraint(equalToConstant: 250)]
    narrowPicker = picker.widthAnchor.constraint(equalTo: dock.widthAnchor)
    NSLayoutConstraint.activate([
      bottomArea.bottomAnchor.constraint(equalTo: safeArea.bottomAnchor, constant: -12),
      bottomArea.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      slider.leadingAnchor.constraint(equalTo: brightnessGroup.contentView.leadingAnchor, constant: 16),
      brightnessLabel.widthAnchor.constraint(equalToConstant: 88),
      brightnessGroup.heightAnchor.constraint(equalToConstant: 44),
      picker.heightAnchor.constraint(equalToConstant: 42),
      picker.widthAnchor.constraint(lessThanOrEqualTo: safeArea.widthAnchor, constant: -20),
      brightnessGroup.widthAnchor.constraint(equalTo: dock.widthAnchor),
      readings.widthAnchor.constraint(equalTo: dock.widthAnchor),

      infoPanel.topAnchor.constraint(equalTo: safeArea.topAnchor, constant: 8),
      infoPanel.leadingAnchor.constraint(greaterThanOrEqualTo: safeArea.leadingAnchor, constant: 10),
    ])
    arrangePanel()
  }

  private var isLow: Bool { view.bounds.height < 500 }

  private func arrangePanel() {
    narrowPicker.isActive = view.bounds.width < 500
    let (old, new) = isLow ? (portraitPanel, landscapePanel) : (landscapePanel, portraitPanel)
    guard new.contains(where: { !$0.isActive }) else { return }
    NSLayoutConstraint.deactivate(old)
    NSLayoutConstraint.activate(new)
  }

  private func setupGestures() {
    let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
    pan.maximumNumberOfTouches = 1
    skView.addGestureRecognizer(pan)
    // fingers moving side by side tilt, fingers moving apart zoom: whichever
    // is recognized first keeps the touches
    skView.addGestureRecognizer(TiltGestureRecognizer(target: self, action: #selector(handleTilt(_:))))
    skView.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:))))
    skView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap(_:))))
  }

  override func viewWillLayoutSubviews() {
    super.viewWillLayoutSubviews()
    arrangePanel()
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    let bottom = bottomArea.convert(bottomArea.bounds, to: view).minY
    let top = isLow ? view.safeAreaInsets.top : infoPanel.frame.maxY
    let area = CGRect(x: 0, y: top, width: view.bounds.width, height: max(bottom - top, 100))
    scene.layout(size: view.bounds.size, clearArea: area.insetBy(dx: 6, dy: 6))
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    tips.start()
    guard !hasAppeared else { return }
    hasAppeared = true
    // starts among the inner planets and pulls back until Neptune is in view
    scene.show(.innerPlanets, animated: false)
    fly(to: Setting.heliopause.isOn ? .heliosphere : .allPlanets)
  }

  // MARK: - Actions

  private func close() {
    skView.isPaused = true
    satelliteTask?.cancel()
    music?.removeFromParent()
    onClose()
    tips.stop()
    tips.makeWay { [weak self] in self?.dismiss(animated: true) }
  }

  private func fly(to target: SolarSystemScene.Target) {
    scene.show(target, animated: !UIAccessibility.isReduceMotionEnabled)
  }

  private func toggle(_ setting: Setting) {
    setting.isOn.toggle()
    applySettings()
    // the bubble is much larger than the planets' orbits
    if setting == .heliopause {
      if setting.isOn {
        fly(to: .heliosphere)
      } else if scene.target == .heliosphere {
        fly(to: .allPlanets)
      }
    }
  }

  private func applySettings() {
    scene.showsTemperature = Setting.temperature.isOn
    scene.showsLightRings = Setting.lightRings.isOn
    scene.showsHeliopause = Setting.heliopause.isOn
    for (button, setting) in [(temperatureButton, Setting.temperature), (lightButton, .lightRings),
                              (heliopauseButton, .heliopause)] {
      button.setActive(setting.isOn)
      button.accessibilityValue = setting.isOn ? String(localized: "On") : String(localized: "Off")
    }
    updateReadings()
  }

  private func applySound() {
    let enabled = UserDefaults.standard.bool(forKey: "soundEnabled")
    soundButton.setIcon(enabled ? "speaker.wave.2" : "speaker.slash")
    soundButton.accessibilityValue = enabled ? String(localized: "On") : String(localized: "Off")
    music?.removeFromParent()
    music = nil
    guard enabled else { return }
    let node = SKAudioNode(fileNamed: "gravity.m4a")
    node.autoplayLooped = true
    node.isPositional = false
    node.run(.changeVolume(to: 0.5, duration: 0))
    scene.addChild(node)
    music = node
  }

  private func updateTimeMenu() {
    let rates = SolarTimeRate.allCases.map { rate in
      UIAction(title: rate.title, state: rate == scene.rate ? .on : .off) { [weak self] _ in
        self?.scene.rate = rate
        self?.updateTimeMenu()
      }
    }
    let today = UIAction(title: String(localized: "Back to today"), image: UIImage(systemName: "calendar")) {
      [weak self] _ in self?.scene.returnToToday()
    }
    timeButton.menu = UIMenu(children: [UIMenu(options: [.displayInline, .singleSelection], children: rates), today])
    timeButton.accessibilityValue = scene.rate.title
  }

  // MARK: - Satellites

  private func updateSatelliteMenu() {
    let choices: [(title: String, subtitle: String?, groups: Set<SatelliteGroup>)] = [
      (String(localized: "ISS, GPS and geostationary"), nil, SatelliteGroup.basic),
      ("Starlink", String(localized: "Thousands of satellites"), [.starlink]),
    ]
    let actions = choices.map { choice in
      UIAction(title: choice.title, subtitle: choice.subtitle,
               state: satelliteGroups.isSuperset(of: choice.groups) ? .on : .off) { [weak self] _ in
        self?.toggleSatellites(choice.groups)
      }
    }
    satelliteButton.menu = UIMenu(title: String(localized: "Orbit data: U.S. Space Command via CelesTrak"), children: actions)
    satelliteButton.setActive(!satelliteGroups.isEmpty)
    // VoiceOver would have to go through thousands of dots
    skView.accessibilityElementsHidden = !satelliteGroups.isEmpty
    satelliteButton.accessibilityValue = satelliteGroups.isEmpty ? String(localized: "Off") : String(localized: "On")
  }

  private func toggleSatellites(_ groups: Set<SatelliteGroup>) {
    let isOn = !satelliteGroups.isSuperset(of: groups)
    if isOn {
      satelliteGroups.formUnion(groups)
      // orbits are known for the days around today, and in months they would blur
      if scene.satelliteObstacle == .tooFast {
        scene.rate = .minute
        updateTimeMenu()
      }
      if abs(scene.days - SolarSystem.days(of: Date())) > 1 { scene.returnToToday() }
      fly(to: groups == [.starlink] ? .starlink : .satellites)
    } else {
      satelliteGroups.subtract(groups)
      let target: SolarSystemScene.Target = groups == [.starlink] ? .starlink : .satellites
      if scene.target == target {
        fly(to: satelliteGroups.isEmpty ? .body(.earth) : target == .starlink ? .satellites : .starlink)
      }
    }
    updateSatelliteMenu()
    loadSatellites()
  }

  /// Shows the orbits on the device at once and replaces them with those of
  /// today as soon as they are there.
  private func loadSatellites() {
    satelliteTask?.cancel()
    scene.satellites = scene.satellites.filter { satelliteGroups.contains($0.key) }
    updateReadings()
    let groups = SatelliteGroup.allCases.filter(satelliteGroups.contains)
    satelliteTask = Task { [weak self, satelliteFeed] in
      for group in groups where self?.scene.satellites[group] == nil {
        let elements = await satelliteFeed.storedElements(of: group)
        guard let self, !Task.isCancelled else { return }
        scene.satellites[group] = elements
        updateReadings()
      }
      for group in groups {
        let elements = try? await satelliteFeed.elements(of: group)
        guard let self, !Task.isCancelled else { return }
        if let elements, elements.downloaded != scene.satellites[group]?.downloaded {
          scene.satellites[group] = elements
          updateReadings()
        }
      }
    }
  }

  /// What is going on with the satellites, nil if there is nothing to say.
  private func satelliteStatus() -> String? {
    switch scene.satelliteObstacle {
    case .tooFast: return String(localized: "Satellites appear at up to 1 hour per second.")
    case .wrongDate: return String(localized: "Satellite orbits are only known for the days around today.")
    case nil: break
    }
    guard let oldest = scene.satellites.values.map(\.downloaded).min(),
          abs(scene.days - SolarSystem.days(of: oldest)) > SolarSystem.satelliteDays else { return nil }
    let date = oldest.formatted(date: .abbreviated, time: .omitted)
    return String(localized: "Positions approximate, orbit data from \(date)")
  }

  private func satelliteText() -> String {
    var lines: [String] = []
    if let iss = scene.satellites[.iss]?.satellites.first {
      let height = simd_length(iss.position(at: scene.days)) - SolarBody.earth.radius
      lines.append(String(localized: "ISS \(SolarFormat.number(height)) km above the ground"))
    }
    if let gps = scene.satellites[.gps]?.satellites.count, let fixed = scene.satellites[.geostationary]?.satellites.count {
      lines.append(String(localized: "\(gps) GPS and \(fixed) geostationary satellites"))
    }
    if let starlink = scene.satellites[.starlink]?.satellites.count {
      lines.append(String(localized: "\(starlink) Starlink satellites"))
    }
    if let status = satelliteStatus() {
      lines.append(status)
    } else {
      lines.append(String(localized: "Orbits to scale, dots enlarged"))
    }
    return SolarSystemViewController.keepingUnits(lines.joined(separator: "\n"))
  }

  private func toggleBrightness() {
    let show = brightnessGroup.isHidden
    brightnessGroup.isHidden = !show
    brightnessButton.setActive(show || scene.luminosity != 1)
    // the slider moves the habitable zone, so make sure it can be seen
    if show {
      if !Setting.temperature.isOn { toggle(.temperature) }
      if scene.target == .allPlanets || scene.target == .heliosphere { fly(to: .innerPlanets) }
    }
  }

  private func brightnessChanged() {
    // the present sun is easy to find again
    if abs(slider.value) < 0.05, slider.value != 0 {
      slider.value = 0
      if scene.luminosity != 1 { UISelectionFeedbackGenerator().selectionChanged() }
    }
    scene.luminosity = pow(10, Double(slider.value))
    updateBrightnessLabel()
    updateReadings()
  }

  private func updateBrightnessLabel() {
    let text = scene.luminosity == 1
      ? String(localized: "Today")
      : String(localized: "\(SolarFormat.number(scene.luminosity, digits: 2)) ×")
    brightnessLabel.text = text
    slider.accessibilityValue = text
  }

  // MARK: - Gestures

  private func scenePoint(_ point: CGPoint) -> CGPoint {
    CGPoint(x: point.x - scene.anchorPoint.x * view.bounds.width,
            y: (1 - scene.anchorPoint.y) * view.bounds.height - point.y)
  }

  @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
    let translation = recognizer.translation(in: skView)
    guard translation != .zero else { return }
    recognizer.setTranslation(.zero, in: skView)
    scene.pan(by: CGPoint(x: translation.x, y: -translation.y))
  }

  /// Like on a map: two fingers up lay the plane of the orbits flat, two fingers
  /// down return to the view from above.
  @objc private func handleTilt(_ recognizer: UIPanGestureRecognizer) {
    let translation = recognizer.translation(in: skView)
    recognizer.setTranslation(.zero, in: skView)
    scene.tilt(by: -Double(translation.y) * 0.006)
  }

  @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
    guard recognizer.state == .changed else { return }
    scene.zoom(by: recognizer.scale, around: scenePoint(recognizer.location(in: skView)))
    recognizer.scale = 1
  }

  @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
    guard let target = scene.target(at: scenePoint(recognizer.location(in: skView))) else { return }
    fly(to: target)
  }

  // MARK: - Readings

  private func updateReadings() {
    scaleBar.update(kmPerPoint: scene.camera2D.kmPerPoint)
    let date = SolarSystem.date(ofDays: scene.days)
    dateLabel.text = scene.rate.daysPerSecond > 1
      ? date.formatted(.dateTime.month(.abbreviated).year())
      : scene.rate == .day
        ? date.formatted(date: .abbreviated, time: .omitted)
        : date.formatted(date: .abbreviated, time: .shortened)

    if case .body(let body)? = scene.target {
      infoPanel.show(title: body.name, text: description(of: body))
    } else if scene.target == .satellites || scene.target == .starlink {
      infoPanel.show(title: String(localized: "Satellites around the Earth"), text: satelliteText())
    } else {
      infoPanel.show(title: String(localized: "Solar system to scale"), text: overviewText())
    }
  }

  private func overviewText() -> String {
    let scale = Double(traitCollection.displayScale)
    let pixels = 2 * SolarBody.earth.radius / scene.camera2D.kmPerPoint * scale
    if scene.target == .heliosphere {
      return String(localized: "The solar wind blows a bubble into interstellar space. It ends about 120 AU from the Sun. Its true shape is not known exactly.")
    }
    guard pixels < 2 else {
      return String(localized: "Sizes and distances share the same scale. Tap a planet to fly there.")
    }
    return String(localized: "Sizes and distances share the same scale. Here the Earth measures only \(SolarFormat.number(pixels, digits: 1)) pixels, so dots and rings mark the planets.")
  }

  private func description(of body: SolarBody) -> String {
    let diameter = (2 * body.radius).formatted(.number.precision(.fractionLength(0)).grouping(.automatic))
    guard let parent = body.parent, let position = scene.positions[body] else {
      return String(localized: "\(diameter) km across, 109 times as wide as the Earth.\nLight needs \(SolarFormat.lightTime(SolarSystem.lightTime(SolarSystem.astronomicalUnit))) to get from here to the Earth.")
    }
    let distance = simd_length(position)
    let celsius = SolarSystem.temperature(distance: distance, luminosity: scene.luminosity)
      .formatted(.number.precision(.fractionLength(0)))
    var lines: [String]
    if body.isMoon, let center = scene.positions[parent] {
      let range = SolarFormat.number(simd_distance(position, center))
      lines = [String(localized: "\(diameter) km across, \(range) km from \(parent.name)")]
    } else {
      let au = (distance / SolarSystem.astronomicalUnit).formatted(.number.precision(.fractionLength(2)))
      lines = [String(localized: "\(diameter) km across, \(au) AU from the Sun")]
    }
    lines.append(String(localized: "Sunlight takes \(SolarFormat.lightTime(SolarSystem.lightTime(distance))) and alone\nwarms it to about \(celsius) °C"))
    if SolarSystem.habitableZone(luminosity: scene.luminosity).contains(distance / SolarSystem.astronomicalUnit) {
      lines.append(String(localized: "In the habitable zone"))
    }
    if body == .earth, !satelliteGroups.isEmpty, let status = satelliteStatus() { lines.append(status) }
    return SolarSystemViewController.keepingUnits(lines.joined(separator: "\n"))
  }

  /// Number and unit stay on the same line.
  private static func keepingUnits(_ text: String) -> String {
    text.replacing(/(\d) (km|AU|AE|°C)/) { "\($0.1)\u{A0}\($0.2)" }
  }
}

// MARK: - TiltGestureRecognizer

/// Two fingers moving up or down side by side. As long as only one of them
/// moves, or they move apart, this waits and the pinch can take the touches.
final class TiltGestureRecognizer: UIPanGestureRecognizer {

  private var starts: [(touch: UITouch, point: CGPoint)] = []

  override init(target: Any?, action: Selector?) {
    super.init(target: target, action: action)
    minimumNumberOfTouches = 2
    maximumNumberOfTouches = 2
  }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
    for touch in touches where !starts.contains(where: { $0.touch === touch }) {
      starts.append((touch, touch.location(in: view)))
    }
    super.touchesBegan(touches, with: event)
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
    // the pan can only begin with a movement it gets to know about
    guard state != .possible || TiltGestureRecognizer.isTilt(moves) else { return }
    super.touchesMoved(touches, with: event)
  }

  // a second finger that lands a little later is reported twice, and the first
  // report ends at once
  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
    super.touchesEnded(touches, with: event)
    starts.removeAll { touches.contains($0.touch) }
  }

  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
    super.touchesCancelled(touches, with: event)
    starts.removeAll { touches.contains($0.touch) }
  }

  override func reset() {
    super.reset()
    starts = []
  }

  private var moves: [CGVector] {
    starts.map { start in
      let point = start.touch.location(in: view)
      return CGVector(dx: point.x - start.point.x, dy: point.y - start.point.y)
    }
  }

  /// Whether fingers that moved this far mean to tilt. A resting finger
  /// trembles a little, and one of two moving fingers may lag behind.
  static func isTilt(_ moves: [CGVector]) -> Bool {
    guard moves.count == 2 else { return false }
    let (first, second) = (moves[0], moves[1])
    return first.dy * second.dy > 0 && min(abs(first.dy), abs(second.dy)) > 3
      && abs(first.dy + second.dy) > abs(first.dx + second.dx)
  }
}

// MARK: - SolarInfoPanel

/// Glass panel at the top with the name and the numbers of what is in view.
private final class SolarInfoPanel: UIVisualEffectView {

  private let titleLabel = UILabel()
  private let textLabel = UILabel()

  init() {
    let effect = UIGlassEffect()
    effect.tintColor = HUDStyle.glassTint
    super.init(effect: effect)
    translatesAutoresizingMaskIntoConstraints = false
    cornerConfiguration = .uniformCorners(radius: 18)
    overrideUserInterfaceStyle = .dark
    isUserInteractionEnabled = false

    titleLabel.font = .preferredFont(forTextStyle: .headline)
    titleLabel.textColor = .white
    titleLabel.accessibilityIdentifier = "solar.title"
    textLabel.font = .preferredFont(forTextStyle: .footnote)
    textLabel.textColor = UIColor.white.withAlphaComponent(0.85)
    let stack = UIStackView(arrangedSubviews: [titleLabel, textLabel])
    for label in [titleLabel, textLabel] {
      label.numberOfLines = 0
      label.textAlignment = .center
      label.adjustsFontForContentSizeCategory = true
    }
    stack.axis = .vertical
    stack.spacing = 2
    stack.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 9),
      stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
      stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
      stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
    ])
  }

  required init?(coder: NSCoder) { fatalError() }

  func show(title: String, text: String) {
    if titleLabel.text != title { titleLabel.text = title }
    if textLabel.text != text { textLabel.text = text }
  }
}

// MARK: - SolarScaleBar

/// A line with a round length, like on a map.
private final class SolarScaleBar: UIView {

  let label = UILabel()
  private let line = CAShapeLayer()

  init() {
    super.init(frame: .zero)
    label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    label.textColor = HUDStyle.idle
    label.translatesAutoresizingMaskIntoConstraints = false
    addSubview(label)
    line.strokeColor = HUDStyle.idle.cgColor
    line.fillColor = nil
    line.lineWidth = 1.5
    layer.addSublayer(line)
    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: 130),
      heightAnchor.constraint(equalToConstant: 24),
      label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
      label.topAnchor.constraint(equalTo: topAnchor),
    ])
  }

  required init?(coder: NSCoder) { fatalError() }

  func update(kmPerPoint: Double) {
    let longest = 120 * kmPerPoint
    let au = SolarSystem.astronomicalUnit
    let length = longest >= 0.1 * au
      ? SolarScale.roundValue(below: longest / au) * au
      : SolarScale.roundValue(below: longest)
    label.text = SolarFormat.length(length)
    let width = CGFloat(length / kmPerPoint)
    let path = UIBezierPath()
    path.move(to: CGPoint(x: 1, y: 18))
    path.addLine(to: CGPoint(x: 1, y: 23))
    path.addLine(to: CGPoint(x: 1 + width, y: 23))
    path.addLine(to: CGPoint(x: 1 + width, y: 18))
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    line.path = path.cgPath
    CATransaction.commit()
  }
}

// MARK: - SolarTargetPicker

/// Row of destinations: the overviews, the sun and every planet.
private final class SolarTargetPicker: UIView {

  var onSelect: ((SolarSystemScene.Target) -> Void)?

  private let scrollView = UIScrollView()
  private var buttons: [(target: SolarSystemScene.Target, button: UIButton)] = []

  init() {
    super.init(frame: .zero)
    let effect = UIGlassEffect()
    effect.tintColor = HUDStyle.glassTint
    let glass = UIVisualEffectView(effect: effect)
    glass.overrideUserInterfaceStyle = .dark
    glass.cornerConfiguration = .capsule()
    glass.clipsToBounds = true
    glass.translatesAutoresizingMaskIntoConstraints = false
    addSubview(glass)

    let targets: [(SolarSystemScene.Target, String, UIColor?)] = [
      (.allPlanets, String(localized: "All planets"), nil),
      (.innerPlanets, String(localized: "Inner planets"), nil),
    ] + ([.sun] + SolarBody.planets).map { (.body($0), $0.name, $0.markerColor) }
    for (target, title, color) in targets {
      let button = UIButton(primaryAction: UIAction { [weak self] _ in self?.onSelect?(target) })
      var configuration = UIButton.Configuration.plain()
      configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 9, bottom: 0, trailing: 9)
      configuration.attributedTitle = AttributedString(title, attributes: AttributeContainer([
        .font: UIFont.systemFont(ofSize: 14, weight: .medium),
      ]))
      configuration.imagePadding = 5
      if let color { configuration.image = SolarTargetPicker.disc(color) }
      configuration.baseForegroundColor = HUDStyle.idle
      button.configuration = configuration
      button.setContentCompressionResistancePriority(.required, for: .horizontal)
      buttons.append((target, button))
    }

    let stack = UIStackView(arrangedSubviews: buttons.map(\.button))
    stack.translatesAutoresizingMaskIntoConstraints = false
    scrollView.translatesAutoresizingMaskIntoConstraints = false
    scrollView.showsHorizontalScrollIndicator = false
    scrollView.contentInset = UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
    scrollView.addSubview(stack)
    glass.contentView.addSubview(scrollView)
    let fitting = widthAnchor.constraint(equalTo: stack.widthAnchor, constant: 16)
    // below the resistance of the names against being squeezed
    fitting.priority = UILayoutPriority(500)
    NSLayoutConstraint.activate([
      fitting,
      glass.topAnchor.constraint(equalTo: topAnchor),
      glass.leadingAnchor.constraint(equalTo: leadingAnchor),
      glass.bottomAnchor.constraint(equalTo: bottomAnchor),
      glass.trailingAnchor.constraint(equalTo: trailingAnchor),
      scrollView.topAnchor.constraint(equalTo: glass.contentView.topAnchor),
      scrollView.leadingAnchor.constraint(equalTo: glass.contentView.leadingAnchor),
      scrollView.bottomAnchor.constraint(equalTo: glass.contentView.bottomAnchor),
      scrollView.trailingAnchor.constraint(equalTo: glass.contentView.trailingAnchor),
      stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
      stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
      stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
      stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
      stack.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
    ])
  }

  required init?(coder: NSCoder) { fatalError() }

  func select(_ selected: SolarSystemScene.Target?) {
    for (target, button) in buttons {
      let isSelected = target == selected
      button.configuration?.baseForegroundColor = isSelected ? HUDStyle.sun : HUDStyle.idle
      button.accessibilityTraits = isSelected ? [.button, .selected] : .button
      if isSelected {
        scrollView.scrollRectToVisible(button.frame.insetBy(dx: -40, dy: 0), animated: true)
      }
    }
  }

  private static func disc(_ color: UIColor) -> UIImage {
    UIGraphicsImageRenderer(size: CGSize(width: 9, height: 9)).image { _ in
      color.setFill()
      UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: 9, height: 9)).fill()
    }.withRenderingMode(.alwaysOriginal)
  }
}
