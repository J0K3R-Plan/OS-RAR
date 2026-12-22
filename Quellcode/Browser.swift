import AppKit
import UniformTypeIdentifiers

struct Row { var name: String; var isDir: Bool; var size: Int64?; var date: Date?; var kind: String; var url: URL?; var path: String?; var encrypted = false; var isUp = false }

final class FileTable: NSTableView {
    var onOpen: () -> Void = {}, onUp: () -> Void = {}
    override func keyDown(with e: NSEvent) {
        switch e.keyCode {
        case 36, 76: onOpen()
        case 51 where !e.modifierFlags.contains(.command): onUp()
        default: super.keyDown(with: e)
        }
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        let r = row(at: convert(event.locationInWindow, from: nil))
        if r >= 0, !selectedRowIndexes.contains(r) { selectRowIndexes([r], byExtendingSelection: false) }
        return menu
    }
}

final class Browser: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSToolbarDelegate,
                     NSMenuItemValidation, NSToolbarItemValidation, NSSearchFieldDelegate, NSFilePromiseProviderDelegate {
    private(set) var folder = FileManager.default.homeDirectoryForCurrentUser
    private(set) var archive: ArchiveInfo?
    private var inner = "", password: String?
    private var all: [Row] = [], rows: [Row] = []
    private(set) var busy = false
    private var temps: [URL] = []

    private let table = FileTable(), address = NSTextField(), search = NSSearchField()
    private let status = NSTextField(labelWithString: ""), total = NSTextField(labelWithString: "")
    private let addressIcon = NSImageView()
    private let promiseQueue: OperationQueue = { let q = OperationQueue(); q.maxConcurrentOperationCount = 1; return q }()

    init() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 940, height: 600), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        super.init(window: w)
        w.title = "OS RAR"; w.minSize = NSSize(width: 680, height: 360); w.delegate = self; w.center()
        w.setFrameAutosaveName("Hauptfenster"); w.toolbarStyle = .expanded; w.tabbingMode = .disallowed
        let tb = NSToolbar(identifier: "Haupt"); tb.delegate = self; tb.displayMode = .iconAndLabel; w.toolbar = tb
        build(w.contentView!)
        reload()
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Aufbau

    private func build(_ c: NSView) {
        let up = NSButton(image: NSImage(systemSymbolName: "arrow.up", accessibilityDescription: L("Eine Ebene höher"))!, target: self, action: #selector(goUp(_:)))
        up.toolTip = L("Eine Ebene höher (Rücktaste)")
        address.target = self; address.action = #selector(goAddress); address.cell?.sendsActionOnEndEditing = false
        address.lineBreakMode = .byTruncatingHead; address.setAccessibilityLabel(L("Adresse"))
        addressIcon.widthAnchor.constraint(equalToConstant: 18).isActive = true
        addressIcon.heightAnchor.constraint(equalToConstant: 18).isActive = true
        search.placeholderString = L("Suchen"); search.delegate = self
        search.widthAnchor.constraint(equalToConstant: 190).isActive = true
        address.setContentHuggingPriority(.init(1), for: .horizontal)
        address.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        let top = NSStackView(views: [up, addressIcon, address, search])
        top.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)

        for (id, title, width) in [("name", L("Name"), 380.0), ("size", L("Größe"), 100), ("kind", L("Typ"), 190), ("date", L("Geändert"), 150)] {
            let col = NSTableColumn(identifier: .init(id)); col.title = title; col.width = width; col.minWidth = 60
            col.sortDescriptorPrototype = NSSortDescriptor(key: id, ascending: true)
            if id == "size" { col.headerCell.alignment = .right }
            table.addTableColumn(col)
        }
        table.style = .fullWidth; table.usesAlternatingRowBackgroundColors = true; table.allowsMultipleSelection = true
        table.rowHeight = 22; table.dataSource = self; table.delegate = self
        table.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]
        table.target = self; table.doubleAction = #selector(doubleClick)
        table.onOpen = { [weak self] in self?.openSelected(nil) }; table.onUp = { [weak self] in self?.goUp(nil) }
        table.registerForDraggedTypes([.fileURL])
        table.setDraggingSourceOperationMask(.copy, forLocal: false)
        let m = NSMenu()
        for (t, a) in [(L("Öffnen"), #selector(openSelected(_:))), (L("Hinzufügen …"), #selector(add(_:))), (L("Entpacken nach …"), #selector(extract(_:))), (L("Hier entpacken"), #selector(extractHere(_:))),
                       (L("Testen"), #selector(test(_:))), (L("Info"), #selector(info(_:))), (L("Löschen"), #selector(remove(_:)))] {
            m.addItem(withTitle: t, action: a, keyEquivalent: "").target = self
        }
        table.menu = m
        let scroll = NSScrollView(); scroll.documentView = table; scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = true; scroll.autohidesScrollers = true

        for l in [status, total] { l.font = .systemFont(ofSize: 11); l.textColor = .secondaryLabelColor; l.lineBreakMode = .byTruncatingTail }
        let gap = NSView(); gap.setContentHuggingPriority(.init(1), for: .horizontal)
        let bottom = NSStackView(views: [status, gap, total])
        bottom.edgeInsets = NSEdgeInsets(top: 4, left: 12, bottom: 5, right: 12)

        let line = NSBox(); line.boxType = .separator
        let s = NSStackView(views: [top, scroll, line, bottom])
        s.orientation = .vertical; s.spacing = 0; s.translatesAutoresizingMaskIntoConstraints = false
        c.addSubview(s)
        NSLayoutConstraint.activate([s.leadingAnchor.constraint(equalTo: c.leadingAnchor), s.trailingAnchor.constraint(equalTo: c.trailingAnchor),
                                     s.topAnchor.constraint(equalTo: c.topAnchor), s.bottomAnchor.constraint(equalTo: c.bottomAnchor)]
            + [top, scroll, line, bottom].map { $0.widthAnchor.constraint(equalTo: s.widthAnchor) })
        scroll.setContentHuggingPriority(.init(1), for: .vertical)
        window?.initialFirstResponder = table
    }

    private static let tools: [(String, String, String, NSColor, Selector, String)] = [
        ("add", L("Hinzufügen"), "shippingbox.fill", .systemTeal, #selector(add(_:)), L("Dateien zu einem Archiv packen")),
        ("extract", L("Entpacken nach"), "tray.and.arrow.up.fill", .systemBlue, #selector(extract(_:)), L("Archiv in einen Ordner entpacken")),
        ("test", L("Testen"), "checkmark.seal.fill", .systemGreen, #selector(test(_:)), L("Archiv auf Fehler prüfen")),
        ("view", L("Ansehen"), "eye.fill", .systemIndigo, #selector(openSelected(_:)), L("Auswahl öffnen")),
        ("delete", L("Löschen"), "trash.fill", .systemRed, #selector(remove(_:)), L("Auswahl löschen")),
        ("find", L("Suchen"), "magnifyingglass", .systemOrange, #selector(find(_:)), L("Dateien suchen")),
        ("info", L("Info"), "info.circle.fill", .systemGray, #selector(info(_:)), L("Informationen anzeigen"))]

    func toolbarDefaultItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] { Self.tools.map { .init($0.0) } }
    func toolbarAllowedItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(t) }
    func toolbar(_ t: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar f: Bool) -> NSToolbarItem? {
        guard let d = Self.tools.first(where: { $0.0 == id.rawValue }) else { return nil }
        let i = NSToolbarItem(itemIdentifier: id)
        i.label = d.1; i.toolTip = d.5; i.target = self; i.action = d.4
        let conf = NSImage.SymbolConfiguration(pointSize: 17, weight: .medium).applying(.init(paletteColors: [d.0 == "test" || d.0 == "info" ? .white : d.3, d.3]))
        i.image = NSImage(systemSymbolName: d.2, accessibilityDescription: d.1)?.withSymbolConfiguration(conf)
        return i
    }

    private func enabled(_ a: Selector?) -> Bool {
        if busy { return false }
        let sel = selected
        switch a {
        case #selector(extract(_:)), #selector(test(_:)), #selector(extractHere(_:)): return archive != nil || sel.contains { $0.url.map(Engine.isArchive) ?? false }
        case #selector(openSelected(_:)): return table.selectedRowIndexes.count == 1
        case #selector(remove(_:)): return !sel.isEmpty && (archive?.canModify ?? true)
        case #selector(add(_:)): return archive?.canModify ?? true
        case #selector(info(_:)): return archive != nil || sel.count == 1
        case #selector(goUp(_:)): return archive != nil || folder.path != "/"
        default: return true
        }
    }
    func validateMenuItem(_ i: NSMenuItem) -> Bool { enabled(i.action) }
    func validateToolbarItem(_ i: NSToolbarItem) -> Bool { enabled(i.action) }

    // MARK: Inhalt

    private var selected: [Row] { table.selectedRowIndexes.compactMap { rows.indices.contains($0) && !rows[$0].isUp ? rows[$0] : nil } }

    private func kind(_ name: String, _ isDir: Bool) -> String {
        if isDir { return L("Ordner") }
        let e = (name as NSString).pathExtension
        if let d = UTType(filenameExtension: e)?.localizedDescription, !e.isEmpty { return d }
        return e.isEmpty ? L("Datei") : L("%@-Datei", e.uppercased())
    }

    func reload(keepSelection: Bool = false) {
        let keep = keepSelection ? Set(selected.map(\.name)) : []
        all = archive.map(archiveRows) ?? diskRows()
        if let a = archive {
            address.stringValue = a.url.path + (inner.isEmpty ? "" : "/" + inner)
            window?.title = "\(a.url.lastPathComponent) – OS RAR"
            addressIcon.image = NSWorkspace.shared.icon(forFile: a.url.path)
        } else {
            address.stringValue = folder.path
            window?.title = "\(FileManager.default.displayName(atPath: folder.path)) – OS RAR"
            addressIcon.image = NSWorkspace.shared.icon(forFile: folder.path)
        }
        filter()
        if !keep.isEmpty { table.selectRowIndexes(IndexSet(rows.indices.filter { keep.contains(rows[$0].name) }), byExtendingSelection: false) }
    }

    private func diskRows() -> [Row] {
        do {
            let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey], options: .skipsHiddenFiles)
            return urls.map { u in
                let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey])
                let dir = v?.isDirectory == true && v?.isPackage != true
                return Row(name: u.lastPathComponent, isDir: dir, size: v?.isDirectory == true ? nil : v?.fileSize.map(Int64.init),
                           date: v?.contentModificationDate, kind: kind(u.lastPathComponent, dir), url: u)
            }
        } catch {
            DispatchQueue.main.async { self.alert(L("Der Ordner lässt sich nicht öffnen."), error.localizedDescription) }
            return []
        }
    }

    private func archiveRows(_ a: ArchiveInfo) -> [Row] {
        let q = search.stringValue
        func row(_ i: ArchiveItem, _ n: String) -> Row {
            Row(name: n, isDir: i.isDir, size: i.isDir ? nil : i.size, date: i.date, kind: i.isLink ? L("Verweis") : kind(n, i.isDir), path: i.path, encrypted: i.encrypted)
        }
        if !q.isEmpty { return a.items.map { row($0, $0.path) } }   // Suche durch das ganze Archiv
        var out: [String: Row] = [:], sums: [String: Int64] = [:]
        let pre = inner.isEmpty ? "" : inner + "/"
        for i in a.items where i.path.hasPrefix(pre) {
            let rest = i.path.dropFirst(pre.count)
            if rest.isEmpty { continue }
            if let s = rest.firstIndex(of: "/") {
                let n = String(rest[..<s])
                sums[n, default: 0] += i.size ?? 0
                if out[n] == nil { out[n] = Row(name: n, isDir: true, size: nil, date: nil, kind: L("Ordner"), path: pre + n) }
            } else {
                let n = String(rest)
                out[n] = row(i, n)
            }
        }
        for (n, s) in sums where out[n]?.isDir == true { out[n]!.size = s }
        return Array(out.values)
    }

    private func filter() {
        let q = search.stringValue
        var r = q.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(q) }
        if let d = table.sortDescriptors.first {
            r.sort { a, b in
                if a.isDir != b.isDir { return a.isDir }
                var o: ComparisonResult = .orderedSame
                switch d.key {
                case "size": o = (a.size ?? -1) == (b.size ?? -1) ? .orderedSame : (a.size ?? -1) < (b.size ?? -1) ? .orderedAscending : .orderedDescending
                case "date": o = (a.date ?? .distantPast).compare(b.date ?? .distantPast)
                case "kind": o = a.kind.localizedStandardCompare(b.kind)
                default: break
                }
                if o == .orderedSame {
                    o = a.name.localizedStandardCompare(b.name)
                    if d.key != "name" { return o == .orderedAscending }
                }
                return o == (d.ascending ? .orderedAscending : .orderedDescending)
            }
        }
        if q.isEmpty, archive != nil || folder.path != "/" { r.insert(Row(name: "..", isDir: true, kind: L("Eine Ebene höher"), isUp: true), at: 0) }
        rows = r
        table.reloadData()
        updateStatus()
    }

    private func updateStatus() {
        func sum(_ r: [Row]) -> String {
            let d = r.filter(\.isDir).count, f = r.count - d
            return L("Ordner: %d, Dateien: %d, %@", d, f, bytes(r.reduce(0) { $0 + ($1.size ?? 0) }))
        }
        let s = selected
        var left = s.isEmpty ? L("Nichts ausgewählt") : L("Ausgewählt: %@", sum(s))
        if let a = archive {
            left = a.formatName + (a.encrypted ? ", " + L("verschlüsselt") : "") + (a.canModify ? "" : ", " + L("nur lesbar")) + "  |  " + left
        }
        status.stringValue = left
        total.stringValue = L("Gesamt: %@", sum(rows.filter { !$0.isUp }))
    }

    func controlTextDidChange(_ n: Notification) {
        guard n.object as? NSSearchField === search else { return }
        if archive != nil { all = archiveRows(archive!) }
        filter()
    }

    func numberOfRows(in t: NSTableView) -> Int { rows.count }
    func tableViewSelectionDidChange(_ n: Notification) { updateStatus() }
    func tableView(_ t: NSTableView, sortDescriptorsDidChange o: [NSSortDescriptor]) { filter() }
    private let dates: DateFormatter = { let d = DateFormatter(); d.locale = Locale(identifier: "en_US_POSIX"); d.dateFormat = L("dd.MM.yyyy HH:mm"); return d }()

    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row i: Int) -> NSView? {
        guard let id = c?.identifier else { return nil }
        let r = rows[i], isName = id.rawValue == "name"
        let v = t.makeView(withIdentifier: id, owner: nil) as? NSTableCellView ?? {
            let v = NSTableCellView(); v.identifier = id
            let f = NSTextField(labelWithString: ""); f.translatesAutoresizingMaskIntoConstraints = false
            f.lineBreakMode = isName ? .byTruncatingMiddle : .byTruncatingTail
            f.setContentCompressionResistancePriority(.init(1), for: .horizontal)
            v.addSubview(f); v.textField = f
            var lead = v.leadingAnchor
            if isName {
                let m = NSImageView(); m.translatesAutoresizingMaskIntoConstraints = false
                v.addSubview(m); v.imageView = m; lead = m.trailingAnchor
                NSLayoutConstraint.activate([m.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 4), m.centerYAnchor.constraint(equalTo: v.centerYAnchor),
                                             m.widthAnchor.constraint(equalToConstant: 17), m.heightAnchor.constraint(equalToConstant: 17)])
            } else { f.textColor = .secondaryLabelColor }
            if id.rawValue == "size" { f.alignment = .right }
            if id.rawValue != "name" { f.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular) }
            NSLayoutConstraint.activate([f.leadingAnchor.constraint(equalTo: lead, constant: 6), f.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -4), f.centerYAnchor.constraint(equalTo: v.centerYAnchor)])
            return v
        }()
        switch id.rawValue {
        case "name":
            v.textField?.stringValue = r.name + (r.encrypted ? " *" : "")
            v.toolTip = r.encrypted ? L("Mit Passwort geschützt") : nil
            v.imageView?.image = r.isUp ? NSImage(systemSymbolName: "arrow.turn.left.up", accessibilityDescription: nil)
                : r.url.map { NSWorkspace.shared.icon(forFile: $0.path) }
                ?? NSWorkspace.shared.icon(for: r.isDir ? .folder : UTType(filenameExtension: (r.name as NSString).pathExtension) ?? .data)
        case "size": v.textField?.stringValue = r.size.map(bytes) ?? ""
        case "kind": v.textField?.stringValue = r.kind
        default: v.textField?.stringValue = r.date.map(dates.string) ?? ""
        }
        return v
    }

    // MARK: Navigation

    func show(folder f: URL) {
        archive = nil; inner = ""; password = nil; folder = f; search.stringValue = ""
        reload()
    }

    func open(archive u: URL) {
        guard !busy else { NSSound.beep(); return }
        job(L("Archiv wird gelesen"), { try Engine.list(u, progress: $0) }) { [self] i in
            archive = i; inner = ""; password = nil; folder = u.deletingLastPathComponent(); search.stringValue = ""
            reload()
            if i.unsafeCount > 0 { alert(L("Vorsicht bei diesem Archiv"), L("Einträge mit unsicheren Pfaden: %d. Sie werden weder angezeigt noch entpackt.", i.unsafeCount)) }
        }
    }

    @objc private func doubleClick() { if table.clickedRow >= 0 { openSelected(nil) } }

    @objc func goUp(_ s: Any?) {
        guard !busy else { return }
        let from: String
        if let a = archive {
            if inner.isEmpty { from = a.url.lastPathComponent; show(folder: folder) }
            else { from = (inner as NSString).lastPathComponent; inner = (inner as NSString).deletingLastPathComponent; search.stringValue = ""; reload() }
        } else {
            guard folder.path != "/" else { return }
            from = folder.lastPathComponent; show(folder: folder.deletingLastPathComponent())
        }
        if let i = rows.firstIndex(where: { $0.name == from }) { table.selectRowIndexes([i], byExtendingSelection: false); table.scrollRowToVisible(i) }
    }

    @objc private func goAddress() {
        guard !busy else { return }
        let p = (address.stringValue as NSString).expandingTildeInPath
        if let a = archive, p.hasPrefix(a.url.path) {
            let rest = String(p.dropFirst(a.url.path.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if rest.isEmpty || a.items.contains(where: { $0.path.hasPrefix(rest + "/") }) { inner = rest; search.stringValue = ""; reload(); window?.makeFirstResponder(table); return }
        }
        var d: ObjCBool = false
        if FileManager.default.fileExists(atPath: p, isDirectory: &d) {
            d.boolValue ? show(folder: URL(fileURLWithPath: p)) : open(archive: URL(fileURLWithPath: p))
            window?.makeFirstResponder(table)
        } else { alert(L("Diesen Ort gibt es nicht."), p) }
    }

    @objc func openDocument(_ s: Any?) {
        guard !busy else { return }
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.prompt = L("Öffnen")
        if p.runModal() == .OK, let u = p.url { u.hasDirectoryPath ? show(folder: u) : open(archive: u) }
    }

    @objc func find(_ s: Any?) { window?.makeFirstResponder(search) }

    @objc func openSelected(_ s: Any?) {
        guard !busy, table.selectedRowIndexes.count == 1, let i = table.selectedRowIndexes.first, rows.indices.contains(i) else { return }
        let r = rows[i]
        if r.isUp { goUp(nil); return }
        if let u = r.url {
            if r.isDir { show(folder: u) } else if Engine.isArchive(u) { open(archive: u) } else { NSWorkspace.shared.open(u) }
        } else if let p = r.path, let a = archive {
            if r.isDir { inner = p; search.stringValue = ""; reload(); return }
            let tmp = newTemp(), known = password
            job(L("Datei wird entpackt"), { [self] pr -> String? in
                let pw = try unlock(a, known, pr)
                let rep = try Engine.extract(a.url, selection: [p], strip: (p as NSString).deletingLastPathComponent, to: tmp, mode: .overwrite, password: pw, progress: pr)
                if let x = rep.problems.first { throw PackError.message(x) }
                return pw
            }) { [self] pw in
                password = pw
                let u = tmp.appendingPathComponent((p as NSString).lastPathComponent)
                if Engine.isArchive(u) { open(archive: u) } else { NSWorkspace.shared.open(u) }
            }
        }
    }

    private func newTemp() -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("OSRAR-" + UUID().uuidString)
        temps.append(u); return u
    }
    func cleanUp() { temps.forEach { try? FileManager.default.removeItem(at: $0) } }

    // MARK: Arbeiten im Hintergrund

    private func job<T>(_ title: String, _ work: @escaping (JobProgress) throws -> T, done: @escaping (T) -> Void) {
        guard !busy, let w = window else { return }
        busy = true
        let p = JobProgress(), sheet = ProgressSheet(title: title, progress: p)
        // Kurze Vorgänge sollen kein Fenster aufblitzen lassen
        let show = DispatchWorkItem { w.beginSheet(sheet.window) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: show)
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Result { try work(p) }
            DispatchQueue.main.async { [self] in
                show.cancel(); sheet.close(); busy = false
                w.toolbar?.validateVisibleItems()
                switch r {
                case .success(let v): done(v)
                case .failure(PackError.cancelled): if archive == nil { reload(keepSelection: true) }
                case .failure(let e): if archive == nil { reload(keepSelection: true) }; alert(L("Das hat nicht geklappt."), e.localizedDescription)
                }
            }
        }
    }

    /// Fragt auf dem Arbeitsthread nach dem Passwort, bis es stimmt.
    private func unlock(_ a: ArchiveInfo, _ known: String?, _ p: JobProgress) throws -> String? {
        guard a.encrypted else { return nil }
        guard a.passwordSupported else { throw PackError.message(L("Verschlüsselte %@-Archive werden nicht unterstützt. Passwörter funktionieren nur bei ZIP.", a.formatName)) }
        if let known, try Engine.passwordWorks(a.url, known) { return known }
        var wrong = false
        while true {
            let pw: String? = DispatchQueue.main.sync {
                let al = NSAlert(); al.messageText = wrong ? L("Das Passwort ist falsch") : L("Passwort eingeben")
                al.informativeText = L("%@ ist geschützt.", quoted(a.url.lastPathComponent))
                let f = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
                al.accessoryView = f; al.addButton(withTitle: "OK"); al.addButton(withTitle: L("Abbrechen"))
                al.window.initialFirstResponder = f
                return al.runModal() == .alertFirstButtonReturn ? f.stringValue : nil
            }
            guard let pw else { throw PackError.cancelled }
            try p.check()
            if try !pw.isEmpty && Engine.passwordWorks(a.url, pw) { return pw }
            wrong = true
        }
    }

    private func conflict(_ path: String) -> ConflictAnswer? {
        DispatchQueue.main.sync {
            let a = NSAlert(); a.messageText = L("%@ gibt es schon.", quoted((path as NSString).lastPathComponent))
            a.informativeText = L("Ort: %@", (path as NSString).deletingLastPathComponent)
            for t in [L("Überschreiben"), L("Überspringen"), L("Umbenennen"), L("Abbrechen")] { a.addButton(withTitle: t) }
            a.showsSuppressionButton = true; a.suppressionButton?.title = L("Für alle weiteren Dateien übernehmen")
            let i = a.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            guard i < 3 else { return nil }
            return ConflictAnswer(mode: [.overwrite, .skip, .rename][i], forAll: a.suppressionButton?.state == .on)
        }
    }

    private func alert(_ t: String, _ s: String) {
        let a = NSAlert(); a.messageText = t; a.informativeText = s
        if let w = window, w.isVisible, w.attachedSheet == nil { a.beginSheetModal(for: w) } else { a.runModal() }
    }
    private func confirm(_ t: String, _ s: String, _ ok: String) -> Bool {
        let a = NSAlert(); a.messageText = t; a.informativeText = s
        a.addButton(withTitle: ok); a.addButton(withTitle: L("Abbrechen"))
        return a.runModal() == .alertFirstButtonReturn
    }
    private func problems(_ title: String, _ p: [String]) {
        guard !p.isEmpty else { return }
        alert(title, p.prefix(12).joined(separator: "\n") + (p.count > 12 ? "\n" + L("… und %d weitere", p.count - 12) : ""))
    }

    // MARK: Befehle

    @objc func add(_ s: Any?) {
        guard !busy else { return }
        var files = archive == nil ? selected.compactMap(\.url) : []
        if files.isEmpty {
            let p = NSOpenPanel(); p.canChooseDirectories = true; p.allowsMultipleSelection = true; p.prompt = L("Hinzufügen")
            p.message = L("Welche Dateien oder Ordner sollen ins Archiv?")
            guard p.runModal() == .OK else { return }
            files = p.urls
        }
        archive == nil ? pack(files) : addToArchive(files, ask: false)
    }

    func pack(_ files: [URL]) {
        guard !busy, !files.isEmpty, let w = window, let o = AddDialog(files: files, folder: files[0].deletingLastPathComponent()).run(on: w) else { return }
        if files.contains(where: { $0.standardizedFileURL == o.output.standardizedFileURL }) { alert(L("Das Archiv kann nicht sich selbst enthalten."), L("Bitte wähle einen anderen Namen.")); return }
        if FileManager.default.fileExists(atPath: o.output.path),
           !confirm(L("%@ gibt es schon.", quoted(o.output.lastPathComponent)), L("Beim Ersetzen geht der bisherige Inhalt verloren."), L("Ersetzen")) { return }
        job(L("Archiv wird erstellt"), { try Engine.create(o.output, format: o.format, level: o.level, password: o.password, files: files, progress: $0) }) { [self] r in
            show(folder: o.output.deletingLastPathComponent())
            if let i = rows.firstIndex(where: { $0.name == o.output.lastPathComponent }) { table.selectRowIndexes([i], byExtendingSelection: false); table.scrollRowToVisible(i) }
            if r.problems.isEmpty {
                if o.trash { NSWorkspace.shared.recycle(files) { _, e in DispatchQueue.main.async { self.reload(keepSelection: true); if let e { self.alert(L("Die Originale konnten nicht in den Papierkorb gelegt werden."), e.localizedDescription) } } } }
            } else { problems(o.trash ? L("Nicht alles wurde gepackt. Die Originale bleiben deshalb erhalten.") : L("Nicht alles wurde gepackt."), r.problems) }
        }
    }

    private func addToArchive(_ files: [URL], ask: Bool) {
        guard let a = archive, a.canModify else { alert(L("Dieses Archiv kann nur gelesen werden."), L("Hinzufügen geht bei ZIP, 7z und TAR ohne Passwort.")); return }
        if ask, !confirm(L("%@ hinzufügen?", files.count == 1 ? quoted(files[0].lastPathComponent) : L("%d Objekte", files.count)), L("Gleichnamige Dateien im Archiv werden ersetzt."), L("Hinzufügen")) { return }
        let pre = inner
        change(L("Dateien werden hinzugefügt")) { try Engine.modify(a, add: files, prefix: pre, progress: $0) }
    }

    private func change(_ title: String, _ work: @escaping (JobProgress) throws -> Report) {
        guard let u = archive?.url else { return }
        job(title, { p in (try work(p), try Engine.list(u, progress: p)) }) { [self] r, i in
            archive = i
            while !inner.isEmpty, !i.items.contains(where: { $0.path == inner || $0.path.hasPrefix(inner + "/") }) { inner = (inner as NSString).deletingLastPathComponent }
            reload(); problems(L("Nicht alles wurde hinzugefügt."), r.problems)
        }
    }

    @objc func remove(_ s: Any?) {
        let sel = selected
        guard !busy, !sel.isEmpty else { return }
        let what = sel.count == 1 ? quoted(sel[0].name) : L("%d Objekte", sel.count)
        if let a = archive {
            guard a.canModify, confirm(L("%@ aus dem Archiv löschen?", what), L("Das lässt sich nicht rückgängig machen."), L("Löschen")) else { return }
            change(L("Dateien werden gelöscht")) { try Engine.modify(a, remove: Set(sel.compactMap(\.path)), progress: $0) }
        } else {
            guard confirm(L("%@ in den Papierkorb legen?", what), "", L("In den Papierkorb")) else { return }
            NSWorkspace.shared.recycle(sel.compactMap(\.url)) { _, e in
                DispatchQueue.main.async { self.reload(); if let e { self.alert(L("Löschen nicht möglich."), e.localizedDescription) } }
            }
        }
    }

    @objc func extract(_ s: Any?) {
        guard !busy, let w = window else { return }
        let sel = selected, base: URL, title: String, sub: String
        if let a = archive {
            base = a.url.path.hasPrefix(FileManager.default.temporaryDirectory.path) ? FileManager.default.homeDirectoryForCurrentUser : folder
            title = L("%@ entpacken", sel.isEmpty ? quoted(a.url.lastPathComponent) : L("%d Objekte", sel.count))
            sub = L("In neuen Ordner %@ entpacken", quoted(Engine.baseName(a.url)))
        } else {
            let u = sel.compactMap(\.url).filter(Engine.isArchive)
            guard !u.isEmpty else { return }
            base = folder; title = L("%@ entpacken", u.count == 1 ? quoted(u[0].lastPathComponent) : L("%d Objekte", u.count))
            sub = u.count == 1 ? L("In neuen Ordner %@ entpacken", quoted(Engine.baseName(u[0]))) : L("Jedes Archiv in einen eigenen Ordner entpacken")
        }
        guard let o = ExtractDialog(title: title, folder: base, subfolder: sub).run(on: w) else { return }
        startExtract(o)
    }
    @objc func extractHere(_ s: Any?) {
        guard !busy else { return }
        startExtract(ExtractOptions(dest: folder, mode: .ask, subfolder: false, reveal: false))
    }

    private func startExtract(_ o: ExtractOptions) {
        let open = archive, known = password, pre = inner, sel = selected
        let picks: Set<String>? = open == nil || sel.isEmpty ? nil : Set(sel.compactMap(\.path))
        let urls = open.map { [$0.url] } ?? sel.compactMap(\.url).filter(Engine.isArchive)
        guard !urls.isEmpty else { return }
        job(L("Archiv wird entpackt"), { [self] p -> (Report, String?) in
            var sum = Report(), pw = known
            for u in urls {
                let i = try open ?? Engine.list(u, progress: p)
                pw = try unlock(i, open == nil ? nil : known, p)
                p.fraction = 0
                let to = o.subfolder ? o.dest.appendingPathComponent(Engine.baseName(u)) : o.dest
                let r = try Engine.extract(u, selection: picks, strip: picks == nil ? "" : pre, to: to, mode: o.mode, password: pw, progress: p, onConflict: conflict)
                sum.files += r.files; sum.skipped += r.skipped; sum.problems += r.problems
            }
            return (sum, pw)
        }) { [self] r, pw in
            if archive != nil { password = pw } else { reload(keepSelection: true) }
            status.stringValue = L("Entpackte Dateien: %d", r.files) + (r.skipped > 0 ? ", " + L("übersprungen: %d", r.skipped) : "")
            problems(L("Beim Entpacken gab es Probleme."), r.problems)
            if o.reveal { NSWorkspace.shared.open(o.subfolder && urls.count == 1 ? o.dest.appendingPathComponent(Engine.baseName(urls[0])) : o.dest) }
        }
    }

    @objc func test(_ s: Any?) {
        guard !busy else { return }
        let open = archive, known = password
        let urls = open.map { [$0.url] } ?? selected.compactMap(\.url).filter(Engine.isArchive)
        guard !urls.isEmpty else { return }
        job(L("Archiv wird getestet"), { [self] p -> Report in
            var sum = Report()
            for u in urls {
                let i = try open ?? Engine.list(u, progress: p)
                let r = try Engine.test(u, password: try unlock(i, known, p), progress: p)
                sum.files += r.files; sum.problems += r.problems
            }
            return sum
        }) { [self] r in
            r.problems.isEmpty ? alert(L("Keine Fehler gefunden"), L("Geprüfte Dateien: %d", r.files)) : problems(L("Das Archiv ist beschädigt."), r.problems)
        }
    }

    @objc func info(_ s: Any?) {
        guard !busy else { return }
        func show(_ i: ArchiveInfo) {
            let f = i.items.filter { !$0.isDir }, size = f.reduce(Int64(0)) { $0 + ($1.size ?? 0) }
            let yes = { (b: Bool) in b ? L("ja") : L("nein") }
            alert(i.url.lastPathComponent, [
                L("Format: %@", i.formatName), L("Dateien: %d", f.count), L("Ordner: %d", i.items.count - f.count), L("Entpackt: %@", bytes(size)),
                L("Gepackt: %@", bytes(i.packedSize)) + (size > 0 ? " (\(Int((Double(i.packedSize) / Double(size) * 100).rounded())) %)" : ""),
                L("Passwort: %@", yes(i.encrypted)), L("Änderbar: %@", yes(i.canModify))].joined(separator: "\n"))
        }
        if let a = archive { show(a); return }
        guard selected.count == 1, let r = selected.first, let u = r.url else { return }
        if Engine.isArchive(u) { job(L("Archiv wird gelesen"), { try Engine.list(u, progress: $0) }, done: show) }
        else { alert(r.name, L("Typ: %@", r.kind) + (r.size.map { "\n" + L("Größe: %@", bytes($0)) } ?? "") + (r.date.map { "\n" + L("Geändert: %@", dates.string(from: $0)) } ?? "")) }
    }

    // MARK: Ziehen und Ablegen

    func tableView(_ t: NSTableView, validateDrop d: NSDraggingInfo, proposedRow r: Int, proposedDropOperation o: NSTableView.DropOperation) -> NSDragOperation {
        if busy || d.draggingSource as? NSTableView === t { return [] }
        t.setDropRow(-1, dropOperation: .on); return .copy
    }
    func tableView(_ t: NSTableView, acceptDrop d: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard let u = d.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !u.isEmpty else { return false }
        DispatchQueue.main.async { [self] in
            NSApp.activate(ignoringOtherApps: true)
            if archive != nil { addToArchive(u, ask: true) } else if u.count == 1, Engine.isArchive(u[0]) { open(archive: u[0]) } else { pack(u) }
        }
        return true
    }
    func tableView(_ t: NSTableView, pasteboardWriterForRow i: Int) -> NSPasteboardWriting? {
        let r = rows[i]
        if r.isUp || busy { return nil }
        if let u = r.url { return u as NSURL }
        guard let p = r.path, let a = archive else { return nil }
        let type: UTType = r.isDir ? .folder : UTType(filenameExtension: (p as NSString).pathExtension) ?? .data
        let f = NSFilePromiseProvider(fileType: type.identifier, delegate: self)
        f.userInfo = (a, p)
        return f
    }
    func operationQueue(for f: NSFilePromiseProvider) -> OperationQueue { promiseQueue }
    func filePromiseProvider(_ f: NSFilePromiseProvider, fileNameForType t: String) -> String {
        ((f.userInfo as? (ArchiveInfo, String))?.1 as NSString?)?.lastPathComponent ?? L("Datei")
    }
    func filePromiseProvider(_ f: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler done: @escaping (Error?) -> Void) {
        guard let (a, p) = f.userInfo as? (ArchiveInfo, String) else { done(PackError.cancelled); return }
        do {
            let (tmp, known) = DispatchQueue.main.sync { (newTemp(), password) }
            let pr = JobProgress(), pw = try unlock(a, known, pr)
            if pw != nil { DispatchQueue.main.sync { if archive?.url == a.url { password = pw } } }
            let r = try Engine.extract(a.url, selection: [p], strip: (p as NSString).deletingLastPathComponent, to: tmp, mode: .overwrite, password: pw, progress: pr)
            if let x = r.problems.first { throw PackError.message(x) }
            try FileManager.default.moveItem(at: tmp.appendingPathComponent((p as NSString).lastPathComponent), to: url)
            done(nil)
        } catch {
            done(error)
            if case PackError.cancelled = error { return }
            DispatchQueue.main.async { self.alert(L("Das Herausziehen hat nicht geklappt."), error.localizedDescription) }
        }
    }

    // MARK: Fenster

    func windowDidBecomeKey(_ n: Notification) { if archive == nil, !busy, window?.attachedSheet == nil, address.currentEditor() == nil { reload(keepSelection: true) } }
    func windowShouldClose(_ w: NSWindow) -> Bool { if busy { NSSound.beep() }; return !busy }

    #if SNAPSHOT
    func select(_ n: [String]) { table.selectRowIndexes(IndexSet(rows.indices.filter { n.contains(rows[$0].name) }), byExtendingSelection: false) }
    func enter(_ p: String) { inner = p; reload() }
    var names: [String] { rows.map(\.name) }
    func runExtract(_ o: ExtractOptions) { startExtract(o) }
    func query(_ q: String) { search.stringValue = q; all = archive.map(archiveRows) ?? all; filter() }
    #endif
}
