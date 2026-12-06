"""Build runtime atlases from visually inspected source regions."""
import json
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
ASSETS = ROOT / 'assets'
OUT = ASSETS / 'generated'
PREVIEW = ROOT / 'tools/assets/previews'
for path in (OUT / 'atlases', OUT / 'backgrounds', OUT / 'metadata', PREVIEW):
    path.mkdir(parents=True, exist_ok=True)

def source(folder, suffix):
    return next((ASSETS / folder).glob(f'*{suffix}.png'))

blue = source('characters', 'Sheet-7')
skins = source('characters', 'Sheet-6')
props = source('background', '32 PM-2')
castle = source('castel', '38 PM-2')
world = source('background', '31 PM-1')
regions = {}
clips = {}
cell = 192
columns = 10
frames = []
GENERATED = ROOT / 'tools/assets/generated'

def region(path, box, preview_width):
    with Image.open(path) as image:
        ratio = image.width / preview_width
        return tuple(round(n * ratio) for n in box)

def row(edges, top, bottom):
    return [(a, top, b, bottom) for a, b in zip(edges, edges[1:])]

def clean_generated_frame(image):
    """Drop disconnected alpha specks while preserving the sprite's soft edge."""
    image = image.convert('RGBA')
    alpha = image.getchannel('A')
    core = alpha.point(lambda value: 255 if value >= 72 else 0)
    width, height = core.size
    data = core.tobytes()
    visited = bytearray(width * height)
    largest = []
    for start in range(len(data)):
        if not data[start] or visited[start]:
            continue
        visited[start] = 1
        stack = [start]
        component = []
        while stack:
            index = stack.pop()
            component.append(index)
            x = index % width
            y = index // width
            for ny in range(max(0, y - 1), min(height, y + 2)):
                row_start = ny * width
                for nx in range(max(0, x - 1), min(width, x + 2)):
                    neighbor = row_start + nx
                    if data[neighbor] and not visited[neighbor]:
                        visited[neighbor] = 1
                        stack.append(neighbor)
        if len(component) > len(largest):
            largest = component
    if not largest:
        raise ValueError('Generated sprite has no opaque subject')
    mask = Image.new('L', (width, height))
    mask_data = bytearray(width * height)
    for index in largest:
        mask_data[index] = 255
    mask.putdata(mask_data)
    mask = mask.filter(ImageFilter.MaxFilter(7))
    image.putalpha(ImageChops.multiply(alpha, mask))
    bounds = image.getchannel('A').point(lambda value: 255 if value > 48 else 0).getbbox()
    if not bounds:
        raise ValueError('Generated sprite became empty after alpha cleanup')
    x0, y0, x1, y1 = bounds
    return image.crop((max(0, x0 - 3), max(0, y0 - 3),
                       min(width, x1 + 3), min(height, y1 + 3)))


def generated_frames(path):
    with Image.open(path) as strip:
        strip = strip.convert('RGBA')
        width, height = strip.size
        return [
            clean_generated_frame(strip.crop((round(i * width / 6), 0, round((i + 1) * width / 6), height)))
            for i in range(6)
        ]


def clip(name, path, boxes, width, fps, loop=True, anchor=.90,
         inbetweens=None, generated_cycle=None, per_frame_fit=False):
    rects = [region(path, b, width) for b in boxes]
    regions[name] = {'file': path.relative_to(ASSETS).as_posix(), 'rects': rects}
    extracted = []
    with Image.open(path) as source_image:
        for rect in rects:
            image = source_image.crop(rect).convert('RGBA')
            bounds = image.getchannel('A').point(lambda a: 255 if a > 48 else 0).getbbox()
            if not bounds:
                raise ValueError(f'Empty sprite: {name} {rect}')
            x0,y0,x1,y1 = bounds
            crop = image.crop((max(0,x0-3),max(0,y0-3),min(image.width,x1+3),min(image.height,y1+3)))
            extracted.append(clean_generated_frame(crop) if per_frame_fit else crop)
    if generated_cycle is not None:
        extracted = generated_frames(generated_cycle)
    if inbetweens is not None:
        inserted = generated_frames(inbetweens)
        if len(inserted) != len(extracted):
            raise ValueError(f'Expected one in-between per key pose for {name}')
        extracted = [frame for pair in zip(extracted, inserted) for frame in pair]
    scale = min(168 / max(i.width for i in extracted), 160 / max(i.height for i in extracted))
    normalized = []
    for image in extracted:
        frame_scale = min(168 / image.width, 160 / image.height) if per_frame_fit else scale
        image = image.resize((round(image.width*frame_scale),round(image.height*frame_scale)),Image.Resampling.LANCZOS)
        frame = Image.new('RGBA',(cell,cell))
        frame.alpha_composite(image,((cell-image.width)//2, round(cell*anchor)-image.height))
        normalized.append(frame)
    start = len(frames)
    frames.extend(normalized)
    clips[name] = {
        'atlas':'atlases/gameplay.png','fps':fps,'loop':loop,'anchor':[.5,anchor],
        'frames':[[i%columns*cell,i//columns*cell,cell,cell] for i in range(start,len(frames))],
    }
    if len(normalized)>1:
        normalized[0].save(PREVIEW/f'{name}.gif',save_all=True,append_images=normalized[1:],duration=round(1000/fps),loop=0,disposal=2)

for name, top, bottom, fps, loop in [
    ('run',0,82,29,True),('idle',82,166,8,True),('attack',166,250,24,True),
    ('fall',250,323,14,False),('cheer',323,395,14,True)]:
    edges = [0,77,156,229,302,377,474] if name == 'fall' else [0,82,164,244,324,401,474]
    extras = {'run': 'run-inbetweens.png', 'attack': 'attack-inbetweens.png'}
    clip(name,blue,row(edges,top,bottom),474,fps,loop,
         inbetweens=GENERATED/extras[name] if name in extras else None,
         per_frame_fit=name in ('run','attack'))
clip('enemy',props,row([6,42,74,106,139,171,204],97,145),527,29,
     inbetweens=GENERATED/'enemy-run-inbetweens.png',per_frame_fit=True)
clip('enemy_attack',props,[],527,24,
     generated_cycle=GENERATED/'enemy-fight-inbetweens.png',
     inbetweens=GENERATED/'enemy-fight-interstitials.png',per_frame_fit=True)
clip('enemy_fall',props,row([206,236,265,292,322],97,145),527,14,False)
clip('boss',props,row([329,371,416,463,524],91,146),527,11)
for name,box in {
    'spikes':(238,258,301,295),'coin':(60,304,89,335),'diamond':(91,304,127,338),
    'burst':(380,302,425,342),'confetti':(473,301,526,341),
}.items():
    clip(name,props,[box],527,12)
for name,top,bottom in [('castle_open',0,96),('portcullis',96,195),('castle_flag',195,290),('castle_win',290,395)]:
    clip(name,castle,row([0,88,176,264,352,440,527],top,bottom),527,10,False)
clip('gate_post',props,[(4,216,14,253)],527,8)
clip('flag',source('castel','36 PM-1'),[(9,291,48,342)],527,8)
for index,name in enumerate(['classic','red_knight','green_knight','gold_knight','ninja','robot','knight','pirate','astronaut','samurai','viking','skeleton','ice','fire','crystal']):
    col, r = index%5,index//5
    clip('skin_'+name,skins,[(col*95,r*132,min(474,(col+1)*95),min(395,(r+1)*132))],474,8)

# Procedural perspective road animation. Each frame is a complete transparent
# overlay at a different point in one seamless tile-scroll cycle. Runtime draws
# one image region instead of constructing dozens of polygons every frame.
road_width, road_height = 512, 1024
road_tile_depth, road_frame_count = .026, 12
road_columns = 4
road_frames = []
road_preview_frames = []
road_supersample = 2
rw, rh = road_width * road_supersample, road_height * road_supersample

def road_y(depth):
    p = .092 / (.092 + max(-.027, depth))
    return road_height * (.365 + (.82 - .365) * p)

def road_half_width(y):
    fade = max(0, min(1.6, (y - road_height * .394) / (road_height * .272)))
    return road_width * (.066 + .425 * fade)

for frame_index in range(road_frame_count):
    scroll = frame_index / road_frame_count * road_tile_depth
    image = Image.new('RGBA', (rw, rh), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image, 'RGBA')
    for band in range(12, -2, -1):
        depth = band * road_tile_depth - scroll
        far_y = road_y(depth + road_tile_depth * .93)
        near_y = road_y(depth)
        if near_y <= road_height * .394 or far_y >= road_height or near_y <= far_y:
            continue
        far_width, near_width = road_half_width(far_y), road_half_width(near_y)
        for lane in range(6):
            def road_x(width, edge):
                return road_width / 2 + width * (edge / 3 - 1)
            polygon = [
                (road_x(far_width, lane), far_y),
                (road_x(far_width, lane + 1), far_y),
                (road_x(near_width, lane + 1), near_y),
                (road_x(near_width, lane), near_y),
            ]
            polygon = [(round(x * road_supersample), round(y * road_supersample)) for x, y in polygon]
            tint = (255, 246, 255, 31) if (band + lane) % 2 == 0 else (79, 54, 138, 19)
            draw.polygon(polygon, fill=tint)
        groove_y = round(near_y * road_supersample)
        draw.line(
            (round((road_width / 2 - near_width) * road_supersample), groove_y,
             round((road_width / 2 + near_width) * road_supersample), groove_y),
            fill=(255, 244, 255, 58),
            width=max(1, round((.6 + .092 / (.092 + max(-.027, depth))) * road_supersample)),
        )
    image = image.resize((road_width, road_height), Image.Resampling.LANCZOS)
    road_preview_frames.append(image)
    road_frames.append(image)

road_atlas = Image.new('RGBA', (road_columns * road_width,
                               ((road_frame_count + road_columns - 1) // road_columns) * road_height))
road_rects = []
for i, frame in enumerate(road_frames):
    x, y = (i % road_columns) * road_width, (i // road_columns) * road_height
    road_atlas.alpha_composite(frame, (x, y))
    road_rects.append([x, y, road_width, road_height])
road_atlas.save(OUT / 'atlases/road-motion.png', optimize=True)

atlas=Image.new('RGBA',(columns*cell,((len(frames)+columns-1)//columns)*cell))
assert max(atlas.size)<=4096
for i,frame in enumerate(frames):
    atlas.paste(frame,(i%columns*cell,i//columns*cell))
atlas.save(OUT/'atlases/gameplay.png')
for name, data in clips.items():
    for x,y,w,h in data['frames']:
        assert 0 <= x < x+w <= atlas.width and 0 <= y < y+h <= atlas.height, name
for color in ('white','#15192b','#506884'):
    preview = Image.new('RGBA',atlas.size,color)
    preview.alpha_composite(atlas)
    preview.thumbnail((960,960))
    preview.convert('RGB').save(PREVIEW/f'atlas-{color.lstrip("#")}.jpg')

backgrounds=[]
with Image.open(world) as image:
    for i,name in enumerate(['city','snow','desert','tropical','sky','royal','neon','lava']):
        x=[0,132,264,395][i%4]
        y=[0,196][i//4]
        rect=region(world,(x+5,y+5,x+127,y+191),527)
        path=f'backgrounds/{name}.jpg'
        image.crop(rect).save(OUT/path,quality=94)
        backgrounds.append(path)
        regions[name]={'file':world.relative_to(ASSETS).as_posix(),'rects':[rect]}
with Image.open(OUT / 'backgrounds/city.jpg') as image:
    road_preview_background = image.convert('RGBA').resize(
        (road_width, road_height), Image.Resampling.LANCZOS)
    road_preview_frames = [Image.alpha_composite(road_preview_background, frame)
                           for frame in road_preview_frames]
road_preview_frames[0].save(
    PREVIEW / 'road-motion.gif', save_all=True, append_images=road_preview_frames[1:],
    duration=24, loop=0, disposal=2,
)
(OUT/'metadata/animations.json').write_text(json.dumps({
    'clips':clips,'backgrounds':backgrounds,
    'road': {'atlas':'atlases/road-motion.png','fps':1 / ((road_tile_depth / .092) / road_frame_count),
             'frames':road_rects},
},indent=2)+'\n')
(ROOT/'tools/assets/source_regions.json').write_text(json.dumps(regions,indent=2)+'\n')
print(f'{len(frames)} sprites, {len(clips)} clips, {len(backgrounds)} environments, atlas {atlas.size}')
from build_scene_layers import build_scene_layers
build_scene_layers()

