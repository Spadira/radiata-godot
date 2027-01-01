# ffrate.sh STATE... -- fast-forward: ticks a second with PS2X_SPEED=16 at saved states, one after the other
for s in "$@"
do
timeout 22 python walk.py $s ffr "wait 11" 12 PS2X_SPEED=16 ${EXTRA:-X=1} </dev/null >/dev/null 2>&1 &
sleep 5; a=$(cut -d' ' -f1 run/ffr/pos.txt); t0=$(date +%s%N); sleep 5; b=$(cut -d' ' -f1 run/ffr/pos.txt); t1=$(date +%s%N); wait
echo "$s $(( (b-a)*1000000000/(t1-t0) )) ticks a second"
done
