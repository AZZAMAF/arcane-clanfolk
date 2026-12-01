// Builds an 8-frame front walk cycle from a villager drawing and saves a preview
// sheet + GIF. Usage: node tools/walk_preview.js lumberjack
const P = require(process.env.HOME + "/.claude/skills/codixel/core/pixel.js");
const name = process.argv[2] || "lumberjack";
const src = P.load(`art/characters/${name}.png`);
const W = src.w, H = src.h;

// Regions read off the ruler for lumberjack.png (22x27).
const LEG_TOP = 22; // first row of the legs
const LEFT_LEG = [0, 7]; // x range [from, to) of the left leg
const LEFT_ARM = { x0: 0, x1: 4, y0: 15, y1: 21 }; // left hand + sleeve
const RIGHT_ARM = { x0: 12, x1: W, y0: 11, y1: 21 }; // right hand + axe

const inBox = (b, x, y) => x >= b.x0 && x < b.x1 && y >= b.y0 && y < b.y1;
const solidPx = (c) => (c >>> 24) !== 0;

const HEAD_BOTTOM = 12; // rows above this are the head (lags one frame behind the body)

// One frame: body/head offsets, sideways sway, per-leg lift, per-arm offset.
function frame({ bodyDy, headDy, dx = 0, liftL, liftR, armL, armR }) {
  const out = new P.Buf(W + 2, H + 3); // spare room so sway and bob never cut pixels
  const OX = 1, OY = 2;
  const put = (x, y, c) => {
    if (solidPx(c)) out.pset(x + OX, y + OY, c);
  };
  // legs first (behind the body); a lifted leg tucks its foot up
  for (let y = LEG_TOP; y < H; y++) {
    for (let x = 0; x < W; x++) {
      const lift = x >= LEFT_LEG[0] && x < LEFT_LEG[1] ? liftL : liftR;
      put(x, y - lift, src.get(x, y));
    }
  }
  // body, head and arms
  for (let y = 0; y < LEG_TOP; y++) {
    for (let x = 0; x < W; x++) {
      let dy = y < HEAD_BOTTOM ? headDy : bodyDy;
      if (inBox(LEFT_ARM, x, y)) dy += armL;
      else if (inBox(RIGHT_ARM, x, y)) dy += armR;
      put(x + dx, y + dy, src.get(x, y));
    }
  }
  // close the neck seam when the body drops below the lagging head
  for (let x = 0; x < W; x++) {
    const neck = src.get(x, HEAD_BOTTOM);
    if (!solidPx(neck)) continue;
    for (let y = HEAD_BOTTOM + headDy; y < HEAD_BOTTOM + bodyDy; y++) {
      if (!solidPx(out.get(x + dx + OX, y + OY))) put(x + dx, y, neck);
    }
  }
  // close any seam between hips and legs when the body rises or sways
  for (let x = 0; x < W; x++) {
    const hip = src.get(x, LEG_TOP - 1);
    if (!solidPx(hip)) continue;
    for (let y = LEG_TOP - 1 + bodyDy; y < LEG_TOP; y++) {
      if (!solidPx(out.get(x + dx + OX, y + OY))) put(x + dx, y, hip);
    }
  }
  return out;
}

// 8-frame cycle: contact, down, pass, up for each leg.
const BODY = [0, 1, 0, -1, 0, 1, 0, -1];
const frames = BODY.map((bodyDy, i) => {
  const headDy = BODY[(i + 7) % 8]; // head follows one frame late
  const half = i < 4 ? 0 : 1; // 0: right leg swings, 1: left leg swings
  const phase = i % 4;
  const lift = [0, 0, 1, 2][phase];
  const sway = phase >= 2 ? (half === 0 ? -1 : 1) : 0; // lean over the planted leg
  const arm = [0, 1, 1, 1][phase] * (half === 0 ? 1 : -1);
  return frame({
    bodyDy, headDy, dx: sway,
    liftL: half === 1 ? lift : 0,
    liftR: half === 0 ? lift : 0,
    armL: arm, armR: -arm,
  });
});

const copyInto = (dst, f, ox, oy) => {
  for (let y = 0; y < f.h; y++) for (let x = 0; x < f.w; x++) {
    const c = f.get(x, y);
    if (solidPx(c)) dst.pset(ox + x, oy + y, c);
  }
};

// preview: reference, numbered frames at 8x, then all frames at 1x and 2x
const ref = new P.Buf(W + 2, H + 3);
copyInto(ref, src, 1, 2);
const items = [{ buf: ref, label: "REF", scale: 8 }];
frames.forEach((f, i) => items.push({ buf: f, label: String(i + 1), scale: 8 }));
const strip = new P.Buf((W + 4) * frames.length, H + 3);
frames.forEach((f, i) => copyInto(strip, f, i * (W + 4), 0));
items.push({ buf: strip, label: "1X", scale: 1 });
items.push({ buf: strip, label: "2X", scale: 2 });
P.save(P.sheet(items, { cols: 9 }), `art/preview/${name}_walk_sheet.png`);

// GIF needs a solid background
const solid = frames.map((f) => {
  const b = new P.Buf(W + 8, H + 6);
  b.clear(0xff2e5a3c);
  copyInto(b, f, 3, 1);
  return b;
});
require("fs").writeFileSync(`art/preview/${name}_walk.gif`, P.gif(solid, { delay: 85, scale: 8 }));

const diff = (a, b) => { let n = 0; for (let i = 0; i < a.px.length; i++) if (a.px[i] !== b.px[i]) n++; return n; };
console.log("changed px vs frame1:", frames.map((f) => diff(frames[0], f)).join(" "));
