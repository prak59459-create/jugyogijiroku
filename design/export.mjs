// design/*.js の絵と色を、アプリが読む Swift の文字列にする。使い方: node design/export.mjs
import fs from 'fs'; import path from 'path'; import { pathToFileURL } from 'url';
const here = path.dirname(new URL(import.meta.url).pathname), out = path.join(here, '../Minutes.swiftpm/Look/Art');
const designs = ['note', 'board', 'station', 'stars', 'tape', 'ink'].filter((n) => fs.existsSync(path.join(here, n + '.js')));
const tidy = (v) => typeof v === 'number' ? +v.toFixed(3) : typeof v === 'string' && /^[Mm]/.test(v) && /\d/.test(v) ? v.replace(/-?\d*\.\d+/g, (n) => String(+(+n).toFixed(1))).replace(/\s*,\s*/g, ' ').replace(/ -/g, '-').replace(/ ?([A-Za-z]) ?/g, '$1') : Array.isArray(v) ? v.map(tidy) : v && typeof v === 'object' ? Object.fromEntries(Object.entries(v).filter(([, x]) => x !== undefined).map(([k, x]) => [k, tidy(x)])) : v;
for (const name of [...designs]) {
  const d = await import(pathToFileURL(path.join(here, name + '.js')));
  // 描いている途中のデザインは、まだアプリに入れない
  if (d.ready === false) { designs.splice(designs.indexOf(name), 1); continue; }
  const type = name[0].toUpperCase() + name.slice(1) + 'Art';
  const raw = (v) => { const s = JSON.stringify(tidy(v)); if (s.includes('"##')) throw new Error('区切りとぶつかる'); return `##"${s}"##`; };
  let text = `// design/${name}.js から作ったもの。絵を直す時は、元のファイルを直してから node design/export.mjs を動かす。\n${d.notice ? '//\n' + d.notice.trim().split('\n').map((l) => `// ${l}`.trimEnd()).join('\n') + '\n' : ''}\nenum ${type} {\n    static let colors = ${raw(d.colors)}\n\n    static let scenes: [String: String] = [\n`;
  for (const [k, v] of Object.entries(d.scenes)) text += `        "${k}": ${raw(v)},\n`;
  text = Object.keys(d.scenes).length ? text + '    ]\n}\n' : text.replace(/\[\n$/, '[:]\n}\n');
  fs.writeFileSync(path.join(out, type + '.swift'), text); console.log(type, Object.keys(d.scenes).length, '枚', Math.round(text.length / 1024), 'KB');
}
const list = designs.map((n) => `        "${n}": (${n[0].toUpperCase() + n.slice(1)}Art.colors, ${n[0].toUpperCase() + n.slice(1)}Art.scenes),\n`).join('');
fs.writeFileSync(path.join(out, 'ArtIndex.swift'), `// node design/export.mjs で作る。\n\nextension ArtBook {\n    /// デザインの名前から、色と絵の JSON\n    static let all: [String: (colors: String, scenes: [String: String])] = [\n${list}    ]\n}\n`);
