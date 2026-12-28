---
name: essais
description: Lancer les essais de l'app iPhone Hizb sur un iPhone simulé chez GitHub et lire les résultats et captures. À utiliser après un changement de code, avant d'installer.
---

1. Pousser le code sur `main`.
2. Lancer. Tout : `gh workflow run essais.yml` (40 à 50 min). Une partie :
   `gh workflow run essais.yml -f seulement="-only-testing:HizbTests/PlaylistTests -only-testing:HizbUITests/ScreensTests/testPlaylists"`
   Un nouvel essai annule celui en cours.
3. Attendre : `gh run list -w essais.yml -L 1`, puis `gh run watch <id>`. Si « brew install » dure plus de 15 min, annuler et relancer.
4. Lire : `bash outils/resultats.sh`. Il affiche la date, les succès et échecs, et met les captures dans `telechargements/captures/`. Vérifier que la date est bien celle du dernier essai.
5. **Regarder les captures** des écrans modifiés, pas seulement les tests verts.
6. Dire ce qui a été testé, et ce qui ne peut l'être que sur l'iPhone : écran verrouillé, micro, widget, écouteurs, son à l'oreille.
