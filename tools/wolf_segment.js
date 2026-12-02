const P = require("/home/zamxy/.claude/skills/codixel/core/pixel.js");
const [W, OUT] = process.argv.slice(2);
const im = P.load(W + "/in/wolf.png");
const BG = [86, 76, 75];
// background: close to the warm grey; drop shadow: same warm grey but darker (low chroma)
const isBg = (c) => { const [r, g, b] = P.unpack(c);
  const warm = r - b, lum = (r + g + b) / 3;
  // background and its drop shadow are warm grey (red above blue); the wolf's far legs are a
  // cool grey of similar brightness, so warmth is what separates them
  if (lum < 62 && warm >= 3 && warm <= 10 && Math.abs(g - b) < 8) return true; // dark neutral drop shadow
  if (warm < 5 || Math.abs(g - b) > 12) return false;
  const d = Math.abs(r - BG[0]) + Math.abs(g - BG[1]) + Math.abs(b - BG[2]);
  return d < 30 || (lum < 84 && lum > 28 && warm < 18); };
const w = im.w, h = im.h, mask = new Uint8Array(w * h);
for (let i = 0; i < w * h; i++) mask[i] = isBg(im.px[i]) ? 0 : 1;
// connected components (8-way), keep big ones
const lab = new Int32Array(w * h).fill(-1), comps = [];
for (let i = 0; i < w * h; i++) {
  if (!mask[i] || lab[i] >= 0) continue;
  const st = [i]; lab[i] = comps.length; let x0 = 1e9, y0 = 1e9, x1 = -1, y1 = -1, n = 0;
  while (st.length) { const j = st.pop(); n++; const x = j % w, y = (j / w) | 0;
    x0 = Math.min(x0, x); x1 = Math.max(x1, x); y0 = Math.min(y0, y); y1 = Math.max(y1, y);
    for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) { const xx = x + dx, yy = y + dy;
      if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue; const k = yy * w + xx;
      if (mask[k] && lab[k] < 0) { lab[k] = comps.length; st.push(k); } } }
  comps.push({ id: comps.length, x0, y0, x1, y1, n });
}
const big = comps.filter((c) => c.n > 15000 && c.y1 - c.y0 > 60).sort((a, b) => (Math.round(a.y0 / 250) - Math.round(b.y0 / 250)) || a.x0 - b.x0);
console.log("frames", big.length);
for (const c of big) console.log(c.id, "x", c.x0, "y", c.y0, "w", c.x1 - c.x0 + 1, "h", c.y1 - c.y0 + 1, "n", c.n);
require("fs").writeFileSync(W + "/wolf_comps.json", JSON.stringify(big));
// debug: each frame cut out on its own
const items = big.map((c, k) => { const b = new P.Buf(c.x1 - c.x0 + 1, c.y1 - c.y0 + 1);
  for (let y = c.y0; y <= c.y1; y++) for (let x = c.x0; x <= c.x1; x++) { const i = y * w + x; if (lab[i] === c.id) b.px[(y - c.y0) * b.w + x - c.x0] = im.px[i]; }
  return { buf: b, label: "#" + k }; });
P.save(P.sheet(items, { cols: 8, fit: 120 }), OUT + "/wolf_step1.png");
