"""Draw the extension icons (extension/icons/{16,32,48,128}.png) and the
store listing icon (store/images/store-icon-128.png).

Blue (EasyEDA side, a chip) to amber (Altium side, a footprint), white arrow between.
Original artwork; no third-party logos.

Usage: python store/make_icons.py   (needs Pillow)
"""

from pathlib import Path

from PIL import Image, ImageDraw

OUT = Path(__file__).resolve().parent.parent / "extension" / "icons"
BLUE = (37, 99, 235)
AMBER = (245, 158, 11)
WHITE = (255, 255, 255)
S = 1024  # draw big, scale down


def arrow(d, x0, x1, y, shaft, head):
    """Horizontal arrow from x0 to x1 at height y."""
    hx = x1 - head
    d.polygon([(x0, y - shaft / 2), (hx, y - shaft / 2), (hx, y - head * 0.8), (x1, y),
               (hx, y + head * 0.8), (hx, y + shaft / 2), (x0, y + shaft / 2)], fill=WHITE)


def tile(simple):
    """simple=True keeps only the split and the arrow, for 16/32 px."""
    bg = Image.new("RGBA", (S, S), BLUE + (255,))
    d = ImageDraw.Draw(bg)
    d.rectangle((S / 2, 0, S, S), fill=AMBER + (255,))
    mid = S / 2

    if simple:
        arrow(d, 170, 860, mid, 150, 300)
    else:
        # chip on the blue side
        cx, w, lw = 230, 220, 34
        d.rounded_rectangle((cx - w / 2, mid - w / 2, cx + w / 2, mid + w / 2), 40, outline=WHITE, width=lw)
        for i in (-1, 0, 1):
            y = mid + i * 72
            d.rounded_rectangle((cx - w / 2 - 70, y - 17, cx - w / 2 - 4, y + 17), 10, fill=WHITE)
            d.rounded_rectangle((cx + w / 2 + 4, y - 17, cx + w / 2 + 70, y + 17), 10, fill=WHITE)
        # footprint (two columns of pads) on the amber side
        fx = 800
        for i in (-1, 0, 1):
            y = mid + i * 110
            for x in (fx - 95, fx + 95):
                d.rounded_rectangle((x - 58, y - 30, x + 58, y + 30), 14, fill=WHITE)
        arrow(d, 450, 630, mid, 64, 120)

    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, S - 1, S - 1), radius=S * 0.22, fill=255)
    out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    out.paste(bg, (0, 0), mask)
    return out


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    full, simple = tile(False), tile(True)
    for size in (16, 32, 48, 128):
        src = simple if size <= 32 else full
        # 128 px store icons look best with ~8 px transparent padding
        pad = 8 if size == 128 else 0
        img = src.resize((size - 2 * pad, size - 2 * pad), Image.LANCZOS)
        canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        canvas.paste(img, (pad, pad), img)
        canvas.save(OUT / f"{size}.png")
        print(OUT / f"{size}.png")

    # Store listing icon: 96 px artwork with 16 px transparent padding (Google's guideline)
    store = Path(__file__).resolve().parent / "images" / "store-icon-128.png"
    canvas = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
    art = full.resize((96, 96), Image.LANCZOS)
    canvas.paste(art, (16, 16), art)
    canvas.save(store)
    print(store)


if __name__ == "__main__":
    main()
