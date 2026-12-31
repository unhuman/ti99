"""flow.py -- pictures of every screen of a game"""
import run,os
S=run.S; t=run.load(fast=True); g=lambda n:run.g(t,n); O=run.ROOT+'/artifacts/captures/'; names=[]
def shot(n): t.vdp.png(O+'f_%s.png'%n); names.append(O+'f_%s.png'%n)
t.run_frames(90); shot('title'); run.tap(t,'3',6); shot('title3'); run.tap(t,'1',6); shot('title1')
run.tap(t,'J1FIRE',8); t.run_frames(12); run.tap(t,'J2FIRE',8); shot('two'); run.tap(t,'J1FIRE',8); shot('ready'); run.tap(t,'J2FIRE',8)
t.run_frames(4); run.ww(t,S['TMA']+S['JOY_'],0); run.ww(t,S['TMB']+S['JOY_'],0)
for i in range(9000):
    t.run_frames(1)
    if g('STATE')==2: break
t.run_frames(16); shot('goal1'); t.run_frames(60); shot('goal2')
def end(n):
    while g('STATE')!=0: t.run_frames(1)
    run.ww(t,S['CLKS'],1)
    while g('STATE')!=5: t.run_frames(1)
    t.run_frames(60); shot(n)
end('p1'); run.tap(t,'J1FIRE',8); t.run_frames(60); shot('p2start')
end('p2'); run.tap(t,'J1FIRE',8); t.run_frames(60); run.ww(t,S['TMB']+S['SC_'],g('TMA') and run.rw(t,S['TMA']+S['SC_']))
end('tied'); run.tap(t,'J1FIRE',8); t.run_frames(90); shot('ot'); run.ww(t,S['CLKS'],2)
end('final'); run.tap(t,'J1FIRE',8); t.run_frames(90); shot('back')
import subprocess,sys; subprocess.run([sys.executable,run.HERE+'/sheetcap.py',O+'flow.png','5']+names,check=True); print(len(names),'screens')
