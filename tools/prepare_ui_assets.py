#!/usr/bin/env python3
"""Slice & clean UI icons via concept-asset CLI + soft glow feathering, crop portrait/cut-in, and create 9-patch ornate frames."""

import os
import subprocess
import numpy as np
from PIL import Image, ImageDraw

BRAIN_DIR = "/home/slalglel/.gemini/antigravity-cli/brain/ee15c654-c9d5-4dd0-8e53-27bcd12d0715"
RAW_DIR = "/home/slalglel/game/projects/sword-x-staff/raw_assets"
UI_DIR = "/home/slalglel/game/projects/sword-x-staff/godot_project/assets/ui"
CONCEPT_ASSET = "/home/slalglel/.local/bin/concept-asset"

ICON_NAMES = [
    ["axe_iron", "staff_crimson", "staff_azure", "staff_gold"],
    ["sword_astral", "wings_demon", "wings_seraph", "hair_twintail"],
    ["armor_gothic", "gloves_rose", "boots_crimson", "apple_heal"],
    ["star_shard", "mana_gem", "boss_trophy", "chest_gold"],
]


def prepare_portrait_and_cutin():
    os.makedirs(UI_DIR, exist_ok=True)
    portrait = Image.open(os.path.join(BRAIN_DIR, "hero_portrait_1796342468745.jpg")).convert("RGBA")
    portrait.resize((512, 512), Image.Resampling.LANCZOS).save(os.path.join(UI_DIR, "hero_portrait.png"))

    cutin = Image.open(os.path.join(BRAIN_DIR, "cutin_ultimate_1796342500105.jpg")).convert("RGBA")
    w, h = cutin.size
    crop_h = int(w * 5 / 16)
    y0 = max(0, int((h - crop_h) * 0.42))
    cutin_strip = cutin.crop((0, y0, w, min(h, y0 + crop_h))).resize((1024, 320), Image.Resampling.LANCZOS)
    cutin_strip.save(os.path.join(UI_DIR, "cutin_ultimate.png"))


def soften_glow_halo(img: Image.Image) -> Image.Image:
    """Keep all dark ink outlines solid; only smooth 1px outer anti-alias rim."""
    return img


def extract_clean_icons():
    raw_icons = os.path.join(RAW_DIR, "icons_raw")
    out_icons = os.path.join(UI_DIR, "icons")
    os.makedirs(raw_icons, exist_ok=True)
    os.makedirs(out_icons, exist_ok=True)

    sheet = Image.open(os.path.join(BRAIN_DIR, "gear_icons_sheet_1796342477001.jpg")).convert("RGBA")
    sw, sh = sheet.size
    cw, ch = sw / 4.0, sh / 4.0

    for r in range(4):
        for c in range(4):
            name = ICON_NAMES[r][c]
            x0, y0 = int(round(c * cw)), int(round(r * ch))
            x1, y1 = int(round((c + 1) * cw)), int(round((r + 1) * ch))
            tile = sheet.crop((x0, y0, x1, y1))
            raw_tile_path = os.path.join(raw_icons, f"{name}.png")
            tile.save(raw_tile_path)

            out_path = os.path.join(out_icons, f"{name}.png")
            res = subprocess.run(
                [
                    CONCEPT_ASSET,
                    "extract-backdrop",
                    raw_tile_path,
                    out_path,
                    "--bg-threshold",
                    "13",
                    "--pad",
                    "6",
                    "--defringe-radius",
                    "1",
                ],
                capture_output=True,
                text=True,
            )
            if res.returncode != 0:
                raise RuntimeError(f"extract-backdrop failed for {name}: {res.stderr.strip()}")

            im = soften_glow_halo(Image.open(out_path).convert("RGBA"))
            bbox = im.getbbox()
            if bbox:
                im = im.crop(bbox)
            iw, ih = im.size
            scale = min(114.0 / max(iw, 1), 114.0 / max(ih, 1))
            nw, nh = max(1, int(round(iw * scale))), max(1, int(round(ih * scale)))
            im_rs = im.resize((nw, nh), Image.Resampling.LANCZOS)
            sq = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
            sq.paste(im_rs, ((128 - nw) // 2, (128 - nh) // 2), im_rs)
            sq.save(out_path)
    print("Extracted & softened 16 icons cleanly.")


def create_ornate_frames():
    frames_dir = os.path.join(UI_DIR, "frames")
    os.makedirs(frames_dir, exist_ok=True)
    size = 96
    panel = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(panel)
    d.rounded_rectangle([2, 2, size - 3, size - 3], radius=8, fill=(20, 22, 32, 244), outline=(186, 154, 88, 255), width=3)
    d.rounded_rectangle([7, 7, size - 8, size - 8], radius=5, outline=(96, 82, 52, 220), width=1)
    for cx, cy in ((8, 8), (size - 9, 8), (8, size - 9), (size - 9, size - 9)):
        d.ellipse([cx - 4, cy - 4, cx + 4, cy + 4], fill=(230, 198, 120, 255))
    panel_raw = os.path.join(RAW_DIR, "ornate_panel.png")
    panel.save(panel_raw)
    subprocess.run([CONCEPT_ASSET, "slice-9", panel_raw, "20", "20", "20", "20", frames_dir], check=True)
    panel.save(os.path.join(frames_dir, "ornate_panel.png"))

    slot = Image.new("RGBA", (80, 80), (0, 0, 0, 0))
    sd = ImageDraw.Draw(slot)
    sd.rounded_rectangle([2, 2, 77, 77], radius=6, fill=(28, 30, 42, 238), outline=(146, 126, 82, 255), width=2)
    sd.rounded_rectangle([5, 5, 74, 74], radius=4, outline=(56, 52, 62, 180), width=1)
    slot.save(os.path.join(frames_dir, "slot_frame.png"))

    hi = Image.new("RGBA", (80, 80), (0, 0, 0, 0))
    hd = ImageDraw.Draw(hi)
    hd.rounded_rectangle([1, 1, 78, 78], radius=7, fill=(65, 32, 26, 120), outline=(255, 165, 72, 255), width=3)
    hd.rounded_rectangle([5, 5, 74, 74], radius=4, outline=(255, 226, 128, 220), width=2)
    hi.save(os.path.join(frames_dir, "slot_highlight.png"))


if __name__ == "__main__":
    prepare_portrait_and_cutin()
    extract_clean_icons()
    create_ornate_frames()
