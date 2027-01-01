# Architecture

SwiftUI, iOS 17+, iPhone, portrait. Projet généré par XcodeGen depuis `project.yml`. Aucune dépendance externe.

## Notions

- **Verset** : un entier de 1 à 6236 (Hafs). `Quran.verse(sourate, aya)`, `Quran.place(verset)`, `Quran.bounds(hizb)`, `Quran.hizb(of:)`.
- **Khatma / tournée** (`Tour`) : la place de l'utilisateur, commune à toutes les récitations. Elle garde hizb, instant, verset, plan du tirage, hizbs faits, محفوظي (`scope`) et nombre de tours. Seule la lecture « dans la tournée » la fait avancer ; ouvrir un hizb dans la liste est une écoute libre.
- **محفوظي** : les hizbs appris. La tournée ne passe que par eux.
- **Piece** : un bout de lecture, de tel verset à tel verset ; `passage` vaut `nil` pour la récitation de base.
- **Passage** : un enregistrement qui couvre des versets, avec début et fin de la voix, volume, débuts de hizb (`cuts`) et repères par aya (`marks`).
- **Tirage** (`Player.makePlan`) : à chaque endroit où commence un morceau ou une partie de morceau, choix au hasard entre toutes les versions des mêmes versets. Une seule voix de fond par sourate. Le plan est enregistré : pause et reprise ne retirent pas au sort. Le bouton rafraîchir du lecteur (`Player.redraw`) refait le tirage et reprend au même verset, avec une autre voix que celle entendue. Si la récitation de base est désactivée, elle comble quand même les versets qu'aucune autre source activée ne couvre.

## Fichiers

| Fichier | Rôle |
|---|---|
| `HizbApp.swift` | démarrage, `Library` et `Player` partagés |
| `RootView.swift` | menu du bas (`Tab` : khatma, stats, scope, lists, edit, studio), mini-lecteur, barre « يسجّل الآن », `HizbRow` |
| `HomeView.swift` | accueil : arche, grand bouton, liste des hizbs, choix du thème et de l'icône |
| `PlayerView.swift` | lecteur plein écran |
| `Player.swift` | moteur : plan, assemblage `AVMutableComposition`, enchaînement sans coupure (élément suivant préparé d'avance), playlists, écran verrouillé, widget |
| `Library.swift` | fichiers, téléchargements, collections (Haram, Dakheel, القطامي), cache, morceaux ajoutés, favoris |
| `Journal.swift` | pannes notées dans « سجل الأعطال.txt », petit et plafonné |
| `Playlists.swift` / `PlaylistsView.swift` | القطامي, `Track`, `Playlist`, clés / onglet القوائم, cœur |
| `PassagesView.swift` | onglet تعديل : tirage, collections, مقاطعي, ajout d'un MP3 |
| `CutsView.swift` | بدايات الأحزاب : l'utilisateur donne l'instant de chaque hizb, l'app estime puis cale sur le silence (±0,7 s) |
| `Studio.swift` | studio : prises (`Take`, `StudioStore`), micro (`Recorder`, `Capture`), rendu en arrière-plan (`StudioDesk`), formats (`StudioAudio`) |
| `StudioEngine.swift` | moteur du son, portage de `studio/dsp.js`. **Toute modification se fait des deux côtés** |
| `StudioView.swift` | page الاستوديو, écoute et coupe, réglages du son, choix des versets |
| `Sound.swift` | mesure : début et fin de la voix, volume, creux de silence |
| `Quran.swift` | découpage des hizbs, récitation continue (`Continuous`) |
| `Stats.swift` / `StatsView.swift` | statistiques par période |
| `ScopeView.swift`, `RecitationsView.swift` | محفوظي, choix de la récitation |
| `Theme.swift` | 7 thèmes : 0 سيف وان, 1 أسود وذهبي, 2 زمردي, 3 ورق المصحف, 4 أبيض وفيروزي, 5 عنابي, 6 الفجر |
| `Ornaments.swift` | `Arch`, `Star`, `Medal` (grand bouton), `ArchScene`, `Ring`, `CoverArt` (écran verrouillé), polices |
| `Shared/WidgetState.swift` | état envoyé au widget : dossier partagé **et** canal `notify` 64 bits |
| `Shared/ToggleIntent.swift` | bouton du widget, exécuté dans l'app |
| `Widget/HizbWidget.swift` | widget 2×2 |

## Clés des morceaux (favoris, playlists)

`base:de-à`, `qt:de-à` (القطامي), `dk:<tilawa>:de-à` (Dakheel), `hm:de-à` (Haram), `me:<id>:de-à` (مقاطعي). Ne pas changer ce format : les favoris de l'utilisateur en dépendent.

## Réglages enregistrés (UserDefaults)

`tour`, `stats`, `recitations`, `recitation`, `passages`, `favorites`, `dakheelCache`, `theme`, `iconFollows`, `listShuffle`, `listLoop` (0 non, 1 tout, 2 un), `listContinues`, `studioSound` (dernier son choisi dans le studio).
Tirage : `baseDraw`, `dakheelDraw`, `haramDraw`, `mineDraw` (vrais par défaut), `qatamiDraw` (**faux** par défaut).

## Audio sur l'iPhone

- `Application Support/Recitations/` : récitation de base, `passages/`, `qatami/`. Exclu de la sauvegarde iCloud.
- `Application Support/Studio/` : prises du studio, brutes, en ALAC, et `takes.json`. Pendant la prise : CAF 24 bits, récupéré au démarrage si l'app a été fermée d'un coup. Sauvegardé par iCloud, contrairement aux récitations.
- `Caches/dakheel/` : tilawat écoutées en ligne, 1 Go au maximum, les plus anciennes s'effacent.
- En ligne, Dakheel et القطامي sont récupérés juste avant de jouer ; le Haram est lu en streaming dans sa playlist. Hors ligne, seulement ce qui est sur l'iPhone. Si le réseau coupe, la récitation de base remplace.
- Session audio : `.playback`, dans `Player.swift`, `PassagesView.swift` et `CutsView.swift`. Pendant une prise seulement : `.playAndRecord`, mode `.measurement`, sans Bluetooth ; `Recorder` remet `.playback` à la fin.

## Android

`android/`, Kotlin, à part. Premier lancement : محفوظي puis qari (القطامي, ou الدوسري avec Tilawa, Dakheel, Haram). APK publié sur la branche `android-apk`. Il est signé avec une clé gardée hors du dépôt : la même clé est obligatoire pour chaque mise à jour.

## Branches

`main` : le code. `captures` : résultats du dernier essai iPhone. `android-apk` : APK public. `source` : source JSON pour Feather (`apps.json`, IPA non signé, icône), à refaire à la main à chaque version. `reperes`, `donnees`, `choix`, `android-donnees`, `android-essais*` : résultats de calculs, réécrits à chaque passage.

## Sauvegarde (`Backup.swift`)

- `make` copie `Recitations/`, `Studio/` et les réglages (UserDefaults) dans Documents, dossier « نسخة احتياطية », visible dans Fichiers. Tout nouveau dossier de données doit être ajouté à `Backup.parts` ; les nouvelles clés UserDefaults suivent seules.
- `prepare` copie et vérifie la sauvegarde sans rien remplacer ; `apply` la met en place au lancement suivant, avant `Library()`. L'état d'avant reste dans `BeforeRestore/`.
- Passage à Feather : l'IPA porte `ch.byzoukine.hizb`, différent de l'app installée par Sideloadly, donc les deux apps vivent côte à côte.
