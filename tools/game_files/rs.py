"""rs.py -- bytes of the start program (SLUS_212.62) by their address in the console, read from the player's own disc image (RADIATA_ISO): rs.read(address, how many)."""
import os, struct

NAME, BEGINS, HEAD = b'SLUS_212.62', 0x100000, 0x280                           # where it lies in the memory, and how long the head of the file is


def program(iso):
    """the start program: an ordinary file in the first folder of the disc"""
    with open(iso, 'rb') as f:
        def read(sector, size):
            """so many bytes of the disc from this sector on"""
            f.seek(sector * 2048)
            return f.read(size)
        root = read(16, 2048)
        folder, at = read(*struct.unpack_from('<I4xI', root, 158)), 0
        while folder[at]:
            if folder[at + 33:].startswith(NAME):
                return read(*struct.unpack_from('<I4xI', folder, at + 2))
            at += folder[at]
    raise ValueError('no start program of the American edition on this disc')


def read(address, size, iso=None):
    """so many bytes from this address on"""
    return program(iso or os.environ['RADIATA_ISO'])[address - BEGINS + HEAD:][:size]
