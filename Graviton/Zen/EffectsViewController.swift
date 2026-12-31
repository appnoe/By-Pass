import UIKit

/// Menu with one tile per cosmic effect, all in view at once. Changes apply
/// immediately, the simulation keeps running behind it.
///
/// Brings its own title row instead of a navigation bar: on an iPad the app hung
/// while UIKit laid out the navigation bar inside a sheet.
final class EffectsViewController: UIViewController {

  static let backgroundColor = UIColor(white: 0.09, alpha: 0.94)
  static let popoverWidth: CGFloat = 470

  /// The menu is about to appear or to disappear.
  var onVisibilityChange: ((Bool) -> Void)?

  private let onChange: () -> Void
  private let header = UIView()
  private let titleLabel = UILabel()
  private let allOffButton = UIButton(configuration: .plain())
  private let doneButton = UIButton(configuration: .plain())
  private let scrollView = TileScrollView()
  private let groupStack = UIStackView()
  private let explanationArea = UIView()
  private let explanationLabel = UILabel()
  private var explanationHeight: NSLayoutConstraint!

  private let tiles = Effect.allCases.map { EffectTile(effect: $0) }
  /// Effect that was tapped last, the text at the bottom explains it.
  private var explained: Effect?
  /// Width and text size the tiles are arranged for.
  private var arrangement: (width: CGFloat, category: UIContentSizeCategory)?

  private static let margin: CGFloat = 12
  private static let spacing: CGFloat = 7
  private static let headerTop: CGFloat = 12
  private static let explanationTop: CGFloat = 10
  private static let bottomMargin: CGFloat = 12

  init(onChange: @escaping () -> Void) {
    self.onChange = onChange
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { fatalError() }

  // MARK: - Setup

  override func viewDidLoad() {
    super.viewDidLoad()
    // suns and dock would shine through the glass and make the text hard to read
    view.backgroundColor = EffectsViewController.backgroundColor
    setupHeader()
    setupLayout()
    for tile in tiles {
      tile.addAction(UIAction { [weak self] action in
        guard let tile = action.sender as? EffectTile else { return }
        self?.toggle(tile)
      }, for: .touchUpInside)
    }
    registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: EffectsViewController, _: UITraitCollection) in
      controller.view.setNeedsLayout()
    }
    updateStates()
  }

  private func setupHeader() {
    titleLabel.text = String(localized: "Effects")
    titleLabel.textColor = .white
    titleLabel.accessibilityTraits = .header
    titleLabel.adjustsFontSizeToFitWidth = true
    titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    allOffButton.configuration?.title = String(localized: "All off")
    allOffButton.addAction(UIAction { [weak self] _ in self?.switchAllOff() }, for: .touchUpInside)
    doneButton.configuration?.title = String(localized: "Done")
    doneButton.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)
    for button in [allOffButton, doneButton] {
      button.configuration?.baseForegroundColor = HUDStyle.ember
      // the title row does not grow with the largest text sizes
      button.maximumContentSizeCategory = .accessibilityMedium
    }

    let centered = titleLabel.centerXAnchor.constraint(equalTo: header.centerXAnchor)
    centered.priority = .defaultHigh
    for view in [titleLabel, allOffButton, doneButton] {
      view.translatesAutoresizingMaskIntoConstraints = false
      header.addSubview(view)
    }
    NSLayoutConstraint.activate([
      header.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
      centered,
      titleLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),
      titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: allOffButton.trailingAnchor),
      titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: doneButton.leadingAnchor),
      allOffButton.leadingAnchor.constraint(equalTo: header.leadingAnchor),
      allOffButton.topAnchor.constraint(equalTo: header.topAnchor),
      allOffButton.bottomAnchor.constraint(equalTo: header.bottomAnchor),
      doneButton.trailingAnchor.constraint(equalTo: header.trailingAnchor),
      doneButton.topAnchor.constraint(equalTo: header.topAnchor),
      doneButton.bottomAnchor.constraint(equalTo: header.bottomAnchor),
    ])
  }

  private func setupLayout() {
    groupStack.axis = .vertical
    groupStack.spacing = EffectsViewController.spacing
    groupStack.translatesAutoresizingMaskIntoConstraints = false
    scrollView.addSubview(groupStack)
    scrollView.indicatorStyle = .white
    scrollView.alwaysBounceVertical = false
    explanationLabel.numberOfLines = 0
    explanationHeight = explanationArea.heightAnchor.constraint(equalToConstant: 0)
    // short texts start at the top like long ones
    explanationLabel.translatesAutoresizingMaskIntoConstraints = false
    explanationArea.addSubview(explanationLabel)
    for view in [header, scrollView, explanationArea] {
      view.translatesAutoresizingMaskIntoConstraints = false
      self.view.addSubview(view)
    }

    let safeArea = view.safeAreaLayoutGuide
    let margin = EffectsViewController.margin
    NSLayoutConstraint.activate([
      header.topAnchor.constraint(equalTo: safeArea.topAnchor, constant: EffectsViewController.headerTop),
      header.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor, constant: 4),
      header.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor, constant: -4),

      scrollView.topAnchor.constraint(equalTo: header.bottomAnchor),
      scrollView.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
      scrollView.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor),
      groupStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
      groupStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
      groupStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: margin),
      groupStack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -margin),
      groupStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -2 * margin),

      explanationArea.topAnchor.constraint(equalTo: scrollView.bottomAnchor,
                                           constant: EffectsViewController.explanationTop),
      explanationArea.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor, constant: margin + 3),
      explanationArea.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor, constant: -margin - 3),
      explanationArea.bottomAnchor.constraint(equalTo: safeArea.bottomAnchor,
                                              constant: -EffectsViewController.bottomMargin),
      explanationHeight,
      explanationLabel.topAnchor.constraint(equalTo: explanationArea.topAnchor),
      explanationLabel.leadingAnchor.constraint(equalTo: explanationArea.leadingAnchor),
      explanationLabel.trailingAnchor.constraint(equalTo: explanationArea.trailingAnchor),
    ])
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    onVisibilityChange?(true)
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    onVisibilityChange?(false)
  }

  // MARK: - Arrangement

  override func viewWillLayoutSubviews() {
    super.viewWillLayoutSubviews()
    arrangeTiles(width: view.safeAreaLayoutGuide.layoutFrame.width)
  }

  /// Height in which nothing has to scroll, without the safe area.
  func fittingHeight(width: CGFloat) -> CGFloat {
    loadViewIfNeeded()
    arrangeTiles(width: width)
    func height(of view: UIView, width: CGFloat) -> CGFloat {
      view.systemLayoutSizeFitting(CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                                   withHorizontalFittingPriority: .required,
                                   verticalFittingPriority: .fittingSizeLevel).height
    }
    let content = height(of: header, width: width - 8)
      + height(of: groupStack, width: width - 2 * EffectsViewController.margin)
    return (EffectsViewController.headerTop + content + EffectsViewController.explanationTop
      + explanationHeight.constant + EffectsViewController.bottomMargin).rounded(.up)
  }

  /// Depends on nothing but width and text size, so that it cannot set off
  /// another round of layout.
  private func arrangeTiles(width: CGFloat) {
    // larger text would leave no room for the simulation
    let preferred = UIApplication.shared.preferredContentSizeCategory
    let category: UIContentSizeCategory = preferred > .accessibilityMedium ? .accessibilityMedium : preferred
    guard width > 0, arrangement?.width != width || arrangement?.category != category else { return }
    arrangement = (width, category)
    let traits = UITraitCollection(preferredContentSizeCategory: category)
    func font(_ style: UIFont.TextStyle) -> UIFont { .preferredFont(forTextStyle: style, compatibleWith: traits) }

    let isRoomy = width >= 460
    // an iPhone in landscape is wide, but has no height to spare
    let showsTitles = isRoomy && UIDevice.current.userInterfaceIdiom == .pad
    let tileFont = font(isRoomy ? .caption1 : .caption2)
    tiles.forEach { $0.setFont(tileFont) }
    titleLabel.font = font(.headline)
    // the buttons keep their old width when the text size changes while the menu is open
    for button in [allOffButton, doneButton] {
      button.updateTraitsIfNeeded()
      button.setNeedsUpdateConfiguration()
      button.updateConfiguration()
      button.invalidateIntrinsicContentSize()
    }

    let inner = width - 2 * EffectsViewController.margin
    let spacing = EffectsViewController.spacing
    let columns = [4, 2].first { count in
      let tileWidth = (inner - CGFloat(count - 1) * spacing) / CGFloat(count)
      return tiles.allSatisfy { $0.minimumWidth(isWide: count < 4) <= tileWidth }
    } ?? 1

    groupStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
    for group in Effect.groups {
      if showsTitles {
        let label = UILabel()
        label.text = group.title
        label.font = font(.caption1).withWeight(.semibold)
        label.textColor = UIColor.white.withAlphaComponent(0.55)
        label.accessibilityTraits = .header
        groupStack.addArrangedSubview(label)
        if let above = groupStack.arrangedSubviews.dropLast().last { groupStack.setCustomSpacing(12, after: above) }
      }
      let groupTiles = group.effects.compactMap { effect in tiles.first { $0.effect == effect } }
      // a short group fills the row with wide tiles
      let perRow = min(columns, groupTiles.count)
      let isWide = perRow < 4
      for start in stride(from: 0, to: groupTiles.count, by: perRow) {
        let rowTiles = Array(groupTiles[start..<min(start + perRow, groupTiles.count)])
        rowTiles.forEach { $0.setWide(isWide, minimumHeight: isWide ? 52 : showsTitles ? 80 : 68) }
        let row = UIStackView(arrangedSubviews: rowTiles)
        row.distribution = .fillEqually
        row.spacing = spacing
        groupStack.addArrangedSubview(row)
      }
    }

    // room for the longest text, so that nothing moves when another one appears
    let textWidth = inner - 6
    let explainable: [Effect?] = [nil] + Effect.allCases
    explanationHeight.constant = explainable.map { effect in
      explanation(of: effect, font: font(.caption1))
        .boundingRect(with: CGSize(width: textWidth, height: .greatestFiniteMagnitude),
                      options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height.rounded(.up) + 1
    }.max() ?? 0
    updateExplanation()
  }

  private func explanation(of effect: Effect?, font: UIFont) -> NSAttributedString {
    let gray = UIColor.white.withAlphaComponent(0.65)
    guard let effect else {
      return NSAttributedString(string: String(localized: "Tap an effect to switch it on or off."),
                                attributes: [.font: font, .foregroundColor: gray])
    }
    let text = NSMutableAttributedString(string: effect.title + "  ", attributes: [
      .font: font.withWeight(.semibold), .foregroundColor: UIColor.white,
    ])
    text.append(NSAttributedString(string: effect.explanation, attributes: [.font: font, .foregroundColor: gray]))
    return text
  }

  private func updateExplanation() {
    guard let category = arrangement?.category else { return }
    let traits = UITraitCollection(preferredContentSizeCategory: category)
    explanationLabel.attributedText = explanation(
      of: explained, font: .preferredFont(forTextStyle: .caption1, compatibleWith: traits))
  }

  // MARK: - Switching

  private func toggle(_ tile: EffectTile) {
    tile.effect.setEnabled(!tile.isSelected)
    explained = tile.effect
    updateExplanation()
    effectsChanged()
  }

  private func switchAllOff() {
    Effect.allCases.forEach { $0.setEnabled(false) }
    effectsChanged()
  }

  private func effectsChanged() {
    updateStates()
    onChange()
  }

  private func updateStates() {
    let enabled = Effect.enabled()
    for tile in tiles {
      tile.isSelected = enabled.contains(tile.effect)
      tile.isExplained = tile.effect == explained
    }
    allOffButton.isEnabled = !enabled.isEmpty
  }
}

/// Tiles cover almost the whole area, so scrolling has to work from them too.
private final class TileScrollView: UIScrollView {
  override func touchesShouldCancel(in view: UIView) -> Bool { true }
}

private extension UIFont {
  func withWeight(_ weight: UIFont.Weight) -> UIFont { .systemFont(ofSize: pointSize, weight: weight) }
}

// MARK: - EffectTile

/// Tile that switches an effect on and off.
private final class EffectTile: HUDTile {

  let effect: Effect

  init(effect: Effect) {
    self.effect = effect
    super.init(title: effect.title, tileTitle: effect.tileTitle, image: UIImage(systemName: effect.symbolName))
    accessibilityHint = effect.explanation
    accessibilityIdentifier = effect.defaultsKey
  }

  required init?(coder: NSCoder) { fatalError() }
}

// MARK: - HUDTile

/// Symbol and name of something to switch on. Glows like the dock buttons while it is on.
class HUDTile: UIControl {

  private static let inset: CGFloat = 3
  private static let wideInset: CGFloat = 12
  private static let wideSpacing: CGFloat = 10

  private let tileTitle: String
  /// The text at the bottom of the menu explains this tile.
  var isExplained = false { didSet { updateLook() } }

  private let symbolView = UIImageView()
  private let label = UILabel()
  private let stack = UIStackView()
  private let glow = CAGradientLayer()
  private var minimumHeight: NSLayoutConstraint!

  /// The title on the tile may contain soft hyphens.
  init(title: String, tileTitle: String? = nil, image: UIImage?) {
    self.tileTitle = tileTitle ?? title
    super.init(frame: .zero)
    layer.cornerRadius = 14
    layer.cornerCurve = .continuous
    layer.masksToBounds = true
    backgroundColor = UIColor.white.withAlphaComponent(0.07)

    glow.type = .radial
    glow.startPoint = CGPoint(x: 0.5, y: 0.36)
    glow.endPoint = CGPoint(x: 1.2, y: 1.2)
    glow.colors = [HUDStyle.ember.withAlphaComponent(0.42).cgColor, HUDStyle.ember.withAlphaComponent(0.14).cgColor]
    layer.insertSublayer(glow, at: 0)

    symbolView.image = image
    symbolView.contentMode = .center
    symbolView.setContentHuggingPriority(.required, for: .horizontal)
    symbolView.setContentCompressionResistancePriority(.required, for: .horizontal)
    label.text = self.tileTitle
    label.numberOfLines = 0
    stack.addArrangedSubview(symbolView)
    stack.addArrangedSubview(label)
    stack.alignment = .center
    stack.isUserInteractionEnabled = false
    stack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stack)

    minimumHeight = heightAnchor.constraint(greaterThanOrEqualToConstant: 68)
    // no higher than needed
    let compact = heightAnchor.constraint(equalToConstant: 0)
    compact.priority = .fittingSizeLevel
    NSLayoutConstraint.activate([
      minimumHeight, compact,
      stack.centerYAnchor.constraint(equalTo: centerYAnchor),
      stack.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 7),
      stack.centerXAnchor.constraint(equalTo: centerXAnchor),
    ])

    isAccessibilityElement = true
    accessibilityLabel = title
    updateLook()
  }

  required init?(coder: NSCoder) { fatalError() }

  override var isSelected: Bool { didSet { updateLook() } }

  override var isHighlighted: Bool {
    didSet {
      guard isHighlighted != oldValue else { return }
      HUDStyle.animatePress(of: self, pressed: isHighlighted)
    }
  }

  func setFont(_ font: UIFont) {
    label.font = font
    symbolView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: font.pointSize * 1.75, weight: .medium)
  }

  /// Wraps the name for a tile of this width with the symbol above. On its own
  /// the label can keep the height from a layout in which there was more room.
  func wrapName(forTileWidth width: CGFloat) {
    let available = width - 2 * HUDTile.inset
    if label.preferredMaxLayoutWidth != available { label.preferredMaxLayoutWidth = available }
  }

  /// Width in which no word of the name has to be broken.
  func minimumWidth(isWide: Bool) -> CGFloat {
    guard isWide else { return widestWord + 2 * HUDTile.inset }
    return widestWord + 2 * HUDTile.wideInset + HUDTile.wideSpacing + symbolView.intrinsicContentSize.width
  }

  /// Width of the longest part of the name that cannot be divided.
  private var widestWord: CGFloat {
    tileTitle.split(separator: " ").flatMap { word in
      let parts = word.split(separator: "\u{AD}")
      return parts.enumerated().map { $0.offset < parts.count - 1 ? String($0.element) + "-" : String($0.element) }
    }.map { ($0 as NSString).size(withAttributes: [.font: label.font!]).width.rounded(.up) }.max() ?? 0
  }

  private var sideConstraints: [NSLayoutConstraint] = []

  /// Wide tiles have the name beside the symbol instead of underneath.
  func setWide(_ isWide: Bool, minimumHeight height: CGFloat) {
    minimumHeight.constant = height
    stack.axis = isWide ? .horizontal : .vertical
    stack.spacing = isWide ? HUDTile.wideSpacing : 4
    label.textAlignment = isWide ? .natural : .center
    NSLayoutConstraint.deactivate(sideConstraints)
    let inset = isWide ? HUDTile.wideInset : HUDTile.inset
    sideConstraints = [
      isWide ? stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset)
             : stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: inset),
    ]
    // centred, so this also limits the trailing side
    NSLayoutConstraint.activate(sideConstraints)
  }

  private func updateLook() {
    let isOn = isSelected
    label.textColor = isOn ? .white : HUDStyle.idle
    symbolView.tintColor = isOn ? HUDStyle.sun : HUDStyle.idle
    layer.borderWidth = isOn || isExplained ? 1 : 0
    layer.borderColor = (isOn ? HUDStyle.sun.withAlphaComponent(isExplained ? 1 : 0.45)
                              : UIColor.white.withAlphaComponent(0.35)).cgColor
    // implicit layer animation
    glow.opacity = isOn ? 1 : 0
    accessibilityTraits = [.button, .toggleButton]
    accessibilityValue = isOn ? String(localized: "On") : String(localized: "Off")
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    glow.frame = bounds
    CATransaction.commit()
  }
}
