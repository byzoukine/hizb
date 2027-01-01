# Pièges déjà rencontrés

## Compilation

- **XcodeGen réécrit les fichiers `.entitlements`.** Avec un `path` sans `properties`, il les vide. C'est ce qui a cassé le widget jusqu'à la 1.5. Les droits se déclarent dans `project.yml`, sous `properties`. `build.yml` refuse de livrer si le droit manque.
- `project.yml` avait perdu `CFBundleVersion` après un remplacement automatique : relire le fichier après chaque changement de version.
- Machines `macos-26-intel`. Le dépôt est public parce que les compilations Mac avaient épuisé les minutes gratuites du compte : ne pas le repasser en privé sans prévenir.
- `brew install xcodegen` peut bloquer 10 à 40 min chez GitHub. Annuler et relancer.
- Expressions SwiftUI trop longues : « Trop long » à la compilation. Découper.

## Essais

- Essais sur `macos-26` (Apple) : bien plus rapides, mais GitHub en manque parfois, et l'essai échoue au bout de 15 min sans avoir commencé (« not acquired by Runner »). Relancer avec `-f machine=macos-26-intel` : disponible, mais si lent que des essais d'écran dépassent leurs délais.
- Un essai relancé annule le même en cours. Des essais partiels différents (`-f seulement=…`) tournent en même temps ; leurs captures sont dans l'artefact `essais` de chaque passage (`gh run download <id> -n essais`), pas dans la branche `captures`.
- Lancer l'app des tests avec `-iconFollows NO`, sinon l'alerte iOS de changement d'icône bloque tout.
- `testWidgetFollowsApp` passe sur `macos-26` dans l'essai complet. Lancé seul, il échoue : aucun hizb n'est encore téléchargé, la lecture part trop tard. Sur `macos-26-intel`, il dépasse ses délais.
- `testDownloadPlayAndPassage` a mesuré une fois un raccord lent (9,6 s au lieu de 6) sur une machine chargée ; 6 répétitions sur 6 bonnes ensuite. Pour répéter un essai : ajouter `-test-iterations 6` à `seulement`.
- Un test peut hériter de l'état laissé par le précédent.

- Dans une page qui défile, ne pas toucher un élément caché sous le menu du bas : XCUITest touche alors le menu. Défiler avant.
- Un `accessibilityLabel` avec une valeur insérée (« تصدير \(title) ») contient des marques de direction invisibles : chercher avec `label CONTAINS`, pas le texte exact.
- Python sous Windows : `PYTHONUTF8=1`, sinon les fichiers arabes ne se lisent pas.

## Installation

- Compte Apple gratuit : l'app expire au bout de 7 jours. Expirée, elle ne s'ouvre plus mais **garde ses données**. Réinstaller par-dessus la débloque.
- Le code « app ID » du journal Sideloadly peut changer d'une semaine à l'autre. Seul l'identifiant de l'app (bundle ID) doit rester le même.
- « no devices detected » : débrancher, rebrancher, déverrouiller, « Se fier ». Bloqué vers 88 % : l'iPhone attend d'être déverrouillé.
- Le Wi-Fi de la résidence ne laisse pas le PC voir l'iPhone : câble obligatoire.
- L'iPhone doit rester en mode développeur.

- **App signée par Feather** : l'identifiant de l'app n'est pas celui du certificat, et iOS refuse alors en silence l'accès aux fichiers choisis (« Ouvrir » ne fait rien ; ticket 610 de claration/Feather). D'où `FilePicker.swift` (une copie du fichier) et la copie posée dans le dossier de l'app (`Backup.found`). Le choix d'un **dossier** (`RecitationsView`) ne marche pas dans cette version.

## Widget

- Des développeurs rapportent que Sideloadly n'accorde pas de dossier partagé (App Group) aux comptes gratuits. D'où le second canal : `notify_set_state`, 64 bits, lisible tant que l'app est en vie, sans droit Apple.
- Le widget garde le dernier état connu pour quand l'app est fermée, toujours affiché à l'arrêt.
- S'il affiche « افتح التطبيق » même après ouverture de l'app, aucun canal ne passe.

## Lecture

- « تعذر الاتصال » à chaque lecture jusqu'à relancer l'app : ce message s'affichait pour **toute** panne. Cause la plus probable, non prouvée sur son iPhone : iOS avait redémarré ses services audio, et l'ancien `AVPlayer` ne marche plus jamais après. Depuis la 1.9, `Player` en refait un (`servicesReset`, `failed`), et les pannes sont notées dans « سجل الأعطال.txt » (Fichiers). Pour reproduire : Réglages > Développeur > Reset Media Services.

- Garder les fichiers source en vie pendant l'assemblage de la composition, sinon la lecture ne démarre pas.
- Les repères de versets de Quran.com pour Ad-Dossari sont parfois décalés : ils ont été recalés sur les silences (`outils/reperes.py`).
- Télécharger des tranches d'octets : contrôler la durée obtenue.
