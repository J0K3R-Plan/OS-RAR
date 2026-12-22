#!/bin/zsh
# Baut „OS RAR.app“ eine Ebene höher. Braucht nur Apples Command Line Tools.
set -e
cd "${0:A:h}"
T=$(mktemp -d); APP="$T/OS RAR.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
( swiftc -swift-version 5 Icon.swift -o "$T/icon" && "$T/icon" "$T/AppIcon.iconset" Logo.webp && iconutil -c icns "$T/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns" ) & P=$!
swiftc -swift-version 5 -O -target $(uname -m)-apple-macosx13.0 -I CArchive Strings.swift Engine.swift Dialogs.swift Browser.swift main.swift -o "$APP/Contents/MacOS/OSRAR"
wait $P
cp Info.plist "$APP/Contents/"
for l in de en es ru; do mkdir "$APP/Contents/Resources/$l.lproj"; echo '"CFBundleName" = "OS RAR";' > "$APP/Contents/Resources/$l.lproj/InfoPlist.strings"; done
codesign --force -s - "$APP"
rm -rf "../OS RAR.app"; mv "$APP" ..; rm -rf "$T"
echo "Fertig: OS RAR.app"
