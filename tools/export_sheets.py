"""export_sheets.py -- the paper of the menus in its right colours, into data/flat/: sheet_1f_2c_2.png and so on, one for each paper_*.png that export_screens.py made.
A sheet of paper brings 512 colours, 32 in a row: the left half holds palettes 0 to 15, the right half 16 to 31. export_screens.py reads every palette as if there were 16 in a row, which is
right for the sheets of a fight and of what is up everywhere, but not for these. The files made there stay as they are; the port takes sheet_* where there is one.
Also friend_1.png and so on, the large pictures of people in the book of friends: number of the person, 1003 the cover, 1004 the cover when all are friends.
Run it after export_screens.py, with the same RADIATA_DISC, RADIATA_ISO and RADIATA_DECOMP. A minute."""
import glob, os
import numpy as np
from PIL import Image
import export_screens as X


PEOPLE, WHERE = 192, 14                                    # file with the large pictures; piece of the lists that says at which sector each begins


# large pictures of the friends; how many
def people(D):
    lists, b = D.file(X.LISTS), D.file(PEOPLE)
    p, size = next((p, n) for i, _, p, n in X.game.pack(lists) if i == WHERE)
    at, count = X.S('<%dI' % (size // 4 - 2), lists, p + 8), 0
    for n in range(1, len(at)):
        if at[n] * 2048 < len(b):
            try:
                picture = X.R.picture(X.F.opened(b[at[n] * 2048:]), 0)
            except Exception:
                picture = None
            if picture is not None and picture.shape[1] >= 256:
                Image.fromarray(picture).save(X.DATA + '/flat/friend_%d.png' % n)
                count += 1
    return count


# a sheet with one of its 32 palettes, in colours
def sheet(b, kind, palette):
    (_, across, _, colours), (_, wide, high, raw) = X.R.uploads(b, 0)
    colours = np.frombuffer(colours, 'u1').reshape(-1, across, 4)
    half = colours[:, palette // 16 * 16 % across:][:, :16]
    if kind == X.WHOLE:
        i = np.arange(256)
        picks, dots = half.reshape(-1, 4)[i & 0xe7 | (i & 8) << 1 | (i & 16) >> 1], np.frombuffer(raw, 'u1').reshape(high, wide)
    else:
        row, side = palette % 16 // 2 * 2, palette % 2 * 8
        picks = np.concatenate([half[row, side:side + 8], half[row + 1, side:side + 8]])
        dots = np.frombuffer(raw, 'u1').reshape(high, wide)
        dots = dots & 15 if kind == 0x24 else dots >> 4
    out = picks[dots].copy()
    out[..., 3] = np.minimum(out[..., 3].astype(int) * 255 // 128, 255)
    return out


if __name__ == '__main__':
    import told
    told.no_options()
    D, sheets, count = X.game.Disc(os.environ['RADIATA_ISO']), {}, 0
    for f in sorted(glob.glob(X.DATA + '/flat/paper_*.png')):
        n, kind, palette = os.path.basename(f)[6:-4].split('_')
        b = sheets.setdefault(n, X.picture(D, int(n, 16)))
        if int(kind, 16) != X.FOUR and X.R.uploads(b, 0)[0][1] == 32:
            Image.fromarray(sheet(b, int(kind, 16), int(palette))).save(X.DATA + '/flat/sheet_%s_%s_%s.png' % (n, kind, palette))
            count += 1
    print(count, 'sheets,', people(D), 'large pictures')
