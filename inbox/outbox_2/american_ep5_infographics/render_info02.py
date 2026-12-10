"""Render info02_status_3steps.png — 신분 정착 3단계."""
import os
from PIL import ImageDraw
from render_common import (
    WIDTH, HEIGHT, MARGIN,
    BG_TOP, BG_CARD, IVORY, GOLD, GOLD_DIM, SLATE,
    create_canvas, draw_header, draw_common_footnote, draw_arrow, get_font,
)

OUT_DIR = os.path.dirname(os.path.abspath(__file__))


def draw_centered_lines(
    draw: ImageDraw.ImageDraw,
    cx: float,
    y: float,
    lines: list[str],
    font,
    fill: tuple[int, int, int],
    line_gap: int = 12,
) -> float:
    cur_y = y
    for line in lines:
        bbox = draw.textbbox((0, 0), line, font=font)
        tw = bbox[2] - bbox[0]
        th = bbox[3] - bbox[1]
        draw.text((cx - tw / 2, cur_y), line, font=font, fill=fill)
        cur_y += th + line_gap
    return cur_y


def main() -> None:
    img = create_canvas()
    draw = ImageDraw.Draw(img)

    rule_y = draw_header(draw, "신분을 얻는 세 단계", "1985년, 그는 이렇게 신분을 만들었습니다")

    steps = [
        {
            "circle": "1",
            "title": ["① 사회보장번호 (SSN)"],
            "detail": ["LA · $1,000~$2,000"],
            "desc": ["일할 수 있는 번호"],
        },
        {
            "circle": "2",
            "title": ["② 운전면허증"],
            "detail": ["버지니아 · $1,000~$1,500"],
            "desc": ["그때 버지니아는", "필기시험이 없었습니다"],
        },
        {
            "circle": "3",
            "title": ["③ 영주권"],
            "detail": ["뉴저지 중매 · 시민권자와 결혼"],
            "desc": ["신분이 신분을 만든다"],
        },
    ]

    # 3 cards across: total width = 1920 - 2*96 = 1728
    # 2 gaps for bold arrows = 84px each -> card_w = (1728 - 2*84) / 3 = 520px
    card_w = 520
    gap = 84
    card_top = rule_y + 92
    card_bot = HEIGHT - MARGIN - 115
    circle_r = 46

    f_circle = get_font(54, 800)
    f_step_title = get_font(42, 800)
    f_step_detail = get_font(38, 700)
    f_step_desc = get_font(38, 500)
    f_disclaimer = get_font(28, 400)

    for idx, st in enumerate(steps):
        x1 = MARGIN + idx * (card_w + gap)
        x2 = x1 + card_w
        cx = (x1 + x2) / 2

        # Card box
        draw.rectangle([x1, card_top, x2, card_bot], fill=BG_CARD, outline=GOLD_DIM, width=3)

        # Gold circle on top border
        cy_circle = card_top
        draw.ellipse(
            [cx - circle_r, cy_circle - circle_r, cx + circle_r, cy_circle + circle_r],
            fill=GOLD,
            outline=IVORY,
            width=2,
        )
        cb = draw.textbbox((0, 0), st["circle"], font=f_circle)
        cw = cb[2] - cb[0]
        ch = cb[3] - cb[1]
        draw.text((cx - cw / 2, cy_circle - ch / 2 - 8), st["circle"], font=f_circle, fill=BG_TOP)

        # 3-line content inside card
        y_cur = card_top + 86
        y_cur = draw_centered_lines(draw, cx, y_cur, st["title"], f_step_title, IVORY, line_gap=10)
        y_cur += 26
        draw.line([(x1 + 44, y_cur), (x2 - 44, y_cur)], fill=GOLD_DIM, width=2)
        y_cur += 32
        y_cur = draw_centered_lines(draw, cx, y_cur, st["detail"], f_step_detail, GOLD, line_gap=10)
        y_cur += 34
        draw_centered_lines(draw, cx, y_cur, st["desc"], f_step_desc, IVORY, line_gap=12)

        # Bold arrow between cards
        if idx < 2:
            ay = (card_top + card_bot) / 2
            ax1 = x2 + 12
            ax2 = x2 + gap - 12
            draw_arrow(draw, (ax1, ay), (ax2, ay), color=GOLD, width=8, head_len=26)

    # Mandatory 2-line disclaimer (28px, gray, bottom-left inside 96px margin)
    d1 = "1980년대 개인 실화 기록이며 특정 행위를 권장하는 내용이 아닙니다"
    d2 = "현재 위장 결혼은 위법이며 중대한 처벌 대상입니다"
    draw.text((MARGIN, HEIGHT - MARGIN - 70), d1, font=f_disclaimer, fill=SLATE)
    draw.text((MARGIN, HEIGHT - MARGIN - 32), d2, font=f_disclaimer, fill=SLATE)

    draw_common_footnote(draw)

    out_path = os.path.join(OUT_DIR, "info02_status_3steps.png")
    img.save(out_path, "PNG")
    print(f"Saved {out_path} ({os.path.getsize(out_path):,} bytes)")


if __name__ == "__main__":
    main()
