// Draws NeedSense's icon in Palette A (design spec section 5.9): the Need die with an upgrade arrow on a badge (the owner's
// pick of three candidates, 2026-12-02), from one shape description:
//   - the in-game icon, Media/icon.tga: 64 by 64, 32 bit, a round disc, transparent outside it (the AddOns list and the
//     minimap button, which shows it at 20 pixels);
//   - the listing thumbnail, .previews/thumbnail.png: 512 by 512, the full square (CurseForge wants at least 400 by 400).
// Each pixel is the average of 8 by 8 samples. No dependencies beyond Node's own modules.
// Usage: node make-icon.js --out <repo root> [--sheet <png>]
//   --out    writes <root>/Media/icon.tga, <root>/.previews/thumbnail.png and the small icons <root>/Media/icons/*.tga
//            (32 by 32: die, group, test, hide, info, loot, post, copy)
//   --sheet  writes a preview: the icon at 256, 100 and 48 pixels (square) and 64 and 20 pixels (round)
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');

const args = process.argv.slice(2);
function option(name) {
  const i = args.indexOf(name);
  return i >= 0 ? args[i + 1] : undefined;
}
const outRoot = option('--out');
const sheetPath = option('--sheet');
if (!outRoot && !sheetPath) {
  console.error('usage: node make-icon.js --out <repo root> [--sheet <png>]');
  process.exit(2);
}

const SAMPLES = 8;
const hex = (h) => [parseInt(h.slice(0, 2), 16), parseInt(h.slice(2, 4), 16), parseInt(h.slice(4, 6), 16)];
const C = {
  from: hex('14161b'), to: hex('2c3266'),
  accent: hex('9a9cff'), bright: hex('eef0f6'), fill: hex('14161b'), selected: hex('232850'),
};

// Shapes, in units of the picture's width (0 to 1, y down).
const inDisc = (x, y, cx, cy, r) => Math.hypot(x - cx, y - cy) <= r;
function inRoundRect(x, y, x0, y0, x1, y1, r) {
  const qx = Math.max(x0 + r - x, 0, x - (x1 - r));
  const qy = Math.max(y0 + r - y, 0, y - (y1 - r));
  return x >= x0 && x <= x1 && y >= y0 && y <= y1 && Math.hypot(qx, qy) <= r;
}
function inPolygon(x, y, pts) {
  let inside = false;
  for (let i = 0, j = pts.length - 1; i < pts.length; j = i++) {
    const [xi, yi] = pts[i];
    const [xj, yj] = pts[j];
    if ((yi > y) !== (yj > y) && x < ((xj - xi) * (y - yi)) / (yj - yi) + xi) inside = !inside;
  }
  return inside;
}
// An upward arrow: a triangle head on a stem, centred on cx, from top to bottom.
function inArrow(x, y, cx, top, bottom, width) {
  const headH = (bottom - top) * 0.55;
  const head = [[cx, top], [cx + width / 2, top + headH], [cx - width / 2, top + headH]];
  return inPolygon(x, y, head) || inRoundRect(x, y, cx - width * 0.17, top + headH - 0.005, cx + width * 0.17, bottom, 0.012);
}

// The icon: a colour for a point, or null for the background. The Need die, with an upgrade arrow on a badge.
function design(x, y) {
  if (inDisc(x, y, 0.74, 0.26, 0.15)) {
    if (inArrow(x, y, 0.74, 0.165, 0.355, 0.15)) return C.fill;
    return C.accent;
  }
  if (inDisc(x, y, 0.74, 0.26, 0.185)) return null; // a gap between the badge and the die
  if (inRoundRect(x, y, 0.2, 0.3, 0.7, 0.8, 0.09)) {
    for (const [px, py] of [[0.32, 0.42], [0.45, 0.55], [0.58, 0.68]]) {
      if (inDisc(x, y, px, py, 0.052)) return C.selected;
    }
    return C.bright;
  }
  return null;
}
// The colour of one sample: the design over the gradient, or null outside the round icon's disc.
function sample(x, y, round) {
  if (round && !inDisc(x, y, 0.5, 0.5, 0.49)) return null;
  const c = design(x, y);
  if (c) return c;
  const t = Math.max(0, Math.min(1, (x + y) / 2));
  return C.from.map((v, i) => v + (C.to[i] - v) * t);
}

// RGBA rows, top to bottom.
function render(size, round) {
  const rgba = Buffer.alloc(size * size * 4);
  for (let py = 0; py < size; py++) {
    for (let px = 0; px < size; px++) {
      const sum = [0, 0, 0];
      let inside = 0;
      for (let i = 0; i < SAMPLES; i++) {
        for (let j = 0; j < SAMPLES; j++) {
          const c = sample((px + (i + 0.5) / SAMPLES) / size, (py + (j + 0.5) / SAMPLES) / size, round);
          if (!c) continue;
          inside++;
          sum[0] += c[0];
          sum[1] += c[1];
          sum[2] += c[2];
        }
      }
      const o = (py * size + px) * 4;
      if (inside > 0) {
        rgba[o] = Math.round(sum[0] / inside);
        rgba[o + 1] = Math.round(sum[1] / inside);
        rgba[o + 2] = Math.round(sum[2] / inside);
      }
      rgba[o + 3] = Math.round((255 * inside) / (SAMPLES * SAMPLES));
    }
  }
  return { width: size, height: size, rgba };
}

// The small icons (chat lines, the minimap menu, the loot recap): 32 by 32, the accent on transparent. Each is one shape
// description, a function from a point to "painted or not", sampled 8 by 8 per pixel like the big icon.
const ring = (x, y, cx, cy, r, w) => { const d = Math.hypot(x - cx, y - cy); return d <= r && d >= r - w; };
// Distance from (x, y) to the segment (ax, ay)-(bx, by).
function segDist(x, y, ax, ay, bx, by) {
  const dx = bx - ax, dy = by - ay;
  const t = Math.max(0, Math.min(1, ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)));
  return Math.hypot(x - (ax + t * dx), y - (ay + t * dy));
}
const SMALL = {
  // a die face, three pips cut out
  die: (x, y) => inRoundRect(x, y, 0.1, 0.1, 0.9, 0.9, 0.16) &&
    ![[0.3, 0.3], [0.5, 0.5], [0.7, 0.7]].some(([px, py]) => inDisc(x, y, px, py, 0.075)),
  // two heads with shoulders, the back one smaller
  group: (x, y) => {
    if (inDisc(x, y, 0.36, 0.3, 0.14) || (y >= 0.52 && y <= 0.9 && inDisc(x, y, 0.36, 0.92, 0.3))) return true;
    if (inDisc(x, y, 0.36, 0.3, 0.19) || (y >= 0.47 && inDisc(x, y, 0.36, 0.92, 0.35))) return false; // a gap round the front one
    return inDisc(x, y, 0.7, 0.34, 0.11) || (y >= 0.52 && y <= 0.9 && inDisc(x, y, 0.7, 0.9, 0.22));
  },
  // a magnifier
  test: (x, y) => ring(x, y, 0.42, 0.42, 0.3, 0.1) || segDist(x, y, 0.64, 0.64, 0.86, 0.86) <= 0.07,
  // an eye with a slash through it
  hide: (x, y) => {
    const d = segDist(x, y, 0.14, 0.86, 0.86, 0.14);
    if (d <= 0.045) return true;
    if (d <= 0.1) return false;
    const lens = inDisc(x, y, 0.5, 0.95, 0.62) && inDisc(x, y, 0.5, 0.05, 0.62);
    return lens && !inDisc(x, y, 0.5, 0.5, 0.11);
  },
  // an "i" in a ring
  info: (x, y) => ring(x, y, 0.5, 0.5, 0.44, 0.08) || inDisc(x, y, 0.5, 0.29, 0.06) ||
    inRoundRect(x, y, 0.45, 0.42, 0.55, 0.74, 0.03),
  // a bag with a coin cut out
  loot: (x, y) => {
    const body = inDisc(x, y, 0.5, 0.64, 0.3);
    const neck = inPolygon(x, y, [[0.4, 0.22], [0.6, 0.22], [0.7, 0.5], [0.3, 0.5]]);
    const rim = inRoundRect(x, y, 0.33, 0.12, 0.67, 0.22, 0.03);
    return (body || neck || rim) && !inDisc(x, y, 0.5, 0.64, 0.1);
  },
  // a speech bubble with three dots cut out
  post: (x, y) => {
    const bubble = inRoundRect(x, y, 0.08, 0.12, 0.92, 0.68, 0.12) || inPolygon(x, y, [[0.22, 0.6], [0.22, 0.9], [0.5, 0.6]]);
    return bubble && ![0.3, 0.5, 0.7].some((px) => inDisc(x, y, px, 0.4, 0.05));
  },
  // two sheets: an outlined one behind a solid one
  copy: (x, y) => {
    if (inRoundRect(x, y, 0.38, 0.3, 0.8, 0.9, 0.05)) return true;
    if (inRoundRect(x, y, 0.33, 0.25, 0.85, 0.95, 0.07)) return false;
    return inRoundRect(x, y, 0.2, 0.1, 0.62, 0.7, 0.05) && !inRoundRect(x, y, 0.28, 0.18, 0.54, 0.62, 0.02);
  },
};

function renderMask(size, mask) {
  const rgba = Buffer.alloc(size * size * 4);
  for (let py = 0; py < size; py++) {
    for (let px = 0; px < size; px++) {
      let inside = 0;
      for (let i = 0; i < SAMPLES; i++) {
        for (let j = 0; j < SAMPLES; j++) {
          if (mask((px + (i + 0.5) / SAMPLES) / size, (py + (j + 0.5) / SAMPLES) / size)) inside++;
        }
      }
      const o = (py * size + px) * 4;
      rgba[o] = C.accent[0];
      rgba[o + 1] = C.accent[1];
      rgba[o + 2] = C.accent[2];
      rgba[o + 3] = Math.round((255 * inside) / (SAMPLES * SAMPLES));
    }
  }
  return { width: size, height: size, rgba };
}

// 32 bit uncompressed TGA, rows bottom to top, BGRA.
function tga(img) {
  const header = Buffer.alloc(18);
  header[2] = 2;
  header.writeUInt16LE(img.width, 12);
  header.writeUInt16LE(img.height, 14);
  header[16] = 32;
  header[17] = 8; // 8 alpha bits, bottom-left origin
  const body = Buffer.alloc(img.width * img.height * 4);
  for (let y = 0; y < img.height; y++) {
    for (let x = 0; x < img.width; x++) {
      const s = (y * img.width + x) * 4;
      const d = ((img.height - 1 - y) * img.width + x) * 4;
      body[d] = img.rgba[s + 2];
      body[d + 1] = img.rgba[s + 1];
      body[d + 2] = img.rgba[s];
      body[d + 3] = img.rgba[s + 3];
    }
  }
  return Buffer.concat([header, body]);
}

const CRC_TABLE = [];
for (let n = 0; n < 256; n++) {
  let c = n;
  for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
  CRC_TABLE[n] = c >>> 0;
}
function crc32(buf) {
  let c = 0xffffffff;
  for (const b of buf) c = CRC_TABLE[(c ^ b) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}
function chunk(type, data) {
  const len = Buffer.alloc(4);
  len.writeUInt32BE(data.length);
  const typed = Buffer.concat([Buffer.from(type, 'ascii'), data]);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(typed));
  return Buffer.concat([len, typed, crc]);
}
// 8 bit RGBA PNG.
function png(img) {
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(img.width, 0);
  ihdr.writeUInt32BE(img.height, 4);
  ihdr[8] = 8;
  ihdr[9] = 6;
  const raw = Buffer.alloc((img.width * 4 + 1) * img.height);
  for (let y = 0; y < img.height; y++) {
    img.rgba.copy(raw, y * (img.width * 4 + 1) + 1, y * img.width * 4, (y + 1) * img.width * 4);
  }
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk('IHDR', ihdr),
    chunk('IDAT', zlib.deflateSync(raw)),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

// Paints `img` onto `canvas` at (left, top), blending by its alpha.
function blit(canvas, img, left, top) {
  for (let y = 0; y < img.height; y++) {
    for (let x = 0; x < img.width; x++) {
      const s = (y * img.width + x) * 4;
      const d = ((top + y) * canvas.width + left + x) * 4;
      const a = img.rgba[s + 3] / 255;
      for (let k = 0; k < 3; k++) canvas.rgba[d + k] = Math.round(img.rgba[s + k] * a + canvas.rgba[d + k] * (1 - a));
      canvas.rgba[d + 3] = 255;
    }
  }
}

if (sheetPath) {
  const GAP = 24;
  const columns = [[256, false], [100, false], [48, false], [64, true], [20, true]];
  const width = columns.reduce((w, [s]) => w + s + GAP, GAP);
  const height = 256 + 2 * GAP;
  const canvas = { width, height, rgba: Buffer.alloc(width * height * 4) };
  for (let i = 0; i < width * height; i++) canvas.rgba.set([58, 62, 70, 255], i * 4); // a mid grey, like a game frame
  let left = GAP;
  for (const [size, round] of columns) {
    blit(canvas, render(size, round), left, GAP + Math.floor((256 - size) / 2));
    left += size + GAP;
  }
  fs.mkdirSync(path.dirname(sheetPath), { recursive: true });
  fs.writeFileSync(sheetPath, png(canvas));
  console.log('wrote ' + sheetPath);
}

if (outRoot) {
  const icon = path.join(outRoot, 'Media', 'icon.tga');
  const thumb = path.join(outRoot, '.previews', 'thumbnail.png');
  fs.mkdirSync(path.dirname(icon), { recursive: true });
  fs.mkdirSync(path.dirname(thumb), { recursive: true });
  fs.writeFileSync(icon, tga(render(64, true)));
  fs.writeFileSync(thumb, png(render(512, false)));
  console.log('wrote ' + icon + ' and ' + thumb);
  const small = path.join(outRoot, 'Media', 'icons');
  fs.mkdirSync(small, { recursive: true });
  for (const [name, mask] of Object.entries(SMALL)) fs.writeFileSync(path.join(small, name + '.tga'), tga(renderMask(32, mask)));
  console.log('wrote ' + Object.keys(SMALL).length + ' small icons to ' + small);
}
