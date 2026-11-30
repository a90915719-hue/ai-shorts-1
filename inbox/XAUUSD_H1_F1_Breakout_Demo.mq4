//+------------------------------------------------------------------+
//| XAUUSD_H1_F1_Breakout_Demo.mq4                                   |
//| 김비서(Pickle AI) · 2026-11-30 · EC 선물사 MT4 데모(모의) 전용    |
//| 원본: inbox/xauusd_h1_f1_bot.py (MT5 파이썬 판) 과 '같은 로직'     |
//+------------------------------------------------------------------+
#property copyright "김비서 (Pickle AI) - DEMO ONLY"
#property version   "1.00"
#property strict

//==================================================================
//  쓰는 법 (MT4)
//   1) MT4 → 파일 → 데이터 폴더 열기 → MQL4 → Experts 폴더에 이 파일 복사
//   2) MetaEditor 에서 이 파일을 열고 F7 (컴파일) — 오류 0 이어야 합니다
//   3) XAUUSD H1 차트에 끌어다 놓고 "자동매매 허용" 체크
//   4) 입력값 중 매직넘버만 바꿔 붙입니다
//        1호기 : 매직 520001      2호기 : 매직 520002
//   5) 로그 CSV 는  MT4 → 파일 → 데이터 폴더 열기 → MQL4 → Files 안에
//        xauusd_h1_f1_demo_<매직>_orders.csv / _cycles.csv 로 쌓입니다
//
//  로직 (xauusd_h1_f1_bot.py 와 동일 — 4시간봉 EA 와 완전히 별개)
//    · H1 · 볼린저(30, 2.0) / ATR(14) / ADX(14)
//    · 직전 봉은 밴드 안, 이번 마감봉이 상단을 위로 통과 → 다음 봉 시작에 매수
//                              하단을 아래로 통과 → 다음 봉 시작에 매도
//    · ADX(14) < 30 일 때만 진입 (과열된 추세 끝을 사지 않음)
//    · 0.01랏 단발 고정 · 물타기 없음 · 동시 1포지션
//    · 손절 = 진입 시 ATR x 2.0 (이후 불변)
//    · 트레일링 = +1.0 ATR 이익에서 활성 → 고점 -1.5 ATR 되돌림에 청산, 최소 +0.5 ATR 잠금
//    · H1 240봉(10일) 경과 시 종가 청산
//
//  ⚠️ 이 EA 는 데모(모의) 계좌 전용입니다. OnInit 에서 계좌 종류를 확인하고
//     실계좌면 스스로 종료합니다. 그 검사(IsDemo)를 지우거나 우회하지 마세요.
//==================================================================

//============================== 입력 ==============================
input int    InpMagic         = 520001;   // 매직넘버 (1호기 520001 / 2호기 520002)
input double InpLot           = 0.01;     // 랏 (단발 고정, 계약 100oz/랏 = 1oz)
input double InpMaxSpread     = 0.40;     // 최대 스프레드 ($/oz = 가격 단위)
input int    InpBBPeriod      = 30;       // 볼린저 기간
input double InpBBK           = 2.0;      // 볼린저 배수
input int    InpATRPeriod     = 14;       // ATR 기간
input int    InpADXPeriod     = 14;       // ADX 기간
input double InpADXMax        = 30.0;     // ADX 가 이 값보다 작을 때만 진입
input double InpATRSL         = 2.0;      // 손절 = ATR x 2.0
input double InpTrailTrigger  = 1.0;      // +1.0 ATR 에서 트레일링 활성
input double InpTrailATR      = 1.5;      // 고점에서 1.5 ATR 되돌림에 청산
input double InpTrailLock     = 0.5;      // 최소 +0.5 ATR 잠금
input int    InpMaxHoldBars   = 240;      // 시간청산: H1 봉 240개(10일)
input int    InpEntryMaxLagMin= 10;       // 봉 마감 후 이 시간(분) 안에만 진입
input int    InpSlippage      = 30;       // 허용 슬리피지(포인트)
input bool   InpWriteCSV      = true;     // 주문/사이클 CSV 로그 남기기
input bool   InpShowComment   = true;     // 차트 좌상단에 상태 표시

//============================== 전역 ==============================
double   g_contractSize = 100.0;
double   g_lotMin       = 0.01;
double   g_lotStep      = 0.01;
int      g_digits       = 2;
double   g_point        = 0.01;
double   g_stopLevel    = 0.0;
string   g_prefix       = "";
datetime g_lastBar      = 0;
bool     g_warned       = false;
int      g_lastLogSec   = 0;
int      g_lastSaveSec  = 0;

struct TradeState
{
   bool     active;        // 포지션 관리 중인가
   int      id;            // 거래 번호 = 신호 봉 시각
   int      dir;           // +1 매수 / -1 매도
   double   entry;         // 체결가
   double   atr;           // 신호 봉 ATR (진입 후 고정)
   double   sl;            // 현재 브로커 손절가
   bool     trailOn;       // 트레일링 활성 여부
   double   peak;          // 직전 봉까지의 고점(롱)/저점(숏)
   double   trailLevel;    // 트레일 청산선
   datetime entryBar;      // 신호 봉 시각 (보유 봉 수 계산 기준)
   double   maxFloatLoss;
   double   maxFloatProfit;
};

TradeState g_tr;

//============================== 도구 =============================
string DirectionText(int d)
{
   if(d > 0) return("BUY");
   if(d < 0) return("SELL");
   return("-");
}

bool ValidNum(double v)
{
   if(v != v) return(false);
   if(v <= 0.0) return(false);
   if(v >= EMPTY_VALUE) return(false);
   return(true);
}

double SpreadNow()
{
   return(MarketInfo(Symbol(), MODE_ASK) - MarketInfo(Symbol(), MODE_BID));
}

double EquityNow()
{
   return(AccountEquity());
}

string BarText(datetime t)
{
   if(t <= 0) return("-");
   return(TimeToString(t, TIME_DATE | TIME_MINUTES));
}

void LoadSymbolSpecs()
{
   g_contractSize = MarketInfo(Symbol(), MODE_LOTSIZE);
   if(!ValidNum(g_contractSize)) g_contractSize = 100.0;
   g_lotMin  = MarketInfo(Symbol(), MODE_MINLOT);
   if(!ValidNum(g_lotMin)) g_lotMin = 0.01;
   g_lotStep = MarketInfo(Symbol(), MODE_LOTSTEP);
   if(!ValidNum(g_lotStep)) g_lotStep = 0.01;
   g_digits = (int)MarketInfo(Symbol(), MODE_DIGITS);
   if(g_digits <= 0) g_digits = (int)Digits;
   if(g_digits <= 0) g_digits = 2;
   g_point = Point;
   if(!ValidNum(g_point)) g_point = MathPow(10.0, -g_digits);
   g_stopLevel = MarketInfo(Symbol(), MODE_STOPLEVEL) * g_point;
   if(g_stopLevel < 0.0) g_stopLevel = 0.0;
}

int CollectTickets(int &tickets[])
{
   ArrayResize(tickets, 0);
   int total = OrdersTotal();
   for(int i = 0; i < total; i++)
   {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_TRADES)) continue;
      if(OrderSymbol() != Symbol()) continue;
      if(OrderMagicNumber() != InpMagic) continue;
      if(OrderType() > OP_SELL) continue;
      int n = ArraySize(tickets);
      ArrayResize(tickets, n + 1);
      tickets[n] = OrderTicket();
   }
   return(ArraySize(tickets));
}

int CountMyPositions()
{
   int n = 0;
   int total = OrdersTotal();
   for(int i = 0; i < total; i++)
   {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_TRADES)) continue;
      if(OrderSymbol() != Symbol()) continue;
      if(OrderMagicNumber() != InpMagic) continue;
      if(OrderType() > OP_SELL) continue;
      n++;
   }
   return(n);
}

double CyclePnL()
{
   double pnl = 0.0;
   int total = OrdersTotal();
   for(int i = 0; i < total; i++)
   {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_TRADES)) continue;
      if(OrderSymbol() != Symbol()) continue;
      if(OrderMagicNumber() != InpMagic) continue;
      if(OrderType() > OP_SELL) continue;
      pnl += OrderProfit() + OrderSwap() + OrderCommission();
   }
   return(pnl);
}

// 방금 닫힌 거래의 실제 손익(계정 이력에서 되짚기). 없으면 count=0
double RealizedPnL(datetime since, int &count)
{
   double pnl = 0.0;
   count = 0;
   int total = OrdersHistoryTotal();
   for(int i = 0; i < total; i++)
   {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_HISTORY)) continue;
      if(OrderSymbol() != Symbol()) continue;
      if(OrderMagicNumber() != InpMagic) continue;
      if(OrderCloseTime() < since) continue;
      pnl += OrderProfit() + OrderSwap() + OrderCommission();
      count++;
   }
   return(pnl);
}

int BarsHeld()
{
   if(g_tr.entryBar <= 0) return(0);
   int sh = iBarShift(NULL, PERIOD_H1, g_tr.entryBar, false);
   if(sh < 0) return(0);
   int held = sh - 1;
   if(held < 0) held = 0;
   return(held);
}

// 마감봉(shift) 기준 신호: +1 매수 / -1 매도 / 0 없음
int SignalAt(int shift)
{
   if(shift < 2) return(0);
   int need = InpBBPeriod + InpADXPeriod + 20;
   if(iBars(NULL, PERIOD_H1) < need)
   {
      if(!g_warned)
      {
         g_warned = true;
         Print("[대기] H1 봉이 ", need, "개보다 적습니다(현재 ", iBars(NULL, PERIOD_H1), "). 차트를 스크롤해 과거 데이터를 받아 두세요.");
      }
      return(0);
   }

   double up1 = iBands(NULL, PERIOD_H1, InpBBPeriod, InpBBK, 0, PRICE_CLOSE, MODE_UPPER, shift);
   double lo1 = iBands(NULL, PERIOD_H1, InpBBPeriod, InpBBK, 0, PRICE_CLOSE, MODE_LOWER, shift);
   double up2 = iBands(NULL, PERIOD_H1, InpBBPeriod, InpBBK, 0, PRICE_CLOSE, MODE_UPPER, shift + 1);
   double lo2 = iBands(NULL, PERIOD_H1, InpBBPeriod, InpBBK, 0, PRICE_CLOSE, MODE_LOWER, shift + 1);
   if(!ValidNum(up1) || !ValidNum(lo1) || !ValidNum(up2) || !ValidNum(lo2)) return(0);

   double c1 = iClose(NULL, PERIOD_H1, shift);
   double c2 = iClose(NULL, PERIOD_H1, shift + 1);
   if(!ValidNum(c1) || !ValidNum(c2)) return(0);

   int s = 0;
   if(c2 <= up2 && c1 > up1) s = 1;
   if(c2 >= lo2 && c1 < lo1) s = -1;
   if(s == 0) return(0);

   double adx = iADX(NULL, PERIOD_H1, InpADXPeriod, PRICE_CLOSE, MODE_MAIN, shift);
   if(!ValidNum(adx)) return(0);
   if(adx >= InpADXMax) return(0);
   return(s);
}

double ATRAt(int shift)
{
   double a = iATR(NULL, PERIOD_H1, InpATRPeriod, shift);
   if(!ValidNum(a)) return(0.0);
   return(a);
}

//============================== 상태 저장 =========================
void SetGV(string key, double v)
{
   GlobalVariableSet(g_prefix + key, v);
}

double GetGV(string key)
{
   string name = g_prefix + key;
   if(!GlobalVariableCheck(name)) return(0.0);
   return(GlobalVariableGet(name));
}

void ResetTrade()
{
   g_tr.active = false;
   g_tr.id = 0;
   g_tr.dir = 0;
   g_tr.entry = 0.0;
   g_tr.atr = 0.0;
   g_tr.sl = 0.0;
   g_tr.trailOn = false;
   g_tr.peak = 0.0;
   g_tr.trailLevel = 0.0;
   g_tr.entryBar = 0;
   g_tr.maxFloatLoss = 0.0;
   g_tr.maxFloatProfit = 0.0;
}

void SaveState()
{
   if(!g_tr.active) return;
   SetGV("active", 1.0);
   SetGV("id", (double)g_tr.id);
   SetGV("dir", (double)g_tr.dir);
   SetGV("entry", g_tr.entry);
   SetGV("atr", g_tr.atr);
   SetGV("sl", g_tr.sl);
   SetGV("trailon", g_tr.trailOn ? 1.0 : 0.0);
   SetGV("peak", g_tr.peak);
   SetGV("trail", g_tr.trailLevel);
   SetGV("entrybar", (double)g_tr.entryBar);
   SetGV("maxloss", g_tr.maxFloatLoss);
   SetGV("maxprofit", g_tr.maxFloatProfit);
}

bool LoadState()
{
   if(GetGV("active") < 0.5) return(false);
   ResetTrade();
   g_tr.active = true;
   g_tr.id = (int)GetGV("id");
   g_tr.dir = (int)GetGV("dir");
   g_tr.entry = GetGV("entry");
   g_tr.atr = GetGV("atr");
   g_tr.sl = GetGV("sl");
   g_tr.trailOn = (GetGV("trailon") > 0.5);
   g_tr.peak = GetGV("peak");
   g_tr.trailLevel = GetGV("trail");
   g_tr.entryBar = (datetime)GetGV("entrybar");
   g_tr.maxFloatLoss = GetGV("maxloss");
   g_tr.maxFloatProfit = GetGV("maxprofit");
   return(true);
}

void DeleteState()
{
   string keys[12];
   keys[0]  = "active";
   keys[1]  = "id";
   keys[2]  = "dir";
   keys[3]  = "entry";
   keys[4]  = "atr";
   keys[5]  = "sl";
   keys[6]  = "trailon";
   keys[7]  = "peak";
   keys[8]  = "trail";
   keys[9]  = "entrybar";
   keys[10] = "maxloss";
   keys[11] = "maxprofit";
   for(int i = 0; i < 12; i++)
   {
      string name = g_prefix + keys[i];
      if(GlobalVariableCheck(name)) GlobalVariableDel(name);
   }
}

void SaveStateThrottled()
{
   int now = (int)TimeCurrent();
   if(now - g_lastSaveSec < 30) return;
   g_lastSaveSec = now;
   SaveState();
}

//============================== 로그 =============================
void LogErrorThrottled(string msg)
{
   int now = (int)TimeCurrent();
   if(now - g_lastLogSec < 60) return;
   g_lastLogSec = now;
   Print(msg, " err=", GetLastError());
}

void AppendLine(string file, string header, string line)
{
   if(!InpWriteCSV) return;
   int h = FileOpen(file, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(h == INVALID_HANDLE)
   {
      LogErrorThrottled("[경고] 로그 파일을 열지 못했습니다: " + file);
      return;
   }
   FileSeek(h, 0, SEEK_END);
   if(FileTell(h) == 0) FileWriteString(h, header + "\r\n");
   FileWriteString(h, line + "\r\n");
   FileClose(h);
}

string LogFileName(string tail)
{
   return("xauusd_h1_f1_demo_" + IntegerToString(InpMagic) + "_" + tail + ".csv");
}

void LogOrder(string action, int dir, double lots, double price, double spread,
              double atr, double adx, string cmt)
{
   string header = "srv_time,trade_id,action,dir,lots,oz,price,spread_usd,atr,adx,sl,equity,comment";
   string line = TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS) + ","
                 + IntegerToString(g_tr.id) + ","
                 + action + ","
                 + DirectionText(dir) + ","
                 + DoubleToString(lots, 2) + ","
                 + DoubleToString(lots * g_contractSize, 2) + ","
                 + DoubleToString(price, g_digits) + ","
                 + DoubleToString(spread, 2) + ","
                 + DoubleToString(atr, 2) + ","
                 + DoubleToString(adx, 1) + ","
                 + DoubleToString(g_tr.sl, g_digits) + ","
                 + DoubleToString(EquityNow(), 2) + ","
                 + cmt;
   AppendLine(LogFileName("orders"), header, line);
}

void LogCycle(string reason, string note, double pnl, double exitPrice)
{
   string header = "trade_id,dir,open_bar,close_srv,bars_held,entry,exit,exit_reason,atr_signal,sl_price,trail_lvl,pnl_realized,max_float_loss,max_float_profit,equity_after,note";
   string line = IntegerToString(g_tr.id) + ","
                 + DirectionText(g_tr.dir) + ","
                 + BarText(g_tr.entryBar) + ","
                 + TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS) + ","
                 + IntegerToString(BarsHeld()) + ","
                 + DoubleToString(g_tr.entry, g_digits) + ","
                 + DoubleToString(exitPrice, g_digits) + ","
                 + reason + ","
                 + DoubleToString(g_tr.atr, 2) + ","
                 + DoubleToString(g_tr.sl, g_digits) + ","
                 + DoubleToString(g_tr.trailLevel, g_digits) + ","
                 + DoubleToString(pnl, 2) + ","
                 + DoubleToString(g_tr.maxFloatLoss, 2) + ","
                 + DoubleToString(g_tr.maxFloatProfit, 2) + ","
                 + DoubleToString(EquityNow(), 2) + ","
                 + note;
   AppendLine(LogFileName("cycles"), header, line);
}

//============================== 진입 / 트레일 / 청산 ===============
void ApplyTrailStop(double lvl)
{
   int tickets[];
   int n = CollectTickets(tickets);
   if(n <= 0) return;
   double sl = NormalizeDouble(lvl, g_digits);
   double bid = MarketInfo(Symbol(), MODE_BID);
   double ask = MarketInfo(Symbol(), MODE_ASK);
   if(g_tr.dir > 0 && sl >= bid - g_stopLevel) return;
   if(g_tr.dir < 0 && sl <= ask + g_stopLevel) return;

   for(int i = 0; i < n; i++)
   {
      if(!OrderSelect(tickets[i], SELECT_BY_TICKET, MODE_TRADES)) continue;
      double curSl = OrderStopLoss();
      bool better = false;
      if(g_tr.dir > 0 && (curSl == 0.0 || sl > curSl + 0.001)) better = true;
      if(g_tr.dir < 0 && (curSl == 0.0 || sl < curSl - 0.001)) better = true;
      if(!better) continue;
      if(OrderModify(tickets[i], OrderOpenPrice(), sl, OrderTakeProfit(), 0, clrNONE))
         g_tr.sl = sl;
      else
         LogErrorThrottled("[오류] 트레일 손절 변경 실패 #" + IntegerToString(tickets[i]));
   }
}

// 포지션 전량 시장가 청산 + 사이클 로그
void CloseTrade(string reason, string note)
{
   int tickets[];
   int n = CollectTickets(tickets);
   double pnlFloat = CyclePnL();
   double exitPrice = 0.0;
   for(int i = 0; i < n; i++)
   {
      if(!OrderSelect(tickets[i], SELECT_BY_TICKET, MODE_TRADES)) continue;
      RefreshRates();
      double price = (OrderType() == OP_BUY) ? MarketInfo(Symbol(), MODE_BID) : MarketInfo(Symbol(), MODE_ASK);
      exitPrice = price;
      if(!OrderClose(tickets[i], OrderLots(), price, InpSlippage, clrWhite))
         Print("[오류] 청산 실패 #", tickets[i], " err=", GetLastError());
   }
   int cnt = 0;
   double pnlReal = RealizedPnL(TimeCurrent() - 3600, cnt);
   double pnl = (cnt > 0) ? pnlReal : pnlFloat;
   LogCycle(reason, note, pnl, exitPrice);
   Print("[청산] ", reason, " · 손익 $", DoubleToString(pnl, 2),
         " · ", IntegerToString(BarsHeld()), "봉 보유 · ", note);
   DeleteState();
   ResetTrade();
}

// fav = 직전까지의 고점(롱)/저점(숏) 또는 방금 마감된 봉의 고점/저점
void TrailCheck(double fav)
{
   if(!g_tr.active) return;
   double a = g_tr.atr;
   if(a <= 0.0) return;

   if(!g_tr.trailOn)
   {
      if(g_tr.dir * (fav - g_tr.entry) >= InpTrailTrigger * a)
      {
         g_tr.trailOn = true;
         g_tr.peak = fav;
         Print("[트레일링 활성] 유리한 움직임 $", DoubleToString(g_tr.dir * (fav - g_tr.entry), 2),
               " ≥ ", DoubleToString(InpTrailTrigger * a, 2));
      }
   }
   if(!g_tr.trailOn) return;

   double lvl = 0.0;
   if(g_tr.dir > 0) lvl = MathMax(g_tr.peak - InpTrailATR * a, g_tr.entry + InpTrailLock * a);
   else             lvl = MathMin(g_tr.peak + InpTrailATR * a, g_tr.entry - InpTrailLock * a);
   g_tr.trailLevel = lvl;

   double cur = (g_tr.dir > 0) ? MarketInfo(Symbol(), MODE_BID) : MarketInfo(Symbol(), MODE_ASK);
   if(g_tr.dir > 0 && cur <= lvl)
   {
      CloseTrade("TRAIL", "price passed trail " + DoubleToString(lvl, g_digits));
      return;
   }
   if(g_tr.dir < 0 && cur >= lvl)
   {
      CloseTrade("TRAIL", "price passed trail " + DoubleToString(lvl, g_digits));
      return;
   }
   ApplyTrailStop(lvl);
}

// 신호 봉 시각을 거래 번호로 쓰는 단발 진입
bool OpenTrade(int dir, double atrVal, double adxVal, double spread)
{
   RefreshRates();
   double price = (dir > 0) ? MarketInfo(Symbol(), MODE_ASK) : MarketInfo(Symbol(), MODE_BID);
   double slDist = InpATRSL * atrVal;
   double sl = NormalizeDouble(price - dir * slDist, g_digits);
   int id = (int)iTime(NULL, PERIOD_H1, 1);
   string cmt = StringConcatenate("f1", id, (dir > 0) ? "B" : "S");
   color clr = clrNONE;
   if(dir > 0) clr = clrDodgerBlue;
   else        clr = clrOrangeRed;

   int ticket = OrderSend(Symbol(), (dir > 0) ? OP_BUY : OP_SELL, InpLot, price,
                          InpSlippage, sl, 0.0, cmt, InpMagic, 0, clr);
   if(ticket < 0)
   {
      // 브로커가 손절가를 거부(130/131)하면 손절 없이 진입하고 이어서 손절을 붙입니다
      int err = GetLastError();
      if(err == 130 || err == 131)
      {
         Print("[알림] 손절가가 브로커 허용범위를 벗어나 손절 없이 진입합니다 (err=", err, ")");
         ticket = OrderSend(Symbol(), (dir > 0) ? OP_BUY : OP_SELL, InpLot, price,
                            InpSlippage, 0.0, 0.0, cmt, InpMagic, 0, clr);
      }
   }
   if(ticket < 0)
   {
      Print("[오류] 진입 주문 실패 err=", GetLastError(), " (손절 ", DoubleToString(sl, g_digits),
            " · 스프레드 $", DoubleToString(spread, 2), ")");
      return(false);
   }

   double fill = price;
   if(OrderSelect(ticket, SELECT_BY_TICKET, MODE_TRADES)) fill = OrderOpenPrice();
   double sl2 = NormalizeDouble(fill - dir * slDist, g_digits);

   ResetTrade();
   g_tr.active = true;
   g_tr.id = id;
   g_tr.dir = dir;
   g_tr.entry = fill;
   g_tr.atr = atrVal;
   g_tr.sl = sl2;
   g_tr.trailOn = false;
   g_tr.peak = fill;
   g_tr.trailLevel = 0.0;
   g_tr.entryBar = iTime(NULL, PERIOD_H1, 1);
   g_tr.maxFloatLoss = 0.0;
   g_tr.maxFloatProfit = 0.0;
   g_warned = false;

   // 실제 체결가 기준으로 손절 재설정
   if(ticket >= 0 && OrderSelect(ticket, SELECT_BY_TICKET, MODE_TRADES))
   {
      if(MathAbs(OrderStopLoss() - sl2) > 0.05)
      {
         if(!OrderModify(ticket, OrderOpenPrice(), sl2, OrderTakeProfit(), 0, clrNONE))
            LogErrorThrottled("[오류] 체결가 기준 손절 설정 실패");
      }
   }

   SaveState();
   LogOrder("OPEN", dir, InpLot, fill, spread, atrVal, adxVal, cmt);
   Print("[진입] ", DirectionText(dir), " ", DoubleToString(InpLot, 2), "랏 @ ",
         DoubleToString(fill, g_digits), " · ATR ", DoubleToString(atrVal, 2),
         " · SL ", DoubleToString(sl2, g_digits), " · ADX ", DoubleToString(adxVal, 1),
         " · 스프레드 $", DoubleToString(spread, 2));

   // 진입 봉에서의 트레일 활성 검사 — 엔진은 '신호 봉'의 고점/저점으로 판단합니다
   double sigFav = (dir > 0) ? iHigh(NULL, PERIOD_H1, 1) : iLow(NULL, PERIOD_H1, 1);
   if(ValidNum(sigFav)) TrailCheck(sigFav);
   SaveState();
   return(true);
}

// 봇 밖에서 닫힌 경우(브로커 손절·트레일선·수동) — 기록만 남기고 상태를 비웁니다
void FinalizeExternal()
{
   string reason = "SL/CLOSED_OUTSIDE";
   if(g_tr.trailLevel > 0.0 && MathAbs(g_tr.sl - g_tr.trailLevel) < 0.05) reason = "TRAIL";
   int cnt = 0;
   double pnl = RealizedPnL(TimeCurrent() - 7200, cnt);
   LogCycle(reason, "closed by broker or manual", pnl, g_tr.sl);
   Print("[정보] 포지션이 봇 밖에서 청산되었습니다(", reason, ") · 손익 $", DoubleToString(pnl, 2), " — 기록만 남깁니다");
   DeleteState();
   ResetTrade();
}

// 상태 파일이 없는데 내 매직 포지션이 있으면 진입 봉을 되짚어 ATR 을 복원합니다
bool AdoptPosition()
{
   int total = OrdersTotal();
   for(int i = 0; i < total; i++)
   {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_TRADES)) continue;
      if(OrderSymbol() != Symbol()) continue;
      if(OrderMagicNumber() != InpMagic) continue;
      if(OrderType() > OP_SELL) continue;

      int dir = (OrderType() == OP_BUY) ? 1 : -1;
      int sh = iBarShift(NULL, PERIOD_H1, OrderOpenTime(), false);
      if(sh < 0) return(false);
      int sigShift = sh + 1;
      double a = iATR(NULL, PERIOD_H1, InpATRPeriod, sigShift);
      if(!ValidNum(a)) return(false);

      ResetTrade();
      g_tr.active = true;
      g_tr.id = (int)iTime(NULL, PERIOD_H1, sigShift);
      g_tr.dir = dir;
      g_tr.entry = OrderOpenPrice();
      g_tr.atr = a;
      g_tr.sl = OrderStopLoss();
      g_tr.trailOn = false;
      g_tr.peak = OrderOpenPrice();
      g_tr.trailLevel = 0.0;
      g_tr.entryBar = iTime(NULL, PERIOD_H1, sigShift);
      SaveState();
      Print("[복구] 매직 ", InpMagic, " 포지션을 찾아 상태를 복원했습니다 — ", DirectionText(dir),
            " @ ", DoubleToString(g_tr.entry, g_digits), " · ATR ", DoubleToString(a, 2),
            " · 보유 ", BarsHeld(), "봉");
      return(true);
   }
   return(false);
}

//============================== 화면 표시 =========================
void UpdateHud()
{
   if(!InpShowComment) return;
   string s = "";
   s = s + "XAUUSD H1 F1 돌파 데모 EA · magic " + IntegerToString(InpMagic) + "\n";
   s = s + "스프레드 $" + DoubleToString(SpreadNow(), 2) + " / 최대 $" + DoubleToString(InpMaxSpread, 2)
         + " · ADX<" + DoubleToString(InpADXMax, 0) + "\n";
   s = s + "잔고 " + DoubleToString(AccountBalance(), 2) + " · 자산 " + DoubleToString(AccountEquity(), 2) + " " + AccountCurrency() + "\n";
   if(!g_tr.active)
   {
      s = s + "상태: 대기 (H1 봉 마감 돌파 신호 기다리는 중)\n";
   }
   else
   {
      s = s + "거래 #" + IntegerToString(g_tr.id) + " " + DirectionText(g_tr.dir)
            + " · 보유 " + IntegerToString(BarsHeld()) + " / " + IntegerToString(InpMaxHoldBars) + " 봉\n";
      s = s + "진입 " + DoubleToString(g_tr.entry, g_digits)
            + " · ATR " + DoubleToString(g_tr.atr, 2) + "\n";
      s = s + "손절 " + DoubleToString(g_tr.sl, g_digits)
            + " · 손익 $" + DoubleToString(CyclePnL(), 2) + "\n";
      if(g_tr.trailOn) s = s + "트레일 " + DoubleToString(g_tr.trailLevel, g_digits) + "\n";
   }
   s = s + "데모 계좌에서만 동작합니다.";
   Comment(s);
}

//============================== MT4 이벤트 ========================
int OnInit()
{
   LoadSymbolSpecs();
   g_prefix = "XF1_" + IntegerToString(InpMagic) + "_";

   // ---------- 데모 계좌 강제 (이 블록은 지우지 마세요) ----------
   if(!IsDemo())
   {
      Alert("실계좌 실행 금지! 데모 계좌에서만 실행됩니다.");
      Print("[중단] 실계좌/콘테스트 계좌입니다. 이 EA 는 데모에서만 돕니다. account=", AccountNumber());
      ExpertRemove();
      return(INIT_FAILED);
   }
   // ------------------------------------------------------------

   if(StringFind(Symbol(), "XAU") < 0)
      Print("[주의] 차트 심볼이 금(XAU...)이 아닙니다: ", Symbol());
   if(AccountCurrency() != "USD")
      Print("[주의] 계좌 통화가 USD 가 아닙니다(", AccountCurrency(), ") — 달러 기준 계산이 달라집니다. 데모에서 확인만 하세요.");
   if(Period() != PERIOD_H1)
      Print("[안내] H1 차트에 붙이는 것을 권장합니다. 이 EA 는 차트 주기와 무관하게 H1 데이터로 계산합니다.");
   if(MathAbs(g_contractSize - 100.0) > 0.0001)
      Print("[주의] 계약단위가 100oz/랏이 아닙니다: ", DoubleToString(g_contractSize, 2),
            " oz/랏 — 0.01랏이 1oz 가 아닙니다. 백테스트와 조건이 달라집니다.");

   datetime bar0now = iTime(NULL, PERIOD_H1, 0);
   g_lastBar = bar0now;
   double storedBar = GetGV("lastbar");
   if(storedBar > 0.0) g_lastBar = (datetime)storedBar;
   if(g_lastBar > bar0now) g_lastBar = bar0now;   // 시계가 앞서 저장된 경우 대비
   SetGV("lastbar", (double)g_lastBar);

   ResetTrade();
   if(LoadState())
      Print("[복구] 저장된 거래 상태를 불러왔습니다 — #", g_tr.id, " ", DirectionText(g_tr.dir),
            " · 진입 ", DoubleToString(g_tr.entry, g_digits), " · ATR ", DoubleToString(g_tr.atr, 2));
   else
      Print("[시작] 대기 상태입니다. H1 봉이 마감될 때 돌파 신호를 확인합니다.");

   Print("계좌 ", AccountNumber(), " · ", AccountCompany(), " · 잔고 ", DoubleToString(AccountBalance(), 2),
         " · 심볼 ", Symbol(), " · 계약단위 ", DoubleToString(g_contractSize, 2), "oz/랏",
         " · 최소랏 ", DoubleToString(g_lotMin, 2), " · 스탑레벨 ", IntegerToString((int)(g_stopLevel / g_point)), "pt");
   Print("규칙: 볼린저(", IntegerToString(InpBBPeriod), ",", DoubleToString(InpBBK, 1),
         ") 돌파 · ADX<", DoubleToString(InpADXMax, 0), " · SL ATRx", DoubleToString(InpATRSL, 1),
         " · 트레일 +", DoubleToString(InpTrailTrigger, 1), "→", DoubleToString(InpTrailATR, 1),
         " ATR(잠금 ", DoubleToString(InpTrailLock, 1), ") · ",
         IntegerToString(InpMaxHoldBars), "봉 시간청산 · ", DoubleToString(InpLot, 2), "랏 단발");
   Print("로그: MQL4/Files/", LogFileName("orders"), " , ", LogFileName("cycles"));
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   Comment("");
   Print("[종료] reason=", reason, " · 열린 포지션은 그대로 남습니다(데모에서 직접 확인하세요). 저장된 상태는 지우지 않았습니다.");
}

void OnTick()
{
   datetime bar0 = iTime(NULL, PERIOD_H1, 0);
   if(bar0 <= 0) return;

   bool newBar = false;
   if(bar0 > g_lastBar)
   {
      g_lastBar = bar0;
      SetGV("lastbar", (double)g_lastBar);
      newBar = true;
   }

   int nPos = CountMyPositions();
   double spread = SpreadNow();

   // ---------- 상태 복구 ----------
   if(!g_tr.active && nPos > 0)
   {
      if(!AdoptPosition())
      {
         if(!g_warned)
         {
            g_warned = true;
            Print("[경고] 매직 ", InpMagic, " 포지션이 있는데 상태를 복원하지 못했습니다. 데모에서 직접 정리한 뒤 EA 를 다시 붙이세요.");
            Alert("매직 ", InpMagic, " 포지션이 남아 있는데 상태를 복원하지 못했습니다. 데모에서 직접 청산한 뒤 EA 를 다시 켜세요.");
         }
         UpdateHud();
         return;
      }
   }

   // ---------- 포지션 관리 ----------
   if(g_tr.active)
   {
      if(nPos == 0)
      {
         FinalizeExternal();
         UpdateHud();
         return;
      }

      double fl = CyclePnL();
      if(fl < g_tr.maxFloatLoss) g_tr.maxFloatLoss = fl;
      if(fl > g_tr.maxFloatProfit) g_tr.maxFloatProfit = fl;

      if(newBar)
      {
         double fav = (g_tr.dir > 0) ? iHigh(NULL, PERIOD_H1, 1) : iLow(NULL, PERIOD_H1, 1);
         if(g_tr.trailOn)
         {
            // 레벨을 먼저 확정(직전까지의 고점) → 그 뒤에 이번 봉 고점을 반영
            TrailCheck(g_tr.peak);
            if(!g_tr.active)
            {
               UpdateHud();
               return;
            }
            if(ValidNum(fav))
            {
               if(g_tr.dir > 0) g_tr.peak = MathMax(g_tr.peak, fav);
               else             g_tr.peak = MathMin(g_tr.peak, fav);
            }
         }
         else
         {
            if(ValidNum(fav)) TrailCheck(fav);
            if(!g_tr.active)
            {
               UpdateHud();
               return;
            }
         }

         int held = BarsHeld();
         if(held >= InpMaxHoldBars)
         {
            CloseTrade("TIME", IntegerToString(held) + " bars");
            UpdateHud();
            return;
         }
      }

      SaveStateThrottled();
      UpdateHud();
      return;
   }

   // ---------- 신규 진입 ----------
   if(nPos > 0) return;
   if(!newBar)
   {
      UpdateHud();
      return;
   }

   int sig = SignalAt(1);
   if(sig == 0)
   {
      UpdateHud();
      return;
   }

   double atrVal = ATRAt(1);
   if(atrVal <= 0.0)
   {
      Print("[건너뜀] ATR 계산 불가");
      return;
   }
   double adxVal = iADX(NULL, PERIOD_H1, InpADXPeriod, PRICE_CLOSE, MODE_MAIN, 1);

   // 봉 마감 직후에만 진입 (재시작으로 봉 중간에 들어가는 것을 막습니다)
   int lagSec = (int)(TimeCurrent() - iTime(NULL, PERIOD_H1, 0));
   if(lagSec > InpEntryMaxLagMin * 60)
   {
      Print("[건너뜀] 신호는 있었지만 봉 시작 후 ", lagSec / 60, "분 지나 진입 시점을 놓쳤습니다 ( > ",
            InpEntryMaxLagMin, "분) — 백테스트 조건과 달라지므로 들어가지 않습니다");
      LogOrder("SKIP_LATE", sig, 0.0, 0.0, spread, atrVal, adxVal, "lag");
      UpdateHud();
      return;
   }
   if(spread > InpMaxSpread)
   {
      Print("[건너뜀] 스프레드 $", DoubleToString(spread, 2), " > $", DoubleToString(InpMaxSpread, 2),
            " — 신호는 있었지만 진입 안 함");
      LogOrder("SKIP_SPREAD", sig, 0.0, 0.0, spread, atrVal, adxVal, "spread");
      UpdateHud();
      return;
   }

   OpenTrade(sig, atrVal, adxVal, spread);
   UpdateHud();
}
//+------------------------------------------------------------------+
