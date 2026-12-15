#!/usr/bin/env python3
"""Vergleicht zwei Lernabläufe oder zwei Messungen.

  vergleich.py ablauf <Ordner A> <Ordner B>
  vergleich.py tempo <A1,A2,…> <B1,B2,…>     A ist der Maßstab
"""
import difflib, pathlib, statistics, sys

def ablauf(a, b):
    worst = 0
    for name in ("klein", "mittel", "gross"):
        x, y = (pathlib.Path(p, f"{name}.txt").read_text().splitlines() for p in (a, b))
        parts = {}
        for kind, title in (("stapel ", "Zahlen vorher"), ("karte ", "Karten und Knöpfe"), ("zurück ", "Widerrufen"), ("danach ", "Zahlen nachher"), ("c ", "Karten in der Datei"), ("r ", "Antworten in der Datei")):
            p, q = ([l for l in lines if l.startswith(kind)] for lines in (x, y))
            bad = sum(1 for i in range(max(len(p), len(q))) if i >= len(p) or i >= len(q) or p[i] != q[i])
            parts[title] = (bad, len(p)); worst = max(worst, bad)
        print(f"{name:7}", "  ".join(f"{t}: {bad}/{n}" for t, (bad, n) in parts.items()))
        if any(l.startswith("FEHLER") for l in y): print("   ", next(l for l in y if l.startswith("FEHLER")))
    return worst

def werte(files):
    rows = {}
    for f in files.split(","):
        for line in pathlib.Path(f).read_text().splitlines():
            name, what, median, top, runs = line.removeprefix("MESSUNG ").split("|")
            rows.setdefault((name, what), []).append((float(median), float(top)))
    return rows

def tempo(a, b):
    a, b = werte(a), werte(b); bad = 0
    print("| Sammlung | Weg | Maßstab | Neu | Unterschied | Längster Lauf alt/neu | |\n| --- | --- | --- | --- | --- | --- | --- |")
    for key in a:
        if key not in b: continue
        x, y = statistics.median(v[0] for v in a[key]), statistics.median(v[0] for v in b[key])
        unit = " MB" if "(MB)" in key[1] else " ms"
        # Unter 5 ms merkt niemand etwas, unter 5 MB schwankt iOS von allein.
        slow = y > x * 1.1 and y - x > 5
        bad += slow
        print(f"| {key[0]} | {key[1].replace(' (MB)', '')} | {x:.1f}{unit} | {y:.1f}{unit} | {(y / x - 1) * 100:+.0f} % | {max(v[1] for v in a[key]):.0f} / {max(v[1] for v in b[key]):.0f} | {'zu langsam' if slow else 'ok'} |".replace(".", ","))
    print(f"\n{bad} Werte über der Grenze.")
    return bad

sys.exit(1 if {"ablauf": ablauf, "tempo": tempo}[sys.argv[1]](*sys.argv[2:]) else 0)
