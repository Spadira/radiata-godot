"""step.py TOOL.py ARGS -- starts one tool of SETUP.cmd with the Python that lies in the package: that one looks for nothing beside the tool by itself."""
import os, runpy, sys

if __name__ == '__main__':
    sys.argv = sys.argv[1:]
    sys.path.insert(0, os.path.dirname(os.path.abspath(sys.argv[0])))
    runpy.run_path(sys.argv[0], run_name='__main__')
