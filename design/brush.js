// 毛筆の線。中心の線と、力の入れ方から、墨の形を作る。同じ番号なら、いつも同じ形になる。
import { points } from './nib.js';
import { dice } from './rough.js';
const f1 = (v) => +v.toFixed(1), f2 = (v) => +v.toFixed(2);
/// なめらかな、でたらめ。0 のまわりを、だいたい -1 から 1 で動く。
export function wave(seed, every = 1) {
  const r = dice(seed), v = Array.from({ length: 64 }, () => r() * 2 - 1);
  return (t) => { const x = ((t / every) % 64 + 64) % 64, i = Math.floor(x), u = x - i, s = u * u * (3 - 2 * u); return v[i] * (1 - s) + v[(i + 1) % 64] * s; };
}
/// 折れ線の値を、なめらかに読む。list は [[場所, 値], …]
export const curve = (list) => (t) => { let k = 0; while (k < list.length - 2 && t > list[k + 1][0]) k++; const [a, p] = list[k], [b, q] = list[k + 1], u = Math.min(1, Math.max(0, (t - a) / (b - a || 1))); return p + (q - p) * u * u * (3 - 2 * u); };
/// 点の輪を、角のない閉じた形にする
export const ringOf = (ring) => { const mid = (a, b) => [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2], s = mid(ring[ring.length - 1], ring[0]); return `M${f1(s[0])} ${f1(s[1])}` + ring.map((p, k) => { const m = mid(p, ring[(k + 1) % ring.length]); return `Q${f1(p[0])} ${f1(p[1])} ${f1(m[0])} ${f1(m[1])}`; }).join('') + 'Z'; };
/// 線の上の点と向き
export function track(d) {
  const list = points(d, 0.8), total = list[list.length - 1][2] || 1;
  const at = (s) => { let lo = 0, hi = list.length - 1; while (hi - lo > 1) { const m = (lo + hi) >> 1; if (list[m][2] < s) lo = m; else hi = m; } const a = list[lo], b = list[hi], u = Math.min(1, Math.max(0, (s - a[2]) / (b[2] - a[2] || 1))); return [a[0] + (b[0] - a[0]) * u, a[1] + (b[1] - a[1]) * u]; };
  const way = (s) => { const p = at(Math.max(0, s - 1.6)), q = at(Math.min(total, s + 1.6)), l = Math.hypot(q[0] - p[0], q[1] - p[1]) || 1; return [(q[0] - p[0]) / l, (q[1] - p[1]) / l]; };
  return { total, at, way };
}
/// 筆の線 1 本。widths は [[場所 0…1, 太さ], …]。
/// rag: ふちのゆらぎ（太さに対する割合）、cut: 入りと終わりの、斜めの切れ方（太さの何倍か）、gap: 形を作る点の間
export function brush(d, widths, { rag = 0.07, cut = [0.5, 0.35], gap = 6, seed = 1, tip = 0.55 } = {}) {
  const { total, at, way } = track(d), width = curve(widths), n = Math.max(4, Math.round(total / gap)), left = [], right = [];
  const wl = wave(seed, 1.7), wr = wave(seed + 31, 1.3);
  for (let k = 0; k <= n; k++) {
    const t = k / n, w = Math.max(width(t) / 2, 0.12), near = Math.min(1, k / 1.5, (n - k) / 1.5);
    // 入りは左上から、終わりは右下へ、斜めにふれる
    const side = (e) => {
      const lean = k === 0 ? cut[0] * w * (e > 0 ? 1 : -1) * 0.5 : k === n ? cut[1] * w * (e > 0 ? 1 : -1) * 0.5 : 0, s = Math.min(total, Math.max(0, total * t)), [x, y] = at(s), [ux, uy] = way(s), q = w * (1 + rag * near * (e > 0 ? wl(k) : wr(k))) * e;
      return [x - uy * q + ux * lean, y + ux * q + uy * lean];
    };
    left.push(side(1)); right.push(side(-1));
    if ((k === 0 || k === n) && w > 0.4) { const s = total * t, [x, y] = at(s), [ux, uy] = way(s), e = k ? 1 : -1, p = [x + ux * w * tip * e, y + uy * w * tip * e]; if (k) left.push(p); else left.unshift(p); }
  }
  return ringOf([...left, ...right.reverse()]);
}
// 画の種類ごとの、力の入れ方と、入り・止めの形。[進む向きの位置, 横の位置] は、太さを 1 とした割合。横は、進む向きの左手がマイナス。
const KIND = {
  // 横: 左上から筆を入れ、右下へ押さえて止める
  yoko: { w: [[0, 0.9], [0.1, 0.82], [0.5, 0.56], [0.86, 0.8], [1, 0.9]], a: [[0.02, -0.5], [-0.32, -0.36], [-0.32, -0.36], [-0.02, 0.16], [0.2, 0.54], [0.2, 0.54]], z: [[-0.28, 0.5], [0.14, 0.34], [0.26, 0.04], [0.2, -0.06], [-0.14, -0.44], [-0.4, -0.6], [-0.4, -0.6]] },
  // 縦: 左上から入れ、下で止める
  tate: { w: [[0, 0.95], [0.09, 0.9], [0.5, 0.62], [0.88, 0.8], [1, 0.8]], a: [[0.28, -0.56], [0.28, -0.56], [0, -0.44], [-0.26, 0.06], [-0.2, 0.5], [-0.2, 0.5], [0.12, 0.54]], z: [[-0.12, 0.44], [0.2, 0.2], [0.24, -0.1], [0, -0.42]] },
  // 縦: 下でするどく抜く
  hari: { w: [[0, 0.95], [0.09, 0.9], [0.5, 0.66], [0.8, 0.6], [1, 0.04]], a: [[0.28, -0.56], [0.28, -0.56], [0, -0.44], [-0.26, 0.06], [-0.2, 0.5], [-0.2, 0.5], [0.12, 0.54]], z: [[0.3, 0]] },
  // 縦のはね。はねる所は、線の方に入れておく。
  hane: { w: [[0, 0.95], [0.08, 0.9], [0.45, 0.62], [0.78, 0.78], [0.86, 0.86], [0.9, 0.7], [1, 0.03]], a: [[0.28, -0.56], [0.28, -0.56], [0, -0.44], [-0.26, 0.06], [-0.2, 0.5], [-0.2, 0.5], [0.12, 0.54]], z: [[0.2, 0]] },
  // 左へはらう
  harai: { w: [[0, 0.95], [0.12, 0.86], [0.45, 0.7], [0.75, 0.42], [1, 0.03]], a: [[0.22, -0.54], [0.22, -0.54], [-0.08, -0.4], [-0.26, 0.06], [-0.14, 0.5], [-0.14, 0.5], [0.16, 0.52]], z: [[0.3, 0]] },
  // 右へはらう。細く入り、しだいに太く、最後は右へ抜く。
  sute: { w: [[0, 0.2], [0.16, 0.42], [0.5, 0.72], [0.8, 1.14], [0.86, 1.02], [1, 0.03]], a: [[-0.12, 0]], z: [[0.3, 0], [0.3, 0]] },
  // 点
  ten: { w: [[0, 0.12], [0.3, 0.62], [0.72, 1], [1, 0.72]], a: [[-0.2, 0]], z: [[0.16, 0.24], [0.2, -0.12]] },
  // 左へはらう点
  tenL: { w: [[0, 0.72], [0.3, 0.9], [0.65, 0.6], [1, 0.03]], a: [[0.04, -0.44], [0.04, -0.44], [-0.22, -0.1], [-0.16, 0.34], [-0.16, 0.34]], z: [[0.2, 0]] },
  // 折れ。turn の所で、もう一度押さえる。
  ore: { w: null, a: [[0.02, -0.5], [-0.3, -0.34], [-0.3, -0.34], [-0.02, 0.16], [0.2, 0.52], [0.2, 0.52]], z: [[-0.1, 0.42], [0.2, 0.16], [0.22, -0.12], [0, -0.42]] },
  // 細くつながる線
  ito: { w: [[0, 0.3], [0.5, 0.2], [1, 0.3]], a: [], z: [] },
};
/// 毛筆の画 1 つ。d は中心の線、W は太さ、kind は KIND の名前。turn は折れの場所（0…1）、ends は終わりの形（stop か hane）。
export function fude(d, W, kind = 'yoko', { rag = 0.035, seed = 1, gap = 9, turn = 0.5, end = 'stop', w = null, a = null, z = null } = {}) {
  const { total, at, way } = track(d), k0 = KIND[kind], n = Math.max(3, Math.round(total / gap));
  let widths = w ?? k0.w, tail = z ?? k0.z; const head = a ?? k0.a;
  if (kind === 'ore' && !w) { widths = [[0, 0.86], [turn * 0.2, 0.78], [turn * 0.6, 0.52], [turn * 0.9, 0.72], [turn, 1.02], [turn + (1 - turn) * 0.12, 0.92], [turn + (1 - turn) * 0.5, 0.66], ...(end === 'hane' ? [[turn + (1 - turn) * 0.8, 0.8], [turn + (1 - turn) * 0.88, 0.66], [1, 0.03]] : [[1, 0.8]])]; if (end === 'hane') tail = [[0.2, 0]]; }
  const width = curve(widths), wl = wave(seed, 1.7), wr = wave(seed + 31, 1.3), left = [], right = [];
  const from = Math.max(0, ...head.map((p) => p[0])) * W, to = total - Math.max(0, ...tail.map((p) => -p[0])) * W;
  for (let k = 0; k <= n; k++) {
    const s = (total * k) / n; if ((head.length && s < from + W * 0.12) || (tail.length && s > to - W * 0.12)) continue;
    const [x, y] = at(s), [ux, uy] = way(s), q = (width(s / total) * W) / 2, l = q * (1 + rag * wl(k)), r = q * (1 + rag * wr(k));
    left.push([x - uy * l, y + ux * l]); right.push([x + uy * r, y - ux * r]);
  }
  const put = (list, s) => { const [x, y] = at(s), [ux, uy] = way(s); return list.map(([p, q]) => [x + ux * p * W - uy * q * W, y + uy * p * W + ux * q * W]); };
  return ringOf([...left, ...put(tail, total), ...right.reverse(), ...put(head, 0)]);
}
/// かすれ。筆の毛が 1 本ずつ残した線を、まとめて 1 つの形にする。
/// wet: ここまでは切れ目なし（0…1）、end: 描き終わり、hold: 毛が残る割合の下限
export function dry(d, widths, { n = 16, seed = 5, wet = 0.4, end = 1, hold = 0.15, from = 0, fine = 1, power = 1.4, gap = 13 } = {}) {
  const { total, at, way } = track(d), width = curve(widths), r = dice(seed), out = [];
  for (let k = 0; k < n; k++) {
    const u = ((k + 0.5) / n) * 2 - 1 + (r() - 0.5) * (1.2 / n), hair = (0.55 + r() * 0.9) * fine, strength = r(), wob = wave(seed * 13 + k, 3);
    let t = from + r() * 0.015;
    while (t < end) {
      const thirst = Math.max(0, (t - wet) / (1 - wet)) ** power, long = (0.05 + r() * 0.16) * (1.25 - thirst) * (0.6 + strength), stop = Math.min(end - r() * 0.05 * (1 + thirst), t + (thirst < 0.02 ? Math.max(long, wet - t + r() * 0.1) : long));
      if (stop - t > 0.006 && r() < 1 - thirst * (1 - hold)) {
        const m = Math.max(2, Math.round(((stop - t) * total) / gap)), a = [], b = [];
        for (let i = 0; i <= m; i++) {
          const q = t + ((stop - t) * i) / m, s = q * total, [x, y] = at(s), [ux, uy] = way(s), w = width(q), off = (u * w) / 2 + wob(i) * w * 0.012, half = Math.max(0.16, (w / n) * hair * 0.62 * Math.sin(Math.PI * (0.1 + 0.8 * (i / m)))) * (i === 0 || i === m ? 0.35 : 1);
          a.push([x - uy * (off + half), y + ux * (off + half)]); b.push([x - uy * (off - half), y + ux * (off - half)]);
        }
        out.push(ringOf([...a, ...b.reverse()]));
      }
      t = stop + (thirst < 0.02 ? 0.004 : 0.008 + r() * 0.075 * (0.3 + thirst));
    }
  }
  return out.join('');
}
/// 墨のしみや、にじみ。でこぼこの丸。
export function blot(x, y, a, b = a, { seed = 3, rag = 0.16, n = 18 } = {}) {
  const w1 = wave(seed, 1.1), w2 = wave(seed + 9, 0.6);
  return ringOf(Array.from({ length: n }, (_, k) => { const q = (k / n) * Math.PI * 2, s = 1 + rag * (w1(k) * 0.7 + w2(k) * 0.45); return [x + Math.cos(q) * a * s, y + Math.sin(q) * b * s]; }));
}
/// 散ったしずく
export function drops(list, seed = 2) { return list.map(([x, y, r], i) => blot(x, y, r, r * 0.92, { seed: seed + i * 7, rag: 0.12, n: 9 })).join(''); }
/// 手で彫った判の、欠けのある四角。r は角の丸み。
export function stone(x, y, w, h, { seed = 4, r = 0.09, nick = 0.02 } = {}) {
  const v = wave(seed, 1), ring = [], step = Math.min(w, h) / 7, k = Math.min(w, h), q = k * r; let c = 0;
  const go = (x0, y0, x1, y1, nx, ny) => { const l = Math.hypot(x1 - x0, y1 - y0), m = Math.round(l / step); for (let i = 0; i <= m; i++) { const t = i / m, e = v(c++) * k * nick; ring.push([x0 + (x1 - x0) * t + nx * e, y0 + (y1 - y0) * t + ny * e]); } };
  go(x + q, y, x + w - q, y, 0, 1); go(x + w, y + q, x + w, y + h - q, 1, 0); go(x + w - q, y + h, x + q, y + h, 0, 1); go(x, y + h - q, x, y + q, 1, 0);
  return ringOf(ring);
}
/// 山なみ。left から right まで、下は base まで。peaks は [横, 高さ, 広がり] の並び。
export function ridge(left, right, base, peaks, { seed = 6, rough = 3, step = 9 } = {}) {
  const n = Math.round((right - left) / step), a = wave(seed, 1.2), b = wave(seed + 5, 0.45), top = [];
  for (let k = 0; k <= n; k++) { const x = left + ((right - left) * k) / n; let h = 0; for (const [px, ph, pw, sharp = 1.5] of peaks) { const u = Math.abs(x - px) / pw; h = Math.max(h, ph * Math.max(0, 1 - u ** (1 / sharp) * 0.92)); h += 0; } top.push([x, base - h + (a(k) * 0.65 + b(k) * 0.5) * rough]); }
  return { top, d: `M${f1(left)} ${f1(base)}L` + top.map(([x, y]) => `${f1(x)} ${f1(y)}`).join('L') + `L${f1(right)} ${f1(base)}Z`, line: 'M' + top.map(([x, y]) => `${f1(x)} ${f1(y)}`).join('L') };
}
/// 線を描く動き。中心の線を太くなぞって、形を少しずつ見せる。
export const reveal = (d, node, { at = 0, du = 0.3, w = 60, e = 'io' } = {}) => ({ c: Array.isArray(node) ? node : [node], mask: { d, st: 'ink', w, cap: 'b', a: { d1: { b: at, d: du, v: [0, 1], e } } } });
export { f1, f2 };
/// 太い筆で、一気に引いた帯。左は筆を入れた角、右は毛が分かれて、かすれる。
export function swath(w, h, { seed = 2, tail = 0.5, n = 8 } = {}) {
  const r = dice(seed), a = wave(seed, 2.2), b = wave(seed + 7, 2.6), top = h * 0.09, low = h * 0.91, ring = [], step = Math.max(9, h * 0.24), from = h * 0.3, to = w - h * (tail + 0.12);
  ring.push([h * 0.06, h * 0.33], [h * 0.1, h * 0.26], [h * 0.2, h * 0.1]);
  for (let x = from; x < to; x += step) ring.push([x, top + a(x / step) * h * 0.022 + Math.sin(((x - from) / (to - from)) * Math.PI) * h * 0.02]);
  for (let k = 0; k < n; k++) { const y0 = top + ((low - top) * k) / n, y1 = top + ((low - top) * (k + 1)) / n, long = (0.25 + 0.75 * r()) * tail * h * (0.62 + 0.38 * Math.sin(((k + 0.5) / n) * Math.PI)); const tip = w - h * 0.06 - tail * h + long, y = (y0 + y1) / 2; ring.push([tip - h * 0.12, y0 + (y1 - y0) * 0.16], [tip, y - (y1 - y0) * 0.12], [tip, y + (y1 - y0) * 0.12], [tip - h * 0.12, y1 - (y1 - y0) * 0.16]); if (k < n - 1) { const notch = w - h * (0.06 + tail) - r() * h * 0.34; ring.push([notch + 3, y1 - 0.5], [notch, y1], [notch + 3, y1 + 0.5]); } }
  for (let x = to; x > from; x -= step) ring.push([x, low + b(x / step) * h * 0.022 - Math.sin(((x - from) / (to - from)) * Math.PI) * h * 0.015]);
  ring.push([h * 0.24, h * 0.93], [h * 0.12, h * 0.8], [h * 0.03, h * 0.56]);
  return ringOf(ring);
}
/// 石の判の、紙に押した形。ふちはまっすぐで、所々が欠け、角が 1 つか 2 つ、つぶれている。
export function print(x, y, w, h, { seed = 4, r = null, chips = 7 } = {}) {
  const q = dice(seed), k = Math.min(w, h), rad = r ?? Math.max(2, k * 0.045), ring = [], step = Math.max(2.2, k / 26), long = 2 * (w + h), bites = Array.from({ length: chips }, () => [q() * long, 0.6 + q() * k * 0.022, 1.5 + q() * k * 0.035]), crush = [0, 1, 2, 3].map(() => (q() < 0.42 ? 1.5 + q() * 1.3 : 0.75 + q() * 0.5)); let s = 0;
  const bite = (at) => { let v = 0; for (const [p, deep, wide] of bites) { const u = Math.abs(at - p) / wide; if (u < 1) v = Math.max(v, deep * (1 - u * u)); } return v; };
  const side = (x0, y0, x1, y1, nx, ny, c0, c1) => { const l = Math.hypot(x1 - x0, y1 - y0), ux = (x1 - x0) / l, uy = (y1 - y0) / l, a = rad * c0, b = l - rad * c1; ring.push([x0 + (ux + nx) * a * 0.3, y0 + (uy + ny) * a * 0.3]); for (let t = a; t < b; t += step) { const e = bite(s + t) + (q() - 0.35) * k * 0.0055; ring.push([x0 + ux * t + nx * e, y0 + uy * t + ny * e]); } ring.push([x0 + ux * b, y0 + uy * b]); s += l; };
  side(x, y, x + w, y, 0, 1, crush[0], crush[1]); side(x + w, y, x + w, y + h, -1, 0, crush[1], crush[2]); side(x + w, y + h, x, y + h, 0, -1, crush[2], crush[3]); side(x, y + h, x, y, 1, 0, crush[3], crush[0]);
  return ringOf(ring);
}
