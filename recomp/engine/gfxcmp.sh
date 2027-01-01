# gfxcmp.sh TAG STATE [SECONDS] -- graphics thread: old way twice (control) and new way once from the same state, pictures compared, waiting time shown
t=$1; s=$2; n=${3:-14}
r() { env PS2X_GFXTHREAD=$2 timeout 60 python walk.py $s $t$1 "wait $n,room 1" $((n+8)) PS2X_SPEED=1 PS2X_TESTHP=1 PS2X_SOFTSHOT_EVERY=20 PS2X_GFXLOG=1 PS2X_AUDIODUMP=a.raw </dev/null > run/$t$1.txt 2>&1; }
r a 0 & r b 0 & wait; r n 1
python cmppics.py ${t}a ${t}b ${t}n
grep -ah "\[gfx\]" run/${t}n/*.err | tail -1
for k in a n; do echo "$k faults $(cat run/$t$k/*.err | grep -ciE 'no translation|unhandled|crash|exception')"; python wav.py run/$t$k/a.raw | tail -3 | cut -c1-110; done
