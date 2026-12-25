// 手で引いたような四角や丸。同じ番号なら、いつも同じ形になる。アプリの ChalkShapes.swift と同じ計算。
export function dice(seed) { let s = (seed * 7919 + 104729) % 2147483647; return () => { s = (s * 16807) % 2147483647; return s / 2147483647; }; }
/// 四角。1 辺ずつ、角を少し行きすぎて引く。
export function roughBox(w, h, seed, over = 3) {
  const r = dice(seed), j = (k) => (r() * 2 - 1) * k, f = (v) => v.toFixed(1);
  const side = (x0, y0, x1, y1) => { const dx = x1 - x0, dy = y1 - y0, l = Math.hypot(dx, dy) || 1, ux = dx / l, uy = dy / l; const a = over * (0.4 + r() * 0.8), b = over * (0.4 + r() * 0.8), bow = j(Math.min(2.2, l * 0.012)); const m = 0.35 + r() * 0.3;
    return `M${f(x0 - ux * a + j(0.9))} ${f(y0 - uy * a + j(0.9))}Q${f(x0 + dx * m - uy * bow)} ${f(y0 + dy * m + ux * bow)} ${f(x1 + ux * b + j(0.9))} ${f(y1 + uy * b + j(0.9))}`; };
  return [side(0, 0, w, 0), side(w, 0, w, h), side(0, 0, 0, h), side(0, h, w, h)];
}
/// 丸で囲む線。1 周と少し。横に長い時は、角の丸い四角に近づける。
export function roughLoop(w, h, seed) {
  const r = dice(seed), f = (v) => v.toFixed(1), cx = w / 2, cy = h / 2, n = 16, a0 = -2.45 + r() * 0.25, p = 2 / Math.min(2 + Math.max(w / h, h / w) * 0.42, 5.5); const pts = [];
  const bend = (v) => Math.sign(v) * Math.abs(v) ** p;
  for (let i = 0; i <= n + 1; i++) { const a = a0 + (i / n) * Math.PI * 2, drift = (i - n / 2) * 0.16; pts.push([cx + bend(Math.cos(a)) * (cx + drift) + (r() - 0.5) * 2.2, cy + bend(Math.sin(a)) * (cy + drift) + (r() - 0.5) * 2.2]); }
  let d = `M${f(pts[0][0])} ${f(pts[0][1])}`;
  for (let i = 0; i < pts.length - 1; i++) { const p0 = pts[i - 1] ?? pts[i], p1 = pts[i], p2 = pts[i + 1], p3 = pts[i + 2] ?? p2, k = Math.min(1, Math.hypot(p2[0] - p1[0], p2[1] - p1[1]) / Math.max(Math.hypot(p2[0] - p0[0], p2[1] - p0[1]), Math.hypot(p3[0] - p1[0], p3[1] - p1[1]), 1)) / 2.6; d += `C${f(p1[0] + (p2[0] - p0[0]) * k)} ${f(p1[1] + (p2[1] - p0[1]) * k)} ${f(p2[0] - (p3[0] - p1[0]) * k)} ${f(p2[1] - (p3[1] - p1[1]) * k)} ${f(p2[0])} ${f(p2[1])}`; }
  return d;
}
/// まっすぐな線。少しだけたわむ。
export function roughLine(x0, y0, x1, y1, seed) {
  const r = dice(seed), j = (k) => (r() * 2 - 1) * k, f = (v) => v.toFixed(1), l = Math.hypot(x1 - x0, y1 - y0) || 1, nx = -(y1 - y0) / l, ny = (x1 - x0) / l, b = Math.min(2.4, l * 0.006), p = 0.3 + r() * 0.15, k1 = j(b), k2 = j(b);
  return `M${f(x0 + j(0.8))} ${f(y0 + j(0.8))}C${f(x0 + (x1 - x0) * p + nx * k1)} ${f(y0 + (y1 - y0) * p + ny * k1)} ${f(x0 + (x1 - x0) * (1 - p) + nx * k2)} ${f(y0 + (y1 - y0) * (1 - p) + ny * k2)} ${f(x1 + j(0.8))} ${f(y1 + j(0.8))}`;
}
