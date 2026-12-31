"""flick.py -- how long players are invisible (4 sprites a line), measured on the sprite table the chip shows each frame, and orderings tried on the same games"""
import sys,os,multiprocessing as mp,collections,run
S=run.S; PL=S['PL']
def lines(ents):
    "ents = [(key,y)] in table order -> lines of each that show"
    n=[0]*300; out=collections.Counter()
    for k,y in ents:
        for l in range(y+1,y+17):
            n[l]+=1; out[k]+=n[l]<=4
    return out
def rec(a):
    seed,rom=a; t=run.load(rom,True); t.run_frames(75); run.ww(t,S['SEED'],seed*2731+7); run.ww(t,S['SPD'],1+seed%2)
    for i in range(3): run.tap(t,'J1FIRE',8); t.run_frames(20)
    run.ww(t,S['TMA']+S['JOY_'],0 if seed%2 else S['JSA']); out=[]
    for f in range(4500):
        t.run_frames(1); run.ww(t,S['CLKS'],99)
        if run.g(t,'STATE')!=0: out.append(None); continue
        b=t.m.vreg[5]*0x80; v=bytes(t.m.vram[b:b+128]); e=[]
        for i in range(32):
            if v[4*i]==0xD0: break
            e.append(tuple(v[4*i:4*i+4]))
        # who is who: bodies by place in the players' records of this picture is not needed, a body = first of the pair with the same place
        out.append((run.g(t,'NPIC'),e,t.m.vreg[5]&1))
    return seed,out
def split(e,second):
    "table -> puck, bodies, rings, details; the second table has the details first"
    P=[x for x in e if x[2]==S['SPPUCK']]; R=[x for x in e if x[2]==S['SPRING']]; q=[x for x in e if x not in P and x not in R]; h=len(q)//2; return (P,q[h:],R,q[:h]) if second else (P,q[:h],R,q[h:])
def track(rec):
    "per frame: picture, puck, rings, bodies with an id that stays with the man (by place and colour), whether each came first"
    out=[]; prev={}; nid=0
    for r in rec:
        if r is None: out.append(None); prev={}; continue
        P,B,R,D=split(r[1],r[2]); ids={}; used=set()
        for b in B:
            c=[(abs(b[0]-q[0])+abs(((b[1]-q[1]+128)&255)-128),k) for k,q in prev.items() if k not in used and q[3]==b[3]]; c=min(c) if c else (99,0)
            if c[0]<=14: k=c[1]
            else: nid+=1; k=nid
            used.add(k); ids[k]=b
        prev=ids; out.append((r[0],P,R,[(k,ids[k]) for k in ids],r[2]))
    return out
def seen(f):
    "lines that show of each body, of each detail sprite"
    n,P,R,B,second=f; w='db' if second else 'bd'; c=lines([(k,y if y<200 else y-256+16 if y>240 else y) for k,y in [('P',p[0]) for p in P]+[((w[0],k),b[0]) for k,b in B]+[(('r',i),x[0]) for i,x in enumerate(R)]+[((w[1],k),b[0]) for k,b in B]])
    return {k:c[('b',k)] for k,_ in B},{k:c[('d',k)] for k,_ in B}
def one(a): return [x and seen(x) for x in track(rec(a)[1])]+[None]
def main(rom=None,n=12):
    with mp.Pool(12) as p: return score([x for t in p.map(one,[(i,rom) for i in range(n)],1) for x in t])
def score(frames,limits=None):
    "frames = [lines of each body, of each stick and helmet] ; for the body, the black parts and both at once: share of the time hidden, longest stretch in frames"
    out=[]; bad=0
    for name,f in(('body',lambda b,d:b<10),('black parts',lambda b,d:d<10),('whole man',lambda b,d:b<10 and d<10)):
        run_={}; tot=hid=long_=top=0
        for fr in frames:
            if not fr: run_={}; continue
            now={}
            for k in fr[0]:
                tot+=1
                if f(fr[0][k],fr[1][k]): hid+=1; now[k]=run_.get(k,0)+1; top=max(top,now[k]); long_+=now[k]>4
            run_=now
        out.append('%s hidden %.1f%%, longest %d frames, past the 4th %.2f%%'%(name,100*hid/tot,top,100*long_/tot)); bad|=bool(limits) and top>limits[len(out)-1]
    return ('; '.join(out),bad) if limits else '; '.join(out)
if __name__=='__main__':
    for r in sys.argv[1:] or [None]: print('%-24s %s'%(r or 'this cart',main(r)),flush=True)
