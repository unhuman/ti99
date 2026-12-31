"""songs.py -- what the organ plays between periods: seven old tunes, out of copyright.  Times in 1/30 s.
Melodies of the waltz, the hat dance and the gladiators after transcriptions on abcnotation.com."""
N={n:i for i,n in enumerate('C C# D D# E F F# G G# A A# B'.split())}
LOW=45                                                       # A2, the lowest the chip can play
def midi(n): return N[n[:-1]]+12*(int(n[-1])+1)
def notes(s,q=1,up=0):
    "'C5:2 -:1' -> [(time, midi or None)]"
    return [(int(t)*q,None if n=='-' else midi(n)+up) for n,t in (w.split(':') for w in s.replace('|',' ').split())]
def each(s,t): return ' '.join(w if ':' in w else '%s:%d'%(w,t) for w in s.replace('|',' ').split())
def acc(ch,beats,ln,up=0,shift=0):
    "one chord a unit of so many beats: bass on the first, the rest of the chord on the others -> two voices"
    bass=[];mid=[]
    if shift: bass.append((shift,None)); mid.append((shift,None))
    for i,c in enumerate(ch.split()):
        minor=c.endswith('m'); r=N[c.rstrip('m7')]+up; r=(r-9)%12; root=LOW+r                      # A2-G#3
        b=root+7 if i%2 and i and ch.split()[i-1]==c else root
        if b>LOW+14: b-=12
        bass+=[(ln,b),(ln*(beats-1),None)]; mid.append((ln,None)); t=[root+(3 if minor else 4),root+(10 if c.endswith('7') else 7)]
        t=[x+12 if x<57 else x for x in t]; mid+=[(ln,t[k%2]) for k in range(beats-1)] if beats>2 else [(ln,t[i%2])]
    if shift:
        for v in(bass,mid):
            k=shift
            while k:
                a,n=v.pop(); d=min(a,k); k-=d
                if a>d: v.append((a-d,n))
    return mid,bass
def song(mel,a): return mel,a[0],a[1]
def cat(*p): return tuple(sum((x[i] for x in p),[]) for i in range(3))
w1='B4:3 D5:2 E5:1 E5:9 C5:3 E5:2 F#5:1 F#5:9 A5:3 G5:2 B4:1 D5:3 C5:2 B4:1 B4:3 A4:3 '.replace('E5:1 E5:9','E5:1 E5:6').replace('F#5:1 F#5:9','F#5:1 F#5:6')
waltz=song(notes(w1+'G4:1 E5:1 D5:1 C5:1 B4:1 A4:1 '+w1+'G4:5 -:1',9),acc('G G D7 D7 D7 D7 G G Em Em Am Am D D7 G D7 G G D7 D7 D7 D7 G G Em Em Am Am D D7 G G',3,9))
ha='D5 B4 A#4 B4 G4 F#4 | G4 D4:2 - B3 C4 | D4 E4 F#4 G4 A4 B4 | C5 A4:2 - C5 B4 | C5 A4 G#4 A4 F#4 F4 | F#4 D4:2 - D5 C5 | D5 E5 D5 C5 B4 A4 | G4:2 -:2 '
hb='A4 E4 E4 E4 F#4 G4 | G4 F#4:2 - A4 A4 | '*3+'A4 B4 A4 G4 F#4 E4 | D4:2 -:2 D5 C5 '
hat=song(notes(each(ha+'A4 A4 '+hb+ha+'D5 C5',1),4),acc('G G G D7 D7 D7 D7 G '+'A7 D A7 D A7 D A7 D7 '+'G G G D7 D7 D7 D7 G',2,12))
c1='C5:4 D5 F5 E5 D5 G5:2 G5:2 G5 A5 E5 F5 D5:2 D5:2 D5 F5 E5 D5 '
cancan=song(notes(each(c1+'C5 C6 B5 A5 G5 F5 E5 D5 '+c1+'C5 G5 D5 E5 C5:2 -:2',1),5),acc('C G7 C C G7 G7 C G7 C G7 C C G7 G7 C C',2,10))
g='G4 G4 G4:2 '; t1=g+g+'G4 G4 C5:2 D5:2 E5:2 '; tl=t1+g+'G4 G4 C5:2 E5 E5 D5:2 B4:2 G4:2 '+t1+'C5 E5 G5:5 F5 E5 D5 C5:2 E5:2 C5:2'
def tell(up): return song(notes(each(tl,1),3,up),acc('C C C C C C G G C C C C C C G C',2,6,up,6))
wtell=cat(tell(0),tell(5),tell(0))
k='A3 B3 C4 D4 E4 C4 E4:2 D#4 B3 D#4:2 D4 A#3 D4:2 A3 B3 C4 D4 E4 C4 E4 A4 G4 E4 C4 E4 G4:4'
def hall(up,e): return song(notes(each(k,1),e,up),acc('Am Am B A# Am Am C C',2,2*e,up%12))
king=cat(hall(12,8),hall(12,7),hall(19,6),hall(19,6),hall(12,5),hall(12,5),hall(24,4),hall(24,4))
z='D5:2 C#5:2 C5 C#5 C5 B4 A#4:2 A4:2 G#4:2 A4:2 | B4:2 A#4:2 A4 A#4 A4 G#4 G4:2 F#4:2 F4:2 F#4:2 | '+'A4:2 E4 E4 D#4:2 E4:2 '*2+'| A3 B3 C#4 D4 E4 F#4 G4 G#4 A4 B4 C5 C#5 '
glad=song(notes(each(z+'B4:2 A4:2 '+z+'D5:2 -:2',1),3),acc('D D D D A A A A D D D D A A A D',2,12))
s0='-:1 C5:1 E5:1 F5:1 '
saints=song(notes((s0+'G5:4 ')*2+s0+'G5:2 E5:2 C5:2 E5:2 D5:4 -:1 E5:1 E5:1 D5:1 C5:3 C5:1 E5:2 G5:1 G5:1 F5:4 -:2 E5:1 F5:1 G5:2 E5:2 C5:2 D5:2 C5:4',9),acc('C C C C C C C G7 C C C F F C G7 C',2,18))
SONGS={'waltz':waltz,'hat dance':hat,'can-can':cancan,'william tell':wtell,'mountain king':king,'gladiators':glad,'saints':saints}
VOL=(4,9,6)
RAM=0x2800; ROOM=0x3F00-RAM
def blob(v):
    b=bytearray()
    for vol,p in zip(VOL,v):
        b.append(vol)
        for t,n in p:
            assert 3<=t<256 and (n is None or 0<=n-LOW<60),(t,n); b+=bytes([t,0 if n is None else n-LOW+1])
        b.append(0)
    return bytes(b)
def size(v): return 16+sum(4+sum(4 if n is None else 8 for _,n in p) for p in v)
def div(n): return round(111861/(440*2**((n-69)/12)))
PITCH=[500]+[div(LOW+i) for i in range(60)]
for k_,v_ in SONGS.items():
    l_=[sum(t for t,_ in p) for p in v_]; assert len(set(l_))==1,(k_,l_); assert size(v_)<=ROOM,(k_,size(v_))
if __name__=='__main__':
    import sys,wave,struct,math
    for k_,v_ in SONGS.items(): print('%-14s %5.1f s  %4d bytes in the cart  %4d in RAM'%(k_,sum(t for t,_ in v_[0])/30,len(blob(v_)),size(v_)))
