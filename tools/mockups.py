"""Mock-ups of Blizzard windows, before and after, with MatrixRainUI's rain
as the harness draws it. The window furniture here (slots, text, the
character's outline, borders) is drawn by this script as stand-ins: it is
not the game's art. usage: python3 -I tools/mockups.py <outdir> <frames>"""
import os, subprocess, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import render_quads
out, frames = sys.argv[1], int(sys.argv[2])
os.makedirs(out, exist_ok=True)
K = 1080 / 768
WINDOWS = {  # name: x, y, w, h in UI units
    'CharacterFrame': (40, 80, 384, 512),
    'SpellBookFrame': (470, 80, 540, 540),
    'ContainerFrame1': (1140, 330, 180, 240),
    'GameMenuFrame': (1080, 80, 195, 230),
}
spec = ['%s:%d:%d:%d:%d' % ((n,) + v) for n, v in WINDOWS.items()]
subprocess.run(['lua5.1', 'tools/harness_dump.lua', '/tmp/mkf_', '30', str(frames), '3'] + spec, cwd=os.path.join(HERE, '..'), check=True)

F = '/usr/share/fonts/truetype/dejavu/'
font = ImageFont.truetype(F + 'DejaVuSans.ttf', 17)
small = ImageFont.truetype(F + 'DejaVuSans.ttf', 14)
bold = ImageFont.truetype(F + 'DejaVuSans-Bold.ttf', 18)
GOLD, WHITE, INK, LIGHT = (255, 209, 0), (240, 240, 240), (60, 38, 16), (224, 224, 224)

def px(name):
    x, y, w, h = WINDOWS[name]
    return int(round(x * K)), int(round(y * K)), int(round(w * K)), int(round(h * K))

def parchment(w, h, seed):
    rng = np.random.RandomState(seed)
    base = np.zeros((h, w, 3), np.float32) + np.array([148, 118, 76], np.float32)
    noise = rng.rand(h // 8 + 1, w // 8 + 1).astype(np.float32)
    noise = np.asarray(Image.fromarray(np.uint8(noise * 255)).resize((w, h), Image.BICUBIC), np.float32) / 255
    img = base * (0.8 + 0.3 * noise[..., None])
    return Image.fromarray(np.uint8(np.clip(img, 0, 255)))

def border(d, w, h):
    d.rectangle([0, 0, w - 1, h - 1], outline=(120, 120, 120), width=4)
    d.rectangle([4, 4, w - 5, h - 5], outline=(55, 55, 55), width=2)

def slot(d, x, y, s, filled=True):
    d.rectangle([x, y, x + s, y + s], fill=(26, 26, 30), outline=(150, 150, 150), width=2)
    if filled:
        d.rectangle([x + 6, y + 6, x + s - 6, y + s - 6], fill=(70, 90, 120))
        d.polygon([(x + 10, y + s - 10), (x + s // 2, y + 10), (x + s - 10, y + s - 10)], fill=(150, 160, 175))

def furniture(name, img, after):
    """Draw the window's controls and text on img (window-sized)."""
    d = ImageDraw.Draw(img)
    w, h = img.size
    ink = LIGHT if after else INK
    if not after or True:
        border(d, w, h)
    if name == 'CharacterFrame':
        d.ellipse([10, 6, 76, 72], fill=(40, 40, 40), outline=(150, 150, 150), width=3)
        d.text((w // 2, 22), 'El jefe', fill=GOLD, font=bold, anchor='mm')
        d.text((w // 2, 48), 'Level 60 Warlock', fill=WHITE, font=small, anchor='mm')
        s = 52
        for i in range(8):
            slot(d, 22, 100 + i * (s + 6), s)
            slot(d, w - 22 - s, 100 + i * (s + 6), s)
        # the 3D character: an outline stands in for the model
        cx = w // 2
        fig = Image.new('L', (w, h), 0)
        fd = ImageDraw.Draw(fig)
        fd.ellipse([cx - 32, 140, cx + 32, 210], fill=255)
        fd.polygon([(cx - 70, 225), (cx + 70, 225), (cx + 52, 430), (cx - 52, 430)], fill=255)
        fd.polygon([(cx - 48, 430), (cx - 6, 430), (cx - 14, 515), (cx - 48, 515)], fill=255)
        fd.polygon([(cx + 6, 430), (cx + 48, 430), (cx + 48, 515), (cx + 14, 515)], fill=255)
        fd.polygon([(cx - 70, 225), (cx - 100, 400), (cx - 82, 405), (cx - 58, 260)], fill=255)
        fd.polygon([(cx + 70, 225), (cx + 100, 400), (cx + 82, 405), (cx + 58, 260)], fill=255)
        shade = Image.new('RGB', (w, h), (82, 64, 104))
        img.paste(shade, (0, 0), fig)
        d.text((cx, 530), 'character model', fill=(200, 200, 210), font=small, anchor='mm')
        for i, (k, v) in enumerate([('Strength', '48'), ('Agility', '52'), ('Stamina', '164'), ('Intellect', '212'), ('Spirit', '131')]):
            d.text((100, 556 + i * 20), k, fill=ink if after else INK, font=small)
            d.text((w - 100, 556 + i * 20), v, fill=WHITE, font=small, anchor='ra')
        for i, t in enumerate(['Character', 'Reputation', 'Skills']):
            d.rectangle([20 + i * 130, h - 34, 140 + i * 130, h - 6], fill=(40, 40, 40), outline=(150, 150, 150), width=2)
            d.text((80 + i * 130, h - 20), t, fill=GOLD, font=small, anchor='mm')
    elif name == 'SpellBookFrame':
        d.text((w // 2, 24), 'Spellbook', fill=GOLD, font=bold, anchor='mm')
        spells = ['Shadow Bolt', 'Immolate', 'Corruption', 'Curse of Agony', 'Fear', 'Death Coil',
                  'Drain Life', 'Life Tap', 'Summon Infernal', 'Soul Fire', 'Searing Pain', 'Howl of Terror']
        for i, sp in enumerate(spells):
            col, row = i % 2, i // 2
            x, y = 50 + col * 380, 80 + row * 110
            slot(d, x, y, 56)
            d.text((x + 68, y + 12), sp, fill=GOLD, font=font)
            d.text((x + 68, y + 36), 'Rank %d' % (1 + i % 4), fill=ink, font=small)
        d.text((w // 2, h - 30), 'Page 1', fill=ink, font=small, anchor='mm')
    elif name == 'ContainerFrame1':
        d.text((w // 2, 20), 'Backpack', fill=WHITE, font=font, anchor='mm')
        s = 52
        for i in range(16):
            slot(d, 16 + (i % 4) * (s + 6), 50 + (i // 4) * (s + 6), s, filled=i % 3 != 2)
        d.text((w - 16, h - 22), '12g 40s 7c', fill=WHITE, font=small, anchor='ra')
    elif name == 'GameMenuFrame':
        d.text((w // 2, 22), 'Game Menu', fill=GOLD, font=bold, anchor='mm')
        for i, t in enumerate(['Options', 'Macros', 'AddOns', 'Log Out', 'Exit Game', 'Return to Game']):
            y = 54 + i * 44
            d.rectangle([24, y, w - 24, y + 32], fill=(120, 20, 16), outline=(200, 160, 60), width=2)
            d.text((w // 2, y + 16), t, fill=GOLD, font=font, anchor='mm')
    return img

def world(w, h):
    y = np.linspace(0, 1, h)[:, None, None]
    sky = np.array([70, 92, 120]) * (1 - y) + np.array([46, 60, 40]) * y
    img = np.broadcast_to(sky, (h, w, 3)).astype(np.float32)
    return Image.fromarray(np.uint8(img))

def rain(f, name):
    x, y, w, h = px(name)
    sc = render_quads.draw(render_quads.load('/tmp/mkf_%03d.txt' % (f + 1)), (x, y, w, h))
    return Image.fromarray(np.uint8(np.round(np.clip(sc, 0, 1) * 255)))

M = 30
def framed(name, inner):
    x, y, w, h = px(name)
    bg = world(w + 2 * M, h + 2 * M)
    bg.paste(inner, (M, M))
    return bg

for name in WINDOWS:
    x, y, w, h = px(name)
    before = furniture(name, parchment(w, h, 7), after=False)
    framed(name, before).save(os.path.join(out, '%s-before.png' % name))
    pics = [framed(name, furniture(name, rain(f, name), after=True)) for f in range(frames)]
    pics[0].save(os.path.join(out, '%s-after.png' % name))
    if frames > 1:
        pics[0].save(os.path.join(out, '%s-after.gif' % name), save_all=True, append_images=pics[1:], duration=33, loop=0)
print('done')
