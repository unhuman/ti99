"""prof.py [pictures] -- cycles a picture by routine in play (the whole budget: 100,100 = 2 frames)"""
import sys,re,collections,run
S=run.S; t=run.load(fast=True); g=lambda n:run.g(t,n)
src=''.join(open(run.ROOT+'/src/%s.a99'%f).read() for f in('sys','skate','puck','think','game','pict','front','sound','rules','pace','penalty'))
heads={m[1] for m in re.finditer(r'^(\w+)[^\n]*\.enter',src,re.M)}|{'VWA','VRA','VREG','POLL','WF1','RANDOM','STICK','DIRTO','AIM','SGX','SGY','NEARPK','NEARO','CAMWNT','RING','BIGMSG','ABBR','PUT2','PUTCLK','OFX','OFY','NORMY','ATTEN','PLAYS'}
tab=sorted((S[h],h) for h in heads if h in S and S[h]>=0xA000)
t.run_frames(75); run.tap(t,'J1FIRE',8); t.run_frames(20); run.tap(t,'J1FIRE',8); run.tap(t,'J1FIRE',8); t.run_frames(4); run.ww(t,S['TMA']+S['JOY_'],0)
N=int(sys.argv[1]) if len(sys.argv)>1 else 400; tot=collections.Counter(); n=0; last=g('NPIC'); import ctypes
old=list(t.m.prof)
while g('STATE')!=0: t.run_frames(1)
ctypes.memset(t.m.prof,0,8*65536); last=g('NPIC'); c0=t.m.cyc
import array
A=array.array('Q'); 
def snap():
    c=collections.Counter(); p=bytes(t.m.prof); a=array.array('Q',p)
    for i in range(0xA000,0x10000,2):
        if a[i]: c[own[i]]+=a[i]
    for i in range(0x8320,0x8340,2): c['FCOPY(pad)']+=a[i]
    return c
own={}; k=0
for a in range(tab[0][0]-tab[0][0]%2,0x10000,2):
    while k+1<len(tab) and tab[k+1][0]<=a: k+=1
    own[a]=tab[k][1]
for a in range(0xA000,tab[0][0],2): own[a]=tab[0][1]
old=snap(); cls={2:[0,collections.Counter()],3:[0,collections.Counter()]}; work=[]
while n<N:
    t.run_frames(1)
    if g('NPIC')!=last:
        last=g('NPIC'); new=snap(); d=new-old; old=new
        if g('STATE')==0: n+=1; c=cls[min(3,max(2,g('FLASTN')))]; c[0]+=1; c[1].update(d); work.append(sum(d.values())-d['WF1'])
work.sort(); print('pictures of 2 frames %d, longer %d; work: median %d, 90%% %d, max %d (budget 100100)'%(cls[2][0],cls[3][0],work[n//2],work[n*9//10],work[-1]))
q=[{k:v/max(1,cls[f][0]) for k,v in cls[f][1].items()} for f in(2,3)]
print('routine       short     long    excess')
for k in sorted(set(q[0])|set(q[1]),key=lambda k:-(q[1].get(k,0)-q[0].get(k,0)))[:22]: print('%-10s %8d %8d %8d'%(k,q[0].get(k,0),q[1].get(k,0),q[1].get(k,0)-q[0].get(k,0)))
