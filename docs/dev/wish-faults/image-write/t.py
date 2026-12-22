import threading,subprocess,os,pty,sys,time
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from fakeud import *
Z='/home/user/ztk-2446/zig-out/bin/ztk'
D=os.path.dirname(os.path.abspath(__file__))
OK={'HintSystem':('b',False),'IdUsage':('s',''),'MDRaidMember':('o','/'),'CryptoBackingDevice':('o','/')}
B=R+'/block_devices/'
def drive(model): return {'Drive':{'Removable':('b',True),'MediaRemovable':('b',False),'CanPowerOff':('b',True),'Serial':('s','S1'),'TimeMediaDetected':('t',5),'Vendor':('s','V'),'Model':('s',model)}}
def disk(size,dr,**k): return {'Block':dict({'Device':('ay','/dev/sdz'),'Size':('t',size),'Drive':('o',dr),'ReadOnly':('b',False),**OK},**k),'PartitionTable':{'Type':('s','dos')}}
def part(dr,label='',mounts=None,**k):
    d={'Block':dict({'Device':('ay','/dev/sdz1'),'Size':('t',1<<30),'Drive':('o',dr),'IdLabel':('s',label),**OK},**k),'Partition':{'Table':('o',B+'sdz')}}
    if mounts is not None: d['Filesystem']={'MountPoints':('aay',mounts)}
    return d
class World:
    def __init__(s,f,busy=False): s.f=f; s.busy=busy
    def __call__(s,n): return s.f(n)
def run(name,world,args,answer=None,target=None):
    print('=====',name); so=D+'/bus.sock'
    if os.path.exists(so): os.unlink(so)
    tf=D+'/disk.bin'; open(tf,'wb').write(b'PRECIOUS'*8192)
    fd=os.open(target or tf,os.O_RDWR); log=[]
    th=threading.Thread(target=lambda:serve(so,world,fd,log),daemon=True); th.start(); time.sleep(.3)
    e=dict(os.environ,DBUS_SYSTEM_BUS_ADDRESS='unix:path='+so)
    c=['timeout','60',Z,'image']+args
    if answer is None: r=subprocess.run(c,env=e,capture_output=True,text=True,stdin=subprocess.DEVNULL); print(r.stdout+r.stderr.replace('\r','\n'),'rc',r.returncode)
    else:
        m,sl=pty.openpty(); p=subprocess.Popen(c,env=e,stdin=sl,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True); time.sleep(1.5); os.write(m,answer.encode()); print(p.communicate()[0].replace('\r','\n'),'rc',p.returncode)
    print('calls:',*log,sep='\n  '); os.close(fd)
    print('disk file still intact:',open(tf,'rb').read(8)==b'PRECIOUS')
img=D+'/img.bin'; open(img,'wb').write(b'IMAGE!!!'*4096)
txt=D+'/note.txt'; open(txt,'w').write('just a text file\n')
d1=R+'/drives/d1'
A=lambda n:{d1:drive('Stick'),B+'sdz':disk(8<<30,d1),B+'sdz1':part(d1,'OLD',['/media/u/OLD'])}
# root on LUKS inside a removable disk: cleartext dm-0 mounted at /
L=lambda n:{d1:drive('USB SSD'),B+'sdz':disk(500<<30,d1,HintSystem=('b',True)),B+'sdz1':part(d1),
  B+'dm_2d0':{'Block':{'Device':('ay','/dev/dm-0'),'Size':('t',1<<30),'Drive':('o','/'),'IdLabel':('s','rootfs'),'CryptoBackingDevice':('o',B+'sdz1')},'Filesystem':{'MountPoints':('aay',['/'])}}}
SW=lambda n:{d1:drive('USB SSD'),B+'sdz':disk(500<<30,d1),B+'sdz1':dict(part(d1),Swapspace={'Active':('b',True)})}
MN=lambda n:{d1:drive('USB SSD'),B+'sdz':disk(500<<30,d1),B+'sdz1':part(d1,'data',['/var/lib/postgresql'])}
SWAPPED=lambda n:A(n) if n==0 else {d1:drive('Stick'),B+'sdz':disk(8<<30,d1),B+'sdz1':part(d1,'PHOTOS',['/media/u/PHOTOS'])}
NL=lambda n:{d1:drive('Stick'),B+'sdz':disk(8<<30,d1),B+'sdz1':part(d1,'',['/media/u/1','/mnt/x'])}
BZ=lambda n:A(n)
def main():
    run('normal --yes',World(A),['write','--yes',img,'/dev/sdz'])
    run('answer no, no label, two mounts',World(NL),['write',img],'no\n')
    run('answer yes',World(A),['write',img],'yes\n')
    run('swapped during the question',World(SWAPPED),['write',img],'yes\n')
    run('busy',World(BZ,True),['write','--yes',img,'/dev/sdz'])
    run('LUKS root + HintSystem',World(L),['write','--yes',img,'/dev/sdz'])
    run('active swap',World(SW),['write','--yes',img,'/dev/sdz'])
    run('mount /var/lib/postgresql',World(MN),['write','--yes',img,'/dev/sdz'])
    run('text file as the image',World(A),['write','--yes',txt,'/dev/sdz'])
    run('ENOSPC on write (/dev/full)',World(A),['write','--yes',img,'/dev/sdz'],None,'/dev/full')
main()
