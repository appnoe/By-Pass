import UIKit

/// Sheet with one switch per cosmic effect. Changes apply immediately, the
/// simulation keeps running behind the sheet.
final class EffectsViewController: UITableViewController {

  private let onChange: () -> Void

  init(onChange: @escaping () -> Void) {
    self.onChange = onChange
    super.init(style: .insetGrouped)
  }

  required init?(coder: NSCoder) { fatalError() }

  override func viewDidLoad() {
    super.viewDidLoad()
    title = String(localized: "Effects")
    tableView.allowsSelection = false
    // suns and dock would shine through the glass and make the text hard to read
    tableView.backgroundColor = UIColor(white: 0.09, alpha: 0.94)
    tableView.register(UITableViewCell.self, forCellReuseIdentifier: "effect")
    navigationItem.leftBarButtonItem = UIBarButtonItem(
      title: String(localized: "All off"), primaryAction: UIAction { [weak self] _ in self?.switchAllOff() })
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
    updateAllOffButton()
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
    navigationItem.leftBarButtonItem?.isEnabled = !Effect.enabled().isEmpty
  }

  // MARK: - Table

  override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    Effect.allCases.count
  }

  override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: "effect", for: indexPath)
    let effect = Effect.allCases[indexPath.row]

    var content = UIListContentConfiguration.subtitleCell()
    content.text = effect.title
    content.secondaryText = effect.explanation
    content.secondaryTextProperties.color = .secondaryLabel
    content.image = UIImage(systemName: effect.symbolName)
    content.imageProperties.tintColor = HUDStyle.ember
    content.imageProperties.reservedLayoutSize = CGSize(width: 30, height: 30)
    cell.contentConfiguration = content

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
