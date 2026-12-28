{
'use strict';
const $ = id => document.getElementById(id), SR = 48000, SILENCE = 2, MAX = 15 * 60;
const fmt = s => { s = Math.max(0, Math.floor(s + .05)); return Math.floor(s / 60) + ':' + String(s % 60).padStart(2, '0'); };
const say = t => { $('say').textContent = t; };

/* ---------- Moteur audio dans un Worker, sinon sur la page ---------- */
const code = $('lame').textContent + '\n;globalThis.lamejs=lamejs;\n' + $('dsp').textContent;
const boot = `;let id=0;const D=StudioDSP(m=>postMessage({id,...m}));onmessage=async e=>{id=e.data.id;try{postMessage({id,ok:await D.api[e.data.cmd](e.data)})}catch(x){postMessage({id,err:String(x&&x.message||x)})}}`;
let worker = null, local = null, seq = 0, onProg = () => {}; const calls = new Map();
function useLocal() { if (!local) local = new Function(code + `;return StudioDSP`)()(m => onProg(m)); return local; }
try {
  worker = new Worker(URL.createObjectURL(new Blob([code + boot], { type: 'text/javascript' })));
  worker.onmessage = e => { const m = e.data; if (m.stage) return onProg(m); const c = calls.get(m.id); calls.delete(m.id); if (c) m.err ? c.no(new Error(m.err)) : c.ok(m.ok); };
  worker.onerror = e => { e.preventDefault?.(); worker = null; for (const [, c] of calls) c.retry(); calls.clear(); };
} catch { worker = null; }
let chain = Promise.resolve();
const ask = (cmd, data = {}) => chain = chain.catch(() => {}).then(() => new Promise((ok, no) => {
  const retry = () => setTimeout(async () => { try { ok(await useLocal().api[cmd](data)); } catch (e) { no(e); } }, 30);
  if (!worker) return retry(); const id = ++seq; calls.set(id, { ok, no, retry }); worker.postMessage({ id, cmd, ...data });
}));

/* ---------- Mémoire : prises et réglages ---------- */
const db = new Promise(ok => { try { const r = indexedDB.open('studio-recitation', 1); r.onupgradeneeded = () => r.result.createObjectStore('takes', { keyPath: 'id' }); r.onsuccess = () => ok(r.result); r.onerror = () => ok(null); } catch { ok(null); } });
const store = async (mode, fn) => { const d = await db; if (!d) return null; return new Promise(ok => { try { const t = d.transaction('takes', mode), r = fn(t.objectStore('takes')); t.oncomplete = () => ok(r.result ?? true); t.onerror = t.onabort = () => ok(null); } catch { ok(null); } }); };
const DEF = { space: 'studio', amount: 66, warm: 1.5, clear: 1.5, clean: 'auto' };
let P = { ...DEF }; try { P = { ...DEF, ...JSON.parse(localStorage.getItem('studio-reglages-2') || '{}') }; } catch {}
const keep = () => { try { localStorage.setItem('studio-reglages-2', JSON.stringify(P)); } catch {} };

/* ---------- Formes de l'app الحزب : arche, étoile, médaillon (Ornaments.swift) ---------- */
const arch = (i, z) => { const l = 14 + i, r = 326 - i, t = 10 + i * 1.45, q = 176 + i * .35; return `M${r} 396V${q}C${r} ${104 + i * .6} ${246 - i * .3} ${78 + i} 170 ${t}C${94 + i * .3} ${78 + i} ${l} ${104 + i * .6} ${l} ${q}V396${z ? 'Z' : ''}`; };
const star = (c, R) => 'M' + Array.from({ length: 16 }, (_, i) => { const a = i * Math.PI / 8, q = i % 2 ? R * .83 : R; return `${(c + q * Math.sin(a)).toFixed(2)} ${(c - q * Math.cos(a)).toFixed(2)}`; }).join('L') + 'Z';
const icon = n => `<svg class="ic" aria-hidden="true"><use href="#i-${n}"/></svg>`;
$('arch').innerHTML = `<defs><radialGradient id="gl" gradientUnits="userSpaceOnUse" cx="170" cy="372" r="329"><stop offset="0" stop-color="#ffd98a" stop-opacity=".5"/><stop offset=".3" stop-color="#ffd98a" stop-opacity=".18"/><stop offset=".65" stop-color="#2a2620" stop-opacity=".35"/><stop offset="1" stop-color="#2a2620" stop-opacity=".5"/></radialGradient><radialGradient id="lp"><stop offset="0" stop-color="#ffd98a" stop-opacity=".3"/><stop offset="1" stop-color="#ffd98a" stop-opacity="0"/></radialGradient><linearGradient id="fd" x2="0" y2="1"><stop offset=".78" stop-color="#fff"/><stop offset="1" stop-color="#000"/></linearGradient><mask id="mk"><rect x="-10" y="-10" width="360" height="410" fill="url(#fd)"/></mask></defs>
<g mask="url(#mk)"><path d="${arch(12, 1)}" fill="#1f1d1a"/><path d="${arch(25, 1)}" fill="#0b0b0c"/><path d="${arch(25, 1)}" fill="url(#gl)"/><path d="${arch(12)}" fill="none" stroke="#e3c27a" stroke-opacity=".38"/><path d="${arch(25)}" fill="none" stroke="#e3c27a" stroke-width="1.6"/></g><ellipse class="lamp" cx="170" cy="285" rx="136" ry="103" fill="url(#lp)"/><g id="beads"></g>`;
{ const p = document.createElementNS('http://www.w3.org/2000/svg', 'path'); p.setAttribute('d', arch(0)); const L = p.getTotalLength(); $('beads').innerHTML = Array.from({ length: 60 }, (_, h) => { const q = p.getPointAtLength((h + .5) / 60 * L); return `<circle cx="${q.x.toFixed(1)}" cy="${q.y.toFixed(1)}" r="3"/>`; }).join(''); }
const beads = [...$('beads').children];
// Les 60 perles montent des deux côtés avec la voix ; la pointe rougit si le micro sature
const light = (v, hot) => beads.forEach((c, i) => { const d = Math.min(i, 59 - i), on = v * 30 > d + .3; c.setAttribute('r', on ? 4 : 3); c.setAttribute('class', on ? (hot && d > 24 ? 'hot' : 'on') : ''); });
const medal = (b, n) => { b.innerHTML = `<svg viewBox="0 0 148 148" aria-hidden="true"><circle class="glow" cx="74" cy="74" r="62"/><circle class="ring" cx="74" cy="74" r="66.600"/><path class="star" d="${star(74, 57)}"/><path class="star2" d="${star(74, 49.600)}"/></svg><b>${icon(n)}</b>`; };
const face = (b, n, live, label) => { b.querySelector('b use').setAttribute('href', '#i-' + n); b.classList.toggle('live', live); b.setAttribute('aria-label', label); };
medal($('rec'), 'mic'); medal($('go'), 'play');

/* ---------- Enregistrement : PCM brut, sans passer par un codec ---------- */
const TAP = `registerProcessor('tap',class extends AudioWorkletProcessor{constructor(){super();this.b=new Float32Array(2048);this.n=0}process(i){const c=i[0];if(c&&c[0]){let a=c[0];if(c[1]&&a[0]===0&&a[64]===0)a=c[1];this.b.set(a,this.n);this.n+=a.length;if(this.n>=2048){this.port.postMessage(this.b.slice(0));this.n=0}}return true}})`;
let R = null, monOn = false; $('pause').lastElementChild.id = 'pauseT';
const session = t => { try { if (navigator.audioSession) navigator.audioSession.type = t; } catch {} };
async function openMic() {
  const off = { echoCancellation: false, noiseSuppression: false, autoGainControl: false, voiceIsolation: false, channelCount: { ideal: 1 }, sampleRate: { ideal: SR }, sampleSize: { ideal: 24 } };
  if ($('mics').value) off.deviceId = { exact: $('mics').value };
  try { return await navigator.mediaDevices.getUserMedia({ audio: off }); }
  catch (e) { if (e.name !== 'OverconstrainedError') throw e; return navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: false, noiseSuppression: false, autoGainControl: false } }); }
}
const inClaude = !!window.claude?.use, webview = /iPad|iPhone|iPod/.test(navigator.userAgent) || (/Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints > 1) ? !/Safari\//.test(navigator.userAgent) : /; wv\)/.test(navigator.userAgent);
const flag = v => { try { return v === undefined ? sessionStorage.getItem('mic') : sessionStorage.setItem('mic', v); } catch { return null; } };
function micError(e) {
  if (e.name === 'NotFoundError') return say('لا يوجد ميكروفون. وصّل واحدًا أو استورد ملفًا');
  // Dans un navigateur, le premier refus vient souvent de la page qui se recharge après l'accord
  if (!webview && inClaude && !flag()) { flag('1'); return say('إذا سمحت للميكروفون الآن فاضغط زر التسجيل مرة أخرى'); }
  $('blocked').hidden = false; say('الميكروفون محجوب في هذا التطبيق'); $('blocked').scrollIntoView({ block: 'center' });
}
if (webview) { $('blocked').hidden = false; say('الميكروفون محجوب في هذا التطبيق'); }
else if (flag()) say('اضغط زر التسجيل، اصمت ثانيتين، ثم اتلُ');
$('copy').onclick = async () => { const t = $('copy').lastElementChild; try { await navigator.clipboard.writeText($('url').value); t.textContent = 'تم النسخ'; } catch { $('url').focus(); $('url').select(); t.textContent = 'انسخ الرابط أدناه'; } };
$('pick2').onclick = () => $('file').click();
async function start() {
  stopPlay(); $('rec').disabled = true; say('جارٍ فتح الميكروفون…'); session('play-and-record');
  let stream; try { if (!navigator.mediaDevices?.getUserMedia) throw new Error('none'); stream = await openMic(); } catch (e) { $('rec').disabled = false; session('auto'); return micError(e); }
  try {
    const ctx = new (window.AudioContext || window.webkitAudioContext)({ latencyHint: 'interactive' }); ctx.resume().catch(() => {});
    const src = ctx.createMediaStreamSource(stream), mute = ctx.createGain(); mute.gain.value = 0; mute.connect(ctx.destination);
    const S = R = { ctx, stream, chunks: [], n: 0, paused: false, phase: 'silence', floor: 0, fn: 0, lev: 0, show: 0, best: -99, warn: 0 };
    let node; try { await ctx.audioWorklet.addModule(URL.createObjectURL(new Blob([TAP], { type: 'text/javascript' }))); node = new AudioWorkletNode(ctx, 'tap', { channelCount: 2 }); node.port.onmessage = e => onChunk(e.data); }
    catch { node = ctx.createScriptProcessor(2048, 1, 1); node.onaudioprocess = e => onChunk(e.inputBuffer.getChannelData(0).slice()); }
    src.connect(node); node.connect(mute); S.src = src; S.node = node; if (monOn) monitor();
    const t = stream.getAudioTracks()[0], q = t.getSettings?.() || {}; t.onended = () => { if (R === S) stop('انقطع الميكروفون، وتسجيلك محفوظ'); };
    const treated = ['echoCancellation', 'noiseSuppression', 'autoGainControl'].some(k => q[k] === true), hz = q.sampleRate || ctx.sampleRate;
    $('tech').textContent = hz < 32000 ? 'ميكروفون بلوتوث: استعمل ميكروفون الجهاز لصوت أنقى' : `${+(hz / 1000).toFixed(1)} كيلوهرتز، بلا ضغط${treated ? '' : '، ومعالجة الجهاز متوقفة'}`;
    navigator.wakeLock?.request('screen').then(l => { if (R === S) S.lock = l; else l.release(); }).catch(() => {}); listMics();
    flag('1'); $('blocked').hidden = true; $('rec').disabled = false; face($('rec'), 'stop', true, 'إنهاء التسجيل'); $('recTitle').textContent = 'إنهاء التسجيل'; $('idle').hidden = true; $('live').hidden = false; $('phase').textContent = 'أنصت'; $('hint').textContent = 'أقيس هدوء الغرفة'; $('pause').hidden = false; $('pauseT').textContent = 'إيقاف مؤقت'; $('pick').hidden = true;
    say('لحظة صمت…'); requestAnimationFrame(tick);
  } catch (e) { stream.getTracks().forEach(t => t.stop()); R = null; $('rec').disabled = false; say('تعذّر بدء التسجيل. أعد المحاولة أو استورد ملفًا'); }
}
function onChunk(c) {
  const S = R; if (!S || S.paused) return; S.chunks.push(c); S.n += c.length;
  let e = 0, p = 0; for (let i = 0; i < c.length; i++) { const v = Math.abs(c[i]); e += v * v; if (v > p) p = v; }
  const l = 10 * Math.log10(e / c.length + 1e-12), t = S.n / S.ctx.sampleRate; S.peak = p;
  if (t < SILENCE) { if (t > .4) { S.floor += e / c.length; S.fn++; } return; }
  if (S.phase === 'silence') { S.phase = 'on'; S.nf = 10 * Math.log10(S.floor / (S.fn || 1) + 1e-12); if (S.nf > -28) S.nf = -45; $('phase').textContent = 'اتلُ'; $('hint').textContent = ''; say(''); }
  S.lev = Math.min(1, Math.max(0, (l - S.nf - 5) / (-9 - S.nf - 5))); S.best = Math.max(S.best * .9995, l);
  if (p > .97) { S.warn = t; say('الصوت عالٍ: أبعد الميكروفون قليلًا'); }
  else if (t > 8 && S.best - S.nf < 20) { S.warn = t; say('الصوت بعيد: اقترب إلى 15–25 سم'); }
  else if (S.warn && t - S.warn > 3) { S.warn = 0; say('المستوى ممتاز، تابع'); }
  if (t > MAX) stop('انتهت 15 دقيقة، وهي أقصى مدة. تسجيلك محفوظ');
}
function tick() {
  const S = R; if (!S) return light(0); const t = S.n / S.ctx.sampleRate;
  if (S.phase === 'silence') { $('time').textContent = Math.max(1, Math.ceil(SILENCE - t)); light(0); }
  else { $('time').textContent = fmt(t - SILENCE); S.show = S.paused ? 0 : Math.max(S.lev, S.show * .9); light(S.show, S.peak > .97); }
  requestAnimationFrame(tick);
}
async function monitor() {
  const S = R; if (!S) return; if (S.mon) { S.mon.forEach(n => n.disconnect()); S.mon = null; } if (!monOn || P.amount <= 0) return;
  const ir = await ask('ir', { space: P.space }).catch(() => null); if (R !== S || !ir || S.mon) return;
  const b = S.ctx.createBuffer(2, ir.L.length, SR); b.copyToChannel(ir.L, 0); b.copyToChannel(ir.R, 1);
  const pre = S.ctx.createGain(), dyn = S.ctx.createDynamicsCompressor(), c = S.ctx.createConvolver(), g = S.ctx.createGain(); pre.gain.value = 5; c.normalize = false; c.buffer = b; g.gain.value = Math.pow(10, (-22 + .23 * P.amount) / 20);
  S.src.connect(pre).connect(dyn).connect(c).connect(g).connect(S.ctx.destination); S.mon = [pre, dyn, c, g];
}
async function stop(msg) {
  const S = R; if (!S) return; R = null; const rate = S.ctx.sampleRate; S.stream.getTracks().forEach(t => { t.onended = null; t.stop(); }); try { S.node.disconnect(); S.src.disconnect(); await S.ctx.close(); } catch {} S.lock?.release().catch(() => {});
  session('playback'); face($('rec'), 'mic', false, 'ابدأ التسجيل'); $('recTitle').textContent = 'ابدأ التسجيل'; $('idle').hidden = false; $('live').hidden = true; $('pause').hidden = true; $('pick').hidden = false; light(0);
  if (S.n / rate < SILENCE + .7) return say('التسجيل قصير جدًا. اضغط، اصمت ثانيتين، ثم اتلُ');
  say(msg || 'جارٍ تجهيز الصوت…'); let raw = new Float32Array(S.n), o = 0; for (const c of S.chunks) { raw.set(c, o); o += c.length; } S.chunks = [];
  if (rate !== SR) { const oc = new OfflineAudioContext(1, Math.ceil(raw.length * SR / rate), SR), b = oc.createBuffer(1, raw.length, rate), s = oc.createBufferSource(); b.copyToChannel(raw, 0); s.buffer = b; s.connect(oc.destination); s.start(); raw = (await oc.startRendering()).getChannelData(0); }
  tab('play');
  await addTake(raw, SILENCE, '');
}
async function listMics() {
  try { const d = (await navigator.mediaDevices.enumerateDevices()).filter(x => x.kind === 'audioinput' && x.deviceId && x.label), s = $('mics'), v = s.value; if (d.length < 2) return; s.replaceChildren(new Option('الميكروفون الافتراضي', ''), ...d.filter(x => x.deviceId !== 'default').map(x => new Option(x.label, x.deviceId))); s.value = v; s.hidden = false; } catch {}
}
$('rec').onclick = () => R ? stop() : start();
$('pause').onclick = () => { if (!R || R.phase === 'silence') return; R.paused = !R.paused; $('pauseT').textContent = R.paused ? 'متابعة' : 'إيقاف مؤقت'; $('phase').textContent = R.paused ? 'متوقف' : 'اتلُ'; };
$('mon').onclick = () => { monOn = !monOn; $('mon').setAttribute('aria-pressed', monOn); if (monOn) say('ضع سماعة سلكية لتسمع صدى المكان وأنت تتلو'); monitor(); };
$('pick').onclick = () => $('file').click();
$('file').onchange = async () => {
  const f = $('file').files[0]; $('file').value = ''; if (!f) return; stopPlay(); say('جارٍ قراءة الملف…');
  try {
    const b = await new OfflineAudioContext(1, 1, SR).decodeAudioData(await f.arrayBuffer()), a = b.getChannelData(0); let x = a.slice(0, MAX * SR);
    if (b.numberOfChannels > 1) { const c = b.getChannelData(1); let ea = 0, ec = 0; for (let i = 0; i < x.length; i += 7) { ea += a[i] * a[i]; ec += c[i] * c[i]; } if (ec > ea * 1.5) x = c.slice(0, MAX * SR); }
    if (x.length < SR / 2) throw 0; tab('play'); await addTake(x, 0, f.name.replace(/\.[^.]+$/, '')); say(b.duration > MAX ? 'الملف طويل: حُفظت أول 15 دقيقة' : 'اضغط، اصمت ثانيتين، ثم اتلُ');
  } catch { say('تعذّرت قراءة هذا الملف. جرّب m4a أو mp3 أو wav'); }
};

/* ---------- Prises ---------- */
let saving = false, page = 'rec'; const rep = t => { $('report').textContent = t; };
let T = null, takes = [], out = null, busy = false, again = false, mode = 'wet';
const A = { wet: new Audio(), dry: new Audio() }; for (const k in A) { A[k].preload = 'auto'; A[k].onended = () => { if (k === mode) { ui(); } }; }
async function addTake(raw, silence, name) {
  const d = new Date(), t = { id: Date.now(), name: name || `تلاوة ${d.getDate()}-${d.getMonth() + 1} ${d.getHours()}.${String(d.getMinutes()).padStart(2, '0')}`, dur: raw.length / SR - silence, silence, raw: raw.buffer.byteLength === raw.length * 4 ? raw.buffer : raw.slice().buffer };
  const saved = await store('readwrite', s => s.put(t)); takes.unshift({ id: t.id, name: t.name, dur: t.dur, mem: saved ? null : t }); await openTake(t);
  if (!saved) $('report').textContent += ' لا يمكن حفظه في هذا المتصفح، فنزّله الآن.';
}
async function openTake(t) {
  stopPlay(); out = null; const raw = new Float32Array(t.raw); T = { id: t.id, name: t.name, len: raw.length / SR, silence: t.silence, cut: t.cut };
  $('name').value = t.name; $('name').disabled = false; $('void').hidden = true; peaks(raw); list(); ui(); $('bar').hidden = false;
  const me = T, a = await ask('load', { raw: raw.slice(), silence: t.silence }).catch(() => null); if (T !== me) return; if (!a) return rep('تعذّرت المعالجة. جرّب تسجيلًا أقصر');
  T.an = a; T.cut ||= [a.start, a.end]; $('cutA').hidden = $('cutB').hidden = false; place();
  $('report').textContent = !a.voiced ? 'لا أسمع صوتًا في هذا التسجيل' : a.clip > 20 ? 'تشبّع الميكروفون أحيانًا: ابتعد قليلًا في المرة القادمة' : a.bandwidth < 7800 ? 'هذا الميكروفون يقطع الترددات العالية، غالبًا بسبب البلوتوث' : a.snr < 20 ? 'الغرفة فيها ضجيج أو الصوت بعيد: اقترب من الميكروفون' : a.snr < 32 ? 'تسجيل جيد، ويصير أنقى إذا اقتربت من الميكروفون' : 'تسجيل ممتاز: صوت واضح وغرفة هادئة';
  await render();
}
async function render() {
  if (!T?.an) return; if (busy) { again = true; return; } busy = true; const me = T; $('bar').hidden = false;
  onProg = m => { $('bar').firstChild.style.width = (m.progress * 100).toFixed(1) + '%'; };
  try {
    do { again = false; const r = await ask('render', { params: { ...P, start: me.cut[0], end: me.cut[1] } }); if (T !== me) break; if (again) continue; swap(r); } while (again && T === me);
    if (T === me && !R) say('اضغط، اصمت ثانيتين، ثم اتلُ');
  } catch { if (T === me) rep('تعذّرت المعالجة. جرّب تسجيلًا أقصر'); }
  busy = false; $('bar').firstChild.style.width = 0; if (T !== me) return T?.an && render(); $('bar').hidden = true; ui();
}
function swap(r) {
  const was = !A[mode].paused, at = A[mode].currentTime; for (const k in A) { A[k].pause(); if (A[k].src) URL.revokeObjectURL(A[k].src); }
  out = { wav: r.blob, dur: r.dur, mp3: null }; A.wet.src = URL.createObjectURL(r.blob); A.dry.src = URL.createObjectURL(r.raw); if (at > 0) A[mode].currentTime = Math.min(at, r.dur - .1); if (was) A[mode].play().catch(() => {}); ui();
}
function stopPlay() { for (const k in A) A[k].pause(); ui(); }
$('go').onclick = () => { if (!out) return; const a = A[mode]; session('playback'); if (a.paused) { if (a.ended) a.currentTime = 0; a.play().then(ui).catch(() => rep('اضغط مرة أخرى للاستماع')); requestAnimationFrame(run); } else a.pause(); ui(); };
const compare = m => { if (m !== mode) { const a = A[mode], b = A[m], p = !a.paused; a.pause(); if (out) { b.currentTime = a.currentTime; if (p) b.play().catch(() => {}); } mode = m; } $('wet').setAttribute('aria-pressed', m === 'wet'); $('dry').setAttribute('aria-pressed', m === 'dry'); ui(); if (out) requestAnimationFrame(run); };
$('wet').onclick = () => compare('wet'); $('dry').onclick = () => compare('dry');
function ui() { const on = out && !A[mode].paused; $('go').disabled = !out; face($('go'), on ? 'pause' : 'play', !!on, on ? 'إيقاف مؤقت' : 'تشغيل'); $('miniGo').querySelector('use').setAttribute('href', on ? '#i-pause' : '#i-play'); $('b5').disabled = $('f5').disabled = !out; $('mini').hidden = !out || !!R || page === 'play'; if (T) { $('miniName').textContent = T.name; $('miniT').textContent = `${roomOf().n}، ${fmt(A[mode].currentTime)}`; } $('mp3').disabled = $('wav').disabled = !out || saving; $('t0').textContent = fmt(A[mode].currentTime); $('t1').textContent = fmt(out?.dur || 0); draw(); }
let running = false; function run() { if (running) return; running = true; const f = () => { ui(); if (!A[mode].paused) requestAnimationFrame(f); else running = false; }; f(); }

/* ---------- Onde et coupe ---------- */
let pk = null; const X = s => (s - T.silence) / (T.len - T.silence), cv = $('cv');
function peaks(x) { const n = 600, a = Math.floor(T.silence * SR), st = (x.length - a) / n; pk = new Float32Array(n); let m = 1e-6; for (let i = 0; i < n; i++) { let p = 0; const e = Math.floor(a + (i + 1) * st); for (let j = Math.floor(a + i * st); j < e; j++) { const v = Math.abs(x[j]); if (v > p) p = v; } pk[i] = p; if (p > m) m = p; } for (let i = 0; i < n; i++) pk[i] = Math.pow(pk[i] / m, .7); }
function draw() {
  const w = cv.clientWidth, h = cv.clientHeight, r = Math.min(2, devicePixelRatio || 1); if (!w) return; if (cv.width !== w * r || cv.height !== h * r) { cv.width = w * r; cv.height = h * r; }
  const g = cv.getContext('2d'); g.setTransform(r, 0, 0, r, 0, 0); g.clearRect(0, 0, w, h); if (!pk || !T) return;
  const ink = '#aaa294', tile = '#e3c27a', n = Math.floor(w / 4), a = T.cut ? X(T.cut[0]) : 0, b = T.cut ? X(T.cut[1]) : 1, now = X((T.cut?.[0] || 0) + A[mode].currentTime);
  for (let i = 0; i < n; i++) { const p = i / n, v = pk[Math.floor(p * pk.length)], q = Math.max(2, v * (h - 20)); g.globalAlpha = p < a || p > b ? .18 : 1; g.fillStyle = A[mode].currentTime > 0 && p < now && p >= a ? tile : ink; g.fillRect(i * 4 + 1, (h - q) / 2, 2, q); }
  g.globalAlpha = 1;
}
function place() { if (!T?.cut) return; ['A', 'B'].forEach((k, i) => { const e = $('cut' + k), s = T.cut[i]; e.style.left = Math.min(98.5, Math.max(1.5, X(s) * 100)) + '%'; e.setAttribute('aria-valuemin', 0); e.setAttribute('aria-valuemax', (T.len - T.silence).toFixed(1)); e.setAttribute('aria-valuenow', (s - T.silence).toFixed(1)); e.setAttribute('aria-valuetext', fmt(s - T.silence)); }); draw(); }
const setCut = (i, s) => { const c = T.cut; c[i] = i ? Math.min(T.len, Math.max(s, c[0] + .5)) : Math.max(T.silence, Math.min(s, c[1] - .5)); place(); };
const cutDone = async () => { const id = T.id, cut = [...T.cut]; for (const k in A) { A[k].pause(); A[k].currentTime = 0; } render(); const t = await store('readonly', s => s.get(id)); if (t?.raw) { t.cut = cut; store('readwrite', s => s.put(t)); } };
['A', 'B'].forEach((k, i) => { const e = $('cut' + k);
  e.onpointerdown = v => { v.preventDefault(); v.stopPropagation(); e.setPointerCapture(v.pointerId); e.onpointermove = m => { const b = $('wave').getBoundingClientRect(); setCut(i, T.silence + (m.clientX - b.left) / b.width * (T.len - T.silence)); }; e.onpointerup = e.onpointercancel = () => { e.onpointermove = e.onpointerup = e.onpointercancel = null; cutDone(); }; };
  e.onkeydown = v => { const d = { ArrowLeft: -.1, ArrowRight: .1 }[v.key]; if (d) { v.preventDefault(); setCut(i, T.cut[i] + d); clearTimeout(e.t); e.t = setTimeout(cutDone, 500); } }; });
$('wave').onclick = v => { if (!out || v.target.classList.contains('cut')) return; const b = $('wave').getBoundingClientRect(), s = T.silence + (v.clientX - b.left) / b.width * (T.len - T.silence) - T.cut[0]; A[mode].currentTime = Math.min(Math.max(0, s), out.dur - .05); ui(); };
const ro = new ResizeObserver(draw); ro.observe(cv);

/* ---------- Réglages ---------- */
const ROOMS = [{ k: 'cabine', n: 'المقصورة', d: 'قريب وجاف، بلا صدى تقريبًا', s: .44, a: 45 }, { k: 'studio', n: 'الاستوديو', d: 'صدى تسجيلات القرّاء، مضبوط على تلاوة من الاستوديو', s: .62, a: 66 }, { k: 'mosquee', n: 'المسجد', d: 'واسع ودافئ', s: .8, a: 58 }, { k: 'haram', n: 'الجامع الكبير', d: 'صدى طويل يملأ المكان', s: 1, a: 56 }];
const roomOf = () => ROOMS.find(r => r.k === P.space) || ROOMS[1]; if (!ROOMS.some(r => r.k === P.space)) P = { ...DEF };
$('rooms').innerHTML = ROOMS.map(r => `<button data-k="${r.k}"><span><svg viewBox="0 0 340 396" style="height:${Math.round(92 * r.s)}px" aria-hidden="true"><path d="${arch(0, 1)}"/></svg></span>${r.n}</button>`).join('');
$('clean').innerHTML = [['auto', 'تلقائي'], [0, 'بدون'], [1, 'خفيف'], [2, 'متوسط'], [3, 'قوي']].map(([v, n]) => `<button data-v="${v}">${n}</button>`).join('');
const sg = v => (v > 0 ? '+' : '') + v;
function show() { for (const b of $('rooms').children) b.setAttribute('aria-pressed', b.dataset.k === P.space); for (const b of $('clean').children) b.setAttribute('aria-pressed', b.dataset.v === String(P.clean)); for (const k of ['amount', 'warm', 'clear']) { const e = $(k); e.value = P[k]; e.style.setProperty('--v', (P[k] - e.min) / (e.max - e.min) * 100 + '%'); } $('amountO').textContent = P.amount + '%'; $('warmO').textContent = sg(P.warm); $('clearO').textContent = sg(P.clear); $('roomName').textContent = roomOf().n; $('roomNote').textContent = roomOf().d; }
let wait; const change = (now) => { show(); keep(); clearTimeout(wait); wait = setTimeout(() => { render(); monitor(); }, now ? 0 : 250); };
$('rooms').onclick = e => { const b = e.target.closest('button'); if (!b) return; P.space = b.dataset.k; P.amount = roomOf().a; change(1); };
$('clean').onclick = e => { const b = e.target.closest('button'); if (b) { P.clean = b.dataset.v === 'auto' ? 'auto' : +b.dataset.v; change(1); } };
for (const k of ['amount', 'warm', 'clear']) $(k).oninput = () => { P[k] = +$(k).value; change(); };
$('reset').onclick = () => { P = { ...DEF }; change(1); };

/* ---------- Téléchargement ---------- */
if (inClaude) $('wavnote').textContent = 'أعلى جودة، داخل zip';
async function zip(name, blob) {
  const tb = new Uint32Array(256).map((_, i) => { for (let k = 0; k < 8; k++) i = i & 1 ? 0xEDB88320 ^ i >>> 1 : i >>> 1; return i; }); let c = -1; for (let p = 0; p < blob.size; p += 1 << 20) for (const b of new Uint8Array(await blob.slice(p, p + (1 << 20)).arrayBuffer())) c = tb[(c ^ b) & 255] ^ c >>> 8; c = ~c >>> 0;
  const n = new TextEncoder().encode(name), h = (cen) => { const v = new DataView(new ArrayBuffer(cen ? 46 : 30)); let o = 0; const s = x => { v.setUint16(o, x, true); o += 2; }, l = x => { v.setUint32(o, x, true); o += 4; }; l(cen ? 0x02014b50 : 0x04034b50); if (cen) s(20); s(20); s(0x800); s(0); s(0); s(0x5c21); l(c); l(blob.size); l(blob.size); s(n.length); s(0); if (cen) { s(0); s(0); s(0); l(0); l(0); } return v.buffer; };
  const L = 30 + n.length + blob.size, e = new DataView(new ArrayBuffer(22)); e.setUint32(0, 0x06054b50, true); e.setUint16(8, 1, true); e.setUint16(10, 1, true); e.setUint32(12, 46 + n.length, true); e.setUint32(16, L, true); return new Blob([h(false), n, blob, h(true), n, e.buffer], { type: 'application/zip' });
}
async function save(kind) {
  if (!out || saving) return; saving = true; ui(); const o = out, base = (T.name || 'tilawa').replace(/[\\/:*?"<>|]+/g, ' ').trim() || 'tilawa'; $('bar').hidden = false; onProg = m => { $('bar').firstChild.style.width = (m.progress * 100).toFixed(1) + '%'; };
  try {
    let file, name; if (kind === 'mp3') { rep('جارٍ تجهيز MP3…'); file = o.mp3 ||= await ask('mp3', { wav: o.wav, kbps: 256 }); name = base + '.mp3'; } else if (inClaude) { rep('جارٍ تجهيز WAV…'); file = await zip(base + '.wav', o.wav); name = base + '.zip'; } else { file = o.wav; name = base + '.wav'; }
    if (inClaude) { const d = await window.claude.use('downloads'); if (!d) { const x = new Error(); x.code = 'unavailable'; throw x; } await d.save({ filename: name, data: file }); }
    else { const a = document.createElement('a'); a.href = URL.createObjectURL(file); a.download = name; document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 60000); }
    rep('تم الحفظ في التنزيلات');
  } catch (e) { rep(e?.code === 'declined' ? 'أُلغي التنزيل' : /unavailable|not_granted|disabled/.test(e?.code || '') ? 'التنزيل محجوب هنا. افتح الصفحة في Safari أو Chrome' : 'لم يكتمل التنزيل. أعد المحاولة'); }
  saving = false; $('bar').hidden = !busy; ui();
}
$('mp3').onclick = () => save('mp3'); $('wav').onclick = () => save('wav');

/* ---------- Liste ---------- */
function list() {
  $('all').hidden = !takes.length; $('count').textContent = takes.length; $('list').replaceChildren(...takes.map((t, i) => {
    const e = document.createElement('div'); e.className = 'take' + (T?.id === t.id ? ' cur' : ''); e.innerHTML = `<button class="o"><span class="s"><svg viewBox="0 0 70 70" aria-hidden="true"><path d="${star(35, 34)}"/></svg><span>${takes.length - i}</span></span><span><strong></strong><span class="mut sm"></span></span></button><button class="del" aria-label="حذف">${icon('bin')}</button>`;
    const [o, x] = e.children; o.querySelector('strong').textContent = t.name; o.querySelector('.sm').textContent = fmt(t.dur);
    o.onclick = async () => { if (R) return; if (T?.id === t.id) return tab('play'); const f = t.mem || await store('readonly', q => q.get(t.id)); if (f?.raw) { tab('play'); openTake(f); } };
    x.onclick = () => { if (!x.sure) { x.sure = 1; x.className = 'del sure'; x.textContent = 'تأكيد'; setTimeout(() => { x.sure = 0; x.className = 'del'; x.innerHTML = icon('bin'); }, 3000); return; } store('readwrite', q => q.delete(t.id)); takes = takes.filter(y => y !== t); if (T?.id === t.id) { stopPlay(); T = out = pk = null; $('name').value = 'لا تسجيل بعد'; $('name').disabled = true; $('void').hidden = false; $('cutA').hidden = $('cutB').hidden = true; rep(''); ui(); } list(); };
    return e;
  }));
}

/* ---------- Menu du bas ---------- */
const TABS = [['rec', 'mic', 'التسجيل'], ['play', 'wave', 'الاستماع'], ['tune', 'tune', 'الصوت'], ['tips', 'bulb', 'نصائح']], wide = matchMedia('(min-width:900px)');
$('nav').innerHTML = TABS.map(([k, i, n]) => `<button role="tab" data-t="${k}" aria-label="${n}">${icon(i)}</button>`).join('');
function tab(k) { if (wide.matches && k === 'rec') k = 'play'; page = k; for (const [t] of TABS) $('p-' + t).hidden = t !== k && !(wide.matches && t === 'rec'); for (const b of $('nav').children) b.setAttribute('aria-selected', b.dataset.t === k); if (!wide.matches) scrollTo(0, 0); ui(); }
$('nav').onclick = e => { const b = e.target.closest('button'); if (b) tab(b.dataset.t); }; wide.addEventListener('change', () => tab(wide.matches ? 'play' : 'rec'));
$('roomBtn').onclick = () => tab('tune'); $('miniOpen').onclick = () => tab('play'); $('miniGo').onclick = () => $('go').click();
for (const [b, d] of [['b5', -5], ['f5', 5]]) $(b).onclick = () => { const a = A[mode]; a.currentTime = Math.min(Math.max(0, a.currentTime + d), out.dur - .05); ui(); };
$('tips').innerHTML = [['على بعد 15 إلى 25 سم', 'ضع الميكروفون مائلًا قليلًا عن الفم حتى لا يضربه النَّفَس.'], ['غرفة تمتص الصوت', 'قرب سرير أو ستارة أو خزانة مفتوحة مليئة بالملابس. الجدران الفارغة تصنع صدى مزعجًا.'], ['ميكروفون الجهاز، لا البلوتوث', 'السماعات اللاسلكية تقطع الترددات العالية عندما تعمل كميكروفون. السلكية لا مشكلة فيها.'], ['أفضل جودة على iPhone وiPad', 'سجّل بمذكرات الصوت بعد اختيار الجودة غير المضغوطة (Lossless) في إعداداتها، ثم استورد الملف هنا.'], ['ثبّت الجهاز', 'ضعه على حامل أو كتاب، فحركة اليد تغيّر الصوت.']].map(([a, b], i) => `<div class="tip"><span class="n"><svg viewBox="0 0 52 52" aria-hidden="true"><path d="${star(26, 25)}"/></svg><i>${i + 1}</i></span><div><b>${a}</b><span class="mut">${b}</span></div></div>`).join('');
$('name').onchange = async () => { const v = $('name').value.trim(); if (!v || !T) return; T.name = v; const m = takes.find(t => t.id === T.id); if (m) m.name = v; list(); const t = await store('readonly', s => s.get(T.id)); if (t?.raw) { t.name = v; store('readwrite', s => s.put(t)); } };
(async () => {
  const d = await db; if (!d) return; const first = await new Promise(ok => { const a = []; const r = d.transaction('takes').objectStore('takes').openCursor(null, 'prev'); let f = null; r.onsuccess = () => { const c = r.result; if (!c) return ok({ a, f }); const v = c.value; f ||= v; a.push({ id: v.id, name: v.name, dur: v.dur }); c.continue(); }; r.onerror = () => ok({ a, f }); });
  if (takes.length || R) { takes.push(...first.a.filter(x => !takes.some(y => y.id === x.id))); return list(); } takes = first.a; list(); if (first.f) openTake(first.f);
})();
show(); tab(wide.matches ? 'play' : 'rec');
}
