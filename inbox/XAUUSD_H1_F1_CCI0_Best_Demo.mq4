//+------------------------------------------------------------------+
//| XAUUSD_H1_F1_CCI0_Best_Demo.mq4                                  |
//| 김비서(Pickle AI) · 2026-12-04 · EC 선물사 MT4 데모(모의) 전용     |
//| 금(XAUUSD) H1 "F1 + CCI(20) 0선 청산" 실전 1등 전략 (최종안 A)      |
//| 원본: XAUUSD_H1_F1_Breakout_FreqFilter_Demo.mq4 (F1 진입 동일)      |
//+------------------------------------------------------------------+
#property copyright "김비서 (Pickle AI) - DEMO ONLY"
#property version   "2.00"
#property strict

//==================================================================
//  ★ 이 EA 가 하는 일 — 백테스트 "최종안 A" 를 그대로 옮긴 것
//    (근거: work/금-선물-보조지표-최대수익-백테스트-2026-12-03.md)
//    · F1 진입 : H1 볼린저(30, 2.0) 종가 돌파 + ADX(14) < 30
//    · 손절     : 3.0 x ATR(14)  (넓게 두고 노이즈 손절을 없앤다)
//    · 트레일링 : +1.0 ATR 에서 켜지고, 고점에서 2.0 ATR 되돌리면 청산 (0.5 ATR 잠금)
//    · CCI 청산 : CCI(20) 이 0선을 반대로 넘으면 다음 봉 시가 청산
//                 (롱: CCI 가 0 아래로 / 숏: CCI 가 0 위로 — 마감봉 확정값 기준)
//    · 시간청산 : 240봉(10일) 경과 시 종가 청산
//    · 동시 1포지션 · 물타기 없음 · 봉 마감 판정 후 다음 봉 시작에 진입 (룩어헤드 없음)
//
//  백테스트 최종안 A 성적 (GC=F 1시간봉 2024-07~2026-11, $1,000 · 0.01랏)
//    361건 · 승률 65.4% · 최종 $2,952 (+195%) · MDD -13.6% · PF 1.70 · 평균 8.1봉 보유
//    ※ 이 수치는 과거 데이터 안에서 고른 값입니다. 미래 수익을 보장하지 않습니다.
//
//==================================================================
//  랏(lot) 설정 — 두 가지 중 하나
//   ① 고정 : UseCompound = false  →  FixedLots 랏으로 계속 (기본 0.01)
//        · $1,000 데모 → FixedLots = 0.01
//        · $5,000 데모 → FixedLots = 0.05   (계좌의 1% 수준)
//   ② 복리 : UseCompound = true   →  잔고 RiskUnitUSD 당 0.01랏 (기본 $1,000당 0.01랏)
//        · 1oz 단위로 내림, 최소 0.01랏, MaxLots 에서 멈춤
//        · 백테스트: $1,000당 → $3,999 (4.0배) · MDD -17.5%
//        · $800당으로 조이면 $5,648 (5.6배) 지만 MDD -24% — 급락장에서 하루 -25%를 각오해야 합니다
//
//  진입 자동 브레이크 (기본 꺼짐 — 백테스트와 똑같이 돌리려면 그대로 두세요)
//   · UseFreqFilter = false (기본) : 24시간 진입 한도·수익 잠금 모두 작동하지 않음 = 최종안 A
//   · UseFreqFilter = true  : 아래 두 규칙이 켜집니다
//       A) 24시간 안에 MaxTradesPer24h(기본 5)회 이상 진입하면 신규 진입 차단,
//          QuietHours(기본 3시간) 동안 진입이 없으면 해제
//       B) 매일 00:00(서버시간) 자산을 기준으로 ProfitLockPercent(기본 50%) 이상 오르면
//          RestHours(기본 24시간) 신규 진입 잠금
//   ※ 두 규칙 모두 '신규 진입'만 막습니다. 보유 포지션의 손절·트레일링·CCI 청산은 그대로 돕니다.
//
//==================================================================
//  쓰는 법 (MT4)
//   1) MT4 → 파일 → 데이터 폴더 열기 → MQL4 → Experts 폴더에 이 파일 복사
//   2) MetaEditor 에서 열고 F7 (컴파일) — 오류 0 이어야 합니다
//   3) XAUUSD H1 차트에 끌어다 놓고 "자동매매 허용" 체크 (도구 → 옵션 → 전문가 자문 → 자동매매 허용)
//   4) 입력값에서 매직넘버와 랏만 바꿔 붙입니다
//        1호기 ($5,000 데모) : 매직 530001 · FixedLots 0.05   (또는 UseCompound=true)
//        2호기 ($1,000 데모) : 매직 530002 · FixedLots 0.01
//   5) 로그 CSV 는 MT4 → 파일 → 데이터 폴더 열기 → MQL4 → Files 안에
//        xauusd_h1_f1cci0_<매직>_orders.csv / _cycles.csv 로 쌓입니다
//   6) 기존 F1 EA(XAUUSD_H1_F1_Breakout_Demo / ..._FreqFilter_Demo, 매직 520001·520002)를
//        쓰고 있었다면 차트에서 먼저 내리고, 열려 있던 포지션은 데모에서 직접 정리한 뒤 붙이세요.
//        (매직이 달라 이 EA 가 옛 포지션을 인수하지 않습니다)
//
//  ⚠️ 데모(모의) 계좌 전용입니다. OnInit 에서 계좌 종류를 확인하고 실계좌면 스스로 종료합니다.
//     그 검사(IsDemo)를 지우거나 우회하지 마세요.
//==================================================================

//============================== 입력 ==============================
input int    InpMagic         = 530001;   // 매직넘버 (1호기 530001 / 2호기 530002)
// --- 랏 설정 ---
input double FixedLots        = 0.01;     // 고정 랏 (UseCompound=false 일 때 · $1,000:0.01 / $5,000:0.05)
input bool   UseCompound      = false;    // true = 잔고에 비례해 랏 자동 (아래 RiskUnitUSD)
input double RiskUnitUSD      = 1000.0;   // 복리: 이 금액($)마다 0.01랏 (기본 $1,000당 0.01랏)
input double MaxLots          = 10.0;     // 복리 랏 상한 (0.01랏 단위 아님, 랏 단위)
// --- 진입 (F1 돌파) ---
input double InpMaxSpread     = 0.40;     // 최대 스프레드 ($/oz = 가격 단위 · 0=검사 안 함)
input int    InpBBPeriod      = 30;       // 볼린저 기간
input double InpBBK           = 2.0;      // 볼린저 배수
input int    InpATRPeriod     = 14;       // ATR 기간
input int    InpADXPeriod     = 14;       // ADX 기간
input double InpADXMax        = 30.0;     // ADX 가 이 값보다 작을 때만 진입
// --- 청산 3중 안전장치 ---
input double InpATRSL         = 3.0;      // 1) 손절 = ATR x 3.0
input double InpTrailTrigger  = 1.0;      // 2) +1.0 ATR 에서 트레일링 활성
input double InpTrailATR      = 2.0;      //    고점(저점)에서 2.0 ATR 되돌림에 청산
input double InpTrailLock     = 0.5;      //    최소 +0.5 ATR 잠금
input bool   InpUseCCIExit    = true;     // 3) CCI 0선 재이탈 청산 켜기 (백테스트 최종안 A)
input int    InpCCIPeriod     = 20;       //    CCI 기간 (0선 청산용)
input int    InpMaxHoldBars   = 240;      // 시간청산: H1 봉 240개(10일)
input int    InpEntryMaxLagMin= 10;       // 봉 마감 후 이 시간(분) 안에만 진입
// --- 진입 자동 브레이크 (기본 꺼짐 — 켜야 작동) ---
input bool   UseFreqFilter    = false;    // true = 아래 24시간 한도·수익 잠금 작동 (false = 백테스트와 동일)
input int    MaxTradesPer24h  = 5;        // 24시간 최대 진입 횟수 (0=사용 안 함)
input double QuietHours       = 3.0;      // 이 시간(시간) 동안 진입이 없으면 차단 해제
input double ProfitLockPercent= 50.0;     // 기준자산 대비 수익 목표 % (0=사용 안 함)
input double RestHours        = 24.0;     // 목표 달성 뒤 신규 진입 쉬는 시간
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

// --- 진입 자동 브레이크 상태 ---
#define FREQ_SLOTS 32                     // 24시간 창에 담을 수 있는 진입 시각 수
datetime g_entryT[FREQ_SLOTS];            // 진입 시각 링 버퍼
int      g_entryNext      = 0;
bool     g_freqBlocked    = false;        // 빈도 차단 래치
double   g_lockBase       = 0.0;          // 수익 잠금 기준 자산
bool     g_locked         = false;        // 수익 잠금 상태
datetime g_lockTime       = 0;
datetime g_baseDay        = 0;
int      g_lastFilterLogSec = 0;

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

// CCI 는 음수·0 이 정상값입니다. EMPTY_VALUE(계산 불가)만 걸러냅니다.
bool ValidCCI(double v)
{
   if(v != v) return(false);
   if(v >= EMPTY_VALUE) return(false);
   if(v <= -EMPTY_VALUE) return(false);
   return(true);
}

// 이번에 넣을 랏 — 고정(FixedLots) 또는 잔고 복리(RiskUnitUSD 당 0.01랏)
double CalcLots()
{
   double lots = FixedLots;
   if(UseCompound)
   {
      double unit = (RiskUnitUSD > 1.0) ? RiskUnitUSD : 1000.0;
      double blocks = MathFloor(AccountBalance() / unit);
      if(blocks < 1.0) blocks = 1.0;
      lots = blocks * 0.01;
   }
   double step = (g_lotStep > 0.0) ? g_lotStep : 0.01;
   lots = MathFloor(lots / step + 0.0000001) * step;
   if(lots < g_lotMin) lots = g_lotMin;
   if(MaxLots > 0.0 && lots > MaxLots) lots = MaxLots;
   return(NormalizeDouble(lots, 2));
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

double CCIAt(int shift)
{
   double v = iCCI(NULL, PERIOD_H1, InpCCIPeriod, PRICE_TYPICAL, shift);
   if(!ValidCCI(v)) return(0.0);
   return(v);
}

// CCI(20) 0선 재이탈 청산 판정 — 마감이 확정된 봉(shift=1)의 값만 씁니다.
//  롱 : 직전 확정봉 CCI >= 0 → 이번 확정봉 CCI < 0
//  숏 : 직전 확정봉 CCI <= 0 → 이번 확정봉 CCI > 0
bool CCIExitHit(int dir)
{
   if(!InpUseCCIExit) return(false);
   if(InpCCIPeriod <= 1) return(false);
   if(iBars(NULL, PERIOD_H1) < InpCCIPeriod + 30) return(false);
   double c1 = iCCI(NULL, PERIOD_H1, InpCCIPeriod, PRICE_TYPICAL, 1);
   double c2 = iCCI(NULL, PERIOD_H1, InpCCIPeriod, PRICE_TYPICAL, 2);
   if(!ValidCCI(c1) || !ValidCCI(c2)) return(false);
   if(dir > 0 && c2 >= 0.0 && c1 < 0.0) return(true);
   if(dir < 0 && c2 <= 0.0 && c1 > 0.0) return(true);
   return(false);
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

//============================== 진입 자동 브레이크 ==================
//  A) 진입 빈도 차단   B) 수익 달성 후 잠금
//  두 판정 모두 CanOpenNewTrade() 한 곳에서 내립니다.
datetime DayStart(datetime t)
{
   int sec = (int)t % 86400;
   if(sec < 0) sec = 0;
   return((datetime)(t - sec));
}

void SaveProfitLock()
{
   SetGV("lockbase", g_lockBase);
   SetGV("locktime", (double)g_lockTime);
   SetGV("baseday",  (double)g_baseDay);
   SetGV("locked",   g_locked ? 1.0 : 0.0);
}

void InitFilterState()
{
   // 진입 시각 링 버퍼 복원
   g_entryNext = (int)GetGV("entnext");
   if(g_entryNext < 0 || g_entryNext >= FREQ_SLOTS) g_entryNext = 0;
   for(int i = 0; i < FREQ_SLOTS; i++)
      g_entryT[i] = (datetime)GetGV("ent" + IntegerToString(i));
   g_freqBlocked = (GetGV("freqblocked") > 0.5);
   g_lastFilterLogSec = 0;

   // 수익 잠금 상태 복원
   g_lockBase = GetGV("lockbase");
   g_lockTime = (datetime)GetGV("locktime");
   g_baseDay  = (datetime)GetGV("baseday");
   g_locked   = (GetGV("locked") > 0.5);
   if(g_lockBase <= 0.0)
   {
      g_lockBase = AccountEquity();
      g_baseDay = DayStart(TimeCurrent());
      SaveProfitLock();
   }
   if(g_baseDay <= 0) g_baseDay = DayStart(TimeCurrent());
}

// 전략테스터를 매번 깨끗한 상태로 시작하기 위한 초기화
void ResetFilterState()
{
   for(int i = 0; i < FREQ_SLOTS; i++)
   {
      string nm = g_prefix + "ent" + IntegerToString(i);
      if(GlobalVariableCheck(nm)) GlobalVariableDel(nm);
      g_entryT[i] = 0;
   }
   string keys[6];
   keys[0] = "entnext"; keys[1] = "freqblocked"; keys[2] = "lockbase";
   keys[3] = "locktime"; keys[4] = "baseday"; keys[5] = "locked";
   for(int k = 0; k < 6; k++)
   {
      string n2 = g_prefix + keys[k];
      if(GlobalVariableCheck(n2)) GlobalVariableDel(n2);
   }
   g_entryNext = 0; g_freqBlocked = false; g_locked = false;
   g_lockBase = 0.0; g_lockTime = 0; g_baseDay = 0;
}

void RecordEntryTime(datetime t)
{
   if(t <= 0) t = TimeCurrent();
   int slot = g_entryNext % FREQ_SLOTS;
   if(slot < 0) slot = 0;
   g_entryT[slot] = t;
   g_entryNext = (g_entryNext + 1) % FREQ_SLOTS;
   SetGV("ent" + IntegerToString(slot), (double)t);
   SetGV("entnext", (double)g_entryNext);
}

bool EntryAlreadyRecorded(datetime t)
{
   for(int i = 0; i < FREQ_SLOTS; i++)
      if(g_entryT[i] > 0 && MathAbs((double)(g_entryT[i] - t)) <= 120.0) return(true);
   return(false);
}

void EnsureEntryRecorded(datetime t)
{
   if(t <= 0) return;
   if(EntryAlreadyRecorded(t)) return;
   RecordEntryTime(t);
}

// 최근 24시간 진입 횟수와 가장 최근 진입 시각
int EntriesLast24h(datetime now, datetime &lastEntry)
{
   int n = 0;
   lastEntry = 0;
   for(int i = 0; i < FREQ_SLOTS; i++)
   {
      datetime t = g_entryT[i];
      if(t <= 0) continue;
      if(t > now) continue;                       // 시계 역행 보호
      if(now - t < 86400) n++;
      if(t > lastEntry) lastEntry = t;
   }
   return(n);
}

// A) 진입 빈도 차단 — 상태가 바뀔 때만 로그
bool FreqFilterBlocks()
{
   if(MaxTradesPer24h <= 0) return(false);
   datetime lastEntry = 0;
   int n = EntriesLast24h(TimeCurrent(), lastEntry);

   if(!g_freqBlocked)
   {
      if(n >= MaxTradesPer24h)
      {
         g_freqBlocked = true;
         SetGV("freqblocked", 1.0);
         Print("24시간 ", n, "회 진입 — 신규 진입 차단 (기준 ", MaxTradesPer24h,
               "회 · 해제에는 ", DoubleToString(QuietHours, 1), "시간 조용해야 함)");
         return(true);
      }
      return(false);
   }

   double quietNeed = MathMax(QuietHours, 0.5) * 3600.0;
   bool quietOk = (lastEntry <= 0) || ((double)(TimeCurrent() - lastEntry) >= quietNeed);
   if(quietOk && n < MaxTradesPer24h)
   {
      g_freqBlocked = false;
      SetGV("freqblocked", 0.0);
      Print("최근 ", DoubleToString(QuietHours, 1), "시간 진입 없음 — 신규 진입 차단 해제 (24시간 ",
            n, "회)");
      return(false);
   }
   return(true);
}

// B) 수익 달성 후 자동 휴식 — 매 틱마다 자산을 보고 잠금/해제를 정합니다
void UpdateProfitLock()
{
   if(!UseFreqFilter) return;                    // 자동 브레이크 꺼져 있음 (기본 = 백테스트와 동일)
   if(ProfitLockPercent <= 0.0) return;
   double target  = MathMax(ProfitLockPercent, 1.0) / 100.0;
   double restSec = MathMax(RestHours, 1.0) * 3600.0;
   double eq = AccountEquity();
   datetime today0 = DayStart(TimeCurrent());

   if(!g_locked)
   {
      // 매일 00:00 기준값 갱신 (잠금 중에는 갱신하지 않음 — 잠금이 스스로 풀리면 안 됨)
      if(g_baseDay != today0 || g_lockBase <= 0.0)
      {
         g_baseDay = today0;
         g_lockBase = eq;
         SaveProfitLock();
      }
      if(eq >= g_lockBase * (1.0 + target))
      {
         g_locked = true;
         g_lockTime = TimeCurrent();
         SaveProfitLock();
         Print("수익 ", DoubleToString(ProfitLockPercent, 0), "% 도달 — ",
               DoubleToString(RestHours, 0), "시간 신규 진입 잠금 (기준 $",
               DoubleToString(g_lockBase, 2), " → 현재 $", DoubleToString(eq, 2), ")");
      }
      return;
   }

   if((double)(TimeCurrent() - g_lockTime) >= restSec)
   {
      g_locked = false;
      g_lockBase = eq;
      g_baseDay = today0;
      SaveProfitLock();
      Print("잠금 해제 — ", DoubleToString(RestHours, 0), "시간 경과. 새 기준 자산 $",
            DoubleToString(g_lockBase, 2), " (다음 목표 +", DoubleToString(ProfitLockPercent, 0), "%)");
   }
}

//★ 신규 진입 허용 판정 — OrderSend 직전에 부르는 단일 판정 지점
bool CanOpenNewTrade()
{
   if(!UseFreqFilter) return(true);                        // 자동 브레이크 꺼짐 → 항상 허용
   if(ProfitLockPercent > 0.0 && g_locked) return(false);   // 수익 잠금 중
   if(FreqFilterBlocks()) return(false);                   // 24시간 진입 한도 초과
   return(true);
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
   return("xauusd_h1_f1cci0_" + IntegerToString(InpMagic) + "_" + tail + ".csv");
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
   // 최종 방어선 — 다른 경로로 불려도 필터를 반드시 통과해야 주문이 나갑니다
   if(!CanOpenNewTrade()) return(false);

   RefreshRates();
   double lots = CalcLots();
   double price = (dir > 0) ? MarketInfo(Symbol(), MODE_ASK) : MarketInfo(Symbol(), MODE_BID);
   double slDist = InpATRSL * atrVal;
   double sl = NormalizeDouble(price - dir * slDist, g_digits);
   int id = (int)iTime(NULL, PERIOD_H1, 1);
   string cmt = StringConcatenate("f1c", id, (dir > 0) ? "B" : "S");
   color clr = clrNONE;
   if(dir > 0) clr = clrDodgerBlue;
   else        clr = clrOrangeRed;

   int ticket = OrderSend(Symbol(), (dir > 0) ? OP_BUY : OP_SELL, lots, price,
                          InpSlippage, sl, 0.0, cmt, InpMagic, 0, clr);
   if(ticket < 0)
   {
      // 브로커가 손절가를 거부(130/131)하면 손절 없이 진입하고 이어서 손절을 붙입니다
      int err = GetLastError();
      if(err == 130 || err == 131)
      {
         Print("[알림] 손절가가 브로커 허용범위를 벗어나 손절 없이 진입합니다 (err=", err, ")");
         ticket = OrderSend(Symbol(), (dir > 0) ? OP_BUY : OP_SELL, lots, price,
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

   RecordEntryTime(TimeCurrent());   // 진입 시각 기록 (24시간 창 계산용)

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
   LogOrder("OPEN", dir, lots, fill, spread, atrVal, adxVal, cmt);
   Print("[진입] ", DirectionText(dir), " ", DoubleToString(lots, 2), "랏 @ ",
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
      EnsureEntryRecorded(OrderOpenTime());   // 복구한 포지션도 진입 1회로 셀니다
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
   s = s + "XAUUSD H1 F1+CCI0 데모 EA · magic " + IntegerToString(InpMagic) + "\n";
   s = s + "랏 " + DoubleToString(CalcLots(), 2)
         + (UseCompound ? " (복리 $" + DoubleToString(RiskUnitUSD, 0) + "당 0.01)" : " (고정)") + "\n";
   s = s + "스프레드 $" + DoubleToString(SpreadNow(), 2) + " / 최대 $" + DoubleToString(InpMaxSpread, 2)
         + " · ADX<" + DoubleToString(InpADXMax, 0) + "\n";
   s = s + "CCI(" + IntegerToString(InpCCIPeriod) + ") " + DoubleToString(CCIAt(1), 1)
         + (InpUseCCIExit ? " · 0선청산 ON" : " · 0선청산 OFF") + "\n";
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
   // --- 자동 브레이크 상태 ---
   if(UseFreqFilter)
   {
      datetime lastE = 0;
      int n24 = EntriesLast24h(TimeCurrent(), lastE);
      s = s + "24h 진입 " + IntegerToString(n24) + " / " + IntegerToString(MaxTradesPer24h)
            + (g_freqBlocked ? " · 빈도차단" : "") + "\n";
      if(ProfitLockPercent > 0.0)
      {
         double baseE = (g_lockBase > 0.0) ? g_lockBase : AccountEquity();
         if(g_locked)
         {
            int leftMin = (int)MathMax(0.0, RestHours * 60.0 - (double)(TimeCurrent() - g_lockTime) / 60.0);
            s = s + "수익잠금 ON · 해제까지 " + IntegerToString(leftMin / 60) + "시간 "
                  + IntegerToString(leftMin % 60) + "분\n";
         }
         else
         {
            double pctNow = (baseE > 0.0) ? (AccountEquity() / baseE - 1.0) * 100.0 : 0.0;
            s = s + "오늘 " + DoubleToString(pctNow, 1) + "% / 목표 +"
                  + DoubleToString(ProfitLockPercent, 0) + "%\n";
         }
      }
   }
   else
   {
      s = s + "자동 브레이크 OFF (백테스트 최종안 A 와 동일)\n";
   }
   s = s + "데모 계좌에서만 동작합니다.";
   Comment(s);
}

//============================== MT4 이벤트 ========================
int OnInit()
{
   LoadSymbolSpecs();
   g_prefix = "XF1C_" + IntegerToString(InpMagic) + "_";

   // ---------- 전략테스터는 지난 실행의 전역변수를 물려받지 않게 초기화 ----------
   if(IsTesting())
   {
      DeleteState();
      ResetFilterState();
   }
   InitFilterState();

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

   // 복구한 거래도 '진입 1회'로 셉니다(24시간 빈도 계산이 실제와 어긋나지 않게)
   if(g_tr.active && g_tr.entryBar > 0) EnsureEntryRecorded((datetime)(g_tr.entryBar + 3600));

   Print("계좌 ", AccountNumber(), " · ", AccountCompany(), " · 잔고 ", DoubleToString(AccountBalance(), 2),
         " · 심볼 ", Symbol(), " · 계약단위 ", DoubleToString(g_contractSize, 2), "oz/랏",
         " · 최소랏 ", DoubleToString(g_lotMin, 2), " · 스탑레벨 ", IntegerToString((int)(g_stopLevel / g_point)), "pt");
   Print("규칙: 볼린저(", IntegerToString(InpBBPeriod), ",", DoubleToString(InpBBK, 1),
         ") 돌파 · ADX<", DoubleToString(InpADXMax, 0), " · SL ATRx", DoubleToString(InpATRSL, 1),
         " · 트레일 +", DoubleToString(InpTrailTrigger, 1), "→", DoubleToString(InpTrailATR, 1),
         " ATR(잠금 ", DoubleToString(InpTrailLock, 1), ") · CCI(", IntegerToString(InpCCIPeriod),
         ") 0선 청산 ", (InpUseCCIExit ? "ON" : "OFF"), " · ",
         IntegerToString(InpMaxHoldBars), "봉 시간청산 · ", DoubleToString(CalcLots(), 2), "랏 단발");
   Print("랏 설정: ",
         (UseCompound ? ("복리 — 잔고 $" + DoubleToString(RiskUnitUSD, 0) + " 당 0.01랏 (상한 " + DoubleToString(MaxLots, 2) + ")")
                      : ("고정 " + DoubleToString(FixedLots, 2) + "랏")),
         " · 지금 랏 ", DoubleToString(CalcLots(), 2));
   Print("로그: MQL4/Files/", LogFileName("orders"), " , ", LogFileName("cycles"));
   if(UseFreqFilter)
      Print("자동 브레이크 ON: 24시간 ", MaxTradesPer24h, "회 초과 시 신규 진입 차단(조용히 ",
            DoubleToString(QuietHours, 1), "시간이면 해제) · 기준자산 $", DoubleToString(g_lockBase, 2),
            " 대비 +", DoubleToString(ProfitLockPercent, 0), "% 달성 시 ",
            DoubleToString(RestHours, 0), "시간 잠금");
   else
      Print("자동 브레이크 OFF — 백테스트 최종안 A 와 같은 조건으로 돌립니다.");
   UpdateProfitLock();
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

   // 수익 잠금 판정은 포지션 유무와 상관없이 매 틱 확인합니다(보유 중 평가이익으로도 달성 가능)
   UpdateProfitLock();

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
         // (1) CCI(20) 0선 재이탈 청산 — 마감이 끝난 봉(shift=1) 확정값으로만 판정합니다.
         //     백테스트는 '봉 종가 판정 → 다음 봉 시가 청산' 이므로, 새 봉이 열린 지금 청산하는 것이 가장 가깝습니다.
         if(CCIExitHit(g_tr.dir))
         {
            double cciNow = CCIAt(1);
            CloseTrade("CCI0", "CCI(" + IntegerToString(InpCCIPeriod) + ") "
                       + DoubleToString(cciNow, 1) + " crossed 0");
            UpdateHud();
            return;
         }

         // (2) 트레일링 — 방금 마감된 봉의 고점/저점까지 반영한 뒤 레벨을 확정
         double fav = (g_tr.dir > 0) ? iHigh(NULL, PERIOD_H1, 1) : iLow(NULL, PERIOD_H1, 1);
         if(ValidNum(fav))
         {
            if(g_tr.dir > 0) g_tr.peak = MathMax(g_tr.peak, fav);
            else             g_tr.peak = MathMin(g_tr.peak, fav);
         }
         TrailCheck(g_tr.peak);
         if(!g_tr.active)
         {
            UpdateHud();
            return;
         }

         // (3) 시간청산 — 240봉(10일) 경과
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
   if(InpMaxSpread > 0.0 && spread > InpMaxSpread)
   {
      Print("[건너뜀] 스프레드 $", DoubleToString(spread, 2), " > $", DoubleToString(InpMaxSpread, 2),
            " — 신호는 있었지만 진입 안 함");
      LogOrder("SKIP_SPREAD", sig, 0.0, 0.0, spread, atrVal, adxVal, "spread");
      UpdateHud();
      return;
   }

   // ---------- 자동 브레이크: 빈도 차단 + 수익 잠금 ----------
   if(!CanOpenNewTrade())
   {
      string why = (ProfitLockPercent > 0.0 && g_locked) ? "profitlock" : "freq";
      int nowSec = (int)TimeCurrent();
      if(nowSec - g_lastFilterLogSec >= 3600)
      {
         g_lastFilterLogSec = nowSec;
         if(why == "profitlock")
            Print("[건너뜀] 수익 목표 달성으로 신규 진입 잠금 중 — 신호를 버렸습니다 (해제까지 ",
                  DoubleToString(RestHours, 0), "시간 기준)");
         else
            Print("[건너뜀] 24시간 진입 한도(", MaxTradesPer24h, "회)로 신규 진입 차단 중 — 신호를 버렸습니다");
      }
      LogOrder("SKIP_FILTER", sig, 0.0, 0.0, spread, atrVal, adxVal, why);
      UpdateHud();
      return;
   }

   OpenTrade(sig, atrVal, adxVal, spread);
   UpdateHud();
}
//+------------------------------------------------------------------+
