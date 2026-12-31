"""bot.py [games] -- a plain human stand-in (stick and button only) against each level; full games of 3 x 2 minutes, equal teams' ratings by both sides' draw"""
import sys,os,random,collections,multiprocessing as mp,run
S=run.S
def one(a):
    lv,seed=a; r=random.Random(seed); t=run.load(fast=True); g=lambda n:run.g(t,n); T=S['TMA']; P=lambda p,k:run.rw(t,p+S[k])
    t.run_frames(75); run.ww(t,S['SPD'],int(os.environ.get('SPD','1'))); run.ww(t,S['LEVEL'],lv); run.tap(t,'J1FIRE',8); t.run_frames(25); a,b=r.sample(range(32),2); run.ww(t,S['TEAMA'],a); run.ww(t,S['TEAMB'],b); run.ww(t,S['PLEN'],0); run.ww(t,S['SEED'],r.randrange(65536))
    run.tap(t,'J1FIRE',8); run.tap(t,'J1FIRE',8); hold=0; dirs=set(); res=None; aim=128
    for f in range(0,60000,4):
        t.run_frames(4)
        if g('PERIOD')==65535: break
        if g('STATE')==5: t.pressed=set() if f//32%2 else {'J1FIRE'}; continue
        c=run.rw(t,T+S['CT_']); x,y=P(c,'IX_'),P(c,'IY_'); up=run.rw(t,T)==0; own=g('OWNER')==c
        if f%12==0:                                  # a person decides five times a second
            if own:
                d=(y-64) if up else (415-y); tx,ty=(128,64 if up else 415)
                if hold==0 and d<130 and d>8 and abs(x-128)<70 and r.random()<.35: hold=r.randrange(5,9); aim=r.choice((100,156))
                if hold: tx=aim
                if d<12: tx,ty=(60 if x<128 else 196),(120 if up else 360)
                if d>150 and r.random()<.08: hold=1
            else: tx,ty=g('PIPX'),g('PIPY'); hold=1 if hold==0 and abs(tx-x)+abs(ty-y)<30 and r.random()<.15 else 0
            dirs=set(); dx,dy=tx-x,ty-y
            if abs(dx)*2>abs(dy) and abs(dx)>4: dirs.add('J1RIGHT' if dx>0 else 'J1LEFT')
            if abs(dy)*2>abs(dx) and abs(dy)>4: dirs.add('J1DOWN' if dy>0 else 'J1UP')
            if g('STATE')==1 and g('TIMER')>32000 and r.random()<.5: hold=1
        t.pressed=set(dirs)
        if hold: hold-=1; t.pressed.add('J1FIRE')
    return lv,[P(T,'SC_'),P(S['TMB'],'SC_'),P(T,'SH_'),P(S['TMB'],'SH_'),P(T,'HI_'),P(S['TMB'],'HI_'),P(T,'PEN_'),P(S['TMB'],'PEN_')]
if __name__=='__main__':
    n=int(sys.argv[1]) if len(sys.argv)>1 else 12
    with mp.Pool(12) as p: R=p.map(one,[(l,s) for l in range(3) for s in range(n)],1)
    for l in range(3):
        q=[x for k,x in R if k==l]; m=[sum(c)/len(q) for c in zip(*q)]; print('level',l,'goals %.1f-%.1f shots %.1f-%.1f checks %.1f-%.1f penalties %.1f-%.1f'%tuple(m),'won %d tied %d lost %d'%tuple(sum(f(x) for x in q) for f in(lambda x:x[0]>x[1],lambda x:x[0]==x[1],lambda x:x[0]<x[1])))
