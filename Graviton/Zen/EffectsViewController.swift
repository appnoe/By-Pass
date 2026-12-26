import UIKit

/// Menu with one switch per cosmic effect. Changes apply immediately, the
/// simulation keeps running behind it.
///
/// Brings its own title row instead of a navigation bar: on an iPad the app hung
/// while UIKit laid out the navigation bar inside a sheet.
final class EffectsViewController: UIViewController {

  static let backgroundColor = UIColor(white: 0.09, alpha: 0.94)

  private let onChange: () -> Void
  private let tableView = UITableView(frame: .zero, style: .insetGrouped)
  private let allOffButton = UIButton(configuration: .plain())

  init(onChange: @escaping () -> Void) {
    self.onChange = onChange
    super.init(nibName: nil, bundle: nil)
    // size of the popover, a sheet ignores it
    preferredContentSize = CGSize(width: 420, height: 620)
  }

  required init?(coder: NSCoder) { fatalError() }

  override func viewDidLoad() {
    super.viewDidLoad()
    // suns and dock would shine through the glass and make the text hard to read
    view.backgroundColor = EffectsViewController.backgroundColor
    tableView.backgroundColor = .clear
    tableView.allowsSelection = false
    tableView.dataSource = self
    tableView.register(EffectCell.self, forCellReuseIdentifier: "effect")
    setupLayout()
    updateAllOffButton()
  }

  private func setupLayout() {
    let titleLabel = UILabel()
    titleLabel.text = String(localized: "Effects")
    titleLabel.font = .preferredFont(forTextStyle: .headline)
    titleLabel.adjustsFontForContentSizeCategory = true
    titleLabel.textColor = .label
    titleLabel.adjustsFontSizeToFitWidth = true
    titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    titleLabel.accessibilityTraits = .header

    allOffButton.configuration?.title = String(localized: "All off")
    allOffButton.addAction(UIAction { [weak self] _ in self?.switchAllOff() }, for: .touchUpInside)

    let doneButton = UIButton(configuration: .plain())
    doneButton.configuration?.title = String(localized: "Done")
    doneButton.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)

    for button in [allOffButton, doneButton] {
      button.configuration?.baseForegroundColor = HUDStyle.ember
    }

    let header = UIView()
    // larger text would not fit into one row
    header.maximumContentSizeCategory = .accessibilityMedium
    for view in [titleLabel, allOffButton, doneButton] {
      view.translatesAutoresizingMaskIntoConstraints = false
      header.addSubview(view)
    }
    for view in [header, tableView] {
      view.translatesAutoresizingMaskIntoConstraints = false
      self.view.addSubview(view)
    }
    let safeArea = view.safeAreaLayoutGuide
    let centered = titleLabel.centerXAnchor.constraint(equalTo: header.centerXAnchor)
    centered.priority = .defaultHigh
    // in a popover the list would scroll into the arrow
    let isPad = UIDevice.current.userInterfaceIdiom == .pad
    NSLayoutConstraint.activate([
      header.topAnchor.constraint(equalTo: safeArea.topAnchor, constant: 14),
      header.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor, constant: 8),
      header.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor, constant: -8),
      header.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
      centered,
      titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: allOffButton.trailingAnchor),
      titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: doneButton.leadingAnchor),
      titleLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),
      allOffButton.leadingAnchor.constraint(equalTo: header.leadingAnchor),
      allOffButton.topAnchor.constraint(equalTo: header.topAnchor),
      allOffButton.bottomAnchor.constraint(equalTo: header.bottomAnchor),
      doneButton.trailingAnchor.constraint(equalTo: header.trailingAnchor),
      doneButton.topAnchor.constraint(equalTo: header.topAnchor),
      doneButton.bottomAnchor.constraint(equalTo: header.bottomAnchor),

      tableView.topAnchor.constraint(equalTo: header.bottomAnchor),
      tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      tableView.bottomAnchor.constraint(equalTo: isPad ? safeArea.bottomAnchor : view.bottomAnchor),
    ])
  }

  private func switchAllOff() {
    Effect.allCases.forEach { $0.setEnabled(false) }
    tableView.reloadData()
    effectsChanged()
  }

  private func effectsChanged() {
    updateAllOffButton()
    onChange()
  }

  private func updateAllOffButton() {
    allOffButton.isEnabled = !Effect.enabled().isEmpty
  }
}

// MARK: - UITableViewDataSource
extension EffectsViewController: UITableViewDataSource {

  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    Effect.allCases.count
  }

  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: "effect", for: indexPath)
    let effect = Effect.allCases[indexPath.row]

    (cell as? EffectCell)?.show(effect)

    let toggle = UISwitch()
    toggle.onTintColor = HUDStyle.ember
    toggle.isOn = Effect.enabled().contains(effect)
    toggle.accessibilityLabel = effect.title
    toggle.accessibilityIdentifier = effect.defaultsKey
    toggle.addAction(UIAction { [weak self] action in
      guard let toggle = action.sender as? UISwitch else { return }
      effect.setEnabled(toggle.isOn)
      self?.effectsChanged()
    }, for: .valueChanged)
    cell.accessoryView = toggle
    return cell
  }
}

// MARK: - EffectCell

/// Symbol, title and explanation of an effect.
///
/// Lays out its labels itself: with `UIListContentConfiguration` UIKit measures
/// some texts one line too short at certain widths and cuts off their end.
private final class EffectCell: UITableViewCell {

  private let symbolView = UIImageView()
  private let titleLabel = UILabel()
  private let explanationLabel = UILabel()

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    symbolView.tintColor = HUDStyle.ember
    symbolView.contentMode = .center
    symbolView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body, scale: .large)
    symbolView.setContentHuggingPriority(.required, for: .horizontal)
    symbolView.setContentCompressionResistancePriority(.required, for: .horizontal)

    titleLabel.font = .preferredFont(forTextStyle: .body)
    explanationLabel.font = .preferredFont(forTextStyle: .subheadline)
    explanationLabel.textColor = .secondaryLabel
    for label in [titleLabel, explanationLabel] {
      label.numberOfLines = 0
      label.adjustsFontForContentSizeCategory = true
    }

    let texts = UIStackView(arrangedSubviews: [titleLabel, explanationLabel])
    texts.axis = .vertical
    let row = UIStackView(arrangedSubviews: [symbolView, texts])
    row.alignment = .center
    row.spacing = 16
    row.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(row)
    let margins = contentView.layoutMarginsGuide
    NSLayoutConstraint.activate([
      symbolView.widthAnchor.constraint(greaterThanOrEqualToConstant: 30),
      row.topAnchor.constraint(equalTo: margins.topAnchor),
      row.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
      row.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
      row.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
    ])
  }

  required init?(coder: NSCoder) { fatalError() }

  func show(_ effect: Effect) {
    symbolView.image = UIImage(systemName: effect.symbolName)
    titleLabel.text = effect.title
    explanationLabel.text = effect.explanation
  }
}
