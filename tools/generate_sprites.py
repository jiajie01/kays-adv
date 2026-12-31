#!/usr/bin/env python3
"""Generate 48px 5-row pixel-art combat sheets for kays-adv (V3-03).

Output sheet layout: 4 columns x 5 rows = 256x320 RGBA PNG (64x64 cells).
Legacy placeholder primitives are drawn at 48x48 and centered onto 64x64 cells
so foot (24, 41) lands on the engine anchor (32, 54).
Rows (fixed contract shared with PixelUnitSprite / UnitView):
  0: idle
  1: run
  2: attack (melee/ranger) / cast (mage) -- logical state distinguishes attack vs cast
  3: defense
  4: hurt-death (frames 0-1 hurt recoil, frames 2-3 collapse / downed)

Foot anchor inside each 48x48 frame: FOOT_X = 24, FEET_Y = 41 (bottom-most foot pixel).
Characters face RIGHT by default; UnitView flips horizontally when facing.x < 0.
No anti-aliasing: all primitives are drawn on integer pixel coordinates.

Run: python tools/generate_sprites.py
"""
import os
from PIL import Image, ImageDraw

FRAME_W = 48
FRAME_H = 48
COLS = 4
ROWS = 5
FOOT_X = 24
FEET_Y = 41
OUTLINE = (24, 18, 34, 255)


def shade(hex_rgb, factor):
    h = hex_rgb.lstrip("#")
    r, g, b = int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)
    if factor >= 1.0:
        r = int(r + (255 - r) * (factor - 1.0))
        g = int(g + (255 - g) * (factor - 1.0))
        b = int(b + (255 - b) * (factor - 1.0))
    else:
        r, g, b = int(r * factor), int(g * factor), int(b * factor)
    return (max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)), 255)


class FrameCanvas:
    def __init__(self):
        self.im = Image.new("RGBA", (FRAME_W, FRAME_H), (0, 0, 0, 0))
        self.d = ImageDraw.Draw(self.im)

    def px(self, x, y, c):
        x, y = int(round(x)), int(round(y))
        if 0 <= x < FRAME_W and 0 <= y < FRAME_H:
            self.d.point((x, y), fill=c)

    def rect(self, x0, y0, x1, y1, c):
        self.d.rectangle([int(round(x0)), int(round(y0)), int(round(x1)), int(round(y1))], fill=c)

    def poly(self, pts, c):
        self.d.polygon([(int(round(x)), int(round(y))) for x, y in pts], fill=c)

    def line(self, x0, y0, x1, y1, c, w=1):
        self.d.line([(int(round(x0)), int(round(y0))), (int(round(x1)), int(round(y1)))], fill=c, width=w)

    def finish(self):
        # 1px dark outline behind sprite silhouette (8-neighborhood, crisp pixel step)
        src = self.im
        outline_im = Image.new("RGBA", (FRAME_W, FRAME_H), (0, 0, 0, 0))
        od = ImageDraw.Draw(outline_im)
        opaque = set()
        px = src.load()
        for y in range(FRAME_H):
            for x in range(FRAME_W):
                if px[x, y][3] > 10:
                    opaque.add((x, y))
        for (x, y) in opaque:
            for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                nx, ny = x + dx, y + dy
                if (nx, ny) not in opaque and 0 <= nx < FRAME_W and 0 <= ny < FRAME_H:
                    od.point((nx, ny), fill=OUTLINE)
        out = Image.new("RGBA", (FRAME_W, FRAME_H), (0, 0, 0, 0))
        out.alpha_composite(outline_im)
        out.alpha_composite(src)
        return out


# Hero visual themes (3-tone palettes per material)
THEMES = {
    "hero_1": {  # 剑士 雷恩: silver-blue knight, blue cape, gold trim
        "armor": "#9fb8d8", "armor_dark": "#5b7399", "cloth": "#2f5fc4", "cloth_dark": "#1d3a7d",
        "accent": "#f0c454", "skin": "#f2c69b", "hair": "#8c4a2b", "weapon": "sword", "kind": "melee",
        "plume": "#d94b4b",
    },
    "hero_2": {  # 导力师 艾拉: teal robe + violet hat/cloak, glowing staff
        "armor": "#4fc3c8", "armor_dark": "#2b7e8c", "cloth": "#6b4bc4", "cloth_dark": "#41277d",
        "accent": "#f6d56b", "skin": "#f7d4ad", "hair": "#f2d06b", "weapon": "staff", "kind": "caster",
        "plume": "#7ef4ff",
    },
    "hero_3": {  # 盾卫 拜恩: bronze/olive heavy guardian, big shield
        "armor": "#c9a96a", "armor_dark": "#7d6335", "cloth": "#4c6b45", "cloth_dark": "#2f452b",
        "accent": "#e8dca0", "skin": "#e8b88c", "hair": "#6b4428", "weapon": "mace", "kind": "tank",
        "plume": "#e8dca0",
    },
    "hero_4": {  # 游侠 希尔: forest green hood, leather tunic, bow & hook
        "armor": "#5da868", "armor_dark": "#356b40", "cloth": "#3f8450", "cloth_dark": "#235431",
        "accent": "#d9a85e", "skin": "#f0c59d", "hair": "#d98c3f", "weapon": "bow", "kind": "ranger",
        "plume": "#8de08e",
    },
    "goblin": {  # 哥布林敌人: green skin, dark red leather
        "armor": "#7d5638", "armor_dark": "#4a301e", "cloth": "#9b3535", "cloth_dark": "#5e1f1f",
        "accent": "#d9c078", "skin": "#7ec850", "hair": "#4f8a2e", "weapon": "sword", "kind": "goblin",
        "plume": "#e05555",
    },
    "boss_warden": {  # 终末守望者: abyssal dark armor, magenta core & horns
        "armor": "#5c5478", "armor_dark": "#302a47", "cloth": "#4b2366", "cloth_dark": "#2a113d",
        "accent": "#e05cff", "skin": "#2b263d", "hair": "#e05cff", "weapon": "greatsword", "kind": "boss",
        "plume": "#ff6bf0",
    },
}


def draw_sword(fc, hx, hy, pose, pal, t):
    # hx, hy = hand position; sword points right by default
    blade = shade(pal["armor"], 1.35)
    bmid = shade(pal["armor"], 1.05)
    gold = shade(pal["accent"], 1.0)
    grip = shade("#5a3a24", 1.0)
    if pose == "back":
        fc.line(hx - 2, hy - 1, hx - 12, hy - 13, grip, 2)
        fc.line(hx - 11, hy - 12, hx - 17, hy - 18, blade, 3)
        fc.line(hx - 11, hy - 12, hx - 17, hy - 18, bmid, 1)
        fc.rect(hx - 6, hy - 6, hx - 3, hy - 2, gold)
    elif pose == "thrust":
        fc.rect(hx, hy - 1, hx + 3, hy + 1, grip)
        fc.rect(hx + 2, hy - 4, hx + 3, hy + 3, gold)
        fc.line(hx + 3, hy, hx + 18, hy, blade, 3)
        fc.line(hx + 3, hy - 1, hx + 17, hy - 1, bmid, 1)
        fc.px(hx + 18, hy, blade)
    elif pose == "slash":
        # high diagonal sweep
        fc.line(hx - 1, hy + 2, hx + 2, hy - 1, grip, 2)
        fc.rect(hx - 2, hy - 3, hx + 2, hy - 1, gold)
        fc.line(hx, hy - 3, hx + 13, hy - 14, blade, 3)
        fc.line(hx - 1, hy - 3, hx + 11, hy - 14, bmid, 1)
        # slash arc effect pixels
        eff = (190, 240, 255, 230)
        for i, (sx, sy) in enumerate([(14, -13), (17, -11), (19, -8), (20, -5), (19, -2)]):
            if sx < 48 and 0 <= hy + sy < 48:
                fc.px(hx + sx - 2, hy + sy, eff)
                if i % 2 == 0:
                    fc.px(hx + sx - 3, hy + sy + 1, (255, 255, 255, 210))
    else:  # idle carry (blade up-forward)
        fc.rect(hx - 1, hy, hx + 1, hy + 4, grip)
        fc.rect(hx - 3, hy - 1, hx + 3, hy, gold)
        fc.line(hx, hy - 2, hx + 3, hy - 15, blade, 3)
        fc.line(hx - 1, hy - 2, hx + 2, hy - 14, bmid, 1)


def draw_greatsword(fc, hx, hy, pose, pal):
    blade = shade(pal["armor"], 1.5)
    glow = shade(pal["accent"], 1.0)
    if pose == "back":
        fc.line(hx, hy, hx - 9, hy - 15, shade(pal["cloth_dark"], 0.8), 3)
        fc.line(hx - 8, hy - 14, hx - 16, hy - 21, blade, 4)
        fc.px(hx - 9, hy - 15, glow)
    elif pose in ("thrust", "slash"):
        fc.line(hx - 3, hy, hx + 3, hy, glow, 3)
        fc.line(hx + 2, hy - 1, hx + 19, hy - 3, blade, 4)
        fc.line(hx + 3, hy - 1, hx + 18, hy - 2, glow, 1)
        if pose == "slash":
            for sx, sy in [(20, -8), (21, -5), (22, -2), (21, 1), (20, 4)]:
                fc.px(hx + sx - 3, hy + sy, glow)
    else:
        fc.rect(hx - 2, hy, hx + 1, hy + 5, shade("#2b2238", 1.0))
        fc.rect(hx - 4, hy - 1, hx + 3, hy, glow)
        fc.line(hx, hy - 2, hx + 3, hy - 19, blade, 4)
        fc.line(hx, hy - 3, hx + 2, hy - 18, glow, 1)


def draw_staff(fc, hx, hy, pose, pal, burst=False):
    wood = shade("#7a5232", 1.0)
    wood_l = shade("#a87548", 1.0)
    orb = shade(pal["plume"], 1.0)
    orb_hi = (255, 255, 255, 255)
    if pose in ("staff_up", "cast"):
        tx, ty = hx + 2, hy - 22
        fc.line(hx - 1, hy + 9, tx, ty, wood, 2)
        fc.line(hx, hy + 8, tx + 1, ty, wood_l, 1)
    else:
        tx, ty = hx + 5, hy - 17
        fc.line(hx - 2, hy + 9, tx, ty, wood, 2)
        fc.line(hx - 1, hy + 8, tx + 1, ty, wood_l, 1)
    fc.rect(tx - 3, ty - 3, tx + 3, ty + 3, shade(pal["accent"], 0.95))
    fc.rect(tx - 2, ty - 2, tx + 2, ty + 2, orb)
    fc.px(tx - 1, ty - 1, orb_hi)
    fc.px(tx, ty - 1, orb_hi)
    if burst:
        # casting rune sparks / magic ring pixels
        ring = (0.2, -14), (6, -11), (9, -5), (8, 2), (4, 7), (-3, 8), (-7, 3), (-7, -5), (-3, -11)
        for dx, dy in ring:
            fc.px(tx + dx, ty + dy + 8, orb)
        for dx, dy in [(14, 8), (18, 4), (17, 11), (22, 7), (12, 3)]:
            fc.px(hx + dx, hy + dy - 12, orb_hi if dx % 3 == 0 else orb)


def draw_bow(fc, hx, hy, pose, pal):
    wood = shade("#8a5a2e", 1.0)
    wood_hi = shade("#b87e44", 1.0)
    string_c = (230, 235, 240, 255)
    arrow_c = shade("#d8e0ea", 1.1)
    if pose == "back":
        # draw bow pulled back
        bx, by = hx + 3, hy
        for dy in range(-11, 12):
            dx = 2 if abs(dy) < 7 else (0 if abs(dy) < 10 else -1)
            fc.px(bx + dx, by + dy, wood_hi if abs(dy) < 8 else wood)
        # string pulled back to hand-8
        fc.line(bx, by - 11, hx - 8, hy, string_c, 1)
        fc.line(hx - 8, hy, bx, by + 11, string_c, 1)
        # nocked arrow
        fc.line(hx - 8, hy, bx + 11, hy, arrow_c, 1)
        fc.px(hx - 7, hy - 1, shade("#d94b4b", 1.0))
    elif pose == "thrust":
        # released arrow flying forward
        bx, by = hx + 3, hy
        for dy in range(-11, 12):
            dx = 2 if abs(dy) < 7 else 0
            fc.px(bx + dx, by + dy, wood_hi)
        fc.line(bx + 1, by - 11, bx - 2, by, string_c, 1)
        fc.line(bx - 2, by, bx + 1, by + 11, string_c, 1)
        # flying arrow + motion trail + hook line theme
        fc.line(hx + 2, hy, hx + 19, hy, arrow_c, 1)
        fc.px(hx + 20, hy, (255, 255, 255, 255))
        fc.line(hx - 8, hy, hx - 1, hy, (190, 220, 255, 180), 1)
    else:
        bx, by = hx + 3, hy - 2
        for dy in range(-12, 13):
            dx = int(4 * (1.0 - (dy / 12.0) ** 2))
            fc.px(bx + dx, by + dy, wood_hi if abs(dy) < 9 else wood)
        fc.line(bx, by - 12, bx, by + 12, string_c, 1)


def draw_mace(fc, hx, hy, pose, pal):
    metal = shade(pal["armor"], 1.2)
    dark = shade(pal["armor_dark"], 0.9)
    grip = shade("#5b3d26", 1.0)
    if pose == "back":
        fc.line(hx, hy, hx - 7, hy - 13, grip, 2)
        fc.rect(hx - 11, hy - 19, hx - 4, hy - 12, metal)
        fc.px(hx - 11, hy - 19, dark)
    elif pose in ("thrust", "slash"):
        fc.line(hx, hy, hx + 11, hy - 6, grip, 2)
        fc.rect(hx + 10, hy - 12, hx + 17, hy - 4, metal)
        fc.rect(hx + 12, hy - 10, hx + 15, hy - 6, dark)
        if pose == "slash":
            for sx, sy in [(19, -12), (20, -8), (20, -4), (18, -1)]:
                fc.px(hx + sx - 1, hy + sy, (255, 230, 160, 220))
    else:
        fc.line(hx, hy + 3, hx + 2, hy - 10, grip, 2)
        fc.rect(hx - 1, hy - 15, hx + 6, hy - 9, metal)
        fc.rect(hx, hy - 14, hx + 5, hy - 10, dark)


def draw_shield(fc, x, y, pal, big=False, flash=0):
    face = shade(pal["armor"], 1.08 + 0.05 * flash)
    rim = shade(pal["accent"], 1.0)
    back = shade(pal["armor_dark"], 0.95)
    w = 12 if big else 9
    h = 15 if big else 12
    pts = [(x, y), (x + w, y), (x + w, y + h - 5), (x + w // 2, y + h), (x, y + h - 5)]
    fc.poly(pts, back)
    inner = [(x + 1, y + 1), (x + w - 1, y + 1), (x + w - 1, y + h - 6), (x + w // 2, y + h - 1), (x + 1, y + h - 6)]
    fc.poly(inner, face)
    # border pixels
    fc.line(x + 1, y, x + w - 1, y, rim, 1)
    # emblem
    if pal.get("kind") in ("melee", "tank"):
        ex, ey = x + w // 2, y + h // 2 - 1
        fc.rect(ex - 1, ey - 3, ex, ey + 3, rim)
        fc.rect(ex - 3, ey - 1, ex + 2, ey, rim)
    elif pal.get("kind") == "boss":
        fc.rect(x + 4, y + 4, x + w - 4, y + 5, rim)


def render_frame(pal, pose_spec):
    fc = FrameCanvas()
    kind = pal["kind"]
    armor = shade(pal["armor"], 1.0)
    armor_hi = shade(pal["armor"], 1.28)
    armor_dk = shade(pal["armor_dark"], 1.0)
    cloth = shade(pal["cloth"], 1.0)
    cloth_dk = shade(pal["cloth_dark"], 1.0)
    accent = shade(pal["accent"], 1.0)
    skin = shade(pal["skin"], 1.0)
    hair = shade(pal["hair"], 1.0)

    bx = int(pose_spec.get("dx", 0))       # body horizontal offset (lunge/recoil)
    by = int(pose_spec.get("dy", 0))       # body vertical bob
    leg_l_dx = int(pose_spec.get("l_leg", 0))
    leg_r_dx = int(pose_spec.get("r_leg", 0))
    crouch = int(pose_spec.get("crouch", 0))
    collapsed = int(pose_spec.get("collapse", 0))  # 0 none, 1 kneel, 2 lying down

    if collapsed == 2:
        # Lying on ground (hurt-death final frame): silhouette from x=9..37 along y=33..40
        # cape spread under body
        fc.poly([(10, 36), (26, 33), (34, 37), (28, 40), (11, 40)], cloth_dk)
        # body horizontal
        fc.rect(16, 33, 29, 39, armor_dk)
        fc.rect(16, 33, 28, 36, armor)
        fc.rect(22, 33, 23, 39, accent)
        # legs lying left
        fc.rect(10, 35, 16, 39, cloth_dk)
        fc.rect(7, 35, 10, 40, shade("#4a3326", 1.0))
        # head at right (facing right)
        fc.rect(30, 31, 40, 39, skin)
        fc.rect(30, 30, 41, 33, hair)
        fc.rect(31, 29, 39, 31, armor_dk)
        # closed/dim eye mark
        fc.rect(36, 35, 38, 35, OUTLINE)
        # dropped weapon pixels beside body
        if kind != "caster":
            fc.line(13, 42, 28, 43, shade(pal["armor"], 1.2), 2)
        # small dust motes
        for mx, my in [(6, 32), (42, 29)]:
            fc.px(mx, my, (160, 150, 180, 160))
        return fc.finish()

    # Cape / cloak behind body (left side, since character faces right)
    sway = int(pose_spec.get("cape", 0))
    cape_top_x = 18 + bx
    cape_top_y = 20 + by + crouch
    cape_bot_y = 37 + by + crouch - (3 if collapsed == 1 else 0)
    fc.poly([
        (cape_top_x + 3, cape_top_y),
        (cape_top_x - 7 + sway, cape_top_y + 6),
        (cape_top_x - 10 + sway, cape_bot_y),
        (cape_top_x + 3, cape_bot_y - 1),
    ], cloth_dk)
    fc.line(cape_top_x - 5 + sway, cape_top_y + 8, cape_top_x - 8 + sway, cape_bot_y - 2, cloth, 2)

    # Legs (y anchored so lowest foot pixel hits FEET_Y + by + crouch offsets, never below frame)
    hip_y = 30 + by + crouch
    if collapsed == 1:
        # kneeling: one knee on ground, one leg bent forward
        foot_base = FEET_Y
        fc.rect(18 + bx, 32, 23 + bx, foot_base - 1, cloth_dk)
        fc.rect(17 + bx, foot_base - 3, 23 + bx, foot_base - 1, shade("#3d2b20", 1.0))
        fc.rect(24 + bx, hip_y + 1, 29 + bx, foot_base - 3, armor_dk)
        fc.rect(25 + bx, foot_base - 4, 32 + bx, foot_base - 1, shade("#3d2b20", 1.0))
    else:
        leg_top = hip_y
        foot_l_y = FEET_Y - 2 - int(pose_spec.get("l_lift", 0))
        foot_r_y = FEET_Y - 2 - int(pose_spec.get("r_lift", 0))
        # back leg (left in screen)
        fc.rect(19 + bx + leg_l_dx // 2, leg_top, 22 + bx + leg_l_dx, foot_l_y - 3, cloth_dk)
        fc.rect(17 + bx + leg_l_dx, foot_l_y - 4, 22 + bx + leg_l_dx, foot_l_y, shade("#4d3424", 1.0))
        # front leg
        fc.rect(25 + bx + leg_r_dx // 2, leg_top, 28 + bx + leg_r_dx, foot_r_y - 3, armor_dk)
        fc.rect(25 + bx + leg_r_dx, foot_r_y - 4, 30 + bx + leg_r_dx, foot_r_y, shade("#5a3d2a", 1.0))

    # Torso (armor tunic + belt + trim)
    ty0 = 19 + by + crouch
    ty1 = 30 + by + crouch
    if collapsed == 1:
        ty1 += 2
    fc.rect(17 + bx, ty0, 30 + bx, ty1, armor)
    fc.rect(17 + bx, ty0, 19 + bx, ty1, armor_hi)  # left rim highlight
    fc.rect(28 + bx, ty0, 30 + bx, ty1, armor_dk)  # right shade
    # belt
    fc.rect(17 + bx, ty1 - 2, 30 + bx, ty1 - 1, shade("#4b3022", 1.0))
    fc.rect(22 + bx, ty1 - 2, 24 + bx, ty1 - 1, accent)
    # tabard center stripe
    fc.rect(23 + bx, ty0 + 1, 25 + bx, ty1 - 3, cloth)

    # Pauldrons
    if kind not in ("ranger", "goblin"):
        fc.rect(14 + bx, ty0 - 1, 19 + bx, ty0 + 3, armor_dk)
        fc.rect(14 + bx, ty0 - 1, 19 + bx, ty0, armor_hi)
        fc.rect(28 + bx, ty0 - 1, 33 + bx, ty0 + 3, armor)
        fc.rect(28 + bx, ty0 - 1, 33 + bx, ty0, armor_hi)
    else:
        fc.rect(16 + bx, ty0 - 1, 31 + bx, ty0, cloth)

    # Head & headgear
    hx = bx
    hy = by + crouch
    head_y0 = 8 + hy
    head_y1 = 17 + hy
    fc.rect(19 + hx, head_y0, 29 + hx, head_y1, skin)
    # eye (right side, facing right)
    fc.px(26 + hx, 13 + hy, OUTLINE)
    fc.px(27 + hx, 13 + hy, OUTLINE)
    if kind == "boss":
        fc.rect(19 + hx, head_y0, 30 + hx, head_y1, armor_dk)
        fc.rect(25 + hx, 12 + hy, 29 + hx, 13 + hy, shade(pal["accent"], 1.25))
    elif kind == "caster":
        # blonde bangs + purple wizard hat with wide brim
        fc.rect(18 + hx, head_y0 - 1, 30 + hx, head_y0 + 2, hair)
        fc.rect(18 + hx, head_y0, 20 + hx, head_y1 - 2, hair)
        hat_c = cloth
        fc.poly([(14 + hx, 8 + hy), (35 + hx, 8 + hy), (27 + hx, -1 + hy), (22 + hx, 0 + hy)], cloth_dk)
        fc.poly([(15 + hx, 7 + hy), (33 + hx, 7 + hy), (26 + hx, 0 + hy), (22 + hx, 1 + hy)], hat_c)
        fc.rect(15 + hx, 7 + hy, 34 + hx, 8 + hy, cloth)
        fc.rect(21 + hx, 6 + hy, 29 + hx, 7 + hy, accent)
    elif kind == "ranger" or kind == "goblin":
        # hood / bandana
        hood_c = cloth if kind == "ranger" else hair
        fc.poly([(17 + hx, 8 + hy), (24 + hx, 4 + hy), (31 + hx, 8 + hy), (31 + hx, 12 + hy), (28 + hx, 8 + hy), (19 + hx, 9 + hy), (19 + hx, 15 + hy), (16 + hx, 12 + hy)], hood_c)
        fc.rect(17 + hx, 7 + hy, 29 + hx, 8 + hy, cloth_dk if kind == "ranger" else accent)
        if kind == "goblin":
            # pointy goblin ears sticking left/back
            fc.poly([(18 + hx, 12 + hy), (12 + hx, 10 + hy), (18 + hx, 15 + hy)], skin)
            fc.px(13 + hx, 11 + hy, skin)
    else:
        # knight / tank helm or hair+headband
        if pal.get("weapon") == "mace":
            fc.rect(18 + hx, 5 + hy, 30 + hx, 11 + hy, armor)
            fc.rect(18 + hx, 5 + hy, 30 + hx, 7 + hy, armor_hi)
            fc.rect(18 + hx, 9 + hy, 20 + hx, 16 + hy, armor_dk)
            fc.rect(29 + hx, 9 + hy, 30 + hx, 16 + hy, armor_dk)
        else:
            fc.rect(18 + hx, 5 + hy, 30 + hx, 10 + hy, armor)
            fc.rect(18 + hx, 5 + hy, 30 + hx, 6 + hy, armor_hi)
            fc.rect(18 + hx, 9 + hy, 20 + hx, 16 + hy, armor_dk)
            fc.rect(24 + hx, 7 + hy, 30 + hx, 8 + hy, accent)
            # red plume
            fc.poly([(19 + hx, 5 + hy), (14 + hx, 2 + hy), (12 + hx, 6 + hy), (19 + hx, 7 + hy)], shade(pal["plume"], 1.0))

    # Front arm + weapon + shield placement by pose
    arm_x, arm_y = 29 + bx, 23 + by + crouch
    wpose = pose_spec.get("weapon", "idle")

    if pal["weapon"] == "bow":
        # off-hand bow extended forward, draw hand near string
        if wpose == "back":
            fc.line(arm_x - 1, arm_y, hx + 20, arm_y - 1, armor_dk, 3)
            fc.line(arm_x - 2, arm_y, arm_x - 9, arm_y, skin, 3)
            draw_bow(fc, arm_x + 8, arm_y, "back", pal)
        elif wpose == "thrust":
            fc.line(arm_x - 1, arm_y, arm_x + 7, arm_y, armor_dk, 3)
            draw_bow(fc, arm_x + 2, arm_y, "thrust", pal)
        else:
            fc.line(arm_x - 2, arm_y, arm_x + 5, arm_y + 2, armor_dk, 3)
            draw_bow(fc, arm_x + 5, arm_y + 1, "idle", pal)
    elif pal["weapon"] == "staff":
        if wpose in ("staff_up", "cast"):
            fc.line(arm_x - 1, arm_y, arm_x + 4, arm_y - 7, skin, 3)
            draw_staff(fc, arm_x + 4, arm_y - 5, "cast", pal, burst=(wpose == "cast"))
        else:
            fc.line(arm_x - 1, arm_y, arm_x + 3, arm_y + 2, skin, 3)
            draw_staff(fc, arm_x + 3, arm_y + 2, "idle", pal)
    else:
        # sword / mace / greatsword arm
        if wpose == "back":
            fc.line(arm_x - 1, arm_y, arm_x - 3, arm_y - 7, armor_dk, 3)
            hand = (arm_x - 3, arm_y - 7)
        elif wpose in ("thrust", "slash"):
            fc.line(arm_x - 1, arm_y, arm_x + 6, arm_y - 1, armor_dk, 3)
            hand = (arm_x + 6, arm_y - 1)
        else:
            fc.line(arm_x - 1, arm_y, arm_x + 3, arm_y + 3, armor_dk, 3)
            hand = (arm_x + 3, arm_y + 3)
        if pal["weapon"] == "sword":
            draw_sword(fc, hand[0], hand[1], wpose, pal, pose_spec.get("t", 0))
        else:
            draw_greatsword(fc, hand[0], hand[1], wpose, pal) if pal["weapon"] == "greatsword" else draw_mace(fc, hand[0], hand[1], wpose, pal)

        # Shield (off-hand)
        if kind in ("melee", "tank", "boss"):
            if pose_spec.get("guard", False):
                sx = 27 + bx
                sy = 20 + by + crouch
                draw_shield(fc, sx, sy, pal, big=(kind in ("tank", "boss")), flash=pose_spec.get("flash", 0))
            else:
                sx = 22 + bx + (2 if wpose in ("thrust", "slash") else 0)
                sy = 24 + by + crouch
                draw_shield(fc, sx, sy, pal, big=False, flash=0)

    # Defense barrier shimmer pixels
    if pose_spec.get("guard", False):
        sh = (140, 225, 255, int(pose_spec.get("barrier_a", 170)))
        for dx, dy in [(39, 15), (42, 20), (43, 26), (42, 32), (39, 37)]:
            xx = min(46, max(0, dx + bx))
            yy = min(46, max(0, dy + by + crouch))
            fc.px(xx, yy, sh)
            if pose_spec.get("flash", 0) > 1:
                fc.px(xx + 1, yy, sh)

    # Hurt impact stars (row 4 frames 0-1)
    if pose_spec.get("impact", 0) > 0:
        ic = (255, 240, 160, 255)
        for sx, sy in [(14, 5), (33, 4), (37, 11), (10, 11)]:
            xx, yy = sx + int(pose_spec.get("dx", 0)), sy + int(pose_spec.get("dy", 0))
            fc.px(xx, yy, ic)
            if pose_spec.get("impact", 0) > 1:
                fc.px(xx + 1, yy, ic)
                fc.px(xx, yy + 1, ic)

    return fc.finish()


POSES = {
    "idle": [
        {"dy": 0, "cape": 0, "weapon": "idle"},
        {"dy": -1, "cape": 1, "weapon": "idle"},
        {"dy": -1, "cape": 0, "weapon": "idle"},
        {"dy": 0, "cape": -1, "weapon": "idle"},
    ],
    "run": [
        {"dy": 0, "l_leg": -3, "r_leg": 3, "l_lift": 1, "r_lift": 0, "cape": 3, "weapon": "idle"},
        {"dy": -2, "l_leg": 0, "r_leg": 0, "l_lift": 2, "r_lift": 1, "cape": 4, "weapon": "idle"},
        {"dy": 0, "l_leg": 3, "r_leg": -3, "l_lift": 0, "r_lift": 1, "cape": 3, "weapon": "idle"},
        {"dy": -1, "l_leg": 0, "r_leg": 0, "l_lift": 1, "r_lift": 2, "cape": 2, "weapon": "idle"},
    ],
    "attack_melee": [
        {"dx": -1, "dy": 1, "weapon": "back", "cape": -1},
        {"dx": -2, "dy": 0, "weapon": "back", "cape": -2},
        {"dx": 3, "dy": 0, "weapon": "thrust", "cape": 4},
        {"dx": 4, "dy": 1, "weapon": "slash", "cape": 5},
    ],
    "attack_ranger": [
        {"dx": -1, "dy": 1, "weapon": "back", "cape": -1},
        {"dx": -2, "dy": 0, "weapon": "back", "cape": -2},
        {"dx": 2, "dy": 0, "weapon": "thrust", "cape": 3},
        {"dx": 1, "dy": 0, "weapon": "thrust", "cape": 2},
    ],
    "cast": [
        {"dx": -1, "dy": 1, "weapon": "idle", "cape": 0},
        {"dx": 0, "dy": -1, "weapon": "staff_up", "cape": 2},
        {"dx": 1, "dy": -1, "weapon": "cast", "cape": 3},
        {"dx": 1, "dy": 0, "weapon": "cast", "cape": 1},
    ],
    "defense": [
        {"dy": 2, "crouch": 1, "guard": True, "weapon": "back", "flash": 0, "barrier_a": 130},
        {"dy": 2, "crouch": 1, "guard": True, "weapon": "back", "flash": 1, "barrier_a": 175},
        {"dy": 2, "crouch": 1, "guard": True, "weapon": "back", "flash": 2, "barrier_a": 215},
        {"dy": 2, "crouch": 1, "guard": True, "weapon": "back", "flash": 1, "barrier_a": 175},
    ],
    "hurt_death": [
        {"dx": -2, "dy": 0, "weapon": "back", "impact": 1, "cape": -2},
        {"dx": -3, "dy": 1, "weapon": "back", "impact": 2, "cape": -3},
        {"dx": -1, "dy": 3, "crouch": 2, "collapse": 1, "weapon": "idle", "cape": 0},
        {"collapse": 2},
    ],
}


def build_sheet(key, pal):
    kind = pal["kind"]
    atk_poses = POSES["cast"] if kind == "caster" else (POSES["attack_ranger"] if kind in ("ranger",) else POSES["attack_melee"])
    rows = [POSES["idle"], POSES["run"], atk_poses, POSES["defense"], POSES["hurt_death"]]
    cell_w, cell_h = 64, 64
    pad_x = (cell_w - FRAME_W) // 2   # 8: legacy FOOT_X 24 -> 32
    pad_y = 54 - FEET_Y               # 13: legacy FEET_Y 41 -> 54
    sheet = Image.new("RGBA", (cell_w * COLS, cell_h * ROWS), (0, 0, 0, 0))
    for r, row in enumerate(rows):
        for c, ps in enumerate(row):
            frame = render_frame(pal, ps)
            sheet.alpha_composite(frame, (c * cell_w + pad_x, r * cell_h + pad_y))
    return sheet


def build_shadow():
    im = Image.new("RGBA", (32, 12), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.ellipse([1, 1, 30, 10], fill=(5, 7, 14, 95))
    d.ellipse([4, 2, 27, 9], fill=(4, 6, 12, 135))
    d.ellipse([8, 3, 23, 8], fill=(3, 4, 10, 165))
    return im


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    hero_dir = os.path.join(root, "assets", "battle", "heroes")
    enemy_dir = os.path.join(root, "assets", "battle", "enemies")
    os.makedirs(hero_dir, exist_ok=True)
    os.makedirs(enemy_dir, exist_ok=True)
    for key in ["hero_1", "hero_2", "hero_3", "hero_4"]:
        build_sheet(key, THEMES[key]).save(os.path.join(hero_dir, f"{key}.png"))
        print(f"wrote assets/battle/heroes/{key}.png (256x320 RGBA, 64px cells)")
    build_sheet("goblin", THEMES["goblin"]).save(os.path.join(enemy_dir, "goblin.png"))
    build_sheet("boss_warden", THEMES["boss_warden"]).save(os.path.join(enemy_dir, "boss_warden.png"))
    print("wrote enemy sheets goblin.png / boss_warden.png")
    build_shadow().save(os.path.join(root, "assets", "battle", "shadow.png"))
    print("wrote assets/battle/shadow.png")

    # Optional QA preview contact sheet (only if QA dir exists)
    qa_dir = os.path.join(root, "logs", "qa_v3")
    if os.path.isdir(qa_dir):
        keys = ["hero_1", "hero_2", "hero_3", "hero_4", "goblin", "boss_warden"]
        scale = 2
        sheet_px_w = 64 * COLS
        sheet_px_h = 64 * ROWS
        prev = Image.new("RGBA", (sheet_px_w * scale * 3 + 80, sheet_px_h * scale * 2 + 60), (16, 22, 36, 255))
        # checkerboard behind for transparency verification
        d = ImageDraw.Draw(prev)
        for yy in range(0, prev.height, 16):
            for xx in range(0, prev.width, 16):
                if (xx // 16 + yy // 16) % 2 == 0:
                    d.rectangle([xx, yy, xx + 15, yy + 15], fill=(24, 32, 48, 255))
        for idx, k in enumerate(keys):
            src_path = os.path.join(hero_dir, f"{k}.png") if k.startswith("hero") else os.path.join(enemy_dir, f"{k}.png")
            src = Image.open(src_path)
            big = src.resize((sheet_px_w * scale, sheet_px_h * scale), Image.NEAREST)
            col, row = idx % 3, idx // 3
            prev.alpha_composite(big, (20 + col * (sheet_px_w * scale + 15), 20 + row * (sheet_px_h * scale + 20)))
        prev.save(os.path.join(qa_dir, "sprites_contact_sheet.png"))
        print("saved QA contact sheet to logs/qa_v3/sprites_contact_sheet.png")


if __name__ == "__main__":
    main()
