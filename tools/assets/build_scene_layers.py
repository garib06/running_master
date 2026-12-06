"""Extract user supplied scenery and road sheets into independent runtime layers."""
import json
from pathlib import Path
from PIL import Image, ImageDraw, ImageChops

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'assets/generated'
SOURCE = ROOT / 'tools/assets/supplied'

def build_scene_layers():
    metadata_path = OUT / 'metadata/animations.json'
    metadata = json.loads(metadata_path.read_text())
    for name in ('scenery', 'road'):
        source = Image.open(SOURCE / f'{name}.png').convert('RGBA')
        frames = []
        for i in range(8):
            x, y = i % 4, i // 4
            frame = source.crop((round(x * source.width / 4) + 2,
                                 round(y * source.height / 2) + 2,
                                 round((x + 1) * source.width / 4) - 2,
                                 round((y + 1) * source.height / 2) - 2))
            if name == 'road':
                # A geometry mask removes coloured remnants outside the rails.
                w, h = frame.size
                mask = Image.new('L', frame.size)
                ImageDraw.Draw(mask).polygon([
                    (.355*w,.087*h),(.645*w,.087*h),
                    (w-1,.62*h),(w-1,.985*h),(1,.985*h),(1,.62*h)
                ], fill=255)
                frame.putalpha(ImageChops.multiply(frame.getchannel('A'), mask))
                frame = frame.crop((0, round(.087*h), w, round(.985*h)))
            frame = frame.resize((320, 568), Image.Resampling.LANCZOS)
            frames.append(frame)
        sheet = Image.new('RGBA', (1280, 1136))
        rects = []
        for i, frame in enumerate(frames):
            x, y = i % 4 * 320, i // 4 * 568
            sheet.paste(frame, (x, y))
            rects.append([x, y, 320, 568])
        sheet.save(OUT / f'atlases/{name}-layers.png', optimize=True)
        metadata[name] = {'atlas': f'atlases/{name}-layers.png',
                          'fps': 12 if name == 'road' else 2,
                          'frames': rects}
        if name == 'scenery':
            frames[0].convert('RGB').save(OUT / 'backgrounds/city-layer.jpg', quality=95)
            metadata['backgrounds'] = ['backgrounds/city-layer.jpg']
    metadata_path.write_text(json.dumps(metadata, indent=2) + '\n')

if __name__ == '__main__':
    build_scene_layers()
