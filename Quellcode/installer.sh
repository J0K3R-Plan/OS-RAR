#!/bin/zsh
# Baut den Installer. Aufruf: ./installer.sh <Zielordner>
set -e
OUT="${1:A}"; cd "${0:A:h}"
T=$(mktemp -d); mkdir -p "$T/root" "$T/res"
ditto "../OS RAR.app" "$T/root/OS RAR.app"
# Universell: läuft auf Apple-Chips und Intel-Macs
for a in arm64 x86_64; do
  swiftc -swift-version 5 -O -target $a-apple-macosx13.0 -I CArchive Engine.swift Dialogs.swift Browser.swift main.swift -o "$T/$a" &
done
wait
lipo -create "$T/arm64" "$T/x86_64" -output "$T/root/OS RAR.app/Contents/MacOS/OSRAR"
codesign --force -s - "$T/root/OS RAR.app"
pkgbuild --analyze --root "$T/root" "$T/c.plist" >/dev/null
# Immer nach /Applications installieren, nie über eine Kopie an anderer Stelle
plutil -replace 0.BundleIsRelocatable -bool NO "$T/c.plist"
pkgbuild --root "$T/root" --component-plist "$T/c.plist" --identifier local.osrar.app --version 1.0 --install-location /Applications "$T/app.pkg" >/dev/null
cat > "$T/res/welcome.html" <<'H'
<html><head><meta charset="utf-8"></head><body style="font-family:-apple-system;font-size:13px">
<h2>Willkommen bei OS RAR</h2><p>Dieser Assistent installiert OS RAR in deinem Programme-Ordner.</p>
<p>OS RAR entpackt RAR, ZIP, 7z, TAR und weitere Formate und erstellt ZIP-, 7z- und TAR-Archive.</p></body></html>
H
cat > "$T/dist.xml" <<'X'
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
<title>OS RAR</title><welcome file="welcome.html" mime-type="text/html"/>
<options customize="never" require-scripts="false" hostArchitectures="arm64,x86_64"/>
<domains enable_localSystem="true"/>
<volume-check><allowed-os-versions><os-version min="13.0"/></allowed-os-versions></volume-check>
<choices-outline><line choice="app"/></choices-outline>
<choice id="app" title="OS RAR"><pkg-ref id="local.osrar.app"/></choice>
<pkg-ref id="local.osrar.app" version="1.0">app.pkg</pkg-ref>
</installer-gui-script>
X
productbuild --distribution "$T/dist.xml" --resources "$T/res" --package-path "$T" "$OUT/OS RAR Installer.pkg" >/dev/null
rm -rf "$T"
