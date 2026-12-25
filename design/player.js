// 手で描いた絵と動きのデータを、ブラウザで動かす。アプリの Swift の側（CALayer）と、同じ決まりで計算する。
// 絵の部品（node）
//   まとまり: { c:[...], x,y, px,py, r, s|sx,sy, o, clip:"path", mask:node, a:{...}, bind:{...} }
//   形:       { d:"path", f:色, st:色, w, cap, join, dash, d0,d1（線を引く範囲）, eo, a, bind }
//   色の代わりに 'cut' と書くと、下に塗った形を切り抜く（動かない絵だけ）
//   字:       { t:"文字", font:"名前", size, f:色, al:"l|c|r" }
// 動き a は、名前ごとに { b:始まり, d:長さ, t:[時刻 0…1], v:[値], e:[変わり方], n:回数（0 は、ずっと）, alt:行って戻る }
export const EASE = {
  lin: [0, 0, 1, 1], in: [0.42, 0, 1, 1], out: [0, 0, 0.58, 1], io: [0.42, 0, 0.58, 1],
  soft: [0.25, 0.1, 0.25, 1], quint: [0.22, 1, 0.36, 1], expo: [0.16, 1, 0.3, 1], back: [0.34, 1.56, 0.64, 1],
  anti: [0.36, 0, 0.66, -0.56], sine: [0.37, 0, 0.63, 1], heavy: [0.7, 0, 0.84, 0], hold: 'hold',
};
export function bezier(e, x) {
  if (e === 'hold') return 0;
  const [x1, y1, x2, y2] = Array.isArray(e) ? e : EASE[e] ?? EASE.lin;
  if (x <= 0) return 0; if (x >= 1) return 1;
  const cx = 3 * x1, bx = 3 * (x2 - x1) - cx, ax = 1 - cx - bx;
  const cy = 3 * y1, by = 3 * (y2 - y1) - cy, ay = 1 - cy - by;
  let u = x;
  for (let i = 0; i < 8; i++) { const f = ((ax * u + bx) * u + cx) * u - x; const g = (3 * ax * u + 2 * bx) * u + cx; if (Math.abs(f) < 1e-6 || Math.abs(g) < 1e-7) break; u -= f / g; }
  if (u < 0 || u > 1 || Number.isNaN(u)) { let lo = 0, hi = 1; for (let i = 0; i < 40; i++) { u = (lo + hi) / 2; if (((ax * u + bx) * u + cx) * u < x) lo = u; else hi = u; } }
  return ((ay * u + by) * u + cy) * u;
}
const NUM = /-?(?:\d*\.\d+|\d+\.?)(?:e[-+]?\d+)?/gi;
const mixPath = (a, b, k) => { const nb = b.match(NUM).map(Number); let i = 0; return a.replace(NUM, (m) => { const v = +m + (nb[i++] - +m) * k; return v.toFixed(2); }).replace(/(\d)(-)/g, '$1 $2'); };
const parseHex = (h) => { h = h.slice(1); if (h.length === 3) h = [...h].map((c) => c + c).join(''); const n = [0, 2, 4, 6].map((i) => (h.length > i ? parseInt(h.slice(i, i + 2), 16) : 255)); return n; };
const mixHex = (a, b, k) => { const p = parseHex(a), q = parseHex(b); return '#' + p.map((v, i) => Math.round(v + (q[i] - v) * k).toString(16).padStart(2, '0')).join(''); };
function mix(a, b, k) {
  if (typeof a === 'number') return a + (b - a) * k;
  if (Array.isArray(a)) return a.map((v, i) => mix(v, b[i], k));
  if (typeof a === 'string' && a[0] === '#') return mixHex(a, b, k);
  return mixPath(a, b, k);
}
export function valueAt(a, time, color = (v) => v) {
  const v = a.v.map((x) => (typeof x === 'string' && !/^[Mm]/.test(x) ? color(x) : x));
  const local = time - (a.b ?? 0);
  if (local <= 0) return v[0];
  const n = a.n ?? 1;
  let c = local / a.d;
  if (n && c >= (a.alt ? 2 * n : n)) return a.alt ? v[0] : v[v.length - 1];
  const k = Math.floor(c); let f = c - k;
  if (a.alt && k % 2) f = 1 - f;
  const ts = a.t ?? v.map((_, i) => i / (v.length - 1));
  let i = 0; while (i < ts.length - 2 && f >= ts[i + 1]) i++;
  if (f <= ts[0]) return v[0];
  if (f >= ts[ts.length - 1]) return v[v.length - 1];
  const span = ts[i + 1] - ts[i] || 1e-9;
  const e = Array.isArray(a.e) && typeof a.e[0] !== 'number' ? a.e[i] ?? 'lin' : a.e ?? 'lin';
  return mix(v[i], v[i + 1], bezier(e, (f - ts[i]) / span));
}
const paths = new Map();
const path2d = (d) => { let p = paths.get(d); if (!p) { p = new Path2D(d); if (paths.size > 6000) paths.clear(); paths.set(d, p); } return p; };
const lengths = new Map();
const probe = typeof document !== 'undefined' ? document.createElementNS('http://www.w3.org/2000/svg', 'path') : null;
const lengthOf = (d) => { let l = lengths.get(d); if (l === undefined) { probe.setAttribute('d', d); l = probe.getTotalLength(); if (lengths.size > 6000) lengths.clear(); lengths.set(d, l); } return l; };
const pool = [];
export class Player {
  constructor(scene, palette, tiles = {}, fonts = {}) { this.scene = scene; this.palette = palette; this.tiles = tiles; this.fonts = fonts; }
  color(v) { if (v == null) return null; if (typeof v === 'string' && v[0] !== '#') { const [name, alpha] = v.split('/'); const h = this.palette[name]; if (!h) throw new Error('色がない: ' + v); if (alpha) { const p = parseHex(h); p[3] = Math.round(p[3] * +alpha); return '#' + p.map((x) => x.toString(16).padStart(2, '0')).join(''); } return h; } return v; }
  paint(ctx, v) {
    if (v == null) return null;
    if (typeof v === 'string') return this.color(v);
    let g;
    if (v.lin) { g = ctx.createLinearGradient(...v.lin); }
    if (v.rad) { const [x, y, r, r0] = v.rad; g = ctx.createRadialGradient(x, y, r0 ?? 0, x, y, r); }
    if (g) { for (const [at, c] of v.stops) g.addColorStop(at, this.color(c)); return g; }
    if (v.tile) { const image = this.tiles[v.tile + ':' + v.tint] ?? this.tint(v.tile, this.color(v.tint)); const p = ctx.createPattern(image, 'repeat'); const s = v.k ?? 0.5; p.setTransform(new DOMMatrix([s, 0, 0, s, v.x ?? 0, v.y ?? 0])); return p; }
    throw new Error('塗り方が分からない: ' + JSON.stringify(v));
  }
  tint(name, color) { const src = this.tiles[name]; if (!src) throw new Error('模様がない: ' + name); const c = document.createElement('canvas'); c.width = src.width; c.height = src.height; const x = c.getContext('2d'); x.drawImage(src, 0, 0); x.globalCompositeOperation = 'source-in'; x.fillStyle = color; x.fillRect(0, 0, c.width, c.height); this.tiles[name + ':' + color] = c; return c; }
  value(node, key, base, time, inputs) {
    const b = node.bind?.[key];
    if (b) { const [name, from, to] = b; const k = Math.max(0, Math.min(1, inputs[name] ?? 0)); return typeof from === 'number' ? from + (to - from) * k : mix(from, to, k); }
    const a = node.a?.[key];
    return a ? valueAt(a, time, (v) => this.color(v)) : base;
  }
  draw(ctx, time, inputs = {}) { for (const n of this.scene.nodes) this.node(ctx, n, time, inputs); }
  node(ctx, n, time, inputs) {
    const V = (k, base) => this.value(n, k, base, time, inputs);
    const o = V('o', n.o ?? 1);
    if (o <= 0.001) return;
    const x = V('x', n.x ?? 0), y = V('y', n.y ?? 0), r = V('r', n.r ?? 0);
    const s = V('s', n.s ?? 1), sx = V('sx', n.sx ?? 1) * s, sy = V('sy', n.sy ?? 1) * s;
    const px = n.px ?? 0, py = n.py ?? 0;
    ctx.save();
    if (x || y || r || sx !== 1 || sy !== 1) { ctx.translate(x + px, y + py); if (r) ctx.rotate((r * Math.PI) / 180); if (sx !== 1 || sy !== 1) ctx.scale(sx || 1e-5, sy || 1e-5); ctx.translate(-px, -py); }
    const layered = n.mask || (o < 0.999 && ((n.c?.length ?? 0) > 1 || (n.f && n.st)));
    if (layered) {
      const w = ctx.canvas.width, h = ctx.canvas.height;
      const c = pool.pop() ?? document.createElement('canvas'); c.width = w; c.height = h;
      const q = c.getContext('2d'); q.setTransform(ctx.getTransform());
      this.body(q, n, time, inputs, V);
      if (n.mask) {
        const m = pool.pop() ?? document.createElement('canvas'); m.width = w; m.height = h;
        const mq = m.getContext('2d'); mq.setTransform(ctx.getTransform()); this.node(mq, n.mask, time, inputs);
        q.save(); q.setTransform(1, 0, 0, 1, 0, 0); q.globalCompositeOperation = 'destination-in'; q.drawImage(m, 0, 0); q.restore(); pool.push(m);
      }
      ctx.setTransform(1, 0, 0, 1, 0, 0); ctx.globalAlpha *= o; if (n.blend) ctx.globalCompositeOperation = n.blend; ctx.drawImage(c, 0, 0); pool.push(c);
    } else { ctx.globalAlpha *= o; if (n.blend) ctx.globalCompositeOperation = n.blend; this.body(ctx, n, time, inputs, V); }
    ctx.restore();
  }
  body(ctx, n, time, inputs, V) {
    if (n.clip) ctx.clip(path2d(n.clip), n.eo ? 'evenodd' : 'nonzero');
    if (n.d) {
      const d = V('d', n.d), p = path2d(d);
      const fill = V('f', n.f), stroke = V('st', n.st);
      if (fill === 'cut') { ctx.save(); ctx.globalCompositeOperation = 'destination-out'; ctx.fillStyle = '#000'; ctx.fill(p, n.eo ? 'evenodd' : 'nonzero'); ctx.restore(); }
      else if (fill) { ctx.fillStyle = this.paint(ctx, fill); ctx.fill(p, n.eo ? 'evenodd' : 'nonzero'); }
      if (stroke) {
        const d0 = V('d0', n.d0 ?? 0), d1 = V('d1', n.d1 ?? 1);
        if (d1 > d0) {
          const mode = ctx.globalCompositeOperation; if (stroke === 'cut') ctx.globalCompositeOperation = 'destination-out';
          ctx.strokeStyle = stroke === 'cut' ? '#000' : this.paint(ctx, stroke); ctx.lineWidth = V('w', n.w ?? 1);
          ctx.lineCap = n.cap === 'b' ? 'butt' : n.cap === 's' ? 'square' : 'round'; ctx.lineJoin = n.join === 'm' ? 'miter' : n.join === 'b' ? 'bevel' : 'round';
          if (d0 > 0 || d1 < 1) { const l = lengthOf(d); ctx.setLineDash([Math.max((d1 - d0) * l, 0.01), l * 2]); ctx.lineDashOffset = -d0 * l; }
          else if (n.dash) { ctx.setLineDash(n.dash); ctx.lineDashOffset = V('dp', n.dp ?? 0); }
          ctx.stroke(p); ctx.setLineDash([]); ctx.globalCompositeOperation = mode;
        }
      }
    }
    if (n.t != null) {
      const f = this.fonts[n.font] ?? n.font ?? this.fonts.look ?? 'sans-serif';
      ctx.font = `${n.weight ?? ''} ${n.size}px ${f}`; ctx.textAlign = { l: 'left', c: 'center', r: 'right' }[n.al ?? 'c']; ctx.textBaseline = 'alphabetic';
      if (n.sp) ctx.letterSpacing = n.sp + 'px';
      ctx.fillStyle = this.paint(ctx, V('f', n.f)); ctx.fillText(n.t, 0, 0); ctx.letterSpacing = '0px';
    }
    if (n.c) for (const c of n.c) this.node(ctx, c, time, inputs);
  }
}
/// canvas に置いて動かす。time を渡せば、その時刻で止めた絵を描く。
export function mount(canvas, scene, palette, { tiles = {}, fonts = {}, inputs = {}, fit = 'contain', time = null, ax = 0.5, ay = 0.5 } = {}) {
  const player = new Player(scene, palette, tiles, fonts), [W, H] = scene.size;
  const paint = (t) => {
    const dpr = window.devicePixelRatio || 1, w = canvas.clientWidth, h = canvas.clientHeight;
    if (canvas.width !== Math.round(w * dpr)) canvas.width = Math.round(w * dpr); if (canvas.height !== Math.round(h * dpr)) canvas.height = Math.round(h * dpr);
    const ctx = canvas.getContext('2d'); ctx.setTransform(1, 0, 0, 1, 0, 0); ctx.clearRect(0, 0, canvas.width, canvas.height);
    const k = fit === 'cover' ? Math.max(w / W, h / H) : Math.min(w / W, h / H);
    ctx.setTransform(k * dpr, 0, 0, k * dpr, (w - W * k) * ax * dpr, (h - H * k) * ay * dpr); player.draw(ctx, t, typeof inputs === 'function' ? inputs(t) : inputs);
  };
  if (time != null) { paint(time); return { paint }; }
  const start = performance.now(); let live = true;
  const tick = (now) => { if (!live) return; paint((now - start) / 1000); requestAnimationFrame(tick); };
  requestAnimationFrame(tick);
  return { paint, stop: () => { live = false; } };
}
