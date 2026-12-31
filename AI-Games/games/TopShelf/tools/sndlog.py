"""sndlog.py [frames] -- what the sound chip plays in a real game: per effect how often, how long and how loud against the crowd"""
import sys,collections,run
from run import S
N=int(sys.argv[1]) if len(sys.argv)>1 and sys.argv[1].isdigit() else 9000
class Chip:
    def __init__(s): s.f=[0]*3; s.a=[15]*4; s.n=0; s.l=0
    def w(s,b):
        if b&0x80:
            s.l=b>>4&7; c=s.l>>1
            if s.l&1: s.a[c]=b&15
            elif c==3: s.n=b&7
            else: s.f[c]=s.f[c]&0x3F0|b&15
        elif not s.l&1 and s.l<6: s.f[s.l>>1]=s.f[s.l>>1]&15|(b&63)<<4
def main():
    import check
    t=check.match(); chip=Chip(); p=t.m.nsnd; eff={run.S[n]:n for n in S if n.startswith('SN') and n not in('SNDTIC','SNTUNE') }
    crowd=collections.Counter(); rows=[]
    for f in range(N):
        t.run_frames(1); q=t.m.nsnd
        while p!=q: chip.w(t.m.snd[p&65535]); p+=1
        v=[run.rw(t,S['VOICE']+8*i) for i in range(4)]
        if not v[3]: crowd[chip.a[3]]+=1
        rows.append((v,list(chip.a),list(chip.f),chip.n,run.g(t,'STATE')))
    print('crowd attenuation x frames',sorted(crowd.items())); dur=collections.Counter(); st=collections.Counter(); lo=collections.defaultdict(lambda:[15]*4); own=None
    src=open(run.ROOT+'/artifacts/gen/snd.a99').read().split('\n'); sq=[]; name=None
    for n in sorted((S[k],k) for k in S if k.startswith('SQ') and k[2:].isdigit()): sq.append(n)
    par={}; 
    import re
    for l in src:
        m=re.match(r'(SN\w+) DATA',l); name=m[1] if m else name
        m=re.match(r'\s+DATA \d+,(SQ\d+)',l)
        if m: par[m[1]]=name
    def of(a): 
        k=[n for x,n in sq if x<=a]; return par.get(k[-1]) if a and k else None
    prev=[None]*4
    for v,a,fr,n,s in rows:
        for i in range(4):
            e=of(v[i])
            if e:
                dur[e,i]+=1; lo[e][i]=min(lo[e][i],a[i])
                if prev[i]!=e: st[e,i]+=1
            prev[i]=e
    for e in sorted({k[0] for k in dur}): print('%-7s'%e,' '.join('v%d x%d %.1f frames, loudest %d;'%(i,st[e,i],dur[e,i]/st[e,i],lo[e][i]) for i in range(4) if (e,i) in dur))
if __name__=='__main__': main()
