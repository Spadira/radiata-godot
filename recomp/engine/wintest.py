"""The real window, tested without showing it:  python wintest.py TAG STATE|- "STEP,STEP,..." [NAME=VALUE ...]
Starts the game with play.py's settings, hidden and muted, in run/TAG. Keys go as window messages to that window only.
Steps: wait S | pad BUTTONS [RX RY LX LY] | key NAME [HOLD_S] | down NAME | up NAME | pic NAME (run/TAG/NAME.png) | rate S | state NAME (raw state run/TAG/NAME.rss) | size W H (then a picture size.png) | mark TEXT (into the log)"""
import ctypes, ctypes.wintypes as W, os, re, subprocess, sys, time
HERE=os.path.dirname(os.path.abspath(__file__)); tag,state,steps=sys.argv[1:4]; RUN=os.path.join(HERE,'run',tag); os.makedirs(RUN,exist_ok=True)
src=open(os.path.join(HERE,'play.py'),encoding='utf-8').read(); ISO=os.environ.get('RADIATA_ISO','')
drive=open(os.path.join(HERE,'drive.py'),encoding='utf-8').read(); env=dict(os.environ); env.update(re.findall(r"(PS2X_\w+)='([^']*)'",drive.split('env = dict(',1)[1].split('for k in',1)[0]))
for k in re.search(r"for k in \((.*?)\)",src)[1].replace("'",'').split(','): env.pop(k.strip(),None)
env.update(PS2X_SKIPFMV='0',PS2X_SCALE='2',PS2X_WIDE='auto',PS2X_WINDOW='1600x900',PS2X_HIDDEN='1',PS2X_MUTE='1',PS2X_WINPIC='shot.png',PS2X_SAVES='saves',PS2X_SETTINGS='settings.ini',PS2X_OWNMENUS='1',PS2X_POSFILE='pos.txt',PS2X_SAVEREQ='state.req')
if '--aside' in sys.argv: sys.argv.remove('--aside'); env.pop('PS2X_HIDDEN'); env['PS2X_ASIDE']='1'
SHOWN='--shown' in sys.argv                                         # over everything else on the screen: only when the user has agreed
if SHOWN: sys.argv.remove('--shown'); env.pop('PS2X_HIDDEN',None)
env['PS2X_PAD_TEST']='pad_test.txt'; env['PS2X_PAD_RAW']='pad_raw.txt'; open(os.path.join(RUN,'pad_raw.txt'),'w').close(); open(os.path.join(RUN,'pad_test.txt'),'w').write('0 0 0 0 0')
if state!='-': env['PS2X_LOADSTATE']=os.path.abspath(state)
env.update(a.split('=',1) for a in sys.argv[4:])
elf=os.path.join(HERE,'..','ps2recomp','banks','base','radiata_combined.elf'); err=open(os.path.join(RUN,tag+'.err'),'wb')
import shutil; own=os.path.join(RUN,'radiata_combined.elf'); shutil.copyfile(elf,own)
si=subprocess.STARTUPINFO(); si.dwFlags=0 if SHOWN else 1; si.wShowWindow=0
p=subprocess.Popen([os.environ.get('ENGINE_EXE') or os.path.join(HERE,'build','ps2xRuntime','ps2EntryRunner.exe'),own,ISO],cwd=RUN,env=env,stdout=subprocess.DEVNULL,stderr=err,startupinfo=si)
u=ctypes.windll.user32; CB=ctypes.WINFUNCTYPE(W.BOOL,W.HWND,W.LPARAM); u.PostMessageW.argtypes=[W.HWND,W.UINT,W.WPARAM,W.LPARAM]
def again(a,b):                                                 # the game may be reading it just now
    for k in range(50):
        try: return os.replace(a,b)
        except PermissionError: time.sleep(.01)
    os.replace(a,b)
def window():
    r=[]
    def each(h,_):
        q=W.DWORD(); u.GetWindowThreadProcessId(h,ctypes.byref(q)); b=ctypes.create_unicode_buffer(64); u.GetClassNameW(h,b,64)
        if q.value==p.pid and b.value=='GLFW30': r.append(h)
        return True
    u.EnumWindows(CB(each),0); return r[0] if r else None
KEYS=dict(LSHIFT=(0x2a,0x10),RSHIFT=(0x36,0x10),TAB=(0x0f,0x09),BACKSPACE=(0x0e,0x08),F5=(0x3f,0x74),F6=(0x40,0x75),F7=(0x41,0x76),F8=(0x42,0x77),F11=(0x57,0x7a),X=(0x2d,0x58),C=(0x2e,0x43),V=(0x2f,0x56),Z=(0x2c,0x5a),UP=(0x148,0x26),DOWN=(0x150,0x28),LEFT=(0x14b,0x25),RIGHT=(0x14d,0x27),ENTER=(0x1c,0x0d),ESC=(1,0x1b),W=(0x11,0x57),A=(0x1e,0x41),S=(0x1f,0x53),D=(0x20,0x44),Q=(0x10,0x51),E=(0x12,0x45))
def post(k,down): s,v=KEYS[k]; u.PostMessageW(window(),0x100 if down else 0x101,v,(1+(s<<16)) if down else (1+(s<<16)+0xC0000000))
def pic(name,size=''):
    a=os.path.join(RUN,'shot.png')
    if os.path.exists(a): os.remove(a)
    open(a+'.tmp','w').write(size); os.replace(a+'.tmp',a+'.req'); t=time.time()
    while not os.path.exists(a) and time.time()-t<8 and p.poll() is None: time.sleep(.02)
    time.sleep(.15); print('  picture',name,'ok' if os.path.exists(a) else 'MISSING')
    if os.path.exists(a): os.replace(a,os.path.join(RUN,name+'.png'))
for q in re.findall(r'\bpic (\w+)',steps)+['size']:           # no picture of an earlier run
    if os.path.exists(os.path.join(RUN,q+'.png')): os.remove(os.path.join(RUN,q+'.png'))
t0=time.time()
try:
    while window() is None and time.time()-t0<20: time.sleep(.1)
    for s in steps.split(','):
        w=s.split(); print('%5.1f %s'%(time.time()-t0,s),flush=True)
        if p.poll() is not None: print('ENDED',p.returncode); break
        if w[0]=='wait': time.sleep(float(w[1]))
        elif w[0]=='key': post(w[1],1); time.sleep(float(w[2]) if len(w)>2 else .1); post(w[1],0); time.sleep(.15)
        elif w[0]=='pad':                                        # pad BUTTONS [RX RY LX LY]: names joined by +, or - for none; stays until the next
            B=dict(zip('SELECT L3 R3 START UP RIGHT DOWN LEFT L2 R2 L1 R1 TRIANGLE CIRCLE CROSS SQUARE'.split(),(1<<i for i in range(16)))); q=os.path.join(RUN,'pad_test.txt')
            open(q+'.t','w').write('%x %s'%(sum(B[b] for b in w[1].split('+') if b!='-'),' '.join((w[2:]+['0']*4)[:4]))); again(q+'.t',q)
        elif w[0] in('down','up'): post(w[1],w[0]=='down')
        elif w[0]=='mark': print('MARK',w[1],os.path.getsize(os.path.join(RUN,tag+'.err')))
        elif w[0]=='pic': pic(w[1])
        elif w[0]=='raw': open(os.path.join(RUN,'pad_raw.txt'),'w').write(' '.join(w[1:]))      # codes held on a controller (player_buttons.cpp)
        elif w[0]=='state': open(os.path.join(RUN,'req.tmp'),'w').write(w[1]+'.rss'); os.replace(os.path.join(RUN,'req.tmp'),os.path.join(RUN,'state.req')); time.sleep(.9)
        elif w[0]=='rate':                                       # game ticks a second, over S seconds
            f=os.path.join(RUN,'pos.txt'); n=lambda: next(int(x[0]) for x in iter(lambda: (time.sleep(.005),open(f).read().split())[1],None) if x); a,b=n(),time.time(); time.sleep(float(w[1])); print('  rate %.0f ticks a second'%((n()-a)/(time.time()-b)))
        elif w[0]=='size': pic('size',w[1]+' '+w[2])
finally:
    if p.poll() is None: p.kill()
    p.wait(); err.close()
log=open(os.path.join(RUN,tag+'.err'),'rb').read().replace(b'\0',b'')
for l in log.splitlines():
    if b'[state]' in l: print(l.decode('utf-8','replace')[:150])
print('faults',len(re.findall(rb'missing-target|no translation|no entry|GS does not term',log)))
