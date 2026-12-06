"""Build Running Master's Android launcher layers from the supplied runner art."""

import json
from math import hypot
from pathlib import Path

from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[2]
ASSETS = ROOT / 'assets/generated'
RES = ROOT / 'android/app/src/main/res'
SIZE = 432


def build_icon():
    clips = json.loads((ASSETS / 'metadata/animations.json').read_text())['clips']
    skin = clips['skin_classic']
    x, y, w, h = skin['frames'][0]
    with Image.open(ASSETS / skin['atlas']) as atlas:
        runner = atlas.crop((x, y, x + w, y + h)).convert('RGBA')
    runner = runner.crop(runner.getchannel('A').getbbox())
    runner.thumbnail((207, 218), Image.Resampling.LANCZOS)

    background = Image.new('RGBA', (SIZE, SIZE))
    pixels = background.load()
    for y in range(SIZE):
        for x in range(SIZE):
            glow = max(0.0, 1.0 - hypot(x - 176, y - 117) / 370)
            pixels[x, y] = (round(12 + glow * 25), round(83 + glow * 113),
                            round(171 + glow * 84), 255)
    draw = ImageDraw.Draw(background)
    draw.polygon([(150, 256), (285, 256), (432, 432), (0, 432)], fill='#B19AE5')
    draw.line([(150, 258), (0, 432)], fill='#FFC928', width=9)
    draw.line([(285, 258), (432, 432)], fill='#FFC928', width=9)
    foreground = Image.new('RGBA', background.size)
    foreground.alpha_composite(runner, ((SIZE - runner.width) // 2, 123))

    crown = ImageDraw.Draw(foreground)
    crown.polygon([(176, 112), (165, 75), (188, 87), (215, 65),
                   (241, 87), (265, 75), (254, 112)], fill='#FFC928',
                  outline='#FFF2A9', width=4)
    crown.rounded_rectangle((176, 107, 254, 120), 5, fill='#FFAD17',
                            outline='#FFF2A9', width=3)
    monochrome = Image.new('RGBA', background.size, 'white')
    monochrome.putalpha(foreground.getchannel('A'))
    flattened = Image.alpha_composite(background, foreground)
    graphics = {
        'ic_launcher.png': flattened.crop((36, 36, 396, 396)),
        'ic_launcher_background.png': background,
        'ic_launcher_foreground.png': foreground,
        'ic_launcher_monochrome.png': monochrome,
    }
    for folder in RES.glob('mipmap-*'):
        for name, graphic in graphics.items():
            path = folder / name
            if path.is_file():
                with Image.open(path) as current:
                    dimensions = current.size
                graphic.resize(dimensions, Image.Resampling.LANCZOS).save(path)


if __name__ == '__main__':
    build_icon()
