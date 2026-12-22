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

    private func menu() -> NSMenu {
        let main = NSMenu()
        func sub(_ title: String, _ items: [(String, Selector?, String)]) -> NSMenu {
            let m = NSMenu(title: title), i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            for (t, a, k) in items { m.addItem(t == "-" ? .separator() : NSMenuItem(title: t, action: a, keyEquivalent: k)) }
            i.submenu = m; main.addItem(i); return m
        }
        _ = sub("OS RAR", [("Über OS RAR", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""), ("-", nil, ""),
                           ("OS RAR ausblenden", #selector(NSApplication.hide(_:)), "h"), ("-", nil, ""), ("OS RAR beenden", #selector(NSApplication.terminate(_:)), "q")])
        _ = sub("Datei", [("Öffnen …", #selector(Browser.openDocument(_:)), "o"), ("Eine Ebene höher", #selector(Browser.goUp(_:)), "\u{F700}"), ("-", nil, ""),
                          ("Fenster schließen", #selector(NSWindow.performClose(_:)), "w")])
        _ = sub("Bearbeiten", [("Widerrufen", Selector(("undo:")), "z"), ("-", nil, ""), ("Ausschneiden", #selector(NSText.cut(_:)), "x"), ("Kopieren", #selector(NSText.copy(_:)), "c"),
                               ("Einsetzen", #selector(NSText.paste(_:)), "v"), ("Alles auswählen", #selector(NSText.selectAll(_:)), "a"), ("-", nil, ""), ("Suchen", #selector(Browser.find(_:)), "f")])
        _ = sub("Befehle", [("Hinzufügen …", #selector(Browser.add(_:)), "n"), ("Entpacken nach …", #selector(Browser.extract(_:)), "e"), ("Hier entpacken", #selector(Browser.extractHere(_:)), "E"),
                            ("Testen", #selector(Browser.test(_:)), "t"), ("-", nil, ""), ("Ansehen", #selector(Browser.openSelected(_:)), "\u{F701}"), ("Info", #selector(Browser.info(_:)), "i"),
                            ("Löschen", #selector(Browser.remove(_:)), "\u{8}")])
        NSApp.windowsMenu = sub("Fenster", [("Im Dock ablegen", #selector(NSWindow.performMiniaturize(_:)), "m"), ("Zoomen", #selector(NSWindow.performZoom(_:)), "")])
        return main
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
