"""run.py -- run the cart without a window.  run.py --frames N --keys F:NAME[*held],.. --shots F,.. [--poke sym=val@F]"""
import sys,os,json,argparse
HERE=os.path.dirname(os.path.abspath(__file__)); ROOT=os.path.dirname(HERE); sys.path.insert(0,HERE)
import ti65
PY=False
S=json.load(open(os.path.join(ROOT,'artifacts/gen/sym.json')))
def load(rom=None,fast=None):
    if fast:
        import fastemu; return fastemu.load(rom)
    return ti65.load(rom or os.path.join(ROOT,'build/TOPSHELF_8.bin'),os.path.join(HERE,'roms'))
def rw(t,a):
    m,o=(t.scratch,a&255) if 0x8300<=a<0x8400 else (t.exp,a); return m[o]<<8|m[o+1]
def sw(v): return v-65536 if v>32767 else v
def ww(t,a,v):
    m,o=(t.scratch,a&255) if 0x8300<=a<0x8400 else (t.exp,a); m[o]=v>>8&255; m[o+1]=v&255
def g(t,n): return rw(t,S[n])
def tap(t,k,n=6):
    t.pressed.add(k); t.run_frames(n); t.pressed.discard(k); t.run_frames(n)
def start(t,fire='J1FIRE'):
    """title -> teams -> match, one player"""
    t.run_frames(60)
    for _ in range(3): tap(t,fire,8)
    t.run_frames(40)
if __name__=='__main__':
    p=argparse.ArgumentParser(); p.add_argument('--frames',type=int,default=300); p.add_argument('--keys',default=''); p.add_argument('--shots',default=''); p.add_argument('--tag',default='run'); a=p.parse_args()
    ev={}
    for k in filter(None,a.keys.split(',')):
        f,n=k.split(':'); h=8
        if '*' in n: n,h=n.split('*')
        ev.setdefault(int(f),[]).append((1,n)); ev.setdefault(int(f)+int(h),[]).append((0,n))
    t=load(fast=True); shots={int(x) for x in a.shots.split(',') if x}
    os.makedirs(os.path.join(ROOT,'artifacts/captures'),exist_ok=True)
    for f in range(a.frames+1):
        for d,n in ev.get(f,()): (t.pressed.add if d else t.pressed.discard)(n)
        if f in shots:
            t.vdp.png(os.path.join(ROOT,'artifacts/captures/%s_%d.png'%(a.tag,f)))
            print(f,'pc %04X wp %04X sp %04X state %d pics %d'%(t.pc,t.wp,t.reg(10),g(t,'STATE'),g(t,'NPIC')))
        t.run_frames(1)
