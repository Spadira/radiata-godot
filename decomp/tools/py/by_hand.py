"""What a table made by a tool says wrong, because the tool does not follow the questions of a script, stands corrected in by_hand.csv:
table, row, column, the right value. things.py and finds.py put it in before they write, so that a table made anew keeps it."""
import csv, os

def correct(table, head, rows, key):
    """key(row) names a row as the second column of by_hand.csv does"""
    with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'by_hand.csv'), encoding='utf-8', newline='') as f:
        want = {(r['row'], r['column']): r['value'] for r in csv.DictReader(f) if r['table'] == table}
    for r in rows:
        for j, column in enumerate(head):
            if (key(r), column) in want: r[j] = want[key(r), column]
