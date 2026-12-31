#!/usr/bin/env python3
"""Overnight asset inventory & spec verifier for kays-adv (pure Python + Pillow).

Verifies 256x320 RGBA 4x5 unit sheets, 24x24 node icons, 480x120 backgrounds,
portraits, contact shadow, and .import lossless / no-mipmap settings by reading
files directly (never launches Godot or touches .godot caches).

Exit codes:
  0 = no spec failures (optional/reserved missing assets only produce WARN/missing)
  1 = at least one hard spec failure on an existing or runtime-required asset
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path
from typing import Any

from PIL import Image

CELL_W = 64
CELL_H = 64
COLS = 4
ROWS = 5
SHEET_W = CELL_W * COLS
SHEET_H = CELL_H * ROWS
ANCHOR_X = 32
ANCHOR_Y = 54
FOREGROUND_ALPHA = 40  # matches test_v404_art_headless.gd (a > 0.16 * 255)

# Green fringe thresholds: G > max(R, B) + 12 on foreground pixels is reported as
# green_pixels; dark-green cloak palettes (hero_1) trip this metric without being
# chroma spill, so hard FAIL requires either solid bright neon-green cores or a
# sprite silhouette dominated (>50%) by green.
GREEN_DELTA = 12
GREEN_RATIO_FAIL = 0.50
OPAQUE_NEON_GREEN_FAIL = 50

CORE_HERO_SHEETS = ["hero_1.png", "hero_1_mage.png", "hero_1_archer.png", "hero_2.png"]
CORE_ENEMY_SHEETS = [
    "goblin.png",
    "boss_warden.png",
    "goblin_shield.png",
    "goblin_slinger.png",
    "goblin_warlock.png",
    "goblin_brute.png",
]
EXPECTED_ICONS = [
    "node_town.png",
    "node_battle.png",
    "node_crossroad.png",
    "node_camp.png",
    "node_treasure.png",
    "node_shrine.png",
    "node_boss.png",
    "node_exit.png",
]
EXPECTED_BACKGROUNDS = [
    "bg_town_a.png",
    "bg_town_b.png",
    "bg_forest_1.png",
    "bg_forest_2.png",
    "bg_crossroad.png",
    "bg_cave.png",
]


def parse_import_params(import_path: Path) -> dict[str, str] | None:
    if not import_path.is_file():
        return None
    text = import_path.read_text(encoding="utf-8", errors="replace")
    params: dict[str, str] = {}
    for line in text.splitlines():
        m = re.match(r"^([A-Za-z0-9_/]+)=(.+)$", line.strip())
        if m:
            params[m.group(1)] = m.group(2).strip()
    return params


def check_import(
    png_path: Path, issues: list[str], warnings: list[str], metrics: dict[str, Any]
) -> None:
    params = parse_import_params(Path(str(png_path) + ".import"))
    if params is None:
        metrics["import_exists"] = False
        warnings.append("missing .import file (Godot has not imported this PNG yet; Nearest also set by CanvasItem)")
        return
    metrics["import_exists"] = True
    compress_mode = params.get("compress/mode", "")
    mipmaps = params.get("mipmaps/generate", "").lower()
    metrics["compress_mode"] = compress_mode
    metrics["mipmaps_generate"] = mipmaps
    metrics["fix_alpha_border"] = params.get("process/fix_alpha_border", "")
    if compress_mode not in {"0", "lossless"}:
        issues.append(f"compress/mode={compress_mode!r} is not lossless (expected 0 or lossless)")
    if mipmaps not in {"false", "0"}:
        issues.append(f"mipmaps/generate={mipmaps!r} is not false")
    # Nearest sampling itself lives in project.godot / CanvasItem.texture_filter;
    # mipmaps=false + compress/mode=0 are the .import-side Nearest prerequisites.


def frame_stats(rgba: Image.Image) -> dict[str, Any]:
    px = rgba.load()
    cells: list[dict[str, Any]] = []
    for row in range(ROWS):
        for col in range(COLS):
            x0, y0 = col * CELL_W, row * CELL_H
            min_x, min_y, max_x, max_y = CELL_W, CELL_H, -1, -1
            count = 0
            for y in range(CELL_H):
                for x in range(CELL_W):
                    if px[x0 + x, y0 + y][3] > FOREGROUND_ALPHA:
                        count += 1
                        if x < min_x:
                            min_x = x
                        if x > max_x:
                            max_x = x
                        if y < min_y:
                            min_y = y
                        if y > max_y:
                            max_y = y
            if count > 0:
                cells.append({
                    "row": row,
                    "col": col,
                    "count": count,
                    "bbox": [min_x, min_y, max_x, max_y],
                    "w": max_x - min_x + 1,
                    "h": max_y - min_y + 1,
                    "max_y": max_y,
                    "center_x": round((min_x + max_x) * 0.5, 1),
                })
            else:
                cells.append({
                    "row": row, "col": col, "count": 0, "bbox": None,
                    "w": 0, "h": 0, "max_y": None, "center_x": None,
                })
    return {"cells": cells}


def sheet_green_metrics(rgba: Image.Image) -> dict[str, Any]:
    data = rgba.tobytes()
    fg = 0
    green = 0
    opaque_neon = 0
    for i in range(0, len(data), 4):
        a = data[i + 3]
        if a <= FOREGROUND_ALPHA:
            continue
        fg += 1
        r, g, b = data[i], data[i + 1], data[i + 2]
        if g > max(r, b) + GREEN_DELTA:
            green += 1
        if a >= 250 and g >= 140 and g > max(r, b) + 40:
            opaque_neon += 1
    return {
        "foreground_pixels": fg,
        "green_pixels": green,
        "green_ratio": round(green / max(1, fg), 4),
        "opaque_neon_green": opaque_neon,
    }


def make_item(item_id: str, category: str, rel_path: str) -> dict[str, Any]:
    return {
        "id": item_id,
        "category": category,
        "path": rel_path.replace("\\", "/"),
        "status": "PASS",
        "missing": False,
        "metrics": {},
        "issues": [],
        "warnings": [],
    }


def finalize_item(item: dict[str, Any]) -> dict[str, Any]:
    if item["issues"]:
        item["status"] = "FAIL"
    elif item["warnings"]:
        item["status"] = "WARN"
    else:
        item["status"] = "PASS"
    return item


def check_sheet(root: Path, rel_path: str, required: bool) -> dict[str, Any]:
    item = make_item(f"sheet:{rel_path}", "sheet", rel_path)
    png = root / rel_path
    if not png.is_file():
        item["missing"] = True
        if required:
            item["issues"].append("runtime-referenced sprite sheet is missing")
        else:
            item["warnings"].append("optional sprite sheet not present")
        return finalize_item(item)

    with Image.open(png) as im:
        mode = im.mode
        rgba = im.convert("RGBA")
        size = im.size

    m: dict[str, Any] = item["metrics"]
    m["mode"] = mode
    m["size"] = list(size)
    if mode != "RGBA":
        item["issues"].append(f"mode={mode} (expected RGBA)")
    if size != (SHEET_W, SHEET_H):
        item["issues"].append(f"size={size} (expected {(SHEET_W, SHEET_H)})")
        return finalize_item(item)

    m["corner_alpha"] = rgba.getpixel((0, 0))[3]
    if m["corner_alpha"] >= 13:
        item["issues"].append(f"corner (0,0) alpha={m['corner_alpha']} (background not transparent)")

    stats = frame_stats(rgba)
    m["cells"] = stats["cells"]
    empty = [f"r{c['row']}c{c['col']}" for c in stats["cells"] if c["count"] < 30]
    m["nonempty_cells"] = ROWS * COLS - len(empty)
    if empty:
        item["issues"].append(f"empty/sparse cells (<30 fg px): {', '.join(empty)}")

    row0_max_y = [c["max_y"] for c in stats["cells"] if c["row"] == 0 and c["max_y"] is not None]
    m["row0_max_y"] = row0_max_y
    m["row0_height"] = [
        c["h"] for c in stats["cells"] if c["row"] == 0
    ]
    m["anchor_y_expected"] = ANCHOR_Y
    bad_anchor = [v for v in row0_max_y if abs(v - ANCHOR_Y) > 1]
    if len(row0_max_y) < COLS or bad_anchor:
        item["issues"].append(f"row0 standing foot max_y {row0_max_y} deviates from anchor y={ANCHOR_Y}")

    off_anchor_other = [
        f"r{c['row']}c{c['col']}={c['max_y']}"
        for c in stats["cells"]
        if c["row"] in (1, 2, 3) and c["max_y"] is not None and abs(c["max_y"] - ANCHOR_Y) > 1
    ]
    if off_anchor_other:
        item["warnings"].append("non-idle standing rows off foot anchor: " + ", ".join(off_anchor_other))

    border_touch = [
        f"r{c['row']}c{c['col']}"
        for c in stats["cells"]
        if c["bbox"] and (
            c["bbox"][0] < 1 or c["bbox"][2] > CELL_W - 2
            or c["bbox"][1] < 1 or c["bbox"][3] > CELL_H - 2
        )
    ]
    if border_touch:
        item["warnings"].append("frames touch 64x64 cell border (clipping risk): " + ", ".join(border_touch))

    m.update(sheet_green_metrics(rgba))
    if m["opaque_neon_green"] > OPAQUE_NEON_GREEN_FAIL or m["green_ratio"] > GREEN_RATIO_FAIL:
        item["issues"].append(
            f"chroma-green fringe exceeds threshold (green={m['green_pixels']}, "
            f"ratio={m['green_ratio']:.1%}, opaque_neon_green={m['opaque_neon_green']})"
        )
    elif m["green_pixels"] > 0:
        item["warnings"].append(
            f"G > max(R,B)+{GREEN_DELTA} pixels = {m['green_pixels']} ({m['green_ratio']:.1%} of fg; "
            f"opaque bright green = {m['opaque_neon_green']}). Expected for hero_1 dark-green cloak "
            "palette or hero_2 faint teal AA edge; inspect visually before chroma re-keying."
        )

    check_import(png, item["issues"], item["warnings"], m)
    return finalize_item(item)


def check_simple_png(
    root: Path,
    rel_path: str,
    category: str,
    expected_size: tuple[int, int],
    require_alpha: bool,
) -> dict[str, Any]:
    item = make_item(f"{category}:{rel_path}", category, rel_path)
    png = root / rel_path
    if not png.is_file():
        item["missing"] = True
        item["warnings"].append("missing (soft fallback exists in UI or optional asset)")
        return finalize_item(item)

    with Image.open(png) as im:
        mode = im.mode
        size = im.size
        rgba = im.convert("RGBA")
    m: dict[str, Any] = item["metrics"]
    m["mode"] = mode
    m["size"] = list(size)
    alpha_extrema = rgba.getchannel("A").getextrema()
    m["alpha_extrema"] = list(alpha_extrema)
    if size != expected_size:
        item["issues"].append(f"size={size} (expected {expected_size})")
    if require_alpha and (mode != "RGBA" or alpha_extrema[0] >= 255):
        item["issues"].append(f"expected transparent-capable RGBA, got mode={mode} alpha={alpha_extrema}")
    check_import(png, item["issues"], item["warnings"], m)
    return finalize_item(item)


def check_missing_placeholder(root: Path, rel_path: str, reason: str) -> dict[str, Any]:
    item = make_item(f"missing:{rel_path}", "missing_inventory", rel_path)
    exists = (root / rel_path).exists()
    item["missing"] = not exists
    item["metrics"]["exists"] = exists
    if exists:
        item["warnings"].append(f"path now exists; update inventory note: {reason}")
    else:
        item["warnings"].append(reason)
    return finalize_item(item)


def check_global_nearest(root: Path) -> dict[str, Any]:
    item = make_item("project:default_texture_filter", "project", "project.godot")
    pg = root / "project.godot"
    val = None
    if pg.is_file():
        text = pg.read_text(encoding="utf-8", errors="replace")
        m = re.search(r"^textures/canvas_textures/default_texture_filter\s*=\s*(\d+)", text, re.M)
        if m:
            val = int(m.group(1))
    item["metrics"]["default_texture_filter"] = val
    if val != 0:
        item["warnings"].append(
            f"project.godot default_texture_filter={val} (0=Nearest). PixelUnitSprite/UnitView "
            "explicitly set TEXTURE_FILTER_NEAREST on Sprite2D nodes as well."
        )
    return finalize_item(item)


def run_verification(root: Path) -> dict[str, Any]:
    items: list[dict[str, Any]] = [check_global_nearest(root)]

    hero_dir = root / "assets/battle/heroes"
    enemy_dir = root / "assets/battle/enemies"
    hero_files = set(CORE_HERO_SHEETS)
    if hero_dir.is_dir():
        hero_files.update(p.name for p in hero_dir.glob("*.png"))
    for name in sorted(hero_files):
        items.append(check_sheet(root, f"assets/battle/heroes/{name}", required=True))

    enemy_files = set(CORE_ENEMY_SHEETS)
    if enemy_dir.is_dir():
        enemy_files.update(p.name for p in enemy_dir.glob("*.png"))
    for name in sorted(enemy_files):
        items.append(check_sheet(root, f"assets/battle/enemies/{name}", required=True))

    for name in EXPECTED_ICONS:
        items.append(check_simple_png(
            root, f"assets/dungeon/icons/{name}", "icon", (24, 24), require_alpha=True
        ))
    for name in EXPECTED_BACKGROUNDS:
        items.append(check_simple_png(
            root, f"assets/dungeon/backgrounds/{name}", "background", (480, 120), require_alpha=False
        ))

    items.append(check_simple_png(
        root, "assets/dungeon/portraits/hero_1.png", "portrait", (128, 128), require_alpha=True
    ))
    items.append(check_simple_png(
        root, "assets/dungeon/portraits/mingyue.png", "portrait", (128, 128), require_alpha=True
    ))
    items.append(check_simple_png(
        root, "assets/battle/shadow.png", "shadow", (32, 12), require_alpha=True
    ))

    items.append(check_missing_placeholder(
        root,
        "assets/battle/heroes/mingyue.png",
        "optional alias sheet absent; runtime resolves hero_2 -> res://assets/battle/heroes/hero_2.png "
        "(PixelUnitSprite.sheet_path_for). Portrait is assets/dungeon/portraits/mingyue.png. "
        "Alias PNG intentionally not duplicated.",
    ))
    items.append(check_missing_placeholder(
        root,
        "assets/battle/heroes/hero_2_apology.png",
        "reserved weapon.apology_sheet in data/skills/companions/hero_2.tres (doc: not yet created); "
        "no runtime .gd loads apology_sheet yet.",
    ))
    items.append(check_missing_placeholder(
        root,
        "assets/ui/icons",
        "directory absent; 8 node icons already live and are wired from assets/dungeon/icons/ via "
        "scripts/ui/DungeonMap.gd (ICON_DIR + NODE_ICON_FILES).",
    ))
    items.append(check_missing_placeholder(
        root,
        "assets/env",
        "directory absent; 6 scene backgrounds already live and are wired from "
        "assets/dungeon/backgrounds/ via scripts/ui/DungeonMap.gd (BG_DIR + _bg_banner).",
    ))

    counts = {"PASS": 0, "WARN": 0, "FAIL": 0}
    missing_optional = 0
    for it in items:
        counts[it["status"]] += 1
        if it["missing"] and it["status"] != "FAIL":
            missing_optional += 1
    exit_code = 1 if counts["FAIL"] > 0 else 0
    return {
        "root": str(root.resolve()),
        "summary": {
            "PASS": counts["PASS"],
            "WARN": counts["WARN"],
            "FAIL": counts["FAIL"],
            "missing_optional": missing_optional,
            "total_items": len(items),
            "exit_code": exit_code,
        },
        "runtime_references": {
            "hero_2_sheet": "res://assets/battle/heroes/hero_2.png",
            "mingyue_battle_alias_used": False,
            "mingyue_portrait": "res://assets/dungeon/portraits/mingyue.png",
            "apology_sheet_metadata": "res://assets/battle/heroes/hero_2_apology.png",
            "apology_sheet_loaded_by_gd": False,
            "nearest_note": ".import stores compress/mode and mipmaps/generate; Nearest filter is "
                            "set by project.godot default_texture_filter=0 and Sprite2D.texture_filter.",
        },
        "items": items,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Verify kays-adv sprite/icon/background assets offline.")
    default_root = Path(__file__).resolve().parent.parent
    parser.add_argument("--root", type=Path, default=default_root, help="Project root directory.")
    parser.add_argument("--json", type=Path, default=None, help="Optional path to write JSON report.")
    args = parser.parse_args(argv)

    report = run_verification(args.root.resolve())
    if args.json is not None:
        args.json.parent.mkdir(parents=True, exist_ok=True)
        args.json.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")

    for it in report["items"]:
        status = it["status"]
        tag = " (missing)" if it["missing"] else ""
        rel = it["path"]
        if status == "PASS":
            extra = ""
            m = it["metrics"]
            if it["category"] == "sheet" and "size" in m:
                extra = f"size={m['size']} row0_max_y={m['row0_max_y']} green={m['green_pixels']} compress={m.get('compress_mode')}"
            elif it["category"] in ("icon", "background", "portrait", "shadow") and "size" in m:
                extra = f"mode={m['mode']} size={m['size']} compress={m.get('compress_mode')}"
            print(f"[PASS] {rel} {extra}".rstrip())
        elif status == "WARN":
            print(f"[WARN]{tag} {rel} :: {'; '.join(it['warnings'])}")
        else:
            reasons = it["issues"] + it["warnings"]
            print(f"[FAIL]{tag} {rel} :: {'; '.join(reasons)}")

    s = report["summary"]
    print(
        f"SUMMARY: PASS={s['PASS']} WARN={s['WARN']} FAIL={s['FAIL']} "
        f"(missing_optional={s['missing_optional']}, total={s['total_items']}) -> exit {s['exit_code']}"
    )
    return int(s["exit_code"])


if __name__ == "__main__":
    sys.exit(main())
