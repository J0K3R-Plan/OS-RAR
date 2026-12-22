import AppKit

/// Einfaches Formularfenster mit Beschriftungen links und Feldern rechts, als Blatt am Hauptfenster.
final class FormPanel: NSObject {
    let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 500, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
    private let grid = NSGridView()
    private let ok: NSButton
    var validate: () -> String? = { nil }

    init(title: String, ok okTitle: String) {
        ok = NSButton(title: okTitle, target: nil, action: nil)
        super.init()
        let head = NSTextField(labelWithString: title)
        head.font = .boldSystemFont(ofSize: 15)
        head.lineBreakMode = .byTruncatingMiddle
        head.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        ok.target = self; ok.action = #selector(accept); ok.keyEquivalent = "\r"; ok.bezelStyle = .rounded
        let cancel = NSButton(title: L("Abbrechen"), target: self, action: #selector(abort))
        cancel.keyEquivalent = "\u{1b}"
        let spacer = NSView(); spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let buttons = NSStackView(views: [spacer, cancel, ok])
        grid.rowSpacing = 10; grid.columnSpacing = 10; grid.rowAlignment = .firstBaseline
        let stack = NSStackView(views: [head, grid, buttons])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 16
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = window.contentView!
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor), stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor), stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            content.widthAnchor.constraint(equalToConstant: 520),
            grid.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40)])
    }

    func row(_ label: String, _ view: NSView) {
        let l = NSTextField(labelWithString: label)
        grid.addRow(with: [l, view])
        grid.column(at: 0).xPlacement = .trailing
        view.setContentHuggingPriority(.init(1), for: .horizontal)
        if view is NSTextField { view.widthAnchor.constraint(greaterThanOrEqualToConstant: 300).isActive = true }
    }

    static func note(_ s: String) -> NSTextField {
        let t = NSTextField(wrappingLabelWithString: s)
        t.font = .systemFont(ofSize: 11); t.textColor = .secondaryLabelColor
        t.preferredMaxLayoutWidth = 340
        return t
    }

    @objc private func accept() {
        window.makeFirstResponder(nil)
        if let problem = validate() {
            let a = NSAlert(); a.messageText = problem; a.runModal(); return
        }
        NSApp.stopModal(withCode: .OK)
    }
    @objc private func abort() { NSApp.stopModal(withCode: .cancel) }

    func run(on parent: NSWindow) -> Bool {
        window.layoutIfNeeded()
        parent.beginSheet(window)
        let r = NSApp.runModal(for: window)
        parent.endSheet(window); window.orderOut(nil)
        return r == .OK
    }
}

func popup(_ titles: [String], selected: Int = 0) -> NSPopUpButton {
    let p = NSPopUpButton(); p.addItems(withTitles: titles); p.selectItem(at: selected); return p
}

/// Textfeld mit „Auswählen …“ für Ordner.
final class FolderField: NSStackView {
    let field = NSTextField()
    convenience init(_ path: String) {
        self.init(frame: .zero)
        field.stringValue = path
        field.widthAnchor.constraint(greaterThanOrEqualToConstant: 240).isActive = true
        addArrangedSubview(field)
        addArrangedSubview(NSButton(title: L("Auswählen …"), target: self, action: #selector(choose)))
    }
    var path: String { (field.stringValue.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath }
    @objc private func choose() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.prompt = L("Auswählen")
        if p.runModal() == .OK, let u = p.url { field.stringValue = u.path }
    }
}

struct AddOptions { var output: URL; var format: ArchiveFormat; var level: Int; var password: String?; var trash: Bool }

final class AddDialog: NSObject {
    private let form: FormPanel
    private let name = NSTextField(), folder: FolderField
    private let format = popup(ArchiveFormat.allCases.map(\.title))
    private let level = popup([L("Speichern (ohne Kompression)"), L("Schnell"), L("Normal"), L("Beste (langsam)")], selected: 2)
    private let pw1 = NSSecureTextField(), pw2 = NSSecureTextField()
    private let trash = NSButton(checkboxWithTitle: L("Originale danach in den Papierkorb legen"), target: nil, action: nil)
    private var current: ArchiveFormat { ArchiveFormat.allCases[format.indexOfSelectedItem] }

    init(files: [URL], folder dir: URL) {
        let what = files.count == 1 ? quoted(files[0].lastPathComponent) : L("%d Objekte", files.count)
        form = FormPanel(title: L("%@ zu einem Archiv packen", what), ok: L("Packen"))
        folder = FolderField(dir.path)
        super.init()
        let base = files.count == 1 ? (files[0].hasDirectoryPath ? files[0].lastPathComponent : files[0].deletingPathExtension().lastPathComponent)
                                    : dir.lastPathComponent
        name.stringValue = "\(base == "/" ? L("Archiv") : base).zip"
        format.target = self; format.action = #selector(formatChanged)
        form.row(L("Archivname:"), name); form.row(L("Speichern in:"), folder)
        form.row(L("Format:"), format); form.row(L("Kompression:"), level)
        form.row(L("Passwort:"), pw1); form.row(L("Wiederholen:"), pw2)
        form.row("", FormPanel.note(L("Passwörter gibt es nur für ZIP (AES-256). Dateinamen bleiben auch mit Passwort sichtbar.")))
        form.row("", trash)
        form.validate = { [unowned self] in
            if name.stringValue.trimmingCharacters(in: .whitespaces).isEmpty || name.stringValue.contains("/") { return L("Bitte gib einen gültigen Archivnamen ein.") }
            var d: ObjCBool = false
            if !FileManager.default.fileExists(atPath: folder.path, isDirectory: &d) || !d.boolValue { return L("Den Zielordner gibt es nicht.") }
            if current == .zip && pw1.stringValue != pw2.stringValue { return L("Die beiden Passwörter stimmen nicht überein.") }
            return nil
        }
    }

    @objc private func formatChanged() {
        var n = name.stringValue
        for e in ArchiveFormat.allCases.map(\.ext).sorted(by: { $0.count > $1.count }) where n.lowercased().hasSuffix("." + e) { n = String(n.dropLast(e.count + 1)); break }
        name.stringValue = n + "." + current.ext
        let zip = current == .zip
        pw1.isEnabled = zip; pw2.isEnabled = zip; level.isEnabled = current != .tar
        if !zip { pw1.stringValue = ""; pw2.stringValue = "" }
    }

    func run(on w: NSWindow) -> AddOptions? {
        guard form.run(on: w) else { return nil }
        var n = name.stringValue.trimmingCharacters(in: .whitespaces)
        if !n.lowercased().hasSuffix("." + current.ext) { n += "." + current.ext }
        return AddOptions(output: URL(fileURLWithPath: folder.path).appendingPathComponent(n), format: current,
                          level: [0, 1, 6, 9][level.indexOfSelectedItem],
                          password: pw1.stringValue.isEmpty ? nil : pw1.stringValue, trash: trash.state == .on)
    }
    #if SNAPSHOT
    var panel: NSWindow { form.window }
    #endif
}

struct ExtractOptions { var dest: URL; var mode: OverwriteMode; var subfolder: Bool; var reveal: Bool }

final class ExtractDialog {
    private let form: FormPanel, folder: FolderField
    private let mode = popup([L("Nachfragen"), L("Überschreiben"), L("Überspringen"), L("Automatisch umbenennen")])
    private let sub: NSButton
    private let reveal = NSButton(checkboxWithTitle: L("Zielordner danach im Finder zeigen"), target: nil, action: nil)

    init(title: String, folder dir: URL, subfolder: String) {
        form = FormPanel(title: title, ok: L("Entpacken"))
        folder = FolderField(dir.path)
        sub = NSButton(checkboxWithTitle: subfolder, target: nil, action: nil)
        sub.state = .on
        form.row(L("Entpacken nach:"), folder); form.row("", sub)
        form.row(L("Vorhandene Dateien:"), mode); form.row("", reveal)
        form.validate = { [unowned self] in folder.path.hasPrefix("/") ? nil : L("Bitte wähle einen Zielordner.") }
    }
    func run(on w: NSWindow) -> ExtractOptions? {
        guard form.run(on: w) else { return nil }
        return ExtractOptions(dest: URL(fileURLWithPath: folder.path), mode: OverwriteMode(rawValue: mode.indexOfSelectedItem)!,
                              subfolder: sub.state == .on, reveal: reveal.state == .on)
    }
}

/// Fortschrittsfenster; fragt den Stand zehnmal pro Sekunde ab.
final class ProgressSheet: NSObject {
    let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 150), styleMask: [.titled], backing: .buffered, defer: true)
    private let bar = NSProgressIndicator(), file = NSTextField(labelWithString: " "), info = NSTextField(labelWithString: " ")
    private let cancel = NSButton(title: L("Abbrechen"), target: nil, action: nil)
    private let progress: JobProgress, start = Date()
    private var timer: Timer?

    init(title: String, progress: JobProgress) {
        self.progress = progress
        super.init()
        let head = NSTextField(labelWithString: title); head.font = .boldSystemFont(ofSize: 14)
        bar.isIndeterminate = false; bar.maxValue = 1
        file.lineBreakMode = .byTruncatingMiddle; file.textColor = .secondaryLabelColor
        info.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        cancel.target = self; cancel.action = #selector(stop); cancel.keyEquivalent = "\u{1b}"
        let c = window.contentView!
        for (i, v) in [head, file, bar, info, cancel].enumerated() {
            v.frame = [NSRect(x: 20, y: 116, width: 400, height: 20), NSRect(x: 20, y: 90, width: 400, height: 18),
                       NSRect(x: 20, y: 62, width: 400, height: 20), NSRect(x: 20, y: 24, width: 260, height: 16),
                       NSRect(x: 316, y: 14, width: 108, height: 32)][i]
            c.addSubview(v)
        }
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common); timer = t
    }
    func tick() {
        let f = progress.fraction, s = Date().timeIntervalSince(start)
        bar.doubleValue = f; file.stringValue = progress.file
        func clock(_ t: Double) -> String { String(format: "%d:%02d", Int(t) / 60, Int(t) % 60) }
        info.stringValue = "\(Int(f * 100)) %   " + L("Zeit %@", clock(s)) + (s > 2 && f > 0.02 && f < 1 ? "   " + L("Rest etwa %@", clock(s / f - s)) : "")
    }
    @objc private func stop() { progress.cancel(); cancel.isEnabled = false }
    func close() { timer?.invalidate(); window.sheetParent?.endSheet(window); window.orderOut(nil) }
}
