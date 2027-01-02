extends RefCounted
## Static references, in script word order. Never execute a script to build the map.
var nodes := {}

func _node(id: String, detail := "") -> void:
	nodes[id] = {"detail": detail, "links": []}

func _link(id: String, to: String, label: String) -> void:
	nodes[id].links.append([to, label])

func _scan(id: String, words: Array, file: String) -> void:
	var i := 3
	var loaded := -1
	while i < words.size():
		var w := int(words[i])
		var op := w & 255
		var n := w >> 8 & 255 if op < 240 else 0
		if i + n >= words.size():
			nodes[id].detail += " • truncated command at word %d" % i
			break
		if n and op == 6:
			file = str(int(words[i+1]) & 0x7fff)
			loaded = i + n + 1
			_link(id, "scene " + file, "load · word %d" % i)
		elif n and op == 4 and (w >> 16 & 15) == 1:
			var arg := int(words[i+1])
			var label := "wait for" if w & 0x800000 else "start"
			if arg >> 24:
				label += " if condition holds"
			if loaded >= 0 and loaded != i:
				label += " · inferred file"
			_link(id, "scene %s / %d" % [file, arg & 65535], "%s · word %d" % [label, i])
		i += 1 + n

func build(data: String) -> Dictionary:
	nodes.clear()
	for kind: String in ["rooms", "scenes"]:
		var prefix := data.path_join("scripts/" + kind).simplify_path() + "/"
		var files := Array(DirAccess.get_files_at(prefix))
		for path: String in Mods.content.layers:
			if path.begins_with(prefix) and not files.has(path.get_file()):
				files.append(path.get_file())
		files.sort()
		for name: String in files:
			if not name.ends_with(".json"):
				continue
			var rows: Variant = Mods.content.read(prefix + name)
			if not rows is Dictionary:
				continue
			var room := kind == "rooms"
			var file := name.get_basename()
			var id := ("room " if room else "scene ") + file
			_node(id, "scripts/" + kind + "/" + name)
			for part: String in rows:
				var words: Variant = rows[part] if room else rows[part].get("") if rows[part] is Dictionary else null
				if words is Array:
					var child := id + " / " + part
					_node(child, nodes[id].detail)
					_link(id, child, "contains")
					_scan(child, words, "?" if room else file)
	for key: String in Mods.content.dialogues:
		var row: Dictionary = Mods.content.dialogues[key]
		var id := "dialogue " + key
		_node(id, row.text)
		if row.get("next", ""):
			_link(id, "dialogue " + row.next, "next")
		if not Mods.content.sequence(key):
			nodes[id].detail += " • broken or cyclic sequence"
	for key: int in Mods.content.guests:
		var guest: Dictionary = Mods.content.guests[key]
		var id := "visitor %d · %s" % [key, guest.name]
		var room := "room " + ("%x" % guest.room.hex_to_int())
		_node(id, guest.text)
		if nodes.has(room):
			_link(room, id, "talk")
		var when := "after quest" if guest.has("quest") else "talk"
		if guest.get("scene", 0):
			_link(id, "scene %d / %d" % [guest.scene, guest.get("part", 1)], when)
		if guest.get("dialogue", ""):
			_link(id, "dialogue " + guest.dialogue, "fallback" if guest.get("scene", 0) else when)
	return nodes

func save(data: String, path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		return false
	var json := JSON.stringify(build(data), "", false).replace("<", "\\u003c")
	file.store_string(HTML.replace("@STAGES@", JSON.stringify(preload("res://story_order.gd").STAGES)).replace("@DATA@", json))
	file.flush()
	return file.get_error() == OK

const HTML := """<!doctype html><meta charset=utf-8><title>Scene map</title>
<style>
body{background:#101922;color:#eef4f3;font:16px system-ui;margin:4vw}h1,h2{font-weight:550}main{display:grid;grid-template-columns:minmax(200px,25%) 1fr;gap:3vw}input,button{font:inherit;padding:10px;border:1px solid #42576a;background:#1a2936;color:inherit;border-radius:6px;cursor:pointer;text-align:left;max-width:100%;overflow-wrap:anywhere}input{width:100%;box-sizing:border-box}button:hover,button.on{background:#245961}nav{overflow:auto;height:64vh}nav button{display:block;width:100%}small,p{color:#a8c0cf}section{min-width:0;overflow-wrap:anywhere}article{display:grid;grid-template-columns:1fr 1fr;gap:20px}article button{display:block;width:100%;margin:5px 0}b{color:#7ce1c6}em{color:#ffb391}aside{margin:12px 0}#trail{color:#7ce1c6}
details{padding:16px;border:1px solid #42576a;border-radius:10px;margin-bottom:22px}summary{cursor:pointer;color:#7ce1c6}textarea{width:100%;box-sizing:border-box;background:#101922;color:inherit;padding:10px;border:1px solid #42576a;border-radius:6px}#pages div{display:grid;grid-template-columns:2rem 1fr auto auto auto;align-items:center;gap:6px;margin:8px 0}#pages button{padding:6px}button:disabled{opacity:.65;cursor:default}#prefix{width:18em}#preview{display:block;margin:12px 0}
#routes{display:flex;gap:6px;margin:18px 0;flex-wrap:wrap}#routes button{flex:auto;text-align:center}#steps{display:flex;align-items:stretch;gap:8px;flex-wrap:wrap;margin:10px 0}#steps button{flex:1}#steps small{display:block}#chapter{color:#7ce1c6;font-weight:600}nav h4{color:#9ed5d0;margin:18px 0 6px}nav button.on{border-color:#7ce1c6}#timeline{padding:16px;background:#15232f;border-radius:10px;margin-top:16px}
</style>
<h1>Story timeline</h1><p>Follow the main quest from New Game. At the choice, select a route. Optional events and parallel scripts are available under All scripts.</p>
<details><summary>Build a dialogue sequence</summary>
<p>One page per step. Give the sequence a unique name. Copy the dialogues into content.json and set the visitor’s dialogue field to the first ID. Drafts live in this tab until you close or reload it.</p>
<label>Sequence name <input id=prefix value="my.story"></label>
<div id=pages></div><button id=add>+ Add page</button>
<b id=preview></b><textarea rows=8 id=result readonly aria-label="Generated JSON"></textarea>
<button id=copy>Copy JSON</button> <span id=status></span></details>
<div id=routes><button id=both>Shared story</button><button id=human>Human · Meet Larks</button><button id=nonhuman>Nonhuman · Follow Ridley</button></div>
<main><div><input id=q placeholder="Search name, ID or text" aria-label="Search"><aside><button id=all>All scripts</button> <button id=mods>Visitors & dialogue</button> <button id=issues>Issues</button></aside><nav></nav></div>
<section><button id=back>← Back</button> <span id=trail></span><div id=timeline><div id=chapter></div><div id=steps></div></div><h2></h2><p id=detail></p><b id=sequence></b><p>Script references below include conditional calls and parallel actions. “Contains” lists file contents. ? means the active scene is determined during play.</p><article><div><h3>Incoming</h3><div id=ins></div></div><div><h3>Outgoing</h3><div id=outs></div></div></article></section></main>
<script>
const data=@DATA@, ids=Object.keys(data), incoming=new Map(), stack=[], $=s=>document.querySelector(s);
for(const id of ids)for(const [to,l] of data[id].links){if(!incoming.has(to))incoming.set(to,[]);incoming.get(to).push([id,l])}
const draft=['',''];
function output(){
 const name=$('#prefix').value.trim(), dialogues={}, keys=draft.map((_,i)=>name+'.'+(i+1));
 const error=!name?'Enter a name':keys.some(k=>data['dialogue '+k])?'This name is already in use':draft.some(t=>!t.trim())?'Enter text for each page':'';
 $('#status').textContent=error;
 $('#preview').textContent=keys.join(' → ');
 draft.forEach((text,i)=>dialogues[keys[i]]={text,next:keys[i+1]});
 $('#result').value=error?'':JSON.stringify({dialogues},null,2);
 $('#copy').disabled=!!error;
}
function render(){
 const box=$('#pages');box.replaceChildren();
 draft.forEach((text,i)=>{
  const row=document.createElement('div'),area=document.createElement('textarea');
  area.value=text;area.setAttribute('aria-label','Page '+(i+1));
  area.oninput=()=>{draft[i]=area.value;output()};
  row.append(String(i+1),area);
  for(const [label,j] of [['↑',i-1],['↓',i+1],['Remove',null]]){
   const b=document.createElement('button');b.textContent=label;
   b.disabled=j===null?draft.length===1:j<0||j>=draft.length;
   b.onclick=()=>{if(j===null)draft.splice(i,1);else [draft[i],draft[j]]=[draft[j],draft[i]];render()};
   row.append(b);
  }
  box.append(row);
 });
 output();
}
$('#prefix').oninput=output;
$('#add').onclick=()=>{draft.push('');render();$('#pages').lastChild.querySelector('textarea').focus()};
$('#copy').onclick=async()=>{
 try{await navigator.clipboard.writeText($('#result').value);$('#status').textContent='Copied'}
 catch{$('#result').select();$('#status').textContent='Press Ctrl+C to copy'}
};
render();
const stages=@STAGES@;
const sceneId=code=>'scene '+code.replace('.', ' / ');
const routes={both:[],human:[],nonhuman:[]};
for(const [side,title,parts] of stages){
 for(const route of Object.keys(routes)){
  if(side!=='both'&&side!==route)continue;
  for(const group of parts.split(' ')){
   const codes=group.split('/');
   routes[route].push({side,title,codes,ids:codes.map(sceneId)});
  }
 }
}
let mode='story',route='both',current,index=0;
function go(side,n,choice=0,push=true){
 const step=routes[side][n];
 if(!step)return;
 show(step.ids[choice],push,side,n);
}
function timeline(){
 const path=routes[route],here=path[index],box=$('#steps');
 $('#timeline').hidden=!here;
 for(const side of Object.keys(routes))$('#'+side).className=mode==='story'&&side===route?'on':'';
 if(!here)return;
 $('#chapter').textContent=(here.side==='both'?'Shared':here.side==='human'?'Human':'Nonhuman')+' · Step '+(index+1)+' · '+here.title;
 box.replaceChildren();
 function link(label,side,n){
  const step=routes[side][n];
  if(!step)return;
  step.codes.forEach((code,i)=>{
   const b=document.createElement('button'),s=document.createElement('small');
   s.textContent=label+(i?' · alternative':'');
   b.append(s,code+' · '+step.title);
   b.onclick=()=>go(side,n,i);
   box.append(b);
  });
 }
 link('← Previous',route,index-1);
 if(index===routes.both.length-1){
  link('Meet Larks →','human',index+1);
  link('Follow Ridley →','nonhuman',index+1);
 }else link('Next →',route,index+1);
}
function storyList(nav,q){
 let last='',active;
 routes[route].forEach((step,n)=>{
  step.ids.forEach((id,i)=>{
   const code=step.codes[i];
   if(![step.title,id,code].join(' ').toLowerCase().includes(q))return;
   if(step.title!==last){
    const h=document.createElement('h4');h.textContent=step.title;nav.append(h);last=step.title;
   }
   const b=document.createElement('button');
   b.textContent=(i?'or ':String(n+1)+' · ')+code+(data[id]?'':' · missing');
   if(n===index&&current===id){b.className='on';active=b}
   b.onclick=()=>go(route,n,i);
   nav.append(b);
  });
 });
 if(active)active.scrollIntoView({block:'nearest'});
}
for(const side of Object.keys(routes))$('#'+side).onclick=()=>{
 $('#q').value='';
 go(side,side==='both'?0:routes.both.length);
};
function button(box,id,l){const b=document.createElement('button');if(l){const s=document.createElement('small');s.textContent=l;b.append(s,document.createElement('br'))}b.append(id);if(!data[id]){const e=document.createElement('em');e.textContent=id.startsWith('scene ?')?' · dynamic':' · missing';b.append(e);b.disabled=true}if(id===current)b.className='on';b.onclick=()=>show(id);box.append(b)}
function list(limit=150){const nav=$('nav'),pos=nav.scrollTop;nav.replaceChildren();let count=0;const q=$('#q').value.trim().toLowerCase();if(mode==='story'){storyList(nav,q);return}for(const id of ids){const d=data[id];if(mode==='mods'&&!/^(visitor|dialogue) /.test(id))continue;if(mode==='issues'&&!d.links.some(([t])=>!data[t]&&!t.startsWith('scene ?'))&&!/broken or cyclic|truncated command/.test(d.detail))continue;if((id+' '+d.detail).toLowerCase().includes(q)&&++count<=limit)button(nav,id)}
if(count>limit){const more=document.createElement('button');more.textContent='Load more · '+(count-limit)+' remaining';more.onclick=()=>list(limit+150);nav.append(more)}nav.scrollTop=pos}
function show(id,push=true,side=route,n=null,view=null){
 if(!id)return;
 if(push&&current)stack.push({id:current,route,index,mode,q:$('#q').value});
 route=side;
 if(n!==null){mode=view||'story';if(!view)$('#q').value=''}
 else{
  const path=routes[route];
  n=path.findIndex((s,i)=>i>index&&s.ids.includes(id));
  if(n<0)n=path.findIndex(s=>s.ids.includes(id));
 }
 current=id;index=n;
 $('#back').disabled=!stack.length;
 $('#trail').textContent=stack.slice(-3).map(s=>s.id).join(' → ');
 $('h2').textContent=id;
 const node=data[id]||{detail:'Missing from the active game data',links:[]};
 $('#detail').textContent=node.detail;
 timeline();
const seq=[],seen=new Set();let next=id;while(next&&next.startsWith('dialogue ')){seq.push(next.slice(9));if(seen.has(next)||!data[next])break;seen.add(next);next=data[next].links[0]?.[0]}$('#sequence').textContent=seq.join(' → ');
for(const [sel,links] of [['#ins',incoming.get(id)||[]],['#outs',node.links]]){const box=$(sel);box.replaceChildren();for(const [to,l] of links)button(box,to,l);if(!links.length)box.textContent='—'}list()}
$('#back').onclick=()=>{const s=stack.pop();if(s){$('#q').value=s.q;show(s.id,false,s.route,s.index,s.mode)}};
$('#q').oninput=()=>list();
for(const key of ['all','mods','issues'])$('#'+key).onclick=()=>{mode=key;$('#q').value='';timeline();list()};
go('both',0);
</script>"""
