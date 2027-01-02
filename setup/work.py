"""work.py look|make|voices --place FOLDER --iso IMAGE [--japan IMAGE] -- what Radiata Stories Setup.exe does behind its window (docs/setup.md). Without a window it can be started the same way.
Says what happens in lines of UTF-8, a word and what belongs to it:
  look:          ISO, JAPAN, PLACE with "ok" or "no" and a sentence; GO with make, on, voices, play or none; WAS_ISO, WAS_JAPAN the images an unfinished start was given
  make, voices:  SAY what is done now; BAR 0 to 1000; LEFT how long still; NOTE what the player should know at the end; READY when the game can be played during optional work; then either DONE the program to start or WRONG a sentence
--rooms a3 b4: only those, for a test (or RADIATA_SETUP_ROOMS, for the window). --serial: one step after the other, each with --workers processes. All is made in PLACE/making and becomes PLACE/data when it is whole."""
import argparse, ctypes, hashlib, json, math, os, shutil, struct, subprocess, sys, threading, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import batch
from ctypes import wintypes as T

GAME, SECTOR, GB = 'RadiataStories-Godot', 2048, 1e9
USED = 2236233 * SECTOR                                                 # of the American disc: behind it there is nothing
SHA = '@SHA@'                                                           # of that part; written by make.py
SPACE, STAY, SPARE = 8 * GB, 4.2 * GB, 400e6                             # room needed while it works, what is left of it in the end, below which it stops
KERNEL = ctypes.WinDLL('kernel32', use_last_error=True)
STOP = threading.Event()
PLAYING = threading.Event()                                             # the game was started from the window and runs
PENDING = 'background.pending'                                            # in PLACE/making: the data is put in its place, and the rest is not finished
# both programs lie in the same folder as this one: PROGRAM has the game, TOOLS what SETUP.cmd calls
PROGRAM = os.path.dirname(HERE)


class Wrong(Exception):
    """something the player is to read"""


def tell(word, said=''):
    """one line for the window"""
    print(word, str(said).replace('\n', ' '), flush=True)


# ---- what the player has chosen
def image(path, japan=False):
    """what is wrong with an image, in one sentence; '' = nothing"""
    want = 'the Japanese edition (SLPM-65800)' if japan else 'the American edition (SLUS-21262)'
    try:
        size = os.path.getsize(path)
        with open(path, 'rb') as f:
            start = f.read(4 << 20)
    except OSError:
        return 'This file cannot be opened. Is the drive still connected?'
    if start[:4] in (b'CISO', b'ZISO', b'MCom') or start[:2] in (b'PK', b'7z', b'\x1f\x8b') or start[:4] == b'Rar!' or path.lower().endswith(('.zso', '.cso', '.chd')):
        return 'This is a compressed image or an archive. Please unpack it to a plain .iso file first.'
    if start[:12] == b'\0' + b'\xff' * 10 + b'\0':
        return 'This is a raw .bin image. Please convert it to a plain .iso file first.'
    if start[16 * SECTOR + 1:16 * SECTOR + 6] != b'CD001':
        return 'This is not a disc image (.iso).'
    here = start.find(b'BOOT2')
    name = start[here:here + 60].split(b'\\')[1].split(b';')[0].decode('ascii', 'replace')[:16] if here >= 0 and b'\\' in start[here:here + 60] else ''
    known = {'SLUS_212.62': 'the American edition (SLUS-21262)', 'SLPM_658.00': 'the Japanese edition (SLPM-65800)', 'SCAJ_201.18': 'the Asian edition (SCAJ-20118)'}
    if name not in known:
        return 'This is not Radiata Stories' + (', but another disc (%s).' % name.replace('_', '-').replace('.', '') if name else '.') + ' Needed is %s.' % want
    if known[name] != want:
        return 'This is %s of Radiata Stories. Needed here is %s.' % (known[name], want)
    whole = struct.unpack_from('<I', start, 16 * SECTOR + 80)[0] * SECTOR      # as the disc says itself
    if size < (whole if japan else USED):
        return 'This is Radiata Stories, but the image is not complete: %.1f of %.1f GB. Please make a new one from your disc.' % (size / GB, whole / GB)
    return ''


def writable(folder):
    """may files be made in it? Makes it if it is not there"""
    test = os.path.join(folder, 'setup-test%d.tmp' % os.getpid())          # the window may ask twice at once
    try:
        os.makedirs(folder, exist_ok=True)
        open(test, 'w').close()
        os.remove(test)
        return True
    except OSError:
        return False


def standing(folder):
    """the nearest folder above that is there"""
    while folder and not os.path.isdir(folder) and folder != os.path.dirname(folder):
        folder = os.path.dirname(folder)
    return folder


def form():
    """the form of data this package makes"""
    return json.load(open(os.path.join(HERE, 'needed.json'), encoding='utf8'))['form']


def finished(place):
    """is there whole data of today's form?"""
    try:
        return json.load(open(os.path.join(place, 'data', 'form.json')))['form'] == form()
    except (OSError, ValueError, KeyError):
        return False


def playable(place):
    """is the data in its place already, and only the rest beside the game still to be made?"""
    making = os.path.join(place, 'making')
    return finished(place) and os.path.isfile(os.path.join(making, PENDING)) and not os.path.isfile(os.path.join(making, 'data', 'form.json'))


def used(folder):
    """bytes of all files below"""
    return sum(os.path.getsize(os.path.join(at, f)) for at, _, files in os.walk(folder) for f in files)


def place_wrong(place):
    """(what is wrong with the place, what would be done there)"""
    data, making = os.path.join(place, 'data'), os.path.join(place, 'making')
    if not os.path.isabs(place):
        return 'Please choose a folder.', 'none'
    if len(place) > 110:
        return 'The name of this folder is too long for Windows. Please choose a shorter one.', 'none'
    above = standing(place)
    if not os.path.isdir(above):
        return 'This drive is not there.', 'none'
    if not writable(place if os.path.isdir(place) else above):
        return 'Windows does not let you write into this folder. Please choose another one, for example in your own user folder.', 'none'
    if finished(place):
        return '', 'on' if playable(place) else 'have'
    if os.path.isdir(data) and os.listdir(data) and not os.path.isdir(os.path.join(data, 'rooms')):
        return 'There is a folder "data" already that is not of this game. Please choose another place.', 'none'
    on = os.path.isfile(os.path.join(making, 'state.json'))
    free, needed = shutil.disk_usage(above).free, SPACE
    if on:
        needed = max(3 * GB, SPACE - used(making))
    if free < needed:
        return 'Not enough room: %.0f GB are needed while it works, %.1f GB are free. In the end the game takes about %.0f GB.' % (math.ceil(needed / GB), free / GB, math.ceil(STAY / GB)), 'none'
    return '', 'on' if on else 'make'


def look(a):
    """answers the window: what is right and what can be done"""
    wrong, go = place_wrong(a.place)
    if go == 'on' and not a.iso:                                         # as it was begun
        with open(os.path.join(a.making, 'chosen.json'), encoding='utf8') as f:
            was = json.load(f)
        a.iso, a.japan = was['iso'], a.japan or was['japan']
        tell('WAS_ISO', a.iso)
        if a.japan:
            tell('WAS_JAPAN', a.japan)
    iso, japan = image(a.iso) if a.iso else '-', image(a.japan, True) if a.japan else ''
    if a.iso:
        tell('ISO', 'no ' + iso if iso else 'ok Radiata Stories, American edition (SLUS-21262)')
    if a.japan:
        tell('JAPAN', 'no ' + japan if japan else 'ok Radiata Stories, Japanese edition (SLPM-65800)')
    if go == 'have':
        said = 'The game is ready here.'
        go = 'voices' if a.japan and not os.path.isfile(os.path.join(a.place, 'data', 'sound', 'japanese.json')) else 'play'
        tell('PLACE', 'ok ' + said + (' The Japanese voices can be added.' if go == 'voices' else ''))
        go = 'none' if go == 'voices' and (iso or japan) else go
    elif playable(a.place):
        tell('PLACE', 'ok The game can be played: start %s.exe. Setup still has something to finish%s.' % (GAME, ', which needs the disc images' if a.japan else ''))
        go = 'none' if iso or japan else go
    else:
        free = shutil.disk_usage(standing(a.place)).free if not wrong else 0
        tell('PLACE', 'no ' + wrong if wrong else 'ok ' + ('An earlier start is there and goes on. ' if go == 'on' else '') + 'Needs %.0f GB while it works and %.0f GB in the end. Free: %.0f GB.' % (SPACE / GB, math.ceil(STAY / GB), free / GB))
        go = 'none' if iso or japan else go
    tell('GO', go)
    if go == 'play':
        tell('DONE', hand_over(a.place))


# ---- one step as a program of its own, with everything it starts
class Limits(ctypes.Structure):
    _fields_ = [(n, t) for n, t in [('time', ctypes.c_int64), ('all', ctypes.c_int64), ('flags', T.DWORD), ('least', ctypes.c_size_t), ('most', ctypes.c_size_t), ('many', T.DWORD), ('cores', ctypes.c_size_t),
                                    ('priority', T.DWORD), ('sched', T.DWORD), ('io', ctypes.c_uint64 * 6), ('one', ctypes.c_size_t), ('memory', ctypes.c_size_t), ('peak', ctypes.c_size_t), ('peak_all', ctypes.c_size_t)]]


class Run:
    """a running step: it and all it has started end together"""
    def __init__(self, step, workers, a, priority, only):
        self.step, self.workers, self.since = step, workers, time.time()
        self.log = os.path.join(a.making, 'log', step.key.replace(' ', '') + '.txt')
        KERNEL.CreateJobObjectW.restype = T.HANDLE
        self.job = T.HANDLE(KERNEL.CreateJobObjectW(None, None))
        self.limit(priority, only)
        env = dict(os.environ, OPENBLAS_NUM_THREADS='1', RADIATA_WORKERS=str(workers), RADIATA_STEP=step.key, PATH=os.path.join(HERE, 'ffmpeg') + ';' + os.path.join(os.environ.get('SystemRoot', 'C:\\Windows'), 'System32'))
        with open(self.log, 'wb') as log:
            self.process = subprocess.Popen([sys.executable, '-X', 'utf8', os.path.join(HERE, 'step.py'), os.path.join(a.making, 'tools', *step.tool.split('/')), *step.args], cwd=a.making, env=env,
                                            stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT, creationflags=0x08000000 | 0x4)      # without a window; stands still
        handle = T.HANDLE(int(self.process._handle))
        KERNEL.AssignProcessToJobObject(self.job, handle)
        ctypes.WinDLL('ntdll').NtResumeProcess(handle)

    def limit(self, priority, only):
        """how much it may take from others, also while it runs. only: the processors it keeps to, 0 = no such rule"""
        limits = Limits(flags=0x2000 | 0x20 | (0x10 if only else 0), priority=priority, cores=only)      # ends when this program does
        KERNEL.SetInformationJobObject(self.job, 9, ctypes.byref(limits), ctypes.sizeof(limits))

    def used(self):
        """(seconds of all its processors together, most memory at once, memory now)"""
        times, limits = (ctypes.c_int64 * 6)(), Limits()
        KERNEL.QueryInformationJobObject(self.job, 1, times, 48, None)
        KERNEL.QueryInformationJobObject(self.job, 9, ctypes.byref(limits), ctypes.sizeof(limits), None)
        class Now(ctypes.Structure):
            _fields_ = [('now', ctypes.c_uint64), ('violates', ctypes.c_uint64)]
        now = Now()
        KERNEL.QueryInformationJobObject(self.job, 28, ctypes.byref(now), 16, None)
        return (times[0] + times[1]) / 1e7, limits.peak_all, now.now

    def end(self):
        """gives its handles back; whatever still runs of it ends"""
        KERNEL.TerminateJobObject(self.job, 1)
        KERNEL.CloseHandle(self.job)
        self.process.wait()


def memory():
    """(all memory of this computer, what of it is free now), bytes"""
    class Memory(ctypes.Structure):
        _fields_ = [('size', T.DWORD), ('load', T.DWORD)] + [(n, ctypes.c_uint64) for n in ('all', 'free', 'a', 'b', 'c', 'd', 'e')]
    m = Memory(size=64)
    KERNEL.GlobalMemoryStatusEx(ctypes.byref(m))
    return m.all, m.free


def keep_to(many, here=[]):
    """this program and all it starts use only so many of the processors, the last ones: however many threads ffmpeg takes for itself, the others stay free for whoever sits at the computer"""
    now, all_ = ctypes.c_size_t(), ctypes.c_size_t()
    KERNEL.GetCurrentProcess.restype = T.HANDLE
    me = T.HANDLE(KERNEL.GetCurrentProcess())
    if not here:                                                        # those it was given at first
        here.append(now.value if KERNEL.GetProcessAffinityMask(me, ctypes.byref(now), ctypes.byref(all_)) else 0)      # 0: a computer with more than 64, which needs no such care
    mask = sum(1 << i for i in [i for i in range(64) if here[0] >> i & 1][-many:])
    if mask:
        KERNEL.SetProcessAffinityMask(me, ctypes.c_size_t(mask))
    return mask


def spins(folder):
    """does the folder lie on a hard disk with a head that has to move?"""
    KERNEL.CreateFileW.restype = T.HANDLE
    h = T.HANDLE(KERNEL.CreateFileW('\\\\.\\' + os.path.splitdrive(folder)[0], 0, 3, None, 3, 0, None))
    ask, answer, n = (T.DWORD * 3)(7, 0, 0), (ctypes.c_ubyte * 12)(), T.DWORD()
    good = KERNEL.DeviceIoControl(h, 0x2D1400, ask, 12, answer, 12, ctypes.byref(n), None)
    KERNEL.CloseHandle(h)
    return bool(good and answer[8])


# ---- the whole work
class Work:
    """goes through the steps, side by side where the order allows it"""
    def __init__(self, a, steps, background=False, later=False):
        self.a, self.all, self.later = a, steps, later
        self.order = json.load(open(os.path.join(HERE, 'order.json'), encoding='utf8')) if os.path.isfile(os.path.join(HERE, 'order.json')) else {}
        self.priority = 0x40 if background else 0x4000                   # below normal, so that the computer stays usable; beside the game only what nobody else wants
        self.background = background
        self.staged = None
        self.file, self.running = os.path.join(a.making, 'background.json' if background else 'state.json'), []
        processors = os.cpu_count() or 2
        budget = min(20, processors - max(2, processors // 6)) if later else min(16, processors * 3 // 4)
        self.cores = min(a.workers or 99, max(2, budget))      # processes at once
        self.only, self.gentle = keep_to(self.cores), False
        self.fewer = {}                                                   # steps that ran out of memory -> with how many processes they are tried again
        self.past = 0                                                     # seconds of processor the finished steps took, for RADIATA_SETUP_WATCH
        self.most = 1 if a.serial else max(3, self.cores // 2) if spins(a.making) else self.cores      # steps at once: a hard disk gets slower when many read
        self.needs = {s.key: self.before(i) for i, s in enumerate(steps)}
        # the longest way from each step to the end: what has most behind it comes first
        self.way = {}
        for s in reversed(steps):
            self.way[s.key] = self.weight(s.key) + max((self.way[t.key] for t in steps if t.key in self.way and s.key in self.needs[t.key]), default=0)
        was = json.load(open(self.file, encoding='utf8')) if os.path.isfile(self.file) else {}
        self.done = was.get('done', {}) if was.get('tools') == a.stamp else {}
        self.begun = was.get('begun', {})
        self.ground, self.start = self.sum(self.done), time.time()

    def weight(self, key):
        """how long a step takes, in seconds of the computer it was measured on"""
        return self.order.get(key, {}).get('time', 5)

    def takes(self, key):
        """memory of one of its processes, and some more to be safe"""
        return self.order.get(key, {}).get('memory', 300) * 1.3e6

    def room(self, key):
        """for how many processes of this step there is memory now: what is free, less what the running ones have not taken yet, and a part stays free for everything else"""
        whole, free = memory()
        less = float(os.environ.get('RADIATA_SETUP_MEMORY') or 0) * 1e9    # for a test: as on a computer with so many GB, a third of them taken by Windows and others
        if less:
            whole, free = less, min(free, less * .67 - sum(r.used()[2] for r in self.running))
        still = sum(max(0, r.workers * self.takes(r.step.key) - r.used()[2]) for r in self.running)
        return int((free - still - max(.8e9, whole * .12)) / self.takes(key))

    def sum(self, keys):
        """of several steps"""
        return sum(self.weight(s.key) for s in self.all if s.key in keys)

    def before(self, i):
        """what has to be finished before step i. One that was never measured waits for all before it, and all behind it wait for it"""
        first, _, again = self.all[i].key.partition('#')                  # a tool that is called once more comes behind its first call, and who needs one needs both
        above = self.all[:i]
        mine = self.order.get(first) and {'after': self.order[first]['after'] + [first] * bool(again)}
        if mine is None or self.a.serial or self.all[i].tool == 'stamp_data.py':
            return {s.key for s in above}
        return {s.key for s in above if s.key.partition('#')[0] in mine['after'] or s.key.partition('#')[0] not in self.order}

    def keep(self):
        """writes down how far it is"""
        with open(self.file + '.new', 'w', encoding='utf8') as f:
            json.dump({'tools': self.a.stamp, 'done': self.done, 'begun': {r.step.key: r.since for r in self.running}}, f, indent=0)
        os.replace(self.file + '.new', self.file)

    def mend(self):
        """after a break: files that a step was just writing are taken away, so that none of the steps takes a half one for a whole"""
        if not self.begun:
            return
        since = min(self.begun.values()) - 5
        for at, _, files in os.walk(os.path.join(self.a.making, 'data')):
            for f in files:
                path = os.path.join(at, f)
                if os.path.getmtime(path) < since:
                    continue
                with open(path, 'rb') as g:
                    b = g.read()
                whole = bool(b)
                if f.endswith(('.json', '.gltf')):
                    try:
                        json.loads(b)
                    except ValueError:
                        whole = False
                elif f.endswith('.png'):
                    whole = b[-8:-4] == b'IEND'
                if not whole:
                    os.remove(path)

    def finish(self, r):
        """a step has ended: marks it, or says why it did not"""
        code = r.process.returncode
        cpu, most, _ = r.used()
        r.end()
        self.running.remove(r)
        self.past += cpu
        if r is self.staged:
            if code == 0:
                source = os.path.join(self.a.making, 'early', 'sound')
                target = os.path.join(self.a.place, 'data', 'sound')
                # Publish the index last. A restart before this point regenerates the dialogue.
                for item in ('japanese', 'japanese_lines.json'):
                    os.replace(os.path.join(source, item), os.path.join(target, item))
        said = open(r.log, encoding='utf8', errors='replace').read()
        if code and any(x in said for x in ('MemoryError', 'WinError 1455', 'WinError 8]', 'Cannot allocate memory', 'Unable to allocate', 'BrokenProcessPool', 'memory allocation')) and (r.workers > 1 or self.running or not r.step.key in self.fewer):
            self.fewer[r.step.key] = max(1, r.workers // 2)                  # memory was short: once more with fewer, and from now on fewer in all
            self.cores = max(1, self.cores - 1)
            return
        if code and ('No space left' in said or 'WinError 112' in said or shutil.disk_usage(self.a.making).free < SPARE):
            self.full()
        if code and not r.step.spare:
            raise Wrong('Step "%s" did not finish. What it said is in %s. Start Setup again to go on from here; if it stops at the same place, make a new image from your disc.' % (r.step.key, r.log))
        if code and '--lines' not in r.step.args:                          # what is spoken is tried once more with the rest
            tell('NOTE', '%s: %s' % ('Rooms will open a little slower, because the movements could not be packed' if r.step.tool == 'pack_moves.py' else 'The Japanese voices were left out',
                                     (said.strip().splitlines() or ['no reason was given'])[-1]))
        self.done[r.step.key] = [round(time.time() - r.since, 1), round(cpu, 1), round(most / 1e6), r.workers]
        self.keep()

    def full(self):
        """the drive is full"""
        if self.background:
            raise Wrong('The drive is full. Please make room (about 1 GB) and start Setup again for what is missing.')
        raise Wrong('The drive is full. Please make room (about %.0f GB) and start Setup again: it goes on from here.' % math.ceil(max(3, (SPACE - used(self.a.making)) / GB)))

    def show(self):
        """how far it is, and how long still"""
        now = time.time()
        whole, part = self.sum({s.key for s in self.all}), self.sum(self.done) - self.ground
        speed = max(.05, part / max(1, now - self.start)) if part > .02 * whole else 1 / 1.5
        part += sum(min(self.weight(r.step.key) * .95, (now - r.since) * speed / max(1, len(self.running))) for r in self.running)
        first, last = (900, 1000) if self.background else (0, 900 if self.later else 1000)      # the last tenth of the bar is what is made beside the game
        tell('BAR', int(first + (last - first) * min(.999, (self.ground + part) / whole)))
        if r := max(self.running, key=lambda r: self.weight(r.step.key), default=None):
            number = sum(s.key in self.done for s in self.all) + 1
            about = r.step.about.removeprefix('and ')
            tell('SAY', 'You can play already. Still being made: ' + about if self.background else 'Step %d of %d: %s' % (number, len(self.all), about))
        if now - self.start > 60 and part > .1 * (whole - self.ground):
            left = max(1, round((whole - self.ground - part) / (part / (now - self.start)) / 60)) if part > 0 else 0
            tell('LEFT', 'about %d min' % left if left < 90 else 'about %.1f hours' % (left / 60)) if left else None

    def start_some(self):
        """starts what can be started now"""
        if self.later and 'export_movies' in self.done and self.a.endings is None and self.cores >= 6 and memory()[1] > 3 * GB:
            start_endings(self.a, 2, self.only, self.priority)
        if self.background and self.a.endings is not None and self.a.endings.process.poll() is not None:
            finish_endings(self.a, os.path.join(self.a.place, 'data'))
        if self.later and self.a.japan and self.cores >= 16 and self.a.dialogue is None and 'export_movies' in self.done and 'export_room' in self.done and memory()[1] > 5 * GB:
            # A separate folder lets the primary data move even if dialogue is still writing.
            step = batch.Step('export_voices_japan.py', ['--lines', '--out', os.path.join(self.a.making, 'early')], 'Japanese dialogue', [], True)
            self.a.dialogue = Run(step, 4, self.a, self.priority, self.only)
        busy = {r.step.key for r in self.running}
        ready = [s for s in self.all if s.key not in self.done and s.key not in busy and self.needs[s.key] <= self.done.keys()]
        ready.sort(key=lambda s: -self.way[s.key])
        for s in ready:
            # Single-threaded encoders release their slots as soon as their atomic outputs appear.
            free = self.cores
            for r in self.running:
                used = r.workers
                if self.later and r.step.tool == 'export_movies.py':
                    left = sum(not os.path.isfile(os.path.join(self.a.making, 'data', 'films', '%d.ogv' % i)) for i in range(1, 8))
                    used = min(used, max(1, left))
                free -= used
            if free < 1 or len(self.running) >= self.most:
                break
            if not all(os.path.exists(p) == there for p, there in s.when):
                self.done[s.key] = [0, 0, 0, 0]
                continue
            many = self.order.get(s.key, {}).get('pool', True)
            # a step that can share its work gets as much of the computer as it has of the work that will run beside it; of the longest ones each at least two
            beside = [self.weight(r.step.key) for r in self.running]
            beside += sorted((self.weight(t.key) for t in ready if t is not s and t.key not in self.done and t.key not in {r.step.key for r in self.running}), reverse=True)[:max(0, self.most - 1 - len(beside))]
            share = self.cores if self.a.serial else max(2, math.ceil(self.cores * self.weight(s.key) / (self.weight(s.key) + sum(beside)))) if many else 1
            for folder in self.order.get(s.key, {}).get('folders', []):       # made by a step that came first when all ran in a row
                os.makedirs(os.path.join(self.a.making, folder), exist_ok=True)
            if self.later and self.cores >= 8:
                if s.key == 'export_blend_moves':
                    share = min(6, max(share, 4))
                elif s.key in ('export_person', 'export_people'):
                    share = max(share, self.cores // 4)
                elif s.key == 'export_room':
                    share = max(share, self.cores // 3)
                elif s.key == 'export_sound':
                    share = min(share, max(3, self.cores * 3 // 8))
                elif s.key == 'export_movies':
                    share = min(3, share)
            room = self.room(s.key)
            if room < 1 and self.running:                                   # one always runs, and only it
                continue
            self.running.append(Run(s, max(1, min(free, share, room, self.fewer.get(s.key, 99))), self.a, self.priority, self.only))
            self.keep()

    def watch(self, file):
        """for whoever measures: a row a second into the file RADIATA_SETUP_WATCH names: time, seconds of processor so far, memory now, free memory, steps, processes asked for, which steps"""
        now = [r.used() for r in self.running]
        with open(file, 'a', encoding='utf8') as f:
            f.write('%.1f %.1f %.0f %.0f %d %d %s\n' % (time.time() - self.start, self.past + sum(x[0] for x in now), sum(x[2] for x in now) / 1e6, memory()[1] / 1e6, len(now), sum(r.workers for r in self.running),
                                                      ','.join(r.step.key.replace(' ', '') for r in self.running)))

    def go(self):
        """until all is done"""
        if not self.background:                                            # what is made beside the game is put in its place whole
            self.mend()
        shown, watch = 0, os.environ.get('RADIATA_SETUP_WATCH')
        try:
            while len(self.done) < len(self.all):
                if self.background and PLAYING.is_set() != self.gentle:    # while somebody plays, half of the processors are enough
                    self.gentle = PLAYING.is_set()
                    self.only = keep_to(max(1, self.cores // 2) if self.gentle else self.cores)
                    if self.a.endings is not None:
                        self.a.endings.limit(self.priority, self.only)
                    for r in self.running:
                        r.limit(self.priority, self.only)
                self.start_some()
                time.sleep(.1)
                for r in [r for r in self.running if r.process.poll() is not None]:
                    self.finish(r)
                if time.time() - shown > 1:
                    shown = time.time()
                    self.show()
                    if watch:
                        self.watch(watch)
                    if shutil.disk_usage(self.a.making).free < SPARE:
                        self.full()
                if STOP.is_set():
                    raise Wrong('Stopped. Start Setup again to go on from here.')
        finally:
            for r in self.running:
                r.end()


def fingerprint(path):
    """does the image have the content it should? Reading it once also makes what follows faster"""
    h, left = hashlib.sha256(), USED
    with open(path, 'rb') as f:
        while left and not STOP.is_set():
            b = f.read(min(8 << 20, left))
            if not b:
                break
            h.update(b)
            left -= len(b)
            tell('BAR', int(1000 * (1 - left / USED)))
    return h.hexdigest() == SHA


def hand_over(place):
    """makes the program find its data; gives the program to start"""
    name, data = GAME + '.exe', os.path.join(place, 'data')
    if os.path.normcase(os.path.realpath(place)) == os.path.normcase(os.path.realpath(PROGRAM)):
        return os.path.join(PROGRAM, name)
    if writable(PROGRAM):
        with open(os.path.join(PROGRAM, 'data.txt'), 'w', encoding='utf8') as f:
            f.write(data + '\n')
        return os.path.join(PROGRAM, name)
    for f in (name, GAME + '.pck', 'README.txt', 'LICENSES.txt', 'LICENSE.txt', 'version.txt'):      # nothing can be written there: the game goes to its data
        if os.path.isfile(os.path.join(PROGRAM, f)):
            shutil.copyfile(os.path.join(PROGRAM, f), os.path.join(place, f))
    return os.path.join(place, name)


def missing(data):
    """tables the game cannot do without and that are not there"""
    return [n for n in json.load(open(os.path.join(HERE, 'needed.json'), encoding='utf8'))['needed'] if not os.path.isfile(os.path.join(data, n))]


def environment(a):
    """what local.cmd says in the project"""
    os.environ.update(RADIATA_ISO=a.iso or '', RADIATA_DISC=os.path.join(a.making, 'disc'), RADIATA_ISO_JAPAN=a.japan or '', RADIATA_FOG_ON_UNLIT='', TEMP=os.path.join(a.making, 'temp'), TMP=os.path.join(a.making, 'temp'))


def tools(a):
    """puts the tools beside the data they are to make: they write into the folder "data" next to them"""
    for name in ('disc', 'temp', 'log', 'data'):
        os.makedirs(os.path.join(a.making, name), exist_ok=True)
    shutil.copytree(os.path.join(HERE, 'tools'), os.path.join(a.making, 'tools'), dirs_exist_ok=True)
    shutil.copytree(os.path.join(HERE, 'godot'), os.path.join(a.making, 'godot'), dirs_exist_ok=True)


def make(a):
    a.endings = a.dialogue = None
    try:
        return install(a)
    finally:
        if a.endings is not None:
            a.endings.end()
        if a.dialogue is not None:
            a.dialogue.end()


def start_endings(a, workers, only, priority=0x40):
    # Independent output directory. Never hold a handle inside data during the hand-off.
    folder = os.path.join(a.making, 'endings')
    step = batch.Step('export_movies.py', [folder, '-n', '8', '9'], 'ending films', [], False)
    step.key = 'ending_films'
    a.endings = Run(step, workers, a, priority, only)


def finish_endings(a, data):
    films = os.path.join(data, 'films')
    marker = os.path.join(films, 'pending')
    if not os.path.isfile(marker):
        return
    if a.endings is None:
        start_endings(a, min(2, a.workers or 2), keep_to(max(2, min(16, os.cpu_count() * 3 // 4))))
    if a.endings.process.poll() is None:
        tell('SAY', 'You can play already. Still being made: the ending films')
    while a.endings.process.poll() is None:
        if STOP.wait(.25):
            raise Wrong('Stopped. Start Setup again to go on from here.')
    if a.endings.process.returncode:
        raise Wrong('Ending films did not finish. See making/log/ending_films.txt and restart Setup.')
    folder = os.path.join(a.making, 'endings')
    times = os.path.join(films, 'long.json')
    lengths = json.load(open(times))
    lengths.update(json.load(open(os.path.join(folder, 'long.json'))))
    with open(times + '.new', 'w') as out:
        json.dump(lengths, out)
    os.replace(times + '.new', times)
    for n in ('8.ogv', '9.ogv'):
        dest = os.path.join(films, n)
        if not os.path.exists(dest):
            os.replace(os.path.join(folder, n), dest)
    os.remove(marker)
    a.endings.end()
    a.endings = None


# SHA-256 of the nine bit-exact outputs from the supported US disc and shipped encoder.
# Older or modified encodes are never trusted by name alone.
FILM_HASHES = {
    1: '10ef8efa221fcc6af365a9251645be2d4465decb909a1fbeed2959960e9c664a',
    2: 'fdaac59b743a478ec91311ddec5121cb8a7306f9a7a3fa73d3eed4cd073fff82',
    3: 'fe36043e06a75a54ffc5be36a74ea12b085fa4037063a7508e8bdbb762a5954b',
    4: 'e149b34756e6d185bec6d3bd55dde589c955a17aee447985603a0d722c8cef14',
    5: '630ba7a102f48eb32c04264957ff06606aa30c07ae59dffbbec93ea8cb0d6eee',
    6: 'd79db3a692c3b62af161188306c0710e1319d4a0dc21101fad524145bcbb2fb5',
    7: 'c48d6ad47a969262f54b5504e0e7ed732ff9d830a301d3faa4b8c7f3f561af67',
    8: '82ddbbcac1b4dad5bbddb852ec79d0bb3499a0fc8d341a73d1a1a109d8a906db',
    9: '2ac5a8d925db19d8efe41903e41ad04678b8ba779853518579af7bf2fc81892f',
}


def reuse_films(a):
    count = 0
    for number, digest in FILM_HASHES.items():
        if STOP.is_set():
            raise Wrong('Stopped. Start Setup again to go on from here.')
        name = '%d.ogv' % number
        src = os.path.join(a.place, 'data', 'films', name)
        folder = os.path.join(a.making, 'data', 'films') if number <= 7 else os.path.join(a.making, 'endings')
        dest = os.path.join(folder, name)
        if os.path.isfile(src) and not os.path.exists(dest):
            os.makedirs(folder, exist_ok=True)
            tmp = dest + '.copy'
            try:
                shutil.copyfile(src, tmp)
                with open(tmp, 'rb') as f:
                    match = hashlib.file_digest(f, 'sha256').hexdigest() == digest
                if match:
                    os.replace(tmp, dest)
                    count += 1
            except OSError:
                pass  # optional cache; use the normal exporter instead
            finally:
                if os.path.exists(tmp):
                    os.remove(tmp)
    if count:
        tell('SAY', 'Reusing %d verified films' % count)


def install(a):
    """everything, or what is left of it"""
    wrong, go = place_wrong(a.place)
    if wrong or image(a.iso) or a.japan and image(a.japan, True):
        raise Wrong(wrong or image(a.iso) or image(a.japan, True))
    if go == 'have':
        return hand_over(a.place)
    os.makedirs(a.making, exist_ok=True)
    try:
        lock = open(os.path.join(a.making, 'in-use.lock'), 'w')
        import msvcrt
        msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
    except OSError:
        raise Wrong('Setup is at work in this folder already.')
    KERNEL.SetThreadExecutionState(0x80000001)                          # the computer does not go to sleep meanwhile
    with open(os.path.join(a.making, 'chosen.json'), 'w', encoding='utf8') as f:
        json.dump({'iso': a.iso, 'japan': a.japan}, f)
    environment(a)
    tools(a)
    text = open(os.path.join(HERE, 'SETUP.cmd'), encoding='utf8').read()
    steps, _ = batch.steps(text, {'ROOMS': ' '.join(a.rooms), 'RADIATA_ISO': a.iso, 'RADIATA_DISC': os.environ['RADIATA_DISC'], 'RADIATA_ISO_JAPAN': a.japan or ''}, a.making)
    steps = [s for s in steps if s.tool != 'make_example_mod.py']       # only for those who work on the port
    h = hashlib.sha256(('progressive55 ' + ' '.join(a.rooms)).encode())
    for at, _, files in sorted(os.walk(os.path.join(HERE, 'tools'))):
        for f in sorted(files):
            if f.endswith('.py'):
                h.update(open(os.path.join(at, f), 'rb').read())
    a.stamp = h.hexdigest()
    # What the game can do without is made when the data is in its place already, and one may play meanwhile
    pending = os.path.join(a.making, PENDING)
    later = not (a.serial or a.rooms or a.stay)                  # data of a few rooms gets no form, so it would not be known again
    if playable(a.place):
        return background(a, lock, pending)
    if later:
        steps = [s for s in steps if s.tool not in ('pack_moves.py', 'export_voices_japan.py')]
        for step in steps:
            if step.tool == 'export_movies.py':
                step.args.extend(['-n', '7', '6', '5', '1', '2', '3', '4'])
                step.spare = False
    work = Work(a, steps, later=later)
    seen = os.path.join(a.making, 'image.json')
    if not os.path.isfile(seen):
        tell('SAY', 'Checking your disc image')
        good = fingerprint(a.iso)
        if STOP.is_set():
            raise Wrong('Stopped. Start Setup again to go on from here.')
        json.dump({'good': good}, open(seen, 'w'))
    good = json.load(open(seen))['good']
    if later and good and os.path.isdir(os.path.join(a.place, 'data', 'films')):
        reuse_films(a)
    work.go()
    data, old = os.path.join(a.making, 'data'), os.path.join(a.making, 'old')
    if not a.rooms:
        gone = missing(data)
        if gone:
            raise Wrong('%d files were not made, the first is %s. %s' % (len(gone), gone[0], 'Setup can be started again.' if good else 'Your image is damaged or was changed: please make a new one from your disc.'))
    if not good:
        tell('NOTE', 'Your disc image is not an unchanged copy of the disc. If something in the game looks wrong, make a new image from your disc and start Setup again.')
    tell('SAY', 'Clearing up')
    place = os.path.join(a.place, 'data')
    if later:
        films = os.path.join(data, 'films')
        if not all(os.path.isfile(os.path.join(films, '%d.ogv' % i)) for i in range(1, 8)):
            raise Wrong('Opening films missing. Restart Setup.')
        open(os.path.join(films, 'pending'), 'w').close()
        with open(pending, 'w') as f:
            f.write('1')
    try:
        if os.path.isdir(place):
            os.rename(place, old)
        os.rename(data, place)
    except OSError:
        if os.path.isdir(old) and not os.path.isdir(place):
            os.rename(old, place)
        raise Wrong('The finished data could not be moved to its place. Is the game running, or is a window open on that folder? Close it and start Setup again.')
    if later:
        return background(a, lock, pending)
    lock.close()
    if not a.stay:
        shutil.rmtree(a.making, ignore_errors=True)
    return hand_over(a.place)


def settle(folder, since):
    """what was written after that time is really on the disk: Windows writes behind, and the computer may be switched off"""
    for at, _, files in os.walk(folder):
        for f in files:
            try:
                path = os.path.join(at, f)
                if os.path.getmtime(path) >= since:
                    with open(path, 'r+b') as g:
                        os.fsync(g.fileno())
            except OSError:                                               # the game has it open
                pass


def doubtful(data):
    """after a break: takes away what was written in the last minute before it, which may be half on the disk"""
    def age(path):
        return os.path.getmtime(path) if os.path.exists(path) else 0
    packed, japan = os.path.join(data, 'moves_packed'), os.path.join(data, 'sound', 'japanese')
    lines = [os.path.join(data, 'sound', x) for x in ('japanese_lines.json', 'japanese.json')]
    mine = [f.path for f in os.scandir(packed)] if os.path.isdir(packed) else []
    last = max(map(age, [packed, *mine, *lines, *(os.path.join(japan, x) for x in ('speech', 'voices', 'voices2', 'noises'))]))
    for path in mine + lines:
        try:
            if age(path) > last - 60:
                os.remove(path)
        except OSError:                                                   # the game has it open: then it could be read
            pass


def clear(making):
    """takes away what was only needed for the work, and lets the game read first; the word that this is not finished goes last"""
    KERNEL.GetCurrentThread.restype = T.HANDLE
    me = T.HANDLE(KERNEL.GetCurrentThread())
    KERNEL.SetThreadPriority(me, 0x10000)
    try:
        for top in [x.path for x in os.scandir(making) if x.is_dir()]:
            for at, _, files in os.walk(top, topdown=False):
                for f in files:
                    if STOP.is_set():
                        raise Wrong('Stopped. Start Setup again to go on from here.')
                    try:
                        os.remove(os.path.join(at, f))
                    except OSError:
                        pass
                try:
                    os.rmdir(at)
                except OSError:
                    pass
    finally:
        KERNEL.SetThreadPriority(me, 0x20000)


def background(a, lock, pending):
    """What the game can do without: the movements once more in a form that is read faster, and the Japanese voices. The game looks for a packed movement each time it reads one and takes the
    plain one where there is none; for Japanese voices it looks once, when it starts. So both may come while it runs, as every file gets its name only when it is whole."""
    data = os.path.join(a.place, 'data')
    game = hand_over(a.place)
    KERNEL.SetPriorityClass(T.HANDLE(KERNEL.GetCurrentProcess()), 0x40)
    if a.endings is not None and a.endings.process.poll() == 0:
        finish_endings(a, data)
    tell('READY', game)
    tell('LEFT')
    tell('SAY', 'You can play already. Setup finishes the rest beside it.')
    made, state = os.path.join(a.making, 'rest.done'), os.path.join(a.making, 'background.json')
    if not os.path.isfile(made):
        if os.path.isfile(state):                                         # broken off: the tools see for themselves what is there
            doubtful(data)
            os.remove(state)
        else:
            settle(data, time.time() - 60)
        steps = [batch.Step('pack_moves.py', [data], 'movements that are read faster', [], True)]
        if a.japan and not os.path.isfile(os.path.join(data, 'sound', 'japanese.json')):
            calls = [[]] if os.path.isfile(os.path.join(data, 'sound', 'japanese_lines.json')) else [['--lines'], []]
            steps += [batch.Step('export_voices_japan.py', [*lines, '--out', data], 'the Japanese voices', [], True) for lines in calls]
        remaining = Work(a, steps, background=True)
        if a.endings is None and os.path.isfile(os.path.join(data, 'films', 'pending')):
            start_endings(a, min(2, remaining.cores), remaining.only)
        if a.endings is not None:
            a.endings.limit(remaining.priority, remaining.only)
        if a.dialogue is not None:
            a.dialogue.limit(remaining.priority, remaining.only)
            remaining.staged = a.dialogue
            remaining.running.append(a.dialogue)
            a.dialogue = None  # Work owns the job from here on
        remaining.go()
        finish_endings(a, data)
        for folder in ('moves_packed', 'sound', 'films'):
            settle(os.path.join(data, folder), time.time() - 60)
        open(made, 'w').close()
    tell('LEFT')
    tell('SAY', 'Clearing up')
    clear(a.making)
    os.remove(pending)
    lock.close()
    shutil.rmtree(a.making, ignore_errors=True)
    return game


def voices(a):
    """only the Japanese voices, for data that is whole"""
    wrong = image(a.iso) or image(a.japan, True)
    if wrong:
        raise Wrong(wrong)
    environment(a)
    tools(a)
    a.stamp = ''
    step = batch.Step('export_voices_japan.py', ['--out', os.path.join(a.place, 'data')], 'the Japanese voices', [], False)
    Work(a, [step]).go()
    shutil.rmtree(a.making, ignore_errors=True)
    return hand_over(a.place)


def listen():
    """the window says p when the game starts and e when it has ended, and closes this program's input when the player breaks off"""
    while word := sys.stdin.buffer.raw.read(1):
        PLAYING.set() if word == b'p' else PLAYING.clear()
    STOP.set()


if __name__ == '__main__':
    p = argparse.ArgumentParser()
    p.add_argument('what', choices=['look', 'make', 'voices'])
    p.add_argument('--place', default=PROGRAM); p.add_argument('--iso'); p.add_argument('--japan'); p.add_argument('--rooms', nargs='*', default=os.environ.get('RADIATA_SETUP_ROOMS', '').split())
    p.add_argument('--serial', action='store_true'); p.add_argument('--workers', type=int, default=int(os.environ.get('RADIATA_SETUP_WORKERS') or 0)); p.add_argument('--stay', action='store_true', help='leaves PLACE/making as it is'); p.add_argument('--window', action='store_true')
    a = p.parse_args()
    a.place = os.path.normpath(a.place)
    a.making = os.path.join(a.place, 'making')
    if a.window:
        threading.Thread(target=listen, daemon=True).start()
    try:
        if a.what == 'look':
            look(a)
        else:
            tell('DONE', (make if a.what == 'make' else voices)(a))
    except Wrong as e:
        tell('WRONG', e)
        sys.exit(1)
    except OSError as e:
        tell('WRONG', 'The drive is full. Please make room and start Setup again: it goes on from here.' if e.winerror == 112 or e.errno == 28 else 'Windows refused a file: %s. Start Setup again to go on from here.' % e)
        sys.exit(1)
