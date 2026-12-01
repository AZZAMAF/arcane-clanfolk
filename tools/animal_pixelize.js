const P = require("/home/zamxy/.claude/skills/codixel/core/pixel.js");
const fs = require("fs");
const [W, OUT, name] = process.argv.slice(2);
// rows from the sheet; flip = frames whose head points left (game sprites face right)
const CFG = {
  deer: { grid: 6.2, rows: [
    ["idle", 160, [0,1,2,3,4,5]], ["graze", 200, [0,1,2], [0,1,2]], ["alert", 160, [], [3,4,5]],
    ["walk", 120, [0]], ["run", 80, [0]], ["startle", 90, []] ] },
  cow: { grid: 5.0, rows: [
    ["idle", 180, [0,1,2,3,4,5]], ["graze", 220, [0,1,2,3,4,5]], ["walk", 130, [0,1,2,3,4,5]],
    ["run", 90, [0,1,2,3,5]], ["rest", 260, [0,1,2,3,4]] ] },
  sheep: { grid: 6.1, rows: [
    ["idle", 170, [3]], ["graze", 200, []], ["walk", 120, []], ["run", 85, []], ["shorn_idle", 170, []] ] },
}[name];
const im = P.load(W + "/in/" + name + ".png");
const sheetRows = JSON.parse(fs.readFileSync(W + "/" + name + "_comps.json"));
const isBg = (c) => { const [r, g, b] = P.unpack(c); const mx = Math.max(r, g, b), mn = Math.min(r, g, b), l = (r + g + b) / 3;
  // only the checker itself: near-black, the ~90 grey, and very neutral in-betweens;
  // the deer's dark brown lower legs are low-chroma too and must survive
  return (mx - mn < 10 && (l < 16 || (l > 70 && l < 112))) || (mx - mn < 6 && l < 112); };
const flip = (b) => { const o = new P.Buf(b.w, b.h); for (let y = 0; y < b.h; y++) for (let x = 0; x < b.w; x++) o.px[y * b.w + b.w - 1 - x] = b.px[y * b.w + x]; return o; };
function keepBiggest(b) {
  const lab = new Int32Array(b.w * b.h).fill(-1), sizes = [];
  for (let i = 0; i < lab.length; i++) { if (!(b.px[i] >>> 24) || lab[i] >= 0) continue;
    const st = [i]; lab[i] = sizes.length; let n = 0;
    while (st.length) { const j = st.pop(); n++; const x = j % b.w, y = (j / b.w) | 0;
      for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) { const xx = x + dx, yy = y + dy;
        if (xx < 0 || yy < 0 || xx >= b.w || yy >= b.h) continue; const k = yy * b.w + xx;
        if ((b.px[k] >>> 24) && lab[k] < 0) { lab[k] = sizes.length; st.push(k); } } }
    sizes.push(n); }
  const best = sizes.indexOf(Math.max(...sizes)), o = new P.Buf(b.w, b.h);
  for (let i = 0; i < lab.length; i++) if (lab[i] === best) o.px[i] = b.px[i];
  return o;
}
// cut one frame: flood the checker in from the border, then drop the ground shadow
// (very dark pixels in the bottom band of the frame)
function cut(c) {
  const M = 6, X0 = c.x0 - M, Y0 = c.y0 - M, BW = c.x1 - c.x0 + 1 + 2 * M, BH = c.y1 - c.y0 + 1 + 2 * M;
  const gone = new Uint8Array(BW * BH), st = [];
  for (let x = 0; x < BW; x++) st.push(x, (BH - 1) * BW + x);
  for (let y = 0; y < BH; y++) st.push(y * BW, y * BW + BW - 1);
  while (st.length) { const k = st.pop(); if (gone[k]) continue;
    const x = k % BW, y = (k / BW) | 0; if (!isBg(im.get(X0 + x, Y0 + y))) continue; gone[k] = 1;
    if (x > 0) st.push(k - 1); if (x < BW - 1) st.push(k + 1); if (y > 0) st.push(k - BW); if (y < BH - 1) st.push(k + BW); }
  const b = new P.Buf(BW, BH);
  for (let y = 0; y < BH; y++) for (let x = 0; x < BW; x++) if (!gone[y * BW + x]) b.px[y * BW + x] = im.get(X0 + x, Y0 + y);
  // checker squares trapped between legs: the flood cannot reach them, so drop neutral
  // grey and neutral black anywhere inside the frame
  for (let i = 0; i < b.px.length; i++) { const v = b.px[i]; if (!(v >>> 24)) continue;
    const [r, g, bl] = P.unpack(v), mx = Math.max(r, g, bl), mn = Math.min(r, g, bl), l = (r + g + bl) / 3;
    if ((mx - mn < 10 && l > 70 && l < 112) || (mx - mn < 8 && l < 14)) b.px[i] = 0; }
  // ground shadow: in each column, keep dark pixels just under the lowest lit pixel (the
  // hoof under a leg) and drop the dark pixels below that or with no leg above them
  const band = Math.round(BH * (1 - SHADOW_BAND)), K = Math.round(BH * HOOF);
  const lum = (v) => { const [r, g, bl] = P.unpack(v); return (r + g + bl) / 3; };
  for (let x = 0; x < BW; x++) {
    let low = -1;
    for (let y = BH - 1; y >= 0; y--) { const v = b.px[y * BW + x]; if ((v >>> 24) && lum(v) >= LIT) { low = y; break; } }
    for (let y = Math.max(band, low + K + 1); y < BH; y++) { const i = y * BW + x, v = b.px[i]; if ((v >>> 24) && lum(v) < SHADOW_LUM) b.px[i] = 0; }
  }
  return keepBiggest(P.erode(b, 1));
}
const SHADOW_BAND = +(process.env.SBAND || 0.3), SHADOW_LUM = +(process.env.SLUM || 34), LIT = +(process.env.LIT || 40), HOOF = +(process.env.HOOF || 0.035);
// split sheet rows into anims (deer row 1 holds graze 0-2 and alert 3-5)
const anims = []; let si = 0;
for (const [anim, delay, flips, pick] of CFG.rows) {
  const row = sheetRows[si]; const idx = pick || row.map((_, i) => i);
  anims.push({ anim, delay, flips, frames: idx.map((i) => ({ c: row[i], i })) });
  if (!pick || pick[pick.length - 1] === row.length - 1) si++;
}
const out = {}, show = [];
let pal = null;
for (const a of anims) {
  const fr = a.frames.map((f) => f.c), row = sheetRows[sheetRows.findIndex((r) => r.includes ? r.some((c) => c.id === fr[0].id) : 0)];
  const pitch = (row[row.length - 1].x0 - row[0].x0) / (row.length - 1);
  const raws = a.frames.map((f) => { const b = cut(f.c); return a.flips.includes(f.i) ? flip(b) : b; });
  // offset of each frame from its sheet column, mirrored for flipped frames
  // place by the frame's center relative to its sheet column center; mirrored for flipped frames
  const offs = a.frames.map((f, k) => { const cx = (f.c.x0 + f.c.x1) / 2 - ((row[0].x0 + row[0].x1) / 2 + f.i * pitch);
    return (a.flips.includes(f.i) ? -cx : cx) - raws[k].w / 2; });
  const left = Math.min(...offs), base = Math.max(...fr.map((c) => c.y1)), top = Math.min(...fr.map((c) => c.y0));
  const cw = Math.ceil(Math.max(...raws.map((b, k) => offs[k] - left + b.w))), ch = base - top + 1 + 12;
  const cells = raws.map((b, k) => { const o = new P.Buf(cw, ch); const ox = Math.round(offs[k] - left), oy = fr[k].y0 - top;
    for (let y = 0; y < b.h; y++) for (let x = 0; x < b.w; x++) { const v = b.px[y * b.w + x]; if (v >>> 24) o.px[(oy + y) * cw + ox + x] = v; } return o; });
  if (!pal) pal = P.quantize(cells[0], 20).palette;
  const small = cells.map((f) => keepBiggest(P.smoothEdge(P.cleanup(P.resize(P.quantize(f, 20, { palette: pal }).buf, Math.round(f.w / CFG.grid), { mode: true }), { tol: 20 }))));
  // common bounds so frames line up and stay the same size
  let bx0 = 1e9, by0 = 1e9, bx1 = -1, by1 = -1;
  for (const s of small) { const bb = P.bounds(s); if (!bb) continue; bx0 = Math.min(bx0, bb.x); by0 = Math.min(by0, bb.y); bx1 = Math.max(bx1, bb.x + bb.w - 1); by1 = Math.max(by1, bb.y + bb.h - 1); }
  out[a.anim] = { delay: a.delay, frames: small.map((s) => P.crop(s, bx0, by0, bx1 - bx0 + 1, by1 - by0 + 1)) };
  const e = out[a.anim].frames.map((f) => P.edgeCheck(f));
  console.log(name, a.anim, out[a.anim].frames.length, "frames", out[a.anim].frames[0].w + "x" + out[a.anim].frames[0].h, "nubs", e.reduce((t, x) => t + x.nubs.length, 0), "holes", e.reduce((t, x) => t + x.holes.length, 0));
  out[a.anim].frames.forEach((f, i) => show.push({ buf: f, label: a.anim + " " + (i + 1), scale: 4 }));
  fs.writeFileSync(OUT + "/" + name + "_" + a.anim + ".gif", P.gif(out[a.anim].frames, { delay: a.delay, scale: 4 }));
}
P.save(P.sheet(show, { cols: 6 }), OUT + "/" + name + "_frames.png");
fs.writeFileSync(W + "/" + name + "_frames.json", JSON.stringify(Object.fromEntries(Object.entries(out).map(([k, v]) => [k, { delay: v.delay, frames: v.frames.map((b) => ({ w: b.w, h: b.h, px: Array.from(b.px) })) }]))));
