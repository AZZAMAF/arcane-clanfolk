const P = require("/home/zamxy/.claude/skills/codixel/core/pixel.js");
const [W, OUT] = process.argv.slice(2);
const im = P.load(W + "/in/wolf.png");
const comps = JSON.parse(require("fs").readFileSync(W + "/wolf_comps.json"));
const BG = [86, 76, 75];
const isBg = (c) => { const [r, g, b] = P.unpack(c); const warm = r - b, lum = (r + g + b) / 3;
  if (lum < 62 && warm >= 3 && warm <= 10 && Math.abs(g - b) < 8) return true;
  if (warm < 5 || Math.abs(g - b) > 12) return false;
  const d = Math.abs(r - BG[0]) + Math.abs(g - BG[1]) + Math.abs(b - BG[2]);
  return d < 30 || (lum < 84 && lum > 28 && warm < 18); };
// drop specks that are not joined to the body (8-way)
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
  let dropped = 0; for (let i = 0; i < lab.length; i++) { if (lab[i] === best) o.px[i] = b.px[i]; else if (lab[i] >= 0) dropped++; }
  if (dropped) console.log("   dropped", dropped, "speck px");
  return o;
}
const ROWS = { idle: [0, 6], walk: [6, 12], run: [12, 18], lunge: [18, 24], retreat: [24, 32] };
const GRID = +(process.env.WOLFGRID || 5.7); // reference px per art pixel; 8.2 gives the 52 px game-scale wolf
// one cell per row: same size for every frame so they line up; place each frame at its
// offset inside its sheet column and stand it on the row's baseline
const cells = {};
for (const [row, [a, b]] of Object.entries(ROWS)) {
  const fr = comps.slice(a, b);
  const pitch = (fr[fr.length - 1].x0 - fr[0].x0) / (fr.length - 1);
  const base = Math.max(...fr.map((c) => c.y1)), top = Math.min(...fr.map((c) => c.y0));
  const offs = fr.map((c, i) => c.x0 - (fr[0].x0 + i * pitch));
  const left = Math.min(...offs), cw = Math.ceil(Math.max(...fr.map((c, i) => offs[i] - left + c.x1 - c.x0 + 1))) + 8, ch = base - top + 1 + 8;
  cells[row] = fr.map((c, i) => {
    // flood the background in from a margin around the frame; the wolf's dark red outline
    // stops it, so the dark far legs inside the outline survive even though their grey is
    // close to the background
    const M = 12, X0 = c.x0 - M, Y0 = c.y0 - M, BW = c.x1 - c.x0 + 1 + 2 * M, BH = c.y1 - c.y0 + 1 + 2 * M;
    const gone = new Uint8Array(BW * BH), st = [];
    for (let x = 0; x < BW; x++) st.push(x, (BH - 1) * BW + x);
    for (let y = 0; y < BH; y++) st.push(y * BW, y * BW + BW - 1);
    while (st.length) { const k = st.pop(); if (gone[k]) continue;
      const x = k % BW, y = (k / BW) | 0; if (!isBg(im.get(X0 + x, Y0 + y))) continue; gone[k] = 1;
      if (x > 0) st.push(k - 1); if (x < BW - 1) st.push(k + 1); if (y > 0) st.push(k - BW); if (y < BH - 1) st.push(k + BW); }
    const b2 = new P.Buf(cw + 2 * M, ch + 2 * M);
    const ox = Math.round(offs[i] - left) + 4, oy = c.y0 - top + 4;
    for (let y = 0; y < BH; y++) for (let x = 0; x < BW; x++) if (!gone[y * BW + x]) {
      const tx = ox + x, ty = oy + y; if (tx >= 0 && ty >= 0 && tx < b2.w && ty < b2.h) b2.px[ty * b2.w + tx] = im.get(X0 + x, Y0 + y); }
    // ground shadow left under the paws: dark low-chroma pixels in the bottom band of the
    // frame that the flood could not reach (paws themselves are cream, the outline is red)
    const yBand = oy + (c.y1 - c.y0) + M - 22;
    for (let y = Math.max(0, yBand); y < b2.h; y++) for (let x = 0; x < b2.w; x++) {
      const v = b2.px[y * b2.w + x]; if (!(v >>> 24)) continue;
      const [r, g, bl] = P.unpack(v), l = (r + g + bl) / 3;
      if (l < 80 && Math.abs(r - bl) < 14 && Math.abs(g - bl) < 12) b2.px[y * b2.w + x] = 0; }
    return P.erode(b2, 1);
  });
}
// one palette for every frame, taken from the first idle frame at full size
const pal = P.quantize(cells.idle[0], 16).palette;
const out = {}, show = [];
for (const [row, frames] of Object.entries(cells)) {
  out[row] = frames.map((f) => {
    const q = P.quantize(f, 16, { palette: pal }).buf;
    return keepBiggest(P.smoothEdge(P.cleanup(P.resize(q, Math.round(f.w / GRID), { mode: true }), { tol: 20 })));
  });
  const e = out[row].map((f) => P.edgeCheck(f)), fw = out[row][0];
  console.log(row, out[row].length, "frames", fw.w + "x" + fw.h, "nubs", e.reduce((t, x) => t + x.nubs.length, 0), "holes", e.reduce((t, x) => t + x.holes.length, 0));
  out[row].forEach((f, i) => show.push({ buf: f, label: row + " " + (i + 1), scale: 3 }));
  const delay = { idle: 160, walk: 120, run: 80, lunge: 90, retreat: 110 }[row];
  require("fs").writeFileSync(OUT + "/wolf_" + row + ".gif", P.gif(out[row], { delay, scale: 4 }));
}
P.save(P.sheet(show, { cols: 8 }), OUT + "/wolf_step2.png");
require("fs").writeFileSync(W + "/wolf_frames.json", JSON.stringify(Object.fromEntries(Object.entries(out).map(([k, v]) => [k, v.map((b) => ({ w: b.w, h: b.h, px: Array.from(b.px) }))]))));
