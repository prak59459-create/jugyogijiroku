// 「黒板」のデザイン。日直が消し忘れた、放課後の黒板。絵も字も、チョークの線を 1 本ずつ描いたもの。
export const id = 'board';
export const colors = {
  day: {
    page: '#25493D', card: '#2C5447', rule: '#4C7566', margin: '#D98A84', ink: '#F6F4E9', faint: '#BDD0C5', pen: '#A9DBF7', supplement: '#3B5B45',
    accent: '#FFE27A', onAccent: '#1C3A30', record: '#FF9287', white: '#F6F4E9', yellow: '#FFE27A', red: '#FF9287', pink: '#FFB4C8', blue: '#9FD7F6', green: '#BCE6A4', orange: '#FFC690', purple: '#D6C2FA',
    deep: '#1C3A30', dust: '#DCE6DE', wood: '#9A6A3E', woodLight: '#C08E5A', woodDark: '#5F3D21', felt: '#3A3F63', feltDark: '#262A47', strap: '#D8B26A',
  },
  night: {
    page: '#1D2224', card: '#282F31', rule: '#454F52', margin: '#B8716D', ink: '#EFEDE2', faint: '#AAB4B5', pen: '#9CCBE8', supplement: '#36372B',
    accent: '#F6D66C', onAccent: '#1D2224', record: '#FF8A80', white: '#EFEDE2', yellow: '#F6D66C', red: '#FF8A80', pink: '#F5A6BC', blue: '#92C7E6', green: '#ACD596', orange: '#F0B67F', purple: '#C6B2EC',
    deep: '#14181A', dust: '#C9CFCF', wood: '#6E4B2C', woodLight: '#8E683F', woodDark: '#3E2814', felt: '#353A5C', feltDark: '#20233C', strap: '#B9985A',
  },
};
const ALL = (w, h) => `M-40-40H${w + 40}V${h + 40}H-40Z`;
/// チョークの線。まわりに散る粉と、しっかり乗った所の 2 回に分けて描く。
/// strokes: [形, { w 太さ, c 色, at 描き始め, du 描く長さ, e }]
export function chalk(size, strokes, { k = 0.5, dust = 1.3, body = 0.92 } = {}) {
  const line = (grow) => strokes.map(([d, o = {}]) => {
    const n = { d, st: o.c ?? 'white', w: (o.w ?? 6) * grow };
    if (o.f) { n.f = o.f; delete n.st; }
    if (o.at != null) n.a = { d1: { b: o.at, d: o.du ?? 0.2, v: [0, 1], e: o.e ?? 'io' } };
    if (o.o != null) n.o = o.o;
    if (o.x) n.x = o.x; if (o.y) n.y = o.y;
    return n;
  });
  const grain = (tile) => ({ d: ALL(...size), f: { tile, tint: 'white', k } });
  return [{ c: line(dust), mask: grain('chalk-light') }, { c: line(body), mask: grain('chalk') }];
}
// 花丸。まん中の録音の点から始めて、渦、花びらと、一筆で描く。
export const hanamaru = {
  dot: 'M199 203C195 197 201 192 206 196C211 200 208 208 201 208C194 207 193 199 199 196',
  spiral: 'M208 183C190 177 175 189 176 206C178 226 199 235 217 227C238 217 242 191 227 173C210 153 180 154 163 172C145 192 148 227 172 243C199 260 238 249 251 218C262 189 248 157 220 145C202 138 183 141 168 150',
  petals: 'C132 112 166 60 214 70C246 78 250 114 230 146C250 102 306 92 326 130C342 164 308 190 266 190C316 182 352 216 338 254C324 290 278 280 250 244C284 286 278 334 236 342C196 348 176 308 190 262C176 312 130 336 98 306C72 278 100 238 148 224C98 238 52 212 60 168C70 128 122 132 158 166',
};
// 題字。1 文字を 100×100 の中に、筆順どおりに。
export const letters = {
  授: ['M7 31Q24 29 39 25', 'M25 7Q26 46 25 82Q24 92 13 85', 'M5 63Q24 57 41 47', 'M89 9Q72 16 50 18', 'M54 26Q57 29 59 35', 'M69 23Q72 27 73 33', 'M89 21Q86 28 80 34', 'M48 41Q47 49 42 57', 'M49 44Q72 42 94 40Q95 46 88 53', 'M54 62Q70 61 84 59Q76 82 44 95', 'M56 67Q70 86 97 94'],
  業: ['M40 6Q41 15 41 24', 'M59 5Q59 15 58 24', 'M21 10Q26 15 28 22', 'M79 8Q76 15 71 21', 'M9 28Q50 25 91 25', 'M34 32Q37 36 38 42', 'M66 31Q64 37 60 42', 'M20 46Q50 43 81 43', 'M26 57Q50 55 75 54', 'M8 69Q50 66 92 66', 'M50 44Q51 70 50 97', 'M48 70Q34 86 9 94', 'M52 70Q66 86 94 93'],
  議: ['M18 6Q23 9 25 15', 'M3 23Q22 21 41 20', 'M10 34Q22 33 34 32', 'M10 45Q22 44 34 43', 'M10 56Q11 72 12 89', 'M10 57Q22 56 34 55Q34 70 32 87', 'M12 84Q22 83 32 83', 'M56 5Q60 8 61 14', 'M83 4Q80 9 76 14', 'M48 18Q70 15 93 15', 'M52 28Q70 26 88 26', 'M70 16Q71 26 70 37', 'M43 39Q70 36 98 36', 'M66 43Q58 49 46 52', 'M41 63Q70 60 99 59', 'M58 49Q59 72 58 91Q57 98 48 93', 'M42 83Q57 79 70 73', 'M74 42Q77 76 95 95Q97 90 98 84', 'M91 66Q82 82 65 91', 'M84 43Q89 46 92 52'],
  事: ['M7 17Q50 13 93 14', 'M25 26Q27 33 28 41', 'M26 27Q50 24 75 24Q74 32 72 40', 'M28 39Q50 37 72 37', 'M21 50Q50 48 79 47Q79 60 77 75', 'M5 62Q50 58 96 59', 'M21 75Q50 73 77 73', 'M50 4Q51 48 50 88Q48 99 35 90'],
  録: ['M24 5Q18 20 3 33', 'M24 8Q33 20 46 28', 'M12 37Q24 35 37 35', 'M7 51Q24 48 42 48', 'M24 36Q25 60 24 86', 'M10 60Q15 66 16 73', 'M39 58Q37 65 32 71', 'M3 90Q24 88 45 83', 'M55 11Q72 9 89 8Q88 22 86 36', 'M54 24Q70 22 86 22', 'M47 39Q72 36 98 36', 'M72 38Q73 66 72 91Q71 99 61 93', 'M52 48Q58 51 61 57', 'M49 85Q60 78 69 67', 'M92 47Q86 56 76 62', 'M75 61Q84 80 98 88'],
};
/// 題字を並べる。at から描き始める。strokeTime は 1 画の長さ。
function word({ x, y, size, w, c = 'white', at = null, stroke = 0.09, each = 0.03, letter = 0.2, spacing = 1.08, drop = [0, 0.02, -0.015, 0.02, -0.01] }) {
  const out = []; let end = at;
  Object.values(letters).forEach((strokes, i) => {
    let t = at == null ? null : at + i * letter;
    const k = size / 100, ox = x + i * size * spacing, oy = y + (drop[i] ?? 0) * size;
    for (const d of strokes) {
      const placed = move(d, k, ox, oy);
      out.push([placed, { w, c, ...(t != null ? { at: +t.toFixed(3), du: stroke, e: 'out' } : {}) }]);
      if (t != null) { end = Math.max(end, t + stroke); t += each; }
    }
  });
  return { strokes: out, end };
}
/// 形を、大きさと場所を変えて写す
export function move(d, k, x, y) {
  let i = 0, cmd = '';
  return d.replace(/([A-Za-z])|(-?\d*\.?\d+)/g, (m, c) => { if (c) { cmd = c; i = 0; return c; } const v = +m; const out = cmd === 'H' ? v * k + x : cmd === 'V' ? v * k + y : i % 2 === 0 ? v * k + x : v * k + y; i++; return +out.toFixed(1) + ' '; }).replace(/ ([A-Z])/g, '$1').trim();
}
const full = hanamaru.spiral + hanamaru.petals;
export const scenes = {
  // ロゴ。止まっている時の形
  logo: { size: [400, 400], still: 3, nodes: chalk([400, 400], [[hanamaru.dot, { w: 13, c: 'red' }], [full, { w: 12.5, c: 'red' }]]) },
  logoB: { size: [400, 400], still: 3, nodes: chalk([400, 400], [['M168 150' + hanamaru.petals, { w: 13, c: 'white' }], [hanamaru.dot, { w: 13, c: 'red' }], [hanamaru.spiral, { w: 13, c: 'red' }]]) },
  logoC: { size: [400, 400], still: 3, nodes: chalk([400, 400], [['M168 150' + hanamaru.petals, { w: 13, c: 'yellow' }], [hanamaru.dot, { w: 13, c: 'red' }], [hanamaru.spiral, { w: 13, c: 'red' }]]) },
  logoD: { size: [400, 400], still: 3, nodes: chalk([400, 400], [['M168 150' + hanamaru.petals, { w: 13, c: 'red' }], [hanamaru.dot, { w: 13, c: 'yellow' }], [hanamaru.spiral, { w: 13, c: 'yellow' }]]) },
  // 開いた時: 点を打ち、花丸を一筆で描き、題字を書き、波の線を引く
  opening: (() => {
    const size = [1000, 420];
    const w = word({ x: 408, y: 128, size: 104, w: 7.6, at: 0.95, stroke: 0.09, each: 0.03, letter: 0.2 });
    const strokes = [
      [move(hanamaru.dot, 0.94, 8, 20), { w: 13, c: 'red', at: 0.05, du: 0.18 }],
      [move(full, 0.94, 8, 20), { w: 12, c: 'red', at: 0.16, du: 0.95, e: [0.45, 0.05, 0.35, 1] }],
      ...w.strokes,
      ['M412 268C440 262 452 262 470 268C486 272 492 262 500 252C508 242 514 252 520 270C526 288 534 292 542 270C550 246 558 232 566 262C574 296 584 300 592 268C600 242 610 246 618 266C628 284 640 274 660 268C720 258 820 266 962 260', { w: 6.4, c: 'yellow', at: +(w.end + 0.05).toFixed(2), du: 0.55, e: 'io' }],
    ];
    return { size, still: 6, nodes: chalk(size, strokes) };
  })(),
};

// ---- 黒板の下の、粉受けに置いてあるもの ----
const g = (c, o = {}) => ({ c, ...o });
const lin = (x0, y0, x1, y1, ...stops) => ({ lin: [x0, y0, x1, y1], stops: stops.map((s, i) => (Array.isArray(s) ? s : [i / (stops.length - 1), s])) });
/// 黒板消し。紺のコール天に、手を通す黄土色の帯。
const eraser = [
  { d: 'M14 62Q90 70 166 62L170 68Q90 78 10 68Z', f: 'deep/0.35' },
  // 布の面
  { d: 'M12 40Q12 34 18 34H162Q168 34 168 40V58Q168 64 162 64H18Q12 64 12 58Z', f: lin(0, 34, 0, 64, 'felt', 'feltDark') },
  ...[22, 31, 40, 49, 58, 67, 76, 85, 94, 103, 112, 121, 130, 139, 148, 157].map((x, i) => ({ d: `M${x} 35.5Q${x + (i % 3) - 1} 50 ${x} 63`, st: 'feltDark', w: 1.6, o: 0.75 })),
  ...[26, 35, 53, 71, 89, 98, 116, 134, 152].map((x) => ({ d: `M${x} 36V62`, st: 'dust', w: 0.8, o: 0.16 })),
  // 粉が付いた下のふち
  { d: 'M14 59Q50 62 90 60.5T166 59L165 64H16Z', f: 'dust', o: 0.5 },
  // 上の板
  { d: 'M16 20Q16 14 22 14H158Q164 14 164 20V35H16Z', f: lin(0, 14, 0, 35, 'woodLight', 'wood') },
  { d: 'M22 17.5H158', st: 'white', w: 1.2, o: 0.35 },
  { d: 'M30 27Q70 24 110 27T152 26', st: 'woodDark', w: 0.9, o: 0.45 },
  { d: 'M40 31Q80 29 126 31', st: 'woodDark', w: 0.7, o: 0.35 },
  // 帯
  { d: 'M36 34C36 2 60 -2 90 -2C120 -2 144 2 144 34H131C131 14 116 10 90 10C64 10 49 14 49 34Z', f: lin(0, -2, 0, 34, 'strap', [1, 'woodLight']) },
  { d: 'M40.5 32C41 8 62 2.5 90 2.5C118 2.5 139 8 139.500 32', st: 'woodDark', w: 1, dash: [3.2, 2.6], o: 0.6, cap: 'b' },
];
const stick = (x, y, w, c, r = 0, worn = 0) => g([
  { d: `M2 ${11}H${w - 2}L${w} 13H4Z`, f: 'deep/0.35' },
  { d: `M4 1H${w - 4 - worn}Q${w - worn} 1 ${w} ${4 + worn * 0.3}V${8 - worn * 0.2}Q${w - worn} 11 ${w - 4 - worn} 11H4Q0 11 0 6Q0 1 4 1Z`, f: c },
  { d: `M5 3.4H${w - 8 - worn}`, st: '#FFFFFF', w: 1.6, o: 0.55 },
  { d: `M4 1Q0 1 0 6Q0 11 4 11Q8 11 8 6Q8 1 4 1Z`, f: '#FFFFFF', o: 0.32 },
], { x, y, r, px: w / 2, py: 6 });
Object.assign(scenes, {
  eraser: { size: [180, 80], nodes: [g(eraser, { y: 4 })] },
  chalks: { size: [230, 40], nodes: [stick(6, 22, 74, 'white', 0, 5), stick(70, 20, 46, 'red', -2, 9), stick(124, 22, 62, 'yellow', 1, 4), stick(172, 21, 34, 'blue', -8, 7)] },
});
