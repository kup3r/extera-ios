#if canImport(UIKit)
import UIKit
import UniformTypeIdentifiers

/// UIKit host used by the Telegram overlay and the standalone plugin laboratory.
public final class PluginHost {
    public static let shared = PluginHost()
    public let store: PluginStore
    public let runtime = PluginRuntime()

    private init() {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ExteraPlugins", isDirectory: true)
        store = PluginStore(directory: directory)
    }

    public func presentManager(from controller: UIViewController) {
        let manager = PluginManagerViewController(store: store)
        controller.present(UINavigationController(rootViewController: manager), animated: true)
    }

    public func showError(_ message: String, from controller: UIViewController) {
        let alert = UIAlertController(title: "Extera iOS", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        controller.present(alert, animated: true)
    }
}

public final class PluginManagerViewController: UITableViewController, UIDocumentPickerDelegate {
    private let store: PluginStore

    public init(store: PluginStore) {
        self.store = store
        super.init(style: .insetGrouped)
        title = "Plugins · Extera iOS"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(close))
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(importPackage))
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 74
    }

    @objc private func close() { dismiss(animated: true) }

    @objc private func importPackage() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json], asCopy: true)
        picker.delegate = self
        present(picker, animated: true)
    }

    public func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max
            guard size <= PluginPackage.maximumBytes else { throw PluginError.invalid("Plugin exceeds 128 KiB.") }
            let package = try PluginPackage.decode(Data(contentsOf: url))
            // Parse only. Source is never evaluated while previewing, importing or enabling.
            let replaces = store.plugins.contains { $0.package.id == package.id }
            let alert = UIAlertController(title: package.name,
                message: "\(package.author) · \(package.version)\n\n\(package.description)\n\n\(replaces ? "Replaces the installed version. " : "")Imported plugins stay disabled until you enable them.",
                preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            alert.addAction(UIAlertAction(title: "Import", style: .default) { [weak self] _ in
                self?.change { try self?.store.install(package) }
            })
            present(alert, animated: true)
        } catch { show(error.localizedDescription) }
    }

    public override func numberOfSections(in tableView: UITableView) -> Int { 2 }
    public override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? max(1, store.plugins.count) : 1
    }
    public override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 {
            return store.loadError ?? "Tap a plugin to review its access and enable or disable it. Swipe left to remove. Runs in ID order."
        }
        return "Unofficial port based on exteraGram and Telegram-iOS. Android .plugin / .elyx files are not supported by this experimental JavaScript API."
    }
    public override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.numberOfLines = 0
        cell.detailTextLabel?.numberOfLines = 0
        if indexPath.section == 1 {
            cell.textLabel?.text = "About and source code"
            cell.detailTextLabel?.text = "github.com/kup3r/extera-ios"
            cell.accessoryType = .disclosureIndicator
        } else if store.plugins.isEmpty {
            cell.textLabel?.text = "No plugins installed"
            cell.detailTextLabel?.text = "Use + to import a plugin JSON file from Files."
            cell.selectionStyle = .none
        } else {
            let entry = store.plugins[indexPath.row]
            cell.textLabel?.text = entry.package.name
            cell.detailTextLabel?.text = "\(entry.package.version) · \(entry.package.author) · \(entry.isEnabled ? "Enabled" : "Disabled")"
            cell.accessoryType = entry.isEnabled ? .checkmark : .none
        }
        return cell
    }
    public override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 1 {
            let about = UIAlertController(title: "Unofficial Extera iOS", message: "Based on exteraGram: https://github.com/exteraSquad/exteraGram\nTelegram-iOS: https://github.com/TelegramMessenger/Telegram-iOS\n\nNot affiliated with or endorsed by either project. Experimental trusted plugins only. A faulty plugin can consume memory or CPU; restart after a timeout.", preferredStyle: .alert)
            about.addAction(UIAlertAction(title: "Source code", style: .default) { _ in
                UIApplication.shared.open(URL(string: "https://github.com/kup3r/extera-ios")!)
            })
            about.addAction(UIAlertAction(title: "Close", style: .cancel))
            present(about, animated: true)
            return
        }
        guard !store.plugins.isEmpty else { return }
        let entry = store.plugins[indexPath.row]
        let alert = UIAlertController(title: entry.package.name,
            message: "\(entry.package.description)\n\nAccess: read, replace or cancel outgoing plain text in ALL accounts. No chat history, credentials, network or native API is provided. Only enable code you trust.\n\nID: \(entry.package.id)", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "View source", style: .default) { [weak self] _ in
            let viewer = UIViewController()
            viewer.title = entry.package.name
            let text = UITextView()
            text.isEditable = false
            text.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
            text.text = entry.package.source
            viewer.view = text
            self?.navigationController?.pushViewController(viewer, animated: true)
        })
        alert.addAction(UIAlertAction(title: entry.isEnabled ? "Disable" : "Enable", style: .default) { [weak self] _ in
            self?.change { try self?.store.setEnabled(!entry.isEnabled, id: entry.package.id) }
        })
        present(alert, animated: true)
    }
    public override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        indexPath.section == 0 && !store.plugins.isEmpty
    }
    public override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete { change { try store.remove(id: store.plugins[indexPath.row].package.id) } }
    }
    private func change(_ operation: () throws -> Void) {
        do { try operation(); tableView.reloadData() } catch { show(error.localizedDescription) }
    }
    private func show(_ message: String) {
        let alert = UIAlertController(title: "Plugins", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}
#endif
