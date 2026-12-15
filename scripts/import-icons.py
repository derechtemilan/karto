#!/usr/bin/env python3
"""Übernimmt MingCute-Icons in den Asset-Katalog.

Aufruf: npm pack mingcute_icon && tar xzf mingcute_icon-*.tgz
        scripts/import-icons.py package/svg
Die Namen müssen zu `Glyph` in App/Design/Palette.swift passen.
"""
import json, pathlib, re, shutil, sys

root = pathlib.Path(__file__).resolve().parent.parent
source = {p.stem: p for p in pathlib.Path(sys.argv[1]).rglob("*.svg")}
source |= {p.stem: p for p in (root / "scripts/icons").glob("*.svg")}  # Eigene Ergänzungen
target = root / "App/Resources/Assets.xcassets/Icons"
theme = (root / "App/Design/Palette.swift").read_text()
block = theme[theme.index("enum Glyph"):theme.index("func name(filled")]
cases = ", ".join(re.findall(r"^\s*case (.+)$", block, re.M)).split(", ")
names = [c.split("=")[1].strip(' "') if "=" in c else c.strip() for c in cases]

shutil.rmtree(target, ignore_errors=True)
target.mkdir(parents=True)
(target / "Contents.json").write_text(json.dumps({"info": {"author": "xcode", "version": 1}, "properties": {"provides-namespace": True}}))
for name in names:
    for style in ("line", "fill"):
        folder = target / f"{name}_{style}.imageset"
        folder.mkdir()
        shutil.copy(source[f"{name}_{style}"], folder / "icon.svg")
        (folder / "Contents.json").write_text(json.dumps({
            "images": [{"filename": "icon.svg", "idiom": "universal"}],
            "info": {"author": "xcode", "version": 1},
            "properties": {"preserves-vector-representation": True, "template-rendering-intent": "template"}}))
print(f"{len(names)} Icons")
