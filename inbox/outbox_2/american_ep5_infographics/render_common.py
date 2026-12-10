"""Common documentary infographic rendering helpers for American Dream EP5."""
import math
import os
from PIL import Image, ImageDraw, ImageFont

WIDTH = 1920
HEIGHT = 1080
MARGIN = 96

BG_TOP = (8, 20, 32)       # #081420
BG_BOT = (18, 42, 64)      # #122A40
BG_CARD = (13, 30, 48)     # #0D1E30
IVORY = (242, 239, 230)    # #F2EFE6
GOLD = (200, 169, 106)     # #C8A96A
GOLD_DIM = (122, 106, 72)  # #7A6A48
SLATE = (158, 170, 182)    # #9EAAB6
LINE_MUTED = (52, 76, 98)  # #344C62
MAP_FILL = (18, 44, 68)    # #122C44
MAP_EDGE = (110, 136, 160) # #6E88A0

FONT_PATH = r"C:\Windows\Fonts\NotoSansKR-VF.ttf"
FOOTNOTE_COMMON = "「아메리칸 드림: 70년의 기록」 5화 · 1980년대 개인 실화 기록"


def get_font(size: int, weight: int = 700) -> ImageFont.FreeTypeFont:
    font = ImageFont.truetype(FONT_PATH, size)
    font.set_variation_by_axes([weight])
    return font


def create_canvas() -> Image.Image:
    """Create 1920x1080 vertical gradient background (#081420 -> #122A40)."""
    img = Image.new("RGB", (WIDTH, HEIGHT), BG_TOP)
    draw = ImageDraw.Draw(img)
    for y in range(HEIGHT):
        t = y / (HEIGHT - 1)
        r = int(BG_TOP[0] + (BG_BOT[0] - BG_TOP[0]) * t)
        g = int(BG_TOP[1] + (BG_BOT[1] - BG_TOP[1]) * t)
        b = int(BG_TOP[2] + (BG_BOT[2] - BG_TOP[2]) * t)
        draw.line([(0, y), (WIDTH, y)], fill=(r, g, b))
    # Subtle 1980s documentary outer frame inside 64px (well outside 96px text safe zone)
    draw.rectangle([48, 48, WIDTH - 48, HEIGHT - 48], outline=LINE_MUTED, width=2)
    return img


def draw_header(draw: ImageDraw.ImageDraw, title: str, subtitle: str, y_top: int = MARGIN) -> int:
    """Draw standard documentary header and return y below subtitle."""
    f_title = get_font(92, 800)
    f_sub = get_font(52, 500)
    draw.text((MARGIN, y_top), title, font=f_title, fill=GOLD)
    bbox_t = draw.textbbox((MARGIN, y_top), title, font=f_title)
    sub_y = bbox_t[3] + 18
    draw.text((MARGIN, sub_y), subtitle, font=f_sub, fill=IVORY)
    bbox_s = draw.textbbox((MARGIN, sub_y), subtitle, font=f_sub)
    rule_y = bbox_s[3] + 26
    draw.line([(MARGIN, rule_y), (WIDTH - MARGIN, rule_y)], fill=GOLD_DIM, width=2)
    return rule_y


def draw_common_footnote(draw: ImageDraw.ImageDraw) -> None:
    """Draw common footnote at bottom-right inside 96px safe margin."""
    f_note = get_font(26, 400)
    bbox = draw.textbbox((0, 0), FOOTNOTE_COMMON, font=f_note)
    tw = bbox[2] - bbox[0]
    th = bbox[3] - bbox[1]
    x = WIDTH - MARGIN - tw
    y = HEIGHT - MARGIN - th
    draw.text((x, y), FOOTNOTE_COMMON, font=f_note, fill=SLATE)


def draw_arrow(
    draw: ImageDraw.ImageDraw,
    p1: tuple[float, float],
    p2: tuple[float, float],
    color: tuple[int, int, int] = GOLD,
    width: int = 6,
    head_len: float = 24,
    head_angle_deg: float = 28,
) -> None:
    """Draw a bold solid line with an arrowhead at p2."""
    dx = p2[0] - p1[0]
    dy = p2[1] - p1[1]
    length = math.hypot(dx, dy)
    if length < 1:
        return
    ux, uy = dx / length, dy / length
    # Stop shaft slightly before tip so arrowhead is sharp
    shaft_end = (p2[0] - ux * (head_len * 0.65), p2[1] - uy * (head_len * 0.65))
    draw.line([p1, shaft_end], fill=color, width=width)
    ang = math.atan2(dy, dx)
    ha = math.radians(head_angle_deg)
    left = (p2[0] - head_len * math.cos(ang - ha), p2[1] - head_len * math.sin(ang - ha))
    right = (p2[0] - head_len * math.cos(ang + ha), p2[1] - head_len * math.sin(ang + ha))
    draw.polygon([p2, left, right], fill=color)


def draw_dashed_line(
    draw: ImageDraw.ImageDraw,
    p1: tuple[float, float],
    p2: tuple[float, float],
    color: tuple[int, int, int] = GOLD,
    width: int = 4,
    dash_len: float = 18,
    gap_len: float = 12,
    arrow: bool = False,
    head_len: float = 20,
) -> None:
    """Draw a dashed line from p1 to p2, optionally with an arrowhead at p2."""
    dx = p2[0] - p1[0]
    dy = p2[1] - p1[1]
    length = math.hypot(dx, dy)
    if length < 1:
        return
    ux, uy = dx / length, dy / length
    stop_dist = length - (head_len * 0.65 if arrow else 0)
    dist = 0.0
    while dist < stop_dist:
        seg_end = min(dist + dash_len, stop_dist)
        sx = p1[0] + ux * dist
        sy = p1[1] + uy * dist
        ex = p1[0] + ux * seg_end
        ey = p1[1] + uy * seg_end
        draw.line([(sx, sy), (ex, ey)], fill=color, width=width)
        dist += dash_len + gap_len
    if arrow:
        ang = math.atan2(dy, dx)
        ha = math.radians(28)
        left = (p2[0] - head_len * math.cos(ang - ha), p2[1] - head_len * math.sin(ang - ha))
        right = (p2[0] - head_len * math.cos(ang + ha), p2[1] - head_len * math.sin(ang + ha))
        draw.polygon([p2, left, right], fill=color)


def draw_dashed_polyline(
    draw: ImageDraw.ImageDraw,
    pts: list[tuple[float, float]],
    color: tuple[int, int, int] = GOLD,
    width: int = 4,
    dash_len: float = 16,
    gap_len: float = 10,
    arrow_last: bool = True,
) -> None:
    """Draw a dashed polyline through pts, with arrowhead on final segment if arrow_last."""
    for i in range(len(pts) - 1):
        is_last = i == len(pts) - 2
        draw_dashed_line(
            draw,
            pts[i],
            pts[i + 1],
            color=color,
            width=width,
            dash_len=dash_len,
            gap_len=gap_len,
            arrow=(arrow_last and is_last),
        )
