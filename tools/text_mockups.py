"""Quest and gossip windows before and after 0.2.1's readable text.
Before: 0.2.0 (dark parchment ink on black, rain at full behind it).
After: 0.2.1 (ink lightened with its hue kept, black shadow, rain dim behind
text). The rain is the harness's own drawing of each version; the window
furniture and words are stand-ins drawn by this script, not the game's art.
usage: python3 -I tools/text_mockups.py <outdir> <before addon dir> <after addon dir> <frames>"""
import colorsys, os, subprocess, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont
HERE = os.path.dirname(os.path.abspath(__file__))
out, BEFORE, AFTER, frames = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
os.makedirs(out, exist_ok=True)
K = 1080 / 768
INK = (0.18, 0.12, 0.06)
BLACK = (0.0, 0.0, 0.0)

WINDOWS = {'QuestFrame': (40, 80, 384, 512), 'GossipFrame': (470, 80, 384, 512)}
# x, y, w, h (UI units from the window's top-left), lines, text, style, ink
TEXT = {
    'QuestFrame': [
        (30, 70, 324, 22, 1, 'The Restless Boars', 'title', BLACK),
        (30, 100, 324, 150, 7, 'The boars in the hills have grown bold, El jefe. They trample the fields and charge '
         'anyone who comes near the farm. Thin their numbers and bring me eight tusks so the farmers '
         'can work in peace.', 'body', INK),
        (30, 262, 324, 20, 1, 'Quest Objectives', 'title', BLACK),
        (30, 288, 324, 40, 2, 'Bring 8 Boar Tusks to Farmer Ellis at the mill.', 'body', INK),
        (30, 340, 324, 20, 1, 'Rewards', 'title', BLACK),
        (30, 366, 324, 20, 1, 'You will also receive: 25 silver', 'body', INK),
    ],
    'GossipFrame': [
        (30, 70, 324, 110, 5, 'Well met, traveler. The road east is dangerous after dark. If you have business '
         'in town, see to it before the lamps are lit.', 'body', INK),
        (54, 200, 300, 20, 1, 'The Restless Boars', 'option', INK),
        (54, 226, 300, 20, 1, 'Lost at the Mill', 'option', INK),
        (54, 252, 300, 20, 1, 'What do you have for sale?', 'option', INK),
        (54, 278, 300, 20, 1, 'I would like to stay here.', 'option', INK),
    ],
}
ICONS = {'GossipFrame': [(30, 200, '!'), (30, 226, '?'), (30, 252, 'bag'), (30, 278, 'bubble')]}


def light(r, g, b):
    """Windows.light: lightness 0.86, saturation at most 0.40, hue kept."""
    h, l, s = colorsys.rgb_to_hls(r, g, b)
    return colorsys.hls_to_rgb(h, 0.86, min(s, 0.40))


def dump(addon, prefix):
    spec = ['%s:%d:%d:%d:%d' % ((n,) + v) for n, v in WINDOWS.items()]
    text = ';'.join('%s:%d:%d:%d:%d:%d' % (n, t[0], t[1], t[2], t[3], t[4]) for n, ts in TEXT.items() for t in ts)
    env = dict(os.environ, MRUI_TEXT=text)
    subprocess.run(['lua5.1', 'tools/harness_dump.lua', prefix, '30', str(frames), '3'] + spec, cwd=addon, check=True, env=env)


sys.path.insert(0, HERE)
import render_quads  # noqa: E402  (both versions use the 0.2.0 glyph atlas)
dump(BEFORE, '/tmp/txb_')
dump(AFTER, '/tmp/txa_')

F = '/usr/share/fonts/truetype/dejavu/'
FONTS = {'title': ImageFont.truetype(F + 'DejaVuSerif-Bold.ttf', 22), 'body': ImageFont.truetype(F + 'DejaVuSerif.ttf', 18),
         'option': ImageFont.truetype(F + 'DejaVuSerif.ttf', 18)}
small = ImageFont.truetype(F + 'DejaVuSans.ttf', 14)
bold = ImageFont.truetype(F + 'DejaVuSans-Bold.ttf', 18)
label_font = ImageFont.truetype(F + 'DejaVuSans.ttf', 20)
GOLD, WHITE = (255, 209, 0), (240, 240, 240)


def px(name):
    x, y, w, h = WINDOWS[name]
    return int(round(x * K)), int(round(y * K)), int(round(w * K)), int(round(h * K))


def wrap(d, text, font, width):
    lines, line = [], ''
    for word in text.split():
        trial = (line + ' ' + word).strip()
        if d.textlength(trial, font=font) <= width:
            line = trial
        else:
            lines.append(line)
            line = word
    lines.append(line)
    return lines


def furniture(name, img, after):
    d = ImageDraw.Draw(img)
    w, h = img.size
    d.rectangle([0, 0, w - 1, h - 1], outline=(120, 120, 120), width=4)
    d.rectangle([4, 4, w - 5, h - 5], outline=(55, 55, 55), width=2)
    d.ellipse([10, 6, 76, 72], fill=(40, 40, 40), outline=(150, 150, 150), width=3)
    d.text((w // 2 + 20, 24), 'Farmer Ellis', fill=WHITE, font=bold, anchor='mm')
    for x, y, wd, ht, lines, text, style, ink in TEXT[name]:
        font = FONTS[style]
        col = light(*ink) if after else ink
        fill = tuple(int(round(c * 255)) for c in col)
        X, Y = int(round(x * K)), int(round(y * K))
        for i, line in enumerate(wrap(d, text, font, wd * K)):
            yy = Y + i * 26
            if after:
                d.text((X + 1, yy + 1), line, fill=(0, 0, 0), font=font)
            d.text((X, yy), line, fill=fill, font=font)
    for x, y, kind in ICONS.get(name, []):
        X, Y = int(round(x * K)), int(round(y * K))
        if kind in ('!', '?'):
            d.text((X + 10, Y + 13), kind, fill=(255, 210, 20), font=bold, anchor='mm', stroke_width=2, stroke_fill=(40, 25, 0))
        elif kind == 'bag':
            d.rectangle([X + 2, Y + 8, X + 20, Y + 24], fill=(150, 110, 60), outline=(60, 40, 20), width=2)
        else:
            d.ellipse([X + 1, Y + 4, X + 21, Y + 20], fill=(230, 230, 230), outline=(60, 60, 60), width=2)
    if name == 'QuestFrame':
        for i, t in enumerate(['Accept', 'Decline']):
            x0 = 30 + i * (w - 200)
            d.rectangle([x0, h - 46, x0 + 140, h - 14], fill=(120, 20, 16), outline=(200, 160, 60), width=2)
            d.text((x0 + 70, h - 30), t, fill=GOLD, font=small, anchor='mm')
    return img


def rain(prefix, f, name):
    x, y, w, h = px(name)
    sc = render_quads.draw(render_quads.load('%s%03d.txt' % (prefix, f + 1)), (x, y, w, h))
    return Image.fromarray(np.uint8(np.round(np.clip(sc, 0, 1) * 255)))


def label(img, text):
    pad = Image.new('RGB', (img.width, img.height + 40), (0, 0, 0))
    pad.paste(img, (0, 40))
    ImageDraw.Draw(pad).text((12, 8), text, fill=(235, 235, 235), font=label_font)
    return pad


sheet_rows = []
for name in WINDOWS:
    b = furniture(name, rain('/tmp/txb_', 0, name), after=False)
    a = furniture(name, rain('/tmp/txa_', 0, name), after=True)
    b.save(os.path.join(out, '%s-before.png' % name))
    a.save(os.path.join(out, '%s-after.png' % name))
    sheet_rows.append((label(b, '%s  before (0.2.0)' % name), label(a, '%s  after (0.2.1)' % name)))
    if frames > 1 and name == 'QuestFrame':
        pics = [furniture(name, rain('/tmp/txa_', f, name), after=True) for f in range(frames)]
        pics[0].save(os.path.join(out, '%s-after.gif' % name), save_all=True, append_images=pics[1:], duration=33, loop=0)

# close-up of the quest text, 2x, pixels kept square
x, y, w, h = int(30 * K), int(96 * K), int(240 * K), int(110 * K)
for tag in ('before', 'after'):
    img = Image.open(os.path.join(out, 'QuestFrame-%s.png' % tag)).crop((x, y, x + w, y + h))
    img.resize((w * 2, h * 2), Image.NEAREST).save(os.path.join(out, 'quest-closeup-%s.png' % tag))

gap = 16
W = sum(im.width for im in sheet_rows[0]) + gap
H = sum(r[0].height for r in sheet_rows) + gap
sheet = Image.new('RGB', (W, H), (20, 20, 20))
yy = 0
for b, a in sheet_rows:
    sheet.paste(b, (0, yy)); sheet.paste(a, (b.width + gap, yy)); yy += b.height + gap
sheet.save(os.path.join(out, 'before-after.png'))
print('done')
