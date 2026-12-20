# ToMP3

App macOS native (SwiftUI) qui convertit des fichiers FLAC, ou un dossier d'album entier, en MP3 propres : tags ID3 complets, pochette intégrée, arborescence `Artiste/Album (Année)/01 - Titre.mp3`.

![Icône](AppIcon-1024.png)

## Fonctions

- Import par glisser-déposer ou sélecteur : fichiers, dossiers (scan récursif, CD1/CD2), sélections mixtes.
- Regroupement par album, détection des compilations, avertissements (pistes manquantes, tags incomplets, pochette absente).
- Qualité réglable : Standard (VBR V4), Haute (VBR V2, défaut), Maximale (CBR 320), Personnalisé (VBR V9 à V0 ou CBR 128 à 320).
- Tags FLAC (Vorbis) copiés en ID3v2.3 (ou v2.4), pochette embarquée (ou `cover.jpg` du dossier), copiée aussi dans le dossier de sortie.
- Aperçu d'album éditable (titres, numéros, artiste, année, pochette).
- Recherche en ligne de la pochette et des titres via MusicBrainz et Cover Art Archive (désactivable, rien n'est appliqué sans accord).
- FLAC 24 bits, fichiers abîmés : le décodeur libFLAC les lit ; option pour supprimer ou masquer les passages corrompus.
- Conversion parallèle, progression par piste, annulation, nouvelle tentative.

## Compiler

Prérequis : macOS 14+, Xcode, [Homebrew](https://brew.sh).

```sh
brew install lame flac xcodegen
cd ToMP3App
xcodegen generate
xcodebuild -project ToMP3.xcodeproj -scheme ToMP3 -configuration Debug -derivedDataPath ../build build
open ../build/Build/Products/Debug/ToMP3.app
```

Tests : même commande avec `test` à la place de `build`.

LAME et libFLAC sont liés statiquement depuis `/opt/homebrew/lib` (Apple Silicon). Le binaire obtenu est destiné à un usage personnel : voir la licence LGPL de LAME avant toute redistribution.

## Ligne de commande

```sh
ToMP3.app/Contents/MacOS/ToMP3 --headless <dossier> <sortie> [standard|high|max] [--repair|--silence]
```

## Documentation

- [`SPECS.md`](SPECS.md) : spécifications et décisions (voir §14 pour l'état actuel).
- [`mockups/index.html`](mockups/index.html) : maquettes de l'interface (ouvrir dans un navigateur).

## Licence

Code sous licence [MIT](LICENSE) : tout le monde peut l'utiliser, le modifier et le redistribuer.

Dépendances tierces, non incluses dans le dépôt : LAME (LGPL 2.1) et libFLAC (BSD). Si tu distribues un binaire qui les lie statiquement, respecte leurs licences (la LGPL de LAME demande notamment de permettre le remplacement de la bibliothèque).
