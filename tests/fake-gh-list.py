# A `gh ... list` for the tests' fake gh: prints the list a JSON file holds as gh prints it, and cuts
# it without a word where gh does: at --limit (30 when there is none), one that GitHub's search gives
# (gh asks it for a --search or a --label) at 1000, and the comments of each issue at 100.
#
#   python fake-gh-list.py <file> <the arguments of gh>     no such file: an empty list
#
# `gh ... view <N>` gives the fields of --json of issue N, with all its comments, from the lists in
# the folder of the file.
#
# It runs no jq: the only filters it knows are none, and the one of lib/gh-comments.sh.
import glob
import json
import os
import sys


def read(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


path, args = sys.argv[1], sys.argv[2:]
if args[1] == "view":
    fields = args[args.index("--json") + 1].split(",")
    for name in glob.glob(os.path.join(os.path.dirname(path), "*.json")):
        for item in read(name):
            if item["number"] == int(args[2]) and "comments" in item:
                print(json.dumps({k: item[k] for k in fields if k in item}))
                sys.exit()
    sys.exit("fake gh: no issue %s with comments" % args[2])

items = read(path) if os.path.exists(path) else []
limit = int(args[args.index("--limit") + 1]) if "--limit" in args else 30
if "--search" in args or "--label" in args:
    limit = min(limit, 1000)
items = [dict(i, comments=i["comments"][:100]) if "comments" in i else i for i in items[:limit]]
jq = args[args.index("--jq") + 1] if "--jq" in args else None
if jq is None:
    print(json.dumps(items))
elif jq == "length, (.[] | if (.comments | length) < 100 then . else .number end)":
    print(len(items), *(json.dumps(i) if len(i.get("comments", [])) < 100 else i["number"] for i in items), sep="\n")
else:
    sys.exit("fake gh: it cannot run the filter " + jq)
