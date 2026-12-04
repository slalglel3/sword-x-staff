#!/usr/bin/env python3
"""Generate crisp anime cel-shaded face & emblem textures for Blender GLB models."""

import math
import os
from PIL import Image, ImageDraw


def make_heroine_face(out_path: str) -> None:
    size = 512
    # Warm anime skin base
    img = Image.new("RGBA", (size, size), (253, 228, 214, 255))
    d = ImageDraw.Draw(img)

    # Soft cheek blush (left & right)
    for cx in (148, 364):
        for r in range(38, 4, -2):
            alpha = int(58 * (1.0 - r / 40.0))
            ov = Image.new("RGBA", (size, size), (0, 0, 0, 0))
            od = ImageDraw.Draw(ov)
            od.ellipse([cx - r, 286 - int(r * 0.55), cx + r, 286 + int(r * 0.55)], fill=(255, 130, 145, alpha))
            img = Image.alpha_composite(img, ov)

    d = ImageDraw.Draw(img)

    # Large expressive anime eyes (amber-crimson iris + specular highlights)
    for side, cx in ((-1, 168), (1, 344)):
        cy = 236
        # Sclera white
        d.ellipse([cx - 46, cy - 40, cx + 46, cy + 42], fill=(252, 250, 255, 255))
        # Upper thick dark eyelash curve
        d.arc([cx - 52, cy - 48, cx + 52, cy + 28], start=192, end=348, fill=(42, 22, 34, 255), width=11)
        # Winged outer lash flick
        lash_x = cx + side * 48
        d.polygon([(lash_x - side * 8, cy - 16), (lash_x + side * 14, cy - 26), (lash_x - side * 2, cy - 6)], fill=(42, 22, 34, 255))
        # Deep crimson upper iris
        d.ellipse([cx - 32, cy - 30, cx + 32, cy + 36], fill=(176, 36, 58, 255))
        # Warm golden-amber lower iris crescent
        d.ellipse([cx - 26, cy - 10, cx + 26, cy + 34], fill=(242, 138, 72, 255))
        # Dark pupil
        d.ellipse([cx - 16, cy - 14, cx + 16, cy + 18], fill=(38, 14, 26, 255))
        # Crisp white anime specular highlights
        d.ellipse([cx - 22, cy - 24, cx - 2, cy - 4], fill=(255, 255, 255, 255))
        d.ellipse([cx + 10, cy + 12, cx + 22, cy + 24], fill=(255, 245, 235, 255))
        # Delicate lower lash line
        d.arc([cx - 34, cy + 12, cx + 34, cy + 44], start=25, end=155, fill=(92, 52, 64, 255), width=4)
        # Thin silver-gray eyebrow
        d.arc([cx - 42, cy - 76, cx + 42, cy - 34], start=205, end=335, fill=(132, 126, 148, 255), width=5)

    # Tiny delicate anime nose shadow
    d.polygon([(256, 274), (251, 286), (260, 286)], fill=(232, 184, 168, 255))

    # Cute confident mouth smile
    d.arc([230, 304, 282, 336], start=18, end=162, fill=(172, 74, 86, 255), width=5)

    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    img.save(out_path)
    print(f"Saved heroine face texture: {out_path}")


def make_slime_face(out_path: str, body_rgb=(245, 206, 72), blush_rgb=(255, 135, 110)) -> None:
    size = 256
    img = Image.new("RGBA", (size, size), (*body_rgb, 255))
    d = ImageDraw.Draw(img)
    # Cute happy curved eyes (^ ^) + open smile
    for cx in (84, 172):
        d.arc([cx - 22, 92, cx + 22, 132], start=195, end=345, fill=(48, 28, 24, 255), width=7)
        d.ellipse([cx - 18, 136, cx + 18, 152], fill=(*blush_rgb, 180))
    d.arc([110, 126, 146, 156], start=10, end=170, fill=(48, 28, 24, 255), width=6)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    img.save(out_path)
    print(f"Saved slime face texture: {out_path}")


if __name__ == "__main__":
    base = "/home/slalglel/game/projects/sword-x-staff/raw_assets/textures"
    make_heroine_face(os.path.join(base, "heroine_face.png"))
    make_slime_face(os.path.join(base, "slime_gold_face.png"), (246, 202, 74), (255, 128, 96))
    make_slime_face(os.path.join(base, "slime_amber_face.png"), (240, 136, 56), (255, 92, 82))
    make_slime_face(os.path.join(base, "slime_mint_face.png"), (234, 242, 224), (255, 145, 145))
