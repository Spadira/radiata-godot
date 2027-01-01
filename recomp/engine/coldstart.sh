#!/bin/bash
# Cold start, no saved state: bash coldstart.sh [TAG]  -- about a minute. Run it after every change to the engine: on 12-25 two faults
# (a jump into nowhere before the title, no opening video) had been hidden for a day because every test began from a state.
cd "$(dirname "$0")"; t=${1:-cold}
timeout 64 python drive.py 52 $t force PS2X_SOFTSHOT_EVERY=60 </dev/null > run/$t.txt 2>&1
tr -d '\0' < run/$t/$t.err > run/$t.log
bad=$(grep -acE 'missing-target|no translation' run/$t.log); film=$(grep -ac '\[fmv\] decode' run/$t.log); field=$(grep -c 'scene 0x62' run/$t.txt)
echo "cold start: faults $bad, field code reached $field, opening video pictures logged $film"
[ "$bad" = 0 ] && [ "$field" -ge 1 ] && [ "$film" -ge 1 ] && echo OK || echo "NOT OK"
