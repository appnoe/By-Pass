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

  /// At the same place and with the same symbol as the button that opened this screen.
  private let closeButton = DockButton(image: DockButton.solarSystemIcon(), accessibilityLabel: "Back to the simulation")
  private let timeButton = SolarTimeButton()
  private let viewButton = DockButton(icon: "square.3.layers.3d", accessibilityLabel: "View")
  private let soundButton = DockButton(icon: "speaker.wave.2", accessibilityLabel: "Sound")
  private let infoButton = DockButton(icon: "info.circle", accessibilityLabel: "Info")

  private let infoPanel = SolarInfoPanel()
  private let picker = SolarTargetPicker()
  private let pickerDivider = HUDStyle.divider(isVertical: false)
  private let viewMenu = SolarViewMenu()
  private var bottomArea = UIStackView()
  private var portraitPanel: [NSLayoutConstraint] = []
  private var landscapePanel: [NSLayoutConstraint] = []
  private var music: SKAudioNode?
  private var hasAppeared = false
  /// Speed of time to return to after a visit to moons or James Webb.
  private var rateBeforeMoons: SolarTimeRate?
  private lazy var tips = TipPresenter(controller: self, steps: [
    .init(tip: .view, anchor: viewButton),
    // these wait until the view menu is open
    .init(tip: .satellites, anchor: viewMenu.satelliteTile),
    .init(tip: .webb, anchor: viewMenu.webbTile),
    .init(tip: .lightTime, anchor: viewMenu.lightTile),
    .init(tip: .heliopause, anchor: viewMenu.heliopauseTile),
    .init(tip: .temperature, anchor: viewMenu.temperatureTile),
    .init(tip: .brightness, anchor: viewMenu.slider),
    .init(tip: .time, anchor: timeButton, target: timeButton.content),
  ], openMenu: { [weak self] in
    guard let self, !viewMenu.isHidden else { return nil }
    return viewMenu
  })

  private let satelliteFeed = SatelliteFeed.shared
  /// Always starts empty: only tapping the switch contacts our server.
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

    infoButton.addAction(UIAction { [weak self] _ in self?.showInfo() }, for: .touchUpInside)
    viewButton.addAction(UIAction { [weak self] _ in self?.toggleViewMenu() }, for: .touchUpInside)
    viewButton.accessibilityExpandedStatus = .collapsed
    closeButton.setActive(true)

    for (tile, setting) in settingTiles {
      tile.addAction(UIAction { [weak self] _ in self?.toggle(setting) }, for: .touchUpInside)
    }
    for (tile, groups) in satelliteTiles {
      tile.addAction(UIAction { [weak self] _ in self?.toggleSatellites(groups) }, for: .touchUpInside)
    }

    viewMenu.webbTile.addAction(UIAction { [weak self] _ in self?.toggleWebb() }, for: .touchUpInside)
    viewMenu.webbTile.isSelected = false

    timeButton.showsMenuAsPrimaryAction = true
    updateTimeMenu()
    updateSatelliteTiles()

    let slider = viewMenu.slider
    slider.minimumValue = Float(log10(SolarSystem.luminosities.lowerBound))
    slider.maximumValue = Float(log10(SolarSystem.luminosities.upperBound))
    slider.value = 0
    slider.addAction(UIAction { [weak self] _ in self?.brightnessChanged() }, for: .valueChanged)
    updateBrightnessLabel()

    picker.onSelect = { [weak self] target in self?.travel(to: target) }
  }

  private var settingTiles: [(HUDTile, Setting)] {
    [(viewMenu.temperatureTile, .temperature), (viewMenu.lightTile, .lightRings), (viewMenu.heliopauseTile, .heliopause)]
  }

  private var satelliteTiles: [(HUDTile, Set<SatelliteGroup>)] {
    [(viewMenu.satelliteTile, SatelliteGroup.basic), (viewMenu.starlinkTile, [.starlink])]
  }

  private func setupLayout() {
    let tools = UIStackView(arrangedSubviews: [timeButton, viewButton, soundButton, infoButton,
                                               HUDStyle.divider(isVertical: true), closeButton])
    tools.alignment = .center
    tools.spacing = 2
    let content = UIStackView(arrangedSubviews: [picker, pickerDivider, tools])
    content.axis = .vertical
    content.spacing = 3
    let panel = HUDStyle.glassPanel(containing: content)
    panel.accessibilityIdentifier = "solar.controls"

    viewMenu.isHidden = true
    bottomArea = UIStackView(arrangedSubviews: [viewMenu, panel])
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
    let pickerHeight = picker.heightAnchor.constraint(equalToConstant: 42)
    // gives way while the row is hidden
    pickerHeight.priority = UILayoutPriority(999)
    NSLayoutConstraint.activate([
      bottomArea.bottomAnchor.constraint(equalTo: safeArea.bottomAnchor, constant: -12),
      bottomArea.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      pickerHeight,
      panel.widthAnchor.constraint(lessThanOrEqualTo: safeArea.widthAnchor, constant: -20),
      viewMenu.widthAnchor.constraint(lessThanOrEqualTo: safeArea.widthAnchor, constant: -20),

      infoPanel.topAnchor.constraint(equalTo: safeArea.topAnchor, constant: 8),
      infoPanel.leadingAnchor.constraint(greaterThanOrEqualTo: safeArea.leadingAnchor, constant: 10),
    ])
    arrangePanel()
  }

  private var isLow: Bool { view.bounds.height < 500 }

  private func arrangePanel() {
    viewMenu.isLow = isLow
    // there is no room for all of them on top of each other
    let isCramped = isLow && !viewMenu.isHidden
    for row in [infoPanel, picker, pickerDivider] where row.isHidden != isCramped { row.isHidden = isCramped }
    let isCompact = view.bounds.width < 360
    [viewButton, soundButton, infoButton, closeButton].forEach { $0.isCompact = isCompact }
    timeButton.showsSymbol = !isCompact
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
    let area = CGRect(x: 0, y: top, width: view.bounds.width, height: max(bottom - top, 60))
    scene.layout(size: view.bounds.size, clearArea: area.insetBy(dx: 6, dy: 6))
  }

  override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
    super.viewWillTransition(to: size, with: coordinator)
    coordinator.animate(alongsideTransition: nil) { [weak self] _ in self?.fitTarget() }
  }

  /// Fits what is in view into the area that the controls leave free now, unless
  /// the user has chosen another section.
  private func fitTarget() {
    guard hasAppeared, scene.isFitted, let target = scene.target else { return }
    fly(to: target)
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

  /// Flies to a place the user has picked. Moons need days or only hours for an
  /// orbit: time slows down there until the user leaves again.
  private func travel(to target: SolarSystemScene.Target) {
    let wanted = rateBeforeMoons ?? scene.rate
    let isTooFast = wanted.daysPerSecond > target.fastestRate.daysPerSecond
    rateBeforeMoons = isTooFast ? wanted : nil
    let rate = isTooFast ? target.fastestRate : wanted
    if rate != scene.rate {
      scene.rate = rate
      updateTimeMenu()
    }
    fly(to: target)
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

  private func toggleWebb() {
    scene.showsWebb.toggle()
    viewMenu.webbTile.isSelected = scene.showsWebb
    if scene.showsWebb {
      if !scene.webbLayer.isKnown(at: scene.days) { scene.returnToToday() }
      travel(to: .webb)
    } else if scene.target == .webb {
      travel(to: .body(.earth))
    }
  }

  private func applySettings() {
    scene.showsTemperature = Setting.temperature.isOn
    scene.showsLightRings = Setting.lightRings.isOn
    scene.showsHeliopause = Setting.heliopause.isOn
    for (tile, setting) in settingTiles { tile.isSelected = setting.isOn }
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
        self?.rateBeforeMoons = nil
        self?.updateTimeMenu()
      }
    }
    let today = UIAction(title: String(localized: "Back to today"), image: UIImage(systemName: "calendar")) {
      [weak self] _ in self?.scene.returnToToday()
    }
    timeButton.menu = UIMenu(children: [UIMenu(options: [.displayInline, .singleSelection], children: rates), today])
    updateReadings()
  }

  // MARK: - Satellites

  private func updateSatelliteTiles() {
    for (tile, groups) in satelliteTiles { tile.isSelected = satelliteGroups.isSuperset(of: groups) }
    // VoiceOver would have to go through thousands of dots
    skView.accessibilityElementsHidden = !satelliteGroups.isEmpty
  }

  private func toggleSatellites(_ groups: Set<SatelliteGroup>) {
    let isOn = !satelliteGroups.isSuperset(of: groups)
    if isOn {
      satelliteGroups.formUnion(groups)
      rateBeforeMoons = nil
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
    updateSatelliteTiles()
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
        if let elements, elements.downloaded > scene.satellites[group]?.downloaded ?? .distantPast {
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

  private func webbText() -> String {
    guard let distance = scene.webbLayer.distance(at: scene.days) else {
      guard let days = scene.webbLayer.knownDays else { return "" }
      let format = Date.FormatStyle.dateTime.month(.wide).year()
      let (start, end) = (SolarSystem.date(ofDays: days.lowerBound), SolarSystem.date(ofDays: days.upperBound))
      return String(localized: "Its path is only known from \(start.formatted(format)) to \(end.formatted(format)).")
    }
    let time = SolarFormat.lightTime(SolarSystem.lightTime(distance))
    return SolarSystemViewController.keepingUnits([
      String(localized: "\(SolarFormat.number(distance)) km from the Earth, signals take \(time)"),
      String(localized: "It circles the point L2 about twice a year. L2 moves around the Sun together with the Earth."),
      String(localized: "Path to scale, dot enlarged"),
    ].joined(separator: "\n"))
  }

  private func toggleViewMenu() {
    let show = viewMenu.isHidden
    viewMenu.isHidden = !show
    viewButton.setActive(show)
    viewButton.accessibilityExpandedStatus = show ? .expanded : .collapsed
    if show {
      viewMenu.alpha = 0
      UIView.animate(withDuration: 0.2) { self.viewMenu.alpha = 1 }
    }
    view.setNeedsLayout()
    view.layoutIfNeeded()
    fitTarget()
    UIAccessibility.post(notification: .layoutChanged, argument: show ? viewMenu.temperatureTile : viewButton)
  }

  private func showInfo() {
    let info = InfoSheetViewController()
    info.modalPresentationStyle = .pageSheet
    if let sheet = info.sheetPresentationController {
      sheet.detents = [.large()]
      sheet.prefersGrabberVisible = true
      sheet.preferredCornerRadius = 24
    }
    tips.makeWay { [weak self] in self?.present(info, animated: true) }
  }

  private func brightnessChanged() {
    // the slider moves the habitable zone, so make sure it can be seen
    if !Setting.temperature.isOn { toggle(.temperature) }
    if scene.target == .allPlanets || scene.target == .heliosphere { fly(to: .innerPlanets) }

    let slider = viewMenu.slider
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
    viewMenu.brightnessLabel.text = text
    viewMenu.slider.accessibilityValue = text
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
    travel(to: target)
  }

  // MARK: - Readings

  private func updateReadings() {
    infoPanel.scaleBar.update(kmPerPoint: scene.camera2D.kmPerPoint)
    let date = SolarSystem.date(ofDays: scene.days)
    let dateText = scene.rate.daysPerSecond > 1
      ? date.formatted(.dateTime.month(.abbreviated).year())
      : scene.rate == .day
        ? date.formatted(date: .abbreviated, time: .omitted)
        : date.formatted(date: .abbreviated, time: .shortened)
    timeButton.show(date: dateText, rate: scene.rate.title)

    if case .body(let body)? = scene.target {
      infoPanel.show(title: body.name, text: description(of: body))
    } else if case .moons(let planet)? = scene.target {
      let title = planet.moons.count == 1
        ? String(localized: "\(planet.name) and its moon")
        : String(localized: "\(planet.name) and its moons")
      infoPanel.show(title: title, text: moonsText(of: planet))
    } else if scene.target == .satellites || scene.target == .starlink {
      infoPanel.show(title: String(localized: "Satellites around the Earth"), text: satelliteText())
    } else if scene.target == .webb {
      infoPanel.show(title: String(localized: "James Webb Space Telescope"), text: webbText())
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

  private func moonsText(of planet: SolarBody) -> String {
    var lines = [String(localized: "Sizes and distances share the same scale. Tap a moon to fly there.")]
    switch planet {
    case .earth, .mars: break
    case .saturn: lines.append(String(localized: "Iapetus orbits farther out. The many small moons are not shown."))
    default: lines.append(String(localized: "The many small moons are not shown."))
    }
    return lines.joined(separator: "\n")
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
      if scene.isCovered(body) { lines.append(String(localized: "Right now behind \(parent.name)")) }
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

/// Glass panel at the top with the name and the numbers of what is in view and
/// the scale of the map.
private final class SolarInfoPanel: UIVisualEffectView {

  private let titleLabel = UILabel()
  private let textLabel = UILabel()
  let scaleBar = SolarScaleBar()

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
    stack.addArrangedSubview(scaleBar)
    stack.setCustomSpacing(6, after: textLabel)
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
    label.accessibilityIdentifier = "solar.scale"
    label.translatesAutoresizingMaskIntoConstraints = false
    addSubview(label)
    line.strokeColor = HUDStyle.idle.cgColor
    line.fillColor = nil
    line.lineWidth = 1.5
    layer.addSublayer(line)
    NSLayoutConstraint.activate([
      heightAnchor.constraint(equalToConstant: 24),
      label.centerXAnchor.constraint(equalTo: centerXAnchor),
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
    path.move(to: CGPoint(x: -width / 2, y: 18))
    path.addLine(to: CGPoint(x: -width / 2, y: 23))
    path.addLine(to: CGPoint(x: width / 2, y: 23))
    path.addLine(to: CGPoint(x: width / 2, y: 18))
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    line.path = path.cgPath
    CATransaction.commit()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    line.position = CGPoint(x: bounds.midX, y: 0)
    CATransaction.commit()
  }
}

// MARK: - SolarTimeButton

/// Shows the date and how fast time passes; the menu changes both.
private final class SolarTimeButton: MenuButton {

  private let symbolView = UIImageView(image: UIImage(systemName: "clock"))
  private let dateLabel = UILabel()
  private let rateLabel = UILabel()
  /// Clock, date and rate, often much narrower than the button.
  let content = UIStackView()

  var showsSymbol = true { didSet { symbolView.isHidden = !showsSymbol } }

  init() {
    super.init(frame: .zero)
    accessibilityLabel = String(localized: "Speed of time")
    accessibilityIdentifier = "solar.time"
    symbolView.tintColor = HUDStyle.idle
    symbolView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)
    symbolView.setContentHuggingPriority(.required, for: .horizontal)
    symbolView.setContentCompressionResistancePriority(.required, for: .horizontal)
    dateLabel.font = .monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
    dateLabel.textColor = .white
    rateLabel.font = .systemFont(ofSize: 12)
    rateLabel.textColor = UIColor.white.withAlphaComponent(0.65)
    for label in [dateLabel, rateLabel] {
      label.adjustsFontSizeToFitWidth = true
      label.minimumScaleFactor = 0.6
      label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }
    let texts = UIStackView(arrangedSubviews: [dateLabel, rateLabel])
    texts.axis = .vertical
    let row = content
    row.addArrangedSubview(symbolView)
    row.addArrangedSubview(texts)
    row.alignment = .center
    row.spacing = 8
    row.isUserInteractionEnabled = false
    row.translatesAutoresizingMaskIntoConstraints = false
    addSubview(row)
    // takes all the room that the other buttons leave
    setContentHuggingPriority(.defaultLow, for: .horizontal)
    NSLayoutConstraint.activate([
      heightAnchor.constraint(equalToConstant: 46),
      row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
      row.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4),
      row.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
  }

  required init?(coder: NSCoder) { fatalError() }

  override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.5 : 1 } }

  func show(date: String, rate: String) {
    guard dateLabel.text != date || rateLabel.text != rate else { return }
    dateLabel.text = date
    rateLabel.text = rate
    accessibilityValue = "\(date), \(rate)"
  }
}

// MARK: - SolarTargetPicker

/// Row of destinations: the overviews, the sun and every planet, followed by
/// the moons of the planet that is in view. Fades out where more of them can be
/// scrolled into view.
private final class SolarTargetPicker: UIView, UIScrollViewDelegate {

  var onSelect: ((SolarSystemScene.Target) -> Void)?

  private let scrollView = UIScrollView()
  private let fade = CAGradientLayer()
  private var buttons: [(target: SolarSystemScene.Target, button: UIButton)] = []
  /// Not a stack view: that would give every name the room of the longest one.
  private let row = UIView()
  private var rowConstraints: [NSLayoutConstraint] = []
  /// The planet whose moons are listed.
  private var expanded: SolarBody?

  init() {
    super.init(frame: .zero)
    fade.startPoint = CGPoint(x: 0, y: 0.5)
    fade.endPoint = CGPoint(x: 1, y: 0.5)
    layer.mask = fade

    row.translatesAutoresizingMaskIntoConstraints = false
    fillRow()
    scrollView.translatesAutoresizingMaskIntoConstraints = false
    scrollView.showsHorizontalScrollIndicator = false
    scrollView.contentInset = UIEdgeInsets(top: 0, left: 4, bottom: 0, right: 4)
    scrollView.delegate = self
    scrollView.addSubview(row)
    addSubview(scrollView)
    let fitting = widthAnchor.constraint(equalTo: row.widthAnchor, constant: 8)
    // below the resistance of the names against being squeezed
    fitting.priority = UILayoutPriority(500)
    NSLayoutConstraint.activate([
      fitting,
      scrollView.topAnchor.constraint(equalTo: topAnchor),
      scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
      scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
      scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
      row.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
      row.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
      row.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
      row.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
      row.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
    ])
  }

  required init?(coder: NSCoder) { fatalError() }

  /// Puts the buttons side by side. Those that stay keep their button.
  private func fillRow() {
    var targets: [(SolarSystemScene.Target, String, UIColor?)] = [
      (.allPlanets, String(localized: "All planets"), nil),
      (.innerPlanets, String(localized: "Inner planets"), nil),
    ]
    for body in [.sun] + SolarBody.planets {
      targets.append((.body(body), body.name, body.markerColor))
      guard body == expanded, !body.moons.isEmpty else { continue }
      let title = body.moons.count == 1 ? String(localized: "With moon") : String(localized: "With moons")
      targets.append((.moons(body), title, nil))
      targets += body.moons.map { (.body($0), $0.name, $0.markerColor) }
    }
    let old = buttons
    buttons = targets.map { target, title, color in
      (target, old.first { $0.target == target }?.button ?? makeButton(target, title: title, color: color))
    }

    NSLayoutConstraint.deactivate(rowConstraints)
    rowConstraints = []
    for (target, button) in old where !buttons.contains(where: { $0.target == target }) { button.removeFromSuperview() }
    var previousEdge = row.leadingAnchor
    for (_, button) in buttons {
      if button.superview == nil { row.addSubview(button) }
      rowConstraints += [
        button.leadingAnchor.constraint(equalTo: previousEdge),
        button.topAnchor.constraint(equalTo: row.topAnchor),
        button.bottomAnchor.constraint(equalTo: row.bottomAnchor),
      ]
      previousEdge = button.trailingAnchor
    }
    rowConstraints.append(previousEdge.constraint(equalTo: row.trailingAnchor))
    NSLayoutConstraint.activate(rowConstraints)
    // VoiceOver would read new buttons last
    row.accessibilityElements = buttons.map(\.button)
  }

  private func makeButton(_ target: SolarSystemScene.Target, title: String, color: UIColor?) -> UIButton {
    let button = UIButton(primaryAction: UIAction { [weak self] _ in self?.onSelect?(target) })
    var configuration = UIButton.Configuration.plain()
    configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 9, bottom: 0, trailing: 9)
    configuration.attributedTitle = AttributedString(title, attributes: AttributeContainer([
      .font: UIFont.systemFont(ofSize: 14, weight: .medium),
    ]))
    configuration.imagePadding = 5
    if let color {
      var isMoon = false
      if case .body(let body) = target { isMoon = body.isMoon }
      configuration.image = SolarTargetPicker.disc(color, diameter: isMoon ? 6 : 9)
    }
    configuration.baseForegroundColor = HUDStyle.idle
    configuration.background.cornerRadius = 17
    configuration.background.backgroundInsets = NSDirectionalEdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)
    button.configuration = configuration
    button.setContentCompressionResistancePriority(.required, for: .horizontal)
    button.translatesAutoresizingMaskIntoConstraints = false
    return button
  }

  func select(_ selected: SolarSystemScene.Target?) {
    // the moons stay listed while the user moves the view by hand
    if let selected {
      let planet = selected.body.center
      let new = planet.moons.isEmpty ? nil : planet
      if new != expanded {
        expanded = new
        fillRow()
        superview?.setNeedsLayout()
        layoutIfNeeded()
      }
    }
    for (target, button) in buttons {
      let isSelected = target == selected
      button.configuration?.baseForegroundColor = isSelected ? HUDStyle.sun : HUDStyle.idle
      button.configuration?.background.backgroundColor = isSelected ? HUDStyle.ember.withAlphaComponent(0.2) : .clear
      button.configuration?.background.strokeColor = isSelected ? HUDStyle.sun.withAlphaComponent(0.35) : .clear
      button.accessibilityTraits = isSelected ? [.button, .selected] : .button
      if isSelected {
        // a planet brings the way to its moons into view
        let next = buttons.first { $0.target == .moons(target.body) }?.button
        let area = next.map { button.frame.union($0.frame) } ?? button.frame
        scrollView.scrollRectToVisible(area.insetBy(dx: -40, dy: 0), animated: true)
      }
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    // its content has no size before that
    scrollView.layoutIfNeeded()
    updateFade()
  }

  func scrollViewDidScroll(_ scrollView: UIScrollView) { updateFade() }

  private func updateFade() {
    guard bounds.width > 0 else { return }
    let visible = scrollView.bounds, width = scrollView.contentSize.width
    let hasMoreBefore = visible.minX > 1, hasMoreAfter = visible.maxX < width - 1
    let edge = NSNumber(value: Double(min(36 / bounds.width, 0.5)))
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    fade.frame = bounds
    fade.colors = [hasMoreBefore ? UIColor.clear : .black, .black, .black, hasMoreAfter ? .clear : .black].map(\.cgColor)
    fade.locations = [0, edge, NSNumber(value: 1 - edge.doubleValue), 1]
    CATransaction.commit()
  }

  private static func disc(_ color: UIColor, diameter: CGFloat) -> UIImage {
    let circle = CGRect(x: 0, y: 0, width: diameter, height: diameter)
    return UIGraphicsImageRenderer(size: circle.size).image { _ in
      color.setFill()
      UIBezierPath(ovalIn: circle).fill()
    }.withRenderingMode(.alwaysOriginal)
  }
}
