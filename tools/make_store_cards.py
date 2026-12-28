#!/usr/bin/env python3
"""Compose the Godot Asset Store images: the gallery cards and the two covers.

    python3 tools/make_store_cards.py            # needs Pillow; fonts from Windows

Reads docs/store/gallery/captions.json and the captures in docs/store/gallery/src/,
writes docs/store/gallery/NN_*.webp and docs/store/covers/{thumbnail,featured}.webp,
all 1920 x 1080. The layout is the one Schematic's store page uses, with PCGODOT's
mint accent, so the two listings read as one family.
"""
import json
import os

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
GALLERY = os.path.join(ROOT, "docs", "store", "gallery")
COVERS = os.path.join(ROOT, "docs", "store", "covers")
FONTS = "C:/Windows/Fonts/"
BOLD, REGULAR = "segoeuib.ttf", "segoeui.ttf"

W, H = 1920, 1080
BACKGROUND = (32, 30, 28)
BORDER = (83, 77, 72)
RULE = (84, 78, 71)
ACCENT = (129, 216, 195)
TITLE = (245, 240, 232)
CAPTION = (200, 193, 183)
BRAND = "PCGODOT"
QUALITY = 92


def font(name, size):
    return ImageFont.truetype(FONTS + name, size)


def load(relative):
    return Image.open(os.path.join(ROOT, relative)).convert("RGBA")


def cover(image, size, anchor=(0.5, 0.5)):
    """Scale `image` to fill `size`, then crop; `anchor` picks which part survives."""
    scale = max(size[0] / image.width, size[1] / image.height)
    if abs(scale - 1.0) > 0.002:
        image = image.resize((max(size[0], round(image.width * scale)), max(size[1], round(image.height * scale))), Image.LANCZOS)
    left = round((image.width - size[0]) * anchor[0])
    top = round((image.height - size[1]) * anchor[1])
    return image.crop((left, top, left + size[0], top + size[1]))


def framed(canvas, image, box, anchor=(0.5, 0.5), radius=12):
    """Paste `image` into `box` with rounded corners and the thin warm border."""
    size = (box[2] - box[0], box[3] - box[1])
    picture = cover(image.convert("RGB"), size, anchor)
    mask = Image.new("L", (size[0] * 4, size[1] * 4), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, size[0] * 4 - 1, size[1] * 4 - 1), radius=radius * 4, fill=255)
    canvas.paste(picture, box[:2], mask.resize(size, Image.LANCZOS))
    # The border is drawn oversized and scaled down so its corners are smooth.
    ring = Image.new("RGBA", (size[0] * 2, size[1] * 2), (0, 0, 0, 0))
    ImageDraw.Draw(ring).rounded_rectangle((1, 1, size[0] * 2 - 2, size[1] * 2 - 2), radius=radius * 2, outline=BORDER + (255,), width=4)
    ring = ring.resize(size, Image.LANCZOS)
    canvas.paste(ring, box[:2], ring)


def rule(pen, y, left, right, accent=100):
    pen.rectangle((left, y, right, y + 1), fill=RULE)
    pen.rectangle((left, y - 1, left + accent, y + 2), fill=ACCENT)


def card(entry):
    canvas = Image.new("RGB", (W, H), BACKGROUND)
    pen = ImageDraw.Draw(canvas)
    framed(canvas, load(entry["src"]), (30, 21, 1890, 889), tuple(entry.get("anchor", (0.5, 0.5))))
    rule(pen, 916, 48, 1872)
    pen.text((48, 976), entry["title"], font=font(BOLD, 48), fill=TITLE, anchor="ls")
    pen.text((48, 1039), entry["caption"], font=font(REGULAR, 30), fill=CAPTION, anchor="ls")
    pen.text((1872, 1039), BRAND, font=font(BOLD, 30), fill=TITLE, anchor="rs")
    return canvas


def chevron(pen, x, y, size=16):
    pen.line(((x - size // 2, y - size), (x + size // 2, y), (x - size // 2, y + size)), fill=ACCENT, width=5, joint="curve")


def hero(entry):
    """The first gallery image: the headline over the steps a graph takes, one panel each."""
    canvas = Image.new("RGB", (W, H), BACKGROUND)
    pen = ImageDraw.Draw(canvas)
    mark = load("docs/store/gallery/src/mark.png")
    mark = mark.resize((round(mark.width * 58 / mark.height), 58), Image.LANCZOS)
    canvas.paste(mark, (58, 32), mark)
    pen.text((58 + mark.width + 22, 75), BRAND, font=font(BOLD, 40), fill=TITLE, anchor="ls")
    pen.text((1860, 72), entry["label"], font=font(REGULAR, 27), fill=CAPTION, anchor="rs")
    pen.rectangle((60, 109, 1860, 110), fill=RULE)
    pen.text((54, 228), entry["headline"], font=font(BOLD, 96), fill=TITLE, anchor="ls")
    pen.text((60, 292), entry["sub"], font=font(REGULAR, 34), fill=CAPTION, anchor="ls")
    steps = entry["steps"]
    gap = 46
    width = (1800 - gap * (len(steps) - 1)) // len(steps)
    top, bottom = 340, 900
    for index, step in enumerate(steps):
        left = 60 + index * (width + gap)
        framed(canvas, load(step["src"]), (left, top, left + width, bottom), tuple(step.get("anchor", (0.5, 0.5))))
        if index:
            chevron(pen, left - gap // 2 + 3, (top + bottom) // 2)
        pen.text((left + 2, 958), str(index + 1), font=font(BOLD, 40), fill=ACCENT, anchor="ls")
        pen.text((left + 40, 958), step["label"], font=font(BOLD, 36), fill=TITLE, anchor="ls")
        pen.text((left + 2, 1004), step["detail"], font=font(REGULAR, 26), fill=CAPTION, anchor="ls")
    pen.rectangle((60, 1044, 174, 1047), fill=ACCENT)
    return canvas


def cover_image(entry, inset=None):
    """Thumbnail and featured image: points turning into a forest, over the logo lockup."""
    canvas = Image.new("RGB", (W, H), BACKGROUND)
    framed(canvas, load(entry["src"]), (33, 20, 1887, 697), tuple(entry.get("anchor", (0.5, 0.0))), radius=14)
    lockup = load("docs/store/gallery/src/lockup.png")
    width = 1250 if inset else 1500
    lockup = lockup.resize((width, round(lockup.height * width / lockup.width)), Image.LANCZOS)
    canvas.paste(lockup, (50, 697 + (H - 697 - lockup.height) // 2), lockup)
    if inset:
        framed(canvas, load(inset["src"]), (1356, 745, 1864, 1031), tuple(inset.get("anchor", (0.5, 0.5))), radius=12)
    return canvas


def save(image, folder, name):
    os.makedirs(folder, exist_ok=True)
    path = os.path.join(folder, name)
    image.save(path, quality=QUALITY, method=6)
    print(os.path.relpath(path, ROOT))


if __name__ == "__main__":
    with open(os.path.join(GALLERY, "captions.json"), encoding="utf-8") as handle:
        listing = json.load(handle)
    save(hero(listing["hero"]), GALLERY, listing["hero"]["file"])
    for item in listing["cards"]:
        save(card(item), GALLERY, item["file"])
    save(cover_image(listing["cover"]), COVERS, "thumbnail.webp")
    save(cover_image(listing["cover"], listing["cover"]["inset"]), COVERS, "featured.webp")
