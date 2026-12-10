"""Render info03_east_coast_route.png — 그가 움직인 곳."""
import os
from PIL import ImageDraw
from render_common import (
    WIDTH, HEIGHT, MARGIN,
    BG_TOP, BG_CARD, IVORY, GOLD, GOLD_DIM, SLATE, LINE_MUTED, MAP_FILL, MAP_EDGE,
    create_canvas, draw_header, draw_common_footnote, draw_dashed_line, draw_dashed_polyline, get_font,
)

OUT_DIR = os.path.dirname(os.path.abspath(__file__))


def proj_east(lat: float, lon: float) -> tuple[float, float]:
    """Project Northeast/Mid-Atlantic (lat 35.0..43.0, lon -80.5..-69.5) to x:640..1760, y:305..915."""
    lon_min, lon_max = -80.8, -69.5
    lat_min, lat_max = 34.8, 43.0
    x = 640 + (lon - lon_min) / (lon_max - lon_min) * (1760 - 640)
    y = 915 - (lat - lat_min) / (lat_max - lat_min) * (915 - 305)
    return (x, y)


def proj_ca(lat: float, lon: float) -> tuple[float, float]:
    """Project California (lat 32.3..42.2, lon -124.6..-114.0) into inset box x:130..530, y:360..840."""
    lon_min, lon_max = -124.8, -113.8
    lat_min, lat_max = 32.2, 42.3
    x = 135 + (lon - lon_min) / (lon_max - lon_min) * (525 - 135)
    y = 835 - (lat - lat_min) / (lat_max - lat_min) * (835 - 370)
    return (x, y)


# Simplified real coastline polygon for Northeast + Mid-Atlantic US
EAST_COAST_LATLON = [
    (43.0, -80.8),   # Inland NW corner (NY/PA)
    (43.0, -70.7),   # NH/ME coast
    (42.6, -70.6),   # Cape Ann
    (42.35, -71.05), # Boston
    (41.95, -70.65), # Plymouth
    (42.05, -70.18), # Cape Cod tip
    (41.65, -70.0),  # Cape Cod elbow
    (41.5, -71.3),   # Rhode Island
    (41.25, -72.9),  # New Haven CT
    (40.9, -73.8),   # Bronx/Sound
    (41.1, -72.3),   # Long Island North Fork
    (41.05, -71.85), # Montauk
    (40.6, -73.95),  # Brooklyn / NY Harbor
    (40.48, -74.0),  # Sandy Hook NJ
    (39.35, -74.4),  # Atlantic City NJ
    (38.93, -74.9),  # Cape May NJ
    (39.4, -75.5),   # Delaware Bay inner
    (38.78, -75.08), # Lewes DE
    (37.9, -75.35),  # Chincoteague VA
    (37.1, -75.95),  # Cape Charles VA
    (37.6, -76.4),   # Chesapeake Bay inner
    (36.92, -76.0),  # Virginia Beach
    (35.8, -75.55),  # Outer Banks NC
    (35.22, -75.52), # Cape Hatteras
    (34.8, -76.4),   # NC south
    (34.8, -80.8),   # Inland SW corner
]

# Simplified real California polygon
CA_LATLON = [
    (42.0, -124.2),  # OR border coast
    (41.8, -120.0),  # NE corner
    (39.0, -120.0),  # Lake Tahoe
    (35.0, -114.6),  # Colorado River bend
    (32.7, -114.6),  # SE corner
    (32.55, -117.12),# San Diego
    (33.75, -118.2), # LA / Long Beach
    (34.45, -120.45),# Point Conception
    (36.8, -121.8),  # Monterey Bay
    (37.8, -122.5),  # San Francisco
    (39.0, -123.7),  # Mendocino
    (40.4, -124.4),  # Cape Mendocino
]


def draw_node_label(
    draw: ImageDraw.ImageDraw,
    node_xy: tuple[float, float],
    box_xy: tuple[float, float],
    line1: str,
    line2: str,
    align: str = "left",
) -> None:
    f_l1 = get_font(28, 800)
    f_l2 = get_font(26, 500)
    b1 = draw.textbbox((0, 0), line1, font=f_l1)
    b2 = draw.textbbox((0, 0), line2, font=f_l2)
    w = max(b1[2] - b1[0], b2[2] - b2[0]) + 28
    h = (b1[3] - b1[1]) + (b2[3] - b2[1]) + 28

    bx, by = box_xy
    if align == "right":
        x1, x2 = bx - w, bx
    elif align == "center":
        x1, x2 = bx - w / 2, bx + w / 2
    else:
        x1, x2 = bx, bx + w
    y1, y2 = by, by + h

    # Leader line from node to nearest box edge
    cx_box = (x1 + x2) / 2
    cy_box = (y1 + y2) / 2
    draw.line([node_xy, (cx_box, cy_box)], fill=GOLD_DIM, width=2)

    draw.rectangle([x1, y1, x2, y2], fill=BG_CARD, outline=GOLD_DIM, width=2)
    draw.text((x1 + 14, y1 + 8), line1, font=f_l1, fill=GOLD)
    draw.text((x1 + 14, y1 + 14 + (b1[3] - b1[1])), line2, font=f_l2, fill=IVORY)


def main() -> None:
    img = create_canvas()
    draw = ImageDraw.Draw(img)

    rule_y = draw_header(draw, "그가 움직인 곳", "뉴욕 · 뉴저지 · 버지니아 · LA")

    # 1. East Coast Map background panel
    draw.rectangle([620, rule_y + 24, WIDTH - MARGIN, HEIGHT - MARGIN - 54], fill=BG_CARD, outline=LINE_MUTED, width=2)
    east_poly = [proj_east(lat, lon) for lat, lon in EAST_COAST_LATLON]
    draw.polygon(east_poly, fill=MAP_FILL, outline=MAP_EDGE, width=3)

    # 2. LA California Inset panel
    inset_rect = [MARGIN, rule_y + 24, 580, HEIGHT - MARGIN - 54]
    draw.rectangle(inset_rect, fill=BG_CARD, outline=GOLD_DIM, width=2)
    f_inset = get_font(26, 700)
    draw.text((MARGIN + 20, rule_y + 40), "CALIFORNIA (INSET)", font=f_inset, fill=SLATE)
    ca_poly = [proj_ca(lat, lon) for lat, lon in CA_LATLON]
    draw.polygon(ca_poly, fill=MAP_FILL, outline=MAP_EDGE, width=3)

    # 3. 6 Nodes (geo-positioned)
    p_la = proj_ca(34.05, -118.25)
    p_flushing = proj_east(40.76, -73.83)
    p_elmhurst = proj_east(40.73, -73.88)
    p_longisland = proj_east(40.79, -73.13)
    p_nj = proj_east(40.55, -74.55)
    p_va = proj_east(37.54, -77.44)

    # Spread NYC-area visual dots slightly while keeping true relative positions so route is clear
    p_flushing_vis = (p_flushing[0] + 8, p_flushing[1] - 10)
    p_elmhurst_vis = (p_elmhurst[0] - 6, p_elmhurst[1] + 10)
    p_longisland_vis = (p_longisland[0] + 16, p_longisland[1] + 4)
    p_nj_vis = (p_nj[0] - 18, p_nj[1] + 16)

    # 4. Dashed route with arrows: LA -> Flushing -> Elmhurst -> Long Island -> NJ -> VA
    draw_dashed_polyline(draw, [p_la, (580, 440), p_flushing_vis], color=GOLD, width=4, arrow_last=True)
    draw_dashed_line(draw, p_flushing_vis, p_elmhurst_vis, color=GOLD, width=3, dash_len=8, gap_len=5, arrow=True, head_len=14)
    draw_dashed_line(draw, p_elmhurst_vis, p_longisland_vis, color=GOLD, width=4, dash_len=12, gap_len=8, arrow=True, head_len=16)
    draw_dashed_line(draw, p_longisland_vis, p_nj_vis, color=GOLD, width=4, dash_len=12, gap_len=8, arrow=True, head_len=16)
    draw_dashed_line(draw, p_nj_vis, p_va, color=GOLD, width=4, dash_len=16, gap_len=10, arrow=True, head_len=20)

    # 5. Labels (max 2 lines per node, Korean + English)
    draw_node_label(draw, p_la, (MARGIN + 22, 775), "LA · LOS ANGELES", "사회보장번호 $1,000~2,000", align="left")
    draw_node_label(draw, p_flushing_vis, (650, 325), "플러싱 FLUSHING", "1호점 · EL MUNDO TRABAJO", align="left")
    draw_node_label(draw, p_elmhurst_vis, (650, 455), "엘름허스트 ELMHURST", "2호점 · 아버지가 맡음", align="left")
    draw_node_label(draw, p_longisland_vis, (1435, 505), "롱아일랜드 LONG ISLAND", "5달러 골프장 · 성당", align="left")
    draw_node_label(draw, p_nj_vis, (650, 585), "뉴저지 NEW JERSEY", "중매", align="left")
    draw_node_label(draw, p_va, (1180, 725), "버지니아 VIRGINIA", "운전면허", align="left")

    # Draw node circles on top of lines
    for pt in [p_la, p_flushing_vis, p_elmhurst_vis, p_longisland_vis, p_nj_vis, p_va]:
        draw.ellipse([pt[0] - 10, pt[1] - 10, pt[0] + 10, pt[1] + 10], fill=GOLD, outline=IVORY, width=3)

    draw_common_footnote(draw)

    out_path = os.path.join(OUT_DIR, "info03_east_coast_route.png")
    img.save(out_path, "PNG")
    print(f"Saved {out_path} ({os.path.getsize(out_path):,} bytes)")


if __name__ == "__main__":
    main()
