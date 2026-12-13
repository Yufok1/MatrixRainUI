"""FreeType rendering for tools/build_atlas.py (freetype-py)."""
import numpy as np, freetype
FL = freetype.FT_LOAD_FLAGS
MODES = {
  'auto':  FL['FT_LOAD_FORCE_AUTOHINT'] | freetype.FT_LOAD_TARGETS['FT_LOAD_TARGET_NORMAL'],
  'light': FL['FT_LOAD_FORCE_AUTOHINT'] | freetype.FT_LOAD_TARGETS['FT_LOAD_TARGET_LIGHT'],
  'none':  FL['FT_LOAD_NO_HINTING'],
  'mono':  FL['FT_LOAD_FORCE_AUTOHINT'] | freetype.FT_LOAD_TARGETS['FT_LOAD_TARGET_MONO'] | FL['FT_LOAD_MONOCHROME'],
}
_faces = {}
def face(path):
    if path not in _faces: _faces[path] = freetype.Face(path)
    return _faces[path]
def glyph(path, ch, em, cell, ox, oy, mode='auto'):
    """Coverage, and whether any ink fell outside the cell, of (0..1) of ch at em px in a cell x cell box whose baseline origin is pixel (ox, oy)."""
    f = face(path)
    f.set_pixel_sizes(0, em)
    f.load_char(ch, MODES[mode] | FL['FT_LOAD_RENDER'])
    g = f.glyph; bm = g.bitmap
    out = np.zeros((cell, cell), np.float32)
    w, h = bm.width, bm.rows
    if w == 0 or h == 0: return out, False
    if mode == 'mono':
        pitch = bm.pitch; raw = np.array(bm.buffer, np.uint8).reshape(h, pitch)
        a = np.unpackbits(raw, axis=1)[:, :w].astype(np.float32)
    else:
        a = np.array(bm.buffer, np.uint8).reshape(h, bm.pitch)[:, :w].astype(np.float32) / 255
    x0, y0 = ox + g.bitmap_left, oy - g.bitmap_top
    ink = a > 0
    rows, cols = np.nonzero(ink)
    clipped = bool(len(rows)) and (x0 + cols.min() < 0 or x0 + cols.max() >= cell or y0 + rows.min() < 0 or y0 + rows.max() >= cell)
    for r in range(h):
        y = y0 + r
        if 0 <= y < cell:
            xs = np.arange(w) + x0; m = (xs >= 0) & (xs < cell)
            out[y, xs[m]] = np.maximum(out[y, xs[m]], a[r, m])
    return out, clipped
