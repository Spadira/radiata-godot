"""batch.py -- reads the steps out of SETUP.cmd, so that there is no second list of them. Knows only the few forms of lines that file has; anything else stops it, when the package is made."""
import os, re


class Step:
    """one call of a tool"""
    # key: its name, the same in every run; args: what comes behind the tool; about: the comment above it; when: paths that must be there (True) or missing (False) for it to run
    # spare: the rest goes on without it
    def __init__(self, tool, args, about, when, spare):
        self.tool, self.args, self.about, self.when, self.spare = tool, args, about, when, spare
        self.key = ' '.join([tool[:-3].replace('game_files/', '')] + [a for a in args if a.startswith('--') and a != '--out'])


def steps(text, known, home):
    """all steps in order. known: the variables SETUP.cmd starts with, ROOMS a text; home: folder that has tools/ and data/"""
    out, about, names = [], '', dict(known)

    def put(said):
        """a text with its %NAMES% filled in"""
        return re.sub(r'%(\w+)%', lambda m: names.get(m[1], ''), said.replace('%*', known['ROOMS']))

    def line(said, when):
        """one command with its conditions"""
        said = said.strip()
        if m := re.match(r'if (not )?defined (\w+) (.*)', said):
            if bool(names.get(m[2])) != bool(m[1]):
                line(m[3], when)
        elif m := re.match(r'if (not )?exist ("[^"]+"|\S+) (.*)', said):
            path = os.path.join(home, put(m[2].strip('"')).replace('\\', '/'))
            if m[3].startswith('set '):
                if os.path.exists(path) != bool(m[1]):
                    line(m[3], when)
            else:
                line(m[3], when + [(path, not m[1])])
        elif m := re.match(r'if (not )?"([^"]*)"=="([^"]*)" (.*)', said):
            true, rest = (put(m[2]).replace('%~1', known['ROOMS']) == put(m[3])) != bool(m[1]), m[4]
            both = re.match(r'\((.*)\) else \((.*)\)$', rest)
            if both:
                line(both[1 if true else 2], when)
            elif true:
                line(rest, when)
        elif m := re.match(r'set (\w+)=(.*)', said):
            names[m[1]] = put(m[2])
        elif m := re.match(r'call :run (\S+)(.*?)( >nul)?( \|\| (goto stopped|echo .*))?$', said):
            args = [put(a[1:-1] if a[0] == '"' else a) for a in re.findall(r'"[^"]*"|\S+', m[2])]
            args = [b for a in args for b in (a.split() if a == names.get('ROOMS') else [a])]
            tool, twice = m[1].replace('\\', '/'), any(s.tool == m[1] for s in out)
            # "only if it is not there yet" is what the marks of finished steps are for; it counts where a tool is called once more
            out.append(Step(tool, args, about, [w for w in when if w[1] or twice], bool(m[5]) and m[5].startswith('echo')))
        elif said.startswith('where ffmpeg'):
            names['SOUND'] = '1'                                            # lies in the package
        elif not re.match(r'@echo|cd /d|echo |call "%~dp0local\.cmd"|where python|python tools\\check_setup\.py|"%GODOT%"', said):
            raise SystemExit('SETUP.cmd has a line setup/batch.py does not know: ' + said)

    for said in text.split(':run\n')[0].splitlines():
        if said.startswith('rem '):
            about = re.split(r'  \(|[;:(]', said[4:])[0].strip()
        elif said.strip():
            if said.startswith('if not defined NO_PAUSE'):
                break
            line(said, [])
    seen = {}
    for s in out:
        seen[s.key] = seen.get(s.key, 0) + 1
        s.key += '#%d' % seen[s.key] if seen[s.key] > 1 else ''
    return out, names
