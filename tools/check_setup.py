"""check_setup.py -- looks whether everything SETUP.cmd needs is there, before anything is converted, and says in plain words what is missing.
Ends with 1 if it cannot go on: Python too old, numpy or Pillow, the disc image, Godot, room on the drive. What only leaves something out (ffmpeg: sound and films) is told, and it goes on."""
import os, shutil, sys

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SPACE = 12                                                                    # GB: the unpacked disc and data together, with some left over


def missing():
    """[what is wrong, and what to do about it]: without these nothing works"""
    out = []
    if sys.version_info < (3, 10):
        out.append('Python %d.%d is too old, 3.10 or newer is needed (python.org).' % sys.version_info[:2])
    for module, name in (('numpy', 'numpy'), ('PIL', 'Pillow')):
        try:
            __import__(module)
        except ImportError:
            out.append('%s for Python is missing:  %s -m pip install %s' % (name, os.path.basename(sys.executable), name.lower()))
    disc, iso = os.environ.get('RADIATA_DISC', ''), os.environ.get('RADIATA_ISO', '')
    if not disc:
        out.append('RADIATA_DISC is not set in local.cmd: the folder the disc is unpacked into.')
    elif os.path.isdir(disc + '/kods') and not os.path.exists(disc + '/places.json') and not os.path.isdir(disc + '/other'):
        out.append('%s was filled by an older unpack_disc.py and lacks what people and movements need: delete its folder kods, then start again.' % disc)
    if not os.path.isfile(iso):
        out.append('No disc image at RADIATA_ISO (%s): set it in local.cmd to the image of your own disc.' % (iso or 'not set'))
    else:
        with open(iso, 'rb') as f:
            if b'SLUS_212.62' not in f.read(4 << 20):
                out.append('RADIATA_ISO is not an image of Radiata Stories, American edition (SLUS-21262).')
    if not shutil.which(os.environ.get('GODOT', '')):
        out.append('No Godot at GODOT (%s): set it in local.cmd.' % (os.environ.get('GODOT') or 'not set'))
    free = shutil.disk_usage(HERE).free >> 30
    if free < SPACE and not os.path.isdir(HERE + '/data/rooms'):
        out.append('Only %d GB are free on the drive of this folder, about %d are needed.' % (free, SPACE))
    return out


def left_out():
    """[what will be missing in the end, and why]: it works without"""
    out = []
    if not shutil.which('ffmpeg') or not shutil.which('ffprobe'):
        out.append('ffmpeg and ffprobe are not in the PATH (ffmpeg.org): music, voices, noises and films are left out.')
    japan = os.environ.get('RADIATA_ISO_JAPAN', '')
    if japan:
        try:
            from export_voices_japan import wrong_disc                         # only now: it needs numpy, and the lack of that is told already
            if wrong_disc(japan):
                out.append('Japanese voices: ' + wrong_disc(japan))
        except ImportError:
            pass
        except OSError as e:
            out.append('Japanese voices: %s' % e)
    return out


if __name__ == '__main__':
    bad = missing()
    for line in bad:
        print('MISSING   ' + line)
    for line in left_out():
        print('left out  ' + line)
    if bad:
        print('Nothing was converted. Start SETUP.cmd again when this is mended.')
    sys.exit(bool(bad))
