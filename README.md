# rpm-repo
A collection of the newest versions of my apps and programs.

Die Quelle veröffentlicht die RPMs aus den aktuellen stabilen GitHub-Releases von Scripter und MPCR für x86_64. Die Paketquellen stehen in sources.tsv. GitHub Actions sucht zweimal pro Stunde nach neuen Releases. Ein Neuaufbau lässt sich auch manuell starten.

## Ersteinrichtung durch MartialsArt82

Benötigt werden GitHub CLI, Git, GnuPG, jq und curl. Melde dich im Terminal mit „gh auth login“ bei GitHub an. Aus diesem entpackten Ordner führt „bash setup.sh --install“ die Einrichtung im GitHub-Konto und anschließend auf einem Nobara-Rechner aus. Ohne die Option --install ist der Rechner von der Einrichtung ausgenommen.

Der private Signaturschlüssel liegt im lokalen Datenordner unter martialsart82-rpm-signing. GitHub Actions erhält über die Secret-Schnittstelle eine Kopie. Sein öffentlicher Fingerabdruck wird bei der Einrichtung angezeigt.

## Weitere Rechner

Führe „bash scripts/install-nobara.sh FINGERABDRUCK“ mit dem bei der Einrichtung angezeigten Fingerabdruck aus. Das Skript prüft den Schlüssel und die signierte Paketliste. Danach funktionieren „sudo dnf install scripter mpcr-screen“ und „sudo dnf upgrade --refresh“.
