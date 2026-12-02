// Cut the one object off a flat magenta (or any flat-colour) background and shrink it to a
// game size, keeping thin lines. usage: node magenta_cut.js <in> <out.png> <width>
const P = require("/home/zamxy/.claude/skills/codixel/core/pixel.js");
const [inp, out, tw] = process.argv.slice(2);
const im = P.load(inp), w = im.w, h = im.h;
const isKey = (c) => { const [r, g, b] = P.unpack(c); return (r > 150 && b > 150 && g < 120 && Math.abs(r - b) < 90) || (r - g > 50 && b - g > 40); };
// largest non-key component
const lab = new Int32Array(w * h).fill(-1); let best = -1, bestN = 0, id = 0;
for (let i = 0; i < w * h; i++) { if (lab[i] >= 0 || isKey(im.px[i])) continue;
  const st = [i]; lab[i] = id; let n = 0;
  while (st.length) { const j = st.pop(); n++; const x = j % w;
    for (const k of [j - 1, j + 1, j - w, j + w]) { if (k < 0 || k >= w * h || (k === j - 1 && x === 0) || (k === j + 1 && x === w - 1)) continue;
      if (lab[k] < 0 && !isKey(im.px[k])) { lab[k] = id; st.push(k); } } }
  if (n > bestN) { bestN = n; best = id; } id++; }
const cut = new P.Buf(w, h);
for (let i = 0; i < w * h; i++) if (lab[i] === best) cut.px[i] = im.px[i];
const t = P.trim(P.erode(cut, 1), 0);
const W = +tw, H = Math.round(t.h * W / t.w), o = new P.Buf(W, H);
for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
  const x0 = Math.floor(x * t.w / W), x1 = Math.max(x0 + 1, Math.floor((x + 1) * t.w / W));
  const y0 = Math.floor(y * t.h / H), y1 = Math.max(y0 + 1, Math.floor((y + 1) * t.h / H));
  const count = new Map(); let dark = 0, darkN = 0, all = (x1 - x0) * (y1 - y0), op = 0;
  for (let j = y0; j < y1; j++) for (let i = x0; i < x1; i++) { const c = t.px[j * t.w + i]; if (!(c >>> 24)) continue; op++;
    const [r, g, b] = P.unpack(c); if (r + g + b < 150) { darkN++; dark = c; }
    count.set(c, (count.get(c) || 0) + 1); }
  if (op < all * 0.3) continue;
  let bc = 0, bn = 0; for (const [c, n] of count) if (n > bn) { bc = c; bn = n; }
  // outline wins when a fair share of the cell is outline, so the silhouette stays inked
  o.px[y * W + x] = darkN > op * 0.3 ? dark : bc;
}
P.save(P.cleanup(o, { tol: 20 }), out);
console.log(out, W + "x" + H);
