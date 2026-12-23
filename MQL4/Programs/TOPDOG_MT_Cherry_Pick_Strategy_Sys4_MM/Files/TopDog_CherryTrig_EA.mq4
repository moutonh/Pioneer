//+------------------------------------------------------------------+
//| TopDog_CherryTrig_EA.mq4                                         |
//| CherryTrig v7.7 signals + TopDog trade rules in ONE EA, no file. |
//|                                                                  |
//| Signal (last closed bar):                                        |
//|   1 = SETUP==1 and MT_UP_Stoc==1    -> BUY if MACD rising        |
//|   2 = SETUP==2 and MT_Down_Stoc==2  -> SELL if MACD falling      |
//| One trade per sequence, one open trade at a time.                |
//| SL = signal bar range + 20 points, TP = 1.5 x SL.                |
//|                                                                  |
//| No "#property strict": the includes are compiled the same way as |
//| in the indicator. The include files are NOT modified.            |
//+------------------------------------------------------------------+
#property copyright ""

#define CHECK_ARRAY_INDEX(array, index) CheckArrayIndex(array, #array, __FUNCTION__, __LINE__, index)
//--- v7.3: the include files (and the files they pull in, e.g. EA_Debug_LogV2.mqh, FG_Global_VariablesV4/V5/V6.mqh)
//--- must not add fields to this indicator's Inputs tab. While they are compiled, extern/input mean "nothing",
//--- so their variables become ordinary globals with the same default value. The include files are NOT modified.
//--- (If the compiler ever complains about these 6 lines, delete them - only the Inputs tab is affected.)
#define extern
#define input
#define sinput
#include <FG_Global_VariablesV7.mqh>
//#include <EA_Debug_LogV2.mqh>
#include <FG_IndicatorsV9_1.mqh>
#include <FG_K_D_MomV4.mqh>
#include <FG_TriggersV7.mqh>
#undef extern
#undef input
#undef sinput


//--- EA inputs
input double RiskAmount        = 50;     // Risk per trade in account currency
input int    MagicNumber       = 1;
input int    CalcBars          = 2000;   // Bars calculated on every new bar (indicator default 2000)
input bool   EnableLiveTrading = false;  // Must be true to send orders outside the Strategy Tester
input bool   LogSignals        = true;   // Print every bar that carries a signal value
input bool   RepaintCheck      = true;   // Report bars whose value changes after the EA has seen it

#define WARMUP_BARS 600                  // same warm-up as the indicator
#define HISTORY     100                  // signal bars remembered for the repaint check

//--- globals taken over unchanged from the indicator (the includes may use them)
int    LinesWidth = 0;
double SETUP_MT_Stoc[];                  // 1 = UP at MT stoc extreme, 2 = DOWN, 0 = none

double trends[];
double ha1u[], ha1d[], ha2u[], ha2d[], ha3u[], ha3d[], ha4u[], ha4d[], ha5u[], ha5d[];
double ha6u[], ha6d[], ha7u[], ha7d[], ha8u[], ha8d[], ha9u[], ha9d[], ha10u[], ha10d[];
double ha11u[], ha11d[], ha12u[], ha12d[], ha13u[], ha13d[], ha14u[], ha14d[], ha15u[], ha15d[];

int subWindow = -1;
int shortSearch = 0;                     // v7.3: was extern (showed up in Inputs)


double MT_MomWave3UP[],MT_MomWave3DOWN[],MT_MomWave2UP[],MT_MomWave2DOWN[],MT_X_Mark_The_SpotUP[],MT_X_Mark_The_SpotDOWN[],MT_Impulse_Without_retraceUP[],MT_Impulse_Without_retraceDOWN[];

double MT_UP_MOMentum[];
double MT_DOWN_MOMentum[];

//--- EA state
datetime g_lastBar = 0;
bool     g_buyUsed = false, g_sellUsed = false, g_stateInit = false;
datetime g_histTime[HISTORY];
int      g_histVal[HISTORY];
int      g_histPos = 0;
int      g_calcs = 0, g_repaints = 0, g_buySignals = 0, g_sellSignals = 0, g_ordersOK = 0, g_ordersFailed = 0;
double   g_calcSeconds = 0;
string   g_lastProblem = "";

//--- indicator functions, unchanged
void Populate_SETUP_MT_Stoc()
  {
   ArrayResize(SETUP_MT_Stoc, LookBack + 2);
   ArrayInitialize(SETUP_MT_Stoc, 0);
   for(int i = 1; i <= LookBack; i++)
     {
      if(SETUP[i] == 1 && MT_UP_Stoc[i] == 1)
        {
         SETUP_MT_Stoc[i] = 1;
        }
      else
        {
         if(SETUP[i] == 2 && MT_Down_Stoc[i] == 2)
           {
            SETUP_MT_Stoc[i] = 2;
           }
        }
     }
  }

void Populate_SETUParray()
  {
//-- To clear up the dashboard only display colors in the direction of the setup
//-- Determine the the SETUP =1 or =2 for the MAXbars/LookBack for each bar
//--- Notice the count of the different setups
   GetSETUPcnt();

   ArrayResize(SETUP,LookBack + 2);

   for(int t=1; t <= LookBack; t++)
     {
      SETUP[t] = 0;

      if(DOWN_SETUP_COUNT[t] >= Req_SETUPS)
        {
         SETUP[t] = 2;
        }
      if(UP_SETUP_COUNT[t] >= Req_SETUPS)
        {
         SETUP[t] = 1;
        }
     }
  }

int GetSetup(int i)
  {
   int SetupUP = 0;
   int SetupDOWN = 0;
   int ret = 0;
//---
//---   UP counter
//---
   if(MT_MA_Trend_Angle[i] == 1 && MT_Wavecount[i] <5 && MT_UP_Stoc[i] ==1)
      SetupUP = SetupUP+1;
   if(MT_MA_Trend_Angle[i] == 2 && MT_Wavecount[i] >6 && MT_UP_Stoc[i] ==1)
      SetupUP = SetupUP+1;
//      CHECK_ARRAY_INDEX(FirstCycleAfter_X, i);
   if(ST_Rubberband[i] ==1)
      SetupUP = SetupUP+1;
   if(MT_ReloadPattern[i] ==1 && MT_UP_Stoc[i] ==1)
      SetupUP = SetupUP+1;

   if(FirstCycleAfter_X[i] ==1)
      SetupUP = SetupUP+1;
   if(FirstCycleAfter_DADturns[i] ==1)
      SetupUP = SetupUP+1;

   if(ST_ReloadPattern[i] ==1)
      SetupUP = SetupUP+1;
   if(MT_Rubberband[i] ==1)
      SetupUP = SetupUP+1;
   if(MT_MOM_Wave3[i]  ==1 &&  MT_UP_Stoc[i] ==1)
      SetupUP = SetupUP+1;
   if(MT_MOM_Wave2[i]  ==1 && MT_Stoc_K[i] < 50)
      SetupUP = SetupUP+1;
   if(X_Marks_the_spot[i] ==1)
      SetupUP = SetupUP+1;
   if(ImpulseWithoutRetrace[i] ==1)
      SetupUP = SetupUP+1;
   if(MT_Divergence_UP_Counter[i] >0 && MT_UP_Stoc[i] ==1)
      SetupUP = SetupUP+1;
   if(MT_Divergence_UP_Counter[i] == 4 && MT_UP_Stoc[i] ==1)
      SetupUP = SetupUP+1;
   //if(LT_Conservative[i] ==1)
   //   SetupUP = SetupUP+1;

//---
//---   DOWN counter
//---

   if(MT_MA_Trend_Angle[i] == 2 && MT_Wavecount[i] <5  && MT_Down_Stoc[i] ==2)
      SetupDOWN = SetupDOWN+1;
   if(MT_MA_Trend_Angle[i] == 1 && MT_Wavecount[i] >6  && MT_Down_Stoc[i] ==2)
      SetupDOWN = SetupDOWN+1;

   if(MT_Divergence_DOWN_Counter[i] >0 && MT_Down_Stoc[i] ==2)
      SetupDOWN = SetupDOWN+1;
   if(MT_Divergence_DOWN_Counter[i] == 4 && MT_Down_Stoc[i] ==2)
      SetupDOWN = SetupDOWN+1;

   if(ST_ReloadPattern[i] ==2)
      SetupDOWN = SetupDOWN+1;
   if(MT_ReloadPattern[i] ==2  && MT_Down_Stoc[i] ==2)
      SetupDOWN = SetupDOWN+1;

   if(FirstCycleAfter_X[i] ==2)
      SetupDOWN = SetupDOWN+1;
   if(FirstCycleAfter_DADturns[i] ==2)
      SetupDOWN = SetupDOWN+1;

   if(MT_MOM_Wave3[i]  ==2  &&  MT_Down_Stoc[i] ==2)
      SetupDOWN = SetupDOWN+1;
   if(MT_MOM_Wave2[i]  ==2 && MT_Stoc_K[i] > 50)
      SetupDOWN = SetupDOWN+1;

   if(X_Marks_the_spot[i] ==2)
      SetupDOWN = SetupDOWN+1;
   if(ImpulseWithoutRetrace[i] ==2)
      SetupDOWN = SetupDOWN+1;

   if(MT_Rubberband[i] ==2)
      SetupDOWN = SetupDOWN+1;
   if(ST_Rubberband[i] ==2)
      SetupDOWN = SetupDOWN+1;
   //if(LT_Conservative[i] ==2)
   //   SetupDOWN = SetupDOWN+1;

   if(SetupUP > 0 && SetupDOWN == 0)
     {
      ret = 1;
      //  ArrowTimeless(StringConcatenate("WaveCount SwingHighCounter", i), Time[i], Low[i] - 250 * Point, clrGreen, 174);
     }
   else
     {
      if(SetupDOWN > 0 && SetupUP == 0)
        {
         ret = 2;

        }
      else
        {
         // mixed
        }
     }

   return(ret);
  }

int PopulateOther()
  {
   ArraySetAsSeries(CandleClose, true);
   ArraySetAsSeries(CandleOpen, true);
   ArraySetAsSeries(CandleHigh, true);
   ArraySetAsSeries(CandleLow, true);
   ArraySetAsSeries(CandleTime, true);
   ArraySetAsSeries(CandleVolume, true);

// Make everything LookBack + 5 for consistency
   ArrayResize(CandleClose, LookBack + 150);
   ArrayResize(CandleOpen, LookBack + 150);
   ArrayResize(CandleHigh, LookBack + 150);
   ArrayResize(CandleLow, LookBack + 150);
   ArrayResize(CandleTime, LookBack + 150);
   ArrayResize(CandleVolume, LookBack + 150);

// Copy the same amount as array size
   actualCopied = CopyClose(currentSymbol, currentTimeframe, 0, LookBack + 150, CandleClose);
   CopyOpen(currentSymbol, currentTimeframe, 0, LookBack + 150, CandleOpen);
   CopyHigh(currentSymbol, currentTimeframe, 0, LookBack + 150, CandleHigh);
   CopyLow(currentSymbol, currentTimeframe, 0, LookBack + 150, CandleLow);
   CopyTime(currentSymbol, currentTimeframe, 0, LookBack + 150, CandleTime);
   CopyTickVolume(currentSymbol, currentTimeframe, 0, LookBack + 150, CandleVolume);

   if(actualCopied <= 0)            // v7.4: Copy*() can fail on offline (window) charts -> use the chart's own series
     {
      int nOwn = MathMin(LookBack + 150, Bars);
      for(int k = 0; k < nOwn; k++)
        {
         CandleClose[k]  = Close[k];
         CandleOpen[k]   = Open[k];
         CandleHigh[k]   = High[k];
         CandleLow[k]    = Low[k];
         CandleTime[k]   = Time[k];
         CandleVolume[k] = (datetime)Volume[k];
        }
      actualCopied = nOwn;
     }

   return(0);
  }

int Populate_SETUP()
  {
//ArrayResize(SETUP,LookBack + 2);
   ArrayResize(D_K_MOM,LookBack + 2);
   for(int i=1; i <= LookBack; i++)
     {
      if(GetSetup(i) == 1)
        {
         D_K_MOM[i] =1;
         // SETUP[i] = 1;
        }
      if(GetSetup(i) == 2)
        {
         D_K_MOM[i] =2;
         // SETUP[i] = 2;
        }
     }
   return(0);
  }

//+------------------------------------------------------------------+
//| In the indicator the arrow rows are chart buffers. Here they are |
//| plain arrays, kept in case an include reads them.                |
//+------------------------------------------------------------------+
#define PREP_ARROW(a) { ArraySetAsSeries(a, false); ArrayResize(a, Bars); ArrayInitialize(a, EMPTY_VALUE); ArraySetAsSeries(a, true); }

void PrepareArrowArrays()
  {
   PREP_ARROW(ha1u);
   PREP_ARROW(ha1d);
   PREP_ARROW(ha2u);
   PREP_ARROW(ha2d);
   PREP_ARROW(ha3u);
   PREP_ARROW(ha3d);
   PREP_ARROW(ha4u);
   PREP_ARROW(ha4d);
   PREP_ARROW(ha5u);
   PREP_ARROW(ha5d);
   PREP_ARROW(ha6u);
   PREP_ARROW(ha6d);
   PREP_ARROW(ha7u);
   PREP_ARROW(ha7d);
   PREP_ARROW(ha8u);
   PREP_ARROW(ha8d);
   PREP_ARROW(ha9u);
   PREP_ARROW(ha9d);
   PREP_ARROW(ha10u);
   PREP_ARROW(ha10d);
   PREP_ARROW(ha11u);
   PREP_ARROW(ha11d);
   PREP_ARROW(ha12u);
   PREP_ARROW(ha12d);
   PREP_ARROW(ha13u);
   PREP_ARROW(ha13d);
   PREP_ARROW(ha14u);
   PREP_ARROW(ha14d);
   PREP_ARROW(ha15u);
   PREP_ARROW(ha15d);
  }
//+------------------------------------------------------------------+
//| Same calls, same order as RunCalculation() in the indicator      |
//+------------------------------------------------------------------+
void RunCalculation()
  {
   LookBack         = CalcBars;
   currentSymbol    = Symbol();
   currentTimeframe = Period();
   PrepareArrowArrays();

   PopulateOther();
   Populate_Indicator_Arrays();
   Populate_SETUParray();
   Populate_K_D_MOM_Arrays();
   Populate_Trigger_Arrays();
   PopulateTomDeMarkArrays();
   CheckMAResistance(1);
   ClearArray(AfterLOSS_filter);
   ArrayResize(AfterLOSS_filter, LookBack + 2);
   Populate_KDMOM_TRIGGER_cnt();
   Populate_SETUP_MT_Stoc();
  }
//+------------------------------------------------------------------+
void Problem(const string msg)
  {
   if(msg == g_lastProblem)
      return;
   g_lastProblem = msg;
   Print(msg);
   Comment(msg);
  }
//+------------------------------------------------------------------+
//| Did a bar the EA already evaluated get a different value now?    |
//+------------------------------------------------------------------+
void CheckRepaint()
  {
   for(int k = 0; k < HISTORY; k++)
     {
      if(g_histTime[k] == 0)
         continue;
      int sh = iBarShift(NULL, 0, g_histTime[k], true);
      if(sh < 1 || sh > LookBack)
         continue;
      int now = (int)SETUP_MT_Stoc[sh];
      if(now != g_histVal[k])
        {
         g_repaints++;
         if(g_repaints <= 50)
            Print("REPAINT: bar ", TimeToString(g_histTime[k]), " was ", g_histVal[k], ", is now ", now);
         g_histVal[k] = now;
        }
     }
   g_histTime[g_histPos] = Time[1];
   g_histVal[g_histPos]  = (int)SETUP_MT_Stoc[1];
   g_histPos = (g_histPos + 1) % HISTORY;
  }
//+------------------------------------------------------------------+
//| true if no 'want' occurs between the last 0 and the signal bar   |
//+------------------------------------------------------------------+
bool IsRunStart(int want)
  {
   for(int sh = 2; sh <= LookBack; sh++)
     {
      if(SETUP_MT_Stoc[sh] == 0)
         return(true);
      if(SETUP_MT_Stoc[sh] == want)
         return(false);
     }
   return(true);
  }
//+------------------------------------------------------------------+
double CalculateLotSize(string symbol, double stopLossDistance, double riskAmount)
  {
   if(stopLossDistance <= 0 || riskAmount <= 0)
      return(0);

   double minLot    = MarketInfo(symbol, MODE_MINLOT);
   double maxLot    = MarketInfo(symbol, MODE_MAXLOT);
   double lotStep   = MarketInfo(symbol, MODE_LOTSTEP);
   double point     = MarketInfo(symbol, MODE_POINT);
   double tickValue = MarketInfo(symbol, MODE_TICKVALUE);
   double tickSize  = MarketInfo(symbol, MODE_TICKSIZE);

   if(point <= 0)
      point = 0.00001;

// Backtest fix: calculate the tick value manually if it is zero
   if(tickValue <= 0.0000001)
     {
      double contractSize = MarketInfo(symbol, MODE_LOTSIZE);
      if(contractSize <= 0)
         contractSize = 100000;

      if(StringFind(symbol, "USD", 3) >= 0)
        {
         tickValue = tickSize * contractSize;
        }
      else
         if(StringFind(symbol, "USD", 0) >= 0)
           {
            double currentPrice = (MarketInfo(symbol, MODE_BID) + MarketInfo(symbol, MODE_ASK)) / 2;
            if(currentPrice > 0)
               tickValue = (tickSize / currentPrice) * contractSize;
           }
         else
           {
            tickValue = tickSize * contractSize;
           }
     }

   if(tickValue <= 0)
      return(minLot);

   double slPoints = stopLossDistance / point;
   double pipValue = tickValue;
   if(tickSize != point && tickSize > 0)
      pipValue = tickValue * (point / tickSize);

   double slValueFor1Lot = slPoints * pipValue;
   if(slValueFor1Lot <= 0)
      return(minLot);

   double lots = riskAmount / slValueFor1Lot;
   if(lotStep > 0)
      lots = MathFloor(lots / lotStep) * lotStep;

   if(lots < minLot)
      lots = minLot;
   else
      if(lots > maxLot)
         lots = maxLot;

   return(NormalizeDouble(lots, 2));
  }
int CountOpenTrades()
  {
   int n = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      if(!OrderSelect(i, SELECT_BY_POS, MODE_TRADES))
         continue;
      if(OrderSymbol() == Symbol() && OrderMagicNumber() == MagicNumber && OrderType() <= OP_SELL)
         n++;
     }
   return(n);
  }
void OpenTrade(int orderType)
  {
   string sym = Symbol();
   RefreshRates();   // the calculation takes time: get the latest price before sending
   double SL  = iHigh(NULL, 0, 1) - iLow(NULL, 0, 1) + Point * 20;

   double entryPrice = (orderType == OP_BUY) ? MarketInfo(sym, MODE_ASK) : MarketInfo(sym, MODE_BID);
   double stopLoss, takeProfit;
   if(orderType == OP_BUY)
     {
      stopLoss   = entryPrice - SL;
      takeProfit = entryPrice + SL * 1.5;
     }
   else
     {
      stopLoss   = entryPrice + SL;
      takeProfit = entryPrice - SL * 1.5;
     }
   stopLoss   = NormalizeDouble(stopLoss, Digits);
   takeProfit = NormalizeDouble(takeProfit, Digits);

   double lots = CalculateLotSize(sym, SL, RiskAmount);
   if(lots <= 0)
     {
      Print("ORDER NOT SENT: lot size is 0 (SL distance ", DoubleToString(SL, Digits), ")");
      g_ordersFailed++;
      return;
     }

   color clr = (orderType == OP_BUY) ? clrGreen : clrRed;
   int ticket = OrderSend(sym, orderType, lots, entryPrice, 3, stopLoss, takeProfit, "TopDog EA", MagicNumber, 0, clr);
   if(ticket > 0)
     {
      g_ordersOK++;
      Print("Trade OPENED: ticket ", ticket, (orderType == OP_BUY ? " BUY " : " SELL "), DoubleToString(lots, 2),
            " lots @ ", DoubleToString(entryPrice, Digits), " SL ", DoubleToString(stopLoss, Digits), " TP ", DoubleToString(takeProfit, Digits));
     }
   else
     {
      g_ordersFailed++;
      Print("ORDER FAILED: error ", GetLastError(), (orderType == OP_BUY ? " BUY " : " SELL "), DoubleToString(lots, 2),
            " lots SL ", DoubleToString(stopLoss, Digits), " TP ", DoubleToString(takeProfit, Digits));
     }
  }
//+------------------------------------------------------------------+
int OnInit()
  {
   if(CalcBars < 200)
     {
      Print("CalcBars must be at least 200");
      return(INIT_PARAMETERS_INCORRECT);
     }
   ArrayInitialize(g_histTime, 0);
   g_stateInit = false;
   g_buyUsed   = false;
   g_sellUsed  = false;
//--- live: never act on a bar already under way (stops a second entry after a restart)
   g_lastBar = IsTesting() ? 0 : iTime(NULL, 0, 0);
   if(!IsTesting())
      Comment("TopDog EA loaded - first evaluation at the next new bar",
              (EnableLiveTrading ? "" : "\nLIVE TRADING IS OFF (signals are logged only)"));
   return(INIT_SUCCEEDED);
  }
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   Comment("");
   DeleteRec();
   Print("TopDog EA summary: calculations ", g_calcs,
         ", average ", DoubleToString(g_calcs > 0 ? g_calcSeconds / g_calcs : 0, 3), " s",
         " | signals traded BUY ", g_buySignals, " SELL ", g_sellSignals,
         " | orders ok ", g_ordersOK, " failed ", g_ordersFailed,
         " | repainted bars ", g_repaints);
  }
//+------------------------------------------------------------------+
//| Remove any chart objects the calculation leaves behind           |
//+------------------------------------------------------------------+
void DeleteRec()
  {
   int obj_total = ObjectsTotal();
   string name;
   for(int i = 0; i < obj_total; i++)
     {
      name = ObjectName(i);
      if(name != "")
        {
         if(StringFind(name, "Rubber", 0) != -1 ||
            StringFind(name, "SwingEndoftrend", 0) != -1 ||
            StringFind(name, "WaveCount_", 0) != -1 ||
            StringFind(name, "WaveCount", 0) != -1||
            StringFind(name, "SuppText-", 0) != -1)
           {
            ObjectDelete(name);
            int err = GetLastError();
            i = i - 1;
           }
        }
     }
  }
//+------------------------------------------------------------------+
void OnTick()
  {
   datetime bar0 = iTime(NULL, 0, 0);
   if(bar0 == g_lastBar)
      return;
   if(Bars < CalcBars + WARMUP_BARS)
     {
      Problem("WAITING FOR HISTORY: " + IntegerToString(CalcBars + WARMUP_BARS) + " bars needed (CalcBars + warm-up). Load more history or start the test later.");
      return;
     }

   uint t0 = GetTickCount();
   RunCalculation();
   if(actualCopied < CalcBars + 150)
     {
      Problem("HISTORY NOT READY: candle copy returned fewer bars than needed, retrying");
      return;                           // g_lastBar not set: retried on the next tick
     }
   g_calcs++;
   g_calcSeconds += (GetTickCount() - t0) / 1000.0;

//--- bars missed since the last evaluation (disconnect etc.): a 0 among them ends the sequence
   if(g_stateInit && g_lastBar > 0)
     {
      int last = iBarShift(NULL, 0, g_lastBar, false);
      for(int sh = 2; sh <= last && sh <= LookBack; sh++)
         if(SETUP_MT_Stoc[sh] == 0)
           {
            g_buyUsed  = false;
            g_sellUsed = false;
           }
     }
   g_lastBar     = bar0;
   g_lastProblem = "";

   if(RepaintCheck)
      CheckRepaint();

   int val = (int)SETUP_MT_Stoc[1];
   if(val == 0)
     {
      g_buyUsed  = false;
      g_sellUsed = false;
     }
   if(!g_stateInit)                     // started in the middle of a run: wait for the next sequence
     {
      g_stateInit = true;
      if(val == 1 && !IsRunStart(1))
         g_buyUsed = true;
      if(val == 2 && !IsRunStart(2))
         g_sellUsed = true;
     }
   Comment("TopDog EA | signal bar ", TimeToString(Time[1]), " value ", val,
           " | buy used ", g_buyUsed, ", sell used ", g_sellUsed,
           (!IsTesting() && !EnableLiveTrading ? "\nLIVE TRADING IS OFF" : ""));
   if(val != 1 && val != 2)
      return;
   if(LogSignals)
      Print("VALUE ", val, " on bar ", TimeToString(Time[1]));

   if((val == 1 && g_buyUsed) || (val == 2 && g_sellUsed))
      return;
   if(CountOpenTrades() > 0)
      return;

   double m1 = iMACD(NULL, 0, 15, 60, 75, PRICE_CLOSE, MODE_MAIN, 1);
   double m2 = iMACD(NULL, 0, 15, 60, 75, PRICE_CLOSE, MODE_MAIN, 2);
   if((val == 1 && !(m1 > m2)) || (val == 2 && !(m1 < m2)))
      return;                           // MACD filter: sequence stays open for a later bar

   if(val == 1)
     {
      g_buySignals++;
      g_buyUsed = true;
     }
   else
     {
      g_sellSignals++;
      g_sellUsed = true;
     }
   if(!IsTesting() && !EnableLiveTrading)
     {
      Print("LIVE TRADING OFF - would ", (val == 1 ? "BUY" : "SELL"), " now");
      return;
     }
   OpenTrade(val == 1 ? OP_BUY : OP_SELL);
  }
//+------------------------------------------------------------------+
