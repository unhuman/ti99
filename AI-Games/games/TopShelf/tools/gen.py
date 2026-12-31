"""gen.py -- everything drawn: rink tiles and name tables, sprites, font, title picture.
Writes artifacts/gen/bankN.bin (data banks, without the 48-byte header) and artifacts/gen/gen.a99 (equates),
and pictures of it all in artifacts/preview."""
import os,sys,math,random
from collections import Counter
HERE=os.path.dirname(os.path.abspath(__file__)); ROOT=os.path.dirname(HERE)
G=os.path.join(ROOT,'artifacts/gen'); P=os.path.join(ROOT,'artifacts/preview')
for d in (G,P): os.makedirs(d,exist_ok=True)
sys.path.insert(0,HERE)
from vdp import PALETTE
from PIL import Image,ImageDraw,ImageFont
HDR=48; BANK=8192-HDR; BASE=0x6000+HDR
eq=[]
def E(n,v): eq.append('%-6s EQU  >%04X'%(n,v&0xFFFF))

# ------------------------------------------------------------------ the rink
W,H=256,480
X0,X1,Y0,Y1,R=8,247,16,463,20
GLT,GLB=64,415            # goal line rows (top goal crossed going up, bottom going down)
CIR=[(64,120),(192,120),(64,360),(192,360)]; CR=24
NZD=[(64,206),(192,206),(64,274),(192,274)]        # faceoff dots outside the blue lines, where rules.a99 puts the faceoff after an offside
ICE=15; CRR=int(os.environ.get('CRR',18))
def depth(x,y):
    """how far outside the ice (dots); <=0 inside"""
    cx=min(max(x,X0+R),X1-R); cy=min(max(y,Y0+R),Y1-R)
    if x in range(X0+R,X1-R+1) or y in range(Y0+R,Y1-R+1):
        return max(X0-x,x-X1,Y0-y,y-Y1)
    return math.hypot(x-cx,y-cy)-R
rnd=random.Random(95)
def rink():
    px=[[ICE]*W for _ in range(H)]
    for y in range(H):
        for x in range(W):
            d=depth(x,y)
            if d>0:
                c=10 if d<=3.5 or ((x<X0+R or x>X1-R) and (Y0<=y<Y0+R or Y1-R<y<=Y1) and 4<=x<252) else 1
                if c==1 and (y<8 or y>=472) : c=1
                px[y][x]=c; continue
    def pt(x,y,c):
        if 0<=x<W and 0<=y<H and depth(x,y)<=0: px[y][x]=c
    for y in (GLT,GLB):
        for x in range(W): pt(x,y,8); pt(x,y+(1 if y==GLB else -1),8)
    for y in list(range(180,184))+list(range(296,300)):
        for x in range(W): pt(x,y,4)
    for y in range(238,242):
        for x in range(W):
            pt(x,y,8)
    for (cx,cy),c in [(q,8) for q in CIR]+[((128,240),8)]:
        for y in range(cy-CR-1,cy+CR+1):
            for x in range(cx-CR-1,cx+CR+1):
                d=math.hypot(x+.5-cx,y+.5-cy)
                if CR-2<=d<CR and not 238<=y<242: pt(x,y,c)
        for y in range(cy-4,cy+4):
            for x in range(cx-4,cx+4):
                if math.hypot(x+.5-cx,y+.5-cy)<3.6: pt(x,y,c)
    for cx,cy in NZD:
        for y in range(cy-4,cy+4):
            for x in range(cx-4,cx+4):
                if math.hypot(x+.5-cx,y+.5-cy)<3.6: pt(x,y,8)
    for gl,s in ((GLT,1),(GLB,-1)):                 # crease, then the net
        for dy in range(1,23):
            for dx in range(-24,24):
                ex,ey=abs(dx+.5)-(24-CRR),dy-(22-CRR)            # 48 x 22, the two front corners round
                if ex<=0 or ey<=0 or math.hypot(ex,ey)<=CRR: pt(128+dx,gl+s*dy,7)
        for dy in range(1,15):
            y=gl-s*dy
            for x in range(110,146):
                if x in (110,111,144,145) or dy>=13: px[y][x]=8
                else: px[y][x]=14 if (x+dy)%4==0 or (x-dy)%4==0 else 15
        for x in range(110,146): px[gl][x]=8
    return px
px=rink()
bad=0
def cell(px,x,y0):
    """8 lines from y0 -> 16 bytes pattern+colour"""
    global bad
    pat=[];col=[]
    for y in range(y0,y0+8):
        l=px[min(y,len(px)-1)][x:x+8]; c=Counter(l); t=[k for k,_ in c.most_common()]
        if len(t)>2:
            bad+=1; near={7:15,14:15,10:1}
            keep=t[:2]
            if 8 in t and 8 not in keep: keep[1]=8
            l=[p if p in keep else (near.get(p) if near.get(p) in keep else keep[0]) for p in l]; t=keep
        if len(t)==1: a,b=t[0],t[0]; pat.append(0); col.append((1<<4|a) if a!=1 else 0xF1); continue
        a,b=max(t),min(t)
        if a==15: a,b=b,a                      # ice is always the paper
        pat.append(sum(128>>i for i in range(8) if l[i]==a)); col.append(a<<4|b)
    return bytes(pat+col)
VIEW=23; ROWS=60
tiles={}; names=[]                              # tile -> thirds it can be seen in
SMAX=H-VIEW*8
for ph in range(4):
    for row in range(ROWS):
        ks={row-r0+1 for r0 in range(0,(SMAX-ph*2)//8+1) if 1<=row-r0+1<=23}
        th={k//8 for k in ks}
        for cx in range(32):
            t=cell(px,cx*8,row*8+ph*2); tiles.setdefault(t,set()).update(th); names.append(t)
NHUD=28                                         # scoreboard: 28 cells of the top line own a tile each, written as dots
def dots(t): return [(t[8+y]>>4 if t[y]>>(7-x)&1 else t[8+y]&15) for y in range(8) for x in range(8)]
def fit():
    """a third has 256 tiles (the first one 28 less): while there are too many, the two most alike become one"""
    D={t:dots(t) for t in tiles}; n=Counter(names); worst=0; k=0; to={}
    while True:
        over=[i for i in range(3) if sum(i in v for v in tiles.values())>256-(NHUD if i==0 else 0)]
        if not over: break
        c=[t for t in tiles if over[0] in tiles[t]]
        d,_,a,b=min((sum(p!=q for p,q in zip(D[a],D[b])),min(n[a],n[b]),a,b) for i,a in enumerate(c) for b in c[:i])
        if n[a]<n[b]: a,b=b,a
        tiles[a]|=tiles.pop(b); n[a]+=n[b]; to[b]=a; worst=max(worst,d); k+=1
    for i,t in enumerate(names):
        while t in to: t=to[t]
        names[i]=t
    print('rink: %d tiles merged with one like it, at most %d dots different'%(k,worst))
fit()
used=[set(range(NHUD)),set(),set()]
num={}
for t in sorted(tiles,key=lambda t:(-len(tiles[t]),t)):
    th=tiles[t] or {1}
    n=next((n for n in range(256) if all(n not in used[k] for k in th)),None)
    if n is None: sys.exit("rink needs too many tiles: %s of %s"%([len(u) for u in used],[sum(k in v for v in tiles.values()) for k in range(3)]))
    num[t]=n
    for k in th: used[k].add(n)
print('rink: %d tiles, a third holds %s, %d three-colour lines fixed'%(len(tiles),[len(u) for u in used],bad))
nam=bytes(num[t] for t in names)
rows=[nam[i:i+32] for i in range(0,len(nam),32)]; uniq=sorted(set(rows)); assert len(uniq)<255
ids=bytes(uniq.index(r) for r in rows)          # equal rows have equal numbers: pict.a99 sends only the lines that change
print('name tables: %d rows, %d different, commonest %d times'%(len(rows),len(uniq),max(rows.count(u) for u in uniq)))
tl=bytearray()
for t in tiles:                                 # number, thirds mask, 16 bytes
    tl+=bytes([num[t],sum(1<<k for k in (tiles[t] or {1}))])+t
E('NTILES',len(tiles)); E('RNAMES',BASE); E('BNAMES',4); E('ROWIDS',BASE+len(nam))
im=Image.new('RGB',(W,H))
for ri in range(ROWS):
    for cx in range(32):
        t=names[ri*32+cx]
        for y in range(8):
            for x in range(8): im.putpixel((cx*8+x,ri*8+y),PALETTE[(t[8+y]>>4) if t[y]&(128>>x) else t[8+y]&15])
im.save(os.path.join(P,'rink.png'))

# ------------------------------------------------------------------ sprites
art={}; cur=None
for ln,l in enumerate(open(os.path.join(HERE,'art.txt')),1):
    l=l.rstrip('\n')
    if l.startswith(';') or not l: continue
    if l[0] in '@#': cur=l[1:]; art[cur]=[]; continue
    if len(l)!=16 or set(l)-set('.JK'): sys.exit('art.txt:%d: a row must be 16 of . J K: %r'%(ln,l))
    art[cur].append(l)
for k,v in art.items():
    if len(v)!=16: sys.exit('art %s has %d rows'%(k,len(v)))
mir=lambda a:[r[::-1] for r in a]
def pat(a,ch):
    b=[sum(0x8000>>i for i in range(16) if r[i]==ch) for r in a]
    return bytes(x>>8 for x in b)+bytes(x&255 for x in b)
A=art; spr=b''; order=[]
def two(a,n):
    global spr; spr+=pat(a,'J')+pat(a,'K'); order.append((n,a))
for d in ('U','UR','R','DR','D','-DR','-R','-UR'):   # directions 0-7 clockwise from up
    for f in '01':
        a=A[d.strip('-')+f]; two(mir(a) if d[0]=='-' else a,d+f)
for d in ('WU','WR','WD','-WR'): two(mir(A[d[1:]]) if d[0]=='-' else A[d],d)
two(A['CE'],'CE'); two(A['FL'],'FL')
for g,s in (('GD','SD'),('GU','SU')): two(A[g],g); two(A[s],s); two(mir(A[s]),'-'+s)
E('SPWIND',32*4); E('SPCEL',40*4); E('SPFALL',42*4); E('SPGD',44*4); E('SPGU',50*4)
E('SPPUCK',56*4); E('SPRING',57*4); E('SPARR',58*4); E('SPGOAL',59*4)
for n in ('PK','RG','AR','G','O','A','L','X'): spr+=pat(A[n],'J'); order.append((n,A[n]))
assert len(spr)==2048,len(spr)
im=Image.new('RGB',(18*16*2,5*18*4),(255,255,255))
for i,(n,a) in enumerate(order):
    for s,(ox,oy) in ((1,(0,0)),):
        X=(i%16)*18; Y=(i//16)*18
        for y in range(16):
            for x in range(16):
                if a[y][x]!='.': im.putpixel((X+x+1,Y+y+1),PALETTE[4 if a[y][x]=='J' else 1])
im=im.crop((0,0,18*16,18*4)).resize((18*16*4,18*4*4),Image.NEAREST); im.save(os.path.join(P,'sprites.png'))

# stickhandling: the black layer once more with the stick on its other side; the puck's carrier wears it (pict.a99)
STK={'U':(lambda x,y:x>=13 and y<=5,[(12,4),(12,3),(12,2),(11,1),(12,1),(11,0),(12,0)]),
 'UR':(lambda x,y:x>=12 and y<=4,[(13,5),(14,4),(15,4),(14,5),(15,5)]),
 'R':(lambda x,y:x>=12 and y>=9,[(12,10),(13,10),(14,10),(15,10),(14,11),(15,11)]),
 'DR':(lambda x,y:x>=12 and y>=11,[(12,10),(13,10),(14,10),(15,10),(14,11),(15,11)]),
 'D':(lambda x,y:x<=2 and y>=12,[(3,12),(3,13),(3,14),(4,14),(3,15),(4,15)])}
stk=b''; simg=Image.new('RGB',(16*18,2*18),(255,255,255))
for i,d in enumerate(('U','UR','R','DR','D','-DR','-R','-UR')):
    for f in '01':
        rm,add=STK[d.strip('-')]; a=[list(r) for r in A[d.strip('-')+f]]
        for y in range(16):
            for x in range(16):
                if a[y][x]=='K' and rm(x,y): a[y][x]='.'
        for x,y in add:
            if a[y][x]=='.': a[y][x]='K'
        a=[''.join(r) for r in a]; a=mir(a) if d[0]=='-' else a; stk+=pat(a,'K')
        for k,q in enumerate((order[i*2+int(f)][1],a)):
            for y in range(16):
                for x in range(16):
                    if q[y][x]!='.': simg.putpixel(((i*2+int(f))*18+x+1,k*18+y+1),PALETTE[4 if q[y][x]=='J' else 1])
simg.resize((simg.width*4,simg.height*4),Image.NEAREST).save(os.path.join(P,'stick.png'))

# ------------------------------------------------------------------ font (own 8x8, bold)
FONT={}
SRC=open(os.path.join(HERE,'font.txt')).read().split('\n')
i=0
while i<len(SRC):
    if SRC[i].startswith('=') and len(SRC[i])>=2:
        ch=SRC[i][1]; FONT[ch]=bytes(int(r.ljust(8,'.')[:8].replace('.','0').replace('X','1'),2) for r in SRC[i+1:i+8])+b'\0'; i+=8
    else: i+=1
FONT[' ']=bytes(8)
CH=[chr(c) for c in range(32,96)]
font=b''.join(FONT.get(c,bytes(8)) for c in CH)
E('NHUD',NHUD); E('BLKT',num[bytes([0]*8+[0xF1]*8)])

# ------------------------------------------------------------------ title picture
import title
tp=title.draw()
tb=[cell(tp,cx*8,r*8) for r in range(24) for cx in range(32)]
timg=Image.new('RGB',(256,192))
for i,t in enumerate(tb):
    for y in range(8):
        for x in range(8): timg.putpixel((i%32*8+x,i//32*8+y),PALETTE[(t[8+y]>>4) if t[y]&(128>>x) else t[8+y]&15])
timg.resize((512,384),Image.NEAREST).save(os.path.join(P,'title.png'))
raw=b''.join(t[:8] for t in tb)+b''.join(t[8:] for t in tb)
def rle(d):
    out=bytearray(); i=0; lit=bytearray()
    def fl():
        while lit:
            n=min(127,len(lit)); out.append(n); out.extend(lit[:n]); del lit[:n]
    while i<len(d):
        j=i
        while j<len(d) and d[j]==d[i] and j-i<127: j+=1
        if j-i>=3: fl(); out.append(128+j-i); out.append(d[i]); i=j
        else: lit.append(d[i]); i+=1
    fl(); out.append(0); return bytes(out)
z=[rle(raw[:6144]),rle(raw[6144:])]
print('title: %d + %d bytes'%(len(z[0]),len(z[1])))

# ------------------------------------------------------------------ banks
b5=bytes(tl)
if len(b5)>BANK: sys.exit('tiles do not fit a bank: %d'%len(b5))
E('BTILES',5); E('RTILES',BASE)
b6=bytearray(); b7=bytearray()
E('BART',6)
def put(b,n,d):
    if len(b)&1: b.append(0)
    E(n,BASE+len(b)); b+=d
put(b6,'DSPR',spr); put(b6,'DFONT',font); put(b6,'DSTK',stk)
for n,d in zip(('DTPAT','DTCOL'),z):
    b=b6 if len(b6)+len(d)<=BANK else b7
    put(b,n,d); E('B'+n[1:],6 if b is b6 else 7)
# the close-up of a faceoff (face.a99): its tiles have numbers the middle third of the rink does not use
import faceoff
ft,_=faceoff.tiles(); fu=sorted(set(ft)); fr=[n for n in range(1,256) if n not in used[1]]
if len(fu)>len(fr): sys.exit('faceoff box: %d tiles, %d free'%(len(fu),len(fr)))
fn=dict(zip(fu,fr)); print('faceoff box: %d of %d free tiles'%(len(fu),len(fr)))
put(b7,'DFTILE',b''.join(bytes([fn[z],0])+z for z in fu)+bytes(2)); put(b7,'DFNAME',bytes(fn[z] for z in ft)); E('FBPICS',(len(fu)+7)//8)
for n,a in (('DFHAND',faceoff.HAND),('DFOPEN',faceoff.OPEN),('DFPUCK',faceoff.PUCK)): put(b7,n,pat(a,'K'))
import songs
sp=[]
for k,v in songs.SONGS.items():
    sp.append(BASE+len(b7)); b7+=songs.blob(v)
put(b7,'DSONGS',b''.join(bytes([a>>8,a&255]) for a in sp)); put(b7,'DPITCH',b''.join(bytes([d>>8,d&255]) for d in songs.PITCH)); E('NSONGS',len(sp))
import help as hp
pg=[]
for i in range(len(hp.PAGES)):
    pg.append(BASE+len(b7)); b7+=hp.blob(i,open(os.path.join(os.path.dirname(os.path.abspath(__file__)),'font.txt')).read())
pg.append(BASE+len(b7)); put(b7,'DHELP',b''.join(bytes([a>>8,a&255]) for a in pg)); E('NHELP',len(hp.PAGES))
for n,b in ((4,nam+ids),(5,b5),(6,b6),(7,b7)):
    if len(b)>BANK: sys.exit('bank %d holds %d'%(n,len(b)))
    open(os.path.join(G,'bank%d.bin'%n),'wb').write(bytes(b)); print('bank %d: %d of %d'%(n,len(b),BANK))
open(os.path.join(G,'gen.a99'),'w').write('* made by tools/gen.py\n'+'\n'.join(eq)+'\n')
