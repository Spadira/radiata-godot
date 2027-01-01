"""make_button_signs.py -- our own small signs of buttons for an Xbox controller and for the keyboard, into godot/port/pictures/button_signs.png.
The game's pictures show L1, R1 and SELECT; a player with other buttons in hand sees these in their place (port/button_signs.gd). Nothing in them comes from the disc:
form, colours and strokes stand below as figures, chosen so that they lie on the paper like the game's own. Needs only Pillow. A second."""
import os
from PIL import Image, ImageDraw

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'godot', 'port', 'pictures', 'button_signs.png')
FINE = 16                                                  # drawn so many times larger, then made small
CELL = 32                                                  # dots of a sign each way
TAG = (57, 32)                                             # room of the word beside "Sort"
LINE = (96, 28)                                            # room of the word on the cover of the book of friends, written there by hand
PEN = (101, 69, 32)                                        # its brown
EDGE, PAPER, WORD = (148, 126, 63), (229, 218, 183), (242, 241, 219)      # rim, inside, the tag (it is inked by the piece that shows it)
INKS = ((64, 17, 13), (48, 40, 22))                        # rows: brown as in the pause menu, dark as in the windows of the field

# strokes of the letters: lines through points in a box 0..1 wide and 0..1 high, y downwards; slightly crooked, as written with a broad pen
LETTERS = {
    'L': [[(.12, .02), (.1, .95), (.95, .9)]],
    'R': [[(.12, .98), (.14, .06), (.7, .08), (.86, .28), (.7, .5), (.18, .54)], [(.42, .54), (.95, 1.02)]],
    'B': [[(.14, .95), (.12, .05), (.66, .06), (.8, .25), (.62, .46), (.18, .47)], [(.6, .47), (.92, .7), (.72, .94), (.14, .95)]],
    'C': [[(.92, .16), (.6, .03), (.2, .24), (.1, .55), (.26, .88), (.6, .98), (.95, .84)]],
    'T': [[(.0, .06), (1., .03)], [(.52, .05), (.48, .98)]],
    'a': [[(.12, .46), (.5, .36), (.82, .5), (.82, .98)], [(.82, .64), (.3, .64), (.1, .82), (.32, .98), (.8, .84)]],
    'b': [[(.14, .0), (.12, .96), (.6, .97), (.9, .7), (.62, .42), (.16, .5)]],
    'V': [[(.04, .03), (.48, .97), (.96, .02)]],
    'I': [[(.5, .02), (.5, .98)]],
    'E': [[(.95, .05), (.12, .04), (.12, .96), (.95, .94)], [(.14, .5), (.78, .48)]],
    'W': [[(.02, .03), (.26, .97), (.5, .3), (.76, .97), (.98, .02)]],
    'Y': [[(.04, .03), (.5, .52)], [(.96, .02), (.5, .52), (.47, .98)]],
    'X': [[(.06, .02), (.94, .98)], [(.94, .03), (.04, .97)]],
}
# the same for handwriting, small letters from the upper edge of the small ones on
SCRIPT = {
    'B': [[(.2, .0), (.1, 1.)], [(.02, .06), (.55, -.02), (.86, .16), (.68, .42), (.22, .47)], [(.6, .46), (.95, .66), (.78, .92), (.4, 1.02), (.04, .98)]],
    'E': [[(.95, .0), (.3, .03), (.12, .5), (.06, .98), (.85, .95)], [(.14, .5), (.7, .46)]],
    's': [[(.9, .12), (.5, .02), (.2, .24), (.72, .62), (.55, .95), (.05, .95)]],
    'c': [[(.9, .14), (.5, .04), (.12, .5), (.3, .96), (.88, .84)]],
    'a': [[(.86, .12), (.4, .06), (.08, .6), (.32, .98), (.8, .4), (.86, .06), (.8, .8), (1., .98)]],
    'p': [[(.24, .06), (.0, 1.6)], [(.2, .3), (.62, .02), (.92, .36), (.66, .86), (.14, .92)]],
    'e': [[(.1, .56), (.82, .4), (.7, .06), (.3, .16), (.08, .62), (.34, .98), (.9, .82)]],
}
ARROW = [[(.5, .98), (.5, .06)], [(.08, .48), (.5, .04), (.92, .48)]]      # the key with an arrow up


# strokes into the box (left, top, width, height), all in dots of the finished picture
def write(d, strokes, box, thick, ink, flip=False):
    x, y, w, h = box
    for line in strokes:
        at = [((x + a * w) * FINE, (y + (1 - b if flip else b) * h) * FINE) for a, b in line]
        d.line(at, fill=ink, width=round(thick * FINE), joint='curve')
        r = thick * FINE / 2
        for a, b in at:
            d.ellipse((a - r, b - r, a + r, b + r), fill=ink)


# a line without corners: each is cut off three times, the ends stay
def rounded(line):
    for _ in range(3 if len(line) > 2 else 0):
        cut = [line[0]]
        for (a, b), (c, e) in zip(line, line[1:]):
            cut += [(a * .75 + c * .25, b * .75 + e * .25), (a * .25 + c * .75, b * .25 + e * .75)]
        line = cut + [line[-1]]
    return line


# a clear picture whose clear dots already have the colour of its rim, so that nothing dark shows round it
def clear(size, colour):
    p = Image.new('RGBA', (size[0] * FINE, size[1] * FINE), colour + (0,))
    return p, ImageDraw.Draw(p)


# small again; colours are weighed with how much they cover
def small(p, size, colour):
    p = p.convert('RGBa').resize(size, Image.BOX).convert('RGBA')
    under = Image.new('RGBA', size, colour + (0,))
    solid = p.split()[3].point(lambda v: 255 if v else 0)
    under.paste(p, (0, 0), solid)
    return under


# the triangle that points left, or turned: "left", "right", "up", "down"
def triangle(way):
    p, d = clear((CELL, CELL), EDGE)
    turn = {'left': lambda x, y: (x, y), 'right': lambda x, y: (CELL - x, y), 'up': lambda x, y: (y, x), 'down': lambda x, y: (y, CELL - x)}[way]
    for points, colour in (([(.5, 16), (31, .8), (31, 31.2)], EDGE), ([(5, 16), (28.4, 4.6), (28.4, 27.4)], PAPER)):
        d.polygon([tuple(v * FINE for v in turn(*q)) for q in points], fill=colour + (255,))
    return p, d


# the button that skips a scene (port/skip.gd): triangle, Y and the key T, each 64 dots for a sign drawn 32 lines high
def skip_signs():
    out = os.path.join(os.path.dirname(OUT), 'skip_signs.png')
    cell, sheet = 2 * CELL, Image.new('RGBA', (3 * 2 * CELL, 2 * CELL), EDGE + (0,))
    ink = INKS[1] + (255,)
    for n in range(3):
        p, d = clear((cell, cell), EDGE)
        for r, colour in ((29, EDGE), (25.5, PAPER)):
            box = [v * FINE for v in (32 - r, 32 - r, 32 + r, 32 + r)]
            d.rounded_rectangle(box, 8 * FINE, fill=colour + (255,)) if n == 2 else d.ellipse(box, fill=colour + (255,))
        if n == 0:
            write(d, [[(.5, .0), (1., .9), (.0, .9), (.5, .0)]], (18, 17, 28, 28), 4, ink)
        else:
            write(d, LETTERS['YT'[n - 1]], (21, 19, 22, 26), 5, ink)
        sheet.paste(small(p, (cell, cell), EDGE), (n * cell, 0))
    open(out + '.import', 'w', newline='\n').write('[remap]\n\nimporter="keep"\n')
    sheet.save(out)


# where the letters of a word stand: [letter, width]; h = height, middle = where the middle of the word lies
def word(d, letters, middle, y, h, thick, gap, ink):
    x = middle - (sum(w for _, w in letters) + gap * (len(letters) - 1)) / 2
    for letter, w in letters:
        write(d, LETTERS[letter], (x, y, w, h), thick, ink)
        x += w + gap


def main():
    sheet = Image.new('RGBA', (6 * CELL, 4 * CELL), EDGE + (0,))
    for row, ink in enumerate(INKS):
        ink += (255,)
        for n, (way, letters, middle, y, h, thick, gap) in enumerate([
                ('left', [('L', 5.2), ('B', 5.8)], 19.6, 10.4, 11.2, 2.5, 3.0), ('right', [('R', 6.0), ('B', 5.6)], 12.2, 10.4, 11.2, 2.5, 3.0),
                ('left', [('C', 7.6)], 19.4, 10.2, 11.6, 2.7, 0), ('right', [('T', 5.4), ('a', 3.9), ('b', 3.9)], 11.6, 10.6, 10.4, 2.0, 2.0)]):
            p, d = triangle(way)
            word(d, letters, middle, y, h, thick, gap, ink)
            sheet.paste(small(p, (CELL, CELL), EDGE), (n * CELL, row * CELL))
        for n, way in enumerate(['up', 'down']):
            p, d = triangle(way)
            write(d, ARROW, (11.6, 14.2 if way == 'up' else 6.6, 8.8, 11.2), 2.4, ink, way == 'down')
            sheet.paste(small(p, (CELL, CELL), EDGE), ((4 + n) * CELL, row * CELL))
    for n, (letters, wide, thick) in enumerate([([('V', 6.0), ('I', 1.2), ('E', 4.6), ('W', 9.0)], 45, 2.0), ([('X', 6.4)], 18, 2.3)]):
        p, d = clear(TAG, WORD)                            # letters are holes, as in the word of the game
        d.rounded_rectangle([v * FINE for v in (3, 7, 3 + wide, 25)], 2.2 * FINE, fill=WORD + (255,))
        word(d, letters, 3 + wide / 2, 10.9, 10.4, thick, 3.4, WORD + (0,))
        sheet.paste(small(p, TAG, WORD), (n * TAG[0], 2 * CELL))
    for n, letters in enumerate([[('B', 17, 24, 1.9)], [('E', 13, 20, 1.7)] + [(c, w, 11, 1.5) for c, w in zip('scape', (8, 8, 9.5, 9.5, 8.5))]]):
        p, d = clear(LINE, PEN)                            # each word begins where the ring of the game's stands and climbs like it
        x = (5.5, 17)[n]
        for letter, w, h, thick in letters:
            foot = 25.2 - x * .075
            strokes = [[(a + .1 * (1 - b), b) for a, b in (line if letter == 'E' else rounded(line))] for line in SCRIPT[letter]]
            write(d, strokes, (x, foot - h, w, h), thick, PEN + (255,))
            x += w + 3.2
        sheet.paste(small(p, LINE, PEN), (n * LINE[0], 3 * CELL))
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    open(OUT + '.import', 'w', newline='\n').write('[remap]\n\nimporter="keep"\n')      # Godot takes the picture as a file, makes no copy, and packs it as it is
    sheet.save(OUT)
    print('signs of buttons:', sheet.size)
    skip_signs()


if __name__ == '__main__':
    main()
