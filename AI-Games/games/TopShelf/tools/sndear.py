"""sndear.py [snd.a99] -- each effect as an ear hears it: how long a pitch stands clear of the crowd (dB A over it).
The crowd is white noise, so noise alone does not count as heard."""
import sys,re,math,os
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
def A(f): f2=f*f; return (12194**2*f2*f2)/((f2+20.6**2)*math.sqrt((f2+107.7**2)*(f2+737.9**2))*(f2+12194**2))*1.2589
def tone(d,a): # square wave, power through the A curve
    f=111861/max(d,1); return 10**(-a/5)*sum((A(n*f)*4/math.pi/n)**2/2 for n in range(1,60,2) if n*f<16000)
def crowd(a): return 10**(-a/5)*sum(A(f)**2 for f in range(100,16000,100))/160   # flat noise of the same swing
def load(p):
    seq={}; fx={}; cur=None; pend=None
    for l in open(p):
        m=re.match(r'(\w+)(?: DATA (\d+))?\s*$',l)
        if m: cur=m[1]; (fx.setdefault(cur,[]) if m[2] else seq.setdefault(cur,[])); continue
        m=re.match(r'\s+DATA (\d+),(SQ\d+)',l)
        if m: fx[cur].append((int(m[1])//8,m[2])); continue
        m=re.match(r'\s+BYTE (\d+),(\d+)',l)
        if m: pend=(int(m[1]),int(m[2])); continue
        m=re.match(r'\s+DATA (\d+)',l)
        if m and pend and pend[0]: seq[cur].append(pend+(int(m[1]),))
    return seq,fx
def heard(seq,fx,n,base=11,over=8):
    T=[0]*400
    for v,q in fx[n]:
        if v<3:
            k=0
            for t,a,d in seq[q]:
                for i in range(t): T[k]+=tone(d,a) if a<15 else 0; k+=1
    c=crowd(base); return sum(1 for x in T if x>c*10**(over/10))*1000/30, 10*math.log10(max(max(T),1e-9)/c)
NEED={'SNPASS':90,'SNGAIN':60,'SNSHOT':160,'SNHIT':160,'SNSAVE':120,'SNWALL':90,'SNPOST':250,'SNWHIS':400,'SNHORN':2000,'SNBUZZ':800,'SNPOKE':60,'SNSMAK':90}
def main(p,quiet=False):
    seq,fx=load(p); bad=[]
    for n in NEED:
        if n not in fx: bad.append(n+' missing'); continue
        ms,db=heard(seq,fx,n); ok=ms>=NEED[n]
        if not quiet: print('%-7s pitch clear of the crowd for %4d ms (wanted %4d), at most %+.0f dB'%(n,ms,NEED[n],db),'' if ok else '  <-- too little')
        if not ok: bad.append('%s %d ms'%(n,ms))
    return bad
if __name__=='__main__': sys.exit(bool(main(sys.argv[1] if len(sys.argv)>1 else ROOT+'/artifacts/gen/snd.a99')))
