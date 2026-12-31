"""Codes of a text that no line of the disc says, read from texts made here: python tests/check_text_codes.py"""
import os, struct, sys
sys.path[:0] = [os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'tools')]
import export_people as E


# one command of a text
def code(kind, low, *words):
    return bytes([kind, len(words) << 4 | low]) + struct.pack('<%dH' % len(words), *words)


b = code(15, 5, 0) + code(14, 0, 2, 0) + b'\x20\x00' + code(14, 12, 2, 3) + b'\x20\x00' + code(14, 4, 2, 0x105) + b'\x00\x00'
got = E.pages(b, 0, len(b), {(0x20, 0): 'a'})[0]
is_so = got['text'].strip() == 'aa' and got['faces'][0][:2] == [2, 0xc03] and got['faces'][1][:2] == [2, 0x105]
print('  right' if is_so else '  WRONG', 'the picture of the eyes (14.c) stands among the faces:', got.get('faces'))
sys.exit(not is_so)
