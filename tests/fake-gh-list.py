# A `gh ... list` for the tests' fake gh: prints the list a JSON file holds as gh prints it, and cuts
# it without a word where gh does: at --limit (30 when there is none), and one that GitHub's search
# gives (gh asks it for a --search or a --label) at 1000.
#
#   python fake-gh-list.py <file> <the arguments of gh>     no such file: an empty list
#
# It runs no jq: the only filters it knows are none, and the one of lib/gh-list.sh for a whole list.
import json
import os
import sys

path, args = sys.argv[1], sys.argv[2:]
items = []
if os.path.exists(path):
    with open(path, encoding="utf-8") as f:
        items = json.load(f)
limit = int(args[args.index("--limit") + 1]) if "--limit" in args else 30
if "--search" in args or "--label" in args:
    limit = min(limit, 1000)
items = items[:limit]
if "--jq" in args:
    jq = args[args.index("--jq") + 1]
    if jq != "length, (.)":
        sys.exit("fake gh: it cannot run the filter " + jq)
    print(len(items))
print(json.dumps(items))
