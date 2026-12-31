"""blows_flights.py : every flight in the recordings run/*.fr -> run/blows_flights.json for blows_check.gd
One entry a flight: who, weight, drag, bounces, and a row for each record (two rounds): state, speed, place, hit (HP fell)."""
import pickle,struct,glob,os,json
S=struct.unpack_from; out=[]
for f in sorted(glob.glob('run/*.fr')):
    try: R=pickle.load(open(f,'rb'))
    except Exception: continue
    if not isinstance(R,list) or not R or not isinstance(R[0],dict) or not isinstance(R[0].get('who'),dict): continue
    for k in R[0]['who']:
        cur=None
        for i,r in enumerate(R):
            o=r['who'].get(k)
            if not o or len(o.get('throw',b''))<0x88: cur=None; continue
            T=o['throw']; st=T[0x84]; q=R[i-1]['who'].get(k) if i else None
            if st in (2,3,4,5) and q and len(q.get('throw',b''))>=0x88:
                if cur is None:
                    cur=dict(file=os.path.basename(f),who=k,first=i,weight=S('<f',T,0x7c)[0],drag=S('<f',T,0x80)[0],bounces=T[0x85]>>1&1,rows=[]); out.append(cur)
                cur['rows'].append([st,*S('<3f',T,0x50),*o['at'],int(o.get('hp',0)<q.get('hp',0)),T[0x85]])
            else:
                if cur is not None: cur['rows'].append([st,*S('<3f',T,0x50),*o['at'],0,T[0x85]])
                cur=None
json.dump(out,open('run/blows_flights.json','w'))
print(len(out),'flights',sum(len(e['rows']) for e in out),'records',[(e['file'],e['who'],e['first'],len(e['rows']),e['bounces']) for e in out])
