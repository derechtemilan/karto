#!/usr/bin/env python3
"""Sammelt die Lizenztexte aller fremden Bausteine der iPhone-App. Sie stehen in den iOS-Einstellungen unter Karto › Lizenzen.

  scripts/lizenzen.py <Ordner von KartoCore>     nach jeder Änderung an den Abhängigkeiten
"""
import json, pathlib, plistlib, re, subprocess, sys

root = pathlib.Path(__file__).resolve().parent.parent
core = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else root / "../KartoCore").resolve()
meta = json.loads(subprocess.run(["cargo", "metadata", "--locked", "--offline", "--format-version", "1"], cwd=core, check=True, capture_output=True, text=True).stdout)
tree = subprocess.run(["cargo", "tree", "--locked", "--offline", "-e", "normal", "--target", "aarch64-apple-ios", "--prefix", "none", "-f", "{p}"], cwd=core, check=True, capture_output=True, text=True).stdout
used = {tuple(line.split()[:2]) for line in tree.splitlines() if line}
# Was nur beim Bauen läuft, steckt nicht in der App.
proc = {"proc-macro2", "quote", "syn", "heck", "unicode-ident"}
entries, apache = {}, None

short = {"BSD-3-Clause": "BSD", "BSD-3-Clause AND BSD-2-Clause": "BSD", "SIL Open Font License 1.1": "OFL 1.1"}

def add(name, kind, text):
    kind = short.get(kind, kind)
    key = re.sub(r"\s+", " ", text).strip()
    entry = entries.setdefault(key, {"names": [], "license": kind, "text": text.strip()})
    if name not in entry["names"]: entry["names"].append(name)

for package in sorted(meta["packages"], key=lambda p: p["name"]):
    name, folder = package["name"], pathlib.Path(package["manifest_path"]).parent
    if (name, "v" + package["version"]) not in used or name in proc or any("proc-macro" in t["kind"] for t in package["targets"]): continue
    if folder.is_relative_to(core): continue  # eigener Code
    files = {f.name: f for f in folder.iterdir() if f.is_file() and f.name.upper().startswith("LICENSE")}
    if not files:
        sys.exit(f"Kein Lizenztext: {name}")
    apache = apache or next((f for n, f in files.items() if n == "LICENSE-APACHE"), None)
    mit = [n for n in files if n in ("LICENSE-MIT", "LICENSE-MIT.md")]
    chosen = mit[:1] if "MIT" in package["license"] and mit else [n for n in files if n not in ("LICENSE-CC0", "LICENSE-MIT0") ][:1] if "zstd-sys" != name else list(files)
    if name == "constant_time_eq": chosen = ["LICENSE-MIT0"]
    kinds = {"LICENSE-MIT": "MIT", "LICENSE-MIT.md": "MIT", "LICENSE-MIT0": "MIT-0"}
    for n in chosen: add(name, kinds.get(n, package["license"]), files[n].read_text())
    if "LICENSE-UNICODE" in files: add(name, "Unicode 3.0", files["LICENSE-UNICODE"].read_text())
add("SQLite", "Public Domain", "SQLite is in the public domain. https://www.sqlite.org/copyright.html")
for name in ("MathJax", "MingCute"): add(name, "Apache 2.0", apache.read_text())
add("Lora", "SIL Open Font License 1.1", (root / "Mobile/Resources/Fonts/Lora-OFL.txt").read_text())
result = sorted(entries.values(), key=lambda e: e["names"][0].lower())
bundle = root / "Mobile/Resources/Settings.bundle"
def write(name, items):
    (bundle / name).write_bytes(plistlib.dumps({"StringsTable": "Root", "PreferenceSpecifiers": items}))
for language, word in (("de", "Lizenzen"), ("en", "Licenses")):
    (bundle / f"{language}.lproj").mkdir(parents=True, exist_ok=True)
    (bundle / f"{language}.lproj/Root.strings").write_text(f'"Lizenzen" = "{word}";\n')
write("Root.plist", [{"Type": "PSChildPaneSpecifier", "Title": "Lizenzen", "File": "Lizenzen"}])
write("Lizenzen.plist", [{"Type": "PSGroupSpecifier", "Title": ", ".join(e["names"]), "FooterText": e["text"]} for e in result])
print(len(result), "Texte für", sum(len(e["names"]) for e in result), "Bausteine")
for e in result: print(" ", e["license"], "|", ", ".join(e["names"]))
