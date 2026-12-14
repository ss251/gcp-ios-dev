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
for path in glob.glob(os.path.join(root, "**", "*.swift"), recursive=True):
    src = open(path, errors="ignore").read()
    names.update(re.findall(r"^(?:@\w+\s+)*(?:final\s+)?class\s+(\w+)\s*:\s*[\w.]*TestCase", src, re.M))
    names.update(re.findall(r"^\s*@Suite[^\n]*\n(?:\s*@[^\n]*\n)*\s*(?:private\s+)?(?:final\s+)?(?:struct|class|enum)\s+(\w+)", src, re.M))
    names.update(re.findall(r"^\s*@Suite[^\n]*(?:struct|class|enum)\s+(\w+)", src, re.M))
names = sorted(names)
size = (len(names) + count - 1) // count
for i in range(count):
    chunk = names[i * size:(i + 1) * size]
    if chunk:
        print("u%d %s" % (i + 1, " ".join("%s/%s" % (target, n) for n in chunk)))
