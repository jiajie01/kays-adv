#!/usr/bin/env python3
"""Chroma-key a green-screen sprite sheet and export a Nearest/aligned sheet.

Safety contract:
  * Default is DRY-RUN: computes the full plan (and preview pixels in memory) and
    writes NOTHING to disk (does not even create the output parent directory).
  * Refuses output paths pointing at any existing file unless BOTH --apply and
    --overwrite are given. Even dry-run reports refusal (exit code 2) for an
    existing target when --overwrite is absent.
  * Always refuses: output == input, non-.png suffix, and protected repository
    paths (.git/, .godot/, scripts/, autoload/, scenes/, data/, docs/, tools/).
  * Stdout is always a single JSON object (plan + refusal info on exit code 2).

Exit codes: 0 = plan ok (dry-run) or file written (--apply); 1 = bad input args/image;
2 = safety refusal (nothing written).
"""

from __future__ import annotations

import argparse
import json
import statistics
import sys
from collections import deque
from pathlib import Path
from typing import Any

from PIL import Image

REPO_ROOT = Path(__file__).resolve().parent.parent
PROTECTED_DIRS = {".git", ".godot", "scripts", "autoload", "scenes", "data", "docs", "tools"}


class RefusalError(Exception):
    pass


def parse_hex_color(text: str) -> tuple[int, int, int]:
    s = text.strip().lstrip("#")
    if len(s) != 6:
        raise ValueError(f"--chroma must be 6 hex digits like #00FF00, got {text!r}")
    try:
        return int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16)
    except ValueError as exc:
        raise ValueError(f"invalid hex color {text!r}") from exc


def check_output_safety(
    input_path: Path, output_path: Path, overwrite: bool
) -> list[str]:
    reasons: list[str] = []
    if output_path.suffix.lower() != ".png":
        reasons.append(f"output must be a .png file: {output_path}")
    if output_path == input_path:
        reasons.append("output path must not overwrite the input source image")
    if output_path.exists() and output_path.is_dir():
        reasons.append(f"output path is an existing directory: {output_path}")

    for protected in PROTECTED_DIRS:
        pdir = (REPO_ROOT / protected).resolve()
        if output_path == pdir or pdir in output_path.parents:
            reasons.append(f"output is inside protected repo directory '{protected}/': {output_path}")
            break

    sidecar = Path(str(output_path) + ".import")
    if output_path.exists() and not overwrite:
        reasons.append(
            f"output file already exists (pass --apply --overwrite to replace): {output_path}"
        )
    if sidecar.exists() and not output_path.exists():
        reasons.append(f"orphan .import sidecar exists without source PNG: {sidecar}")

    if reasons:
        raise RefusalError("; ".join(reasons))
    return reasons


def chroma_key_image(
    im: Image.Image,
    chroma_rgb: tuple[int, int, int],
    chroma_tol: float,
    spill_tol: int,
) -> Image.Image:
    """Boundary-seeded flood fill + soft alpha band + green spill clamp."""
    rgba = im.convert("RGBA")
    w, h = rgba.size
    src = rgba.tobytes()
    n = w * h
    cr, cg, cb = chroma_rgb

    tol2 = chroma_tol * chroma_tol
    d2 = [0.0] * n
    is_bg = bytearray(n)
    for i in range(n):
        o = i * 4
        if src[o + 3] == 0:
            d2[i] = 0.0
            is_bg[i] = 1
            continue
        dr, dg, db = src[o] - cr, src[o + 1] - cg, src[o + 2] - cb
        d2[i] = dr * dr + dg * dg + db * db

    queue: deque[int] = deque()
    bg_flood = bytearray(n)

    def try_seed(idx: int) -> None:
        if not bg_flood[idx] and d2[idx] <= tol2:
            bg_flood[idx] = 1
            queue.append(idx)

    for x in range(w):
        try_seed(x)
        try_seed((h - 1) * w + x)
    for y in range(h):
        try_seed(y * w)
        try_seed(y * w + (w - 1))

    while queue:
        idx = queue.popleft()
        x = idx % w
        y = idx // w
        if x > 0:
            nb = idx - 1
            if not bg_flood[nb] and d2[nb] <= tol2:
                bg_flood[nb] = 1
                queue.append(nb)
        if x + 1 < w:
            nb = idx + 1
            if not bg_flood[nb] and d2[nb] <= tol2:
                bg_flood[nb] = 1
                queue.append(nb)
        if y > 0:
            nb = idx - w
            if not bg_flood[nb] and d2[nb] <= tol2:
                bg_flood[nb] = 1
                queue.append(nb)
        if y + 1 < h:
            nb = idx + w
            if not bg_flood[nb] and d2[nb] <= tol2:
                bg_flood[nb] = 1
                queue.append(nb)

    near_bg = bytearray(n)
    for idx in range(n):
        if bg_flood[idx]:
            continue
        x, y = idx % w, idx // w
        found = False
        for dy in (-1, 0, 1):
            ny = y + dy
            if ny < 0 or ny >= h:
                continue
            for dx in (-1, 0, 1):
                if dx == 0 and dy == 0:
                    continue
                nx = x + dx
                if 0 <= nx < w and bg_flood[ny * w + nx]:
                    found = True
                    break
            if found:
                break
        if found:
            near_bg[idx] = 1

    lo = chroma_tol * 0.35
    hi = chroma_tol * 1.05
    inner_lo = lo * 0.5
    out = bytearray(n * 4)
    for i in range(n):
        o = i * 4
        if bg_flood[i]:
            af = (d2[i] ** 0.5 - lo) / max(1.0, hi - lo)
        elif near_bg[i]:
            af = (d2[i] ** 0.5 - inner_lo) / max(1.0, hi - inner_lo)
        else:
            af = 1.0
        af = max(0.0, min(1.0, af))
        a = int(round(src[o + 3] * af))
        if a < 8:
            a = 0
        r, g, b = src[o], src[o + 1], src[o + 2]
        if a > 0 and g > max(r, b) + spill_tol:
            g = max(0, min(255, max(r, b) + spill_tol))
        if a == 0:
            r = g = b = 0
        out[o], out[o + 1], out[o + 2], out[o + 3] = r, g, b, a

    return Image.frombytes("RGBA", (w, h), bytes(out))


def clean_resized(im: Image.Image, spill_tol: int) -> Image.Image:
    px = bytearray(im.tobytes())
    for o in range(0, len(px), 4):
        a = px[o + 3]
        if a < 8:
            px[o] = px[o + 1] = px[o + 2] = px[o + 3] = 0
            continue
        r, g, b = px[o], px[o + 1], px[o + 2]
        if g > max(r, b) + spill_tol:
            px[o + 1] = max(0, min(255, max(r, b) + spill_tol))
    return Image.frombytes("RGBA", im.size, bytes(px))


def build_sheet(
    input_path: Path,
    cols: int,
    rows: int,
    cell: int,
    anchor_x: int,
    anchor_y: int,
    standing_height: float,
    chroma_rgb: tuple[int, int, int],
    chroma_tol: float,
    spill_tol: int,
    resample: str,
) -> tuple[dict[str, Any], Image.Image]:
    if not input_path.is_file():
        raise FileNotFoundError(f"input image not found: {input_path}")
    if cols < 1 or rows < 1 or cell < 8 or standing_height < 4:
        raise ValueError("cols/rows must be >=1, cell >=8, standing-height >=4")
    if not (0 <= anchor_x < cell and 0 <= anchor_y < cell):
        raise ValueError(f"anchor ({anchor_x},{anchor_y}) outside cell size {cell}")

    with Image.open(input_path) as im:
        in_w, in_h = im.size
        keyed = chroma_key_image(im, chroma_rgb, chroma_tol, spill_tol)

    crops: list[Image.Image] = []
    bboxes: list[tuple[int, int, int, int] | None] = []
    for r in range(rows):
        for c in range(cols):
            sx0 = round(c * in_w / cols)
            sx1 = round((c + 1) * in_w / cols)
            sy0 = round(r * in_h / rows)
            sy1 = round((r + 1) * in_h / rows)
            tile = keyed.crop((sx0, sy0, sx1, sy1))
            mask = tile.getchannel("A").point(lambda a: 255 if a > 16 else 0)
            bbox = mask.getbbox()
            crops.append(tile)
            bboxes.append(bbox)

    row0_heights = [
        b[3] - b[1] for i, b in enumerate(bboxes) if i // cols == 0 and b is not None
    ]
    if not row0_heights:
        raise ValueError("row 0 contains no foreground after chroma keying; cannot calibrate height")

    ref_h = float(statistics.median(row0_heights))
    requested_scale = standing_height / ref_h
    max_bw = max((b[2] - b[0] for b in bboxes if b is not None), default=1)
    max_bh = max((b[3] - b[1] for b in bboxes if b is not None), default=1)
    fit_scale_w = (cell - 4) / max(1, max_bw)
    fit_scale_h = (anchor_y + 1) / max(1, max_bh)
    scale = min(requested_scale, fit_scale_w, fit_scale_h)

    filter_mode = Image.Resampling.NEAREST if resample == "nearest" else Image.Resampling.LANCZOS
    out_w, out_h = cols * cell, rows * cell
    sheet = Image.new("RGBA", (out_w, out_h), (0, 0, 0, 0))
    cell_reports: list[dict[str, Any]] = []

    for idx, (tile, bbox) in enumerate(zip(crops, bboxes)):
        r, c = divmod(idx, cols)
        ox, oy = c * cell, r * cell
        if bbox is None:
            cell_reports.append({
                "row": r, "col": c, "empty": True, "src_bbox": None,
                "dest_bbox_local": None, "predicted_foot_y": None,
            })
            continue
        bx0, by0, bx1, by1 = bbox
        sx0 = round(c * in_w / cols)
        sy0 = round(r * in_h / rows)
        bw, bh = bx1 - bx0, by1 - by0
        nw, nh = max(1, round(bw * scale)), max(1, round(bh * scale))
        sprite = tile.crop(bbox).resize((nw, nh), filter_mode)
        sprite = clean_resized(sprite, spill_tol)

        left_x = int(round(anchor_x - (nw - 1) * 0.5))
        top_y = anchor_y - nh + 1
        left_x = max(0, min(left_x, cell - nw))
        top_y = max(0, min(top_y, cell - nh))
        tile_out = Image.new("RGBA", (cell, cell), (0, 0, 0, 0))
        tile_out.alpha_composite(sprite, (left_x, top_y))
        sheet.alpha_composite(tile_out, (ox, oy))

        out_mask = tile_out.getchannel("A").point(lambda a: 255 if a > 16 else 0)
        out_bb = out_mask.getbbox()
        local_bb = [out_bb[0], out_bb[1], out_bb[2] - 1, out_bb[3] - 1] if out_bb else None
        cell_reports.append({
            "row": r,
            "col": c,
            "empty": False,
            "src_bbox_local": [bx0, by0, bx1 - 1, by1 - 1],
            "sheet_src_bbox": [sx0 + bx0, sy0 + by0, sx0 + bx1 - 1, sy0 + by1 - 1],
            "scaled_size": [nw, nh],
            "dest_pos_local": [left_x, top_y],
            "dest_bbox_local": local_bb,
            "predicted_foot_y": local_bb[3] if local_bb else None,
        })

    plan = {
        "sheet_size": [out_w, out_h],
        "input_size": [in_w, in_h],
        "cols": cols,
        "rows": rows,
        "cell": cell,
        "anchor": [anchor_x, anchor_y],
        "standing_height_target": standing_height,
        "row0_ref_height": ref_h,
        "requested_scale": round(requested_scale, 4),
        "scale": round(scale, 4),
        "scale_capped_to_cell": scale < requested_scale - 1e-6,
        "resample": resample,
        "chroma": "#%02X%02X%02X" % chroma_rgb,
        "chroma_tol": chroma_tol,
        "spill_tol": spill_tol,
        "cells": cell_reports,
    }
    return plan, sheet


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Green-screen sheet keyer with safe dry-run default and foot-anchor alignment."
    )
    parser.add_argument("--input", type=Path, required=True, help="Source green-screen PNG.")
    parser.add_argument("--output", type=Path, required=True, help="Destination sheet PNG.")
    parser.add_argument("--cols", type=int, default=4)
    parser.add_argument("--rows", type=int, default=5)
    parser.add_argument("--cell", type=int, default=64)
    parser.add_argument("--anchor-y", type=int, default=54)
    parser.add_argument("--anchor-x", type=int, default=None, help="Default cell // 2 (32 for 64px).")
    parser.add_argument("--standing-height", type=float, default=46.0, help="Target row-0 standing height in px.")
    parser.add_argument("--chroma", default="#00FF00", help="Chroma key hex color, e.g. #00FF00.")
    parser.add_argument("--chroma-tol", type=float, default=110.0, help="RGB distance tolerance for flood fill.")
    parser.add_argument("--spill-tol", type=int, default=4, help="G allowed above max(R,B) on kept pixels.")
    parser.add_argument("--resample", choices=["nearest", "lanczos"], default="nearest")
    parser.add_argument("--apply", action="store_true", help="Actually write output (default is dry-run).")
    parser.add_argument("--overwrite", action="store_true", help="Permit replacing an existing output file.")
    args = parser.parse_args(argv)

    input_path = args.input.resolve()
    output_path = args.output.resolve()
    anchor_x = args.anchor_x if args.anchor_x is not None else args.cell // 2
    mode_str = "apply" if args.apply else "dry-run"

    base_info: dict[str, Any] = {
        "mode": mode_str,
        "input": str(input_path),
        "output": str(output_path),
        "apply": args.apply,
        "overwrite": args.overwrite,
        "existing_output": output_path.exists(),
        "wrote_file": False,
    }

    try:
        check_output_safety(input_path, output_path, args.overwrite)
    except RefusalError as exc:
        base_info.update({"status": "refused", "refused": True, "reasons": [str(exc)]})
        print(json.dumps(base_info, ensure_ascii=False, indent=2))
        print(f"REFUSED (exit 2): {exc}", file=sys.stderr)
        return 2

    try:
        chroma_rgb = parse_hex_color(args.chroma)
        plan, sheet = build_sheet(
            input_path=input_path,
            cols=args.cols,
            rows=args.rows,
            cell=args.cell,
            anchor_x=anchor_x,
            anchor_y=args.anchor_y,
            standing_height=args.standing_height,
            chroma_rgb=chroma_rgb,
            chroma_tol=args.chroma_tol,
            spill_tol=args.spill_tol,
            resample=args.resample,
        )
    except (ValueError, FileNotFoundError, OSError) as exc:
        base_info.update({"status": "error", "refused": False, "error": str(exc)})
        print(json.dumps(base_info, ensure_ascii=False, indent=2))
        print(f"ERROR (exit 1): {exc}", file=sys.stderr)
        return 1

    base_info.update(plan)
    base_info["refused"] = False

    if not args.apply:
        base_info["status"] = "dry-run-ok"
        base_info["note"] = "Dry-run only: no files written, no directories created. Pass --apply to write."
        print(json.dumps(base_info, ensure_ascii=False, indent=2))
        return 0

    output_path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(output_path, format="PNG")
    base_info["status"] = "applied"
    base_info["wrote_file"] = True
    print(json.dumps(base_info, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
