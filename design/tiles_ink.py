# 「墨」のデザインの模様。和紙の長い繊維、墨のむら、金の砂子。出すのは、黒に濃さ（アルファ）を付けた PNG。
import os, sys, numpy as np
from PIL import Image, ImageDraw
def noise(n, seed): return np.random.default_rng(seed).standard_normal((n, n))
def blur(a, sx, sy=None):
    sy = sx if sy is None else sy
    n = a.shape[0]; f = np.fft.fftfreq(n)
    g = np.exp(-2 * (np.pi ** 2) * ((f[None, :] * sx) ** 2 + (f[:, None] * sy) ** 2))
    b = np.real(np.fft.ifft2(np.fft.fft2(a) * g)); return (b - b.mean()) / b.std()
def smooth(a, lo, hi):
    t = np.clip((a - lo) / (hi - lo), 0, 1); return t * t * (3 - 2 * t)
def save(alpha, name, levels):
    a8 = (np.round(np.clip(alpha, 0, 1) * levels) / levels * 255).astype(np.uint8); z = np.zeros_like(a8)
    Image.fromarray(np.dstack([z, z, z, a8]), 'RGBA').save(f'tiles/{name}.png', optimize=True); print(name, a8.max(), round(float(a8.mean()), 2), os.path.getsize(f'tiles/{name}.png'))
n = 320
def strands(count, seed, long, bend, dark, wide):
    """長い繊維。ゆるく曲がり、途中で向きが変わる。"""
    r = np.random.default_rng(seed); k = 4; im = Image.new('L', (n * k, n * k), 0); d = ImageDraw.Draw(im)
    for _ in range(count):
        x, y, a, l, v = r.uniform(0, n), r.uniform(0, n), r.uniform(0, 2 * np.pi), r.uniform(*long), int(r.uniform(*dark)); w = int(r.integers(*wide)); pts = []; steps = 26; turn = r.uniform(-bend, bend)
        for i in range(steps):
            pts.append((x, y)); x += np.cos(a) * l / steps; y += np.sin(a) * l / steps; a += turn * l / steps
            if i in (8, 17): turn = r.uniform(-bend, bend)
        for dx in (-n, 0, n):
            for dy in (-n, 0, n): d.line([((px + dx) * k, (py + dy) * k) for px, py in pts], fill=v, width=w, joint='curve')
    return np.asarray(im.resize((n, n), Image.LANCZOS)).astype(float) / 255
# 和紙。太い繊維は少なく、細い繊維は多く。ところどころ、紙のむら。
washi = 0.12 * strands(24, 37, (50, 130), 0.022, (90, 230), (2, 5)) + 0.075 * strands(120, 32, (14, 46), 0.08, (60, 200), (2, 4)) + 0.020 * smooth(blur(noise(n, 33), 26, 20), -1.2, 2.0) + 0.030 * smooth(blur(noise(n, 34), 0.8), -0.6, 2.8)
save(washi, 'washi', 160)
# 墨の面の、むら。大きな筆で横に引いた、毛の跡。
g = blur(noise(n, 41), 42, 0.8) * 0.75 + blur(noise(n, 42), 9, 1.6) * 0.35 + blur(noise(n, 43), 40, 16) * 0.5; g = g / g.std()
save(0.86 + 0.14 * smooth(g, -1.8, 0.5), 'sumi', 60)
# 砂子。金ぱくの、細かい粉と、小さく切った四角。
r = np.random.default_rng(51); k = 4; im = Image.new('L', (n * k, n * k), 0); d = ImageDraw.Draw(im); cloud = 0.30 + 0.70 * smooth(blur(noise(n, 57), 30, 30), -0.6, 1.4)
def flake(size, v):
    for _ in range(40):
        x, y = r.uniform(0, n), r.uniform(0, n)
        if r.uniform() < cloud[int(y) % n, int(x) % n]: break
    a = r.uniform(0, np.pi); c, s = np.cos(a), np.sin(a); h, w = size * r.uniform(0.6, 1.2), size * r.uniform(0.7, 1.3)
    q = [(-w, -h), (w * r.uniform(0.6, 1), -h * r.uniform(0.7, 1)), (w, h), (-w * r.uniform(0.6, 1), h * r.uniform(0.7, 1))]
    for dx in (-n, 0, n):
        for dy in (-n, 0, n): d.polygon([((x + px * c - py * s + dx) * k, (y + px * s + py * c + dy) * k) for px, py in q], fill=v)
for _ in range(420): flake(r.uniform(0.35, 0.8), int(r.uniform(90, 220)))
for _ in range(60): flake(r.uniform(1.0, 2.2), int(r.uniform(130, 255)))
save(np.asarray(im.resize((n, n), Image.LANCZOS)).astype(float) / 255, 'sunago', 40)
