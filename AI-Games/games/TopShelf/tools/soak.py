"""soak.py [seeds] [level] [frames] -- games without a window, computer against computer (or --human: random stick), in parallel.
Prints goals, shots, checks, saves, frames a picture; fails on a fault (fast.c), a stack too deep or an update that hangs."""
import sys,os,random,multiprocessing as mp,collections
import run
S=run.S; PL=S['PL']
def one(a):
    seed,level,frames,human=a
    t=run.load(os.environ.get('ROM'),fast=True); r=random.Random(seed); g=lambda n:run.g(t,n)
    t.run_frames(75); run.ww(t,S['SPD'],int(os.environ.get('SPD','1'))); run.ww(t,S['LEVEL'],level); run.ww(t,S['SEED'],r.randrange(65536))
    run.tap(t,'J1FIRE',8); t.run_frames(20); run.ww(t,S['TEAMA'],r.randrange(32)); run.ww(t,S['TEAMB'],r.randrange(32)); run.ww(t,S['PLEN'],0)
    run.tap(t,'J1FIRE',8); run.tap(t,'J1FIRE',8)
    if not human:
        t.run_frames(4); run.ww(t,S['TMA']+S['JOY_'],0)      # the computer plays both
    st=collections.Counter(); hist=collections.Counter(); last=None; pics=0; still=0; pp=None; games=[]; per=None; ev=[]
    for f in range(frames):
        if human:
            if f%9==0:
                for k in('J1UP','J1DOWN','J1LEFT','J1RIGHT'): (t.pressed.add if r.random()<.33 else t.pressed.discard)(k)
            if r.random()<.12: (t.pressed.discard if 'J1FIRE' in t.pressed else t.pressed.add)('J1FIRE')
        elif not g('INGAME') or g('STATE')==5:
            (t.pressed.discard if f//10%2 else t.pressed.add)('J1FIRE')
        else: t.pressed.discard('J1FIRE')
        t.run_frames(1)
        n=g('NPIC')
        if n!=last:
            last=n; still=0
            if g('INGAME'):
                s=g('STATE'); st[s]+=1; hist[g('FLASTN')]+= s==0
                p=g('PERIOD')
                if s!=0: ev.append(s)
        else:
            still+=1
            if still>400 and g('INGAME') and g('STATE')<5: return 'seed %d: no picture for 400 frames, pc %04X'%(seed,t.pc)
        x=tuple(run.g(t,k) for k in('PIPX','PIPY'))
        if g('INGAME') and not(0<=x[0]<256 and 0<=x[1]<480): return 'seed %d: puck at %s frame %d'%(seed,x,f)
        for i in range(12):
            if i%6<5 and g('INGAME') and 105<=run.rw(t,PL+40*i+S['IX_'])<=151 and(46<=run.rw(t,PL+40*i+S['IY_'])<=64 or 418<=run.rw(t,PL+40*i+S['IY_'])<=438): return 'seed %d: player %d inside a net at %s frame %d'%(seed,i,(run.rw(t,PL+40*i+S['IX_']),run.rw(t,PL+40*i+S['IY_'])),f)
            if g('INGAME') and not(8<=run.rw(t,PL+40*i+S['IX_'])<=248 and 8<=run.rw(t,PL+40*i+S['IY_'])<=472): return 'seed %d: player %d at %s frame %d'%(seed,i,(run.rw(t,PL+40*i+S['IX_']),run.rw(t,PL+40*i+S['IY_'])),f)
    q=[run.rw(t,S[T]+S[k]) for k in('SC_','SH_','HI_') for T in('TMA','TMB')]
    return seed,q,dict(st),dict(hist),t.m.minsp,g('PERIOD'),g('CLKS'),list(t.m.flip)
if __name__=='__main__':
    human='--human' in sys.argv; a=[int(x) for x in sys.argv[1:] if x[0]!='-']; n=a[0] if a else 8; lv=a[1] if len(a)>1 else 1; fr=a[2] if len(a)>2 else 9000
    with mp.Pool(min(12,n)) as p: res=p.map(one,[(i+1,lv,fr,human) for i in range(n)],1)
    bad=0; H=collections.Counter()
    for r in res:
        if isinstance(r,str): print('FAIL',r); bad=1; continue
        H.update(r[3]); print('seed %d goals %d-%d shots %d-%d checks %d-%d'%((r[0],)+tuple(r[1])),'states',r[2],'sp %04X period %d clock %d'%(r[4],r[5],r[6]))
    F=[sum(r[7][i] for r in res if not isinstance(r,str)) for i in range(64)]; print('flips by cycles after the frame (the beam starts at 13400): under 12000 %.2f%%, later:'%(100*sum(F[:6])/max(1,sum(F))),{2000*i:c for i,c in enumerate(F) if c and i>=6})
    T=sum(H.values()) or 1; print('frames a picture in play:',{k:'%.1f%%'%(100*v/T) for k,v in sorted(H.items())}); sys.exit(bad)
