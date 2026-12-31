"""item_list.py -- data/items.txt and data/shops.txt: all things with prices, and what every shop sells, in the form in which mods change them (docs/modding.md, "Things and shops").
item_list.py WORDS only shows the things with these words and who sells them.
Needs RADIATA_ISO and radiata-decomp (RADIATA_DECOMP), whose shops.py reads prices and stocks from the disc."""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.environ.get('RADIATA_DECOMP', os.path.join(HERE, '..', '..', 'radiata-decomp')) + '/tools/py'); import disc, shops
S = shops.Shops(disc.Disc(os.environ['RADIATA_ISO'])); G = S.stages(); K = S.keepers(); words = ' '.join(sys.argv[1:]).lower()
goods = lambda p, step: shops.goods(G[step][1].get(p, {}))
if words:
    for i, name in enumerate(S.name):
        if i and name and words in name.lower(): print('[%d %s]  price = %d  sell = %d   sold by: %s' % (i, name, S.items[i]['buy'], S.items[i]['sell'], ', '.join('%d %s' % (p, S.who[p]) for p in K if any(i in goods(p, s) for s in range(2))) or 'nobody'))
    sys.exit()
out = os.path.join(HERE, '..', 'data'); os.makedirs(out, exist_ok=True)
with open(os.path.join(out, 'items.txt'), 'w', encoding='utf-8') as f:
    f.write('# All things of the game. Copy the ones you want to change into mods/<your mod>/items.txt.\n')
    for i, name in enumerate(S.name):
        if i and name and i < len(S.items): f.write('\n[%d %s]\nprice = %d\nsell = %d\n' % (i, name, S.items[i]['buy'], S.items[i]['sell']))
with open(os.path.join(out, 'shops.txt'), 'w', encoding='utf-8') as f:
    f.write('# What the shops sell, at the start of the game and later. For mods/<your mod>/shops.txt.\n')
    for p in K:
        old = None; f.write('\n[%d %s]\n' % (p, S.who[p]))
        for step, when in enumerate(('at the start', 'after the choice of a side')):
            g = goods(p, step)
            if g != old: f.write('# %s\n%sonly = %s\n' % (when, '# ' if step else '', ', '.join('%d %s' % (i, S.name[i]) for i in g) or 'none'))
            old = g
print('data/items.txt, data/shops.txt')
