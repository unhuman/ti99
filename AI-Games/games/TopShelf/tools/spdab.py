"""spdab.py cart.. -- pictures per 9000 frames, 12 games at each of two speeds, the same seeds for every cart (addresses from this build)"""
import sys,multiprocessing as mp,statistics as st,run
S=run.S
def one(a):
    rom,sp,seed=a; t=run.load(rom,True); t.run_frames(75); run.ww(t,S['SPD'],sp); run.ww(t,S['SEED'],seed*2731+7)
    for i in range(3): run.tap(t,'J1FIRE',8); t.run_frames(20)
    run.ww(t,S['TMA']+S['JOY_'],0); n=k=0; 
    for f in range(12000):
        a=run.g(t,'NPIC'); t.run_frames(1)
        if run.g(t,'INGAME') and run.g(t,'STATE')==0: k+=1; n+=(run.g(t,'NPIC')-a)&65535
    return rom,sp,n/k*60
if __name__=='__main__':
    c=sys.argv[1:]
    with mp.Pool(12) as p: R=p.map(one,[(r,s,i) for r in c for s in(1,2) for i in range(12)],1)
    for r in c:
        for s in(1,2): v=[x[2] for x in R if x[:2]==(r,s)]; print('%-32s speed %d  %.3f pictures/s +- %.3f'%(r.split('/')[-1],s,st.mean(v),st.stdev(v)/len(v)**.5))
