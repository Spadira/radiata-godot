"""Do the guides and the comments still use the names of docs/functions.txt?

    python tools/py/checknames.py

Looks for a name followed by an address that is another function's, for names
that no function has, for links in docs/ that lead nowhere, and for lists in
docs/ with rows of uneven length (a comma without quotation marks). Run it after
renaming a function. A name of sound or data can look like a function's
(FootBox_L1): add it to KNOWN.
"""
import csv
import glob
import os
import re
import subprocess

KNOWN = {'FootBox_L1', 'FootBox_R1', 'Serenitys_Cat'}

names, addresses = {}, {}
for line in open('docs/functions.txt', encoding='utf-8'):
    part = [x.strip() for x in line.split('|')]
    if len(part) > 3 and re.fullmatch('[0-9a-f]{8}', part[0]):
        names[part[1]] = part[0]
        addresses[part[0]] = part[1]

NAME_AND_ADDRESS = re.compile(r'\b([A-Z][A-Za-z0-9]*_[A-Za-z0-9_]+) \(?`?([0-9a-f]{6,8})\b')
NAME = re.compile(r'\b([A-Z][a-z][A-Za-z0-9]*_[A-Z][A-Za-z0-9]+)\b')
LINK = re.compile(r'\]\(([^)#\s]+)(?:#[^)]*)?\)')


def owner(address):
    """The function at an address; the battle and title programs are written with and without their 2."""
    a = address.zfill(8)
    return addresses.get(a) or addresses.get('20' + a[2:])


def wrong_pairs(text):
    for name, address in NAME_AND_ADDRESS.findall(text):
        real = owner(address)
        if real and real != name and names.get(name, '')[-6:] != address[-6:]:
            yield f'{name} {address}: that is {real}'


found = 0
for path in sorted(glob.glob('docs/*.md')):
    for number, line in enumerate(open(path, encoding='utf-8', errors='replace'), 1):
        said = list(wrong_pairs(line))
        said += [f'{n}: no function has this name' for n in NAME.findall(line) if n not in names and n not in KNOWN]
        said += [f'{l}: link leads nowhere' for l in LINK.findall(line)
                 if not l.startswith('http') and not os.path.exists(os.path.join('docs', l))]
        for s in said:
            found += 1
            print(f'{path}:{number}: {s}')

for path in sorted(glob.glob('docs/*.csv')):
    rows = list(csv.reader(open(path, encoding='utf-8', errors='replace')))
    for number, row in enumerate(rows, 1):
        if len(row) != len(rows[0]):
            found += 1
            print(f'{path}: row {number} has {len(row)} columns, not {len(rows[0])}')

sources = subprocess.run(['git', 'ls-files', 'src', 'include', 'equivalent'], capture_output=True, text=True).stdout.split()
for path in sources:
    for number, line in enumerate(open(path, encoding='utf-8', errors='replace'), 1):
        at = line.find('//') if '//' in line else line.find('/*')
        if at >= 0:
            for s in wrong_pairs(line[at:]):
                found += 1
                print(f'{path}:{number}: {s}')
print(found, 'found')
