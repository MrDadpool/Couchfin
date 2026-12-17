#!/usr/bin/env python3
"""Build Shared/Resources/Licenses.json for the Open Source Licenses screen.

Sources:
  - Tools/Couchfin/Licenses/player/: license texts for the parts of the LGPL player
    library (Libmpv.xcframework from DadMadeAnApp/MPVUI, branch lgpl). Committed, so the
    screen does not depend on the build cache. Refresh them when the player library changes.
  - Package.resolved + Xcode's SourcePackages checkouts: Swift packages.
  - Vendor/*: vendored packages.

Run from the repo root after a build (so the package checkouts exist):
  python3 Tools/Couchfin/generate_licenses.py
"""

import glob
import hashlib
import json
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
PLAYER = os.path.join(ROOT, "Tools/Couchfin/Licenses/player")
OUT = os.path.join(ROOT, "Shared/Resources/Licenses.json")
RESOLVED = os.path.join(
    ROOT, "Couchfin.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
)

texts = {}


LIST_START = re.compile(r"^(\s*([-*\u2022]|\(?[0-9a-z]{1,3}[.)])\s)")


def reflow(body):
    """Join hard-wrapped lines into paragraphs so the text wraps to the screen width.

    Short-line blocks (headings, addresses, tables) and list items keep their line breaks.
    """
    out = []
    for block in re.split(r"\n\s*\n", body.replace("\r\n", "\n")):
        lines = [l.rstrip() for l in block.split("\n") if l.strip()]
        if not lines:
            continue
        if max(len(l) for l in lines) < 50 or any(l.lstrip().startswith("|") for l in lines):
            out.append("\n".join(l.strip() for l in lines))
            continue
        joined = []
        for line in lines:
            text = line.strip()
            if joined and not LIST_START.match(line):
                joined[-1] += " " + text
            else:
                joined.append(text)
        out.append("\n".join(joined))
    return "\n\n".join(out) + "\n"


def add_text(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        body = reflow(f.read().strip())
    key = hashlib.sha256(body.encode()).hexdigest()[:12]
    texts[key] = body
    return key


def player(name):
    return add_text(os.path.join(PLAYER, name))


# Player library parts. Versions are the pinned inputs in MPVUI's Build/Inputs.lock.json
# (dependency versions are the mpvkit build tags). Licenses checked against each project's
# own license file, 2026-12-17.
PLAYER_ITEMS = [
    ("mpv", "0.41.0", "LGPL-2.1-or-later", "https://github.com/mpv-player/mpv",
     ["mpv-Copyright.txt", "LGPL-2.1.txt"]),
    ("FFmpeg", "9.0.2", "LGPL-2.1-or-later", "https://github.com/FFmpeg/FFmpeg",
     ["ffmpeg-LICENSE.md", "LGPL-2.1.txt"]),
    ("AVFoundation output (MPVKit)", "b8b922ec", "LGPL-3.0",
     "https://github.com/edde746/MPVKit/tree/b8b922ec74b84ac3a496e29e226a3a3e91491045",
     ["avfoundation-credits.txt", "LGPL-3.0.txt"]),
    ("MoltenVK patch for mpv (mpvkit)", None, "LGPL-3.0",
     "https://github.com/mpvkit/MPVKit", ["LGPL-3.0.txt"]),
    ("libass", "0.17.5", "ISC", "https://github.com/libass/libass", ["libass-COPYING.txt"]),
    ("FreeType", None, "FreeType License (FTL)", "https://freetype.org",
     ["freetype-LICENSE.txt", "freetype-FTL.txt"]),
    ("FriBidi", None, "LGPL-2.1-or-later", "https://github.com/fribidi/fribidi",
     ["fribidi-COPYING.txt"]),
    ("HarfBuzz", None, "MIT (Old MIT)", "https://github.com/harfbuzz/harfbuzz",
     ["harfbuzz-COPYING.txt"]),
    ("libunibreak", None, "Zlib", "https://github.com/adah1972/libunibreak",
     ["libunibreak-LICENCE.txt"]),
    ("libbluray", "1.4.0", "LGPL-2.1-or-later", "https://code.videolan.org/videolan/libbluray",
     ["libbluray-COPYING.txt"]),
    ("uavs3d", "1.2.1", "BSD-3-Clause", "https://github.com/uavs3/uavs3d",
     ["uavs3d-COPYING.txt"]),
    ("libdovi", "3.3.2", "MIT", "https://github.com/quietvoid/dovi_tool",
     ["libdovi-LICENSE.txt"]),
    ("MoltenVK", "1.4.2", "Apache-2.0", "https://github.com/KhronosGroup/MoltenVK",
     ["MoltenVK-LICENSE.txt"]),
    ("shaderc", "2026.1", "Apache-2.0", "https://github.com/google/shaderc",
     ["shaderc-LICENSE.txt"]),
    ("Little CMS", "2.18", "MIT", "https://github.com/mm2/Little-CMS", ["lcms2-LICENSE.txt"]),
    ("libplacebo", "7.360.1", "LGPL-2.1-or-later", "https://code.videolan.org/videolan/libplacebo",
     ["libplacebo-LICENSE.txt"]),
    ("dav1d", "1.5.3", "BSD-2-Clause", "https://code.videolan.org/videolan/dav1d",
     ["dav1d-COPYING.txt"]),
    ("uchardet", "0.0.8", "MPL-1.1, GPL-2.0-or-later or LGPL-2.1-or-later",
     "https://www.freedesktop.org/wiki/Software/uchardet/", ["uchardet-COPYING.txt"]),
    ("LuaJIT", "2.1.0", "MIT", "https://luajit.org", ["luajit-COPYRIGHT.txt"]),
]

FULL_TEXTS = [
    ("GNU Lesser General Public License v3.0", "LGPL-3.0", "https://www.gnu.org/licenses/lgpl-3.0.html",
     ["LGPL-3.0.txt"]),
    ("GNU General Public License v3.0", "GPL-3.0", "https://www.gnu.org/licenses/gpl-3.0.html",
     ["GPL-3.0.txt"]),
    ("GNU Lesser General Public License v2.1", "LGPL-2.1", "https://www.gnu.org/licenses/old-licenses/lgpl-2.1.html",
     ["LGPL-2.1.txt"]),
]


def item(name, version, license, url, ids):
    entry = {"name": name, "license": license, "url": url, "texts": ids}
    if version:
        entry["version"] = version
    return entry


def guess_license(body):
    head = body[:2000]
    if "Mozilla Public License" in head and "2.0" in head:
        return "MPL-2.0"
    if "Apache License" in head:
        return "Apache-2.0"
    if "Permission is hereby granted, free of charge" in head:
        return "MIT"
    if "Redistribution and use in source and binary forms" in head:
        return "BSD-3-Clause" if "Neither the name" in body[:4000] else "BSD-2-Clause"
    return "See license"


def license_files(folder):
    found = []
    for pattern in ("LICENSE*", "LICENCE*", "license*", "COPYING*", "NOTICE*"):
        found += glob.glob(os.path.join(folder, pattern))
    return sorted({os.path.realpath(p) for p in found if os.path.isfile(p)})


def package_items():
    checkouts = sorted(
        glob.glob(os.path.expanduser(
            "~/Library/Developer/Xcode/DerivedData/Couchfin-*/SourcePackages/checkouts")),
        key=os.path.getmtime,
    )
    if not checkouts:
        sys.exit("No SourcePackages checkouts. Build Couchfin in Xcode first.")
    checkout_root = checkouts[-1]

    with open(RESOLVED) as f:
        pins = json.load(f)["pins"]

    items = []
    missing = []
    vendored = {os.path.basename(p): p for p in glob.glob(os.path.join(ROOT, "Vendor/*"))}

    for pin in pins:
        url = pin["location"].removesuffix(".git")
        name = url.rsplit("/", 1)[-1]
        if name in vendored:
            continue
        state = pin["state"]
        version = state.get("version") or state.get("revision", "")[:8]
        files = license_files(os.path.join(checkout_root, name))
        fallback = os.path.join(ROOT, "Tools/Couchfin/Licenses/packages", name + ".txt")
        if not files and os.path.isfile(fallback):
            # Package ships no license file at this version; text taken from its repository.
            files = [fallback]
        if not files:
            missing.append(name)
            continue
        ids = [add_text(p) for p in files]
        items.append(item(name, version, guess_license(texts[ids[0]]), url, ids))

    vendor_urls = {
        "GoogleCast": "https://developers.google.com/cast",
        "jellyfin-sdk-swift": "https://github.com/jellyfin/jellyfin-sdk-swift",
        "MPVUI": "https://github.com/LePips/MPVUI",
    }
    for name, folder in sorted(vendored.items()):
        files = license_files(folder)
        if not files:
            missing.append(name)
            continue
        ids = [add_text(p) for p in files]
        items.append(item(name, None, guess_license(texts[ids[0]]), vendor_urls.get(name, ""), ids))

    items.sort(key=lambda e: e["name"].lower())
    return items, missing


def main():
    couchfin = item("Couchfin (based on Swiftfin)", None, "MPL-2.0",
                    "https://github.com/MrDadpool/Couchfin",
                    [add_text(os.path.join(ROOT, "LICENSE.md"))])
    player_items = [item(n, v, l, u, [player(f) for f in fs]) for n, v, l, u, fs in PLAYER_ITEMS]
    full = [item(n, None, l, u, [player(f) for f in fs]) for n, l, u, fs in FULL_TEXTS]
    packages, missing = package_items()

    data = {
        "sections": [
            {"id": "player", "items": player_items},
            {"id": "licenseTexts", "items": full},
            {"id": "app", "items": [couchfin] + packages},
        ],
        "texts": dict(sorted(texts.items())),
    }
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=1, sort_keys=False)
        f.write("\n")

    print(f"Wrote {os.path.relpath(OUT, ROOT)}: {len(player_items)} player parts, "
          f"{len(packages) + 1} app packages, {len(texts)} unique texts, "
          f"{os.path.getsize(OUT) // 1024} KB")
    if missing:
        print("No license file found (check by hand):", ", ".join(missing))


if __name__ == "__main__":
    main()
