#!/usr/bin/env python3
"""Generate all Marquee Roku channel artwork from the master logo.

Usage: python3 tools/gen_assets.py           (everything; needs the logo)
       python3 tools/gen_assets.py --tiles   (the utility and profile tiles)
Reads ~/Downloads/Marqueelogo.PNG, writes into images/.
Palette comes from the desktop build's Theme.qml.
"""
import math
import os
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

BG = (13, 11, 26)        # background
SURF = (26, 21, 37)      # surfaceElevated
PURPLE = (123, 94, 167)  # accentPrimary
GOLD_A = (212, 175, 92)  # titleGradientStart
GOLD_B = (232, 208, 140) # titleGradientMiddle
GOLD_C = (201, 168, 76)  # titleGradientEnd
TXT = (245, 240, 235)    # textPrimary
TXT2 = (155, 143, 176)   # textSecondary
KBG = (20, 14, 40)       # kidsBackground
KACC = (255, 214, 0)     # kidsAccent
KWARM = (255, 128, 77)   # kidsAccentWarm

LOGO_PATH = os.path.expanduser('~/Downloads/Marqueelogo.PNG')
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'images')
FONT = '/usr/share/fonts/liberation/LiberationSans-Bold.ttf'


def load_logo() -> Image.Image:
    logo = Image.open(LOGO_PATH).convert('RGBA')
    return logo.crop(logo.getchannel('A').getbbox())


def gold_text(text: str, size: int, tracking: float = 0.14) -> Image.Image:
    f = ImageFont.truetype(FONT, size)
    widths = [f.getbbox(ch)[2] for ch in text]
    track = int(size * tracking)
    w = sum(widths) + track * (len(text) - 1)
    asc, desc = f.getmetrics()
    h = asc + desc
    mask = Image.new('L', (w, h), 0)
    d = ImageDraw.Draw(mask)
    x = 0
    for ch, cw in zip(text, widths):
        d.text((x, 0), ch, font=f, fill=255)
        x += cw + track
    grad = Image.new('RGBA', (w, h))
    for y in range(h):
        t = y / max(1, h - 1)
        if t < 0.5:
            tt = t / 0.5
            c = tuple(int(GOLD_A[i] + (GOLD_B[i] - GOLD_A[i]) * tt) for i in range(3))
        else:
            tt = (t - 0.5) / 0.5
            c = tuple(int(GOLD_B[i] + (GOLD_C[i] - GOLD_B[i]) * tt) for i in range(3))
        for x2 in range(w):
            grad.putpixel((x2, y), c + (255,))
    out = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    out.paste(grad, (0, 0), mask)
    return out


def glow_padded(img: Image.Image, radius: int, color, strength: float):
    """Blur the alpha on a padded canvas so the glow fades naturally
    instead of clipping at the source image edge."""
    pad = radius * 3
    big = Image.new('RGBA', (img.width + 2 * pad, img.height + 2 * pad), (0, 0, 0, 0))
    big.alpha_composite(img, (pad, pad))
    a = big.getchannel('A').filter(ImageFilter.GaussianBlur(radius))
    g = Image.new('RGBA', big.size, color + (0,))
    g.putalpha(a.point(lambda v: int(v * strength)))
    return g, pad


def tight_bbox(img: Image.Image, thresh: int = 110):
    """Bbox of the solid mark, ignoring the wide soft glow baked into
    the master PNG's alpha (plain getbbox() returns the halo extent)."""
    a = img.getchannel('A').point(lambda v: 255 if v >= thresh else 0)
    return a.getbbox()


def icon(logo: Image.Image) -> None:
    """Channel tile, FHD 540x405 + HD 290x218 downscale.

    Scale and center by the solid mark itself (not the glow halo), keep a
    feathered slice of the baked glow, and dress the card to match the
    splash: gradient base, radial glow, vignette, faint purple keyline.
    """
    w, h = 540, 405
    tb = tight_bbox(logo)
    pad_x = int((tb[2] - tb[0]) * 0.16)
    pad_y = int((tb[3] - tb[1]) * 0.16)
    crop = (max(0, tb[0] - pad_x), max(0, tb[1] - pad_y),
            min(logo.width, tb[2] + pad_x), min(logo.height, tb[3] + pad_y))
    lm = logo.crop(crop)

    # feather the crop edge so the sliced glow fades out instead of seaming
    fw = max(6, int(min(lm.size) * 0.07))
    fm = Image.new('L', lm.size, 0)
    ImageDraw.Draw(fm).rectangle([fw, fw, lm.width - fw - 1, lm.height - fw - 1], fill=255)
    fm = fm.filter(ImageFilter.GaussianBlur(int(fw * 0.6)))
    lm.putalpha(ImageChops.multiply(lm.getchannel('A'), fm))

    # scale so the mark (not the halo) stands 74% of the card height
    mark_h = tb[3] - tb[1]
    scale = (h * 0.74) / mark_h
    lm = lm.resize((int(lm.width * scale), int(lm.height * scale)), Image.LANCZOS)
    mcx = ((tb[0] + tb[2]) / 2 - crop[0]) * scale
    mcy = ((tb[1] + tb[3]) / 2 - crop[1]) * scale

    # card base: vertical gradient
    img = Image.new('RGBA', (w, h))
    top, bot = (23, 18, 38), (11, 9, 22)
    for y in range(h):
        t = y / (h - 1)
        c = tuple(int(top[i] + (bot[i] - top[i]) * t) for i in range(3))
        ImageDraw.Draw(img).line([(0, y), (w, y)], fill=c + (255,))

    # wide radial glow behind the mark
    gl = Image.new('L', (w, h), 0)
    gr = int(h * 0.52)
    cx, cy = int(w * 0.5), int(h * 0.46)
    ImageDraw.Draw(gl).ellipse([cx - gr, cy - int(gr * 0.85), cx + gr, cy + int(gr * 0.85)], fill=255)
    gl = gl.filter(ImageFilter.GaussianBlur(int(h * 0.18)))
    glayer = Image.new('RGBA', (w, h), PURPLE + (0,))
    glayer.putalpha(gl.point(lambda v: int(v * 0.30)))
    img.alpha_composite(glayer)

    # mark drop glow + mark, centered on the mark's own center
    dg, pad = glow_padded(lm, int(h * 0.09), PURPLE, 0.4)
    px = int(w * 0.5 - mcx)
    py = int(h * 0.47 - mcy)
    img.alpha_composite(dg, (px - pad, py - pad))
    img.alpha_composite(lm, (px, py))

    # vignette
    ell = Image.new('L', (w, h), 0)
    ImageDraw.Draw(ell).ellipse([-int(w * 0.25), -int(h * 0.35), int(w * 1.25), int(h * 1.35)], fill=255)
    ell = ell.filter(ImageFilter.GaussianBlur(int(w * 0.12)))
    dark = Image.new('RGBA', (w, h), (0, 0, 0, 255))
    dark.putalpha(ImageChops.invert(ell).point(lambda v: int(v * 0.35)))
    img.alpha_composite(dark)

    # keyline
    ImageDraw.Draw(img).rectangle([1, 1, w - 2, h - 2], outline=PURPLE + (80,), width=2)

    img.convert('RGB').save(os.path.join(OUT, 'icon_fhd.png'))
    img.resize((290, 218), Image.LANCZOS).convert('RGB').save(os.path.join(OUT, 'icon_hd.png'))


def splash(w: int, h: int, name: str, logo: Image.Image) -> None:
    """Logo + wordmark, vertically centered as a block. No tagline."""
    s = Image.new('RGBA', (w, h), BG + (255,))
    k = h / 720.0
    lw = int(280 * k)
    lm = logo.resize((lw, int(lw * logo.height / logo.width)), Image.LANCZOS)
    wm = gold_text('MARQUEE', int(72 * k), 0.22)
    gap = int(45 * k)
    block = lm.height + gap + wm.height
    top = (h - block) // 2
    gl, pad = glow_padded(lm, int(30 * k), PURPLE, 0.5)
    s.alpha_composite(gl, (w // 2 - lm.width // 2 - pad, top - pad))
    s.alpha_composite(lm, (w // 2 - lm.width // 2, top))
    s.alpha_composite(wm, (w // 2 - wm.width // 2, top + lm.height + gap))
    s.convert('RGB').save(os.path.join(OUT, name))


def wordmark() -> None:
    """Header brand: gold MARQUEE text only."""
    wm = gold_text('MARQUEE', 40, 0.20)
    wm.save(os.path.join(OUT, 'wordmark.png'))
    print('wordmark:', wm.size)


UTIL_W, UTIL_H = 170, 96       # pinned utility row tiles
PICK_W, PICK_H = 196, 264       # profile picker tiles


def util_tile(border, draw_icon, label: str | None, base=SURF) -> Image.Image:
    """A compact utility-row tile: icon on the left, label on the right.
    A tile with no label leaves the right side to the label the channel
    draws itself (the profile switch shows the active profile's name)."""
    t = Image.new('RGBA', (UTIL_W, UTIL_H), base + (255,))
    d = ImageDraw.Draw(t)
    d.rectangle([0, 0, UTIL_W - 1, UTIL_H - 1], outline=border + (255,), width=3)
    draw_icon(d, 32, UTIL_H // 2)
    if label:
        f = ImageFont.truetype(FONT, 19)
        words = label.split(' ')
        lines = [label] if d.textlength(label, font=f) <= 100 else [' '.join(words[:-1]), words[-1]]
        y = UTIL_H // 2 - (len(lines) * 24) // 2
        for ln in lines:
            d.text((60, y), ln, font=f, fill=TXT + (255,))
            y += 24
    return t


def icon_search(d, cx, cy):
    d.ellipse([cx - 14, cy - 16, cx + 8, cy + 6], outline=GOLD_B + (255,), width=5)
    d.line([cx + 5, cy + 3, cx + 17, cy + 15], fill=GOLD_B + (255,), width=6)


def icon_shuffle(d, cx, cy):
    for (x, y) in [(0, -14), (-12, 0), (12, 0), (-12, 14), (12, 14)]:
        d.ellipse([cx + x - 5, cy + y - 5 - 4, cx + x + 5, cy + y + 5 - 4], fill=GOLD_B + (255,))


def icon_home(d, cx, cy):
    d.polygon([(cx - 18, cy - 2), (cx, cy - 18), (cx + 18, cy - 2)], fill=GOLD_B + (255,))
    d.rectangle([cx - 12, cy - 2, cx + 12, cy + 16], fill=GOLD_B + (255,))
    d.rectangle([cx - 4, cy + 5, cx + 4, cy + 16], fill=SURF + (255,))


def icon_movies(d, cx, cy):
    d.rectangle([cx - 16, cy - 14, cx + 16, cy + 14], outline=GOLD_B + (255,), width=4)
    for y in (-9, 0, 9):
        d.rectangle([cx - 13, cy + y - 2, cx - 9, cy + y + 2], fill=GOLD_B + (255,))
        d.rectangle([cx + 9, cy + y - 2, cx + 13, cy + y + 2], fill=GOLD_B + (255,))


def icon_tv(d, cx, cy):
    d.rectangle([cx - 18, cy - 12, cx + 18, cy + 12], outline=GOLD_B + (255,), width=4)
    d.line([cx - 8, cy + 18, cx + 8, cy + 18], fill=GOLD_B + (255,), width=4)


def icon_settings(d, cx, cy):
    """A gear: eight square teeth round a ring with a hole."""
    for k in range(8):
        a = k * math.pi / 4
        pts = []
        for along, across in ((11, -4.5), (19, -4.5), (19, 4.5), (11, 4.5)):
            pts.append((cx + along * math.cos(a) - across * math.sin(a), cy + along * math.sin(a) + across * math.cos(a)))
        d.polygon(pts, fill=GOLD_B + (255,))
    d.ellipse([cx - 14, cy - 14, cx + 14, cy + 14], fill=GOLD_B + (255,))
    d.ellipse([cx - 6, cy - 6, cx + 6, cy + 6], fill=SURF + (255,))


def icon_person(d, cx, cy, color=GOLD_B, scale=1.0):
    r = int(9 * scale)
    d.ellipse([cx - r, cy - int(20 * scale), cx + r, cy - int(2 * scale)], fill=color + (255,))
    d.pieslice([cx - int(18 * scale), cy + int(2 * scale), cx + int(18 * scale), cy + int(38 * scale)], 180, 360, fill=color + (255,))


def icon_plus(d, cx, cy, color=GOLD_B, scale=1.0):
    a, b = int(22 * scale), int(5 * scale)
    d.rectangle([cx - a, cy - b, cx + a, cy + b], fill=color + (255,))
    d.rectangle([cx - b, cy - a, cx + b, cy + a], fill=color + (255,))


def picker_tile(base, border, draw_icon) -> Image.Image:
    """A profile picker tile; the channel draws the name along the bottom."""
    t = Image.new('RGBA', (PICK_W, PICK_H), base + (255,))
    d = ImageDraw.Draw(t)
    d.rectangle([0, 0, PICK_W - 1, PICK_H - 1], outline=border + (255,), width=3)
    draw_icon(d)
    return t


def tiles() -> None:
    save = lambda img, name: img.convert('RGB').save(os.path.join(OUT, name))
    save(util_tile(PURPLE, icon_search, 'Search'), 'tile-search.png')
    save(util_tile(PURPLE, icon_shuffle, 'Play Something'), 'tile-shuffle.png')
    save(util_tile(PURPLE, icon_home, 'Home'), 'tile-home.png')
    save(util_tile(PURPLE, icon_movies, 'Movies'), 'tile-movies.png')
    save(util_tile(PURPLE, icon_tv, 'TV Shows'), 'tile-tv.png')
    save(util_tile(PURPLE, icon_settings, 'Settings'), 'tile-settings.png')
    save(util_tile(GOLD_C, icon_person, None), 'tile-profile.png')
    save(util_tile(KACC, lambda d, cx, cy: icon_person(d, cx, cy, KACC), None, base=KBG), 'tile-profile-kids.png')
    save(picker_tile(SURF, PURPLE, lambda d: icon_person(d, PICK_W // 2, 110, GOLD_B, 2.4)), 'pick-profile.png')
    save(picker_tile(KBG, KACC, lambda d: icon_person(d, PICK_W // 2, 110, KACC, 2.4)), 'pick-profile-kids.png')
    save(picker_tile(SURF, TXT2, lambda d: icon_plus(d, PICK_W // 2, 110, TXT2, 1.6)), 'pick-add.png')


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    if '--tiles' in sys.argv:
        # The tiles need no logo, so they can be redrawn anywhere.
        tiles()
        return
    logo = load_logo()
    icon(logo)
    splash(1280, 720, 'splash_hd.png', logo)
    splash(1920, 1080, 'splash_fhd.png', logo)
    wordmark()
    tiles()
    print('done:', sorted(os.listdir(OUT)))


if __name__ == '__main__':
    main()
