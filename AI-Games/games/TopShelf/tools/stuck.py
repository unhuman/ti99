"""stuck.py [seeds] [frames] [--human] -- standstills of 90+ frames in play, by place, mode and job"""
import sys,os,random,collections,multiprocessing as mp,run
S=run.S; PL=S['PL']; HUM='--human' in sys.argv
def one(a):
    seed,frames=a; t=run.load(fast=True); r=random.Random(seed); g=lambda n:run.g(t,n); P=lambda p,k:run.rw(t,p+S[k])
    t.run_frames(75); run.ww(t,S['SPD'],seed%3); run.ww(t,S['LEVEL'],seed//3%3); run.ww(t,S['SEED'],r.randrange(65536))
    run.tap(t,'J1FIRE',8); t.run_frames(20); run.ww(t,S['TEAMA'],r.randrange(32)); run.ww(t,S['TEAMB'],r.randrange(32)); run.ww(t,S['PLEN'],0)
    run.tap(t,'J1FIRE',8); run.tap(t,'J1FIRE',8)
    if not HUM: t.run_frames(4); run.ww(t,S['TMA']+S['JOY_'],0)
    base=[None]*12; out=[]; play=0; near=0
    def close(i,f):
        b=base[i]
        if b and f-b[0]>=90: out.append((f-b[0],seed,b[0],i,b[1],b[2],collections.Counter(b[3]).most_common(2)))
        base[i]=None
    for f in range(0,frames,2):
        if HUM:
            if f%10==0:
                for k in('J1UP','J1DOWN','J1LEFT','J1RIGHT'): (t.pressed.add if r.random()<.33 else t.pressed.discard)(k)
            if r.random()<.12: (t.pressed.discard if 'J1FIRE' in t.pressed else t.pressed.add)('J1FIRE')
        elif not g('INGAME') or g('STATE')==5: (t.pressed.discard if f//10%2 else t.pressed.add)('J1FIRE')
        else: t.pressed.discard('J1FIRE')
        t.run_frames(2)
        ok=g('INGAME') and g('STATE')==0; play+=bool(ok)*2; own=g('OWNER')
        for i in range(12):
            p=PL+40*i
            if P(p,'RO_')==10 or not ok or P(p,'DN_'): close(i,f); continue
            x,y=P(p,'IX_'),P(p,'IY_'); b=base[i]
            T=P(p,'TM_')
            if HUM and P(T,'CT_')==p and P(T,'JOY_'): close(i,f); continue
            if b and abs(x-b[1])<=2 and abs(y-b[2])<=2: b[3].append((P(p,'MD_'),'ch' if P(T,'CH_')==p else 'own' if own==p else 'pl'))
            else: close(i,f); base[i]=[f,x,y,[]]
    return play,out
if __name__=='__main__':
    a=[int(x) for x in sys.argv[1:] if x[0]!='-']; n=a[0]; 
    with mp.Pool(7) as p: R=p.map(one,[(s+1,a[1]) for s in range(n)],1)
    play=sum(x[0] for x in R); o=sorted((e for x in R for e in x[1]),reverse=True); net=[e for e in o if 85<=e[4]<=171 and (e[5]<=70 or e[5]>=412)]
    print('play %d s, standstills >=1.5 s: %d; round the nets %d, %d s in all, longest %d frames'%(play//60,len(o),len(net),sum(e[0] for e in net)//60,net[0][0] if net else 0))
    c=collections.Counter((('push' if e[6][0][0][0]!=8 else 'rest'),e[6][0][0][1],'net' if e in net else 'else') for e in o); print(c)
    for e in net[:14]: print('NET',e)
    for e in [e for e in o if e not in net][:14]: print('   ',e)
