"""Side-by-side previews: Matrix Rain Omni's own code (refsim.cjs, drawn
with its shader math by refrender.py) next to MatrixRainUI in the stand-in
client (harness_dump.lua, drawn as WoW draws textures by render_quads.py).
usage: python3 -I tools/preview.py <outdir> <frames> <crop l,t,w,h> <window name:x:y:w:h>"""
import os, subprocess, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import refrender, render_quads

out, frames = sys.argv[1], int(sys.argv[2])
L, T, Wd, Ht = [int(v) for v in sys.argv[3].split(',')]
window = sys.argv[4]
os.makedirs(out, exist_ok=True)
FPS, STEP = int(os.environ.get('FPS', '30')), 0.035
# CAMERA=corkscrew|gyroscope|showcase, CAMTIME=camera seconds at frame 0
CAMERA = os.environ.get('CAMERA')
CAMTIME = float(os.environ.get('CAMTIME', '0'))
RATE = {'showcase': 2.5, 'corkscrew': 0.75, 'gyroscope': 0.25}
SCALE = int(os.environ.get('SCALE', '1'))
ADDON = os.path.join(HERE, '..')

def js_frame(f, seed=3, s0=120):
    t = f / FPS
    steps = s0 + int(t / STEP)
    phase = (t / STEP) % 1
    env = dict(os.environ)
    if CAMERA:
        env['MR_CAMERA'] = CAMERA
        env['MR_CAMTIME'] = '%.6f' % (CAMTIME + t * RATE[CAMERA])
    r = subprocess.run(['node', os.path.join(HERE, 'refsim.cjs'), '1920', '1080', str(steps), '%.4f' % phase, str(seed)],
                       capture_output=True, text=True, check=True, env=env)
    rows = np.loadtxt(r.stdout.splitlines(), ndmin=2)
    # copies touching the crop, shifted into it
    m = (rows[:, 0] + 1.25 * rows[:, 2] > L) & (rows[:, 0] - 0.25 * rows[:, 2] < L + Wd) & \
        (rows[:, 1] + 0.45 * rows[:, 2] > T) & (rows[:, 1] - 1.05 * rows[:, 2] < T + Ht)
    rows = rows[m].copy(); rows[:, 0] -= L; rows[:, 1] -= T
    return refrender.draw(rows, Wd, Ht)

lenv = dict(os.environ)
if CAMERA:
    lenv['MRUI_CAMERA'] = CAMERA
    lenv['MRUI_CAMTIME'] = '%.6f' % CAMTIME
subprocess.run(['lua5.1', 'tools/harness_dump.lua', '/tmp/pv_lua', str(FPS), str(frames), '3', window], cwd=ADDON, check=True, env=lenv)
def lua_frame(f):
    return np.clip(render_quads.draw(render_quads.load('/tmp/pv_lua%03d.txt' % (f + 1)), (L, T, Wd, Ht)), 0, 1)

font = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf', 20)
def label(img, text):
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, img.width, 34], fill=(0, 0, 0))
    d.text((12, 6), text, fill=(235, 235, 235), font=font)
    return img

pics = []
for f in range(frames):
    a = Image.fromarray(np.uint8(np.round(np.clip(js_frame(f), 0, 1) * 255)))
    b = Image.fromarray(np.uint8(np.round(lua_frame(f) * 255)))
    if SCALE > 1:
        a = a.resize((Wd * SCALE, Ht * SCALE), Image.NEAREST); b = b.resize((Wd * SCALE, Ht * SCALE), Image.NEAREST)
    w2, h2 = Wd * SCALE, Ht * SCALE
    pair = Image.new('RGB', (w2 * 2 + 12, h2 + 34), (40, 40, 40))
    pair.paste(a, (0, 34)); pair.paste(b, (w2 + 12, 34))
    d = ImageDraw.Draw(pair)
    d.text((12, 6), os.environ.get('LEFT', 'Your Matrix Rain Omni (its own code)'), fill=(235, 235, 235), font=font)
    d.text((w2 + 24, 6), os.environ.get('RIGHT', 'MatrixRainUI in Lua (WoW drawing)'), fill=(235, 235, 235), font=font)
    pics.append(pair)
    if f == 0:
        pair.save(os.path.join(out, 'side-by-side.png'))
        np.save('/tmp/pv_stats.npy', np.array([np.asarray(a)[..., 1].mean(), np.asarray(b)[..., 1].mean()]))
pics[0].save(os.path.join(out, 'side-by-side.gif'), save_all=True, append_images=pics[1:], duration=int(1000 / FPS), loop=0)
print('done', out, np.load('/tmp/pv_stats.npy'))
