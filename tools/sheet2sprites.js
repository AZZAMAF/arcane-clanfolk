// Cut every object out of a reference sheet and pixelize it at the sheet's own pixel grid.
// usage: node sheet2sprites.js <in.png> <outDir> <prefix> <flat|checker> <minArea> [names,...]
const P = require("/home/zamxy/.claude/skills/codixel/core/pixel.js");
const fs = require("fs");
const [IN, OUT, PREFIX, MODE, MINAREA, NAMES] = process.argv.slice(2);
const names = NAMES ? NAMES.split(",") : [];
const im = P.load(IN), w = im.w, h = im.h;
const lum = (c) => { const [r, g, b] = P.unpack(c); return r * 0.3 + g * 0.59 + b * 0.11; };
// background colours sampled from the image border
const samples = [];
for (let x = 0; x < w; x += 7) samples.push(P.unpack(im.get(x, 2)), P.unpack(im.get(x, h - 3)));
for (let y = 0; y < h; y += 7) samples.push(P.unpack(im.get(2, y)), P.unpack(im.get(w - 3, y)));
const tones = [];
for (const s of samples) if (!tones.some((t) => Math.abs(t[0] - s[0]) + Math.abs(t[1] - s[1]) + Math.abs(t[2] - s[2]) < 30)) tones.push(s);
tones.splice(MODE === "checker" ? 3 : 1);
console.log("bg tones", JSON.stringify(tones));
const TOL = MODE === "checker" ? 24 : 26;
const isBg = (c) => { const [r, g, b] = P.unpack(c);
  if (MODE === "checker") { const l = (r + g + b) / 3; return Math.max(r, g, b) - Math.min(r, g, b) < 24 && l > 38 && l < 130; }
  if (Math.max(r, g, b) - Math.min(r, g, b) > 22) return false;
  return tones.some((t) => Math.abs(t[0] - r) + Math.abs(t[1] - g) + Math.abs(t[2] - b) < TOL); };
// flood background in from the border only, so colours inside objects that happen to match
// the background survive
const gone = new Uint8Array(w * h), st = [];
for (let x = 0; x < w; x++) st.push(x, (h - 1) * w + x);
for (let y = 0; y < h; y++) st.push(y * w, y * w + w - 1);
while (st.length) { const k = st.pop(); if (gone[k] || !isBg(im.px[k])) continue; gone[k] = 1;
  const x = k % w, y = (k / w) | 0;
  if (x > 0) st.push(k - 1); if (x < w - 1) st.push(k + 1); if (y > 0) st.push(k - w); if (y < h - 1) st.push(k + w); }
// soft drop shadows: dark-ish neutral pixels touching the flooded background
for (let pass = 0; pass < 40; pass++) { let n = 0;
  for (let k = 0; k < w * h; k++) { if (gone[k]) continue; const [r, g, b] = P.unpack(im.px[k]);
    if (Math.max(r, g, b) - Math.min(r, g, b) > 14) continue;
    const t = tones[0], near = Math.abs(t[0] - r) + Math.abs(t[1] - g) + Math.abs(t[2] - b) < 70 && (r + g + b) / 3 < (t[0] + t[1] + t[2]) / 3;
    if (!near) continue; const x = k % w;
    if ((x > 0 && gone[k - 1]) || (x < w - 1 && gone[k + 1]) || gone[k - w] || gone[k + w]) { gone[k] = 1; n++; } }
  if (!n) break; }
// enclosed pockets of background (the hole in a coil of rope): bg-coloured regions the
// border flood could not reach, bigger than a few dots
{ const seen = new Uint8Array(w * h);
  for (let i = 0; i < w * h; i++) { if (gone[i] || seen[i] || !isBg(im.px[i])) continue;
    const reg = [], s3 = [i]; seen[i] = 1;
    while (s3.length) { const j = s3.pop(); reg.push(j); const x = j % w;
      for (const k of [j - 1, j + 1, j - w, j + w]) { if (k < 0 || k >= w * h || (k === j - 1 && x === 0) || (k === j + 1 && x === w - 1)) continue;
        if (!gone[k] && !seen[k] && isBg(im.px[k])) { seen[k] = 1; s3.push(k); } } }
    // a real hole shows the plain background: its average colour sits right on a background
    // tone. A grey patch of cloth that merely looks similar is textured and averages off it.
    let mr = 0, mg = 0, mb = 0, dev = 0; for (const j of reg) { const [r, g, b] = P.unpack(im.px[j]); mr += r; mg += g; mb += b; }
    mr /= reg.length; mg /= reg.length; mb /= reg.length;
    for (const j of reg) { const [r, g, b] = P.unpack(im.px[j]); dev += Math.abs(r - mr) + Math.abs(g - mg) + Math.abs(b - mb); }
    dev /= reg.length;
    const onTone = tones.some((t) => Math.abs(t[0] - mr) + Math.abs(t[1] - mg) + Math.abs(t[2] - mb) < 12);
    if (reg.length > 150 && onTone && dev < 8) for (const j of reg) gone[j] = 1; } }
// connected objects
const lab = new Int32Array(w * h).fill(-1), comps = [];
for (let i = 0; i < w * h; i++) { if (gone[i] || lab[i] >= 0) continue;
  const s2 = [i]; lab[i] = comps.length; let x0 = 1e9, y0 = 1e9, x1 = -1, y1 = -1, n = 0;
  while (s2.length) { const j = s2.pop(); n++; const x = j % w, y = (j / w) | 0;
    if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y;
    for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) { const xx = x + dx, yy = y + dy;
      if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue; const k = yy * w + xx;
      if (!gone[k] && lab[k] < 0) { lab[k] = comps.length; s2.push(k); } } }
  comps.push({ id: comps.length, x0, y0, x1, y1, n }); }
const rowH = +(process.env.ROWH || 150);
const big = comps.filter((c) => c.n >= +MINAREA).sort((a, b) => (Math.round(a.y0 / rowH) - Math.round(b.y0 / rowH)) || a.x0 - b.x0);
console.log("objects", big.length);
// pixel grid of one object: autocorrelation of colour edges along x
function grid(c) { const W2 = c.x1 - c.x0 + 1, e = new Float64Array(W2);
  for (let y = c.y0; y <= c.y1; y++) for (let x = c.x0; x < c.x1; x++) {
    const a = P.unpack(im.px[y * w + x]), b = P.unpack(im.px[y * w + x + 1]);
    if (Math.abs(a[0] - b[0]) + Math.abs(a[1] - b[1]) + Math.abs(a[2] - b[2]) > 40) e[x - c.x0]++; }
  const m = e.reduce((s, v) => s + v, 0) / W2; let best = 5.5, bv = -1e18;
  for (let k = 4; k <= 9; k++) { let s = 0; for (let i = 0; i + k < W2; i++) s += (e[i] - m) * (e[i + k] - m); if (s > bv) { bv = s; best = k; } }
  return best; }
function hsl(c) { return P.toHsl(P.unpack(c)); }
function selout(src) { // outline in the hue of the pixel it wraps; lighter on the top-left side
  const ramp = P.colorCount(src).map((e) => P.col(e.col)).sort((a, b) => lum(a) - lum(b));
  const darker = (c, steps) => { const [hh] = hsl(c);
    const fam = ramp.filter((d) => { const [h2, s2] = hsl(d); const dh = Math.min(Math.abs(hh - h2), 360 - Math.abs(hh - h2)); return (dh < 40 || s2 < 0.12) && lum(d) < lum(c); }).sort((a, b) => lum(b) - lum(a));
    const base = fam.length ? fam[Math.min(fam.length - 1, steps - 1)] : ramp[0];
    return P.unpack(base).map((v) => v * (steps > 2 ? 0.7 : 0.9) | 0); };
  const W2 = src.w + 2, H2 = src.h + 2, out = new P.Buf(W2, H2);
  for (let y = 0; y < src.h; y++) for (let x = 0; x < src.w; x++) out.px[(y + 1) * W2 + x + 1] = src.px[y * src.w + x];
  const g = out.px.slice(), at = (x, y) => (x >= 0 && y >= 0 && x < W2 && y < H2 ? g[y * W2 + x] : 0);
  for (let y = 0; y < H2; y++) for (let x = 0; x < W2; x++) { if (at(x, y) >>> 24) continue;
    const R = at(x + 1, y), D = at(x, y + 1), L = at(x - 1, y), U = at(x, y - 1);
    const nb = [R, D, L, U].find((c) => c >>> 24); if (!nb) continue;
    const lit = ((R >>> 24) || (D >>> 24)) && !((L >>> 24) || (U >>> 24));
    out.px[y * W2 + x] = P.col(darker(nb, lit ? 2 : 4)); }
  return out; }
fs.mkdirSync(OUT, { recursive: true });
const show = [];
// one pixel grid for the whole sheet: layered parts must share a scale
const grids = big.map(grid).sort((a, b) => a - b), GLOBAL = +(process.env.GRID || grids[grids.length >> 1]);
console.log("grids", grids.join(","), "-> using", GLOBAL);
big.forEach((c, k) => {
  const name = names[k] || PREFIX + "_" + (k + 1);
  const cut = new P.Buf(c.x1 - c.x0 + 1, c.y1 - c.y0 + 1);
  for (let y = c.y0; y <= c.y1; y++) for (let x = c.x0; x <= c.x1; x++) { const i = y * w + x; if (lab[i] === c.id) cut.px[(y - c.y0) * cut.w + x - c.x0] = im.px[i]; }
  const ref = P.crop(im, c.x0, c.y0, cut.w, cut.h);
  const gsz = GLOBAL, tw = Math.max(4, Math.round(cut.w / gsz));
  let nat = P.resize(P.quantize(P.erode(cut, 1), 20).buf, tw, { mode: true });
  nat = P.smoothEdge(P.cleanup(nat, { tol: 20 }));
  const fin = process.env.NOOUTLINE ? nat : selout(nat), e = P.edgeCheck(nat);
  P.save(fin, OUT + "/" + name + ".png");
  console.log(name, "grid", gsz, fin.w + "x" + fin.h, "nubs", e.nubs.length, "holes", e.holes.length);
  show.push({ buf: ref, label: name + " ref" }, { buf: fin, label: fin.w + "x" + fin.h, scale: 4 });
});
P.save(P.sheet(show, { cols: 8, fit: 150 }), OUT + "/_preview.png");
