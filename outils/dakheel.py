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
            data = get(it.get("url") or f"{MEDIA}yaldosry-{it['id']}.mp3")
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

FATIHA = {"نعبد", "نستعين", "اهدنا", "المستقيم", "انعمت", "المغضوب", "الضالين"}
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
    debut_sourate = [continu(s + 1, 1) for s in range(1, len(ayahs))]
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
        morceaux, chaines, libres = [], {}, set(range(len(anc)))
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
            # Nouvelle rak'a : la Fatiha au milieu sépare deux passages.
            suites, courant = [], [chaine[0]]
            for a, b in zip(chaine, chaine[1:]):
                entre = {w for _, _, w in W[anc[a][0] + 3: anc[b][0]]}
                if len(entre & FATIHA) >= 3:
                    suites.append(courant)
                    courant = []
                courant.append(b)
            suites.append(courant)
            for c in suites:
                if len(c) >= 8:
                    (a0, b0), (a1, b1) = anc[c[0]], anc[c[-1]]
                    morceaux.append((a0, a1 + 2, b0, b1 + 2))
                    chaines[morceaux[-1]] = c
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
            # Le mot se cherche près de l'endroit attendu d'après les ancres : un mot courant revient souvent dans le passage.
            reperes = sorted({anc[j] for j in chaines[(i0, i1, p0, p1)]})
            def attendu(p):
                avant = max((a for a in reperes if a[1] <= p), default=reperes[0], key=lambda a: a[1])
                apres = min((a for a in reperes if a[1] >= p), default=reperes[-1], key=lambda a: a[1])
                if apres[1] == avant[1]:
                    return avant[0] + p - avant[1]
                return avant[0] + (p - avant[1]) * (apres[0] - avant[0]) / (apres[1] - avant[1]) if avant[1] <= p <= apres[1] else avant[0] + p - avant[1]
            def instant(p, fin):
                c = attendu(p)
                proches = [i for i in range(max(0, int(c) - 8), min(len(W), int(c) + 10)) if proche(W[i][2], mots[p])]
                if not proches:
                    return None
                i = min(proches, key=lambda i: abs(i - c))
                return W[i][1] if fin else W[i][0]
            t0 = instant(debut[v0], False) or W[i0][0]
            t1 = instant(debut[v1 + 1] - 1, True) or W[min(i1, len(W) - 1)][1]
            cuts = {}
            for h, hv in debut_hizb.items():
                if v0 < hv <= v1:
                    t = instant(debut[hv], False)
                    if t:
                        cuts[h] = round(max(0, t - 0.3), 2)
            sourates = {v: round(max(0, t - 0.3), 2) for v in debut_sourate if v0 < v <= v1 for t in [instant(debut[v], False) or W[max(0, min(len(W) - 1, round(attendu(debut[v]))))][0]]}
            runs.append([v0, v1, round(max(0, t0 - 0.6), 2), round(t1 + 1.2, 2), cuts, sourates])
        # Versets mal entendus entre deux morceaux d'une même rak'a : autant de mots que le texte en attend, sans Fatiha, et la suite est continue.
        unis = []
        for x in runs:
            if unis and unis[-1][1] < x[0] and x[2] > unis[-1][3] - 3:
                a = unis[-1]
                ta, tb = a[3] - 1.2, x[2] + 0.6
                entre = [w for s, _, w in W if ta <= s < tb]
                manque = debut[x[0]] - debut[a[1] + 1]
                if len(set(entre) & FATIHA) < 3 and manque and 0.5 * manque <= len(entre) <= 1.8 * manque + 4:
                    def estime(p):
                        return round(ta + (tb - ta) * (p - debut[a[1] + 1]) / manque, 2)
                    for h, hv in debut_hizb.items():
                        if a[1] < hv <= x[0]:
                            a[4][h] = estime(debut[hv])
                    for v in debut_sourate:
                        if a[1] < v <= x[0]:
                            a[5][v] = estime(debut[v])
                    a[1], a[3] = x[1], x[3]
                    a[4].update(x[4])
                    a[5].update(x[5])
                    stats["réunis"] += 1
                    continue
            unis.append(x)
        runs = [x if x[5] else x[:5] if x[4] else x[:4] for x in unis]
        if runs:
            it = liste[rid]
            res.append({"u": rid, "t": it["t"], "y": it["y"], "sz": d["size"], "r": runs})
            stats["gardé"] += 1
        else:
            stats["vide"] += 1
    json.dump({"name": "جامع الدخيل", "detail": "تلاوات ياسر الدوسري في الصلوات بجامع الدخيل بالرياض",
               "base": MEDIA + "yaldosry-", "items": res}, open("Resources/dakheel.json", "w"), ensure_ascii=False, separators=(",", ":"))
    print(dict(stats), "morceaux", sum(len(x["r"]) for x in res))


def trames(d):
    """Début de chaque trame MP3 : (instant, octet). Vaut aussi pour un débit variable."""
    L3 = {3: [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320], 0: [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160]}
    HZ = {3: [44100, 48000, 32000], 2: [22050, 24000, 16000], 0: [11025, 12000, 8000]}
    i = 10 + (d[6] << 21 | d[7] << 14 | d[8] << 7 | d[9]) if d[:3] == b"ID3" else 0
    t, out = 0.0, []
    while i + 4 < len(d):
        v, k, h = (d[i + 1] >> 3) & 3, d[i + 2] >> 4, (d[i + 2] >> 2) & 3
        if d[i] == 0xFF and d[i + 1] & 0xE0 == 0xE0 and v != 1 and (d[i + 1] >> 1) & 3 == 1 and 0 < k < 15 and h < 3:
            hz, n = HZ[v][h], 1152 if v == 3 else 576
            out.append((t, i))
            i += n // 8 * L3[3 if v == 3 else 0][k] * 1000 // hz + ((d[i + 2] >> 1) & 1)
            t += n / hz
        else:
            i += 1
    return out


def tranches(part, parts):
    """Octets de chaque part d'une nuit entière, puis contrôle : la part seule doit commencer et finir par les bons versets."""
    import bisect
    import numpy as np
    from faster_whisper import WhisperModel
    model = WhisperModel("modele", device="cpu", compute_type="int8", cpu_threads=os.cpu_count())
    mots, verset, debut = coran()
    par = defaultdict(list)
    for x in json.load(open("outils/tranches.json")):
        par[x["url"]].append(x)
    os.makedirs(f"{WORK}/tranches", exist_ok=True)
    def entendu(pcm):
        segs, _ = model.transcribe(pcm, language="ar", beam_size=1, condition_on_previous_text=False, no_speech_threshold=None,
                                   log_prob_threshold=None, compression_ratio_threshold=None)
        return [norm(w) for s in segs for w in s.text.split() if norm(w)]
    for n, url in enumerate(sorted(par)):
        if n % parts != part:
            continue
        d = get(url)
        T = trames(d)
        if any(m in d[T[0][1]: T[1][1]] for m in (b"Xing", b"Info", b"VBRI")):
            T = T[1:]  # cette première trame annonce la durée de la nuit entière
        ts = [t for t, _ in T]
        for x in par[url]:
            i0, i1 = max(0, bisect.bisect_right(ts, x["a"]) - 1), min(len(T) - 1, bisect.bisect_left(ts, x["b"]))
            o0, o1 = T[i0][1], T[i1][1] if x["b"] < ts[-1] else len(d)
            bout = urllib.request.urlopen(urllib.request.Request(url, headers={**UA, "Range": f"bytes={o0}-{o1 - 1}"}), timeout=120).read()
            pcm = np.frombuffer(subprocess.run(["ffmpeg", "-v", "error", "-f", "mp3", "-i", "pipe:0", "-ac", "1", "-ar", "16000", "-f", "f32le", "-"],
                                               input=bout, capture_output=True).stdout, dtype=np.float32)
            dur = len(pcm) / 16000
            s, e = x["s"] - ts[i0], x["e"] - ts[i0]
            tete, queue = entendu(pcm[int(s * 16000): int((s + 28) * 16000)]), entendu(pcm[int(max(0, e - 28) * 16000): int(e * 16000)])
            A, Z = mots[debut[x["r"][0]]:][:4], mots[:debut[x["r"][1] + 1]][-4:]
            ok = [sum(any(proche(m, w) for w in tete[:9]) for m in A), sum(any(proche(m, w) for w in queue[-9:]) for m in Z)]
            res = {"u": x["u"], "b": [o0, o1 - o0], "t0": round(ts[i0], 2), "dur": round(dur, 2), "attendu": round(ts[min(i1, len(ts) - 1)] - ts[i0], 2), "ok": ok,
                   "tete": " ".join(tete[:9]), "queue": " ".join(queue[-9:])}
            json.dump(res, open(f"{WORK}/tranches/{x['u']}.json", "w"), ensure_ascii=False)
            print(x["u"], x["r"], ok, res["dur"], res["attendu"], flush=True)


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "lister":
        lister(*sys.argv[2:])
    elif cmd == "ecouter":
        ecouter(int(sys.argv[2]), int(sys.argv[3]))
    elif cmd == "aligner":
        aligner()
    elif cmd == "tranches":
        tranches(int(sys.argv[2]), int(sys.argv[3]))


# ---------- D'après les titres (sans reconnaissance vocale du texte entier) ----------

PARTIEL = re.compile(r"من سور|ماتيسر|ما تيسر|اواخر|اوايل|استفتاح|بدايه|خواتيم|فواتح|مقطع|مقاطع|ايات|ايه|جز|ختام|اول|اخر|بعض|اجزا")


def chiffres(t):
    return t.translate(str.maketrans("٠١٢٣٤٥٦٧٨٩", "0123456789"))


def titres():
    d = json.load(open(f"{WORK}/coran.json"))["data"]["surahs"]
    noms = []
    for s in d:
        n = norm(s["name"]).replace("سوره", "", 1)
        noms.append((n, s["number"], len(s["ayahs"])))
    noms.sort(key=lambda x: -len(x[0]))
    debut = [0]
    for s in d:
        debut.append(debut[-1] + len(s["ayahs"]))
    out = {}
    for it in json.load(open(f"{WORK}/liste.json")):
        t = chiffres(it["t"])
        t = re.sub(r"\d{1,2}\s*[-/]\s*\d{1,2}\s*[-/]\s*\d{2,4}", " ", t)  # dates
        t = re.sub(r"\b1[34]\d\d\b", " ", t)  # années
        mots = [norm(w) for w in t.split()]
        trouve = []
        for k, w in enumerate(mots):
            if w in ("سوره", "سورتي", "لسوره", "بسوره") and k + 1 < len(mots):
                suite = "".join(mots[k + 1: k + 3])
                for n, num, cnt in noms:
                    if suite.startswith(n) or mots[k + 1] == n:
                        trouve.append((num, cnt, k))
                        break
        info = {"s": trouve[0][0]} if trouve else {}
        # Une deuxième sourate nommée sans le mot « سورة » : « سورة السجدة و الإنسان ».
        autres = sum(1 for w in mots if len(w) > 3 and any(w == n for n, _, _ in noms))
        if len(trouve) == 1 and "سورتي" not in t and autres <= 1:
            num, cnt, k = trouve[0]
            apres = " ".join(t.split()[k + 1:])
            m = re.search(r"(\d{1,3})\s*(?:-|–|ـ|إلى|الى|حتى)\s*(\d{1,3})", apres)
            if m and 1 <= int(m.group(1)) <= int(m.group(2)) <= cnt:
                info["r"] = [debut[num - 1] + int(m.group(1)), debut[num - 1] + int(m.group(2))]
            elif not m and not re.search(r"\d", apres.split("-")[0]) and not PARTIEL.search(norm_phrase(t)) and "(" not in t:
                info["r"] = [debut[num - 1] + 1, debut[num]]
        out[it["id"]] = info
    json.dump(out, open(f"{WORK}/titres.json", "w"), ensure_ascii=False)
    print("titres", len(out), "avec sourate", sum(1 for v in out.values() if "s" in v), "avec versets", sum(1 for v in out.values() if "r" in v))
    for k, v in list(out.items())[:400]:
        if "r" in v:
            print("  ", k, v["r"], next(x["t"] for x in json.load(open(f"{WORK}/liste.json")) if x["id"] == k)[:70])


def norm_phrase(t):
    return " ".join(norm(w) for w in t.split())


def debuts(part, parts):
    """Pour les morceaux identifiés par leur titre : durée, et fin de la Fatiha si le fichier commence par elle."""
    from faster_whisper import WhisperModel
    nom = os.environ.get("MODELE", "")
    model = WhisperModel(nom if nom and "/" not in nom else "modele", device="cpu", compute_type="int8", cpu_threads=os.cpu_count())
    ti = json.load(open(f"{WORK}/titres.json"))
    ids = sorted(k for k, v in ti.items() if "r" in v)
    os.makedirs(f"{WORK}/debuts", exist_ok=True)
    import numpy as np
    for n, rid in enumerate(ids):
        if n % parts != part:
            continue
        dest = f"{WORK}/debuts/{rid}.json"
        mp3 = f"/tmp/{rid}.mp3"
        try:
            data = get(f"{MEDIA}yaldosry-{rid}.mp3")
            open(mp3, "wb").write(data)
            dur = float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", mp3],
                                       capture_output=True, text=True).stdout.strip() or 0)
            pcm = subprocess.run(["ffmpeg", "-v", "error", "-t", "100", "-i", mp3, "-ac", "1", "-ar", "16000", "-f", "f32le", "-"],
                                 capture_output=True, check=True).stdout
            segs, _ = model.transcribe(np.frombuffer(pcm, dtype=np.float32), language="ar", word_timestamps=True, beam_size=1,
                                       condition_on_previous_text=False, no_speech_threshold=None,
                                       log_prob_threshold=None, compression_ratio_threshold=None)
            words = [(w.start, w.end, norm(w.word)) for s in segs for w in (s.words or [])]
            fatiha = sum(1 for _, _, w in words[:60] if w in ("الحمد", "العالمين", "الدين", "نعبد", "نستعين", "المستقيم", "المغضوب", "الضالين"))
            fin = None
            if fatiha >= 3:
                for s, e, w in words:
                    if proche(w, "الضالين") or w in ("امين", "امين"):
                        fin = e
                json.dump({"size": len(data), "dur": dur, "start": round(fin + 0.4, 2) if fin else None, "fatiha": fatiha}, open(dest, "w"))
            else:
                json.dump({"size": len(data), "dur": dur, "start": None, "fatiha": fatiha}, open(dest, "w"))
        except Exception as e:
            json.dump({"err": repr(e)[:120]}, open(dest, "w"))
        if os.path.exists(mp3):
            os.remove(mp3)
        print(n, rid, flush=True)


def assembler():
    d = json.load(open(f"{WORK}/coran.json"))["data"]["surahs"]
    mots = []
    for s in d:
        for a in s["ayahs"]:
            mots.append(len(a["text"].split()))
    qdc = json.load(open("outils/qdc.json"))
    debut = [0]
    for s in d:
        debut.append(debut[-1] + len(s["ayahs"]))
    def murattal(v0, v1):
        """Durée des versets dans le مرتل du cheikh, d'après ses repères."""
        tot = 0.0
        for s in range(1, 115):
            a, b = max(v0, debut[s - 1] + 1), min(v1, debut[s])
            if a <= b:
                q = qdc[str(s)]
                m = q["marks"] + [q["length"]]
                tot += m[b - debut[s - 1]] - m[a - 1 - debut[s - 1]]
        return tot
    ti = json.load(open(f"{WORK}/titres.json"))
    liste = json.load(open(f"{WORK}/liste.json"))
    items, stats = [], defaultdict(int)
    for it in liste:
        if it["y"] < 1430:  # enregistrements anciens écartés
            continue
        v = ti.get(it["id"], {})
        e = {"u": it["id"], "t": it["t"], "y": it["y"]}
        if "s" in v:
            e["s"] = v["s"]
        p = f"{WORK}/debuts/{it['id']}.json"
        if "r" in v and os.path.exists(p):
            x = json.load(open(p))
            if "err" in x:
                stats["absent"] += 1
                continue
            e["sz"] = x["size"]
            start = x["start"] if x["start"] is not None else -1
            if x["fatiha"] >= 3 and x["start"] is None:
                stats["fatiha sans fin"] += 1
            else:
                ratio = (x["dur"] - max(0, start)) / max(1, murattal(*v["r"]))
                if 0.7 <= ratio <= 2.3:
                    e["r"] = [[v["r"][0], v["r"][1], start, -1]]
                    stats["classés"] += 1
                else:
                    stats["durée incohérente"] += 1
        if "r" not in e:
            e["sz"] = e.get("sz", 0)
            stats["à classer"] += 1
        items.append(e)
    json.dump({"name": "جامع الدخيل", "detail": "تلاوات ياسر الدوسري في الصلوات بجامع الدخيل بالرياض",
               "base": MEDIA + "yaldosry-", "items": items}, open("Resources/dakheel.json", "w"), ensure_ascii=False, separators=(",", ":"))
    print(dict(stats))


if __name__ == "__main__" and sys.argv[1] in ("titres", "debuts", "assembler"):
    {"titres": titres, "assembler": assembler}.get(sys.argv[1], lambda: debuts(int(sys.argv[2]), int(sys.argv[3])))()
