# go.sh TAG SECONDS STATE "steps" [NAME=VALUE ...] -- one scripted run from a saved state, once through the steps, then its picture sheet
T=$1; rm -f run/$T.png; S=$2; F=$3; H=$4; shift 4; timeout $((S+30)) python drive.py $S $T force once "hold=$H" PS2X_LOADSTATE=$F PS2X_SOFTSHOT_EVERY=${EVERY:-60} "$@" </dev/null >/dev/null 2>&1; python sheet.py $T 30 </dev/null >/dev/null
