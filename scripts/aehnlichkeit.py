#!/usr/bin/env python3
"""Sucht gleiche Codestücke in KartoCore und Ankis Kern. Namen und Zahlen werden vereinheitlicht, damit Umbenennen nicht hilft.

  aehnlichkeit.py <KartoCore/src> <anki/rslib/src> [Länge in Wörtern]
"""
import pathlib, re, sys
KEEP = set("as break const continue else enum false fn for if impl in let loop match mod move mut pub ref return self Self static struct super trait true type unsafe use where while Some None Ok Err Option Result Vec HashMap String".split())
WORD = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])\'|[A-Za-z_]\w*|\d[\w.]*|\S', re.S)
def words(text, names):
    out = []
    for m in WORD.finditer(text):
        t = m.group()
        if t.startswith(("//", "/*")): continue
        if not names: t = "S" if t[0] == '"' else t if t in KEEP or not (t[0].isalnum() or t[0] == "_") else "N" if t[0].isdigit() else "x"
        out.append((t, text.count("\n", 0, m.start()) + 1))
    return out
def load(root, names):
    files = {}
    for p in sorted(pathlib.Path(root).rglob("*.rs")):
        text = p.read_text()
        files[str(p.relative_to(root))] = words(text.split("#[cfg(test)]\nmod test")[0], names)
    return files
def search(a, b, n):
    seen = {}
    for f, w in b.items():
        for i in range(len(w) - n + 1): seen.setdefault(tuple(t for t, _ in w[i:i + n]), (f, i))
    hits, total = [], 0
    for f, w in a.items():
        i = 0
        while i <= len(w) - n:
            at = seen.get(tuple(t for t, _ in w[i:i + n]))
            if not at: i += 1; continue
            g, j = at; k = n
            while i + k < len(w) and j + k < len(b[g]) and w[i + k][0] == b[g][j + k][0]: k += 1
            hits.append((k, f, w[i][1], g, b[g][j][1])); total += k; i += k
    return sorted(hits, reverse=True), total
a, b, n = sys.argv[1], sys.argv[2], int(sys.argv[3]) if len(sys.argv) > 3 else 40
for names, title in ((True, "Wörtlich gleich"), (False, "Gleich gebaut, Namen egal")):
    x, y = load(a, names), load(b, names); size = sum(map(len, x.values()))
    hits, total = search(x, y, n if not names else n // 2)
    print(f"{title}: {len(hits)} Stellen, {total} von {size} Wörtern ({100 * total / size:.1f} %)")
    for k, f, l, g, m in hits[:8]: print(f"  {k} Wörter  {f}:{l}  =  {g}:{m}")
