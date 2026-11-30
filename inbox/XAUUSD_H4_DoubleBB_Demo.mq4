//+------------------------------------------------------------------+
//| XAUUSD_H4_DoubleBB_Demo.mq4                                      |
//| 김비서(Pickle AI) · 2026-11-30 · EC 선물사 MT4 데모(모의) 전용    |
//| 원본: inbox/xauusd_demo_bot.py (MT5 파이썬 판) 과 '같은 로직'      |
//+------------------------------------------------------------------+
#property copyright "김비서 (Pickle AI) - DEMO ONLY"
#property version   "1.00"
#property strict

//==================================================================
//  쓰는 법 (MT4)
//   1) MT4 → 파일 → 데이터 폴더 열기 → MQL4 → Experts 폴더에 이 파일 복사
//   2) MetaEditor 에서 이 파일을 열고 F7 (컴파일) — 오류 0 이어야 합니다
//   3) XAUUSD H4 차트에 끌어다 놓고 "자동매매 허용" 체크
//   4) 입력값 중 매직넘버·합산 손절액만 바꿔 붙입니다
//        1호기 : 매직 510001 / 합산손절 -300
//        2호기 : 매직 510002 / 합산손절 -200
//   5) 로그 CSV 는  MT4 → 파일 → 데이터 폴더 열기 → MQL4 → Files 안에
//        xauusd_h4_demo_<매직>_orders.csv / _cycles.csv 로 쌓입니다
//
//  로직 (xauusd_demo_bot.py 와 동일)
//    · H4 · 볼린저(20, 2.0) / 볼린저(60, 2.0) / RSI(14) / ATR(14)
//    · 최근 5봉 안에 종가가 20·60 밴드를 '동시에' 벗어난 적이 있고,
//      이번 마감봉이 20밴드 안으로 돌아오고 RSI 가 극단(<=30 매수 / >=70 매도)이면 진입
//    · 0.01랏(1oz) 진입 → ATR(14)x3.0 간격에 0.02랏(2oz) 1회 물타기(2단계)
//    · 물타기 후 합산 본전 +$1.5 지정가(TP) 일괄 청산
//    · 합산 부동손실이 -합산손절(기본 $300) 에 닿으면 전량 청산
//    · 단일 포지션이 +$30 유리하면 트레일링(되돌림 ATRx1.0, 최소 +$15 잠금)
//    · H4 60봉(약 10일) 넘으면 종가 청산
//
//  ⚠️ 이 EA 는 데모(모의) 계좌 전용입니다. OnInit 에서 계좌 종류를 확인하고
//     실계좌면 스스로 종료합니다. 그 검사(IsDemo)를 지우거나 우회하지 마세요.
//==================================================================

//============================== 입력 ==============================
input int    InpMagic          = 510001;   // 매직넘버 (1호기 510001 / 2호기 510002)
input double InpStopUSD        = 300.0;    // 합산 최후 손절 (1호기 -300 / 2호기 -200)
input double InpMaxSpread      = 0.40;     // 최대 스프레드 ($/oz = 가격 단위)
input int    InpMaxHoldBars    = 60;       // 시간청산: H4 봉 60개(약 10일)
input bool   InpEnableStep3    = false;    // 3단계(4oz) 물타기 — 백테스트상 이득 없어 기본 OFF
input double InpATRMult        = 3.0;      // 물타기 간격 = ATR(14) x 3.0
input int    InpBBFast         = 20;       // 볼린저 빠른 밴드 기간
input double InpBBFastK        = 2.0;      // 볼린저 빠른 밴드 배수
input int    InpBBSlow         = 60;       // 볼린저 느린 밴드 기간
input double InpBBSlowK        = 2.0;      // 볼린저 느린 밴드 배수
input int    InpRSIPeriod      = 14;       // RSI 기간
input double InpRSIOB          = 70.0;     // 과매수 기준
input double InpRSIOS          = 30.0;     // 과매도 기준
input int    InpBreachLookback = 5;        // 최근 몇 봉 안의 더블밴드 이탈을 볼지
input double InpBEProfitUSD    = 1.5;      // 물타기 후 합산 목표 이익($)
input double InpTrailTrigger   = 30.0;     // 단일 포지션 트레일 시작(가격 $)
input double InpTrailATRMult   = 1.0;      // 되돌림 허용 = ATR x 1.0
input double InpTrailLock      = 15.0;     // 최소 잠금 = 진입가 + $15
input int    InpSlippage       = 30;       // 허용 슬리피지(포인트)
input bool   InpWriteCSV       = true;     // 주문/사이클 CSV 로그 남기기
input bool   InpShowComment    = true;     // 차트 좌상단에 상태 표시

//============================== 전역 ==============================
double   g_contractSize = 100.0;   // 1랏 계약단위(oz)
double   g_lotMin       = 0.01;
double   g_lotStep      = 0.01;
int      g_digits       = 2;
double   g_point        = 0.01;
double   g_stopLevel    = 0.0;     // 브로커 최소 손절거리 (가격 단위)
string   g_prefix       = "";      // 상태 저장용 GlobalVariable 접두어
datetime g_lastBar      = 0;       // 마지막으로 본 H4 봉 시각
bool     g_warned       = false;   // 경고 반복 방지
int      g_lastLogSec   = 0;       // 오류 로그 반복 방지
int      g_lastSaveSec  = 0;       // 상태 저장 스로틀

struct CycleState
{
   bool     active;        // 사이클 진행 중인가
   int      id;            // 사이클 번호(진입 시각)
   int      dir;           // +1 매수 / -1 매도
   double   atr;           // 신호 봉 ATR (사이클 내내 고정)
   double   spacing;       // 물타기 간격 = atr x 3.0
   int      entries;       // 진입 단계 수 (1 = 첫 진입만)
   double   lastPrice;     // 마지막 진입 체결가
   double   avgEntry;      // 합산 평균 진입가
   double   beTp;          // 합산 본전 목표가 (물타기 후)
   bool     trailOn;       // 트레일링 활성 여부
   double   peak;          // 트레일링 최고(최저) 가격
   double   trailLevel;    // 트레일 손절선
   datetime openBar;       // 신호 봉 시각 (시간청산 계산 기준)
   double   maxFloatLoss;  // 최대 부동손실(기록용)
   double   maxFloatProfit;// 최대 부동이익(기록용)
};

CycleState g_cyc;

//============================== 도구 함수 =========================
string DirectionText(int d)
{
   if(d > 0) return("BUY");
   if(d < 0) return("SELL");
   return("-");
}

bool ValidNum(double v)
{
   if(v != v) return(false);            // NaN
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

// 원하는 금 수량(oz) → 랏. 계약단위 100oz/랏이면 1oz = 0.01랏
double LotsForOz(double oz)
{
   double raw = oz / g_contractSize;
   double step = g_lotStep;
   if(step <= 0.0) step = 0.01;
   double lots = MathRound(raw / step) * step;
   if(lots < g_lotMin) lots = g_lotMin;
   return(NormalizeDouble(lots, 2));
}

int CollectTickets(int &tickets[])
{
   ArrayResize(tickets, 0);
   int n = 0;
   int total = OrdersTotal();
   for(int i = 0; i < total; i++)
   {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_TRADES)) continue;
      if(OrderSymbol() != Symbol()) continue;
      if(OrderMagicNumber() != InpMagic) continue;
      if(OrderType() > OP_SELL) continue;
      n = ArraySize(tickets);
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

double TotalOz()
{
   double oz = 0.0;
   int total = OrdersTotal();
   for(int i = 0; i < total; i++)
   {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_TRADES)) continue;
      if(OrderSymbol() != Symbol()) continue;
      if(OrderMagicNumber() != InpMagic) continue;
      if(OrderType() > OP_SELL) continue;
      oz += OrderLots() * g_contractSize;
   }
   return(oz);
}

double AvgPrice()
{
   double oz = TotalOz();
   if(oz <= 0.0) return(0.0);
   double sum = 0.0;
   int total = OrdersTotal();
   for(int i = 0; i < total; i++)
   {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_TRADES)) continue;
      if(OrderSymbol() != Symbol()) continue;
      if(OrderMagicNumber() != InpMagic) continue;
      if(OrderType() > OP_SELL) continue;
      sum += OrderOpenPrice() * OrderLots() * g_contractSize;
   }
   return(sum / oz);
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
// (슬리피지·스왑까지 포함한 실현손익이라 기록에 유리)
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

// 보유 봉 수: 신호 봉(openBar) 이 지금 몇 봉 전인지 - 1
int BarsHeld(){
   if(g_cyc.openBar <= 0) return(0);
   int sh = iBarShift(NULL, PERIOD_H4, g_cyc.openBar, false);
   if(sh < 0) return(0);
   int held = sh - 1;
   if(held < 0) held = 0;
   return(held);
}

bool EnoughBars()
{
   int need = InpBBSlow + InpBreachLookback + 20;
   if(iBars(NULL, PERIOD_H4) < need)
   {
      if(!g_warned)
      {
         g_warned = true;
         Print("[대기] H4 봉이 ", need, "개보다 적습니다(현재 ", iBars(NULL, PERIOD_H4), "). 차트를 스크롤해 과거 데이터를 받아 두세요.");
      }
      return(false);
   }
   return(true);
}

// 마감봉(shift) 기준 신호: +1 매수 / -1 매도 / 0 없음
int SignalAt(int shift)
{
   if(shift < 1) return(0);
   if(!EnoughBars()) return(0);

   double up20 = iBands(NULL, PERIOD_H4, InpBBFast, InpBBFastK, 0, PRICE_CLOSE, MODE_UPPER, shift);
   double lo20 = iBands(NULL, PERIOD_H4, InpBBFast, InpBBFastK, 0, PRICE_CLOSE, MODE_LOWER, shift);
   double up60 = iBands(NULL, PERIOD_H4, InpBBSlow, InpBBSlowK, 0, PRICE_CLOSE, MODE_UPPER, shift);
   if(!ValidNum(up20) || !ValidNum(lo20) || !ValidNum(up60)) return(0);

   bool extHi = false;
   bool extLo = false;
   for(int k = 1; k <= InpBreachLookback; k++)
   {
      int j = shift + k;
      double u20 = iBands(NULL, PERIOD_H4, InpBBFast, InpBBFastK, 0, PRICE_CLOSE, MODE_UPPER, j);
      double l20 = iBands(NULL, PERIOD_H4, InpBBFast, InpBBFastK, 0, PRICE_CLOSE, MODE_LOWER, j);
      double u60 = iBands(NULL, PERIOD_H4, InpBBSlow, InpBBSlowK, 0, PRICE_CLOSE, MODE_UPPER, j);
      double l60 = iBands(NULL, PERIOD_H4, InpBBSlow, InpBBSlowK, 0, PRICE_CLOSE, MODE_LOWER, j);
      if(!ValidNum(u20) || !ValidNum(l20) || !ValidNum(u60) || !ValidNum(l60)) continue;
      double cj = iClose(NULL, PERIOD_H4, j);
      if(!ValidNum(cj)) continue;
      if(cj > MathMax(u20, u60)) extHi = true;
      if(cj < MathMin(l20, l60)) extLo = true;
   }

   double rsi = iRSI(NULL, PERIOD_H4, InpRSIPeriod, PRICE_CLOSE, shift);
   double c   = iClose(NULL, PERIOD_H4, shift);
   if(!ValidNum(rsi) || !ValidNum(c)) return(0);

   if(extHi && c <= up20 && rsi >= InpRSIOB) return(-1);
   if(extLo && c >= lo20 && rsi <= InpRSIOS) return(1);
   return(0);
}

double ATRAt(int shift)
{
   double a = iATR(NULL, PERIOD_H4, 14, shift);
   if(!ValidNum(a)) return(0.0);
   return(a);
}

//============================== 상태 저장 =========================
// MT4 는 JSON 파일 대신 터미널 GlobalVariable 에 사이클 상태를 남깁니다.
// (터미널을 껐다 켜도 이어집니다. 지우지 마세요.)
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

void ResetCycle()
{
   g_cyc.active = false;
   g_cyc.id = 0;
   g_cyc.dir = 0;
   g_cyc.atr = 0.0;
   g_cyc.spacing = 0.0;
   g_cyc.entries = 0;
   g_cyc.lastPrice = 0.0;
   g_cyc.avgEntry = 0.0;
   g_cyc.beTp = 0.0;
   g_cyc.trailOn = false;
   g_cyc.peak = 0.0;
   g_cyc.trailLevel = 0.0;
   g_cyc.openBar = 0;
   g_cyc.maxFloatLoss = 0.0;
   g_cyc.maxFloatProfit = 0.0;
}

void SaveState()
{
   if(!g_cyc.active) return;
   SetGV("active", 1.0);
   SetGV("id", (double)g_cyc.id);
   SetGV("dir", (double)g_cyc.dir);
   SetGV("atr", g_cyc.atr);
   SetGV("spacing", g_cyc.spacing);
   SetGV("entries", (double)g_cyc.entries);
   SetGV("last", g_cyc.lastPrice);
   SetGV("avg", g_cyc.avgEntry);
   SetGV("be", g_cyc.beTp);
   SetGV("trailon", g_cyc.trailOn ? 1.0 : 0.0);
   SetGV("peak", g_cyc.peak);
   SetGV("trail", g_cyc.trailLevel);
   SetGV("openbar", (double)g_cyc.openBar);
   SetGV("maxloss", g_cyc.maxFloatLoss);
   SetGV("maxprofit", g_cyc.maxFloatProfit);
}

bool LoadState()
{
   if(GetGV("active") < 0.5) return(false);
   ResetCycle();
   g_cyc.active = true;
   g_cyc.id = (int)GetGV("id");
   g_cyc.dir = (int)GetGV("dir");
   g_cyc.atr = GetGV("atr");
   g_cyc.spacing = GetGV("spacing");
   g_cyc.entries = (int)GetGV("entries");
   g_cyc.lastPrice = GetGV("last");
   g_cyc.avgEntry = GetGV("avg");
   g_cyc.beTp = GetGV("be");
   g_cyc.trailOn = (GetGV("trailon") > 0.5);
   g_cyc.peak = GetGV("peak");
   g_cyc.trailLevel = GetGV("trail");
   g_cyc.openBar = (datetime)GetGV("openbar");
   g_cyc.maxFloatLoss = GetGV("maxloss");
   g_cyc.maxFloatProfit = GetGV("maxprofit");
   if(g_cyc.entries < 1) g_cyc.entries = 1;
   return(true);
}

void DeleteState()
{
   string keys[15];
   keys[0]  = "active";
   keys[1]  = "id";
   keys[2]  = "dir";
   keys[3]  = "atr";
   keys[4]  = "spacing";
   keys[5]  = "entries";
   keys[6]  = "last";
   keys[7]  = "avg";
   keys[8]  = "be";
   keys[9]  = "trailon";
   keys[10] = "peak";
   keys[11] = "trail";
   keys[12] = "openbar";
   keys[13] = "maxloss";
   keys[14] = "maxprofit";
   for(int i = 0; i < 15; i++)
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
   return("xauusd_h4_demo_" + IntegerToString(InpMagic) + "_" + tail + ".csv");
}

void LogOrder(string action, int dir, double lots, double price, double spread,
              double atr, double spacing, double be, string cmt)
{
   string header = "srv_time,cycle_id,action,dir,lots,oz,price,spread_usd,atr,spacing_usd,be_tp,equity,comment";
   string line = TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS) + ","
                 + IntegerToString(g_cyc.id) + ","
                 + action + ","
                 + DirectionText(dir) + ","
                 + DoubleToString(lots, 2) + ","
                 + DoubleToString(lots * g_contractSize, 2) + ","
                 + DoubleToString(price, g_digits) + ","
                 + DoubleToString(spread, 2) + ","
                 + DoubleToString(atr, 2) + ","
                 + DoubleToString(spacing, 2) + ","
                 + DoubleToString(be, g_digits) + ","
                 + DoubleToString(EquityNow(), 2) + ","
                 + cmt;
   AppendLine(LogFileName("orders"), header, line);
}

void LogCycle(string reason, string note, double pnl, double totOz)
{
   string header = "cycle_id,dir,open_srv,close_srv,bars_held,adds,total_oz,atr_signal,spacing_usd,avg_entry,exit_reason,pnl_realized,be_tp,trail_lvl,max_float_loss,max_float_profit,equity_after,note";
   string line = IntegerToString(g_cyc.id) + ","
                 + DirectionText(g_cyc.dir) + ","
                 + TimeToString(g_cyc.openBar, TIME_DATE | TIME_MINUTES) + ","
                 + TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS) + ","
                 + IntegerToString(BarsHeld()) + ","
                 + IntegerToString(g_cyc.entries - 1) + ","
                 + DoubleToString(totOz, 2) + ","
                 + DoubleToString(g_cyc.atr, 2) + ","
                 + DoubleToString(g_cyc.spacing, 2) + ","
                 + DoubleToString(g_cyc.avgEntry, g_digits) + ","
                 + reason + ","
                 + DoubleToString(pnl, 2) + ","
                 + DoubleToString(g_cyc.beTp, g_digits) + ","
                 + DoubleToString(g_cyc.trailLevel, g_digits) + ","
                 + DoubleToString(g_cyc.maxFloatLoss, 2) + ","
                 + DoubleToString(g_cyc.maxFloatProfit, 2) + ","
                 + DoubleToString(EquityNow(), 2) + ","
                 + note;
   AppendLine(LogFileName("cycles"), header, line);
}

//============================== 보호 손절/목표 =====================
// 봇이 죽어도 남는 브로커 측 손절선.
//   합산 -InpStopUSD 가 되는 가격에 모든 포지션 SL 을 맞추고,
//   물타기 후에는 합산 본전 목표가를 모든 포지션 TP 로 맞춥니다.
void SyncProtection()
{
   int tickets[];
   int n = CollectTickets(tickets);
   if(n <= 0) return;
   double tot = TotalOz();
   if(tot <= 0.0) return;

   double avg = AvgPrice();
   double sl = avg - g_cyc.dir * (InpStopUSD / tot);
   if(g_cyc.trailLevel > 0.0)
   {
      if(g_cyc.dir > 0) sl = MathMax(sl, g_cyc.trailLevel);
      else              sl = MathMin(sl, g_cyc.trailLevel);
   }
   sl = NormalizeDouble(sl, g_digits);

   double tp = 0.0;
   if(g_cyc.entries > 1 && g_cyc.beTp > 0.0) tp = NormalizeDouble(g_cyc.beTp, g_digits);

   double bid = MarketInfo(Symbol(), MODE_BID);
   double ask = MarketInfo(Symbol(), MODE_ASK);

   for(int i = 0; i < n; i++)
   {
      if(!OrderSelect(tickets[i], SELECT_BY_TICKET, MODE_TRADES)) continue;
      double curSl = OrderStopLoss();
      double curTp = OrderTakeProfit();
      double newSl = sl;
      double newTp = tp;

      // 브로커 최소거리(STOPLEVEL) 안쪽이면 이번 틱은 그대로 두고 다음 틱에 다시 시도
      if(g_cyc.dir > 0 && newSl > bid - g_stopLevel) newSl = curSl;
      if(g_cyc.dir < 0 && newSl < ask + g_stopLevel) newSl = curSl;
      if(newTp > 0.0)
      {
         if(g_cyc.dir > 0 && newTp < ask + g_stopLevel) newTp = curTp;
         if(g_cyc.dir < 0 && newTp > bid - g_stopLevel) newTp = curTp;
      }

      if(MathAbs(newSl - curSl) < 0.05 && MathAbs(newTp - curTp) < 0.05) continue;

      if(!OrderModify(tickets[i], OrderOpenPrice(), newSl, newTp, 0, clrNONE))
         LogErrorThrottled("[오류] 손절/목표 변경 실패 #" + IntegerToString(tickets[i]));
   }
}

//============================== 진입 / 물타기 / 트레일 =============
bool OpenCycle(int dir, double atrVal)
{
   double lots = LotsForOz(1.0);
   RefreshRates();
   double price = (dir > 0) ? MarketInfo(Symbol(), MODE_ASK) : MarketInfo(Symbol(), MODE_BID);
   int id = (int)TimeCurrent();
   string cmt = StringConcatenate("xau", id, (dir > 0) ? "B" : "S");
   color clr = clrNONE;
   if(dir > 0) clr = clrDodgerBlue;
   else        clr = clrOrangeRed;

   int ticket = OrderSend(Symbol(), (dir > 0) ? OP_BUY : OP_SELL, lots, price,
                          InpSlippage, 0.0, 0.0, cmt, InpMagic, 0, clr);
   if(ticket < 0)
   {
      Print("[오류] 진입 주문 실패 err=", GetLastError(), " (스프레드 $", DoubleToString(SpreadNow(), 2), ")");
      return(false);
   }

   double fill = price;
   if(OrderSelect(ticket, SELECT_BY_TICKET, MODE_TRADES)) fill = OrderOpenPrice();

   ResetCycle();
   g_cyc.active = true;
   g_cyc.id = id;
   g_cyc.dir = dir;
   g_cyc.atr = (atrVal > 0.0) ? atrVal : 0.0;
   g_cyc.spacing = g_cyc.atr * InpATRMult;
   g_cyc.entries = 1;
   g_cyc.lastPrice = fill;
   g_cyc.avgEntry = fill;
   g_cyc.beTp = 0.0;
   g_cyc.openBar = iTime(NULL, PERIOD_H4, 1);
   g_cyc.maxFloatLoss = 0.0;
   g_cyc.maxFloatProfit = 0.0;
   g_warned = false;

   SyncProtection();
   SaveState();
   LogOrder("OPEN", dir, lots, fill, SpreadNow(), g_cyc.atr, g_cyc.spacing, 0.0, cmt);
   Print("[진입] ", DirectionText(dir), " ", DoubleToString(lots, 2), "랏 @ ",
         DoubleToString(fill, g_digits), " · ATR ", DoubleToString(g_cyc.atr, 2),
         " · 간격 $", DoubleToString(g_cyc.spacing, 2),
         " · 스프레드 $", DoubleToString(SpreadNow(), 2),
         " · 합산손절 -$", DoubleToString(InpStopUSD, 0));
   return(true);
}

void TryAdd()
{
   int maxEntries = InpEnableStep3 ? 3 : 2;
   if(g_cyc.entries >= maxEntries) return;
   if(g_cyc.spacing <= 0.0) return;

   double bid = MarketInfo(Symbol(), MODE_BID);
   double ask = MarketInfo(Symbol(), MODE_ASK);
   bool hit = false;
   if(g_cyc.dir > 0) hit = (bid <= g_cyc.lastPrice - g_cyc.spacing);
   if(g_cyc.dir < 0) hit = (ask >= g_cyc.lastPrice + g_cyc.spacing);
   if(!hit) return;

   double ozAdd = (g_cyc.entries == 1) ? 2.0 : 4.0;
   double lots = LotsForOz(ozAdd);
   double price = (g_cyc.dir > 0) ? ask : bid;
   string cmt = StringConcatenate("xau", g_cyc.id, "A", g_cyc.entries);
   color clr = clrNONE;
   if(g_cyc.dir > 0) clr = clrDodgerBlue;
   else              clr = clrOrangeRed;

   int ticket = OrderSend(Symbol(), (g_cyc.dir > 0) ? OP_BUY : OP_SELL, lots, price,
                          InpSlippage, 0.0, 0.0, cmt, InpMagic, 0, clr);
   if(ticket < 0)
   {
      LogErrorThrottled("[오류] 물타기 주문 실패");
      return;
   }

   double fill = price;
   if(OrderSelect(ticket, SELECT_BY_TICKET, MODE_TRADES)) fill = OrderOpenPrice();

   g_cyc.entries = g_cyc.entries + 1;
   g_cyc.lastPrice = fill;

   double tot = TotalOz();
   if(tot <= 0.0) return;
   double avg = AvgPrice();
   g_cyc.avgEntry = avg;
   g_cyc.beTp = avg + g_cyc.dir * (InpBEProfitUSD / tot);

   SyncProtection();
   SaveState();
   LogOrder("ADD", g_cyc.dir, lots, fill, SpreadNow(), g_cyc.atr, g_cyc.spacing, g_cyc.beTp, cmt);
   Print("[물타기] ", IntegerToString(g_cyc.entries), "차 ", DoubleToString(lots, 2), "랏 @ ",
         DoubleToString(fill, g_digits), " · 합산평균 ", DoubleToString(avg, g_digits),
         " · 합산본전 TP ", DoubleToString(g_cyc.beTp, g_digits),
         " · 총 ", DoubleToString(tot, 2), "oz");
}

void UpdateTrail()
{
   if(g_cyc.entries != 1) return;          // 물타기 전 단일 포지션에서만
   if(g_cyc.atr <= 0.0) return;

   double fav = (g_cyc.dir > 0) ? MarketInfo(Symbol(), MODE_BID) : MarketInfo(Symbol(), MODE_ASK);
   double move = (g_cyc.dir > 0) ? (fav - g_cyc.avgEntry) : (g_cyc.avgEntry - fav);

   if(!g_cyc.trailOn && move >= InpTrailTrigger)
   {
      g_cyc.trailOn = true;
      g_cyc.peak = fav;
      Print("[트레일링 시작] 유리한 움직임 $", DoubleToString(move, 2));
   }
   if(!g_cyc.trailOn) return;

   double lvl = 0.0;
   if(g_cyc.dir > 0)
   {
      g_cyc.peak = MathMax(g_cyc.peak, fav);
      lvl = MathMax(g_cyc.peak - InpTrailATRMult * g_cyc.atr, g_cyc.avgEntry + InpTrailLock);
   }
   else
   {
      g_cyc.peak = MathMin(g_cyc.peak, fav);
      lvl = MathMin(g_cyc.peak + InpTrailATRMult * g_cyc.atr, g_cyc.avgEntry - InpTrailLock);
   }
   if(lvl <= 0.0) return;
   g_cyc.trailLevel = lvl;
   SyncProtection();
}

//============================== 청산 =============================
void CloseCycle(string reason, string note)
{
   int tickets[];
   int n = CollectTickets(tickets);
   double pnlFloat = CyclePnL();
   double totOz = TotalOz();
   if(totOz <= 0.0) totOz = (g_cyc.entries >= 2) ? 3.0 : 1.0;

   for(int i = 0; i < n; i++)
   {
      if(!OrderSelect(tickets[i], SELECT_BY_TICKET, MODE_TRADES)) continue;
      RefreshRates();
      double price = (OrderType() == OP_BUY) ? MarketInfo(Symbol(), MODE_BID) : MarketInfo(Symbol(), MODE_ASK);
      if(!OrderClose(tickets[i], OrderLots(), price, InpSlippage, clrWhite))
         Print("[오류] 청산 실패 #", tickets[i], " err=", GetLastError());
   }

   // 실제 체결 손익이 계정 이력에 남으면 그 값을, 아니면 청산 직전 부동손익을 적습니다
   int cnt = 0;
   double pnlReal = RealizedPnL(TimeCurrent() - 3600, cnt);
   double pnl = (cnt > 0) ? pnlReal : pnlFloat;

   LogCycle(reason, note, pnl, totOz);
   Print("[청산] ", reason, " · 손익 $", DoubleToString(pnl, 2), " (청산직전 $", DoubleToString(pnlFloat, 2),
         ") · 물타기 ", IntegerToString(g_cyc.entries - 1), "회 · ", note);
   DeleteState();
   ResetCycle();
}

//============================== 화면 표시 =========================
void UpdateHud()
{
   if(!InpShowComment) return;
   string s = "";
   s = s + "XAUUSD H4 더블볼린저 데모 EA · magic " + IntegerToString(InpMagic) + "\n";
   s = s + "스프레드 $" + DoubleToString(SpreadNow(), 2) + " / 최대 $" + DoubleToString(InpMaxSpread, 2) + "\n";
   s = s + "잔고 " + DoubleToString(AccountBalance(), 2) + " · 자산 " + DoubleToString(AccountEquity(), 2) + " " + AccountCurrency() + "\n";
   if(!g_cyc.active)
   {
      s = s + "상태: 대기 (H4 봉 마감 신호 기다리는 중)\n";
   }
   else
   {
      s = s + "사이클 #" + IntegerToString(g_cyc.id) + " " + DirectionText(g_cyc.dir)
            + " · 물타기 " + IntegerToString(g_cyc.entries - 1) + "회\n";
      s = s + "평균 " + DoubleToString(g_cyc.avgEntry, g_digits)
            + " · 간격 $" + DoubleToString(g_cyc.spacing, 2)
            + " · ATR " + DoubleToString(g_cyc.atr, 2) + "\n";
      s = s + "합산 손익 $" + DoubleToString(CyclePnL(), 2)
            + " / 손절 -$" + DoubleToString(InpStopUSD, 0) + "\n";
      if(g_cyc.beTp > 0.0) s = s + "합산본전 TP " + DoubleToString(g_cyc.beTp, g_digits) + "\n";
      if(g_cyc.trailOn) s = s + "트레일 손절 " + DoubleToString(g_cyc.trailLevel, g_digits) + "\n";
      s = s + "보유 " + IntegerToString(BarsHeld()) + " / " + IntegerToString(InpMaxHoldBars) + " 봉\n";
   }
   s = s + "데모 계좌에서만 동작합니다.";
   Comment(s);
}

//============================== MT4 이벤트 ========================
int OnInit()
{
   LoadSymbolSpecs();
   g_prefix = "XH4_" + IntegerToString(InpMagic) + "_";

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
      Print("[주의] 계좌 통화가 USD 가 아닙니다(", AccountCurrency(), ") — 달러 기준 손절/목표 계산이 달라집니다. 데모에서 확인만 하세요.");
   if(Period() != PERIOD_H4)
      Print("[안내] H4 차트에 붙이는 것을 권장합니다. 이 EA 는 차트 주기와 무관하게 H4 데이터로 계산합니다.");
   if(MathAbs(g_contractSize - 100.0) > 0.0001)
      Print("[주의] 계약단위가 100oz/랏이 아닙니다: ", DoubleToString(g_contractSize, 2),
            " oz/랏 — 0.01랏이 1oz 가 아닙니다. 랏 계산은 실제 계약단위로 맞췄지만 백테스트와 조건이 달라집니다.");

   datetime bar0now = iTime(NULL, PERIOD_H4, 0);
   g_lastBar = bar0now;
   double storedBar = GetGV("lastbar");
   if(storedBar > 0.0) g_lastBar = (datetime)storedBar;
   if(g_lastBar > bar0now) g_lastBar = bar0now;   // 시계가 앞서 저장된 경우 대비
   SetGV("lastbar", (double)g_lastBar);

   ResetCycle();
   if(LoadState())
      Print("[복구] 저장된 사이클 상태를 불러왔습니다 — #", g_cyc.id, " ", DirectionText(g_cyc.dir),
            " · 물타기 ", g_cyc.entries - 1, "회 · 간격 $", DoubleToString(g_cyc.spacing, 2),
            " · 평균 ", DoubleToString(g_cyc.avgEntry, g_digits));
   else
      Print("[시작] 대기 상태입니다. H4 봉이 마감될 때 신호를 확인합니다.");

   Print("계좌 ", AccountNumber(), " · ", AccountCompany(), " · 잔고 ", DoubleToString(AccountBalance(), 2),
         " · 심볼 ", Symbol(), " · 계약단위 ", DoubleToString(g_contractSize, 2), "oz/랏",
         " · 최소랏 ", DoubleToString(g_lotMin, 2), " · 스탑레벨 ", IntegerToString((int)(g_stopLevel / g_point)), "pt");
   Print("규칙: 볼린저 20/60 동시이탈 뒤 20밴드 회귀 + RSI 극단 · ATRx", DoubleToString(InpATRMult, 1),
         " 간격 2단계 물타기 · 합산 본전 +$", DoubleToString(InpBEProfitUSD, 1),
         " · 합산손절 -$", DoubleToString(InpStopUSD, 0), " · ", IntegerToString(InpMaxHoldBars), "봉 시간청산");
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
   datetime bar0 = iTime(NULL, PERIOD_H4, 0);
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

   // ---------- 사이클 없음 ----------
   if(!g_cyc.active)
   {
      if(nPos > 0)
      {
         if(!g_warned)
         {
            g_warned = true;
            Print("[경고] 매직 ", InpMagic, " 포지션이 있는데 저장된 사이클 정보가 없습니다. 데모에서 직접 정리(수동 청산)한 뒤 EA 를 다시 붙이세요.");
            Alert("매직 ", InpMagic, " 포지션이 남아 있는데 사이클 정보가 없습니다. 데모에서 직접 청산한 뒤 EA 를 다시 켜세요.");
         }
         UpdateHud();
         return;
      }
      if(!newBar)
      {
         UpdateHud();
         return;
      }
      if(!EnoughBars())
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
      if(spread > InpMaxSpread)
      {
         Print("[건너뜀] 스프레드 $", DoubleToString(spread, 2), " > $", DoubleToString(InpMaxSpread, 2),
               " — 신호는 있었지만 진입 안 함");
         LogOrder("SKIP_SPREAD", sig, 0.0, 0.0, spread, atrVal, atrVal * InpATRMult, 0.0, "spread");
         UpdateHud();
         return;
      }
      OpenCycle(sig, atrVal);
      UpdateHud();
      return;
   }

   // ---------- 사이클 진행 중 ----------
   if(nPos == 0)
   {
      Print("[정보] 포지션이 봇 밖에서 청산되었습니다(지정가/손절). 기록만 남깁니다.");
      CloseCycle("EXTERNAL", "closed outside bot");
      UpdateHud();
      return;
   }

   double pnl = CyclePnL();
   if(pnl < g_cyc.maxFloatLoss) g_cyc.maxFloatLoss = pnl;
   if(pnl > g_cyc.maxFloatProfit) g_cyc.maxFloatProfit = pnl;

   // ① 최후 손절 — 합산 부동손익이 -합산손절 이하
   if(pnl <= -InpStopUSD)
   {
      CloseCycle("STOP", "combined loss " + DoubleToString(pnl, 2));
      UpdateHud();
      return;
   }

   // ② 시간청산 — H4 봉 60개 초과
   if(newBar)
   {
      int held = BarsHeld();
      if(held > InpMaxHoldBars)
      {
         CloseCycle("TIME", IntegerToString(held) + " bars");
         UpdateHud();
         return;
      }
   }

   // ③ 물타기
   TryAdd();

   // ④ 본전 TP / 손절선 재설정(브로커가 거부했던 경우 다음 틱에 재시도)
   SyncProtection();

   // ⑤ 트레일링
   UpdateTrail();

   SaveStateThrottled();
   UpdateHud();
}
//+------------------------------------------------------------------+
