"""spells.py STATE.rss -- makes ps2xRuntime/src/lib/player_spells.inc from the spell list (radiata-decomp/docs/mage_spells.csv) and the attack library in a saved state of a battle."""
import csv,struct,sys,os
from attacks import library
L=library(open(sys.argv[1],'rb').read(0x1c+0x2000000)[0x1c:]); o=['// made by spells.py STATE.rss: mage, level, spell, rank, element, power in % (healing: share of health), heals, what it does, donor, motion, kind, for whom, hits, effect\n']
def move(who,motion):
    d=L[who]; p=0x40
    for _ in range(struct.unpack_from('<H',d,8)[0]):
        n=d[p+4]; t=p+0xc+((n*(n+1)+3)&~3); end=p+struct.unpack_from('<H',d,p+10)[0]
        while t<end:
            i,cnt,_,_,kind,form=struct.unpack_from('<HBBHBB',d,t)
            if i==motion:
                e=[struct.unpack_from('<I',d,t+16+60*q+0x1c+8*r)[0] for q in range(cnt) for r in range(4)]; e=next((x for x in e if x==0x17),next((x for x in e if x not in(0,0xffffffff)),0))
                return kind,form,cnt,e
            t+=16+60*cnt
        p=end
    raise SystemExit('no motion %d for %x'%(motion,who))
here=os.path.dirname(os.path.abspath(__file__)); n=0
for r in csv.DictReader(open(os.path.join(here,'..','..','decomp','docs','mage_spells.csv'),encoding='utf-8')):
    donor,motion=r['disc_source_person:motion'].split(':'); donor=int(donor,16); motion=int(motion); p=r['power_or_heal'].rstrip('*'); heal=p.endswith('%')
    what=r['behaviour']+(', '+r['effect'] if r['effect'] and r['effect'].lower() not in r['behaviour'].lower() else ''); kind,form,cnt,e=move(donor,motion)
    o.append('{0x%s, %s, "%s", %s, "%s", %d, %s, "%s", 0x%x, %d, %d, %d, %d, 0x%x},\n'%(r['person_hex'].lower(),r['learn_level'],r['spell'],r['rank'],r['element'],round(float(p.rstrip('%'))*(1 if heal else 100)),str(heal).lower(),what,donor,motion,kind,form,cnt,e)); n+=1
open(os.path.join(here,'ps2xRuntime','src','lib','player_spells.inc'),'w',newline='\n').write(''.join(o)); print(n,'spells')
