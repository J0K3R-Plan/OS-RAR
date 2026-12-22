import Foundation
import CArchive

// MARK: - Typen

enum PackError: LocalizedError {
    case password, cancelled, message(String)
    var errorDescription: String? {
        switch self {
        case .password: return L("Das Passwort fehlt oder ist falsch.")
        case .cancelled: return L("Der Vorgang wurde abgebrochen.")
        case .message(let m): return m
        }
    }
}

enum ArchiveFormat: String, CaseIterable {
    case zip, sevenZip, tarGz, tarBz2, tarXz, tar
    var title: String {
        switch self {
        case .zip: return "ZIP"
        case .sevenZip: return "7z"
        case .tarGz: return "TAR.GZ"
        case .tarBz2: return "TAR.BZ2"
        case .tarXz: return "TAR.XZ"
        case .tar: return L("TAR (ohne Kompression)")
        }
    }
    var ext: String {
        switch self {
        case .zip: return "zip"
        case .sevenZip: return "7z"
        case .tarGz: return "tar.gz"
        case .tarBz2: return "tar.bz2"
        case .tarXz: return "tar.xz"
        case .tar: return "tar"
        }
    }
}

struct ArchiveItem {
    var path: String
    var isDir: Bool
    var isLink: Bool
    var size: Int64?
    var date: Date?
    var encrypted: Bool
}

struct ArchiveInfo {
    var url: URL
    var items: [ArchiveItem] = []
    var formatName = ""
    var format: ArchiveFormat?          // nil = nur lesbar
    var encrypted = false
    var passwordSupported = false
    var packedSize: Int64 = 0
    var unsafeCount = 0
    var canModify: Bool { format != nil && !encrypted }
}

/// Fortschritt, der zwischen Arbeits- und Hauptthread geteilt wird.
final class JobProgress {
    private let lock = NSLock()
    private var _fraction = 0.0, _file = "", _cancelled = false
    private func sync<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }
    var fraction: Double { get { sync { _fraction } } set { sync { _fraction = min(1, max(0, newValue)) } } }
    var file: String { get { sync { _file } } set { sync { _file = newValue } } }
    var cancelled: Bool { sync { _cancelled } }
    func cancel() { sync { _cancelled = true } }
    func check() throws { if cancelled { throw PackError.cancelled } }
}

enum OverwriteMode: Int { case ask, overwrite, skip, rename }
struct ConflictAnswer { var mode: OverwriteMode; var forAll: Bool }

struct Report {
    var files = 0
    var skipped = 0
    var problems: [String] = []
}

// MARK: - Hilfen

private func text(_ p: UnsafePointer<CChar>?) -> String? {
    guard let p else { return nil }
    if let s = String(validatingUTF8: p) { return s }
    // Alte ZIPs ohne UTF-8-Kennzeichen: DOS-Zeichensatz annehmen.
    let data = Data(bytes: p, count: strlen(p))
    let cp850 = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosLatin1.rawValue))
    return String(data: data, encoding: String.Encoding(rawValue: cp850)) ?? String(decoding: data, as: UTF8.self)
}

private func failure(_ a: OpaquePointer) -> PackError {
    let m = text(archive_error_string(a)) ?? L("Unbekannter Fehler")
    let l = m.lowercased()
    if l.contains("passphrase") { return .password }
    if l.contains("encrypt") || l.contains("crypto") {
        return .message(L("Dieses Archiv ist auf eine Weise verschlüsselt, die nicht unterstützt wird. Passwörter funktionieren nur bei ZIP-Archiven."))
    }
    if l.contains("unrecognized archive format") {
        return .message(L("Die Datei ist kein lesbares Archiv oder sie ist beschädigt."))
    }
    if l.contains("crc") || l.contains("checksum") { return .message(L("Prüfsummenfehler, die Daten sind beschädigt (%@).", m)) }
    if l.contains("truncated") { return .message(L("Das Archiv ist unvollständig (%@).", m)) }
    return .message(m)
}

/// Bereinigt einen Pfad aus einem Archiv. nil bei Pfaden, die nach außen zeigen („../“).
func safePath(_ raw: String) -> String? {
    let parts = raw.split(separator: "/").filter { $0 != "." }
    if parts.contains("..") { return nil }
    return parts.joined(separator: "/")
}

private func isSelected(_ path: String, _ selection: Set<String>?) -> Bool {
    guard let selection else { return true }
    var p = path
    while true {
        if selection.contains(p) { return true }
        guard let i = p.lastIndex(of: "/") else { return false }
        p = String(p[..<i])
    }
}

private func exists(_ path: String) -> Bool { var s = stat(); return lstat(path, &s) == 0 }

func uniquePath(_ path: String) -> String {
    let ns = path as NSString, ext = ns.pathExtension, base = ns.deletingPathExtension
    var n = 1
    while true {
        let c = "\(base) (\(n))" + (ext.isEmpty ? "" : ".\(ext)")
        if !exists(c) { return c }
        n += 1
    }
}

private let TYPE_FILE = mode_t(0o100000), TYPE_DIR = mode_t(0o040000), TYPE_LINK = mode_t(0o120000)
private let OK = Int32(0), EOF_ = Int32(1), RETRY = Int32(-10), WARN = Int32(-20), FATAL = Int32(-30)

// MARK: - Lesen

private final class Reader {
    let a: OpaquePointer
    let total: Int64
    let rawName: String?
    private let source: URL

    init(_ url: URL, password: String? = nil) throws {
        source = url
        a = archive_read_new()
        archive_read_support_filter_all(a)
        archive_read_support_format_7zip(a); archive_read_support_format_ar(a)
        archive_read_support_format_cab(a); archive_read_support_format_cpio(a)
        archive_read_support_format_iso9660(a); archive_read_support_format_lha(a)
        archive_read_support_format_rar(a); archive_read_support_format_rar5(a)
        archive_read_support_format_tar(a); archive_read_support_format_xar(a)
        archive_read_support_format_zip(a)
        // Einzelne gepackte Dateien wie „brief.txt.gz“
        if ["gz", "bz2", "xz", "lzma"].contains(url.pathExtension.lowercased()) {
            archive_read_support_format_raw(a)
            rawName = url.deletingPathExtension().lastPathComponent
        } else { rawName = nil }
        if let password, !password.isEmpty { archive_read_add_passphrase(a, password) }

        let files = Engine.volumes(of: url)
        total = files.reduce(0) { $0 + Engine.fileSize($1) }
        var c: [UnsafePointer<CChar>?] = files.map { UnsafePointer(strdup($0.path)) }
        c.append(nil)
        defer { c.forEach { free(UnsafeMutablePointer(mutating: $0)) } }
        if archive_read_open_filenames(a, &c, 1 << 18) != OK {
            let e = failure(a)
            archive_read_free(a)   // deinit läuft nicht, wenn init wirft, bevor alles gesetzt ist
            freed = true
            throw e
        }
    }
    private var freed = false
    // libarchive prüft bei unkomprimierten RAR5-Dateien keine Prüfsumme, daher hier selbst.
    private lazy var checksums = Engine.rar5Checksums(source)
    private var expected: UInt32?
    private var crc: UInt = 0
    deinit { if !freed { archive_read_free(a) } }

    func next() throws -> OpaquePointer? {
        var e: OpaquePointer?
        while true {
            let r = archive_read_next_header(a, &e)
            if r == EOF_ { return nil }
            if r == RETRY { continue }
            if r < WARN { throw failure(a) }
            crc = 0
            expected = checksums.isEmpty || e == nil ? nil : checksums[path(e!)]
            return e
        }
    }

    func path(_ e: OpaquePointer) -> String {
        if let rawName, archive_format(a) & 0xff0000 == 0x90000 { return rawName }
        return text(archive_entry_pathname(e)) ?? ""
    }

    var fraction: Double { total > 0 ? Double(archive_filter_bytes(a, -1)) / Double(total) : 0 }

    struct Block { var p: UnsafeRawPointer?; var n: Int; var offset: Int64 }
    func block() throws -> Block? {
        var p: UnsafeRawPointer?, n = 0, off: Int64 = 0
        while true {
            let r = archive_read_data_block(a, &p, &n, &off)
            if r == EOF_ {
                if let x = expected, x != UInt32(truncatingIfNeeded: crc) {
                    expected = nil
                    throw PackError.message(L("Prüfsummenfehler, die Daten sind beschädigt."))
                }
                return nil
            }
            if r == RETRY { continue }
            if r < WARN { throw failure(a) }
            if expected != nil, let p, n > 0 { crc = crc32(crc, p.assumingMemoryBound(to: UInt8.self), UInt32(n)) }
            return Block(p: p, n: n, offset: off)
        }
    }
}

// MARK: - Engine

enum Engine {
    static let extensions: Set<String> = ["zip", "7z", "rar", "tar", "gz", "tgz", "bz2", "tbz", "tbz2", "xz", "txz",
                                          "lzma", "cab", "iso", "lha", "lzh", "xar", "cpio", "jar", "cbz", "cbr", "001"]

    static func isArchive(_ url: URL) -> Bool { extensions.contains(url.pathExtension.lowercased()) }

    static func fileSize(_ url: URL) -> Int64 {
        var s = stat(); return lstat(url.path, &s) == 0 ? Int64(s.st_size) : 0
    }

    /// „urlaub.tar.gz“ → „urlaub“, „film.part1.rar“ → „film“
    static func baseName(_ url: URL) -> String {
        var n = url.lastPathComponent as NSString
        n = n.deletingPathExtension as NSString
        let e = n.pathExtension.lowercased()
        if e == "tar" || e == "7z" || e == "zip" || e.range(of: "^part\\d+$", options: .regularExpression) != nil {
            n = n.deletingPathExtension as NSString
        }
        return n.length == 0 ? L("Archiv") : n as String
    }

    /// Alle Teile eines mehrteiligen Archivs in der richtigen Reihenfolge.
    static func volumes(of url: URL) -> [URL] {
        let name = url.lastPathComponent, dir = url.deletingLastPathComponent()
        func series(_ make: (Int) -> [String], from: Int) -> [URL] {
            var out: [URL] = [], i = from
            while let hit = make(i).map({ dir.appendingPathComponent($0) }).first(where: { exists($0.path) }) {
                out.append(hit); i += 1
            }
            return out
        }
        if let r = name.range(of: "\\.part\\d+\\.rar$", options: [.regularExpression, .caseInsensitive]) {
            let base = String(name[..<r.lowerBound])
            let v = series({ i in (1...4).map { "\(base).part" + String(format: "%0\($0)d", i) + ".rar" } }, from: 1)
            if v.contains(where: { $0.lastPathComponent.caseInsensitiveCompare(name) == .orderedSame }) { return v }
        } else if name.lowercased().hasSuffix(".rar") {
            let base = String(name.dropLast(4))
            return [url] + series({ [String(format: "\(base.replacingOccurrences(of: "%", with: "%%")).r%02d", $0)] }, from: 0)
        } else if name.hasSuffix(".001") {
            let base = String(name.dropLast(4))
            return series({ ["\(base)." + String(format: "%03d", $0)] }, from: 1)
        }
        return [url]
    }

    /// Liest die CRC32-Werte aus den Kopfdaten eines einteiligen RAR5-Archivs.
    static func rar5Checksums(_ url: URL) -> [String: UInt32] {
        guard let h = try? FileHandle(forReadingFrom: url) else { return [:] }
        defer { try? h.close() }
        guard let sig = try? h.read(upToCount: 8), [UInt8](sig) == [0x52, 0x61, 0x72, 0x21, 0x1A, 7, 1, 0] else { return [:] }
        var out: [String: UInt32] = [:]
        var pos: UInt64 = 8
        while (try? h.seek(toOffset: pos)) != nil, let start = try? h.read(upToCount: 7), start.count == 7 {
            var b = [UInt8](start), i = 4, valid = true
            func num() -> UInt64 {
                var v: UInt64 = 0, shift: UInt64 = 0
                while i < b.count, shift < 63 {
                    let c = b[i]; i += 1
                    v |= UInt64(c & 127) << shift; shift += 7
                    if c & 128 == 0 { return v }
                }
                valid = false; return 0
            }
            func u32() -> UInt32 {
                guard i + 4 <= b.count else { valid = false; return 0 }
                defer { i += 4 }
                return UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
            }
            let size = num(), bodyStart = pos + UInt64(i)
            guard valid, size > 0, size < 4 << 20, (try? h.seek(toOffset: bodyStart)) != nil,
                  let body = try? h.read(upToCount: Int(size)), body.count == Int(size) else { break }
            b = [UInt8](body); i = 0
            let type = num(), flags = num()
            if flags & 1 != 0 { _ = num() }
            let data = flags & 2 != 0 ? num() : 0
            if type == 4 || type == 5 { break }        // verschlüsselte Kopfdaten oder Ende
            if type == 2, flags & 0x18 == 0 {          // Datei, nicht über Teile verteilt
                let ff = num(); _ = num(); _ = num()
                if ff & 2 != 0 { _ = u32() }
                let crc = ff & 4 != 0 ? u32() : nil
                _ = num(); _ = num()
                let n = num()
                if valid, let crc, n <= UInt64(b.count - i) {
                    out[String(decoding: b[i..<(i + Int(n))], as: UTF8.self)] = crc
                }
            }
            let (next, overflow) = (bodyStart + size).addingReportingOverflow(data)
            guard valid, !overflow else { break }
            pos = next
        }
        return out
    }

    // MARK: Auflisten

    static func list(_ url: URL, progress: JobProgress) throws -> ArchiveInfo {
        let r = try Reader(url)
        var info = ArchiveInfo(url: url)
        var seen: [String: Int] = [:]
        progress.file = url.lastPathComponent
        while let e = try r.next() {
            try progress.check()
            progress.fraction = r.fraction
            guard let p = safePath(r.path(e)) else { info.unsafeCount += 1; continue }
            if p.isEmpty { continue }
            let type = archive_entry_filetype(e)
            let enc = archive_entry_is_encrypted(e) != 0
            if enc { info.encrypted = true }
            let item = ArchiveItem(
                path: p, isDir: type == TYPE_DIR, isLink: type == TYPE_LINK,
                size: archive_entry_size_is_set(e) != 0 ? archive_entry_size(e) : nil,
                date: archive_entry_mtime_is_set(e) != 0 ? Date(timeIntervalSince1970: TimeInterval(archive_entry_mtime(e))) : nil,
                encrypted: enc)
            if let i = seen[p] { info.items[i] = item } else { seen[p] = info.items.count; info.items.append(item) }
        }
        let f = archive_format(r.a) & 0xff0000, filter = archive_filter_code(r.a, 0)
        info.passwordSupported = f == 0x50000
        let single = volumes(of: url).count == 1 && url.pathExtension != "001"
        switch (f, filter) {
        case (0x50000, 0): info.format = .zip
        case (0xE0000, 0): info.format = .sevenZip
        case (0x30000, 0): info.format = .tar
        case (0x30000, 1): info.format = .tarGz
        case (0x30000, 2): info.format = .tarBz2
        case (0x30000, 6): info.format = .tarXz
        default: break
        }
        info.formatName = info.format?.title
            ?? (f == 0xD0000 ? "RAR" : f == 0x100000 ? "RAR5"
                : f == 0x90000 ? L("Einzelne gepackte Datei") : (text(archive_format_name(r.a)) ?? L("Unbekannt")))
        if !single { info.format = nil }
        info.packedSize = r.total
        return info
    }

    /// Prüft das Passwort an der ersten verschlüsselten Datei.
    static func passwordWorks(_ url: URL, _ password: String) throws -> Bool {
        let r = try Reader(url, password: password)
        while let e = try r.next() {
            guard archive_entry_is_encrypted(e) != 0, archive_entry_filetype(e) == TYPE_FILE else { continue }
            do { _ = try r.block(); return true } catch PackError.password { return false }
        }
        return true
    }

    // MARK: Entpacken

    static func extract(_ url: URL, selection: Set<String>? = nil, strip: String = "", to dest: URL,
                        mode initial: OverwriteMode, password: String? = nil, progress: JobProgress,
                        onConflict: (String) -> ConflictAnswer? = { _ in nil }) throws -> Report {
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        guard let real = realpath(dest.path, nil) else { throw PackError.message(L("Der Zielordner ist nicht erreichbar.")) }
        let root = String(cString: real); free(real)
        let prefix = root == "/" ? "/" : root + "/"

        let r = try Reader(url, password: password)
        let d: OpaquePointer = archive_write_disk_new()
        defer { archive_write_free(d) }
        // Zeiten setzen; niemals über symbolische Links oder „..“ hinausschreiben
        archive_write_disk_set_options(d, 0x0004 | 0x0100 | 0x0200)

        // Kennzeichnung „aus dem Internet geladen“ weitergeben, damit Gatekeeper greift
        var quarantine: [UInt8]? = nil
        let qn = getxattr(url.path, "com.apple.quarantine", nil, 0, 0, 0)
        if qn > 0 {
            var b = [UInt8](repeating: 0, count: qn)
            if getxattr(url.path, "com.apple.quarantine", &b, qn, 0, 0) == qn { quarantine = b }
        }

        var mode = initial, report = Report()
        while let e = try r.next() {
            try progress.check()
            progress.fraction = r.fraction
            let rawPath = r.path(e)
            guard let path = safePath(rawPath) else {
                report.problems.append("\(rawPath): " + L("unsicherer Pfad, übersprungen")); continue
            }
            if path.isEmpty || !isSelected(path, selection) { continue }
            let rel = !strip.isEmpty && path.hasPrefix(strip + "/") ? String(path.dropFirst(strip.count + 1)) : path
            var target = prefix + rel
            progress.file = rel
            let type = archive_entry_filetype(e)

            if type == TYPE_DIR {
                archive_entry_set_pathname(e, target)
                if archive_write_header(d, e) < WARN {
                    report.problems.append("\(rel): " + (text(archive_error_string(d)) ?? L("Ordner nicht anlegbar")))
                }
                continue
            }
            let hard = text(archive_entry_hardlink(e))
            guard type == TYPE_FILE || type == TYPE_LINK || hard != nil else {
                report.problems.append("\(rel): " + L("Sonderdatei, übersprungen")); continue
            }

            if exists(target) {
                var m = mode
                if m == .ask {
                    guard let ans = onConflict(target) else { throw PackError.cancelled }
                    m = ans.mode
                    if ans.forAll { mode = m }
                }
                if m == .skip { report.skipped += 1; continue }
                if m == .rename { target = uniquePath(target) }
            }

            let tmp = (target as NSString).deletingLastPathComponent + "/.osrar-" + UUID().uuidString
            do {
                if let hard {
                    guard let h = safePath(hard) else { throw PackError.message(L("unsicherer Verweis")) }
                    let hrel = !strip.isEmpty && h.hasPrefix(strip + "/") ? String(h.dropFirst(strip.count + 1)) : h
                    guard let hp = realpath(prefix + hrel, nil) else { throw PackError.message(L("Das Ziel des Verweises fehlt")) }
                    let hs = String(cString: hp); free(hp)
                    guard hs.hasPrefix(prefix) else { throw PackError.message(L("unsicherer Verweis")) }
                    archive_entry_set_hardlink(e, hs)
                }
                // Erst lesen, dann schreiben: bei falschem Passwort entsteht keine leere Datei
                var block = type == TYPE_FILE && hard == nil ? try r.block() : nil
                archive_entry_set_pathname(e, tmp)
                if archive_write_header(d, e) < WARN { throw failure(d) }
                while let b = block {
                    try progress.check()
                    if b.n > 0, archive_write_data_block(d, b.p, b.n, b.offset) < WARN { throw failure(d) }
                    progress.fraction = r.fraction
                    block = try r.block()
                }
                if archive_write_finish_entry(d) < WARN { throw failure(d) }
                if let q = quarantine { setxattr(tmp, "com.apple.quarantine", q, q.count, 0, XATTR_NOFOLLOW) }
                if rename(tmp, target) != 0 { throw PackError.message(String(cString: strerror(errno))) }
                unlink(tmp)   // rename lässt zwei Verweise auf dieselbe Datei stehen
                report.files += 1
            } catch {
                archive_write_finish_entry(d)
                unlink(tmp)
                if case PackError.message(let m) = error { report.problems.append("\(rel): \(m)") } else { throw error }
            }
        }
        progress.fraction = 1
        return report
    }

    // MARK: Testen

    static func test(_ url: URL, password: String?, progress: JobProgress) throws -> Report {
        let r = try Reader(url, password: password)
        var report = Report()
        while let e = try r.next() {
            try progress.check()
            let p = r.path(e)
            progress.file = p
            guard archive_entry_filetype(e) == TYPE_FILE else { continue }
            do {
                while try r.block() != nil { try progress.check(); progress.fraction = r.fraction }
                report.files += 1
            } catch PackError.message(let m) { report.problems.append("\(p): \(m)") }
        }
        progress.fraction = 1
        return report
    }

    // MARK: Packen

    private struct Source { var disk: String; var name: String; var st: stat }

    private static func scan(_ urls: [URL], prefix: String, excluding: Set<String>, progress: JobProgress,
                             problems: inout [String]) throws -> [Source] {
        var out: [Source] = []
        func add(_ path: String, _ name: String) throws {
            try progress.check()
            if excluding.contains(path) || (name as NSString).lastPathComponent == ".DS_Store" { return }
            var s = stat()
            guard lstat(path, &s) == 0 else { problems.append("\(name): " + L("nicht lesbar")); return }
            let t = s.st_mode & 0o170000
            guard t == TYPE_FILE || t == TYPE_DIR || t == TYPE_LINK else { problems.append("\(name): " + L("Sonderdatei, übersprungen")); return }
            // Umlaute zusammengesetzt speichern, damit Windows die Namen richtig zeigt
            out.append(Source(disk: path, name: name.precomposedStringWithCanonicalMapping, st: s))
            if t == TYPE_DIR {
                do {
                    for c in try FileManager.default.contentsOfDirectory(atPath: path).sorted() { try add(path + "/" + c, name + "/" + c) }
                } catch let e as PackError { throw e } catch { problems.append("\(name): " + L("Ordner nicht lesbar")) }
            }
        }
        for u in urls { try add(u.path, (prefix.isEmpty ? "" : prefix + "/") + u.lastPathComponent) }
        return out
    }

    private static func openWriter(_ path: String, _ format: ArchiveFormat, level: Int, password: String?) throws -> OpaquePointer {
        let w: OpaquePointer = archive_write_new()
        var opts: [String]
        switch format {
        case .zip:
            archive_write_set_format_zip(w)
            opts = level == 0 ? ["zip:compression=store"] : ["zip:compression=deflate", "zip:compression-level=\(level)"]
            opts.append("zip:hdrcharset=UTF-8")
            if let password, !password.isEmpty { opts.append("zip:encryption=aes256"); archive_write_set_passphrase(w, password) }
        case .sevenZip:
            archive_write_set_format_7zip(w)
            opts = level == 0 ? ["7zip:compression=store"] : ["7zip:compression=lzma2", "7zip:compression-level=\(level)"]
        case .tar: archive_write_set_format_pax_restricted(w); opts = []
        case .tarGz: archive_write_set_format_pax_restricted(w); archive_write_add_filter_gzip(w); opts = ["gzip:compression-level=\(level)"]
        case .tarBz2: archive_write_set_format_pax_restricted(w); archive_write_add_filter_bzip2(w); opts = ["bzip2:compression-level=\(max(1, level))"]
        case .tarXz: archive_write_set_format_pax_restricted(w); archive_write_add_filter_xz(w); opts = ["xz:compression-level=\(level)", "xz:threads=0"]
        }
        for o in opts where archive_write_set_options(w, o) < WARN {
            let e = failure(w); archive_write_free(w); throw e
        }
        if archive_write_open_filename(w, path) != OK { let e = failure(w); archive_write_free(w); throw e }
        return w
    }

    private static func write(_ sources: [Source], to w: OpaquePointer, progress: JobProgress, from: Double, report: inout Report) throws {
        let total = max(1, sources.reduce(Int64(0)) { $0 + ($1.st.st_mode & 0o170000 == TYPE_FILE ? Int64($1.st.st_size) : 0) })
        var done: Int64 = 0
        let size = 1 << 18
        let buf = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        defer { buf.deallocate() }
        for s in sources {
            try progress.check()
            progress.file = s.name
            let type = s.st.st_mode & 0o170000
            var fd: Int32 = -1
            if type == TYPE_FILE {
                fd = open(s.disk, O_RDONLY | O_NOFOLLOW)
                if fd < 0 { report.problems.append("\(s.name): \(String(cString: strerror(errno)))"); continue }
            }
            defer { if fd >= 0 { close(fd) } }
            let e: OpaquePointer = archive_entry_new()
            defer { archive_entry_free(e) }
            archive_entry_set_pathname(e, type == TYPE_DIR ? s.name + "/" : s.name)
            archive_entry_set_filetype(e, UInt32(type))
            archive_entry_set_perm(e, s.st.st_mode & 0o777)
            archive_entry_set_mtime(e, s.st.st_mtimespec.tv_sec, s.st.st_mtimespec.tv_nsec)
            archive_entry_set_size(e, type == TYPE_FILE ? Int64(s.st.st_size) : 0)
            if type == TYPE_LINK, let t = try? FileManager.default.destinationOfSymbolicLink(atPath: s.disk) { archive_entry_set_symlink(e, t) }
            if archive_write_header(w, e) < WARN { throw failure(w) }
            if type == TYPE_FILE {
                var left = Int64(s.st.st_size)
                while left > 0 {
                    try progress.check()
                    let n = read(fd, buf, Int(min(Int64(size), left)))
                    if n < 0 { throw PackError.message("\(s.name): \(String(cString: strerror(errno)))") }
                    if n == 0 { throw PackError.message(L("%@ wurde während des Packens verändert.", s.name)) }
                    if archive_write_data(w, buf, n) < 0 { throw failure(w) }
                    left -= Int64(n); done += Int64(n)
                    progress.fraction = from + (1 - from) * Double(done) / Double(total)
                }
                report.files += 1
            }
            if archive_write_finish_entry(w) < WARN { throw failure(w) }
        }
    }

    private static func finish(_ w: OpaquePointer, tmp: String, output: URL) throws {
        if archive_write_close(w) < WARN { throw failure(w) }
        if rename(tmp, output.path) != 0 { throw PackError.message(String(cString: strerror(errno))) }
    }

    private static func tempPath(for output: URL) -> String {
        output.deletingLastPathComponent().path + "/.osrar-" + UUID().uuidString
    }

    static func create(_ output: URL, format: ArchiveFormat, level: Int, password: String?, files: [URL], progress: JobProgress) throws -> Report {
        var report = Report()
        let tmp = tempPath(for: output)
        let sources = try scan(files, prefix: "", excluding: [output.path, tmp], progress: progress, problems: &report.problems)
        if sources.isEmpty { throw PackError.message(L("Es gibt nichts zu packen.")) }
        let w = try openWriter(tmp, format, level: level, password: password)
        defer { archive_write_free(w); unlink(tmp) }
        try write(sources, to: w, progress: progress, from: 0, report: &report)
        try finish(w, tmp: tmp, output: output)
        return report
    }

    /// Schreibt das Archiv neu: ohne `remove`, dafür mit `add` im Ordner `prefix`.
    static func modify(_ info: ArchiveInfo, remove: Set<String> = [], add: [URL] = [], prefix: String = "", progress: JobProgress) throws -> Report {
        guard let format = info.format, info.canModify else { throw PackError.message(L("Dieses Archiv kann nur gelesen werden.")) }
        var report = Report()
        let tmp = tempPath(for: info.url)
        let sources = try scan(add, prefix: prefix, excluding: [info.url.path, tmp], progress: progress, problems: &report.problems)
        let replaced = Set(sources.map(\.name))
        let r = try Reader(info.url)
        let w = try openWriter(tmp, format, level: 6, password: nil)
        defer { archive_write_free(w); unlink(tmp) }
        let share = add.isEmpty ? 1.0 : 0.5
        var kept = 0
        while let e = try r.next() {
            try progress.check()
            let raw = r.path(e)
            guard let p = safePath(raw) else { throw PackError.message(L("Das Archiv enthält unsichere Pfade und wird nicht verändert.")) }
            if isSelected(p, remove) || replaced.contains(p.precomposedStringWithCanonicalMapping) { continue }
            progress.file = p
            if archive_write_header(w, e) < WARN { throw failure(w) }
            if archive_entry_filetype(e) == TYPE_FILE && archive_entry_hardlink(e) == nil {
                while let b = try r.block() {
                    try progress.check()
                    if b.n > 0, archive_write_data(w, b.p, b.n) < 0 { throw failure(w) }
                    progress.fraction = r.fraction * share
                }
            }
            if archive_write_finish_entry(w) < WARN { throw failure(w) }
            kept += 1
        }
        if kept == 0 && sources.isEmpty { throw PackError.message(L("Danach wäre das Archiv leer. Lösche stattdessen die ganze Archivdatei.")) }
        try write(sources, to: w, progress: progress, from: share, report: &report)
        var st = stat()
        if lstat(info.url.path, &st) == 0 { chmod(tmp, st.st_mode & 0o777) }
        try finish(w, tmp: tmp, output: info.url)
        return report
    }
}
