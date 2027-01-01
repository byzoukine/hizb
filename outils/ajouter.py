"""Ajoute au catalogue les tilawat repérées par ajouts.yml, sans doublon.

  python outils/ajouter.py preparer <dossier> [<dossier> …]   -> outils/tranches.json, puis lancer tranches.yml
  python outils/ajouter.py finir <dossier des tranches> <dossier> [<dossier> …]   -> Resources/dakheel.json

Un fichier léger entre tel quel. D'un gros fichier (une nuit entière), chaque passage devient une tilawa à part,
avec sa part d'octets : l'app ne télécharge que ce passage. Un passage long se coupe aussi aux débuts de hizb.
"""
import json, os, sys
sys.path.insert(0, "outils")
from dakheel import MEDIA

LEGER = 16_000_000
MARGE = 3.0
LIEUX = {"taraweeh-3047": "دبي", "taraweeh-3048": "دبي", "taraweeh-3049": "دبي", "taraweeh-3050": "عجمان", "prayers-1601": "الدمام"}


# Début et fin des passages de la vidéo « روائع التلاوات العراقية » (1435), donnés par un commentaire et relus dans le texte entendu.
COUPES = {"taraweeh-3041": {888: 663.5, 895: 918.5}, "taraweeh-3044": {1346: 2446.4, 1350: 2634.1},
          "taraweeh-3056": {4646: 248.5, 4666: 667.7}, "taraweeh-3057": {5334: 5660.9, 5361: 5936.5}}
# Limites mal placées par l'alignement, relues mot à mot.
for u, c in {"taraweeh-3038": {641: 2309.0}, "taraweeh-3041": {900: 1017.5}, "taraweeh-3042": {1042: 1463.5}, "taraweeh-3043": {1236: 2369.2},
             "taraweeh-3045": {1365: 36.0}, "taraweeh-3046": {1557: 1893.0}}.items():
    COUPES.setdefault(u, {}).update(c)
# Le contrôle automatique les croyait fausses ; relues, elles commencent et finissent au bon verset.
RELUES = {"taraweeh-102.1", "taraweeh-122.0", "taraweeh-3044.3", "taraweeh-3046.0", "taraweeh-3046.1", "taraweeh-3057.1", "taraweeh-3057.2", "taraweeh-3057.11"}


def lieu(x):
    if x["id"] in LIEUX:
        return LIEUX[x["id"]]
    return "الحرم المكي" if x["y"] >= (1437 if x["id"].startswith("taraweeh") else 1441) else None


etape, dossiers = sys.argv[1], sys.argv[2:]
parts = dossiers.pop(0) + "/work/tranches" if etape == "finir" else None
d = json.load(open("Resources/dakheel.json", encoding="utf8"))
deja = [x for x in d["items"] if x.get("r")]
neufs, refus, demandes = [], [], []
Q = json.load(open("Resources/quran.json", encoding="utf8"))
CORAN = json.load(open(dossiers[0] + "/work/coran.json", encoding="utf8"))["data"]["surahs"]
HIZB = {h["id"]: sum(len(z["ayahs"]) for z in CORAN[:h["parts"][0]["s"] - 1]) + h["parts"][0]["a"] for h in Q["hizbs"]}

trouves = []
for dossier in dossiers:
    L = {x["id"]: x for x in json.load(open(f"{dossier}/work/liste.json", encoding="utf8"))}
    for x in json.load(open(f"{dossier}/dakheel.json", encoding="utf8"))["items"]:
        dur = json.load(open(f"{dossier}/work/asr/{x['u']}.json", encoding="utf8"))["dur"]
        trouves.append((L[x["u"]], x, dur))
# Les extraits avant les nuits entières : à passage égal, l'extrait choisi par le site reste.
trouves.sort(key=lambda a: a[1]["sz"])


def double(r, x, liste):
    for z in liste:
        if z["y"] != x["y"] or z.get("p") != lieu(x) or z["u"].split("-")[0] != x["id"].split("-")[0] and x["y"] > 1436:
            continue
        for q in z["r"]:
            commun = min(q[1], r[1]) - max(q[0], r[0]) + 1
            if commun > 0.5 * (r[1] - r[0] + 1):
                return z
    return None


for x, item, dur in trouves:
    u, url = x["id"], x.get("url") or f"{MEDIA}yaldosry-{x['id']}.mp3"
    if any(z["u"] == u for z in deja):
        refus.append((u, "déjà classée"))
        continue
    force = COUPES.get(u, {})
    lourd = item["sz"] > LEGER
    morceaux = []
    for r in item["r"]:
        # Un nouveau tirage a lieu à chaque hizb, et une sourate fait un bon morceau : un long passage d'une nuit s'y coupe.
        hz, v, t = ({int(h): z for h, z in r[4].items()} if len(r) > 4 else {}), r[0], force.get(r[0], r[2])
        points = sorted({**{HIZB[h]: z for h, z in hz.items()}, **({int(v): z for v, z in r[5].items()} if len(r) > 5 else {})}.items())
        for w, tc in sorted({**(dict(points) if lourd and r[3] - r[2] > 900 else {}), **{w: z for w, z in force.items() if r[0] < w <= r[1]}}.items()):
            if w in force or tc - t >= 60 and r[3] - tc >= 60 and not any(0 < abs(f - w) and t < tc and abs(z - tc) < 60 for f, z in force.items()):
                morceaux.append([v, w - 1, t, tc])
                v, t = w, tc
        morceaux.append([v, r[1], t, r[3]])
        for m in morceaux:
            garde = {h: z for h, z in hz.items() if m[0] < HIZB[h] <= m[1]}
            if garde and len(m) == 4:
                m.append(garde)
    runs = []
    for r in morceaux:
        z = None if r[0] in force else double(r, x, deja + neufs)
        if z:
            refus.append((u, f"{r[:2]} même passage que {z['u']}"))
        elif r[3] - r[2] < 45:
            refus.append((u, f"{r[:2]} trop court"))
        else:
            runs.append(r)
    if not runs:
        continue
    base = {"t": x["t"], "y": x["y"], **({"p": lieu(x)} if lieu(x) else {}), **({"yt": 1} if x.get("v") else {})}
    if not lourd:
        neufs.append({"u": u, **base, "sz": item["sz"], "r": runs, **({"f": x["url"]} if "url" in x else {})})
        continue
    for n, r in enumerate(runs):
        nom = f"{u}.{n}"
        a, b = max(0.0, r[2] - MARGE), min(dur, r[3] + MARGE)
        demandes.append({"u": nom, "url": url, "a": a, "b": b, "s": r[2], "e": min(dur, r[3]), "r": r[:2]})
        if etape == "preparer":
            neufs.append({"u": nom, "y": x["y"], "p": lieu(x), "r": [r[:4]], "sz": 0})
            continue
        q = json.load(open(f"{parts}/{nom}.json", encoding="utf8"))
        if min(q["ok"]) < 2 and nom not in RELUES or abs(q["dur"] - q["attendu"]) > 1.5:
            refus.append((nom, f"{r[:2]} contrôle : {q['ok']} {q['dur']}/{q['attendu']} | {q['tete']} … {q['queue']}"))
            continue
        k = q["t0"]
        neufs.append({"u": nom, **base, "sz": q["b"][1], "f": x.get("url") or u, "b": q["b"],
                      "r": [[r[0], r[1], round(r[2] - k, 2), round(min(r[3], dur) - k, 2)] + ([{h: round(t - k, 2) for h, t in r[4].items()}] if len(r) > 4 else [])]})
if etape == "preparer":
    json.dump(demandes, open("outils/tranches.json", "w", encoding="utf8", newline="\n"), ensure_ascii=False, indent=0)
    for r in refus:
        print("écartée", *r)
    print(len(neufs) - len(demandes), "fichiers légers,", len(demandes), "parts,", round(sum(x["b"] - x["a"] for x in demandes) / 60), "min, la plus longue", round(max(x["b"] - x["a"] for x in demandes) / 60))
    sys.exit()
pris = {x["u"] for x in neufs}
d["items"] = sorted(deja + neufs, key=lambda x: x["r"][0][0]) + [x for x in d["items"] if not x.get("r") and x["u"] not in pris]
d["detail"] = "تلاوات ياسر الدوسري في الصلوات: جامع الدخيل، وأشهر تلاواته في الحرم وغيره"
json.dump(d, open("Resources/dakheel.json", "w", encoding="utf8", newline="\n"), ensure_ascii=False, separators=(",", ":"))
for r in refus:
    print("écartée", *r)
print(len(neufs), "ajoutées,", sum(x["sz"] for x in neufs) // 1_000_000, "Mo, plus lourde", max(x["sz"] for x in neufs) // 1_000_000, "Mo ;", len(deja) + len(neufs), "classées")
