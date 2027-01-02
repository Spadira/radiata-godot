"""measure.py PLACE/making [ANOTHER/making ..] -- writes setup/order.json: for each step of SETUP.cmd which steps have to be finished before it, how long it took, how much memory one of its processes needs.
It is measured, not thought out: PLACE was made one step after the other (work.py make --serial --stay) with trace.py in the Python of the package, so what each step reads, writes, lists and asks for is known.
Two steps keep their order if one of them writes what the other one touches. Needed again when a step is new or reads something else; until then a new step waits for all before it. docs/setup.md"""
import collections, glob, json, os, sys
import batch
HERE = os.path.dirname(os.path.abspath(__file__))


def seen(making):
    """step -> kind -> paths, and how many processes each step had"""
    out, many = {}, collections.Counter()
    for f in glob.glob(making + '/trace/*.txt'):
        key = os.path.basename(f).rsplit('.', 2)[0].replace('~', ' ')
        many[key] += 1
        kinds = out.setdefault(key, collections.defaultdict(set))
        for row in open(f, encoding='utf8'):
            kinds[row[0]].add(row[2:].rstrip('\n'))
    return out, many


def before(keys, by):
    """step -> the steps that must come before it"""
    after, writers, touched = {k: set() for k in keys}, collections.defaultdict(list), collections.defaultdict(list)
    made = collections.defaultdict(dict)                                     # folder -> name in it -> the step that made it
    listed, below = collections.defaultdict(list), collections.defaultdict(set)      # folder -> who has listed it; folder -> who has written anywhere below it
    for k in keys:
        mine = by.get(k, {})
        for p in mine.get('R', set()) | mine.get('E', set()) | mine.get('W', set()):
            after[k] |= set(writers[p])
        for p in mine.get('E', set()):
            after[k] |= below[p]
        for p in mine.get('L', set()):
            after[k] |= set(made[p].values())
        for p in mine.get('W', set()):
            after[k] |= set(touched[p])
            parts = p.split('/')
            for i in range(1, len(parts)):
                folder, name = '/'.join(parts[:i]), parts[i]
                if name not in made[folder]:
                    made[folder][name] = k
                    after[k] |= set(listed[folder])
        for p in mine.get('W', set()):
            writers[p].append(k)
            for i in range(1, p.count('/') + 1):
                below['/'.join(p.split('/')[:i])].add(k)
        for p in mine.get('R', set()) | mine.get('E', set()):
            touched[p].append(k)
        for p in mine.get('L', set()):
            listed[p].append(k)
        after[k].discard(k)
    return after


def folders(k, keys, by):
    """folders of data/ step k writes into though a step before it was the first to do so: it may never make them itself, so they are made for it"""
    def into(n):
        return {os.path.dirname(p) for p in by.get(n, {}).get('W', set()) if p.startswith('data/')}
    first = set().union(*(into(n) for n in keys[:keys.index(k)]))
    return {f for f in into(k) & first if f.count('/') < 3 and not f.startswith(('data/rooms/', 'data/persons/'))} - {'data'}


def main():
    """reads every run that is named, keeps what any of them shows"""
    out = {}
    for making in sys.argv[1:]:
        done = json.load(open(making + '/state.json', encoding='utf8'))['done']
        place = {s.key: i for i, s in enumerate(batch.steps(open(os.path.dirname(HERE) + '/SETUP.cmd', encoding='utf8').read(), {'ROOMS': '', 'RADIATA_ISO_JAPAN': 'yes'}, making)[0])}
        keys = sorted((k for k in done if any(done[k])), key=lambda k: place.get(k, 0))      # as SETUP.cmd has them today, which may have moved one since
        by, many = seen(making)
        for k, need in before(keys, by).items():
            time, _, memory, workers = done[k]
            was = out.setdefault(k, {'after': set(), 'time': 0, 'memory': 0, 'pool': False, 'folders': set()})
            was['folders'] |= folders(k, keys, by)
            pool = many[k] > 1
            was.update(after=was['after'] | need, time=max(was['time'], time), memory=max(was['memory'], round(memory / (workers if pool else 1))), pool=was['pool'] or pool)
    for k in reversed(out):                                                  # what a step before it waits for already needs not be said again
        far, left = set(), list(out[k]['after'])
        for n in left:
            stack = list(out[n]['after'])
            while stack:
                m = stack.pop()
                if m not in far:
                    far.add(m)
                    stack += out[m]['after']
        out[k]['after'] = [n for n in out if n in out[k]['after'] and n not in far]
        out[k]['folders'] = sorted(out[k]['folders'])
    with open(HERE + '/order.json', 'w', encoding='utf8', newline='\n') as f:
        f.write('{\n' + ',\n'.join('%s: %s' % (json.dumps(k), json.dumps(v)) for k, v in out.items()) + '\n}\n')
    way = {}
    for k, v in out.items():
        way[k] = v['time'] + max((way[n] for n in v['after']), default=0)
    print('%d steps, %.0f min one after the other, %.0f min at best side by side' % (len(out), sum(v['time'] for v in out.values()) / 60, max(way.values()) / 60))
    for k in sorted(out, key=lambda k: -out[k]['time'])[:15]:
        print('%7.0f s %6d MB a process  %s' % (out[k]['time'], out[k]['memory'], k))


if __name__ == '__main__':
    main()
