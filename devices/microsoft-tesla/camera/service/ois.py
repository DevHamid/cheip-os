# SPDX-License-Identifier: GPL-3.0-or-later
"""Lumia 830 rear camera: start the stabiliser/lens chip. Its program is not part of this project (lumia-cam-import).
   1. read the camera's factory memory (read only)  2. put its calibration into the firmware
   3. send the firmware (goes to the chip's working memory, gone at power-off)  4. wait for ready"""
import fcntl,os,glob,struct,ctypes,time,sys,hashlib
SENSOR,CHIP=0x10,0x3e; FW="eb7340bcf79d084ef7909dbb3b49e4a2e0657301edba37326ea101296d29f9bf"; CTRL,DATA=0x0581,0x0584
class Stop(Exception): pass
class Msg(ctypes.Structure): _fields_=[("addr",ctypes.c_uint16),("flags",ctypes.c_uint16),("len",ctypes.c_uint16),("buf",ctypes.c_void_p)]
class Xfer(ctypes.Structure): _fields_=[("msgs",ctypes.POINTER(Msg)),("n",ctypes.c_uint32)]
class Bus:
    def __init__(s):
        b=[d for d in glob.glob("/sys/class/i2c-dev/i2c-*") if "CCI" in open(d+"/name").read()]
        if not b: raise Stop("no camera bus")
        s.f=os.open("/dev/"+os.path.basename(b[0]),os.O_RDWR)
    def rd(s,a,x,n):
        w=ctypes.create_string_buffer(struct.pack(">H",x),2); r=ctypes.create_string_buffer(n)
        m=(Msg*2)(Msg(a,0,2,ctypes.addressof(w)),Msg(a,1,n,ctypes.addressof(r))); fcntl.ioctl(s.f,0x0707,Xfer(m,2)); return r.raw
    def wr(s,a,x,d):
        q=struct.pack(">H",x)+bytes(d); w=ctypes.create_string_buffer(q,len(q)); m=(Msg*1)(Msg(a,0,len(q),ctypes.addressof(w))); fcntl.ioctl(s.f,0x0707,Xfer(m,1))
RS="/sys/module/i2c_qcom_cci/parameters/rstart"
def look(b,what,say=print):
    """what the chip answers with Linux's old way of reading (stop) and the Windows way (joined)"""
    try:
        for name,v in (("stop","N"),("joined","Y")):
            open(RS,"w").write(v)
            say("   %-14s %-6s 0580: %s  0520: %s"%(what,name," ".join("%02x"%b.rd(CHIP,x,1)[0] for x in range(0x0580,0x0584))," ".join("%02x"%b.rd(CHIP,x,1)[0] for x in range(0x0520,0x0528))))
    except OSError as e: say("   %s: %s"%(what,e))
    finally:
        try: open(RS,"w").write("Y")
        except OSError: pass
def nvm(b):
    """Factory memory through the sensor's data window. 0x0a00 only ever gets 1 (read) and 4 (clear), never the write command 3."""
    def page(p):
        b.wr(SENSOR,0x0a02,[p])
        if p==0: b.wr(SENSOR,0x0a00,[1])
        for _ in range(60):
            st=b.rd(SENSOR,0x0a01,1)[0]
            if st&1: break
            time.sleep(0.001)
        else: raise Stop("factory memory not ready (page %d)"%p)
        if st&0x0c: raise Stop("factory memory error 0x%x (page %d)"%(st,p))
        return b"".join(b.rd(SENSOR,0x0a04+o,8) for o in range(0,64,8))
    try:
        d=page(0); i=3 if d[1]&8 else 2; end=d[i]<<5|d[i+1]>>3
        if not 16<=end<=4096: raise Stop("factory memory length looks wrong (%d)"%end)
        for p in range(1,(end+3+63)//64): d+=page(p)
        return d[:end+3]
    finally: b.wr(SENSOR,0x0a00,[4])
def crc(d):  # CRC-16/CCITT, only reported
    c=0xffff
    for x in d:
        c^=x<<8
        for _ in range(8): c=(c<<1^0x1021 if c&0x8000 else c<<1)&0xffff
    return c
def config(d):
    """(register, page, data) of the chip's calibration, as parse_nvm_config_data finds it; None if there is none"""
    f,g=d[1],d[2]
    if not (f&8 and g&0x10): return None
    bit=0x12 if f&0x80 else 13
    for v,m,n in ((f,0x40,5),(f,0x20,5),(f,0x10,7),(f,4,12),(f,2,12),(f,1,12),(g,0x80,12),(g,0x40,12),(g,0x20,12)):
        if v&m: bit+=n
    i=3+(bit>>3); bit&=7; o=((d[i]<<16|d[i+1]<<8|d[i+2])>>(12-bit))&0xfff
    if o>=len(d): raise Stop("calibration offset outside the factory memory")
    n=d[o]; o+=1
    for _ in range(n):
        if d[o]==0x21: o+=5+((d[o+3]<<8|d[o+4])&0x7fff)
        elif d[o]==0x7c:
            reg=d[o+1]<<8|d[o+2]; ln=(d[o+4]<<8|d[o+5]); ln=ln&0x7fff if ln&0xf000 else ln; q=d[o+6:o+6+ln]
            if len(q)!=ln: raise Stop("calibration is cut short")
            return reg,d[o+3],q
        else: raise Stop("unknown calibration entry 0x%02x"%d[o])
    return None
def sensorcfg(d):
    """[(register, data)] the factory memory has for the sensor itself; they come before the start of the lens chip"""
    c=d.find(b"\x7c\x05\x81"); R=[]
    f,g=d[1],d[2]
    if not (f&8 and g&0x10): return R
    bit=0x12 if f&0x80 else 13
    for v,m,n in ((f,0x40,5),(f,0x20,5),(f,0x10,7),(f,4,12),(f,2,12),(f,1,12),(g,0x80,12),(g,0x40,12),(g,0x20,12)):
        if v&m: bit+=n
    i=3+(bit>>3); bit&=7; o=((d[i]<<16|d[i+1]<<8|d[i+2])>>(12-bit))&0xfff; n=d[o]; o+=1
    for _ in range(n):
        if d[o]==0x21:
            reg=d[o+1]<<8|d[o+2]; ln=(d[o+3]<<8|d[o+4])&0x7fff; R.append((reg,d[o+5:o+5+ln])); o+=5+ln
        elif d[o]==0x7c: o+=6+((d[o+4]<<8|d[o+5])&0x7fff)
        else: raise Stop("unknown calibration entry 0x%02x"%d[o])
    for reg,q in R:
        if not (0x3d00<=reg<=0x3dff and 0<len(q)<=8): raise Stop("unexpected factory setting for the sensor: 0x%04x"%reg)
    return R
def poll(b):
    for _ in range(200):
        st=b.rd(CHIP,CTRL+1,1)[0]
        if st&2: break
        time.sleep(0.001)
    if st&0x0c: raise Stop("chip refused the firmware (status 0x%x)"%st)
def send(b,data,page,nv,last,say=print):
    slow=b.rd(CHIP,CTRL-1,1)[0]>>3&1
    if page==0: look(b,"before",say); b.wr(CHIP,CTRL,[3]); look(b,"writing on",say)
    for o in range(0,len(data),64):
        if (slow and page) or page==nv: poll(b)
        b.wr(CHIP,CTRL+2,[page]); q=data[o:o+64]
        for k in range(0,len(q),8): b.wr(CHIP,DATA+k,q[k:k+8])
        if page in (0,1,126,127): look(b,"after page %d"%page,say)
        page+=1
    if last: poll(b); b.wr(CHIP,CTRL,[4])
def ready(b,what):
    for i in range(100):
        if b.rd(CHIP,0x0524,1)[0]: return i
        time.sleep(0.001)
    raise Stop("chip not ready after "+what)
def block(b,h):
    q=bytes.fromhex(h)
    for i in range(0,len(q)-2,3):
        x=q[i]<<8|q[i+1]
        if x==0x0524: ready(b,"a setting")
        elif 0x0520<=x<=0x0557: b.wr(CHIP,x,[q[i+2]])
        else: raise Stop("unexpected setting 0x%04x"%x)
def start(b,fw,out=None,say=print):
    if hashlib.sha256(fw).hexdigest()!=FW or len(fw)!=8192: raise Stop("wrong firmware file")
    me=b.rd(SENSOR,0,4)
    if me[:2]!=b"\x46\x41" or me[3]!=0x10: raise Stop("not the camera this firmware is for: "+me.hex(" "))
    d=nvm(b); say("factory memory: %d bytes, module revision %d, check value %04x (stored %s)"%(len(d),me[2],crc(d[:-3]),d[-3:].hex()))
    if out: open(out,"wb").write(d)
    c=config(d); late=None; nv=0
    for reg,q in sensorcfg(d):
        was=b.rd(SENSOR,reg,len(q)); b.wr(SENSOR,reg,q); say("sensor setting 0x%04x: %s -> %s, reads %s"%(reg,was.hex(),q.hex(),b.rd(SENSOR,reg,len(q)).hex()))
    if c:
        reg,pg,q=c; say("calibration: %d bytes for page %d, register 0x%04x"%(len(q),pg,reg))
        if reg!=CTRL or not 0<len(q)<=1024: raise Stop("calibration does not fit this firmware")
        nv=pg
        if pg*64<len(fw):
            if pg*64+len(q)>len(fw): raise Stop("calibration runs past the firmware")
            fw=fw[:pg*64]+q+fw[pg*64+len(q):]
        else: late=c
    else: raise Stop("this camera has no stabiliser calibration")
    t=time.time(); send(b,fw,0,nv,not late,say)
    if late: send(b,late[2],late[1],nv,True,say)
    look(b,"sent",say); a=ready(b,"the firmware"); b.wr(CHIP,0x0520,[1]); ready(b,"starting"); block(b,"052001052401"); say("lens chip started in %.1f s (ready after %d ms), state %s"%(time.time()-t,a,b.rd(CHIP,0x0520,8).hex(" ")))
if __name__=="__main__":
    try:
        b=Bus(); w=sys.argv[1]
        if w=="start": start(b,open(sys.argv[2],"rb").read())
        elif w=="on": block(b,open(sys.argv[2]).read()); print("stabiliser on, state",b.rd(CHIP,0x0520,8).hex(" "))
        elif w=="off": block(b,"052001052401"); print("stabiliser off")
    except (Stop,OSError) as e: print("STOPPED:",e); sys.exit(1)
