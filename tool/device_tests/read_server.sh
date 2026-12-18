#!/bin/bash
# read_server.sh BASE
#
# Prints the test server's mailbox rows, one per line as read: type, id,
# status, category codes, sent. Device and Communication are the two
# resources tremulator_mailbox writes (packages/tremulator_mailbox/lib/src/
# mailbox.dart).
set -u
for t in Device Communication; do
  curl -s -m 20 "$1/$t?_count=1000" | python3 -I -c '
import json, sys
b = json.load(sys.stdin)
if b.get("resourceType") != "Bundle":
    print("ERROR\t" + json.dumps(b)[:300], flush=True); sys.exit(1)
for e in b.get("entry", []):
    r = e["resource"]
    cats = ",".join(c.get("code", "") for cc in r.get("category", []) for c in cc.get("coding", []))
    print("\t".join([r["resourceType"], r.get("id", ""), r.get("status", ""), cats, r.get("sent", "")]), flush=True)
' || exit 1
done
