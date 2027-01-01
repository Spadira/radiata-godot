"""Unpacks the game's music into WAV files.

    python tools/game_files/music.py ISO                       all pieces: number, file, length, where they loop
    python tools/game_files/music.py ISO 9 piece.wav           piece 9, once through
    python tools/game_files/music.py ISO 9 piece.wav 1         and once more from the start of the loop
    python tools/game_files/music.py ISO 9 piece.wav 0 200     only the first 200 frames (a frame is 1024 samples, 48000 a second)

Piece N is file N + 41 of the disc. The sections named here are those of docs/music-format.md of
radiata-decomp, which is not published. Needs numpy, and RADIATA_ISO for two tables of the start program. The game's own files are not part of this project: give your own disc.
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

    def shift(self, new_range):
        self.code = (self.code << 8 | self.data[self.at]) & MASK
        self.at += 1
        self.low = self.low << 8 & MASK
        self.range = new_range

    def settle(self):
        while (self.low ^ (self.low + self.range & MASK)) < 1 << 24:
            self.shift(self.range << 8 & MASK)
        while self.range < 1 << 16:
            self.shift((-self.low & 0xffff) << 8)

    def raw(self, bits):
        self.range >>= bits
        value = (self.code - self.low & MASK) // self.range
        self.low = self.low + value * self.range & MASK
        self.settle()
        return value

    def number(self, table):
        self.range >>= 14
        s = table.symbol_at[(self.code - self.low & MASK) // self.range]
        self.low = self.low + table.below[s] * self.range & MASK
        self.range = self.range * table.each[s] & MASK
        self.settle()
        v = 254 + self.raw(8) if s == 254 else self.raw(13) if s == 255 else s
        return -(v + 1 >> 1) if v & 1 else v >> 1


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
    """Sections 6a and 6b: 32 bands of 32 values."""
    out = np.zeros(1024)
    base = 511 / 512 if scales[0] == 0 else 2 ** (-scales[0] / 4)
    for band in range(27):
        if scales[1 + band]:
            size = np.abs(numbers[band]) * base * 2.0 ** -scales[1 + band] * 512
            place = np.minimum(size.astype(int), 511)
            value = POWERS[place] + (size - place) * (POWERS[place + 1] - POWERS[place])    # the game's table with straight lines
            out[32 * band:32 * band + 32] = np.sign(numbers[band]) * value
    for border in range(32, 28 * 32, 32):
        upper, lower = out[border - 1 - SIXTEEN], out[border + SIXTEEN]
        out[border - 1 - SIXTEEN], out[border + SIXTEEN] = upper * CS - lower * CA, lower * CS + upper * CA
    return out.reshape(32, 32)


class Channel:
    def __init__(self):
        self.scales = [0] * 28                                  # of the frame before
        self.memory = np.zeros(1024)                            # of the filter; it is kept from frame to frame

    def read(self, bits, table, differences):
        scales = [bits.number(table) for _ in range(28)]
        if differences:
            scales = [(a + b + 0x8000 & 0xffff) - 0x8000 for a, b in zip(scales, self.scales)]
        self.scales = scales
        self.numbers = [np.array([bits.number(table) for _ in range(32)]) if scales[1 + band] else None for band in range(27)]

    def samples(self, gain, shape):
        parts = COSINES @ spectrum(self.scales, self.numbers).T / 4                         # [time][band]
        out = np.empty(1024)
        for t in range(32):
            self.memory = np.concatenate([MATRIX @ parts[t], self.memory[:960]])
            m = self.memory.reshape(8, 128)
            out[32 * t:32 * t + 32] = (np.hstack([m[:, :32], m[:, 96:]]).reshape(-1) * shape).reshape(16, 32).sum(0)
        out *= gain
        return np.clip(np.trunc(out + np.where(out < 0, -.5, .5)), -32768, 32767).astype(int)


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

    def frame(self, n, gain=32767):
        """1024 samples for left and right. Frames have to be asked for in order, or from one with whole scale numbers."""
        at = self.places[n]
        length, = struct.unpack_from('<H', self.data, at + 2)
        bits = Bits(self.data, at + 8)
        for channel in self.channels:
            channel.read(bits, self.table, length >> 15)
        assert bits.at == at + (length & 0x7fff) + 8, 'frame %d was not read to its end' % n
        left, right = (channel.samples(gain, self.shape) for channel in self.channels)
        if self.head.joint:
            left, right = np.clip(left + right, -32768, 32767), np.clip(left - right, -32768, 32767)
        return np.stack([left, right], 1)

    def play(self, again=0, frames=None):
        """All samples; `again` = how many times more from the start of the loop, with the filter's memory kept."""
        last_frame, last_sample = self.head.frames - 1, struct.unpack_from('<H', self.data, 0xe)[0]
        loop_frame, loop_sample = struct.unpack_from('<2H', self.data, 8)
        if frames:
            return np.concatenate([self.frame(n) for n in range(min(frames, len(self.places)))])
        out = [self.frame(n) for n in range(last_frame + 1)]
        out[-1] = out[-1][:last_sample + 1]
        for _ in range(again if self.head.loop() else 0):
            turn = [self.frame(n) for n in range(loop_frame - 1, last_frame + 1)]    # the head counts frames from 1
            turn[-1] = turn[-1][:last_sample + 1]
            turn[0] = turn[0][loop_sample:]
            out += turn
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
