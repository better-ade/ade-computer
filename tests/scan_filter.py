"""scan_filter.py REPORT.json...: the gitleaks findings (tests/test_image.sh, image_no_secret) that count.

Run inside the image. A finding does not count when its file is, byte for byte, a file of an installed package: its
path and its md5 are in that package's own list (/var/lib/dpkg/info/<package>.md5sums). Such a file is the publisher's,
the same for everyone who installs the package (the apt archive's, or a .deb checked against its pinned sha256): the
default rules match public telemetry keys, test vectors and key-shaped names in VSCodium, DBeaver's Java, numpy and the
like. Everything else counts: any file the build wrote or changed, and any file no package lists.
Prints one line per finding that counts (rule, file, line; never the match) and exits 1 when there is one.
"""
import glob
import hashlib
import json
import sys

known = {}
for sums in glob.glob("/var/lib/dpkg/info/*.md5sums"):
    with open(sums, errors="replace") as fh:
        for line in fh:
            parts = line.rstrip("\n").split(None, 1)  # "md5  path"; some packages write one space
            if len(parts) == 2:
                known.setdefault("/" + parts[1], set()).add(parts[0])


def packaged(path):
    """True when path is a package's file, unchanged (a package may list /bin/x for what is /usr/bin/x)."""
    names = [path] + ([path[4:]] if path.startswith("/usr/") else [])
    want = set()
    for n in names:
        want |= known.get(n, set())
    if not want:
        return False
    try:
        with open(path, "rb") as fh:
            return hashlib.md5(fh.read()).hexdigest() in want
    except OSError:
        return False


left = []
seen = {}
for report in sys.argv[1:]:
    try:
        with open(report) as fh:
            findings = json.load(fh)
    except (OSError, ValueError):
        print("no readable report %s" % report)
        sys.exit(1)
    for f in findings:
        path = f.get("File", "")
        if path not in seen:
            seen[path] = packaged(path)
        if not seen[path]:
            left.append("%s %s:%s" % (f.get("RuleID", "?"), path, f.get("StartLine", "?")))
for line in sorted(set(left)):
    print(line)
sys.exit(1 if left else 0)
