"""check_models.py FOLDER_OF_MODS -- the mods tests/make_mod.py made of persons/1083 and rooms/a3 must arrive in Godot as they left Blender. GODOT = path of the program."""
import os, re, subprocess, sys
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
r = subprocess.run([os.environ.get('GODOT', 'godot'), '--headless', '--path', HERE + '/godot', '--', 'models=persons/1083,rooms/a3', 'mods=' + sys.argv[1]], capture_output=True, text=True, encoding='utf8', errors='replace', timeout=100)
out = r.stdout + r.stderr
print(out[-3000:])
sys.exit('SCRIPT ERROR' in out or '2 of 2 changed models ok' not in out)
