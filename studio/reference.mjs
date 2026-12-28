// Passe un enregistrement dans le moteur d'origine, pour comparer avec la version Swift.
// Entrée : float32 mono 48 kHz brut (ffmpeg -i voix.wav -ac 1 -ar 48000 -f f32le voix.f32)
// Usage : node studio/reference.mjs voix.f32 sortie.wav [space] [amount] [warm] [clear] [clean] [silence]
import fs from 'node:fs';
const src = fs.readFileSync(new URL('./dsp.js', import.meta.url), 'utf8');
const [, , entree, sortie, space = 'studio', amount = 66, warm = 1.5, clear = 1.5, clean = 'auto', silence = 0] = process.argv;
if (!entree || !sortie) { console.error('usage : node reference.mjs voix.f32 sortie.wav [space amount warm clear clean silence]'); process.exit(1); }
const { api } = new Function(src + ';return StudioDSP')()(() => {});
const b = fs.readFileSync(entree), raw = new Float32Array(b.buffer.slice(b.byteOffset, b.byteOffset + (b.length & ~3)));
const a = api.load({ raw, silence: +silence });
console.log('analyse', JSON.stringify(a));
const r = api.render({ params: { space, amount: +amount, warm: +warm, clear: +clear, clean: clean === 'auto' ? clean : +clean, start: a.start, end: a.end } });
fs.writeFileSync(sortie, Buffer.from(await r.blob.arrayBuffer()));
console.log('rendu', JSON.stringify({ duree: r.dur, lufs: r.lufs, crete: r.peak, limiteur: r.gr }));
