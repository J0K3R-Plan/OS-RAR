import Foundation
setlocale(LC_CTYPE, "en_US.UTF-8")
let fm = FileManager.default
let base = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("t-\(UUID().uuidString)")
var bad = 0
func check(_ n: String, _ ok: Bool) { print(ok ? "OK    " : "FEHLER", n); if !ok { bad += 1 } }
func attempt(_ n: String, _ f: () throws -> Void) { do { try f() } catch { check("\(n): \(error.localizedDescription)", false) } }
func sh(_ c: String) -> Int32 { let p = Process(); p.launchPath = "/bin/sh"; p.arguments = ["-c", c]; p.currentDirectoryURL = base; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; try! p.run(); p.waitUntilExit(); return p.terminationStatus }
let src = base.appendingPathComponent("Übung")
try fm.createDirectory(at: src.appendingPathComponent("Unter/leer"), withIntermediateDirectories: true)
try "Grüße".write(to: src.appendingPathComponent("Köln.txt"), atomically: true, encoding: .utf8)
try Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31 ^ ($0 >> 7)) }).write(to: src.appendingPathComponent("Unter/gross.bin"))
try Data().write(to: src.appendingPathComponent("null.dat"))
try fm.createSymbolicLink(atPath: src.appendingPathComponent("link").path, withDestinationPath: "Köln.txt")
_ = sh("chmod 755 Übung/null.dat; touch -t 202001020304 Übung/Köln.txt")
let P = JobProgress()
for f in ArchiveFormat.allCases {
    for level in [0, 6, 9] { attempt("\(f.title) \(level)") {
        let out = base.appendingPathComponent("a\(level).\(f.ext)"), to = base.appendingPathComponent("x-\(f)-\(level)")
        let c = try Engine.create(out, format: f, level: level, password: nil, files: [src], progress: P)
        let i = try Engine.list(out, progress: P)
        let e = try Engine.extract(out, to: to, mode: .overwrite, progress: P)
        let t = try Engine.test(out, password: nil, progress: P)
        let same = sh("diff -r Übung 'x-\(f)-\(level)/Übung' && test -x 'x-\(f)-\(level)/Übung/null.dat' && test -L 'x-\(f)-\(level)/Übung/link' && test -d 'x-\(f)-\(level)/Übung/Unter/leer' && ! find 'x-\(f)-\(level)' -name '.osrar*' | grep .") == 0
        check("\(f.title) Stufe \(level) (\(i.packedSize) B)", same && i.format == f && c.problems.isEmpty && e.problems.isEmpty && t.problems.isEmpty && e.files == 4)
        if f != .sevenZip && level == 6 { let a = try fm.attributesOfItem(atPath: to.appendingPathComponent("Übung/Köln.txt").path)[.modificationDate] as! Date; check("  Datum erhalten", abs(a.timeIntervalSince(try fm.attributesOfItem(atPath: src.appendingPathComponent("Köln.txt").path)[.modificationDate] as! Date)) < 2) }
    } }
    attempt("ändern \(f)") {
        let a = base.appendingPathComponent("a6.\(f.ext)")
        try "neu".write(to: base.appendingPathComponent("neu.txt"), atomically: true, encoding: .utf8)
        _ = try Engine.modify(try Engine.list(a, progress: P), remove: ["Übung/Unter"], add: [base.appendingPathComponent("neu.txt")], prefix: "Übung", progress: P)
        let n = try Engine.list(a, progress: P).items.map(\.path)
        let t = try Engine.test(a, password: nil, progress: P)
        check("\(f.title) hinzufügen/löschen", n.contains("Übung/neu.txt") && n.contains("Übung/Köln.txt") && !n.contains { $0.hasPrefix("Übung/Unter") } && t.problems.isEmpty)
    }
}
attempt("System-unzip") { check("Apples unzip liest unser ZIP", sh("unzip -tq a9.zip") == 0) }
attempt("Passwort") {
    let z = base.appendingPathComponent("geheim.zip")
    _ = try Engine.create(z, format: .zip, level: 6, password: "pässwort", files: [src], progress: P)
    let i = try Engine.list(z, progress: P)
    check("AES-ZIP als verschlüsselt erkannt", i.encrypted && !i.canModify)
    check("falsches Passwort abgelehnt", try !Engine.passwordWorks(z, "falsch"))
    check("richtiges Passwort", try Engine.passwordWorks(z, "pässwort"))
    let to = base.appendingPathComponent("geheim")
    do { _ = try Engine.extract(z, to: to, mode: .overwrite, progress: P); check("ohne Passwort verweigert", false) } catch PackError.password { check("ohne Passwort verweigert", true) }
    let r = try Engine.extract(z, to: to, mode: .overwrite, password: "pässwort", progress: P)
    check("AES-ZIP entpackt", r.problems.isEmpty && sh("diff -r Übung geheim/Übung") == 0)
    _ = sh("zip -rqP abc alt.zip Übung"); let o = base.appendingPathComponent("alt.zip")
    check("ZipCrypto lesen", try Engine.passwordWorks(o, "abc") && Engine.test(o, password: "abc", progress: P).problems.isEmpty)
}
attempt("Konflikte") {
    let a = base.appendingPathComponent("a9.zip"), d = base.appendingPathComponent("x-zip-9")
    let k = d.appendingPathComponent("Übung/Köln.txt")
    try "alt".write(to: k, atomically: true, encoding: .utf8)
    let s = try Engine.extract(a, to: d, mode: .skip, progress: P)
    check("überspringen", try s.skipped == 4 && String(contentsOf: k, encoding: .utf8) == "alt")
    _ = try Engine.extract(a, selection: ["Übung/Köln.txt"], strip: "Übung", to: d.appendingPathComponent("Übung"), mode: .rename, progress: P)
    check("umbenennen + Auswahl", try String(contentsOf: d.appendingPathComponent("Übung/Köln (1).txt"), encoding: .utf8) == "Grüße")
    var asked = 0
    _ = try Engine.extract(a, to: d, mode: .ask, progress: P) { _ in asked += 1; return ConflictAnswer(mode: .overwrite, forAll: true) }
    check("fragen, für alle", try asked == 1 && String(contentsOf: k, encoding: .utf8) == "Grüße")
}
attempt("Bösartig") {
    let py = """
    import tarfile,io
    t=tarfile.open('evil.tar','w')
    def f(n,d=b'x'):
        i=tarfile.TarInfo(n); i.size=len(d); t.addfile(i,io.BytesIO(d))
    f('../raus.txt'); f('/abs.txt')
    i=tarfile.TarInfo('l'); i.type=tarfile.SYMTYPE; i.linkname='..'; t.addfile(i)
    f('l/raus2.txt')
    i=tarfile.TarInfo('h'); i.type=tarfile.LNKTYPE; i.linkname='l/neu.txt'; t.addfile(i)
    f('gut.txt'); t.close()
    """
    try py.write(to: base.appendingPathComponent("evil.py"), atomically: true, encoding: .utf8)
    check("Testarchiv gebaut", sh("/usr/bin/python3 evil.py") == 0)
    let r = try Engine.extract(base.appendingPathComponent("evil.tar"), to: base.appendingPathComponent("evil"), mode: .overwrite, progress: P)
    check("kein Ausbruch aus dem Zielordner", sh("test ! -e raus.txt && test ! -e raus2.txt && test ! -e evil/h && test -f evil/gut.txt && test -f evil/abs.txt") == 0 && r.problems.count == 3)
}
attempt("RAR5") {
    // Minimales, unkomprimiertes RAR5-Archiv von Hand gebaut
    let py = """
    import zlib,struct,sys
    def v(n):
        o=b''
        while True:
            b=n&127; n>>=7
            o+=bytes([b|(128 if n else 0)])
            if not n: return o
    def h(b): 
        x=v(len(b))+b; return struct.pack('<I',zlib.crc32(x))+x
    d=('Hallo RAR '*50).encode(); n='Ordner/Grüße.txt'.encode()
    o=b'Rar!\\x1a\\x07\\x01\\x00'+h(v(1)+v(0)+v(0))
    o+=h(v(2)+v(2)+v(len(d))+v(4)+v(len(d))+v(0o100644)+struct.pack('<I',zlib.crc32(d))+v(0)+v(1)+v(len(n))+n)+d
    o+=h(v(5)+v(0)+v(0)); open('t.rar','wb').write(o)
    b=bytearray(o); b[-40]^=1; open('kaputt.rar','wb').write(b)
    """
    try py.write(to: base.appendingPathComponent("rar.py"), atomically: true, encoding: .utf8)
    _ = sh("/usr/bin/python3 rar.py")
    let u = base.appendingPathComponent("t.rar"), i = try Engine.list(u, progress: P)
    let r = try Engine.extract(u, to: base.appendingPathComponent("rar"), mode: .overwrite, progress: P)
    check("RAR5 lesen (\(i.formatName), nur lesbar)", r.problems.isEmpty && !i.canModify && sh("grep -q 'Hallo RAR' rar/Ordner/Grüße.txt") == 0)
    let k = try Engine.test(base.appendingPathComponent("kaputt.rar"), password: nil, progress: P)
    check("beschädigtes RAR erkannt: \(k.problems)", k.problems.count == 1)
}
attempt("Diverses") {
    _ = sh("printf hallo > brief.txt; gzip brief.txt; split -b 2000 -a 3 a9.7z teil.; n=1; for f in teil.a*; do mv $f $(printf 'teil.7z.%03d' $n); n=$((n+1)); done; xattr -w com.apple.quarantine '0083;0;Safari;' brief.txt.gz")
    let r = try Engine.extract(base.appendingPathComponent("brief.txt.gz"), to: base.appendingPathComponent("gz"), mode: .overwrite, progress: P)
    check("einzelne .gz", r.files == 1 && sh("test \"$(cat gz/brief.txt)\" = hallo") == 0)
    check("Quarantäne weitergegeben", sh("xattr -p com.apple.quarantine gz/brief.txt") == 0)
    let v = base.appendingPathComponent("teil.7z.001")
    check("geteiltes 7z (\(Engine.volumes(of: v).count) Teile)", try Engine.test(v, password: nil, progress: P).problems.isEmpty && Engine.volumes(of: v).count > 1)
    do { _ = try Engine.list(base.appendingPathComponent("rar.py"), progress: P); check("Nicht-Archiv abgelehnt", false) } catch { check("Nicht-Archiv abgelehnt: \(error.localizedDescription)", true) }
}
try? fm.removeItem(at: base)
print(bad == 0 ? "ALLE TESTS BESTANDEN" : "\(bad) FEHLER"); exit(bad == 0 ? 0 : 1)
