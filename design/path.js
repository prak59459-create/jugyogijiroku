// アプリに入れる形の、短い書き方。Art/Stage/ArtPath.swift が読む。
/// 形の文字列か。色の名前（milky/0.15 など）と間違えないように、M の次が数かを見る。
export const isPath = (v) => /^[Mm]\s*[-.\d]/.test(v);
/// 数を、続けて短く書く。初めの 0 や、いらない間は書かない。
const pack = (list) => { let text = '', last = ''; for (const n of list) { const t = String(n).replace(/^(-?)0\./, '$1.'); text += (last && !(t[0] === '-' || (t[0] === '.' && last.includes('.'))) ? ' ' : '') + t; last = t; } return [text, last]; };
/// 形を、前の点からの差で書き直す。数が小さくなり、文字が減る。丸めた分は次の点で直すので、ずれはたまらない。
export function shorter(d) {
  if (/[Aa]/.test(d)) return d.replace(/-?\d*\.\d+/g, (n) => String(+(+n).toFixed(1))).replace(/\s*,\s*/g, ' ').replace(/ -/g, '-').replace(/ ?([A-Za-z]) ?/g, '$1');
  const words = d.match(/[A-Za-z]|-?(?:\d*\.\d+|\d+\.?)(?:e-?\d+)?/g), size = { M: 2, L: 2, H: 1, V: 1, C: 6, S: 4, Q: 4, T: 2, Z: 0 }, one = (v) => { const n = +v.toFixed(1); return Object.is(n, -0) ? 0 : n; };
  let out = '', i = 0, cmd = '', last = '', tail = '', x = 0, y = 0, X = 0, Y = 0, sx = 0, sy = 0, SX = 0, SY = 0;
  while (i < words.length) {
    if (/[A-Za-z]/.test(words[i])) cmd = words[i++];
    const big = cmd.toUpperCase(), low = cmd !== big, n = size[big]; if (n === undefined) throw new Error('読めない線: ' + d.slice(0, 80));
    if (big === 'Z') { out += 'z'; last = 'z'; tail = ''; [x, y, X, Y] = [sx, sy, SX, SY]; cmd = ''; continue; }
    const v = words.slice(i, i + n).map(Number); i += n; if (v.length < n || v.some(Number.isNaN)) throw new Error('数が足りない: ' + d.slice(0, 80));
    let name = big.toLowerCase(), nums;
    if (big === 'H') { x = low ? x + v[0] : v[0]; nums = [one(x - X)]; X += nums[0]; }
    else if (big === 'V') { y = low ? y + v[0] : v[0]; nums = [one(y - Y)]; Y += nums[0]; }
    else {
      const at = v.map((q, k) => q + (low ? (k % 2 ? y : x) : 0)); nums = at.map((q, k) => one(q - (k % 2 ? Y : X))); [x, y] = at.slice(-2); X += nums[n - 2]; Y += nums[n - 1];
      if (name === 'l' && nums[1] === 0) { name = 'h'; nums = [nums[0]]; } else if (name === 'l' && nums[0] === 0) { name = 'v'; nums = [nums[1]]; }
    }
    if (big === 'M') { [sx, sy, SX, SY] = [x, y, X, Y]; cmd = low ? 'l' : 'L'; if (!out) name = 'M'; }
    const [text, end] = pack(nums), same = last === name && name !== 'm' && name !== 'M', glue = same && !(text[0] === '-' || (text[0] === '.' && tail.includes('.'))) ? ' ' : '';
    out += (same ? glue : name) + text; last = name; tail = end;
  }
  return out;
}
