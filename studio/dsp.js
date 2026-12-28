/* Moteur audio du studio. Tourne dans un Worker (ou sur la page si le Worker est refusé).
   Tout est calculé à 48 kHz, en virgule flottante. */
function StudioDSP(post) {
  'use strict';
  const SR = 48000;
  const db = x => 10 * Math.log10(x + 1e-20);
  const lin = d => Math.pow(10, d / 20);
  const clamp = (x, a, b) => x < a ? a : x > b ? b : x;

  /* ---------- FFT complexe, radix-2, en place ---------- */
  const plans = {};
  function plan(n) {
    if (plans[n]) return plans[n];
    const cos = new Float64Array(n), sin = new Float64Array(n), rev = new Uint32Array(n), bits = Math.log2(n);
    // Facteurs rangés par étage (étage de demi-taille h : cases h à 2h), pour rester dans le cache
    for (let h = 1; h < n; h <<= 1) for (let k = 0; k < h; k++) { cos[h + k] = Math.cos(Math.PI * k / h); sin[h + k] = -Math.sin(Math.PI * k / h); }
    for (let i = 1; i < n; i++) rev[i] = (rev[i >> 1] >> 1) | ((i & 1) << (bits - 1));
    return plans[n] = { cos, sin, rev };
  }
  function fft(re, im, inv) {
    const n = re.length, { cos, sin, rev } = plan(n);
    for (let i = 0; i < n; i++) { const j = rev[i]; if (j > i) { let t = re[i]; re[i] = re[j]; re[j] = t; t = im[i]; im[i] = im[j]; im[j] = t; } }
    if (inv) { const t = re; re = im; im = t; }
    for (let a = 0; a < n; a += 4) {
      const r0 = re[a] + re[a + 1], r1 = re[a] - re[a + 1], r2 = re[a + 2] + re[a + 3], r3 = re[a + 2] - re[a + 3], i0 = im[a] + im[a + 1], i1 = im[a] - im[a + 1], i2 = im[a + 2] + im[a + 3], i3 = im[a + 2] - im[a + 3];
      re[a] = r0 + r2; im[a] = i0 + i2; re[a + 2] = r0 - r2; im[a + 2] = i0 - i2; re[a + 1] = r1 + i3; im[a + 1] = i1 - r3; re[a + 3] = r1 - i3; im[a + 3] = i1 + r3;
    }
    for (let h = 4; h < n; h <<= 1) for (let s = 0; s < n; s += 2 * h) for (let k = 0; k < h; k++) {
      const c = cos[h + k], d = sin[h + k], a = s + k, b = a + h, xr = re[b] * c - im[b] * d, xi = re[b] * d + im[b] * c;
      re[b] = re[a] - xr; im[b] = im[a] - xi; re[a] += xr; im[a] += xi;
    }
    if (inv) for (let i = 0; i < n; i++) { re[i] /= n; im[i] /= n; }
  }

  /* ---------- Filtres biquad (formules RBJ) ---------- */
  function biquad(type, f, q, g) {
    const w = 2 * Math.PI * f / SR, c = Math.cos(w), s = Math.sin(w), A = Math.pow(10, (g || 0) / 40), al = s / (2 * q), r = 2 * Math.sqrt(A) * al;
    let b0, b1, b2, a0, a1, a2;
    if (type === 'hp') { b0 = (1 + c) / 2; b1 = -(1 + c); b2 = b0; a0 = 1 + al; a1 = -2 * c; a2 = 1 - al; }
    else if (type === 'lp') { b0 = (1 - c) / 2; b1 = 1 - c; b2 = b0; a0 = 1 + al; a1 = -2 * c; a2 = 1 - al; }
    else if (type === 'pk') { b0 = 1 + al * A; b1 = -2 * c; b2 = 1 - al * A; a0 = 1 + al / A; a1 = -2 * c; a2 = 1 - al / A; }
    else if (type === 'ls') { b0 = A * (A + 1 - (A - 1) * c + r); b1 = 2 * A * (A - 1 - (A + 1) * c); b2 = A * (A + 1 - (A - 1) * c - r); a0 = A + 1 + (A - 1) * c + r; a1 = -2 * (A - 1 + (A + 1) * c); a2 = A + 1 + (A - 1) * c - r; }
    else { b0 = A * (A + 1 + (A - 1) * c + r); b1 = -2 * A * (A - 1 + (A + 1) * c); b2 = A * (A + 1 + (A - 1) * c - r); a0 = A + 1 - (A - 1) * c + r; a1 = 2 * (A - 1 - (A + 1) * c); a2 = A + 1 - (A - 1) * c - r; }
    return mk(b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0);
  }
  function mk(b0, b1, b2, a1, a2) {
    let z1 = 0, z2 = 0;
    return x => { const y = b0 * x + z1; z1 = b1 * x - a1 * y + z2; z2 = b2 * x - a2 * y; return y; };
  }
  // Pondération K, coefficients de l'ITU-R BS.1770 à 48 kHz
  function kFilter() {
    const a = mk(1.53512485958697, -2.69169618940638, 1.19839281085285, -1.69065929318241, 0.73248077421585);
    const b = mk(1, -2, 1, -1.99004745483398, 0.99007225036621);
    return x => b(a(x));
  }
  function loudnessMeter(ch) {
    const f = []; for (let c = 0; c < ch; c++) f.push(kFilter());
    const hop = SR / 10, e = []; let acc = 0, n = 0;
    return {
      push(l, r) { let v = f[0](l); acc += v * v; if (ch > 1) { v = f[1](r); acc += v * v; } if (++n === hop) { e.push(acc / hop); acc = 0; n = 0; } },
      value() {
        const b = []; for (let i = 3; i < e.length; i++) b.push((e[i] + e[i - 1] + e[i - 2] + e[i - 3]) / 4);
        const L = p => -0.691 + db(p), mean = a => a.reduce((x, y) => x + y, 0) / (a.length || 1);
        let g = b.filter(p => L(p) > -70); if (!g.length) return -70;
        const th = L(mean(g)) - 10; g = g.filter(p => L(p) > th);
        return L(mean(g));
      }
    };
  }
  function loudness(x, a, b) { const m = loudnessMeter(1); for (let i = a; i < b; i++) m.push(x[i]); return m.value(); }

  /* ---------- Analyse : bruit de la pièce, timbre de la voix, début et fin ---------- */
  const N = 2048, H = 512, K = N / 2 + 1;
  const win = new Float64Array(N); for (let i = 0; i < N; i++) win[i] = Math.sqrt(0.5 - 0.5 * Math.cos(2 * Math.PI * (i + 0.5) / N));

  function analyse(x, silence) {
    const frames = Math.max(1, Math.ceil(x.length / H)), re = new Float64Array(N), im = new Float64Array(N);
    const load = f => { const s = f * H - N / 2; for (let i = 0; i < N; i++) { const p = s + i; re[i] = p >= 0 && p < x.length ? x[p] * win[i] : 0; im[i] = 0; } fft(re, im); };
    const stride = Math.max(1, Math.floor(frames / 5000)), P = [], idx = [];
    const headEnd = silence ? Math.floor(silence * SR / H) - 2 : 0, headStart = Math.floor(0.35 * SR / H);
    const head = new Float64Array(K); let nh = 0;
    for (let f = 0; f < frames; f++) {
      const inHead = f >= headStart && f < headEnd;
      if (f % stride && !inHead) continue;
      load(f);
      const p = new Float32Array(K); for (let k = 0; k < K; k++) p[k] = re[k] * re[k] + im[k] * im[k];
      if (inHead) { nh++; for (let k = 0; k < K; k++) head[k] += p[k]; }
      if (f % stride === 0) { P.push(p); idx.push(f); }
    }
    // Plancher de bruit : 10e centile par bande, lissé dans le temps
    const noise = new Float64Array(K), M = P.length, sm = new Float32Array(M);
    for (let k = 0; k < K; k++) {
      let s = P[0][k]; const a = stride === 1 ? 0.75 : 0;
      for (let m = 0; m < M; m++) { s = a * s + (1 - a) * P[m][k]; sm[m] = s; }
      const so = Float32Array.from(sm).sort(); noise[k] = so[Math.floor(M * 0.1)] * (stride === 1 ? 1.6 : 6);
      if (nh > 20) { const h = head[k] / nh; noise[k] = h < noise[k] * 6 ? Math.max(h, noise[k] * 0.5) : noise[k]; }
    }
    for (let pass = 0; pass < 2; pass++) for (let k = 1; k < K - 1; k++) noise[k] = 0.25 * noise[k - 1] + 0.5 * noise[k] + 0.25 * noise[k + 1];
    // Activité vocale : énergie 100 Hz à 6 kHz par rapport au bruit
    const k0 = Math.round(100 * N / SR), k1 = Math.round(6000 * N / SR);
    let nb = 0; for (let k = k0; k <= k1; k++) nb += noise[k];
    const lev = P.map(p => { let e = 0; for (let k = k0; k <= k1; k++) e += p[k]; return db(e) - db(nb); });
    const so = [...lev].sort((a, b) => a - b), top = so[Math.floor(M * 0.95)], thr = clamp(top - 26, 6, 20);
    const speech = new Float64Array(K); let ns = 0; const act = [];
    P.forEach((p, m) => { if (lev[m] > Math.max(thr, top - 18)) { ns++; for (let k = 0; k < K; k++) speech[k] += p[k]; } if (lev[m] > thr && idx[m] >= headEnd) act.push(idx[m]); });
    for (let k = 0; k < K; k++) speech[k] /= ns || 1;
    // Début et fin : au moins 5 trames actives proches, pour ignorer un clic isolé
    const near = (i, d) => { for (let j = 1; j < 5; j++) { const q = i + d * j; if (q < 0 || q >= act.length || Math.abs(act[q] - act[i]) > 12 * stride) return false; } return true; };
    let a = 0, b = act.length - 1; while (a < b && !near(a, 1)) a++; while (b > a && !near(b, -1)) b--;
    const dur = x.length / SR;
    const start = act.length ? clamp(act[a] * H / SR - 0.25, 0, dur) : 0, end = act.length ? clamp(act[b] * H / SR + 0.45, 0, dur) : dur;
    // Largeur de bande réelle du micro (micro Bluetooth = 8 kHz ou moins)
    let bw = K - 1; const refHi = Math.max(...speech); while (bw > 50 && (speech[bw] < noise[bw] * 1.5 || speech[bw] < refHi * 1e-9)) bw--;
    let peak = 0, clip = 0; for (let i = 0; i < x.length; i++) { const v = Math.abs(x[i]); if (v > peak) peak = v; if (v > 0.985) clip++; }
    return { noise, speech, snr: top, start, end, bandwidth: bw * SR / N, peak: 20 * Math.log10(peak + 1e-9), clip, voiced: act.length > 5 };
  }

  /* ---------- Correction de timbre : spectre moyen de la voix (Byrne et al., 1994) + couleur studio ---------- */
  const TF = [80, 100, 125, 160, 200, 250, 315, 400, 500, 630, 800, 1000, 1250, 1600, 2000, 2500, 3150, 4000, 5000, 6300, 8000, 10000, 12500, 16000];
  const TL = [43.5, 54.4, 57.7, 56.8, 60.2, 60.3, 59, 62.1, 62.1, 60.5, 56.8, 53.7, 53, 52, 48.7, 48.1, 46.8, 45.6, 44.5, 44.3, 43.7, 43.4, 41.3, 40.7];
  // Couleur : creux du bas-médium et présence mesurés sur une récitation de studio, puis un peu d'air
  const TC = [0, 0, 0.5, 1.2, 1.4, 0.4, -2, -2.4, -1.6, -0.8, 0, 0.2, 0.5, 1.2, 1.2, 1.7, 1.7, 2, 1, 1, 1.2, 1.8, 2.4, 2.4];
  function autoEQ(an) {
    const band = TF.map(f => {
      const a = Math.max(1, Math.floor(f / 1.122 * N / SR)), b = Math.min(K - 1, Math.ceil(f * 1.122 * N / SR)); let s = 0, n = 0;
      for (let k = a; k <= b; k++) { s += Math.max(an.speech[k] - an.noise[k], 1e-12); n += an.noise[k]; }
      const w = (f * 0.2316) / ((b - a + 1) * SR / N);
      return { s: db(s * w), snr: db(s) - db(n) };
    });
    let d = TF.map((f, i) => TL[i] - band[i].s);
    const ref = TF.map((f, i) => i).filter(i => TF[i] >= 200 && TF[i] <= 4000), m = ref.reduce((a, i) => a + d[i], 0) / ref.length;
    d = d.map(v => v - m);
    // Lissage large (environ une octave) : on corrige le micro, pas la voix
    const sm = d.map((_, i) => { let a = 0, w = 0; d.forEach((v, j) => { const g = Math.exp(-((i - j) ** 2) / 8) * (band[j].snr > 3 ? 1 : 0.05); a += g * v; w += g; }); return a / w; });
    return sm.map((v, i) => {
      let g = clamp(v * 0.6, -6, 6);
      const room = clamp((band[i].snr - 4) / 12, 0, 1);
      if (TF[i] < 125) g = Math.min(g, 0);
      g += TC[i];
      return g > 0 ? Math.min(g * room, 6.5) : g;
    });
  }
  function curveToBins(g) {
    const out = new Float64Array(K);
    for (let k = 0; k < K; k++) {
      const f = Math.max(k * SR / N, 20); let i = 0; while (i < TF.length && TF[i] < f) i++;
      const v = i === 0 ? g[0] : i === TF.length ? g[TF.length - 1] : g[i - 1] + (g[i] - g[i - 1]) * Math.log(f / TF[i - 1]) / Math.log(TF[i] / TF[i - 1]);
      out[k] = lin(v);
    }
    return out;
  }

  /* ---------- Écho de la pièce : WPE (prédiction linéaire pondérée). Un filtre par bande, appris sur la prise :
     il soustrait ce qui revient des murs, sans masquer la voix. ---------- */
  const WD = 3, WL = 10, HOLD = 0.4, WK = Math.round(12000 * N / SR), WK0 = Math.round(100 * N / SR);
  function learnRoom(x, an, prog) {
    const T = Math.min(Math.floor((an.end - an.start) * SR / H), Math.floor(50 * SR / H)); if (T < 120) return null;
    const f0 = Math.floor((an.start + Math.max(0, (an.end - an.start - T * H / SR) / 2)) * SR / H), nk = WK - WK0;
    const Xr = new Float32Array(nk * T), Xi = new Float32Array(nk * T), re = new Float64Array(N), im = new Float64Array(N);
    for (let t = 0; t < T; t++) { const s = (f0 + t) * H - N / 2; for (let i = 0; i < N; i++) { const p = s + i; re[i] = p >= 0 && p < x.length ? x[p] * win[i] : 0; im[i] = 0; } fft(re, im); for (let k = 0; k < nk; k++) { Xr[k * T + t] = re[k + WK0]; Xi[k * T + t] = im[k + WK0]; } }
    const Gr = new Float32Array(nk * WL), Gi = new Float32Array(nk * WL), pw = new Float64Array(T), wt = new Float64Array(T), dr = new Float64Array(T), di = new Float64Array(T);
    const Rr = new Float64Array(WL * WL), Ri = new Float64Array(WL * WL), br = new Float64Array(WL), bi = new Float64Array(WL);
    for (let k = 0; k < nk; k++) {
      const o = k * T; let m = 0; for (let t = 0; t < T; t++) { dr[t] = Xr[o + t]; di[t] = Xi[o + t]; m += dr[t] * dr[t] + di[t] * di[t]; } m /= T;
      for (let it = 0; it < 3; it++) {
        for (let t = 0; t < T; t++) pw[t] = dr[t] * dr[t] + di[t] * di[t];
        for (let t = 0; t < T; t++) wt[t] = 1 / ((pw[Math.max(0, t - 1)] + pw[t] + pw[Math.min(T - 1, t + 1)]) / 3 + 0.01 * m + 1e-20);
        for (let a = 0; a < WL; a++) {
          let sr = 0, si = 0; for (let t = WD + WL; t < T; t++) { const q = o + t - WD - a, w = wt[t]; sr += w * (Xr[q] * Xr[o + t] + Xi[q] * Xi[o + t]); si += w * (Xi[q] * Xr[o + t] - Xr[q] * Xi[o + t]); } br[a] = sr; bi[a] = si;
          for (let b = 0; b <= a; b++) { sr = 0; si = 0; for (let t = WD + WL; t < T; t++) { const p = o + t - WD - a, q = o + t - WD - b, w = wt[t]; sr += w * (Xr[p] * Xr[q] + Xi[p] * Xi[q]); si += w * (Xi[p] * Xr[q] - Xr[p] * Xi[q]); } Rr[a * WL + b] = sr; Ri[a * WL + b] = si; Rr[b * WL + a] = sr; Ri[b * WL + a] = -si; }
        }
        let tr = 0; for (let a = 0; a < WL; a++) tr += Rr[a * WL + a]; for (let a = 0; a < WL; a++) Rr[a * WL + a] += tr / WL * 2e-3 + 1e-20;
        // Élimination de Gauss (matrice hermitienne définie positive)
        for (let c = 0; c < WL; c++) { const pr = Rr[c * WL + c], pi = Ri[c * WL + c], pm = pr * pr + pi * pi; for (let r = c + 1; r < WL; r++) { const ar = Rr[r * WL + c], ai = Ri[r * WL + c], fr = (ar * pr + ai * pi) / pm, fi = (ai * pr - ar * pi) / pm; for (let j = c; j < WL; j++) { const ur = Rr[c * WL + j], ui = Ri[c * WL + j]; Rr[r * WL + j] -= fr * ur - fi * ui; Ri[r * WL + j] -= fr * ui + fi * ur; } br[r] -= fr * br[c] - fi * bi[c]; bi[r] -= fr * bi[c] + fi * br[c]; } }
        for (let r = WL - 1; r >= 0; r--) { let sr = br[r], si = bi[r]; for (let j = r + 1; j < WL; j++) { sr -= Rr[r * WL + j] * br[j] - Ri[r * WL + j] * bi[j]; si -= Rr[r * WL + j] * bi[j] + Ri[r * WL + j] * br[j]; } const pr = Rr[r * WL + r], pi = Ri[r * WL + r], pm = pr * pr + pi * pi; br[r] = (sr * pr + si * pi) / pm; bi[r] = (si * pr - sr * pi) / pm; }
        for (let t = 0; t < T; t++) { let sr = Xr[o + t], si = Xi[o + t]; for (let l = 0; l < WL; l++) { const q = t - WD - l; if (q < 0) break; const ur = Xr[o + q], ui = Xi[o + q]; sr -= br[l] * ur + bi[l] * ui; si -= br[l] * ui - bi[l] * ur; } dr[t] = sr; di[t] = si; }
      }
      for (let l = 0; l < WL; l++) { Gr[k * WL + l] = br[l]; Gi[k * WL + l] = bi[l]; }
      if (k % 32 === 0) prog(k / nk);
    }
    return { Gr, Gi };
  }

  /* ---------- Bruit de fond : OM-LSA (Cohen), avec probabilité de présence de la voix.
     Les notes tenues sont protégées : l'écho n'est atténué que là où l'énergie retombe. ---------- */
  const CLEAN = [{ floor: 0, late: 0, room: 0 }, { floor: -10, late: 0, room: 0.7 }, { floor: -18, late: 0.6, room: 1 }, { floor: -28, late: 1.2, room: 1 }];
  const E1 = new Float64Array(600); // exp(0,5·E1(v)), v de 1e-4 à 1e2 en échelle log
  for (let i = 0; i < 600; i++) { const v = Math.pow(10, -4 + i / 100); let e; if (v < 1) { e = -0.5772156649 - Math.log(v); let t = 1; for (let n = 1; n < 25; n++) { t *= -v / n; e -= t / n; } } else { let c = 0; for (let n = 60; n > 0; n--) c = n / (1 + n / (v + c)); e = Math.exp(-v) / (v + c); } E1[i] = Math.exp(0.5 * e); }
  function clean(x, an, level, eq, prog, room) {
    const c = CLEAN[level], out = new Float32Array(x.length), frames = Math.ceil(x.length / H) + 3;
    const re = new Float64Array(N), im = new Float64Array(N), floor = lin(c.floor), lf = c.floor * 0.1151292546;
    const nz = Float64Array.from(an.noise, v => v * 1.15 + 1e-20), prevS = new Float64Array(K), G = new Float64Array(K).fill(1), xiS = new Float64Array(K), prio = new Float64Array(K), cum = new Float64Array(K + 1);
    const D = 5, hist = []; for (let i = 0; i < D; i++) hist.push(new Float64Array(K));
    const env = new Float64Array(K), decay = Math.pow(10, -6 * (D * H / SR) / 0.42), use = room && c.room ? c.room : 0, RB = WD + WL + 1, br = [], bi = [], er = new Float64Array(K), ei = new Float64Array(K); for (let i = 0; i < RB; i++) { br.push(new Float64Array(K)); bi.push(new Float64Array(K)); }
    const Xr = [new Float64Array(K), new Float64Array(K)], Xi = [new Float64Array(K), new Float64Array(K)];
    for (let f = 0; f < frames; f += 2) {
      for (let i = 0; i < N; i++) { const p = f * H - N / 2 + i, q = p + H; re[i] = p >= 0 && p < x.length ? x[p] * win[i] : 0; im[i] = q >= 0 && q < x.length ? x[q] * win[i] : 0; }
      fft(re, im);
      for (let k = 0; k < K; k++) { const j = (N - k) % N; Xr[0][k] = (re[k] + re[j]) / 2; Xi[0][k] = (im[k] - im[j]) / 2; Xr[1][k] = (im[k] + im[j]) / 2; Xi[1][k] = (re[j] - re[k]) / 2; }
      for (let t = 0; t < 2; t++) {
        const xr = Xr[t], xi = Xi[t], F = f + t, old = hist[F % D];
        if (use) {
          er.fill(0); ei.fill(0); br[F % RB].set(xr); bi[F % RB].set(xi);
          if (F >= RB) for (let l = 0; l < WL; l++) { const ur = br[(F - WD - l) % RB], ui = bi[(F - WD - l) % RB]; for (let k = WK0, o = l; k < WK; k++, o += WL) { const a = room.Gr[o], b = room.Gi[o]; er[k] += a * ur[k] + b * ui[k]; ei[k] += a * ui[k] - b * ur[k]; } }
          // Pleine correction quand le son retombe, retenue sur une note tenue ou une attaque
          for (let k = WK0; k < WK; k++) { const p = xr[k] * xr[k] + xi[k] * xi[k], w = use * (HOLD + (1 - HOLD) * clamp((old[k] / (p + 1e-20) - 0.8) / 1.5, 0, 1)); xr[k] -= er[k] * w; xi[k] -= ei[k] * w; }
        }
        if (level) {
          let e = 0, n = 0; for (let k = 5; k < 256; k++) { e += xr[k] * xr[k] + xi[k] * xi[k]; n += nz[k]; }
          const pf = clamp((db(e / (n + 1e-20)) - 1) / 5, 0, 1);
          for (let k = 0; k < K; k++) { const p = xr[k] * xr[k] + xi[k] * xi[k], q = 0.94 * prevS[k] / nz[k] + 0.06 * Math.max(p / nz[k] - 1, 0); prio[k] = Math.max(q, 0.003); xiS[k] = 0.7 * xiS[k] + 0.3 * prio[k]; cum[k + 1] = cum[k] + xiS[k]; }
          const local = (k, w) => { const a = Math.max(0, k - w), b = Math.min(K, k + w + 1); return clamp((db((cum[b] - cum[a]) / (b - a)) + 10) / 10, 0, 1); };
          for (let k = 0; k < K; k++) {
            const p = xr[k] * xr[k] + xi[k] * xi[k], g = p / nz[k], r = prio[k], v = Math.max(g * r / (1 + r), 1e-4);
            const g1 = Math.min(1, r / (1 + r) * E1[Math.min(599, Math.max(0, Math.round((Math.log10(v) + 4) * 100)))]);
            const q = Math.min(0.97, 1 - local(k, 1) * local(k, 15) * pf), pp = q >= 0.97 ? 0.02 : 1 / (1 + q / (1 - q) * (1 + r) * Math.exp(-Math.min(v, 60)));
            let gg = Math.exp(pp * Math.log(Math.max(g1, floor)) + (1 - pp) * lf);
            if (c.late) { const fall = clamp((old[k] / (p + 1e-20) - 2) / 5, 0, 1); if (fall) gg *= 1 - fall * (1 - Math.max(1 - c.late * decay * old[k] / (p + 1e-20), 0.4)); }
            prevS[k] = g1 * g1 * p; env[k] = 0.6 * env[k] + 0.4 * p; old[k] = env[k];
            gg = Math.max(gg, floor); G[k] = gg > G[k] ? 0.2 * G[k] + 0.8 * gg : 0.55 * G[k] + 0.45 * gg;
            // Suivi lent du bruit quand la voix est absente (ventilateur, circulation)
            if (pp < 0.1) nz[k] += 0.01 * (Math.min(p, nz[k] * 4) - nz[k]);
          }
        }
        for (let k = 0; k < K; k++) { const a = G[k] * eq[k]; xr[k] *= a; xi[k] *= a; }
      }
      for (let k = 0; k < K; k++) { const j = (N - k) % N, ar = Xr[0][k], ai = Xi[0][k], cr = Xr[1][k], ci = Xi[1][k]; re[k] = ar - ci; im[k] = ai + cr; if (j !== k) { re[j] = ar + ci; im[j] = -ai + cr; } }
      fft(re, im, true);
      for (let i = 0; i < N; i++) { const p = f * H - N / 2 + i, q = p + H; if (p >= 0 && p < out.length) out[p] += re[i] * win[i] / 2; if (q >= 0 && q < out.length) out[q] += im[i] * win[i] / 2; }
      if (f % 400 === 0) prog(f / frames);
    }
    return out;
  }

  /* ---------- Tranche de voix : filtres, égalisation du niveau, dé-esseur, compression douce ---------- */
  let stats = {};
  function strip(x, an, warm, clear) {
    const n = x.length, y = new Float32Array(n), L = loudness(x, Math.floor(an.start * SR), Math.floor(an.end * SR));
    const pre = lin(clamp(-20 - L, -30, 50));
    // Niveau lent (la main bouge, la tête tourne) : ±4 dB, figé pendant les silences
    const B = SR / 10, nb = Math.ceil(n / B), e = new Float64Array(nb);
    for (let i = 0; i < n; i++) { const v = x[i] * pre; e[(i / B) | 0] += v * v / B; }
    const ride = new Float64Array(nb + 1); let slow = -20, first = true;
    for (let i = 0; i < nb; i++) { const l = db(e[i]); if (l > -34) { slow = first ? l : slow + (l - slow) * 0.045; first = false; } ride[i] = clamp((-20 - slow) * 0.45, -4, 4); }
    ride[nb] = ride[nb - 1];
    const F = [biquad('hp', 75, 0.54), biquad('hp', 75, 1.31), biquad('ls', 210, 0.7, warm), biquad('pk', 320, 0.9, -warm * 0.25), biquad('pk', 3400, 0.8, clear * 0.7), biquad('hs', 9000, 0.7, clear)];
    const lp1 = biquad('lp', 5200, 0.5), hi2 = biquad('hp', 5200, 0.7), lp3 = biquad('lp', 6200, 0.5), hi4 = biquad('hp', 6200, 0.7);
    // Harmoniques : un peu de lampe dans le grave, un peu d'air au-dessus de 6 kHz (second ordre seulement, donc sans repliement)
    const wb = [biquad('hp', 110, 0.7), biquad('lp', 550, 0.7), biquad('hp', 180, 0.7)], ab = [biquad('hp', 3000, 0.7), biquad('lp', 8500, 0.7), biquad('hp', 6500, 0.7), biquad('hp', 6500, 0.7)];
    const kw = 0.05 + 0.02 * Math.max(0, warm), ka = 0.1 + 0.05 * Math.max(0, clear);
    const c = t => Math.exp(-1 / (t * SR));
    const eA = c(0.004), eR = c(0.06), dA = c(0.001), dR = c(0.05), a1 = c(0.03), r1 = c(0.4), a2 = c(0.005), r2 = c(0.13), sM = c(0.02);
    let eh = 1e-9, ef = 1e-9, dg = 0, eh2 = 1e-9, ef2 = 1e-9, dg2 = 0, r = 1e-9, g1 = 0, g2 = 0, ew = 1e-6, ea = 1e-6, s1 = 0, s2 = 0, sn = 0, m2 = 0; const rm = c(0.012);
    const knee = (l, th, ratio, w) => { const o = l - th; if (o <= -w / 2) return 0; const s = 1 - 1 / ratio; return o >= w / 2 ? s * o : s * (o + w / 2) ** 2 / (2 * w); };
    for (let i = 0; i < n; i++) {
      const q = i / B, j = q | 0, gr = ride[j] + (ride[j + 1] - ride[j]) * (q - j);
      let v = x[i] * pre * Math.exp(gr * 0.1151292546);
      v = F[3](F[2](F[1](F[0](v))));
      // Dé-esseur avant compression : seulement quand l'aigu dépasse sa part normale
      let lo = lp1(v), hi = v - lo, h = hi2(v), ph = h * h, pf = v * v;
      eh = ph > eh ? eA * eh + (1 - eA) * ph : eR * eh + (1 - eR) * ph; ef = pf > ef ? eA * ef + (1 - eA) * pf : eR * ef + (1 - eR) * pf;
      let over = 4.343 * Math.log((eh + 1e-12) / (ef + 1e-9)) + 6, want = ef > 1e-5 ? clamp(over * 0.7, 0, 6) : 0;
      dg = want > dg ? dA * dg + (1 - dA) * want : dR * dg + (1 - dR) * want;
      v = lo + hi * Math.exp(-dg * 0.1151292546);
      // Deux compresseurs doux en série : un lent pour le corps, un rapide pour les pointes
      r = rm * r + (1 - rm) * v * v; const l = 4.343 * Math.log(r + 1e-12);
      const w1 = knee(l, -23, 2, 10); g1 = w1 > g1 ? a1 * g1 + (1 - a1) * w1 : r1 * g1 + (1 - r1) * w1;
      const w2 = knee(l - g1, -17, 3, 8); g2 = w2 > g2 ? a2 * g2 + (1 - a2) * w2 : r2 * g2 + (1 - r2) * w2;
      if (l > -34) { s1 += g1; s2 += g2; sn++; if (g1 + g2 > m2) m2 = g1 + g2; }
      v *= Math.exp(-(g1 + g2) * 0.1151292546);
      const bw = wb[1](wb[0](v)), ba = ab[1](ab[0](v)); ew = Math.max(Math.abs(bw), sM * ew, 1e-5); ea = Math.max(Math.abs(ba), sM * ea, 1e-5);
      v += kw * wb[2](bw * bw / ew) + ka * ab[3](ab[2](ba * ba / ea));
      v = F[5](F[4](v));
      // Second dé-esseur, léger, après la mise en brillance
      lo = lp3(v); hi = v - lo; h = hi4(v); ph = h * h; pf = v * v;
      eh2 = ph > eh2 ? eA * eh2 + (1 - eA) * ph : eR * eh2 + (1 - eR) * ph; ef2 = pf > ef2 ? eA * ef2 + (1 - eA) * pf : eR * ef2 + (1 - eR) * pf;
      over = 4.343 * Math.log((eh2 + 1e-12) / (ef2 + 1e-9)) + 7; want = ef2 > 1e-5 ? clamp(over * 0.7, 0, 5) : 0;
      dg2 = want > dg2 ? dA * dg2 + (1 - dA) * want : dR * dg2 + (1 - dR) * want;
      y[i] = lo + hi * Math.exp(-dg2 * 0.1151292546);
    }
    stats = { slow: s1 / (sn || 1), fast: s2 / (sn || 1), max: m2 };
    const g = lin(-20 - loudness(y, Math.floor(an.start * SR), Math.floor(an.end * SR)));
    for (let i = 0; i < n; i++) y[i] *= g;
    return y;
  }

  /* ---------- Réverbérations : salle calculée (sources images) + queue dense par bandes ---------- */
  // rt : traîne principale ; near : couche courte qui colle à la voix (durée, niveau)
  const SPACES = {
    cabine: { rt: 0.4, near: [0.18, 0.6], pre: 0.006, build: 0.004, room: [3.4, 4.2, 2.6], early: 0.7, abs: 0.55, bands: [0.9, 1, 1, 1, 0.9, 0.7, 0.5], hp: 200, lp: 9000 },
    studio: { rt: 3, near: [0.8, 1.1], pre: 0.032, build: 0.015, room: [9, 13, 5], early: 0.4, abs: 0.35, bands: [0.75, 0.92, 1, 1, 0.9, 0.68, 0.42], hp: 260, lp: 8500 },
    mosquee: { rt: 3, near: [1.1, 0.8], pre: 0.035, build: 0.03, room: [16, 20, 7], early: 0.5, abs: 0.4, bands: [0.95, 1.05, 1, 1, 0.82, 0.58, 0.36], hp: 220, lp: 7000 },
    haram: { rt: 4.6, near: [1.6, 0.6], pre: 0.065, build: 0.07, room: [38, 52, 16], early: 0.4, abs: 0.3, bands: [0.95, 1.05, 1, 1, 0.75, 0.48, 0.28], hp: 240, lp: 6000 }
  };
  const irs = {};
  function makeIR(name) {
    if (irs[name]) return irs[name];
    const S = SPACES[name], len = Math.ceil((S.pre + S.rt * 1.05) * SR), n = 1 << Math.ceil(Math.log2(len + 1));
    let seed = 7; const rnd = () => { seed = (seed + 0x6D2B79F5) | 0; let t = Math.imul(seed ^ seed >>> 15, 1 | seed); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; };
    const gauss = () => Math.sqrt(-2 * Math.log(rnd() + 1e-12)) * Math.cos(2 * Math.PI * rnd());
    const cen = [125, 250, 500, 1000, 2000, 4000, 8000], ch = [];
    for (let c = 0; c < 2; c++) {
      const nr = new Float64Array(n), ni = new Float64Array(n); for (let i = 0; i < len; i++) nr[i] = gauss(); fft(nr, ni);
      const h = new Float64Array(n);
      cen.forEach((f, b) => {
        const re = new Float64Array(n), im = new Float64Array(n);
        for (let k = 1; k < n / 2; k++) {
          const o = Math.log2(k * SR / n / f); let w = Math.abs(o) < 1 ? Math.cos(o * Math.PI / 2) ** 2 : 0; if ((b === 0 && o < 0) || (b === 6 && o > 0)) w = 1;
          if (w) { re[k] = nr[k] * w; im[k] = ni[k] * w; re[n - k] = nr[n - k] * w; im[n - k] = ni[n - k] * w; }
        }
        fft(re, im, true); const a = -6.9078 / (S.rt * S.bands[b] * SR), a0 = -6.9078 / (S.near[0] * S.bands[b] * SR), p = Math.floor(S.pre * SR), p0 = Math.floor(S.pre * 0.35 * SR), bu = -1 / (S.build * SR), k1 = 1 / Math.sqrt(S.rt), k0 = S.near[1] / Math.sqrt(S.near[0]);
        for (let i = p0; i < len; i++) { const t0 = i - p0, t = i - p; h[i] += re[i] * (k0 * Math.exp(a0 * t0) * (1 - Math.exp(-t0 / 190)) + (t > 0 ? k1 * Math.exp(a * t) * (1 - Math.exp(bu * t)) : 0)); }
      });
      let et = 0; for (let i = 0; i < len; i++) et += h[i] * h[i];
      // Premières réflexions d'une vraie salle rectangulaire, légèrement diffusées
      const er = new Float64Array(n), [X, Y, Z] = S.room, s = [X * 0.47, Y * 0.3, 1.6], m = [X * 0.53 + (c ? 0.35 : -0.35), Y * 0.62, 1.7];
      const d0 = Math.hypot(s[0] - m[0], s[1] - m[1], s[2] - m[2]);
      for (let i = -2; i <= 2; i++) for (let j = -2; j <= 2; j++) for (let k = -2; k <= 2; k++) {
        const o = Math.abs(i) + Math.abs(j) + Math.abs(k); if (!o || o > 3) continue;
        const px = i % 2 ? (i + 1) * X - s[0] : i * X + s[0], py = j % 2 ? (j + 1) * Y - s[1] : j * Y + s[1], pz = k % 2 ? (k + 1) * Z - s[2] : k * Z + s[2];
        const d = Math.hypot(px - m[0], py - m[1], pz - m[2]), at = Math.round((d - d0) / 343 * SR), g = Math.pow(Math.sqrt(1 - S.abs), o) * d0 / d;
        for (let q = 0; q < 24; q++) { const p = at + Math.floor(rnd() * 190); if (p > 0 && p < len) er[p] += g * (rnd() < 0.5 ? -1 : 1) / 4.9; }
      }
      let ee = 0; for (let i = 0; i < len; i++) ee += er[i] * er[i];
      const ge = Math.sqrt(et / (ee + 1e-20)) * S.early; for (let i = 0; i < len; i++) h[i] += er[i] * ge;
      ch.push(h);
    }
    // Filtrage du retour et niveau calé pour une voix : réverbération à 100 % = même énergie que la voix
    const out = ch.map(h => { const a = biquad('hp', S.hp, 0.7), b = biquad('lp', S.lp, 0.6), o = new Float32Array(len); for (let i = 0; i < len; i++) o[i] = b(a(h[i])); const fo = Math.floor(0.05 * S.rt * SR); for (let i = 0; i < fo; i++) o[len - 1 - i] *= i / fo; return o; });
    const re = new Float64Array(n), im = new Float64Array(n); for (let i = 0; i < len; i++) { re[i] = out[0][i]; im[i] = out[1][i]; } fft(re, im);
    let num = 0, den = 0;
    for (let k = 1; k < n / 2; k++) { const fr = k * SR / n; if (fr < 80 || fr > 16000) continue; let i = 0; while (i < TF.length - 1 && TF[i] < fr) i++; const w = Math.pow(10, TL[i] / 10) / fr, j = n - k; num += w * (re[k] * re[k] + im[k] * im[k] + re[j] * re[j] + im[j] * im[j]) / 4; den += w; }
    const g = 1 / Math.sqrt(num / den); out.forEach(o => { for (let i = 0; i < len; i++) o[i] *= g; });
    return irs[name] = { L: out[0], R: out[1], len };
  }

  /* ---------- Convolution rapide, par blocs, stéréo en une seule FFT ---------- */
  function wetStream(x, a, b, name) {
    const ir = makeIR(name), n = 1 << Math.ceil(Math.log2(Math.max(ir.len * 2, 65536))), step = n - ir.len + 1;
    const hr = new Float64Array(n), hi = new Float64Array(n); for (let i = 0; i < ir.len; i++) { hr[i] = ir.L[i]; hi[i] = ir.R[i]; } fft(hr, hi);
    const re = new Float64Array(n), im = new Float64Array(n), tail = [new Float64Array(ir.len), new Float64Array(ir.len)]; let pos = a;
    return { step, next() {
      re.fill(0); im.fill(0); const m = Math.max(0, Math.min(step, b - pos)); for (let i = 0; i < m; i++) re[i] = x[pos + i]; pos += step;
      if (m) { fft(re, im); for (let k = 0; k < n; k++) { const r = re[k] * hr[k] - im[k] * hi[k]; im[k] = re[k] * hi[k] + im[k] * hr[k]; re[k] = r; } fft(re, im, true); }
      const L = new Float32Array(step), R = new Float32Array(step), T = ir.len - 1;
      for (let i = 0; i < T; i++) { re[i] += tail[0][i]; im[i] += tail[1][i]; }
      for (let i = 0; i < T; i++) { tail[0][i] = re[step + i]; tail[1][i] = im[step + i]; }
      for (let i = 0; i < step; i++) { L[i] = re[i]; R[i] = im[i]; }
      return { L, R };
    } };
  }

  /* ---------- Limiteur à crête vraie, avec anticipation ---------- */
  const OS = [1, 2, 3].map(p => { const h = []; for (let t = -5; t <= 6; t++) { const u = t - p / 4; h.push((Math.abs(u) < 1e-9 ? 1 : Math.sin(Math.PI * u) / (Math.PI * u)) * (0.5 + 0.5 * Math.cos(Math.PI * u / 6.5))); } return h; });
  function limiter(ceil) {
    const LA = 144, S = 512, M = S - 1, bl = new Float64Array(S), br = new Float64Array(S), hold = new Float64Array(S).fill(1);
    const rel = 1 - Math.exp(-1 / (0.09 * SR)); let i = 0, sum = LA, env = 1, cnt = 0;
    const o = { delay: LA + 5, l: 0, r: 0, min: 1, run(l, r) {
      bl[i & M] = l; br[i & M] = r;
      // crête entre échantillons, mesurée 6 échantillons en arrière
      let p = Math.max(Math.abs(bl[(i - 6) & M]), Math.abs(br[(i - 6) & M]));
      if (p > ceil * 0.5) for (const h of OS) { let a = 0, b = 0; for (let t = 0; t < 12; t++) { const q = (i - 11 + t) & M; a += bl[q] * h[t]; b += br[q] * h[t]; } p = Math.max(p, Math.abs(a), Math.abs(b)); }
      const g = p > ceil ? ceil / p : 1;
      if (g < 1 && g <= env * 1.04) { if (g < env) env = g; cnt = LA; } else if (cnt > 0) cnt--; else env += (1 - env) * rel;
      sum += env - hold[(i - LA) & M]; hold[i & M] = env;
      const k = Math.min(1, sum / LA), d = (i - LA - 5) & M; if (k < o.min) o.min = k; i++;
      o.l = bl[d] * k; o.r = br[d] * k;
    } };
    return o;
  }

  /* ---------- Rendu final : voix + salle, volume normalisé, WAV 24 bits ---------- */
  const TARGET = -16, CEIL = lin(-1.2);
  const wetDb = a => a <= 0 ? -120 : -20 + 0.25 * a;
  function wavHeader(frames, ch, bits) {
    const b = new DataView(new ArrayBuffer(44)), w = (o, s) => { for (let i = 0; i < s.length; i++) b.setUint8(o + i, s.charCodeAt(i)); }, ba = ch * bits / 8, size = frames * ba;
    w(0, 'RIFF'); b.setUint32(4, 36 + size, true); w(8, 'WAVEfmt '); b.setUint32(16, 16, true); b.setUint16(20, 1, true); b.setUint16(22, ch, true); b.setUint32(24, SR, true); b.setUint32(28, SR * ba, true); b.setUint16(32, ba, true); b.setUint16(34, bits, true); w(36, 'data'); b.setUint32(40, size, true); return b.buffer;
  }
  function mix(x, a, b, space, amount, prog) {
    const S = SPACES[space], gw = lin(wetDb(amount)), wet = amount > 0, tail = wet ? Math.floor(SR * Math.min(S.rt * 1.05 + S.pre, 5)) : 2400, total = b - a + tail;
    const cIn = Math.floor(0.02 * SR), cOut = Math.min(b - a, Math.floor(0.25 * SR));
    const src = x.slice(a, b); for (let i = 0; i < cIn && i < src.length; i++) src[i] *= i / cIn; for (let i = 0; i < cOut; i++) src[src.length - 1 - i] *= i / cOut;
    const short = total < SR * 150, cache = []; const at = Math.exp(-1 / (0.02 * SR)), rt = Math.exp(-1 / (0.25 * SR));
    const pass = (sink, p0, only) => {
      const w = wet ? wetStream(src, 0, src.length, space) : null, step = w ? w.step : 65536; let env = 0;
      for (let pos = 0, n = 0; pos < (only || total); pos += step, n++) {
        const c = w ? (cache[n] || w.next()) : null; if (short && c) cache[n] = c;
        const m = Math.min(step, total - pos);
        for (let i = 0; i < m; i++) {
          const d = pos + i < src.length ? src[pos + i] : 0, q = Math.abs(d); env = q > env ? at * env + (1 - at) * q : rt * env + (1 - rt) * q;
          // La salle s'efface un peu sous la voix et s'ouvre aux pauses : les lettres restent nettes
          const k = c ? gw * (1.12 - 0.4 * Math.min(1, env * 8)) : 0;
          sink(d + (c ? c.L[i] * k : 0), d + (c ? c.R[i] * k : 0));
        }
        if (!only) prog(p0 + (1 - p0) * pos / total);
      }
    };
    // Volume visé. Prise longue : l'apport de la salle est mesuré sur un extrait, la voix sur toute la durée
    const m1 = loudnessMeter(2), part = short ? 0 : SR * 60; pass((l, r) => m1.push(l, r), 0, part);
    let g; if (short) g = lin(TARGET - m1.value()); else { const seen = Math.min(src.length, wet ? Math.ceil(part / wetStream(src, 0, 0, space).step) * wetStream(src, 0, 0, space).step : Math.ceil(part / 65536) * 65536); g = lin(TARGET - (loudness(src, 0, src.length) + m1.value() - loudness(src, 0, seen))); } 
    const lim = limiter(CEIL), m2 = loudnessMeter(2), delay = lim.delay, CH = 1 << 16, parts = [], bins = 900, peaks = new Float32Array(bins); let buf = new Uint8Array(CH * 6), o = 0, n = 0, pk = 0;
    const out = (l, r) => {
      lim.run(l * g, r * g); const u = lim.l, v = lim.r; if (n++ < delay || n - delay > total) return;
      m2.push(u, v); const k = n - delay - 1, q = Math.max(Math.abs(u), Math.abs(v)), z = Math.min(bins - 1, Math.floor(k / total * bins)); if (q > peaks[z]) peaks[z] = q; if (q > pk) pk = q;
      for (let c = 0; c < 2; c++) { const t = Math.round(clamp(c ? v : u, -1, 1) * 8388607); buf[o++] = t & 255; buf[o++] = (t >> 8) & 255; buf[o++] = (t >> 16) & 255; }
      if (o === buf.length) { parts.push(buf); buf = new Uint8Array(CH * 6); o = 0; }
    };
    pass(out, short ? 0.4 : 0.1); for (let i = 0; i < delay; i++) out(0, 0);
    if (o) parts.push(buf.slice(0, o));
    return { blob: new Blob([wavHeader(total, 2, 24), ...parts], { type: 'audio/wav' }), peaks, dur: total / SR, lufs: m2.value(), peak: 20 * Math.log10(pk + 1e-9), gr: -20 * Math.log10(lim.min) };
  }
  // Version brute, seulement mise au même volume pour une comparaison honnête
  function rawWav(x, a, b, tail) {
    const L = loudness(x, a, b); let pk = 1e-9; for (let i = a; i < b; i++) pk = Math.max(pk, Math.abs(x[i]));
    const g = Math.min(lin(TARGET - 3 - L), 0.98 / pk), n = b - a, d = new Int16Array(n + tail); for (let i = 0; i < n; i++) d[i] = Math.round(clamp(x[a + i] * g, -1, 1) * 32767);
    return new Blob([wavHeader(n + tail, 1, 16), d], { type: 'audio/wav' });
  }

  /* ---------- MP3 ---------- */
  async function toMp3(blob, kbps, prog) {
    const L = globalThis.lamejs, enc = new L.Mp3Encoder(2, SR, kbps), out = [], F = 1152 * 40, total = (blob.size - 44) / 6;
    for (let p = 0; p < total; p += F) {
      const u = new Uint8Array(await blob.slice(44 + p * 6, 44 + Math.min(total, p + F) * 6).arrayBuffer()), n = u.length / 6, l = new Int16Array(n), r = new Int16Array(n);
      for (let i = 0; i < n; i++) { const o = i * 6; l[i] = (u[o + 1] | u[o + 2] << 8); r[i] = (u[o + 4] | u[o + 5] << 8); }
      const m = enc.encodeBuffer(l, r); if (m.length) out.push(new Uint8Array(m)); prog(p / total);
    }
    const e = enc.flush(); if (e.length) out.push(new Uint8Array(e));
    return new Blob(out, { type: 'audio/mpeg' });
  }

  /* ---------- État et messages ---------- */
  let T = null;
  const api = {
    ir(m) { const i = makeIR(m.space); return { L: i.L.slice(), R: i.R.slice() }; },
    load(m) {
      const x = m.raw instanceof Float32Array ? m.raw : new Float32Array(m.raw); T = { key: m.key, x, an: analyse(x, m.silence) };
      const a = T.an; return { snr: a.snr, start: a.start, end: a.end, bandwidth: a.bandwidth, peak: a.peak, clip: a.clip, voiced: a.voiced };
    },
    render(m) {
      const p = { ...m.params }, long = T.x.length > SR * 480; if (p.clean === 'auto') p.clean = T.an.snr > 40 ? 1 : T.an.snr > 22 ? 2 : 3;
      const stage = (s, a, b) => v => post({ progress: a + (b - a) * v, stage: s });
      const ck = String(p.clean), dk = [ck, p.warm, p.clear].join();
      if (T.dk !== dk) {
        if (T.ck !== ck) { T.dry = null; T.cl = null; if (p.clean && T.room === undefined) T.room = learnRoom(T.x, T.an, stage('clean', 0, 0.25)); T.cl = clean(T.x, T.an, p.clean, curveToBins(autoEQ(T.an)), stage('clean', 0.25, 0.45), T.room); T.ck = ck; }
        T.dry = strip(T.cl, T.an, p.warm, p.clear); T.dk = dk; if (long) { T.cl = null; T.ck = null; }
      }
      const a = Math.floor(p.start * SR), b = Math.max(a + 2400, Math.min(T.x.length, Math.floor(p.end * SR)));
      const r = mix(T.dry, a, b, p.space, p.amount, stage('mix', 0.5, 1));
      const rk = a + '-' + b; if (T.rk !== rk) { T.raw = rawWav(T.x, a, b, 0); T.rk = rk; }
      r.raw = T.raw; r.stats = stats; return r;
    },
    mp3(m) { return toMp3(m.wav, m.kbps, v => post({ progress: v, stage: 'mp3' })); },
    drop() { T = null; }
  };
  return { api, _t: { learnRoom, fft, loudness, analyse, autoEQ, clean, strip, makeIR, mix, SPACES, SR, TF } };
}
