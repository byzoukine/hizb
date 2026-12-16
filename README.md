# Hizb

App iPhone personnelle pour réviser le Coran par hizb. iOS 17 ou plus récent.

## Compiler sans Mac

1. Mettre ce dossier dans un dépôt GitHub.
2. Onglet Actions, « Compiler l'app » : le fichier `Hizb.ipa` est dans les artefacts à la fin.
3. Installer `Hizb.ipa` sur l'iPhone avec SideStore ou Sideloadly.

## Ajouter une récitation

Un dossier avec un fichier audio par hizb, de `01.mp3` à `60.mp3` (ou m4a, aac, wav).
Dans l'app : nom de la récitation, puis « Ajouter une récitation ».

## Sources

- Découpage des hizbs : paquet npm `quran-meta`, riwaya Hafs, 6236 versets.
- Audio : everyayah.com, Yasser Ad-Dussary 128 kbps, un fichier par verset.
- Premiers mots des hizbs : texte othmani du paquet npm `quran-json`, comparé à `quran-validator`.
- Versets : police KFGQPC Uthmanic Script HAFS (complexe du Roi Fahd), gratuite, à ne pas modifier ni vendre.
- Noms de sourates : police `surah-name-v4` du paquet npm `open-quran-view`.
- Titres et menus : Aref Ruqaa et Alexandria, licence SIL Open Font.

## Repères des versets

À côté de chaque audio importé, un fichier `07.json` peut donner le début de chaque verset du hizb, en secondes : `[0, 8.4, 15.2]`.
Il faut un nombre par verset. Sans ce fichier, un passage ajouté ne remplace la récitation que s'il couvre tout le hizb.
Les hizbs téléchargés par l'app ont toujours leurs repères.
