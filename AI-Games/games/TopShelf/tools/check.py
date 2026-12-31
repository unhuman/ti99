"""check.py [name ...] -- every check at once, each in its own process.  A name ending in ! is a broken cart that must fail."""
import sys,os,random,multiprocessing as mp
import run
S=run.S; PL=S['PL']; ROM=run.ROOT+'/build/TOPSHELF_8.bin'
class Bad(Exception): pass
def need(c,*m):
    if not c: raise Bad(' '.join(map(str,m)))
def G(t): return lambda n:run.g(t,n)
def fire(t,k='J1FIRE'): run.tap(t,k,8)
def match(rom=None,cpu=True,two=False,sp=1):
    t=run.load(rom,True); t.run_frames(75); run.ww(t,S['SPD'],sp); fire(t); t.run_frames(20)
    if two: fire(t,'J2FIRE')
    fire(t)
    if two: fire(t,'J2FIRE')
    else: fire(t)
    t.run_frames(60); need(run.g(t,'INGAME') and run.g(t,'NPIC')>3,'no game')
    if cpu: run.ww(t,S['TMA']+S['JOY_'],0)
    return t
def play(t):
    g=G(t)
    for i in range(2000):
        if g('STATE')==0: return
        t.run_frames(1)
    raise Bad('no faceoff ended')
def settle(t):
    "in play and exactly between two updates: a scene set up in the middle of one is half overwritten by it"
    for i in range(400):
        play(t); t.m.stop=S['UPDATE']
        for k in range(20):
            t.run_frames(1)
            if t.m.pc==S['UPDATE']: break
        t.m.stop=0; need(t.m.pc==S['UPDATE'],'no update')
        if run.g(t,'STATE')==0: return
    raise Bad('never between updates in play')
def boxnames():
    d=open(run.ROOT+'/artifacts/gen/bank7.bin','rb').read(); a=S['DFNAME']-0x6030; return d[a:a+84]
BOX=boxnames()
def faceoff(rom=None):
    "the close-up at faceoffs: open well before the drop, drawn as designed in the shirts of the day, nobody in front of it, the puck falls after the drop, all gone after"
    import faceoff as F
    t=match(rom); g=G(t); Z,_=F.tiles(); n=0; least=99
    for a,b in((None,None),(24,21),(9,12)):
        if a is not None:
            t=run.load(rom,True); g=G(t); t.run_frames(75); fire(t); t.run_frames(25); run.ww(t,S['TEAMA'],a); run.ww(t,S['TEAMB'],b); fire(t); fire(t)
        for k in range(2):
            if k: settle(t); run.ww(t,S['TIMER'],5); run.ww(t,S['STATE'],3)
            for i in range(3000):
                if g('STATE')==1 and g('FBK')==4: break
                t.run_frames(1)
            else: raise Bad('no close-up')
            least=min(least,run.sw(g('TIMER'))); need(run.sw(g('TIMER'))>=20,'opens',g('TIMER'),'updates before the drop'); t.run_frames(5); ys=[]; hand=set()
            while g('STATE')==1:
                v=t.m.vram; b0=0x1800+0x400*(t.m.vreg[2]==7); ca,cb=run.rw(t,S['TMA']+S['COL_']),run.rw(t,S['TMB']+S['COL_'])
                need(all(bytes(v[b0+266+32*r:b0+278+32*r])==BOX[12*r:12*r+12] for r in range(7)),'box not whole')
                for c,z in zip(BOX,Z):
                    col=bytes((ca if q>>4==2 else cb if q>>4==3 else q>>4)<<4|q&15 for q in z[8:]); need(bytes(v[0x800+c*8:0x808+c*8])==z[:8] and bytes(v[0x2800+c*8:0x2808+c*8])==col,'tile',c)
                s=t.m.vreg[5]*128; q=[]
                for j in range(32):
                    e=bytes(v[s+4*j:s+4*j+4])
                    if e[0]==0xD0: break
                    q.append(e)
                inb=[e for e in q if 47<e[0]<120 and 64<e[1]<176]; need(len(inb)==2 and {e[2] for e in inb}=={0xE8,0xFC},'in front of the box',[e.hex() for e in inb])
                ys.append(next(e[0] for e in inb if e[2]==0xE8)); hand.add(bytes(v[0x3FE0:0x4000])); 
                if run.sw(g('TIMER'))>1: need(ys[-1]==85,'the puck falls before the drop')
                t.run_frames(1)
            need(ys==sorted(ys) and ys[-1]>=93 and len(hand)==2,'puck',ys[-1],'hands',len(hand)); t.run_frames(10); v=t.m.vram; b0=0x1800+0x400*(t.m.vreg[2]==7); need(not all(bytes(v[b0+266+32*r:b0+278+32*r])==BOX[12*r:12*r+12] for r in(1,2,3)),'the box stays'); n+=1
    return '%d faceoffs, open at least %d updates before the drop'%(n,least)
def scroll(rom=None):
    """the table on screen is the rink from one camera place, and the sprites belong to the same place"""
    d=open(ROM,'rb').read(); o=4*8192+48; rows=[d[o+i*32:o+i*32+32] for i in range(240)]
    t=match(rom); g=G(t); cams=[]; seen=set(); n=0; last=None
    for f in range(5000):
        t.run_frames(1); c=g('CAM'); cams=(cams+[c])[-8:]; seen.add(c); v=bytes(t.m.vram); b=0x1800+0x400*(t.m.vreg[2]==7)
        need(t.m.vreg[5]&~1==(0x3E if t.m.vreg[2]==7 else 0x36),'names and sprites from different pictures')
        near=set(cams)
        ok=[x for x in near if all(v[b+32+32*r:b+64+32*r] in(q,q[:10]+BOX[12*(r-7):12*(r-6)]+q[22:] if 7<=r<14 else q) for r in range(23) for q in(rows[(x&7)//2*60+x//8+r],))]
        need(ok,'frame',f,'the rink on screen is not from any camera place in',sorted(near)); n+=1
        s=v[t.m.vreg[5]*128:t.m.vreg[5]*128+128]; need(any(s[i]==0xD0 for i in range(0,128,4)),'sprite table has no end')
    need(len(seen)>60,'camera hardly moved',len(seen)); return '%d frames, %d camera places'%(n,len(seen))
def scroll_ids(): return scroll(idsrom())
def idsrom():
    d=bytearray(open(ROM,'rb').read()); o=4*8192+48+7680
    for i in range(20,40): d[o+i]=d[o+20]
    p=run.ROOT+'/artifacts/gen/mut_ids.bin'; open(p,'wb').write(d); return p
def title():
    t=run.load(None,True); g=G(t); t.run_frames(75); need(g('LEVEL')==1,'not medium at power-on')
    for k,w in(('1',0),('3',2),('2',1),('J1LEFT',0),('J1LEFT',0),('J1RIGHT',1),('J1RIGHT',2),('J1RIGHT',2)): run.tap(t,k,8); need(g('LEVEL')==w,k,'gives level',g('LEVEL'))
    for k,w in(('4',0),('6',2),('5',1),('J1UP',2),('J1UP',2),('J1DOWN',1),('J1DOWN',0),('J1DOWN',0),('J1UP',1)): run.tap(t,k,8); need(g('SPD')==w and g('LEVEL')==2,k,'gives speed',g('SPD'),'level',g('LEVEL'))
    t.pressed.add('J1FIRE'); t.run_frames(200); need(not g('INGAME') and not g('EARLY0'),'a held button went through two screens'); t.pressed.clear(); t.run_frames(10)
    run.tap(t,'J1DOWN',8); need(g('PLEN')==4,'period length'); run.tap(t,'J1UP',8); run.tap(t,'J1UP',8); need(g('PLEN')==0,'period length up'); a=g('TEAMA'); run.tap(t,'J1RIGHT',8); need(g('TEAMA')!=a,'team')
    for i in range(9): run.tap(t,'J1LEFT',8); need(g('TEAMA')!=g('TEAMB'),'the same team twice')
    t.pressed|={'FCTN','9'}; t.run_frames(8); t.pressed.clear(); t.run_frames(90); need(not g('PLAY2') and g('IDLE')>10,'FCTN 9 did not go back'); need(g('LEVEL')==2,'level was forgotten')
    fire(t); t.run_frames(30); fire(t); fire(t); t.run_frames(8); need(g('INGAME'),'no game after going back'); need(g('CLKS')==120,'clock',g('CLKS')); return 'title, teams, back'
def pause():
    t=match(); g=G(t); play(t); t.run_frames(60); run.tap(t,'P',8); need(g('PAUSED'),'P does not pause'); a=(g('CLKS'),g('PIPX'),g('PIPY')); p=bytes(t.m.exp[PL:PL+480]); t.run_frames(300)
    need(a==(g('CLKS'),g('PIPX'),g('PIPY')) and p==bytes(t.m.exp[PL:PL+480]),'something moved in the pause'); need(vols(t)==[15]*4,'noise in the pause',vols(t))
    run.tap(t,'P',8); t.run_frames(60); need(p!=bytes(t.m.exp[PL:PL+480]),'pause does not end')
    t.pressed|={'FCTN','8'}; t.run_frames(8); t.pressed.clear(); t.run_frames(90); need(not g('INGAME') and g('IDLE')>5,'FCTN 8 did not leave the game'); return 'pause, quit'
def vols(t):
    v=[None]*4
    for i in range(min(t.m.nsnd,65536)):
        b=t.m.snd[i]
        if b&0x90==0x90: v[b>>5&3]=b&15
    return v
def demo():
    t=run.load(None,True); g=G(t)
    for i in range(2600):
        t.run_frames(1)
        if g('INGAME'): break
    need(g('INGAME') and g('DEMO'),'no demonstration'); n=t.m.nsnd; t.run_frames(1200); need(g('NPIC')>400,'demo stands still'); need(vols(t)==[15]*4,'the demo makes noise')
    fire(t); t.run_frames(90); need(not g('INGAME') and not g('DEMO'),'the button does not end the demo'); return 'demo after %d frames'%i
def control():
    t=match(cpu=False); g=G(t); out=[]
    def have():
        play(t); c=run.rw(t,S['TMA']+S['CT_']); run.ww(t,S['OWNER'],c); run.ww(t,S['TMA']+S['RV_'],0); run.ww(t,S['SHOTT'],0)
        run.ww(t,c+S['CO_'],0); run.ww(t,c+S['DN_'],0); t.run_frames(2); return c
    ok=rc=n=0
    for i in range(24):                                     # a tap passes; to nobody = dumped up the ice
        c=have(); s=run.rw(t,S['TMA']+S['SH_']); 
        t.pressed.add('J1FIRE'); t.run_frames(5)
        if g('OWNER')!=c or g('STATE'): t.pressed.clear(); t.run_frames(30); continue
        n+=1; t.pressed.clear(); t.run_frames(6); v=run.rw(t,S['TMA']+S['RV_']); o=g('OWNER'); ok+=o!=c; rc+=v!=0 or S['PL']<=o<S['PL']+200 and o!=c
        if v: need(run.rw(t,S['TMA']+S['CT_'])==v,'the stick does not go to the man the pass is for')
        t.run_frames(70)
    need(n>=8 and ok==n and rc>=n//3,'taps',n,'played',ok,'to a man',rc); out.append('%d taps, %d to a man'%(ok,rc)); ok=pu=0
    for i in range(12):                                     # holding shoots, and winds up first
        c=have(); w=0
        t.pressed.add('J1FIRE')
        for k in range(36): t.run_frames(1); w|=run.rw(t,c+S['PO_'])>0 and g('OWNER')==c
        h=g('OWNER')==c; t.pressed.clear(); st=0
        for k in range(5): t.run_frames(1); st|=g('SHOTT')==S['TMA']
        if h: pu+=1; ok+=bool(w and g('OWNER')!=c and st)
        t.run_frames(80)
    need(pu>=3 and ok>=pu-1,'shots',ok,'of',pu); out.append('%d of %d holds shoot'%(ok,pu)); sw=lu=0
    for i in range(25):
        play(t); o=PL+240+40*(i%5); run.ww(t,S['OWNER'],o); c=run.rw(t,S['TMA']+S['CT_']); t.run_frames(3); t.pressed.add('J1FIRE'); t.run_frames(5)
        sw+=run.rw(t,S['TMA']+S['CT_'])!=c; lu+=run.rw(t,c+S['CK_'])>0; t.pressed.clear(); t.run_frames(40)
    need(sw>=3,'switches',sw); need(lu>=1,'lunges',lu); out.append('%d switches, %d lunges'%(sw,lu))
    for d,k in((0,'J1UP'),(2,'J1RIGHT'),(4,'J1DOWN'),(6,'J1LEFT')):
        play(t); c=run.rw(t,S['TMA']+S['CT_']); run.ww(t,c+S['DN_'],0); run.ww(t,c+S['CK_'],0); t.pressed={k}; t.run_frames(14); need(run.rw(t,c+S['MD_'])==d or run.rw(t,S['TMA']+S['CT_'])!=c or g('STATE'),k,'steers',run.rw(t,c+S['MD_'])); t.pressed=set()
    return ', '.join(out)
def onetimer():
    "the button held while a pass is on its way: the receiver shoots without letting go"
    t=match(cpu=False); g=G(t); T=S['TMA']; tries=hit=0
    for i in range(60):
        play(t); c=run.rw(t,T+S['CT_']); run.ww(t,S['OWNER'],c); run.ww(t,S['SHOTT'],0); run.ww(t,c+S['CO_'],0); run.ww(t,c+S['DN_'],0); t.run_frames(2)
        t.pressed.add('J1FIRE'); t.run_frames(4); t.pressed.clear(); t.run_frames(3); v=run.rw(t,T+S['RV_'])
        if not v: t.run_frames(50); continue
        t.pressed.add('J1FIRE'); got=False
        for k in range(60):
            t.run_frames(1)
            if g('OWNER')==v or g('SHOTT')==T: got=True; break
            if g('OWNER') or g('STATE') or not run.rw(t,T+S['RV_']): break
        if got:
            tries+=1
            for k in range(6): hit+=0; t.run_frames(1); hit_now=g('SHOTT')==T; 
            hit+=hit_now
        t.pressed.clear(); t.run_frames(60)
    need(tries>=5 and hit>=tries*2//3,'one-timers',hit,'of',tries,'passes that arrived'); return '%d of %d'%(hit,tries)
def rules():
    """a score is a goal: every goal adds one, in the right goal, ends change, tie -> overtime -> one goal ends it"""
    t=match(); g=G(t); goals=0; need(run.rw(t,S['TMA'])!=run.rw(t,S['TMB']),'both attack one goal'); a1=run.rw(t,S['TMA']); prev=(0,0); st=0
    for f in range(36000):                                  # until there was a goal
        if f>=9000 and goals: break
        t.run_frames(1); s=g('STATE'); sc=(run.rw(t,S['TMA']+S['SC_']),run.rw(t,S['TMB']+S['SC_'])); run.ww(t,S['CLKS'],99)
        if sc!=prev:
            w=0 if sc[0]>prev[0] else 1; need(sum(sc)==sum(prev)+1,'score jumped'); at=run.rw(t,S['TMB' if w else 'TMA']); y=g('PIPY'); need((y<80)==(at==0),'goal at y',y,'for the team attacking',at); need(105<=g('PIPX')<=151,'goal at x',g('PIPX')); goals+=1; prev=sc
    need(goals>=1,'no goal to look at')
    def endp():
        play(t); run.ww(t,S['CLKS'],1)
        for i in range(600):
            t.run_frames(1)
            if g('STATE')==5: break
        t.run_frames(90); fire(t); t.run_frames(30)
    endp(); need(g('PERIOD')==2 and run.rw(t,S['TMA'])!=a1,'second period'); endp(); need(g('PERIOD')==3 and run.rw(t,S['TMA'])==a1,'third period')
    run.ww(t,S['TMA']+S['SC_'],2); run.ww(t,S['TMB']+S['SC_'],2); endp(); need(g('PERIOD')==4 and g('INGAME'),'no overtime')
    for i in range(40000):
        t.run_frames(1); run.ww(t,S['CLKS'],99)
        if g('STATE')==5: break
    need(sum(run.rw(t,S[x]+S['SC_']) for x in('TMA','TMB'))==5,'overtime did not end with a goal'); t.run_frames(90); fire(t); t.run_frames(90); need(not g('INGAME') and g('IDLE')>3,'not back at the title'); return '%d goals, overtime %d frames'%(goals,i)
def offside(rom=None):
    """staged scenes for both teams and both ends: who is whistled, who is not, and where the faceoff is"""
    out=[]
    for T,first in (('TMA',PL),('TMB',PL+240)):
        for end in (0,2):
            t=match(rom); g=G(t); W=S[T]; O=S['TMB' if T=='TMA' else 'TMA']; Y=lambda y: y if end==0 else 479-y
            def put(p,x,y,on=0):
                for k,v in(('PX_',x*64),('PY_',Y(y)*64),('IX_',x),('IY_',Y(y)),('VX_',0),('VY_',0),('CK_',0),('CO_',on)): run.ww(t,p+S[k],v)
                run.ww(t,p+S['DN_'],0)
            def scene(lines,puck,vel=0,carrier=None,x=190):
                "skaters of T on these lines; the others far off and not allowed at the puck"
                settle(t); run.ww(t,S['MSGT'],0); run.ww(t,W,end); run.ww(t,O,2-end); other=PL+240 if first==PL else PL
                for i,l in enumerate(lines): put(first+40*i,40+i*30,l)
                for i in range(5): put(other+40*i,30+i*8,400,999)
                for k in('SHOTT','OWNER','PREVP'): run.ww(t,S[k],0)
                for q in(W,O):
                    for k in('RV_','OF_','ZI_'): run.ww(t,q+S[k],0)
                run.ww(t,S['LASTP'],first); run.ww(t,S['PIPX'],x); run.ww(t,S['PIPY'],Y(puck)); run.ww(t,S['PX'],x*64); run.ww(t,S['PY'],Y(puck)*64); run.ww(t,S['PVX'],0); v=vel if end else -vel; run.ww(t,S['PVY'],v&65535)
                t.pressed.clear(); run.ww(t,W+S['JOY_'],0)
                if carrier is not None: run.ww(t,W+S['JOY_'],S['JSA']); run.ww(t,W+S['CT_'],first+40*carrier); t.pressed.add('J1DOWN' if end else 'J1UP'); put(first+40*carrier,x,puck+11); run.ww(t,first+40*carrier+S['DIR_'],end*2); run.ww(t,first+40*carrier+S['MD_'],end*2); run.ww(t,first+40*carrier+S['VY_'],(130 if end else -130)&65535); run.ww(t,S['OWNER'],first+40*carrier)
            def watch(n):
                d=0
                for i in range(n):
                    t.run_frames(1); d|=run.rw(t,W+S['OF_'])!=0
                    if g('STATE')==3 and g('FOY') in(206,273): return 'whistle',d
                    if g('STATE'): return 'state %d'%g('STATE'),d
                return 'play',d
            who='%s attacking %s: '%(T,'down' if end else 'up')
            scene([110,240,240,300,300],181,carrier=1); r=watch(14); need(r[0]=='whistle',who+'carried in past a waiting man:',r); need(g('FOY')==(206 if end==0 else 273) and g('FOX')==192,'faceoff spot',g('FOX'),g('FOY'))
            n=0
            while g('STATE')!=1: t.run_frames(1); n+=1; need(n<200,'no faceoff after it')
            play(t); need(g('STATE')==0,'no play after it')
            scene([200,240,240,300,300],181,carrier=1); r=watch(14); need(r==('play',0),who+'everybody onside:',r); need(run.rw(t,W+S['ZI_']),'puck not seen in the zone')
            scene([165,240,240,300,300],195,vel=180,x=200); run.ww(t,first+S['CO_'],999); r=watch(100); need(r[1] and r[0]!='whistle',who+'dumped in, he goes back:',r); need(not run.rw(t,W+S['OF_']),who+'never cleared')
            for l,want in ((110,0),(190,1)):                # a tap up the ice: not to a man who is offside, yes to one who is not
                scene([l,225,280,300,300],214,carrier=1,x=70); t.pressed.add('J1FIRE'); t.run_frames(5); t.pressed.discard('J1FIRE'); t.run_frames(5); v=run.rw(t,W+S['RV_']); need((v==first)==bool(want) and g('OWNER')!=first+40,who+'pass to a man on line',l,': %d'%v)
            scene([110,240,240,300,300],181,vel=20,x=40)
            t.run_frames(30); need(run.rw(t,W+S['OF_']) and not g('STATE'),who+'not delayed'); run.ww(t,S['OWNER'],first+40); put(first+40,60,150); r=watch(6); need(r[0]=='whistle',who+'touched while delayed:',r)
            scene([110,240,240,300,300],181,vel=60); run.ww(t,S['LASTP'],PL+240 if first==PL else PL); r=watch(10); need(not r[1] and r[0]=='play',who+'the others brought it in:',r)
            scene([110,240,240,300,300],181,vel=60); r=[t.run_frames(1) or run.rw(t,W+S['OF_']) for i in range(24) if not run.rw(t,W+S['OF_'])]; need(run.rw(t,W+S['OF_']) and not g('STATE'),who+'not delayed before the goal'); s=run.rw(t,W+S['SC_'])
            run.ww(t,S['PX'],128*64); run.ww(t,S['PIPX'],128); run.ww(t,S['PY'],Y(66)*64); run.ww(t,S['PIPY'],Y(66)); run.ww(t,S['PVX'],0); run.ww(t,S['PVY'],(300 if end else -300)&65535)
            for i in range(5): put(first+40*i,40+30*i,110)
            gk=(PL+440 if first==PL else PL+200); run.ww(t,gk+S['CO_'],99); r=watch(12); need(r[0]=='whistle' and run.rw(t,W+S['SC_'])==s,who+'a goal while offside:',r)
    return '4 ends x 8 scenes'
def norule():
    d=bytearray(open(ROM,'rb').read()); a=S['OFFS']-0xA000; i=0
    code=open(run.ROOT+'/artifacts/gen/main.bin','rb').read(); k=d.find(code[a:a+16]); need(k>=0,'OFFS not found in the cart'); d[k:k+2]=b'\x04\x5B'
    p=run.ROOT+'/artifacts/gen/mut_offs.bin'; open(p,'wb').write(d); return p
def offside_off(): return offside(norule())
def penalty(rom=None):
    """rough play: heat, cooling, warning, box, 5-4, back after 30 seconds or a goal; hits by the other mates do not count"""
    t=match(rom); g=G(t); A,B=S['TMA'],S['TMB']; f=lambda T,k:run.rw(t,T+S[k]); out=[]
    play(t)
    for k in('HOT_','WRN_','CLT_'): run.ww(t,A+S[k],0)
    run.ww(t,A+S['HOT_'],50); run.ww(t,A+S['JOY_'],0); h=f(A,'HOT_'); t.run_frames(60); need(f(A,'HOT_')<=h-5 or f(A,'HOT_')>50,'does not cool',f(A,'HOT_')); 
    def hit(T,human=False,mate=False,own=False):
        "the next lunge of T connects: staged at the red line"
        settle(t); O=B if T==A else A; b,o=(PL,PL+240) if T==A else (PL+240,PL); p=b+(160 if mate else 0)
        if human: run.ww(t,T+S['JOY_'],S['JSA']); run.ww(t,T+S['CT_'],b)
        for q,x in((p,100),(o,108)):
            for k,v in(('PX_',x*64),('PY_',240*64),('IX_',x),('IY_',240),('VX_',0),('VY_',0),('CK_',0),('DN_',0)): run.ww(t,q+S[k],v)
        run.ww(t,S['OWNER'],o if own else o+40); run.ww(t,o+40+S['DN_'],0); run.ww(t,p+S['CK_'],9); h=f(T,'HOT_'); t.run_frames(3); run.ww(t,T+S['JOY_'],0); return h
    run.ww(t,A+S['HOT_'],0); hit(A,own=True); a=f(A,'HOT_'); need(23<=a<=27,'a fair hit heats',a); T4=[]
    while len(T4)<4 and not(T4 and 37<=T4[-1]<=41): run.ww(t,A+S['HOT_'],0); hit(A); T4.append(f(A,'HOT_'))      # again if the carrier had just let the puck go: that is a fair hit
    need(37<=T4[-1]<=41,'a foul one',T4); need(S['HOTWRN']+S['HITBAD']<=S['HOTMAX'],'sent off without a warning'); out.append('hits 26 and 40')
    run.ww(t,A+S['HOT_'],0); hit(A,human=True,mate=True); need(f(A,'HOT_')==0,'a mate cost the person',f(A,'HOT_'))
    run.ww(t,A+S['HOT_'],45); run.ww(t,A+S['WRN_'],0); hit(A,human=True); run.ww(t,A+S['JOY_'],S['JSA']); t.run_frames(3); need(f(A,'WRN_'),'no warning'); run.ww(t,A+S['JOY_'],0)
    for T,b in((A,PL),(B,PL+240)):
        run.ww(t,T+S['HOT_'],90); n=f(T,'PEN_'); hit(T); t.run_frames(3); need(g('STATE')==3 and f(T,'PEN_')==n+1,'no whistle',g('STATE')); need(g('FOY')==(360 if f(T,'ATK_')==0 else 120),'faceoff at',g('FOY'))
        m=bytes(t.m.exp[S['HUDM']:S['HUDM']+28]); need(m[:8]==b' PENALTY' and m[23:24]==b'#','message',m)
        play(t); t.run_frames(80); need(run.rw(t,b+40+S['DN_'])>=0x4000,'he is still on the ice'); 
    m=bytes(t.m.exp[S['HUDN']:S['HUDN']+28]); need(g('STATE') or g('MSGT') or m[9:12]==b'4-4','scoreboard',m)
    x=(run.rw(t,PL+40),run.rw(t,PL+42)); i=0
    while f(A,'BX1_') and i<6000: t.run_frames(1); i+=1; run.ww(t,B+S['HOT_'],0); run.ww(t,A+S['HOT_'],0); x=x if g('STATE')==0 else (run.rw(t,PL+40),run.rw(t,PL+42)); (g('STATE')==0 and f(A,'BX1_')>1) and need(run.rw(t,PL+40+S['DN_'])>=0x4000 and x==(run.rw(t,PL+40),run.rw(t,PL+42)),'moved in the box')
    need(i<6000,'never came back'); play(t); t.run_frames(4); need(run.rw(t,PL+40+S['DN_'])<0x4000,'did not come back'); out.append('box, back')
    run.ww(t,B+S['HOT_'],90); hit(B); t.run_frames(3); need(g('STATE')==3,'second'); play(t); a=f(B,'BX1_'); need(a,'nobody off'); k=0
    s=f(A,'SC_')
    while f(A,'SC_')==s and k<9:
        play(t); y=66 if f(A,'ATK_')==0 else 413; k+=1
        for q,v in(('OWNER',0),('SHOTT',0),('LASTP',PL),('PX',128*64),('PIPX',128),('PY',y*64),('PIPY',y),('PVX',0),('PVY',(-300 if y<99 else 300)&65535)): run.ww(t,S[q],v)
        for T in(A,B): run.ww(t,T+S['OF_'],0); run.ww(t,T+S['ZI_'],65535)
        for q in(200,440): run.ww(t,PL+q+S['CO_'],20)
        t.run_frames(8)
    need(f(A,'SC_')==s+1,'no goal'); need(not f(B,'BX1_'),'a goal does not free him'); play(t); need(run.rw(t,PL+280+S['DN_'])<0x4000,'not back after the goal'); out.append('freed by a goal'); return ', '.join(out)
def patched(name,sym):
    d=bytearray(open(ROM,'rb').read()); a=S[sym]-0xA000; code=open(run.ROOT+'/artifacts/gen/main.bin','rb').read(); k=d.find(code[a:a+16]); need(k>=0,sym,'not found in the cart'); d[k:k+2]=b'\x04\x5B'
    p=run.ROOT+'/artifacts/gen/mut_%s.bin'%name; open(p,'wb').write(d); return p
def noroad():
    "the road colour is never put on"
    d=bytearray(open(ROM,'rb').read()); code=open(run.ROOT+'/artifacts/gen/main.bin','rb').read(); a=S['ROADC']-0xA000; k=d.find(code[a:a+16]); j=d.index(b'\x09\x81',k,k+60); d[j:j+2]=b'\x10\x00'
    p=run.ROOT+'/artifacts/gen/mut_road.bin'; open(p,'wb').write(d); return p
def penalty_off(): return penalty(patched('pen','PENALS'))
def stick():
    """the carrier's puck goes from side to side and the stick on the screen is the one for his way and stride"""
    t=match(); g=G(t); d6=open(run.ROOT+'/artifacts/gen/bank6.bin','rb').read(); o=S['DSTK']-0x6030; off=set(); seen=set(); n=0
    for f in range(6000):
        t.run_frames(1); w=g('OWNER')
        if g('STATE')==0 and w and (w-PL)//40%6<5: off.add((run.rw(t,w+S['DIR_']),run.sw(g('PIPX')-run.rw(t,w+S['IX_'])&65535),run.sw(g('PIPY')-run.rw(t,w+S['IY_'])&65535)))
        v=bytes(t.m.vram); b=0x1B00+0x400*(t.m.vreg[2]==7)
        if v[b-0x300+362:b-0x300+374]==BOX[36:48]: continue             # the close-up: hand and puck wear these two pictures
        for i in range(32):
            e=v[b+4*i:b+4*i+4]
            if e[0]==0xD0: break
            if e[2] in(0xE8,0xFC):
                n+=1; p=v[0x3800+e[2]*8:0x3800+e[2]*8+32]; j=[k for k in range(16) if d6[o+32*k:o+32*k+32]==p]; need(j,'frame',f,'a torn stick picture'); seen.add(j[0])
                body=[v[b+4*q+2] for q in range(32) if v[b+4*q:b+4*q+2]==e[:2] and q!=i]; need(any(x==j[0]*8 for x in body),'frame',f,'stick',j[0],'on a body',body)
    dirs={a[0] for a in off}; need(len(dirs)>=6 and all(len({a[1:] for a in off if a[0]==q})>=3 for q in dirs),'puck does not move',len(off)); need(len(seen)>=8,'only',len(seen),'pictures'); return '%d pictures of the stick in %d frames'%(len(seen),n)
def speed(sp=1):
    t=match(sp=sp); g=G(t); n0=g('NPIC'); c=0; 
    for f in range(9000):
        t.run_frames(1); run.ww(t,S['CLKS'],99)
    n=(g('NPIC')-n0)&65535; F=list(t.m.flip); need(n>=(4440 if sp==2 else 4460),'only',n,'pictures in 9000 frames'); late=100*sum(F[7:])/sum(F); need(late<.5,'late flips %.2f%%'%late); return '%.2f pictures a second, flips in the picture %.2f%%'%(n/150.,late)
def emu():
    import subprocess; r=subprocess.run([sys.executable,run.HERE+'/emucheck.py','330'],capture_output=True,text=True); need(r.returncode==0,r.stdout); return r.stdout.strip()
def soakh():
    import soak; r=soak.one((77,2,9000,True)); need(not isinstance(r,str),r); return 'goals %s'%(r[1][:2],)
def ears(p=run.ROOT+'/artifacts/gen/snd.a99'):
    "every effect has a pitch that stands clear of the crowd for long enough"
    import sndear; b=sndear.main(p,True); need(not b,', '.join(b)); return '%d effects'%len(sndear.NEED)
def ears_old():
    "the first version's effects, which nobody could tell from the crowd"
    return ears(run.HERE+'/snd-first.a99')
def keeper(old=False):
    "a goalie never sends the puck at his own net"
    t=match(); g=G(t); last=pst=0; rel=-99; n=bad=own=0; gk=(PL+200,PL+440); b=t.m.exp
    if old:                                                 # the first version: defencemen behind the net, any direction
        for k in(3,4): run.ww(t,S['PGK']+8*k,84 if k==3 else 172); run.ww(t,S['PGK']+8*k+2,56); run.ww(t,S['PGK']+8*k+6,430)
        q=S['GF1']
        while not(b[q]==2 and b[q+1]==0x81 and b[q+3]==14): q+=2
        run.ww(t,q+2,0x8000)
    for f in range(12000):
        t.run_frames(2); run.ww(t,S['CLKS'],99); o=g('OWNER'); st=g('STATE')
        if last in gk and o==0 and st==0: n+=1; rel=f; v=run.sw(g('PVY')); bad+=abs(v)>30 and (v<0)==(g('PIPY')<240)
        if st==2 and pst!=2: own+=f-rel<45
        last=o; pst=st
    need(n>=8,'only',n,'goalie passes'); need(not bad and not own,bad,'of',n,'passes at his own net,',own,'goals from them'); return '%d passes, all up the ice'%n
def lonewing(rom=None):
    "faceoffs with one wing in the box: the other stands on the side of the middle, 40 dots from the spot; with both or none off, and at centre ice, everybody has his usual place"
    t=match(rom); g=G(t); n=0
    for x in(64,192,128):
        for off in((0,0),(20,0),(0,20),(20,20)):
            settle(t)
            for T in('TMA','TMB'): run.ww(t,S[T]+S['BX1_'],off[0]); run.ww(t,S[T]+S['BX1_']+2,off[1])
            run.ww(t,S['FOX'],x); run.ww(t,S['FOY'],360); run.ww(t,S['STATE'],3); run.ww(t,S['TIMER'],2)
            for i in range(60):
                t.run_frames(1)
                if g('STATE')==1: break
            t.run_frames(3); need(g('STATE')==1 and g('FOX')==x,'no faceoff')
            for T,b in((S['TMA'],PL),(S['TMB'],PL+240)):
                up=run.rw(t,T)==0
                for k in(1,2):
                    if off[k-1]: need(run.rw(t,b+40*k+S['DN_'])>=0x4000,'he should be in the box'); continue
                    own=(-40 if k==1 else 40)*(1 if up else -1); w=own if sum(off)!=20 or x==128 else (40 if x<128 else -40)
                    d=run.rw(t,b+40*k+S['IX_'])-x; need(d==w,'spot',x,'off',off,'team',int(b!=PL),'wing',k,'stands',d,'not',w); n+=1
                P=sorted((run.rw(t,b+40*k+S['IX_'])-x,(run.rw(t,b+40*k+S['IY_'])-360)*(1 if up else -1)) for k in(3,4)); mid=1 if x<128 else -1
                W=[(-28,58),(28,58)] if sum(off)<40 else sorted([(mid*40,14),(mid*22,42)]) if x!=128 else sorted([(-40 if up else 40,14),(0,42)])
                need(P==W,'spot',x,'off',off,'team',int(b!=PL),'defence',P,'not',W); n+=2
            for T in('TMA','TMB'): run.ww(t,S[T]+S['BX1_'],0); run.ww(t,S[T]+S['BX1_']+2,0)
    return '%d wings and defencemen in their places'%n
def g0(t,n): return run.g(t,n)
def manual():
    "I on the title: every page of the instructions as written, forward and back, out by fire, by I and by FCTN 9; the tune plays on; no press counts twice"
    import help as hp; from sndlog import Chip
    def rows(t):
        v=t.m.vram; font={}
        b6=open(run.ROOT+'/artifacts/gen/bank6.bin','rb').read(); o=S['DFONT']-0x6030
        for c in range(32,96): font.setdefault(bytes(b6[o+8*(c-32):o+8*(c-32)+8]),chr(c))
        return [''.join(font.get(bytes(v[(r*32+c)*8:(r*32+c)*8+8]),'~') for c in range(32)) for r in range(24)]
    def want(i):
        w=[[' ']*32 for _ in range(24)]
        for y,x,c,s in hp.lines(i): w[y][x:x+len(s)]=s
        return [''.join(r) for r in w]
    def shown(t,i):
        a,b=rows(t),want(i)
        for r in range(24): need(a[r]==b[r],'page',i+1,'line',r,repr(a[r]),'not',repr(b[r]))
        for y,x,c,s in hp.lines(i): need(t.m.vram[0x2000+(y*32+x)*8]==c,'colour',i+1,s)
        n=sum(hp.PAGES[i][2],()); need(bytes(t.m.vram[0x1B00:0x1B00+len(n)])==bytes(n) and t.m.vram[0x1B00+len(n)]==0xD0,'sprites of page',i+1)
    def title(t): return 'INSTRUCTIONS' in rows(t)[22] and 'EASY' in rows(t)[20]
    N=len(hp.PAGES); t=run.load(fast=True); t.run_frames(75); need(title(t),'no title'); t.pressed={'I'}; t.run_frames(200); shown(t,0); t.pressed=set(); t.run_frames(10); shown(t,0)
    for i in range(1,N): t.pressed={('J1FIRE','I','J1RIGHT','Q')[i%4]}; t.run_frames(100); t.pressed=set(); t.run_frames(10); shown(t,i)
    for i in range(N-2,-1,-1): t.pressed={'J1LEFT'}; t.run_frames(100); t.pressed=set(); t.run_frames(10); shown(t,i)
    t.pressed={'J1LEFT'}; t.run_frames(60); t.pressed=set(); t.run_frames(10); shown(t,0)
    for i in range(1,N): t.pressed={'J1FIRE'}; t.run_frames(8); t.pressed=set(); t.run_frames(90); shown(t,i)
    t.pressed={'J1FIRE'}; t.run_frames(200); need(title(t),'fire on the last page: no title'); t.pressed=set(); t.run_frames(20); need(title(t),'the title went on by itself')
    t.pressed={'I'}; t.run_frames(8); t.pressed=set(); t.run_frames(90); shown(t,0); t.pressed={'FCTN','9'}; t.run_frames(120); need(title(t),'FCTN 9'); t.pressed=set(); t.run_frames(10)
    for i in range(N+1): t.pressed={'I'}; t.run_frames(8); t.pressed=set(); t.run_frames(110)
    need(title(t),'I on the last page'); fire(t); t.run_frames(60); need(not title(t),'no start after it')
    k=0; ALL=[x for x in __import__("ti99emu_base").KEYS if x not in('FCTN','SHIFT','CTRL','S','J','J1LEFT','J2LEFT')]
    t=run.load(fast=True); t.run_frames(75); lv=(g0(t,'LEVEL'),g0(t,'SPD'))
    while k<len(ALL):                                       # every key there is, in turn, title after the last page
        t.pressed={'I'}; t.run_frames(8); t.pressed=set(); t.run_frames(90)
        for i in range(1,N+1):
            x=ALL[k%len(ALL)]; k+=1; t.pressed={x}; t.run_frames(100); need(title(t) if i==N else g0(t,'HPAGE')==i,x,'does not go on from page',i); need((g0(t,'LEVEL'),g0(t,'SPD'))==lv,x,'changed the settings'); t.pressed=set(); t.run_frames(12)
    t.pressed={'I'}; t.run_frames(8); t.pressed=set(); t.run_frames(90)
    for x in('FCTN','SHIFT','CTRL'): t.pressed={x}; t.run_frames(60); need(g0(t,'HPAGE')==0,x,'alone goes on'); t.pressed=set(); t.run_frames(10)
    for x in('S','J','J2LEFT','J1LEFT'):
        t.pressed={'A'}; t.run_frames(8); t.pressed=set(); t.run_frames(90); need(g0(t,'HPAGE')==1,'A'); t.pressed={x}; t.run_frames(100); need(g0(t,'HPAGE')==0,x,'does not go back'); t.pressed=set(); t.run_frames(10)
    def notes(keys,n=700):
        t=run.load(fast=True); c=Chip(); p=0; out=[]
        for f in range(n):
            t.pressed={keys[f//110%len(keys)]} if keys and f>80 and f%110<8 else set(); t.run_frames(1)
            while p!=t.m.nsnd: c.w(t.m.snd[p&65535]); p+=1
            v=[(c.f[i],c.a[i]) for i in range(3)]
            if not out or out[-1]!=v: out.append(v)
        return out
    a,b=notes([]),notes(['I']); m=min(len(a),len(b))-2; need(a[:m]==b[:m],'the tune changes'); need(len(b)>=.9*len(a),'the tune drags',len(b),len(a)); return '%d pages, forward and back, %d keys go on; %d of %d notes in the same time'%(N,len(ALL),len(b),len(a))
def smacks(rom=None):
    "the bench smacks its sticks in the last two seconds of a penalty, four times a second, and at no other time; either team, either place in the box"
    t=match(rom); g=G(t); out=[]
    for T in('TMA','TMB'):
        for k in(0,2):
            for a in range(9):
                play(t); [run.ww(t,S[q]+S['BX1_']+j,0) for q in('TMA','TMB') for j in(0,2)]; t.run_frames(4); run.ww(t,S['CLKS'],90); run.ww(t,S['CLKF'],0); run.ww(t,S[T]+S['BX1_']+k,5); lo=[S['SNSMAK']]; q=run.rw(t,S['SNSMAK']+4)
                n={}; p=0; ok=True
                for f in range(420):
                    t.run_frames(1); v=run.rw(t,S['VOICE']); left=run.rw(t,S[T]+S['BX1_']+k); on=q<=v<=q+4; n[left]=n.get(left,0)+(on and not p); p=on
                    if g('STATE'): ok=False; break
                if ok: break
            else: raise Bad('play never lasts')
            need(not n.get(5) and not n.get(4) and not n.get(3) and not n.get(0),'smacks at another time',n); need(6<=n.get(2,0)+n.get(1,0)<=8,'smacks',n); out.append(n[2]+n[1])
    return 'smacks per penalty: %s'%out
def song_on():
    "without the stop at the end of the break"
    d=bytearray(open(ROM,'rb').read()); code=open(run.ROOT+'/artifacts/gen/main.bin','rb').read(); a=S['BK9']-0xA000; k=d.find(code[a-24:a+16]); need(k>=0 and d[k+24:k+26]==b'\x06\xa0','BK9 not found'); d[k+24:k+28]=b'\x10\x00'*2
    p=run.ROOT+'/artifacts/gen/mut_song.bin'; open(p,'wb').write(d); return p
def songcheck(rom=None):
    "between periods one of the songs, note for note, never the same twice running; the title tune stays at the end of the game"
    import songs; from sndlog import Chip
    t=match(rom); g=G(t); names=list(songs.SONGS); seen=[]; c=Chip(); p=0
    for k in range(14):
        play(t); run.ww(t,S['PERIOD'],1+k%2); run.ww(t,S['TMA']+S['SC_'],2); run.ww(t,S['CLKS'],1); hear=[[],[],[]]; at=None
        for f in range(1400):
            t.run_frames(1)
            while p!=t.m.nsnd: c.w(t.m.snd[p&65535]); p+=1
            if g('STATE')==5 and run.rw(t,S['VOICE']):
                at=at or f
                for i in range(3):
                    if c.a[i]==songs.VOL[i] and (not hear[i] or hear[i][-1]!=c.f[i]): hear[i].append(c.f[i])
                if f>at+700: break
        need(at,'no song in the break'); q=names[g('LASTSG')-1]; need(not seen or seen[-1]!=q,'twice running',q); seen.append(q)
        for i in range(3):
            w=[songs.div(n) for _,n in songs.SONGS[q][i] if n is not None]; w=[x for j,x in enumerate(w) if not j or x!=w[j-1]]; w=(w*9)[:len(hear[i])]
            w=[x for j,x in enumerate(w) if not j or x!=w[j-1]][:len(hear[i])-2]; need(len(w)>=5 and hear[i][:len(w)]==w,q,'voice',i,'plays',hear[i][:12],'not',w[:12])
        fire(t); t.run_frames(12); left=0
        for f in range(150):
            t.run_frames(1); left+=any(S['SNGBUF']<=run.rw(t,S['VOICE']+8*i)<S['SNGBUF']+0x1700 for i in range(3))
        need(g('STATE')!=5 and g('INGAME'),'the break does not end'); need(not left,q,'plays on into the period,',left,'frames')
    need(len(set(seen))>=5,'only',set(seen)); return '%d breaks, %d songs'%(len(seen),len(set(seen)))
def draws():
    "faceoffs by speed and level: the computer is quicker with each step of either; a press before its time wins, after it loses; too early loses, but on easy a second press can win; the referee waits less at speed"
    D=[(16,11),(12,10),(9,8),(12,10),(8,8),(6,7),(9,8),(6,7),(5,5)]; M=[]; H=[]; n=0
    for sp in range(3):
        t=match(cpu=False,sp=sp); g=G(t); A=S['TMA']; hold=[]
        for lv in range(3):
            run.ww(t,S['LEVEL'],lv); q=[]
            for k in range(28):
                settle(t); run.ww(t,S['STATE'],3); run.ww(t,S['TIMER'],2); t.pressed=set()
                for i in range(60):
                    t.run_frames(1)
                    if g('STATE')==1: break
                t.run_frames(4); need(g('STATE')==1,'no faceoff'); c=g('CREACT'); q.append(c); hold.append(run.sw(g('TIMER')))
                kind=k%4; press=[None,c-4,c+3,None][kind]                   # nobody, in time, late, too early
                if kind==3: t.pressed={'J1FIRE'}; t.run_frames(6); t.pressed=set(); t.run_frames(4); need(g('EARLY0'),'too early not seen'); press=c-3 if lv==0 else 3
                while g('STATE')==1:
                    if press is not None and run.sw(g('TIMER'))<=-press: t.pressed={'J1FIRE'}
                    t.run_frames(1)
                me=g('LASTP')<PL+240; want=kind==1 or kind==3 and lv==0; n+=1
                need(me==want,'speed',sp,'level',lv,('nobody pressed','pressed in time','pressed late','too early')[kind],'computer at',c,'pressed at',press,'won' if me else 'lost')
            lo,m=D[sp*3+lv]; need(all(lo<=x<lo+m for x in q) and len(set(q))>=min(4,m-1),'computer presses at',sorted(set(q)),'not',lo,'-',lo+m-1); M.append(sum(q)/len(q))
        H.append(sum(hold)/len(hold))
    for sp in range(3):
        for lv in range(3): need((lv==0 or M[sp*3+lv]<M[sp*3+lv-1]) and (sp==0 or M[sp*3+lv]<M[sp*3-3+lv]),'not quicker at',sp,lv,M)
    need(H[0]>H[1]+5 and H[1]>H[2]+2,'referee waits',H); return '%d faceoffs; computer presses after %s hundredths'%(n,' '.join('%d'%(x*100/30) for x in M))
def goalreal(a=None):
    "real one-player games: whenever my goalie catches it, a tap at any moment, even at once, sends the puck off within a third of a second, the way the stick points"
    import math,random
    if a is None:
        R=[goalreal(i) for i in range(1,9)]
        L=[x for q in R for x in q]; bad=[x for x in L if not x[0]]; need(len(L)>=40,'only',len(L),'catches'); need(not bad,len(bad),'of',len(L),bad[:4]); k=[sum(x[-1]==q for x in L) for q in('man','cleared','blocked')]; need(k[2]<=len(L)//5,'blocked',k); return '%d catches in real games, %d passed to a man, %d cleared, %d blocked'%(len(L),*k)
    r=random.Random(a); t=match(cpu=False); g=G(t); A=S['TMA']; gk=PL+200; t.run_frames(a*7); out=[]; last=0
    for f in range(9000):
        t.run_frames(1); o=g('OWNER')
        if o==gk and last!=gk and g('STATE')==0:
            up=run.rw(t,A)==0; f0='J1UP' if up else 'J1DOWN'; ks=r.choice([(),(f0,),('J1LEFT',),('J1RIGHT',),(f0,'J1LEFT'),(f0,'J1RIGHT')]); d=r.choice((1,3,6,10,14,24,40)); t.pressed=set(ks); t.run_frames(d); t.pressed=set(ks)|{'J1FIRE'}; i=0
            while i<200 and g('OWNER')==gk and g('STATE')==0:
                if i==5: t.pressed=set(ks)
                t.run_frames(1); i+=1
            if g('STATE')==0:
                t.run_frames(1); vx,vy=run.sw(g('PVX')),run.sw(g('PVY')); dx=('J1RIGHT' in ks)-('J1LEFT' in ks); dy=(f0 in ks)*(-1 if up else 1); c=(vx*dx+vy*dy)/(math.hypot(vx,vy) or 1)/(math.hypot(dx,dy) or 1)
                hit=math.hypot(vx,vy)<80                      # it struck a man at his feet: a quarter of the speed, turned round
                out.append((i<=20 and (hit or (not ks or c>.4) and vy*(-1 if up else 1)>-40),ks,'press after',d,'left after',i,'v',vx,vy,'blocked' if hit else 'man' if run.rw(t,A+S['RV_']) else 'cleared'))
            t.pressed=set()
        last=g('OWNER')
        if f%12==0 and last!=gk: t.pressed={r.choice(['J1UP','J1DOWN','J1LEFT','J1RIGHT'])}|({'J1FIRE'} if r.random()<.3 else set())
    return out
def goaliestick(rom=None):
    "you pass for your goalie: the ring goes to him, stick and button send it that way, never at his own net; nothing done: 3 seconds, or a whistle when an opponent is at him"
    t=match(rom,cpu=False,two=True); g=G(t); settle(t); n=0; got=set(); auto=[]; whis=0; rec=0
    for case in range(44):
        tm,js,k0=((S['TMA'],'J1',PL),(S['TMB'],'J2',PL+240))[case&1]; gk=k0+200; opp=PL+240-(k0-PL); kind=case//2
        for a in range(60):
            settle(t); t.pressed.clear(); atk=run.rw(t,tm); s=-1 if atk==0 else 1             # s: up the ice
            for i in range(5): run.ww(t,opp+40*i,64*(30+48*i)); run.ww(t,opp+40*i+2,64*240); run.ww(t,opp+40*i+S['DN_'],60)
            x,y=run.rw(t,gk+S['IX_']),run.rw(t,gk+S['IY_']); run.ww(t,S['OWNER'],0); run.ww(t,gk+S['CO_'],0); run.ww(t,S['SHOTT'],0); run.ww(t,S['PX'],x*64); run.ww(t,S['PY'],(y+s*4)*64); run.ww(t,S['PVX'],0); run.ww(t,S['PVY'],-s*64&65535)
            for i in range(12):
                t.run_frames(1)
                if g('OWNER')==gk: break
            if g('OWNER')==gk: break
        else: raise Bad('the goalie never holds it')
        t.run_frames(2); need(run.rw(t,tm+S['CT_'])==gk,'the ring is not on the goalie',case); n+=1
        if kind<18:
            d=kind%9; ks=[(),('UP',),('UP','RIGHT'),('RIGHT',),('DOWN','RIGHT'),('DOWN',),('DOWN','LEFT'),('LEFT',),('UP','LEFT')][d]
            t.run_frames(24); need(g('OWNER')==gk,'let go by himself'); t.pressed={js+k for k in ks}; t.run_frames(6); need(g('OWNER')==gk,'the stick alone passes'); t.pressed|={js+'FIRE'}
            for i in range(8):
                t.run_frames(1)
                if g('OWNER')!=gk: break
            need(g('OWNER')==0,'the button does not pass',ks); t.run_frames(1); vx,vy=run.sw(g('PVX')),run.sw(g('PVY'))*s; r=run.rw(t,tm+S['RV_']); need(vy>=-30,'at his own net',ks,vx,vy); got.add((case&1,d))
            if ks and 'RIGHT' in ks: need(vx>0,ks,'went',vx,vy)
            if ks and 'LEFT' in ks: need(vx<0,ks,'went',vx,vy)
            t.run_frames(6); c=run.rw(t,tm+S['CT_']); need((c-PL)//40%6<5,'the ring stays on the goalie'); rec+=r!=0; t.pressed.clear(); t.run_frames(20)
            need(g('STATE') in(0,3) and g('OWNER')!=gk,'state',g('STATE'))
        else:
            near=kind>=20
            if near: run.ww(t,opp,64*(run.rw(t,gk+S['IX_'])+8)); run.ww(t,opp+2,64*(y+s*12)); run.ww(t,opp+S['DN_'],0)
            for i in range(300):
                if near and g('OWNER')==gk: run.ww(t,opp+S['DN_'],0); run.ww(t,opp,64*(run.rw(t,gk+S['IX_'])+8)); run.ww(t,opp+2,64*(y+s*12))
                else:
                    for q in range(5): run.ww(t,opp+40*q+S['DN_'],60)
                t.run_frames(1)
                if g('OWNER')!=gk or g('STATE')!=0: break
            if near: need(g('STATE')==3 and 50<=i<=75,'pressed: state',g('STATE'),'after',i,'case',case,'nearest',g('NEARD'),[(run.rw(t,q+S['IX_']),run.rw(t,q+S['IY_']),run.rw(t,q+S['DN_'])) for q in(gk,opp)],'joy',run.rw(t,tm+S['JOY_'])); whis+=1; run.ww(t,S['TIMER'],2)
            else: need(g('STATE')==0 and 165<=i<=190,'by himself after',i,'state',g('STATE')); auto.append(i)
    return '%d holds, %d ways, %d to a man, %d whistles, by himself after %.1f s'%(n,len(got),rec,whis,sum(auto)/len(auto)/60)
def menutune(old=False):
    "changing the settings on the title leaves the tune alone: the same notes as when nobody touches a key"
    from sndlog import Chip
    def notes(keys):
        t=run.load(fast=True); c=Chip(); p=0; out=[]; clicks=0; t.run_frames(75)
        if old: d=S['SNCLIK']; [run.ww(t,d+2*i,run.rw(t,S['SNTICK']+2*i)) for i in range(4)]   # the click on the melody's voice
        for f in range(1200):
            t.pressed={keys[f//40%len(keys)]} if keys and f%40<8 else set(); t.run_frames(1); clicks+=run.rw(t,S['VOICE']+24)!=0
            while p!=t.m.nsnd: c.w(t.m.snd[p&65535]); p+=1
            v=[(c.f[i],c.a[i]) for i in range(3)]
            if not out or out[-1]!=v: out.append(v)
        return out,clicks
    a,_=notes([]); b,k=notes(['1','6','J1LEFT','J1UP','3','4','J1RIGHT','J1DOWN','2','5']); need(len(a)>40,'no tune',len(a)); m=min(len(a),len(b))-3
    need(a[:m]==b[:m],'the tune changes at note',next((i for i in range(m) if a[i]!=b[i]),0),'of',m); need(k>30,'no clicks',k); return '%d notes the same with 30 key presses'%m
def innet(old=False):
    "a scored puck ends at the back of the net, inside it, fast or slow, straight or from the side"
    n=0
    for top in(1,0):
        for vy,vx,x in((400,0,128),(110,0,120),(300,220,116),(300,-220,140),(90,60,136)):
            t=match(); g=G(t); play(t); y=66 if top else 413
            if old: a=S['NETPUK']; t.m.exp[a]=4; t.m.exp[a+1]=0x5B
            for q,v in(('OWNER',0),('SHOTT',0),('LASTP',PL),('PX',x*64),('PIPX',x),('PY',y*64),('PIPY',y),('PVX',vx&65535),('PVY',(-vy if top else vy)&65535)): run.ww(t,S[q],v)
            for T in('TMA','TMB'): run.ww(t,S[T]+S['OF_'],0); run.ww(t,S[T]+S['ZI_'],65535)
            for q in(200,440): run.ww(t,PL+q+S['CO_'],20)
            i=0
            while g('STATE')!=2 and i<20: t.run_frames(1); i+=1
            need(g('STATE')==2,'no goal',top,vy,vx,x); tr=[]
            for i in range(60): t.run_frames(1); tr.append((g('PIPX'),g('PIPY')))
            need(all(112<=a<=143 for a,b in tr),'through the side',tr); d=[(64-b if top else b-415) for a,b in tr]; need(d[-1]==10 and max(d)<=10 and d==sorted(d),'lies',d[-1],'dots in',d[:12]); n+=1
    return '%d goals, all at the back of the net'%n
def icing(rom=None):
    "sent from the own half over the far goal line: whistle, faceoff at home; not from past the red line, not when touched, not a man short"
    n=0
    for T,first in(('TMA',PL),('TMB',PL+240)):
        for end in(0,2):
            t=match(rom); g=G(t); W=S[T]; O=S['TMB' if T=='TMA' else 'TMA']; other=PL+240 if first==PL else PL; Y=lambda y: y if end==0 else 479-y
            for what,line,want in(('from home',300,1),('past the red line',228,0),('touched by a mate',300,0),('touched by the goalie',300,0),('a man short',300,0),('both a man short',300,1)):
                settle(t); run.ww(t,W,end); run.ww(t,O,2-end); run.ww(t,S['MSGT'],0)
                for q in(W,O):
                    for k in('RV_','OF_','ZI_','BX1_','JOY_','HOT_'): run.ww(t,q+S[k],0)
                if 'short' in what: run.ww(t,W+S['BX1_'],20)
                if 'both' in what: run.ww(t,O+S['BX1_'],20)
                def put(p,x,y):
                    for k,v in(('PX_',x*64),('PY_',Y(y)*64),('IX_',x),('IY_',Y(y)),('VX_',0),('VY_',0),('CK_',0),('DN_',0),('CO_',0)): run.ww(t,p+S[k],v)
                for i in range(5): put(first+40*i,60+30*i,320); put(other+40*i,190+8*i,300)
                for q in(200,440): run.ww(t,PL+q+S['CO_'],999)
                put(first,40,line+11); run.ww(t,S['SHOTT'],0); run.ww(t,S['LASTP'],first); run.ww(t,S['ICOW'],first); run.ww(t,S['OWNER'],0)
                for q,v in(('PX',40*64),('PIPX',40),('PY',Y(line)*64),('PIPY',Y(line)),('PVX',0),('PVY',(560 if end else -560)&65535)): run.ww(t,S[q],v)
                got=0; far=999
                for f in range(120):
                    t.run_frames(1); y=g('PIPY'); far=min(far,Y(y))
                    if f==12 and 'touched' in what: run.ww(t,S['LASTP'],first+40 if 'mate' in what else other+200)
                    if g('STATE'): got=g('STATE')==3; break
                need(far<62,T,end,what,'the puck did not get there',far); need(bool(got)==bool(want),T,'attacking',end,what,': whistle' if got else ': none'); n+=1
                if got: need(g('FOX')==64 and g('FOY')==(360 if end==0 else 120),'faceoff at',g('FOX'),g('FOY')); need(b'ICING' in bytes(t.m.exp[S['HUDM']:S['HUDM']+28]),'no message')
                for q in(W,O): run.ww(t,q+S['BX1_'],0)
    return '%d scenes'%n
def netpath(rom=None):
    "a skater on one side of a net reaches a puck on any other side of it"
    n=worst=0
    for top in(1,0):
        t=match(rom); g=G(t); Y=lambda y: y if top else 479-y; p=PL+40*2
        spots=[(128,39),(112,39),(146,39),(128,72),(110,70),(148,70),(98,55),(158,55)]
        for a in spots:
            for b in spots:
                if a==b: continue
                settle(t)
                for f in range(301):
                    for q in range(12):
                        if PL+40*q!=p: run.ww(t,PL+40*q+S['DN_'],0x3000)
                        run.ww(t,PL+40*q+S['CO_'],99)
                    for T in('TMA','TMB'):
                        for k,v in(('OF_',0),('ZI_',65535),('JOY_',0),('RV_',0),('HOT_',0)): run.ww(t,S[T]+S[k],v)
                    for q,v in(('OWNER',0),('SHOTT',0),('ICOW',0),('PX',b[0]*64),('PIPX',b[0]),('PY',Y(b[1])*64),('PIPY',Y(b[1])),('PVX',0),('PVY',0),('CLKS',99)): run.ww(t,S[q],v)
                    if f==0:
                        for k,v in(('PX_',a[0]*64),('PY_',Y(a[1])*64),('IX_',a[0]),('IY_',Y(a[1])),('VX_',0),('VY_',0),('CK_',0),('DN_',0),('MD_',8)): run.ww(t,p+S[k],v)
                    t.run_frames(1); need(g('STATE')==0,'play stopped',a,b); d=abs(run.rw(t,p+S['IX_'])-b[0])+abs(run.rw(t,p+S['IY_'])-Y(b[1]))
                    if d<=12: break
                need(d<=12,'top' if top else 'bottom','net: from',a,'to',b,'stands at',run.rw(t,p+S['IX_']),run.rw(t,p+S['IY_'])); n+=1; worst=max(worst,f)
    return '%d ways round a net, the longest %d frames'%(n,worst)
def netside(old=False):
    "a body check cannot push a skater through the side of a net"
    n=0
    for top in(1,0):
        for x,to in((104,106),(103,107),(152,150),(153,149)):
            for vy in(-60,0,60):
                t=match(); g=G(t); settle(t); p=PL+40; y=55 if top else 428
                if old:                                     # stops at the pushed place, inside
                    b=t.m.exp; a=S['MP28']; i=next(i for i in range(a,a+20,2) if bytes(b[i:i+4])==bytes((2,5,0x1A,0x20))); b[i+2],b[i+3]=divmod(to*64,256); i=next(i for i in range(a,a+24,2) if bytes(b[i:i+4])==bytes((2,5,0x26,0))); b[i+2],b[i+3]=divmod(to*64,256)
                for k,v in(('PX_',to*64),('PY_',y*64),('IX_',x),('IY_',y),('VX_',0),('VY_',vy&65535),('CK_',0),('DN_',0)): run.ww(t,p+S[k],v)
                for f in range(90):
                    t.run_frames(1)
                    if g('STATE'): break
                    q=run.rw(t,p+S['IX_']),run.rw(t,p+S['IY_']); need(f<3 or not(105<=q[0]<=151 and(46<=q[1]<=64 or 418<=q[1]<=438)),'inside the net at',q,'pushed from',x,'to',to)
                n+=1
    return '%d pushes'%n
def flicker(old=False):
    "four sprites a line: nobody is invisible for more than a moment, and both sprite tables of a picture hold the same sprites"
    import flick
    fr=[]
    for seed in(1,2,3):
        t=match(); g=G(t); run.ww(t,S['SEED'],seed*2731); 
        if old: a=S['SECOND']; e=t.m.exp; i=next(i for i in range(a,a+24,2) if e[i]==2 and e[i+1]==0x80 and e[i+3]==2); e[i+3]=0       # always "late": one table a picture
        last=None; rec=[]; two=n=0
        for f in range(2500):
            t.run_frames(1); run.ww(t,S['CLKS'],99)
            if g('STATE'): rec.append(None); last=None; continue
            v=bytes(t.m.vram); b=t.m.vreg[5]*128; e=[tuple(v[b+4*i:b+4*i+4]) for i in range(32)]; e=e[:next(i for i in range(32) if e[i][0]==0xD0)]; k=(g('NPIC'),t.m.vreg[2])
            if last and last[0]==t.m.vreg[2] and last[1]!=b: need(sorted(e)==sorted(last[2]),'the two tables differ',sorted(e),sorted(last[2])); two+=1
            n+=1; last=(t.m.vreg[2],b,e); rec.append((k,e,t.m.vreg[5]&1))
        fr+=[x and flick.seen(x) for x in flick.track(rec)]+[None]
    s,bad=flick.score(fr,(15,20,6)); need(not bad,s); need(two>n*.3,'only',two,'second tables in',n,'frames'); return s
def summary():
    "no crowd on the summary after a period and after the game, even when the period ends in a roar"
    from sndlog import Chip
    out=[]
    for per in(1,3):
        t=match(); g=G(t); c=Chip(); p=0; play(t); run.ww(t,S['PERIOD'],per); run.ww(t,S['TMA']+S['SC_'],2); run.ww(t,S['CLKS'],1); n=heard=0
        for f in range(900):
            t.run_frames(1)
            if g('STATE')<4: run.ww(t,S['EXCITE'],40)
            while p!=t.m.nsnd: c.w(t.m.snd[p&65535]); p+=1
            if g('STATE')==5: 
                n+=1
                if n>20: need(c.a[3]==15,'crowd on the summary after period',per,c.a); heard+=min(c.a[:3])<15
        need(n>200,'no summary',n); need(per==1 or heard,'no tune after the game'); out.append(n)
    return '%d and %d frames without crowd'%tuple(out)
def sounds():
    "in a real game: passes, shots, hits reach the chip, the crowd steps back under them, and the title after a game has no crowd"
    from sndlog import Chip
    t=match(); g=G(t); c=Chip(); p=0; hit={}; tot={k:0 for k in('SH_','HI_','SC_')}
    def step():
        nonlocal p
        t.run_frames(1)
        while p!=t.m.nsnd: c.w(t.m.snd[p&65535]); p+=1
    for f in range(36000):                                  # until the horn was heard
        if f>=9000 and hit.get(9,15)==0: break
        if f>=9000: run.ww(t,S['CLKS'],99)
        step(); v=[run.rw(t,S['VOICE']+8*i) for i in range(4)]; q=run.rw(t,S['VOICE']+20)
        if v[2]: hit[q]=min(hit.get(q,15),c.a[2]); 
        if (v[0] or v[1] or v[2]) and not v[3] and c.a[3]<12: hit['loud']=hit.get('loud',0)+1
    need(hit.get(4,15)==0,'shots and saves',hit); need(hit.get(5,15)==0,'hits',hit); need(hit.get(9,15)==0,'goal horn',hit); need(hit.get('loud',0)<9,'crowd over effects',hit)
    t.pressed={'FCTN','9'}; 
    for f in range(600):
        if f==10: t.pressed=set()
        if f==60: t.pressed={'FCTN','9'}
        if f==70: t.pressed=set()
        step(); 
        if f>150: need(c.a[3]==15,'crowd on the title',c.a)
    need(not g('INGAME') and min(c.a[:3])<9,'not on the title with its tune',c.a); return 'shots, hits, horn heard; title without crowd'
def colours(rom=None):
    "every one of the 992 pairings: the routine in the cart gives the right hand team a colour that can not be mistaken for the other's; then the real screen and match for a few"
    t=run.load(rom,True); t.run_frames(75); g=G(t); T=S['TEAMS']; like=[{4,5,7},{6,8,9,13},{2,3,12},{10,11},{1}]; swaps=0
    fire(t); t.run_frames(25); wp=0x8300
    own=[t.m.exp[T+32*i+17] for i in range(32)]; road=[t.m.exp[T+32*i+16] for i in range(32)]; names={bytes(t.m.exp[T+32*i:T+32*i+2])+bytes(t.m.exp[T+32*i+14:T+32*i+15]) for i in range(32)}
    need(len(names)==32,'two teams with one short name'); a0,b0=g('TEAMA'),g('TEAMB'); pads=bytes(t.m.pad); ex=bytes(t.m.exp); pc=t.m.pc
    for a in range(32):
        for b in range(32):
            if a==b: continue
            run.ww(t,S['TEAMA'],a); run.ww(t,S['TEAMB'],b); run.ww(t,wp+22,S['CO1']); t.m.pc=S['ROADC']; t.m.stop=S['CO1']; t.run_frames(1); t.m.pc!=S['CO1'] and t.run_frames(1); need(t.m.pc==S['CO1'],'ROADC did not return'); c=run.rw(t,wp+2)
            need(c in(own[b],road[b]),'not his colour',a,b,c); need(not any(own[a] in f and c in f for f in like) and c not in(0,7,14,15),'teams',a,b,'wear',own[a],c); swaps+=c!=own[b]
            t.m.pad[:]=pads
    t.m.exp[:]=ex; t.m.stop=0; t.m.pc=pc
    for a,b in((26,15),(25,26),(13,21),(9,15)):
        t=run.load(rom,True); g=G(t); t.run_frames(75); fire(t); t.run_frames(25); run.ww(t,S['TEAMA'],a); run.ww(t,S['TEAMB'],b); fire(t); fire(t); t.run_frames(40); need(g('INGAME'),'no game')
        x,y=run.rw(t,S['TMA']+S['COL_']),run.rw(t,S['TMB']+S['COL_']); need(x==own[a] and not any(x in f and y in f for f in like),'match',a,b,'wears',x,y)
    return '992 pairings, %d in the road colour'%swaps
def hold():
    t=run.load(None,True); g=G(t); t.run_frames(75); fire(t); t.run_frames(25); a=g('TEAMA'); t.pressed.add('J1RIGHT'); seen=set()
    for i in range(300): t.run_frames(1); seen.add(g('TEAMA'))
    t.pressed.clear(); need(len(seen)>=20,'held right shows only',len(seen),'teams'); t.run_frames(9); b=g('TEAMA'); t.run_frames(60); need(b==g('TEAMA'),'runs on after letting go'); return '%d teams in 5 seconds'%len(seen)
def sticks():
    "in a match every stick, key and P reads as it should, with one person and with two"
    for two in(False,True):
        t=match(two=two); g=G(t); play(t); r=[]
        for who,ks in(('JSA',('J1UP','J1RIGHT','J1DOWN','J1LEFT','J1FIRE','E','D','X','S','Q')),('JSB',('J2UP','J2RIGHT','J2DOWN','J2LEFT','J2FIRE','I','K','M','J','Y'))):
            for i,k in enumerate(ks):
                t.pressed.add(k); t.run_frames(6); a=run.rw(t,S[who]),run.rw(t,S[who]+2); t.pressed.clear(); t.run_frames(6); on=two or who=='JSA'
                need(a==((i%5*2,0) if i%5<4 else (8,1)) if on else True,'two' if two else 'one',k,'reads',a); r.append(a)
        run.tap(t,'P',8); need(g('PAUSED'),'P, two' if two else 'P, one')
    return 'one and two persons, 20 inputs each'
CH={'draws':draws,'goalie-real':goalreal,'lone-wing':lonewing,'lone-wing-off!':lambda:lonewing(patched('lone','LONEW')),'songs-on!':lambda:songcheck(song_on()),'manual':manual,'smacks':smacks,'smacks-off!':lambda:smacks(patched('smk','SMACK')),'songs':songcheck,'goalie-stick':goaliestick,'goalie-stick-off!':lambda:goaliestick(patched('hug','HUGOAL')),'sticks':sticks,'faceoff':faceoff,'faceoff-crowd!':lambda:faceoff(patched('fbs','FBSPR')),'faceoff-stays!':lambda:scroll(patched('fbn','FBNAM')) and faceoff(patched('fbn','FBNAM')),'colours':colours,'colours-same!':lambda:colours(noroad()),'hold':hold,'flicker':flicker,'flicker-old!':lambda:flicker(True),'net-side':netside,'net-side-old!':lambda:netside(True),'round-net':netpath,'round-net-off!':lambda:netpath(patched('rnd','RNDNET')),'ears':ears,'ears-first!':ears_old,'sounds':sounds,'summary':summary,'icing':icing,'icing-off!':lambda:icing(patched('ice','ICING')),'in-net':innet,'in-net-old!':lambda:innet(True),'menu-tune':menutune,'menu-tune-old!':lambda:menutune(True),'goalie-pass':keeper,'goalie-pass-old!':lambda:keeper(True),'scroll':scroll,'scroll-rows!':scroll_ids,'title':title,'pause':pause,'demo':demo,'control':control,'one-timer':onetimer,'rules':rules,'offside':offside,'offside-off!':offside_off,'penalty':penalty,'penalty-off!':penalty_off,'stick':stick,'speed-pro':lambda:speed(2),'speed':speed,'emulators':emu,'random-stick':soakh}
def one(n):
    try: r=(True,CH[n]())
    except Bad as e: r=(False,str(e))
    except SystemExit as e: r=(False,str(e))
    except Exception as e: r=(False,'FAULT in the check: %r'%e)
    ok=r[0]!=n.endswith('!') and not r[1].startswith('FAULT'); return ok,'%s %-13s %s'%('ok  ' if ok else 'FAIL',n,r[1])
if __name__=='__main__':
    ns=sys.argv[1:] or list(CH)
    with mp.Pool(min(12,len(ns))) as p: res=p.map(one,ns,1)
    for r in res: print(r[1])
    bad=sum(not r[0] for r in res); print('%d checks, %d failed'%(len(res),bad)); sys.exit(bad>0)
