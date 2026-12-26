// 「星図」のデザイン。夜は紺の空に真鍮の目盛り、昼は古い天文の本。絵は、どれも星と、星をつなぐ線でできている。
import { disc, box, poly, line, arc, lin, rad, g, F, L, soft, spin, flip, shift, warp } from './shapes.js';
import { move } from './board.js';
import { nib } from './nib.js';
import { stars, figures, milky } from './skydata.js';
export const id = 'stars';
import notice from './skynotice.js';
/// 星の表の使用条件。Swift のファイルの初めにも書く。
export { notice };
export const colors = {
  day: {
    page: '#F3E8CE', card: '#FCF6E6', rule: '#CDB98C', margin: '#8A6524', ink: '#251E3B', faint: '#5F513E', pen: '#23489A', supplement: '#E5E4D0',
    accent: '#76500F', onAccent: '#FFF8E6', record: '#A62E1A', onRecord: '#FFF6EE', paperAccent: '#76500F',
    red: '#B23A26', blue: '#2C5FA8', green: '#3F7A3E', orange: '#B5601B', purple: '#6B3F94', teal: '#1F7680', brown: '#7F5730', pink: '#B03A68', indigo: '#3A4694', mint: '#2C7C63', yellow: '#C28F16',
    important: '#C28F16', exam: '#B23A26', homework: '#2C5FA8', unclear: '#6B3F94',
    spot: '#A8741A', hlSky: '#C2D7EE', hlGold: '#F3DC9E', brass: '#B98F3C', brassLight: '#F0D690', brassDark: '#7D5A1D', skyDeep: '#1A2656', skyEdge: '#0F1738', milky: '#8296D8', figure: '#7F8FC8',
    star: '#FFF9E8', starBlue: '#CFE0FF', starGold: '#FFE2A8', sun: '#F4B63C', sunLight: '#FFE9A6', sunDark: '#C9791E', moon: '#F3EBD3', moonShade: '#B9AF98', mars: '#D9583B', white: '#FFFFFF', shade: '#120D20', wood: '#6B4A2A', woodDark: '#4B3219', bear: '#6F7FBE', bearDark: '#45549A', bearLight: '#B9C5F0', bearLine: '#1C2450', cheek: '#E9A0A8',
  },
  night: {
    page: '#0A0F24', card: '#131A38', rule: '#33406F', margin: '#C8A04A', ink: '#F5ECD7', faint: '#B0B5D2', pen: '#9CCBFF', supplement: '#1A2547',
    accent: '#F0C75E', onAccent: '#1B1430', record: '#FF7D61', onRecord: '#2B0C05', paperAccent: '#F0C75E',
    red: '#FF8A73', blue: '#7DB4FF', green: '#86D9A0', orange: '#FFB06B', purple: '#C9A4FF', teal: '#73D6DC', brown: '#D3AE84', pink: '#FF9CC2', indigo: '#9CAEFF', mint: '#93E3C4', yellow: '#FFDD7A',
    important: '#FFDD7A', exam: '#FF8A73', homework: '#7DB4FF', unclear: '#C9A4FF',
    spot: '#F7CF63', hlSky: '#27437F', hlGold: '#5D4A24', brass: '#C9A24A', brassLight: '#F6E2A6', brassDark: '#856326', skyDeep: '#16214F', skyEdge: '#0B1130', milky: '#8FA3E6', figure: '#8494D0',
    star: '#FFF9E8', starBlue: '#CFE0FF', starGold: '#FFE2A8', sun: '#F9C24E', sunLight: '#FFF0B8', sunDark: '#D98A2B', moon: '#F6EFD9', moonShade: '#A59E93', mars: '#E8694A', white: '#FFFFFF', shade: '#02040C', wood: '#5D4128', woodDark: '#3B2817', bear: '#7787C9', bearDark: '#4B5AA3', bearLight: '#C3CEF6', bearLine: '#0C1230', cheek: '#F0A6B0',
  },
};
export const scenes = {};
const f1 = (v) => +v.toFixed(1), f2 = (v) => +v.toFixed(2);
/// 4 つにとがった光。k が小さいほど細い。
export const glint = (x, y, r, k = 0.13) => { const q = r * k; return `M${f2(x)} ${f2(y - r)}Q${f2(x + q)} ${f2(y - q)} ${f2(x + r)} ${f2(y)}Q${f2(x + q)} ${f2(y + q)} ${f2(x)} ${f2(y + r)}Q${f2(x - q)} ${f2(y + q)} ${f2(x - r)} ${f2(y)}Q${f2(x - q)} ${f2(y - q)} ${f2(x)} ${f2(y - r)}Z`; };
/// とがった星。外の半径 r、内の割合 k。
export const spike = (x, y, r, k = 0.42, n = 5, from = -90) => poly(...Array.from({ length: n * 2 }, (_, i) => { const a = ((from + (i * 180) / n) * Math.PI) / 180, q = i % 2 ? r * k : r; return [x + q * Math.cos(a), y + q * Math.sin(a)]; }));
const at = (x, y, r, deg) => [x + r * Math.cos((deg * Math.PI) / 180), y + r * Math.sin((deg * Math.PI) / 180)];
/// 目盛り。n 個を、r0 から r1 まで。skip に当たるものは引かない。
const ticks = (x, y, r0, r1, n, skip = 0) => Array.from({ length: n }, (_, i) => (skip && i % skip === 0 ? '' : line(at(x, y, r0, (i * 360) / n - 90), at(x, y, r1, (i * 360) / n - 90)))).join('');

// ---- 本物の空。北極星をまん中に、日本から見える星を全部。等級ごとに、大きさを変える。 ----
/// 点の集まりを、1 本の線で描く。丸い端の、とても短い線にする。
const dots = (list, k, w, color) => L(list.map(([x, y]) => `M${f1(300 + x * k)} ${f1(300 + y * k)}h.1`).join(''), w, color);
const skyRadius = 236, LOW = -52, OBLIQUE = 23.4393;
const deg = (v) => (v * 180) / Math.PI, rads = (v) => (v * Math.PI) / 180;
/// 赤経と赤緯（度）から、地図の中の場所。まん中が北極星、下が南。
const skyAt = (ra, dec, R = skyRadius) => { const r = ((90 - dec) / (90 - LOW)) * R; return [-r * Math.sin(rads(ra)), r * Math.cos(rads(ra))]; };
/// 黄道の上の、太陽の通り道
const ecliptic = (l) => [(deg(Math.atan2(Math.cos(rads(OBLIQUE)) * Math.sin(rads(l)), Math.cos(rads(l)))) + 360) % 360, deg(Math.asin(Math.sin(rads(OBLIQUE)) * Math.sin(rads(l))))];
const step = [[0.6, 9.500], [1.6, 7.200], [2.3, 5.400], [3, 4], [3.6, 2.900], [9, 2]];
const pick = (lo, hi, tint) => stars.filter(([, , m, b]) => m > lo && m <= hi && (tint === 'starBlue' ? b < 0.15 : tint === 'starGold' ? b > 1 : b >= 0.15 && b <= 1));
const blob = (ring) => 'M' + ring.map(([x, y]) => `${f1(300 + x * skyRadius)} ${f1(300 + y * skyRadius)}`).join('L') + 'Z';
const smoothLoop = (p) => { const mid = (a, b) => [f1((a[0] + b[0]) / 2), f1((a[1] + b[1]) / 2)], s = mid(p[p.length - 1], p[0]); return `M${s[0]} ${s[1]}` + p.map((q, i) => { const m = mid(q, p[(i + 1) % p.length]); return `Q${f1(q[0])} ${f1(q[1])} ${m[0]} ${m[1]}`; }).join('') + 'Z'; };
const cloud = (ring) => smoothLoop(ring.map(([x, y]) => [300 + x * skyRadius, 300 + y * skyRadius]));
const heavens = [
  g([F(milky[0].map(cloud).join(''), 'milky/0.15', { eo: true }), F(milky[1].map(cloud).join(''), 'milky/0.14', { eo: true }), F(milky[2].map(cloud).join(''), 'milky/0.13', { eo: true })], { clip: disc(300, 300, skyRadius) }),
  L(figures.map((run) => line(...run.map(([x, y]) => [f1(300 + x * skyRadius), f1(300 + y * skyRadius)]))).join(''), 1.100, 'figure/0.8'),
  L(smoothLoop(Array.from({ length: 36 }, (_, i) => { const [x, y] = skyAt(...ecliptic(i * 10)); return [300 + x, 300 + y]; })), 1.300, 'brass/0.85', { dash: [5, 4] }),
  ...step.flatMap(([hi, w], i) => ['starBlue', 'star', 'starGold'].map((tint) => [pick(i ? step[i - 1][0] : -9, hi, tint), tint]).filter(([list]) => list.length).map(([list, tint]) => dots(list, skyRadius, w, tint))),
  // いちばん明るい星には、光のすじを付ける
  F(stars.filter(([, , m]) => m < 0.6).map(([x, y, m]) => glint(300 + x * skyRadius, 300 + y * skyRadius, 15 - m * 3, 0.07)).join(''), 'star/0.8'),
];
/// その日の、太陽の黄経。1 月 1 日が 0。
const sunLongitude = (day) => { const M = rads(357.5 + 0.98560 * day); return 280.5 + 0.98565 * day + 1.915 * Math.sin(M) + 0.02 * Math.sin(2 * M); };
/// 日付の輪。その日の太陽がある向きに、日付を置く。月の名はラテン語の略。
const months = ['IAN', 'FEB', 'MAR', 'APR', 'MAI', 'IVN', 'IVL', 'AVG', 'SEP', 'OCT', 'NOV', 'DEC'], lengths = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
const dayTurn = (day) => ecliptic(sunLongitude(day))[0];
const rim = (r, ra) => { const t = rads(ra); return [300 - r * Math.sin(t), 300 + r * Math.cos(t)]; };
const dates = (() => {
  let small = '', big = '', first = 0; const names = [];
  lengths.forEach((n, m) => {
    for (let d = 0; d < n; d += 5) if (d < 30) { const a = dayTurn(first + d); if (d === 0) big += line(rim(skyRadius + 1, a), rim(skyRadius + 21, a)); else small += line(rim(skyRadius + 1, a), rim(skyRadius + (d % 10 ? 5 : 8), a)); }
    const mid = dayTurn(first + n / 2); [...months[m]].forEach((ch, i) => { const a = mid - (i - 1) * 3.300; names.push(g([{ t: ch, x: 300, y: 300 + skyRadius + 18.500, size: 12.500, f: 'brassLight' }], { px: 300, py: 300, r: f1(a) })); });
    first += n;
  });
  return [L(big, 1.500, 'brass', { cap: 'b' }), L(small, 1, 'brass/0.9', { cap: 'b' }), ...names];
})();
scenes['sky.disc'] = { size: [600, 600], still: 0, nodes: [
  F(disc(300, 300, skyRadius + 21), 'skyEdge'), F(disc(300, 300, skyRadius), rad(300, 300, skyRadius, [0, 'skyDeep'], [0.7, 'skyDeep'], [1, 'skyEdge'])),
  // 赤道と、北の星の目安
  L(disc(300, 300, (skyRadius * 90) / 142), 0.900, 'figure/0.55'), L(disc(300, 300, (skyRadius * 45) / 142), 0.600, 'figure/0.35'), L(Array.from({ length: 12 }, (_, i) => line(rim(18, i * 30), rim(skyRadius, i * 30))).join(''), 0.500, 'figure/0.28'),
  ...heavens, L(disc(300, 300, skyRadius) + disc(300, 300, skyRadius + 21), 1.600, 'brass'), ...dates,
] };

// ---- 星座早見盤の、動かない部分 ----
const LATITUDE = 35, windowAt = (h) => { const dec = deg(Math.atan(-Math.cos(rads(h)) / Math.tan(rads(LATITUDE)))), r = Math.min((90 - dec) / (90 - LOW), 1) * skyRadius; return [300 + r * Math.sin(rads(h)), 300 + r * Math.cos(rads(h))]; };
const horizon = smoothLoop(Array.from({ length: 48 }, (_, i) => windowAt(i * 7.500)));
/// 地平線の下の空にかぶせる、うすい板。東西南北の字と、方位の目盛り。
scenes['dial.plate'] = { size: [600, 600], still: 0, nodes: [
  F(disc(300, 300, skyRadius - 0.500) + horizon, 'shade/0.62', { eo: true }), L(horizon, 5, 'brassDark/0.7'), L(horizon, 2.200, 'brassLight'),
  ...[[180, 'N'], [-90, 'E'], [0, 'S'], [90, 'W']].map(([h, ch]) => { const [x, y] = windowAt(h), [ox, oy] = [Math.sin(rads(h)), Math.cos(rads(h))], out = h === 0 ? -17 : 17; return g([F(disc(x + ox * out, y + oy * out, 9.500), 'skyEdge/0.9'), { t: ch, x: x + ox * out, y: y + oy * out + 5.200, size: 15, f: 'brassLight' }]); }),
  F(glint(300, 300, 11, 0.16), 'sunLight'), L(disc(300, 300, 13), 0.900, 'brass'),
] };
/// 時刻の輪。いちばん下が昼の 12 時、左が朝、右が夕方。
const hourAt = (r, h) => at(300, 300, r, 90 - (h - 12) * 15);
scenes['dial.ring'] = { size: [600, 600], still: 0, nodes: [
  F(disc(300, 300, 299) + disc(300, 300, 276), lin(80, 80, 520, 520, [0, 'brassLight'], [0.28, 'brass'], [0.52, 'brassDark'], [0.7, 'brass'], [0.86, 'brassLight'], [1, 'brassDark']), { eo: true }),
  L(disc(300, 300, 298) + disc(300, 300, 277), 1.300, 'brassLight/0.85'), L(disc(300, 300, 295) + disc(300, 300, 280), 0.700, 'shade/0.4'),
  L(Array.from({ length: 144 }, (_, i) => (i % 6 ? line(hourAt(280, i / 6), hourAt(i % 3 ? 283 : 285.500, i / 6)) : '')).join(''), 1, 'shade/0.6', { cap: 'b' }),
  ...Array.from({ length: 24 }, (_, h) => (h % 6 ? { t: String(h), x: hourAt(287.500, h)[0], y: hourAt(287.500, h)[1] + 4.600, size: 13, f: 'woodDark' } : F(glint(...hourAt(287.500, h), 9, 0.22), 'woodDark'))),
  F(disc(300, 300, 276) + disc(300, 300, skyRadius + 21), 'skyEdge', { eo: true }), L(disc(300, 300, skyRadius + 22), 1.200, 'brassDark'),
] };
/// 太陽の針。まっすぐ下（昼の 12 時）を指す向き。
scenes['dial.hand'] = { size: [600, 600], still: 0, nodes: [
  g([L('M300 316V570', 5, 'shade/0.35')], { x: 2, y: 2 }), F('M298.600 312H301.400L300.900 560H299.100Z', lin(298, 0, 302, 0, 'brassLight', 'brass')), F('M300 580L293.500 556Q300 561 306.500 556Z', 'sun'), L('M300 580L293.500 556Q300 561 306.500 556Z', 1.200, 'woodDark'),
] };
scenes.sun = { size: [60, 60], still: 0, nodes: [F(disc(30, 30, 29), rad(30, 30, 29, 'sun/0.6', 'sun/0')), g([F(spike(30, 30, 21, 0.66, 14), 'sun'), L(spike(30, 30, 21, 0.66, 14), 1, 'sunDark')], { px: 30, py: 30, a: { r: { d: 24, v: [0, 360], n: 0 } } }), F(disc(30, 30, 12), rad(26, 25, 16, 'sunLight', 'sun', 'sunDark')), L(disc(30, 30, 12), 1.200, 'sunDark')] };
export { heavens };

// ---- 絵文字。星をつないだ星座の形で描く。線は、星の手前で少し切れる。金の星が、どれにも 1 つある。 ----
const W = 2.5, starR = 2.5, cutAway = 1.500;
/// 折れ線と星。[x, y] はただの角、[x, y, r] は星（r は大きさの倍率）。
function chain(list, { close = false, w = W, c = 'ink', gap = cutAway } = {}) {
  const p = close ? [...list, list[0]] : list; let d = '', open = false;
  for (let i = 0; i + 1 < p.length; i++) {
    const [ax, ay, ar = 0] = p[i], [bx, by, br = 0] = p[i + 1], l = Math.hypot(bx - ax, by - ay) || 1, ux = (bx - ax) / l, uy = (by - ay) / l, a = ar ? ar * starR + gap : 0, b = br ? br * starR + gap : 0;
    if (l > a + b + 0.8) { if (!open) d += `M${f1(ax + ux * a)} ${f1(ay + uy * a)}`; d += `L${f1(bx - ux * b)} ${f1(by - uy * b)}`; open = !br; } else open = false;
  }
  const dotted = list.filter(([, , r]) => r).map(([x, y, r]) => disc(x, y, r * starR)).join('');
  return [...(d ? [L(d, w, c)] : []), ...(dotted ? [F(dotted, c)] : [])];
}
const ring = (...p) => chain(p, { close: true }), path = (...p) => chain(p);
const gold = (x, y, r, k = 0.2) => F(glint(x, y, r, k), 'spot');
const oval = (x, y, a, b, deg = 0) => spin(disc(x, y, a, b), deg, x, y);
const I = {}; const sq = (x, y, w, h) => ring([x, y, 1], [x + w, y, 1], [x + w, y + h, 1], [x, y + h, 1]);
const calendar = [F('M9 12H39V20H9Z', 'hlGold'), ...sq(9, 12, 30, 29), L('M12.500 20H35.500', 2), L('M17 6.500V13M31 6.500V13', W)];
I.today = [...calendar, gold(24, 30.500, 8)];
I['calendar.check'] = [...calendar, L('M16.500 30.500L22 35.500L32 25.500', 3.2, 'spot')];
I['calendar.badge.clock'] = [F('M7 10H37V18H7Z', 'hlGold'), ...path([26, 39], [7, 39, 1], [7, 10, 1], [37, 10, 1], [37, 22]), L('M10.500 18H33.500', 2), L('M15 4.500V11M29 4.500V11', W), L(disc(35, 35, 9), W), L('M35 29.500V35L39 37.500', 2.2), gold(17, 28.500, 5.500)];
I.minutes = [F('M6 10L24 15.500V40L6 34Z', 'hlSky'), ...ring([24, 15.500, 1], [42, 10, 1], [42, 34, 1], [24, 40, 1], [6, 34, 1], [6, 10, 1]), L('M24 20.500V35', 2.2), L('M11.500 19.500L18.500 21.500M11.500 26.500L18.500 28.500', 2.2), gold(33.500, 24, 7)];
I.study = [F('M24 8L42 17.500L24 27L6 17.500Z', 'hlGold'), ...ring([24, 8, 1], [42, 17.500, 1], [24, 27, 1], [6, 17.500, 1]), ...path([12.500, 25], [12.500, 34, 1], [24, 40], [35.500, 34, 1], [35.500, 25]), L('M42 22V29', 2.2), gold(42, 35.500, 6)];
const penBody = [F('M36.500 16.500L42.500 22.500L28.500 36.500L20.500 39L23 30.500Z', 'hlGold'), L('M36.500 16.500L42.500 22.500L28.500 36.500L22.500 38M36.500 16.500L23 30.500L21.500 35', W)];
I.homework = [...path([14, 41], [8, 41, 1], [8, 7, 1], [33, 7, 1], [33, 13]), L('M14 15.500H26M14 23.500H21', 2.2), ...penBody, gold(20, 40, 6.500)];
I.homeworkMark = [...path([12, 42], [7, 42, 1], [7, 6, 1], [35, 6, 1], [35, 11]), gold(14, 14.500, 4.500, 0.3), gold(14, 24, 4.500, 0.3), L('M21 14.500H28.500M21 24H24', 2.2), ...penBody, F(disc(20.500, 39.500, 2.2), 'ink')];
I.settings = [L(disc(24, 24, 12.500), W), F(Array.from({ length: 8 }, (_, i) => disc(...at(24, 24, 19.500, i * 45 - 90), 2.6)).join(''), 'ink'), L(ticks(24, 24, 12.500, 15, 8), W), gold(24, 24, 8.500)];
const fivePoints = Array.from({ length: 10 }, (_, i) => { const [x, y] = at(24, 26, i % 2 ? 8.800 : 20, i * 36 - 90); return i % 2 ? [x, y] : [x, y, 1]; });
I.important = [F(spike(24, 26, 19, 0.45), 'hlGold'), ...ring(...fivePoints), gold(24, 26.500, 6)];
I.star = ring(...fivePoints);
I.exam = [...path([6, 14], [10.500, 9.500, 1], [10.500, 29, 1]), L(disc(22.500, 19, 5.600, 10) + disc(37.500, 19, 5.600, 10), W), F('M4 42Q20 36 35 36.500Q21 40.500 4 42Z', 'spot'), gold(38.500, 37.500, 7.500)];
I.unclear = [...path([13.500, 16, 1], [17, 9.500], [24, 6.500, 1], [31, 9.500], [34.500, 16.500, 1], [31, 23], [24, 27, 1], [24, 33.500]), gold(24, 41, 6.500, 0.26)];
const closedBook = [F('M11 7H37V34H11Z', 'hlSky'), ...path([11, 37], [11, 7, 1], [37, 7, 1], [37, 34, 1], [14, 34]), L('M14 34Q11 34 11 37.500Q11 41 14 41H37', W)];
I['character.book.closed.ja'] = [...closedBook, L('M17 14.500H31M23 11Q21.500 20 24.500 28.500M29 18Q26 28.500 19 28.500Q15.500 27 19 22.500Q23.500 18.500 29 20.500Q33.500 24 28 28.500', 2)];
I['character.book.closed'] = [...closedBook, L('M17.500 28L24 13L30.500 28M20 23H28', 2.2)];
I.scroll = [L('M9.500 7.500V40.500M38.500 7.500V40.500', W), F([[9.500, 5.500], [9.500, 42.500], [38.500, 5.500], [38.500, 42.500]].map(([x, y]) => disc(x, y, 2.6)).join(''), 'ink'), F('M12 13Q24 16 36 13V35Q24 38 12 35Z', 'hlGold'), L('M12 13Q24 16 36 13M12 35Q24 38 36 35', W), L('M17 21.500H31M17 29H24', 2.2), gold(30, 29, 4.500)];
I.function = [L('M22 9.500Q16.500 4.500 14 12L9.500 35Q8 41.500 3.500 39.500M7 20H19', W), L('M27.500 15Q22.500 26.500 27.500 38M41.500 15Q46.500 26.500 41.500 38', W), L('M30.500 20.500L38.500 32.500M38.500 20.500L30.500 32.500', 2.2), gold(34.500, 26.500, 6)];
I.ruler = [F('M8 8V40H40Z', 'hlSky'), ...ring([8, 8, 1], [40, 40, 1], [8, 40, 1]), L('M15 25V33H23Z', 2.2), L('M16.500 16.500L14 19M22.500 22.500L20 25M28.500 28.500L26 31', 2), gold(32, 13.500, 7)];
I.flask = [F('M14 28.500H34L39.500 40H8.500Z', 'hlSky'), L('M16.500 6.500H31.500', W), ...path([19, 6.500], [19, 18, 0.900], [8.500, 40, 1], [39.500, 40, 1], [29, 18, 0.900], [29, 6.500]), L('M15.500 28.500H32.500', 2), gold(24, 34, 5), F(disc(27, 23, 1.500) + disc(23, 18, 1.200), 'spot')];
I.atom = [L(oval(24, 24, 20, 7.500) + oval(24, 24, 20, 7.500, 60) + oval(24, 24, 20, 7.500, 120), 2.2), F([at(24, 24, 19.300, 8), at(24, 24, 19.300, 128), at(24, 24, 19.300, 248)].map(([x, y]) => disc(x, y, 2.800)).join(''), 'ink'), gold(24, 24, 7)];
I.leaf = [F('M12 35Q4.500 16 22 10Q31 7 39 9.500Q42 20 37 29Q29 40.500 12 35Z', 'hlGold'), L('M12 35Q4.500 16 22 10Q29 7.500 35 8.500M40.500 14.500Q41 22 37 29Q29 40.500 12 35', W), L('M9.500 38.500Q20 30 29.500 19M19 30V22M24 25H31', 2.2), F(disc(7.500, 41, 2.600), 'ink'), gold(40, 9, 6)];
I['globe.asia.australia'] = [F(disc(23, 21, 14.500), 'hlSky'), L(disc(23, 21, 14.500), W), L(spin(disc(23, 21, 6, 14.500), 20, 23, 21), 2), L(spin('M8.500 21Q23 26 37.500 21', 20, 23, 21), 2), L(arc(23, 21, 19.500, -58, 128), W), L('M23 40.500V44M14.500 44H31.500', W), gold(33.500, 4.800, 4.800, 0.3)];
I['building.columns'] = [F('M24 7L42 17.500H6Z', 'hlGold'), ...ring([24, 8.500], [42, 18, 1], [6, 18, 1]), L('M12 23V35M20 23V35M28 23V35M36 23V35', W), L('M9.500 41H38.500', W), F(disc(6, 41, 2.500) + disc(42, 41, 2.500), 'ink'), gold(24, 7.500, 6.500)];
I['textformat.abc'] = [L(disc(9.500, 28, 5.800) + disc(27, 28, 5.800) + 'M15.300 22V34M21.200 14V34' + arc(41, 28, 5.800, -50, -310), W), L('M5 41H43', 2.2), gold(21.200, 9.500, 6)];
I.desktopcomputer = [F('M6 8H42V33H6Z', 'hlSky'), ...sq(6, 8, 36, 25), L('M24 37V42.500M15 43H33', W), L('M13 15.500L18.500 20.500L13 25.500M22 26H30', 2.4), gold(34, 16, 5.500)];
I['chevron.left.forwardslash.chevron.right'] = [...path([15.500, 12.500], [5, 24, 1], [15.500, 35.500]), ...path([32.500, 12.500], [43, 24, 1], [32.500, 35.500]), L('M26.500 14L20.500 38', W), gold(28, 8.500, 6)];
I.hammer = [F('M19.500 13L26 6.500L41.500 22L35 28.500Z', 'hlGold'), ...ring([19.500, 13], [26, 6.500, 1], [41.500, 22, 1], [35, 28.500]), L('M25.500 22.500L10 38', 3.2), F(disc(8, 40, 2.700), 'ink'), gold(10.500, 14, 6.500)];
I['music.note'] = [...path([16.500, 36], [16.500, 12, 1], [38.500, 7, 1], [38.500, 31]), L('M16.500 19.500L38.500 14.500', W), F(oval(12, 36.500, 5.200, 4, -18), 'ink'), F(oval(34, 31.500, 5.200, 4, -18), 'ink'), gold(26.500, 27.500, 5.500)];
I.paintpalette = [L('M24 7C12 7 5 15.500 5 24S12 41 22 41Q27.500 41 26.300 36Q25.500 31 31 31H36.500Q43 31 43 23C43 13 34 7 24 7Z', W), F(disc(13, 23.500, 2.900), 'red'), gold(19.500, 14.500, 5, 0.3), F(disc(30, 14.500, 2.900), 'blue'), F(disc(36.500, 22, 2.900), 'green')];
I['figure.run'] = [F(disc(31.500, 8, 4), 'spot'), ...path([28, 15.500, 0.900], [22.500, 26.500, 0.900], [29, 33], [25, 42.500, 0.900]), ...path([22.500, 26.500], [15.500, 32], [6.500, 31, 0.900]), ...path([28, 15.500], [18.500, 15], [13, 22, 0.900]), ...path([28, 15.500], [34.500, 22], [41.500, 18.500, 0.900])];
I['fork.knife'] = [L('M8.500 7V15Q8.500 21 14 21Q19.500 21 19.500 15V7M14 7V37', W), L('M32 37V7Q25 12 26 26H32', W), F(disc(14, 41, 2.600) + disc(32, 41, 2.600), 'ink'), gold(40.500, 13, 5.500)];
I['mic.fill'] = [F(box(16.500, 4.500, 15, 25, 7.500), 'hlGold'), L(box(16.500, 4.500, 15, 25, 7.500), W), L('M11 25.500Q12 36 24 36Q36 36 37 25.500M24 36V42.500M16.500 43H31.500', W), F(disc(10.700, 22, 2.300) + disc(37.300, 22, 2.300), 'ink'), gold(24, 15.500, 6)];
I['pause.fill'] = [F(poly([17, 5], [21, 12], [21, 36], [17, 43], [13, 36], [13, 12]) + poly([31, 5], [35, 12], [35, 36], [31, 43], [27, 36], [27, 12]), 'ink')];
I['stop.fill'] = [F('M8 8Q24 13 40 8Q35 24 40 40Q24 35 8 40Q13 24 8 8Z', 'ink')];
I['play.fill'] = [F('M12 5.500Q26 17.500 42.500 24Q26 30.500 12 42.500Q15.500 24 12 5.500Z', 'ink')];
I.waveform = [L('M7 20V28M15.500 14V34M24 13V41M32.500 17V31M41 21V27', 2.800), gold(24, 8, 6.500), F([[7, 17], [7, 31], [15.500, 11], [15.500, 37], [32.500, 14], [32.500, 34], [41, 18], [41, 30]].map(([x, y]) => disc(x, y, 1.500)).join(''), 'ink')];
I['doc.text'] = [...ring([10, 6, 1], [29, 6], [38, 15, 1], [38, 42, 1], [10, 42, 1]), L('M29 6V15H33.500', 2.2), L('M16.500 24H31.500M16.500 30.500H31.500M16.500 37H25', 2.2), gold(18.500, 15, 5.500)];
I['lock.fill'] = [F('M9 21.500H39V42H9Z', 'hlGold'), L('M14.500 18V15.500Q14.500 5.500 24 5.500Q33.500 5.500 33.500 15.500V18', W), ...sq(9, 21.500, 30, 20.500), gold(24, 31.500, 7)];
I.bell = [F('M24 8.500Q12.500 9.500 12.500 24Q12.500 31 8 35.500H40Q35.500 31 35.500 24Q35.500 9.500 24 8.500Z', 'hlGold'), L('M24 9Q12.500 9.500 12.500 24Q12.500 31 8 35.500H40Q35.500 31 35.500 24Q35.500 9.500 24 9Z', W), L('M19 40.500Q24 45 29 40.500', W), F(disc(24, 5.500, 2.500), 'ink'), gold(39.500, 11, 6)];
I.folder = [F('M6 17H42V39H6Z', 'hlGold'), ...ring([6, 11, 1], [18, 11], [23, 17], [42, 17, 1], [42, 39, 1], [6, 39, 1]), gold(24, 28.500, 7)];
I.camera = [F('M5 15H43V39H5Z', 'hlSky'), ...ring([5, 15, 1], [14.500, 15], [18, 8.500], [30, 8.500], [33.500, 15], [43, 15, 1], [43, 39, 1], [5, 39, 1]), L(disc(24, 26.500, 8.500), W), gold(24, 26.500, 5.500)];
I.sparkles = [gold(19.500, 25, 16, 0.17), gold(37.500, 11.500, 8, 0.2), gold(37.500, 38, 6, 0.24)];
I.tray = [...ring([6, 27, 1], [12, 9.500, 1], [36, 9.500, 1], [42, 27, 1], [42, 40, 1], [6, 40, 1]), L('M10.500 27H16.500Q17.500 33 24 33Q30.500 33 31.500 27H37.500', W), gold(24, 19, 6)];
I.clock = [L(arc(24, 25, 17.500, -68, 248), W), L('M24 15.500V25L31.500 29.500', W), F(disc(24, 25, 2.300), 'ink'), gold(24, 7.500, 6.500), L('M41.500 25H38.500M24 42.500V39.500M6.500 25H9.500', 2.2)];
I['exclamationmark.triangle'] = [F('M24 7L43 40.500H5Z', 'hlGold'), ...ring([24, 7, 1], [43, 40.500, 1], [5, 40.500, 1]), L('M24 18.500V28', 3.2), gold(24, 34.500, 4.500, 0.36)];
I.video = [F('M5 12H30V36H5Z', 'hlSky'), ...sq(5, 12, 25, 24), ...ring([34, 21.500], [43.500, 14.500, 0.900], [43.500, 33.500, 0.900], [34, 26.500]), gold(17.500, 24, 7)];
I['flame.fill'] = [F('M25 5Q36.500 15 37 28Q37 42.500 24 43Q11 42.500 11 28.500Q11.500 21 17.500 15.500Q18.500 21 22 22.500Q26 14 25 5Z', 'hlGold'), L('M25 5Q36.500 15 37 28Q37 42.500 24 43Q11 42.500 11 28.500Q11.500 21 17.500 15.500Q18.500 21 22 22.500Q26 14 25 5Z', W), gold(24.500, 33, 7)];
I['play.circle'] = [L(disc(24, 24, 18.500), W), F('M18.500 14Q27 20.500 36 24Q27 27.500 18.500 34Q20.500 24 18.500 14Z', 'spot'), F([-90, 0, 90, 180].map((a) => disc(...at(24, 24, 18.500, a), 2)).join(''), 'ink')];
const bubble = ring([6, 8, 1], [42, 8, 1], [42, 33, 1], [25, 33], [15, 42, 1], [15, 33], [6, 33, 1]);
I['questionmark.bubble'] = [...bubble, L('M19 17Q19.500 13 24 13Q29 13.200 28.800 17.200Q28.300 20 24 21.500V23', W), gold(24, 28, 3.500, 0.4)];
I['exclamationmark.bubble'] = [...bubble, L('M24 13.500V22', 3), gold(24, 27.500, 3.800, 0.4)];
I['list.bullet.rectangle'] = [...sq(6, 8, 36, 32), F(disc(14.500, 24, 2.200) + disc(14.500, 32, 2.200), 'ink'), gold(14.500, 16, 4.500, 0.3), L('M21 16H34M21 24H34M21 32H30', 2.2)];
I.newspaper = [F('M15 8H42V40H15Z', 'hlSky'), ...path([15, 33], [15, 8, 1], [42, 8, 1], [42, 40, 1], [11, 40]), L('M11 17.500H6V35.500Q6 40 10.500 40Q15 40 15 35.500V31', W), L('M20 31H36.500M20 25H36.500', 2.2), gold(24, 16.500, 5), L('M31 14.500H36.500M31 18.500H36.500', 2.2)];
I['chart.bar.xaxis'] = [L('M5 42H43', W), F(box(9, 29, 5.500, 11, 1) + box(18.500, 21, 5.500, 19, 1) + box(28, 25, 5.500, 15, 1), 'hlSky'), L(box(9, 29, 5.500, 11, 1) + box(18.500, 21, 5.500, 19, 1) + box(28, 25, 5.500, 15, 1) + box(37, 15, 5.500, 25, 1), 2), ...path([11.700, 23, 0.800], [21.200, 15, 0.800], [30.700, 19, 0.800], [37, 11]), gold(39.700, 7.500, 6)];
I['flag.checkered'] = [L('M10 11V39', W), F(disc(10, 42.500, 2.500), 'ink'), L('M14 10Q21 6.500 27.500 10T41 10V30Q34 33 27.500 30T14 30Z', W), F('M14 10Q18 8 21 8V18.500Q17.500 18.500 14 20ZM27.500 10Q31 11.800 34.500 11.500V21.500Q31 21.800 27.500 20ZM21 18.500Q24.500 18.500 27.500 20V30Q24 28.500 21 28.500ZM34.500 21.500Q38 21.500 41 20V30Q37.500 31.500 34.500 31.500Z', 'ink'), gold(10, 6.500, 6)];
I['person.wave.2'] = [F(disc(15.500, 15, 6.500), 'hlSky'), L(disc(15.500, 15, 6.500), W), L('M4.500 40Q4.500 27 15.500 27Q26.500 27 26.500 40', W), F(disc(4.500, 41, 2.400) + disc(26.500, 41, 2.400), 'ink'), L(arc(24, 19, 9, -42, 42) + arc(24, 19, 16, -42, 42), W), gold(28, 19, 4, 0.3)];
I.link = [L(oval(17, 31, 12.500, 7, -45), W), L(oval(31, 17, 12.500, 7, -45), W), gold(24, 24, 7)];
I['eye.slash'] = [L('M5 24Q14 12 24 12Q34 12 43 24Q34 36 24 36Q14 36 5 24Z', W), L(disc(24, 24, 6), W), F(disc(24, 24, 2.200), 'spot'), L('M10.500 39.500L37.500 8.500', W), F(disc(8.500, 42, 2.400) + disc(39.500, 6, 2.400), 'ink')];
I.cloud = [F('M13 38Q5 37.500 5 30.500Q5.500 24 12.500 23.500Q14 14.500 23 14.500Q31 15 33 22.500Q42 22 43 30Q43 37.500 35 38Z', 'hlSky'), L('M13 38Q5 37.500 5 30.500Q5.500 24 12.500 23.500Q14 14.500 23 14.500Q31 15 33 22.500Q42 22 43 30Q43 37.500 35 38Z', W), gold(37.500, 11, 7)];
I.cpu = [F('M12 12H36V36H12Z', 'hlSky'), ...sq(12, 12, 24, 24), L('M19 8.500V5M29 8.500V5M19 43V39.500M29 43V39.500M8.500 19H5M8.500 29H5M43 19H39.500M43 29H39.500', W), gold(24, 24, 7.500)];
I.pencil = [F('M32 7L41 16L17.500 39.500L7.500 41L8.500 30.500Z', 'hlGold'), L('M32 7L41 16L17.500 39.500L13 40.200M32 7L8.500 30.500L8 35M27 12L36 21', W), gold(9, 39.500, 6)];
I.magnifyingglass = [F(disc(20, 20, 14), 'hlSky'), L(disc(20, 20, 14), W), L('M30.500 30.500L38.500 38.500', 3.600), F(disc(41, 41, 2.900), 'ink'), gold(20, 20, 8)];
I['books.vertical'] = [F('M6 9H16V40H6Z', 'hlSky'), ...ring([6, 9, 0.900], [16, 9], [16, 40], [6, 40, 0.900]), ...path([16, 13], [26, 13, 0.900], [26, 40, 0.900], [16, 40]), L('M6 16.500H16M6 32.500H16M16 20H26', 2), ...ring([29.500, 12.500], [36.500, 10, 0.900], [43.500, 37.500, 0.900], [36, 40]), gold(21, 31, 4.500, 0.3)];
I.ear = [L('M14 20Q13 6.500 25.500 6Q38 6.500 37.500 19.500Q37 26.500 31.500 30.500Q29 33 28.500 37Q27 43 21 42Q16 41 16 35.500', W), L('M20.500 20Q20.500 12.500 26 12.500Q31.500 13 31 19.500Q30 23.500 25.500 24.500Q28.500 28.500 24 31.500', 2.2), F(disc(14, 21.500, 2.400), 'ink'), gold(9, 33.500, 6)];
I.internaldrive = [F('M5 27H43V39.500H5Z', 'hlSky'), ...ring([5, 27, 1], [12, 9.500, 0.900], [36, 9.500, 0.900], [43, 27, 1], [43, 39.500, 1], [5, 39.500, 1]), L('M9 27H39', W), L('M12.500 33.500H25', 2.2), gold(35, 33.500, 4.500, 0.3)];
I.stethoscope = [L('M9 8V19Q9.500 28 17.500 28Q25.500 28 26 19V8M17.500 28V33Q18 42 27.500 42Q37 41.500 37 32V28.500', W), F(disc(9, 6.500, 2.300) + disc(26, 6.500, 2.300), 'ink'), L(disc(37, 22, 5.500), W), gold(37, 22, 4.500, 0.3)];
I.trash = [L('M8 13H40M18 13V7.500H30V13', W), F('M12 13H36L34 41H14Z', 'hlSky'), ...path([12, 13], [14, 41, 1], [34, 41, 1], [36, 13]), L('M20.500 20V33M27.500 20V33', 2.2), gold(40.500, 5.500, 4.500, 0.3)];
I.photo = [F('M6 35L16.500 23.500L25.500 32L32 26.500L42 35.500V39H6Z', 'hlSky'), ...sq(6, 9, 36, 30), ...path([8, 33], [16.500, 23.500, 0.800], [25.500, 32], [32, 26.500, 0.800], [40, 33.500]), gold(32.500, 17, 5.500)];
I.printer = [L('M13 17V6.500H35V17', W), ...path([12, 35], [5, 35, 1], [5, 17, 1], [43, 17, 1], [43, 35, 1], [36, 35]), F('M13 28H35V42H13Z', 'hlGold'), L('M13 28H35V42H13Z', W), L('M18 33.500H30M18 37.500H25', 2), gold(35.500, 22.500, 3.500, 0.36)];
I['square.and.arrow.up'] = [...path([15, 20], [8, 20, 1], [8, 41, 1], [40, 41, 1], [40, 20, 1], [33, 20]), L('M24 31V14M16.500 17.500L24 10L31.500 17.500', W), gold(24, 6.500, 5.500)];
I['checkmark.circle'] = [L(disc(24, 24, 18.500), W), L('M15 24.500L21.500 31L33.500 17.500', 3.400, 'spot'), F([-90, 0, 90, 180].map((a) => disc(...at(24, 24, 18.500, a), 2)).join(''), 'ink')];
const needle = (x0, y0, x1, y1, w) => { const l = Math.hypot(x1 - x0, y1 - y0), nx = (-(y1 - y0) / l) * w, ny = ((x1 - x0) / l) * w, mx = (x0 + x1) / 2, my = (y0 + y1) / 2; return poly([x0, y0], [x0 * 0.3 + mx * 0.7 + nx, y0 * 0.3 + my * 0.7 + ny], [x1 * 0.3 + mx * 0.7 + nx, y1 * 0.3 + my * 0.7 + ny], [x1, y1], [x1 * 0.3 + mx * 0.7 - nx, y1 * 0.3 + my * 0.7 - ny], [x0 * 0.3 + mx * 0.7 - nx, y0 * 0.3 + my * 0.7 - ny]); };
I.plus = [F(needle(24, 4.500, 24, 43.500, 2) + needle(4.500, 24, 43.500, 24, 2), 'ink')];
I.minus = [F(needle(4.500, 24, 43.500, 24, 2.200), 'ink')];
I.xmark = [F(needle(9, 9, 39, 39, 2) + needle(39, 9, 9, 39, 2), 'ink')];
I['arrow.uturn.backward'] = [...path([15, 7.500], [6, 17, 1], [15, 26.500]), L('M10.500 17H29Q41 17.500 41 28.500Q41 39.500 29 40H19', W), F(disc(15, 40, 2.500), 'ink'), gold(29, 28.500, 5.500)];
I['speaker.wave.2'] = [F('M5 18H12L22 9V39L12 30H5Z', 'hlSky'), ...ring([5, 18], [12, 18], [22, 9, 1], [22, 39, 1], [12, 30], [5, 30]), L(arc(21, 24, 11, -42, 42) + arc(21, 24, 19, -46, 46), W), gold(28, 24, 4, 0.3)];
I['key.fill'] = [F(disc(14, 24, 9.500), 'hlGold'), L(disc(14, 24, 9.500), W), L('M23.500 24H39.500M32 24V31.500M42 27V32.500', W), F(disc(42, 24, 2.500), 'ink'), gold(14, 24, 6)];
I.paperplane = [F('M43 6L19.500 28L26.500 41.500Z', 'hlSky'), ...ring([43, 6, 1], [26.500, 41.500, 1], [19.500, 28], [5, 21.500, 1]), L('M39.500 9.200L19.500 28', 2.2), gold(9.500, 37, 6)];
I['line.3.horizontal.decrease'] = [L('M9.500 12H38.500M15 24H33M20.500 36H27.500', W), F(disc(5.500, 12, 2.400) + disc(42.500, 12, 2.400) + disc(11, 24, 2.400) + disc(37, 24, 2.400), 'ink'), gold(24, 36, 0.01), F(disc(16.500, 36, 2.400) + disc(31.500, 36, 2.400), 'spot')];
I['square.grid.2x2'] = [F(box(27, 27, 14.500, 14.500, 2), 'hlGold'), L(box(6.500, 6.500, 14.500, 14.500, 2) + box(27, 6.500, 14.500, 14.500, 2) + box(6.500, 27, 14.500, 14.500, 2) + box(27, 27, 14.500, 14.500, 2), W), gold(34.200, 34.200, 5), F(disc(13.700, 13.700, 1.800) + disc(34.200, 13.700, 1.800) + disc(13.700, 34.200, 1.800), 'ink')];
I['rectangle.stack'] = [F('M6 19H42V41H6Z', 'hlSky'), ...sq(6, 19, 36, 22), L('M11 13H37M15.500 7H32.500', W), gold(24, 30, 6.500)];
I['pencil.tip'] = [F('M24 5L36 27.500L29.500 41H18.500L12 27.500Z', 'hlSky'), ...ring([24, 5, 1], [36, 27.500], [29.500, 40, 1], [18.500, 40, 1], [12, 27.500]), L('M24 11.500V21', 2.2), gold(24, 27.500, 5)];
I.ellipsis = [F(disc(8.500, 24, 3.400) + disc(39.500, 24, 3.400), 'ink'), F(disc(24, 24, 3.400), 'ink')];
I['chevron.left'] = path([31, 8], [14.500, 24, 1.100], [31, 40]);
I['chevron.right'] = path([17, 8], [33.500, 24, 1.100], [17, 40]);
I['chevron.down'] = path([8, 17], [24, 33.500, 1.100], [40, 17]);
I.ipad = [F('M9 5H39V43H9Z', 'hlSky'), ...sq(9, 5, 30, 38), L('M20 37H28', 2.2), gold(24, 21, 7.500)];
for (const [name, nodes] of Object.entries(I)) scenes['icon.' + name] = { size: [48, 48], still: 0, nodes };

// ---- 数字。古い星図に彫られていたような、太い所と細い所のはっきりした字。 ----
// いつも紺の円盤の上に書くので、昼も明るい色。
const D = (n, nodes) => { scenes['digit.' + n] = { size: [60, 104], still: 0, nodes }; };
const bowl = (d, widths) => F(nib(d, widths, { gap: 5, round: false }), 'star');
const thinThick = [[0, 3], [0.18, 3.4], [0.45, 10.8], [0.6, 11.4], [0.85, 4], [1, 3]];
const nine = disc(30, 34.5, 22.5, 26.500) + disc(30, 34.5, 11.500, 23.200);
D(0, [F(disc(30, 52, 23, 44) + disc(30, 52, 12, 40.800), 'star', { eo: true })]);
D(1, [F('M36 8V88.500Q36 92.800 48 92.800V96H13V92.800Q25 92.800 25 88.500V24.500Q25 19.500 21 21L13.500 24V20.500Q27 16 31.500 8Z', 'star')]);
D(2, [bowl('M8.500 31C8.500 16 18 9.500 30 9.500C44 9.500 51.500 19 51.500 31C51.500 51 27 62 11 90', [[0, 3], [0.12, 3.6], [0.34, 10], [0.48, 11.4], [0.66, 7.4], [0.88, 3.2], [1, 3]]), F(disc(14, 31, 6.800), 'star'), F('M7.500 96Q13.500 80 25 81.500C34 82.800 38 86.500 44 86.200Q50.500 85.500 51.500 72H54.500C54.500 88 51 96 41.500 96C34 96 27 91.200 20 91.200Q13.500 91.200 11 96Z', 'star')]);
D(3, [bowl('M9 26C10.500 14.500 19 9.500 29 9.500C41 9.500 47.500 17.500 47.500 28C47.500 41 38 48 23.500 48.800', thinThick), bowl('M23.500 48.800C41 49 51 58.500 51 71.500C51 86 41 94.500 28 94.500C17 94.500 9 88.500 7.500 79', [[0, 3], [0.14, 3.6], [0.38, 11], [0.52, 11.8], [0.8, 4.4], [1, 3]]), F(disc(14, 27.500, 6.600) + disc(13, 78, 6.800), 'star')]);
D(4, [F('M40.500 8H45V68.500H56.500V72H45V88.500Q45 92.800 55 92.800V96H24V92.800Q34 92.800 34 88.500V72H3V69.300ZM34 22.500L7.500 68.500H34Z', 'star', { eo: true })]);
D(5, [F('M13 9.500Q30 13.500 50 8Q48.500 20.500 35 21Q24 21.400 16 18.800V47.500H13Z', 'star'), bowl('M13.500 50C18 43.500 24 41.500 30.500 41.500C43.500 41.500 51 52 51 66.500C51 84 41 94.500 28 94.500C17 94.500 9 89 7.500 79.500', [[0, 3], [0.16, 4], [0.38, 11], [0.54, 11.800], [0.82, 4.400], [1, 3]]), F(disc(13, 78.500, 6.800), 'star')]);
D(6, [F(spin(nine, 180, 30, 52), 'star', { eo: true }), bowl('M13.500 72C11 40 26 16 49.500 9.500', [[0, 10.500], [0.25, 11.400], [0.55, 8], [0.85, 3.600], [1, 2.600]])]);
D(7, [F('M8.500 8Q13 12 20 11.500L54 8V13.500C41 38 31.500 62 31 96H18C19 66 31 41 45.500 21.500H22Q14 21.500 11.500 31.500H8.500Z', 'star')]);
D(8, [F(disc(30, 28.500, 18.500, 20.500) + disc(30, 28.500, 8.800, 17.200), 'star', { eo: true }), F(disc(30, 71, 23, 25) + disc(30, 71, 12, 21.500), 'star', { eo: true })]);
D(9, [F(nine, 'star', { eo: true }), bowl('M46.500 32C49 64 34 88 10.500 94.500', [[0, 10.500], [0.25, 11.400], [0.55, 8], [0.85, 3.600], [1, 2.600]])]);
D('colon', [F(glint(30, 38, 10, 0.34) + glint(30, 71, 10, 0.34), 'sun')]);

// ---- 題字「授業議事録」。字の画を、星をつないだ線で組む。100 × 100 のますの中の、画ごとの点。 ----
const kanji = {
  授: [[[6, 28], [36, 26]], [[23, 6], [23, 91], [12, 84]], [[5, 61], [36, 51]], [[88, 7], [47, 16]], [[50, 24], [54, 34]], [[67, 21], [70, 32]], [[89, 18], [81, 33]], [[46, 42], [43, 53]], [[46, 42], [95, 42], [89, 53]], [[50, 62], [84, 62], [72, 79], [42, 95]], [[55, 68], [71, 83], [96, 95]]],
  業: [[[38, 4], [38, 25]], [[62, 4], [62, 25]], [[20, 9], [27, 20]], [[81, 8], [73, 20]], [[6, 26], [94, 26]], [[31, 31], [36, 40]], [[70, 31], [64, 40]], [[14, 43], [86, 43]], [[22, 55], [78, 55]], [[6, 67], [94, 67]], [[50, 43], [50, 97]], [[45, 70], [8, 93]], [[55, 70], [93, 93]]],
  議: [[[20, 4], [28, 12]], [[3, 19], [43, 19]], [[9, 32], [37, 32]], [[9, 44], [37, 44]], [[9, 57], [9, 91]], [[9, 57], [37, 57], [37, 91]], [[9, 86], [37, 86]], [[58, 3], [63, 12]], [[85, 2], [79, 12]], [[49, 16], [97, 16]], [[53, 27], [92, 27]], [[46, 39], [99, 39]], [[72, 16], [72, 39]], [[67, 45], [49, 51]], [[45, 61], [99, 61]], [[59, 48], [59, 95], [51, 90]], [[46, 81], [67, 73]], [[74, 44], [80, 75], [95, 95], [98, 84]], [[93, 68], [72, 91]], [[87, 45], [93, 54]]],
  事: [[[6, 13], [94, 13]], [[23, 24], [23, 41]], [[23, 24], [77, 24], [77, 41]], [[23, 38], [77, 38]], [[17, 52], [82, 52], [82, 81]], [[4, 65], [96, 65]], [[16, 78], [82, 78]], [[50, 3], [50, 95], [38, 88]]],
  録: [[[25, 3], [4, 27]], [[25, 3], [46, 25]], [[14, 29], [37, 29]], [[6, 43], [44, 43]], [[25, 29], [25, 86]], [[11, 52], [16, 67]], [[41, 51], [35, 67]], [[3, 90], [42, 84]], [[56, 8], [89, 8], [89, 33]], [[55, 20], [89, 20]], [[48, 33], [98, 33]], [[73, 33], [73, 94], [63, 88]], [[52, 45], [62, 55]], [[52, 83], [67, 68]], [[94, 43], [84, 54]], [[77, 60], [98, 88]]],
};
/// 1 字分。k は大きさ。画の線は順に伸び、星は順にともる。t0 から、1 画 each 秒。
function starWord(ch, x, y, k, { t0 = 0, each = 0.05, w = 2.4, c = 'ink', star = 'star', still = false, size = 1 } = {}) {
  const strokes = kanji[ch], lines = [], small = [], big = []; let turn = 7 + ch.charCodeAt(0) % 11;
  strokes.forEach((points, i) => {
    const at = t0 + i * each, move = still ? {} : { a: { d1: { b: at, d: 0.22, v: [0, 1], e: 'out' } } };
    // 星の手前で線を切る
    const p = points.map(([a, b]) => [x + a * k, y + b * k]), trim = (from, to, by) => { const l = Math.hypot(to[0] - from[0], to[1] - from[1]) || 1; return [from[0] + ((to[0] - from[0]) / l) * by, from[1] + ((to[1] - from[1]) / l) * by]; }, cut = 3.4 * size;
    const q = p.map((v, j) => (j === 0 ? trim(v, p[1], cut) : j === p.length - 1 ? trim(v, p[j - 1], cut) : v));
    lines.push({ d: line(...q.map(([a, b]) => [f1(a), f1(b)])), st: c, w, cap: 'b', ...move });
    [p[0], p[p.length - 1]].forEach(([a, b], j) => { turn = (turn * 5 + 3) % 17; const r = (turn < 5 ? 2.500 : turn < 11 ? 2 : 1.600) * size, when = at + j * 0.16; (still ? small : big).push(still ? disc(a, b, r) : F(disc(a, b, r), star, { px: f1(a), py: f1(b), a: { s: { b: when, d: 0.32, t: [0, 0.45, 1], v: [0, 2.300, 1], e: 'out' } } })); });
  });
  return still ? [...lines.map((l) => l), F(small.join(''), star)] : [...lines, ...big.map((n) => ({ c: [{ d: n.d, f: n.f }], px: n.px, py: n.py, a: n.a }))];
}

// ---- ロゴ。開いた本の上に立つマイクの星座と、まわりの目盛りの輪。 ----
/// 決まった場所にばらまいた、小さな星。
const dust = (list, r, c) => F(list.map(([x, y, k = 1]) => disc(x, y, r * k)).join(''), c);
const roll = (seed) => { let v = seed; const next = () => { v = (v * 16807) % 2147483647; return v / 2147483647; }; next(); next(); return next; };
/// 丸の中の、小さな星。まん中の絵のじゃまをしない所だけ。
const sprinkle = (seed, n, x, y, r, away = () => true) => { const next = roll(seed), list = []; while (list.length < n) { const a = next() * Math.PI * 2, q = Math.sqrt(next()) * r, p = [f1(x + Math.cos(a) * q), f1(y + Math.sin(a) * q), f2(0.6 + next() * 0.9)]; if (away(p)) list.push(p); } return list; };
/// 点から点へ、順に伸びる線と、順にともる星。
function figureOf(stars_, pairs, { t0 = 0, each = 0.12, w = 2.6, c = 'brassLight', gap = 7, far = 0.42 } = {}) {
  const at = stars_.map(() => Infinity), out = [];
  pairs.forEach(([a, b], i) => {
    const [ax, ay] = stars_[a], [bx, by] = stars_[b], l = Math.hypot(bx - ax, by - ay), ux = (bx - ax) / l, uy = (by - ay) / l, t = t0 + i * each;
    at[a] = Math.min(at[a], t); at[b] = Math.min(at[b], t + far * 0.8);
    out.push({ d: `M${f1(ax + ux * gap)} ${f1(ay + uy * gap)}L${f1(bx - ux * gap)} ${f1(by - uy * gap)}`, st: c, w, a: { d1: { b: t, d: far, v: [0, 1], e: 'io' } } });
  });
  stars_.forEach(([x, y, r, color = 'star'], i) => out.push(g([F(disc(x, y, r * 2.6), rad(x, y, r * 2.6, `${color}/0.55`, `${color}/0`)), F(disc(x, y, r), color), ...(r > 5 ? [F(glint(x, y, r * 3.4, 0.07), `${color}/0.9`)] : [])], { px: x, py: y, a: { s: { b: at[i], d: 0.5, t: [0, 0.4, 1], v: [0, 1.9, 1], e: 'out' } } })));
  return out;
}
const bookAndMic = [
  // 本: 背の上・下、左の上・下、右の上・下
  [200, 236, 4.6], [200, 312, 5.2, 'starGold'], [96, 206, 4.4, 'starBlue'], [100, 280, 3.8], [304, 206, 4.4], [300, 280, 3.8, 'starBlue'],
  // マイク: 上から右回り
  [200, 72, 6.2], [230, 92, 3.8, 'starBlue'], [230, 146, 3.6], [200, 166, 4.2, 'starGold'], [170, 146, 3.6, 'starBlue'], [170, 92, 3.8],
  // 受けと、柱
  [146, 134, 3.6], [164, 184, 3.4], [236, 184, 3.4, 'starGold'], [254, 134, 3.6, 'starBlue'], [200, 204, 4],
];
const bookAndMicLines = [[6, 7], [7, 8], [8, 9], [9, 10], [10, 11], [11, 6], [12, 13], [13, 16], [16, 14], [14, 15], [16, 0], [0, 2], [0, 4], [2, 3], [4, 5], [3, 1], [5, 1], [0, 1]];
/// 星座の下に薄く見える、彫り絵の本とマイク
const engraved = [
  F('M200 236C172 212 128 204 96 206V280C130 278 172 288 200 312C228 288 270 278 304 280V206C272 204 228 212 200 236Z', 'milky/0.14'),
  L(Array.from({ length: 6 }, (_, i) => `M${108 + i * 3} ${220 + i * 10}C${134 + i * 3} ${219 + i * 10} ${166 + i * 2} ${226 + i * 11} ${190} ${244 + i * 11}M${292 - i * 3} ${220 + i * 10}C${266 - i * 3} ${219 + i * 10} ${234 - i * 2} ${226 + i * 11} ${210} ${244 + i * 11}`).join(''), 1.300, 'milky/0.4'),
  L('M200 236C172 212 128 204 96 206V280C130 278 172 288 200 312C228 288 270 278 304 280V206C272 204 228 212 200 236ZM200 236V312', 1.200, 'milky/0.55'),
  F(box(170, 72, 60, 94, 30), 'milky/0.16'), L(box(170, 72, 60, 94, 30), 1.200, 'milky/0.55'),
  g([L(Array.from({ length: 13 }, (_, i) => `M${130 + i * 12} 66L${90 + i * 12} 172M${110 + i * 12} 66L${150 + i * 12} 172`).join(''), 0.900, 'milky/0.34')], { clip: box(170, 72, 60, 94, 30) }),
  L('M146 134Q148 196 200 200Q252 196 254 134', 1.200, 'milky/0.55'),
];
const limb = (x, y, r0, r1) => { // 目盛りの輪
  const m = (r0 + r1) / 2;
  return [
    F(disc(x, y, r1) + disc(x, y, r0), lin(x - r1 * 0.75, y - r1 * 0.75, x + r1 * 0.75, y + r1 * 0.75, [0, 'brassLight'], [0.28, 'brass'], [0.52, 'brassDark'], [0.7, 'brass'], [0.86, 'brassLight'], [1, 'brassDark']), { eo: true }),
    L(disc(x, y, r1 - 1) + disc(x, y, r0 + 1), 1.400, 'brassLight/0.8'), L(disc(x, y, r1 - 4) + disc(x, y, r0 + 4), 0.900, 'shade/0.45'),
    L(ticks(x, y, r0 + 4, r0 + 10, 72, 6), 1.200, 'shade/0.65', { cap: 'b' }), L(ticks(x, y, r0 + 4, r1 - 4, 12), 2, 'shade/0.7', { cap: 'b' }),
  ];
};
/// 目盛りの輪を回る、太陽と三日月
const sunSmall = (x, y, r) => [F(spike(x, y, r * 1.75, 0.62, 12), 'sun'), F(disc(x, y, r), rad(x - r * 0.3, y - r * 0.3, r * 1.3, 'sunLight', 'sun', 'sunDark')), L(disc(x, y, r), 1, 'sunDark')];
/// 三日月の形
const moonShape = (x, y, r) => shift('M10 -99.500C-46 -94 -96 -52 -99.500 4C-102 58 -56 100 -2 100C44 100 82 72 95 30C74 52 42 60 12 48C-30 32 -48 -14 -34 -56C-26 -78 -10 -92 10 -99.500Z', x, y, r / 100);
const makeLogo = ({ t0 = 0.3, each = 0.1, art = 0.7, red = 1.9 } = {}) => [
  soft(disc(200, 200, 186), { size: 24, k: 0.22, y: 8, n: 5 }),
  F(disc(200, 200, 176), rad(200, 176, 190, [0, 'skyDeep'], [0.62, 'skyDeep'], [1, 'skyEdge'])),
  g([
    g([F('M20 290C90 250 120 300 190 240C250 190 260 130 390 90V170C300 190 290 250 220 296C150 344 90 330 20 372Z', 'milky/0.1'), F('M40 310C100 280 130 316 196 262C250 214 280 160 380 126V150C300 176 290 226 226 276C160 326 90 318 40 344Z', 'milky/0.1'), dust(sprinkle(91, 60, 200, 200, 170), 1.100, 'star/0.7'), dust(sprinkle(17, 22, 200, 200, 168), 1.500, 'starBlue/0.8'), dust(sprinkle(53, 12, 200, 200, 166), 1.700, 'starGold/0.9')], { px: 200, py: 200, a: { r: { d: 240, v: [0, -360], n: 0 } } }),
    L(disc(200, 200, 58) + disc(200, 200, 110), 0.900, 'figure/0.35'), L(disc(200, 200, 150), 1, 'brass/0.5', { dash: [2, 6] }), L('M200 26V374M26 200H374M77 77L323 323M323 77L77 323', 0.800, 'figure/0.22'),
  ], { clip: disc(200, 200, 176) }),
  g(engraved, { a: { o: { b: art, d: 1.4, v: [0, 1], e: 'io' } } }),
  ...figureOf(bookAndMic, bookAndMicLines, { t0, each }),
  // マイクのまん中の、赤い大きな星が、録音の印
  g([F(disc(200, 120, 26), rad(200, 120, 26, 'mars/0.6', 'mars/0'), { px: 200, py: 120, a: { s: { b: red + 0.5, d: 2.4, t: [0, 0.5, 1], v: [1, 1.35, 1], e: 'sine', n: 0 } } }), F(glint(200, 120, 31, 0.06), 'mars/0.85'), F(disc(200, 120, 13), rad(196, 115, 17, [0, 'sunLight'], [0.3, 'mars'], [1, 'mars'])), F(disc(195.500, 114.500, 3.200), 'white/0.75')], { px: 200, py: 120, a: { s: { b: red, d: 0.7, t: [0, 0.45, 1], v: [0, 1.7, 1], e: 'back' } } }),
  ...limb(200, 200, 168, 190),
  g([g(sunSmall(200, 21, 9.500), {}), g([F(disc(200, 379, 12), 'skyEdge'), F(disc(200, 379, 10.500), 'skyDeep'), F(moonShape(200, 379, 10.500), 'moon')], {})], { px: 200, py: 200, a: { r: { d: 90, v: [-38, 322], n: 0 } } }),
];
scenes.logo = { size: [400, 400], still: 5, nodes: makeLogo() };

// ---- 開く時。輪が回って現れ、星が結ばれ、題字がともり、流れ星が下線を引く。 ----
/// 字の間を空けた、ラテン語の添え書き
const advance = { A: 0.77, B: 0.73, C: 0.72, D: 0.74, E: 0.68, F: 0.66, G: 0.77, H: 0.75, I: 0.41, K: 0.71, L: 0.68, M: 0.89, N: 0.81, O: 0.78, P: 0.7, Q: 0.78, R: 0.72, S: 0.64, T: 0.7, V: 0.75, X: 0.73, ' ': 0.4, '·': 0.29 };
const spaced = (text, x, y, size, gap, f = 'faint', o = {}) => { let at = x; return g([...text].flatMap((ch) => { const here = at; at += (advance[ch] ?? 0.7) * size + gap; return ch === ' ' ? [] : [{ t: ch, x: f1(here), y, size, f, al: 'l' }]; }), o); };
const spacedWidth = (text, size, gap) => [...text].reduce((w, ch) => w + (advance[ch] ?? 0.7) * size + gap, -gap);
/// ほうき星。右へ進む向きで、頭が (0, 0)。
const comet = (k = 1, c = 'starGold') => g([
  F(`M4 0Q0 -7 -12 -8Q-70 -9 -150 -1Q-70 5 -12 8Q0 7 4 0Z`, lin(-150, 0, 4, 0, [0, `${c}/0`], [0.6, `${c}/0.35`], [1, `${c}/0.95`])),
  F(`M2 0Q-6 -4 -20 -4Q-70 -4 -110 1Q-70 3 -20 4Q-6 4 2 0Z`, lin(-110, 0, 2, 0, [0, 'white/0'], [1, 'white/0.9'])),
  F(disc(0, 0, 16), rad(0, 0, 16, `${c}/0.8`, `${c}/0`)), F(glint(0, 0, 17, 0.12), 'white'), F(disc(0, 0, 4.200), 'white')], { px: 0, py: 0, s: k });
scenes.opening = (() => {
  const x0 = 384, k = 1.120, step = 118, y0 = 104, line0 = 'M384 262C520 244 780 240 962 256', D0 = 0.78, b = 1.72;
  const along = (u) => { const q = 1 - u, P = [[384, 262], [520, 244], [780, 240], [962, 256]]; return [0, 1].map((i) => q * q * q * P[0][i] + 3 * q * q * u * P[1][i] + 3 * q * u * u * P[2][i] + u * u * u * P[3][i]); };
  const marks = Array.from({ length: 9 }, (_, i) => i / 8), route = [[330, 196], ...marks.map(along), [1090, 300]], times = [0, ...marks.map((u) => 0.12 + u * 0.72), 1];
  const crumbs = [0.08, 0.2, 0.31, 0.43, 0.55, 0.66, 0.78, 0.9].map((u, i) => { const [x, y] = along(u), when = b + (0.12 + u * 0.72) * D0; return F(glint(x, y + (i % 2 ? 13 : -10), 5.500, 0.2), 'spot', { px: f1(x), py: f1(y), a: { s: { b: when, d: 0.7, t: [0, 0.3, 1], v: [0, 1.3, 0], e: 'out' }, y: { b: when, d: 0.7, v: [0, 16], e: 'in' } } }); });
  return { size: [1000, 420], still: 6, nodes: [
    g(makeLogo({ t0: 0.25, each: 0.045, art: 0.5, red: 1.15 }), { x: -22, y: -10, px: 200, py: 200, s: 0.8, a: { r: { b: 0, d: 0.9, v: [-70, 0], e: 'expo' }, s: { b: 0, d: 0.7, v: [0.5, 0.8], e: 'expo' }, o: { b: 0, d: 0.25, v: [0, 1] } } }),
    ...[...'授業議事録'].flatMap((ch, i) => starWord(ch, x0 + i * step, y0, k, { t0: 0.62 + i * 0.17, each: 0.026, w: 2.700, size: 1.1, star: 'ink' })),
    spaced('ACTA LECTIONVM', 676 - spacedWidth('ACTA LECTIONVM', 22, 7) / 2, 305, 22, 7, 'faint', { a: { o: { b: 2.1, d: 0.5, v: [0, 1] } } }),
    L(line0, 2.200, 'spot', { a: { d1: { b: b + 0.12 * D0, d: 0.72 * D0, v: [0, 1], e: 'lin' } } }), ...crumbs,
    g([comet(0.9)], { px: 0, py: 0, o: 0, a: { x: { b, d: D0, t: times, v: route.map((p) => f1(p[0])), e: 'lin' }, y: { b, d: D0, t: times, v: route.map((p) => f1(p[1])), e: 'lin' }, r: { b, d: D0, t: [0, 0.12, 0.45, 0.84, 1], v: [22, -7, 0, 6, 12], e: 'lin' }, o: { b, d: D0, t: [0, 0.06, 0.86, 1], v: [0, 1, 1, 0] } } }),
  ] };
})();

// ---- 画面の部品 ----
/// 月の顔。欠けた所は、アプリの方で、その日の月齢の形に抜く。
const maria = 'M30 22C38 16 47 20 46 28C45 36 36 38 30 34C25 30 25 26 30 22ZM50 20C57 18 62 23 60 29C58 34 51 33 49 28C48 25 48 21 50 20ZM60 34C66 33 69 39 66 44C63 48 57 46 56 41C56 37 57 35 60 34ZM22 38C28 35 33 41 31 48C29 55 21 55 18 49C16 44 18 40 22 38ZM38 44C46 41 54 46 53 53C52 60 41 61 36 56C32 51 33 46 38 44Z';
scenes.moon = { size: [80, 80], still: 0, nodes: [
  F(disc(40, 40, 33), rad(33, 31, 46, [0, 'white'], [0.45, 'moon'], [1, 'moonShade'])),
  g([F(maria, 'moonShade/0.75'), F('M33 26C38 22 43 25 42 29C40 33 34 32 32 30ZM41 48C46 46 50 49 48 53C45 56 39 54 39 51Z', 'moonShade/0.6'),
    ...[[24, 62, 3.500], [56, 60, 4.500], [64, 54, 2.400], [47, 68, 2.600], [35, 67, 2], [16, 30, 2.200], [68, 28, 2.300]].map(([x, y, r]) => g([F(disc(x, y, r), 'moonShade/0.7'), F(disc(x - r * 0.18, y - r * 0.2, r * 0.68), 'white/0.55')])),
    F('M56 60L49 52L55 58.500L58 50L57.500 58.500L65 57L58 60.500L62 66L56.500 61.500L53 68L55 61L48 62Z', 'white/0.5')], { clip: disc(40, 40, 33) }),
] };
/// 光っていない所。地球の照り返しで、うっすら見える。
scenes['moon.dark'] = { size: [80, 80], still: 0, nodes: [F(disc(40, 40, 39), 'skyEdge'), L(disc(40, 40, 38.200), 1.600, 'brass'), F(disc(40, 40, 33.500), 'skyDeep'), F(disc(40, 40, 33), 'milky/0.09'), g([F(maria, 'skyEdge/0.5')], { clip: disc(40, 40, 33) })] };
/// 授業中の星。脈を打つ。
scenes.nowStar = { size: [48, 48], still: 0, nodes: [
  F(disc(24, 24, 22), rad(24, 24, 22, 'spot/0.5', 'spot/0'), { px: 24, py: 24, a: { s: { d: 2.200, t: [0, 0.5, 1], v: [0.82, 1.08, 0.82], e: 'sine', n: 0 } } }),
  L(disc(24, 24, 13), 1.200, 'spot', { px: 24, py: 24, o: 0, a: { s: { d: 2.200, v: [0.5, 1.700], e: 'out', n: 0 }, o: { d: 2.200, t: [0, 0.2, 1], v: [0, 0.7, 0], n: 0 } } }),
  g([F(glint(24, 24, 21, 0.13), 'spot'), F(glint(24, 24, 11, 0.24), 'spot', { px: 24, py: 24, r: 45 })], { px: 24, py: 24, a: { s: { d: 2.200, t: [0, 0.5, 1], v: [0.92, 1.04, 0.92], e: 'sine', n: 0 } } }), F(disc(24, 24, 4.600), 'card'), F(disc(24, 24, 2.200), 'spot'),
] };
/// 右へ進む、ほうき星
scenes.comet = { size: [120, 40], still: 0, nodes: [g([
  F('M92 20Q88 12 74 10.500Q34 10 4 19Q34 29 74 29.500Q88 28 92 20Z', lin(4, 0, 92, 0, [0, 'spot/0'], [0.55, 'spot/0.28'], [1, 'spot/0.85']), { px: 92, py: 20, a: { sy: { d: 1.300, t: [0, 0.5, 1], v: [1, 0.8, 1], e: 'sine', n: 0 } } }),
  F('M90 20Q84 15 70 15.500Q42 16 22 21Q42 24 70 24.500Q84 25 90 20Z', lin(22, 0, 90, 0, [0, 'white/0'], [1, 'white/0.85']), { px: 92, py: 20, a: { sx: { d: 0.900, t: [0, 0.5, 1], v: [1, 1.1, 1], e: 'sine', n: 0 } } }),
  F(disc(92, 20, 18), rad(92, 20, 18, 'spot/0.75', 'spot/0')), F(glint(92, 20, 18, 0.13), 'spot'), F(glint(92, 20, 10, 0.2), 'white')], {})] };
/// 空にかぶせる、またたき。明るい星の上に重ねて回す。
const twinkles = stars.filter(([, , m]) => m < 1.4).map(([x, y, m], i) => { const [cx, cy] = [f1(300 + x * skyRadius), f1(300 + y * skyRadius)]; return F(glint(cx, cy, 13 - m * 3.500, 0.08), 'white', { px: cx, py: cy, o: 0, a: { o: { b: f2((i * 0.73) % 5), d: 5.200, t: [0, 0.08, 0.2, 1], v: [0, 0.95, 0, 0], e: 'io', n: 0 }, s: { b: f2((i * 0.73) % 5), d: 5.200, t: [0, 0.08, 0.2, 1], v: [0.4, 1.25, 0.6, 0.4], e: 'io', n: 0 } } }); });
scenes['dial.glints'] = { size: [600, 600], still: 0, nodes: twinkles };
/// さわった時の、流れ星
scenes['dial.meteor'] = { size: [600, 600], still: 3, nodes: [[150, 150, 24, 0, 1], [330, 90, 38, 0.260, 0.7], [90, 300, 12, 0.420, 0.55]].map(([x, y, r, b, k]) => g([g([
  F('M0 0L-150 -3Q-156 0 -150 3Z', lin(-150, 0, 0, 0, [0, 'white/0'], [1, 'white'])), F(disc(0, 0, 9), rad(0, 0, 9, 'starBlue', 'starBlue/0')), F(disc(0, 0, 2.600), 'white')], { px: 0, py: 0, o: 0, a: { x: { b, d: 0.700, v: [0, 330], e: [0.3, 0.1, 0.6, 1] }, o: { b, d: 0.700, t: [0, 0.12, 0.6, 1], v: [0, 1, 1, 0] }, sx: { b, d: 0.700, t: [0, 0.35, 1], v: [0.1, 1, 0.25] } } })], { x, y, r, s: k })) };
/// スイッチの、夜の空と朝の空。つまみは月と太陽。
scenes['switch.night'] = { size: [58, 32], still: 0, nodes: [F(box(0.800, 0.800, 56.400, 30.400, 15.200), lin(0, 0, 58, 32, 'skyDeep', 'skyEdge')), F(glint(39, 10, 4.200, 0.16) + glint(48, 19, 3, 0.18) + glint(33, 21, 2.200, 0.2), 'star'), dust([[44, 25], [51, 11], [36, 15], [28, 8]], 1.300, 'star/0.8'), L(box(0.800, 0.800, 56.400, 30.400, 15.200), 1.600, 'brass')] };
scenes['switch.day'] = { size: [58, 32], still: 0, nodes: [F(box(0.800, 0.800, 56.400, 30.400, 15.200), lin(0, 0, 58, 0, [0, 'starBlue'], [0.55, 'sunLight'], [1, 'sun'])), g([F('M4 26C6 20 12 20 14 22C16 17 23 17 25 22C29 20 33 23 33 27V33H4Z', 'white/0.92'), F('M10 14C11 11 15 11 16 13C18 11 21 12 21 15Z', 'white/0.75')], { clip: box(1.600, 1.600, 54.800, 28.800, 14.400) }), L(box(0.800, 0.800, 56.400, 30.400, 15.200), 1.600, 'brass')] };
scenes['knob.moon'] = { size: [30, 30], still: 0, nodes: [F(disc(15, 15, 12.500), 'skyEdge'), F(disc(15, 15, 11), 'milky/0.25'), F(moonShape(15, 15, 11), 'moon'), F(disc(9, 18, 1.700), 'moonShade'), F(disc(14, 22.500, 1.200), 'moonShade')] };
scenes['knob.sun'] = { size: [30, 30], still: 0, nodes: [F(spike(15, 15, 14.500, 0.7, 12), 'sun'), L(spike(15, 15, 14.500, 0.7, 12), 0.900, 'sunDark'), F(disc(15, 15, 8.800), rad(12, 11, 12, 'sunLight', 'sun', 'sunDark')), L('M11.500 14V15.200M18.500 14V15.200M12 18Q15 20.500 18 18', 1.300, 'sunDark')] };
/// 題の下に引く、かざりの線。まん中に太陽。
scenes.divider = { size: [300, 22], still: 0, nodes: [
  F('M4 11L118 10.200V11.800Z', 'margin'), F('M296 11L182 10.200V11.800Z', 'margin'), L('M122 11Q128 4 134 11Q128 18 122 11ZM178 11Q172 4 166 11Q172 18 178 11Z', 1.200, 'margin'),
  F(glint(96, 11, 5.500, 0.18) + glint(204, 11, 5.500, 0.18), 'margin'), dust([[74, 11], [226, 11]], 1.700, 'margin'), F(spike(150, 11, 9.500, 0.58, 12), 'spot'), F(disc(150, 11, 4.600), 'page'), F(disc(150, 11, 3), 'spot'),
] };

// ---- 小さな部品 ----
/// 輪のある惑星。宿題の印。
const planet = (x, y, r, c, light, dark) => [
  g([F(oval(x, y, r * 2.05, r * 0.62, -20) + oval(x, y, r * 1.5, r * 0.4, -20), 'brassLight', { eo: true })], {}),
  F(disc(x, y, r), rad(x - r * 0.4, y - r * 0.4, r * 1.5, light, c, dark)), g([L(oval(x, y + r * 0.1, r * 1.3, r * 0.34, -20), r * 0.2, `${dark}/0.5`), L(oval(x, y - r * 0.5, r * 1.1, r * 0.25, -20), r * 0.13, `${light}/0.5`)], { clip: disc(x, y, r) }),
  g([F(oval(x, y, r * 2.05, r * 0.62, -20) + oval(x, y, r * 1.5, r * 0.4, -20), lin(x - r * 2, y, x + r * 2, y, 'brassLight', 'brass', 'brassLight'), { eo: true })], { clip: spin(`M${x - r * 3} ${y}H${x + r * 3}V${y + r * 3}H${x - r * 3}Z`, -20, x, y) }),
];
scenes['mark.important'] = { size: [48, 48], still: 0, nodes: [F(spike(24, 26, 22, 0.44), 'hlGold'), ...ring(...Array.from({ length: 10 }, (_, i) => { const [x, y] = at(24, 26, i % 2 ? 9.200 : 21, i * 36 - 90); return i % 2 ? [x, y] : [x, y, 1]; })), gold(24, 26.500, 8)] };
scenes['mark.exam'] = { size: [48, 48], still: 0, nodes: [F('M46 4Q24 12 8.500 30L18 40Q34 26 46 4Z', lin(46, 4, 12, 36, [0, 'spot/0'], [1, 'hlGold'])), L('M43 7Q25 14 13.500 24M44.500 10Q34 26 25.500 35M41 14Q30 23 21 27.500', 2), F(disc(14, 34, 9.500), 'spot'), F(glint(14, 34, 7, 0.3), 'card')] };
scenes['mark.homework'] = { size: [48, 48], still: 0, nodes: [F(disc(24, 24, 12.500), 'hlSky'), L(disc(24, 24, 12.500), 2.400), g([L(oval(24, 24, 22, 6.500, -20), 2.400)], { clip: spin('M-10 24H58V60H-10Z' + '', -20, 24, 24) }), L(spin('M9 21.500Q3 23.500 2 24M39 21.500Q45 23.500 46 24', -20, 24, 24), 2.400), gold(20, 19.500, 5.500)] };
scenes['mark.unclear'] = { size: [48, 48], still: 0, nodes: [...path([12.500, 16, 1.100], [16, 9], [24, 5.500, 1.100], [32, 9], [36, 16.500, 1.100], [32, 23.500], [24, 27.500, 1.100], [24, 34]), F(disc(9, 33, 1.500) + disc(39, 31, 1.800) + disc(33, 41, 1.300) + disc(14, 42, 1.700), 'ink'), gold(24, 42, 6.500, 0.26)] };
/// 録音の印。赤い星が、大きく小さく光る。
scenes.recDot = { size: [60, 60], still: 0, nodes: [F(disc(30, 30, 29), rad(30, 30, 29, 'record/0.5', 'record/0'), { px: 30, py: 30, a: { s: { d: 1.8, v: [0.7, 1.05, 0.7], t: [0, 0.4, 1], e: 'sine', n: 0 } } }), g([F(glint(30, 30, 27, 0.06), 'record/0.8')], { px: 30, py: 30, a: { r: { d: 14, v: [0, 90], n: 0 }, s: { d: 1.8, v: [0.85, 1.1, 0.85], t: [0, 0.4, 1], e: 'sine', n: 0 } } }), F(disc(30, 30, 12), rad(26, 25, 16, [0, 'sunLight'], [0.3, 'record'], [1, 'record']))] };
/// 待つ間。太陽のまわりを、2 つの惑星が回る。
scenes.spinner = { size: [48, 48], still: 0.3, nodes: [L(disc(24, 24, 20) + disc(24, 24, 12.500), 1.200, 'faint/0.5', { dash: [1.500, 3.500] }), F(spike(24, 24, 8, 0.62, 10), 'sun', { px: 24, py: 24, a: { r: { d: 6, v: [0, 72], n: 0 } } }), F(disc(24, 24, 5), rad(22, 22, 7, 'sunLight', 'sun')),
  g([F(disc(24, 4, 3.200), 'accent')], { px: 24, py: 24, a: { r: { d: 1.9, v: [0, 360], n: 0 } } }), g([F(disc(24, 11.500, 2.200), 'ink')], { px: 24, py: 24, a: { r: { d: 1.1, v: [120, 480], n: 0 } } }), g([L(arc(24, 24, 20, -100, -160), 2, 'accent/0.5')], { px: 24, py: 24, a: { r: { d: 1.9, v: [0, 360], n: 0 } } })] };
/// 済んだ授業。金の型押しの星に「済」。
scenes.stampDone = { size: [100, 100], still: 2, nodes: [
  g([soft(spike(50, 50, 45, 0.86, 24), { size: 6, k: 0.2, y: 2, n: 3 }), F(spike(50, 50, 46, 0.86, 24), lin(12, 12, 88, 88, [0, 'brassLight'], [0.3, 'brass'], [0.55, 'brassLight'], [0.75, 'brass'], [1, 'brassDark'])), F(disc(50, 50, 34), lin(80, 80, 20, 20, [0, 'brassLight'], [0.5, 'brass'], [1, 'brassDark'])), F(disc(50, 50, 32), lin(24, 20, 76, 80, [0, 'brassLight'], [0.45, 'brass'], [1, 'brass'])), L(disc(50, 50, 28), 1, 'brassDark/0.7', { dash: [1, 3.500] }),
    F(Array.from({ length: 12 }, (_, i) => glint(...at(50, 50, 39, i * 30), 3, 0.3)).join(''), 'brassDark/0.8'),
    { t: '済', x: 50.800, y: 64.800, size: 38, f: 'brassLight' }, { t: '済', x: 50, y: 64, size: 38, f: 'woodDark' }], { px: 50, py: 50, r: -8, a: { s: { b: 0, d: 0.5, t: [0, 0.6, 1], v: [1.7, 0.94, 1], e: ['in', 'out'] }, o: { b: 0, d: 0.16, v: [0, 1] } } }),
  g([F('M-30 -10L-14 -10L-34 110H-50Z', 'white/0.5', { x: -40, a: { x: { b: 0.55, d: 0.8, v: [-10, 170], e: 'io' } } })], { clip: disc(50, 50, 40) }),
  ...[[10, 20], [90, 26], [84, 86], [16, 82]].map(([x, y], i) => F(glint(x, y, 9, 0.12), 'spot', { px: x, py: y, a: { s: { b: 0.32 + i * 0.05, d: 0.6, t: [0, 0.3, 1], v: [0, 1.3, 0] } } })),
] };

// ---- こぐま。小さな星をまとった、星図の住人。 ----
const B = 2.6, K = 'bearLine';
/// 正面の顔。(0, 0) が顔のまん中、半径 30。eyes: 'open' | 'shut' | 'happy'
const bearHead = ({ eyes = 'open', look = 0, a = {} } = {}) => g([
  F(disc(-21, -21, 11) + disc(21, -21, 11), 'bear'), F(disc(-21, -20, 5.600) + disc(21, -20, 5.600), 'cheek/0.85'), L(disc(-21, -21, 11) + disc(21, -21, 11), B, K),
  F(disc(0, 0, 31, 28), 'bear'), g([F(disc(6, 26, 34, 18), 'bearDark/0.45'), F(disc(-10, -20, 18, 10), 'bearLight/0.35')], { clip: disc(0, 0, 31, 28) }), L(disc(0, 0, 31, 28), B, K),
  // 額の、こぐま座のいちばん明るい星
  F(glint(0, -16, 8, 0.2), 'sunLight'),
  F(disc(0, 10, 12.500, 9.500), 'bearLight'), F('M-5 4.500Q0 2.500 5 4.500Q4.500 9.500 0 10.500Q-4.500 9.500 -5 4.500Z', K), L('M0 10V13M0 13Q-3.500 16.500 -6.500 14M0 13Q3.500 16.500 6.500 14', 1.900, K),
  F(disc(-19.500, 9, 4.800, 3.200) + disc(19.500, 9, 4.800, 3.200), 'cheek/0.8'),
  ...(eyes === 'open' ? [F(disc(-12 + look, -1, 3.300, 3.900) + disc(12 + look, -1, 3.300, 3.900), K, { px: 0, py: -1, a: { sy: { d: 4.200, t: [0, 0.92, 0.95, 0.98, 1], v: [1, 1, 0.1, 1, 1], n: 0 } } }), F(disc(-10.800 + look, -2.500, 1.200) + disc(13.200 + look, -2.500, 1.200), 'white')]
    : eyes === 'shut' ? [L('M-16 -1Q-12 3 -8 -1M8 -1Q12 3 16 -1', 2.300, K)] : [L('M-16 1Q-12 -4.500 -8 1M8 1Q12 -4.500 16 1', 2.300, K)]),
], { px: 0, py: 0, a });
/// 体の上の、こぐま座
const cubStars = (x, y, k, c = 'sunLight') => { const p = [[0, 0], [11, 5], [21, 13], [31, 19], [44, 12], [49, 24], [36, 31]].map(([a, b]) => [x + a * k, y + b * k]); return [...chain([...p.map(([a, b]) => [a, b, 0]), [p[3][0], p[3][1], 0]], { w: 1.200, c: c + '/0.75' }), F(p.map(([a, b], i) => disc(a, b, i ? 1.900 : 2.600)).join(''), c)]; };
/// 夜空の窓。昼でも、夜の空が見える。(x, y, w, h) と、四すみのえぐれ q。
const notched = (x, y, w, h, q) => `M${x + q} ${y}H${x + w - q}Q${x + w - q} ${y + q} ${x + w} ${y + q}V${y + h - q}Q${x + w - q} ${y + h - q} ${x + w - q} ${y + h}H${x + q}Q${x + q} ${y + h - q} ${x} ${y + h - q}V${y + q}Q${x + q} ${y + q} ${x + q} ${y}Z`;
const nightWindow = (x, y, w, h, inside, { q = 16, seed = 5, n = 40 } = {}) => {
  const next = roll(seed), twinkle = Array.from({ length: 5 }, (_, i) => [x + 24 + next() * (w - 48), y + 14 + next() * h * 0.5, i]);
  return [
    F(notched(x, y, w, h, q), lin(0, y, 0, y + h, [0, 'skyEdge'], [0.6, 'skyDeep'], [1, 'figure'])),
    g([dust(Array.from({ length: n }, () => [f1(x + next() * w), f1(y + next() * h * 0.8), f2(0.5 + next())]), 1, 'star/0.75'), ...twinkle.map(([a, b, i]) => F(glint(a, b, 5.500, 0.1), 'starGold', { px: f1(a), py: f1(b), a: { s: { b: -i * 0.9, d: 3.600, t: [0, 0.5, 1], v: [0.35, 1.2, 0.35], e: 'sine', n: 0 } } })), ...inside], { clip: notched(x, y, w, h, q) }),
    L(notched(x, y, w, h, q), 2.200, 'brass'), L(notched(x + 4.500, y + 4.500, w - 9, h - 9, q), 0.900, 'brass/0.7'),
    F([[x, y], [x + w, y], [x, y + h], [x + w, y + h]].map(([a, b]) => glint(a + (a > x ? -3 : 3), b + (b > y ? -3 : 3), 7, 0.2)).join(''), 'brass'),
  ];
};
const strung = (x, y, r, b, c = 'sun') => g([L(`M${x} 0V${y - r}`, 1.100, 'brass/0.8'), F(spike(x, y, r, 0.46), c), F(spike(x, y, r * 0.55, 0.46), 'sunLight/0.7')], { px: x, py: 0, a: { r: { b, d: 4.400, t: [0, 0.5, 1], v: [-3.500, 3.500, -3.500], e: 'sine', n: 0 } } });
/// 彫り絵のような、金の三日月
const goldMoon = (x, y, r) => [F(moonShape(x, y, r), lin(x - r, y - r, x + r * 0.7, y + r, [0, 'sunLight'], [0.45, 'sun'], [1, 'sunDark'])), g([
  L(Array.from({ length: 9 }, (_, i) => arc(x, y, r * (0.985 - i * 0.045), 96 + i * 7, 214 - i * 9)).join(''), 1.200, 'sunDark/0.55'), L(disc(x - r * 0.62, y - r * 0.1, r * 0.09) + disc(x - r * 0.45, y + r * 0.6, r * 0.07) + disc(x - r * 0.6, y + r * 0.34, r * 0.045), 1.200, 'sunDark/0.7'),
], { clip: moonShape(x, y, r) }), L(moonShape(x, y, r), 1.800, 'sunDark')];

// 授業のない日。月で眠る、こぐま。
scenes['empty.today'] = (() => {
  const x = 170, y = 100, r = 84, zzz = (b) => g([L('M-7 -7H7L-7 7H7', 2.200, 'starGold'), F(disc(-7, -7, 1.900) + disc(7, -7, 1.900) + disc(-7, 7, 1.900) + disc(7, 7, 1.900), 'star')], { px: 0, py: 0, o: 0, a: { x: { b, d: 4.500, v: [142, 96], n: 0, e: 'out' }, y: { b, d: 4.500, v: [82, 22], n: 0 }, s: { b, d: 4.500, v: [0.3, 1.150], n: 0 }, r: { b, d: 4.500, t: [0, 0.5, 1], v: [-14, 12, -10], n: 0, e: 'sine' }, o: { b, d: 4.500, t: [0, 0.15, 0.7, 1], v: [0, 1, 1, 0], n: 0 } } });
  const cover = 'M172 118C196 100 238 104 256 128C262 138 258 148 246 152C240 160 232 154 226 160C218 164 212 156 204 160C194 162 190 152 180 152C168 146 164 128 172 118Z';
  return { size: [360, 200], still: 1.6, nodes: [
    ...nightWindow(16, 14, 328, 172, [F('M0 150C60 128 110 160 180 146C250 132 300 158 360 140V200H0Z', 'milky/0.12')], { seed: 11, n: 60 }), strung(56, 74, 11, 0), strung(300, 58, 9, -1.4, 'starBlue'), strung(326, 96, 12, -2.6),
    g([...goldMoon(x, y, r),
      g([
        // 後ろ足と、しっぽ
        F(disc(254, 132, 6), 'bear'), L(disc(254, 132, 6), B, K), F(oval(248, 146, 13, 9, -18), 'bear'), L(oval(248, 146, 13, 9, -18), B, K), F(disc(253, 145, 3) + disc(247, 140.500, 1.500) + disc(251, 138.800, 1.500) + disc(256, 139.500, 1.500), 'cheek/0.9'),
        // 星図の掛けぶとん
        g([F(cover, lin(0, 104, 0, 160, 'skyDeep', 'skyEdge')), g([L('M178 134Q212 116 252 134M176 146Q212 130 254 148M196 104V162M222 104V162', 0.900, 'figure/0.5'), ...cubStars(190, 118, 1.050)], { clip: cover }), L(cover, 2.400, 'brassLight')], { px: 214, py: 154, a: { sy: { d: 3.600, t: [0, 0.45, 1], v: [1, 1.070, 1], e: 'sine', n: 0 } } }),
      ]),
      g([bearHead({ eyes: 'shut' })], { x: 156, y: 118, px: 0, py: 0, r: -16, s: 0.88, a: { r: { d: 3.600, t: [0, 0.45, 1], v: [-16, -13.500, -16], e: 'sine', n: 0 } } }),
      // 夜の帽子
      g([F('M134 108C136 90 152 80 170 88C154 84 128 74 112 96C110 100 114 104 118 101C124 96 130 98 134 108Z', 'mars'), L('M134 108C136 90 152 80 170 88C154 84 128 74 112 96C110 100 114 104 118 101C124 96 130 98 134 108Z', B, K), L('M133 110Q146 90 174 90', 7.500, K), L('M133 110Q146 90 174 90', 4, 'white'), F(spike(112, 101, 9, 0.5), 'sun'), L(spike(112, 101, 9, 0.5), 1.600, 'sunDark')], { px: 156, py: 118, a: { r: { d: 3.600, t: [0, 0.45, 1], v: [0, 2.500, 0], e: 'sine', n: 0 } } }),
      // ふとんから出た手
      F(oval(182, 134, 12, 8, 12), 'bear'), L(oval(182, 134, 12, 8, 12), B, K), L('M188 131L192 132M188.500 135L192 136', 1.600, K),
    ], { px: x, py: 14, a: { r: { d: 7.200, t: [0, 0.5, 1], v: [-3, 3, -3], e: 'sine', n: 0 } } }), zzz(0), zzz(-1.5), zzz(-3),
  ] };
})();
/// 夜の丘と、とがった木
const pine = (x, y, h, c) => F(`M${x} ${y - h}L${x + h * 0.17} ${y - h * 0.66}H${x + h * 0.1}L${x + h * 0.25} ${y - h * 0.36}H${x + h * 0.14}L${x + h * 0.31} ${y}H${x - h * 0.31}L${x - h * 0.14} ${y - h * 0.36}H${x - h * 0.25}L${x - h * 0.1} ${y - h * 0.66}H${x - h * 0.17}Z`, c);
/// ときどき流れる星。(x0, y0) から (x1, y1) へ。
const passing = (x0, y0, x1, y1, { b = 0, d = 6, k = 0.4, run = 0.13 } = {}) => { const deg = (Math.atan2(y1 - y0, x1 - x0) * 180) / Math.PI; return g([comet(k)], { px: 0, py: 0, r: deg, o: 0, x: x0, y: y0, a: { x: { b, d, t: [0, run, 1], v: [x0, x1, x1], e: ['in', 'lin'], n: 0 }, y: { b, d, t: [0, run, 1], v: [y0, y1, y1], e: ['in', 'lin'], n: 0 }, o: { b, d, t: [0, 0.015, run * 0.75, run, 1], v: [0, 1, 1, 0, 0], n: 0 } } }); };

// 議事録がまだない時。丘の上の天文台が、星をさがしている。
scenes['empty.minutes'] = (() => {
  const x = 142, y = 112, r = 44, dome = `M${x - r} ${y}C${x - r} ${y - 58} ${x + r} ${y - 58} ${x + r} ${y}Z`;
  const tube = [F(poly([-6, -7], [52, -9.500], [52, 9.500], [-6, 7]), lin(0, -9, 0, 9, 'brassLight', 'brass', 'brassDark')), L(poly([-6, -7], [52, -9.500], [52, 9.500], [-6, 7]), 1.800, K), F(box(50, -11.500, 7, 23, 2), 'brassLight'), L(box(50, -11.500, 7, 23, 2), 1.800, K), F(box(18, -9, 5, 18, 1), 'brassDark'), F(disc(57.500, 0, 2.600, 9), 'starBlue/0.8')];
  return { size: [300, 200], still: 1.2, nodes: [
    ...nightWindow(12, 10, 276, 178, [
      F('M160 10C200 40 190 80 240 110C260 124 280 126 300 130V60C260 50 240 10 220 -10Z', 'milky/0.16'),
      passing(20, 26, 130, 66, { b: -3.900, d: 7 }), passing(196, 18, 296, 54, { b: -0.6, d: 7 }),
      F('M0 172C40 150 84 142 140 142C206 142 250 150 310 170V210H0Z', 'skyEdge'), F('M0 172C40 150 84 142 140 142C206 142 250 150 310 170', 'figure/0'), L('M0 172C40 150 84 142 140 142C206 142 250 150 310 170', 1.600, 'figure'),
      pine(44, 166, 44, 'skyEdge'), pine(64, 160, 30, 'skyEdge'), pine(238, 158, 40, 'skyEdge'), pine(260, 164, 54, 'skyEdge'), L('M44 122V166M64 130V160M238 118V158M260 110V164', 0.800, 'figure/0.45'),
    ], { seed: 23, n: 46 }),
    // 望遠鏡。ドームの切れ目から出て、空をゆっくり見わたす。
    g(tube, { x, y: y - 14, px: 0, py: 0, r: -42, a: { r: { d: 9, t: [0, 0.3, 0.45, 0.8, 1], v: [-42, -58, -58, -30, -42], e: 'io', n: 0 } } }),
    F(dome, lin(x - r, 0, x + r, 0, [0, 'moon'], [0.45, 'moonShade'], [1, 'figure'])), g([L(`M${x} ${y - 60}V${y}M${x} ${y - 60}C${x - 20} ${y - 50} ${x - 24} ${y - 20} ${x - 24} ${y}M${x} ${y - 60}C${x + 20} ${y - 50} ${x + 24} ${y - 20} ${x + 24} ${y}`, 1, `${K}/0.4`)], { clip: dome }),
    // 切れ目
    g([F(poly([x - 4, y + 2], [x + 22, y - 60], [x + 46, y - 60], [x + 20, y + 2]), 'skyEdge')], { clip: `M${x - r} ${y - 8}C${x - r} ${y - 58} ${x + r} ${y - 58} ${x + r} ${y - 8}Z` }),
    g(tube.slice(0, 2), { x, y: y - 14, px: 0, py: 0, r: -42, clip: 'M6 -14H64V14H6Z', o: 1, a: { r: { d: 9, t: [0, 0.3, 0.45, 0.8, 1], v: [-42, -58, -58, -30, -42], e: 'io', n: 0 } } }),
    L(dome, B, K),
    // 建物
    F(box(x - r - 5, y - 3, r * 2 + 10, 9, 2), 'brass'), L(box(x - r - 5, y - 3, r * 2 + 10, 9, 2), 2, K), F(`M${x - r} ${y + 6}H${x + r}V148H${x - r}Z`, lin(x - r, 0, x + r, 0, [0, 'moon'], [0.45, 'moonShade'], [1, 'figure'])), L(`M${x - r} ${y + 6}V146M${x + r} ${y + 6}V146`, B, K),
    F(`M${x - 11} 146V128Q${x - 11} 118 ${x} 118Q${x + 11} 118 ${x + 11} 128V146Z`, 'wood'), L(`M${x - 11} 146V128Q${x - 11} 118 ${x} 118Q${x + 11} 118 ${x + 11} 128V146`, 2, K), F(disc(x + 6, 134, 1.600), 'brassLight'),
    ...[-29, 29].flatMap((dx) => [F(box(x + dx - 6.500, 121, 13, 15, [6.500, 6.500, 1, 1]), 'sun', { a: { f: { b: dx > 0 ? -2 : 0, d: 7, t: [0, 0.5, 0.56, 1], v: ['sun', 'sun', 'sunLight', 'sun'], n: 0 } } }), L(box(x + dx - 6.500, 121, 13, 15, [6.500, 6.500, 1, 1]) + `M${x + dx} 121V136M${x + dx - 6.500} 129H${x + dx + 6.500}`, 1.800, K)]),
    // 白紙の帳面を持って待つ、こぐま
    g([F('M-14 44Q-17 14 0 14Q17 14 14 44Z', 'bear'), L('M-14 44Q-17 14 0 14Q17 14 14 44', B, K), F(oval(-9, 45, 8, 5) + oval(9, 45, 8, 5), 'bear'), L(oval(-9, 45, 8, 5) + oval(9, 45, 8, 5), B, K), bearHead({ eyes: 'open', a: { r: { d: 9, t: [0, 0.3, 0.45, 0.8, 1], v: [4, -9, -9, 8, 4], e: 'io', n: 0 } } }), F('M-17 27L0 30L17 27V44L0 47L-17 44Z', 'moon'), L('M-17 27L0 30L17 27V44L0 47L-17 44ZM0 30V47', 2.200, K), L('M-13 32L-4 33.500M4 33.500L13 32M-13 37L-4 38.500M4 38.500L13 37', 1.200, 'moonShade'), F(oval(-18, 37, 5.500, 4.500) + oval(18, 37, 5.500, 4.500), 'bear'), L(oval(-18, 37, 5.500, 4.500) + oval(18, 37, 5.500, 4.500), 2.200, K)], { x: 222, y: 104, px: 0, py: 44, s: 0.95 }),
  ] };
})();

// 宿題のない時。丘に寝ころぶ、こぐま。おなかの星が、息に合わせて上がり下がりする。
scenes['empty.homework'] = (() => {
  const D = 3.8, breath = { d: D, t: [0, 0.45, 1], e: 'sine', n: 0 };
  return { size: [276, 240], still: 1.7, nodes: [
    ...nightWindow(12, 12, 252, 214, [
      F('M-10 30C60 60 90 40 140 80C190 118 230 96 290 130V80C240 60 210 78 160 40C120 10 80 20 20 -10Z', 'milky/0.15'),
      ...[[[20, 28, 132, 92], -1.150], [[96, 14, 208, 74], -2.9], [[150, 34, 272, 98], -4.5], [[14, 74, 112, 126], -5.8]].map(([p, b]) => passing(...p, { b, d: 6.8, k: 0.42 })),
      F('M0 196C50 166 110 158 160 166C210 174 250 182 290 176V250H0Z', 'bearDark'), F('M0 196C50 166 110 158 160 166C210 174 250 182 290 176V184C250 190 210 182 160 174C110 166 50 174 0 204Z', 'figure'),
      L([[34, 194], [58, 184], [92, 186], [196, 192], [226, 198], [246, 190], [150, 206], [112, 208]].map(([x, y]) => `M${x} ${y}L${x - 3} ${y - 9}M${x} ${y}L${x + 1} ${y - 11}M${x} ${y}L${x + 5} ${y - 8}`).join(''), 1.600, 'figure'),
    ], { seed: 31, n: 50 }),
    // 足。片方を組んで、ぶらぶらさせる。
    g([F('M172 176L196 150L206 158L186 184Z', 'bear'), L('M172 176L196 150L206 158L186 184', B, K)]),
    g([F('M198 152Q214 150 226 156L224 168Q210 164 198 164Z', 'bear'), L('M198 152Q214 150 226 156L224 168Q210 164 198 164', B, K), F(oval(230, 158, 8, 13, -12), 'bear'), L(oval(230, 158, 8, 13, -12), B, K), F(disc(231, 161, 4) + disc(226, 151, 1.800) + disc(231, 149, 1.800) + disc(235, 151.500, 1.800), 'cheek')], { px: 200, py: 158, a: { r: { d: 1.900, t: [0, 0.5, 1], v: [-7, 9, -7], e: 'sine', n: 0 } } }),
    // 体
    g([F('M96 186C92 158 116 140 146 144C174 148 190 164 188 188Z', 'bear'), g([F('M96 190H190V176Q140 186 96 176Z', 'bearDark/0.5')], { clip: 'M96 186C92 158 116 140 146 144C174 148 190 164 188 188Z' }), F('M118 172C120 156 134 148 150 151C166 155 174 164 173 176C156 182 134 182 118 172Z', 'bearLight/0.75'), L('M96 186C92 158 116 140 146 144C174 148 190 164 188 188', B, K)], { px: 142, py: 188, a: { sy: { ...breath, v: [1, 1.090, 1] } } }),
    // おなかの上の星
    g([F(disc(148, 128, 22), rad(148, 128, 22, 'sun/0.55', 'sun/0')), F(spike(148, 129, 16, 0.5), 'sun'), L(spike(148, 129, 16, 0.5), 2.200, 'sunDark'), L('M143.500 127V129.500M152.500 127V129.500M145.500 132.500Q148 135 150.500 132.500', 1.700, 'woodDark')], { px: 148, py: 143, a: { y: { ...breath, v: [1, -3.800, 1] }, r: { d: D * 2, t: [0, 0.25, 0.5, 0.75, 1], v: [-5, 0, 6, 0, -5], e: 'sine', n: 0 } } }),
    // 頭の下の手と、顔
    F(oval(66, 178, 16, 9, -10), 'bear'), L(oval(66, 178, 16, 9, -10), B, K),
    g([bearHead({ eyes: 'happy' })], { x: 88, y: 160, px: 0, py: 0, r: -14, s: 0.98, a: { r: { d: D * 2, t: [0, 0.5, 1], v: [-15, -12, -15], e: 'sine', n: 0 } } }),
    F(oval(110, 184, 15, 8, 12), 'bear'), L(oval(110, 184, 15, 8, 12), B, K), L('M118 183L122 184M118 187L121 188', 1.600, K),
    // マグカップ
    g([F('M34 184H54V198Q54 204 48 204H40Q34 204 34 198Z', 'mars'), L('M34 184H54V198Q54 204 48 204H40Q34 204 34 198ZM34 188Q26 187 27 193Q28 199 34 198', 2.200, K), L('M40 178Q37 173 40.500 169Q44 165 41 160M48 178Q45 173 48.500 169Q52 165 49 160', 1.700, 'moon/0.7', { a: { y: { d: 2.600, v: [2, -5], n: 0 }, o: { d: 2.600, t: [0, 0.3, 1], v: [0, 0.9, 0], n: 0 } } })]),
  ] };
})();

// 覚えるカードがまだない時。字の惑星が回る、天球儀の模型。
scenes['empty.study'] = (() => {
  const cx = 130, cy = 88, D = 12, N = 24;
  const orbit = (a, b, phase, period, r, colors, letter, font) => {
    const pts = Array.from({ length: N + 1 }, (_, i) => ((i / N) * 360 + phase) * (Math.PI / 180)), x = pts.map((t) => f1(Math.cos(t) * a)), y = pts.map((t) => f1(Math.sin(t) * b)), s = pts.map((t) => f2(0.86 + Math.sin(t) * 0.2)), t = pts.map((_, i) => +(i / N).toFixed(4));
    return (front) => g([F(disc(0, 0, r), rad(-r * 0.4, -r * 0.4, r * 1.6, ...colors)), L(disc(0, 0, r), 1.800, K), typeof letter === 'string' ? { t: letter, x: 0, y: r * 0.42, size: r * 1.250, f: 'white' } : letter], { px: 0, py: 0, o: front ? 1 : 1, a: { x: { d: period, t, v: x.map((v) => v + cx), n: 0, e: 'lin' }, y: { d: period, t, v: y.map((v) => v + cy), n: 0, e: 'lin' }, s: { d: period, t, v: s, n: 0, e: 'lin' }, o: { d: period, t: pts.slice(0, -1).flatMap((_, i) => [i / N]).concat(1).map((v) => +v.toFixed(4)), v: pts.map((q) => (front === Math.sin(q) >= 0 ? 1 : 0)), n: 0, e: 'hold' } } });
  };
  const one = orbit(48, 13, 30, 7, 13, ['bearLight', 'blue', 'indigo'], 'あ'), two = orbit(78, 21, 160, 11, 14.500, ['cheek', 'mars', 'red'], 'A'), three = orbit(108, 29, 260, 17, 13, ['mint', 'green', 'teal'], L('M-6.500 0.500L-3.500 5L0 -6H7', 2.200, 'white'));
  const rings = (c, w, clip) => g([L(disc(cx, cy, 48, 13) + disc(cx, cy, 78, 21) + disc(cx, cy, 108, 29), w, c)], { clip });
  return { size: [260, 200], still: 2, nodes: [
    ...nightWindow(8, 8, 244, 184, [L(`M${cx} -40V240M-20 ${cy}H280`, 0.700, 'figure/0.35')], { seed: 47, n: 48, q: 14 }),
    rings('brass', 2.400, `M0 0H260V${cy}H0Z`), three(false), two(false), one(false),
    // 台
    F(`M${cx - 4} ${cy}H${cx + 4}L${cx + 6} 158H${cx - 6}Z`, lin(cx - 6, 0, cx + 6, 0, 'brassLight', 'brass', 'brassDark')), L(`M${cx - 4} ${cy}L${cx - 6} 158M${cx + 4} ${cy}L${cx + 6} 158`, 1.800, K), F(disc(cx, 128, 9, 5), 'brass'), L(disc(cx, 128, 9, 5), 1.800, K),
    F(`M${cx - 40} 176Q${cx - 38} 164 ${cx - 14} 160Q${cx} 154 ${cx + 14} 160Q${cx + 38} 164 ${cx + 40} 176Z`, lin(0, 156, 0, 178, 'brassLight', 'brass', 'brassDark')), L(`M${cx - 40} 176Q${cx - 38} 164 ${cx - 14} 160Q${cx} 154 ${cx + 14} 160Q${cx + 38} 164 ${cx + 40} 176Z`, B, K), F(box(cx - 46, 175, 92, 7, 3), 'wood'), L(box(cx - 46, 175, 92, 7, 3), 2, K),
    // 太陽
    g([F(spike(cx, cy, 29, 0.68, 12), 'sun'), L(spike(cx, cy, 29, 0.68, 12), 1.600, 'sunDark')], { px: cx, py: cy, a: { r: { d: 20, v: [0, 360], n: 0 } } }), F(disc(cx, cy, 17.500), rad(cx - 6, cy - 6, 24, 'sunLight', 'sun', 'sunDark')), L(disc(cx, cy, 17.500), 1.800, 'sunDark'), L(`M${cx - 7} ${cy - 1}Q${cx - 4.500} ${cy - 4.500} ${cx - 2} ${cy - 1}M${cx + 2} ${cy - 1}Q${cx + 4.500} ${cy - 4.500} ${cx + 7} ${cy - 1}M${cx - 5} ${cy + 5}Q${cx} ${cy + 9} ${cx + 5} ${cy + 5}`, 1.800, 'woodDark'),
    rings('brass', 2.400, `M0 ${cy}H260V200H0Z`), one(true), two(true), three(true),
  ] };
})();

// さがしても見つからない時。虫めがねをのぞく、こぐま。
scenes['empty.search'] = (() => {
  const D = 5.4, look = { b: 0, d: D, t: [0, 0.12, 0.4, 0.52, 0.86, 1], v: [-3, 4, 4, -5, -5, -3], e: 'io', n: 0 };
  return { size: [220, 200], still: 1, nodes: [
    ...nightWindow(8, 8, 204, 184, [F('M-10 150C50 130 160 130 230 150V210H-10Z', 'bearDark/0.5'), g([F('M-40 100Q-46 34 0 34Q46 34 40 100Z', 'bear'), L('M-40 100Q-46 34 0 34Q46 34 40 100', B, K), F(disc(0, 78, 24, 28), 'bearLight/0.7')], { x: 104, y: 108, px: 0, py: 0 })], { seed: 61, n: 40, q: 14 }),
    g([bearHead({ eyes: 'open' })], { x: 104, y: 94, px: 0, py: 0, s: 1.9, a: { r: { b: 0, d: D, t: [0, 0.12, 0.4, 0.52, 0.86, 1], v: [-4, 5, 5, -5, -5, -4], e: 'io', n: 0 } } }),
    // 虫めがねと、その中の大きな目
    g([
      g([F(disc(0, 0, 33), 'bear'), F(disc(0, 4, 21, 23), 'white'), g([F(disc(0, 4, 13), 'indigo'), F(disc(0, 4, 13), rad(0, 10, 13, 'blue', 'indigo')), F(disc(0, 4, 7), K), F(disc(-4, -1, 4), 'white'), F(disc(4, 9, 1.800), 'white')], { px: 0, py: 4, a: { x: look, s: { b: 0, d: D, t: [0, 0.12, 0.4, 0.52, 0.86, 1], v: [1, 1.080, 1, 1.080, 1, 1], e: 'io', n: 0 } } }), F('M-34 -34H34V-13Q0 -24 -34 -13Z', 'bear', { a: { y: { d: 4.200, t: [0, 0.9, 0.94, 0.98, 1], v: [0, 0, 34, 0, 0], n: 0 } } }), L('M-26 -15Q0 -25 26 -15', 2, K, { a: { y: { d: 4.200, t: [0, 0.9, 0.94, 0.98, 1], v: [0, 0, 34, 0, 0], n: 0 } } }), F('M-26 -34L-2 -34L-30 14L-44 14Z', 'white/0.25')], { clip: disc(0, 0, 32) }),
      L('M24 24L58 58', 15, K), L('M27 27L57 57', 9.500, 'wood'), L('M27 27L33 33', 9.500, 'brass'),
      L(disc(0, 0, 34), 9.500, K), L(disc(0, 0, 34), 5, 'brass'), L(arc(0, 0, 34, 190, 260), 2, 'brassLight'),
      F(oval(47, 40, 13, 11, 40), 'bear'), L(oval(47, 40, 13, 11, 40), B, K), L('M38 42L44 49M43 36L50 43', 1.800, K),
    ], { x: 130, y: 92, px: 0, py: 0, a: { x: { b: 0, d: D, t: [0, 0.12, 0.4, 0.52, 0.86, 1], v: [126, 133, 133, 124, 124, 126], e: 'io', n: 0 }, r: { b: 0, d: D, t: [0, 0.12, 0.4, 0.52, 0.86, 1], v: [-3, 4, 4, -5, -5, -3], e: 'io', n: 0 } } }),
    ...[[36, 40], [182, 34], [30, 104]].map(([x, y], i) => g([L('M-5 -6Q-4 -11 1 -11Q6 -10 5 -5Q4 -2 0 0V3', 2.400, 'starGold'), F(disc(0, 8.500, 1.700), 'starGold')], { x, y, px: 0, py: 0, r: i * 14 - 16, o: 0, a: { o: { b: i * 1.3, d: D, t: [0, 0.06, 0.3, 0.36, 1], v: [0, 1, 1, 0, 0], n: 0 }, s: { b: i * 1.3, d: D, t: [0, 0.08, 0.12, 1], v: [0.3, 1.2, 1, 1], n: 0 } } })),
  ] };
})();

// 鍵のかかったアプリ。星の形の鍵穴の、真鍮の錠。
scenes.locked = (() => {
  const x = 108, y = 134, r = 62;
  return { size: [230, 220], still: 0.5, nodes: [
    F(disc(x, 210, 66, 6), 'shade/0.16'),
    // つる
    L(`M${x - 36} 96V60C${x - 36} 8 ${x + 36} 8 ${x + 36} 60V96`, 22, K), L(`M${x - 36} 96V60C${x - 36} 8 ${x + 36} 8 ${x + 36} 60V96`, 17, lin(x - 46, 0, x + 46, 0, [0, 'brassDark'], [0.12, 'brassLight'], [0.25, 'brass'], [0.75, 'brass'], [0.9, 'brassLight'], [1, 'brassDark'])), L(`M${x - 39} 92V60C${x - 39} 12 ${x + 33} 6 ${x + 33} 58`, 2, 'white/0.45'),
    // 目盛りの付いた、丸い体
    F(disc(x, y, r + 4), K), ...limb(x, y, r - 14, r + 1), F(disc(x, y, r - 13), rad(x, y - 10, r, 'skyDeep', 'skyEdge')), g([dust(sprinkle(77, 26, x, y, r - 16, ([a, b]) => Math.hypot(a - x, b - y) > 24), 1.200, 'star/0.8'), L(disc(x, y, 34), 0.900, 'figure/0.6')], { px: x, py: y, a: { r: { d: 80, v: [0, 360], n: 0 } } }),
    // 鍵穴
    F(disc(x, y, 34), rad(x, y, 34, 'sun/0.5', 'sun/0'), { px: x, py: y, a: { s: { d: 3, t: [0, 0.5, 1], v: [0.8, 1.15, 0.8], e: 'sine', n: 0 } } }), F(glint(x, y - 6, 21, 0.24) + poly([x - 4.500, y + 2], [x + 4.500, y + 2], [x + 8, y + 24], [x - 8, y + 24]), 'sunLight'), F(glint(x, y - 6, 21, 0.24) + poly([x - 4.500, y + 2], [x + 4.500, y + 2], [x + 8, y + 24], [x - 8, y + 24]), 'sun/0.6'), F(disc(x, y - 6, 4), 'white'),
    // くさりと、月の鍵
    L(`M${x + 58} ${y - 20}C${x + 74} ${y - 26} ${x + 84} ${y - 20} ${x + 88} ${y - 10}`, 5, K, { dash: [0.1, 7] }), L(`M${x + 58} ${y - 20}C${x + 74} ${y - 26} ${x + 84} ${y - 20} ${x + 88} ${y - 10}`, 3.200, 'brassLight', { dash: [0.1, 7] }),
    g([L('M0 22V74', 8.500, K), L('M0 22V74', 4.500, 'brass'), L('M0 58H13M0 69H10', 8.500, K), L('M0 58H13M0 69H10', 4.500, 'brass'), F(disc(0, 9, 16.500), K), F(moonShape(0, 9, 14), 'sun'), L(moonShape(0, 9, 14), 1.500, 'sunDark'), F(spike(4, 5, 6.500, 0.42), 'sunLight')], { x: x + 90, y: y - 14, px: 0, py: 0, a: { r: { d: 3.800, t: [0, 0.5, 1], v: [-9, 7, -9], e: 'sine', n: 0 } } }),
    ...[[30, 60], [186, 58], [196, 186], [24, 176]].map(([a, b], i) => F(glint(a, b, 8, 0.12), 'spot', { px: a, py: b, a: { s: { b: -i * 0.8, d: 3.200, t: [0, 0.5, 1], v: [0.2, 1.1, 0.2], e: 'sine', n: 0 } } })),
  ] };
})();

// 議事録を書いている間。ほうき星が、星の文字を並べていく。書き終わった空は、回って沈む。
scenes.writing = (() => {
  const rows = [42, 82, 122, 162], ends = [250, 392, 360, 378], next = roll(37);
  const words = rows.map((y, i) => { // 1 行分の、小さな星座の並び
    const nodes = []; let x = 54; const list = [];
    while (x < ends[i] - 12) { const n = 3 + Math.floor(next() * 3), p = []; for (let k = 0; k < n && x < ends[i]; k++) { p.push([f1(x), f1(y + (next() - 0.5) * (i ? 17 : 21)), f2(0.7 + next() * 0.7)]); x += 11 + next() * 11; } list.push(p); x += 9; }
    list.forEach((p, k) => { nodes.push(...chain(p, { w: i ? 1.500 : 2, c: i ? 'figure' : 'brassLight', gap: 1 }).slice(0, 1), F(p.map(([a, b, r]) => disc(a, b, r * (i ? 2.300 : 3))).join(''), i ? ['star', 'starBlue', 'starGold'][k % 3] : 'sunLight')); });
    return { c: nodes, mask: { d: `M46 ${y}H${ends[i] + 4}`, st: 'white', w: 34, cap: 'b', bind: { d1: ['row' + i, 0, 1] } } };
  });
  const frame = [F('M8 6H452V206H8Z', lin(0, 6, 0, 206, 'skyEdge', 'skyDeep'))], sky = dust(Array.from({ length: 70 }, () => [f1(14 + next() * 432), f1(12 + next() * 188), f2(0.4 + next() * 0.7)]), 1, 'star/0.5');
  const scale = (x, y, w, h) => [L(`M${x} ${y}H${x + w}V${y + h}H${x}Z`, 5, 'brassDark'), L(`M${x} ${y}H${x + w}`, 3, 'brassLight', { cap: 'b', dash: [18.500, 18.500] }), L(`M${x} ${y + h}H${x + w}`, 3, 'brassLight', { cap: 'b', dash: [18.500, 18.500] }), L(`M${x} ${y}V${y + h}`, 3, 'brassLight', { cap: 'b', dash: [16.700, 16.700] }), L(`M${x + w} ${y}V${y + h}`, 3, 'brassLight', { cap: 'b', dash: [16.700, 16.700] }), L(`M${x + 5} ${y + 5}H${x + w - 5}V${y + h - 5}H${x + 5}Z`, 0.900, 'brass/0.8')];
  return { size: [460, 220], still: 0, nodes: [
    ...frame, g([g([sky, L(rows.map((y) => `M14 ${y + 16}H446`).join(''), 0.700, 'figure/0.35')], { px: 230, py: 760, bind: { r: ['wipe', 0, -16] } }),
      g(words, { px: 230, py: 760, bind: { r: ['wipe', 0, -26], o: ['wipe', 1, 0] } }),
      g([g([comet(0.62)], { r: 8, px: 0, py: 0 })], { bind: { x: ['penX', 54, 392], y: ['penY', rows[0], rows[3]], o: ['pen', 0, 1] } })], { clip: 'M10 8H450V204H10Z' }), ...scale(10.500, 8.500, 439, 195),
  ] };
})();

// ---- 着せかえの見本。こぐまが、望遠鏡で題字の星座を見ている。 ----
scenes.poster = (() => {
  const title = [...['授', '業'].flatMap((ch, i) => starWord(ch, 176 + i * 78, 26, 0.68, { t0: 0.5 + i * 0.3, each: 0.045, w: 2, c: 'brassLight', size: 0.85 })), ...['議', '事', '録'].flatMap((ch, i) => starWord(ch, 152 + i * 65, 108, 0.56, { t0: 1.15 + i * 0.26, each: 0.04, w: 1.800, c: 'brassLight', size: 0.75 }))];
  const cx = 62, cy = 74, R = 118;
  return { size: [360, 240], still: 6, nodes: [
    F('M0 0H360V240H0Z', lin(0, 0, 0, 240, [0, 'skyEdge'], [0.7, 'skyDeep'], [1, 'figure'])),
    // 後ろで回る、星座早見盤
    g([g([dust(sprinkle(19, 90, 0, 0, R), 0.900, 'star/0.7'), L(disc(0, 0, 38) + disc(0, 0, 76), 0.800, 'figure/0.5'), L(Array.from({ length: 12 }, (_, i) => line(at(0, 0, 12, i * 30), at(0, 0, R - 8, i * 30))).join(''), 0.700, 'figure/0.35'), L(ticks(0, 0, R - 8, R - 3, 72, 6), 1, 'brass', { cap: 'b' }), L(ticks(0, 0, R - 14, R - 3, 12), 1.500, 'brassLight', { cap: 'b' }), L(disc(0, 0, R) + disc(0, 0, R - 3), 1.100, 'brass')], { px: 0, py: 0, a: { r: { d: 120, v: [0, -360], n: 0 } } })], { x: cx, y: cy }),
    dust(sprinkle(29, 46, 250, 100, 130), 0.900, 'star/0.65'), passing(120, 6, 236, 34, { b: 2.6, d: 7, k: 0.4 }),
    ...title,
    F('M0 206C70 168 150 180 220 194C280 206 330 200 360 190V240H0Z', 'skyEdge'), L('M0 206C70 168 150 180 220 194C280 206 330 200 360 190', 1.500, 'figure'), pine(300, 206, 34, 'skyEdge'), pine(320, 204, 48, 'skyEdge'), pine(341, 204, 30, 'skyEdge'), L('M300 172V206M320 156V204M341 174V204', 0.700, 'figure/0.5'),
    // 望遠鏡と三脚
    L('M96 158L84 200M96 158L98 202M96 158L112 198', 5.500, K), L('M96 158L84 200M96 158L98 202M96 158L112 198', 2.600, 'wood'),
    g([F(poly([-24, -5.500], [44, -9.500], [44, 9.500], [-24, 5.500]), lin(0, -9, 0, 9, 'brassLight', 'brass', 'brassDark')), L(poly([-24, -5.500], [44, -9.500], [44, 9.500], [-24, 5.500]), 2, K), F(box(42, -12, 7, 24, 2), 'brassLight'), L(box(42, -12, 7, 24, 2), 2, K), F(box(-31, -4, 9, 8, 1.500), 'brassDark'), L(box(-31, -4, 9, 8, 1.500), 2, K), L('M12 -8V8', 1.600, K)], { x: 96, y: 156, px: 0, py: 0, r: -27, a: { r: { d: 8, t: [0, 0.4, 0.6, 1], v: [-27, -33, -33, -27], e: 'io', n: 0 } } }),
    g([F('M-19 60Q-24 18 0 18Q24 18 19 60Z', 'bear'), L('M-19 60Q-24 18 0 18Q24 18 19 60', B, K), F(disc(-19, 54, 5), 'bear'), L(disc(-19, 54, 5), 2.200, K), F(oval(-6, 61, 11, 6) + oval(14, 61, 11, 6), 'bear'), L(oval(-6, 61, 11, 6) + oval(14, 61, 11, 6), B, K), L('M-14 27Q0 36 15 27', 6.500, K), L('M-14 27Q0 36 15 27', 3.200, 'mars'), bearHead({ eyes: 'happy' }), F(oval(22, 38, 13, 6.500, -34), 'bear'), L(oval(22, 38, 13, 6.500, -34), 2.300, K)], { x: 46, y: 146, px: 0, py: 60, s: 0.88, a: { r: { d: 8, t: [0, 0.4, 0.6, 1], v: [2, 5, 5, 2], e: 'io', n: 0 } } }),
  ] };
})();
