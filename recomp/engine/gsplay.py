"""gsplay.py FILE.gs[.zst] OUT.png -- play a GS dump in PCSX2 and capture its window. Closes only the PCSX2 it started."""
import ctypes, os, subprocess, sys, time
class LII(ctypes.Structure): _fields_ = [('s', ctypes.c_uint), ('t', ctypes.c_uint)]
li = LII(8, 0); ctypes.windll.user32.GetLastInputInfo(ctypes.byref(li)); idle = (ctypes.windll.kernel32.GetTickCount() - li.t) / 1000
if idle < 120 and 'force' not in sys.argv: sys.exit('someone is at the PC, not starting')
D = os.environ.get('PCSX2_FOLDER', '')
if b'pcsx2' in subprocess.run(['tasklist'], capture_output=True).stdout: sys.exit('PCSX2 is already running, leaving it alone')
p = subprocess.Popen([D + r'\pcsx2-qt.exe', '-batch', '--', os.path.abspath(sys.argv[1])], cwd=D)
time.sleep(10)
here = os.path.dirname(os.path.abspath(__file__))
for title in ('Radiata', 'SLUS', '.gs', ''):
    r = subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', here + r'\..\runs\screencap.ps1', '-ProcName', 'pcsx2-qt',
                        '-TitleMatch', title, '-Shot', os.path.abspath(sys.argv[2])], capture_output=True, text=True)
    print(title, r.stdout.strip()[:200], r.stderr.strip()[:200])
    if os.path.exists(sys.argv[2]): break
p.terminate()
