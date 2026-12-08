"""Home screen title art for Run & Raid.

Writes assets/images/ui/title_wordmark.png: RUN & over RAID, built like the game's
flat pastel buttons. Each letter is a chunky flat face sitting on a darker
"lip" (the same face-over-lip look as the buttons), wrapped in the navy
outline used across the UI, with a playful bounce and tilt per letter. The
"&" sits in a pink button-style badge. No gloss, no white lines.
"""
import os

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
OUT = os.path.join(ROOT, 'assets', 'images', 'ui', 'title_wordmark.png')
FONT = os.path.join(ROOT, 'assets', 'fonts', 'Fredoka.ttf')

NAVY = (59, 63, 143)  # Pastel.navy
SHADOW = (32, 30, 92)
# (face top, face bottom, lip) per word, from the pastel button palette.
WHITE = ((255, 255, 255), (233, 232, 251), (190, 186, 238))
GOLD = ((255, 226, 110), (255, 190, 52), (222, 128, 24))
PINK = ((255, 134, 172), (248, 111, 156), (200, 69, 122))

SS = 3  # supersampling
SIZE = 150 * SS  # cap height drives everything else
LIP = int(SIZE * .085)
STROKE = int(SIZE * .095)


def _font(scale=1.0):
    f = ImageFont.truetype(FONT, int(SIZE * scale))
    f.set_variation_by_name('Bold')
    return f


def _solid(size, color, alpha):
    img = Image.new('RGBA', size, (*color, 0))
    img.putalpha(alpha)
    return img


def _vertical(size, top, bottom, alpha):
    w, h = size
    col = Image.new('RGB', (1, h))
    for y in range(h):
        t = y / max(1, h - 1)
        col.putpixel((0, y), tuple(int(top[k] + (bottom[k] - top[k]) * t) for k in range(3)))
    img = col.resize((w, h)).convert('RGBA')
    img.putalpha(alpha)
    return img


def letter(ch, colors, angle, scale=1.0):
    """One letter as (outline layer, face layer), same size, centred."""
    f = _font(scale)
    l, t, r, b = f.getbbox(ch)
    pad = STROKE * 2 + LIP
    w, h = r - l + pad * 2, b - t + pad * 2
    org = (pad - l, pad - t)

    def mask(dy=0, stroke=0):
        m = Image.new('L', (w, h), 0)
        ImageDraw.Draw(m).text((org[0], org[1] + dy), ch, font=f, fill=255, stroke_width=stroke)
        return m

    face = mask()
    lip = mask(LIP)
    body = ImageChops.lighter(face, lip)
    outline = ImageChops.lighter(mask(0, STROKE), mask(LIP, STROKE))
    shadow = mask(LIP + STROKE // 2, STROKE).filter(ImageFilter.GaussianBlur(STROKE * .45))

    top, bottom, lipc = colors
    back = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    back.alpha_composite(_solid((w, h), SHADOW, shadow.point(lambda v: v * 55 // 100)))
    back.alpha_composite(_solid((w, h), NAVY, outline))
    front = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    front.alpha_composite(_solid((w, h), lipc, body))
    box = face.getbbox()
    grad = Image.new('L', (w, h), 0)
    grad.paste(face.crop(box), box[:2])
    front.alpha_composite(_vertical((w, h), top, bottom, grad))
    # Rotate around the centre; both layers stay aligned.
    return (back.rotate(angle, Image.BICUBIC, expand=True),
            front.rotate(angle, Image.BICUBIC, expand=True))


def badge(ch, colors):
    """The '&' on a round pink badge with the button lip under it."""
    top, bottom, lipc = colors
    r = int(SIZE * .43)
    pad = STROKE * 2 + LIP * 2
    d = r * 2 + pad * 2
    back = Image.new('RGBA', (d, d), (0, 0, 0, 0))
    front = Image.new('RGBA', (d, d), (0, 0, 0, 0))
    c = d // 2
    sh = Image.new('L', (d, d), 0)
    ImageDraw.Draw(sh).ellipse((c - r - STROKE, c - r - STROKE + LIP + STROKE // 2, c + r + STROKE, c + r + STROKE + LIP + STROKE // 2), fill=140)
    back.alpha_composite(_solid((d, d), SHADOW, sh.filter(ImageFilter.GaussianBlur(STROKE * .45))))
    ol = Image.new('L', (d, d), 0)
    dr = ImageDraw.Draw(ol)
    dr.ellipse((c - r - STROKE, c - r - STROKE, c + r + STROKE, c + r + STROKE + LIP), fill=255)
    back.alpha_composite(_solid((d, d), NAVY, ol))
    lipm = Image.new('L', (d, d), 0)
    ImageDraw.Draw(lipm).ellipse((c - r, c - r + LIP, c + r, c + r + LIP), fill=255)
    front.alpha_composite(_solid((d, d), lipc, lipm))
    fm = Image.new('L', (d, d), 0)
    ImageDraw.Draw(fm).ellipse((c - r, c - r, c + r, c + r), fill=255)
    front.alpha_composite(_vertical((d, d), top, bottom, fm))
    f = _font(.62)
    l, t, rr, b = f.getbbox(ch)
    pos = (c - (l + rr) / 2, c - (t + b) / 2 - LIP * .2)
    amp = Image.new('L', (d, d), 0)
    ImageDraw.Draw(amp).text(pos, ch, font=f, fill=255, stroke_width=int(STROKE * .55))
    front.alpha_composite(_solid((d, d), NAVY, amp))
    amp = Image.new('L', (d, d), 0)
    ImageDraw.Draw(amp).text(pos, ch, font=f, fill=255)
    front.alpha_composite(_solid((d, d), (255, 255, 255), amp))
    return back.rotate(-6, Image.BICUBIC, expand=True), front.rotate(-6, Image.BICUBIC, expand=True)


def _trim(pair):
    back, front = pair
    box = back.getbbox()
    return back.crop(box), front.crop(box)


def _row(spec, overlap):
    """Lays glyphs side by side; outlines overlap so the word reads as one.

    Returns the row's (outline layer, face layer)."""
    glyphs = [(_trim(pair), bounce) for pair, bounce in spec]
    W = sum(b.width for (b, _), _ in glyphs) - overlap * (len(glyphs) - 1)
    H = max(b.height for (b, _), _ in glyphs) + int(SIZE * .25)
    back_layer = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    front_layer = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    x = 0
    for (back, front), bounce in glyphs:
        y = int(H / 2 - back.height / 2 + SIZE * bounce)
        back_layer.alpha_composite(back, (x, y))
        front_layer.alpha_composite(front, (x, y))
        x += back.width - overlap
    return back_layer, front_layer


def wordmark():
    """RUN & on top, a bigger gold RAID under it, hopping like a crowd."""
    overlap = int(STROKE * 1.1)
    top = _row([
        (letter('R', WHITE, 5), .00),
        (letter('U', WHITE, -3), -.05),
        (letter('N', WHITE, 4), .02),
        (badge('&', PINK), .04),
    ], overlap)
    bottom = _row([
        (letter('R', GOLD, -5, 1.3), -.02),
        (letter('A', GOLD, 3, 1.3), .04),
        (letter('I', GOLD, -4, 1.3), -.04),
        (letter('D', GOLD, 5, 1.3), .02),
    ], overlap)
    W = max(top[0].width, bottom[0].width)
    gap = int(SIZE * .30)
    H = top[0].height + bottom[0].height - gap
    back_layer = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    front_layer = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    ty = 0
    by = top[0].height - gap
    # RAID's outline goes under RUN's faces so the lines lock together.
    back_layer.alpha_composite(bottom[0], ((W - bottom[0].width) // 2, by))
    back_layer.alpha_composite(top[0], ((W - top[0].width) // 2, ty))
    front_layer.alpha_composite(bottom[1], ((W - bottom[1].width) // 2, by))
    front_layer.alpha_composite(top[1], ((W - top[1].width) // 2, ty))
    back_layer.alpha_composite(front_layer)
    out = back_layer.crop(back_layer.getbbox())
    return out.resize((out.width // SS, out.height // SS), Image.LANCZOS)


def main():
    img = wordmark()
    img.save(OUT, optimize=True)
    print('title_wordmark', img.size)


if __name__ == '__main__':
    main()
