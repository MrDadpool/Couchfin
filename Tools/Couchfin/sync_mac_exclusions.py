# Writes Mac membership exceptions from Tools/Couchfin/MacExclusions.txt
# Lines: "Shared/<path>" or "Swiftfin/<path>"; a folder path expands to every file under it. '#' comments.
import os, re, sys
root = sys.argv[1]
P = os.path.join(root, "Swiftfin.xcodeproj/project.pbxproj")
sets = {"Shared": "CF0A0000000000000000000A", "Swiftfin": "CF0A0000000000000000000B"}
lists = {k: set() for k in sets}
for line in open(os.path.join(root, "Tools/Couchfin/MacExclusions.txt")):
    line = line.split("#")[0].strip()
    if not line: continue
    top, rel = line.split("/", 1)
    full = os.path.join(root, line)
    if os.path.isdir(full) and not full.endswith((".xcassets", ".icon")):
        for d, dirs, files in os.walk(full):
            dirs[:] = [x for x in dirs if not x.endswith((".xcassets", ".icon"))]
            for f in files:
                if f.startswith("."): continue
                lists[top].add(os.path.relpath(os.path.join(d, f), os.path.join(root, top)))
            for x in os.listdir(d):
                if x.endswith((".xcassets", ".icon")):
                    lists[top].add(os.path.relpath(os.path.join(d, x), os.path.join(root, top)))
    elif os.path.exists(full):
        lists[top].add(rel)
    else:
        print("missing:", line)
s = open(P).read()
groups = {"Shared": "E14563272DFCAE6E008FF700", "Swiftfin": "E14560852DFCAE51008FF700"}
for top, sid in sets.items():
    # Xcode drops empty exception sets when it re-saves the project; recreate and attach if missing.
    if f"\t\t{sid} /* PBXFileSystemSynchronizedBuildFileExceptionSet */ = {{" not in s:
        marker = "/* Begin PBXFileSystemSynchronizedBuildFileExceptionSet section */\n"
        s = s.replace(marker, marker + f"\t\t{sid} /* PBXFileSystemSynchronizedBuildFileExceptionSet */ = {{\n\t\t\tisa = PBXFileSystemSynchronizedBuildFileExceptionSet;\n\t\t\tmembershipExceptions = (\n\t\t\t);\n\t\t\ttarget = CF0A00000000000000000002 /* Couchfin macOS */;\n\t\t}};\n", 1)
    gid = groups[top]
    m = re.search(r"\t\t%s /\* %s \*/ = \{isa = PBXFileSystemSynchronizedRootGroup; exceptions = \((.*?)\);" % (gid, top), s)
    if sid not in m.group(1):
        s = s[:m.end(1)] + f"{sid} /* PBXFileSystemSynchronizedBuildFileExceptionSet */, " + s[m.end(1):]
for top, sid in sets.items():
    def q(p): return p if re.fullmatch(r"[A-Za-z0-9_./-]+", p) else '"%s"' % p
    body = "".join(f"\t\t\t\t{q(p)},\n" for p in sorted(lists[top]))
    s, n = re.subn(r"(\t\t%s /\* PBXFileSystemSynchronizedBuildFileExceptionSet \*/ = \{\n\t\t\tisa = PBXFileSystemSynchronizedBuildFileExceptionSet;\n\t\t\tmembershipExceptions = \(\n).*?(\t\t\t\);)" % sid,
                   lambda m: m.group(1) + body + m.group(2), s, flags=re.S)
    assert n == 1, top
    print(top, len(lists[top]))
open(P, "w").write(s)
