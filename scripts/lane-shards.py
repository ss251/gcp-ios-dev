#!/usr/bin/env python3
"""Print `label Target/Suite Target/Suite ...` shard lines for a unit-test folder.

Usage: lane-shards.py <tests-dir> <target-name> <shards>
Suites are XCTestCase subclasses and Swift Testing @Suite types, split alphabetically into equal groups.
Feed each line to: lane.sh test <lane> --label <label> <targets...>
"""
import glob
import os
import re
import sys

root, target, count = sys.argv[1], sys.argv[2], int(sys.argv[3])
names = set()
decl = re.compile(r"^\s*(?:@[\w.]+(?:\([^)\n]*\))?\s+)*(?:(?:private|fileprivate|public|internal|final)\s+)*(?:struct|class|enum|actor)\s+(\w+)")
for path in glob.glob(os.path.join(root, "**", "*.swift"), recursive=True):
    text = open(path, errors="ignore").read()
    lines = text.split("\n")
    uses_testing = re.search(r"^import Testing\b", text, re.M) is not None
    for i, line in enumerate(lines):
        m = decl.match(line)
        if not m:
            continue
        j = i
        while j > 0 and lines[j - 1].lstrip().startswith("@"):
            j -= 1
        header = "\n".join(lines[j:i]) + "\n" + line
        if re.search(r"@Suite\b", header) or (uses_testing and m.group(1).endswith("Tests")) or re.search(r"class\s+\w+\s*:\s*[\w.,\s]*TestCase", line):
            names.add(m.group(1))
names = sorted(names)
size = (len(names) + count - 1) // count
for i in range(count):
    chunk = names[i * size:(i + 1) * size]
    if chunk:
        print("u%d %s" % (i + 1, " ".join("%s/%s" % (target, n) for n in chunk)))
