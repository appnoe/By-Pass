import UIKit

/// Panel above the controls with everything that can be laid over the solar
/// system, one tile per switch, and the brightness of the sun.
final class SolarViewMenu: UIVisualEffectView {

  let temperatureTile = HUDTile(title: String(localized: "Temperature and habitable zone"),
                                image: UIImage(systemName: "thermometer.medium"))
  let lightTile = HUDTile(title: String(localized: "Light travel time"),
                          image: UIImage(systemName: "dot.radiowaves.left.and.right"))
  let heliopauseTile = HUDTile(title: String(localized: "Solar wind bubble"), image: UIImage(systemName: "circle.dashed"))
  let satelliteTile = HUDTile(title: String(localized: "ISS, GPS, geostationary"), image: DockButton.satelliteIcon())
  let starlinkTile = HUDTile(title: "Starlink", image: UIImage(systemName: "circle.hexagongrid"))
  let webbTile = HUDTile(title: "James Webb", image: UIImage(systemName: "hexagon"))

  let slider = UISlider()
  let brightnessLabel = UILabel()

  private let titleLabel = UILabel()
  private let sliderTitle = UILabel()
  private let sourceLabel = UILabel()
  private let tileRows = UIStackView()
  private let stack = UIStackView()
  private var width: NSLayoutConstraint!

  private static let margin: CGFloat = 12
  private static let spacing: CGFloat = 7

  private var tiles: [HUDTile] { [temperatureTile, lightTile, heliopauseTile, satelliteTile, starlinkTile, webbTile] }

  /// All tiles in one row and no title, for a screen without height to spare.
  var isLow = false { didSet { if isLow != oldValue { arrange() } } }

  init() {
    let effect = UIGlassEffect()
    // text on glass alone would be hard to read above the bright habitable zone
    effect.tintColor = EffectsViewController.backgroundColor
    super.init(effect: effect)
    translatesAutoresizingMaskIntoConstraints = false
    cornerConfiguration = .uniformCorners(radius: 26)
    overrideUserInterfaceStyle = .dark
    maximumContentSizeCategory = .extraExtraLarge

    titleLabel.text = String(localized: "View")
    titleLabel.textColor = .white
    titleLabel.textAlignment = .center
    titleLabel.accessibilityTraits = .header
    sourceLabel.text = String(localized: "Orbit data: U.S. Space Command via CelesTrak, NASA/JPL")
    sourceLabel.textColor = UIColor.white.withAlphaComponent(0.55)
    sourceLabel.textAlignment = .center
    sourceLabel.numberOfLines = 0

    tileRows.axis = .vertical
    tileRows.spacing = SolarViewMenu.spacing
    stack.axis = .vertical
    stack.spacing = SolarViewMenu.spacing
    [titleLabel, tileRows, makeSliderRow(), sourceLabel].forEach(stack.addArrangedSubview)
    stack.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(stack)

    width = widthAnchor.constraint(equalToConstant: 0)
    // gives way on a narrow screen
    width.priority = .defaultHigh
    let margin = SolarViewMenu.margin
    NSLayoutConstraint.activate([
      width,
      stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: margin),
      stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: margin),
      stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -margin),
      stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -margin),
    ])
    registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (menu: SolarViewMenu, _: UITraitCollection) in
      menu.updateFonts()
    }
    updateFonts()
    arrange()
  }

  required init?(coder: NSCoder) { fatalError() }

  private func makeSliderRow() -> UIView {
    let symbol = UIImageView(image: UIImage(systemName: "sun.max.fill"))
    symbol.tintColor = HUDStyle.idle
    symbol.setContentHuggingPriority(.required, for: .horizontal)
    sliderTitle.text = String(localized: "Brightness of the Sun")
    sliderTitle.textColor = HUDStyle.idle
    // the slider has the same name
    sliderTitle.isAccessibilityElement = false
    brightnessLabel.textColor = HUDStyle.sun
    brightnessLabel.textAlignment = .right
    brightnessLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

    slider.minimumTrackTintColor = HUDStyle.ember
    slider.accessibilityLabel = sliderTitle.text
    let texts = UIStackView(arrangedSubviews: [sliderTitle, brightnessLabel])
    texts.spacing = 8
    let column = UIStackView(arrangedSubviews: [texts, slider])
    column.axis = .vertical
    column.spacing = 2
    let row = UIStackView(arrangedSubviews: [symbol, column])
    row.alignment = .center
    row.spacing = 12
    row.isLayoutMarginsRelativeArrangement = true
    row.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 6, trailing: 14)
    row.backgroundColor = UIColor.white.withAlphaComponent(0.07)
    row.layer.cornerRadius = 14
    row.layer.cornerCurve = .continuous
    return row
  }

  private func updateFonts() {
    func font(_ style: UIFont.TextStyle) -> UIFont { .preferredFont(forTextStyle: style, compatibleWith: traitCollection) }
    titleLabel.font = font(.headline)
    tiles.forEach { $0.setFont(font(.caption1)) }
    sliderTitle.font = font(.caption1)
    brightnessLabel.font = .monospacedDigitSystemFont(ofSize: font(.caption1).pointSize, weight: .medium)
    sourceLabel.font = font(.caption2)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard bounds.width > 0 else { return }
    for group in tileGroups {
      let gaps = SolarViewMenu.spacing * CGFloat(group.count - 1)
      let width = (bounds.width - 2 * SolarViewMenu.margin - gaps) / CGFloat(group.count)
      group.forEach { $0.wrapName(forTileWidth: width) }
    }
  }

  /// Tiles that share a row.
  private var tileGroups: [[HUDTile]] { isLow ? [tiles] : [Array(tiles.prefix(3)), Array(tiles.suffix(3))] }

  private func arrange() {
    titleLabel.isHidden = isLow
    width.constant = isLow ? 600 : 400
    tileRows.arrangedSubviews.forEach { $0.removeFromSuperview() }
    for group in tileGroups {
      group.forEach { $0.setWide(false, minimumHeight: isLow ? 62 : 74) }
      let row = UIStackView(arrangedSubviews: group)
      row.distribution = .fillEqually
      row.spacing = SolarViewMenu.spacing
      tileRows.addArrangedSubview(row)
    }
  }
}
