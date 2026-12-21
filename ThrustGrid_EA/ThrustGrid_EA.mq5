//+------------------------------------------------------------------+
//| ThrustGrid_EA.mq5 — greenfield grid + thrust (PRD v1)              |
//+------------------------------------------------------------------+
#property copyright "ThrustGrid EA"
#property version   "0.1.0"
#property description "Grid terkontrol + mesin dorongan + CyclePolicy. Lihat ThrustGrid_EA/PRD.md"
#property strict

#include <Trade/Trade.mqh>
#include <Trade/PositionInfo.mqh>
#include <ThrustGrid/TimeframeMap.mqh>
#include <ThrustGrid/Types.mqh>
#include <ThrustGrid/ThrustEngine.mqh>
#include <ThrustGrid/ZoneEngine.mqh>
#include <ThrustGrid/CyclePolicy.mqh>

input group "=== GENERAL ==="
input ulong   InpMagicNumber         = 20261221;
input int     InpSlippage            = 30;
input int     InpMaxSpreadPoints     = 80;
input double  InpMaxEquityDD_Percent = 15.0;
input double  InpMinMarginLevel      = 500.0;

input group "=== GRID (fase 3) ==="
input double  InpInitialLot          = 0.01;
input double  InpLotMultiplier       = 1.40;
input int     InpMaxGridOrders       = 8;

input group "=== POLICY ==="
input int     InpBlockLayerReversalScore = 55;
input bool    InpEnableTrade         = false; // fase 1: log only
input bool    InpVerboseJournal      = true;

#define TG_COMMENT_PREFIX "TG|"

CTrade         g_trade;
CPositionInfo  g_pos;
CThrustEngine  g_thrust;
CZoneEngine    g_zone;

ENUM_TIMEFRAMES g_ltf = PERIOD_CURRENT;
ENUM_TIMEFRAMES g_htf = PERIOD_CURRENT;
double         g_equity_peak = 0.0;

bool GuardsOK()
{
   if((int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) > InpMaxSpreadPoints)
      return false;
   const double ml = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
   if(ml > 0.0 && ml < InpMinMarginLevel)
      return false;
   const double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   if(g_equity_peak <= 0.0) g_equity_peak = eq;
   if(eq > g_equity_peak) g_equity_peak = eq;
   if(g_equity_peak > 0.0 && (g_equity_peak - eq) / g_equity_peak * 100.0 >= InpMaxEquityDD_Percent)
      return false;
   return true;
}

double BasketNetProfit()
{
   double net = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!g_pos.SelectByIndex(i)) continue;
      if(g_pos.Symbol() != _Symbol) continue;
      if((ulong)g_pos.Magic() != InpMagicNumber) continue;
      net += g_pos.Profit() + g_pos.Swap() + g_pos.Commission();
   }
   return net;
}

void LogDecision(const SCycleDecision &d)
{
   if(!InpVerboseJournal) return;
   PrintFormat("[ThrustGrid] action=%d reason=%d net=%.2f thrust=%d rev=%d",
               (int)d.action, (int)d.reason, BasketNetProfit(),
               g_thrust.Snapshot().strength, g_thrust.Snapshot().reversal_score);
}

int OnInit()
{
   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
   {
      Print("ThrustGrid: akun harus hedging");
      return INIT_FAILED;
   }
   g_ltf = (ENUM_TIMEFRAMES)Period();
   g_htf = TG_StructureTF(g_ltf);
   g_zone.SetHTF(g_htf);
   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpSlippage);
   PrintFormat("ThrustGrid init LTF=%s HTF=%s trade=%s",
               TG_TimeframeToTag(g_ltf), TG_TimeframeToTag(g_htf),
               InpEnableTrade ? "on" : "log");
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason) { }

void OnTick()
{
   const bool guards = GuardsOK();
   const int htf_bias = g_zone.HTFBias(_Symbol);
   g_thrust.UpdateOnNewBar(_Symbol, g_ltf, htf_bias);

   STGZone near_z;
   g_zone.Refresh(_Symbol, near_z, SymbolInfoDouble(_Symbol, SYMBOL_BID));

   SScoreboard sb;
   ZeroMemory(sb);
   sb.guards_ok = guards;
   sb.htf_bias = htf_bias;
   sb.thrust = g_thrust.Snapshot();
   sb.basket_net = BasketNetProfit();
   sb.thesis_alive = (htf_bias == 0) ? true : (sb.thrust.direction == htf_bias || sb.thrust.state == TG_THRUST_BUILDING);
   sb.grid_step_hit = false; // fase 3: jarak grid
   sb.zone_near = near_z.valid;
   sb.margin_level = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);

   SCycleDecision decision = TG_EvaluateCycle(sb, InpBlockLayerReversalScore);
   if(decision.action != TG_ACT_HOLD || decision.reason != TG_REASON_NONE)
      LogDecision(decision);

   if(!InpEnableTrade || !guards) return;
   // fase 3: eksekusi ADD_LAYER / CLOSE_CYCLE
}
