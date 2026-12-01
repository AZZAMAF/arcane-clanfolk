const P = require("/home/zamxy/.claude/skills/codixel/core/pixel.js");
const fs = require("fs");
const [W, name] = process.argv.slice(2);
const im = P.load(W + "/in/" + name + ".png");
// checker background: neutral black and neutral grey ~90
const isBg = (c) => { const [r, g, b] = P.unpack(c); const mx = Math.max(r, g, b), mn = Math.min(r, g, b), l = (r + g + b) / 3;
  return mx - mn < 13 && l < 125; };
const w = im.w, h = im.h, mask = new Uint8Array(w * h);
for (let i = 0; i < w * h; i++) mask[i] = isBg(im.px[i]) ? 0 : 1;
const lab = new Int32Array(w * h).fill(-1), comps = [];
for (let i = 0; i < w * h; i++) {
  if (!mask[i] || lab[i] >= 0) continue;
  const st = [i]; lab[i] = comps.length; let x0 = 1e9, y0 = 1e9, x1 = -1, y1 = -1, n = 0;
  while (st.length) { const j = st.pop(); n++; const x = j % w, y = (j / w) | 0;
    if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y;
    for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) { const xx = x + dx, yy = y + dy;
      if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue; const k = yy * w + xx;
      if (mask[k] && lab[k] < 0) { lab[k] = comps.length; st.push(k); } } }
  comps.push({ id: comps.length, x0, y0, x1, y1, n });
}
let big = comps.filter((c) => c.n > 6000 && c.y1 - c.y0 > 80);
// rows: cluster by vertical center
big.sort((a, b) => (a.y0 + a.y1) - (b.y0 + b.y1));
const rows = []; for (const c of big) { const cy = (c.y0 + c.y1) / 2, r = rows.find((r) => Math.abs(r.cy - cy) < 150); if (r) r.items.push(c); else rows.push({ cy, items: [c] }); }
rows.forEach((r) => r.items.sort((a, b) => a.x0 - b.x0));
console.log(name, "rows", rows.map((r) => r.items.length).join(","), "small comps dropped", comps.length - big.length);
fs.writeFileSync(W + "/" + name + "_comps.json", JSON.stringify(rows.map((r) => r.items)));
fs.writeFileSync(W + "/" + name + "_lab.bin", Buffer.from(lab.buffer));
const items = []; rows.forEach((r, ri) => r.items.forEach((c, k) => { const b = new P.Buf(c.x1 - c.x0 + 1, c.y1 - c.y0 + 1);
  for (let y = c.y0; y <= c.y1; y++) for (let x = c.x0; x <= c.x1; x++) { const i = y * w + x; if (lab[i] === c.id) b.px[(y - c.y0) * b.w + x - c.x0] = im.px[i]; }
  items.push({ buf: b, label: ri + "-" + k }); }));
P.save(P.sheet(items, { cols: 6, fit: 110 }), W + "/" + name + "_step1.png");
