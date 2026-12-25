// ペンや筆の線。中心の線と、太さの変わり方から、塗る形を作る。
/// 線を点の列にする。[x, y, 初めからの長さ]
export function points(d, step = 1) {
  const list = []; let cx = 0, cy = 0, total = 0, i = 0, cmd = '';
  const words = d.match(/[A-Za-z]|-?\d*\.?\d+/g), num = () => +words[i++];
  const add = (x, y) => { if (list.length) total += Math.hypot(x - cx, y - cy); list.push([x, y, total]); cx = x; cy = y; };
  const curve = (f, size) => { const n = Math.max(2, Math.ceil(size / step)); for (let k = 1; k <= n; k++) { const [x, y] = f(k / n); add(x, y); } };
  while (i < words.length) {
    if (/[A-Za-z]/.test(words[i])) cmd = words[i++];
    const x0 = cx, y0 = cy, low = cmd > 'Z', big = cmd.toUpperCase(), across = () => num() + (low ? x0 : 0), down = () => num() + (low ? y0 : 0);
    if (big === 'M') { add(across(), down()); cmd = low ? 'l' : 'L'; }
    else if (big === 'L') { const x = across(), y = down(); curve((t) => [x0 + (x - x0) * t, y0 + (y - y0) * t], Math.hypot(x - x0, y - y0)); }
    else if (big === 'H') { const x = across(); curve((t) => [x0 + (x - x0) * t, y0], Math.abs(x - x0)); }
    else if (big === 'V') { const y = down(); curve((t) => [x0, y0 + (y - y0) * t], Math.abs(y - y0)); }
    else if (big === 'Q') { const ax = across(), ay = down(), x = across(), y = down(); curve((t) => { const u = 1 - t; return [u * u * x0 + 2 * u * t * ax + t * t * x, u * u * y0 + 2 * u * t * ay + t * t * y]; }, Math.hypot(ax - x0, ay - y0) + Math.hypot(x - ax, y - ay)); }
    else if (big === 'C') { const ax = across(), ay = down(), bx = across(), by = down(), x = across(), y = down(); curve((t) => { const u = 1 - t; return [u * u * u * x0 + 3 * u * u * t * ax + 3 * u * t * t * bx + t * t * t * x, u * u * u * y0 + 3 * u * u * t * ay + 3 * u * t * t * by + t * t * t * y]; }, Math.hypot(ax - x0, ay - y0) + Math.hypot(bx - ax, by - ay) + Math.hypot(x - bx, y - by)); }
    else throw new Error('読めない線: ' + cmd);
  }
  return list;
}
const f1 = (v) => +v.toFixed(1);
/// 塗る形にする。widths は [[場所 0…1, 太さ], …]。gap は、形を作る点の間。
export function nib(d, widths, { gap = 7, round = true } = {}) {
  const list = points(d, 0.8), total = list[list.length - 1][2] || 1;
  const width = (t) => { let k = 0; while (k < widths.length - 2 && t > widths[k + 1][0]) k++; const [a, p] = widths[k], [b, q] = widths[k + 1]; const u = Math.min(1, Math.max(0, (t - a) / (b - a || 1))); return p + (q - p) * (u * u * (3 - 2 * u)); };
  const at = (s) => { let k = 0; while (k < list.length - 2 && list[k + 1][2] < s) k++; const a = list[k], b = list[k + 1], u = (s - a[2]) / (b[2] - a[2] || 1); return [a[0] + (b[0] - a[0]) * u, a[1] + (b[1] - a[1]) * u]; };
  const n = Math.max(3, Math.round(total / gap)), left = [], right = [];
  for (let k = 0; k <= n; k++) {
    const s = (total * k) / n, p = at(s), q0 = at(Math.max(0, s - 1.2)), q1 = at(Math.min(total, s + 1.2)), l = Math.hypot(q1[0] - q0[0], q1[1] - q0[1]) || 1;
    const nx = -(q1[1] - q0[1]) / l, ny = (q1[0] - q0[0]) / l, w = width(k / n) / 2;
    left.push([p[0] + nx * w, p[1] + ny * w]); right.push([p[0] - nx * w, p[1] - ny * w]);
    if (round && (k === 0 || k === n) && w > 0.4) { const e = k ? 1 : -1, tip = [p[0] + ny * w * e * 0.9, p[1] - nx * w * e * 0.9]; if (k) left.push(tip); else left.unshift(tip); }
  }
  const ring = [...left, ...right.reverse()], mid = (a, b) => [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2], start = mid(ring[ring.length - 1], ring[0]);
  return `M${f1(start[0])} ${f1(start[1])}` + ring.map((p, k) => { const m = mid(p, ring[(k + 1) % ring.length]); return `Q${f1(p[0])} ${f1(p[1])} ${f1(m[0])} ${f1(m[1])}`; }).join('') + 'Z';
}
