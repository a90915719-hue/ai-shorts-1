#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
XAUUSD 데모 전용 자동매매 봇 — 김비서 · 2026-11-30
================================================================
백테스트 `work/xauusd-backtest-spacing-report.md` 의 최적 조합을 그대로 옮긴 참조 구현입니다.
  · 4시간봉(H4) · 더블 볼린저(20,2.0 + 60,2.0) 이탈 후 회귀 + RSI(14) 과매수/과매도
  · 마틴 간격 = ATR(14) × 3.0 (신호 봉에서 한 번 계산해 사이클 내내 고정)
  · 0.01 → 0.02 → 0.04 랏 (8 oz / 0.08 랏 3단계는 기본 OFF)
  · 물타기 후 합산 +$1.5 지정가 일괄 청산 · 단일 포지션은 트레일링 · 60봉 시간청산
  · 최후 손절: 합산 부동손실 기준 (1호기 -$300 / 2호기 -$200)

⚠️ 이 파일은 **모의(데모) 계좌 전용**입니다.
   실행 즉시 계좌 종류를 확인하고, 데모가 아니면 스스로 종료합니다(아래 require_demo).
   비밀번호는 코드·깃에 절대 쓰지 마세요. 이미 로그인된 MT5 터미널을 그대로 쓰거나
   환경변수 MT5_LOGIN / MT5_PASSWORD / MT5_SERVER 로만 넘깁니다.

준비물(호기 PC, 윈도우):
    pip install MetaTrader5 numpy
    (MT5 터미널이 설치돼 있고, EC 선물사 데모 계좌로 로그인돼 있어야 합니다)

쓰는 법:
    python xauusd_demo_bot.py --preset 1호기 --diagnose      # ① 접속·심볼·스프레드 점검(주문 없음)
    python xauusd_demo_bot.py --preset 1호기 --dry-run       # ② 신호·주문 판단만 출력(주문 없음)
    python xauusd_demo_bot.py --preset 1호기                 # ③ 실제 데모 주문(모의계좌에서만)
    python xauusd_demo_bot.py --check-csv work/xauusd-bt/data/gc_4h.csv   # ④ 신호 재현 확인(MT5 불필요)

로그: ./{LOG}_orders.csv  (모든 주문)   ./{LOG}_cycles.csv (사이클별 결과 = 100회 검증표)
      ./{LOG}_state.json (사이클 상태 — 봇을 껐다 켜도 이어집니다. 지우지 마세요)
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
except Exception:                                    # MT5 없는 PC(검증용 CSV 모드)에서도 import 가능
    mt5 = None


# ══════════════════════════════════════════════════════════════
# 1. 설정 — 계좌별 차이는 PRESETS 에만 있습니다
# ══════════════════════════════════════════════════════════════
PRESETS = {
    # 1호기: $5,000 안정형. 0.01랏 그대로 백테스트와 동일하게 굴리고, 위험만 계좌의 6%로 낮춥니다.
    "1호기": dict(MAGIC=510001, STOP_USD=300.0, START_BALANCE=5000.0, LOG="xauusd_1ho"),
    # 2호기: $1,000 소액 실험형. 손절 -$200(계좌의 20%). 백테스트 값 -$300 은 아래 주석 참고.
    "2호기": dict(MAGIC=510002, STOP_USD=200.0, START_BALANCE=1000.0, LOG="xauusd_2ho"),
}

CFG = dict(
    PRESET="1호기",
    SYMBOL="XAUUSD",            # EC 선물사 MT5 심볼명 확인: XAUUSD / XAUUSD.m / GOLD 등
    TIMEFRAME="H4",
    OZ_SEQ=[1.0, 2.0, 4.0, 8.0],  # = 0.01 / 0.02 / 0.04 / (옵션) 0.08 랏 (계약크기 100oz 기준)
    ENABLE_STEP3=False,         # 8 oz(0.08) 3단계 — 백테스트 결과 이득 없음 → 기본 OFF
    ATR_MULT=3.0,               # 물타기 간격 = ATR(14) × 3.0
    BB_FAST=(20, 2.0),
    BB_SLOW=(60, 2.0),
    RSI_PERIOD=14, RSI_OB=70.0, RSI_OS=30.0,
    BREACH_LOOKBACK=5,          # 더블 밴드 이탈이 최근 5봉 안에 있었는지
    BE_PROFIT_USD=1.5,          # 물타기 후 합산 목표 이익(달러)
    BE_PROFIT_MODE="FIXED",     # FIXED(백테스트 동일) | COST_PLUS(슬리피지·수수료 감안)
    COST_PER_OZ=0.40,           # COST_PLUS 모드에서만 사용
    TRAIL_TRIGGER_PRICE=30.0,   # 단일 포지션이 가격 $30 유리하게 가면 트레일링 시작(0.01랏=1oz → $30 이익)
    TRAIL_ATR_MULT=1.0,         # 되돌림 허용 = ATR × 1.0
    TRAIL_LOCK_PRICE=15.0,      # 최소 잠금 = 진입가 + $15
    MAX_HOLD_BARS=60,           # 4시간봉 60봉(약 10일) 넘으면 종가 청산
    MAX_SPREAD_USD=0.40,        # 이보다 벌어지면 신규 진입 안 함(기록만)
    COOLDOWN_BARS=0,            # 손절 직후 대기 봉 수 (백테스트는 0. 1~3으로 비교 시험 가능)
    COMPOUND=False,             # 복리 랏 (데모 1단계는 OFF — 백테스트와 같은 조건으로 재기 위해)
    POLL_SEC=5.0,               # 감시 주기(초)
    BARS_NEEDED=400,            # 지표 계산용 봉 수
)

TF_MAP = {"H4": None, "H1": None, "M30": None}   # mt5 상수는 연결 후 채웁니다


# ══════════════════════════════════════════════════════════════
# 2. 지표 — 백테스트 엔진과 같은 계산식
#    (엔진: 볼린저 표준편차 ddof=0 / RSI·ATR 은 pandas ewm(alpha=1/n, adjust=False))
# ══════════════════════════════════════════════════════════════
def _ewm_alpha(x: np.ndarray, alpha: float) -> np.ndarray:
    """pandas ewm(alpha, adjust=False).mean() 과 같은 값. 선두 NaN 은 건너뜁니다."""
    out = np.full(len(x), np.nan, dtype=float)
    prev = math.nan
    for i, v in enumerate(x):
        if not np.isfinite(v):
            continue
        prev = v if not np.isfinite(prev) else (1.0 - alpha) * prev + alpha * v
        out[i] = prev
    return out


def bollinger(close: np.ndarray, n: int, k: float):
    """(mid, upper, lower). 표준편차는 모집단(ddof=0)."""
    mid = np.full(len(close), np.nan)
    up = np.full(len(close), np.nan)
    lo = np.full(len(close), np.nan)
    for i in range(n - 1, len(close)):
        w = close[i - n + 1: i + 1]
        m = float(np.mean(w))
        s = float(np.std(w, ddof=0))
        mid[i], up[i], lo[i] = m, m + k * s, m - k * s
    return mid, up, lo


def rsi(close: np.ndarray, n: int = 14) -> np.ndarray:
    d = np.diff(close, prepend=np.nan)
    up = np.where(np.isfinite(d), np.maximum(d, 0.0), np.nan)
    dn = np.where(np.isfinite(d), np.maximum(-d, 0.0), np.nan)
    ru = _ewm_alpha(up, 1.0 / n)
    rd = _ewm_alpha(dn, 1.0 / n)
    out = np.full(len(close), np.nan)
    for i in range(len(close)):
        if not (np.isfinite(ru[i]) and np.isfinite(rd[i])):
            continue
        if rd[i] == 0:
            out[i] = 50.0          # 엔진과 동일: dn 이 0 이면 rs=NaN → 50
        else:
            rs = ru[i] / rd[i]
            out[i] = 100.0 - 100.0 / (1.0 + rs)
    return out


def atr(high: np.ndarray, low: np.ndarray, close: np.ndarray, n: int = 14) -> np.ndarray:
    prev = np.concatenate([[np.nan], close[:-1]])
    tr = np.nanmax(np.vstack([high - low, np.abs(high - prev), np.abs(low - prev)]), axis=0)
    return _ewm_alpha(tr, 1.0 / n)


def compute_indicators(high, low, close, cfg=CFG):
    n20, k20 = cfg["BB_FAST"]
    n60, k60 = cfg["BB_SLOW"]
    _, up20, lo20 = bollinger(close, n20, k20)
    _, up60, lo60 = bollinger(close, n60, k60)
    return dict(
        up20=up20, lo20=lo20, up60=up60, lo60=lo60,
        rsi=rsi(close, cfg["RSI_PERIOD"]),
        atr=atr(high, low, close, 14),
    )


def signal_at(ind, i: int, cfg=CFG) -> int:
    """i번 봉(마감된 봉)에서의 신호. +1 매수 / -1 매도 / 0 없음.
    백테스트 dbbB 규칙 그대로:
      ① 최근 BREACH_LOOKBACK 봉 안에 종가가 두 밴드(20·60)를 **동시에** 벗어난 적이 있고
      ② 이번 봉 종가가 다시 20밴드 안으로 돌아왔고
      ③ RSI 가 과매수(≥70, 매도) / 과매도(≤30, 매수)
    """
    if i < 2:
        return 0
    c = ind["_close"]
    if not np.isfinite(ind["up60"][i]) or not np.isfinite(ind["up20"][i]):
        return 0
    lo = max(0, i - cfg["BREACH_LOOKBACK"])
    ext_hi = ext_lo = False
    for j in range(lo, i):
        if not np.isfinite(ind["up60"][j]):
            continue
        if c[j] > max(ind["up20"][j], ind["up60"][j]):
            ext_hi = True
        if c[j] < min(ind["lo20"][j], ind["lo60"][j]):
            ext_lo = True
    r = ind["rsi"][i]
    if ext_hi and c[i] <= ind["up20"][i] and np.isfinite(r) and r >= cfg["RSI_OB"]:
        return -1
    if ext_lo and c[i] >= ind["lo20"][i] and np.isfinite(r) and r <= cfg["RSI_OS"]:
        return 1
    return 0


def signals_all(high, low, close, cfg=CFG) -> np.ndarray:
    ind = compute_indicators(high, low, close, cfg)
    ind["_close"] = close
    return np.array([signal_at(ind, i, cfg) for i in range(len(close))], dtype=int)


# ══════════════════════════════════════════════════════════════
# 3. MT5 연결·계좌 확인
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
    TF_MAP.update(H4=mt5.TIMEFRAME_H4, H1=mt5.TIMEFRAME_H1, M30=mt5.TIMEFRAME_M30)


def require_demo():
    """데모 계좌가 아니면 무조건 종료. 이 함수는 지우지 마세요."""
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


def lots_for_oz(oz: float, si, step_round=True) -> float:
    """원하는 금 수량(oz)을 랏으로. 계약크기가 100oz/랏이면 1oz = 0.01랏."""
    raw = oz / float(si.trade_contract_size)
    step = float(si.volume_step) or 0.01
    lots = round(raw / step) * step
    if not step_round:
        lots = raw
    return max(float(si.volume_min), round(lots, 8))


def spread_usd(si, tick) -> float:
    return float(tick.ask - tick.bid)


def bars(symbol, timeframe, count):
    r = mt5.copy_rates_from_pos(symbol, timeframe, 0, count)
    if r is None or len(r) == 0:
        return None
    return r


def fresh_indicator(series, cfg=CFG):
    close = series["close"].astype(float)
    ind = compute_indicators(series["high"].astype(float), series["low"].astype(float), close, cfg)
    ind["_close"] = close
    return ind


# ══════════════════════════════════════════════════════════════
# 4. 주문
# ══════════════════════════════════════════════════════════════
def filling_mode(si):
    fm = si.filling_mode
    if fm & 1:
        return mt5.ORDER_FILLING_IOC
    if fm & 2:
        return mt5.ORDER_FILLING_FOK
    return mt5.ORDER_FILLING_RETURN


def send_market(symbol, si, is_buy, lots, comment, magic, dry_run=False):
    tick = mt5.symbol_info_tick(symbol)
    req = dict(action=mt5.TRADE_ACTION_DEAL, symbol=symbol, volume=float(lots),
               type=mt5.ORDER_TYPE_BUY if is_buy else mt5.ORDER_TYPE_SELL,
               price=tick.ask if is_buy else tick.bid,
               deviation=30, magic=magic, comment=comment[:26],
               type_time=mt5.ORDER_TIME_GTC, type_filling=filling_mode(si))
    if dry_run:
        print(f"  [DRY] {'BUY ' if is_buy else 'SELL'} {lots} @ {req['price']:.2f} ({comment})")
        return dict(retcode=0, order=0, price=req["price"], volume=float(lots), dry=True)
    r = mt5.order_send(req)
    if r is None or r.retcode != mt5.TRADE_RETCODE_DONE:
        print(f"  [주문실패] {'' if r is None else r.retcode} {'' if r is None else r.comment}")
        return None
    return r


def set_tp(symbol, position, tp, dry_run=False):
    req = dict(action=mt5.TRADE_ACTION_SLTP, symbol=symbol, position=position.ticket,
               sl=float(position.sl or 0.0), tp=float(tp))
    if dry_run:
        print(f"  [DRY] TP {position.ticket} → {tp:.2f}")
        return True
    r = mt5.order_send(req)
    return r is not None and r.retcode == mt5.TRADE_RETCODE_DONE


def set_sl(symbol, position, sl, dry_run=False):
    req = dict(action=mt5.TRADE_ACTION_SLTP, symbol=symbol, position=position.ticket,
               sl=float(sl), tp=float(position.tp or 0.0))
    if dry_run:
        print(f"  [DRY] SL {position.ticket} → {sl:.2f}")
        return True
    r = mt5.order_send(req)
    return r is not None and r.retcode == mt5.TRADE_RETCODE_DONE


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
    return r is not None and r.retcode == mt5.TRADE_RETCODE_DONE


# ══════════════════════════════════════════════════════════════
# 5. 로그
# ══════════════════════════════════════════════════════════════
ORDER_COLS = ["utc", "cycle_id", "action", "dir", "lots", "oz", "price", "spread_usd",
              "atr", "spacing_usd", "be_tp", "equity", "comment"]
CYCLE_COLS = ["cycle_id", "dir", "open_utc", "close_utc", "bars_held", "adds", "max_lots",
              "atr_signal", "spacing_usd", "avg_entry", "exit_reason", "gross_pnl",
              "swap", "commission", "net_pnl", "be_tp", "be_same_bar", "max_float_loss",
              "max_float_profit", "avg_spread", "equity_after", "note"]


def append_row(path, cols, row):
    new = not os.path.exists(path)
    with open(path, "a", newline="", encoding="utf-8-sig") as f:
        w = csv.DictWriter(f, fieldnames=cols)
        if new:
            w.writeheader()
        w.writerow({k: row.get(k, "") for k in cols})


def now_utc():
    return datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S")


# ══════════════════════════════════════════════════════════════
# 6. 사이클 상태
# ══════════════════════════════════════════════════════════════
def load_state(path):
    if os.path.exists(path):
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    return dict(cycle=None, last_bar_time=0, cooldown=0, cycles_done=0)


def save_state(path, st):
    with open(path, "w", encoding="utf-8") as f:
        json.dump(st, f, ensure_ascii=False, indent=1)


def my_positions(symbol, magic):
    ps = mt5.positions_get(symbol=symbol) or []
    return [p for p in ps if p.magic == magic]


def cycle_pnl(positions):
    """합산 손익(달러): 수수료 포함. 없는 항목은 0."""
    tot = 0.0
    for p in positions:
        tot += float(p.profit) + float(getattr(p, "swap", 0.0))
        tot += float(getattr(p, "commission", 0.0) or 0.0)
    return tot


def total_oz(positions, si):
    return sum(float(p.volume) for p in positions) * float(si.trade_contract_size)


def avg_price(positions, si):
    oz = total_oz(positions, si)
    if oz <= 0:
        return 0.0
    return sum(float(p.price_open) * float(p.volume) * float(si.trade_contract_size)
               for p in positions) / oz


# ══════════════════════════════════════════════════════════════
# 7. 봇 본체
# ══════════════════════════════════════════════════════════════
class Bot:
    def __init__(self, cfg, preset, dry_run=False):
        self.cfg = cfg
        self.dry = dry_run
        self.magic = preset["MAGIC"]
        self.stop_usd = preset["STOP_USD"]
        self.start_balance = preset["START_BALANCE"]
        self.log = preset["LOG"]
        self.state_path = f"{self.log}_state.json"
        self.st = load_state(self.state_path)
        self.si = symbol_info(cfg["SYMBOL"])
        self.tf = TF_MAP[cfg["TIMEFRAME"]]
        self.contract = float(self.si.trade_contract_size)
        self.oz_seq = [o for o in cfg["OZ_SEQ"][: (4 if cfg["ENABLE_STEP3"] else 3)]]

    # ---------- 진단 ----------
    def print_spec(self):
        ai = mt5.account_info()
        si = self.si
        print("─" * 66)
        print(f"계좌   : {ai.login} · {ai.server} · {ai.company} · {'데모' if ai.trade_mode == mt5.ACCOUNT_TRADE_MODE_DEMO else '실계좌!!'}")
        print(f"잔고   : {ai.balance:.2f} {ai.currency} · 레버리지 1:{ai.leverage}")
        print(f"심볼   : {si.name} · 계약크기 {si.trade_contract_size} oz/랏 · 최소 {si.volume_min} / 단위 {si.volume_step}")
        print(f"         틱 {si.trade_tick_size} · 틱가치 {si.trade_tick_value} · 스탑레벨 {si.trade_stops_level} pt")
        t = mt5.symbol_info_tick(si.name)
        print(f"현재   : bid {t.bid:.2f} / ask {t.ask:.2f} · 스프레드 ${t.ask - t.bid:.2f}")
        print(f"주문당 손익 확인: 0.01랏 1달러 움직임 = ${0.01 * self.contract:.2f}  ← $1.00 이어야 정상")
        for oz in self.oz_seq:
            print(f"  {oz:>4.0f} oz → {lots_for_oz(oz, si)} 랏 · 스톱 {self.stop_usd:.0f}$ 는 평균가 대비 "
                  f"{self.stop_usd / max(oz, 1e-9):.2f}$ 움직임")
        print("─" * 66)

    # ---------- 신호 ----------
    def latest_signal(self):
        r = bars(self.cfg["SYMBOL"], self.tf, self.cfg["BARS_NEEDED"])
        if r is None or len(r) < 200:
            return None
        series = dict(close=r["close"], high=r["high"], low=r["low"], time=r["time"])
        ind = fresh_indicator(series, self.cfg)
        i = len(r) - 2                      # 0 = 진행 중인 봉 → -2 가 마지막 '마감' 봉
        sig = signal_at(ind, i, self.cfg)
        return dict(sig=sig, bar_time=int(r["time"][i]), close=float(r["close"][i]),
                    atr=float(ind["atr"][i]), rsi=float(ind["rsi"][i]),
                    up20=float(ind["up20"][i]), lo20=float(ind["lo20"][i]),
                    up60=float(ind["up60"][i]), lo60=float(ind["lo60"][i]),
                    next_bar_time=int(r["time"][i + 1]) if i + 1 < len(r) else None,
                    bars=r)

    # ---------- 보호 손절선(브로커 측) ----------
    def sync_stops(self, sleep_first=False):
        """봇이 죽어도 남는 손절선. 합산 -STOP 이 되는 가격에 각 포지션 SL 을 맞춥니다.
        (봇이 살아 있을 때는 아래 tick 검사가 먼저 닫으므로 결과는 같습니다.)"""
        cy = self.st.get("cycle")
        if not cy:
            return
        if sleep_first:
            time.sleep(0.8)
        positions = my_positions(self.cfg["SYMBOL"], self.magic)
        if not positions:
            return
        tot_oz = sum(e["oz"] for e in cy["entries"])
        avg = avg_price(positions, self.si)
        sl = avg - cy["dir"] * (self.stop_usd / max(tot_oz, 1e-9))
        if cy.get("trail_level"):
            sl = max(sl, cy["trail_level"]) if cy["dir"] > 0 else min(sl, cy["trail_level"])
        for p in positions:
            cur = float(p.sl or 0.0)
            if abs(cur - sl) < 0.05:
                continue
            set_sl(self.cfg["SYMBOL"], p, sl, self.dry)

    # ---------- 진입 ----------
    def open_cycle(self, direction, sig, spread):
        cid = int(time.time())
        oz0 = self.oz_seq[0]
        lots = lots_for_oz(oz0, self.si)
        comment = f"xau{cid}{'B' if direction > 0 else 'S'}"
        r = send_market(self.cfg["SYMBOL"], self.si, direction > 0, lots, comment, self.magic, self.dry)
        if r is None:
            return False
        atr_v = sig["atr"] if math.isfinite(sig["atr"]) else 0.0
        self.st["cycle"] = dict(
            id=cid, dir=direction, open_utc=now_utc(), open_bar_time=sig["bar_time"],
            atr=atr_v, spacing=atr_v * self.cfg["ATR_MULT"],
            entries=[dict(ticket=int(getattr(r, "order", 0)), lots=lots, oz=oz0,
                          price=float(r.price), utc=now_utc())],
            adds=0, last_add_bar_time=None, add_bar_time=None, pos_ids=[],
            be_tp=None, trail_level=None, trail_on=False,
            peak=None, max_float_loss=0.0, max_float_profit=0.0,
            spread_sum=float(spread), spread_n=1, bars_held=0,
        )
        append_row(f"{self.log}_orders.csv", ORDER_COLS, dict(
            utc=now_utc(), cycle_id=cid, action="OPEN", dir="BUY" if direction > 0 else "SELL",
            lots=lots, oz=oz0, price=r.price, spread_usd=round(spread, 3),
            atr=round(atr_v, 2), spacing_usd=round(atr_v * self.cfg["ATR_MULT"], 2),
            equity=round(mt5.account_info().equity, 2), comment=comment))
        print(f"[{now_utc()}] 진입 {'BUY' if direction > 0 else 'SELL'} {lots}랏 @ {r.price:.2f} "
              f"· ATR {atr_v:.1f} · 간격 ${atr_v * self.cfg['ATR_MULT']:.1f} · 스프레드 ${spread:.2f}")
        save_state(self.state_path, self.st)
        self.sync_stops(sleep_first=True)
        return True

    # ---------- 물타기 ----------
    def try_add(self, positions, tick):
        cy = self.st["cycle"]
        if len(cy["entries"]) >= len(self.oz_seq):
            return
        last = cy["entries"][-1]["price"]
        spacing = cy["spacing"]
        if spacing <= 0:
            return
        d = cy["dir"]
        hit = (d > 0 and tick.bid <= last - spacing) or (d < 0 and tick.ask >= last + spacing)
        if not hit:
            return
        oz = self.oz_seq[len(cy["entries"])]
        lots = lots_for_oz(oz, self.si)
        price = tick.ask if d > 0 else tick.bid
        comment = f"xau{cy['id']}A{len(cy['entries'])}"
        r = send_market(self.cfg["SYMBOL"], self.si, d > 0, lots, comment, self.magic, self.dry)
        if r is None:
            return
        cy["entries"].append(dict(ticket=int(getattr(r, "order", 0)), lots=lots, oz=oz,
                                  price=float(r.price), utc=now_utc()))
        cy["adds"] = len(cy["entries"]) - 1
        cy["add_bar_time"] = self.current_bar_time()
        # 합산 본전 지정가 재계산 → 모든 포지션 TP 동일 가격
        tot_oz = sum(e["oz"] for e in cy["entries"])
        avg = sum(e["price"] * e["oz"] for e in cy["entries"]) / tot_oz
        target = self.cfg["BE_PROFIT_USD"]
        if self.cfg["BE_PROFIT_MODE"] == "COST_PLUS":
            target = max(target, tot_oz * self.cfg["COST_PER_OZ"] + 0.5)
        be = avg + d * (target / tot_oz)
        cy["be_tp"] = be
        cy["avg_entry"] = avg
        if not self.dry:
            time.sleep(0.8)
        for p in my_positions(self.cfg["SYMBOL"], self.magic):
            set_tp(self.cfg["SYMBOL"], p, be, self.dry)
        append_row(f"{self.log}_orders.csv", ORDER_COLS, dict(
            utc=now_utc(), cycle_id=cy["id"], action="ADD", dir="BUY" if d > 0 else "SELL",
            lots=lots, oz=oz, price=r.price, spread_usd=round(tick.ask - tick.bid, 3),
            atr=round(cy["atr"], 2), spacing_usd=round(spacing, 2), be_tp=round(be, 2),
            equity=round(mt5.account_info().equity, 2), comment=comment))
        print(f"[{now_utc()}] 물타기 {len(cy['entries'])}차 {lots}랏 @ {r.price:.2f} · 합산본전 TP ${be:.2f}")
        save_state(self.state_path, self.st)
        self.sync_stops(sleep_first=True)

    # ---------- 트레일링 ----------
    def update_trail(self, positions, tick):
        cy = self.st["cycle"]
        if len(positions) != 1 or cy["adds"] > 0:
            return
        p = positions[0]
        d = cy["dir"]
        avg = avg_price(positions, self.si)
        fav = tick.bid if d > 0 else tick.ask
        move = (fav - avg) if d > 0 else (avg - fav)
        if not cy["trail_on"] and move >= self.cfg["TRAIL_TRIGGER_PRICE"]:
            cy["trail_on"] = True
            cy["peak"] = fav
            print(f"[{now_utc()}] 트레일링 시작 (유리한 움직임 ${move:.2f})")
        if not cy["trail_on"]:
            return
        if d > 0:
            cy["peak"] = max(cy["peak"] or fav, fav)
            lvl = max(cy["peak"] - self.cfg["TRAIL_ATR_MULT"] * cy["atr"],
                      avg + self.cfg["TRAIL_LOCK_PRICE"])
        else:
            cy["peak"] = min(cy["peak"] or fav, fav)
            lvl = min(cy["peak"] + self.cfg["TRAIL_ATR_MULT"] * cy["atr"],
                      avg - self.cfg["TRAIL_LOCK_PRICE"])
        cur = float(p.sl or 0.0)
        better = (d > 0 and lvl > cur + 1e-9) or (d < 0 and (cur == 0 or lvl < cur - 1e-9))
        if better:
            if set_sl(self.cfg["SYMBOL"], p, lvl, self.dry):
                cy["trail_level"] = lvl
            else:
                print(f"  [알림] 트레일 SL 변경 거부됨(stop level) — ${lvl:.2f}")

    # ---------- 청산 ----------
    def close_cycle(self, positions, reason, note=""):
        cy = self.st["cycle"]
        if cy is None:
            return
        entry_price = avg_price(positions, self.si) if positions else cy.get("avg_entry", 0.0)
        for p in positions:
            close_position(self.cfg["SYMBOL"], self.si, p, f"xau{cy['id']}X", self.magic, self.dry)
        time.sleep(0.6)
        t0 = datetime.fromisoformat(cy["open_utc"]).replace(tzinfo=timezone.utc) - timedelta(days=1)
        deals = mt5.history_deals_get(t0, datetime.now(timezone.utc) + timedelta(hours=1)) or []
        ids = {p.ticket for p in positions} or set(cy.get("pos_ids") or [])
        gross = swap = comm = 0.0
        for dl in deals:
            if dl.position_id in ids:
                gross += float(dl.profit)
                swap += float(dl.swap)
                comm += float(dl.commission)
        ai = mt5.account_info()
        append_row(f"{self.log}_cycles.csv", CYCLE_COLS, dict(
            cycle_id=cy["id"], dir="BUY" if cy["dir"] > 0 else "SELL", open_utc=cy["open_utc"],
            close_utc=now_utc(), bars_held=cy.get("bars_held", ""), adds=cy["adds"],
            max_lots=sum(e["lots"] for e in cy["entries"]), atr_signal=round(cy["atr"], 2),
            spacing_usd=round(cy["spacing"], 2), avg_entry=round(entry_price, 2),
            exit_reason=reason, gross_pnl=round(gross, 2), swap=round(swap, 2),
            commission=round(comm, 2), net_pnl=round(gross + swap + comm, 2),
            be_tp="" if cy["be_tp"] is None else round(cy["be_tp"], 2),
            be_same_bar=self._be_same_bar(cy),
            max_float_loss=round(cy["max_float_loss"], 2),
            max_float_profit=round(cy["max_float_profit"], 2),
            avg_spread=round(cy["spread_sum"] / max(cy["spread_n"], 1), 3),
            equity_after=round(ai.equity, 2), note=note))
        print(f"[{now_utc()}] 청산 {reason} · 손익 ${gross + swap + comm:+.2f} · {cy['adds']}회 물타기")
        self.st["cycle"] = None
        self.st["cycles_done"] = self.st.get("cycles_done", 0) + 1
        self.st["cooldown"] = self.cfg["COOLDOWN_BARS"]
        save_state(self.state_path, self.st)

    def _be_same_bar(self, cy):
        """마지막 물타기가 난 H4 봉 안에서 본전 청산이 됐는지 (100회 검증의 핵심 항목)."""
        if cy.get("adds", 0) == 0 or cy.get("add_bar_time") is None:
            return ""
        try:
            r = bars(self.cfg["SYMBOL"], self.tf, 3)
            now_bar = int(r["time"][-1]) if r is not None else None
        except Exception:
            now_bar = None
        if now_bar is None:
            return ""
        return "예" if now_bar == int(cy["add_bar_time"]) else "아니오"

    def current_bar_time(self):
        r = bars(self.cfg["SYMBOL"], self.tf, 3)
        return int(r["time"][-1]) if r is not None else None

    def save_throttled(self, every=30):
        """매 틱 저장하면 파일이 조각나므로 30초에 한 번만 기록."""
        now = time.time()
        if now - getattr(self, "_last_save", 0.0) >= every:
            save_state(self.state_path, self.st)
            self._last_save = now

    # ---------- 한 바퀴 ----------
    def step(self):
        symbol = self.cfg["SYMBOL"]
        tick = mt5.symbol_info_tick(symbol)
        si = mt5.symbol_info(symbol)
        spread = tick.ask - tick.bid
        positions = my_positions(symbol, self.magic)
        cy = self.st["cycle"]

        # 상태 파일과 실제 포지션이 어긋나면 사람이 봐야 함
        if cy is None and positions:
            print("[경고] 이 봇의 포지션이 있는데 상태 파일이 없습니다. 데모에서 직접 정리한 뒤 다시 켜세요.")
            return
        if cy is not None and not positions:
            print("[정보] 포지션이 이미 청산됐습니다(지정가/손절). 기록만 남깁니다.")
            self.close_cycle([], "EXTERNAL")
            return

        # 새 봉 감지
        r = bars(symbol, self.tf, 3)
        new_bar = False
        if r is not None and len(r) >= 2:
            bar_time = int(r["time"][len(r) - 2])
            if bar_time > self.st.get("last_bar_time", 0):
                self.st["last_bar_time"] = bar_time
                new_bar = True

        if cy is not None:
            cy["pos_ids"] = [int(p.ticket) for p in positions]
            # ① 최후 손절 (매 틱)
            pnl = cycle_pnl(positions)
            cy["max_float_loss"] = min(cy["max_float_loss"], pnl)
            cy["max_float_profit"] = max(cy["max_float_profit"], pnl)
            cy["spread_sum"] = cy.get("spread_sum", 0.0) + spread
            cy["spread_n"] = cy.get("spread_n", 0) + 1
            if pnl <= -self.stop_usd:
                self.close_cycle(positions, "STOP", f"합산손실 ${pnl:.2f} ≤ -{self.stop_usd:.0f}")
                return
            # ② 시간 청산 (봉 마감)
            if new_bar:
                cy["bars_held"] = cy.get("bars_held", 0) + 1
                if cy["bars_held"] > self.cfg["MAX_HOLD_BARS"]:
                    self.close_cycle(positions, "TIME", f"{cy['bars_held']}봉 경과")
                    return
            # ③ 물타기
            self.try_add(positions, tick)
            # ④ 트레일링
            self.update_trail(positions, tick)
            self.save_throttled()
            return

        # ⑤ 신규 신호
        if not new_bar:
            return
        if self.st.get("cooldown", 0) > 0:
            self.st["cooldown"] -= 1
            save_state(self.state_path, self.st)
            return
        sig = self.latest_signal()
        if sig is None or sig["sig"] == 0:
            return
        if not math.isfinite(sig["atr"]) or sig["atr"] <= 0:
            print("[건너뜀] ATR 계산 불가")
            return
        if spread > self.cfg["MAX_SPREAD_USD"]:
            print(f"[건너뜀] 스프레드 ${spread:.2f} > ${self.cfg['MAX_SPREAD_USD']:.2f} — 신호는 있었지만 진입 안 함")
            append_row(f"{self.log}_orders.csv", ORDER_COLS, dict(
                utc=now_utc(), action="SKIP_SPREAD", dir="BUY" if sig["sig"] > 0 else "SELL",
                spread_usd=round(spread, 3), atr=round(sig["atr"], 2), comment="spread"))
            return
        self.open_cycle(sig["sig"], sig, spread)

    def run(self):
        print(f"=== XAUUSD 데모 봇 시작 (preset={self.cfg['PRESET']}, "
              f"{'주문 없음' if self.dry else '데모 주문 실행'}) ===")
        self.print_spec()
        self.st["last_bar_time"] = self.st.get("last_bar_time", 0)
        last_beat = 0
        while True:
            try:
                if not mt5.terminal_info() or not mt5.terminal_info().connected:
                    print("[경고] MT5 연결 끊김 — 재접속 시도")
                    mt5.shutdown()
                    connect()
                self.step()
                if time.time() - last_beat > 600:
                    ai = mt5.account_info()
                    cy = self.st.get("cycle")
                    print(f"[{now_utc()}] 살아 있음 · 잔고 {ai.balance:.2f} · 자산 {ai.equity:.2f} · "
                          f"{'사이클 진행중 (물타기 %d회)' % cy['adds'] if cy else '대기중'} · "
                          f"완료 {self.st.get('cycles_done', 0)}사이클")
                    last_beat = time.time()
            except KeyboardInterrupt:
                print("\n중단합니다. (열린 포지션은 그대로 남습니다 — 데모에서 직접 확인하세요)")
                break
            except Exception as e:                    # 어떤 오류도 봇이 죽지 않게
                print(f"[오류] {e}")
            time.sleep(self.cfg["POLL_SEC"])


# ══════════════════════════════════════════════════════════════
# 8. CSV 재현 확인 (MT5 없이 신호만 검사)
# ══════════════════════════════════════════════════════════════
def check_csv(path, cfg=CFG):
    import csv as _csv
    t, h, l, c = [], [], [], []
    with open(path, encoding="utf-8") as f:
        rd = _csv.DictReader(f)
        for row in rd:
            key = {k.strip().lower(): k for k in row}
            tcol = key.get("datetime") or key.get("time") or key.get("date") or list(row)[0]
            hcol = key.get("high") or key.get("<high>") or key.get("high") or list(row)[2]
            lcol = key.get("low") or list(row)[3]
            ccol = key.get("close") or list(row)[4]
            t.append(row[tcol])
            h.append(float(row[hcol])); l.append(float(row[lcol])); c.append(float(row[ccol]))
    if not t:
        print("빈 파일"); return
    h, l, c = map(lambda x: np.array(x, dtype=float), (h, l, c))
    sig = signals_all(h, l, c, cfg)
    nb, ns = int((sig > 0).sum()), int((sig < 0).sum())
    print(f"봉 {len(t)}개 ({t[0]} ~ {t[-1]}) · 매수신호 {nb} · 매도신호 {ns} · 합계 {nb + ns}")
    print("마지막 6개 신호:")
    for i in np.where(sig != 0)[0][-6:]:
        print(f"  {t[i]}  {'BUY ' if sig[i] > 0 else 'SELL'}")


# ══════════════════════════════════════════════════════════════
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--preset", default=CFG["PRESET"], choices=list(PRESETS))
    ap.add_argument("--diagnose", action="store_true", help="접속·심볼·스프레드만 점검(주문 없음)")
    ap.add_argument("--dry-run", action="store_true", help="신호·판단만 출력(주문 없음)")
    ap.add_argument("--check-csv", metavar="CSV", help="CSV 봉 데이터로 신호 재현 확인")
    a = ap.parse_args()

    cfg = dict(CFG)
    cfg["PRESET"] = a.preset

    if a.check_csv:
        check_csv(a.check_csv, cfg)
        return

    connect(dry_run=a.dry_run or a.diagnose)
    ai = require_demo()                       # ★ 데모가 아니면 여기서 종료
    bot = Bot(cfg, PRESETS[a.preset], dry_run=a.dry_run or a.diagnose)

    if a.diagnose:
        bot.print_spec()
        sig = bot.latest_signal()
        if sig:
            print(f"마지막 마감봉 신호: {sig['sig']:+d} · 종가 {sig['close']:.2f} · RSI {sig['rsi']:.1f} · "
                  f"ATR {sig['atr']:.2f} · 간격 ${sig['atr'] * cfg['ATR_MULT']:.2f}")
            print(f"  BB20 상/하 {sig['up20']:.2f} / {sig['lo20']:.2f} · BB60 상/하 {sig['up60']:.2f} / {sig['lo60']:.2f}")
        mt5.shutdown()
        return

    bot.run()


if __name__ == "__main__":
    main()
