# vucheck.sh RUN...  -- checks the PS2X_VU1LOG recording (vu1.log) in each run folder against the translated VU1 programs
A=$(python - "$@" <<'P'
import glob,hashlib,sys
o={}
for f in glob.glob('run/*/vu1code_????????.bin'):
    o[f[-12:-4]]=f.replace('\\','/')
print(' '.join('%s=%s'%x for x in o.items()))
P
)
for t in "$@"; do echo "== $t"; vunative/obj/check.exe $A run/$t/vu1.log 2>&1 | tail -${LINES_MAX:-12} | cut -c1-170; done
