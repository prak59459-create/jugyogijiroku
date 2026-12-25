// ホーム画面のアイコン。ノートの 1 ページを、枠いっぱいに置いたもの。使い方: appicon.html を 1024×1024 で写す。
import { colors, penAt, soft, recDot } from './note.js';
export { colors };
const g = (c, o = {}) => ({ c, ...o }), lin = (x0, y0, x1, y1, ...stops) => ({ lin: [x0, y0, x1, y1], stops });
// 文の行。長さが、声の波の形になっている。
const rows = [88, 168, 116, 236, 172, 206, 104].map((w, i) => [76 + i * 55, w]), middle = 316, thick = 27;
const bars = rows.map(([y, w]) => [middle - w / 2, y, middle + w / 2]);
const cloth = 104;
export const scenes = { app: { size: [512, 512], still: 9, nodes: [
  { d: 'M0 0H512V512H0Z', f: lin(cloth, 0, 512, 0, [0, '#F6F1E2'], [0.16, 'card'], [1, 'card']) },
  { d: 'M0 0H512V512H0Z', f: { rad: [340, 200, 420], stops: [[0.4, '#FFFFFF00'], [1, '#C9B98C38']] } },
  { d: rows.map(([y]) => `M${cloth} ${y + 27.500}H512`).join(''), st: 'rule', w: 2.600, cap: 'b' }, { d: `M${cloth} 48.500H512M${cloth} 486H512`, st: 'rule', w: 2.600, cap: 'b' },
  { d: 'M150 0V512', st: 'margin', w: 3.600, cap: 'b' }, { d: 'M156.500 0V512', st: 'margin/0.5', w: 1.800, cap: 'b' },
  // 背の布
  { d: `M0 0H${cloth}V512H0Z`, f: lin(0, 0, cloth, 0, [0, 'coverDark'], [0.22, 'cover'], [0.8, 'cover'], [1, 'coverDark']) },
  { d: Array.from({ length: 52 }, (_, i) => `M0 ${5 + i * 10}H${cloth}`).join(''), st: 'white/0.06', w: 2.200, cap: 'b' }, { d: Array.from({ length: 10 }, (_, i) => `M${6 + i * 10.400} 0V512`).join(''), st: 'white/0.05', w: 2, cap: 'b' },
  { d: `M${cloth} 0V512`, st: 'shade/0.3', w: 2.600, cap: 'b' }, { d: `M${cloth + 5} 0V512`, st: 'shade/0.07', w: 10, cap: 'b' }, { d: `M${cloth + 11} 0V512`, st: 'shade/0.04', w: 12, cap: 'b' },
  { d: 'M27 70H77M27 80H77', st: 'gold/0.85', w: 2.400 },
  { d: 'M32 420V440M44 404V456M56 414V446M68 425V435', st: lin(26, 400, 74, 460, [0, 'goldLight'], [1, 'gold']), w: 6.400 },
  // 文の行
  ...bars.map(([a, y, b]) => ({ d: `M${a + thick / 2} ${y}H${b - thick / 2}`, st: 'accent', w: thick })),
  recDot(452, 80, null, 25),
  g([penAt(0, 0, 37, 1.62, null, 6)], { x: 378, y: 416 }),
] } };
