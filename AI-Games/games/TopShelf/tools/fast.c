/* fast.c -- TMS9900 + VDP + 9901 keys, cycle model of ti99emu_base.py, for long headless runs (fastemu.py loads it).
   Extra checks: writes to >0000-1FFF or >4000-5FFF, execution outside RAM/cart/pad, stack range. */
#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#include <stdio.h>
typedef uint8_t u8; typedef uint16_t u16; typedef uint32_t u32; typedef uint64_t u64;
typedef struct { u8 exp[65536], pad[256], vram[16384], vreg[8], rom[1048576]; u16 pc,wp,st,vaddr; int bank,nbank,latch,vstat,rbuf,col;
 u8 keys[8]; u64 cyc,next; int frame; int fault; u16 faultpc; u16 minsp; int nsnd; u64 sndc[65536]; u8 snd[65536];
 u32 hit[65536]; u64 prof[65536]; int stop,arm; u32 flip[64]; } M;
#define FR 50050
enum {LGT=0x8000,AGT=0x4000,EQ=0x2000,CY=0x1000,OV=0x800,OP=0x400};
size_t msize(void){return sizeof(M);}
static u16 rw(M*m,u16 a){a&=0xFFFE;
 if(a<0x2000)return 0; if(a>=0x8000&&a<0x8400)return m->pad[a&255]<<8|m->pad[(a&255)+1];
 m->cyc+=4;
 if(a<0x4000||a>=0xA000)return m->exp[a]<<8|m->exp[a+1];
 if(a<0x6000)return 0; if(a<0x8000){u8*b=m->rom+m->bank*8192+(a-0x6000);return b[0]<<8|b[1];}
 if(a>=0x8800&&a<0x8C00){int v; if(a&2){v=m->vstat;m->vstat&=0x1F;m->latch=-1;return v<<8;} v=m->rbuf;m->rbuf=m->vram[m->vaddr];m->vaddr=(m->vaddr+1)&0x3FFF;m->latch=-1;return v<<8;}
 return 0;}
static void fault(M*m,int f){if(m->arm&&!m->fault){m->fault=f;m->faultpc=m->pc;}}
static void ww(M*m,u16 a,u16 v){a&=0xFFFE;
 if(a>=0x8000&&a<0x8400){if((a&255)>=0xAA&&(a&255)<0xD0)fault(m,2); m->pad[a&255]=v>>8;m->pad[(a&255)+1]=v;return;}
 if(a<0x2000){fault(m,1);return;} m->cyc+=4;
 if(a<0x4000||a>=0xA000){ if(a>=0xA000)fault(m,2); m->exp[a]=v>>8;m->exp[a+1]=v;return;}
 if(a<0x6000){fault(m,1);return;} if(a<0x8000){m->bank=(a>>1)%m->nbank;return;}
 if(a<0x8800){m->cyc+=24;int i=m->nsnd++&65535;m->snd[i]=v>>8;m->sndc[i]=m->cyc;return;}
 if(a>=0x8C00&&a<0x9000){int b=v>>8; if(a&2){ if(m->latch<0)m->latch=b; else{int lo=m->latch;m->latch=-1;
    if(b&0x80){ if((b&7)==2&&m->vreg[2]!=lo){int l=(int)((m->cyc-(m->next-FR))/2000); m->flip[l<0?0:l>63?63:l]++;} m->vreg[b&7]=lo;} else{m->vaddr=(b&0x3F)<<8|lo; if(!(b&0x40)){m->rbuf=m->vram[m->vaddr];m->vaddr=(m->vaddr+1)&0x3FFF;}}}}
   else{m->vram[m->vaddr]=b;m->rbuf=b;m->vaddr=(m->vaddr+1)&0x3FFF;m->latch=-1;} return;}
 fault(m,3);}
static int rb(M*m,u16 a){u16 w=rw(m,a);return a&1?w&255:w>>8;}
static void wb(M*m,u16 a,int b){ if(a>=0x8400&&a<0xA000){ww(m,a&0xFFFE,(b&255)<<8);return;} if(a>=0x6000&&a<0x8000){ww(m,a,0);return;}
 u16 e=a&0xFFFE; if(e>=0x8000&&e<0x8400){if((e&255)>=0xAA&&(e&255)<0xD0)fault(m,2); m->pad[a&255]=b;return;} if(e<0x2000||(e>=0x4000&&e<0x6000)){fault(m,1);return;}
 m->cyc+=4; if(e>=0xA000)fault(m,2); m->exp[a]=b;}
static void touch(M*m,u16 a){if(!(a<0x2000||(a>=0x8000&&a<0x8400)))m->cyc+=4;}
#define R(n) rw(m,m->wp+2*(n))
#define SR(n,v) ww(m,m->wp+2*(n),v)
static u16 fe(M*m){u16 v=rw(m,m->pc);m->pc+=2;return v;}
static u16 ea(M*m,int T,int r,int by){ if(T==0)return m->wp+2*r; if(T==1){m->cyc+=4;return R(r);} if(T==2){m->cyc+=8;u16 d=fe(m);return r?d+R(r):d;}
 u16 v=R(r);SR(r,v+(by?1:2));m->cyc+=by?6:8;return v;}
static int par(int b){b^=b>>4;b^=b>>2;b^=b>>1;return b&1;}
static void c0w(M*m,u16 v){m->st&=~(LGT|AGT|EQ);m->st|=v==0?EQ:LGT|(v<0x8000?AGT:0);}
static void c0b(M*m,int v){m->st&=~(LGT|AGT|EQ|OP);m->st|=v==0?EQ:LGT|(v<0x80?AGT:0);if(par(v))m->st|=OP;}
static int arith(M*m,int d,int s,int by,int sub){int k=by?255:65535,h=by?0x80:0x8000,r=(sub?d-s:d+s)&k; if(by)c0b(m,r);else c0w(m,r);
 m->st&=~(CY|OV); if(sub?d>=s:d+s>k)m->st|=CY; if((sub?(d^s)&(d^r):~(d^s)&(d^r))&h)m->st|=OV; return r;}
static void cmp(M*m,int a,int b,int by){m->st&=~(LGT|AGT|EQ|OP);int sa=by?(int8_t)a:(int16_t)a,sb=by?(int8_t)b:(int16_t)b; if(a==b)m->st|=EQ;else{if(a>b)m->st|=LGT;if(sa>sb)m->st|=AGT;} if(by&&par(a))m->st|=OP;}
static int crur(M*m,int bit){bit&=31; if(bit==2)return !((m->vstat&0x80)&&(m->vreg[1]&0x20)); if(bit>=3&&bit<=10)return !(m->keys[m->col]>>(bit-3)&1); return 1;}
static void cruw(M*m,int bit,int v){bit&=31;if(bit>=18&&bit<=20){int s=bit-18;m->col=(m->col&~(1<<s))|v<<s;}}
/* end of a frame: interrupt flag, fifth sprite (coincidence is not modelled: the game does not read it) */
static void vframe(M*m){ m->vstat|=0x80; }
void run(M*m,int frames){ int end=m->frame+frames;
 for(;;){ if(m->frame>=end)return;
  if(m->cyc>=m->next){m->next+=FR;m->frame++;vframe(m);}
  u16 pc=m->pc; u64 c0=m->cyc; if(!((pc>=0xA000)||(pc>=0x6000&&pc<0x8000)||(pc>=0x8320&&pc<0x8380)||(pc>=0x83AA&&pc<0x83D0))){fault(m,4);return;}
  m->hit[pc]++; u16 op=fe(m);
  int hi=op>>12;
  if(hi>=4){ int by=hi&1,td=op>>10&3,d=op>>6&15,ts=op>>4&3,s=op&15; m->cyc+=14; u16 sa=ea(m,ts,s,by); int sv=by?rb(m,sa):rw(m,sa); u16 da=ea(m,td,d,by); int dv,r;
   switch(hi>>1){case 2: dv=by?rb(m,da):rw(m,da);r=dv&~sv&(by?255:65535);if(by)c0b(m,r);else c0w(m,r);goto wr;
    case 3: dv=by?rb(m,da):rw(m,da);r=arith(m,dv,sv,by,1);goto wr; case 4: dv=by?rb(m,da):rw(m,da);cmp(m,sv,dv,by);goto done;
    case 5: dv=by?rb(m,da):rw(m,da);r=arith(m,dv,sv,by,0);goto wr; case 6: touch(m,da);r=sv;if(by)c0b(m,r);else c0w(m,r);goto wr;
    case 7: dv=by?rb(m,da):rw(m,da);r=dv|sv;if(by)c0b(m,r);else c0w(m,r);goto wr;}
   wr: if(by)wb(m,da,r);else ww(m,da,r); goto done; }
  if(hi>=2){ int d=op>>6&15,ts=op>>4&3,s=op&15;
   if(hi==2||hi==3){ 
    if((op>>10)==12||(op>>10)==13){ int n=d?d:16,by=n<=8; u16 a=ea(m,ts,s,by); int base=(R(12)>>1)&0xFFF; 
      if((op>>10)==12){int v=by?rb(m,a):rw(m,a); if(by)c0b(m,v);else c0w(m,v); for(int i=0;i<n;i++)cruw(m,base+i,v>>i&1); m->cyc+=20+2*n;}
      else{int v=0;for(int i=0;i<n;i++)v|=crur(m,base+i)<<i; if(by){c0b(m,v);wb(m,a,v);}else{c0w(m,v);ww(m,a,v);} m->cyc+=n<8?42:n==8?44:n<16?58:60;} goto done;}
    if((op>>10)==11){ fault(m,5);return; } /* XOP */
    m->cyc+=14; u16 a=ea(m,ts,s,0),v=rw(m,a),rd;
    switch(op>>10){case 8: rd=R(d);m->st=(v&rd)==v?m->st|EQ:m->st&~EQ;break; case 9: rd=R(d);m->st=(v&~rd&65535)==v?m->st|EQ:m->st&~EQ;break;
     case 10: rd=R(d)^v;c0w(m,rd);SR(d,rd);break;
     case 14:{u32 p=(u32)v*R(d);SR(d,p>>16);SR(d+1,p);m->cyc+=38;break;}
     case 15:{u16 h=R(d);if(v<=h){m->st|=OV;m->cyc+=2;}else{m->st&=~OV;u32 q=(u32)h<<16|R(d+1);SR(d,q/v);SR(d+1,q%v);m->cyc+=94;}break;}}
    goto done;} }
  if(hi==1){ int c=op>>8&15; int8_t o=op; u16 st=m->st; 
   if(c>=13){int base=((R(12)>>1)+o)&0xFFF; m->cyc+=12; if(c==15){m->st=crur(m,base)?m->st|EQ:m->st&~EQ;}else cruw(m,base,c==13);goto done;}
   int t=0; switch(c){case 0:t=1;break;case 1:t=!(st&(AGT|EQ));break;case 2:t=!(st&LGT)||(st&EQ);break;case 3:t=!!(st&EQ);break;case 4:t=!!(st&(LGT|EQ));break;case 5:t=!!(st&AGT);break;case 6:t=!(st&EQ);break;case 7:t=!(st&CY);break;case 8:t=!!(st&CY);break;case 9:t=!(st&OV);break;case 10:t=!(st&(LGT|EQ));break;case 11:t=(st&LGT)&&!(st&EQ);break;case 12:t=!!(st&OP);break;}
   m->cyc+=t?10:8; if(t)m->pc+=2*o; goto done;}
  if(op>=0x0800){ int c=op>>4&15,w=op&15,k=op>>8&3; m->cyc+=12; if(!c){c=R(0)&15;if(!c)c=16;m->cyc+=8;} m->cyc+=2*c; u32 v=R(w); int cy=0,ov=0;
   if(k==0){for(int i=0;i<c;i++){cy=v&1;v=(v>>1)|(v&0x8000);}} else if(k==1){for(int i=0;i<c;i++){cy=v&1;v>>=1;}}
   else if(k==2){u32 s0=v&0x8000;for(int i=0;i<c;i++){cy=v>>15&1;v=v<<1&65535;if((v&0x8000)!=s0)ov=1;}} else for(int i=0;i<c;i++){cy=v&1;v=v>>1|cy<<15;}
   SR(w,v);c0w(m,v);m->st&=~CY;if(cy)m->st|=CY;if(k==2){m->st&=~OV;if(ov)m->st|=OV;} goto done;}
  if(op>=0x0400){ int k=(op>>6)-16; u16 a=ea(m,op>>4&3,op&15,0),v;
   switch(k){case 1:m->cyc+=8;m->pc=a;break; case 10:m->cyc+=12;SR(11,m->pc);m->pc=a;break;
    case 3:m->cyc+=10;touch(m,a);ww(m,a,0);break; case 12:m->cyc+=10;touch(m,a);ww(m,a,65535);break;
    case 4:m->cyc+=12;v=rw(m,a);{u16 r=arith(m,0,v,0,1);if(!v)m->st|=CY;else m->st&=~CY;ww(m,a,r);}break;
    case 5:m->cyc+=10;v=~rw(m,a);c0w(m,v);ww(m,a,v);break;
    case 6:case 7:m->cyc+=10;v=arith(m,rw(m,a),k-5,0,0);ww(m,a,v);break; case 8:case 9:m->cyc+=10;v=arith(m,rw(m,a),k-7,0,1);ww(m,a,v);break;
    case 11:m->cyc+=10;v=rw(m,a);ww(m,a,v<<8|v>>8);break;
    case 13:v=rw(m,a);c0w(m,v);m->st&=~OV;if(v&0x8000){m->cyc+=14;if(v==0x8000)m->st|=OV;ww(m,a,-v);}else{m->cyc+=12;ww(m,a,v);}break;
    default:fault(m,5);return;} goto done;}
  { int k=op>>5&15,r=op&15; u16 v; switch(k){case 0:m->cyc+=12;v=fe(m);c0w(m,v);SR(r,v);break;case 1:m->cyc+=14;v=fe(m);v=arith(m,R(r),v,0,0);SR(r,v);break;
     case 2:m->cyc+=14;v=R(r)&fe(m);c0w(m,v);SR(r,v);break;case 3:m->cyc+=14;v=R(r)|fe(m);c0w(m,v);SR(r,v);break;case 4:m->cyc+=14;v=fe(m);cmp(m,R(r),v,0);break;
     case 5:m->cyc+=8;SR(r,m->wp);break;case 6:m->cyc+=8;SR(r,m->st);break;case 7:m->cyc+=10;m->wp=fe(m);break;case 8:m->cyc+=16;fe(m);break;default:fault(m,5);return;}
    if(op<0x200){fault(m,5);return;} }
  done: m->prof[pc]+=m->cyc-c0; if(m->wp==0x8300){u16 sp=m->pad[20]<<8|m->pad[21]; if(sp<m->minsp&&sp>=0x2000)m->minsp=sp;}
  if(m->stop&&m->pc==m->stop)return;
 }}
