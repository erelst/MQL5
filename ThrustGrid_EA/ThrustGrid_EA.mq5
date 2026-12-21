//+------------------------------------------------------------------+
//| ThrustGrid_EA.mq5 — greenfield grid + thrust (PRD v1)              |
//+------------------------------------------------------------------+
#property copyright "ThrustGrid EA"
#property version   "0.2.0"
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

input group "=== ZONE (HTF) ==="
input double  InpImpulseAtrMult      = 0.60;
input int     InpMinFVGPoints        = 30;
input int     InpZoneLookback        = 80;
input bool    InpZoneAuditLog        = true;

input group "=== GRID ==="
input double  InpInitialLot          = 0.01;
input double  InpLotMultiplier       = 1.40;
input int     InpMaxGridOrders       = 8;
input double  InpGridStepAtrMult     = 0.50;

input group "=== POLICY ==="
input int     InpBlockLayerReversalScore = 55;
input bool    InpEnableTrade         = false;
input bool    InpVerboseJournal      = true;

CTrade         g_trade;
CPositionInfo  g_pos;
CThrustEngine  g_thrust;
CZoneEngine    g_zone;

ENUM_TIMEFRAMES g_ltf = PERIOD_CURRENT;
ENUM_TIMEFRAMES g_htf = PERIOD_CURRENT;
double         g_equity_peak = 0.0;
int            g_cycle_dir = 0;
double         g_last_grid_price = 0.0;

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

void CountLayers(int &buy_layers, int &sell_layers)
{
   buy_layers = sell_layers = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!g_pos.SelectByIndex(i)) continue;
      if(g_pos.Symbol() != _Symbol) continue;
      if((ulong)g_pos.Magic() != InpMagicNumber) continue;
      if(g_pos.PositionType() == POSITION_TYPE_BUY) buy_layers++;
      else sell_layers++;
   }
}

double GridStepDistance()
{
   int h = iATR(_Symbol, g_ltf, 14);
   if(h == INVALID_HANDLE) return SymbolInfoDouble(_Symbol, SYMBOL_POINT) * 100;
   double b[];
   if(CopyBuffer(h, 0, 1, 1, b) != 1) { IndicatorRelease(h); return SymbolInfoDouble(_Symbol, SYMBOL_POINT) * 100; }
   IndicatorRelease(h);
   return MathMax(SymbolInfoDouble(_Symbol, SYMBOL_POINT) * 10, b[0] * InpGridStepAtrMult);
}

double LotForLayer(const int layer_index)
{
   double lot = InpInitialLot;
   for(int i = 1; i < layer_index; i++) lot *= InpLotMultiplier;
   const double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   const double minv = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   const double maxv = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   lot = MathFloor(lot / step) * step;
   return MathMax(minv, MathMin(maxv, lot));
}

string ReasonTag(const ENUM_TG_REASON r)
{
   switch(r)
   {
      case TG_REASON_ZONE_TAP: return "ZT";
      case TG_REASON_GRID_STEP: return "GS";
      case TG_REASON_THRUST_BUILD: return "TB";
      default: return "R";
   }
}

bool OpenLayer(const int dir, const int layer_no, const ENUM_TG_REASON reason)
{
   const double lot = LotForLayer(layer_no);
   string cmt = StringFormat("TG|L%d|%s", layer_no, ReasonTag(reason));
   bool ok = false;
   if(dir > 0) ok = g_trade.Buy(lot, _Symbol, 0, 0, 0, cmt);
   else ok = g_trade.Sell(lot, _Symbol, 0, 0, 0, cmt);
   if(ok) g_last_grid_price = (dir > 0) ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   return ok;
}

void CloseAllCycle()
{
   for(int pass = 0; pass < 3; pass++)
   {
      bool any = false;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         if(!g_pos.SelectByIndex(i)) continue;
         if(g_pos.Symbol() != _Symbol) continue;
         if((ulong)g_pos.Magic() != InpMagicNumber) continue;
         any = true;
         g_trade.PositionClose(g_pos.Ticket());
      }
      if(!any) break;
   }
   g_cycle_dir = 0;
   g_last_grid_price = 0.0;
}

bool GridStepHit(const double price)
{
   if(g_last_grid_price <= 0.0) return true;
   return MathAbs(price - g_last_grid_price) >= GridStepDistance();
}

int ResolveCycleDir(const STGZone &z, const int htf_bias, const SThrustSnapshot &th)
{
   if(z.valid && z.is_bull) return 1;
   if(z.valid && !z.is_bull) return -1;
   if(th.direction != 0) return th.direction;
   if(htf_bias != 0) return htf_bias;
   return 0;
}

void LogDecision(const SCycleDecision &d)
{
   if(!InpVerboseJournal) return;
   PrintFormat("[ThrustGrid] action=%d reason=%d net=%.2f thrust=%d rev=%d zones=%d",
               (int)d.action, (int)d.reason, BasketNetProfit(),
               g_thrust.Snapshot().strength, g_thrust.Snapshot().reversal_score,
               g_zone.ZoneCount());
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
   g_zone.Configure(InpImpulseAtrMult, InpMinFVGPoints, false, InpZoneLookback, 0.35);
   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpSlippage);
   PrintFormat("ThrustGrid v0.2 LTF=%s HTF=%s trade=%s",
               TG_TimeframeToTag(g_ltf), TG_TimeframeToTag(g_htf),
               InpEnableTrade ? "on" : "off");
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason) { g_zone.Reset(); }

void OnTick()
{
   const bool guards = GuardsOK();
   const int htf_bias = g_zone.HTFBias(_Symbol);
   g_thrust.UpdateOnNewBar(_Symbol, g_ltf, htf_bias);

   const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   STGZone near_z;
   g_zone.Refresh(_Symbol, near_z, bid, InpZoneAuditLog);

   int buy_l = 0, sell_l = 0;
   CountLayers(buy_l, sell_l);
   const int total_l = buy_l + sell_l;
   if(total_l > 0)
   {
      if(buy_l > sell_l) g_cycle_dir = 1;
      else if(sell_l > buy_l) g_cycle_dir = -1;
   }

   SScoreboard sb;
   ZeroMemory(sb);
   sb.guards_ok = guards;
   sb.htf_bias = htf_bias;
   sb.thrust = g_thrust.Snapshot();
   sb.basket_net = BasketNetProfit();
   sb.buy_layers = buy_l;
   sb.sell_layers = sell_l;
   sb.has_positions = (total_l > 0);
   sb.zone_valid = near_z.valid;
   sb.zone_near = near_z.valid;
   sb.grid_step_hit = GridStepHit(bid);
   sb.cycle_dir = g_cycle_dir;
   sb.margin_level = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
   sb.thesis_alive = sb.has_positions
      ? ((g_cycle_dir == 0) || g_cycle_dir == htf_bias || htf_bias == 0 || sb.thrust.state == TG_THRUST_BUILDING)
      : (htf_bias == 0 || sb.thrust.direction == htf_bias || near_z.valid);

   SCycleDecision decision = TG_EvaluateCycle(sb, InpBlockLayerReversalScore);
   if(decision.action != TG_ACT_HOLD || decision.reason != TG_REASON_NONE)
      LogDecision(decision);

   if(!InpEnableTrade || !guards) return;

   switch(decision.action)
   {
      case TG_ACT_OPEN_CYCLE:
      {
         const int dir = ResolveCycleDir(near_z, htf_bias, sb.thrust);
         if(dir == 0) break;
         g_cycle_dir = dir;
         OpenLayer(dir, 1, decision.reason);
         break;
      }
      case TG_ACT_ADD_LAYER:
      {
         if(g_cycle_dir == 0) break;
         const int layers = (g_cycle_dir > 0) ? buy_l : sell_l;
         if(layers >= InpMaxGridOrders) break;
         OpenLayer(g_cycle_dir, layers + 1, decision.reason);
         break;
      }
      case TG_ACT_CLOSE_CYCLE:
         CloseAllCycle();
         break;
      default:
         break;
   }
}
