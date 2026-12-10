"""Render info04_cross_country_map.png — 6화 예고, 20일간의 횡단."""
import os
from PIL import ImageDraw
from render_common import (
    WIDTH, HEIGHT, MARGIN,
    BG_TOP, BG_CARD, IVORY, GOLD, GOLD_DIM, SLATE, LINE_MUTED, MAP_FILL, MAP_EDGE,
    create_canvas, draw_common_footnote, draw_arrow, draw_dashed_polyline, get_font,
)

OUT_DIR = os.path.dirname(os.path.abspath(__file__))


def proj_us(lat: float, lon: float) -> tuple[float, float]:
    """Project contiguous US (lat 24.5..49.5, lon -125.0..-66.5) to x:260..1740, y:345..905."""
    lon_min, lon_max = -125.5, -66.5
    lat_min, lat_max = 24.5, 49.5
    x = 260 + (lon - lon_min) / (lon_max - lon_min) * (1740 - 260)
    y = 905 - (lat - lat_min) / (lat_max - lat_min) * (905 - 345)
    return (x, y)


# Simplified contiguous US mainland outline (no state borders)
US_MAINLAND_LATLON = [
    (48.9, -124.7), # WA NW
    (49.0, -95.1),  # MN NW angle
    (48.0, -89.5),  # Lake Superior
    (46.5, -84.3),  # Sault Ste Marie
    (45.0, -82.4),  # Lake Huron
    (42.3, -83.0),  # Detroit
    (42.9, -78.9),  # Buffalo
    (44.2, -76.3),  # St Lawrence
    (45.0, -71.5),  # VT/NH
    (47.3, -69.0),  # ME north
    (44.8, -67.0),  # ME east
    (43.0, -70.7),  # NH coast
    (41.8, -70.0),  # Cape Cod
    (40.7, -73.9),  # NYC / Long Island
    (38.9, -74.9),  # Cape May
    (36.9, -76.0),  # VA Beach
    (35.2, -75.5),  # Cape Hatteras
    (32.1, -80.8),  # Savannah
    (30.3, -81.4),  # Jacksonville
    (25.2, -80.4),  # Miami/Keys
    (26.5, -82.0),  # SW FL
    (29.9, -84.4),  # FL panhandle
    (30.2, -88.0),  # Mobile
    (29.0, -89.2),  # LA delta
    (29.7, -93.8),  # TX border
    (27.8, -97.1),  # Corpus Christi
    (26.0, -97.2),  # Brownsville
    (29.8, -101.5), # Rio Grande bend
    (31.8, -106.5), # El Paso
    (31.3, -111.0), # AZ border
    (32.5, -117.1), # San Diego
    (34.0, -118.5), # LA
    (34.5, -120.5), # Pt Conception
    (37.8, -122.5), # SF
    (40.4, -124.4), # Cape Mendocino
    (46.2, -124.0), # Columbia River
]


def draw_numbered_node(
    draw: ImageDraw.ImageDraw,
    pt: tuple[float, float],
    num: str,
    label: str,
    label_pos: tuple[float, float],
    align: str = "left",
) -> None:
    r = 22
    draw.ellipse([pt[0] - r, pt[1] - r, pt[0] + r, pt[1] + r], fill=GOLD, outline=IVORY, width=3)
    f_num = get_font(26, 800)
    nb = draw.textbbox((0, 0), num, font=f_num)
    draw.text((pt[0] - (nb[2] - nb[0]) / 2, pt[1] - (nb[3] - nb[1]) / 2 - 4), num, font=f_num, fill=BG_TOP)

    f_lbl = get_font(30, 700)
    lb = draw.textbbox((0, 0), label, font=f_lbl)
    lw = lb[2] - lb[0]
    lh = lb[3] - lb[1]
    lx, ly = label_pos
    if align == "right":
        x1, x2 = lx - lw - 24, lx
    elif align == "center":
        x1, x2 = lx - lw / 2 - 12, lx + lw / 2 + 12
    else:
        x1, x2 = lx, lx + lw + 24
    y1, y2 = ly, ly + lh + 16
    draw.line([pt, ((x1 + x2) / 2, (y1 + y2) / 2)], fill=GOLD_DIM, width=2)
    draw.rectangle([x1, y1, x2, y2], fill=BG_CARD, outline=GOLD_DIM, width=2)
    draw.text((x1 + 12, y1 + 6), label, font=f_lbl, fill=IVORY)
    # Redraw circle on top of leader line
    draw.ellipse([pt[0] - r, pt[1] - r, pt[0] + r, pt[1] + r], fill=GOLD, outline=IVORY, width=3)
    draw.text((pt[0] - (nb[2] - nb[0]) / 2, pt[1] - (nb[3] - nb[1]) / 2 - 4), num, font=f_num, fill=BG_TOP)


def main() -> None:
    img = create_canvas()
    draw = ImageDraw.Draw(img)

    # Header with "20일" >= 160px in Champagne Gold
    f_big20 = get_font(168, 800)
    f_title_rest = get_font(86, 800)
    f_sub = get_font(48, 500)

    t_big = "20일"
    t_rest = "간의 대륙 횡단"
    y_top = MARGIN - 16
    draw.text((MARGIN, y_top), t_big, font=f_big20, fill=GOLD)
    b20 = draw.textbbox((MARGIN, y_top), t_big, font=f_big20)
    # Align rest of title near baseline of 20일
    br = draw.textbbox((0, 0), t_rest, font=f_title_rest)
    rest_y = b20[3] - (br[3] - br[1]) - 6
    draw.text((b20[2] + 12, rest_y), t_rest, font=f_title_rest, fill=GOLD)

    sub_y = b20[3] + 12
    draw.text((MARGIN, sub_y), "6화 예고 — 뉴욕에서 서부를 돌아 다시 뉴욕으로", font=f_sub, fill=IVORY)
    bs = draw.textbbox((MARGIN, sub_y), "6화 예고 — 뉴욕에서 서부를 돌아 다시 뉴욕으로", font=f_sub)
    rule_y = bs[3] + 18
    draw.line([(MARGIN, rule_y), (WIDTH - MARGIN, rule_y)], fill=GOLD_DIM, width=2)

    # US Mainland outline
    us_poly = [proj_us(lat, lon) for lat, lon in US_MAINLAND_LATLON]
    draw.polygon(us_poly, fill=MAP_FILL, outline=MAP_EDGE, width=3)

    # 6 Route stops
    p1 = proj_us(40.71, -74.01)   # 1. 뉴욕
    p2 = proj_us(34.50, -106.00)  # 2. 뉴멕시코 · 토네이도
    p3 = proj_us(33.45, -112.07)  # 3. 피닉스 · 폭염
    p4 = proj_us(36.17, -115.14)  # 4. 라스베이거스 · 1달러 777 타이어
    p5 = proj_us(34.05, -118.25)  # 5. LA
    p6 = proj_us(39.60, -108.50)  # 6. 유타·콜로라도

    # Solid bold gold arrows: 1 -> 2 -> 3 -> 4 -> 5 -> 6
    draw_arrow(draw, p1, p2, color=GOLD, width=6, head_len=24)
    draw_arrow(draw, p2, p3, color=GOLD, width=6, head_len=22)
    draw_arrow(draw, p3, p4, color=GOLD, width=6, head_len=22)
    draw_arrow(draw, p4, p5, color=GOLD, width=6, head_len=22)
    draw_arrow(draw, p5, p6, color=GOLD, width=6, head_len=24)

    # Dashed return leg: 6 -> 1 (slightly arched north across Midwest)
    mid_return = proj_us(41.8, -90.0)
    draw_dashed_polyline(draw, [p6, mid_return, (p1[0] - 18, p1[1] - 12)], color=GOLD, width=5, dash_len=18, gap_len=12, arrow_last=True)

    # Draw numbered circles & 1-line labels
    draw_numbered_node(draw, p1, "1", "뉴욕", (p1[0] + 34, p1[1] - 20), align="left")
    draw_numbered_node(draw, p2, "2", "뉴멕시코 · 토네이도", (p2[0] + 32, p2[1] + 22), align="left")
    draw_numbered_node(draw, p3, "3", "피닉스 · 폭염", (p3[0] + 10, p3[1] + 72), align="center")
    draw_numbered_node(draw, p4, "4", "라스베이거스 · 1달러 777 타이어", (112, 515), align="left")
    draw_numbered_node(draw, p5, "5", "LA", (p5[0] - 32, p5[1] + 22), align="right")
    draw_numbered_node(draw, p6, "6", "유타·콜로라도", (p6[0] - 10, p6[1] - 78), align="center")

    draw_common_footnote(draw)

    out_path = os.path.join(OUT_DIR, "info04_cross_country_map.png")
    img.save(out_path, "PNG")
    print(f"Saved {out_path} ({os.path.getsize(out_path):,} bytes)")


if __name__ == "__main__":
    main()
