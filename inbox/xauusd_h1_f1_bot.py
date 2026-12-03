#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
XAUUSD 1시간봉 F1 '다빈도 돌파 추세추종' — 데모 전용 자동매매 봇 · 김비서 · 2026-11-30
===============================================================================
백테스트 `work/xauusd-h1-frequent-report.md` §5-2 의 **F1 완전 명세**를 그대로 옮긴 참조 구현입니다.
계산식은 `work/xauusd-bt/engine3.py`(보수 체결 엔진 v3) · `final_report.py` 의 F1 과 100% 같습니다
(신호 불일치 0건 검증 — 아래 '검증' 참고).

  · 1시간봉(H1) · 볼린저(30, 2.0) — 종가가 상단을 **위로 통과해 마감** → 다음 봉 시가 매수
                                  종가가 하단을 **아래로 통과해 마감** → 다음 봉 시가 매도
  · 필터: ADX(14) < 30 일 때만 진입 (30 이상이면 건너뜀 = 이미 과열된 추세 끝을 사지 않음)
  · 물타기 없음 · 단발 0.01랏 고정 · 동시 1포지션
  · 손절: 진입 시 고정 ATR(14) × 2.0
  · 트레일링: +1.0 ATR 이익 도달 시 활성 → 직전 봉까지의 고점에서 1.5 ATR 되돌림 청산,
              단 최소 +0.5 ATR 은 잠금
  · 시간청산: 240봉(1시간봉 10일) 경과 시 종가 청산

  ※ 4시간봉 봇(`xauusd_demo_bot.py`)과 **완전히 별개**입니다.
    매직넘버·로그·상태 파일이 모두 달라서 **같은 PC에서 동시에 돌려도 서로 섞이지 않습니다.**
      · 4시간봉 봇 : magic 510001 / 510002 · xauusd_1ho_* · xauusd_2ho_*
      · 이 봇(F1) : magic 520001 / 520002 · xauusd_h1_f1_1ho_* · xauusd_h1_f1_2ho_*

⚠️ 이 파일은 **모의(데모) 계좌 전용**입니다.
   실행 즉시 계좌 종류를 확인하고, 데모가 아니면 스스로 종료합니다(require_demo).
   비밀번호는 코드·깃에 절대 쓰지 마세요. 이미 로그인된 MT5 터미널을 그대로 쓰거나
   환경변수 MT5_LOGIN / MT5_PASSWORD / MT5_SERVER 로만 넘깁니다.

준비물(호기 PC, 윈도우):
    pip install MetaTrader5 numpy
    (MT5 터미널이 설치돼 있고, EC 선물사 데모 계좌로 로그인돼 있어야 합니다)

쓰는 법:
    python xauusd_h1_f1_bot.py --preset 1호기 --diagnose      # ① 접속·심볼·계약크기·스프레드 점검(주문 없음)
    python xauusd_h1_f1_bot.py --preset 1호기 --dry-run       # ② 신호·주문 판단만 출력(주문 없음)
    python xauusd_h1_f1_bot.py --preset 1호기                 # ③ 실제 데모 주문(모의계좌에서만)
    python xauusd_h1_f1_bot.py --check-csv work/xauusd-bt/data/gc_1h.csv --replay
                                                              # ④ MT5 없이 1시간봉 CSV 로 신호·거래 재현
    python xauusd_h1_f1_bot.py --preset 1호기 --summary       # ⑤ 쌓인 사이클 로그 요약(보고용 표)

로그: ./{LOG}_orders.csv  (주문·건너뜀 기록)
      ./{LOG}_cycles.csv  (한 줄 = 한 거래 = 100회 검증표)
      ./{LOG}_state.json  (진행 중 포지션 상태 — 봇을 껐다 켜도 이어집니다. **지우지 마세요**)
"""

from __future__ import annotations

import argparse
import csv
import json
import math
import os
import sys
import time
from datetime import datetime, timedelta, timezone

import numpy as np

try:
    import MetaTrader5 as mt5
except Exception:                                    # MT5 없는 PC(CSV 검증 모드)에서도 import 가능
    mt5 = None


OZ_PER_LOT = 100.0


# ══════════════════════════════════════════════════════════════
# 1. 설정 — 계좌별 차이는 PRESETS 에만 있습니다
# ══════════════════════════════════════════════════════════════
PRESETS = {
    # 1호기: $5,000 데모(또는 별도 데모 계좌). 0.01랏 고정이라 계좌가 커도 위험은 2.0 ATR = 약 $40/거래.
    "1호기": dict(MAGIC=520001, START_BALANCE=5000.0, LOG="xauusd_h1_f1_1ho"),
    # 2호기: $1,000 데모. 같은 로직·같은 랏. 2.0 ATR 손절 ≈ 계좌의 4% 수준.
    "2호기": dict(MAGIC=520002, START_BALANCE=1000.0, LOG="xauusd_h1_f1_2ho"),
}

CFG = dict(
    PRESET="1호기",
    SYMBOL="XAUUSD",            # EC 선물사 MT5 심볼명 확인: XAUUSD / XAUUSD.m / GOLD 등
    TIMEFRAME="H1",
    BB_PERIOD=30, BB_K=2.0,     # 볼린저(30, 2.0) — 표준편차 모집단(ddof=0)
    ATR_PERIOD=14,
    ADX_PERIOD=14,
    ADX_MAX=30.0,               # ADX < 30 일 때만 진입
    ATR_SL=2.0,                 # 손절 = 진입 시 ATR × 2.0 (이후 불변)
    TRAIL_TRIGGER=1.0,          # +1.0 ATR 이익에서 트레일링 활성
    TRAIL_ATR=1.5,              # 고점에서 1.5 ATR 되돌림에 청산
    TRAIL_LOCK=0.5,             # 최소 +0.5 ATR 잠금
    MAX_HOLD_BARS=240,          # 1시간봉 240봉 = 10일
    LOT=0.01,                   # 단발 0.01랏(계약 100oz/랏 → 1oz)
    MAX_SPREAD_USD=0.40,        # 이보다 벌어지면 신규 진입 안 함 (백테스트 비용 가정 $0.40/oz 보호)
    ENTRY_MAX_LAG_MIN=10,       # 봉 마감 후 이 시간(분) 안에만 진입 (재시작으로 봉 중간에 들어가는 것 방지)
    POLL_SEC=5.0,               # 감시 주기(초)
    BARS_NEEDED=500,            # 지표 계산용 봉 수
)

TF_MAP = {"H1": None, "M30": None, "H4": None}   # mt5 상수는 연결 후 채웁니다


# ══════════════════════════════════════════════════════════════
# 2. 지표 — engine3.py 와 같은 계산식
#    (볼린저 표준편차 ddof=0 / ATR·ADX 는 pandas ewm(alpha=1/n, adjust=False) = Wilder)
# ══════════════════════════════════════════════════════════════
def _wilder(x: np.ndarray, n: int) -> np.ndarray:
    """pandas ewm(alpha=1/n, adjust=False).mean() 과 같은 값.
    선두 NaN 은 건너뛰고 첫 유효값에서 시작합니다(엔진과 동일)."""
    alpha = 1.0 / n
    out = np.full(len(x), np.nan, dtype=float)
    prev = math.nan
    for i, v in enumerate(x):
        if not np.isfinite(v):
            continue
        prev = v if not np.isfinite(prev) else (1.0 - alpha) * prev + alpha * v
        out[i] = prev
    return out


def bollinger(close: np.ndarray, n: int, k: float):
    """(mid, upper, lower). 표준편차는 모집단(ddof=0) — 엔진의 rolling(n).std(ddof=0) 과 동일."""
    m = len(close)
    mid = np.full(m, np.nan)
    up = np.full(m, np.nan)
    lo = np.full(m, np.nan)
    for i in range(n - 1, m):
        w = close[i - n + 1: i + 1]
        if not np.isfinite(w).all():
            continue
        mu = float(np.mean(w))
        sd = float(np.std(w, ddof=0))
        mid[i], up[i], lo[i] = mu, mu + k * sd, mu - k * sd
    return mid, up, lo


def true_range(high: np.ndarray, low: np.ndarray, close: np.ndarray) -> np.ndarray:
    prev = np.concatenate([[np.nan], close[:-1]])
    return np.nanmax(np.vstack([high - low, np.abs(high - prev), np.abs(low - prev)]), axis=0)


def atr(high: np.ndarray, low: np.ndarray, close: np.ndarray, n: int = 14) -> np.ndarray:
    return _wilder(true_range(high, low, close), n)


def _safe_div(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    out = np.full(len(a), np.nan)
    ok = np.isfinite(a) & np.isfinite(b) & (b != 0)
    out[ok] = a[ok] / b[ok]
    return out


def adx(high: np.ndarray, low: np.ndarray, close: np.ndarray, n: int = 14):
    """(ADX, +DI, -DI). 엔진 adx() 와 같은 식 — 방향이동은 Wilder 평활."""
    up = np.concatenate([[np.nan], np.diff(high)])
    dn = -np.concatenate([[np.nan], np.diff(low)])
    plus = np.where((up > dn) & (up > 0), up, 0.0)
    minus = np.where((dn > up) & (dn > 0), dn, 0.0)
    tr = true_range(high, low, close)
    atr_ = _wilder(tr, n)
    pdi = 100.0 * _safe_div(_wilder(plus, n), atr_)
    mdi = 100.0 * _safe_div(_wilder(minus, n), atr_)
    dx = 100.0 * _safe_div(np.abs(pdi - mdi), np.where(np.isfinite(pdi + mdi), pdi + mdi, np.nan))
    dx = np.where(np.isfinite(dx), dx, 0.0)          # 엔진 dx.fillna(0)
    return _wilder(dx, n), pdi, mdi


def compute_indicators(high, low, close, cfg=CFG):
    mid, up, lo = bollinger(close, cfg["BB_PERIOD"], cfg["BB_K"])
    a, _, _ = adx(high, low, close, cfg["ADX_PERIOD"])
    return dict(mid=mid, up=up, lo=lo,
                atr=atr(high, low, close, cfg["ATR_PERIOD"]),
                adx=a)


def signal_at(ind, close, i: int, cfg=CFG) -> int:
    """i번 봉(=마감된 봉) 종가 기준 신호. +1 매수 / -1 매도 / 0 없음.

    엔진 family='break' + ADX 상한 필터 그대로:
      매수: c[i-1] <= 상단[i-1] 이고 c[i] > 상단[i]   (전 봉은 밴드 안/아래 → 이번 봉이 위로 통과 마감)
      매도: c[i-1] >= 하단[i-1] 이고 c[i] < 하단[i]
      진입은 다음 봉 시가(봇에서는 그 봉이 시작될 때 시장가).
    필터: ADX(14)[i] < 30 이 아니면 버립니다(ADX NaN 도 버림 — 엔진과 동일).
    """
    if i < 2:
        return 0
    up, lo = ind["up"], ind["lo"]
    if not (np.isfinite(up[i - 1]) and np.isfinite(up[i]) and np.isfinite(lo[i - 1]) and np.isfinite(lo[i])):
        return 0
    s = 0
    if close[i - 1] <= up[i - 1] and close[i] > up[i]:
        s = 1
    elif close[i - 1] >= lo[i - 1] and close[i] < lo[i]:
        s = -1
    if s == 0:
        return 0
    a = ind["adx"][i]
    if not np.isfinite(a) or a >= cfg["ADX_MAX"]:
        return 0
    return s


def signals_all(high, low, close, cfg=CFG) -> np.ndarray:
    ind = compute_indicators(high, low, close, cfg)
    return np.array([signal_at(ind, close, i, cfg) for i in range(len(close))], dtype=int)


# ══════════════════════════════════════════════════════════════
# 3. 봉 재생 시뮬레이터 — MT5 없이 백테스트와 같은 결과가 나오는지 확인용
#    (라이브 봇과 같은 상태 기계. 청산 우선순위·갭·트레일 규칙은 engine3.bt 와 동일)
# ══════════════════════════════════════════════════════════════
def _to_date(x):
    """CSV 시각 문자열 → date. 실패하면 None."""
    if isinstance(x, datetime):
        return x.date()
    try:
        return datetime.fromisoformat(str(x).replace("Z", "+00:00")).date()
    except Exception:
        try:
            return datetime.strptime(str(x)[:10], "%Y-%m-%d").date()
        except Exception:
            return None


def simulate(open_, high, low, close, ind, cfg=CFG, cost_per_oz=0.40, swap=True, times=None):
    """봉 배열 위에서 라이브 봇과 같은 순서로 진입·청산을 재생합니다.
    times 를 주면 스왑(보유일수)을 달력 날짜로 계산합니다(엔진과 동일).
    반환: (거래 리스트, 신호 배열, 미청산 포지션 or None).
    net 은 비용·스왑 반영 순손익(달러)."""
    o = np.asarray(open_, float)
    h = np.asarray(high, float)
    l = np.asarray(low, float)
    c = np.asarray(close, float)
    n = len(c)
    sig = np.array([signal_at(ind, c, i, cfg) for i in range(n)], dtype=int)
    A = ind["atr"]
    oz = cfg["LOT"] * OZ_PER_LOT

    trades = []
    pending = 0
    pending_atr = 0.0
    pos = None
    day_mark = None
    swap_acc = 0.0

    for i in range(n):
        # ---- 진입: 전 봉 신호 → 이 봉 시가
        if pending != 0 and pos is None:
            pos = dict(dir=pending, entry=float(o[i]), atr=float(pending_atr), entry_bar=i,
                       peak=float(o[i]), trail_on=False, trail_lvl=None, swap=0.0)
            pending = 0
            day_mark = None

        if pos is not None:
            d = pos["dir"]
            a = pos["atr"]
            avg = pos["entry"]
            # 스왑(엔진과 같은 식: 보유일수 × 명목 × 연이율)
            if swap:
                cur_day = _to_date(times[i]) if times is not None else None
                if cur_day is None:                     # 시각이 없으면 봉 수로 근사(24봉 = 1일)
                    cur_day = i // 24
                    if day_mark is None:
                        day_mark = cur_day
                    elif cur_day != day_mark:
                        nights = cur_day - day_mark
                        notional = oz * c[i - 1]
                        pos["swap"] += notional * (0.065 if d > 0 else 0.015) / 365 * nights
                        day_mark = cur_day
                elif day_mark is None:
                    day_mark = cur_day
                elif cur_day != day_mark:
                    nights = (cur_day - day_mark).days
                    notional = oz * c[i - 1]
                    pos["swap"] += notional * (0.065 if d > 0 else 0.015) / 365 * nights
                    day_mark = cur_day

            exit_p = None
            reason = None

            # (1) 손절 — 최우선. 시가가 손절선을 갭으로 넘으면 시가 체결
            slp = avg - d * cfg["ATR_SL"] * a
            if d > 0 and l[i] <= slp:
                exit_p, reason = (min(o[i], slp) if o[i] < slp else slp), "SL"
            elif d < 0 and h[i] >= slp:
                exit_p, reason = (max(o[i], slp) if o[i] > slp else slp), "SL"

            # (2) 트레일링 — 직전 봉까지의 고점으로 만든 레벨만 사용(같은 봉 고점 반영은 불인정)
            if exit_p is None:
                if not pos["trail_on"]:
                    fav = h[i - 1] if d > 0 else l[i - 1]
                    if d * (fav - avg) >= cfg["TRAIL_TRIGGER"] * a:
                        pos["trail_on"] = True
                        pos["peak"] = float(fav)
                if pos["trail_on"]:
                    if d > 0:
                        lvl = max(pos["peak"] - cfg["TRAIL_ATR"] * a, avg + cfg["TRAIL_LOCK"] * a)
                        if o[i] < lvl:
                            exit_p, reason = float(o[i]), "TRAIL_GAP"
                        elif l[i] <= lvl:
                            exit_p, reason = lvl, "TRAIL"
                    else:
                        lvl = min(pos["peak"] + cfg["TRAIL_ATR"] * a, avg - cfg["TRAIL_LOCK"] * a)
                        if o[i] > lvl:
                            exit_p, reason = float(o[i]), "TRAIL_GAP"
                        elif h[i] >= lvl:
                            exit_p, reason = lvl, "TRAIL"
                    pos["trail_lvl"] = (max(pos["peak"] - cfg["TRAIL_ATR"] * a, avg + cfg["TRAIL_LOCK"] * a)
                                        if d > 0 else
                                        min(pos["peak"] + cfg["TRAIL_ATR"] * a, avg - cfg["TRAIL_LOCK"] * a))

            # (3) 시간 청산
            if exit_p is None and i - pos["entry_bar"] >= cfg["MAX_HOLD_BARS"]:
                exit_p, reason = float(c[i]), "TIME"

            if exit_p is not None:
                gross = d * (exit_p - avg) * oz
                fee = cost_per_oz * oz
                trades.append(dict(dir=d, entry=avg, exit=float(exit_p), entry_bar=pos["entry_bar"],
                                   exit_bar=i, bars=i - pos["entry_bar"], why=reason,
                                   atr=a, gross=gross, swap=pos["swap"], cost=fee,
                                   net=gross - fee - pos["swap"],
                                   trail_lvl=pos["trail_lvl"]))
                pos = None
            else:
                # 이 봉의 고점/저점을 다음 봉 트레일 기준에 반영(청산 판정 뒤에)
                pos["peak"] = max(pos["peak"], float(h[i])) if d > 0 else min(pos["peak"], float(l[i]))

        # ---- 신호 대기(청산난 봉에서도 신호가 있으면 다음 봉 진입 가능 — 엔진과 동일)
        if pos is None and sig[i] != 0 and np.isfinite(A[i]) and A[i] > 0:
            pending = int(sig[i])
            pending_atr = float(A[i])

    open_pos = None
    if pos is not None:                      # 마지막 봉까지 청산되지 않고 남은 포지션
        d = pos["dir"]
        open_pos = dict(dir=d, entry=pos["entry"], entry_bar=pos["entry_bar"],
                        bars=(n - 1) - pos["entry_bar"], mark=float(c[-1]),
                        float_pnl=d * (float(c[-1]) - pos["entry"]) * oz,
                        swap=pos["swap"], trail_on=pos["trail_on"])

    return trades, sig, open_pos


# ══════════════════════════════════════════════════════════════
# 4. MT5 연결 · 계좌/심볼 확인  ← 데모 검사는 지우지 마세요
# ══════════════════════════════════════════════════════════════
def connect(dry_run=False):
    if mt5 is None:
        sys.exit("[중단] MetaTrader5 패키지가 없습니다: pip install MetaTrader5")
    kwargs = {}
    if os.environ.get("MT5_LOGIN"):
        kwargs = dict(login=int(os.environ["MT5_LOGIN"]),
                      password=os.environ.get("MT5_PASSWORD", ""),
                      server=os.environ.get("MT5_SERVER", ""))
    if not mt5.initialize(**kwargs):
        sys.exit(f"[중단] MT5 접속 실패: {mt5.last_error()}  (터미널 실행 + 데모 로그인 확인)")
    TF_MAP.update(H1=mt5.TIMEFRAME_H1, M30=mt5.TIMEFRAME_M30, H4=mt5.TIMEFRAME_H4)


def require_demo():
    """데모 계좌가 아니면 무조건 종료. **이 함수는 지우지 마세요.**"""
    ai = mt5.account_info()
    if ai is None:
        sys.exit("[중단] 계좌 정보를 읽을 수 없습니다.")
    if ai.trade_mode != mt5.ACCOUNT_TRADE_MODE_DEMO:
        sys.exit("[중단] 데모(모의) 계좌가 아닙니다. 이 봇은 실계좌에서 절대 돌지 않습니다.")
    return ai


def symbol_info(symbol):
    si = mt5.symbol_info(symbol)
    if si is None:
        sys.exit(f"[중단] 심볼 '{symbol}' 이 없습니다. MT5 마켓워치에서 심볼명을 확인해 CFG['SYMBOL'] 에 넣으세요.")
    if not si.visible:
        mt5.symbol_select(symbol, True)
        si = mt5.symbol_info(symbol)
    return si


def require_contract(si):
    """0.01랏 = 1oz 가 되는 계약크기(100oz/랏)인지 확인. 아니면 위험 계산이 전부 틀어집니다."""
    cs = float(si.trade_contract_size)
    if abs(cs - OZ_PER_LOT) > 1e-6:
        sys.exit(f"[중단] 계약크기가 {cs:g} oz/랏 입니다. 이 봇은 100 oz/랏(XAUUSD 표준) 전제입니다. "
                 f"0.01랏이 1oz 가 아니면 ATR 손절·위험이 몇 배로 달라집니다. "
                 f"보고.md 에 이 값을 적고 김비서에게 물어보세요.")


def lots_for_oz(oz: float, si) -> float:
    raw = oz / float(si.trade_contract_size)
    step = float(si.volume_step) or 0.01
    lots = round(raw / step) * step
    return max(float(si.volume_min), round(lots, 8))


def lot_fixed(si) -> float:
    """단발 0.01랏(=1oz). 계약크기가 100oz/랏 이므로 0.01랏 그대로."""
    return lots_for_oz(CFG["LOT"] * OZ_PER_LOT, si)


def bars(symbol, timeframe, count):
    r = mt5.copy_rates_from_pos(symbol, timeframe, 0, count)
    if r is None or len(r) == 0:
        return None
    return r


def filling_mode(si):
    fm = si.filling_mode
    if fm & 1:
        return mt5.ORDER_FILLING_IOC
    if fm & 2:
        return mt5.ORDER_FILLING_FOK
    return mt5.ORDER_FILLING_RETURN


def my_positions(symbol, magic):
    ps = mt5.positions_get(symbol=symbol) or []
    return [p for p in ps if p.magic == magic]


def now_utc():
    return datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S")


def bar_time_str(epoch: int) -> str:
    return datetime.fromtimestamp(int(epoch), tz=timezone.utc).strftime("%Y-%m-%d %H:%M")


# ══════════════════════════════════════════════════════════════
# 5. 주문
# ══════════════════════════════════════════════════════════════
def send_market(symbol, si, is_buy, lots, comment, magic, sl=0.0, dry_run=False):
    tick = mt5.symbol_info_tick(symbol)
    req = dict(action=mt5.TRADE_ACTION_DEAL, symbol=symbol, volume=float(lots),
               type=mt5.ORDER_TYPE_BUY if is_buy else mt5.ORDER_TYPE_SELL,
               price=tick.ask if is_buy else tick.bid,
               sl=float(sl), tp=0.0, deviation=30, magic=magic, comment=comment[:26],
               type_time=mt5.ORDER_TIME_GTC, type_filling=filling_mode(si))
    if dry_run:
        print(f"  [DRY] {'BUY ' if is_buy else 'SELL'} {lots} @ {req['price']:.2f} · SL {sl:.2f} ({comment})")
        return dict(retcode=0, order=int(time.time()), price=req["price"], volume=float(lots), dry=True)
    r = mt5.order_send(req)
    if r is None or r.retcode != mt5.TRADE_RETCODE_DONE:
        print(f"  [주문실패] {'' if r is None else r.retcode} {'' if r is None else r.comment}")
        return None
    return r


def set_sl(symbol, position, sl, dry_run=False):
    req = dict(action=mt5.TRADE_ACTION_SLTP, symbol=symbol, position=position.ticket,
               sl=float(sl), tp=0.0)
    if dry_run:
        print(f"  [DRY] SL {position.ticket} → {sl:.2f}")
        return True
    r = mt5.order_send(req)
    if r is None or r.retcode != mt5.TRADE_RETCODE_DONE:
        print(f"  [SL 변경 거부] {'' if r is None else r.retcode} {'' if r is None else r.comment} · {sl:.2f}")
        return False
    return True


def close_position(symbol, si, p, comment, magic, dry_run=False):
    tick = mt5.symbol_info_tick(symbol)
    is_buy = p.type == mt5.POSITION_TYPE_BUY
    req = dict(action=mt5.TRADE_ACTION_DEAL, symbol=symbol, volume=float(p.volume),
               type=mt5.ORDER_TYPE_SELL if is_buy else mt5.ORDER_TYPE_BUY,
               position=p.ticket, price=tick.bid if is_buy else tick.ask,
               deviation=30, magic=magic, comment=comment[:26],
               type_time=mt5.ORDER_TIME_GTC, type_filling=filling_mode(si))
    if dry_run:
        print(f"  [DRY] CLOSE {p.ticket} {p.volume} ({comment})")
        return True
    r = mt5.order_send(req)
    if r is None or r.retcode != mt5.TRADE_RETCODE_DONE:
        print(f"  [청산실패] {'' if r is None else r.retcode} {'' if r is None else r.comment}")
        return False
    return True


# ══════════════════════════════════════════════════════════════
# 6. 로그 · 상태
# ══════════════════════════════════════════════════════════════
ORDER_COLS = ["utc", "trade_id", "action", "dir", "lots", "oz", "price", "spread_usd",
              "atr", "adx", "bb_up", "bb_lo", "sl", "equity", "comment"]
CYCLE_COLS = ["trade_id", "dir", "open_bar", "close_bar", "open_utc", "close_utc", "bars_held",
              "entry", "exit", "exit_reason", "atr_signal", "sl_price", "trail_lvl",
              "gross_pnl", "swap", "commission", "net_pnl", "max_float_loss",
              "max_float_profit", "avg_spread", "equity_after", "note"]


def append_row(path, cols, row):
    new = not os.path.exists(path)
    with open(path, "a", newline="", encoding="utf-8-sig") as f:
        w = csv.DictWriter(f, fieldnames=cols)
        if new:
            w.writeheader()
        w.writerow({k: row.get(k, "") for k in cols})


def load_state(path):
    if os.path.exists(path):
        try:
            with open(path, encoding="utf-8") as f:
                return json.load(f)
        except Exception:
            print(f"[경고] 상태 파일을 읽지 못했습니다: {path}")
    return dict(pos=None, last_closed_bar_time=0, done=0)


def save_state(path, st):
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(st, f, ensure_ascii=False, indent=1)
    os.replace(tmp, path)


def bars_between(entry_bar_time, times) -> int:
    """진입 봉 이후 '마감된' 봉 개수."""
    return int(np.sum(np.asarray(times) > int(entry_bar_time)))


# ══════════════════════════════════════════════════════════════
# 7. 봇 본체
# ══════════════════════════════════════════════════════════════
class Bot:
    def __init__(self, cfg, preset, dry_run=False):
        self.cfg = dict(cfg)
        self.dry = dry_run
        self.magic = preset["MAGIC"]
        self.preset_name = cfg["PRESET"]
        self.log = preset["LOG"]
        self.state_path = f"{self.log}_state.json"
        self.st = load_state(self.state_path)
        self.si = symbol_info(cfg["SYMBOL"])
        require_contract(self.si)
        self.tf = TF_MAP[cfg["TIMEFRAME"]]
        self.lots = lot_fixed(self.si)
        self._last_save = 0.0

    # ---------- 진단 ----------
    def print_spec(self):
        ai = mt5.account_info()
        si = self.si
        t = mt5.symbol_info_tick(si.name)
        print("─" * 72)
        print(f"봇     : XAUUSD H1 F1 (다빈도 돌파 추세추종) · preset={self.preset_name} · magic={self.magic}")
        print(f"계좌   : {ai.login} · {ai.server} · {ai.company} · "
              f"{'데모(모의)' if ai.trade_mode == mt5.ACCOUNT_TRADE_MODE_DEMO else '실계좌!!'}")
        print(f"잔고   : {ai.balance:.2f} {ai.currency} · 레버리지 1:{ai.leverage}")
        print(f"심볼   : {si.name} · 계약크기 {si.trade_contract_size} oz/랏 · 최소 {si.volume_min} / 단위 {si.volume_step}")
        print(f"현재   : bid {t.bid:.2f} / ask {t.ask:.2f} · 스프레드 ${t.ask - t.bid:.2f}")
        print(f"주문당 손익 확인: 0.01랏 1달러 움직임 = ${self.lots * float(si.trade_contract_size):.2f}  ← $1.00 이어야 정상")
        print(f"주문 수량: {self.lots} 랏 (= {self.lots * float(si.trade_contract_size):.0f} oz) · 물타기 없음")
        print("─" * 72)

    # ---------- 신호 ----------
    def read_bars(self):
        r = bars(self.cfg["SYMBOL"], self.tf, self.cfg["BARS_NEEDED"])
        if r is None or len(r) < self.cfg["BB_PERIOD"] + 5:
            return None
        return r

    def indicators(self, r):
        return compute_indicators(r["high"].astype(float), r["low"].astype(float),
                                  r["close"].astype(float), self.cfg)

    def latest_signal(self, r=None):
        r = r if r is not None else self.read_bars()
        if r is None:
            return None
        ind = self.indicators(r)
        i = len(r) - 2                       # 0 = 진행 중인 봉 → -2 가 마지막 '마감' 봉
        sig = signal_at(ind, r["close"].astype(float), i, self.cfg)
        return dict(sig=sig, i=i, bar_time=int(r["time"][i]), close=float(r["close"][i]),
                    high=float(r["high"][i]), low=float(r["low"][i]),
                    atr=float(ind["atr"][i]), adx=float(ind["adx"][i]),
                    up=float(ind["up"][i]), lo=float(ind["lo"][i]))

    # ---------- 저장(스로틀) ----------
    def save_throttled(self, every=30):
        t = time.time()
        if t - self._last_save >= every:
            save_state(self.state_path, self.st)
            self._last_save = t

    # ---------- 진입 ----------
    def open_trade(self, direction, sig, spread):
        symbol = self.cfg["SYMBOL"]
        tick = mt5.symbol_info_tick(symbol)
        a = max(float(sig["atr"]), 1e-9)
        px = tick.ask if direction > 0 else tick.bid
        sl = px - direction * self.cfg["ATR_SL"] * a
        tid = int(sig["bar_time"])          # 신호 봉 시각 = 거래 번호(봉마다 유일)
        comment = f"f1{tid}{'B' if direction > 0 else 'S'}"
        r = send_market(symbol, self.si, direction > 0, self.lots, comment, self.magic,
                        sl=sl, dry_run=self.dry)
        if r is None:
            return False
        fill = float(r.price) if not self.dry else px
        if not self.dry:
            sl = fill - direction * self.cfg["ATR_SL"] * a   # 실제 체결가 기준으로 손절 재계산
            pos = my_positions(symbol, self.magic)
            if pos:
                set_sl(symbol, pos[-1], sl, self.dry)
                p = pos[-1]
            else:
                p = None
        else:
            p = None
        self.st["pos"] = dict(
            trade_id=tid, dir=direction, entry=fill, entry_bar_time=int(sig["bar_time"]),
            atr=a, sl=sl, trail_on=False, peak=fill, trail_lvl=None,
            bars_held=0, open_utc=now_utc(),
            ticket=int(getattr(p, "ticket", 0)) if p is not None else 0,
            max_float_loss=0.0, max_float_profit=0.0, spread_sum=float(spread), spread_n=1,
            adopted=False)
        append_row(f"{self.log}_orders.csv", ORDER_COLS, dict(
            utc=now_utc(), trade_id=tid, action="OPEN", dir="BUY" if direction > 0 else "SELL",
            lots=self.lots, oz=self.lots * float(self.si.trade_contract_size), price=round(fill, 2),
            spread_usd=round(spread, 3), atr=round(a, 2), adx=round(float(sig["adx"]), 1),
            bb_up=round(float(sig["up"]), 2), bb_lo=round(float(sig["lo"]), 2), sl=round(sl, 2),
            equity=round(mt5.account_info().equity, 2), comment=comment))
        print(f"[{now_utc()}] 진입 {'BUY' if direction > 0 else 'SELL'} {self.lots}랏 @ {fill:.2f} "
              f"· ATR {a:.2f} · SL {sl:.2f} · ADX {sig['adx']:.1f} · 스프레드 ${spread:.2f}")
        save_state(self.state_path, self.st)
        # 진입 봉에서의 트레일 활성 검사 — 엔진은 '신호 봉(직전 봉) 고점'으로 판단합니다.
        self.trail_check(self.st["pos"], float(sig["high"]) if direction > 0 else float(sig["low"]),
                         tick, positions=my_positions(symbol, self.magic))
        return True

    # ---------- 트레일링 ----------
    def trail_check(self, pos, fav, tick, positions=None):
        """pos['peak'] 는 '직전까지의 고점'. fav = 방금 마감된 봉의 고점(롱)/저점(숏)."""
        d = pos["dir"]
        a = pos["atr"]
        avg = pos["entry"]
        if not pos["trail_on"]:
            if d * (fav - avg) >= self.cfg["TRAIL_TRIGGER"] * a:
                pos["trail_on"] = True
                pos["peak"] = fav
                print(f"[{now_utc()}] 트레일링 활성 (유리한 움직임 ${d * (fav - avg):.2f} ≥ "
                      f"{self.cfg['TRAIL_TRIGGER'] * a:.2f})")
        if not pos["trail_on"]:
            return
        if d > 0:
            lvl = max(pos["peak"] - self.cfg["TRAIL_ATR"] * a, avg + self.cfg["TRAIL_LOCK"] * a)
        else:
            lvl = min(pos["peak"] + self.cfg["TRAIL_ATR"] * a, avg - self.cfg["TRAIL_LOCK"] * a)
        pos["trail_lvl"] = lvl
        cur = tick.bid if d > 0 else tick.ask
        crossed = (d > 0 and cur <= lvl) or (d < 0 and cur >= lvl)
        if crossed:
            self.close_trade(positions or [], "TRAIL", f"가격이 트레일 {lvl:.2f} 를 이미 지남")
            return
        for p in (positions or []):
            if abs(float(p.sl or 0.0) - lvl) < 0.05:
                continue
            better = (d > 0 and (float(p.sl or 0.0) == 0 or lvl > float(p.sl))) or \
                     (d < 0 and (float(p.sl or 0.0) == 0 or lvl < float(p.sl)))
            if better:
                if set_sl(self.cfg["SYMBOL"], p, lvl, self.dry):
                    pos["sl"] = lvl

    # ---------- 청산 ----------
    def close_trade(self, positions, reason, note=""):
        pos = self.st.get("pos")
        if pos is None:
            return
        symbol = self.cfg["SYMBOL"]
        tick = mt5.symbol_info_tick(symbol)
        px_est = float(tick.bid if pos["dir"] > 0 else tick.ask) if tick else float(pos["entry"])
        r2 = bars(symbol, self.tf, 2)
        close_bar = bar_time_str(int(r2["time"][-1])) if r2 is not None else ""
        for p in positions:
            close_position(symbol, self.si, p, f"f1{pos['trade_id']}X", self.magic, self.dry)
        if not self.dry:
            time.sleep(0.6)
        gross = swap = comm = 0.0
        if not self.dry and positions:
            t0 = datetime.fromisoformat(pos["open_utc"]).replace(tzinfo=timezone.utc) - timedelta(days=2)
            deals = mt5.history_deals_get(t0, datetime.now(timezone.utc) + timedelta(hours=2)) or []
            ids = {int(p.ticket) for p in positions}
            for dl in deals:
                if int(getattr(dl, "position_id", 0)) in ids:
                    gross += float(dl.profit)
                    swap += float(dl.swap)
                    comm += float(dl.commission)
        else:
            gross = pos["dir"] * (px_est - pos["entry"]) * self.lots * float(self.si.trade_contract_size)
        eq = mt5.account_info().equity if mt5 else 0.0
        append_row(f"{self.log}_cycles.csv", CYCLE_COLS, dict(
            trade_id=pos["trade_id"], dir="BUY" if pos["dir"] > 0 else "SELL",
            open_bar=bar_time_str(pos["entry_bar_time"]), close_bar=close_bar,
            open_utc=pos["open_utc"], close_utc=now_utc(), bars_held=pos.get("bars_held", ""),
            entry=round(pos["entry"], 2), exit=round(px_est, 2), exit_reason=reason,
            atr_signal=round(pos["atr"], 2), sl_price=round(pos["sl"], 2),
            trail_lvl="" if pos.get("trail_lvl") is None else round(pos["trail_lvl"], 2),
            gross_pnl=round(gross, 2), swap=round(swap, 2), commission=round(comm, 2),
            net_pnl=round(gross + swap + comm, 2),
            max_float_loss=round(pos.get("max_float_loss", 0.0), 2),
            max_float_profit=round(pos.get("max_float_profit", 0.0), 2),
            avg_spread=round(pos.get("spread_sum", 0.0) / max(pos.get("spread_n", 1), 1), 3),
            equity_after=round(eq, 2), note=note))
        print(f"[{now_utc()}] 청산 {reason} · 순손익 ${gross + swap + comm:+.2f} · "
              f"{pos.get('bars_held', '?')}봉 보유")
        self.st["pos"] = None
        self.st["done"] = int(self.st.get("done", 0)) + 1
        save_state(self.state_path, self.st)

    def finalize_external(self, pos, reason="SL/CLOSED_OUTSIDE"):
        """브로커가 이미 닫은 경우(손절/트레일선/수동) — 기록만 남기고 상태를 비웁니다."""
        if pos.get("trail_lvl") is not None and abs(float(pos.get("sl", 0.0)) - float(pos["trail_lvl"])) < 0.05:
            reason = "TRAIL"            # 브로커 측 손절선이 트레일 레벨에 맞아 있던 경우
        gross = swap = comm = 0.0
        if not self.dry:
            t0 = datetime.fromisoformat(pos["open_utc"]).replace(tzinfo=timezone.utc) - timedelta(days=2)
            deals = mt5.history_deals_get(t0, datetime.now(timezone.utc) + timedelta(hours=2)) or []
            ids = {int(pos.get("ticket", 0))}
            for dl in deals:
                if int(getattr(dl, "position_id", 0)) in ids:
                    gross += float(dl.profit)
                    swap += float(dl.swap)
                    comm += float(dl.commission)
        eq = mt5.account_info().equity if mt5 else 0.0
        exit_px = pos.get("sl") if (reason in ("SL", "TRAIL") or reason.startswith("SL/")) else ""
        append_row(f"{self.log}_cycles.csv", CYCLE_COLS, dict(
            trade_id=pos["trade_id"], dir="BUY" if pos["dir"] > 0 else "SELL",
            open_bar=bar_time_str(pos["entry_bar_time"]), open_utc=pos["open_utc"], close_utc=now_utc(),
            bars_held=pos.get("bars_held", ""), entry=round(pos["entry"], 2),
            exit=("" if exit_px == "" else round(float(exit_px), 2)), exit_reason=reason,
            atr_signal=round(pos["atr"], 2), sl_price=round(pos["sl"], 2),
            trail_lvl="" if pos.get("trail_lvl") is None else round(pos["trail_lvl"], 2),
            gross_pnl=round(gross, 2), swap=round(swap, 2), commission=round(comm, 2),
            net_pnl=round(gross + swap + comm, 2),
            max_float_loss=round(pos.get("max_float_loss", 0.0), 2),
            max_float_profit=round(pos.get("max_float_profit", 0.0), 2),
            avg_spread=round(pos.get("spread_sum", 0.0) / max(pos.get("spread_n", 1), 1), 3),
            equity_after=round(eq, 2), note="브로커 측 손절/수동 청산 — 봇이 감지"))
        print(f"[{now_utc()}] 포지션이 봇 밖에서 청산됨({reason}) · 기록 {pos['trade_id']} · "
              f"순손익 ${gross + swap + comm:+.2f}")
        self.st["pos"] = None
        self.st["done"] = int(self.st.get("done", 0)) + 1
        save_state(self.state_path, self.st)

    # ---------- 재시작 시 상태 복구 ----------
    def adopt_position(self, p, r):
        """상태 파일이 없는데 내 매직 포지션이 있으면, 진입 봉을 되짚어 ATR 을 복원합니다."""
        times = np.asarray(r["time"])
        idx = int(np.searchsorted(times, int(p.time), side="right")) - 1
        if idx < 1:
            return None
        entry_bar = idx
        sig_bar = max(0, entry_bar - 1)
        ind = self.indicators(r)
        a = float(ind["atr"][sig_bar])
        if not np.isfinite(a) or a <= 0:
            return None
        d = 1 if p.type == mt5.POSITION_TYPE_BUY else -1
        pos = dict(trade_id=int(times[entry_bar]), dir=d, entry=float(p.price_open),
                   entry_bar_time=int(times[entry_bar]), atr=a, sl=float(p.sl or 0.0),
                   trail_on=False, peak=float(p.price_open), trail_lvl=None,
                   bars_held=bars_between(times[entry_bar], times[:-1]), open_utc=now_utc(),
                   ticket=int(p.ticket), max_float_loss=0.0, max_float_profit=0.0,
                   spread_sum=0.0, spread_n=0, adopted=True)
        self.st["pos"] = pos
        save_state(self.state_path, self.st)
        print(f"[복구] 매직 {self.magic} 포지션을 찾아 상태를 복원했습니다 — "
              f"{'BUY' if d > 0 else 'SELL'} @ {pos['entry']:.2f} · ATR {a:.2f} · 보유 {pos['bars_held']}봉")
        return pos

    # ---------- 한 바퀴 ----------
    def step(self):
        symbol = self.cfg["SYMBOL"]
        tick = mt5.symbol_info_tick(symbol)
        if tick is None:
            return
        spread = float(tick.ask - tick.bid)
        r = self.read_bars()
        if r is None:
            print("[경고] 봉 데이터를 읽지 못했습니다.")
            return
        closed_time = int(r["time"][-2])
        new_bar = closed_time > int(self.st.get("last_closed_bar_time", 0))
        if new_bar:
            self.st["last_closed_bar_time"] = closed_time

        positions = my_positions(symbol, self.magic)
        pos = self.st.get("pos")

        if pos is None and positions:
            pos = self.adopt_position(positions[0], r) if not self.dry else None
            if pos is None and self.dry:
                print("[DRY] 내 매직 포지션이 있는데 상태 파일이 없습니다 — 실제 실행에서는 복구를 시도합니다.")

        if pos is not None and not positions:
            if self.dry:                                   # (DRY) 가상 손절 판정
                d = pos["dir"]
                cur = tick.bid if d > 0 else tick.ask
                if (d > 0 and cur <= pos["sl"]) or (d < 0 and cur >= pos["sl"]):
                    self.close_trade([], "SL", f"손절 {pos['sl']:.2f} 도달(가상)")
                    pos = self.st.get("pos")
            else:
                self.finalize_external(pos, "SL/CLOSED_OUTSIDE")
                pos = None

        if pos is not None:
            pos["ticket"] = int(positions[0].ticket) if positions else pos.get("ticket", 0)
            # 실시간 감시(부동손익 통계 + 최후 방어)
            fl = sum(float(p.profit) + float(getattr(p, "swap", 0.0)) for p in positions)
            pos["max_float_loss"] = min(pos.get("max_float_loss", 0.0), fl)
            pos["max_float_profit"] = max(pos.get("max_float_profit", 0.0), fl)
            pos["spread_sum"] = pos.get("spread_sum", 0.0) + spread
            pos["spread_n"] = pos.get("spread_n", 0) + 1

            if new_bar:
                d = pos["dir"]
                fav = float(r["high"][-2]) if d > 0 else float(r["low"][-2])
                before = pos["trail_on"]
                if before:
                    # 레벨을 먼저 확정(직전까지의 고점) → 그 뒤에 이번 봉 고점을 반영 (엔진 순서)
                    self.trail_check(pos, float(pos["peak"]), tick, positions)
                    pos["peak"] = max(pos["peak"], fav) if d > 0 else min(pos["peak"], fav)
                else:
                    self.trail_check(pos, fav, tick, positions)
                if self.st.get("pos") is None:      # trail_check 안에서 청산됨
                    return
                pos["bars_held"] = bars_between(pos["entry_bar_time"], r["time"][:-1])
                if pos["bars_held"] >= self.cfg["MAX_HOLD_BARS"]:
                    self.close_trade(my_positions(symbol, self.magic), "TIME",
                                     f"{pos['bars_held']}봉 경과")
                    return
            self.save_throttled()
            return

        # ---- 신규 진입
        if not new_bar:
            return
        ind = self.indicators(r)
        i = len(r) - 2
        sig = signal_at(ind, r["close"].astype(float), i, self.cfg)
        if sig == 0:
            return
        atr_v = float(ind["atr"][i])
        adx_v = float(ind["adx"][i])
        if not np.isfinite(atr_v) or atr_v <= 0:
            print("[건너뜀] ATR 계산 불가")
            return
        # 봉 마감 직후에만 진입 (재시작으로 봉 중간에 들어가는 것 방지)
        forming_time = int(r["time"][-1])
        try:
            server_now = int(tick.time) if int(getattr(tick, "time", 0) or 0) > 0 else int(time.time())
            lag_min = (server_now - forming_time) / 60.0
        except Exception:
            lag_min = 0.0
        if lag_min > self.cfg["ENTRY_MAX_LAG_MIN"]:
            print(f"[건너뜀] 신호는 있었지만 봉 시작 후 {lag_min:.0f}분 지나 진입 시점을 놓쳤습니다 "
                  f"(> {self.cfg['ENTRY_MAX_LAG_MIN']}분) — 백테스트 조건과 달라지므로 들어가지 않습니다")
            append_row(f"{self.log}_orders.csv", ORDER_COLS, dict(
                utc=now_utc(), action="SKIP_LATE", dir="BUY" if sig > 0 else "SELL",
                atr=round(atr_v, 2), adx=round(adx_v, 1), spread_usd=round(spread, 3),
                comment=f"lag {lag_min:.0f}min"))
            return
        if spread > self.cfg["MAX_SPREAD_USD"]:
            print(f"[건너뜀] 스프레드 ${spread:.2f} > ${self.cfg['MAX_SPREAD_USD']:.2f} — 신호는 있었지만 진입 안 함")
            append_row(f"{self.log}_orders.csv", ORDER_COLS, dict(
                utc=now_utc(), action="SKIP_SPREAD", dir="BUY" if sig > 0 else "SELL",
                spread_usd=round(spread, 3), atr=round(atr_v, 2), adx=round(adx_v, 1), comment="spread"))
            return
        self.open_trade(sig, dict(atr=atr_v, adx=adx_v, bar_time=int(r["time"][i]),
                                  high=float(r["high"][i]), low=float(r["low"][i]),
                                  up=float(ind["up"][i]), lo=float(ind["lo"][i])), spread)
        self.save_throttled()

    # ---------- 무한 루프 ----------
    def run(self):
        print(f"=== XAUUSD H1 F1 데모 봇 시작 (preset={self.preset_name}, magic={self.magic}, "
              f"{'주문 없음(DRY)' if self.dry else '데모 주문 실행'}) ===")
        self.print_spec()
        print(f"규칙: BB(30,2) 돌파 · ADX<30 · SL ATR×2.0 · 트레일 +1.0→1.5 ATR(잠금 0.5) · 240봉 시간청산 · "
              f"0.01랏 단발")
        print(f"로그: {self.log}_orders.csv / {self.log}_cycles.csv / {self.state_path}")
        print("종료: Ctrl+C (열린 포지션은 그대로 남습니다 — 데모에서 직접 확인하세요)")
        last_beat = 0.0
        while True:
            try:
                ti = mt5.terminal_info()
                if not ti or not ti.connected:
                    print("[경고] MT5 연결 끊김 — 재접속 시도")
                    mt5.shutdown()
                    connect()
                    require_demo()
                self.step()
                if time.time() - last_beat > 600:
                    ai = mt5.account_info()
                    pos = self.st.get("pos")
                    print(f"[{now_utc()}] 살아 있음 · 잔고 {ai.balance:.2f} · 자산 {ai.equity:.2f} · "
                          f"{'포지션 %d봉째' % pos.get('bars_held', 0) if pos else '대기중'} · "
                          f"완료 {self.st.get('done', 0)}거래 · 봉 {bar_time_str(int(self.st.get('last_closed_bar_time', 0)))}")
                    last_beat = time.time()
            except KeyboardInterrupt:
                print("\n중단합니다.")
                break
            except Exception as e:                       # 어떤 오류도 봇이 죽지 않게
                print(f"[오류] {e}")
            time.sleep(self.cfg["POLL_SEC"])


# ══════════════════════════════════════════════════════════════
# 8. CSV 재현 확인 (MT5 없이 신호·거래 검사)
# ══════════════════════════════════════════════════════════════
def load_csv(path):
    t, o, h, l, c = [], [], [], [], []
    with open(path, encoding="utf-8-sig") as f:
        rd = csv.DictReader(f)
        key = {k.strip().lower(): k for k in rd.fieldnames}
        tcol = key.get("datetime") or key.get("time") or key.get("date") or rd.fieldnames[0]
        ocol = key.get("open") or rd.fieldnames[1]
        hcol = key.get("high") or rd.fieldnames[2]
        lcol = key.get("low") or rd.fieldnames[3]
        ccol = key.get("close") or rd.fieldnames[4]
        for row in rd:
            t.append(row[tcol])
            o.append(float(row[ocol])); h.append(float(row[hcol]))
            l.append(float(row[lcol])); c.append(float(row[ccol]))
    return t, np.array(o), np.array(h), np.array(l), np.array(c)


def check_csv(path, cfg=CFG, replay=False):
    t, o, h, l, c = load_csv(path)
    if len(c) < cfg["BB_PERIOD"] + 10:
        print("봉이 너무 적습니다"); return
    ind = compute_indicators(h, l, c, cfg)
    sig = np.array([signal_at(ind, c, i, cfg) for i in range(len(c))], dtype=int)
    nb, ns = int((sig > 0).sum()), int((sig < 0).sum())
    print(f"봉 {len(t)}개 ({t[0]} ~ {t[-1]}) · 매수신호 {nb} · 매도신호 {ns} · 합계 {nb + ns}")
    print("마지막 8개 신호:")
    for i in np.where(sig != 0)[0][-8:]:
        print(f"  {t[i]}  {'BUY ' if sig[i] > 0 else 'SELL'}  종가 {c[i]:.2f} · ADX {ind['adx'][i]:.1f} · "
              f"상단 {ind['up'][i]:.2f} / 하단 {ind['lo'][i]:.2f} · ATR {ind['atr'][i]:.2f}")
    if not replay:
        return
    trades, _, open_pos = simulate(o, h, l, c, ind, cfg, times=t)
    if not trades:
        print("거래 없음"); return
    pnl = np.array([x["net"] for x in trades])
    wins = pnl[pnl > 0]
    gl = -pnl[pnl <= 0].sum()
    gp = wins.sum()
    why = {}
    for x in trades:
        why[x["why"]] = why.get(x["why"], 0) + 1
    n = len(trades)
    eq = pnl.cumsum()
    peak = np.maximum.accumulate(eq)
    print(f"\n[재생] 거래 {n}건 · 승률 {len(wins) / n * 100:.1f}% · 순손익 ${pnl.sum():.0f} "
          f"(최종 ${1000 + pnl.sum():.0f} 기준 $1,000) · PF {(gp / gl if gl > 0 else float('inf')):.2f}")
    print(f"       MDD ${(eq - peak).min():.0f} · 평균이익 ${wins.mean() if len(wins) else 0:.1f} · "
          f"평균손실 ${pnl[pnl <= 0].mean() if (pnl <= 0).any() else 0:.1f} · 평균보유 {np.mean([x['bars'] for x in trades]):.1f}봉")
    print(f"       청산구성 {why}")
    if open_pos:
        print(f"       ※ 마지막 봉에 미청산 포지션 {open_pos['bars']}봉째 · 평가손익 ${open_pos['float_pnl']:+.2f} "
              f"(최종 자산 ${1000 + pnl.sum() + open_pos['float_pnl']:.0f} 기준 $1,000)")


# ══════════════════════════════════════════════════════════════
# 9. 사이클 로그 요약 (보고용)
# ══════════════════════════════════════════════════════════════
def summary(path):
    if not os.path.exists(path):
        print(f"{path} 가 없습니다 — 아직 거래가 없습니다."); return
    rows = list(csv.DictReader(open(path, encoding="utf-8-sig")))
    if not rows:
        print("거래 0건"); return
    def f(r, k):
        try:
            return float(r.get(k) or 0)
        except Exception:
            return 0.0
    pnl = np.array([f(r, "net_pnl") for r in rows])
    wins = pnl[pnl > 0]
    gl = -pnl[pnl <= 0].sum()
    why = {}
    for r in rows:
        why[r.get("exit_reason", "?")] = why.get(r.get("exit_reason", "?"), 0) + 1
    print(f"거래 {len(rows)}건 · 승률 {len(wins) / len(rows) * 100:.1f}% · 순손익 ${pnl.sum():.2f} · "
          f"PF {(wins.sum() / gl if gl > 0 else float('inf')):.2f}")
    print(f"최대이익 ${pnl.max():.2f} · 최대손실 ${pnl.min():.2f} · 평균보유 "
          f"{np.mean([f(r, 'bars_held') for r in rows]):.1f}봉")
    print(f"청산구성 {why}")
    print(f"롱 {sum(1 for r in rows if r['dir'] == 'BUY')}건 / 숏 {sum(1 for r in rows if r['dir'] == 'SELL')}건")


# ══════════════════════════════════════════════════════════════
def main():
    ap = argparse.ArgumentParser(description="XAUUSD H1 F1 데모 봇 (데모 계좌 전용)")
    ap.add_argument("--preset", default=CFG["PRESET"], choices=list(PRESETS))
    ap.add_argument("--diagnose", action="store_true", help="접속·심볼·계약크기·스프레드만 점검(주문 없음)")
    ap.add_argument("--dry-run", action="store_true", help="신호·판단만 출력(주문 없음)")
    ap.add_argument("--check-csv", metavar="CSV", help="1시간봉 CSV 로 신호 재현 확인(MT5 불필요)")
    ap.add_argument("--replay", action="store_true", help="--check-csv 와 함께: 거래까지 재생")
    ap.add_argument("--summary", action="store_true", help="쌓인 사이클 로그 요약")
    a = ap.parse_args()

    cfg = dict(CFG)
    cfg["PRESET"] = a.preset
    preset = PRESETS[a.preset]

    if a.check_csv:
        check_csv(a.check_csv, cfg, replay=a.replay)
        return
    if a.summary:
        summary(f"{preset['LOG']}_cycles.csv")
        return

    verbose = a.dry_run or a.diagnose
    connect(dry_run=verbose)
    ai = require_demo()                       # ★ 데모가 아니면 여기서 종료
    bot = Bot(cfg, preset, dry_run=verbose)

    if a.diagnose:
        bot.print_spec()
        r = bot.read_bars()
        if r is not None:
            s = bot.latest_signal(r)
            print(f"마지막 마감봉: {bar_time_str(s['bar_time'])} · 종가 {s['close']:.2f} · "
                  f"신호 {s['sig']:+d}")
            print(f"  볼린저(30,2) 상단 {s['up']:.2f} / 하단 {s['lo']:.2f} · ATR {s['atr']:.2f} · "
                  f"ADX {s['adx']:.1f} (진입조건 ADX<{cfg['ADX_MAX']:.0f})")
            print(f"  손절폭 ATR×2.0 = ${2.0 * s['atr']:.2f} · 트레일 활성 +${1.0 * s['atr']:.2f} · "
                  f"되돌림 ${1.5 * s['atr']:.2f} · 잠금 +${0.5 * s['atr']:.2f}")
        mt5.shutdown()
        return

    bot.run()


if __name__ == "__main__":
    main()
