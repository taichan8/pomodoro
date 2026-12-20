"""Apple Watch のアプリのアイコン（1024px・透過なし）を作る。
濃紺の地に水色の輪と白い「18」＝ホーム画面のアイコンと同じ絵。"""
import glob
import os
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '..', 'Pomodoro', 'Assets.xcassets', 'AppIcon.appiconset', 'icon.png')

NAVY, BLUE, WHITE = (27, 42, 91), (48, 152, 206), (255, 255, 255)
S = 1024
ic = Image.new('RGB', (S, S), NAVY)
d = ImageDraw.Draw(ic)
pad, w = 190, 96
box = [pad, pad, S - pad, S - pad]
d.arc(box, 0, 360, fill=(52, 66, 110), width=w)
d.arc(box, -90, 180, fill=BLUE, width=w)
font = ImageFont.truetype(glob.glob('/System/Library/Fonts/*W8*')[0], 300)
t = '18'
tb = d.textbbox((0, 0), t, font=font)
d.text(((S - (tb[2] - tb[0])) / 2 - tb[0], (S - (tb[3] - tb[1])) / 2 - tb[1]), t, font=font, fill=WHITE)
os.makedirs(os.path.dirname(OUT), exist_ok=True)
ic.save(OUT, optimize=True)
print('saved', OUT, ic.size, ic.mode)
