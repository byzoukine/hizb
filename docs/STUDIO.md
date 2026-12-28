# Prochain chantier : le studio d'enregistrement

## Demande

Dans le menu du bas de l'app, une icône de plus : **un bouton d'enregistrement**. Un appui ouvre **une autre page**, où il peut enregistrer sa récitation ou importer un fichier, puis l'écouter avec le son studio. Il faut reprendre ce que fait l'artifact « Studio de récitation », avec la même qualité de son, et n'en rien perdre.

Exigence principale, répétée par lui : **la qualité maximale, l'effet d'un vrai studio de récitation du Coran**.

## Fichiers de référence

- `studio/dsp.js` : le moteur audio complet et commenté. **C'est la référence du son.**
- `studio/ui.js`, `studio/page.html` : enregistrement, écrans, textes arabes, réglages.
- `studio/reference.mjs` : passe un fichier dans le moteur d'origine (Node), pour comparer avec la version Swift.
- `prive/studio-web.html` (PC seulement) : la page complète, à ouvrir dans Chrome pour voir et entendre.

## Ce que fait le studio web, à reprendre

**Enregistrer** : son brut 48 kHz mono, sans traitement d'appel. 2 s de silence au début (« أنصت », compte à rebours) pour mesurer le bruit, puis « اتلُ ». Pause, 15 min au maximum. Les 60 perles de l'arche montent avec la voix ; celles du sommet rougissent si le micro sature. Conseils en direct : trop fort (crête > 0,97), trop loin (moins de 20 dB au-dessus du bruit après 8 s), niveau excellent. Option « الصدى في السماعة » : entendre la salle au casque filaire. Prise trop courte (moins de 0,7 s utile) refusée.

**Importer** un fichier audio ou vidéo (m4a, mp3, wav, caf…), 15 premières minutes, canal le plus fort si stéréo.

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

**À ne pas refaire** : le débruiteur par IA (DeepFilterNet) effaçait les madd, les notes tenues. La première version, trop sèche, a été jugée trop loin du studio.

## Intégration conseillée dans l'app

1. **Menu** : le bouton n'est pas un `Tab`, il ouvre une page plein écran (`fullScreenCover`) avec un bouton de fermeture. Six boutons de 60 points débordent sur un petit iPhone : réduire la largeur, sans changer le style du menu.
2. **Micro** : ajouter `NSMicrophoneUsageDescription` (en arabe) dans `project.yml`, sinon iOS ferme l'app au premier enregistrement.
3. **Session audio** : mettre la khatma en pause, passer en `.playAndRecord` avec le mode `.measurement` (le moins de traitement par iOS), sans micro Bluetooth. **Remettre `.playback` en sortant**, sinon la lecture écran verrouillé casse. Gérer appel entrant et écran verrouillé. Enregistrer au fil de l'eau dans un fichier, pour ne rien perdre si l'app est fermée.
4. **Moteur** : porter `dsp.js` en Swift avec Accelerate (vDSP), hors du fil principal, par blocs pour 15 min de son. JavaScriptCore dans une app n'a pas de JIT, donc serait trop lent. Une `WKWebView` cachée avec le moteur d'origine peut servir de solution de secours.
5. **Vérifier le portage** : même fichier dans `reference.mjs` et dans la version Swift. Comparer durée, LUFS, crête, spectre par bande et gain. Le tirage aléatoire des salles est à graine fixe (7) : il doit donner la même salle. Mettre ces comparaisons dans `Tests/`.
6. **Stockage** : dossier à part, à côté des autres données, sans toucher aux formats existants. Garder la prise brute, pour pouvoir changer les réglages plus tard.
7. **Simulateur** : pas de vrai micro. Tester avec l'import, puis faire l'essai du micro sur son iPhone.

## À lui demander avant de coder

1. **Couleurs** : le studio suit le thème choisi dans l'app (conseillé), ou reste toujours noir et doré comme la page web ?
2. **Export** : iOS ne sait pas créer de MP3. M4A et WAV (conseillé), ou MP3 avec une bibliothèque en plus ?
3. **Lien avec la khatma** : veut-il pouvoir mettre une prise dans مقاطعي, pour qu'elle entre dans le tirage ?
4. **Durée** : 15 minutes suffisent-elles, ou veut-il pouvoir réciter un hizb entier ?

## Ordre de travail

1. Réponses aux questions, puis maquette des écrans.
2. Bouton, page, enregistrement et import, écoute du son brut. Installer et essayer sur l'iPhone.
3. Moteur Swift, vérifié contre la référence.
4. Réglages, coupe, export, liste.
5. Essais, installation, écoute avec lui.
