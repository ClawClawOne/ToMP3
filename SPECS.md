# ToMP3 — Spécifications v1.3

App macOS native SwiftUI : convertir des fichiers FLAC en MP3 avec réglage de qualité, ou un dossier d'album entier en MP3 propres (tags ID3 complets, pochette, arborescence Artiste/Album). Mockups : `mockups/index.html` (5 écrans : Vide, Liste groupée par album, En cours, Terminé, Aperçu album §5.5). L'écran 6 (feuille « Métadonnées en ligne », §5.6) reste à maquetter.

**État.** v1.3 : l'app est implémentée (usage personnel, hors Store), open source sous licence MIT. Les décisions prises et les écarts avec cette spec sont dans §14. **Historique.** v1.1 : import d'albums (dossiers, listes, sélections mixtes). Ajouts : US8-US16, F8-F15, §5.5 (Aperçu album), §6.1 (modèles et services album), §7.1 (sandbox dossiers), A14-A31, §11.1 (fixtures album), jalon M3b, questions 11-18. 
**v1.2** : métadonnées en ligne (MusicBrainz et Cover Art Archive) dans la v1. Ajouts : US17-US22, F16-F27, §5.6 (feuille Métadonnées en ligne), §6.2 (modèles et services en ligne), §7.2 (réseau, ATS, entitlement), A32-A52, §11.2 (fixtures et mocks `URLProtocol`), jalon M3c, questions 19-24. La question 12 est réécrite (MusicBrainz n'est plus hors v1). AcoustID/Chromaprint est tranché : v2 (F27). Les numéros existants sont inchangés.

## 1. Objectif et non-objectifs

**Objectif.** Une fenêtre unique, minimaliste, où l'on dépose des FLAC, choisit une qualité, et obtient des MP3 avec tags et pochette conservés.

**Non-objectifs v1.** Autres formats (WAV, AAC, OGG…), FLAC multi-pistes / CUE sheet, édition des tags des fichiers sources (seuls titre, numéros, champs d'album et pochette sont modifiables dans l'aperçu album, sans jamais toucher aux FLAC), reconnaissance par empreinte audio (AcoustID/Chromaprint : v2, F27), Discogs (écarté), iTunes Search (repli pochette envisagé en v2). La complétion en ligne via MusicBrainz et Cover Art Archive est dans le périmètre v1 (F16-F26), sans jamais être requise pour convertir, lecteur audio, normalisation du volume, CLI, iOS, Mac App Store (prévu après).

## 2. Utilisateur et user stories

Utilisateur : mélomane ou DJ avec une bibliothèque FLAC, qui veut des MP3 pour voiture, téléphone ou lecteur ancien. Aucune connaissance technique requise.

- US1. Je glisse des fichiers ou dossiers FLAC dans la fenêtre pour les ajouter.
- US2. Je choisis un preset (Standard, Haute, Maximale) sans connaître LAME.
- US3. En mode Personnalisé, je règle finement VBR ou CBR et je vois la taille estimée.
- US4. Je choisis le dossier de sortie une fois ; l'app s'en souvient.
- US5. Je suis la progression par fichier et globale, et j'annule à tout moment.
- US6. Mes tags et ma pochette sont conservés.
- US7. Un fichier corrompu n'arrête pas le lot ; je vois l'erreur par fichier.
- US8. Je dépose le dossier d'un album (même avec des sous-dossiers CD1/CD2) et il est converti en entier, sans que je configure quoi que ce soit.
- US9. Je dépose un dossier contenant plusieurs albums, ou un mélange de dossiers et de fichiers : l'app sépare les albums toute seule.
- US10. Je retrouve en sortie `Artiste/Album (Année)/01 - Titre.mp3`, avec « 1-01 - Titre.mp3 » si l'album a plusieurs disques, sans caractère interdit ni écrasement involontaire.
- US11. Chaque MP3 porte des tags complets (album, artiste, artiste de l'album, titre, piste n/total, disque n/total, année, genre, compilation) et la pochette.
- US12. La pochette du FLAC est reprise ; à défaut, l'app prend `cover.jpg`, `folder.jpg` ou `front.png` du dossier ; un `cover.jpg` est aussi copié dans le dossier de sortie.
- US13. Avant de convertir, je vois un aperçu de chaque album (pochette, titre, artiste, année, pistes) et des avertissements clairs (tags manquants, pochette absente, pistes manquantes, album incohérent).
- US14. Je corrige dans l'aperçu un titre, un numéro de piste ou un champ d'album sans modifier mes FLAC.
- US15. Une compilation (Various Artists) est reconnue et rangée sous « Various Artists » avec l'artiste de chaque piste dans le nom de fichier.
- US16. Je règle le gabarit de nommage avec un aperçu en direct du chemin obtenu.
- US17. Sur un album aux tags pauvres ou sans pochette, je clique « Rechercher en ligne… » et je vois les albums MusicBrainz les plus proches, avec leur pochette, leur nombre de pistes et un indice de correspondance.
- US18. Je choisis exactement ce que j'applique (pochette, titres, année, genre, identifiants MusicBrainz) après avoir vu les différences ancien/nouveau, champ par champ ; rien n'est appliqué sans mon accord.
- US19. Si le réseau est absent ou lent, je peux quand même convertir : la conversion ne dépend jamais d'Internet.
- US20. Je désactive toute fonction en ligne dans Réglages ; l'app n'émet alors plus aucune requête réseau.
- US21. Je sais ce qui est envoyé (texte : artiste, album, nombre de pistes ; jamais d'audio ni de chemin de fichier) et à qui, avant le premier envoi.
- US22. Je peux demander que la recherche se lance toute seule pour les albums incomplets après l'import ; elle ne fait que proposer.

## 3. Exigences fonctionnelles

**F1 Import.**
- Drag and drop sur la fenêtre (`.dropDestination(for: URL.self)`), `NSOpenPanel` (⌘O, multi-sélection, dossiers autorisés), ouverture via Dock et Finder (« Ouvrir avec »).
- Les dossiers sont parcourus récursivement. Filtre : UTType `org.xiph.flac` ET extension `.flac` (insensible à la casse). Les autres fichiers sont ignorés, avec un message « N fichiers ignorés ».
- Doublons (même chemin) ignorés. Liste modifiable avant conversion : retirer une ligne (⌫), tout vider.
- À l'import, lecture des métadonnées (durée, fréquence, profondeur de bits, titre/artiste) pour l'affichage et l'estimation.
- Import de dossiers, de listes et de sélections mixtes, puis regroupement en albums : voir F8 et F9 (ils complètent F1 sans le remplacer).

**F2 Qualité.** Presets et mode Personnalisé (section 4). Taille estimée = durée × débit moyen, affichée par fichier et au total. Le réglage est persisté (`@AppStorage`).

**F3 Sortie.**
- Menu « Même dossier » / « Dossier choisi… » / dossiers récents.
- Sandbox : un fichier déposé ne donne accès qu'à lui-même. « Même dossier » demande donc une fois l'autorisation du dossier parent (`NSOpenPanel` pré-positionné) ; le dossier choisi est stocké en security-scoped bookmark. Bookmark obsolète (`isStale`) : redemande.
- Écriture dans `Nom.mp3.part` puis renommage atomique. Annulation ou échec : suppression du `.part`.
- Mode album (F12) : le dossier de sortie est la racine sous laquelle `Artiste/Album (Année)/` est créé. « Même dossier » signifie alors un dossier `MP3` créé à côté du dossier déposé (autorisation du dossier parent, voir §7.1) ; pour des fichiers isolés, à côté de chaque source comme avant.

**F4 Collisions de noms.** Option dans Réglages : « Numéroter » (défaut, `Titre 2.mp3`), « Remplacer », « Ignorer ». Un fichier ignoré apparaît avec l'état « Ignoré ».

**F5 Tags et pochette.**
- Lecture Vorbis comments (bloc 4) et PICTURE (bloc 6 ; choix du type : F11) par parseur maison.
- Écriture ID3v2.3 (UTF-16) : TIT2, TPE1, TALB, TPE2, TRCK (piste/total), TPOS, TYER (v2.3) ou TDRC (v2.4), TCON, TCMP, COMM, TCOM, APIC. ReplayGain en TXXX (optionnel).
- Mapping complet Vorbis → ID3 : F10 (version ID3 v2.3 par défaut, v2.4/UTF-8 en option). Pochette : sources, priorités et redimensionnement : F11 (réglage « Taille de la pochette » : Originale / 1000 px (défaut) / 600 px, qui remplace l'ancienne option 600 px).
- Tags absents : fichier converti sans tag, sans erreur. Le tag automatique de LAME est désactivé.

**F6 Conversion.**
- Bouton « Convertir » (primaire, un seul). Pendant la conversion il devient « Annuler ».
- Concurrence : `max(1, cœurs performance − 1)` ; une instance `lame_t` par tâche.
- Progression par fichier (frames lues / total) et globale (pondérée par durée).
- Annulation coopérative entre blocs : les fichiers en cours sont interrompus et nettoyés, les terminés sont conservés, les autres repassent « En attente ».
- Fréquence : « Auto » (défaut), 44,1 ou 48 kHz. Auto : 88,2/176,4 → 44,1 ; 96/192 → 48 ; 32, 44,1 et 48 conservées ; toute autre fréquence (dont < 32 kHz, MPEG-2/2.5 qui plafonne le débit CBR et exclut p. ex. 320 kb/s) → 44,1. Rééchantillonnage `AVAudioConverter` qualité max.
- Canaux : mono reste mono ; plus de 2 canaux : mixage stéréo ; option Stéréo/Mono en Personnalisé.

**F7 Erreurs (par fichier, non bloquantes pour le lot).**

| Cas | Message | Action |
|---|---|---|
| FLAC illisible ou corrompu | « Fichier FLAC illisible ou corrompu. » | État Erreur, lot continue |
| Fichier tronqué en cours de décodage | « Fichier incomplet (décodage interrompu à mm:ss). » | `.part` supprimé, erreur |
| Écriture refusée (sandbox, droits) | « Impossible d'écrire dans ce dossier. Choisissez un autre dossier. » | Bouton « Choisir… » |
| Disque plein | « Espace disque insuffisant. » | Lot arrêté proprement |
| Dossier de sortie introuvable | « Le dossier de sortie n'est plus disponible. » | Redemande |
| Source déplacée/supprimée | « Fichier source introuvable. » | Erreur |

À la fin : récapitulatif « N converti(s), M erreur(s) » ; bouton « Réessayer les erreurs ».

**F8 Import de dossiers, de fichiers et de sélections mixtes.**
- Entrées acceptées : un ou plusieurs dossiers, une liste de fichiers `.flac`, ou un mélange, par drag and drop, ⌘O (`canChooseFiles` et `canChooseDirectories`), Dock, Finder (« Ouvrir avec »), `onOpenURL`.
- Résolution de chaque URL : dossier → scan récursif ; fichier → filtre de F1 ; alias et liens symboliques résolus ; paquets (`.app`, `.photoslibrary`…) non explorés ; fichiers cachés, `.DS_Store` et fichiers AppleDouble `._*` ignorés (ils portent souvent l'extension `.flac` sans être des FLAC).
- Scan : asynchrone, annulable, sans limite de profondeur utile (garde-fou : 32 niveaux), boucles de liens détectées par `fileResourceIdentifier`, ordre naturel (`localizedStandardCompare`). Compteur en direct « N FLAC trouvés… ». Chaque fichier garde son `sourceRoot` (dossier déposé) pour le calcul des sous-dossiers de disque et la recherche de pochette.
- Doublons : même chemin ou même `fileResourceIdentifier` ignorés. Bilan affiché après l'import : « N pistes, M albums, K fichiers ignorés ».
- Sélection mixte : les fichiers isolés rejoignent un album du dossier si leurs tags y correspondent (F9), sinon forment leur propre album ou le groupe « Pistes isolées ».
- Ajouts successifs : les nouveaux fichiers sont fusionnés par regroupement incrémental ; les modifications de l'utilisateur (F15) sont conservées.
- Réglage « Organiser par album » (défaut : activé). Désactivé : comportement v1.0 (sortie à plat, `Nom.mp3`, F3/F4 seuls).

**F9 Détection et regroupement des albums.**

Normalisation `norm(s)` pour comparer : NFC, minuscules (`casefold`), espaces extérieurs supprimés, espaces multiples réduits, suffixes de disque retirés du titre d'album (`(Disc 2)`, `[CD2]`, `- CD 1`, `(Disque 1)`) en mémorisant le numéro de disque si la balise DISCNUMBER manque.

Dossier de disque : nom correspondant à `^(cd|disc|disk|disque)\s*[-_ ]?\d+$` (insensible à la casse) ; le dossier de disque est ignoré pour déterminer le « dossier d'album » (on remonte au parent).

Algorithme, par lot importé :
1. Lire les tags de chaque FLAC (`TagReader`) : ALBUM, ALBUMARTIST, ARTIST, DATE/YEAR, TRACKNUMBER, TRACKTOTAL/TOTALTRACKS, DISCNUMBER, DISCTOTAL/TOTALDISCS, TITLE, GENRE, COMPILATION, présence de PICTURE.
2. Clé primaire d'une piste avec ALBUM : `norm(ALBUM)` + dossier d'album (parent hors dossier de disque).
3. Fusion des clés de même `norm(ALBUM)` situées dans des dossiers différents si (a) ALBUMARTIST identiques ou l'un absent, et (b) aucune paire (disque, piste) ne se répète. Un conflit de (disque, piste) signifie deux éditions du même album : elles restent séparées (avertissement « Album en double »).
4. Une piste sans ALBUM est rattachée au dossier d'album ; le titre d'album prend le nom du dossier (avertissement « Tags manquants »). Un fichier isolé sans ALBUM ni dossier exploitable va dans « Pistes isolées » (pas de dossier d'album en sortie, F12).
5. Valeurs de l'album, par vote majoritaire (égalité : première piste dans l'ordre disque/piste) : titre, ALBUMARTIST, année, genre. Absence d'ALBUMARTIST : si COMPILATION=1 sur au moins une piste, ou si le dossier compte au moins 3 ARTIST différents dont aucun ne porte plus de 50 % des pistes → compilation, artiste d'album « Various Artists » ; sinon l'ARTIST unique ou majoritaire.
6. Nombre de disques = max(DISCTOTAL, plus grand DISCNUMBER, nombre de dossiers de disque). Nombre de pistes d'un disque = max(TRACKTOTAL, plus grand numéro, nombre de fichiers). Piste sans numéro : numérotée selon le préfixe numérique du nom de fichier, sinon l'ordre naturel.
7. Calcul des avertissements (tableau ci-dessous) ; aucun n'est bloquant sauf « Aucune piste lisible ».

| Code | Sévérité | Condition | Message |
|---|---|---|---|
| `missingTags` | Attention | ALBUM, ARTIST ou TITLE absent sur une piste | « N pistes sans tags complets » |
| `noCover` | Attention | aucune source de pochette (F11) | « Pochette absente » |
| `missingTracks` | Attention | trous dans la numérotation ou TRACKTOTAL > pistes présentes | « Pistes manquantes : 3, 7 » |
| `inconsistentAlbum` | Attention | années, ALBUMARTIST, totaux ou genres divergents entre pistes | « Tags incohérents (années : 2019, 2021) » |
| `duplicateEdition` | Attention | deux éditions d'un même album (étape 3) | « Album présent en double » |
| `coverUnreadable` | Info | image trouvée mais illisible ou < 300 px | « Pochette de faible résolution » |
| `sidecarAccess` | Info | dossier d'un fichier isolé non autorisé : pochette de dossier non lisible (§7.1) | « Autoriser le dossier pour chercher la pochette » |
| `unreadable` | Erreur | FLAC illisible (F7) | « Fichier FLAC illisible ou corrompu. » |

**F10 Mapping des tags Vorbis → ID3v2.**

| Vorbis comment | Frame ID3 | Règle |
|---|---|---|
| `TITLE` | TIT2 | Repli : nom de fichier sans numéro ni extension |
| `ARTIST` | TPE1 | Valeurs multiples : jointes par « / » (v2.3) ou séparées par NUL (v2.4) |
| `ALBUMARTIST` (ou `ALBUM ARTIST`) | TPE2 | Repli : valeur résolue de l'album (F9) ; « Various Artists » pour une compilation |
| `ALBUM` | TALB | Valeur résolue de l'album (F9) |
| `TRACKNUMBER` + `TRACKTOTAL`/`TOTALTRACKS` | TRCK | « n/total » ; accepte `3`, `03`, `3/12` ; total = nombre de pistes du disque (F9.6) |
| `DISCNUMBER` + `DISCTOTAL`/`TOTALDISCS` | TPOS | « d/total » ; accepte `1`, `01`, `1/2` ; écrit même si 1/1 pour un album multi-disques ; omis si un seul disque et balise absente |
| `DATE`, `YEAR`, `ORIGINALDATE` | TYER (v2.3) ou TDRC (v2.4) | v2.3 : année sur 4 chiffres ; v2.4 : date ISO 8601 complète ou partielle (`2019-05-17`, `2019`). Année invalide : frame omise |
| `GENRE` | TCON | Texte libre tel quel (pas d'indice numérique) |
| `COMPILATION` (=1) | TCMP | « 1 » ; frame de fait, lue par Musique et la plupart des lecteurs, écrite en v2.3 comme en v2.4 |
| `COMPOSER` | TCOM | |
| `COMMENT`, `DESCRIPTION` | COMM | Langue « eng » ou « fra » selon la locale, description vide |
| `LYRICS` | USLT | |
| `ALBUMSORT`, `ARTISTSORT`, `ALBUMARTISTSORT` | TSOA, TSOP, TSO2 | Conservés si présents (frames définies en v2.4, usage de fait en v2.3, comme TCMP) |
| `ORGANIZATION`, `LABEL` | TPUB | |
| `ISRC`, `BPM` | TSRC, TBPM | |
| `REPLAYGAIN_*` | TXXX | Option F5 |
| `MUSICBRAINZ_*` | TXXX / UFID | Copiés tels quels depuis le FLAC ; complétés ou remplacés par la recherche en ligne si l'utilisateur l'accepte (F19) |
| bloc `PICTURE` (type, MIME, description, dimensions, données) | APIC | F11 ; un bloc dont le MIME est `-->` (URL au lieu de données) est ignoré |

Règles : clés Vorbis insensibles à la casse ; champs répétés conservés dans l'ordre ; encodage UTF-16 avec BOM (v2.3) ou UTF-8 (v2.4) ; frames vides non écrites ; taille d'en-tête ID3 avec padding de 1 Kio ; les valeurs modifiées dans l'aperçu (F15) priment sur les tags.

**F11 Pochette : sources, priorités, redimensionnement.**
- Ordre des sources, pour chaque album (la première trouvée l'emporte) :
  1. Choix de l'utilisateur dans l'aperçu (image déposée).
  2. PICTURE embarquée dans les FLAC : type 3 (Front cover) ; sinon type 0 (Other) ; sinon la première image. Si les pistes portent des images différentes, on garde la plus fréquente (empreinte SHA-256 des octets), égalité : la première piste.
  3. Fichier du dossier d'album (et, pour un dossier de disque, du dossier parent), insensible à la casse, extensions `jpg`, `jpeg`, `png`, dans cet ordre de noms : `cover`, `folder`, `front`, `albumart`, `album`, `artwork`.
  4. Sinon une image unique du dossier (une seule image `.jpg/.png` présente).
  5. Sinon aucune : avertissement `noCover`, MP3 sans APIC, pas d'erreur.
- Une image doit être décodable par `CGImageSource` (JPEG, PNG) ; sinon elle est écartée et la source suivante est essayée.
- Chaque MP3 reçoit un APIC de type 3 (« Cover (front) »), type MIME `image/jpeg` ou `image/png`, description vide.
- Redimensionnement (réglage « Taille de la pochette », défaut 1000 px) : si le plus grand côté dépasse la limite, redimensionnement proportionnel (jamais d'agrandissement) puis encodage JPEG qualité 0,85 ; PNG converti en JPEG sauf si l'image a de la transparence. Une image conforme (≤ limite) est copiée sans réencodage. Garde-fou : APIC ≤ 2 Mo (sinon requalité à 0,75, puis 0,6). « Originale » : octets inchangés.
- Fichier `cover.jpg` dans le dossier de sortie de l'album (un seul, à la racine de l'album même en multi-disques), même image que l'APIC mais sans la limite de taille si la source est JPEG (la source est copiée telle quelle), sinon JPEG converti. Réglage « Copier la pochette dans le dossier » (défaut : oui). Collision : selon F4 (« Remplacer » écrase, sinon un `cover.jpg` existant est conservé). Écriture atomique via `.part`.

**F12 Nommage de sortie, gabarit, sanitisation.**
- Gabarit par défaut (`OutputTemplate`), relatif à la racine de sortie ; `/` sépare les dossiers :
  - Album : `{albumartist}/{album}[ ({year})]/[{disc?}-]{track:02} - {title}`
  - Compilation : `{albumartist}/{album}[ ({year})]/[{disc?}-]{track:02} - {artist} - {title}`
  - Pistes isolées : `{artist}/{title}`
  - L'extension `.mp3` est toujours ajoutée.
- Tokens :

| Token | Valeur |
|---|---|
| `{albumartist}` | TPE2 résolu ; repli `{artist}` puis « Artiste inconnu » |
| `{artist}` | TPE1 de la piste |
| `{album}` | Titre d'album résolu ; repli « Album inconnu » (ou nom du dossier) |
| `{year}` | Année sur 4 chiffres ; vide si inconnue |
| `{genre}` | Genre |
| `{title}` | Titre de la piste ; repli : nom de fichier |
| `{track}` / `{track:02}` | Numéro de piste ; `:NN` impose le remplissage (largeur 3 automatique si le disque a plus de 99 pistes) |
| `{disc}` | Numéro de disque |
| `{disc?}` | Numéro de disque, vide si l'album n'a qu'un disque |
| `{disctotal}`, `{tracktotal}` | Totaux |

- Groupe optionnel `[...]` : supprimé en entier si un token qu'il contient est vide (`[ ({year})]` disparaît sans année ; `[{disc?}-]` disparaît pour un album à un disque).
- Validation du gabarit : tokens inconnus, crochets non appariés, gabarit sans `{title}` ni `{track}` → erreur affichée sous le champ, bouton Convertir désactivé. Aperçu en direct du chemin obtenu sur la première piste de l'album sélectionné.
- Sanitisation de chaque composant (dossier ou fichier), dans cet ordre :
  1. Normalisation NFC ; suppression des caractères de contrôle.
  2. `:` suivi d'une espace → « ` -` » ; `:`, `/`, `\` → `-` ; `"` → `'` ; `* ? < > |` supprimés.
  3. Espaces multiples réduits ; espaces et points de début et de fin retirés (un composant ne commence pas par `.`).
  4. Longueur : 200 caractères maximum par composant, 255 octets UTF-8 au total pour le nom de fichier, coupe sur une limite de caractère (jamais au milieu d'un graphème) ; l'extension est préservée.
  5. Composant vide après nettoyage : repli (« Artiste inconnu », « Album inconnu », « Sans titre »).
  6. Noms réservés (`.`, `..`, `CON`, `NUL`…) suffixés par `_` (volumes partagés avec Windows).

Exemple : titre `AC/DC: Back In Black?` → `AC-DC - Back In Black`.

**F13 Multi-disques, compilations.**
- Multi-disques (nombre de disques > 1) : tous les MP3 dans le même dossier d'album, préfixés « 1-01 - Titre.mp3 », « 2-01 - Titre.mp3 ». Les titres ne sont jamais renumérotés d'un disque à l'autre ; TRCK reste « n/total du disque », TPOS « d/total ».
- Option « Un sous-dossier par disque » (désactivée) : `Album (Année)/Disc 1/01 - Titre.mp3` (le gabarit s'écrit alors `.../[Disc {disc?}/]{track:02} - {title}`), `cover.jpg` à la racine de l'album.
- Compilation : détectée par F9.5 ou COMPILATION=1 ; dossier `Various Artists/Album (Année)/` ; TPE2 = « Various Artists », TPE1 = artiste de chaque piste, TCMP = 1 ; nom de fichier avec l'artiste. L'utilisateur peut basculer « Compilation » dans l'aperçu ; la valeur « Various Artists » est modifiable.
- Un album dont toutes les pistes ont le même ARTIST mais ALBUMARTIST « Various Artists » est une compilation.

**F14 Collisions et doublons en mode album (complète F4).**
- Chemin d'album en collision (même `Artiste/Album (Année)` produit par deux albums distincts de l'import, par exemple deux éditions) : le second dossier devient `Album (Année) (2)`, puis `(3)`… Comparaison insensible à la casse et à la normalisation Unicode (APFS).
- Collision de fichier dans un même album (même disque, même numéro, même titre après sanitisation) : suffixe ` 2` (`01 - Intro 2.mp3`) ; deux pistes de numéros différents ne collisionnent jamais.
- Fichier ou dossier déjà présent sur le disque : option de F4 (« Numéroter » : suffixe sur le fichier, jamais sur un dossier d'album existant, qui est réutilisé ; « Remplacer » ; « Ignorer » : seules les pistes absentes sont écrites). Ré-exécuter la conversion d'un même album avec « Ignorer » n'écrit rien.
- Deux sources vers un même fichier de sortie dans un même lot : détectées avant l'écriture ; jamais deux tâches vers un même chemin.

**F15 Aperçu et édition d'album.**
- Après l'import, un album par entrée (en-tête repliable dans la liste de l'écran 2) ; double-clic ou « Aperçu… » ouvre l'écran 5 (§5.5).
- Modifiable : titre d'album, artiste, artiste de l'album, année, genre, case « Compilation », pochette (dépôt d'une image ou « Choisir… »), et pour chaque piste : titre, numéro de piste, numéro de disque, case d'inclusion. Bouton « Renuméroter 1…N ».
- Les modifications sont des surcharges en mémoire (`TrackOverride`, `AlbumOverride`) appliquées à la conversion ; jamais d'écriture dans les FLAC (aucune modification de leur empreinte).
- Les avertissements sont recalculés à chaque modification. Aucun avertissement n'empêche la conversion.
- Retirer un album ou une piste de la file n'efface pas les fichiers.

**Métadonnées en ligne (v1.2).** Sources : MusicBrainz WS/2 (recherche puis lookup) et Cover Art Archive (CAA). Pas de clé API, HTTPS natif, données libres (CC0 pour MusicBrainz). Seuls des textes sont envoyés (F26). Les valeurs viennent de la documentation officielle connue, sans vérification en direct : les points marqués « à retester » le sont en M3c (§11.2).

**F16 Déclenchement.**
- Manuel (défaut) : bouton « Rechercher en ligne… » dans l'en-tête d'album (écran 2) et dans l'aperçu (§5.5), menu Édition (⇧⌘M, §9). Une recherche porte sur un seul album.
- Automatique (option « Rechercher automatiquement les albums incomplets après l'import », désactivée par défaut) : à la fin de l'import et du regroupement, une recherche est lancée en arrière-plan, l'une après l'autre, pour chaque album ayant `noCover` ou `missingTags` (F9), jamais pour un album sans avertissement. Elle ne fait que préparer des propositions (pastille « Correspondance trouvée » sur l'album) : rien n'est appliqué sans confirmation (F19), même avec un score élevé.
- Premier usage : feuille de consentement unique (F26) avant toute requête. Refus : aucune requête, la fonction reste proposée.
- Disponibilité : bouton actif seulement si la fonction est activée dans Réglages (F25), le consentement est donné et le réseau est disponible (F24). Sinon bouton désactivé avec explication.
- Annulable : fermer la feuille ou « Annuler » annule la `Task` en cours (requêtes interrompues, aucun effet de bord).

**F17 Candidats (algorithme de recherche).**
1. Entrée : `ReleaseQuery` construite depuis l'album résolu (F9) : artiste d'album (ou « Various Artists »), titre d'album (suffixes de disque retirés), nombre total de pistes attendu (somme des totaux par disque, F9.6), année si connue. Champs éditables dans la feuille avant relance.
2. Si les FLAC portent un `MUSICBRAINZ_ALBUMID` majoritaire : pas de recherche, lookup direct (source « Identifiant existant »), puis scoring normal (F18).
3. Sinon `GET /ws/2/release?query=artist:"…" AND release:"…" AND tracks:N&fmt=json&limit=5`. Chaque valeur est normalisée (F9) et les caractères Lucene sont échappés (`+ - && || ! ( ) { } [ ] ^ " ~ * ? : \ /`). Un résultat porte un `score` Lucène de 0 à 100.
4. Zéro résultat : relances dégradées, au plus 2 : sans `tracks:`, puis sans l'artiste. Toujours rien : état « Aucune correspondance » avec champs modifiables.
5. Présélection par les données de la recherche (score Lucène, nombre de pistes, artiste, titre, statut) ; les 3 meilleures releases reçoivent un lookup `GET /ws/2/release/{mbid}?inc=recordings+artist-credits+release-groups+labels&fmt=json` (durées et titres de pistes ; pas d'autres `inc` pour limiter la taille ; `genres` : voir F19). Au plus 1 recherche + 3 lookups par album, soit environ 5 s avec F22.
6. Les 3 candidats détaillés passent par `MatchScorer` (F18) ; les autres résultats de la recherche restent listés avec leur score partiel (marqués « non vérifié »).

**F18 Scoring de correspondance.** `MatchScorer` (pur, sans I/O) compare l'album local (pistes incluses, F15) à chaque release candidate et renvoie un score sur 100 avec le détail par critère (affiché dans la feuille).

| Critère | Points | Règle |
|---|---|---|
| Nombre de pistes | 30 | Compté par disque : identique sur tous les disques = 30 ; écart total de 1 piste = 10 ; sinon 0. Référence locale : total attendu (F9.6), sinon pistes présentes |
| Durées | 30 | Pistes appariées par (disque, n°). `\|Δ\| ≤ 2 s` = plein, `≤ 5 s` = demi, sinon 0. Moyenne sur les pistes comparables ; une durée MB nulle ou absente est ignorée ; si aucune piste n'est comparable : 15 (neutre) |
| Titres | 20 | Similarité moyenne (1 − distance de Levenshtein normalisée) des titres normalisés : minuscules, sans accents ni ponctuation, sans « (feat…) » |
| Artiste et album | 15 | 6 × similarité de l'album + 4 × similarité de l'artiste d'album + 5 × score Lucène / 100 |
| Bonus | 5 | `status = Official` : 2 ; année identique : 2 ; pays cohérent (pays de la locale ou `XW`) : 1 |
| Pénalités | − | Compilation côté MB mais pas en local (ou l'inverse) : −10 ; « Deluxe », « Expanded », « Remaster » dans le titre MB et absents du titre local : −5. Plancher à 0 |

- Auto-sélection : meilleur score ≥ 80 ET au moins 15 points d'avance sur le 2e : le candidat est présélectionné (jamais appliqué seul). Sinon la liste s'affiche sans présélection, triée par score décroissant.
- Un score < 40 est grisé avec la mention « Correspondance faible ».
- Tous les seuils sont des constantes de `MatchScorer.Config` (Question 20).

**F19 Aperçu des différences et application sélective.**
- Le candidat choisi produit un `MetadataDiff` : une ligne par champ (ancien, nouveau, case). Champs : pochette, titre d'album, artiste d'album, année, genre, titres de pistes, identifiants MusicBrainz (album, groupe de releases, artistes, enregistrements, pistes).
- Cases par défaut : champ local vide ou pochette absente/de faible résolution (< 300 px, F9 `coverUnreadable`) = coché ; champ local déjà renseigné et différent = décoché (le conflit est signalé, l'utilisateur coche s'il le veut). Identifiants MusicBrainz : cochés. Genre : décoché par défaut (donnée non fournie par la recherche simple ; `inc=genres` sur le groupe de releases, à retester, sinon champ absent).
- Appariement des pistes par (disque, n°). Si le nombre de pistes diffère, les titres ne sont pas cochés par défaut et un avertissement est affiché.
- « Appliquer » écrit des surcharges (`AlbumOverride`, `TrackOverride`, F15) : jamais dans les FLAC (empreinte SHA-256 inchangée). « Rétablir » (F15) annule l'application. Les avertissements de l'album sont recalculés.
- Identifiants écrits dans les MP3 (F10, `TagMapper`) : TXXX `MusicBrainz Album Id`, `MusicBrainz Release Group Id`, `MusicBrainz Artist Id`, `MusicBrainz Album Artist Id`, `MusicBrainz Release Track Id` ; UFID (propriétaire `http://musicbrainz.org`) = identifiant de l'enregistrement. Noms identiques à ceux de Picard pour que Musique et les autres outils les reconnaissent.
- Une valeur issue du réseau n'écrase jamais une valeur éditée à la main dans l'aperçu (F15), sauf case cochée explicitement.

**F20 Pochette en ligne (Cover Art Archive).**
- Source supplémentaire de F11, en dernier recours par défaut : après embarquée, dossier et image unique du dossier. L'utilisateur peut aussi la choisir explicitement dans la feuille (alors priorité 1 comme « Choisie »).
- Taille demandée selon le réglage « Taille de la pochette » (F11) : `front-1200` (défaut 1000 px), `front-500` (600 px), `front` (Originale). La suite du pipeline (redimensionnement, APIC ≤ 2 Mo) est inchangée.
- Chaîne : `https://coverartarchive.org/release/{mbid}/{taille}` (redirection 307 vers archive.org puis un CDN, suivie par `URLSession`). 404 → `/release-group/{rgid}/front` → 404 → index JSON `/release/{mbid}` (`images[]`, type `Front`) → sinon abandon silencieux : « Pas de pochette en ligne », aucune erreur.
- Aperçu de la pochette dans la feuille avant application (miniature `front-250`).
- Droits : images déposées par les contributeurs, droits non garantis ; usage personnel, mention dans « À propos » (F26).
- Redirections : seules `https` et les hôtes `coverartarchive.org`, `archive.org` et leurs sous-domaines sont suivis ; sinon erreur.

**F21 Cache disque.**
- Emplacement : `Caches/<bundle>/OnlineMetadata/` (dans le conteneur en sandbox). Contenu purgeable par le système.
- Entrées : JSON de release (clé = MBID, durée de vie 30 jours) ; pochettes (clé = MBID + taille, JPEG/PNG, 30 jours) ; résultats de recherche (clé = hash SHA-256 de la requête normalisée, 7 jours) ; cache négatif des 404 CAA (24 h).
- Taille maximale 200 Mo, éviction par ancienneté d'accès. Bouton « Vider le cache » dans Réglages. Écriture atomique ; une entrée illisible est ignorée et refaite.
- Le cache est consulté avant toute requête : une recherche répétée n'émet aucune requête réseau. L'horloge est injectable pour les tests.

**F22 Cadence et User-Agent.**
- MusicBrainz : 1 requête par seconde en moyenne par IP. Un `RequestLimiter` (actor) sérialise toutes les requêtes `musicbrainz.org` de l'app (tous albums confondus) avec au moins 1,1 s entre deux départs ; jamais deux requêtes MusicBrainz simultanées.
- CAA et archive.org : pas de limite documentée ; au plus 2 requêtes simultanées, sans rafale.
- User-Agent fixe sur toute requête, posé via `URLRequest.setValue` : `ToMP3/<version> (<contact>)` avec une adresse de contact réelle lue dans `Info.plist` (clé `ToMP3ContactURL`, Question 19). Un User-Agent par défaut de type `CFNetwork` est interdit (risque de blocage). En-tête `Accept: application/json` pour MusicBrainz.

**F23 Timeouts, retries et erreurs.**
- `timeoutIntervalForRequest` = 15 s ; `timeoutIntervalForResource` = 30 s (60 s pour une pochette `front`).
- Une seule nouvelle tentative, avec backoff exponentiel (2 s puis 4 s au plus) sur 503, 429 et erreurs de connexion transitoires ; `Retry-After` respecté s'il est présent (plafonné à 30 s). Un deuxième échec 503/429 arrête les requêtes de la session pour cette source pendant 60 s (pas d'insistance qui ferait bloquer l'IP).
- Erreurs non réessayées : 400, 404 (MusicBrainz : « Release introuvable »), réponse JSON invalide (« Réponse inattendue du service »).
- Messages (non bloquants, affichés dans la feuille) : « Service MusicBrainz temporairement indisponible. Réessayez plus tard. » ; « Connexion trop lente. » ; « Pas de pochette en ligne pour cet album. »
- Aucune erreur réseau ne modifie l'état de la file ni n'empêche « Convertir ».

**F24 Hors ligne.**
- `NetworkMonitor` (`NWPathMonitor`) suit la connectivité. Hors ligne : boutons de recherche désactivés avec le texte « Hors ligne : la recherche en ligne est indisponible. La conversion reste possible. » ; la recherche automatique (F16) est suspendue et reprend au retour du réseau.
- `URLError.notConnectedToInternet`, `.networkConnectionLost`, `.timedOut` pendant une recherche : retour à l'état « Hors ligne » ou « Connexion trop lente », sans pop-up bloquant.
- La conversion locale n'attend jamais le réseau et ne dépend d'aucune donnée en ligne ; les résultats déjà appliqués sont des surcharges locales.

**F25 Réglages et désactivation.** Section « Métadonnées en ligne » dans Réglages (⌘,) :
- Interrupteur principal « Activer les métadonnées en ligne » (désactivé tant que le consentement n'est pas donné). Désactivé : boutons et menus de recherche masqués ou grisés, recherche automatique arrêtée, requêtes en cours annulées, 0 requête réseau.
- « Rechercher automatiquement les albums incomplets après l'import » (F16, désactivé par défaut).
- « Appliquer la pochette en ligne même si une pochette existe » (désactivé).
- Cache : taille actuelle, « Vider le cache ».
- Liste des services contactés (MusicBrainz, Cover Art Archive, archive.org) avec liens vers leurs politiques ; « Révoquer le consentement » (redemandé au prochain usage).

**F26 Confidentialité.**
- Envoyé : uniquement des textes (artiste, album, nombre de pistes, année éventuelle) à MusicBrainz, puis des identifiants (MBID) à CAA, plus l'adresse IP inhérente à toute connexion. Jamais d'audio, d'empreinte (v1), de chemin ou de nom de fichier, d'identifiant de machine ou de compte.
- Aucune télémétrie, aucun analytique, aucun cookie persistant (session éphémère, `URLSessionConfiguration.ephemeral` ou cookies désactivés).
- Consentement : feuille au premier envoi qui nomme les services, détaille les données envoyées et propose « Autoriser » / « Pas maintenant ».
- Documentation : liste des services dans la politique de confidentialité ; écran « À propos » : attributions « Données : MusicBrainz (CC0) » et « Pochettes : Cover Art Archive (contributeurs, droits non garantis) ».

**F27 AcoustID/Chromaprint : tranché v2.**
- Reporté en v2 : exige un binaire `fpcalc` (sous-processus, signature, notarisation, sandbox) ou liaison de libchromaprint avec décodage PCM, une clé d'application, et envoie une empreinte susceptible d'identifier une œuvre. Rien de cela n'est compatible avec le périmètre « texte seulement, aucun sous-processus » de la v1.
- Prévu en v2 : fichiers sans tags fiables ; fonction opt-in avec message dédié ; l'identification renvoie un enregistrement, pas une release : il faudra réutiliser `MatchScorer` ; données AcoustID en CC BY-SA ; Chromaprint en LGPL 2.1+ (dépendance FFmpeg à vérifier). La conception v1 (`OnlineMetadataProvider`, §6.2) permet d'ajouter un fournisseur sans toucher à la feuille.
- iTunes Search : repli de pochette envisagé en v2 uniquement (conditions d'usage de l'artwork restrictives, limite non officielle d'environ 20 requêtes/min). Discogs : écarté (token secret non embarquable, conditions d'usage des images).

## 4. Presets qualité → paramètres LAME

Valeurs communes : `lame_set_quality(2)`, `lame_set_write_id3tag_automatic(0)`, VBR en `vbr_mtrh`, tag Xing/Info (VBR) ou Info (CBR) écrit via `lame_get_lametag_frame` après `lame_encode_flush` : la trame est insérée au début du flux MP3, juste après l'en-tête ID3v2 (donc écrire l'ID3, réserver/réécrire la trame au bon offset dans le `.part`).

| Preset (UI) | Mode | Appels LAME | Débit moyen |
|---|---|---|---|
| Standard | VBR V4 | `set_VBR(vbr_mtrh)`, `set_VBR_quality(4)` | ≈ 165 kb/s |
| **Haute** (défaut) | VBR V2 | `set_VBR(vbr_mtrh)`, `set_VBR_quality(2)` | ≈ 190 kb/s |
| Maximale | VBR V0 | `set_VBR(vbr_mtrh)`, `set_VBR_quality(0)` | ≈ 245 kb/s |
| Personnalisé / VBR | V9…V0 (slider) | `set_VBR_quality(n)` | V9 ≈ 65 · V8 85 · V7 100 · V6 115 · V5 130 · V4 165 · V3 175 · V2 190 · V1 225 · V0 245 |
| Personnalisé / CBR | 128, 192, 256, 320 | `set_VBR(vbr_off)`, `set_brate(n)` | n kb/s |

Communs : `set_in_samplerate`, `set_out_samplerate` (selon F6), `set_num_channels`, `set_mode` (JOINT_STEREO / MONO). Entrée : `lame_encode_buffer_ieee_float` (Float32 non entrelacé), blocs de 16 384 frames, puis `lame_encode_flush`.

## 5. Écrans et états (réf. mockups)

Fenêtre unique 620×460 minimum, redimensionnable, vibrancy, titre « ToMP3 » avec le nombre de fichiers en sous-titre (`navigationSubtitle` ; la maquette l'affiche « ToMP3 — 4 fichiers »).

1. **Vide** (mockup 1). Zone « Déposer des fichiers ou un dossier » (« FLAC, ou un dossier d’album (sous-dossiers CD1, CD2… inclus) ») + lien « Ajouter… » (fichiers ou dossiers). Survol de drag : bordure d'accent, fond teinté. Bouton Convertir désactivé.
2. **Liste** (mockup 2). Fichiers groupés par album : en-tête d'album (miniature de pochette, titre, artiste de l'album · année · N pistes présentes, pastille « Tags OK » ou « ⚠ N avertissements »), puis une ligne par piste : case d'inclusion, n° de piste, titre, durée, taille MP3 estimée, bouton retirer. Pendant la conversion, la case devient une icône d'état (anneau = en cours, coche = terminé). Barre du bas : sélecteur qualité (segmented Standard / Haute / Maximale / Personnalisé), menu dossier de sortie, taille totale estimée, bouton « Convertir N pistes ». Une ligne de résumé des avertissements de l'album et le lien « Aperçu de l’album… » ouvrent l'écran 5. Personnalisé déplie : slider VBR V9→V0 avec « V2 · ≈ 190 kb/s » ; segmented VBR/CBR ; en CBR, menu 128/192/256/320. Fréquence et canaux dans un disclosure « Avancé ».
3. **En cours** (mockup 3). Barre par ligne, barre globale pondérée par durée (ex. « 1 sur 4 · 40 % »), bouton Annuler. Liste et réglages verrouillés.
4. **Terminé** (mockup 4). Coches par ligne, résumé, « Afficher dans le Finder », « Nouvelle conversion » (vide la liste). Lignes en erreur : icône d'avertissement + message + « Réessayer » ; l'en-tête d'album affiche « N / M converties ». « Afficher dans le Finder » ouvre le dossier de l'album (ou de sortie pour des fichiers isolés).

États de ligne : En attente · Conversion (%) · Terminé · Erreur · Ignoré · Annulé.

### 5.5 Aperçu album (écran 5)

Accès : double-clic sur l'en-tête d'un album de la liste, ou lien « Aperçu de l’album… » (mockup 5). Présentation : feuille ou panneau détail (`NavigationSplitView` si plusieurs albums : colonne de gauche = albums avec miniature et pastille d'avertissement ; détail = album sélectionné). Taille minimale 620×460, comme la fenêtre.

Contenu :
- **En-tête.** Pochette 160×160 (zone de dépôt d'image, lien « Changer… », mention de la source : « Intégrée », « cover.jpg », « Choisie »), titre d'album, artiste de l'album, année, genre (champs éditables), case « Compilation », « N pistes · M disques · durée totale · taille MP3 estimée ».
- **Avertissements.** Bandeau repliable sous l'en-tête, une ligne par avertissement F9 (icône + texte + action : « Autoriser le dossier », « Renuméroter », « Ignorer »). Jamais bloquant. Une pochette de repli (`cover.jpg` du dossier) n'est pas un avertissement : elle n'apparaît que comme source dans l'en-tête et le bandeau d'information.
- **Liste de pistes** (`Table`) : case d'inclusion, disque, n°, titre (éditable en place), artiste (visible pour une compilation), durée, nom de fichier de sortie (aperçu). Tri par disque puis n°. Lignes en défaut (tag manquant) marquées par icône d'avertissement + texte.
- **Pied.** Aperçu du chemin de sortie de la piste sélectionnée (`Artiste/Album (Année)/01 - Titre.mp3` ; pour une compilation `Various Artists/Album (Année)/01 - Artiste - Titre.mp3`), lien « Gabarit… », boutons « Rétablir » et « Terminé ».

États :

| État | Déclencheur | Affichage |
|---|---|---|
| Analyse | scan et lecture des tags en cours | Indicateur, « N FLAC trouvés… », album en cours de formation grisé |
| Prêt | analyse finie, aucun avertissement | Coche verte, bouton Convertir actif |
| Avertissements | au moins un avertissement F9 | Pastille orange avec compteur ; conversion possible |
| Modifié | surcharge utilisateur | Titre en accent + « Rétablir » ; avertissements recalculés |
| Gabarit invalide | F12 | Message d'erreur, Convertir désactivé |
| Conversion | écran 3 | Champs verrouillés, anneaux de progression par piste |
| Terminé | écran 4 | Coches, « Afficher dans le Finder » ouvre le dossier de l'album |
| Erreur partielle | pistes en erreur (F7) | Album « N/M converties » avec « Réessayer » |

Accessibilité : chaque album est un élément VoiceOver (« Titre, artiste, N pistes, M avertissements ») ; la pochette a une description (« Pochette de l'album X ») ; les champs éditables ont un label ; tableau navigable aux flèches.

Réglages ajoutés (⌘,) : gabarit de nommage (album, compilation, isolées), version ID3 (v2.3 / v2.4), taille de la pochette, copie de `cover.jpg`, sous-dossier par disque, « Organiser par album ».

Autres : Réglages (⌘,) — collisions, version ID3, taille de pochette, parallélisme, dossier par défaut. « À propos » : mention LAME (LGPL 2.1), lien vers les sources, offre de sources.

### 5.6 Feuille « Métadonnées en ligne » (écran 6)

Accès : bouton « Rechercher en ligne… » (en-tête d'album, aperçu §5.5), ⇧⌘M, ou pastille « Correspondance trouvée » (F16). Présentation : feuille modale attachée à la fenêtre, 620×460 minimum, liée à un album. Mockups : écrans 6 à 10 de `mockups/index.html` (candidats, chargement, aucune correspondance, hors ligne, différences) ; consentement, désactivé, en attente et erreur réseau restent à produire.

Contenu :
- **Requête.** Champs éditables artiste, album, nombre de pistes + bouton « Relancer » ; mention « Envoi : artiste, album, nombre de pistes uniquement ».
- **Candidats.** Liste triée par score : miniature de pochette (`front-250`), titre, artiste, date, pays, label, nombre de pistes (écart signalé), statut, jauge de score avec détail au survol (pistes, durées, titres, artiste/album, bonus, pénalités). Le candidat présélectionné (F18) est marqué « Meilleure correspondance ».
- **Différences** (après choix d'un candidat) : tableau champ, ancien, nouveau, case (F19) ; pochette actuelle contre pochette en ligne côte à côte ; titres de pistes en deux colonnes ; boutons « Appliquer » (primaire) et « Annuler ».
- **Pied.** Attribution « Données MusicBrainz, pochettes Cover Art Archive », lien « Réglages en ligne… ».

États :

| État | Déclencheur | Affichage |
|---|---|---|
| Désactivé | fonction coupée dans Réglages (F25) | Bouton absent ; si ouvert via raccourci, message avec lien vers Réglages |
| Consentement | premier usage (F26) | Feuille d'information, « Autoriser » / « Pas maintenant » |
| Hors ligne | `NWPathMonitor` insatisfait (F24) | Bandeau « Hors ligne », recherche désactivée, conversion non affectée |
| Recherche | requête en cours | Indicateur, étape (« Recherche… », « Détail de 3 albums… »), « Annuler » |
| En attente | limiteur 1 req/s ou `Retry-After` (F22, F23) | « En attente du service… », sans erreur |
| Résultats, auto-sélection | score ≥ 80 et avance ≥ 15 (F18) | Candidat présélectionné, « Voir les différences » |
| Résultats, choix | pas d'auto-sélection | Liste sans présélection, l'utilisateur choisit |
| Aucune correspondance | 0 résultat après relances (F17) | Message, champs modifiables, « Relancer » |
| Différences | candidat choisi | Tableau F19, « Appliquer » actif si au moins une case |
| Appliqué | surcharges écrites | Coche, fermeture ; l'album passe à l'état « Modifié » (§5.5) |
| Erreur réseau | 503, 429, délai dépassé (F23) | Message non bloquant, « Réessayer » ; conversion non affectée |

Accessibilité : chaque candidat est un élément VoiceOver (« Titre, artiste, N pistes, score 92 pour cent, meilleure correspondance ») ; pochettes décrites (« Pochette proposée pour l'album X ») ; tableau des différences navigable aux flèches, cases étiquetées par champ ; fin de recherche annoncée (`AccessibilityNotification.Announcement`) ; état jamais indiqué par la couleur seule.

## 6. Architecture SwiftUI

MVVM léger, moteur indépendant de l'UI. Cible macOS 14+, Swift 5.10+ (mode Swift 6 strict concurrency activé dès que possible).

**Modèles (`Sendable`).**
- `ConversionJob` : `id`, `sourceURL`, `info: AudioInfo` (durée, fréquence, bits, canaux), `tags`, `status: JobStatus`, `progress: Double`, `outputURL?`, `error?`.
- `QualityPreset` : enum `standard | high | maximum | custom(CustomQuality)`; `CustomQuality` = `.vbr(quality: Int)` ou `.cbr(kbps: Int)`; propriétés `lameParameters`, `averageBitrate`, `label`.
- `EncodingOptions` : preset, `sampleRate: Auto|44100|48000`, `channels`, `collision`, `coverMaxPixels?`.

**UI.**
- `@Observable ConversionQueue` (`@MainActor`) : `jobs`, `options`, `outputFolder`, `state` (idle/running/done), `add(urls:)`, `start()`, `cancel()`, `retryFailed()`, progression globale.
- Vues : `ContentView`, `DropZoneView`, `JobListView`/`JobRow`, `QualityPicker`, `OutputFolderMenu`, `ProgressFooter`, `SettingsView`, `AboutView`.

**Moteur.**
- `actor ConversionService` : `TaskGroup` borné (`maxConcurrent`), émet des événements de progression (`AsyncStream`) vers la queue.
- `struct MP3Encoder` (un par tâche) : décode `AVAudioFile`, rééchantillonne, appelle LAME, vérifie `Task.isCancelled` entre blocs.
- `FlacMetadataReader`, `ID3Writer`, `FileScanner` (parcours récursif), `BookmarkStore`, `OutputNaming` (collisions).
- `CLame` : module C + `module.modulemap` pointant vers l'xcframework.

### 6.1 Extensions album (modèles et services)

Les types existants sont conservés. Correspondances : `FileScanner` devient `LibraryScanner` (même rôle, étendu aux dossiers et aux albums) ; `FlacMetadataReader` expose `TagReader` ; `OutputNaming` est remplacé par `PathBuilder` (qui garde la logique de collisions de F4/F14) ; `ConversionJob` référence une `Track` (`trackID`).

**Modèles (`Sendable`, `Codable` quand persistés).**

```swift
struct Album: Identifiable, Sendable {
    let id: UUID
    var title: String
    var albumArtist: String           // « Various Artists » si compilation
    var artist: String?               // artiste principal si unique
    var year: Int?; var date: String? // date ISO partielle
    var genre: String?
    var isCompilation: Bool
    var totalDiscs: Int
    var tracks: [Track]               // triées (disque, n°)
    var cover: CoverArt?
    var sourceRoot: URL?              // dossier déposé
    var warnings: [AlbumWarning]
}

struct Track: Identifiable, Sendable {
    let id: UUID
    let sourceURL: URL
    var info: AudioInfo               // durée, fréquence, bits, canaux
    var tags: FlacTags                // tags bruts, multi-valeurs
    var title: String; var artist: String
    var number: Int; var totalOnDisc: Int?
    var disc: Int
    var isIncluded: Bool
    var isEdited: Bool                // surcharge utilisateur
}

struct CoverArt: Sendable {
    enum Source: Sendable { case embedded(trackID: UUID), folderFile(URL), user(URL) }
    let source: Source
    let data: Data                    // octets d'origine
    let mime: String                  // image/jpeg | image/png
    let pixelSize: CGSize
    func prepared(maxPixels: Int?) throws -> CoverArt   // F11
}

struct OutputTemplate: Codable, Sendable {
    var album: String         // F12
    var compilation: String
    var single: String
    var discSubfolders: Bool
    func validate() -> [TemplateIssue]
}

enum ID3Version: Sendable { case v23, v24 }

enum TagMapper {                       // pur, sans I/O : testable
    static func parse(vorbis: [(key: String, value: String)]) -> FlacTags
    static func frames(for track: Track, in album: Album,
                       version: ID3Version, cover: CoverArt?) -> [ID3Frame]   // F10
}
```

**Services.**

| Service | Rôle | Isolation |
|---|---|---|
| `LibraryScanner` | Parcours récursif des URL (F8), `AsyncStream<ScanEvent>`, annulable | `actor` |
| `TagReader` | Lecture STREAMINFO, bloc 4 (Vorbis comments) et bloc 6 (PICTURE) sans décoder l'audio ; protégé contre les blocs géants (limite 16 Mio par image) | `struct`, appelé en parallèle borné |
| `AlbumGrouper` | F9 : regroupement, valeurs résolues, avertissements ; incrémental | `struct` pur |
| `CoverResolver` | F11 : choix de la source, décodage `CGImageSource`, redimensionnement (`CGImageDestination`) | `struct` |
| `PathBuilder` | F12/F14 : gabarit, sanitisation, collisions, aperçu | `struct` pur |
| `ID3Writer` | Écrit l'en-tête ID3v2.3/2.4 à partir de `[ID3Frame]` (existant, étendu : TPE2, TPOS, TCMP, TYER/TDRC, TSO*, APIC) | `struct` |
| `AlbumLibrary` | `@Observable @MainActor` : albums, surcharges (F15), état ; alimente `ConversionQueue` | `@MainActor` |

Flux : URL → `LibraryScanner` → `TagReader` → `AlbumGrouper` → `CoverResolver` → (aperçu, surcharges) → `PathBuilder` → `ConversionService` (`MP3Encoder` + `ID3Writer` via `TagMapper`) → écriture `cover.jpg`.

Intégration : `ConversionQueue.add(urls:)` délègue à `AlbumLibrary` quand « Organiser par album » est actif ; `ConversionService` reçoit des jobs avec chemin de sortie déjà résolu par `PathBuilder` (aucun calcul de chemin dans le moteur). Nouveaux fichiers dans le projet : `Model/Album.swift`, `Model/Track.swift`, `Model/CoverArt.swift`, `Model/OutputTemplate.swift`, `Metadata/TagReader.swift`, `Metadata/TagMapper.swift`, `Metadata/CoverResolver.swift`, `Engine/AlbumGrouper.swift`, `Engine/PathBuilder.swift`, `Storage/LibraryScanner.swift`, `UI/AlbumPreviewView.swift`, `UI/AlbumRow.swift`, `UI/TemplateEditor.swift`.

### 6.2 Modèles et services en ligne

Nouveau dossier `Online/`. Tous les types sont `Sendable` ; la logique de scoring et de diff est pure et testable sans réseau.

```swift
protocol OnlineMetadataProvider: Sendable {              // MusicBrainz en v1 ; AcoustID possible en v2
    var name: String { get }
    func searchReleases(_ query: ReleaseQuery) async throws -> [ReleaseSummary]
    func release(mbid: String) async throws -> ReleaseDetail
}

protocol CoverArtProvider: Sendable {                    // CoverArtArchiveClient en v1
    func frontCover(releaseMBID: String, releaseGroupMBID: String?,
                    size: CoverSize) async throws -> CoverArt?   // nil = pas de pochette (404 en cascade)
}

enum CoverSize: Sendable { case thumb250, px500, px1200, original }

struct ReleaseQuery: Sendable {
    var artist: String; var album: String
    var trackCount: Int?; var year: Int?
    var knownMBID: String?                               // MUSICBRAINZ_ALBUMID majoritaire
}

struct ReleaseSummary: Identifiable, Sendable {
    let id: String                                       // MBID de la release
    var title: String; var artistCredit: String
    var date: String?; var country: String?; var status: String?
    var trackCount: Int?; var luceneScore: Int
    var releaseGroupID: String?
}

struct ReleaseDetail: Sendable {
    var summary: ReleaseSummary
    var media: [Medium]                                  // position, tracks
    var labels: [String]; var genres: [String]
    struct Medium: Sendable { var position: Int; var tracks: [RemoteTrack] }
    struct RemoteTrack: Sendable {
        var number: Int; var title: String; var lengthMs: Int?
        var artistCredit: String
        var recordingID: String; var trackID: String
    }
}

struct MatchScorer {                                     // pur : F18
    struct Config: Sendable { var autoSelectMin = 80; var autoSelectGap = 15; var weakBelow = 40 }
    struct Result: Sendable { var total: Int; var breakdown: [Criterion: Double]; var penalties: [String] }
    func score(local: Album, candidate: ReleaseDetail) -> Result
    func rank(local: Album, candidates: [ReleaseDetail]) -> (ranked: [ScoredCandidate], autoSelected: ScoredCandidate?)
}

struct MetadataDiff: Sendable {                          // F19
    struct Change: Identifiable, Sendable {
        let id: Field                                    // .cover, .albumTitle, .year, .genre, .trackTitle(UUID), .mbids…
        var old: String?; var new: String?
        var isOverwrite: Bool; var isSelected: Bool
    }
    var changes: [Change]
    static func make(local: Album, candidate: ScoredCandidate, cover: CoverArt?) -> MetadataDiff
    func overrides() -> (album: AlbumOverride, tracks: [UUID: TrackOverride])   // uniquement les lignes cochées
}
```

**Services.**

| Service | Rôle | Isolation |
|---|---|---|
| `MusicBrainzClient` | `OnlineMetadataProvider` : requêtes WS/2, échappement Lucene, décodage JSON, relances dégradées (F17) | `actor` (passe par le limiteur) |
| `CoverArtArchiveClient` | `CoverArtProvider` : tailles, cascade release / groupe / index, redirections filtrées (F20) | `actor` |
| `RequestLimiter` | File sérielle, 1,1 s entre départs MusicBrainz, backoff 503/429, `Retry-After` ; horloge injectable (F22, F23) | `actor` |
| `OnlineMetadataCache` | Cache disque (F21), TTL, éviction, cache négatif ; horloge injectable | `actor` |
| `OnlineMetadataService` | Orchestration : cache puis réseau, recherche, 3 lookups, scoring, événements `AsyncStream<MatchEvent>` ; annulation coopérative | `actor` |
| `NetworkMonitor` | `NWPathMonitor` exposé en `@Observable` (F24) | `@MainActor` |
| `OnlineSettings` | `@AppStorage` : activé, consentement, recherche automatique, options pochette | `@MainActor` |

- Tous les clients reçoivent une `URLSession` par injection ; la production utilise une configuration éphémère (pas de cookies, F26) avec les timeouts de F23. Les tests injectent une session dont `protocolClasses = [StubURLProtocol.self]` (§11.2).
- Intégration : `OnlineMetadataSheet` appelle `OnlineMetadataService` ; l'application passe par `AlbumLibrary` (surcharges F15). `AlbumOverride` gagne `coverData`, `genre`, `year`, `mbids` ; `TrackOverride` gagne `recordingMBID`, `trackMBID`. `CoverArt.Source` gagne `.online(releaseMBID: String)`. `ID3Frame` gagne `.txxx(description:value:)` et `.ufid(owner:identifier:)`, écrits par `ID3Writer` (v2.3 et v2.4) via `TagMapper.frames`.
- La conversion (`ConversionService`) ne contient aucun appel réseau : elle ne lit que les surcharges déjà résolues.
- Nouveaux fichiers : `Online/OnlineMetadataProvider.swift`, `Online/MusicBrainzClient.swift`, `Online/CoverArtArchiveClient.swift`, `Online/RequestLimiter.swift`, `Online/OnlineMetadataCache.swift`, `Online/OnlineMetadataService.swift`, `Online/MatchScorer.swift`, `Online/MetadataDiff.swift`, `Online/NetworkMonitor.swift`, `UI/OnlineMetadataSheet.swift`, `UI/OnlineSettingsView.swift`, `ToMP3Tests/Online/`.

**Structure du projet Xcode.**

```
ToMP3/
├─ ToMP3.xcodeproj
├─ App/            ToMP3App.swift, Commands.swift, ToMP3.entitlements
├─ UI/             ContentView, DropZoneView, JobRow, QualityPicker, Settings, About
├─ Model/          ConversionJob, QualityPreset, EncodingOptions, ConversionQueue
├─ Engine/         ConversionService, MP3Encoder, Resampler, OutputNaming
├─ Metadata/       FlacMetadataReader, ID3Writer
├─ Storage/        BookmarkStore, FileScanner
├─ Vendor/CLame/   module.modulemap, libmp3lame.xcframework (généré)
├─ Scripts/        build-lame.sh
├─ Resources/      Assets, Localizable.xcstrings (fr, en), LICENSES/
├─ ToMP3Tests/     + Fixtures/
└─ mockups/ SPECS.md
```

## 7. Encodage, licence, distribution

- **Décision.** LAME 3.100 en bibliothèque dynamique embarquée (`Contents/Frameworks`, `install_name @rpath`) ; décodage FLAC par AVFoundation. ffmpeg écarté (poids, risque GPL, sous-processus en sandbox).
- **Encodeur MP3.** Core Audio / AVFoundation décodent le MP3 et le FLAC mais n'offrent aucun encodeur MP3 (`AVAudioFile`, `AVAudioConverter`, `afconvert`) : LAME est donc nécessaire. À reconfirmer au jour 1 sur la version de macOS ciblée.
- **Build.** `build-lame.sh` : compile `arm64` et `x86_64` (`--disable-nasm` si besoin, `--host` adapté), `lipo`, puis `xcodebuild -create-xcframework`.
- **Licence.** Code de l'app : MIT. LAME : LGPL 2.1, respectée par lien dynamique remplaçable (en v1.3 le lien est statique, usage personnel : à revoir avant toute distribution de binaire), mention dans « À propos », texte de licence embarqué, lien et offre de sources. Brevets MP3 expirés (2017).
- **Signature et notarisation.** Developer ID, Hardened Runtime, signature de la dylib avant l'app (même Team ID), `notarytool` puis `stapler`, DMG. Vérification : `codesign --verify --deep --strict`, `spctl -a -vv`.
- **Sandbox, entitlements.** `com.apple.security.app-sandbox`, `com.apple.security.files.user-selected.read-write`, `com.apple.security.files.bookmarks.app-scope`. `com.apple.security.network.client` (client sortant seulement, uniquement pour les métadonnées en ligne, §7.2) ; pas de `network.server`. Aucun sous-processus (`fpcalc` exclu en v1, F27).
- **Mac App Store.** Possible après v1.0 (même sandbox).

### 7.1 Sandbox et dossiers (albums)

- **Accès au dossier déposé.** Un dossier obtenu par drop ou `NSOpenPanel` donne un accès en lecture à tout son contenu, récursivement, pour la durée de l'accès sécurisé. À l'import : `startAccessingSecurityScopedResource()` sur chaque racine, conservé pendant toute la vie de la file (compteur de références dans `ScopeAccess`), `stop…` à « Nouvelle conversion » ou à la fermeture. Aucun entitlement supplémentaire (`files.user-selected.read-write` suffit ; pas de `files.all`).
- **Lecture récursive.** `FileManager.enumerator(at:includingPropertiesForKeys:options:)` avec `.skipsHiddenFiles` et `.skipsPackageDescendants`, hors du thread principal ; les liens symboliques ne sortent pas de la racine autorisée (sinon ignorés) ; échec de lecture d'un sous-dossier : avertissement, le scan continue.
- **Pochette de dossier.** Pour un dossier déposé, les images voisines sont lisibles. Pour des fichiers déposés isolément, le dossier parent n'est pas autorisé : `cover.jpg` ne peut pas être lu. L'app propose alors une fois « Autoriser le dossier… » (`NSOpenPanel` pré-positionné sur le parent, avertissement `sidecarAccess`) ; l'autorisation est stockée en bookmark.
- **Bookmarks.** `BookmarkStore` mémorise en security-scoped bookmark : le dossier de sortie (F3), les dossiers parents autorisés, et les racines importées de la session pour « Réessayer les erreurs » ; un bookmark `isStale` est renouvelé ou redemandé. Aucun bookmark de source n'est conservé après « Nouvelle conversion ».
- **Écriture.** `Artiste/Album (Année)/` est créé sous le dossier de sortie (`createDirectory(withIntermediateDirectories:)`) ; `cover.jpg` et MP3 via `.part` puis renommage atomique ; un dossier d'album créé par une conversion annulée et resté vide est supprimé.
- **Volumes.** Volumes réseau et externes pris en charge ; un volume démonté en cours de scan ou d'écriture produit l'erreur F7 correspondante.

### 7.2 Réseau (métadonnées en ligne)

- **Entitlement.** `com.apple.security.network.client` est obligatoire sous App Sandbox (sans lui, toute requête échoue). Aucun autre entitlement réseau.
- **ATS.** Tout est en HTTPS (`musicbrainz.org`, `coverartarchive.org`, `archive.org` et son CDN) : aucune exception ATS ; `NSAllowsArbitraryLoads` est interdit. Une redirection vers `http://` ou vers un hôte hors liste est refusée (F20).
- **Session.** `URLSessionConfiguration.ephemeral`, cookies désactivés, pas de cache URL implicite (le cache est celui de F21), User-Agent explicite (F22).
- **Désactivation.** Fonction coupée = aucune `URLSession` créée ni requête émise ; la v1.0/1.1 reste utilisable sans réseau.
- **Écritures.** Le cache vit dans `Caches` du conteneur : aucune autorisation de fichier supplémentaire.
- **Distribution.** Le chemin Mac App Store reste compatible (client réseau autorisé) ; les mentions de licence (LAME) sont inchangées ; attributions MusicBrainz et CAA dans « À propos ».

## 8. Accessibilité

- **VoiceOver.** Chaque ligne est un élément unique : « Titre, Artiste, durée, état ». Progression via `accessibilityValue` (« 45 pour cent »). Zone de dépôt : label « Zone de dépôt de fichiers FLAC » + action « Choisir des fichiers ». Fin de lot annoncée (`AccessibilityNotification.Announcement`).
- **Slider.** `accessibilityValue` « V2, environ 190 kilobits par seconde ». Ajustable au clavier et par actions.
- **Clavier.** Tout faisable sans souris ; ordre de focus logique ; Tab entre zones, flèches dans la liste.
- **Dynamic Type et texte.** Polices système sémantiques (`.body`, `.caption`), pas de tailles fixes ; mise en page tolérante à l'agrandissement ; troncature au milieu des noms de fichiers.
- **Visuel.** Contraste AA clair/sombre, respect de « Réduire les animations » et « Augmenter le contraste », état jamais indiqué par la couleur seule (icône + texte).

## 9. Raccourcis et menus

| Action | Raccourci | Menu |
|---|---|---|
| Ajouter des fichiers… | ⌘O | Fichier |
| Choisir le dossier de sortie… | ⇧⌘O | Fichier |
| Convertir | ⌘↩ | Conversion |
| Annuler la conversion | ⌘. | Conversion |
| Réessayer les erreurs | ⌥⌘R | Conversion |
| Retirer la sélection | ⌫ | Édition |
| Tout sélectionner | ⌘A | Édition |
| Tout vider | ⌥⌘⌫ | Édition |
| Afficher dans le Finder | ⇧⌘R | Conversion |
| Preset Standard / Haute / Maximale | ⌘1 / ⌘2 / ⌘3 | Qualité |
| Personnalisé | ⌘4 | Qualité |
| Aperçu de l'album sélectionné | ⌘I | Édition |
| Rechercher les métadonnées en ligne… | ⇧⌘M | Édition |
| Renuméroter les pistes (aperçu) | ⌥⌘N | Édition |
| Réglages | ⌘, | ToMP3 |
| Fermer / Quitter | ⌘W / ⌘Q | — |

Quitter pendant une conversion : confirmation, puis nettoyage des `.part`.

## 10. Critères d'acceptation

- A1. Déposer 3 FLAC et un dossier de 20 FLAC imbriqués : 23 lignes ; un `.txt` est ignoré avec message.
- A2. Preset Haute : MP3 en VBR, en-tête Xing présent, débit moyen mesuré entre 170 et 210 kb/s sur musique pop.
- A3. CBR 320 : débit mesuré = 320 kb/s partout.
- A4. Durée du MP3 = durée FLAC ± 26 ms (fixtures mono, 44,1/16, 96/24, 192/24).
- A5. Tags TIT2/TPE1/TALB/TRCK/TYER et pochette présents et lus correctement dans Musique et `ffprobe`.
- A6. Source 96 kHz en Auto : sortie 48 kHz ; 88,2 kHz : 44,1 kHz ; mono : reste mono.
- A7. Annulation à 50 % : aucun `.part` résiduel, délai d'arrêt < 1 s, fichiers déjà finis conservés.
- A8. FLAC tronqué dans un lot de 5 : 4 réussis, 1 en erreur avec message, pas de MP3 partiel.
- A9. Collision : « Numéroter » crée `Titre 2.mp3` ; « Remplacer » écrase ; « Ignorer » ne touche à rien.
- A10. Après relance, le dossier de sortie est restitué sans nouvelle demande ; un bookmark invalidé déclenche la redemande.
- A11. Sur 8 cœurs, 10 FLAC de 4 min convertis en moins de 20 s (Apple Silicon, Haute) ; interface fluide pendant l'opération.
- A12. Toutes les actions sont faisables au clavier et annoncées par VoiceOver.
- A13. `codesign --verify --deep --strict` et `spctl` valides ; notarisation acceptée ; app universelle (arm64 + x86_64).

Albums (v1.1) :
- A14. Dossier d'un album de 12 pistes avec pochette embarquée (JPEG 600×600) : 1 album détecté, 12 MP3 dans `Artiste/Album (2019)/`, nommés `01 - Titre.mp3` à `12 - Titre.mp3` ; chacun porte TALB, TPE1, TPE2, TIT2, TYER = 2019, TCON, un APIC de type 3 non vide, et TRCK = « 1/12 » à « 12/12 » ; un `cover.jpg` est présent dans le dossier d'album.
- A15. Dossier avec sous-dossiers `CD1` et `CD2` (10 pistes chacun, mêmes ALBUM/ALBUMARTIST) : 1 seul album, 20 MP3 dans un même dossier, nommés `1-01 - …` à `1-10 - …` et `2-01 - …` à `2-10 - …` ; TPOS = « 1/2 » et « 2/2 » ; TRCK = « n/10 » ; un seul `cover.jpg`.
- A16. Dossier contenant 3 albums dans 3 sous-dossiers (et un dossier mal rangé mélangeant 2 pistes d'un autre album) : 3 ou 4 albums détectés selon les tags, aucune piste dans le mauvais album, chaque pochette appariée à son album.
- A17. Compilation (COMPILATION=1, 6 artistes différents, pas d'ALBUMARTIST) : dossier `Various Artists/Album (Année)/`, TPE2 = « Various Artists », TCMP = « 1 », TPE1 propre à chaque piste, noms `NN - Artiste - Titre.mp3`. Même résultat sans COMPILATION=1 mais avec ≥ 3 artistes (F9.5).
- A18. Pochette : (a) embarquée seule → APIC présent ; (b) embarquée + `folder.jpg` → l'embarquée est utilisée ; (c) rien d'embarqué + `folder.jpg` (puis `front.png`, puis `Cover.JPG`) → image du dossier, ordre de priorité F11 respecté ; (d) aucune → avertissement « Pochette absente », 0 APIC, conversion réussie, pas de `cover.jpg`.
- A19. Pochette 3000×3000 : APIC en JPEG de ≤ 1000 px sur le plus grand côté, proportions conservées, ≤ 2 Mo ; réglage « Originale » : octets de l'APIC identiques à la source ; une pochette 600×600 n'est jamais agrandie ni réencodée.
- A20. Caractères spéciaux : titre `AC/DC: Back In Black?` → fichier `01 - AC-DC - Back In Black.mp3` ; album `Who's "Next"` → dossier `Who's 'Next' (1971)` ; aucun caractère `/ \ : * ? " < > |` dans un nom créé ; nom jamais vide ni commençant par un point ; nom de 400 caractères coupé à ≤ 255 octets avec `.mp3` conservé.
- A21. Tags Unicode (`Björk`, `東京事変`, `Бабкин`, émoji, accents composés et décomposés) : relus à l'identique (NFC) par un second parseur et par `ffprobe` ; noms de fichiers valides ; aucun caractère corrompu ; ID3v2.3 en UTF-16 et ID3v2.4 en UTF-8.
- A22. Collisions : deux dossiers du même album (même artiste/titre/année, pistes en conflit) → deux dossiers `Album (2019)` et `Album (2019) (2)`, 0 écrasement ; deux pistes de même numéro et titre dans un disque → `01 - Intro.mp3` et `01 - Intro 2.mp3` ; ré-exécution avec « Ignorer » : 0 fichier écrit, `cover.jpg` intact ; avec « Remplacer » : fichiers réécrits.
- A23. Tags manquants : dossier `Mon Album` sans aucun tag → 1 album nommé `Mon Album`, avertissement « Tags manquants », titres tirés des noms de fichiers (`03 Intro.flac` → piste 3, titre « Intro »), artiste « Artiste inconnu », conversion réussie.
- A24. Pistes manquantes : pistes 1, 2, 4, 5 avec TRACKTOTAL = 6 → avertissement « Pistes manquantes : 3, 6 » ; TRCK des fichiers = « 1/6 », « 2/6 », « 4/6 », « 5/6 » ; conversion non bloquée.
- A25. Albums incohérents : `Abbey Road` et `abbey road ` (casse, espace) → un seul album ; années 1969 (10 pistes) et 1970 (1 piste) → avertissement `inconsistentAlbum`, année 1969 utilisée pour toutes les pistes.
- A26. Édition dans l'aperçu : titre et numéro d'une piste modifiés → nom de fichier, TIT2 et TRCK du MP3 en tiennent compte ; l'empreinte SHA-256 des FLAC sources est inchangée ; « Rétablir » restaure les valeurs d'origine.
- A27. Gabarit `{artist} - {album}/{track:02} {title}` → chemins conformes ; gabarit avec token inconnu `{foo}` → message d'erreur, Convertir désactivé ; `[ ({year})]` disparaît pour un album sans année.
- A28. Dossier de 500 FLAC sur 3 niveaux : scan et regroupement < 5 s (SSD, hors lecture des images), interface fluide (aucun gel > 100 ms), annulation du scan < 1 s ; boucle de liens symboliques : fin du scan sans blocage ; fichiers `._*` et `.DS_Store` ignorés.
- A29. Sélection mixte (1 dossier d'album + 3 FLAC isolés dont 2 appartiennent à cet album par leurs tags) : 2 pistes rejoignent l'album du dossier, la troisième forme un autre album ou « Pistes isolées » ; un second ajout du même dossier ne crée aucun doublon.
- A30. Sandbox : un dossier déposé est lu sans demande d'autorisation supplémentaire, `cover.jpg` voisin inclus ; pour des fichiers déposés seuls, `cover.jpg` voisin non lu jusqu'à « Autoriser le dossier… » ; après relance, l'autorisation du dossier de sortie est restituée (A10).
- A31. Version ID3 : en v2.3, TYER présent et TDRC absent ; en v2.4, TDRC (ex. « 2019-05-17 ») présent et TYER absent, textes en UTF-8 ; dans les deux cas Musique et `ffprobe` affichent album, artiste de l'album, n° de piste et de disque, et pochette.

Métadonnées en ligne (v1.2). Toutes ces vérifications utilisent des mocks `URLProtocol` (§11.2) : aucun accès réseau réel en CI.
- A32. Fonction désactivée dans Réglages (F25) : boutons et menu de recherche absents ou grisés ; avec un album sans pochette importé, le compteur du `StubURLProtocol` reste à 0 requête, y compris en recherche automatique.
- A33. Premier usage : la feuille de consentement s'affiche avant toute requête ; « Pas maintenant » : 0 requête ; « Autoriser » : la recherche démarre et le consentement est restitué après relance ; « Révoquer » le redemande.
- A34. Requête de recherche : l'URL, les paramètres (`query` avec `artist:"…" AND release:"…" AND tracks:N`, `fmt=json`, `limit=5`) et l'échappement Lucène de `AC/DC: Back (In) Black?` sont exactement ceux attendus ; chaque requête porte le User-Agent `ToMP3/<version> (<contact>)` (jamais `CFNetwork`) et `Accept: application/json`.
- A35. Fixture « OK Computer » (12 pistes, durées conformes) : candidat 1 avec score ≥ 80 et ≥ 15 points d'avance sur le 2e (édition à 14 pistes) → auto-sélectionné mais non appliqué ; deux releases quasi identiques (écart < 15) → liste sans présélection.
- A36. `MatchScorer` (tests unitaires par critère) : nombre de pistes exact 30, écart de 1 = 10, sinon 0 ; durées `|Δ| ≤ 2 s` plein, `≤ 5 s` demi, au-delà 0 ; durée MB nulle ignorée sans fausser la moyenne ; compilation non concordante −10 ; « Deluxe » −5 ; score jamais < 0 ni > 100.
- A37. Application sélective : seules les cases cochées produisent des surcharges ; titres décochés → TIT2 inchangés ; année et pochette cochées → TYER (ou TDRC) et APIC mis à jour ; l'empreinte SHA-256 des FLAC est inchangée ; « Rétablir » restaure l'état d'avant ; une valeur éditée à la main n'est pas écrasée sauf case cochée.
- A38. Identifiants : les MP3 portent TXXX `MusicBrainz Album Id`, `MusicBrainz Release Group Id`, `MusicBrainz Artist Id`, `MusicBrainz Album Artist Id`, `MusicBrainz Release Track Id` et un UFID `http://musicbrainz.org` = MBID de l'enregistrement, relus à l'identique par un second parseur et par `ffprobe` (v2.3 et v2.4) ; case « identifiants » décochée : aucune de ces frames.
- A39. Pochette en ligne : `front-1200` demandée par défaut (`front-500` pour 600 px, `front` pour Originale) ; 404 sur la release → requête sur `release-group/{rgid}/front` → 404 → index JSON ; sans image : message « Pas de pochette en ligne », aucune erreur, conversion intacte ; avec image : APIC ≤ 1000 px et ≤ 2 Mo (F11).
- A40. Rate limiting (horloge simulée) : 5 requêtes MusicBrainz enchaînées partent avec ≥ 1,1 s d'écart ; 3 albums recherchés en parallèle ne produisent jamais 2 requêtes MusicBrainz simultanées ; CAA ≤ 2 simultanées.
- A41. 503 avec `Retry-After: 3` : une seule nouvelle tentative, pas avant 3 s ; second 503 : message « Service MusicBrainz temporairement indisponible… », aucune 3e requête, pause de 60 s de la source ; 429 identique ; sans `Retry-After` : backoff 2 s.
- A42. `URLError.timedOut`, `.notConnectedToInternet` et `.networkConnectionLost` : message non bloquant, aucun crash, bouton « Convertir » toujours actif ; `NWPathMonitor` simulé « insatisfait » : boutons de recherche désactivés avec le texte de F24, recherche automatique suspendue puis reprise au retour du réseau.
- A43. Cache : deuxième recherche identique → 0 requête ; entrée de 29 jours servie, de 31 jours refaite (horloge simulée) ; 404 CAA mis en cache négatif 24 h ; fichier de cache corrompu ignoré et refait ; « Vider le cache » vide le dossier ; taille ≤ 200 Mo.
- A44. Annulation : fermer la feuille pendant une recherche annule la `Task` (le stub reçoit `stopLoading`), aucune surcharge n'est écrite, aucune requête ultérieure ; recherche automatique : désactiver la fonction pendant l'exécution annule les requêtes en cours.
- A45. Indépendance : avec le stub renvoyant une erreur réseau pour toute requête, la conversion d'un album produit des MP3 octet pour octet identiques (hors horodatage éventuel) à ceux obtenus fonction désactivée.
- A46. Redirections : 307 CAA → archive.org → CDN suivie ; redirection vers `http://` ou vers un hôte hors liste refusée avec erreur propre.
- A47. Confidentialité : l'inspection de toutes les requêtes du stub montre uniquement les hôtes `musicbrainz.org`, `coverartarchive.org` et `archive.org` ; aucun chemin ni nom de fichier, aucun octet audio, aucun cookie ; seules des chaînes artiste, album, nombre de pistes, année et des MBID.
- A48. Configuration : `codesign -d --entitlements -` contient `com.apple.security.network.client` et pas `network.server` ; `Info.plist` sans `NSAllowsArbitraryLoads` ; le paquet ne contient aucun `fpcalc` ni `Helpers/` (v1).
- A49. Zéro résultat (fixture vide) : relances dégradées (sans `tracks`, puis sans artiste) : exactement 3 recherches puis état « Aucune correspondance » ; l'utilisateur modifie l'album et relance avec succès.
- A50. Appariement : candidat avec un nombre de pistes différent → titres décochés par défaut et avertissement ; pistes appariées par (disque, n°) pour un album 2 disques ; `MUSICBRAINZ_ALBUMID` présent dans les FLAC → lookup direct sans recherche (1 requête).
- A51. Déclenchement automatique : option activée, import d'un album avec `noCover` → 1 recherche en arrière-plan, pastille « Correspondance trouvée », aucune application sans clic ; album sans avertissement : 0 requête ; 3 albums incomplets : traités l'un après l'autre.
- A52. UI (XCUITest, stub injecté par argument de lancement) : états de la feuille §5.6 (hors ligne, recherche, en attente, auto-sélection, choix, aucune correspondance, différences, erreur) ; navigation clavier ; libellés VoiceOver ; instantanés clair/sombre.

## 11. Plan de tests

- **Unitaires (XCTest).** `QualityPreset` → paramètres LAME ; estimation de taille ; `OutputNaming` (collisions) ; `FlacMetadataReader` (blocs, UTF-8, champs multiples, absence de tags) ; `ID3Writer` (synchsafe, UTF-16, APIC) ; mapping de fréquence ; `FileScanner`.
- **Intégration.** Fixtures FLAC : mono, stéréo 16/44,1, 24/96, 24/192, avec/sans pochette (petite et 5 Mo), tags Unicode, tronqué, corrompu, faux `.flac`. Vérifications : durée ±26 ms, débit, tags relus par un second parseur, décodage du MP3 par AVFoundation.
- **Concurrence.** Lot de 50 fichiers, annulation à des moments aléatoires, absence de fuite de `.part` et de `lame_t` (Instruments, TSan).
- **UI (XCUITest).** Drop, picker, changement de preset, conversion, annulation, états des 4 écrans ; tests d'instantanés clair/sombre.
- **Manuel.** VoiceOver, Dynamic Type, Musique/iTunes, voiture/lecteur ancien, Mac Intel (Rosetta ou machine réelle), sandbox avec dossier externe et volume réseau.
- **Distribution.** Script CI : build, signature, notarisation, `spctl`, contrôle LGPL (présence mentions et dylib remplaçable).

### 11.1 Albums : unitaires, fixtures, intégration

- **Unitaires.** `TagMapper` (table F10, ligne par ligne : `3`, `03`, `3/12`, DISCNUMBER `1/2`, dates `2019`, `2019-05`, `2019-05-17`, `0000`, valeurs multiples, clés en casse mixte) ; `AlbumGrouper` (casse/espaces, suffixes `(Disc 2)`, fusion de dossiers, conflit de pistes, seuil compilation, votes majoritaires) ; `PathBuilder` (tokens, groupes `[...]`, sanitisation, longueur, noms réservés, collisions, gabarit invalide) ; `CoverResolver` (priorités, types PICTURE, redimensionnement, PNG transparent, image corrompue) ; `TagReader` (blocs PICTURE > 5 Mo, PICTURE avant Vorbis, absence de Vorbis) ; `LibraryScanner` (récursivité, cachés, `._*`, liens, boucles) ; `ID3Writer` (v2.3/v2.4, TPE2/TPOS/TCMP/APIC, synchsafe, padding).
- **Fixtures** (`ToMP3Tests/Fixtures/`, FLAC de 1 à 5 s, générés par script `make-fixtures.sh` avec `flac` et `metaflac`, jamais de musique protégée) :

| Fixture | Contenu | Critères |
|---|---|---|
| `album12_embedded/` | 12 pistes, PICTURE JPEG 600×600, tags complets, 2019 | A14, A19 |
| `album_2cd/` | `CD1/` et `CD2/` (10 + 10), DISCTOTAL=2 | A15 |
| `album_2cd_notags_disc/` | Mêmes dossiers mais sans DISCNUMBER | A15 (déduction depuis dossiers) |
| `compilation_flag/` | 6 artistes, COMPILATION=1 | A17 |
| `compilation_noflag/` | 6 artistes, aucun ALBUMARTIST | A17 |
| `album_nocover/` | Aucune image | A18d |
| `album_foldercover/` | `folder.jpg`, `front.png`, `Cover.JPG` à tester successivement | A18c |
| `album_bigcover/` | PICTURE PNG 4000×4000 (≈ 8 Mo) | A19 |
| `album_special_chars/` | `AC/DC: Back In Black?`, guillemets, point final, nom de 400 car., `CON` | A20 |
| `album_unicode/` | Björk, 東京事変, Бабкин, émoji, NFC et NFD | A21 |
| `album_partial/` | Pistes 1, 2, 4, 5, TRACKTOTAL=6 | A24 |
| `album_inconsistent/` | Casse variable, année divergente, ALBUMARTIST divergent | A25 |
| `album_notags/` | Noms `03 Intro.flac`, aucun tag | A23 |
| `album_duplicate_editions/` | Deux dossiers du même album, pistes en conflit | A22 |
| `mixed_library/` | 3 albums + 1 dossier mal rangé + 3 fichiers isolés + `._x.flac` + `.DS_Store` | A16, A29 |
| `deep_500/` | 500 FLAC sur 3 niveaux, boucle de lien symbolique | A28 |

- **Intégration.** Pipeline complet sur chaque fixture : MP3 relus par un second parseur (frames, valeurs, APIC), `ffprobe` (format, durée ±26 ms), arborescence de sortie comparée à un fichier de référence (`expected-tree.txt`) ; hash des FLAC sources avant/après.
- **UI (XCUITest).** Drop d'un dossier, mixte, ouverture de l'aperçu, édition d'un titre, bandeau d'avertissements, gabarit invalide, instantanés clair/sombre de l'écran 5.
- **Manuel.** Import dans Musique (album groupé, pochette, compilation, disques) ; lecteur de voiture avec ID3v2.3 ; volume réseau ; dossier de 5 000 pistes.

### 11.2 Métadonnées en ligne : mocks et fixtures

- **Mock réseau.** `StubURLProtocol` (sous-classe de `URLProtocol`) enregistrée dans `URLSessionConfiguration.protocolClasses` de la session injectée. Une table `[URLMatcher: StubResponse]` renvoie statut, en-têtes (`Retry-After`, `Location`) et corps depuis les fixtures, ou une `URLError` (`.timedOut`, `.notConnectedToInternet`) ; elle compte et journalise chaque requête (URL, méthode, en-têtes, instant). Aucun test de CI ne touche le vrai réseau.
- **Horloge et connectivité injectables.** `RequestLimiter` et `OnlineMetadataCache` reçoivent une `Clock` contrôlable (avance instantanée) ; `NetworkMonitor` est un protocole à implémentation simulée.
- **Tests.** Unitaires : `MatchScorer` (A36), `MusicBrainzClient` (A34, A49, A50), `CoverArtArchiveClient` (A39, A46), `RequestLimiter` (A40, A41), `OnlineMetadataCache` (A43), `MetadataDiff` (A37, A50), échappement Lucène, `TagMapper` pour TXXX et UFID (A38), `ID3Writer` v2.3/v2.4. Intégration : pipeline FLAC → recherche stub → application → conversion → relecture par second parseur et `ffprobe` (A37, A38, A45). UI : A52. Test réseau réel optionnel et hors CI (`ONLINE_LIVE_TESTS=1`, 1 requête, User-Agent réel) pour valider les points à retester.
- **Points non vérifiés en direct, à retester en M3c.** Sémantique exacte des champs Lucène `tracks` / `tracksmedium` ; valeur par défaut et plafond de `limit` ; format des durées nulles ; présence des genres (`inc=genres`) ; comportement 503 et `Retry-After` ; politique de User-Agent ; chaîne de redirection CAA et tailles `front-250/500/1200` ; limites d'iTunes (v2).
- **Fixtures** (`ToMP3Tests/Fixtures/online/`). Les JSON respectent le schéma MusicBrainz mais sont fabriqués (valeurs fictives, durées de 1 à 5 s alignées sur les FLAC de `make-fixtures.sh`) ; aucune réponse réelle n'est copiée au-delà de ce qu'autorise CC0 ; pochettes synthétiques générées par script.

| Fixture | Contenu | Critères |
|---|---|---|
| `album12_online/` (FLAC) | 12 pistes, tags minimaux, sans pochette, durées alignées sur `mb_release_12.json` | A35, A37, A38, A39 |
| `mb_search_12.json` | Recherche : release à 12 pistes (score Lucène 100) et édition à 14 pistes (score 95) | A34, A35 |
| `mb_release_12.json` | Lookup : `media[].tracks[]` avec `position`, `title`, `length`, `artist-credit`, MBID enregistrements et pistes, `release-group` | A35, A38, A50 |
| `mb_release_14_deluxe.json` | Même album, 14 pistes, titre « (Deluxe Edition) » | A35, A36 |
| `mb_search_ambiguous.json`, `mb_release_ambiguous_a/b.json` | Deux releases presque identiques (scores à moins de 15 points) | A35 |
| `mb_release_null_lengths.json` | Pistes avec `length: null` | A36 |
| `mb_release_2cd.json` + `album_2cd_online/` | 2 disques, appariement (disque, n°) | A50 |
| `mb_search_empty.json` | `{"releases": [], "count": 0}` | A49 |
| `mb_search_unicode.json` | Björk, 東京事変, Бабкин | A34 |
| `mb_503_retryafter.http`, `mb_429.http` | Statut, `Retry-After: 3` | A41 |
| `caa_front_250/500/1200.jpg`, `caa_front.png` | JPEG et PNG synthétiques (carrés, tailles dédiées) | A39 |
| `caa_index.json` | `images[]` avec `front: true` et `types` | A39 |
| `caa_307_redirect.http`, `caa_redirect_http.http`, `caa_redirect_foreign.http` | Chaîne valide et deux redirections refusées | A46 |
| `cache_corrupt.bin` | Entrée de cache illisible | A43 |

## 12. Jalons

| Jalon | Contenu | Sortie |
|---|---|---|
| M0 Prototype (2-3 j) | Vérif afconvert ; `build-lame.sh` ; CLI de test FLAC → MP3 en Swift | MP3 lisible, durée correcte |
| M1 MVP (1 sem.) | Fenêtre, drop + picker (fichiers et dossiers, scan récursif simple), preset Haute, conversion séquentielle, sortie dans un dossier choisi (bookmark) | Conversion de bout en bout |
| M2 Qualité et lot (1 sem.) | 4 presets, Personnalisé VBR/CBR, taille estimée, parallélisme, progression, annulation, collisions, erreurs | Écrans 2-4 complets |
| M3 Métadonnées (1 sem.) | Parseur FLAC (`TagReader`, `TagMapper`), ID3v2.3 et v2.4, pochette, ReplayGain, fréquence et canaux | A4-A6, A21, A31 validés |
| M3b Albums (2 sem.) | `LibraryScanner`, `AlbumGrouper`, `CoverResolver`, `PathBuilder`, multi-disques, compilations, collisions d'albums, `cover.jpg`, fixtures album, sandbox dossiers (§7.1) | A14-A20, A22-A25, A28-A30 validés |
| M3c Métadonnées en ligne (1,5 sem.) | `RequestLimiter`, `OnlineMetadataCache`, `MusicBrainzClient`, `CoverArtArchiveClient`, `MatchScorer`, `MetadataDiff`, `OnlineMetadataService`, entitlement `network.client` et ATS (§7.2), `StubURLProtocol` et fixtures `online/` (§11.2), feuille « Métadonnées en ligne » (§5.6), section Réglages (F25), consentement (F26), retest des points non vérifiés. Prérequis : M3 (TXXX/UFID dans `ID3Writer`) et M3b (`AlbumLibrary`, surcharges F15) | A32-A51 validés |
| M4 Finition (1,5 sem.) | Écran Aperçu album (§5.5) et édition, éditeur de gabarit, Réglages, menus, raccourcis, accessibilité, localisation fr/en, icône, À propos (attributions MusicBrainz et CAA) | A12, A26, A27, A52 validés |
| M5 v1.0 | Tests complets, signature, notarisation, DMG, mention LGPL et sources | A1-A52 validés |
| Après v1.0 | Mac App Store, autres formats, CUE sheet, AcoustID/Chromaprint (F27), repli pochette iTunes | — |

## 13. Questions ouvertes

1. **Presets.** Les mockups utilisent Standard = V4, Haute = V2, Maximale = V0 ; la recherche proposait Compact = V5, Standard = V2, Haute = V0, Maximale = CBR 320. Les mockups font foi dans ce document : confirmer, ou ajouter un preset CBR 320 ?
2. Version ID3 par défaut : v2.3 (compatibilité) ou v2.4 (UTF-8) ? Proposition retenue provisoirement : v2.3 par défaut (voitures, lecteurs anciens), v2.4 en option dans Réglages (F10) ; à confirmer.
3. Comportement par défaut de « Même dossier » : acceptable de demander l'autorisation du dossier parent à la première utilisation ?
4. Faut-il un préréglage de sortie « sous-dossier MP3 » à côté des sources ?
5. Mac App Store visé, ou Developer ID seul ? (impact LGPL et signature)
6. macOS 14 minimum acceptable, ou viser macOS 13 ?
7. Conserver ou ignorer les FLAC avec CUE sheet intégrée (message dédié) ?
8. Nom, icône et identifiant de bundle (`ToMP3`, équipe de signature) à confirmer.
9. Localisation : français seul au départ, ou fr + en ?
10. Suppression ou déplacement des FLAC sources après conversion : non prévu, à confirmer.
11. **Bibliothèque de tags : TagLib ou ID3 maison ?** Option A (retenue par défaut) : `ID3Writer` maison, l'écriture ID3v2.3/2.4 (textes, TXXX, COMM, USLT, APIC) restant simple et sans dépendance C++ (cohérent avec le parseur FLAC maison de F5) ; TagLib (LGPL 2.1, C++, pont Swift à écrire) n'est utilisé que comme second parseur dans les tests. Option B : TagLib en production (robustesse sur cas rares, coût : binaire, pont C++, notarisation d'une dylib de plus). Décision à prendre après M3 selon les écarts relevés par les tests croisés.
12. **Réseau et MusicBrainz (tranché en v1.2).** MusicBrainz (recherche puis lookup) et Cover Art Archive sont dans la v1 (F16-F26) : entitlement `network.client`, consentement explicite, texte seulement, cache, 1 req/s. Restent hors v1 : AcoustID/Chromaprint (v2, F27), iTunes Search (repli pochette v2), Discogs (écarté). Cette ligne remplace l'ancienne mention « hors périmètre, aucun réseau ».
13. `cover.jpg` de sortie : copie de la source JPEG (qualité maximale) ou même image réduite que l'APIC (F11 retient la copie de la source) ?
14. Conversion PNG → JPEG de la pochette (F11) : acceptable pour tous, ou conserver le PNG quand la taille reste raisonnable ?
15. Seuil de détection de compilation sans ALBUMARTIST ni COMPILATION (F9.5 : ≥ 3 artistes, aucun > 50 %) : valeurs à valider sur de vraies bibliothèques.
16. Multi-disques : préfixe `1-01 - Titre.mp3` dans un seul dossier (défaut) ou sous-dossiers `Disc 1` ? (F13 propose les deux ; quel défaut ?)
17. Mode « Même dossier » pour un album (F3) : dossier `MP3` à côté de l'album (retenu) ou à l'intérieur ? Lié à la question 4.
18. Les surcharges de l'aperçu (F15) doivent-elles être mémorisées entre deux lancements (par chemin de fichier) ou rester propres à la session ?
19. **Adresse de contact du User-Agent.** MusicBrainz exige une adresse réelle (`ToMP3/<version> (<contact>)`, F22). Quelle adresse ou URL de projet utiliser ? Elle est lue dans `Info.plist` ; un placeholder bloque la release.
20. **Seuils de scoring.** 80 de score, 15 points d'avance, pondérations et pénalités (F18) viennent de la recherche et non d'un test sur de vraies bibliothèques : à calibrer en M3c sur un corpus d'albums (dont compilations, éditions deluxe).
21. **Déclenchement automatique.** Désactivé par défaut (F16) : confirmer ce défaut, ou l'activer pour les albums sans pochette uniquement ?
22. **Genre.** La recherche simple ne renvoie pas de genre ; `inc=genres` (à retester) ajoute une requête et des genres communautaires parfois bruités. Garder le genre en option décochée, ou l'omettre en v1 ?
23. **AcoustID en v2 (F27).** Confirmer le report : `fpcalc` en sous-processus ou libchromaprint avec décodage AVFoundation, et clé d'application embarquée.
24. **Pochette en ligne et conditions.** Droits non garantis (F20) : acceptable pour un usage personnel et la distribution Developer ID ? Avis préalable si la distribution Mac App Store est visée (Question 5).

## 14. Décisions et état d'implémentation (v1.3)

Cette section prime sur le reste du document en cas de divergence.

**Décisions (réponses aux questions ouvertes)**

| Question | Décision |
|---|---|
| 2. Version ID3 | v2.3 en UTF-16 par défaut (compatibilité maximale), v2.4 en option (`ID3Version`). |
| 5. Distribution | Usage personnel d'abord : pas de Mac App Store, pas de sandbox, signature locale (« Sign to Run Locally »). Aucun binaire n'est publié ; le code source l'est (voir ci-dessous). |
| Licence et dépôt | Projet open source : code sous licence MIT, dépôt public `https://github.com/ClawClawOne/ToMP3`. LAME (LGPL 2.1) et libFLAC (BSD) restent des dépendances externes, non incluses. Qui distribue un binaire lié statiquement à LAME doit respecter la LGPL (§7). |
| 11. Tags | `ID3Writer` et parseur FLAC maison, sans TagLib. |
| 19. Contact User-Agent | URL du dépôt `https://github.com/ClawClawOne/ToMP3`, surchargeable par la clé `ToMP3ContactURL` de l'`Info.plist`. |
| 20. Seuils de scoring | Valeurs de la spec conservées (80 de score, 15 points d'avance). À calibrer sur de vraies bibliothèques. |

**Écarts avec la spec initiale**

- **Encodeur.** libmp3lame de Homebrew, lié en statique (`/opt/homebrew/lib/libmp3lame.a`), arm64 uniquement. Pas de `build-lame.sh`.
- **Décodeur FLAC.** libFLAC (statique), et non `AVAudioFile` : Core Audio renvoie l'erreur -39 sur certains fichiers valides ou légèrement abîmés, et ne gère pas toujours le 24 bits. Le décodeur produit du Float32 entrelacé, 2 canaux maximum.
- **Preset « Maximale ».** CBR 320 dans le code (et non V0 comme dans les mockups). Standard = V4, Haute = V2 (défaut).
- **Dossier de sortie par défaut.** « Choisir… » (`.custom`), pas « Même dossier ».
- **FLAC corrompus** (nouveau). Réglage « FLAC corrompu » : refuser le fichier (défaut), supprimer les passages corrompus et recoller les parties saines, ou les remplacer par du silence. Après une erreur, libFLAC fournit des trames de silence numérique : elles sont retirées en mode « supprimer ». La durée de sortie est alors plus courte que la source. Le message d'erreur indique la position (« fichier source endommagé vers 1:30 »).
- **Icône.** Fond noir, anneau organique crème, « mp3 » en empattements, trois points décroissants (style SooMee et TooMee). Fichier maître `AppIcon-1024.png`.
- **Ligne de commande.** `ToMP3 --headless <entrée> <sortie> [standard|high|max] [--repair|--silence]` exécute le pipeline sans interface (utilisé pour les tests de bout en bout).

**Non vérifié**

- Glisser-déposer, feuilles d'édition et de recherche, réglages : testés uniquement via le pipeline en ligne de commande et les tests unitaires (43 tests).
- Recherche en ligne : testée avec des mocks `URLProtocol`, pas de bout en bout dans l'interface.
- Écoute des fichiers réparés : non évaluée.
