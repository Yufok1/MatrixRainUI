"""Draw a dumped field frame the way Matrix Rain Omni's WebGL renderer does
(rain-camera-gpu.js): MSDF coverage with its scale clamp, stepped alpha,
alpha blending over black, 1/4-res thresholded bloom (glow .15), then the
canvas at 80% opacity over black."""
import json, os, sys
import numpy as np
from PIL import Image

REPO = os.path.join(os.environ.get('MR_REPO', '/home/user/ref/mr'), 'assets') + '/'
KATAKANA = 'アイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワヲンガギグゲゴザジズゼゾダヂヅデドバビブベボパピプペポ'
meta = json.load(open(REPO + 'rain-font-msdf.json'))
AW, AH = meta['atlas']['width'], meta['atlas']['height']
PXR = meta['atlas']['distanceRange']
msdf = np.asarray(Image.open(REPO + 'rain-font-msdf.png').convert('RGB'), dtype=np.float32) / 255.0
glyphs = {}
for v in meta['variants']:
    for g in v['glyphs']:
        if g.get('atlasBounds'):
            glyphs.setdefault(g['unicode'], g)
GLYPHS = []
for ch in KATAKANA:
    g = glyphs[ord(ch)]
    a, p = g['atlasBounds'], g['planeBounds']
    # uv in image pixel coords (image row 0 = top; yOrigin bottom)
    GLYPHS.append(dict(u0=a['left'], u1=a['right'], v0=AH - a['top'], v1=AH - a['bottom'],
                       l=p['left'], t=p['top'], r=p['right'], b=p['bottom']))

def sample(u, v):
    """bilinear sample of the MSDF (LINEAR filter, CLAMP), u,v in pixel units"""
    u = np.clip(u - 0.5, 0, AW - 1.001); v = np.clip(v - 0.5, 0, AH - 1.001)
    x0 = np.floor(u).astype(int); y0 = np.floor(v).astype(int)
    fx = (u - x0)[..., None]; fy = (v - y0)[..., None]
    c = (msdf[y0, x0] * (1 - fx) * (1 - fy) + msdf[y0, x0 + 1] * fx * (1 - fy)
         + msdf[y0 + 1, x0] * (1 - fx) * fy + msdf[y0 + 1, x0 + 1] * fx * fy)
    return np.maximum(np.minimum(c[..., 0], c[..., 1]), np.minimum(np.maximum(c[..., 0], c[..., 1]), c[..., 2]))

def draw(rows, W, H, glow=0.15, rgb=(0.0, 1.0, 65/255.0), opacity=0.8):
    scene = np.zeros((H, W, 3), np.float32)
    col = np.array(rgb, np.float32)
    # far first, like the tile sort (deep tiles drawn first)
    order = np.argsort(-rows[:, 5]) if len(rows) else []
    for k in order:
        x, y, size, alpha, gi, depth = rows[k]
        if alpha <= 0: continue
        g = GLYPHS[int(gi) - 1]
        X0, X1 = x + g['l'] * size, x + g['r'] * size
        Y0, Y1 = y - g['t'] * size, y - g['b'] * size
        px0, px1 = int(np.floor(X0)), int(np.ceil(X1))
        py0, py1 = int(np.floor(Y0)), int(np.ceil(Y1))
        px0c, px1c, py0c, py1c = max(px0, 0), min(px1, W), max(py0, 0), min(py1, H)
        if px0c >= px1c or py0c >= py1c: continue
        xs = np.arange(px0c, px1c) + 0.5; ys = np.arange(py0c, py1c) + 0.5
        fx = (xs - X0) / (X1 - X0); fy = (ys - Y0) / (Y1 - Y0)
        inx = (fx >= 0) & (fx <= 1); iny = (fy >= 0) & (fy <= 1)
        U = g['u0'] + fx * (g['u1'] - g['u0']); V = g['v0'] + fy * (g['v1'] - g['v0'])
        uu, vv = np.meshgrid(U, V)
        sd = sample(uu, vv)
        ppu_x = (X1 - X0) / (g['u1'] - g['u0']); ppu_y = (Y1 - Y0) / (g['v1'] - g['v0'])
        scale = max(0.5 * (PXR * ppu_x + PXR * ppu_y), 1.0)
        a = np.clip(scale * (sd - 0.5) + 0.5, 0, 1) * alpha
        a *= np.outer(iny, inx)
        a = a[..., None]
        reg = scene[py0c:py1c, px0c:px1c]
        reg[:] = col * a + reg * (1 - a)
    if glow > 0:
        q = Image.fromarray(np.uint8(np.clip(scene, 0, 1) * 255)).resize((max(1, W >> 2), max(1, H >> 2)), Image.BILINEAR)
        b = np.asarray(q, np.float32) / 255
        m = b.max(-1, keepdims=True)
        b = b * np.maximum(0, m - 0.12) / np.maximum(m, 1e-4)
        def blur(img, axis):
            out = img * 0.227027
            for off, w in ((1.384615, 0.316216), (3.230769, 0.070270)):
                for sgn in (1, -1):
                    sh = np.roll(img, int(round(sgn * off)), axis=axis)  # nearest texel; close enough
                    out = out + sh * w
            return out
        b = blur(blur(b, 1), 0)
        bl = np.asarray(Image.fromarray(np.uint8(np.clip(b, 0, 1) * 255)).resize((W, H), Image.BILINEAR), np.float32) / 255
        scene = scene + bl * glow * 0.8
    return np.clip(scene, 0, 1) * opacity

def load(path):
    return np.loadtxt(path, ndmin=2)

if __name__ == '__main__':
    path, W, H, out = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
    img = draw(load(path), W, H)
    Image.fromarray(np.uint8(np.round(img * 255))).save(out)
