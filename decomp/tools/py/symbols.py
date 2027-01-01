"""symbols.py FOLDER -- writes the names of docs/functions.txt and docs/globals.txt as symbol files for debuggers and disassemblers.
The big menu (from 3f5800 on) is in the field's files; when it is open during a fight, names from there on in the battle files are wrong.
For each program that can be loaded (title, field, battle) one pair of files, because their code shares addresses:
  PROGRAM.sym   "address name" a line (the plain no$ style, for emulators' debuggers)
  PROGRAM.txt   "name address f" a line, l instead of f for data (for Ghidra's script ImportSymbolsScript)
Files that are only pieces of other functions (docs/not-functions.md) are left out."""
import os, re, sys

IMAGES = {'title': '1', 'field': '0', 'battle': '2'}      # first digit of an address in functions.txt

def main(folder):
    root = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'docs')
    text = open(os.path.join(root, 'functions.txt'), encoding='utf-8').read()
    names = re.findall(r'(?m)^([0-9a-f]{8}) \| (\S+) \|', text)
    data = re.findall(r'(?m)^([0-9a-f]{8}) \| ([A-Z]\w*) \|', open(os.path.join(root, 'globals.txt'), encoding='utf-8').read())
    pieces = set()
    for line in open(os.path.join(root, 'not-functions.md'), encoding='utf-8'):
        if re.match(r'\s{6}[0-9a-f]{6}\b', line): pieces |= {'00' + a for a in line.split()}
    os.makedirs(folder, exist_ok=True)
    for image, digit in IMAGES.items():
        out = {}
        for address, name in names:
            low = int(address[1:], 16)
            shared = 0x381180 <= low                        # the area the programs take turns in
            if address in pieces or address[0] != (digit if shared else '0'): continue
            out[low] = name, 'f'
        for address, name in data:
            low = int(address[1:], 16)
            if address[0] == (digit if 0x381180 <= low else '0'): out.setdefault(low, (name, 'l'))
        with open(os.path.join(folder, image + '.sym'), 'w', newline='\n') as f: f.writelines('%08X %s\n' % (a, n[0]) for a, n in sorted(out.items()))
        with open(os.path.join(folder, image + '.txt'), 'w', newline='\n') as f: f.writelines('%s 0x%08x %s\n' % (n[0], a, n[1]) for a, n in sorted(out.items()))
        print('%s: %d names' % (image, len(out)))

if __name__ == '__main__':
    if len(sys.argv) != 2: sys.exit(__doc__)
    main(sys.argv[1])
