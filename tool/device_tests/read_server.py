"""Prints the test server's mailbox rows, one per line as read.

Usage: python3 -I read_server.py BASE

Device and Communication are the two resources tremulator_mailbox writes
(tremulator packages/tremulator_mailbox/lib/src/mailbox.dart). Each line:
type, id, status, category codes, sent (tab-separated). Follows every page's
`next` link: fhirant caps a page at 500 (fhirant_server
lib/src/utils/search_parser.dart, kMaxPageSize). Exits 1, printing ERROR,
on anything but a searchset Bundle, and when the rows read differ from the
Bundle's total.
"""

import json
import sys
import urllib.request


def fetch(url):
    with urllib.request.urlopen(url, timeout=20) as r:
        return json.load(r)


def main(base):
    for t in ("Device", "Communication"):
        url = f"{base}/{t}?_count=500"
        seen, total = 0, None
        while url:
            b = fetch(url)
            if b.get("resourceType") != "Bundle" or b.get("type") != "searchset":
                print("ERROR\t" + json.dumps(b)[:300], flush=True)
                return 1
            if total is None:
                total = b.get("total")
            for e in b.get("entry", []):
                r = e["resource"]
                cats = ",".join(
                    c.get("code", "")
                    for cc in r.get("category", [])
                    for c in cc.get("coding", [])
                )
                print("\t".join([r["resourceType"], r.get("id", ""), r.get("status", ""),
                                 cats, r.get("sent", "")]), flush=True)
                seen += 1
            url = next((l["url"] for l in b.get("link", []) if l.get("relation") == "next"), None)
        if total is not None and total != seen:
            print(f"ERROR\t{t}: read {seen}, the server's total is {total}", flush=True)
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
