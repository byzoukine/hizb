"""Tilawat de Yasser Ad-Dossari en prière (جامع الدخيل), du site yaldosry.com.

  lister  [max]         : liste des enregistrements, années du Dakheel   -> work/liste.json
  ecouter part parts    : reconnaissance vocale d'une part de la liste   -> work/asr/<id>.json
  aligner               : versets et instants de chaque morceau          -> Resources/dakheel.json
"""
import json, os, re, sys, time, urllib.request, html, subprocess, unicodedata
from collections import defaultdict

SITE = "https://yaldosry.com"
MEDIA = "https://media.altilawat.com/"
WORK = "work"
UA = {"User-Agent": "Mozilla/5.0 (hizb, usage prive)"}
# Imam du Dakheel jusqu'en 1440 (imam du Haram depuis 1441). Ramadan : certaines nuits au Haram à partir de 1436.
DERNIERE = 1440
AILLEURS = re.compile(r"الحرم|المسجد الحرام|مكة|المكي|النبوي|المدينة")


def get(url, tries=4):
    for k in range(tries):
        try:
            return urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=120).read()
        except Exception:
            if k == tries - 1:
                raise
            time.sleep(4 * (k + 1))


def lister(maxi=None):
    os.makedirs(WORK, exist_ok=True)
    out = []
    for section, motif in (("prayers", r"عام\s*(\d{4})"), ("taraweeh", r"رمضان\s*(\d{4})")):
        page = get(f"{SITE}/{section}").decode()
        cats = {}
        for href, txt in re.findall(r'href="([^"]*/%s/c/\d+)"[^>]*>(.*?)</a>' % section, page, re.S):
            t = html.unescape(re.sub(r"<[^>]+>", " ", txt))
            m = re.search(motif, t)
            if m:
                cats[href if href.startswith("http") else SITE + href] = int(m.group(1))
        vus = set(cats)

        def parcourir(url, year, contexte):
            try:
                page = get(url).decode()
            except Exception as e:
                print("absent", url, e, flush=True)
                return 0
            seen = set()
            for i, txt in re.findall(r'href="[^"]*/%s/(\d+)"[^>]*>(.*?)</a>' % section, page, re.S):
                t = " ".join(html.unescape(re.sub(r"<[^>]+>", " ", txt)).split())
                if not t or i in seen:
                    continue
                seen.add(i)
                if AILLEURS.search(t + " " + contexte):
                    continue
                out.append({"id": f"{section}-{i}", "t": t, "y": year})
            n = len(seen)
            # Sous-dossiers (nuits, parties) : même année.
            for href, txt in re.findall(r'href="([^"]*/%s/c/\d+)"[^>]*>(.*?)</a>' % section, page, re.S):
                u = href if href.startswith("http") else SITE + href
                if u in vus:
                    continue
                vus.add(u)
                n += parcourir(u, year, contexte + " " + " ".join(html.unescape(re.sub(r"<[^>]+>", " ", txt)).split()))
            return n

        for url, year in sorted(cats.items(), key=lambda x: x[1]):
            if year > DERNIERE:
                continue
            print(section, year, parcourir(url, year, ""), flush=True)
    if maxi:
        out = out[: int(maxi)]
    json.dump(out, open(f"{WORK}/liste.json", "w"), ensure_ascii=False)
    print("total", len(out))


def ecouter(part, parts):
    from faster_whisper import WhisperModel
    nom = os.environ.get("MODELE", "")
    model = WhisperModel(nom if nom and "/" not in nom else "modele", device="cpu", compute_type="int8", cpu_threads=os.cpu_count())
    liste = json.load(open(f"{WORK}/liste.json"))
    os.makedirs(f"{WORK}/asr", exist_ok=True)
    mine = [x for k, x in enumerate(liste) if k % parts == part]
    t0 = time.time()
    for n, it in enumerate(mine):
        dest = f"{WORK}/asr/{it['id']}.json"
        if os.path.exists(dest):
            continue
        mp3 = f"/tmp/{it['id']}.mp3"
        try:
            data = get(f"{MEDIA}yaldosry-{it['id']}.mp3")
        except Exception as e:
            json.dump({"err": repr(e)[:120]}, open(dest, "w"))
            continue
        open(mp3, "wb").write(data)
        try:
            import numpy as np
            pcm = subprocess.run(["ffmpeg", "-v", "error", "-i", mp3, "-ac", "1", "-ar", "16000", "-f", "f32le", "-"],
                                 capture_output=True, check=True).stdout
            audio = np.frombuffer(pcm, dtype=np.float32)
            segs, info = model.transcribe(audio, language="ar", word_timestamps=True, beam_size=1,
                                          vad_filter=os.environ.get("VAD") == "1", condition_on_previous_text=False,
                                          no_speech_threshold=None, log_prob_threshold=None, compression_ratio_threshold=None)
            words = [[round(w.start, 2), round(w.end, 2), w.word.strip()] for s in segs for w in (s.words or [])]
            json.dump({"size": len(data), "dur": round(info.duration, 2), "w": words}, open(dest, "w"), ensure_ascii=False)
        except Exception as e:
            json.dump({"err": repr(e)[:120]}, open(dest, "w"))
        os.remove(mp3)
        print(f"{n + 1}/{len(mine)} {it['id']} {time.time() - t0:.0f}s", flush=True)


# ---------- Alignement sur le texte du Coran ----------

HARAKAT = re.compile(r"[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED\u0640]")


def norm(w):
    w = HARAKAT.sub("", unicodedata.normalize("NFC", w))
    w = re.sub("[أإآٱ]", "ا", w).replace("ى", "ي").replace("ة", "ه").replace("ؤ", "و").replace("ئ", "ي").replace("ء", "")
    return re.sub(r"[^\u0621-\u064A]", "", w)


def coran():
    """Mots du Coran normalisés, avec leur verset en numérotation continue (1 à 6236)."""
    d = json.load(open(f"{WORK}/coran.json"))
    mots, verset, debut = [], [], {}
    v = 0
    for s in d["data"]["surahs"]:
        for a in s["ayahs"]:
            v += 1
            txt = a["text"]
            if a["numberInSurah"] == 1 and s["number"] not in (1, 9):
                txt = re.sub(r"^\S+\s+\S+\s+\S+\s+\S+\s*", "", txt) if norm(txt.split()[0]) == "بسم" else txt
            debut[v] = len(mots)
            for w in txt.split():
                n = norm(w)
                if n:
                    mots.append(n)
                    verset.append(v)
    debut[v + 1] = len(mots)
    return mots, verset, debut


def proche(a, b):
    if a == b:
        return True
    if abs(len(a) - len(b)) > 2 or min(len(a), len(b)) < 3:
        return False
    # Distance d'édition ≤ 1 (≤ 2 pour les mots longs).
    lim = 2 if max(len(a), len(b)) >= 7 else 1
    prev = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        cur = [i]
        for j, cb in enumerate(b, 1):
            cur.append(min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (ca != cb)))
        prev = cur
    return prev[-1] <= lim


def aligner():
    mots, verset, debut = coran()
    hizbs = json.load(open("Resources/quran.json"))["hizbs"]
    ayahs = [len(s["ayahs"]) for s in json.load(open(f"{WORK}/coran.json"))["data"]["surahs"]]
    def continu(s, a): return sum(ayahs[: s - 1]) + a
    debut_hizb = {h["id"]: continu(h["parts"][0]["s"], h["parts"][0]["a"]) for h in hizbs} if "parts" in hizbs[0] else {}
    tri = defaultdict(list)
    for p in range(len(mots) - 2):
        tri[(mots[p], mots[p + 1], mots[p + 2])].append(p)
    liste = {x["id"]: x for x in json.load(open(f"{WORK}/liste.json"))}
    res, stats = [], defaultdict(int)
    for f in sorted(os.listdir(f"{WORK}/asr")):
        rid = f[:-5]
        d = json.load(open(f"{WORK}/asr/{f}"))
        if "err" in d or rid not in liste:
            stats["erreur"] += 1
            continue
        W = [(s, e, norm(w)) for s, e, w in d["w"] if norm(w)]
        # Ancres : trois mots entendus de suite qui existent tels quels dans le Coran.
        anc = []
        for i in range(len(W) - 2):
            ps = tri.get((W[i][2], W[i + 1][2], W[i + 2][2]), [])
            if 0 < len(ps) <= 6:
                anc += [(i, p) for p in ps]
        anc.sort()
        # Plus longues chaînes d'ancres qui avancent ensemble dans l'audio et dans le texte.
        morceaux, libres = [], set(range(len(anc)))
        while True:
            best, prev = {}, {}
            idx = sorted(libres)
            for pos, k in enumerate(idx):
                i, p = anc[k]
                best[k], prev[k] = 1, None
                for j in reversed(idx[:pos]):
                    i2, p2 = anc[j]
                    if i - i2 > 40:
                        break
                    if 0 < i - i2 and 0 < p - p2 <= 2 * (i - i2) + 4 and best[j] + 1 > best[k]:
                        best[k], prev[k] = best[j] + 1, j
            if not best:
                break
            k = max(best, key=best.get)
            if best[k] < 8:
                break
            chaine = []
            while k is not None:
                chaine.append(k)
                k = prev[k]
            chaine.reverse()
            i0, p0 = anc[chaine[0]]
            i1, p1 = anc[chaine[-1]]
            for j in list(libres):
                if i0 <= anc[j][0] <= i1 + 2:
                    libres.discard(j)
            morceaux.append((i0, i1 + 2, p0, p1 + 2))
        runs = []
        for i0, i1, p0, p1 in sorted(morceaux):
            v0, v1 = verset[p0], verset[p1]
            # Un verset commencé tard ou fini tôt n'est pas gardé.
            if p0 - debut[v0] > 2:
                v0 += 1
            if debut[v1 + 1] - 1 - p1 > 2:
                v1 -= 1
            if v1 < v0 or v1 <= 7:  # الفاتحة de chaque rak'a : écartée
                continue
            couverts = sum(1 for p in range(debut[v0], debut[v1 + 1]) if any(proche(mots[p], W[i][2]) for i in range(max(0, i0 - 3), min(len(W), i1 + 4))))
            part = couverts / max(1, debut[v1 + 1] - debut[v0])
            if part < 0.7:
                stats["douteux"] += 1
                continue
            # Instants : début du premier mot du premier verset, fin du dernier mot du dernier verset.
            def instant(p, fin):
                for i in range(max(0, i0 - 3), min(len(W), i1 + 4)):
                    if proche(W[i][2], mots[p]):
                        return W[i][1] if fin else W[i][0]
                return None
            t0 = instant(debut[v0], False) or W[i0][0]
            t1 = instant(debut[v1 + 1] - 1, True) or W[min(i1, len(W) - 1)][1]
            cuts = {}
            for h, hv in debut_hizb.items():
                if v0 < hv <= v1:
                    t = instant(debut[hv], False)
                    if t:
                        cuts[h] = round(max(0, t - 0.3), 2)
            runs.append([v0, v1, round(max(0, t0 - 0.6), 2), round(t1 + 1.2, 2), cuts] if cuts else
                        [v0, v1, round(max(0, t0 - 0.6), 2), round(t1 + 1.2, 2)])
        if runs:
            it = liste[rid]
            res.append({"u": rid, "t": it["t"], "y": it["y"], "sz": d["size"], "r": runs})
            stats["gardé"] += 1
        else:
            stats["vide"] += 1
    json.dump({"name": "جامع الدخيل", "detail": "تلاوات ياسر الدوسري في الصلوات بجامع الدخيل بالرياض",
               "base": MEDIA + "yaldosry-", "items": res}, open("Resources/dakheel.json", "w"), ensure_ascii=False, separators=(",", ":"))
    print(dict(stats), "morceaux", sum(len(x["r"]) for x in res))


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "lister":
        lister(*sys.argv[2:])
    elif cmd == "ecouter":
        ecouter(int(sys.argv[2]), int(sys.argv[3]))
    elif cmd == "aligner":
        aligner()
