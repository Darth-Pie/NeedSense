// Writes the four corner pictures of the rounded boxes (Skin.lua) as 32 bit TGA files: fill4, ring4, fill8 and ring8.
// Each picture is the top-left corner of a box drawn at twice the size it is shown at (the other three corners are the same
// picture flipped by texture coordinates): a quarter disc for a fill, a quarter ring one shown pixel thick for an edge.
// Also writes dropdown.tga, the Group page loot-spec button's drop-down mark (GroupPage.lua): a triangle pointing down,
// 16 by 16 and shown at 8 by 8, in place of the character U+25BE, which the game font may lack.
// White with an alpha channel, because the addon tints them. Usage: node make-corners.js <Media folder>
const fs = require('fs');
const path = require('path');

const out = process.argv[2];
if (!out) {
  console.error('usage: node make-corners.js <Media folder>');
  process.exit(2);
}
const SAMPLES = 8;

// How much of the pixel (x, y) lies inside the disc of radius `size` centred on the picture's bottom-right corner and, when
// `thickness` is given, outside the disc that much smaller.
function coverage(size, thickness, x, y) {
  let hit = 0;
  for (let i = 0; i < SAMPLES; i++) {
    for (let j = 0; j < SAMPLES; j++) {
      const px = x + (i + 0.5) / SAMPLES;
      const py = y + (j + 0.5) / SAMPLES;
      const d = Math.hypot(size - px, size - py);
      if (d <= size && (thickness === undefined || d >= size - thickness)) hit++;
    }
  }
  return hit / (SAMPLES * SAMPLES);
}

// The drop-down mark's corners, in picture pixels (y down): a triangle 14 wide and 8 tall, pointing down.
const TRIANGLE = [[1, 4], [15, 4], [8, 12]];

// How much of the pixel (x, y) lies inside TRIANGLE.
function triangleCoverage(x, y) {
  const [a, b, c] = TRIANGLE;
  let hit = 0;
  for (let i = 0; i < SAMPLES; i++) {
    for (let j = 0; j < SAMPLES; j++) {
      const px = x + (i + 0.5) / SAMPLES;
      const py = y + (j + 0.5) / SAMPLES;
      const side = (p, q) => (q[0] - p[0]) * (py - p[1]) - (q[1] - p[1]) * (px - p[0]);
      const s1 = side(a, b);
      const s2 = side(b, c);
      const s3 = side(c, a);
      if ((s1 >= 0 && s2 >= 0 && s3 >= 0) || (s1 <= 0 && s2 <= 0 && s3 <= 0)) hit++;
    }
  }
  return hit / (SAMPLES * SAMPLES);
}

// A square white picture of `size` pixels whose alpha at (x, y) is cover(x, y).
function tga(size, cover) {
  const header = Buffer.alloc(18);
  header[2] = 2;                          // uncompressed true colour
  header.writeUInt16LE(size, 12);
  header.writeUInt16LE(size, 14);
  header[16] = 32;                        // bits per pixel
  header[17] = 8;                         // eight alpha bits, rows stored bottom to top
  const pixels = Buffer.alloc(size * size * 4);
  for (let row = 0; row < size; row++) {
    const y = size - 1 - row;
    for (let x = 0; x < size; x++) {
      const o = (row * size + x) * 4;
      pixels[o] = 255;
      pixels[o + 1] = 255;
      pixels[o + 2] = 255;
      pixels[o + 3] = Math.round(255 * cover(x, y));
    }
  }
  return Buffer.concat([header, pixels]);
}

fs.mkdirSync(out, { recursive: true });
for (const radius of [4, 8]) {
  const size = radius * 2;
  fs.writeFileSync(path.join(out, 'fill' + radius + '.tga'), tga(size, (x, y) => coverage(size, undefined, x, y)));
  fs.writeFileSync(path.join(out, 'ring' + radius + '.tga'), tga(size, (x, y) => coverage(size, size / radius, x, y)));
}
fs.writeFileSync(path.join(out, 'dropdown.tga'), tga(16, triangleCoverage));
console.log('wrote fill4, ring4, fill8, ring8 and dropdown to ' + out);
