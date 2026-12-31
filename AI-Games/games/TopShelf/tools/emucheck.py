"""emucheck.py -- the C core against the Python core: same cycles, RAM and VRAM over a short scripted run.
R0 is left out: it holds the VDP status byte, whose sprite-number bits the C core does not model."""
import sys,os
import run,fastemu
a=run.load(); b=fastemu.load()
ev={60:('J1FIRE',1),68:('J1FIRE',0),110:('J1FIRE',1),118:('J1FIRE',0),140:('J1FIRE',1),148:('J1FIRE',0),190:('J1UP',1),230:('J1RIGHT',1),240:('J1FIRE',1)}
for f in range(int(sys.argv[1]) if len(sys.argv)>1 else 330):
    if f in ev:
        k,d=ev[f]
        for t in (a,b): (t.pressed.add if d else t.pressed.discard)(k)
    a.run_frames(1); b.run_frames(1)
    r=(a.pc==b.pc,bytes(a.scratch)[2:]==bytes(b.scratch)[2:],bytes(a.exp[0x2000:0x4000])==bytes(b.exp[0x2000:0x4000]),bytes(a.vdp.vram)==bytes(b.m.vram),a.cycles==b.m.cyc)
    if not all(r): print('frame',f,'differs: pc pad ram vram cycles',r,hex(a.pc),hex(b.pc),a.cycles,b.m.cyc); sys.exit(1)
print('emucheck: %d frames identical, %d pictures'%(f+1,run.g(a,'NPIC')))
