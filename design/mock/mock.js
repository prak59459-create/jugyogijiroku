// 画面の組み立ての試し見。文字は HTML、絵は design/*.js の絵。
import { mount } from '../player.js';
export const q = new URLSearchParams(location.search);
const load = (n) => new Promise((r) => { const i = new Image(); i.onload = () => r(i); i.onerror = () => r(null); i.src = `../tiles/${n}.png`; });
export async function setup(name, tileNames, fonts) {
  const d = await import(`../${name}.js`), palette = d.colors[q.get('tone') ?? 'day'], tiles = {};
  for (const n of tileNames) tiles[n] = await load(n);
  for (const [family, file] of Object.entries(fonts)) { const f = new FontFace(family, `url(/fonts/${file})`); await f.load(); document.fonts.add(f); }
  for (const [k, v] of Object.entries(palette)) document.documentElement.style.setProperty('--' + k, v);
  const at = q.has('t') ? +q.get('t') : null, inputs = {};
  /// 絵を 1 つ置く
  const art = (name, w, h, o = {}) => { const scene = typeof name === 'string' ? d.scenes[name] : name; if (!scene) throw new Error('絵がない: ' + name); const c = document.createElement('canvas'); c.style.width = w + 'px'; c.style.height = (h ?? (w * scene.size[1]) / scene.size[0]) + 'px'; c.style.display = 'block'; Object.assign(c.style, o.style ?? {}); queueMicrotask(() => requestAnimationFrame(() => mount(c, scene, palette, { tiles, fonts, time: at, inputs, fit: o.fit, ax: o.ax, ay: o.ay }))); return c; };
  return { d, palette, tiles, art, inputs };
}
export const el = (tag, css = '', ...children) => { const e = document.createElement(tag); e.style.cssText = css; for (const c of children.flat()) if (c != null) e.append(c); return e; };
export const lessons = [
  { n: 1, subject: '国語', icon: 'character.book.closed.ja', time: '8:45–9:35', place: '3年2組', done: '「故郷」の人物の変化' },
  { n: 2, subject: '理科', icon: 'flask', time: '9:45–10:35', place: '第1理科室', done: '光の性質' },
  { n: 3, subject: '数学', icon: 'function', time: '10:45–11:35', place: '3年2組', now: true },
  { n: 4, subject: '英語', icon: 'textformat.abc', time: '11:45–12:35', place: '3年2組' },
  { n: 5, subject: '社会', icon: 'globe.asia.australia', time: '13:20–14:10', place: '3年2組' },
  { n: 6, subject: '情報', icon: 'desktopcomputer', time: '14:20–15:10', place: 'PC室' },
];
export const homework = [
  { text: '実験レポート', subject: '理科', icon: 'flask', due: '12月26日（土）まで', near: true },
  { text: 'ワークの24ページから26ページ', subject: '理科', icon: 'flask', due: '12月31日（木）まで' },
  { text: '「故郷」の感想文', subject: '国語', icon: 'character.book.closed.ja', due: '1月8日（金）まで' },
];
export const tabs = [['today', '今日'], ['minutes', '議事録'], ['study', '勉強'], ['homework', '宿題'], ['settings', '設定']];
export const mark = [['important', '大事な所', 2], ['exam', 'テスト', 0], ['homework', '宿題', 1], ['unclear', 'わからない', 0]];
