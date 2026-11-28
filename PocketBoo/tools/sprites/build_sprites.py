#!/usr/bin/env python3
"""
PocketBoo sprite pipeline — the single source of truth for all creature art.

Every creature is composed from:
  1. a species body (silhouette built from simple shapes, auto-outlined + shaded)
  2. a face expression drawn at the species' eye/mouth anchors
  3. pose props (bed, mug, headband, sweat, Zs, ...) layered around the body

Because every pose re-uses the exact same body + anchors, proportions, outline
and palette stay identical between poses (the "same creature, different
activity" rule from the brief).

Outputs (run from the PocketBoo/ folder):  python3 tools/sprites/build_sprites.py
  Shared/Characters/Generated/SpriteData.swift      frames + palettes for SwiftUI
  Art/Characters/<Species>/<id>_<pose>.png          transparent PNGs (8x scale)
  Art/preview_sheet.png                             contact sheet for review
  PocketBoo/Resources/Assets.xcassets/AppIcon...    1024px app icon

Pixel legend (frame chars):
  .  transparent
  O  creature outline (per color variant)   B body   S shade   H highlight
  A  species accent    G species accent dark
  E  eye   W white   C cheek   M mouth
  X  prop outline  R red/pink  T sweat  L motion lines  Y sparkle  Z sleep z
  Q  question mark  U mug  u mug shade  K blanket  k blanket pattern
  P  pillow  D wood  d wood dark  N cushion  n cushion shade  V steam
"""
from __future__ import annotations

import json
import math
import os
import sys

from PIL import Image

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
W = H = 32

# ---------------------------------------------------------------- palettes --

VARIANTS = {
    # id: (body, shade, highlight, outline, display name)
    "vanilla": ("FFF4E0", "F0D6B4", "FFFFFF", "6B4E5A", "Vanilla"),
    "rose":    ("FFCADB", "F2A2BD", "FFEDF3", "7A4560", "Rose"),
    "peach":   ("FFD8C4", "F4B39A", "FFF1E9", "7A4A4A", "Peach"),
    "butter":  ("FFEFB0", "F2D27A", "FFFBE6", "7A5E3A", "Butter"),
    "mint":    ("CFF0DC", "A3DABB", "F1FBF5", "3F6650", "Mint"),
    "sky":     ("CDE5FA", "A3C8EC", "EEF7FF", "46597E", "Sky"),
    "lilac":   ("E4D6FA", "C5AFEE", "F7F1FF", "5E4A7E", "Lilac"),
    "peony":   ("F7B8CD", "E68AAA", "FFE4EE", "7A3A58", "Peony"),
    "lily":    ("FFF7F0", "F0D9CF", "FFFFFF", "7A5A62", "Lily"),
}

SPECIES_ACCENTS = {
    # id: (accent, accent dark)
    "bun":    ("F7A8C0", "D97A98"),
    "bloop":  ("FFFFFF", "A3C8EC"),
    "mochi":  ("F7A8C0", "E0729A"),
    "boo":    ("C5AFEE", "8F78C2"),
    "pip":    ("FFA94D", "D9822B"),
    "sprout": ("7CCB7A", "3F8A4F"),
}

FIXED = {
    "E": "3B2D40", "W": "FFFFFF", "C": "F59AB4", "M": "7A3E4F",
    "X": "6E5A78", "R": "F06C8B", "T": "8ED0F2", "L": "B7A6C9",
    "Y": "FFD15C", "Z": "9F8CE0", "Q": "8E79B0", "U": "FBF6EE",
    "u": "DCCDB9", "K": "9DB4F0", "k": "C9D6FB", "P": "FFFFFF",
    "D": "C49372", "d": "8E6449", "N": "F4B5C8", "n": "E08FA8",
    "V": "FFFFFF", "F": "6E5A78",
    # Peony (brand flower #1): soft blush outer petals -> deep rose heart
    "I": "FCD7E3", "J": "F4A3BE", "j": "DE6E96", "q": "A8456E",
    # Lily (brand flower #2): cream petals, blush throat, coral freckles, golden stamens
    "l": "FFF8F2", "m": "F6D3D6", "o": "E98579", "e": "F2B33D", "r": "B98890",
    # Foliage
    "g": "8DC58A", "h": "4F8E5E",
}

SPECIES = [
    # id, display, default color, personality, tagline
    ("bun", "Bun", "rose", "Gentle · Sleepy · Affectionate", "A tiny round bun with floppy ears."),
    ("bloop", "Bloop", "sky", "Silly · Expressive · Playful", "A squishy little blob of joy."),
    ("mochi", "Mochi", "vanilla", "Cozy · Cuddly · Relaxed", "Soft as a marshmallow, twice as sweet."),
    ("boo", "Boo", "lilac", "Mischievous · Playful · Mysterious", "A tiny ghost who floats beside you."),
    ("pip", "Pip", "butter", "Energetic · Curious · Cheerful", "A pocket-sized bird with big plans."),
    ("sprout", "Sprout", "mint", "Calm · Gentle · Nature-loving", "A little plant friend with a happy leaf."),
]

POSES = ["idle", "awake", "sleeping", "exercising", "recovering", "stressed", "unknown"]

# ------------------------------------------------------------ shape helpers --

def ellipse(cx, cy, rx, ry, power=2.0):
    pts = set()
    for y in range(H):
        for x in range(W):
            dx = abs((x + 0.5 - cx) / rx)
            dy = abs((y + 0.5 - cy) / ry)
            if dx ** power + dy ** power <= 1.0:
                pts.add((x, y))
    return pts


def rect(x0, y0, x1, y1):
    return {(x, y) for x in range(x0, x1 + 1) for y in range(y0, y1 + 1)}


def from_art(ox, oy, rows, ch=None):
    """Hand-drawn mini sprite -> dict of (x,y): char. '.' = empty."""
    out = {}
    for j, row in enumerate(rows):
        for i, c in enumerate(row):
            if c != ".":
                out[(ox + i, oy + j)] = ch or c
    return out


def neighbors4(p):
    x, y = p
    return [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]


class Body:
    """A species silhouette: regions (mask + fill + outline char), anchors."""

    def __init__(self, sid):
        self.sid = sid
        self.regions = []          # list of (mask, fill_char, outline_char, shaded)
        self.details = {}          # interior details painted after shading
        self.eye_y = 19
        self.eye_l = 12            # left eye x (2px wide)
        self.eye_r = 18            # right eye x
        self.mouth_x = 15.5        # center
        self.cheek_dx = 2
        self.top_y = 13            # top of head (for headband / question mark)
        self.bottom_y = 27
        self.left_x = 8
        self.right_x = 23
        self.feet = True
        self.floats = False
        self.feet_char = "O"

    def add(self, mask, fill="B", outline="O", shaded=True):
        self.regions.append((set(mask), fill, outline, shaded))

    def union(self):
        u = set()
        for m, *_ in self.regions:
            u |= m
        return u

    def render(self):
        """Returns dict (x,y)->char for the body alone (outlined + shaded)."""
        out = {}
        union = self.union()
        if not union:
            return out
        ys = [p[1] for p in union]
        top, bot = min(ys), max(ys)
        for mask, fill, outline, shaded in self.regions:
            for p in mask:
                edge = any(n not in union for n in neighbors4(p))
                if edge:
                    out[p] = outline
                else:
                    out[p] = fill
        # shading only on the main region (first) interior
        main = self.regions[0][0]
        mys = [p[1] for p in main]
        mtop, mbot = min(mys), max(mys)
        mxs = [p[0] for p in main]
        mleft, mright = min(mxs), max(mxs)
        for p in main:
            if out.get(p) != "B":
                continue
            x, y = p
            # bottom shade band + right side rim
            below = (x, y + 1)
            right = (x + 1, y)
            if y >= mbot - 2 and out.get((x, y + 2), "O") in ("O", None) or out.get(below) in ("O",) and y > (mtop + mbot) / 2:
                out[p] = "S"
            elif out.get(right) == "O" and y > (mtop + mbot) / 2 - 1:
                out[p] = "S"
        # highlight: small arc near upper-left
        hx = mleft + 2 + (1 if (mright - mleft) > 14 else 0)
        hy = mtop + 2
        for p in [(hx, hy + 1), (hx + 1, hy), (hx, hy + 2)]:
            if out.get(p) == "B":
                out[p] = "H"
        for p, c in self.details.items():
            if p in out and out[p] not in ("O",):
                out[p] = c
        return out


# ----------------------------------------------------------------- species --

def make_body(sid) -> Body:
    b = Body(sid)
    if sid == "bun":
        b.add(ellipse(16, 20.5, 8.5, 7))
        # left ear: upright, slight outward tilt
        ear_l = ellipse(11.5, 10.5, 2.3, 5.2)
        # right ear: rises then flops outward
        ear_r = ellipse(19.5, 11.5, 2.3, 4.4) | ellipse(22.3, 7.6, 2.8, 1.8)
        b.add(ear_l)
        b.add(ear_r)
        for p in ellipse(11.5, 10.8, 0.9, 3.6):
            b.details[p] = "A"
        for p in ellipse(19.5, 12, 0.9, 3):
            b.details[p] = "A"
        b.eye_y, b.eye_l, b.eye_r = 19, 11, 19
        b.top_y = 14
        b.left_x, b.right_x = 8, 23
    elif sid == "bloop":
        b.add(ellipse(16, 21.5, 9.5, 6) | ellipse(16, 18.5, 6.5, 5))
        # slime tip curling to the right
        b.add({(15, 12), (16, 12), (15, 13), (16, 13), (17, 11), (16, 11), (18, 11), (18, 10)})
        # glossy shine detail
        for p in [(11, 17), (12, 16), (11, 18)]:
            b.details[p] = "A"
        b.eye_y, b.eye_l, b.eye_r = 20, 11, 19
        b.top_y = 15
        b.left_x, b.right_x = 6, 25
        b.feet = False
    elif sid == "mochi":
        b.add(ellipse(16, 20.5, 8.5, 7, power=3.2))
        # sakura blossom on top
        bl = from_art(17, 11, [
            ".A.",
            "AGA",
            ".A.",
        ])
        b.add({p for p, c in bl.items()}, fill="A", outline="G", shaded=False)
        b.details[(18, 12)] = "G"
        b.eye_y, b.eye_l, b.eye_r = 19, 11, 19
        b.top_y = 14
        b.left_x, b.right_x = 8, 23
    elif sid == "boo":
        head = ellipse(16, 17, 7.5, 7.5)
        skirt = rect(9, 17, 22, 24)
        scallops = set()
        for cx in (10.5, 15.5, 20.5):
            scallops |= ellipse(cx + 0.5, 24.5, 2.2, 2.0)
        curl = {(16, 9), (17, 8), (18, 8), (16, 8)}
        b.add(head | skirt | scallops | curl)
        b.eye_y, b.eye_l, b.eye_r = 16, 11, 18
        b.top_y = 10
        b.left_x, b.right_x = 8, 23
        b.feet = False
        b.floats = True
        b.bottom_y = 26
    elif sid == "pip":
        b.add(ellipse(15.5, 20.5, 8, 7))
        # head tuft
        b.add({(14, 12), (15, 11), (15, 12), (16, 13), (13, 13), (14, 13), (16, 12)})
        # beak (accent)
        beak = {(23, 19), (24, 19), (23, 20), (24, 20), (25, 20), (23, 21)}
        b.add(beak, fill="A", outline="G", shaded=False)
        # wing (detail arc on left side)
        for p in [(9, 21), (10, 22), (10, 23), (11, 23), (12, 23), (9, 22)]:
            b.details[p] = "S"
        b.eye_y, b.eye_l, b.eye_r = 18, 12, 19
        b.cheek_dx = 2
        b.top_y = 14
        b.left_x, b.right_x = 7, 23
        b.feet_char = "A"
    elif sid == "sprout":
        b.add(ellipse(16, 21, 8.5, 6.5))
        stem = {(16, 13), (16, 14), (15, 12)}
        leaf_l = ellipse(12.5, 11, 3, 1.7)
        leaf_r = ellipse(19.5, 10, 3.4, 1.9)
        b.add(stem, fill="G", outline="G", shaded=False)
        b.add(leaf_l, fill="A", outline="G", shaded=False)
        b.add(leaf_r, fill="A", outline="G", shaded=False)
        b.details[(19, 10)] = "G"
        b.details[(20, 10)] = "G"
        b.details[(12, 11)] = "G"
        b.eye_y, b.eye_l, b.eye_r = 20, 11, 19
        b.top_y = 15
        b.left_x, b.right_x = 7, 24
    return b


# ------------------------------------------------------------------- faces --

def face(b: Body, expr: str, dx=0, dy=0):
    out = {}
    ey = b.eye_y + dy
    el, er = b.eye_l + dx, b.eye_r + dx
    mx = int(math.floor(b.mouth_x)) + dx + (1 if b.sid == "pip" else 0)
    my = ey + 3

    def put(x, y, c):
        out[(x, y)] = c

    def cheeks():
        put(el - b.cheek_dx, ey + 2, "C"); put(el - b.cheek_dx + 1, ey + 2, "C")
        put(er + b.cheek_dx, ey + 2, "C"); put(er + b.cheek_dx + 1, ey + 2, "C")

    if expr in ("open", "looking"):
        shift = -1 if expr == "looking" else 0
        for x0 in (el, er):
            put(x0, ey, "E"); put(x0 + 1, ey, "E")
            put(x0, ey + 1, "E"); put(x0 + 1, ey + 1, "E")
            put(x0 + (0 if shift else 1), ey, "W")
        if expr == "looking":
            # pupils glance left: shine on the right, mouth small 'o'
            put(mx, my, "M")
        else:
            put(mx, my, "M"); put(mx + 1, my, "M")
            put(mx - 1, my - 1, "M"); put(mx + 2, my - 1, "M")
        cheeks()
    elif expr == "happy":   # ^ ^ eyes, open smile
        for x0 in (el, er):
            put(x0, ey + 1, "E"); put(x0 + 1, ey, "E"); put(x0 + 2, ey + 1, "E")
        put(mx, my, "M"); put(mx + 1, my, "M")
        put(mx, my - 1, "R"); put(mx + 1, my - 1, "R")
        cheeks()
    elif expr == "sleep":   # closed u-eyes
        for x0 in (el, er):
            put(x0, ey, "E"); put(x0 + 1, ey + 1, "E"); put(x0 + 2, ey, "E")
        put(mx, my, "M")
        cheeks()
    elif expr == "calm":    # relaxed half lids
        for x0 in (el, er):
            put(x0, ey + 1, "E"); put(x0 + 1, ey + 1, "E"); put(x0 + 2, ey + 1, "E")
            put(x0 + 1, ey + 2, "E")
        put(mx, my + 1, "M"); put(mx + 1, my + 1, "M")
        cheeks()
    elif expr == "fluster":  # > < eyes, wobbly mouth
        put(el, ey - 1, "E"); put(el + 1, ey, "E"); put(el, ey + 1, "E")
        put(er + 1, ey - 1, "E"); put(er, ey, "E"); put(er + 1, ey + 1, "E")
        put(mx - 1, my, "M"); put(mx, my - 1, "M"); put(mx + 1, my, "M"); put(mx + 2, my - 1, "M")
        cheeks()
    elif expr == "determined":
        for x0 in (el, er):
            put(x0, ey, "E"); put(x0 + 1, ey, "E")
            put(x0, ey + 1, "E"); put(x0 + 1, ey + 1, "E")
            put(x0 + 1, ey, "W")
        put(mx, my, "M"); put(mx + 1, my, "M"); put(mx, my - 1, "R"); put(mx + 1, my - 1, "R")
        cheeks()
    return out


# ------------------------------------------------------------------- props --

def z_letter(ox, oy, big=False):
    rows = ["ZZZZ", "..Z.", ".Z..", "ZZZZ"] if big else ["ZZZ", ".Z.", "ZZZ"]
    return from_art(ox, oy, rows)


def sparkle(ox, oy):
    return from_art(ox, oy, [".Y.", "YWY", ".Y."])


def heart_small(ox, oy):
    return from_art(ox, oy, ["R.R", "RRR", ".R."])


def shift(d, dx, dy):
    return {(x + dx, y + dy): c for (x, y), c in d.items()}


def compose(sid, pose):
    b = make_body(sid)
    base_dy = -1 if b.floats else 0
    dy = base_dy
    dx = 0
    under, over = {}, {}
    expr = "open"
    feet = "stand" if b.feet else None

    if pose == "idle":
        expr = "open"
        # a little peony held in front — PocketBoo's signature flower
        fx = b.right_x - 4 if sid != "pip" else b.left_x + 1
        over.update(from_art(fx, b.bottom_y - 5 + dy, [
            ".qqq.",
            "qIJIq",
            "qJjJq",
            ".qJq.",
            "..h..",
            ".gh..",
        ]))
    elif pose == "awake":
        expr = "happy"
        # waving arm on the right, raised
        if sid == "pip":  # wave with the left wing so the beak stays clear
            arm = ellipse(b.left_x - 0.5, b.eye_y - 4.0, 1.8, 2.4) | ellipse(b.left_x + 1.0, b.eye_y - 1.5, 1.4, 1.4)
        else:
            arm = ellipse(b.right_x + 2.0, b.eye_y - 4.0, 1.8, 2.4) | ellipse(b.right_x + 0.5, b.eye_y - 1.5, 1.4, 1.4)
        over["arm"] = arm
        over.update(sparkle(3, 6))
        over.update(sparkle(26, 3))
        if sid == "pip":
            over.update(from_art(b.left_x - 4, b.eye_y - 8, ["L.", ".L", "L."]))
        else:
            over.update(from_art(b.right_x + 4, b.eye_y - 8, [".L", "L.", ".L"]))
    elif pose == "sleeping":
        expr = "sleep"
        dy = base_dy + 1
        feet = None
        # wooden headboard arch behind the creature
        head = {p for p in ellipse(16, 21, 13.5, 9.5) if p[1] <= 25}
        for p in head:
            if any(n not in head for n in neighbors4(p)) or p[1] == 25:
                under[p] = "d"
            elif p[0] in (9, 16, 23) and p[1] > 14:
                under[p] = "d"
            else:
                under[p] = "D"
        # blanket in front, tucked up to the chin
        blanket = rect(2, 25, 29, 29) | ellipse(16, 25.3, 14, 1.4)
        for (x, y) in blanket:
            if any(n not in blanket for n in neighbors4((x, y))):
                over[(x, y)] = "X"
            elif y <= 25:
                over[(x, y)] = "k"
            elif (x + 2 * y) % 5 == 0 and y > 26:
                over[(x, y)] = "J"   # peony-print blanket
            else:
                over[(x, y)] = "K"
        for x in range(2, 30):
            over[(x, 30)] = "d"
        over[(3, 31)] = "d"; over[(28, 31)] = "d"
        over.update(z_letter(24, 6, big=True))
        over.update(z_letter(28, 2))
        over.update(from_art(4, 5, [".Y.", "YWY", ".Y."]))
    elif pose == "exercising":
        expr = "determined"
        dy = base_dy - 2
        feet = "run" if b.feet else None
        # sweatband
        over["band"] = b.top_y + 1 + dy
        # sweat drop + speed lines
        over.update(from_art(b.right_x + 2, b.eye_y - 6 + dy, [".T", "TT", "TT"]))
        over.update(from_art(0, 17, ["LLLL"]))
        over.update(from_art(1, 21, ["LLL"]))
        over.update(from_art(0, 25, ["LLLL"]))
        over.update(from_art(3, 29, ["VV.", "VVV"] if b.feet else []))
    elif pose == "recovering":
        expr = "calm"
        feet = None
        # cushion under
        cush = ellipse(16, 28.5, 12, 2.6)
        for p in cush:
            if any(n not in cush for n in neighbors4(p)):
                under[p] = "X"
            elif p[1] >= 29:
                under[p] = "n"
            else:
                under[p] = "N"
        # mug held in front
        mug = from_art(17 + (1 if sid == "pip" else 0), 23 + dy, [
            "XXXXX..",
            "XUUUXXX",
            "XUUuX.X",
            "XUUuXXX",
            ".XXXX..",
        ])
        over.update(mug)
        over.update(from_art(18, 18, [".V", "V.", ".V"]))
        over.update(from_art(20, 17, ["V.", ".V", "V."]))
        over.update(heart_small(26, 8))
    elif pose == "stressed":
        expr = "fluster"
        dx = 0
        over.update(from_art(b.left_x - 1, b.eye_y - 5, [".T", "TT", "TT"]))
        # scribble cloud above head
        over.update(from_art(20, b.top_y - 6 if b.top_y > 9 else 2, [
            ".RRR.",
            "R.R.R",
            ".RR.R",
            "R..R.",
        ]))
        over.update(from_art(b.right_x + 3, 16, ["L", "L", ".", "L"]))
        over.update(from_art(b.left_x - 4, 18, ["L", "L", ".", "L"]))
    elif pose == "unknown":
        expr = "looking"
        over.update(from_art(24, 4, [
            ".QQQ.",
            "Q...Q",
            "...Q.",
            "..Q..",
            ".....",
            "..Q..",
        ]))

    if (b.floats or pose == "exercising") and pose not in ("sleeping", "recovering"):
        for p in ellipse(16, 30, 7 if b.floats else 6, 1.1):
            under.setdefault(p, "F")

    # ---- assemble frame ----
    frame = {}
    for p, c in shift(under, 0, 0).items():
        frame[p] = c

    body = b.render()
    arm = over.pop("arm", None)
    band = over.pop("band", None)

    if arm:
        # re-render body with arm in union so the outline wraps the arm
        b.add(arm)
        body = b.render()

    body = shift(body, dx, dy)
    for p, c in body.items():
        frame[p] = c

    if band is not None:
        # sweatband across forehead (inside body only)
        for (x, y), c in list(frame.items()):
            if y in (band, band + 1) and c in ("B", "S", "H") and (x, y) in body:
                frame[(x, y)] = "R" if y == band else ("W" if x % 3 == 0 else "R")

    # face
    for p, c in face(b, expr, dx, dy).items():
        if p in body:
            frame[p] = c

    # feet
    if feet:
        fc = b.feet_char
        yb = b.bottom_y + dy
        if feet == "stand":
            for fx in (12, 18):
                for p in [(fx, yb), (fx + 1, yb), (fx + 2, yb)]:
                    if p not in body or body[p] == "O":
                        frame[p] = fc if fc != "O" else "O"
                if fc == "A":
                    frame[(fx, yb + 1)] = "G"; frame[(fx + 1, yb + 1)] = "G"; frame[(fx + 2, yb + 1)] = "G"
                else:
                    frame[(fx, yb + 1)] = "O"; frame[(fx + 1, yb + 1)] = "O"; frame[(fx + 2, yb + 1)] = "O"
        else:
            # running: back foot kicked, front foot reaching
            outline = "G" if fc == "A" else "O"
            fill = "A" if fc == "A" else "S"
            for p, c in from_art(9, yb + 1, ["OOO.", "OSSO", ".OO."]).items():
                frame[p] = {"O": outline, "S": fill}[c]
            for p, c in from_art(19, yb + 1, [".OOO", "OSSO", "OOO."]).items():
                frame[p] = {"O": outline, "S": fill}[c]

    for p, c in over.items():
        if isinstance(p, tuple):
            frame[p] = c

    # bake to rows
    rows = []
    for y in range(H):
        row = "".join(frame.get((x, y), ".") for x in range(W))
        rows.append(row)
    return rows


# ------------------------------------------------------------- decorations --

DECORATIONS = {
    "moon": [
        "..XXX..",
        ".XYYYX.",
        "XYYYX..",
        "XYYX...",
        "XYYYX..",
        ".XYYYX.",
        "..XXX..",
    ],
    "star": [
        ".Y.",
        "YWY",
        ".Y.",
    ],
    "sun": [
        "..Y..Y..Y..",
        "...........",
        "Y...XXX...Y",
        "...XYYYX...",
        "..XYYWYYX..",
        "Y.XYYYYYX.Y",
        "..XYYYYYX..",
        "...XYYYX...",
        "Y...XXX...Y",
        "...........",
        "..Y..Y..Y..",
    ],
    "cloud": [
        "...XXX.....",
        "..XWWWXXX..",
        ".XWWWWWWWX.",
        "XWWWWWWWWWX",
        ".XXXXXXXXX.",
    ],
    "heart": [
        ".XX.XX.",
        "XRRXRRX",
        "XRWRRRX",
        ".XRRRX.",
        "..XRX..",
        "...X...",
    ],
    "leaf": [
        "..GG",
        ".GAG",
        "GAG.",
        "GG..",
    ],
    "sprig": [
        ".A.A.",
        "AGAGA",
        ".AGA.",
        "..G..",
        "..G..",
    ],
    "plant": [
        ".A.A.",
        "AAGAA",
        ".AGA.",
        "XXXXX",
        "XDDDX",
        ".XdX.",
    ],
    "window_day": [
        "XXXXXXXXXX",
        "XkkkkXkkkX",
        "XkWWkXkkkX",
        "XkkkkXkYkX",
        "XXXXXXXXXX",
        "XkkkkXkkkX",
        "XkkkkXkkkX",
        "XXXXXXXXXX",
    ],
    "window_night": [
        "XXXXXXXXXX",
        "XEEEEXEEEX",
        "XEYEEXEEEX",
        "XEEEEXEEYX",
        "XXXXXXXXXX",
        "XEEEEXEYEX",
        "XEEYEXEEEX",
        "XXXXXXXXXX",
    ],
}


# ----------------------------------------------------------------- flowers --
# Peonies and lilies are PocketBoo's signature flowers. Generated from shapes
# (like the creature bodies) so every size shares one consistent style.

def rot_ellipse(cx, cy, a, b, theta, w, h):
    pts = set()
    ct, st = math.cos(theta), math.sin(theta)
    for y in range(h):
        for x in range(w):
            dx, dy = x + 0.5 - cx, y + 0.5 - cy
            u = dx * ct + dy * st
            v = -dx * st + dy * ct
            if (u / a) ** 2 + (v / b) ** 2 <= 1:
                pts.add((x, y))
    return pts


def to_rows(px, w, h):
    return ["".join(px.get((x, y), ".") for x in range(w)) for y in range(h)]


def outline(px, region, ch):
    for p in region:
        if any(n not in region for n in neighbors4(p)):
            px[p] = ch


def make_peony(r, leaves=True):
    """Round, ruffled bloom: scalloped rim, layered rings deepening to the heart."""
    w = int(r * 2 + 3)
    h = int(r * 2 + (4 if leaves else 3))
    cx, cy = w / 2, r + 1.5
    px = {}
    if leaves:
        lf = rot_ellipse(cx - r * 0.75, cy + r * 0.85, r * 0.6, r * 0.28, 0.5, w, h) | \
             rot_ellipse(cx + r * 0.75, cy + r * 0.85, r * 0.6, r * 0.28, -0.5, w, h)
        for p in lf:
            px[p] = "g"
        outline(px, lf, "h")
    bloom = ellipse(cx, cy, r * 0.82, r * 0.78)
    n = 8
    for k in range(n):
        ang = 2 * math.pi * k / n
        bloom |= ellipse(cx + math.cos(ang) * r * 0.68, cy + math.sin(ang) * r * 0.62, r * 0.36, r * 0.34)
    bloom = {p for p in bloom if p[0] < w and p[1] < h}
    for (x, y) in bloom:
        d = math.hypot((x + 0.5 - cx) / r, (y + 0.5 - cy) / r)
        px[(x, y)] = "I" if d > 0.62 else ("J" if d > 0.3 else "j")
    # petal creases: little arcs of deeper pink
    for k in range(5):
        ang = 2 * math.pi * k / 5 + 0.3
        for t in (0.42, 0.55):
            p = (int(cx + math.cos(ang) * r * t), int(cy + math.sin(ang) * r * t))
            if p in bloom:
                px[p] = "j" if t < 0.5 else "J"
    outline(px, bloom, "q")
    return to_rows(px, w, h)


LILY_LARGE = [
    ".......r.......",
    "......rlr......",
    ".....rlllr.....",
    ".rr..rlolr..rr.",
    "rllr.rlmlr.rllr",
    "rlolrrlmlrrlolr",
    ".rllmlrmrlmllr.",
    "..rrmmeoemmrr..",
    ".rllmlrmrlmllr.",
    "rlolrrlmlrrlolr",
    "rllr.rlmlr.rllr",
    ".rr..rlolr..rr.",
    ".....rlllr.....",
    "......rlr......",
    ".......r.......",
]

LILY_SMALL = [
    "....r....",
    "...rlr...",
    "rr.rmr.rr",
    "rlrrmrrlr",
    ".rmmemmr.",
    "rlrrmrrlr",
    "rr.rmr.rr",
    "...rlr...",
    "....r....",
]


def make_lily(size="large", stem=False):
    """Star lily, hand-drawn: cream petals, blush midribs, coral freckles, golden stamens."""
    rows = list(LILY_LARGE if size == "large" else LILY_SMALL)
    if stem:
        w = len(rows[0]); c = w // 2
        rows += ["." * c + "h" + "." * (w - c - 1),
                 "." * c + "hg" + "." * (w - c - 2),
                 "." * (c - 1) + "ghgg" + "." * (w - c - 3),
                 "." * c + "h" + "." * (w - c - 1)]
    return rows


def make_bouquet():
    """Peony + lilies in a little vase — for the Together room."""
    w, h = 21, 24
    px = {}
    def stamp(rows, ox, oy):
        for y, row in enumerate(rows):
            for x, c in enumerate(row):
                if c != "." and 0 <= ox + x < w and 0 <= oy + y < h:
                    px[(ox + x, oy + y)] = c
    # stems
    for y in range(8, 16):
        px[(6, y)] = "h"; px[(14, y)] = "h"; px[(10, y + 1)] = "h"
    stamp(make_lily("small"), 1, 3)
    stamp(make_lily("small"), 11, 1)
    stamp(make_peony(4.6, leaves=False), 4, 5)
    vase = from_art(5, 15, [
        "..XXXXXXX..",
        "..XIIIIIX..",
        ".XIJJJJJIX.",
        "XIJJWJJJJIX",
        "XIJJJJJJJIX",
        "XIJJJJJJjIX",
        ".XIjjjjjIX.",
        "..XXXXXXX..",
        "...........",
    ])
    px.update(vase)
    return to_rows(px, w, h)


DECORATIONS.update({
    "peony": make_peony(6.0),
    "peony_small": make_peony(3.6),
    "peony_bloom": make_peony(5.0, leaves=False),
    "lily": make_lily("large"),
    "lily_small": make_lily("small"),
    "lily_stem": make_lily("small", stem=True),
    "bouquet": make_bouquet(),
})


# ---------------------------------------------------------------- outputs --

def hex_rgba(h, a=255):
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), a)


def palette_for(sid, variant):
    body, shade, hi, outline, _ = VARIANTS[variant]
    acc, accd = SPECIES_ACCENTS[sid]
    pal = {k: hex_rgba(v) for k, v in FIXED.items()}
    pal.update({"B": hex_rgba(body), "S": hex_rgba(shade), "H": hex_rgba(hi),
                "O": hex_rgba(outline), "A": hex_rgba(acc), "G": hex_rgba(accd)})
    pal["V"] = (255, 255, 255, 200)
    pal["F"] = hex_rgba(FIXED["F"], 60)
    pal["C"] = hex_rgba(FIXED["C"], 210)
    return pal


def render_png(rows, pal, scale):
    img = Image.new("RGBA", (W * scale, H * scale), (0, 0, 0, 0))
    px = img.load()
    for y, row in enumerate(rows):
        for x, c in enumerate(row):
            if c == ".":
                continue
            col = pal[c]
            for j in range(scale):
                for i in range(scale):
                    px[x * scale + i, y * scale + j] = col
    return img


def render_png_rows(rows, pal, scale):
    w = max(len(r) for r in rows)
    img = Image.new("RGBA", (w * scale, len(rows) * scale), (0, 0, 0, 0))
    px = img.load()
    for y, row in enumerate(rows):
        for x, c in enumerate(row):
            if c != ".":
                for j in range(scale):
                    for i in range(scale):
                        px[x * scale + i, y * scale + j] = pal[c]
    return img


def swift_string_array(rows, indent="            "):
    return "[\n" + ",\n".join(f'{indent}"{r}"' for r in rows) + f"\n{indent[:-4]}]"


def write_swift(frames):
    out_dir = os.path.join(ROOT, "Shared", "Characters", "Generated")
    os.makedirs(out_dir, exist_ok=True)
    lines = []
    lines.append("// GENERATED FILE — do not edit by hand.")
    lines.append("// Source of truth: tools/sprites/build_sprites.py")
    lines.append("// Regenerate: python3 tools/sprites/build_sprites.py")
    lines.append("")
    lines.append("import Foundation")
    lines.append("")
    lines.append("enum SpriteData {")
    lines.append(f"    static let size = {W}")
    lines.append("")
    lines.append("    /// Keyed by \"<species>_<pose>\". Each frame is 32 rows of 32 palette chars.")
    lines.append("    static let frames: [String: [String]] = [")
    for key in sorted(frames):
        lines.append(f'        "{key}": ' + swift_string_array(frames[key]) + ",")
    lines.append("    ]")
    lines.append("")
    lines.append("    static let decorations: [String: [String]] = [")
    for key in sorted(DECORATIONS):
        lines.append(f'        "{key}": ' + swift_string_array(DECORATIONS[key]) + ",")
    lines.append("    ]")
    lines.append("")
    lines.append("    /// body, shade, highlight, outline (hex RGB)")
    lines.append("    static let variants: [String: (body: String, shade: String, highlight: String, outline: String, name: String)] = [")
    for k, (b_, s, h, o, n) in VARIANTS.items():
        lines.append(f'        "{k}": ("{b_}", "{s}", "{h}", "{o}", "{n}"),')
    lines.append("    ]")
    lines.append("")
    lines.append("    static let variantOrder: [String] = [" + ", ".join(f'"{k}"' for k in VARIANTS) + "]")
    lines.append("")
    lines.append("    /// accent, accent dark (hex RGB)")
    lines.append("    static let speciesAccents: [String: (accent: String, accentDark: String)] = [")
    for k, (a, d) in SPECIES_ACCENTS.items():
        lines.append(f'        "{k}": ("{a}", "{d}"),')
    lines.append("    ]")
    lines.append("")
    lines.append("    /// Fixed palette chars shared by every creature (hex RGB).")
    lines.append("    static let fixedPalette: [Character: String] = [")
    for k, v in FIXED.items():
        lines.append(f'        "{k}": "{v}",')
    lines.append("    ]")
    lines.append("}")
    lines.append("")
    with open(os.path.join(out_dir, "SpriteData.swift"), "w") as f:
        f.write("\n".join(lines))


def write_pngs(frames):
    sheet_scale = 4
    cols = len(POSES)
    rows_n = len(SPECIES)
    pad = 8
    cell = W * sheet_scale + pad
    sheet = Image.new("RGBA", (cols * cell + pad, rows_n * cell + pad), (255, 249, 252, 255))
    bg = {
        "idle": "FFF1F6", "awake": "FBEACF", "sleeping": "E3DDF5", "exercising": "DCEBE2",
        "recovering": "E8E6D6", "stressed": "F5DFD4", "unknown": "EAE6EF",
    }
    for r, (sid, name, default, *_ ) in enumerate(SPECIES):
        d = os.path.join(ROOT, "Art", "Characters", name)
        os.makedirs(d, exist_ok=True)
        pal = palette_for(sid, default)
        for c, pose in enumerate(POSES):
            rows = frames[f"{sid}_{pose}"]
            render_png(rows, pal, 8).save(os.path.join(d, f"{sid}_{pose}.png"))
            tile = Image.new("RGBA", (W * sheet_scale, H * sheet_scale), hex_rgba(bg[pose]))
            spr = render_png(rows, pal, sheet_scale)
            tile.alpha_composite(spr)
            sheet.alpha_composite(tile, (pad + c * cell, pad + r * cell))
    sheet.save(os.path.join(ROOT, "Art", "preview_sheet.png"))

    fdir = os.path.join(ROOT, "Art", "Flowers")
    os.makedirs(fdir, exist_ok=True)
    fpal = palette_for("sprout", "mint")
    for name in ("peony", "peony_small", "peony_bloom", "lily", "lily_small", "lily_stem", "bouquet"):
        render_png_rows(DECORATIONS[name], fpal, 8).save(os.path.join(fdir, f"{name}.png"))

    # color variant sheet (idle pose)
    vs = Image.new("RGBA", (len(VARIANTS) * cell + pad, rows_n * cell + pad), (255, 249, 252, 255))
    for r, (sid, *_ ) in enumerate(SPECIES):
        for c, v in enumerate(VARIANTS):
            spr = render_png(frames[f"{sid}_idle"], palette_for(sid, v), sheet_scale)
            vs.alpha_composite(spr, (pad + c * cell, pad + r * cell))
    vs.save(os.path.join(ROOT, "Art", "variants_sheet.png"))


def write_app_icon(frames):
    """1024px icon: Bun waving on a soft pink tile with a heart."""
    scale = 26
    size = 1024
    img = Image.new("RGBA", (size, size), hex_rgba("F7DCE8"))
    # soft inner tile
    inner = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    ip = inner.load()
    for y in range(size):
        for x in range(size):
            # pixel-checker texture, very subtle
            if ((x // 64) + (y // 64)) % 2 == 0:
                ip[x, y] = (255, 255, 255, 28)
    img.alpha_composite(inner)
    spr = render_png(frames["bun_awake"], palette_for("bun", "rose"), scale)
    off = ((size - W * scale) // 2, (size - H * scale) // 2 + 40)
    img.alpha_composite(spr, off)
    heart = DECORATIONS["heart"]
    hp = palette_for("bun", "rose")
    himg = Image.new("RGBA", (len(heart[0]) * 22, len(heart) * 22), (0, 0, 0, 0))
    hpx = himg.load()
    for y, row in enumerate(heart):
        for x, c in enumerate(row):
            if c != ".":
                for j in range(22):
                    for i in range(22):
                        hpx[x * 22 + i, y * 22 + j] = hp[c]
    img.alpha_composite(himg, (120, 110))
    fpal = palette_for("sprout", "mint")
    peony = render_png_rows(DECORATIONS["peony"], fpal, 22)
    lily = render_png_rows(DECORATIONS["lily"], fpal, 20)
    img.alpha_composite(peony, (24, size - peony.height - 20))
    img.alpha_composite(lily, (size - lily.width - 30, size - lily.height - 60))
    icon_dir = os.path.join(ROOT, "PocketBoo", "Resources", "Assets.xcassets", "AppIcon.appiconset")
    os.makedirs(icon_dir, exist_ok=True)
    img.convert("RGB").save(os.path.join(icon_dir, "AppIcon-1024.png"))
    with open(os.path.join(icon_dir, "Contents.json"), "w") as f:
        json.dump({
            "images": [{"filename": "AppIcon-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
            "info": {"author": "xcode", "version": 1},
        }, f, indent=2)


def main():
    frames = {}
    for sid, *_ in SPECIES:
        for pose in POSES:
            rows = compose(sid, pose)
            assert len(rows) == H and all(len(r) == W for r in rows)
            frames[f"{sid}_{pose}"] = rows
    write_swift(frames)
    write_pngs(frames)
    if "--no-icon" not in sys.argv:
        write_app_icon(frames)
    print(f"Generated {len(frames)} frames, {len(DECORATIONS)} decorations.")


if __name__ == "__main__":
    main()
