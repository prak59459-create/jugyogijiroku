# 星の位置の表（d3-celestial 0.7.35 の data。ヒッパルコス星表から作られたもの。BSD-3-Clause）から、星図に使う分だけを design/skydata.js にする。
# 使い方: python3 -I sky.py <d3-celestial の data フォルダ>
import json, math, sys, os
data = sys.argv[1]; load = lambda n: json.load(open(os.path.join(data, n)))['features']
LOW = -52  # 日本から見えない、南の低い星は使わない
def at(ra, dec):
    """北極星をまん中にした丸い地図の、半径 1 の中の場所。下が、南中する向き。"""
    r = (90 - dec) / (90 - LOW); t = math.radians(ra); return -r * math.sin(t), r * math.cos(t)
def thin(points, tol):
    if len(points) < 3: return points
    (x0, y0), (x1, y1) = points[0], points[-1]; best, k = 0, 0; l = math.hypot(x1 - x0, y1 - y0)
    for i in range(1, len(points) - 1):
        x, y = points[i]; d = abs((x1 - x0) * (y0 - y) - (x0 - x) * (y1 - y0)) / l if l > 1e-9 else math.hypot(x - x0, y - y0)
        if d > best: best, k = d, i
    return thin(points[:k + 1], tol)[:-1] + thin(points[k:], tol) if best > tol else [points[0], points[-1]]
stars = sorted(([s['properties']['mag'], s['geometry']['coordinates'][0], s['geometry']['coordinates'][1], float(s['properties']['bv'] or 0.6)] for s in load('stars.6.json') if s['properties']['mag'] <= 4.35 and s['geometry']['coordinates'][1] > LOW + 1), key=lambda s: s[0])
out = [[*(round(v, 4) for v in at(ra, dec)), mag, bv] for mag, ra, dec, bv in stars]
# 星座の線は、端が近い星に合わせてあるので、そのまま使う
lines = []
for c in load('constellations.lines.json'):
    for part in c['geometry']['coordinates']:
        run = []
        for ra, dec in part + [[0, -90]]:
            if dec > LOW + 1: run.append([round(v, 4) for v in at(ra, dec)])
            else:
                if len(run) > 1: lines.append(run)
                run = []
# 天の川。濃い所と薄い所の 2 段。南の端では、丸の縁に沿わせる。
milky = []
for name, tol, least in (('ol1', 0.012, 0.3), ('ol2', 0.01, 0.1), ('ol3', 0.009, 0.1)):
    rings = []
    for f in load('mw.json'):
        if f['id'] != name: continue
        for polygon in f['geometry']['coordinates']:
            for ring in polygon:
                points = [at(ra, max(dec, LOW)) for ra, dec in ring]; area = abs(sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(points, points[1:]))) / 2
                if area < least * 0.02: continue
                half = len(points) // 2; small = thin(points[:half + 1], tol)[:-1] + thin(points[half:], tol)
                if len(small) > 3: rings.append([[round(v, 3) for v in p] for p in small])
    milky.append(rings)
with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'skydata.js'), 'w') as f:
    f.write('// sky.py で作る。北極星をまん中にした、半径 1 の丸い地図。元の表: d3-celestial（Olaf Frohn, BSD-3-Clause）\n')
    f.write('/// [横, 縦, 等級, 色（青い星ほど小さい）]\nexport const stars = ' + json.dumps(out, separators=(',', ':')) + ';\n')
    f.write('export const figures = ' + json.dumps(lines, separators=(',', ':')) + ';\n/// 天の川の、薄い所と濃い所\nexport const milky = ' + json.dumps(milky, separators=(',', ':')) + ';\n')
print(len(out), '個', len(lines), '本', [sum(len(r) for r in m) for m in milky])
