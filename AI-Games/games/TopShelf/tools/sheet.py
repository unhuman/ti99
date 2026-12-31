"""sheet.py -- the art on one picture (artifacts/preview/all.png)."""
from PIL import Image
P='artifacts/preview/'
r=Image.open(P+'rink.png'); t=Image.open(P+'title.png'); s=Image.open(P+'sprites.png')
o=Image.new('RGB',(256*2+20+s.width,max(960,t.height+s.height+20)),(90,90,90))
o.paste(r.resize((512,960),0),(0,0)); o.paste(t,(530,0)); o.paste(s,(530,t.height+10)); o.save(P+'all.png')
