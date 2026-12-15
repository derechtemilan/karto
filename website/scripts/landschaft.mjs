// Malt die Landschaften der Website aus kleinen Karteikarten. Aufruf: node scripts/landschaft.mjs
// Jeder Pinselstrich ist eine Karte mit runden Ecken. Gleiche Zahl am Anfang, gleiches Bild.
import sharp from 'sharp';

const hex = (h) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16));
const mix = (a, b, t) => a.map((v, i) => v + (b[i] - v) * Math.max(0, Math.min(1, t)));
const css = (c) => `rgb(${c.map((v) => Math.max(0, Math.min(255, Math.round(v)))).join(',')})`;
const smooth = (a, b, x) => { const t = Math.max(0, Math.min(1, (x - a) / (b - a))); return t * t * (3 - 2 * t); };

const tones = {
  tag: {
    sky: ['#b9dcd8', '#d8ebdf', '#f6f0d2'], light: '#f7c948', core: '#f4b52e', glow: '#fff1b8', cloud: '#fbfaf0',
    hills: [['#a9d0b0', '#93c2a2'], ['#74b18a', '#5b9f78'], ['#3f8c66', '#2f7a57']], meadow: ['#2c7a56', '#12523b'],
    flowers: ['#ffffff', '#bfe6d4', '#f6b73c', '#ef7f5a', '#e79ab4', '#7fb2f0'],
  },
  nacht: {
    sky: ['#0b2226', '#123536', '#235149'], light: '#f3efd2', core: '#fbf8e4', glow: '#4b7c6d', cloud: '#1b4443',
    hills: [['#1f4d42', '#1a443a'], ['#174034', '#143a2f'], ['#113227', '#0e2b21']], meadow: ['#0f2d22', '#081a13'],
    flowers: ['#d7e8df', '#8fd0b7', '#c99a3a', '#b4634a', '#a66f84', '#5b81b3'],
  },
};

/** Alle Formen richten sich nach dieser Breite. Breitere Bilder zeigen links und rechts mehr, nicht größer. */
const unit = 2400;

async function paint({ name, seed, width, height, sun, horizon, meadow }, mode) {
  let state = seed * 48271;
  const random = () => ((state = (state * 16807) % 2147483647) / 2147483647);
  const tone = tones[mode], shapes = [];
  const [x0, y0] = [width / 2 + sun[0] * unit, sun[1] * height], radius = sun[2] * unit;
  const card = (x, y, w, h, turn, color, opacity = 1) => shapes.push(`<rect x="${(-w / 2).toFixed(1)}" y="${(-h / 2).toFixed(1)}" width="${w.toFixed(1)}" height="${h.toFixed(1)}" rx="${(Math.min(w, h) * 0.24).toFixed(1)}" transform="translate(${x.toFixed(1)} ${y.toFixed(1)}) rotate(${turn.toFixed(1)})" fill="${css(color)}"${opacity < 1 ? ` opacity="${opacity}"` : ''}/>`);
  const shade = (color, amount) => { const d = (random() - 0.5) * amount; return color.map((v, i) => v + d + (random() - 0.5) * amount * 0.35 * (i === 1 ? 0.6 : 1)); };

  // Himmel: Striche laufen in weiten Bögen um das Licht.
  const [top, middle, low] = tone.sky.map(hex), glow = hex(tone.glow), cloud = hex(tone.cloud);
  const drift = random() * 6;
  const strokes = [];
  for (let y = -20; y < height * (horizon + 0.12); y += 21) for (let x = -30; x < width + 30; x += 34) strokes.push([x + (random() - 0.5) * 30, y + (random() - 0.5) * 22]);
  strokes.sort(() => random() - 0.5);
  for (const [x, y] of strokes) {
    const t = y / (height * horizon), far = Math.hypot(x - x0, y - y0);
    let color = t < 0.5 ? mix(top, middle, t * 2) : mix(middle, low, t * 2 - 1);
    const band = Math.sin(x / (unit * 0.11) + Math.sin(y / 70 + drift) * 1.6 + drift) * Math.sin(y / (height * 0.075) + drift);
    color = mix(color, cloud, smooth(0.35, 0.95, band) * (mode === 'tag' ? 0.75 : 0.8));
    color = mix(color, glow, Math.exp(-far / (radius * 2.6)) * 1.05);
    const around = (Math.atan2(y - y0, x - x0) * 180) / Math.PI + 90, flat = Math.sin(x / 260 + y / 120 + drift) * 12;
    const pull = smooth(radius * 7, radius * 1.2, far);
    const turn = far < radius * 7 ? (Math.abs(around) > 90 ? around - Math.sign(around) * 180 : around) * pull + flat * (1 - pull) : flat;
    card(x, y, 50 + random() * 22, 24 + random() * 9, turn + (random() - 0.5) * 12, shade(color, mode === 'tag' ? 13 : 11));
  }
  if (mode === 'nacht') for (let i = 0; i < width / 46; i++) { const size = 5 + random() * 6; card(random() * width, random() ** 1.8 * height * horizon * 0.85, size, size * 1.35, random() * 50 - 25, mix(hex('#9fc9b8'), hex('#fdf9e3'), random()), 0.6); }

  // Licht
  for (let r = radius; r > 0; r -= 13) for (let a = 0; a < 6.283; a += 30 / Math.max(r, 12)) {
    const turn = (a * 180) / Math.PI + 90 + (random() - 0.5) * 14;
    card(x0 + Math.cos(a) * r * 0.93, y0 + Math.sin(a) * r * 0.93, 34, 20, turn, shade(mix(hex(tone.core), hex(tone.light), r / radius), 16));
  }

  // Hügel von hinten nach vorn. Die Karten liegen am Hang.
  tone.hills.forEach(([high, deep], layer) => {
    const base = height * (horizon + layer * ((meadow - horizon) / 3)), swing = height * (0.075 - layer * 0.012), wave = unit * (0.52 - layer * 0.09), shift = random() * 6.28;
    const line = (x) => base - swing * (Math.sin((x / wave) * 6.28 + shift) + Math.sin((x / wave) * 2.9 + shift * 2) * 0.55);
    const bottom = height * (horizon + (layer + 1) * ((meadow - horizon) / 3)) + swing * 2.2;
    const size = 1 - layer * 0.06, all = [];
    for (let y = base - swing * 1.7; y < bottom; y += 15) for (let x = -30; x < width + 30; x += 25) { const px = x + (random() - 0.5) * 24, py = y + (random() - 0.5) * 14; if (py > line(px) + 6) all.push([px, py]); }
    all.sort((a, b) => a[1] - b[1] + (random() - 0.5) * 30);
    for (const [x, y] of all) {
      const down = y - line(x), slope = (Math.atan2(line(x + 24) - line(x - 24), 48) * 180) / Math.PI;
      let color = mix(hex(high), hex(deep), down / (bottom - line(x)));
      color = mix(color, hex(tone.light), Math.exp(-down / 26) * 0.3 * Math.exp(-Math.abs(x - x0) / (unit * 0.35)));
      card(x, y, (44 + random() * 16) * size, (21 + random() * 8) * size, slope * Math.exp(-down / 260) + Math.sin(x / 190 + down / 60) * 9 + (random() - 0.5) * 12, shade(color, mode === 'tag' ? 17 : 10));
    }
  });

  // Wiese: hochkant, wie Karten im Kasten. Dazwischen blüht es.
  const blooms = [];
  const edge = (x) => height * meadow + Math.sin(x / (unit * 0.16) + seed) * height * 0.018;
  shapes.push(`<rect y="${height * (meadow + 0.03)}" width="${width}" height="${height}" fill="${tone.meadow[1]}"/>`);
  for (let y = height * (meadow - 0.03); y < height + 40; y += 13) {
    const near = (y - height * meadow) / (height * (1 - meadow)), step = 13 + near * 9;
    for (let x = -20; x < width + 20; x += step) {
      const px = x + (random() - 0.5) * step, py = y + (random() - 0.5) * 12;
      if (py < edge(px)) continue;
      const tall = 30 + near * 34, flower = random() < 0.012 + near * 0.012;
      const color = flower ? hex(tone.flowers[Math.floor(random() * tone.flowers.length)]) : mix(hex(tone.meadow[0]), hex(tone.meadow[1]), near + (random() - 0.5) * 0.3);
      const turn = (random() - 0.5) * 26 + Math.sin(px / 170) * 7;
      // Blüten kommen zum Schluss, sonst verdeckt sie das Gras.
      if (flower) blooms.push([px, py - 8, 11 + near * 9, 15 + near * 13, turn, shade(color, 8)]);
      else card(px, py, 11 + near * 9, tall, turn, shade(color, mode === 'tag' ? 22 : 11));
    }
  }
  for (const bloom of blooms) card(...bloom);
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}"><rect width="100%" height="100%" fill="${tone.sky[2]}"/>${shapes.join('')}</svg>`;
  const file = (end) => new URL(`../src/assets/${name}${end}-${mode}.webp`, import.meta.url).pathname.replaceAll('%20', ' ');
  const whole = await sharp(Buffer.from(svg), { unlimited: true }).png().toBuffer();
  const wide = await sharp(whole).webp({ quality: 82 }).toFile(file('-breit'));
  // Für normale Fenster reicht die Mitte.
  const part = await sharp(whole).extract({ left: (width - unit) / 2, top: 0, width: unit, height }).webp({ quality: 90 }).toFile(file(''));
  console.log(`${name}-${mode}`, shapes.length, 'Karten,', Math.round(wide.size / 1024), 'KB breit,', Math.round(part.size / 1024), 'KB');
}

const scenes = [
  { name: 'huegel', seed: 11, width: 6000, height: 1640, sun: [-0.01, 0.2, 0.034], horizon: 0.6, meadow: 0.8 },
  { name: 'tal', seed: 29, width: 7200, height: 1200, sun: [0.29, 0.26, 0.03], horizon: 0.62, meadow: 0.85 },
];
for (const scene of scenes) for (const mode of ['tag', 'nacht']) await paint(scene, mode);
