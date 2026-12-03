#!/usr/bin/env python3
"""dos_trace.py - run a DOS program from the game folder in a tiny emulated DOS and log what it does.

Used to find out what the PC Lemmings start-up programs do (AUTODET.EXE, the LEM*.COM loaders,
the *LEMMI.EXE games, INSTALL.EXE, FLR.EXE) without real DOS: it logs every file the program
opens, reads, creates or writes, every program it EXECs, text it prints, its exit code, and the
interrupt vectors it hooks. Nothing is written to disk: files the program creates are only logged.
It can also save the program's memory after it has unpacked itself (PKLITE or the loaders' own
packer), which is how the file-name tables and strings in docs/game_files.md were read.

It is NOT a PC emulator: there is no video, sound, timer interrupt or keyboard hardware, so the
games themselves only get as far as their start-up screens.

Needs the Unicorn CPU emulator:  pip install unicorn   (capstone is handy for disassembling dumps)

Examples (run from Original_IBM/tools):
  python3 dos_trace.py autodet.exe --keys 4           # choose "4. VGA" -> exit code 5
  python3 dos_trace.py vgalemmi.exe --dump vga.mem    # unpacked memory image (load segment 0x1010)
"""
import sys, os, struct, argparse
from unicorn import *
from unicorn.x86_const import *
GAME = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'Game_Files')
MEM = 0x110000
class Dos:
    def __init__(s, prog, args='', maxins=50_000_000, log=print, keys=b''):
        s.u = Uc(UC_ARCH_X86, UC_MODE_16); s.u.mem_map(0, MEM)
        s.log=log; s.files={}; s.nexth=5; s.prog=prog; s.events=[]; s.keys=list(keys)
        s.vectors={}
        # IVT: point all vectors to stub at F000:i*? use HLT-less: we use interrupt hook
        s.u.hook_add(UC_HOOK_INTR, s.intr)
        s.u.hook_add(UC_HOOK_INSN, s.inp, None, 1, 0, UC_X86_INS_IN)
        s.u.hook_add(UC_HOOK_INSN, s.outp, None, 1, 0, UC_X86_INS_OUT)
        # IVT entries -> F000:(n*4) containing "int n; iret"? Simplest: entries point to F000:n*4 where code = CD n CF
        for n in range(256):
            s.u.mem_write(n*4, struct.pack('<HH', n*4, 0xF000))
            s.u.mem_write(0xF0000+n*4, bytes([0xCD, n, 0xCF, 0x90]))
        s.u.mem_write(0x410,struct.pack('<H',0x0026)); s.u.mem_write(0x413,struct.pack('<H',640))
        s.u.mem_write(0x449,bytes([3])); s.u.mem_write(0x44a,struct.pack('<H',80)); s.u.mem_write(0x463,struct.pack('<H',0x3d4))
        s.u.mem_write(0x484,bytes([24])); s.u.mem_write(0x487,bytes([0x60])); s.u.mem_write(0x488,bytes([0x09])); s.u.mem_write(0x489,bytes([0x11]))
        s.u.mem_write(0x41a,struct.pack('<HH',0x1e,0x1e)); s.u.mem_write(0x480,struct.pack('<HH',0x1e,0x3e))
        s.psp=0x1000; s.load(prog, args)
        s.done=False; s.tick=0
    def load(s, prog, args):
        d=open(os.path.join(GAME,prog),'rb').read() if os.path.exists(os.path.join(GAME,prog)) else open(os.path.join(GAME,prog.lower()),'rb').read()
        psp=s.psp
        s.u.mem_write(psp*16, b'\xCD\x20'+struct.pack('<H',0x9FFF))
        tail=(' '+args.strip()).encode() if args.strip() else b''
        s.u.mem_write(psp*16+0x80, bytes([len(tail)])+tail+b'\r')
        # env
        env=0x0F00; s.u.mem_write(env*16, b'PATH=C:\\\x00COMSPEC=C:\\COMMAND.COM\x00\x00\x01\x00C:\\'+prog.upper().encode()+b'\x00')
        s.u.mem_write(psp*16+0x2c, struct.pack('<H',env))
        if d[:2]==b'MZ':
            hdr=struct.unpack('<14H', d[:28]); cp=hdr[2]; cblp=hdr[1]; nrel=hdr[3]; hpar=hdr[4]
            size=(cp-1)*512+(cblp or 512) if cp else len(d)
            img=d[hpar*16:size]; seg=psp+0x10
            s.u.mem_write(seg*16, img)
            for i in range(nrel):
                o,sg=struct.unpack_from('<HH', d, hdr[12]+i*4)
                a=(sg+seg)*16+o; v=struct.unpack('<H', s.u.mem_read(a,2))[0]
                s.u.mem_write(a, struct.pack('<H',(v+seg)&0xffff))
            ss,sp,_,ip,cs=hdr[7],hdr[8],hdr[9],hdr[10],hdr[11]
            s.u.reg_write(UC_X86_REG_SS,ss+seg); s.u.reg_write(UC_X86_REG_SP,sp)
            s.u.reg_write(UC_X86_REG_CS,cs+seg); s.start=((cs+seg)<<4)+ip; s.cs=cs+seg; s.ip=ip
        else:
            s.u.mem_write(psp*16+0x100, d)
            s.u.reg_write(UC_X86_REG_SS,psp); s.u.reg_write(UC_X86_REG_SP,0xFFFE)
            s.cs=psp; s.ip=0x100
        for r in (UC_X86_REG_DS,UC_X86_REG_ES): s.u.reg_write(r,psp)
        s.u.reg_write(UC_X86_REG_CS, s.cs); 
    def r(s,reg): return s.u.reg_read(reg)
    def w(s,reg,v): s.u.reg_write(reg,v&0xffff)
    def cf(s,c):
        # modify flags on stack (int frame: ip,cs,flags) -- we're executing inside stub "int n; iret", int pushed by the stub's int
        sp=s.r(UC_X86_REG_SP); ssg=s.r(UC_X86_REG_SS); a=ssg*16+sp+4
        f=struct.unpack('<H',s.u.mem_read(a,2))[0]
        f=(f|1) if c else (f&~1)
        s.u.mem_write(a,struct.pack('<H',f))
        # also the outer frame (stub was reached via original int which pushed flags too)
    def zf(s,z):
        sp=s.r(UC_X86_REG_SP); ssg=s.r(UC_X86_REG_SS); a=ssg*16+sp+4
        f=struct.unpack('<H',s.u.mem_read(a,2))[0]
        f=(f|0x40) if z else (f&~0x40)
        s.u.mem_write(a,struct.pack('<H',f))
    def asciiz(s,seg,off):
        b=s.u.mem_read(seg*16+off,128); return bytes(b.split(b'\0')[0]).decode('latin1')
    def inp(s,uc,port,size,ud):
        if port==0x3da: s.tick^=9; return s.tick
        if port==0x60: return 0
        if port==0x201: return 0xff
        return 0
    def outp(s,uc,port,size,val,ud): pass
    def intr(s,uc,intno,ud):
        if intno!=0x21 and intno not in (0x10,0x16,0x33,0x20,0x2f,0x11,0x12,0x1a,0x15,0x13,0x14,0x17,0x67): return
        ah=s.r(UC_X86_REG_AH); al=s.r(UC_X86_REG_AL)
        if intno==0x20: s.log('INT20 exit'); uc.emu_stop(); s.done=True; return
        if intno==0x11: s.w(UC_X86_REG_AX,0x0026); return
        if intno==0x12: s.w(UC_X86_REG_AX,640); return
        if intno==0x10:
            if ah==0x1a: s.w(UC_X86_REG_AX,0x1a); s.w(UC_X86_REG_BX,0x08)  # VGA color
            elif ah==0x12 and s.r(UC_X86_REG_BL)==0x10: s.w(UC_X86_REG_BX,0x0003); s.w(UC_X86_REG_CX,0x0009)
            elif ah==0x0f: s.w(UC_X86_REG_AX,0x5003); s.w(UC_X86_REG_BX,0)
            elif ah==0x0e: s.events.append(chr(al))
            return
        if intno==0x16:
            if ah in (0,0x10):
                k=s.keys.pop(0) if s.keys else 0x1c0d; s.w(UC_X86_REG_AX,k)
            elif ah in (1,0x11):
                if s.keys: s.w(UC_X86_REG_AX,s.keys[0]); s.zf(0)
                else: s.zf(1)
            elif ah==2: s.w(UC_X86_REG_AX,0)
            return
        if intno==0x33: s.w(UC_X86_REG_AX,0); return
        if intno==0x1a: s.w(UC_X86_REG_CX,0); s.w(UC_X86_REG_DX,s.tick); s.tick+=1; return
        if intno!=0x21: return
        ds=s.r(UC_X86_REG_DS); dx=s.r(UC_X86_REG_DX); bx=s.r(UC_X86_REG_BX); cx=s.r(UC_X86_REG_CX)
        if ah in (0x09,):
            b=s.u.mem_read(ds*16+dx,2000); t=bytes(b.split(b'$')[0]).decode('latin1'); s.log('PRINT',repr(t[:200])); return
        if ah in (0x01,0x07,0x08):
            k=s.keys.pop(0) if s.keys else 0x0d; s.w(UC_X86_REG_AX,(ah<<8)|(k&0xff)); s.log('KEYIN',hex(k)); return
        if ah==0x02: s.events.append(chr(s.r(UC_X86_REG_DL))); return
        if ah==0x30: s.w(UC_X86_REG_AX,0x0005); return
        if ah in (0x25,):
            s.vectors[al]=(s.r(UC_X86_REG_DS),dx); s.u.mem_write(al*4,struct.pack('<HH',dx,ds)); return
        if ah==0x35:
            o,sg=struct.unpack('<HH',s.u.mem_read(al*4,4)); s.w(UC_X86_REG_BX,o); s.u.reg_write(UC_X86_REG_ES,sg); return
        if ah==0x4a: s.log('SETBLOCK',hex(s.r(UC_X86_REG_ES)),hex(bx)); s.alloc=max(getattr(s,'alloc',0),s.r(UC_X86_REG_ES)+bx); s.cf(0); return
        if ah==0x48:
            s.log('ALLOC',hex(bx))
            if bx==0xffff: s.w(UC_X86_REG_BX,0xe7ff-getattr(s,'alloc',0x3000)); s.w(UC_X86_REG_AX,8); s.cf(1); return
            seg=getattr(s,'alloc',0x3000); s.alloc+=bx
            if s.alloc>0xE7FF: s.w(UC_X86_REG_AX,8); s.w(UC_X86_REG_BX,0xe7ff-seg); s.cf(1); return
            s.w(UC_X86_REG_AX,seg); s.cf(0); return
        if ah==0x49: s.cf(0); return
        if ah in (0x3d,0x3c):
            n=s.asciiz(ds,dx); s.log('OPEN' if ah==0x3d else 'CREATE', n, 'mode',al)
            p=os.path.join(GAME,n.lower().split('\\')[-1])
            if ah==0x3c: s.files[s.nexth]=[bytearray(),0,n,True]
            elif os.path.exists(p): s.files[s.nexth]=[bytearray(open(p,'rb').read()),0,n,False]
            else: s.log('  not found'); s.w(UC_X86_REG_AX,2); s.cf(1); return
            s.w(UC_X86_REG_AX,s.nexth); s.nexth+=1; s.cf(0); return
        if ah==0x3e:
            f=s.files.pop(bx,None)
            if f and f[3]: s.log('  closed new file',f[2],len(f[0]),'bytes (not saved)')
            s.cf(0); return
        if ah==0x3f:
            f=s.files.get(bx)
            if not f: 
                if bx==0: s.w(UC_X86_REG_AX,0); s.cf(0); return
                s.w(UC_X86_REG_AX,6); s.cf(1); return
            d=f[0][f[1]:f[1]+cx]; s.u.mem_write(ds*16+dx,bytes(d)); f[1]+=len(d)
            s.log('  READ',f[2],len(d)); s.w(UC_X86_REG_AX,len(d)); s.cf(0); return
        if ah==0x40:
            d=bytes(s.u.mem_read(ds*16+dx,cx))
            if bx in (1,2): s.log('STDOUT',repr(d.decode('latin1'))); s.w(UC_X86_REG_AX,cx); s.cf(0); return
            f=s.files[bx]; f[0][f[1]:f[1]+cx]=d; f[1]+=cx; s.log('  WRITE',f[2],cx); s.w(UC_X86_REG_AX,cx); s.cf(0); return
        if ah==0x42:
            f=s.files[bx]; o=(cx<<16)|dx
            if o>=0x80000000: o-=1<<32
            base=[0,f[1],len(f[0])][al]; f[1]=base+o; s.log('  SEEK',f[2],al,o)
            s.w(UC_X86_REG_AX,f[1]&0xffff); s.w(UC_X86_REG_DX,f[1]>>16); s.cf(0); return
        if ah==0x4b:
            n=s.asciiz(ds,dx); es=s.r(UC_X86_REG_ES)
            pb=s.u.mem_read(es*16+bx,14); to,ts=struct.unpack_from('<HH',pb,2)
            tl=s.u.mem_read(ts*16+to,128); tail=bytes(tl[1:1+tl[0]]).decode('latin1')
            s.log('EXEC',n,'tail=',repr(tail),'al',al); s.execd=(n,tail); uc.emu_stop(); s.done=True; return
        if ah==0x4c or ah==0: s.log('EXIT',al); uc.emu_stop(); s.done=True; return
        if ah==0x44: s.w(UC_X86_REG_DX,0x80 if bx<3 else 0); s.cf(0); return
        if ah in (0x2c,0x2a): s.w(UC_X86_REG_CX,0x0c00); s.w(UC_X86_REG_DX,0x1e00); return
        if ah==0x19: s.w(UC_X86_REG_AX,(ah<<8)|2); return
        if ah==0x47: s.u.mem_write(s.r(UC_X86_REG_DS)*16+s.r(UC_X86_REG_SI),b'\0'); s.cf(0); return
        if ah in (0x1a,0x0e,0x3b,0x0b,0x06,0x37,0x33,0x58,0x62,0x0c,0x1c): 
            if ah==0x62: s.w(UC_X86_REG_BX,s.psp)
            if ah==0x0b: s.w(UC_X86_REG_AX,0)
            return
        if ah==0x43: s.log('ATTRIB',s.asciiz(ds,dx),al,cx); s.cf(0); return
        if ah==0x4e: s.log('FINDFIRST',s.asciiz(ds,dx)); s.w(UC_X86_REG_AX,18); s.cf(1); return
        s.log('INT21 unhandled ah=%02x al=%02x'%(ah,al))
    def run(s, maxins=200_000_000):
        cs,ip=s.cs,s.ip
        n=0
        while not s.done and n<maxins:
            try:
                s.u.emu_start((cs<<4)+ip, 0, count=2_000_000)
            except UcError as e:
                s.log('UCERR',e, hex(s.r(UC_X86_REG_CS)),hex(s.r(UC_X86_REG_IP))); break
            n+=2_000_000
            cs=s.r(UC_X86_REG_CS); ip=s.r(UC_X86_REG_IP)
        s.log('stopped at %04x:%04x after ~%d'%(s.r(UC_X86_REG_CS),s.r(UC_X86_REG_IP),n))
if __name__=='__main__':
    ap=argparse.ArgumentParser(description='Trace a DOS program from the Lemmings game folder')
    ap.add_argument('program'); ap.add_argument('args',nargs='?',default='')
    ap.add_argument('--game-dir',default=GAME)
    ap.add_argument('--keys',default='',help='keys to type, e.g. "4" or "\\r" (Return is typed when they run out)')
    ap.add_argument('--max',type=int,default=60_000_000,help='instruction budget')
    ap.add_argument('--dump',help='write the first 128 KB of memory from segment 0x1000 (PSP) here')
    a=ap.parse_args(); GAME=a.game_dir
    keys=[ord(c) for c in a.keys.encode().decode('unicode_escape')]
    d=Dos(a.program, a.args, keys=keys)
    if keys: d.u.mem_write(0x41a,struct.pack('<HHH',0x1e,0x20,keys[0]))
    d.run(a.max)
    txt=''.join(d.events)
    if txt.strip(): print('BIOS text output:'); print(txt[-1500:])
    if d.vectors: print('interrupt vectors set:',{hex(k):'%04x:%04x'%v for k,v in d.vectors.items()})
    if a.dump: open(a.dump,'wb').write(bytes(d.u.mem_read(0x10000,0x20000)))
