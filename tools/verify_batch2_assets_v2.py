#!/usr/bin/env python3
"""Batch-2 read-only asset gap & batch-1 spec verifier for kays-adv.

Uses Python + Pillow only. Default behavior is a pure dry-run audit: it never
launches Godot, never creates directories, and never writes PNG/.import/cache files.
Missing planned assets and present-but-unwired assets are WARN, not FAIL, so the
current repository exits 0 while gaps remain explicit.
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
SHEET_SIZE = (CELL_W * COLS, CELL_H * ROWS)
FOOT_X = 32
FOOT_Y = 54
FOREGROUND_ALPHA = 40
GREEN_DELTA = 12
GREEN_RATIO_FAIL = 0.50
OPAQUE_NEON_GREEN_FAIL = 50

HALFBODY_DIR = "assets/battle/halfbody"
LIGHTING_DIR = "assets/dungeon/lighting"
TALENT_ICON_DIR = "assets/ui/talent_icons"

HALFBODY_NAMES = [
    "hero_1.png",
    "hero_1_mage.png",
    "hero_1_archer.png",
    "hero_2.png",
    "hero_2_apology.png",
]
LIGHTING_SPECS = {
    "darkness_vignette.png": (320, 180),
    "torch_halo.png": (128, 128),
}
EXPECTED_TALENT_IDS = [
    "tal_root_hp", "tal_root_atk",
    "tal_war_hp", "tal_war_atk", "tal_war_master",
    "tal_mag_atk", "tal_mag_spd", "tal_mag_master",
    "tal_arc_crit", "tal_arc_spd", "tal_arc_master",
]
CORE_HERO_SHEETS = ["hero_1.png", "hero_1_mage.png", "hero_1_archer.png", "hero_2.png", "hero_2_apology.png"]
CORE_ENEMY_SHEETS = [
    "goblin.png", "goblin_shield.png", "goblin_slinger.png",
    "goblin_warlock.png", "goblin_brute.png", "boss_warden.png",
]
NODE_ICON_NAMES = [
    "node_town.png", "node_battle.png", "node_crossroad.png", "node_camp.png",
    "node_treasure.png", "node_shrine.png", "node_boss.png", "node_exit.png",
]
BACKGROUND_NAMES = [
    "bg_town_a.png", "bg_town_b.png", "bg_forest_1.png",
    "bg_forest_2.png", "bg_crossroad.png", "bg_cave.png",
]
PORTRAIT_NAMES = ["hero_1.png", "mingyue.png"]


class TextIndex:
    def __init__(self, root: Path) -> None:
        self.root = root
        self._cache: dict[str, str] = {}

    def read(self, rel_path: str) -> str:
        if rel_path not in self._cache:
            p = self.root / rel_path
            self._cache[rel_path] = p.read_text(encoding="utf-8", errors="replace") if p.is_file() else ""
        return self._cache[rel_path]

    def script_hits(self, needle: str, only: tuple[str, ...] = ()) -> list[str]:
        hits: list[str] = []
        scripts_dir = self.root / "scripts"
        paths = [scripts_dir / rel for rel in only] if only else sorted(scripts_dir.rglob("*.gd")) if scripts_dir.is_dir() else []
        for p in paths:
            if not p.is_file():
                continue
            rel = p.relative_to(self.root).as_posix()
            for lineno, line in enumerate(self.read(rel).splitlines(), start=1):
                if needle in line:
                    hits.append(f"{rel}:{lineno}")
        return hits

    def line_in(self, rel_path: str, needle: str) -> str | None:
        for lineno, line in enumerate(self.read(rel_path).splitlines(), start=1):
            if needle in line:
                return f"{rel_path}:{lineno}"
        return None


def parse_import_params(import_path: Path) -> dict[str, str] | None:
    if not import_path.is_file():
        return None
    params: dict[str, str] = {}
    for line in import_path.read_text(encoding="utf-8", errors="replace").splitlines():
        m = re.match(r"^([A-Za-z0-9_/]+)=(.+)$", line.strip())
        if m:
            params[m.group(1)] = m.group(2).strip()
    return params


def check_import(png: Path, item: dict[str, Any]) -> None:
    params = parse_import_params(Path(str(png) + ".import"))
    m = item["metrics"]
    if params is None:
        m["import_exists"] = False
        item["warnings"].append("missing .import sidecar (Godot import has not run yet)")
        return
    m["import_exists"] = True
    compress = params.get("compress/mode", "")
    mipmaps = params.get("mipmaps/generate", "").lower()
    m["compress_mode"] = compress
    m["mipmaps_generate"] = mipmaps
    m["fix_alpha_border"] = params.get("process/fix_alpha_border", "")
    if not compress:
        item["warnings"].append("compress/mode absent from .import")
    elif compress not in {"0", "lossless"}:
        item["issues"].append(f"compress/mode={compress!r}, expected 0/lossless")
    if not mipmaps:
        item["warnings"].append("mipmaps/generate absent from .import")
    elif mipmaps not in {"false", "0"}:
        item["issues"].append(f"mipmaps/generate={mipmaps!r}, expected false")


def alpha_bbox(rgba: Image.Image, threshold: int = FOREGROUND_ALPHA) -> tuple[int, int, int, int] | None:
    mask = rgba.getchannel("A").point(lambda a: 255 if a > threshold else 0)
    bb = mask.getbbox()
    if bb is None:
        return None
    return (bb[0], bb[1], bb[2] - 1, bb[3] - 1)


def mean_alpha(rgba: Image.Image, box: tuple[int, int, int, int]) -> float:
    crop = rgba.crop(box).getchannel("A")
    hist = crop.histogram()
    total = sum(hist)
    return round(sum(i * n for i, n in enumerate(hist)) / max(1, total), 2)


def green_metrics(rgba: Image.Image) -> dict[str, Any]:
    data = rgba.tobytes()
    fg = green = opaque_neon = 0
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


def make_item(
    item_id: str,
    category: str,
    rel_path: str,
    runtime_wired: bool,
    code_refs: list[str],
    planned: bool,
) -> dict[str, Any]:
    return {
        "id": item_id,
        "category": category,
        "path": rel_path,
        "planned": planned,
        "file_exists": False,
        "missing": True,
        "runtime_wired": runtime_wired,
        "disposition": "unknown",
        "code_refs": code_refs,
        "metrics": {},
        "issues": [],
        "warnings": [],
        "status": "WARN",
    }


def finalize(item: dict[str, Any], required: bool) -> dict[str, Any]:
    if not item["file_exists"]:
        if item["runtime_wired"]:
            item["disposition"] = "code_ref_missing_file"
            item["issues"].append("runtime code references this asset/path, but PNG file is missing")
        elif required:
            item["disposition"] = "required_file_missing"
            item["issues"].append("required batch-1 PNG file is missing")
        else:
            item["disposition"] = "file_missing_unwired"
            item["warnings"].append("planned PNG missing and no runtime loader path reference found (asset-generation gap)")
    else:
        item["disposition"] = "present_wired" if item["runtime_wired"] else "present_unwired"
        if not item["runtime_wired"]:
            item["warnings"].append("PNG exists on disk, but runtime loader path reference is absent (unwired asset)")
    if item["issues"]:
        item["status"] = "FAIL"
    elif item["warnings"]:
        item["status"] = "WARN"
    else:
        item["status"] = "PASS"
    return item


def load_rgba(png: Path) -> tuple[str, tuple[int, int], Image.Image]:
    with Image.open(png) as im:
        mode = im.mode
        size = im.size
        rgba = im.convert("RGBA")
    return mode, size, rgba


def check_sheet(root: Path, rel_path: str, wired: bool, refs: list[str]) -> dict[str, Any]:
    item = make_item(f"batch1:{rel_path}", "batch1_sheet", rel_path, wired, refs, planned=False)
    png = root / rel_path
    item["file_exists"] = png.is_file()
    item["missing"] = not item["file_exists"]
    if not item["file_exists"]:
        return finalize(item, required=True)

    mode, size, rgba = load_rgba(png)
    m = item["metrics"]
    m["mode"] = mode
    m["size"] = list(size)
    if mode != "RGBA":
        item["issues"].append(f"mode={mode}, expected RGBA")
    if size != SHEET_SIZE:
        item["issues"].append(f"size={size}, expected {SHEET_SIZE}")
        check_import(png, item)
        return finalize(item, required=True)

    m["corner_alpha"] = [rgba.getpixel(pt)[3] for pt in ((0, 0), (255, 0), (0, 319), (255, 319))]
    if max(m["corner_alpha"]) >= 13:
        item["issues"].append(f"corner alpha not transparent: {m['corner_alpha']}")

    cells: list[dict[str, Any]] = []
    px = rgba.load()
    for r in range(ROWS):
        for c in range(COLS):
            x0, y0 = c * CELL_W, r * CELL_H
            min_x, min_y, max_x, max_y = CELL_W, CELL_H, -1, -1
            count = 0
            for y in range(CELL_H):
                for x in range(CELL_W):
                    if px[x0 + x, y0 + y][3] > FOREGROUND_ALPHA:
                        count += 1
                        min_x, min_y = min(min_x, x), min(min_y, y)
                        max_x, max_y = max(max_x, x), max(max_y, y)
            cells.append({
                "row": r, "col": c, "count": count,
                "max_y": max_y if count else None,
                "w": (max_x - min_x + 1) if count else 0,
                "h": (max_y - min_y + 1) if count else 0,
                "min_y": min_y if count else None,
            })
    empty = [f"r{c['row']}c{c['col']}" for c in cells if c["count"] < 30]
    m["nonempty_cells"] = ROWS * COLS - len(empty)
    if empty:
        item["issues"].append(f"empty/sparse cells (<30 fg px): {', '.join(empty)}")

    row0_max_y = [c["max_y"] for c in cells if c["row"] == 0]
    m["row0_max_y"] = row0_max_y
    m["row0_height"] = [c["h"] for c in cells if c["row"] == 0]
    if any(v is None or abs(v - FOOT_Y) > 1 for v in row0_max_y):
        item["issues"].append(f"row0 foot max_y {row0_max_y} deviates from anchor y={FOOT_Y} by >1")

    off_rows = [f"r{c['row']}c{c['col']}={c['max_y']}" for c in cells if c["row"] in (1, 2, 3) and c["max_y"] is not None and abs(c["max_y"] - FOOT_Y) > 1]
    m["off_anchor_rows_1_3"] = off_rows
    if off_rows:
        item["warnings"].append("non-idle standing rows off foot y=54±1: " + ", ".join(off_rows))

    dead = cells[ROWS * COLS - 1]
    m["row4c3_wh"] = [dead["w"], dead["h"]]
    if dead["count"] >= 30 and dead["w"] <= dead["h"]:
        item["issues"].append(f"row4c3 death frame not horizontal: w={dead['w']} <= h={dead['h']}")

    m.update(green_metrics(rgba))
    if m["opaque_neon_green"] > OPAQUE_NEON_GREEN_FAIL or m["green_ratio"] > GREEN_RATIO_FAIL:
        item["issues"].append(f"chroma-green fringe accident: opaque_neon={m['opaque_neon_green']}, ratio={m['green_ratio']:.1%}")
    elif m["green_pixels"] > 0:
        item["warnings"].append(
            f"G>max(R,B)+{GREEN_DELTA} pixels={m['green_pixels']} ({m['green_ratio']:.1%} fg; "
            f"opaque bright green={m['opaque_neon_green']}; cloak/teal palette or faint AA edge, check visually)"
        )

    check_import(png, item)
    return finalize(item, required=True)


def check_simple_batch1(
    root: Path,
    rel_path: str,
    category: str,
    expected_size: tuple[int, int],
    require_rgba_alpha: bool,
    wired: bool,
    refs: list[str],
) -> dict[str, Any]:
    item = make_item(f"{category}:{rel_path}", category, rel_path, wired, refs, planned=False)
    png = root / rel_path
    item["file_exists"] = png.is_file()
    item["missing"] = not item["file_exists"]
    if not item["file_exists"]:
        return finalize(item, required=True)

    mode, size, rgba = load_rgba(png)
    m: dict[str, Any] = item["metrics"]
    m["mode"] = mode
    m["size"] = list(size)
    m["alpha_extrema"] = list(rgba.getchannel("A").getextrema())
    m["fg_bbox"] = list(alpha_bbox(rgba)) if alpha_bbox(rgba) else None
    if size != expected_size:
        item["issues"].append(f"size={size}, expected {expected_size}")
    if require_rgba_alpha and (mode != "RGBA" or m["alpha_extrema"][0] >= 255):
        item["issues"].append(f"expected transparent RGBA, got mode={mode} alpha={m['alpha_extrema']}")
    check_import(png, item)
    return finalize(item, required=True)


def check_halfbody(root: Path, rel_path: str, wired: bool, refs: list[str]) -> dict[str, Any]:
    item = make_item(f"halfbody:{rel_path}", "halfbody_gap", rel_path, wired, refs, planned=True)
    png = root / rel_path
    item["file_exists"] = png.is_file()
    item["missing"] = not item["file_exists"]
    if not item["file_exists"]:
        return finalize(item, required=False)

    mode, size, rgba = load_rgba(png)
    m: dict[str, Any] = item["metrics"]
    m["mode"] = mode
    m["size"] = list(size)
    if mode != "RGBA":
        item["issues"].append(f"mode={mode}, expected RGBA")
    if size != (256, 320):
        item["issues"].append(f"size={size}, expected (256, 320)")
    bb = alpha_bbox(rgba)
    m["fg_bbox"] = list(bb) if bb else None
    m["corner_alpha"] = [rgba.getpixel(pt)[3] for pt in ((0, 0), (255, 0), (0, 319), (255, 319))]
    if size == (256, 320):
        if max(m["corner_alpha"]) >= 13:
            item["issues"].append(f"corner alpha not transparent: {m['corner_alpha']}")
        if bb is None or (bb[3] - bb[1] + 1) < 200 or bb[1] > 24 or bb[3] < 300:
            item["warnings"].append(f"half-body framing bbox={m['fg_bbox']} (expect head top<=24, waist bottom>=300, height>=200)")
    m.update(green_metrics(rgba))
    if m["opaque_neon_green"] > OPAQUE_NEON_GREEN_FAIL or m["green_ratio"] > GREEN_RATIO_FAIL:
        item["issues"].append(f"green-screen residue above fail threshold: {m['opaque_neon_green']} opaque neon px")
    check_import(png, item)
    return finalize(item, required=False)


def check_lighting(root: Path, filename: str, wired: bool, refs: list[str]) -> dict[str, Any]:
    rel_path = f"{LIGHTING_DIR}/{filename}"
    expected_size = LIGHTING_SPECS[filename]
    item = make_item(f"lighting:{rel_path}", "lighting_gap", rel_path, wired, refs, planned=True)
    png = root / rel_path
    item["file_exists"] = png.is_file()
    item["missing"] = not item["file_exists"]
    if not item["file_exists"]:
        return finalize(item, required=False)

    mode, size, rgba = load_rgba(png)
    m: dict[str, Any] = item["metrics"]
    m["mode"] = mode
    m["size"] = list(size)
    m["alpha_extrema"] = list(rgba.getchannel("A").getextrema())
    if mode != "RGBA":
        item["issues"].append(f"mode={mode}, expected RGBA alpha-mask texture")
    if size != expected_size:
        item["issues"].append(f"size={size}, expected {expected_size}")
    if size == expected_size:
        w, h = size
        center_a = mean_alpha(rgba, (w // 2 - 12, h // 2 - 12, w // 2 + 12, h // 2 + 12))
        corner_a = mean_alpha(rgba, (0, 0, 12, 12))
        edge_a = mean_alpha(rgba, (2, h // 2 - 6, 10, h // 2 + 6))
        m["center_mean_alpha"] = center_a
        m["corner_mean_alpha"] = corner_a
        m["edge_mean_alpha"] = edge_a
        if filename == "darkness_vignette.png":
            if center_a > 20 or corner_a - center_a < 80:
                item["warnings"].append(f"vignette contrast weak: center_alpha={center_a}, corner_alpha={corner_a}")
            center_px = rgba.getpixel((w // 2, h // 2))
            m["center_rgb"] = list(center_px[:3])
            if max(center_px[:3]) > 40:
                item["warnings"].append(f"darkness vignette center RGB={list(center_px[:3])} not near black")
        elif center_a - edge_a < 30:
            item["warnings"].append(f"torch halo center should be brighter/more opaque than edge: center={center_a}, edge={edge_a}")
    check_import(png, item)
    return finalize(item, required=False)


def check_talent_icon(root: Path, rel_path: str, wired: bool, refs: list[str]) -> dict[str, Any]:
    item = make_item(f"talent_icon:{rel_path}", "talent_icon_gap", rel_path, wired, refs, planned=True)
    png = root / rel_path
    item["file_exists"] = png.is_file()
    item["missing"] = not item["file_exists"]
    if not item["file_exists"]:
        return finalize(item, required=False)

    mode, size, rgba = load_rgba(png)
    m: dict[str, Any] = item["metrics"]
    m["mode"] = mode
    m["size"] = list(size)
    m["alpha_extrema"] = list(rgba.getchannel("A").getextrema())
    if mode != "RGBA":
        item["issues"].append(f"mode={mode}, expected RGBA")
    if size != (64, 64):
        item["issues"].append(f"size={size}, expected (64, 64)")
    bb = alpha_bbox(rgba)
    m["fg_bbox"] = list(bb) if bb else None
    if size == (64, 64):
        fg_count = sum(1 for a in rgba.getchannel("A").tobytes() if a > FOREGROUND_ALPHA)
        m["fg_pixels"] = fg_count
        if fg_count < 150:
            item["issues"].append(f"icon foreground too sparse: {fg_count} px (<150)")
        elif fg_count > 3300:
            item["warnings"].append(f"icon fills {fg_count}/4096 px; verify symbol silhouette remains legible at 24px")
        if bb is None or bb[0] < 2 or bb[1] < 2 or bb[2] > 61 or bb[3] > 61:
            item["warnings"].append(f"icon touches 64x64 border or is empty: bbox={m['fg_bbox']}")
        raw = rgba.tobytes()
        pure_green = sum(1 for i in range(0, len(raw), 4) if raw[i + 3] >= 250 and raw[i] < 30 and raw[i + 1] > 240 and raw[i + 2] < 30)
        m["pure_green_opaque_px"] = pure_green
        if pure_green > 8:
            item["issues"].append(f"unkeyed #00FF00 chroma pixels remain: {pure_green} px")
    check_import(png, item)
    return finalize(item, required=False)


def load_talent_ids(root: Path, index: TextIndex) -> tuple[list[str], str]:
    rel = "data/skills/mvp_skills.json"
    text = index.read(rel)
    if text:
        try:
            parsed = json.loads(text)
            nodes = parsed.get("talent_tree", {}).get("nodes", [])
            ids = [str(n["id"]) for n in nodes if isinstance(n, dict) and n.get("id")]
            if ids:
                return ids, "mvp_skills.json talent_tree.nodes"
        except (json.JSONDecodeError, AttributeError):
            pass
    return list(EXPECTED_TALENT_IDS), "built-in expected list (mvp_skills.json unavailable)"


def run_verification(root: Path) -> dict[str, Any]:
    index = TextIndex(root)
    items: list[dict[str, Any]] = []

    pg_text = index.read("project.godot")
    filter_match = re.search(r"^textures/canvas_textures/default_texture_filter\s*=\s*(\d+)", pg_text, re.M)
    filter_val = int(filter_match.group(1)) if filter_match else None
    filter_ref = index.line_in("project.godot", "default_texture_filter")
    filter_item = make_item("project:default_texture_filter", "project", "project.godot", True,
                            [filter_ref] if filter_ref else [], planned=False)
    filter_item["file_exists"] = (root / "project.godot").is_file()
    filter_item["missing"] = not filter_item["file_exists"]
    filter_item["metrics"]["default_texture_filter"] = filter_val
    if filter_val != 0:
        filter_item["warnings"].append(f"project default_texture_filter={filter_val}, expected 0 (Nearest)")
    items.append(finalize(filter_item, required=True))

    pixel_gd = "scripts/ui/PixelUnitSprite.gd"
    battle_gd = "scripts/ui/BattleScene.gd"
    unit_view_gd = "scripts/ui/UnitView.gd"
    dungeon_gd = "scripts/ui/DungeonMap.gd"
    town_gd = "scripts/ui/TownHub.gd"
    route_gd = "scripts/dungeon/RouteTemplates.gd"

    for name in CORE_HERO_SHEETS:
        rel = f"assets/battle/heroes/{name}"
        if name == "hero_2_apology.png":
            refs = [r for r in [
                index.line_in(pixel_gd, "hero_2_apology.png"),
                index.line_in(battle_gd, "tide_apology_state"),
                index.line_in(unit_view_gd, "pixel_stage.set_unit"),
            ] if r]
            wired = "hero_2_apology.png" in index.read(pixel_gd) and "tide_apology_state" in index.read(battle_gd)
        else:
            stem = name[:-4]
            refs = [r for r in [
                index.line_in(pixel_gd, "HERO_SHEET_PATH"),
                index.line_in(pixel_gd, "HERO_JOB_SHEET_PATH") if stem != "hero_2" else index.line_in(pixel_gd, "return sheet_path_for(p_unit_id)"),
            ] if r]
            wired = "HERO_SHEET_PATH" in index.read(pixel_gd) and "assets/battle/heroes/" in index.read(pixel_gd)
        items.append(check_sheet(root, rel, wired, refs))

    enemy_arch_map = {
        "goblin.png": "&\"skirmisher\"",
        "goblin_shield.png": "&\"shield\"",
        "goblin_slinger.png": "&\"ranged\"",
        "goblin_warlock.png": "&\"caster\"",
        "goblin_brute.png": "&\"bruiser\"",
        "boss_warden.png": "BOSS_SHEET_PATH",
    }
    for name in CORE_ENEMY_SHEETS:
        rel = f"assets/battle/enemies/{name}"
        needle = enemy_arch_map[name]
        line_ref = index.line_in(pixel_gd, f"{needle}:") or index.line_in(pixel_gd, needle)
        refs = [r for r in [
            line_ref,
            index.line_in(battle_gd, "view.setup("),
            index.line_in(unit_view_gd, "pixel_stage.set_unit(unit_id"),
        ] if r]
        if name == "boss_warden.png":
            wired = "boss_warden.png" in index.read(pixel_gd) and "boss_" in index.read(pixel_gd)
        else:
            wired = name in index.read(pixel_gd) and "enemy_sheet_path_for" in index.read(pixel_gd)
        items.append(check_sheet(root, rel, wired, refs))

    route_text = index.read(route_gd)
    for name in BACKGROUND_NAMES:
        stem = name[:-4]
        refs = [r for r in [
            index.line_in(dungeon_gd, 'const BG_DIR'),
            index.line_in(dungeon_gd, "BG_DIR + key +"),
            index.line_in(dungeon_gd, "BG_DIR + bg_key +"),
            index.line_in(town_gd, 'assets/dungeon/backgrounds/'),
            index.line_in(route_gd, f'"{stem}"'),
        ] if r]
        wired = 'const BG_DIR' in index.read(dungeon_gd) and (stem in route_text or stem in index.read(town_gd))
        items.append(check_simple_batch1(root, f"assets/dungeon/backgrounds/{name}", "batch1_background", (480, 120), False, wired, refs))

    for name in NODE_ICON_NAMES:
        refs = [r for r in [
            index.line_in(dungeon_gd, 'const ICON_DIR'),
            index.line_in(dungeon_gd, f'"{name}"'),
            index.line_in(dungeon_gd, "return load(path) as Texture2D"),
        ] if r]
        wired = f'"{name}"' in index.read(dungeon_gd) and "NODE_ICON_FILES" in index.read(dungeon_gd)
        items.append(check_simple_batch1(root, f"assets/dungeon/icons/{name}", "batch1_icon", (24, 24), True, wired, refs))

    for name in PORTRAIT_NAMES:
        refs = [r for r in [
            index.line_in(dungeon_gd, "const PORTRAIT_DIR"),
            index.line_in(dungeon_gd, f'"{name}"'),
            index.line_in(dungeon_gd, "PORTRAIT_DIR +"),
        ] if r]
        wired = name in index.read(dungeon_gd) and "PORTRAIT_DIR + " in index.read(dungeon_gd)
        items.append(check_simple_batch1(root, f"assets/dungeon/portraits/{name}", "batch1_portrait", (128, 128), True, wired, refs))

    halfbody_loader = index.script_hits("res://assets/battle/halfbody/")
    for name in HALFBODY_NAMES:
        rel = f"{HALFBODY_DIR}/{name}"
        refs = [r for r in index.script_hits(f"assets/battle/halfbody/{name}") if r] or halfbody_loader[:4]
        wired = bool(refs) and (not halfbody_loader or any(h.startswith("scripts/ui/") for h in refs))
        items.append(check_halfbody(root, rel, wired, refs))

    lighting_loader = index.script_hits("res://assets/dungeon/lighting/")
    light_logic_rel = "scripts/dungeon/LightSystem.gd" if (root / "scripts/dungeon/LightSystem.gd").is_file() else "scripts/combat/LightSystem.gd"
    for filename in LIGHTING_SPECS:
        rel = f"{LIGHTING_DIR}/{filename}"
        refs = [r for r in index.script_hits(f"assets/dungeon/lighting/{filename}") if r] or lighting_loader[:4]
        wired = bool(refs)
        it = check_lighting(root, filename, wired, refs)
        if index.read(light_logic_rel):
            ref_line = index.line_in(light_logic_rel, "func get_modifiers")
            it["metrics"]["light_logic_source"] = ref_line or light_logic_rel
        items.append(it)

    talent_ids, talent_source = load_talent_ids(root, index)
    talent_loader = index.script_hits("res://assets/ui/talent_icons/", only=("ui/JobTalentView.gd", "ui/DungeonMap.gd", "ui/TownHub.gd"))
    talent_icon_field_refs = index.script_hits('node.get("icon"', only=("ui/JobTalentView.gd",)) + index.script_hits('get("icon"', only=("ui/JobTalentView.gd",))
    for tid in talent_ids:
        rel = f"{TALENT_ICON_DIR}/{tid}.png"
        refs = [r for r in (talent_loader[:3] + talent_icon_field_refs[:3]) if r]
        wired = bool(refs)
        it = check_talent_icon(root, rel, wired, refs)
        data_line = index.line_in("data/skills/mvp_skills.json", f'"id": "{tid}"')
        it["metrics"]["talent_config_ref"] = data_line
        it["metrics"]["talent_id_source"] = talent_source
        items.append(it)

    counts = {"PASS": 0, "WARN": 0, "FAIL": 0}
    dispositions: dict[str, int] = {}
    for it in items:
        counts[it["status"]] += 1
        dispositions[it["disposition"]] = dispositions.get(it["disposition"], 0) + 1
    missing_files = sum(1 for it in items if not it["file_exists"])
    code_ref_missing = sum(1 for it in items if not it["file_exists"] and it["runtime_wired"])
    present_unwired = sum(1 for it in items if it["disposition"] == "present_unwired")
    summary = {
        "PASS": counts["PASS"],
        "WARN": counts["WARN"],
        "FAIL": counts["FAIL"],
        "total_items": len(items),
        "missing_files": missing_files,
        "file_missing_unwired": sum(1 for it in items if it["disposition"] == "file_missing_unwired"),
        "present_unwired": present_unwired,
        "code_ref_missing_file": code_ref_missing,
        "planned_assets": sum(1 for it in items if it["planned"]),
        "exit_code": 1 if counts["FAIL"] > 0 else 0,
    }
    return {"root": str(root.resolve()), "summary": summary, "dispositions": dispositions, "items": items}


def main(argv: list[str] | None = None) -> int:
    default_root = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(description="Read-only Batch-2 asset gap and batch-1 spec audit (Pillow only, never writes files).")
    parser.add_argument("--root", type=Path, default=default_root, help="Project root directory to audit (default: repository root).")
    args = parser.parse_args(argv)

    root = args.root.resolve()
    report = run_verification(root)
    for it in report["items"]:
        tag = f"[{it['status']}]"
        locs = ",".join(it["code_refs"][:3]) if it["code_refs"] else "-"
        m = it["metrics"]
        spec = ""
        if "size" in m:
            spec = f" size={m['size']} mode={m.get('mode')}"
            if "compress_mode" in m or "import_exists" in m:
                spec += f" compress={m.get('compress_mode', '-')} mipmaps={m.get('mipmaps_generate', '-')}"
            if "row0_max_y" in m:
                spec += f" row0_max_y={m['row0_max_y']}"
        reasons = it["issues"] + it["warnings"]
        suffix = f" :: {'; '.join(reasons)}" if reasons else ""
        print(f"{tag} {it['category']} {it['path']} disposition={it['disposition']} wired={it['runtime_wired']}{spec} refs={locs}{suffix}")

    s = report["summary"]
    print(
        f"SUMMARY: PASS={s['PASS']} WARN={s['WARN']} FAIL={s['FAIL']} "
        f"(missing_files={s['missing_files']}, file_missing_unwired={s['file_missing_unwired']}, "
        f"present_unwired={s['present_unwired']}, code_ref_missing_file={s['code_ref_missing_file']}, "
        f"planned_assets={s['planned_assets']}, total={s['total_items']}) -> exit {s['exit_code']}"
    )
    return int(s["exit_code"])


if __name__ == "__main__":
    sys.exit(main())
