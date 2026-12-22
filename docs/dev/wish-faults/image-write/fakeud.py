# fake udisks2 bus on a unix socket. Disks are plain files only.
import socket,struct,sys,os,array,json
P='org.freedesktop.UDisks2.'
R='/org/freedesktop/UDisks2'
class W:
    def __init__(s): s.b=bytearray()
    def al(s,n):
        while len(s.b)%n: s.b.append(0)
    def u(s,v): s.al(4); s.b+=struct.pack('<I',v)
    def t(s,v): s.al(8); s.b+=struct.pack('<Q',v)
    def s(s,v): v=v.encode(); s.u(len(v)); s.b+=v+b'\0'
    def g(s,v): s.b.append(len(v)); s.b+=v.encode()+b'\0'
    def arr(s,al,f):
        s.u(0); at=len(s.b)-4; s.al(al); st=len(s.b); f(); s.b[at:at+4]=struct.pack('<I',len(s.b)-st)
    def ay(s,v): s.arr(1,lambda:s.b.extend(v.encode()+b'\0'))
def val(w,sig,v):
    w.g(sig)
    if sig in'so': w.s(v)
    elif sig=='b': w.u(int(v))
    elif sig=='t': w.t(v)
    elif sig=='ay': w.ay(v)
    elif sig=='aay': w.arr(4,lambda:[w.ay(x) for x in v])
def objs(w,o):
    def ifs(d):
        for i,ps in d.items():
            w.al(8); w.s(P+i)
            def pr():
                for k,(sig,v) in ps.items(): w.al(8); w.s(k); val(w,sig,v)
            w.arr(8,pr)
    def top():
        for p,d in o.items(): w.al(8); w.s(p); w.arr(8,lambda:ifs(d))
    w.arr(8,top)
def msg(typ,ser,fields,body=b''):
    w=W(); w.b+=bytes([ord('l'),typ,0,1])+struct.pack('<II',len(body),ser)
    def f():
        for c,sig,v in fields:
            w.al(8); w.b.append(c); w.g(sig)
            if sig in 'so': w.s(v)
            elif sig=='g': w.g(v)
            else: w.u(v)
    w.arr(8,f); w.al(8); return bytes(w.b)+body
def parse(h):
    # header fields
    n=struct.unpack('<I',h[12:16])[0]; p=16; e=16+n; d={}
    while p<e:
        p=(p+7)&~7; c=h[p]; l=h[p+1]; sig=h[p+2:p+2+l].decode(); p+=3+l
        if sig in 'so': p=(p+3)&~3; k=struct.unpack('<I',h[p:p+4])[0]; d[c]=h[p+4:p+4+k].decode(); p+=5+k
        elif sig=='g': k=h[p]; d[c]=h[p+1:p+1+k].decode(); p+=2+k
        else: p=(p+3)&~3; d[c]=struct.unpack('<I',h[p:p+4])[0]; p+=4
    return d
def serve(sock,world,target,log):
    s=socket.socket(socket.AF_UNIX); s.bind(sock); s.listen(1); s.settimeout(50); c,_=s.accept(); f=c.makefile('rb')
    f.read(1)
    while True:
        l=f.readline()
        if l.startswith(b'AUTH'): c.sendall(b'OK 0123456789abcdef\r\n')
        elif l.startswith(b'NEG'): c.sendall(b'AGREE_UNIX_FD\r\n')
        elif l.startswith(b'BEGIN'): break
        elif not l: return
    ser=0; reads=0
    while True:
        h=f.read(16)
        if len(h)<16: return
        bl,rs,fl=struct.unpack('<III',h[4:16]); h+=f.read((fl+7)&~7); body=f.read(bl)
        d=parse(h); m=d.get(3); log.append(m+' '+d.get(1,'')); ser+=1
        w=W(); sig=''; fd=None; err=None
        if m=='Hello': w.s(':1.9'); sig='s'
        elif m=='GetManagedObjects':
            objs(w,world(reads)); reads+=1; sig='a{oa{sa{sv}}}'
        elif m in('OpenForRestore','OpenDevice') and world.busy: err=P+'Error.Failed'; w.s('Error opening device: Device or resource busy'); sig='s'
        elif m in('OpenForRestore','OpenDevice'):
            log.append('  body flags present: %s'%(b'flags' in body)); w.u(0); sig='h'; fd=target
        F=[(5,'u',rs)]
        if err: F.append((4,'s',err))
        if sig: F.append((8,'g',sig))
        if fd is not None: F.append((9,'u',1))
        b=msg(3 if err else 2,ser,F,bytes(w.b))
        if fd is None: c.sendall(b)
        else: c.sendmsg([b],[(socket.SOL_SOCKET,socket.SCM_RIGHTS,array.array('i',[fd]))])
