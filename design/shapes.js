// 形を作る、小さな道具。どのデザインからも使う。
const f = (v) => +v.toFixed(2);
/// 丸。a と b は、横と縦の半径。
export const disc = (x, y, a, b = a, k = 0.5523) => `M${f(x)} ${f(y - b)}C${f(x + a * k)} ${f(y - b)} ${f(x + a)} ${f(y - b * k)} ${f(x + a)} ${f(y)}C${f(x + a)} ${f(y + b * k)} ${f(x + a * k)} ${f(y + b)} ${f(x)} ${f(y + b)}C${f(x - a * k)} ${f(y + b)} ${f(x - a)} ${f(y + b * k)} ${f(x - a)} ${f(y)}C${f(x - a)} ${f(y - b * k)} ${f(x - a * k)} ${f(y - b)} ${f(x)} ${f(y - b)}Z`;
/// 角の丸い四角。r は 1 つか、左上・右上・右下・左下の 4 つ。
export function box(x, y, w, h, r = 0) {
  const [a, b, c, d] = Array.isArray(r) ? r : [r, r, r, r], q = 0.4477, X = x + w, Y = y + h;
  return `M${f(x + a)} ${f(y)}H${f(X - b)}` + (b ? `C${f(X - b * q)} ${f(y)} ${f(X)} ${f(y + b * q)} ${f(X)} ${f(y + b)}` : '') + `V${f(Y - c)}` + (c ? `C${f(X)} ${f(Y - c * q)} ${f(X - c * q)} ${f(Y)} ${f(X - c)} ${f(Y)}` : '')
    + `H${f(x + d)}` + (d ? `C${f(x + d * q)} ${f(Y)} ${f(x)} ${f(Y - d * q)} ${f(x)} ${f(Y - d)}` : '') + `V${f(y + a)}` + (a ? `C${f(x)} ${f(y + a * q)} ${f(x + a * q)} ${f(y)} ${f(x + a)} ${f(y)}` : '') + 'Z';
}
/// 点をつないだ形
export const poly = (...p) => 'M' + p.map(([x, y]) => `${f(x)} ${f(y)}`).join('L') + 'Z';
/// 点をつないだ線
export const line = (...p) => 'M' + p.map(([x, y]) => `${f(x)} ${f(y)}`).join('L');
/// 丸い弧の線。角度は度で、右が 0、下が 90。
export function arc(x, y, r, from, to, b = r) {
  const n = Math.max(1, Math.ceil(Math.abs(to - from) / 45)), step = ((to - from) / n) * (Math.PI / 180), k = (4 / 3) * Math.tan(step / 4), at = (a) => [x + r * Math.cos(a), y + b * Math.sin(a)], way = (a) => [-r * Math.sin(a), b * Math.cos(a)];
  let a = (from * Math.PI) / 180, [px, py] = at(a), d = `M${f(px)} ${f(py)}`;
  for (let i = 0; i < n; i++) { const [tx, ty] = way(a), e = a + step, [qx, qy] = at(e), [ux, uy] = way(e); d += `C${f(px + tx * k)} ${f(py + ty * k)} ${f(qx - ux * k)} ${f(qy - uy * k)} ${f(qx)} ${f(qy)}`; a = e; px = qx; py = qy; }
  return d;
}
/// 直線のぼかし。[x0, y0, x1, y1] と、色か [場所, 色] の並び。
export const lin = (x0, y0, x1, y1, ...stops) => ({ lin: [x0, y0, x1, y1], stops: stops.map((s, i) => (Array.isArray(s) ? s : [i / (stops.length - 1), s])) });
/// 丸いぼかし
export const rad = (x, y, r, ...stops) => ({ rad: [x, y, r], stops: stops.map((s, i) => (Array.isArray(s) ? s : [i / (stops.length - 1), s])) });
/// まとまり
export const g = (c, o = {}) => ({ c, ...o });
/// 塗り
export const F = (d, f, o = {}) => ({ d, f, ...o });
/// 線
export const L = (d, w, st = 'ink', o = {}) => ({ d, st, w, ...o });
/// やわらかい影。少しずつ広げた形を、薄く重ねる。
export const soft = (d, { size = 26, k = 0.2, y = 6, n = 7, color = 'shade' } = {}) => g(Array.from({ length: n }, (_, i) => ({ d, f: `${color}/${+(k / n).toFixed(3)}`, st: `${color}/${+(k / n).toFixed(3)}`, w: +((size * (n - i)) / n).toFixed(1) })), { y });
/// 折れ線を太らせた形。角はとがらせる。穴（eo）にも使える。
export function thick(points, w, { closed = false } = {}) {
  const h = w / 2, n = points.length, dir = (a, b) => { const x = b[0] - a[0], y = b[1] - a[1], l = Math.hypot(x, y) || 1; return [x / l, y / l]; };
  const side = (k) => points.map((p, i) => {
    const a = closed ? dir(points[(i + n - 1) % n], p) : i ? dir(points[i - 1], p) : dir(p, points[1]), b = closed ? dir(p, points[(i + 1) % n]) : i < n - 1 ? dir(p, points[i + 1]) : a;
    const nx = -(a[1] + b[1]), ny = a[0] + b[0], l = Math.hypot(nx, ny) || 1, ux = nx / l, uy = ny / l, m = h / Math.max(ux * -a[1] + uy * a[0], 0.3);
    return [p[0] + ux * m * k, p[1] + uy * m * k];
  });
  return closed ? poly(...side(1)) + poly(...side(-1).reverse()) : poly(...side(1), ...side(-1).reverse());
}
/// 形を回す・裏返す・動かす。変え方は [a, b, c, d, e, f]（x' = ax + cy + e, y' = bx + dy + f）。
export function warp(d, [a, b, c, e, tx, ty]) {
  let x = 0, y = 0;
  return d.replace(/([MLHVCQZ])([^MLHVCQZ]*)/g, (_, k, rest) => {
    if (k === 'Z') return 'Z';
    const v = (rest.match(/-?(?:\d*\.\d+|\d+\.?)/g) ?? []).map(Number), out = [], at = (p, q) => out.push(`${f(a * p + c * q + tx)} ${f(b * p + e * q + ty)}`);
    if (k === 'H') { for (const p of v) { x = p; at(x, y); } return 'L' + out.join('L'); }
    if (k === 'V') { for (const q of v) { y = q; at(x, y); } return 'L' + out.join('L'); }
    for (let i = 0; i < v.length; i += 2) at(v[i], v[i + 1]);
    [x, y] = v.slice(-2);
    return k + out.join(' ');
  });
}
export const spin = (d, deg, cx = 24, cy = 24) => { const t = (deg * Math.PI) / 180, c = Math.cos(t), s = Math.sin(t); return warp(d, [c, s, -s, c, cx - c * cx + s * cy, cy - s * cx - c * cy]); };
export const flip = (d, cx = 24) => warp(d, [-1, 0, 0, 1, 2 * cx, 0]);
export const shift = (d, dx, dy, k = 1) => warp(d, [k, 0, 0, k, dx, dy]);
