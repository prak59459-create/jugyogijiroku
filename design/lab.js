// 試し見の道具。絵の一覧や、動きのこま送りを並べる。
import { mount } from './player.js';
const q = new URLSearchParams(location.search);
export const load = (n) => new Promise((r) => { const i = new Image(); i.onload = () => r(i); i.onerror = () => r(null); i.src = `tiles/${n}.png`; });
export async function tiles(names) { const out = {}; for (const n of names) out[n] = await load(n); return out; }
export async function design(name) { return import(`./${name}.js?${Date.now()}`); }
export { mount, q };
