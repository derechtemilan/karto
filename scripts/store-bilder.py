#!/usr/bin/env python3
"""Setzt die Bilder für den App Store zusammen: iPhone-Rahmen vor der Landschaft der Website, 1320 × 2868 für 6,9 Zoll
und 1284 × 2778 für 6,5 Zoll.

Quellen liegen in AppStore/quellen: Aufnahmen roh-<de|en>-<1…5>.png vom iPhone 18 Pro mit der Beispielsammlung
(Vergleich/Beispielsammlung.swift), iphone-rahmen.png und die Landschaften. Braucht Pillow.
"""
import pathlib
from PIL import Image, ImageDraw, ImageFilter, ImageFont

root = pathlib.Path(__file__).resolve().parent.parent
source, size = root / "AppStore/quellen", (1320, 2868)
texts = {
    "de": ["Lerne, was\nheute dran ist", "Frage, Antwort,\nnächste Karte", "Rechtzeitig fit\nfür die Prüfung", "Sieh, wie du\nvorankommst", "Auch abends\nangenehm"],
    "en": ["Study what’s\ndue today", "Question, answer,\nnext card", "Ready in time\nfor your exam", "See how far\nyou’ve come", "Easy on your\neyes at night"],
}
frame = Image.open(source / "iphone-rahmen.png").convert("RGBA")
day, night = (Image.open(source / f"landschaft-{n}.webp").convert("RGB") for n in ("tag", "nacht"))
font = ImageFont.truetype(str(root / "Mobile/Resources/Fonts/Lora-Bold.ttf"), 136)

def phone(shot):
    """Aufnahme 1206 × 2622 unter den Rahmen legen. Die Ecken verschwinden hinter dem schwarzen Rand."""
    whole, mask = Image.new("RGBA", frame.size), Image.new("L", shot.size)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, shot.width - 1, shot.height - 1), 170, fill=255)
    whole.paste(shot, (72, 69), mask)
    return Image.alpha_composite(whole, frame)

for language, lines in texts.items():
    (root / "AppStore" / language).mkdir(parents=True, exist_ok=True)
    for i, text in enumerate(lines):
        dark = i == 4
        # Die vier Tagbilder ergeben nebeneinander eine durchgehende Landschaft.
        canvas = (night.crop((540, 0, 1860, 2868)) if dark else day.crop((i * 1320, 0, (i + 1) * 1320, 2868))).convert("RGBA")
        device = phone(Image.open(source / f"roh-{language}-{i + 1}.png").convert("RGB"))
        width = 1040; device = device.resize((width, round(device.height * width / device.width)), Image.LANCZOS)
        x, y = (size[0] - width) // 2, 640
        shadow = Image.new("RGBA", size)
        shadow.paste((6, 40, 30, 120), (x + 10, y + 50), device.getchannel("A"))
        canvas = Image.alpha_composite(canvas, shadow.filter(ImageFilter.GaussianBlur(45)))
        canvas.alpha_composite(device, (x, y))
        draw = ImageDraw.Draw(canvas)
        draw.multiline_text((size[0] / 2, 360), text, font=font, fill="#ffffff" if dark else "#0e4432", anchor="mm", align="center", spacing=18)
        done = canvas.convert("RGB")
        done.save(root / "AppStore" / language / f"{i + 1}.png", optimize=True)
        # Für das Feld „6,5 Zoll“ in App Store Connect: 1284 × 2778, oben und unten fallen je sechs Pixel weg.
        small = done.resize((1284, 2790), Image.LANCZOS).crop((0, 6, 1284, 2784))
        folder = root / "AppStore" / f"{language}-6,5-Zoll"; folder.mkdir(exist_ok=True)
        small.save(folder / f"{i + 1}.png", optimize=True)
