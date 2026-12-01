const P = require("/home/zamxy/.claude/skills/codixel/core/pixel.js");
const W = process.argv[2], OUT = process.argv[3];
const src = { 9: P.load(W + "/in/props9.png"), 8: P.load(W + "/in/props8.png") };
// background is light neutral gray with grid lines and soft gray drop shadows
// flood from the crop edges through light neutral pixels (background, grid, drop shadow), so
// white flowers inside the subject survive
let SHADOW_MIN = 105; // per item: lower it to also catch darker drop shadow
function clearBg(b) {
  const isBg = (c) => { if (!(c >>> 24)) return true; const [r, g, bl] = P.unpack(c);
    return Math.max(r, g, bl) - Math.min(r, g, bl) < 16 && (r + g + bl) / 3 > 125; };
  const o = new P.Buf(b.w, b.h); o.px.set(b.px);
  const seen = new Uint8Array(b.w * b.h), st = [];
  for (let x = 0; x < b.w; x++) st.push(x, (b.h - 1) * b.w + x);
  for (let y = 0; y < b.h; y++) st.push(y * b.w, y * b.w + b.w - 1);
  while (st.length) { const i = st.pop(); if (seen[i] || !isBg(b.px[i])) continue; seen[i] = 1; o.px[i] = 0;
    const x = i % b.w, y = (i / b.w) | 0;
    if (x > 0) st.push(i - 1); if (x < b.w - 1) st.push(i + 1); if (y > 0) st.push(i - b.w); if (y < b.h - 1) st.push(i + b.w); }
  // pockets of background or drop shadow trapped between leaves: neutral grey in the
  // background/shadow brightness band. White petals are brighter (above ~230) and stay.
  for (let i = 0; i < o.px.length; i++) { const c = o.px[i]; if (!(c >>> 24)) continue;
    const [r, g, bl] = P.unpack(c), m = (r + g + bl) / 3;
    if (Math.max(r, g, bl) - Math.min(r, g, bl) < 14 && m > SHADOW_MIN && m < 228) o.px[i] = 0; }
  return o;
}
// transparent pockets the edge flood can't reach are holes in the subject: fill each with
// the darkest colour touching it
function fillHoles(b) {
  const o = new P.Buf(b.w, b.h); o.px.set(b.px);
  const out = new Uint8Array(b.w * b.h), st = [];
  for (let x = 0; x < b.w; x++) st.push(x, (b.h - 1) * b.w + x);
  for (let y = 0; y < b.h; y++) st.push(y * b.w, y * b.w + b.w - 1);
  while (st.length) { const i = st.pop(); if (out[i] || (b.px[i] >>> 24)) continue; out[i] = 1;
    const x = i % b.w, y = (i / b.w) | 0;
    if (x > 0) st.push(i - 1); if (x < b.w - 1) st.push(i + 1); if (y > 0) st.push(i - b.w); if (y < b.h - 1) st.push(i + b.w); }
  const lum = (c) => { const [r, g, bl] = P.unpack(c); return r + g + bl; };
  for (let pass = 0; pass < 8; pass++) for (let i = 0; i < o.px.length; i++) {
    if ((o.px[i] >>> 24) || out[i]) continue;
    const x = i % b.w; let best = 0;
    for (const j of [i - 1, i + 1, i - b.w, i + b.w]) { if (j < 0 || j >= o.px.length || (j === i - 1 && x === 0) || (j === i + 1 && x === b.w - 1)) continue;
      const c = o.px[j]; if ((c >>> 24) && (!best || lum(c) < lum(best))) best = c; }
    if (best) o.px[i] = best;
  }
  return o;
}
const items = [
  ["pine", 9, 85, 90, 244, 414, 22, 14],
  ["sapling", 9, 1092, 170, 191, 328, 18, 12],
  ["oak", 8, 832, 95, 228, 281, 26, 14],
  ["boulder", 9, 1399, 1166, 223, 164, 18, 10],
  ["rockpile", 9, 1728, 1166, 222, 164, 20, 10],
  ["berrybush", 9, 1839, 763, 117, 138, 14, 10],
  ["fern", 9, 1373, 684, 259, 249, 20, 10],
  ["drygrass", 9, 1055, 742, 254, 180, 22, 7],
  ["flowerbush", 8, 747, 1140, 228, 190, 16, 12],
];
const sheet = [], game = [];
for (const [name, s, x, y, w, h, tw, nc] of items) {
  SHADOW_MIN = name === "flowerbush" ? 150 : 105; // white petals have grey shading
  const ref = P.crop(src[s], x, y, w, h);
  const cut = P.trim(P.erode(clearBg(ref), 1), 0);
  const lum = (c) => { const [r, g, b] = P.unpack(c); return r * 0.3 + g * 0.59 + b * 0.11; };
  // A: quantize at full size, shrink by majority color (previous round)
  let a = P.resize(P.quantize(cut, nc).buf, tw, { mode: true });
  a = P.smoothEdge(P.cleanup(a, { tol: 20 }));
  // B: snap to the reference's own pixel grid (about 5 px per art pixel), then halve to game scale
  const native = P.resize(cut, Math.round(cut.w / 5), { mode: true });
  const qn = P.quantize(native, nc + 4);
  let nat = P.cleanup(qn.buf, { tol: 20 });
  if (name !== "drygrass") nat = P.smoothEdge(nat); // keep the thin blade tips on the grass
  nat = fillHoles(nat);
  let b = P.resize(nat, tw, { mode: true });
  b = P.smoothEdge(P.cleanup(b, { tol: 20 }));
  const px = b;
  const e = P.edgeCheck(b);
  const en = P.edgeCheck(nat); console.log(name, nat.w + "x" + nat.h, "colors", P.colorCount(nat).length, "nubs", en.nubs.length, "strips", en.strips.length, "holes", en.holes.length);
  const lumc = (c) => { const [r, g, bl] = P.unpack(c); return r * 0.3 + g * 0.59 + bl * 0.11; };
  const ramp = P.colorCount(nat).map((e) => P.col(e.col)).sort((a, b2) => lumc(a) - lumc(b2));
  // next lighter colour of a similar hue (rim light must not turn a green leaf brown)
  const nextLight = new Map();
  for (const c of ramp) {
    const [h, sat] = P.toHsl(P.unpack(c)); let best = null, bd = 1e9;
    for (const d of ramp) { if (lumc(d) <= lumc(c) + 4) continue;
      const [h2, s2] = P.toHsl(P.unpack(d)); const dh = Math.min(Math.abs(h - h2), 360 - Math.abs(h - h2));
      const dist = dh * 2 + Math.abs(sat - s2) * 100 + (lumc(d) - lumc(c)) * 0.5; if (dist < bd) { bd = dist; best = d; } }
    if (best !== null && bd < 120) nextLight.set(c, best);
  }
  const rimOnly = new P.Buf(nat.w, nat.h); rimOnly.px.set(nat.px);
  const on = (x, y) => x >= 0 && y >= 0 && x < nat.w && y < nat.h && (nat.px[y * nat.w + x] >>> 24);
  for (let y = 0; y < nat.h; y++) for (let x = 0; x < nat.w; x++) {
    if (!on(x, y) || (on(x - 1, y) && on(x, y - 1))) continue; // only edges facing the top-left light
    const c = nat.px[y * nat.w + x]; if (nextLight.has(c)) rimOnly.px[y * nat.w + x] = nextLight.get(c);
  }
  // selective outline per neighbour: same hue as the pixel it wraps, a little darker on the
  // lit (top-left) side and darkest on the shaded side
  const sameHueDarker = (c, steps) => {
    const [h] = P.toHsl(P.unpack(c));
    const fam = ramp.filter((d) => { const [h2, s2] = P.toHsl(P.unpack(d)); const dh = Math.min(Math.abs(h - h2), 360 - Math.abs(h - h2)); return dh < 40 || s2 < 0.12; })
      .filter((d) => lumc(d) < lumc(c)).sort((a, b2) => lumc(b2) - lumc(a));
    const base = fam.length ? fam[Math.min(fam.length - 1, steps - 1)] : ramp[0];
    return P.unpack(base).map((v) => v * (steps > 2 ? 0.7 : 0.9) | 0);
  };
  const selout = (src) => {
    const Wd = src.w + 2, Hd = src.h + 2, out = new P.Buf(Wd, Hd);
    for (let y = 0; y < src.h; y++) for (let x = 0; x < src.w; x++) out.px[(y + 1) * Wd + x + 1] = src.px[y * src.w + x];
    const g = out.px.slice(), at = (x, y) => (x >= 0 && y >= 0 && x < Wd && y < Hd ? g[y * Wd + x] : 0);
    for (let y = 0; y < Hd; y++) for (let x = 0; x < Wd; x++) {
      if (at(x, y) >>> 24) continue;
      const right = at(x + 1, y), down = at(x, y + 1), left = at(x - 1, y), up = at(x, y - 1);
      const litSide = (right >>> 24) || (down >>> 24); // subject lies right/below: this edge faces top-left
      const nb = [right, down, left, up].find((c) => c >>> 24); if (!nb) continue;
      out.px[y * Wd + x] = P.col(sameHueDarker(nb, litSide && !((left >>> 24) || (up >>> 24)) ? 2 : 4));
    }
    return out;
  };
  const sel = selout(nat), rim = selout(rimOnly);
  let changed = 0; for (let i = 0; i < nat.px.length; i++) if (nat.px[i] !== rimOnly.px[i]) changed++;
  console.log("  ", name, "rim changed", changed, "px of", P.colorCount(nat).reduce((t, e) => t + e.n, 0));
  P.save(nat, OUT + "/" + name + ".png"); P.save(sel, OUT + "/" + name + "_selout.png"); P.save(rim, OUT + "/" + name + "_rim.png");
  sheet.push({ buf: nat, label: name + " none", scale: 4 }, { buf: sel, label: "selout", scale: 4 }, { buf: rim, label: "rim+selout", scale: 4 }, { buf: rim, label: "1x", scale: 1 });
}
P.save(P.sheet(sheet, { cols: 8, fit: 180 }), OUT + "/props_step2.png");
