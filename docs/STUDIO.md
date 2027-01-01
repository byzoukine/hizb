# Le studio d'enregistrement

Codé le 28 décembre 2026 (app 1.7). Code : `Studio.swift`, `StudioEngine.swift`, `StudioView.swift` ; essais : `Tests/StudioTests.swift`.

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

## Vérifier le moteur

`.github/workflows/moteur.yml` (« Comparer le moteur du studio », environ 1 min) compile `StudioEngine.swift` seul et compare sa sortie avec `dsp.js`, échantillon par échantillon, sur 6 cas : les 4 salles, avec et sans bruit, avec et sans nettoyage, prise de plus de 3 min. Il échoue si l'écart dépasse −60 dB. Premier passage, le 28 décembre 2026 : −138 dB, soit l'arrondi du dernier bit. Il se lance à chaque changement du moteur.

## Choix faits en codant

- Les versets se choisissent avec le sélecteur de l'ajout d'un MP3 (sourate et aya de chaque côté), pour une prise qui couvre plusieurs sourates.
- « Versets à choisir » n'est pas un `Passage` : la prise reste dans `takes.json`, et مقاطعي montre celles qui attendent. Le format des morceaux ne change pas.
- Dans مقاطعي, le rendu est en AAC 320 kbit/s. Changer le son ou la coupe met à jour ce morceau en fermant la page, avec le même identifiant, donc sans perdre favoris ni débuts de hizb.
- Supprimer une prise du studio ne supprime pas le morceau déjà mis dans مقاطعي.
- الصدى في السماعة : réverbération d'iOS, au casque filaire seulement. Elle ne va pas dans l'enregistrement.
- **Son gardé** (1.9) : chaque rendu reste dans `Caches/StudioSons` avec sa fiche (prise, coupe, réglages, version du moteur), 2 Go au maximum, les plus anciens s'effacent. Rouvrir une prise ne recalcule rien. Changer le moteur : augmenter `StudioEngine.version`.
- Un calcul commencé continue si on quitte la page (`StudioDesk.of`), et un moment quand l'app passe à l'arrière-plan (`Awake`).
- Le moteur garde ses étapes sur le disque : il faut environ 3 fois la taille brute (700 Mo par heure et par étape), sinon un message le dit.
