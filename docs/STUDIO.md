# Prochain chantier : le studio d'enregistrement

## Demande (décidée, ne pas reposer ces questions)

- **Une icône d'enregistrement de plus, à la fin du menu du bas**, après تعديل. C'est une partie de l'app comme les autres, pas une app à part. Un appui ouvre sa page : enregistrer ou importer, puis écouter avec le son studio.
- **Couleurs : le studio suit le thème choisi dans l'app.** Changer de thème change aussi le studio. Le noir et doré ne concernait que la page web.
- **Chaque récitation enregistrée ou importée dans le studio s'ajoute à مقاطعي.** Il y va ensuite et choisit les versets récités ; à partir de là, elle entre dans le tirage. Tant que les versets ne sont pas choisis, elle est gardée et écoutable, mais hors tirage.
- **Durée : pas de limite.** Ignorer les 15 minutes de la page web.
- **Export : au choix de Claude.** Retenu : M4A pour partager, WAV 24 bits pour la qualité maximale. Pas de MP3, qui demanderait une bibliothèque en plus.
- **Exigence principale : la qualité maximale, l'effet d'un vrai studio de récitation du Coran.**

## Fichiers de référence

- `studio/dsp.js` : le moteur audio complet et commenté. **C'est la référence du son.**
- `studio/ui.js`, `studio/page.html` : enregistrement, écrans, textes arabes, réglages.
- `studio/reference.mjs` : passe un fichier dans le moteur d'origine (Node), pour comparer avec la version Swift.
- `prive/studio-web.html` (PC seulement) : la page complète, à ouvrir dans Chrome pour voir et entendre.

## Ce que fait le studio web, à reprendre

**Enregistrer** : son brut 48 kHz mono, sans traitement d'appel. 2 s de silence au début (« أنصت », compte à rebours) pour mesurer le bruit, puis « اتلُ ». Pause possible. Les 60 perles de l'arche montent avec la voix ; celles du sommet rougissent si le micro sature. Conseils en direct : trop fort (crête > 0,97), trop loin (moins de 20 dB au-dessus du bruit après 8 s), niveau excellent. Option « الصدى في السماعة » : entendre la salle au casque filaire. Prise trop courte (moins de 0,7 s utile) refusée.

**Importer** un fichier audio ou vidéo (m4a, mp3, wav, caf…), en entier, canal le plus fort si stéréo.

**Écouter** : onde, coupe du début et de la fin, reculer et avancer de 5 s, comparaison « الاستوديو » / « الصوت الخام » à volume égal, nom modifiable, verdict sur la prise (saturation, Bluetooth, bruit, excellent).

**Son** : 4 salles, avec l'écho par défaut de chacune : المقصورة 45 %, **الاستوديو 66 % (défaut)**, المسجد 58 %, الجامع الكبير 56 %. Curseurs الصدى 0–100, الدفء et الوضوح −4 à +6 (défaut 1,5). التنقية : تلقائي (défaut), بدون, خفيف, متوسط, قوي. Bouton « الإعدادات الأصلية ».

**Garder** : liste تسجيلاتي, suppression en deux appuis, export. Page de conseils pour bien enregistrer.

## Chaîne audio (dans cet ordre)

1. Analyse : bruit de la pièce, timbre, début et fin, largeur de bande.
2. Écho de la pièce : WPE, un filtre par bande appris sur la prise.
3. Bruit : OM-LSA avec probabilité de présence de la voix.
4. Timbre : correction douce vers une voix moyenne, plus la couleur mesurée sur une récitation de studio de Saad Al-Ghamdi.
5. Voix : coupe-bas, niveau lent ±4 dB, dé-esseur, deux compresseurs doux, harmoniques légères, brillance, second dé-esseur.
6. Salle : premières réflexions et queue dense par bandes, qui s'efface un peu sous la voix.
7. Volume −16 LUFS, limiteur à crête vraie −1,2 dB, stéréo 24 bits.

`studio/ui.js` contient encore la limite de 15 minutes, les textes propres au navigateur (Safari, micro bloqué, zip) et le thème noir et doré fixe : **ne pas les reprendre**.

**À ne pas refaire** : le débruiteur par IA (DeepFilterNet) effaçait les madd, les notes tenues. La première version, trop sèche, a été jugée trop loin du studio.

## Intégration conseillée dans l'app

1. **Menu** : un cas de plus dans `Tab`, en dernier, avec l'icône du micro. Six boutons de 60 points débordent sur un petit iPhone : réduire un peu la largeur, sans changer le style du menu. Pendant un enregistrement, changer d'onglet ne doit pas l'arrêter.
2. **Micro** : ajouter `NSMicrophoneUsageDescription` (en arabe) dans `project.yml`, sinon iOS ferme l'app au premier enregistrement.
3. **Session audio** : mettre la khatma en pause, passer en `.playAndRecord` avec le mode `.measurement` (le moins de traitement par iOS), sans micro Bluetooth. **Remettre `.playback` en sortant**, sinon la lecture écran verrouillé casse. Gérer appel entrant et écran verrouillé. Enregistrer au fil de l'eau dans un fichier, pour ne rien perdre si l'app est fermée. Surveiller la place libre : son iPhone est souvent presque plein.
4. **Moteur** : porter `dsp.js` en Swift avec Accelerate (vDSP), hors du fil principal et **par blocs, lus et écrits sur le disque** : sans limite de durée, garder toute la prise en mémoire ferait fermer l'app (une heure brute pèse environ 700 Mo en flottants). Montrer la progression. JavaScriptCore dans une app n'a pas de JIT, donc serait trop lent. Une `WKWebView` cachée avec le moteur d'origine peut servir de solution de secours.
5. **Vérifier le portage** : même fichier dans `reference.mjs` et dans la version Swift. Comparer durée, LUFS, crête, spectre par bande et gain. Le tirage aléatoire des salles est à graine fixe (7) : il doit donner la même salle. Mettre ces comparaisons dans `Tests/`.
6. **Stockage** : dossier à part, à côté des autres données, sans toucher aux formats existants. Garder la prise brute, compressée sans perte (ALAC), pour pouvoir changer les réglages plus tard.
7. **مقاطعي** : `Passage` exige des versets. Ajouter un état « versets à choisir » sans casser les données existantes. Réutiliser ce qui existe : le sélecteur de sourate et d'aya de l'ajout d'un MP3 (`PassagesView.swift`), et `CutsView.swift` si la prise traverse plusieurs hizbs. C'est le rendu studio qui passe dans le tirage, avec sa mesure de volume.
8. **Simulateur** : pas de vrai micro. Tester avec l'import, puis faire l'essai du micro sur son iPhone.

## Ordre de travail

1. Maquette des écrans, dans le style de l'app, à lui montrer avant de coder.
2. Bouton, page, enregistrement et import, écoute du son brut. Installer et essayer sur l'iPhone.
3. Moteur Swift, vérifié contre la référence.
4. Réglages, coupe, export, liste, arrivée dans مقاطعي et choix des versets.
5. Essais, installation, écoute avec lui.
