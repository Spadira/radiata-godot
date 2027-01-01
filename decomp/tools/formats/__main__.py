"""python tools/formats ISO [FORMAT] [-v]: reads every file of the disc with the readers of this folder (docs/formats/README.md).

One line for each format: how many different files, how many of them are read whole, how many fail, how many bytes that are not 0 no reader has named. Then what no reader covers.
Files that are the same are read once. FORMAT: only this one, a name as in the lines. -v: failures and places that are not explained."""
import os, sys
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import run

if __name__ == '__main__': run.main(__doc__)
