"""Build a folder mod from a UTF-8 catalogue or two matching extracted data trees."""
import argparse, json, re
from pathlib import Path
from collections import Counter

TABLES = ("names", "scripts/menu", "scripts/windows", "scripts/jobs", "scripts/lessons",
          "battle/attack_names", "battle/command_names", "battle/miracle_names",
          "battle/command_notes", "battle/rewards", "scripts/maps")
PATTERNS = ("scripts/scenes/*.json", "scripts/room_texts/*.json", "scripts/people/*.json",
            "scripts/rooms/*.json", "scripts/wild/*.json", "battle/things.json", "battle/scenes.json")


def load(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def strings(value, path=()):
    if isinstance(value, dict):
        for k, v in value.items():
            yield from strings(v, path + (k,))
    elif isinstance(value, list):
        for i, v in enumerate(value):
            yield from strings(v, path + (str(i),))
    elif isinstance(value, str) and value.strip():
        yield path, value


def rows(data):
    for key in TABLES + PATTERNS:
        for file in sorted(data.glob(key + ".json" if key in TABLES else key)):
            name = file.relative_to(data).as_posix()
            for path, source in strings(load(file)):
                if key in TABLES or path[-1] in ("name", "text", "description"):
                    yield name, path, source


def tokens(s):
    return Counter(re.findall(r"{[^{}]*}|[\ue000-\ue0ff]|%(?:[0-9.+-]*[dfs]|%)", s))


def build(data, catalogue):
    patches = {}
    count = 0
    for name, path, source in rows(data):
        row = catalogue.pop((name, path), None)
        if not row:
            continue
        old, new = row
        if old != source or not isinstance(new, str) or tokens(old) != tokens(new):
            raise ValueError(f"Source or placeholders differ at {name} {path}")
        if new == source:
            continue
        node = patches.setdefault(name, {})
        for k in path[:-1]:
            node = node.setdefault(k, {})
        node[path[-1]] = new
        count += 1
    if catalogue:
        raise ValueError(f"Unknown text at {next(iter(catalogue))}")
    if not count:
        raise ValueError("No changed translations")
    print(count, "translations")
    return {"patches": patches, "language_pack": True}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("mode", choices=["export", "build", "compare"])
    p.add_argument("data", type=Path)
    p.add_argument("output", type=Path)
    p.add_argument("source", type=Path, nargs="?")
    a = p.parse_args()
    if not (a.data / "scripts/windows.json").is_file():
        p.error("Expected a completed data folder")
    if a.mode == "export":
        result = [[n, path, s, ""] for n, path, s in rows(a.data)]
        print(len(result), "entries")
    else:
        if not a.source:
            p.error("Supply a catalogue or translated data folder")
        cat = {}
        if a.mode == "compare":
            other = {(n, path): s for n, path, s in rows(a.source)}
            for n, path, s in rows(a.data):
                new = other.pop((n, path), None)
                if new is None:
                    p.error(f"Missing translated entry {n} {path}")
                if s != new:
                    cat[n, path] = s, new
            if other:
                p.error("Translated data has extra entries")
        else:
            for n, path, s, new in load(a.source):
                if new == "":
                    continue
                k = n, tuple(path)
                if k in cat:
                    p.error(f"Duplicate entry {k}")
                cat[k] = s, new
        result = build(a.data, cat)
    a.output.parent.mkdir(parents=True, exist_ok=True)
    with a.output.open("x", encoding="utf-8") as f:
        json.dump(result, f, ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main()
