"""Ne garder que les meilleures tilawat du Dakheel quand plusieurs couvrent les mêmes versets.

Le site n'affiche ni écoutes ni notes : la note vient des titres, écrits par les gens du site
(« رائعة », « أبكت المصلين », « من أجمل العشائيات »…). À note égale, la plus récente gagne
(enregistrements de meilleure qualité). Les tilawat enregistrées ailleurs qu'au Dakheel sont retirées.
"""
import json, re, sys
sys.path.insert(0, "outils")
from dakheel import norm

FORT = ["اجمل", "اروع", "لا توصف", "لاتوصف", "تفوق الوصف", "فاقت الوصف", "فوق الوصف", "خياليه", "خيالي", "ابكت", "باكيه",
        "غير مسبوق", "استثنايي", "تاريخيه", "لا تنسي", "عجايب"]
BON = ["رايع", "مويثر", "موثر", "خاشع", "ابداع", "بديع", "عجيب", "فريد", "ماتع", "عذب", "تحبير", "حزين", "اسرت", "تالق",
       "مميز", "خلاب", "روحاني", "جميل", "تلين", "تريح", "يبدع", "بكي", "سكينه", "طمانينه", "مبارك"]
AILLEURS = ["جده", "الكويت", "معارض", "جامع الملك", "الحرم", "مكه"]


def note(t):
    n = " ".join(norm(w) for w in t.split())
    return 2 * sum(n.count(w) for w in FORT) + sum(n.count(w) for w in BON)


d = json.load(open("Resources/dakheel.json"))
items = [x for x in d["items"] if not any(a in " ".join(norm(w) for w in x["t"].split()) for a in AILLEURS)]
print("ailleurs retirés", len(d["items"]) - len(items))
classees = [x for x in items if "r" in x]
autres = [x for x in items if "r" not in x]
classees.sort(key=lambda x: (-note(x["t"]), -x["y"]))
gardees, plages = [], []
for x in classees:
    a, b = x["r"][0][0], x["r"][-1][1]
    # Recouvre à plus de moitié (de la plus courte) une tilawa mieux notée déjà gardée : écartée.
    if any(min(b, d2) - max(a, c) + 1 > 0.5 * min(b - a + 1, d2 - c + 1) for c, d2 in plages):
        continue
    gardees.append(x)
    plages.append((a, b))
# À classer : doublons du même titre (même date, même sourate) retirés, la mieux notée reste.
vus, restes = set(), []
for x in sorted(autres, key=lambda x: (-note(x["t"]), -x["y"])):
    cle = (x.get("s"), re.sub(r"[^\d]", " ", x["t"]).split()[:3].__str__())
    if cle in vus and x.get("s"):
        continue
    vus.add(cle)
    restes.append(x)
print("classées", len(classees), "->", len(gardees), "| à classer", len(autres), "->", len(restes))
print("exemples gardés :")
for x in gardees[:8]:
    print("  ", note(x["t"]), x["y"], x["t"][:80])
d["items"] = sorted(gardees, key=lambda x: x["r"][0][0]) + restes
json.dump(d, open("Resources/dakheel.json", "w"), ensure_ascii=False, separators=(",", ":"))
