// 手で引いたような四角や丸。同じ番号なら、いつも同じ形になる。アプリの ChalkShapes.swift と同じ計算。
export function dice(seed) { let s = (seed * 7919 + 104729) % 2147483647; return () => { s = (s * 16807) % 2147483647; return s / 2147483647; }; }
/// 四角。1 辺ずつ、角を少し行きすぎて引く。
export function roughBox(w, h, seed, over = 3) {
  const r = dice(seed), j = (k) => (r() * 2 - 1) * k, f = (v) => v.toFixed(1);
  const side = (x0, y0, x1, y1) => { const dx = x1 - x0, dy = y1 - y0, l = Math.hypot(dx, dy) || 1, ux = dx / l, uy = dy / l; const a = over * (0.4 + r() * 0.8), b = over * (0.4 + r() * 0.8), bow = j(Math.min(2.2, l * 0.012)); const m = 0.35 + r() * 0.3;
    return `M${f(x0 - ux * a + j(0.9))} ${f(y0 - uy * a + j(0.9))}Q${f(x0 + dx * m - uy * bow)} ${f(y0 + dy * m + ux * bow)} ${f(x1 + ux * b + j(0.9))} ${f(y1 + uy * b + j(0.9))}`; };
  return [side(0, 0, w, 0), side(w, 0, w, h), side(0, 0, 0, h), side(0, h, w, h)];
}
/// 丸で囲む線。1 周と少し。
export function roughLoop(w, h, seed) {
  const r = dice(seed), f = (v) => v.toFixed(1), cx = w / 2, cy = h / 2, n = 9, a0 = -2.2 + r() * 0.4; const pts = [];
  for (let i = 0; i <= n + 1; i++) { const a = a0 + (i / n) * Math.PI * 2, k = 1 + (r() - 0.5) * 0.05 + (i - n / 2) * 0.006; pts.push([cx + Math.cos(a) * cx * k, cy + Math.sin(a) * cy * k]); }
  let d = `M${f(pts[0][0])} ${f(pts[0][1])}`;
  for (let i = 0; i < pts.length - 1; i++) { const p0 = pts[i - 1] ?? pts[i], p1 = pts[i], p2 = pts[i + 1], p3 = pts[i + 2] ?? p2; d += `C${f(p1[0] + (p2[0] - p0[0]) / 6)} ${f(p1[1] + (p2[1] - p0[1]) / 6)} ${f(p2[0] - (p3[0] - p1[0]) / 6)} ${f(p2[1] - (p3[1] - p1[1]) / 6)} ${f(p2[0])} ${f(p2[1])}`; }
  return d;
}
