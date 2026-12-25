// 色がそろっていて、字が読める濃さになっているかを、送る前に確かめる。使い方: node check.mjs [デザイン…]
// Tests/LookTests/ArtTests.swift の colorsAreReadable と同じ決まり。
import { readdirSync } from 'node:fs'
const names = 'page card rule margin ink faint pen supplement accent onAccent record onRecord paperAccent red blue green orange purple teal brown pink indigo mint yellow important exam homework unclear'.split(' ')
const wanted = process.argv.slice(2), files = readdirSync(new URL('.', import.meta.url)).filter(f => /^(note|board|station|stars|tape|ink)\.js$/.test(f))
const light = hex => {
  const [r, g, b] = [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16) / 255).map(v => (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4))
  return 0.2126 * r + 0.7152 * g + 0.0722 * b
}
const icons = 'today minutes study homework settings important exam unclear'.split(' ')
let bad = 0
for (const file of files) {
  const design = file.slice(0, -3)
  if (wanted.length && !wanted.includes(design)) continue
  const { colors, scenes } = await import('./' + file)
  const say = text => { bad += 1; console.log(design, text) }
  for (const tone of ['day', 'night']) {
    const set = colors[tone], ratio = (a, b) => { const x = light(set[a]), y = light(set[b]); return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05) }
    for (const n of names) if (!set[n]) say(`${tone} 色がない ${n}`)
    const need = (a, b, least) => { if (set[a] && set[b] && ratio(a, b) < least) say(`${tone} ${a} / ${b} = ${ratio(a, b).toFixed(2)} （${least} 以上）`) }
    for (const back of ['page', 'card']) { need('ink', back, 7); for (const front of ['faint', 'accent', 'pen', 'record']) need(front, back, 4.5) }
    need('onAccent', 'accent', 4.5)
    need('onRecord', 'record', 4.5)
  }
  const a = Object.keys(colors.day).sort().join(), b = Object.keys(colors.night).sort().join()
  if (a !== b) say('昼と夜で、色の名前が違う')
  for (const n of ['logo', 'opening', 'poster', 'spinner', 'digit.0', 'digit.9', 'digit.colon', 'stampDone', 'recDot', 'locked', 'writing', 'empty.today', 'empty.minutes', 'empty.homework', 'empty.study', 'empty.search', ...['important', 'exam', 'homework', 'unclear'].map(n => 'mark.' + n), ...icons.map(n => 'icon.' + n)]) if (!scenes[n]) say('絵がない ' + n)
  // 名前のない色を使っていないか
  const used = new Set(), add = p => { if (typeof p === 'string') { if (!p.startsWith('#')) used.add(p.split('/')[0]) } else if (p) { p.stops?.forEach(s => add(s[1])); if (p.tint) add(p.tint) } }
  const walk = n => { add(n.f); add(n.st); for (const k of ['f', 'st']) n.a?.[k]?.v.forEach(add); n.c?.forEach(walk); if (n.mask) walk(n.mask) }
  for (const s of Object.values(scenes)) s.nodes.forEach(walk)
  for (const n of used) if (n !== 'cut' && !colors.day[n]) say('知らない色 ' + n)
  console.log(design, Object.keys(scenes).length, '枚')
}
process.exit(bad ? 1 : 0)
