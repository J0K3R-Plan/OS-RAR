#!/bin/zsh
# Kompiliert und startet die Tests des Archiv-Kerns.
set -e
cd "${0:A:h}"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cp Tests.swift "$T/main.swift"
swiftc -swift-version 5 -O -I CArchive Strings.swift Engine.swift "$T/main.swift" -o "$T/tests"
"$T/tests" "$T"
