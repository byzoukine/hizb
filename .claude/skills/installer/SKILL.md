---
name: installer
description: Compiler l'app iPhone Hizb et l'installer sur l'iPhone par-dessus la version actuelle avec Sideloadly, sans perdre les données. À utiliser quand l'utilisateur demande d'installer, de mettre à jour ou de renouveler l'app.
---

Lire d'abord `CLAUDE.local.md` : identifiant exact de l'app, compte, réglages. S'il est absent, s'arrêter et demander.

1. Nouvelle version : augmenter les deux numéros aux deux endroits de `project.yml`, commit, push.
2. Attendre « Compiler l'app » : `gh run list -w build.yml -L 1`, puis `gh run watch <id>`.
3. `gh run download <id> -n Hizb -D telechargements/ipa`. Vérifier que la date et la version sont les bonnes.
4. Copier l'IPA dans le dossier Téléchargements sous `Hizb-X.Y.ipa`, avec un numéro **plus grand que tous les autres** : la tâche de renouvellement prend le plus élevé.
5. Lui demander de brancher l'iPhone en USB et de le garder déverrouillé.
6. Dans Sideloadly (avec le contrôle de l'ordinateur s'il est activé, sinon en le guidant pas à pas) :
   - choisir l'IPA, vérifier l'iPhone et le compte ;
   - Advanced Options : « Use automatic bundle ID » **décoché**, identifiant de `CLAUDE.local.md` ;
   - bouton AutoRefresh actif, puis Start, environ 45 s.
7. Réussi si le journal dit « Custom BundleID is set, will not mangle », « InstallComplete » et « Done. ».
8. Lui demander d'ouvrir l'app et de vérifier que sa khatma est là.

**Interdit** : supprimer l'app de l'iPhone, changer d'identifiant, taper un mot de passe ou un code à sa place, révoquer un certificat qui n'est pas celui de Sideloadly ou iloader. Au moindre doute, s'arrêter.
