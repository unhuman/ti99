"""sheetcap.py out.png cols a.png b.png .. -- captures side by side"""
import sys
from PIL import Image
o,c,fs=sys.argv[1],int(sys.argv[2]),sys.argv[3:]; im=[Image.open(f).convert('RGB') for f in fs]; w,h=max(i.width for i in im),max(i.height for i in im)
s=Image.new('RGB',((w+6)*c,(h+6)*-(-len(im)//c)),(90,90,90))
for k,i in enumerate(im): s.paste(i,((k%c)*(w+6),k//c*(h+6)))
s.save(o)
