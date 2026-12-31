"""title.py -- the title picture, 192 rows of 256 palette numbers."""
import math,random
from PIL import Image,ImageDraw,ImageFont
def draw():
    r=random.Random(7)
    im=Image.new('L',(256,192),1); d=ImageDraw.Draw(im)
    f=ImageFont.truetype('/cygdrive/c/Windows/Fonts/impact.ttf',52)
    m=Image.new('L',(300,80),0); ImageDraw.Draw(m).text((4,2),'TOP SHELF',font=f,fill=255)
    bb=m.getbbox(); m=m.crop(bb).resize((224,46),Image.LANCZOS)
    m=m.transform((250,46),Image.AFFINE,(1,0.30,-14-2,0,1,0),Image.BICUBIC)
    grad=[15]*12+[7]*10+[5]*12+[4]*12
    for y in range(46):
        for x in range(250):
            if m.getpixel((x,y))>120: im.putpixel((x+3,y+6),grad[y])
    d.rectangle((8,57,247,59),fill=8)
    # the goal: post, crossbar and net
    L,Rr,T,B=40,216,78,151
    for y in range(T,B):
        for x in range(L,Rr):
            # net pushed back by the puck in the top right corner
            dx,dy=x-190,y-96; k=9*math.exp(-(dx*dx+dy*dy)/260.0)
            u,v=x+dx*k/14,y+dy*k/14
            if int(u+v)%9==0 or int(u-v)%9==0: im.putpixel((x,y),14)
    d.rectangle((L-7,T-7,Rr+7,T),fill=8); d.rectangle((L-7,T-7,L,B),fill=8); d.rectangle((Rr,T-7,Rr+7,B),fill=8)
    d.rectangle((L-7,T-7,Rr+7,T-6),fill=9)
    # goalie, beaten high
    c=112
    J=4
    d.polygon([(c-26,104),(c+22,104),(c+30,134),(c-32,134)],fill=J)                # body
    d.polygon([(c+16,104),(c+50,92),(c+54,102),(c+24,122)],fill=J)                 # arm to the glove
    d.polygon([(c-22,104),(c-46,122),(c-40,132),(c-18,122)],fill=J)
    d.rectangle((c-30,124,c+28,127),fill=15)
    d.ellipse((c+44,82,c+66,106),fill=10); d.ellipse((c+50,86,c+62,98),fill=1)       # glove
    d.rectangle((c-60,116,c-42,142),fill=10)                                         # blocker
    d.line((c-52,116,c-58,150),fill=11,width=3); d.rectangle((c-84,144,c-56,151),fill=11)
    d.ellipse((c-13,80,c+13,108),fill=15)                                            # mask
    for yy in (91,95,99): d.line((c-8,yy,c+8,yy),fill=1)
    for xx in (c-4,c+4): d.line((xx,89,xx,101),fill=1)
    for s in (-1,1):                                                                  # pads
        x=c+s*20
        d.rectangle((x-12,130,x+12,151),fill=15)
        for q in (-6,0,6): d.line((x+q,133,x+q,150),fill=1)
        d.line((x-12,130,x-12,151),fill=1); d.line((x+12,130,x+12,151),fill=1)
    d.ellipse((182,88,198,98),fill=1,outline=15); d.rectangle((184,95,196,97),fill=15)# puck
    # ice, goal line, crease
    d.rectangle((0,152,255,191),fill=15); d.rectangle((0,152,255,153),fill=8)
    return [[im.getpixel((x,y)) for x in range(256)] for y in range(192)]
