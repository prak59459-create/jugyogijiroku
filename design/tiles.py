# 並べても継ぎ目が出ない模様を作る。出すのは、黒に濃さ（アルファ）を付けた PNG。
import sys, numpy as np
from PIL import Image
def noise(n, seed): return np.random.default_rng(seed).standard_normal((n, n))
def blur(a, sx, sy=None):
    sy = sx if sy is None else sy
    n = a.shape[0]; f = np.fft.fftfreq(n)
    g = np.exp(-2 * (np.pi ** 2) * ((f[None, :] * sx) ** 2 + (f[:, None] * sy) ** 2))
    b = np.real(np.fft.ifft2(np.fft.fft2(a) * g)); return (b - b.mean()) / b.std()
def smooth(a, lo, hi):
    t = np.clip((a - lo) / (hi - lo), 0, 1); return t * t * (3 - 2 * t)
def save(alpha, name, levels=None):
    a = np.clip(alpha, 0, 1)
    if levels: a = np.round(a * (levels - 1)) / (levels - 1)
    a8 = (a * 255).round().astype(np.uint8); z = np.zeros_like(a8)
    Image.fromarray(np.dstack([z, z, z, a8]), 'RGBA').save(f'tiles/{name}.png', optimize=True)
    import os; print(name, a.mean().round(3), os.path.getsize(f'tiles/{name}.png'))
import os; os.makedirs('tiles', exist_ok=True)
n = 256
rng = np.random.default_rng(7)
# チョーク: 黒板の細かい凹凸に粉が乗らない所が、点々と抜ける。少し横に流れる。
# 力のかかり方が場所で変わるので、大きなむらも足す。細かい点の角を丸めておくと、画面で見てもざらざらしない。
m = 320
grain = blur(noise(m, 1), 1.2, 1) * 0.85 + blur(noise(m, 2), 2.8, 1.8) * 0.38 + blur(noise(m, 3), 14, 8) * 0.42
grain = grain / grain.std()
save(0.1 + 0.9 * smooth(grain, -1.8, 0), 'chalk', 24)
# うすいチョーク: 力を抜いて塗った所
save(smooth(grain, -0.1, 1.7) * 0.92, 'chalk-light', 24)

# 黒板消しで拭いた跡。手の届く弧に沿って、粉が薄く残る。
def wipes(n, count, seed):
    r = np.random.default_rng(seed); y, x = np.mgrid[0:n, 0:n].astype(float); out = np.zeros((n, n))
    for _ in range(count):
        cx, cy = r.uniform(0, n), r.uniform(0, n) ; R = r.uniform(0.5, 1.1) * n; a0 = r.uniform(-0.5, 0.5) + np.pi * r.integers(0, 2) * 0.5; span = r.uniform(0.35, 0.7); w = r.uniform(16, 26)
        ox, oy = cx - R * np.cos(a0), cy - R * np.sin(a0)
        best = np.zeros((n, n))
        for dx in (-n, 0, n):
            for dy in (-n, 0, n):
                X, Y = x + dx - ox, y + dy - oy; rad = np.hypot(X, Y); ang = np.angle(np.exp(1j * (np.arctan2(Y, X) - a0)))
                across = (rad - R) / w; along = ang / span
                band = np.clip(1 - np.abs(across) ** 6, 0, 1) * np.clip(1 - np.abs(along) ** 4, 0, 1)
                ridges = 0.55 + 0.45 * np.sin(across * 9 + r.uniform(0, 6)) * np.cos(across * 23)
                best = np.maximum(best, band * ridges)
        out += best * r.uniform(0.35, 1)
    return out
w = wipes(n, 9, 11); w = np.real(np.fft.ifft2(np.fft.fft2(w) * np.exp(-2 * np.pi ** 2 * ((np.fft.fftfreq(n)[None, :]) ** 2 + (np.fft.fftfreq(n)[:, None]) ** 2) * 1.2 ** 2)))
w = (w - w.min()) / (w.max() - w.min())
cloud = blur(noise(n, 5), 34, 26)
save(0.16 * w + 0.05 * smooth(cloud, -1.2, 1.8) + 0.012 * blur(noise(n, 6), 0.8), 'smear', None)
im = np.array(Image.open('tiles/smear.png'))[:, :, 3]; q = 40; a8 = (np.round(im / 255 * q) / q * 255).astype(np.uint8); z = np.zeros_like(a8)
Image.fromarray(np.dstack([z, z, z, a8]), 'RGBA').save('tiles/smear.png', optimize=True); print(os.path.getsize('tiles/smear.png'), a8.max())

# 紙: 細かい目と、ところどころに見える繊維
def fibres(n, count, seed):
    from PIL import ImageDraw, ImageFilter
    r = np.random.default_rng(seed); k = 4; im = Image.new('L', (n * k, n * k), 0); d = ImageDraw.Draw(im)
    for _ in range(count):
        x, y, a, l, bend, v = r.uniform(0, n), r.uniform(0, n), r.uniform(0, 2 * np.pi), r.uniform(8, 30), r.uniform(-0.06, 0.06), int(r.uniform(70, 230)); pts = []
        for _ in range(12): pts.append((x, y)); x += np.cos(a) * l / 12; y += np.sin(a) * l / 12; a += bend * l / 12
        for dx in (-n, 0, n):
            for dy in (-n, 0, n): d.line([((px + dx) * k, (py + dy) * k) for px, py in pts], fill=v, width=int(r.integers(2, 4)))
    return np.asarray(im.resize((n, n), Image.LANCZOS)).astype(float) / 255
paper = 0.032 * smooth(blur(noise(n, 21), 0.8), -0.8, 2.6) + 0.006 * smooth(blur(noise(n, 22), 22), -1, 2.4) + 0.085 * fibres(n, 70, 23)
a8 = (np.round(np.clip(paper, 0, 1) * 160) / 160 * 255).astype(np.uint8); z = np.zeros_like(a8)
Image.fromarray(np.dstack([z, z, z, a8]), 'RGBA').save('tiles/paper.png', optimize=True); print('paper', os.path.getsize('tiles/paper.png'), a8.max())
