# الحزب (Hizb)

App iPhone personnelle pour réviser le hifdh en écoutant le Coran par hizb. Un seul utilisateur : son auteur.
Il écrit en français familier, souvent depuis son téléphone. **Réponds en français, court, sans jargon.** Il découvre Claude Code : explique chaque étape qu'il doit faire lui-même.

## Règles absolues

1. **Ne jamais supprimer l'app de l'iPhone, ni l'installer sous un autre identifiant.** Il perdrait sa khatma, ses stats et ses morceaux. Toujours réinstaller par-dessus. Détails : `CLAUDE.local.md`. Depuis le 2 janvier 2027, son app est celle signée par Feather (`ch.byzoukine.hizb`) : il met à jour par la source Feather, avec le même certificat et sans changer l'identifiant. L'ancienne (Sideloadly) reste à côté jusqu'à ce qu'il la supprime lui-même.
2. **Le dépôt GitHub est public.** Rien de privé dans un commit : ni `prive/`, ni `CLAUDE.local.md`, ni clé Android, ni e-mail, ni identifiant d'appareil.
3. **Il tape lui-même ses mots de passe et ses codes**, jamais dans la conversation.
4. **Interface 100 % en arabe, de droite à gauche, chiffres 1 2 3**, texte coranique en othmani. Polices : Aref Ruqaa, Alexandria, UthmanicHafs, SurahNames. Il a refusé d'autres polices.
5. **Ne pas redessiner l'accueil ni le menu du bas** sans qu'il le demande. Pas de minuteur, pas de vitesse réglable, pas de répétition aya par aya, pas de juz'. Ne pas reproposer ce qu'il a déjà écarté : liste dans `prive/HISTORIQUE.md`.
6. Rien de distrayant autour du bouton lecture : l'étoile ne tourne pas, pas de points qui tournent. Pas d'icônes à côté des noms de collections dans تعديل.
7. Tout changement d'une donnée enregistrée (UserDefaults, fichiers) doit relire l'ancien format.
8. Pas de téléchargement depuis YouTube. Sources permises : `docs/SOURCES-AUDIO.md`.

**En cas de contradiction** : sa demande la plus récente, puis ce fichier et `docs/`, puis le code. `prive/maquettes/` n'est qu'une archive : elle montre des choix abandonnés, ne pas s'en servir comme modèle.

Si `Sources/` est absent, ou à la toute première session : suivre `prive/COMMENCER.md`.

## Lire selon le besoin

| Fichier | Quand |
|---|---|
| `docs/ARCHITECTURE.md` | avant de toucher au code |
| `docs/PIEGES.md` | avant de compiler, tester ou installer |
| `docs/STUDIO.md` | le studio d'enregistrement et son moteur audio |
| `docs/SOURCES-AUDIO.md` | pour ajouter ou corriger des tilawat |
| `CLAUDE.local.md`, `prive/HISTORIQUE.md` | identifiants d'installation, demandes passées et réponses (PC seulement) |

## Travailler

- PC Windows sans Mac : **on ne compile pas ici**. GitHub Actions compile et teste.
- `git push` sur `main` qui touche `Sources/`, `Resources/`, `Shared/`, `Widget/` ou `project.yml` lance « Compiler l'app » (environ 12 min). Toucher `Tests/` ou `UITests/` lance les essais (40 à 50 min).
- Nouveaux fichiers Swift dans `Sources/` : pris automatiquement par XcodeGen. Pas de `.xcodeproj` dans le dépôt.
- À chaque version : augmenter `CFBundleShortVersionString` **et** `CFBundleVersion` aux deux endroits de `project.yml` (app et widget).
- Skills : `/essais` pour tester, `/installer` pour compiler et publier la version dans la source Feather.
- Code et commentaires en français, style compact existant. Commits en français.
- Il veut que tu fasses tout toi-même et que tu ne le déranges que pour ce qu'il est seul à pouvoir faire. « statuts », « re », « continue » : dis où tu en es, puis continue. « On discute », « ne crée rien » : ne touche à rien.
- Maquette avant tout changement visuel important. Prévenir avant de consommer quelque chose à lui (minutes, argent, stockage).
- Dire clairement ce qui a été testé et ce qui ne l'a pas été. Le simulateur ne remplace pas son iPhone.

## État au 2 janvier 2027

- iPhone : version **1.10 (14)** installée par Feather le 2 janvier, données transférées (« normalement c'est bien » ; contrôle détaillé attendu). L'ancienne app, 1.9 par Sideloadly, expire le 9 janvier. Renouvellement du dimanche arrêté.
- Nouveau en 1.10 : restauration sans choisir de dossier, choix de fichiers compatible avec Feather. Essais complets réussis.
- Nouveau en 1.8 et 1.9 : sauvegarde et restauration des données (الإحصائيات, menu « … »), lecture qui se répare seule, sons du studio gardés, 154 passages de plus d'الدوسري (les plus appréciés, dont les 8 passages عراقية de 1435).
- Widget : confirmé sur son iPhone le 28 décembre.
- **À vérifier avec lui sur son iPhone** : l'erreur de connexion ne revient plus, enregistrement au vrai micro, écran verrouillé pendant une prise, écho au casque filaire, son à l'oreille.
- Android : terminé, dans `android/`, indépendant de l'iPhone.
- Studio d'enregistrement : codé, voir `docs/STUDIO.md`.
