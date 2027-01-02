---
name: installer
description: Compiler l'app iPhone Hizb et la publier dans sa source Feather, d'où il l'installe par-dessus la version actuelle sans perdre les données. À utiliser quand l'utilisateur demande d'installer, de mettre à jour ou de renouveler l'app.
---

Depuis le 2 janvier 2027, tout passe par Feather. Sideloadly ne sert plus (ancien mode d'emploi : historique git de ce fichier).

1. Nouvelle version : augmenter les deux numéros aux deux endroits de `project.yml`, commit, push.
2. Attendre « Compiler l'app » : `gh run list -w build.yml -L 1`, puis `gh run watch <id>`. Lire aussi les essais.
3. `gh run download <id> -n Hizb -D telechargements/ipa`. Vérifier la version et que l'identifiant est resté `ch.byzoukine.hizb`.
4. Branche `source`, dans une copie à part du dépôt : y mettre `Hizb-X.Y.ipa` (un nouveau nom à chaque version, GitHub garde l'ancien fichier plusieurs minutes), retirer le précédent, mettre à jour `apps.json` (version, buildVersion, date, texte en arabe, taille, adresse, aux deux endroits), pousser.
5. Télécharger l'IPA par son adresse publique et la comparer à l'original.
6. Lui donner les étapes : Feather, Sources, tirer pour rafraîchir, **Get**, puis Library, **Sign**, **Install**. Même certificat, identifiant inchangé, ne pas retirer les extensions (le widget), ne pas supprimer l'app avant.
7. Lui demander d'ouvrir l'app et de vérifier que sa khatma est là.

**Interdit** : lui faire supprimer l'app, changer d'identifiant, demander son certificat ou son mot de passe, taper un mot de passe ou un code à sa place. Au moindre doute, s'arrêter.
