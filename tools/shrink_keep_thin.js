// Shrink keeping thin lines: a target cell is opaque if any source pixel in it is, and takes
// the most common opaque colour of that cell.
const P = require("/home/zamxy/.claude/skills/codixel/core/pixel.js");
const [inp, out, tw] = process.argv.slice(2);
const src = P.load(inp), w = +tw, h = Math.round(src.h * w / src.w), o = new P.Buf(w, h);
for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
  const x0 = Math.floor(x * src.w / w), x1 = Math.max(x0 + 1, Math.floor((x + 1) * src.w / w));
  const y0 = Math.floor(y * src.h / h), y1 = Math.max(y0 + 1, Math.floor((y + 1) * src.h / h));
  const count = new Map();
  for (let j = y0; j < y1; j++) for (let i = x0; i < x1; i++) { const c = src.px[j * src.w + i]; if (c >>> 24) count.set(c, (count.get(c) || 0) + 1); }
  let best = 0, bn = 0; for (const [c, n] of count) if (n > bn) { best = c; bn = n; }
  o.px[y * w + x] = best;
}
P.save(o, out);
console.log(out, w + "x" + h);
