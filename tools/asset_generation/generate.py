from PIL import Image, ImageDraw
from pathlib import Path
import math

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'assets/images'
OUT.mkdir(parents=True, exist_ok=True)
sheet = Image.new('RGBA', (768, 288))
for row, color in enumerate(['#279fff', '#ef506b', '#9158df']):
    for frame in range(8):
        im = Image.new('RGBA', (288, 288))
        d = ImageDraw.Draw(im)
        phase = frame * math.pi / 4
        swing = math.sin(phase) * 24
        bob = abs(math.sin(phase)) * 7
        d.ellipse((75, 244, 218, 270), fill=(10,30,60,55))
        def limb(points, width=23):
            d.line(points, fill='#164d80' if row == 0 else '#633350', width=width+5)
            d.line(points, fill=color, width=width)
            for x,y in points: d.ellipse((x-width/2,y-width/2,x+width/2,y+width/2),fill=color)
        limb([(138,177-bob),(112+swing,211),(106+swing,248)])
        limb([(157,177-bob),(180-swing,218),(187-swing,246)])
        limb([(124,111-bob),(98,151+swing/2),(85,174+swing/2)],18)
        limb([(169,111-bob),(194,145-swing/2),(202,169-swing/2)],18)
        d.rounded_rectangle((115,95-bob,178,189-bob),radius=28,fill=color)
        d.ellipse((108,31-bob,184,104-bob),fill=color)
        d.ellipse((117,38-bob,164,66-bob),fill=(125,205,255,170))
        d.rounded_rectangle((121,108-bob,131,164-bob),radius=5,fill=(170,225,255,120))
        sheet.paste(im.resize((96,96),Image.Resampling.LANCZOS),(frame*96,row*96))
sheet.save(OUT/'runner-sheet.png')
bg=Image.new('RGB',(720,1280))
d=ImageDraw.Draw(bg)
for y in range(1280):
    t=y/1280
    d.line((0,y,720,y),fill=(int(95+90*t),int(190+40*t),245))
d.ellipse((520,95,630,205),fill='#fff1ab')
for x,y in [(60,170),(310,100),(580,280)]:
    for dx,dy,r in [(0,10,30),(35,0,45),(75,15,28)]: d.ellipse((x+dx-r,y+dy-r,x+dx+r,y+dy+r),fill='#eafaff')
d.polygon([(0,520),(110,360),(240,530),(380,330),(530,520),(650,390),(720,510),(720,1280),(0,1280)],fill='#78b9aa')
d.polygon([(0,600),(170,480),(330,610),(500,450),(720,580),(720,1280),(0,1280)],fill='#70ba70')
bg.save(OUT/'meadow-background.png')
items=Image.new('RGBA',(512,128));d=ImageDraw.Draw(items)
for frame in range(4):
    x=frame*128+64; radius=12+abs(math.cos(frame*math.pi/4))*34
    d.ellipse((x-radius,15,x+radius,109),fill='#c8821b',outline='#fff0a0',width=4)
    d.ellipse((x-radius*.75,24,x+radius*.75,99),fill='#ffd14d',outline='#ffeaa0',width=3)
    d.line((x,40,x,82),fill='#fff3ad',width=5)
items.save(OUT/'coin-sheet.png')
print('Generated runner-sheet.png (8 frames x 3 colors), meadow-background.png, coin-sheet.png (4 frames)')
