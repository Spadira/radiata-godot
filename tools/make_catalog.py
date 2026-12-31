"""make_catalog.py [new] -- a page with a picture, the number and the name of every figure and room: data/catalog/index.html
Makes only the pictures that are missing; `new` makes all of them again. Needs GODOT, RADIATA_DISC and RADIATA_ISO (local.cmd); a few minutes the first time."""
import html, json, os, re, subprocess, sys
import export_names
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA = HERE + '/data'


# so that 1083_10 comes behind 1083_9
def key(n):
    return [int(x, 16 if re.search('[a-f]', n) else 10) for x in n.split('_')]


# has Godot make the pictures that are missing, then writes the page
def main():
    known = export_names.names()
    people = sorted((n for n in os.listdir(DATA + '/persons') if os.path.exists('%s/persons/%s/person.gltf' % (DATA, n))), key=key)
    rooms = sorted((n for n in os.listdir(DATA + '/rooms') if os.path.exists('%s/rooms/%s/room.gltf' % (DATA, n))), key=lambda n: int(n, 16))
    out = DATA + '/catalog'
    os.makedirs(out, exist_ok=True)
    want = [w for w in ['persons/' + n for n in people] + ['rooms/' + n for n in rooms] if 'new' in sys.argv or not os.path.exists('%s/%s.jpg' % (out, w))]
    if want:
        open(out + '/wanted.txt', 'w', newline='\n').write('\n'.join(want))
        run = json.loads(os.environ['GODOT_RUN']) if 'GODOT_RUN' in os.environ else [os.environ.get('GODOT', 'godot')]        # GODOT_RUN: a program that starts Godot, as a JSON list
        subprocess.run(run + ['--path', HERE + '/godot', '--disable-vsync', '--', 'catalog=' + out, 'only=%s/wanted.txt' % out], cwd=os.environ.get('GODOT_FROM'))
    cards = []
    for what, all_ in (('persons', people), ('rooms', rooms)):
        for n in all_:
            first, _, more = n.partition('_')
            name = known.get(int(first), '') if what == 'persons' else ''
            about = json.load(open('%s/%s/%s/%s.json' % (DATA, what, n, what[:-1]), encoding='utf8'))
            inside = ' '.join(about['meshes'] if what == 'persons' else [x['name'] for x in about['live'].values()])
            cards.append('<figure class="%s" data-s="%s"><img loading="lazy" src="%s/%s.jpg" alt=""><figcaption><b>%s</b>%s<code>%s/%s</code></figcaption></figure>' % (
                what, html.escape(('%s %s %s' % (n, name, inside)).lower(), quote=True), what, n, html.escape(name or ('Room' if what == 'rooms' else 'Figure')), ' clothes %s' % more if more and name else '', what, n))
    open(out + '/index.html', 'w', encoding='utf8').write(PAGE.replace('CARDS', '\n'.join(cards)))
    lack = [w for w in ['persons/' + n for n in people] + ['rooms/' + n for n in rooms] if not os.path.exists('%s/%s.jpg' % (out, w))]
    if lack:
        print('%d pictures are missing: %s' % (len(lack), ', '.join(lack[:10])))
    print('%d figures, %d with a name, %d rooms: %s/index.html' % (len(people), sum(int(n.split('_')[0]) in known for n in people), len(rooms), out))
    return bool(lack)


PAGE = """<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Figures and rooms</title>
<style>
body{margin:0;background:#17181c;color:#e6e4de;font:15px/1.4 system-ui,sans-serif}
header{position:sticky;top:0;background:#202228;padding:12px 16px;display:flex;gap:12px;flex-wrap:wrap;align-items:center;z-index:1}
input{font:inherit;padding:8px 10px;width:min(26em,100%);border:1px solid #555b68;border-radius:6px;background:#111216;color:inherit}
label{display:flex;gap:5px;align-items:center}
main{display:flex;flex-wrap:wrap;gap:10px;padding:14px 16px}
figure{margin:0;background:#24262d;border-radius:8px;overflow:hidden;cursor:pointer;width:160px}
figure.rooms{width:256px}figure:hover{outline:2px solid #d9b35b}
img{display:block;width:100%;aspect-ratio:200/240;object-fit:cover;background:#33353d}.rooms img{aspect-ratio:16/9}
figcaption{padding:6px 9px 9px}code{display:block;color:#d9b35b}[hidden]{display:none!important}
</style>
<header><input id="q" type="search" placeholder="Name, number or a part: jack, 1178, duck" aria-label="Search" autofocus>
<label><input type="checkbox" id="persons" checked style="width:auto">Figures</label><label><input type="checkbox" id="rooms" checked style="width:auto">Rooms</label>
<label><input type="checkbox" id="first" checked style="width:auto">Only the first clothes</label><span id="n" role="status"></span></header>
<main>CARDS</main>
<script>
const all=[...document.querySelectorAll('figure')],$=i=>document.getElementById(i);
function show(){const q=$('q').value.toLowerCase().trim().split(/\\s+/).filter(Boolean);let n=0;
for(const f of all){const k=f.className,c=f.querySelector('code').textContent;const on=$(k).checked&&q.every(w=>f.dataset.s.includes(w))&&!(k=='persons'&&$('first').checked&&c.includes('_'));f.hidden=!on;n+=on}
$('n').textContent=n+' shown. Click one to copy its command.'}
document.querySelectorAll('input').forEach(i=>i.oninput=show);show();
document.querySelector('main').onclick=async e=>{const f=e.target.closest('figure');if(!f)return;const t='MODEL.cmd '+f.querySelector('code').textContent+' my-mod';
try{await navigator.clipboard.writeText(t);$('n').textContent='Copied: '+t}catch{$('n').textContent=t}};
</script></html>"""

if __name__ == '__main__':
    sys.exit(main())
