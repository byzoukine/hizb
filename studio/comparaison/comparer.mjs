// Compare le moteur Swift de l'app avec le moteur web, échantillon par échantillon.
// Usage : node studio/comparaison/comparer.mjs <programme swift> <dossier> [voix.wav en float32 mono 48 kHz]
import fs from 'node:fs';
import path from 'node:path';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
const run = promisify(execFile), SR = 48000, [, , prog, dir, wav] = process.argv;
const ici = path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1'));
let seed = 3; const rnd = () => { seed = (Math.imul(seed, 1664525) + 1013904223) | 0; return (seed >>> 0) / 4294967296 - 0.5; };

// Voix : celle du système si elle existe, sinon une voix calculée (glotte, formants, syllabes, sifflantes)
function lire(f) {
  const b = fs.readFileSync(f); let o = 12;
  while (b.toString('latin1', o, o + 4) !== 'data') o += 8 + b.readUInt32LE(o + 4);
  const n = Math.min(b.readUInt32LE(o + 4), b.length - o - 8) >> 2, x = new Float32Array(n);
  for (let i = 0; i < n; i++) x[i] = b.readFloatLE(o + 8 + i * 4); return x;
}
function calculee(sec) {
  const n = sec * SR, x = new Float32Array(n), F = [[700, 1200, 2600], [350, 2100, 2900], [400, 800, 2500]]; let ph = 0; const z = new Float64Array(6);
  for (let i = 0; i < n; i++) {
    const t = i / SR, syl = Math.floor(t / 0.55), u = (t / 0.55) % 1, pause = t % 7 > 6, f = F[syl % 3], e = pause ? 0 : Math.min(1, u * 12) * Math.min(1, (1 - u) * 6);
    ph += (125 + 20 * Math.sin(t * 1.3) + 3 * Math.sin(t * 33)) / SR; const g = ph % 1 < 0.6 ? Math.sin(Math.PI * (ph % 1) / 0.6) ** 2 - 0.3 : -0.3; let y = 0;
    f.forEach((c, k) => { const r = Math.exp(-Math.PI * 90 / SR), a = 2 * r * Math.cos(2 * Math.PI * c / SR), v = g * (1 - r) + a * z[2 * k] - r * r * z[2 * k + 1]; z[2 * k + 1] = z[2 * k]; z[2 * k] = v; y += v / (k + 1); });
    x[i] = 0.12 * e * y + (syl % 4 === 3 && u < 0.25 && !pause ? 0.05 * rnd() : 0);
  } return x;
}
const base = wav && fs.existsSync(wav) ? lire(wav) : calculee(20);
console.log('voix :', wav && fs.existsSync(wav) ? wav : 'calculée', (base.length / SR).toFixed(1), 's');
function prise(copies, bruit, echo, gain) {
  const L = 2 * SR + copies * base.length + SR, x = new Float32Array(L); let lp = 0;
  for (let c = 0; c < copies; c++) for (let i = 0; i < base.length; i++) x[2 * SR + c * base.length + i] = base[i] * gain;
  if (echo) for (const [d, g] of [[1511, 0.35], [2903, 0.3], [4507, 0.25], [7001, 0.2]]) for (let i = L - 1; i >= d; i--) x[i] += g * x[i - d];
  for (let i = 0; i < L; i++) { lp += 0.05 * (rnd() - lp); x[i] = Math.max(-1, Math.min(1, x[i] + bruit * (rnd() + 6 * lp))); }
  return x;
}
const cas = [
  ['defaut', prise(1, 0.002, false, 1), 'studio', 66, 1.5, 1.5, 'auto', 2],
  ['bruit-echo', prise(1, 0.02, true, 0.5), 'mosquee', 100, 3, 0, 'auto', 2],
  ['fort', prise(1, 0.01, true, 1), 'haram', 58, 0, 3, 3, 0],
  ['sans-nettoyage', prise(1, 0.004, false, 0.2), 'cabine', 45, -1, -1, 0, 2],
  ['sans-salle', prise(1, 0.004, false, 1), 'studio', 0, 1.5, 1.5, 1, 2],
  ['long', prise(Math.ceil(190 * SR / base.length), 0.004, true, 1), 'studio', 66, 1.5, 1.5, 'auto', 2],
];
let rate = 0;
await Promise.all([0, 1, 2].map(async w => { for (let i = w; i < cas.length; i += 3) {
  const [nom, x, ...p] = cas[i], f = path.join(dir, nom), a = p.map(String);
  fs.writeFileSync(f + '.f32', Buffer.from(x.buffer));
  const [js, sw] = await Promise.all([
    run('node', [path.join(ici, '..', 'reference.mjs'), f + '.f32', f + '-web.wav', ...a]),
    prog === '-' ? null : run(prog, [f + '.f32', f + '-app.wav', ...a]),
  ]);
  const [an, re] = js.stdout.trim().split('\n').map(l => JSON.parse(l.slice(l.indexOf('{')))), ref = { ...an, ...re };
  if (!sw) { console.log(nom, JSON.stringify(ref)); continue; }
  const app = JSON.parse(sw.stdout), A = fs.readFileSync(f + '-web.wav'), B = fs.readFileSync(f + '-app.wav');
  let s = 0, d = 0, m = 0; for (let o = 44; o + 2 < Math.min(A.length, B.length); o += 3) { const u = A.readIntLE(o, 3), v = B.readIntLE(o, 3), e = Math.abs(u - v); s += u * u; d += e * e; if (e > m) m = e; }
  const ecart = 10 * Math.log10((d + 1e-9) / s), ok = A.length === B.length && ecart < -60 && ['snr', 'start', 'end', 'bandwidth', 'peak', 'clip', 'duree', 'lufs', 'crete', 'limiteur'].every(k => Math.abs(ref[k] - app[k]) < 0.02);
  if (!ok) rate++;
  console.log(`${ok ? 'IDENTIQUE' : 'DIFFÉRENT'} ${nom} : écart ${ecart.toFixed(1)} dB, plus grand ${(20 * Math.log10((m + 1e-9) / 8388607)).toFixed(1)} dB, tailles ${A.length}/${B.length}, ${app.secondes.toFixed(1)} s\n   web ${JSON.stringify(ref)}\n   app ${sw.stdout.trim()}`);
} }));
if (rate) { console.log(rate + ' cas différents'); process.exit(1); }
