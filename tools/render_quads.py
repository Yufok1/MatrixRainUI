"""Draw a harness dump (tools/harness_dump.lua) the way WoW draws textures:
each glyph texture is a quad, sampled bilinearly from its level-of-detail
TGA (no mipmaps), tinted by its vertex color and blended over black."""
import os
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
MEDIA = os.path.join(HERE, '..', 'Media')
_tex = {}
def tex(page):
    """page: N for rainN.tga, 1000 + N for asciiN.tga"""
    if page not in _tex:
        name = ('ascii%d.tga' % (page - 1000)) if page >= 1000 else ('rain%d.tga' % page)
        a = np.asarray(Image.open(os.path.join(MEDIA, name)).getchannel('A'), np.float32) / 255
        _tex[page] = a
    return _tex[page]

def nearest(img, u, v):
    h, w = img.shape
    x = np.clip(np.floor(u * w).astype(int), 0, w - 1); y = np.clip(np.floor(v * h).astype(int), 0, h - 1)
    return img[y, x]

def bilinear(img, u, v):
    h, w = img.shape
    x = np.clip(u * w - 0.5, 0, w - 1.001); y = np.clip(v * h - 0.5, 0, h - 1.001)
    x0 = np.floor(x).astype(int); y0 = np.floor(y).astype(int); fx = x - x0; fy = y - y0
    return (img[y0, x0] * (1 - fx) * (1 - fy) + img[y0, x0 + 1] * fx * (1 - fy)
            + img[y0 + 1, x0] * (1 - fx) * fy + img[y0 + 1, x0 + 1] * fx * fy)

def draw(rows, crop, scene=None):
    """rows: x y edge alpha u0 u1 v0 v1 page r g b [nearest] ; crop: (left, top, width, height) in screen px"""
    L, T, Wd, Ht = crop
    if scene is None:
        scene = np.zeros((Ht, Wd, 3), np.float32)
    for row in rows:
        x, y, e, alpha, u0, u1, v0, v1, em = row[:9]
        col = row[9:12]
        sample = nearest if len(row) > 12 and row[12] > 0 else bilinear
        X0, Y0 = x - L, y - T
        px0, px1 = max(int(np.floor(X0)), 0), min(int(np.ceil(X0 + e)), Wd)
        py0, py1 = max(int(np.floor(Y0)), 0), min(int(np.ceil(Y0 + e)), Ht)
        if px0 >= px1 or py0 >= py1 or alpha <= 0:
            continue
        fx = (np.arange(px0, px1) + 0.5 - X0) / e; fy = (np.arange(py0, py1) + 0.5 - Y0) / e
        okx = (fx >= 0) & (fx <= 1); oky = (fy >= 0) & (fy <= 1)
        uu, vv = np.meshgrid(u0 + fx * (u1 - u0), v0 + fy * (v1 - v0))
        a = sample(tex(int(em)), uu, vv) * alpha * np.outer(oky, okx)
        a = a[..., None]
        reg = scene[py0:py1, px0:px1]
        reg[:] = np.asarray(col, np.float32) * a + reg * (1 - a)
    return scene

def load(path):
    return np.loadtxt(path, ndmin=2)
