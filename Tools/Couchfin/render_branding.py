#!/usr/bin/env python3
#
# Couchfin is a fork of Swiftfin and is subject to the terms of the
# Mozilla Public License, v2.0. If a copy of the MPL was not distributed
# with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
#
# Renders every app icon, Top Shelf image and logo from the three master SVGs in
# Resources/CouchfinBranding/. Replace those SVGs with final artwork, then run:
#
#     python3 Tools/Couchfin/render_branding.py
#
# Needs rsvg-convert (brew install librsvg).

import json
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Optional

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "Resources/CouchfinBranding"
GLYPH = SRC / "couchfin-glyph.svg"
BACKGROUND = SRC / "couchfin-background.svg"
LOGO = SRC / "couchfin-logo.svg"

IOS_ICON = ROOT / "Swiftfin/Resources/AppIcons/AppIcon-couchfin.icon"
LOGO_SET = ROOT / "Shared/Couchfin/CouchfinBranding.xcassets/couchfin-logo.imageset"
TV = ROOT / "Swiftfin tvOS/Resources/Assets.xcassets/App Icon & Top Shelf Image.brandassets"

# Icon Composer background gradient for the iOS icon (top, bottom), display-p3 RGBA
IOS_ICON_GRADIENT = ["display-p3:0.10588,0.16471,0.29020,1.00000", "display-p3:0.18039,0.43137,0.49412,1.00000"]


def inner_svg(path: Path, x: float, y: float, w: float, h: float, mode: str) -> str:
    """Embed a master SVG as a nested <svg> placed in the given box."""
    text = path.read_text()
    text = re.sub(r"<\?xml[^>]*\?>", "", text)
    text = re.sub(r"<!--.*?-->", "", text, flags=re.S)
    match = re.search(r"<svg\b[^>]*>", text)
    if not match:
        sys.exit(f"No <svg> root in {path}")
    root = match.group(0)
    view_box = re.search(r'viewBox="([^"]+)"', root)
    if not view_box:
        sys.exit(f"{path} needs a viewBox")
    new_root = (
        f'<svg xmlns="http://www.w3.org/2000/svg" x="{x}" y="{y}" width="{w}" height="{h}" '
        f'viewBox="{view_box.group(1)}" preserveAspectRatio="xMidYMid {mode}">'
    )
    return text[: match.start()] + new_root + text[match.end():]


def render(width: int, height: int, out: Path, background: bool, glyph_scale: Optional[float]) -> None:
    parts = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">']
    if background:
        parts.append(inner_svg(BACKGROUND, 0, 0, width, height, "slice"))
    if glyph_scale:
        size = min(width, height) * glyph_scale
        parts.append(inner_svg(GLYPH, (width - size) / 2, (height - size) / 2, size, size, "meet"))
    parts.append("</svg>")

    with tempfile.NamedTemporaryFile("w", suffix=".svg", delete=False) as tmp:
        tmp.write("".join(parts))
    subprocess.run(["rsvg-convert", "-w", str(width), "-h", str(height), "-o", str(out), tmp.name], check=True)
    Path(tmp.name).unlink()
    print(f"  {out.relative_to(ROOT)}  {width}x{height}")


def main() -> None:
    if not shutil.which("rsvg-convert"):
        sys.exit("rsvg-convert not found (brew install librsvg)")

    print("iOS app icon (Icon Composer bundle)")
    (IOS_ICON / "Assets").mkdir(parents=True, exist_ok=True)
    shutil.copyfile(GLYPH, IOS_ICON / "Assets/Glyph.svg")
    icon = {
        "fill": {"linear-gradient": IOS_ICON_GRADIENT},
        "groups": [{"layers": [{"image-name": "Glyph.svg", "name": "Glyph"}]}],
        "supported-platforms": {"circles": ["watchOS"], "squares": "shared"},
    }
    (IOS_ICON / "icon.json").write_text(json.dumps(icon, indent=2) + "\n")
    print(f"  {IOS_ICON.relative_to(ROOT)}")

    print("In-app logo and launch image")
    LOGO_SET.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(LOGO, LOGO_SET / "couchfin-logo.svg")
    print(f"  {LOGO_SET.relative_to(ROOT)}/couchfin-logo.svg")

    print("tvOS app icon layers")
    front = TV / "App Icon.imagestack/Front.imagestacklayer/Content.imageset"
    back = TV / "App Icon.imagestack/Back.imagestacklayer/Content.imageset"
    render(216, 216, front / "front.png", background=False, glyph_scale=1.0)
    render(432, 432, front / "front@2x.png", background=False, glyph_scale=1.0)
    render(400, 240, back / "back.png", background=True, glyph_scale=None)
    render(800, 480, back / "back@2x.png", background=True, glyph_scale=None)

    store_front = TV / "App Icon - App Store.imagestack/Front.imagestacklayer/Content.imageset"
    store_back = TV / "App Icon - App Store.imagestack/Back.imagestacklayer/Content.imageset"
    render(512, 512, store_front / "512.png", background=False, glyph_scale=1.0)
    render(1280, 768, store_back / "1280x768-back.png", background=True, glyph_scale=None)

    print("tvOS static Top Shelf images (shown when the Top Shelf extension has no content)")
    for folder, (w, h) in [("Top Shelf Image.imageset", (1920, 720)), ("Top Shelf Image Wide.imageset", (2320, 720))]:
        base = TV / folder
        render(w, h, base / "top shelf.png", background=True, glyph_scale=0.6)
        render(w, h, base / "top shelf-1.png", background=True, glyph_scale=0.6)
        render(w * 2, h * 2, base / "Untitled-1.png", background=True, glyph_scale=0.6)
        render(w * 2, h * 2, base / "Untitled-2.png", background=True, glyph_scale=0.6)


if __name__ == "__main__":
    main()
