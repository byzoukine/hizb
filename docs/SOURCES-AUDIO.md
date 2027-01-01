# Sources audio

Usage strictement privé. Pour une app publique, il faudrait l'accord écrit des ayants droit.

| Collection | Source | Données |
|---|---|---|
| الترتيل الأساسي, ياسر الدوسري | `download.quranicaudio.com/quran/yasser_ad-dussary/` (sourates entières, tranches d'octets par hizb) | `dossari.json` : tranches et repère de chaque aya |
| الحرم المكي, ياسر الدوسري | site officiel yaldosry.com, `media.altilawat.com/yaldosry-quran-….mp3`, 114 sourates, environ 1,9 Go | `haram.json`, `haram_media.json` (durée, volume) |
| جامع الدخيل, ياسر الدوسري en prière | yaldosry.com, `media.altilawat.com/yaldosry-….mp3` ; les plus récentes : `media.haramainaudio.com` | `dakheel.json` |
| ناصر القطامي | `cdn.mp3quran.net/audio/nasser-qatami/r1/`, sourate 75 chez quranicaudio | `qatami.json` : 158 parties |

`quran.json` : hizbs (`quran-meta`, Hafs, 6236 versets), noms et premiers mots.

## Règles choisies par l'utilisateur

- Dakheel : il veut des tilawat **en prière, pas en studio**, et **rien avant 1430 H**.
- Seulement les meilleures quand plusieurs couvrent les mêmes versets (`outils/tri.py`, d'après les appréciations du titre, puis la plus récente). **Depuis le 1er janvier 2027** : les plus appréciées entrent aussi quand elles viennent d'ailleurs (الحرم…) ; le lieu est gardé (`p`) et affiché.
- YouTube sert à **repérer** les tilawat les plus vues ; on retrouve ensuite l'enregistrement par sa date sur yaldosry.com. On ne télécharge pas depuis YouTube.
- La vidéo « روائع التلاوات العراقية » (1435, 40 min 30 s) n'est pas un fichier à part : ses 8 passages ont été retrouvés dans les nuits de ramadan 1435 (`COUPES` dans `outils/ajouter.py`).
- Versets connus par le titre : les classer. Sinon la tilawa va dans « غير مصنفة » et il la classe lui-même.
- Les débuts de hizb dans les sourates du Haram et dans ses morceaux, c'est lui qui les marque, à partir de l'estimation.

## Ajouter des tilawat

1. Mettre les identifiants dans `outils/ajouts.json` et lancer `ajouts.yml` : écoute et versets, résultat sur une branche.
2. `python outils/ajouter.py preparer <dossier>` : écarte les doublons et écrit `outils/tranches.json`.
3. Lancer `tranches.yml` : calcule les octets de chaque part (trame par trame, le débit varie) et réécoute son début et sa fin.
4. `python outils/ajouter.py finir <tranches> <dossier>` : met à jour `Resources/dakheel.json`.

Dans `dakheel.json`, `f` est le fichier source, `b` sa part `[début, longueur]` en octets, `p` le lieu. Sans eux, c'est le fichier entier du Dakheel.

## Outils

`outils/dakheel.py` (liste, titres, écoute, alignement avec `tarteel-ai/whisper-base-ar-quran`), `outils/choix.json` + `choix.yml` (repérer les versets de quelques tilawat précises), `outils/haram.py` (contrôle), `outils/reperes.py` et `decoupe.py` (repères et octets), `outils/icones.py` (icônes des 7 thèmes).
