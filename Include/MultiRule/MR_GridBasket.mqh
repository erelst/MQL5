// MultiRule/MR_GridBasket.mqh — grid + martingale basket (bound = zone; ThrustGrid adapt)
#ifndef MR_GRIDBASKET_MQH
#define MR_GRIDBASKET_MQH

#include <ThrustGrid/ThrustEngine.mqh>
#include <ThrustGrid/BasketExit.mqh>

struct SGridRuntime
{
   int      layers;
   int      leg_dir;
   double   last_layer_price;
   double   next_lot;
   ulong    cycle_id;
   datetime cooldown_until;
};

inline double GridStepDist(const string sym, const ENUM_TIMEFRAMES tf, const double atr_mult, const int layer_idx, const double step_expand)
{
   int ah = iATR(sym, tf, 14);
   double ab[];
   double atr = 0.0;
   if(ah != INVALID_HANDLE && CopyBuffer(ah, 0, 1, 1, ab) == 1) atr = ab[0];
   if(ah != INVALID_HANDLE) IndicatorRelease(ah);
   if(atr <= 0.0) return 0.0;
   double base = atr * atr_mult;
   if(layer_idx <= 0) return base;
   return base * MathPow(step_expand, (double)layer_idx);
}

inline double GridBasketNetMoney(const string sym, const ulong magic, const int rule_one_based, const ulong cycle_id)
{
   double net = 0.0;
   const string tag = "MR#" + IntegerToString(rule_one_based);
   const string gtag = (cycle_id > 0) ? ("G" + IntegerToString((int)cycle_id)) : "";
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelect(t)) continue;
      if(PositionGetString(POSITION_SYMBOL) != sym) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != magic) continue;
      string cmt = PositionGetString(POSITION_COMMENT);
      if(StringFind(cmt, tag) < 0) continue;
      if(cycle_id > 0 && StringFind(cmt, gtag) < 0) continue;
      net += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP) + PositionGetDouble(POSITION_COMMISSION);
   }
   return net;
}

inline int GridCountLayers(const string sym, const ulong magic, const int rule_one_based, const ulong cycle_id)
{
   int n = 0;
   const string tag = "MR#" + IntegerToString(rule_one_based);
   const string gtag = (cycle_id > 0) ? ("G" + IntegerToString((int)cycle_id)) : "";
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelect(t)) continue;
      if(PositionGetString(POSITION_SYMBOL) != sym) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != magic) continue;
      string cmt = PositionGetString(POSITION_COMMENT);
      if(StringFind(cmt, tag) < 0) continue;
      if(cycle_id > 0 && StringFind(cmt, gtag) < 0) continue;
      n++;
   }
   return n;
}

#endif
