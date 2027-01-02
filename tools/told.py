"""What the exporters share: how many workers they take, that they stop at an option they do not know, and one line about what of the disc they pass over.
An exporter that knows only some of the original's numbers must not drop the rest in silence: note() counts what it leaves out, tell() says it at the end. What each number means and
what is missing stands in docs/coverage.md."""
import collections, os, sys

WORKERS = int(os.environ.get("RADIATA_WORKERS") or 4)                   # processes at once, so that the machine stays free for other work
# kinds of tracks in a movement that some exporter takes (Motion_SetValues 002203f0; which one: docs/coverage.md). Whoever adds a kind to an exporter adds it here
TRACKS = {*range(0, 16), *range(22, 27), *range(28, 46), 47, *range(48, 56), *range(62, 80), 82, 86, 88, *range(91, 189), *range(249, 261), 265, 267, 309, *range(324, 332), 336}
LEFT = collections.Counter()                                            # (what, number) -> how often it was passed over


def no_options(*known):
    """stops when the exporter was called with an option it does not know: it would pass over it, --out too, and write into the real data"""
    odd = [x for x in sys.argv[1:] if x not in known]
    if odd:
        sys.exit('%s does not know %s; nothing written. It takes %s and writes into data/' % (sys.argv[0], ' '.join(odd), ' '.join(known) or 'no options'))


def note(what, number, many=1):
    """counts something the exporter passes over. what: a word for the kind of thing, number: its number in the original, as the documents write it (a text where that is hexadecimal)"""
    LEFT[what, number] += many


class Counted:
    """a job for another process that brings back, with its answer, what was passed over there"""
    # job: the function each process carries out
    def __init__(self, job):
        self.job = job

    # one piece of work: (answer, what was passed over)
    def __call__(self, one):
        LEFT.clear()
        return self.job(one), dict(LEFT)


def spread(pool, job, all_, chunksize=1):
    """pool.map(job, all_) as a generator, but what the other processes passed over is counted here"""
    for answer, left in pool.map(Counted(job), all_, chunksize=chunksize):
        LEFT.update(left)
        yield answer


def tell():
    """one line for each kind of thing that was passed over: its numbers and how often each"""
    kinds = {}
    for (what, number), many in LEFT.items():
        kinds.setdefault(what, []).append((number, many))
    for what, rows in sorted(kinds.items()):
        print('passed over, %s: %s (docs/coverage.md)' % (what, ', '.join('%s x %d' % x for x in sorted(rows))))
