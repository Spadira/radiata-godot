// Run with node tests/story_timeline_check.js <path to the generated scene-map.html>
const fs = require('node:fs');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const html = fs.readFileSync(process.argv[2], 'utf8');
const elements = {};
class Element {
  constructor() { this.value = ''; this.children = []; }
  append(...nodes) { this.children.push(...nodes); }
  replaceChildren() { this.children = []; }
  setAttribute() {}
  scrollIntoView() {}
}
const document = {
  querySelector: key => elements[key] ??= new Element(),
  createElement: () => new Element()
};
const context = vm.createContext({ document });
vm.runInContext(html.split('<script>')[1].split('</script>')[0], context);
const read = expr => vm.runInContext(expr, context);
const click = key => elements[key].onclick();
const next = () => elements['#steps'].children.at(-1).onclick();
assert.equal(read('current'), 'scene 500 / 1');
next();
assert.equal(read('current'), 'scene 500 / 13');
for (let i=0; i<5; i++) next();
assert.equal(read('current'), 'scene 500 / 1');
next();
assert.equal(read('current'), 'scene 500 / 2');
click('#back');
assert.equal(read('index'), 6);
for (const side of ['both','human','nonhuman']) {
  const path = JSON.parse(read('JSON.stringify(routes.'+side+')'));
  for (const {ids} of path) for (const id of ids) assert.ok(read('data['+JSON.stringify(id)+']'),id);
  console.log(side, path.length, 'steps');
  if (side !== 'both') assert.deepEqual(path.at(-1).codes, ['808.1']);
}
read("go('both',routes.both.length-1)");
assert.equal(read('current'), 'scene 516 / 4');
elements['#steps'].children[1].onclick();
assert.equal(read('current'), 'scene 650 / 1');
click('#back');
next();
assert.equal(read('current'), 'scene 750 / 1');
elements['#q'].value = '760.3';
elements['#q'].oninput();
elements.nav.children.at(-1).onclick();
for (const part of [10,11,4,5,6,7]) {
  next();
  assert.equal(read('current'), 'scene 760 / '+part);
}
next();
assert.equal(read('current'), 'scene 808 / 1');
click('#all');
assert.ok(elements.nav.children.length);
console.log('STORY TIMELINE PASS');
