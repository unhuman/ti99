"""gensnd.py -- sound effects and the title tune -> artifacts/gen/snd.a99"""
import os
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
N={n:i for i,n in enumerate('C C# D D# E F F# G G# A A# B'.split())}
def hz(n): return 440*2**((N[n[:-1]]+12*(int(n[-1])+1)-69)/12)
def div(f): 
    d=round(111861/f); assert 0<d<1024,f; return d
out=['* made by tools/gensnd.py']; k=[0]
def steps(s,loop=None):
    k[0]+=1; l='SQ%d'%k[0]; out.append(l)
    for t,a,d in s: out.append('       BYTE %d,%d\n       DATA %d'%(t,a,d))
    out.append('       BYTE >FF,0\n       DATA %s'%l if loop else '       BYTE 0,0'); return l
def fx(name,pri,**v):
    q=[(int(c[1]),steps(s,name=='SNTUNE')) for c,s in v.items()]
    out.append(name+' DATA %d'%pri); out.extend('       DATA %d,%s'%(c*8,l) for c,l in q); out.append('       DATA -1')
T=lambda f,*a:[(t,v,div(f)) for t,v in a]
NZ=lambda c,*a:[(t,v,c) for t,v in a]
fx('SNCLIK',1,v3=NZ(0xE4,(1,3),(1,9)))                                                 # menus: the noise, the tune has the other three
fx('SNTICK',1,v0=T(900,(1,6),(1,10)))
# the crowd is low noise (>E6): what must be heard over it has a pitch that falls, and lasts (tools/sndear.py)
def SW(f0,f1,*a): return [(1,v,div(f0*(f1/f0)**(k/max(1,len(a)-1)))) for k,v in enumerate(a)]
fx('SNPASS',2,v1=SW(1050,700,0,2,6,11),v3=NZ(0xE4,(1,4),(1,10)))                       # stick on puck: tock
fx('SNGAIN',1,v1=SW(620,500,2,5,10),v3=NZ(0xE4,(1,8)))                                 # taken in: lower, softer
fx('SNPOKE',2,v1=T(1300,(1,1),(1,6))+T(960,(1,1),(1,6),(1,11)),v3=NZ(0xE4,(1,6),(1,15),(1,6)))
fx('SNDROP',3,v2=SW(800,450,1,4,9),v3=NZ(0xE4,(1,6)))
fx('SNWALL',2,v2=SW(360,230,0,1,4,8,12),v3=NZ(0xE5,(1,1),(2,5),(1,10)))                # boards
fx('SNSHOT',4,v1=SW(1150,320,0,1,4,8,12),v2=SW(1800,420,0,0,1,3,5,8,11,13),v3=NZ(0xE4,(2,0),(1,3),(2,6),(3,10)))   # crack and whoosh
fx('SNSAVE',4,v2=SW(520,250,0,0,2,4,7,11),v3=NZ(0xE5,(2,1),(2,5),(2,10)))              # into the pads
fx('SNHIT',5,v0=SW(560,150,0,0,0,1,3,5,8,12),v2=SW(400,110,0,0,0,1,3,5,8,12),v3=NZ(0xE5,(3,0),(2,3),(3,6),(3,10)))  # body, then the glass
fx('SNPOST',6,v1=T(1880,(3,1),(3,3),(4,5),(4,8),(5,12)),v2=T(2790,(2,2),(3,5),(3,9)))
fx('SNSMAK',3,v0=SW(1500,420,0,0,2,5,9,13),v3=NZ(0xE4,(1,0),(1,4),(1,9)))                      # sticks on the boards, as a penalty runs out
w=[]
for i in range(9): w+=[(1,3,div(2350)),(1,4,div(2480))]
fx('SNWHIS',7,v0=w,v1=[(18,5,div(2640))])
def horn(f,notes): # a long blast, then a fanfare
    return T(f,(42,0),(2,5),(2,10))+[(1,15,500)]*2+[x for n,t in zip(notes.split(),(5,5,5,9,5,17)) for x in ((t-1,1,div(hz(n))),(1,7,div(hz(n))))]
fx('SNHORN',9,v0=horn(233,'G4 C5 E5 G5 E5 G5'),v1=horn(294,'E4 G4 C5 E5 C5 E5'),v2=horn(349,'C4 E4 G4 C5 G4 C5'),v3=NZ(0xE5,(60,4),(25,6),(25,8),(20,11)))
fx('SNBUZZ',9,v0=T(131,(32,1)),v1=T(139,(32,1)),v2=T(196,(32,3)))
def tune(s,vol,gap=2):
    r=[]
    for w in s.split():
        n,t=w.split(':'); t=int(t)
        if n=='-': r.append((t,15,500)); continue
        d=div(hz(n)); g=min(gap,t-1); r+=[(t-g,vol,d),(g,vol+5,d)]
    return r
m1='C5:6 E5:6 G5:6 E5:6 A5:12 G5:12 F5:6 A5:6 C6:6 A5:6 G5:24 '
m2='E5:6 G5:6 C6:6 B5:6 A5:12 F5:12 D5:6 F5:6 B5:6 A5:6 G5:24 '
m3='E5:6 F5:6 F#5:6 G5:6 A5:12 B5:12 C6:12 G5:6 G5:6 C6:18 -:6 '
b1='C3:12 G3:12 F3:12 C3:12 F3:12 A3:12 C3:12 G3:12 '
b2='C3:12 G3:12 F3:12 A3:12 G3:12 D3:12 G3:12 B2:12 '
b3='C3:12 C3:12 D3:12 G3:12 C3:12 G3:12 C3:18 -:6 '
h1='-:6 G4:6 -:6 G4:6 -:6 C5:6 -:6 E4:6 -:6 F4:6 -:6 F4:6 -:6 E4:6 -:6 E4:6 '
h2='-:6 G4:6 -:6 G4:6 -:6 C5:6 -:6 C5:6 -:6 F4:6 -:6 F4:6 -:6 D4:6 -:6 F4:6 '
h3='-:6 G4:6 -:6 G4:6 -:6 F#4:6 -:6 F4:6 E4:12 E4:6 F4:6 E4:18 -:6 '
A=[tune(x+y+x+z,v) for x,y,z,v in ((m1,m2,m3,4),(h1,h2,h3,8),(b1,b2,b3,6))]
L=[sum(t for t,_,_ in a) for a in A]; assert len(set(L))==1,L
fx('SNTUNE',1,v0=A[0],v1=A[1],v2=A[2])
open(os.path.join(ROOT,'artifacts/gen/snd.a99'),'w').write('\n'.join(out)+'\n       EVEN\n')
