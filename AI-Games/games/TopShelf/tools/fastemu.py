"""fastemu.py -- the C core (fast.c) behind the same small interface as ti65.TI: load(), pressed, run_frames, scratch, exp, vdp."""
import ctypes as C,os,sys,subprocess
HERE=os.path.dirname(os.path.abspath(__file__)); ROOT=os.path.dirname(HERE); sys.path.insert(0,HERE)
from vdp import VDP
from ti99emu_base import KEYS
DLL=os.path.join(ROOT,'artifacts/gen/fast.dll'); SRC=os.path.join(HERE,'fast.c')
if not os.path.exists(DLL) or os.path.getmtime(DLL)<os.path.getmtime(SRC):
    tmp=DLL+'.%d'%os.getpid(); subprocess.run(['gcc','-O2','-shared','-o',tmp,SRC],check=True); os.replace(tmp,DLL)
class M(C.Structure):
    _fields_=[('exp',C.c_uint8*65536),('pad',C.c_uint8*256),('vram',C.c_uint8*16384),('vreg',C.c_uint8*8),('rom',C.c_uint8*1048576),
      ('pc',C.c_uint16),('wp',C.c_uint16),('st',C.c_uint16),('vaddr',C.c_uint16),('bank',C.c_int),('nbank',C.c_int),('latch',C.c_int),('vstat',C.c_int),('rbuf',C.c_int),('col',C.c_int),
      ('keys',C.c_uint8*8),('cyc',C.c_uint64),('next',C.c_uint64),('frame',C.c_int),('fault',C.c_int),('faultpc',C.c_uint16),('minsp',C.c_uint16),('nsnd',C.c_int),('sndc',C.c_uint64*65536),('snd',C.c_uint8*65536),
      ('hit',C.c_uint32*65536),('prof',C.c_uint64*65536),('stop',C.c_int),('arm',C.c_int),('flip',C.c_uint32*64)]
L=C.CDLL(DLL); L.msize.restype=C.c_size_t; assert L.msize()==C.sizeof(M),(L.msize(),C.sizeof(M))
class T:
    def __init__(s,rom):
        s.m=M(); m=s.m; d=open(rom,'rb').read(); C.memmove(m.rom,d,len(d)); m.nbank=len(d)//8192; m.latch=-1; m.next=50050; m.wp=0x8300; m.minsp=65535
        p=d[6]<<8|d[7]; m.pc=d[p-0x6000+2]<<8|d[p-0x6000+3]; s.pressed=set(); s.scratch=m.pad; s.exp=m.exp
    def run_frames(s,n=1):
        k=[0]*8
        for x in s.pressed: c,r=KEYS[x]; k[c]|=1<<r
        for i in range(8): s.m.keys[i]=k[i]
        L.run(C.byref(s.m),n)
        if s.m.frame>=30: s.m.arm=1   # the boot copy writes the program for 21 frames
        if s.m.fault: raise SystemExit('FAULT %d at >%04X frame %d (1 write to ROM, 2 write to code, 3 odd device, 4 runaway, 5 bad opcode)'%(s.m.fault,s.m.faultpc,s.m.frame))
    def reg(s,n): a=(s.m.wp&255)+2*n; return s.m.pad[a]<<8|s.m.pad[a+1]
    @property
    def pc(s): return s.m.pc
    @property
    def wp(s): return s.m.wp
    @property
    def vdp(s):
        v=VDP(); v.vram=bytearray(s.m.vram); v.reg=list(s.m.vreg); return v
def load(rom=None): return T(rom or os.path.join(ROOT,'build/TOPSHELF_8.bin'))
