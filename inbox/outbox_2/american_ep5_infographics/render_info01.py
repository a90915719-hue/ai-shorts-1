"""Render info01_dollar_gap.png — 1985년, 같은 시간 같은 땀."""
import os
from PIL import ImageDraw
from render_common import (
    WIDTH, HEIGHT, MARGIN,
    IVORY, GOLD, GOLD_DIM, SLATE, LINE_MUTED, BG_CARD,
    create_canvas, draw_header, draw_common_footnote, draw_dashed_line, get_font,
)

OUT_DIR = os.path.dirname(os.path.abspath(__file__))


def main() -> None:
    img = create_canvas()
    draw = ImageDraw.Draw(img)

    rule_y = draw_header(draw, "같은 시간, 같은 땀", "1985년 뉴욕의 하루값")

    # Bar layout area: y from rule_y + 70 to ~820
    bar_x = MARGIN + 8
    us_bar_w = 1040
    kr_bar_w = int(us_bar_w * 0.10)  # 10% length (104px)
    bar_h = 84

    f_label = get_font(44, 700)
    f_big_num = get_font(76, 800)
    f_sub_num = get_font(46, 700)
    f_note = get_font(27, 400)

    # Top bar: US New York
    y1_label = rule_y + 72
    draw.text((bar_x, y1_label), "미국 뉴욕 · 델리·식당·세탁소 헬퍼", font=f_label, fill=IVORY)

    y1_bar = y1_label + 72
    # Subtle track behind US bar
    draw.rectangle([bar_x, y1_bar, bar_x + us_bar_w, y1_bar + bar_h], fill=GOLD, outline=IVORY, width=2)

    # Big number to the right of US bar
    us_val = "주급 $180 ~ $220"
    bbox_us = draw.textbbox((0, 0), us_val, font=f_big_num)
    us_h = bbox_us[3] - bbox_us[1]
    us_x = bar_x + us_bar_w + 36
    us_y = y1_bar + (bar_h - us_h) // 2 - 8
    draw.text((us_x, us_y), us_val, font=f_big_num, fill=GOLD)

    # Divider line between bars
    mid_y = y1_bar + bar_h + 62
    draw.line([(bar_x, mid_y), (WIDTH - MARGIN, mid_y)], fill=LINE_MUTED, width=2)

    # Bottom bar: Korea (<= 10%)
    y2_label = mid_y + 52
    draw.text((bar_x, y2_label), "같은 노동 · 한국", font=f_label, fill=IVORY)

    y2_bar = y2_label + 72
    # Ghost reference outline for 100% width so 10% comparison is unmistakable
    draw.rectangle([bar_x, y2_bar, bar_x + us_bar_w, y2_bar + bar_h], fill=BG_CARD, outline=LINE_MUTED, width=2)
    # Actual 10% bar
    draw.rectangle([bar_x, y2_bar, bar_x + kr_bar_w, y2_bar + bar_h], fill=GOLD_DIM, outline=IVORY, width=2)

    # Dashed line at the end of 10% bar + "1/10 이하"
    dash_x1 = bar_x + kr_bar_w + 14
    dash_x2 = bar_x + kr_bar_w + 150
    dash_cy = y2_bar + bar_h // 2
    draw_dashed_line(draw, (dash_x1, dash_cy), (dash_x2, dash_cy), color=IVORY, width=4, dash_len=12, gap_len=8, arrow=False)
    # Vertical dashed marker at 10% boundary
    draw_dashed_line(draw, (bar_x + kr_bar_w, y2_bar - 14), (bar_x + kr_bar_w, y2_bar + bar_h + 14), color=GOLD, width=3, dash_len=8, gap_len=6, arrow=False)

    kr_val = "1/10 이하"
    bbox_kr = draw.textbbox((0, 0), kr_val, font=f_sub_num)
    kr_h = bbox_kr[3] - bbox_kr[1]
    draw.text((dash_x2 + 20, dash_cy - kr_h // 2 - 4), kr_val, font=f_sub_num, fill=IVORY)

    # Left bottom 2-line footnote inside 96px margin
    fn1 = "미국 주급은 1985년 본인 경험 기록"
    fn2 = "한국 쪽은 당시 체감 배율(10배 이상)로 표현한 것이며 통계 자료가 아닙니다"
    draw.text((MARGIN, HEIGHT - MARGIN - 68), fn1, font=f_note, fill=SLATE)
    draw.text((MARGIN, HEIGHT - MARGIN - 30), fn2, font=f_note, fill=SLATE)

    draw_common_footnote(draw)

    out_path = os.path.join(OUT_DIR, "info01_dollar_gap.png")
    img.save(out_path, "PNG")
    print(f"Saved {out_path} ({os.path.getsize(out_path):,} bytes)")


if __name__ == "__main__":
    main()
