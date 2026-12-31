"""build.py -- the cart: art, sound, assembly, 8 banks of 8 KB -> build/TOPSHELF_8.bin"""
import os,sys,subprocess,re,json,shutil,hashlib
HERE=os.path.dirname(os.path.abspath(__file__)); ROOT=os.path.dirname(HERE); os.chdir(ROOT)
shutil.rmtree(os.path.join(HERE,'__pycache__'),ignore_errors=True)
XAS=os.environ.get('XAS99','/cygdrive/c/Users/Howie/github.git/endlos99/xdt99/xas99.py')
G='artifacts/gen/'
os.makedirs('build',exist_ok=True); os.makedirs(G,exist_ok=True)
def run(*a):
    r=subprocess.run([sys.executable]+list(a),stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
    if r.stdout.strip(): print(r.stdout.strip()[-6000:])
    if r.returncode: sys.exit('failed: '+' '.join(a))
run('tools/gen.py'); run('tools/gensnd.py')
for f in ('boot','main'):
    out=G+f+'.bin'
    if os.path.exists(out): os.remove(out)
    run(XAS,'-R','-b','src/%s.a99'%f,'-o',out,'-L',G+f+'.lst','-E',G+f+'.equ')
boot=open(G+'boot.bin','rb').read(); prog=open(G+'main.bin','rb').read()
HDR=boot[:48]; BODY=8192-48
sym={m[1].upper():int(m[2],16) for m in re.finditer(r'^(\w+):?\s+equ\s+>([0-9a-f]+)',open(G+'main.equ').read(),re.M|re.I)}
assert len(prog)==sym['PRGEND']-0xA000,(len(prog),hex(sym['PRGEND']))
print('program: %d of %d bytes'%(len(prog),3*BODY))
if len(prog)>3*BODY: sys.exit('the program does not fit')
prog=prog.ljust(3*BODY,b'\0')
banks=[boot]+[HDR+prog[i*BODY:(i+1)*BODY] for i in range(3)]+[HDR+open(G+'bank%d.bin'%n,'rb').read() for n in (4,5,6,7)]
cart=b''
for i,b in enumerate(banks):
    if len(b)>8192: sys.exit('bank %d holds %d'%(i,len(b)))
    cart+=b.ljust(8192,b'\xff')
open('build/TOPSHELF_8.bin','wb').write(cart); json.dump(sym,open(G+'sym.json','w'))
print('build/TOPSHELF_8.bin %d bytes  SHA256 %s'%(len(cart),hashlib.sha256(cart).hexdigest()[:8].upper()))
import fastemu                                 # compiles the test emulator once, before parallel runs load it
