"""What godot/port/sweep_check.gd found:  python tools/sweep_report.py RESULTS [docs/scenes.csv of radiata-decomp] [WORD: scenes whose line has it]
RESULTS is the file that check has written, one line of JSON for each script of a scene. Prints how the scripts ended, by the kind of the scene if the table is given, which commands and
conditions the port did not know or could not do, how often and where, and which scripts did not end. Writes no file."""
import collections
import csv
import json
import sys

rows = [json.loads(line) for line in open(sys.argv[1], encoding="utf8")]
kinds = {}
if len(sys.argv) > 2 and sys.argv[2].endswith(".csv"):
    for r in csv.DictReader(open(sys.argv[2], encoding="utf8")):
        kinds[f"{r['scene']}:{r['script']}"] = r["kind"] + ("" if r["used"] == "yes" else ", not used")
word = sys.argv[-1] if len(sys.argv) > 2 and not sys.argv[-1].endswith(".csv") else ""
if word:
    for r in rows:
        if word in json.dumps(r):
            print(json.dumps(r)[:700])
    sys.exit()
ends = collections.defaultdict(collections.Counter)
for r in rows:
    ends[kinds.get(r["scene"], "?")][r["end"]] += 1
for k, c in sorted(ends.items()):
    print(f"{k:28} {dict(c)}")
print("all", dict(collections.Counter(r["end"] for r in rows)))
for what in ("unknown", "lacks"):
    touched, times = collections.Counter(), collections.Counter()
    where = collections.defaultdict(list)
    for r in rows:
        for k, n in r[what].items():
            k = k if what == "unknown" or k.startswith(("passed", "32", "67")) or k.count(" ") > 6 else k
            touched[k] += 1
            times[k] += n
            where[k].append(r["scene"])
    print(f"\n{what}: {sum(times.values())} times, {sum(1 for r in rows if r[what])} scenes")
    for k, n in touched.most_common(70 if what == "lacks" else 40):
        print(f"  {n:4} scenes {times[k]:6}x  {k:44} {' '.join(where[k][:4])}")
print("\nnot over:")
for r in rows:
    if r["end"] in ("hangs", "long"):
        print(" ", r["scene"], kinds.get(r["scene"]), r["end"], r["rounds"], r["at"][:3])
