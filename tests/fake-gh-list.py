# A `gh ... list` for the tests' fake gh: prints the list a JSON file holds as gh prints it, and cuts
# it without a word where gh does: at --limit, and one that GitHub's search gives (gh asks it for a
# --search or a --label) at 1000.
#
#   python fake-gh-list.py <file> <the arguments of gh>     no such file: an empty list
#
# `gh ... view <N>` gives the fields of --json of issue N, with all its comments, from the lists in
# the folder of the file.
#
# It runs no jq: the only filter it knows is the one of gh_json_list (lib/gh-comments.sh), which has the
# number alone of an issue whose comments gh cuts, at 100.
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
limit = int(args[args.index("--limit") + 1])
if "--search" in args or "--label" in args:
    limit = min(limit, 1000)
jq = args[args.index("--jq") + 1]
if jq != "length, (.[] | if (.comments | length) < 100 then . else .number end)":
    sys.exit("fake gh: it cannot run the filter " + jq)
print(len(items[:limit]))
for item in items[:limit]:
    print(json.dumps(item) if len(item.get("comments", [])) < 100 else item["number"])
