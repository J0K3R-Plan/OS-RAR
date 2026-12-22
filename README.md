<p align="center"><img src="Bilder/icon.png" width="160" alt="Icon von OS RAR"></p>
<h1 align="center">OS RAR</h1>
<p align="center">Archive packen und entpacken auf dem Mac, mit klassischer Oberfläche.</p>

<p align="center"><b>Deutsch</b> | <a href="README.en.md">English</a></p>

![Hauptfenster von OS RAR](Bilder/hauptfenster.png)

## Funktionen

- Ordner und Archive wie in einem Dateimanager durchsuchen
- Dateien ansehen, ohne das ganze Archiv zu entpacken
- Archive erstellen, mit wählbarer Kompression
- ZIP-Archive mit Passwort schützen (AES-256)
- Dateien in Archiven hinzufügen und löschen
- Archive auf Fehler testen
- Dateien mit der Maus hinein- und herausziehen
- Oberfläche auf Deutsch, Englisch, Spanisch und Russisch
- Bei vorhandenen Dateien: überschreiben, überspringen oder umbenennen

<p align="center"><img src="Bilder/packen.png" width="420" alt="Dialog zum Packen"></p>

## Formate

| Format | Entpacken | Erstellen | Bearbeiten | Passwort |
|---|:-:|:-:|:-:|:-:|
| ZIP | ja | ja | ja, ohne Passwort | ja |
| 7z | ja | ja | ja | nein |
| TAR, TAR.GZ, TAR.BZ2, TAR.XZ | ja | ja | ja | nein |
| RAR, RAR5 | ja | nein | nein | nein |
| ISO, CAB, LHA, XAR, CPIO | ja | nein | nein | nein |

Mehrteilige Archive (`.part1.rar`, `.r00`, `.7z.001`) werden erkannt, wenn alle Teile im selben Ordner liegen.

## Installation

1. Unter **Releases** die Datei `OS-RAR-Installer.pkg` laden und öffnen.
2. Der Installer ist nicht von Apple beglaubigt, deshalb blockiert macOS ihn zuerst. Unter **Systemeinstellungen > Datenschutz & Sicherheit** auf **Dennoch öffnen** klicken.

Voraussetzung ist macOS 13 oder neuer, mit Apple-Chip oder Intel-Prozessor.

## Sprache einstellen

OS RAR startet in der Sprache deines Macs. Ändern lässt sie sich im Menü **OS RAR > Sprache (Language)**, danach startet die App neu.

## Selbst bauen

Nötig sind nur Apples Command Line Tools (`xcode-select --install`).

```bash
zsh Quellcode/bauen.sh          # erstellt „OS RAR.app“
zsh Quellcode/testen.sh         # startet die Tests
zsh Quellcode/installer.sh .    # erstellt den Installer (nach bauen.sh)
```

## Bekannte Grenzen

- Verschlüsselte RAR- und 7z-Archive lassen sich nicht öffnen.
- Bei ZIP-Archiven mit Passwort bleiben die Dateinamen sichtbar.
- Komprimierte RAR-Archive, Intel-Macs und das Ziehen mit der Maus sind noch wenig getestet.

## Technik

Geschrieben in Swift mit AppKit. Zum Lesen und Schreiben der Archive dient die in macOS enthaltene Bibliothek [libarchive](https://www.libarchive.org). Beim Entpacken verhindert OS RAR, dass Archive Dateien außerhalb des Zielordners ablegen.

## Hinweis

OS RAR ist ein unabhängiges Projekt und steht in keiner Verbindung zu WinRAR, RARLAB oder der win.rar GmbH. Die App und dieses Projekt entstanden mit Hilfe von Claude.
