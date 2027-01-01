"""walk.py STATE.rss TAG "steps" [SECONDS] [NAME=VALUE ...] -- plays a list of steps in the port, steering by Jack's real position

Steps, separated by commas:
  go X Z [TOL]    walk there (world units, as objs.py prints them; TOL 25), whatever the camera angle
  face X Z        turn that way with small taps
  stick XX YY S   hold the left stick for S seconds      press MASK    one press (circle 2000, cross 4000, triangle 1000)
  trek XX YY S    hold the stick for S seconds of walking, fighting whatever attacks      fight S   fight until the field is back
  ladder N        climb the ladder at door place N of this room
  climb S [H]     up a winding path for S seconds or until height H; down S [H] the other way (the height axis can point down: in Earth Valley 'climb' descends)
  door [X Z]      look for the spot in front of a door (stick up) where Circle opens it
  enter N         through door N of this area, placed by the game's own door list (doors.py STATE prints it)
  to ROOM         through as many doors as it takes to room ROOM (hex, as doormap.py uses them)
  talk N          CROSS up to N times while a scene runs            wait S        do nothing
  save NAME       write run/TAG/NAME.rss                  room S        wait until the position jumps (a door), at most S seconds
Prints the position after each step. The pictures go to run/TAG.png.
"""
import math, os, subprocess, sys, time
import shutil as _s, sys as _y
if _s.disk_usage('.').free < 15<<30: _y.exit('less than 15 GB free on this drive: move old pictures, logs and sound recordings of run/ elsewhere first')
HERE = os.path.dirname(os.path.abspath(__file__))
state, tag, steps = sys.argv[1:4]; rest = sys.argv[4:]
cap = float(rest.pop(0)) if rest and '=' not in rest[0] else 60
RUN = os.path.join(HERE, 'run', tag)
if tag != 'rate' and os.path.isdir(RUN) and any(f.endswith('.rss') for f in os.listdir(RUN)): sys.exit('run/%s already holds saved states (Windows does not tell Zk1 from zk1): take another tag' % tag)
os.makedirs(RUN, exist_ok=True)
pos, req, pad, err = (os.path.join(RUN, x) for x in ('pos.txt', 'save.txt', tag + '_pad.txt', tag + '.err'))
for f in (pos, req, os.path.join(HERE, 'run', tag + '.png')):
    if os.path.exists(f): os.remove(f)
if not any(x.startswith('PS2X_SOFTSHOT_EVERY') for x in rest): rest.append('PS2X_SOFTSHOT_EVERY=60')
p = subprocess.Popen([sys.executable, 'drive.py', str(cap), tag, 'force', 'once', 'PS2X_LOADSTATE=' + state, 'PS2X_POSFILE=' + pos, 'PS2X_SAVEREQ=' + req] + rest,
                     cwd=HERE, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
import atexit
atexit.register(lambda: p.poll() is None and subprocess.run(['taskkill', '/T', '/F', '/PID', str(p.pid)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL))    # a typo in the steps must not leave the game running
T0 = time.time(); off = 0.0                             # off: world angle = off - stick angle (the ground is a mirror image of the stick), learnt from his heading
def left(): return cap - (time.time() - T0) - 3
held = [0, None, 0]                                     # since when the stick is pushed while he stays on the very same spot
def write(m):
    if m.startswith('0000 ') and m != '0000 80 80': held[2] = time.time()
    for _ in range(20):
        try: open(pad, 'w').write(m + '\n'); return
        except OSError: time.sleep(.01)
def where(last=[None]):
    try:
        v = open(pos).read().split()
        if len(v) >= 6: bank[0] = 3 if v[5] == '2' else int(v[5]); others[:] = [(int(a, 16), float(b), float(c)) for a, b, c in (x.split(',') for x in v[6:] if x[0] != 'h')]; health[:] = [int(n) for x in v[6:] if x[0] == 'h' for n in x[3:].split('/')] or health
        if len(v) >= 6: last[0] = (int(v[0]), float(v[1]), float(v[2]), float(v[3]), float(v[4]))
    except (OSError, ValueError): pass
    now = time.time(); at = last[0] and last[0][1:4]
    if at != held[1] or bank[0] != 3 or now - held[2] > 1.5: held[0] = now; held[1] = at
    elif now - held[0] > 8: held[0] = now; print('  pushed for 8 s without moving at all: a message is open? Cross; then a step away', flush=True); press('4000'); time.sleep(.5); away[0] += 1; write(stick(facing_of(last[0]) - off + math.pi + (away[0] % 3 - 1) * .8)); time.sleep(.7)
    return last[0]
away = [0]
def facing_of(w): return math.radians(w[4] + 90)
bank = [3]; others = []; heals = [6, 0]; health = [1, 1]                    # health: Jack's now and at most
def stick(a, r=1.0): return '0000 %02X %02X' % tuple(max(0, min(255, int(128 + 127 * r * f(a)))) for f in (math.cos, math.sin))
def facing(): return math.radians(where()[4] + 90)        # the way he looks, as an angle in x/z; true even while he slides along a wall
def press(m, s=.15): write(m + ' 80 80'); time.sleep(s); write('0000 80 80')
def steer(x, z, tol, limit=14):
    global off
    t = time.time(); q = where(); best = 1e9; stuck = t; nudge = 0; d = math.hypot(x - q[1], z - q[3])
    while time.time() - t < limit and left() > 0:
        w = where(); d = math.hypot(x - w[1], z - w[3])
        if d < tol: break
        if math.hypot(w[1] - q[1], w[3] - q[3]) > 400: write('0000 80 80'); return 'another room'
        if d < best - 8: best = d; stuck = time.time()
        if time.time() - stuck > 1.2: nudge = {0: .9, .9: -.9}.get(nudge, 0); stuck = time.time(); best = d      # against something: slide round it
        a = off - math.atan2(z - w[3], x - w[1]) + nudge; write(stick(a, 1.0 if d > 90 else .7)); time.sleep(.09); n = where()
        if math.hypot(n[1] - w[1], n[3] - w[3]) > 400: write('0000 80 80'); os.environ.get('WALKLOG') and print('    jump', w, n, flush=True); return 'another room'      # the jump mostly falls into this pause
        if math.hypot(n[1] - w[1], n[3] - w[3]) > 6: e = facing() + a - off; off += .6 * math.atan2(math.sin(e), math.cos(e))
        q = n
    write('0000 80 80'); return 'there' if d < tol else 'not reached, %.0f away' % d
# ---- fights: he is led by the distances in pos.txt; the pictures are not looked at ----
VOLTY = int(os.environ.get('VOLTY', 2))              # every so many blows a volty blow; 0 = never
FRIENDS = {int(n, 16) for x in rest if x.startswith('PS2X_TESTFRIENDS=') for n in x.split('=')[1].split(',') if n}     # with it people are opponents too (the orcs at the gate), except these
def fight(limit, first=None):                                   # go to the nearest enemy, attack; Cross for the results
    def learn(): write(stick(0)); time.sleep(.4); return facing()                # every battle place has its own camera
    t = still = time.time(); k = 0; q = where(); turn = None; near = 0; last = (0, 1e9)
    while first is not None and bank[0] != 4 and time.time() - t < 40 and left() > 0: press('4000', .08); time.sleep(1); where()      # a chosen opponent: the scene before the fight may still be running
    while time.time() - t < limit and left() > 0:
        w = where()
        if bank[0] != 4: return
        if 0 < health[0] < .45 * health[1] and heals[0] and time.time() > heals[1]:                        # quick item: L1, the first one in the list, on Jack (without items L1 gives orders instead)
            h = health[0]; press('0400', .15); time.sleep(1.5); press('4000', .15); time.sleep(1.5); press('4000', .15); time.sleep(2.5); where(); heals[0] -= health[0] <= h; heals[1] = time.time() + 3     # no use during the opening shot: try again
            print('  healed %d -> %d' % (h, health[0]), flush=True); continue
        foes = [(math.hypot(x - w[1], z - w[3]), x, z) for i, x, z in others if (0x300 <= i < 0x800 or FRIENDS and 2 <= i < 0x140 and i not in FRIENDS) and (x or z)]
        foes = [(math.hypot(x - w[1], z - w[3]), x, z) for i, x, z in others if i == first and (x or z)] or foes; k += 1      # `fight S ID`: this kind first
        if foes and min(foes)[0] > 130:
            d, x, z = min(foes)
            if d < 420 and math.hypot(w[1] - last[0], w[3] - last[1]) < 6 and time.time() - still > .3:      # up against something big: its middle is further off than a sword reaches
                for j in range(3): press('8000' if VOLTY and j == 2 else '2000', .08); time.sleep(.15)
                last = (0, 1e9)
                if k % 4 == 0: press('4000', .08)
                continue
            last = (w[1], w[3])
            if d < near - 40 or not near: near = d; still = time.time()            # getting closer
            if turn is None or time.time() - still > 2: turn = learn(); near = 0; still = time.time(); continue
            write(stick(turn - math.atan2(z - w[3], x - w[1]))); time.sleep(.1)
        else: near = 0; still = time.time(); press('8000' if VOLTY and k % VOLTY == 0 else '2000', .08); time.sleep(.15)      # Square = volty blow, 10 of the 100 on the gauge
        if k % 8 == 0: press('4000', .08)
def follow(who, limit, close=170):                   # stay near a moving person or thing, fight when attacked
    t = still = time.time(); turn = None; best = 0; fights = 0; far = 0
    while time.time() - t < limit and left() > 0:
        w = where()
        if bank[0] == 4: fights += 1; fight(60); turn = None; still = time.time(); continue
        at = [(math.hypot(x - w[1], z - w[3]), x, z) for i, x, z in others if i == who]
        if not at: write('0000 80 80'); time.sleep(.2); continue
        d, x, z = min(at); far = max(far, d)
        if d < close: write('0000 80 80'); best = 0; still = time.time(); time.sleep(.1); continue
        if not best or d < best - 20: best = d; still = time.time()
        if turn is None or time.time() - still > 1.5: write(stick(0)); time.sleep(.3); turn = facing(); best = 0; still = time.time(); continue
        write(stick(turn - math.atan2(z - w[3], x - w[1]))); time.sleep(.1)
    write('0000 80 80'); return ' %d fights, farthest %d' % (fights, far)
def chat(who):                                       # walk up to a person of this room, speak to them and click through; steps round tables
    import nav
    room = look()[0]; T = nav.floor(room); tried = 0
    for _ in range(3):
        at = [(x, z) for i, x, z in others if i == who and (x or z)]      # at 0, 0: the portrait while they speak
        if not at: return ' not here'
        w = where(); spots = []; x, z = min(at, key=lambda p: math.hypot(p[0] - w[1], p[1] - w[3]))
        for r in (95, 130):
            for a in range(0, 360, 45):
                u, v = x + r * math.cos(math.radians(a)), z + r * math.sin(math.radians(a))
                k = [nav.level(p[0], u, v) for p in T if p[3] != 1 and nav.inside(p[0], u, v)]
                if k: spots.append((r * 3 + math.hypot(u - w[1], v - w[3]), u, min(k, key=lambda h: abs(h - w[2])), v))
        for _, u, h, v in sorted(spots)[tried:tried + 3]:
            tried += 1
            if left() < 12: return ' no time'
            if math.hypot(x - where()[1], z - where()[3]) > 90 and not over(room, (u, h, v)): continue
            face(x, z); press('2000'); t = calm = time.time(); spoke = False
            while time.time() - calm < (1.6 if spoke else 4) and time.time() - t < 60:      # they turn round first, that takes a while
                where()
                if len(health) > 2 and health[2] or (who, 0, 0) in others: spoke = True; calm = time.time(); press('4000', .1)
                time.sleep(.3)
            if spoke: return ' spoke for %.0f s' % (time.time() - t - 1.6)
    return ' no answer'
def face(x, z):
    for _ in range(6):
        w = where(); e = math.atan2(z - w[3], x - w[1]); now = facing()
        if abs(math.atan2(math.sin(e - now), math.cos(e - now))) < .35: break
        write(stick(off - e, .6)); time.sleep(.08); write('0000 80 80'); time.sleep(.25)
def hunt(who, limit, room, close=1500):               # over the floor (nav.py) to the nearest one of a kind until it comes to a fight with it; the last stretch straight
    import nav
    t = time.time(); fights = 0; T = nav.floor(room)
    while time.time() - t < limit and left() > 5:
        w = where()
        if bank[0] == 4:
            found = any(i == who for i, _, _ in others); fights += 1; fight(240); time.sleep(2)
            if found: return ' met %x, %d fights' % (who, fights)
            continue
        if bank[0] != 3 or not any(w[1:4]): time.sleep(.3); continue
        at = sorted((math.hypot(x - w[1], z - w[3]), x, z) for i, x, z in others if i == who)
        if not at: time.sleep(.3); continue
        d, x, z = at[0]
        if d < close and 'fights' in follow(who, 6) and bank[0] == 4: continue
        k = [nav.level(p[0], x, z) for p in T if p[3] != 1 and nav.inside(p[0], x, z)]; w = where()
        if bank[0] != 3: continue
        p, _ = nav.way(room, w[1:4], (x, min(k, key=lambda v: abs(v - w[2])) if k else w[2], z))
        for a in (p or [(x, 0, z)])[:6]:             # it moves: plan again after a few corners
            if bank[0] == 4 or 'not reached' in steer(a[0], a[2], 60, 4): break
    return ' not met, %d fights' % fights
def lead(xx, yy, limit, stop=False, who=0x3F9, far=330):          # walk ahead of the wagon along the road, wait when it falls behind, fight when attacked
    t = still = time.time(); fights = 0; base = math.atan2(int(yy, 16) - 128, int(xx, 16) - 128); q = where(); bend = 0
    while time.time() - t < limit and left() > 0:
        w = where()
        if bank[0] == 4:
            if stop: break
            fights += 1; fight(70); still = time.time(); continue
        at = [math.hypot(x - w[1], z - w[3]) for i, x, z in others if i == who]
        if at and min(at) > far: write('0000 80 80'); time.sleep(.2); q = w; still = time.time(); continue
        if math.hypot(w[1] - q[1], w[3] - q[3]) > 50: q = w; still = time.time()
        if time.time() - still > 1: bend = {0: 40, 40: -40, -40: 80, 80: -80, -80: 0}[bend]; still = time.time(); hold = still + 1
        if bend and time.time() > hold: bend = 0
        write(stick(base + math.radians(bend))); time.sleep(.1)
    write('0000 80 80'); return ' %d fights' % fights
def look():                                          # a state of this moment: the room, its doors and where they stand
    f = os.path.join(RUN, 'look.rss')
    if os.path.exists(f): os.remove(f)
    open(req, 'w').write('look.rss'); t = time.time(); n = -1
    while time.time() - t < 6:
        time.sleep(.3); m = os.path.getsize(f) if os.path.exists(f) else -1
        if m > 0 and m == n: break
        n = m
    if not os.path.exists(f) and left() > 15:            # none is written while a fight is starting or going on: see that through and ask again
        settle(); return look()
    import doors
    d, w, F = doors.load(f); room, _, _, ds = doors.doors(f)
    return room, {q[0]: doors.place(d, w, q[0]) for q in ds}
def turn(a):                                          # face the direction a (in the world); a turned camera is noticed on the way
    global off
    for _ in range(6):
        e = math.atan2(math.sin(a - facing()), math.cos(a - facing()))
        if abs(e) < .3: return
        write(stick(off - a, .6)); time.sleep(.12); write('0000 80 80'); time.sleep(.22)
        e = facing() - a; off += math.atan2(math.sin(e), math.cos(e))
def enter(n, at, room=None, sides=(0, 1, 30, -30, 60, -60)):                                    # stand on the door's spot, turn by its angle, Circle; then a little to either side
    if not at: return 'no such door here'
    x, y, z, deg = at; a = math.atan2(-math.cos(math.radians(deg)), -math.sin(math.radians(deg))); note = ''
    for side in sides:
        if left() < 5: break
        note = steer(x - side * math.sin(a), z + side * math.cos(a), 22, 8)
        if bank[0] == 4: fight(240)
        if note == 'another room': return 'opened on the way'
        turn(a); write(stick(off - a)); time.sleep(.2 if side == 0 else .5); write('0000 80 80'); time.sleep(.12)      # some doors only answer right up against them (6e door 2): lean on longer from the second try on
        turn(a); q = where(); press('2000'); t = time.time()          # the camera may have swung while he stepped: a door only answers when he looks at it
        while time.time() - t < 2.5:
            time.sleep(.1); w = where()
            if math.hypot(w[1] - q[1], w[3] - q[3]) > 60:
                time.sleep(2.5)
                if room is None or look()[0] != room: return 'opened from %d %d' % (q[1], q[3])
                break                                                                # only slid on
        if room is not None and look()[0] != room: return 'opened, arriving nearby'      # the next room can begin at almost the same place
        if side == 0 and room is not None:                                                  # an open passage: no door to open, he just walks on
            steer(x + 300 * math.cos(a), z + 300 * math.sin(a), 25, 2.5); time.sleep(1.2)
            if look()[0] != room: return 'opened: walked through'
    return 'no answer (%s)' % note
def round_it(room, spots):                           # something that is not in the floor stands in the way (a well, a cart): step aside, then make for a point beyond it
    import nav
    tri, _ = nav.build(room); q = where(); x, y, z = q[1:4]; d = math.hypot(spots[0][0] - x, spots[0][2] - z) or 1
    ux, uz = (spots[0][0] - x) / d, (spots[0][2] - z) / d
    for far in (130, 230):
        for side in (1, -1):
            a = (x - uz * far * side, z + ux * far * side)
            if left() < 15 or not any(nav.inside(t, *a) and abs(nav.level(t, *a) - y) < 70 for t in tri): continue
            if 'not reached' in steer(a[0], a[1], 30, 2.5): continue
            for b in spots[1:4]:
                if steer(b[0], b[2], 35, 2.5) == 'there' and abs(where()[2] - b[1]) < 70:
                    if os.environ.get('WALKLOG'): print('    round it by %d %d to %d %d' % (a + (b[0], b[2])), flush=True)
                    return True
    return False
def sand(room, x, z):                                # a sand fall between here and x, z: step on its rim, back, let it run out, then across
    import nav
    w = where(); d = math.hypot(x - w[1], z - w[3]) or 1
    for c, edge_ in nav.traps(room):
        if abs(c[1] - w[2]) > 100 or time.time() - sprung.get(c, 0) < 12: continue
        t = max(0, min(1, ((c[0] - w[1]) * (x - w[1]) + (c[2] - w[3]) * (z - w[3])) / d / d)); r = math.hypot(c[0] - w[1], c[2] - w[3]) or 1
        if math.hypot(w[1] + t * (x - w[1]) - c[0], w[3] + t * (z - w[3]) - c[2]) > 420: continue
        at = lambda k: (c[0] + (w[1] - c[0]) / r * k, c[2] + (w[3] - c[2]) / r * k)
        far = max(((v[0] - c[0]) * (w[1] - c[0]) + (v[2] - c[2]) * (w[3] - c[2])) / r for v in edge_)      # how far the rim reaches towards him: not the same on both sides
        if r > far - 40: steer(*at(far - 70), 25, 4)
        t = time.time(); steer(*at(far + 140), 40, 2.5); time.sleep(max(0, 6.6 - time.time() + t)); sprung[c] = time.time(); print('  sand fall at %d %d %d' % c, flush=True)      # runs for about 6 s, and a second pour needs a while
sprung = {}
def over(room, goal):                                # over the walkable floor of the room (nav.py): straight as far as the corners allow, round them otherwise
    import nav
    bad = []; missed = {}
    for again in range(12):
        q = where(); p, _ = nav.way(room, q[1:4], goal, bad)
        if not p and bad: bad = []; missed = {}; continue      # everything is crossed off: from here it may well go
        if not p: return False
        p = [x for i, x in enumerate(p) if again or i >= len(p) - 2 or i % 2 or abs(x[1] - p[i + 1][1]) > 5]      # on the level every other point will do; the last but one stays, the way ends there
        go = []
        for i, a in enumerate(p[:-1]):
            b = p[i + 1]; was = p[i - 1][1] if i else q[2]; foot = a[1] - b[1] > 40 and abs(was - a[1]) < 20      # up only (negative = higher)
            d = math.hypot(b[0] - a[0], b[2] - a[2]) or 1
            if foot: go.append((a[0] - (b[0] - a[0]) / d * 60, a[1], a[2] - (b[2] - a[2]) / d * 60, 25))      # a run-up in line with the stairs, or he passes under them
            go.append(tuple(a) + (22 if foot else 28 if again else 50,))      # a second try goes by every point and closer
        if not go: go = [tuple(p[-1][:3]) + (28,)]       # right beside it
        if not again:                                    # he may stand on the door he came through: a first step back towards it takes him out again (13a -> 13d)
            while len(go) > 1 and math.hypot(go[0][0] - q[1], go[0][2] - q[3]) < 90 and abs(go[0][1] - q[2]) < 20: go.pop(0)
            if math.hypot(go[0][0] - q[1], go[0][2] - q[3]) > 90: turn(math.atan2(go[0][2] - q[3], go[0][0] - q[1]))
        for x, y, z, tol in go:
            if left() < 5: return False
            if bank[0] == 4: fight(240)
            sand(room, x, z); n = steer(x, z, tol, 4)
            if n == 'there' and abs(where()[2] - y) > 70: n = steer(x, z, 25, 2); n = 'there' if abs(where()[2] - y) < 90 else 'not reached, another height'      # right place, wrong level: closer
            if os.environ.get('WALKLOG'): print('    %d %d %d: %s, at %d %d %d' % ((x, y, z, n) + tuple(where()[1:4])), flush=True)
            if n == 'another room': break
            if 'not reached' in n and (x, y, z) != tuple(goal[:3]) and math.hypot(where()[1] - x, where()[3] - z) < 70: continue      # near enough: on to the next point
            if 'not reached' in n:
                k = (int(x), int(z)); missed[k] = missed.get(k, 0) + 1
                if missed[k] == 2 and not round_it(room, go[go.index((x, y, z, tol)):]): bad.append((x, y, z))      # twice in vain: round it, or another way
                break
        else: return True
    return False
def learn():                                         # the camera's angle in a new room, from short taps the way he faces already
    global off
    for _ in range(4):
        h = facing(); write(stick(off - h, .6)); time.sleep(.08); write('0000 80 80'); time.sleep(.2)
        e = math.atan2(math.sin(facing() - h), math.cos(facing() - h)); off += e
        if abs(e) < .2: break
def settle():                                        # a fight, or on the way into or out of one (no place of his own then): see it through; True if there was one
    if bank[0] == 3 and any(where()[1:4]): return False
    t = time.time()
    while left() > 5 and time.time() - t < 25:
        w = where()
        if bank[0] == 4: fight(240); time.sleep(2); t = time.time()
        elif bank[0] == 3 and any(w[1:4]): time.sleep(1.5); break
        else: time.sleep(.3)
    print('  a fight on the way, over at present %d' % where()[0], flush=True); return True
def ladder(at):                                      # climb the ladder at this place: stand there, lean on it, Circle; waits until the height stays the same
    deg = math.radians(at[3]); front = math.atan2(math.cos(deg), math.sin(deg))      # the way he looks on it: the opposite of a door's angle
    for k in range(8):
        if left() < 10: break
        h = where()[2]; steer(at[0], at[2], (15, 8, 25)[k % 3], 3); a = front + (math.pi if k % 4 == 3 else 0)
        if abs(where()[2] - h) < 40: turn(a); write(stick(off - a)); time.sleep((.2, .45)[k % 2]); write('0000 80 80'); time.sleep(.12)      # else he is on it already: walking over the upper end is enough to go down
        if abs(where()[2] - h) < 40: turn(a); press('2000'); time.sleep(1.5)
        if os.environ.get('WALKLOG'): print('    ladder try %d at %d %d %d heading %d' % ((k,) + tuple(where()[1:4]) + (where()[4],)), flush=True)
        if abs(where()[2] - h) < 40: continue
        while left() > 3:
            q = where()[2]; time.sleep(1.2)
            if abs(where()[2] - q) < 3: break
        return 'climbed from %d to %d' % (h, where()[2])
    return 'no ladder answered'
def ladders(room, at, door):                         # which ladders lead from here to that door: two places without a room behind them, close together, far apart in height
    import nav, doors
    none = {q[0] for q in doors.doors(os.path.join(RUN, 'look.rss'))[3] if q[1] == 0} - {q[0] for q in doors.doors(os.path.join(RUN, 'look.rss'))[3] if q[1]}
    ends = {n: at[n] for n in none if at.get(n)}; pair = {}
    for n, x in ends.items():
        for m, y in ends.items():
            if n != m and math.hypot(x[0] - y[0], x[2] - y[2]) < 230 and abs(x[1] - y[1]) > 200: pair[n] = m
    hops = [(n, m, ends[n], ends[m]) for n, m in pair.items()]
    for n in set(ends) - set(pair):                      # the spiral at the end of the world (18a): both ends carry the same number
        c = sorted([sum(p[j] for p in t[0]) / 3 for j in (1, 0, 2)] for t in nav.floor(room) if t[2] & 0xff == n)
        cut = [k for k in range(1, len(c)) if c[k][0] - c[k - 1][0] > 200]
        if len(cut) != 1: continue
        up, down = [[sum(v[j] for v in part) / len(part) for j in (1, 0, 2)] + list(ends[n][3:]) for part in (c[:cut[0]], c[cut[0]:])]
        hops += [(n, (n, 'up'), down, up), ((n, 'up'), n, up, down)]
    todo = [(tuple(where()[1:4]), [])]; seen = set()
    while todo:
        q, way = todo.pop(0)
        if way and nav.way(room, q, door[:3], [])[0]: return way
        for n, m, a, b in hops:
            if n not in seen and nav.way(room, q, tuple(a[:3]), [])[0]: seen |= {n, m}; todo.append((tuple(b[:3]), way + [(n if isinstance(n, int) else n[0], a)]))
    return []
def rise(room, at, goal):                            # up and down ladders until the goal can be walked to
    import nav
    for tries in range(25):
        todo = [] if nav.way(room, tuple(where()[1:4]), goal[:3], [])[0] or left() < 10 else ladders(room, at, goal)      # planned anew after each one: he may have been carried down
        if not todo: break
        n, end = todo[0]; over(room, tuple(end[:3]))
        if abs(where()[2] - end[1]) < 60: print('  ladder %d in %x: %s' % (n, room, ladder(end)), flush=True)
        else: print('  ladder %d in %x not reached, height %d instead of %d' % (n, room, where()[2], end[1]), flush=True)
def edge(room, n):                                   # exit n without a place of its own (3d door 2): over its marked piece of floor and straight on
    import nav
    c = {k: [[sum(p[j] for p in t[0]) / 3 for j in range(3)] for t in nav.floor(room) if t[2] & 0xff == k] for k in (n, n + 100)}
    spot = c[n] or c[n + 100]
    if not spot: return 'no such door here'
    a = [sum(v[j] for v in spot) / len(spot) for j in range(3)]; q = where(); over(room, a); d = math.hypot(a[0] - q[1], a[2] - q[3]) or 1
    for bend in (0, 35, -35, 70, -70):
        if left() < 6: break
        if bank[0] == 4: fight(240)
        w = where(); g = math.atan2(a[2] - q[3], a[0] - q[1]) + math.radians(bend); steer(w[1] + 500 * math.cos(g), w[3] + 500 * math.sin(g), 40, 3); time.sleep(1.5)
        if bank[0] == 3 and any(where()[1:4]) and look()[0] != room: return 'opened: over the edge'
    return 'no answer (edge)'
refused = set()                                         # (room, door) that did not open in this run: from then on another way, if there is one
def travel(goal):
    import doormap
    came = None; back = 0
    for _ in range(30):
        if left() < 10: return 'out of time in %x' % (came or 0)
        if settle(): came = None                         # attacked right behind the door, or on the way
        room, at = look(); t = time.time()
        while came is not None and room != came and time.time() - t < 4: time.sleep(.5); room, at = look()      # the change of rooms may still be going on
        if room == goal: return 'arrived'
        doormap.closed(os.path.join(RUN, 'look.rss')); doormap.NOW.update(refused); way = doormap.way(room, goal)      # leaving out what the story keeps shut
        if not way: time.sleep(1.5)                      # an ambush may only just be beginning: look again before giving up
        where()
        if bank[0] == 4: continue                        # attacked just now: this is the battle place, not a room
        if not way: return 'no way from %x' % room
        door = at.get(way[0][0]); due = way[0][1]; done = False; learn()      # done: past every corner of the way; the last straight piece may be long
        if came is not None and room != came:                                  # some doors have two rooms behind them, by the state of the story: plan again from there
            wrong = back = back + 1; print('  ' + 'in %x instead of %x' % (room, came), flush=True)
            if back > 3: return 'in %x instead of %x' % (room, came)
        if door and abs(where()[2] - door[1]) > 150:                          # another level: perhaps only a ladder leads there
            import nav
            if not nav.way(room, tuple(where()[1:4]), door[:3], [])[0]:
                rise(room, at, door)
        if door and (abs(where()[2] - door[1]) > 60 or math.hypot(where()[1] - door[0], where()[3] - door[2]) > 500):
            for _ in range(3):
                done = over(room, door[:3])
                if done or bank[0] != 3 or not any(where()[1:4]) or look()[0] != room: break
        if bank[0] != 3 or not any(where()[1:4]): continue      # attacked: fight, then plan again
        now = look()[0]
        if now != room:                                                  # through another door by accident: plan again from there
            back += 1; came = None; print('  strayed from %x into %x' % (room, now), flush=True)
            if back > 3: return 'keeps leaving %x' % room
            continue
        if door and abs(where()[2] - door[1]) > 150:
            time.sleep(1.5)                                              # an ambush may just be starting
            if bank[0] != 3 or not any(where()[1:4]): continue
            refused.add((room, way[0][0])); return 'not at the height of door %d in %x' % (way[0][0], room)
        far = math.hypot(where()[1] - door[0], where()[3] - door[2]) if door else 0
        if far > 500 and not done: return 'door %d in %x not reached, %d away' % (way[0][0], room, far)
        came = due; r = enter(way[0][0], door, room) if door else edge(room, way[0][0]); print('  room %x door %d -> %x: %s' % (room, way[0][0], way[0][1], r), flush=True)
        if 'opened' not in r:
            refused.add((room, way[0][0])); came = None
            if os.environ.get('GOON') and len(refused) < 12: continue
            return 'stopped in %x' % room
    return 'too far'
while time.time() - T0 < cap and not (os.path.exists(err) and '[state] loaded' in open(err, 'rb').read().decode('utf8', 'replace') and where()): time.sleep(.3)
time.sleep(1)
# ---- the steps, one after the other. k is the word, a what follows it. A new step belongs here and in the list at the top ----
for s in steps.split(','):
    k, *a = s.split(); note = ''
    if left() <= (8 if s.split()[0] == 'to' else 0): print('out of time before:', s); break
    if k == 'go': note = steer(float(a[0]), float(a[1]), float(a[2]) if len(a) > 2 else 25)
    elif k == 'face': face(float(a[0]), float(a[1]))
    elif k == 'chat': note = chat(int(a[0], 16))      # chat ID: go to that person and speak to them
    elif k == 'stick': write('0000 %s %s' % (a[0], a[1])); time.sleep(float(a[2])); write('0000 80 80')
    elif k == 'battle':                                  # through a scene until the battle starts (at most 60 s)
        t = time.time()
        while where() and bank[0] != 4 and time.time() - t < 60 and left() > 0: press('4000'); time.sleep(1.5)
    elif k == 'fight': fight(float(a[0]), int(a[1], 16) if len(a) > 1 else None)
    elif k == 'lead': note = lead(a[0], a[1], float(a[2]), len(a) > 3)             # lead XX YY SECONDS [stop]: stop = until a battle starts
    elif k == 'hunt': note = hunt(int(a[0], 16), float(a[1]), look()[0])      # hunt ID SECONDS
    elif k == 'follow': note = follow(int(a[0], 16), float(a[1]))      # follow ID SECONDS
    elif k == 'trek':
        t = time.time(); walked = 0; go = first = '0000 %s %s' % (a[0], a[1]); base = math.atan2(int(a[1], 16) - 128, int(a[0], 16) - 128); tries = hold = fights = clicks = 0; q = where(); still = time.time()
        while walked < float(a[2]) and left() > 0:
            w = where()
            if bank[0] == 4: fights += 1; fight(60); still = time.time(); continue
            if math.hypot(w[1] - q[1], w[3] - q[3]) > 60: q = w; still = time.time(); tries = 0
            if time.time() - still > 1.0:                    # blocked: the nearby directions in turn, each for a second and a half
                if tries == 8:                                                  # a scene, most likely: click through it until he can walk again
                    clicks += 1; tries = 0 if clicks % 12 == 0 else 8; press('4000', .1); time.sleep(1.0); write(first); time.sleep(.4); still = time.time() - .9
                    if clicks > 60: note = 'stopped'; break
                    continue
                ang = base + math.radians((45, -45, 80, -80, 120, -120, 160, -160)[tries]); tries += 1; go = stick(ang); still = time.time(); hold = time.time() + 1.5
            elif time.time() > hold: go = first
            write(go); time.sleep(.1); walked += .1
        write('0000 80 80'); note += ' %d fights' % fights
    elif k in ('climb', 'down'):
        up = 1 if k == 'climb' else -1                                   # climb S [H]: up a winding path, whichever way gains height, until height H
        t = time.time(); d = 0; q = where(); still = t; goal = up * float(a[1]) if len(a) > 1 else 1e9
        while time.time() - t < float(a[0]) and left() > 0 and up * where()[2] < goal:
            if bank[0] == 4: fight(240); still = 0; continue
            write(stick(d)); time.sleep(.15); w = where()
            if abs(w[2] - q[2]) > 200: q = w; still = time.time()                      # another area
            if up * (w[2] - q[2]) > 8: q = w; still = time.time()
            if time.time() - still < .7: continue
            best = (-1e9, d)
            for i in range(8):
                u = where(); write(stick(i * math.pi / 4)); time.sleep(.45); v = where()
                best = max(best, (up * (v[2] - u[2]) + .02 * math.hypot(v[1] - u[1], v[3] - u[3]), i * math.pi / 4))
                if up * (v[2] - u[2]) > 25 or bank[0] == 4: break
            d = best[1]; q = where(); still = time.time()
        write('0000 80 80'); note = 'height %d' % where()[2]
    elif k == 'door':                                    # door [X Z]: push into the wall beyond, Circle, a step to the side, again
        x, z = (float(a[0]), float(a[1])) if a else (where()[1], where()[3]); note = 'no door answered'
        for dx in (0, -35, 35, -70, 70, -110, 110):
            if left() < 6: break
            steer(x + dx, z, 15, 3); write('0000 80 00'); time.sleep(.6); q = where(); write('0000 80 80'); time.sleep(.15); press('2000'); time.sleep(1.6); w = where()
            if math.hypot(w[1] - q[1], w[3] - q[3]) > 25: time.sleep(3.5); note = 'opened from %d %d' % (q[1], q[3]); break
    elif k == 'push':                                    # push XX YY UU VV: lean on a door in direction XX YY, Circle, a short step UU VV, again (7 times)
        note = 'no door answered'
        for _ in range(7):
            if left() < 6: break
            write('0000 %s %s' % (a[0], a[1])); time.sleep(.45); q = where(); write('0000 80 80'); time.sleep(.12); press('2000'); time.sleep(1.4); w = where()
            if math.hypot(w[1] - q[1], w[3] - q[3]) > 60: time.sleep(3); note = 'opened from %d %d' % (q[1], q[3]); break
            write('0000 %s %s' % (a[2], a[3])); time.sleep(.13); write('0000 80 80'); time.sleep(.1)
    elif k == 'enter':                                   # enter N [once]: walk to door N of this room and open it; once = a scene is expected, press only once
        room, d = look(); at = d.get(int(a[0]))
        for _ in range(4):
            if not at or math.hypot(where()[1] - at[0], where()[3] - at[2]) < 500: break
            if over(room, at[:3]): break
            settle()
        note = enter(int(a[0]), at, None if 'once' in a else room, (0,) if 'once' in a else (0, 1, 30, -30, 60, -60))
    elif k == 'ladder':                                  # ladder N: the ladder at door place N of this room (target room 0): stand there, lean on it, Circle; waits until the height stays the same
        room, d = look(); at = d.get(int(a[0])); note = 'no such place'
        if at:
            if math.hypot(where()[1] - at[0], where()[3] - at[2]) > 120: over(room, at[:3])
            note = ladder(at)
    elif k == 'gust':                                    # gust X Z TX TZ: Wind Valley (11c): kick the winged pole behind the spot X Z, then stand there; the wind carries him to TX TZ (roughly)
        x, z, tx, tz = map(float, a); l = math.hypot(tx - x, tz - z); ux, uz = (tx - x) / l, (tz - z) / l; px, pz = x - 145 * ux, z - 145 * uz; note = 'no wind'
        for g in (110, -110, 80, -80, 145, -145, 180):
            if left() < 8: break
            c, n = math.cos(math.radians(g)), math.sin(math.radians(g)); steer(px + 100 * (ux * c - uz * n), pz + 100 * (ux * n + uz * c), 15, 4)
            w = where(); turn(math.atan2(pz - w[3], px - w[1])); press('4000'); time.sleep(.4); steer(x, z, 25, 3); time.sleep(1.5); w = where()
            if math.hypot(w[1] - x, w[3] - z) > 250: time.sleep(4.5); note = 'carried away, kicked from %d' % g; break
    elif k == 'rise': room, at = look(); goal = tuple(map(float, a)); rise(room, at, goal); over(room, goal)      # rise X HEIGHT Z: the same, over ladders if need be
    elif k == 'over': over(look()[0], tuple(map(float, a)))      # over X HEIGHT Z: along the walkable floor (nav.py) to a point of this room
    elif k == 'shroom':                                  # shroom X Z TOP TX TZ: mushroom lift (Sediche region, 123): kick the cap at X Z until it comes down, step on it, ride up to height TOP, walk off to TX TZ
        x, z, top, tx, tz = map(float, a); note = 'never got on it'
        for n in range(6):
            if left() < 10: break
            w = where(); h0 = w[2]
            if n: turn(math.atan2(z - w[3], x - w[1])); press('4000'); time.sleep(1.5)        # it may be down already: the first time without a kick
            for _ in range(8 if n else 2):
                steer(x, z, 30, 1.2); w = where()
                if math.hypot(w[1] - x, w[3] - z) < 45: break
            else: continue
            t = time.time(); note = 'did not rise'
            while time.time() - t < 14 and left() > 0:
                w = where()
                if abs(w[2] - top) < 8: break
                if abs(w[2] - h0) < 60 and time.time() - t > 5: press('4000'); time.sleep(1)      # lies still at the bottom: a kick sets it going
                time.sleep(.05)
            else: continue
            steer(tx, tz, 40, 3); w = where()
            if math.hypot(w[1] - tx, w[3] - tz) < 120 and abs(w[2] - top) < 90: note = 'up, try %d' % (n + 1); break
            note = 'did not get off'
    elif k == 'to': note = travel(int(a[0], 16))
    elif k == 'press': press(a[0]); time.sleep(.4)
    elif k == 'talk':
        calm = time.time()                                # nobody speaking for 6 s: stop, or the next Cross is a kick and a duel
        for _ in range(int(a[0])):
            where()
            if bank[0] == 4 and not (len(health) > 2 and health[2]): fight(240); calm = time.time(); continue      # the story leads into a fight
            if len(health) < 3 or health[2] or bank[0] != 3: calm = time.time()
            elif time.time() - calm > 6: note = 'over'; break
            else: time.sleep(1.3); continue
            if left() > 0: press('4000'); time.sleep(1.15)
    elif k == 'wait': time.sleep(min(float(a[0]), max(left(), 0)))
    elif k == 'save': open(req, 'w').write(a[0] + '.rss'); time.sleep(.8)
    elif k == 'room':
        q = where(); t = time.time()
        while time.time() - t < float(a[0]) and left() > 0 and math.hypot(where()[1] - q[1], where()[3] - q[3]) < 400: time.sleep(.1)
        time.sleep(1.2)
    w = where(); print('%-22s present %d at %.0f %.0f %.0f heading %.0f  %s' % ((s,) + w + (note,)), flush=True)
    if k == 'to' and note != 'arrived' and not os.environ.get('GOON'): break            # refused or lost: no use going on
if p.poll() is None and where(): open(req, 'w').write('last.rss'); time.sleep(1.5)      # always leave a state to go on from
if steps.split(',')[-1].strip() == 'stop' and p.poll() is None: subprocess.run(['taskkill', '/T', '/F', '/PID', str(p.pid)], stdout=subprocess.DEVNULL)      # last step 'stop': end this run's own engine now, not at the time limit
p.wait(); subprocess.run([sys.executable, 'sheet.py', tag, '25'], cwd=HERE, stdout=subprocess.DEVNULL)
