#!/usr/bin/env python3
"""Extract & defringe 2.5D character, weapon, wing, slime, and boss sprites via concept-asset CLI."""

import os
import subprocess
import numpy as np
from PIL import Image

BRAIN_DIR = "/home/slalglel/.gemini/antigravity-cli/brain/ee15c654-c9d5-4dd0-8e53-27bcd12d0715"
RAW_DIR = "/home/slalglel/game/projects/sword-x-staff/raw_assets"
SPRITE_DIR = "/home/slalglel/game/projects/sword-x-staff/godot_project/assets/sprites"
CONCEPT_ASSET = "/home/slalglel/.local/bin/concept-asset"


def run_extract_backdrop(src: str, dst: str, thresh: int = 24, defringe: int = 2) -> None:
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    res = subprocess.run(
        [
            CONCEPT_ASSET,
            "extract-backdrop",
            src,
            dst,
            "--bg-threshold",
            str(thresh),
            "--pad",
            "8",
            "--defringe-radius",
            str(defringe),
        ],
        capture_output=True,
        text=True,
    )
    if res.returncode != 0:
        raise RuntimeError(f"extract-backdrop failed for {src}: {res.stderr}")


def pad_bottom_center(img_path: str, canvas_size: int = 512, bottom_margin: int = 12) -> None:
    im = Image.open(img_path).convert("RGBA")
    bbox = im.getbbox()
    if bbox:
        im = im.crop(bbox)
    w, h = im.size
    max_dim = canvas_size - bottom_margin * 2
    scale = min(float(max_dim) / max(w, 1), float(max_dim) / max(h, 1))
    nw, nh = max(1, int(round(w * scale))), max(1, int(round(h * scale)))
    im_rs = im.resize((nw, nh), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (canvas_size, canvas_size), (0, 0, 0, 0))
    px = (canvas_size - nw) // 2
    py = canvas_size - bottom_margin - nh
    canvas.paste(im_rs, (px, py), im_rs)
    canvas.save(img_path)


def extract_heroine_and_monsters() -> None:
    tmp_dir = os.path.join(RAW_DIR, "sprites_25d")
    os.makedirs(tmp_dir, exist_ok=True)

    # 1. Heroine front & back
    for key, src_name in (
        ("heroine_front", "heroine_2d_front_1796350801752.jpg"),
        ("heroine_back", "heroine_2d_back_1796350835035.jpg"),
    ):
        src_jpg = os.path.join(BRAIN_DIR, src_name)
        raw_png = os.path.join(tmp_dir, f"{key}_raw.png")
        Image.open(src_jpg).convert("RGBA").save(raw_png)
        out_png = os.path.join(SPRITE_DIR, f"{key}.png")
        run_extract_backdrop(raw_png, out_png, thresh=24, defringe=2)
        pad_bottom_center(out_png, 512, bottom_margin=10)

    # 2. Monsters 2x2 sheet
    msheet = Image.open(os.path.join(BRAIN_DIR, "monsters_2d_sheet_1796350812038.jpg")).convert("RGBA")
    mw, mh = msheet.size
    quads = [
        ("slime_mini", 0, 0, mw // 2, mh // 2),
        ("slime_amber", mw // 2, 0, mw, mh // 2),
        ("slime_king", 0, mh // 2, mw // 2, mh),
        ("boss_arachnid", mw // 2, mh // 2, mw, mh),
    ]
    for name, x0, y0, x1, y1 in quads:
        raw_q = os.path.join(tmp_dir, f"{name}_raw.png")
        msheet.crop((x0, y0, x1, y1)).save(raw_q)
        out_png = os.path.join(SPRITE_DIR, f"{name}.png")
        run_extract_backdrop(raw_q, out_png, thresh=24, defringe=2)
        pad_bottom_center(out_png, 512 if name == "boss_arachnid" else 384, bottom_margin=10)


def extract_clean_held_weapons() -> None:
    """Slice & extract crisp halo-free 2D sprites for held weapons & back wings from the #D8E0EA sheet."""
    w_out = os.path.join(SPRITE_DIR, "weapons")
    tmp_dir = os.path.join(RAW_DIR, "sprites_25d")
    os.makedirs(w_out, exist_ok=True)
    os.makedirs(tmp_dir, exist_ok=True)

    wsheet = Image.open(os.path.join(BRAIN_DIR, "weapons_wings_25d_sheet_1796351015505.jpg")).convert("RGBA")
    sw, sh = wsheet.size
    cw, ch = sw / 4.0, sh / 2.0

    grid_names = [
        ["axe_iron", "staff_crimson", "staff_azure", "staff_gold"],
        ["sword_astral", "wings_demon", "wings_seraph", None],
    ]
    for r in range(2):
        for c in range(4):
            name = grid_names[r][c]
            if not name:
                continue
            x0, y0 = int(round(c * cw)), int(round(r * ch))
            x1, y1 = int(round((c + 1) * cw)), int(round((r + 1) * ch))
            raw_tile = os.path.join(tmp_dir, f"{name}_raw.png")
            wsheet.crop((x0, y0, x1, y1)).save(raw_tile)
            dst = os.path.join(w_out, f"{name}.png")
            run_extract_backdrop(raw_tile, dst, thresh=24, defringe=2)

            im = Image.open(dst).convert("RGBA")
            bbox = im.getbbox()
            if bbox:
                im = im.crop(bbox)
            iw, ih = im.size
            sc = min(240.0 / max(iw, 1), 240.0 / max(ih, 1))
            nw, nh = max(1, int(round(iw * sc))), max(1, int(round(ih * sc)))
            im_rs = im.resize((nw, nh), Image.Resampling.LANCZOS)
            sq = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
            sq.paste(im_rs, ((256 - nw) // 2, (256 - nh) // 2), im_rs)
            sq.save(dst)
    print("Extracted all 2.5D hero/monster/weapon/wing sprites cleanly into", SPRITE_DIR)


if __name__ == "__main__":
    extract_heroine_and_monsters()
    extract_clean_held_weapons()
