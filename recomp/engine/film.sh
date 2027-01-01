#!/bin/bash
# The opening video from a cold start to the scene after it, several runs at once: bash film.sh TAG:GFXTHREAD ...
cd "$(dirname "$0")"
for t in "$@"; do (PS2X_GFXTHREAD=${t#*:} timeout 200 python drive.py 185 ${t%:*} force PS2X_SOFTSHOT_EVERY=120 PS2X_AUDIODUMP=a.raw PS2X_PACELOG=60 </dev/null > run/${t%:*}.txt 2>&1) & done; wait
for x in "$@"; do t=${x%:*}; tr -d '\0' <run/$t/$t.err > run/$t.log
echo "$x decode $(grep -ac '\[fmv\] decode' run/$t.log) bad $(grep -acE 'missing-target|no translation' run/$t.log) slow $(grep -ac '\[pace\]' run/$t.log)"; python wav.py run/$t/a.raw | tail -3 | cut -c1-220; done
python small.py films 20 $(for x in "$@"; do echo ${x%:*}; done)
