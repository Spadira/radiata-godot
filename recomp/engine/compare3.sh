#!/bin/bash
# The open picture questions, ready for PCSX2 (about 15 s each; only when the graphics card is free and nobody is at the PC): bash compare3.sh
cd "$(dirname "$0")"
for f in tunnel dragonhall ambush; do python gsplay.py run/$f.gs run/${f}_pcsx2.png | tail -1 | cut -c1-120; [ -f run/${f}_1.ppm ] || gssoft/gsreplay.exe run/$f.gs run/$f 4 > /dev/null; done
