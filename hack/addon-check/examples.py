#!/usr/bin/env python3
"""Checks that each example on an addon's definition pages is one its tests render.

An example is a yaml fenced block under a page's "## Example" or "## Examples" heading, on a page under
docs/definitions/. A test holds it word for word in a raw CUE string (#\"\"\"...\"\"\"#, its closing indentation
stripped as CUE strips it) in tests/*_test.cue, which the test then renders, for instance through yaml.Unmarshal.
An example with no such string is reported; one that differs from a string naming the same definition type
(docs/definitions/<stored name>.md, type: <crate>/<line>/<name>, the slashes read as dashes) is reported with that
string's field and the first line that differs.

An addon named in the untested list (one name per line, # comments) is exempt until its examples are all tested,
and is then reported until it is removed from the list.

Usage: examples.py <addon dir> [untested list]. Prints one problem per line, relative to the addon; exits 1 on any.
"""
import glob
import os
import re
import sys

FENCE = re.compile(r"^ {0,3}(`{3,}|~{3,})\s*(\S*)")
RAW = re.compile(r'^([^\n]*?)(#+)"""\n(.*?)\n([ \t]*)"""\2', re.S | re.M)
TYPE = re.compile(r"^\s*(?:-\s+)?type:\s*[\"']?([A-Za-z0-9./-]+)", re.M)


def examples(text):
    """Yields (line number, block text) for each yaml block in the page's Example section."""
    lines = text.split("\n")
    start = 0
    if lines and lines[0] == "---":
        end = next((i for i in range(1, len(lines)) if lines[i] == "---"), None)
        start = end + 1 if end is not None else 0
    inside = False
    i = start
    while i < len(lines):
        line = lines[i]
        if re.match(r"^#{1,2}\s", line):
            inside = re.match(r"^##\s+Examples?\s*$", line) is not None
        fence = FENCE.match(line)
        if fence:
            mark = fence.group(1)
            close = next((j for j in range(i + 1, len(lines))
                          if lines[j].strip().startswith(mark) and not lines[j].strip().strip(mark[0])), len(lines))
            if inside and fence.group(2).lower() in ("yaml", "yml"):
                yield i + 2, "\n".join(lines[i + 1:close])
            i = close + 1
            continue
        i += 1


def raw_strings(addon):
    """Yields (file, line number, field, text) for each raw string in the addon's tests."""
    for path in sorted(glob.glob(os.path.join(addon, "tests", "*_test.cue"))):
        src = open(path).read()
        for m in RAW.finditer(src):
            indent = m.group(4)
            body = [l[len(indent):] if l.startswith(indent) else l for l in m.group(3).split("\n")]
            field = re.match(r"\s*([^\s:]+)\s*:", m.group(1))
            line = src.count("\n", 0, m.start()) + 1
            yield os.path.relpath(path, addon), line, field.group(1) if field else "", "\n".join(body)


def stored(name):
    return name.replace("/", "-")


def main():
    if len(sys.argv) not in (2, 3):
        sys.stderr.write("usage: examples.py <addon dir> [untested list]\n")
        sys.exit(2)
    addon = sys.argv[1].rstrip("/")
    untested = set()
    if len(sys.argv) == 3 and os.path.isfile(sys.argv[2]):
        untested = {l.strip() for l in open(sys.argv[2]) if l.strip() and not l.startswith("#")}
    exempt = os.path.basename(addon) in untested

    tests = list(raw_strings(addon))
    out = []
    for page in sorted(glob.glob(os.path.join(addon, "docs", "definitions", "*.md"))):
        rel = os.path.relpath(page, addon)
        name = os.path.splitext(os.path.basename(page))[0]
        for line, block in examples(open(page).read()):
            want = block.rstrip("\n")
            if any(t[3].rstrip("\n") == want for t in tests):
                continue
            near = [t for t in tests if name in (stored(x) for x in TYPE.findall(t[3]))]
            if not near:
                out.append("%s:%d: example in no test; hold it word for word in a #\"\"\" string in tests/*_test.cue" % (rel, line))
                continue
            # The string sharing the most leading lines with the example is the one it was copied from.
            a = want.split("\n")

            def common(t):
                b = t[3].rstrip("\n").split("\n")
                return next((k for k in range(min(len(a), len(b))) if a[k] != b[k]), min(len(a), len(b)))
            best = max(near, key=common)
            b = best[3].rstrip("\n").split("\n")
            k = common(best)
            page_line = a[k] if k < len(a) else "(end)"
            test_line = b[k] if k < len(b) else "(end)"
            out.append("%s:%d: example differs from %s (%s:%d) at its line %d: page %r, test %r" % (
                rel, line + k, best[2] or "a raw string", best[0], best[1], k + 1, page_line, test_line))

    if exempt:
        out = [] if out else ["every example is tested: remove %s from hack/addon-check/untested-examples.txt" % os.path.basename(addon)]
    if out:
        print("\n".join(out))
    sys.exit(1 if out else 0)


main()
