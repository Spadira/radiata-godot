"""stamp_data.py --out FOLDER: writes the form of the data (DATA_FORM in godot/port/program.gd) into FOLDER/form.json, so that the finished program can tell data that is older than itself.
SETUP.cmd does it at its end; by hand only when all of data/ is known to be of today's form."""
import argparse, json, pathlib, re
HERE = pathlib.Path(__file__).resolve().parent.parent
p = argparse.ArgumentParser(); p.add_argument('--out', required=True); out = pathlib.Path(p.parse_args().out)
if not (out / 'rooms').is_dir(): raise SystemExit(f'{out} is no data folder')
form = int(re.search(r'const DATA_FORM := (\d+)', (HERE / 'godot/port/program.gd').read_text(encoding='utf8'))[1])
(out / 'form.json').write_text(json.dumps({'form': form}), encoding='utf8')
print(f'{out}: form {form}')
