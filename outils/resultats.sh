#!/usr/bin/env bash
# Résultats du dernier essai iPhone (branche « captures ») : journal résumé et captures.
set -e
cd "$(dirname "$0")/.."
git fetch -q origin +captures:refs/remotes/origin/captures
git log -1 --format='Essai du %cd' origin/captures
rm -rf telechargements/captures telechargements/essais.log; mkdir -p telechargements
git archive origin/captures | tar x -C telechargements
grep -aE "error:|ESSAI|Test Case.*(passed|failed)|Trop long|Fatal" telechargements/essais.log | cut -c1-400 | tail -80
ls telechargements/captures
