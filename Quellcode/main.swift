import AppKit

setlocale(LC_CTYPE, "en_US.UTF-8")   // libarchive braucht UTF-8 für Umlaute in Dateinamen

final class AppDelegate: NSObject, NSApplicationDelegate {
    var browser: Browser!
    private var pending: [URL] = []

    func applicationDidFinishLaunching(_ n: Notification) {
        browser = Browser()
        NSApp.mainMenu = menu()
        browser.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        handle(pending)
        #if SNAPSHOT
        snapshots(browser)
        #endif
    }
    func application(_ a: NSApplication, open urls: [URL]) { browser == nil ? pending = urls : handle(urls) }
    private func handle(_ u: [URL]) {
        guard let f = u.first else { return }
        browser.showWindow(nil)
        if u.count == 1, f.hasDirectoryPath { browser.show(folder: f) }
        else if u.count == 1 { browser.open(archive: f) }
        else { browser.pack(u) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply {
        if browser?.busy == true { NSSound.beep(); return .terminateCancel }
        return .terminateNow
    }
    func applicationWillTerminate(_ n: Notification) { browser?.cleanUp() }

    @objc private func setLanguage(_ s: NSMenuItem) {
        let new = s.tag < 0 ? nil : Language.allCases[s.tag]
        guard new != Language.chosen else { return }
        Language.chosen = new
        s.menu?.items.forEach { $0.state = $0 === s ? .on : .off }
        // Frage in der neuen Sprache stellen
        let l = new ?? .current, a = NSAlert()
        a.messageText = L("OS RAR neu starten?", in: l); a.informativeText = L("Die neue Sprache gilt nach dem Neustart der App.", in: l)
        a.addButton(withTitle: L("Neu starten", in: l)); a.addButton(withTitle: L("Später", in: l))
        guard a.runModal() == .alertFirstButtonReturn, browser?.busy != true else { return }
        let c = NSWorkspace.OpenConfiguration(); c.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: c) { _, e in
            DispatchQueue.main.async { if let e { NSAlert(error: e).runModal() } else { NSApp.terminate(nil) } }
        }
    }

    private func menu() -> NSMenu {
        let main = NSMenu()
        func sub(_ title: String, _ items: [(String, Selector?, String)]) -> NSMenu {
            let m = NSMenu(title: title), i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            for (t, a, k) in items { m.addItem(t == "-" ? .separator() : NSMenuItem(title: t, action: a, keyEquivalent: k)) }
            i.submenu = m; main.addItem(i); return m
        }
        let appMenu = sub("OS RAR", [(L("Über OS RAR"), #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""), ("-", nil, ""),
                           (L("OS RAR ausblenden"), #selector(NSApplication.hide(_:)), "h"), ("-", nil, ""), (L("OS RAR beenden"), #selector(NSApplication.terminate(_:)), "q")])
        // Sprachauswahl; die Namen stehen in der jeweils eigenen Sprache
        let langs = NSMenu(title: L("Sprache"))
        for (i, t) in ([L("Wie das System")] + Language.allCases.map(\.title)).enumerated() {
            let item = langs.addItem(withTitle: t, action: #selector(setLanguage(_:)), keyEquivalent: "")
            item.target = self; item.tag = i - 1
            item.state = (Language.chosen.map { Language.allCases.firstIndex(of: $0)! } ?? -1) == i - 1 ? .on : .off
            if i == 0 { langs.addItem(.separator()) }
        }
        let langItem = NSMenuItem(title: L("Sprache") + (Language.current == .en ? "" : " (Language)"), action: nil, keyEquivalent: "")
        langItem.image = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
        langItem.submenu = langs
        appMenu.insertItem(langItem, at: 2); appMenu.insertItem(.separator(), at: 3)
        _ = sub(L("Datei¦Menü"), [(L("Öffnen …"), #selector(Browser.openDocument(_:)), "o"), (L("Eine Ebene höher"), #selector(Browser.goUp(_:)), "\u{F700}"), ("-", nil, ""),
                          (L("Fenster schließen"), #selector(NSWindow.performClose(_:)), "w")])
        _ = sub(L("Bearbeiten"), [(L("Widerrufen"), Selector(("undo:")), "z"), ("-", nil, ""), (L("Ausschneiden"), #selector(NSText.cut(_:)), "x"), (L("Kopieren"), #selector(NSText.copy(_:)), "c"),
                               (L("Einsetzen"), #selector(NSText.paste(_:)), "v"), (L("Alles auswählen"), #selector(NSText.selectAll(_:)), "a"), ("-", nil, ""), (L("Suchen"), #selector(Browser.find(_:)), "f")])
        _ = sub(L("Befehle"), [(L("Hinzufügen …"), #selector(Browser.add(_:)), "n"), (L("Entpacken nach …"), #selector(Browser.extract(_:)), "e"), (L("Hier entpacken"), #selector(Browser.extractHere(_:)), "E"),
                            (L("Testen"), #selector(Browser.test(_:)), "t"), ("-", nil, ""), (L("Ansehen"), #selector(Browser.openSelected(_:)), "\u{F701}"), (L("Info"), #selector(Browser.info(_:)), "i"),
                            (L("Löschen"), #selector(Browser.remove(_:)), "\u{8}")])
        NSApp.windowsMenu = sub(L("Fenster"), [(L("Im Dock ablegen"), #selector(NSWindow.performMiniaturize(_:)), "m"), (L("Zoomen"), #selector(NSWindow.performZoom(_:)), "")])
        return main
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
