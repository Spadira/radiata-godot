"""Unpacks the game's music into WAV files.

    python tools/game_files/music.py ISO                       all pieces: number, file, length, where they loop
    python tools/game_files/music.py ISO 9 piece.wav           piece 9, once through
    python tools/game_files/music.py ISO 9 piece.wav 1         and once more from the start of the loop
    python tools/game_files/music.py ISO 9 piece.wav 0 200     only the first 200 frames (a frame is 1024 samples, 48000 a second)

Piece N is file N + 41 of the disc. The sections named here are those of docs/music-format.md of
radiata-decomp (the folder decomp). Needs numpy, and RADIATA_ISO for two tables of the start program. The game's own files are not part of this project: give your own disc.
"""
import math
import struct
import sys
import wave

import numpy as np

import disc
import rs
import sounds

BLOCK = 0x4e000                     # the file is cut into pieces of this size; no frame crosses their borders
MASK = 0xffffffff
FIRST_FILE = 41


class Frequencies:
    """How often each of the 256 symbols comes; one table for the whole file (section 2)."""

    def __init__(self, data, at):
        self.each = []
        for _ in range(256):
            value = data[at]
            at += 1
            if value >= 0x80:
                value = value & 0x7f | data[at] << 7
                at += 1
            self.each.append(value)
        self.end = at
        self.below = [0]
        for value in self.each:
            self.below.append(self.below[-1] + value)
        self.symbol_at = [s for s, value in enumerate(self.each) for _ in range(value)]


class Bits:
    """The range decoder (section 3)."""

    def __init__(self, data, at):
        self.data, self.at = data, at + 4
        self.code, self.low, self.range = int.from_bytes(data[at:at + 4], 'big'), 0, MASK

    def numbers(self, table, many):
        """The next numbers of the file. All in one loop, because there are forty million of them."""
        data, at, code, low, width = self.data, self.at, self.code, self.low, self.range
        symbol_at, below, each, out = table.symbol_at, table.below, table.each, []
        for _ in range(many):
            width >>= 14
            s = symbol_at[(code - low & MASK) // width]
            low = low + below[s] * width & MASK
            width = width * each[s] & MASK
            more = 8 if s == 254 else 13 if s == 255 else 0             # such a symbol is followed by plain bits
            while True:
                while (low ^ (low + width & MASK)) < 0x1000000:
                    code, low, width = (code << 8 | data[at]) & MASK, low << 8 & MASK, width << 8 & MASK
                    at += 1
                while width < 0x10000:
                    code, low, width = (code << 8 | data[at]) & MASK, low << 8 & MASK, (-low & 0xffff) << 8
                    at += 1
                if not more:
                    break
                width >>= more
                value = (code - low & MASK) // width
                low = low + value * width & MASK
                s, more = value + 254 if more == 8 else value, 0
            out.append(-(s + 1 >> 1) if s & 1 else s >> 1)
        self.at, self.code, self.low, self.range = at, code, low, width
        return out


# Section 6b: the rotations at the borders of the bands. -.7 and -.2 are the game's own numbers.
C = np.array([-.6, -.57, -.535, -.43, -.33, -.26, -.185, -.14, -.095, -.7, -.041, -.2, -.0142, -.007, -.0037, 0])
CS, CA = 1 / np.sqrt(1 + C * C), C / np.sqrt(1 + C * C)
SIXTEEN = np.arange(16)
# Section 6c: the cosine transform of one band.
COSINES = np.cos((2 * np.arange(32)[:, None] + 1) * np.arange(32) * math.pi / 64)
COSINES[:, 0] = math.sqrt(.5)
# Section 6d: the filter bank of MPEG-1 audio.
MATRIX = np.cos((16 + np.arange(64))[:, None] * (2 * np.arange(32) + 1) * math.pi / 64)
POWERS = 2 * (np.arange(513) / 512) ** (4 / 3)


def window():
    return np.concatenate([np.frombuffer(rs.read(a, 1024), '<f4') for a in (0x14b3f8, 0x14b800)]).astype('f8')


def spectrum(scales, numbers):
    """Sections 6a and 6b for many frames: scales [frame][28], numbers [frame][27][32] -> [frame][32 bands][32 values]"""
    out = np.zeros((len(scales), 1024))
    bases = np.array([511 / 512 if s == 0 else 2 ** (-s / 4) for s in scales[:, 0].tolist()])
    sizes = np.array([2.0 ** -s if s else 0 for s in scales[:, 1:].ravel().tolist()]).reshape(len(scales), 27, 1)
    size = np.abs(numbers) * bases[:, None, None] * sizes * 512
    place = np.minimum(size.astype(int), 511)
    value = POWERS[place] + (size - place) * (POWERS[place + 1] - POWERS[place])         # the game's table with straight lines
    out[:, :27 * 32] = (np.sign(numbers) * value).reshape(len(scales), -1)
    for border in range(32, 28 * 32, 32):
        upper, lower = out[:, border - 1 - SIXTEEN], out[:, border + SIXTEEN]
        out[:, border - 1 - SIXTEEN], out[:, border + SIXTEEN] = upper * CS - lower * CA, lower * CS + upper * CA
    return out.reshape(-1, 32, 32)


class Channel:
    def __init__(self):
        self.scales = [0] * 28                                  # of the frame before
        self.memory = np.zeros((15, 64))                        # of the filter, the oldest first; it is kept from frame to frame

    def read(self, bits, table, differences):
        """the numbers of one frame: (scales, [27][32])"""
        scales = bits.numbers(table, 28)
        if differences:
            scales = [(a + b + 0x8000 & 0xffff) - 0x8000 for a, b in zip(scales, self.scales)]
        self.scales = scales
        numbers, heard = np.zeros((27, 32), int), [band for band in range(27) if scales[1 + band]]
        numbers[heard] = np.array(bits.numbers(table, 32 * len(heard)), int).reshape(-1, 32)
        return scales, numbers

    def samples(self, frames, gain, shape):
        """Sections 6c and 6d for frames that follow each other: what read() gave -> their samples one after the other"""
        parts = COSINES @ spectrum(np.array([s for s, _ in frames]), np.array([n for _, n in frames])).transpose(0, 2, 1) / 4       # [frame][time][band]
        mixed = np.concatenate([self.memory, parts.reshape(-1, 32) @ MATRIX.T])          # [time][64], from 15 times earlier on
        self.memory, many = mixed[-15:], len(mixed) - 15
        out = np.zeros((many, 32))
        for k in range(16):                                     # in turn the first quarter of a step and the last of the one before
            row = mixed[15 - k:15 - k + many]
            out += (row[:, 32:] if k & 1 else row[:, :32]) * shape[32 * k:32 * k + 32]
        out *= gain
        return np.clip(np.trunc(out + np.where(out < 0, -.5, .5)), -32768, 32767).astype(int).reshape(-1)


class Piece:
    def __init__(self, data):
        self.data, self.head = data, sounds.Music(data)
        self.table = Frequencies(data, self.head.table)
        self.channels, self.shape = (Channel(), Channel()), window()
        self.places, at = [], self.table.end
        while len(self.places) < self.head.frames:
            if data[at:at + 4] == b'\xff' * 4:                  # goes on in the next block
                at = (at // BLOCK + 1) * BLOCK
                continue
            self.places.append(at)
            at += (struct.unpack_from('<H', data, at + 2)[0] & 0x7fff) + 8

    def read(self, n):
        """what is in frame n, for both channels. Frames have to be asked for in order, or from one with whole scale numbers."""
        at = self.places[n]
        length, = struct.unpack_from('<H', self.data, at + 2)
        bits = Bits(self.data, at + 8)
        out = [channel.read(bits, self.table, length >> 15) for channel in self.channels]
        assert bits.at == at + (length & 0x7fff) + 8, 'frame %d was not read to its end' % n
        return out

    def frames(self, which, gain=32767):
        """samples for left and right of the frames in `which`, 1024 for each; a hundred at once, which is much faster than one by one"""
        out, which = [], list(which)
        for i in range(0, len(which), 100):
            some = [self.read(n) for n in which[i:i + 100]]
            left, right = (channel.samples([x[side] for x in some], gain, self.shape) for side, channel in enumerate(self.channels))
            if self.head.joint:
                left, right = np.clip(left + right, -32768, 32767), np.clip(left - right, -32768, 32767)
            out.append(np.stack([left, right], 1))
        return np.concatenate(out)

    def play(self, again=0, frames=None):
        """All samples; `again` = how many times more from the start of the loop, with the filter's memory kept."""
        last_frame, last_sample = self.head.frames - 1, struct.unpack_from('<H', self.data, 0xe)[0]
        loop_frame, loop_sample = struct.unpack_from('<2H', self.data, 8)
        if frames:
            return self.frames(range(min(frames, len(self.places))))
        short = 1023 - last_sample                                                       # of the last frame this much is not heard
        out = [self.frames(range(last_frame + 1))]
        out[-1] = out[-1][:len(out[-1]) - short]
        for _ in range(again if self.head.loop() else 0):
            turn = self.frames(range(loop_frame - 1, last_frame + 1))                     # the head counts frames from 1
            out.append(turn[loop_sample:len(turn) - short])
        return np.concatenate(out)


def main():
    if len(sys.argv) not in (2, 4, 5, 6):
        sys.exit(__doc__)
    source = disc.Disc(sys.argv[1])
    if len(sys.argv) == 2:
        for n in range(1, 135):
            head = sounds.Music(source.file(n + FIRST_FILE))
            seconds = head.frames * 1024 / 48000
            print('%3d  file %3d  %d:%02d  %s' % (n, n + FIRST_FILE, seconds // 60, seconds % 60, 'loops' if head.loop() else 'once'))
        return
    piece = Piece(source.file(int(sys.argv[2]) + FIRST_FILE))
    out = piece.play(*(int(x) for x in sys.argv[4:]))
    with wave.open(sys.argv[3], 'wb') as f:
        f.setnchannels(2)
        f.setsampwidth(2)
        f.setframerate(48000)
        f.writeframes(out.astype('<i2').tobytes())
    print('%s: %.1f seconds, loudest %d' % (sys.argv[3], len(out) / 48000, abs(out).max()))


if __name__ == '__main__':
    main()
