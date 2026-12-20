//+------------------------------------------------------------------+
//| HybridSMC_PrdZones.mqh — PRD-baku ICT/SMC zone mapping + gates v2.04 |
//+------------------------------------------------------------------+
#ifndef HYBRID_SMC_PRD_ZONES_MQH
#define HYBRID_SMC_PRD_ZONES_MQH

// Host EA must declare:
// input int    InpMinFVGPoints;
// input int    InpMaxBaseCandles;
// input bool   InpRequireImbalance;
// input double InpMinRejectionWickPct;
// input double InpImpulseAtrMult;
// input bool   InpEnableBPR;
// input double InpPropulsionOBFillPct;

struct SSMCPoiZone
{
   double   top;
   double   bottom;
   bool     is_bull;
   bool     is_mitigated;
   bool     prd_valid;
   datetime bar_time;
   datetime leg_start_time;
   int      poi_kind; // 1=OB,2=FVG,3=RBR,4=DBD,5=DBR,6=RBD,7=BB,8=IFVG,9=BPR,10=MB,11=RB,12=PB,13=LV,14=BSL,15=SSL
};

inline double SMC_PrdPoint(const string sym)
{
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   return (pt > 0.0) ? pt : 0.00001;
}

inline double SMC_GapPoints(const double top, const double bot, const string sym)
{
   return MathAbs(top - bot) / SMC_PrdPoint(sym);
}

inline bool SMC_BodyBearish(const MqlRates &r) { return r.close < r.open; }
inline bool SMC_BodyBullish(const MqlRates &r) { return r.close > r.open; }
inline double SMC_BodySize(const MqlRates &r) { return MathAbs(r.close - r.open); }

bool SMC_SwingHighAt(const MqlRates &rates[], const int i)
{
   int n = ArraySize(rates);
   if(i < 2 || i >= n - 2) return false;
   return (rates[i].high >= rates[i-1].high && rates[i].high >= rates[i-2].high &&
           rates[i].high >= rates[i+1].high && rates[i].high >= rates[i+2].high);
}

bool SMC_SwingLowAt(const MqlRates &rates[], const int i)
{
   int n = ArraySize(rates);
   if(i < 2 || i >= n - 2) return false;
   return (rates[i].low <= rates[i-1].low && rates[i].low <= rates[i-2].low &&
           rates[i].low <= rates[i+1].low && rates[i].low <= rates[i+2].low);
}

bool SMC_IsFvg3Candle(const MqlRates &rates[], const int i, const bool is_bull,
                      double &top, double &bot, const string sym)
{
   if(i < 2) return false;
   if(is_bull)
   {
      if(rates[i].low <= rates[i-2].high) return false;
      top = rates[i].low; bot = rates[i-2].high;
      double mid_top = MathMax(rates[i-1].open, rates[i-1].close);
      if(rates[i-1].low <= rates[i-2].high || mid_top > rates[i].low) return false;
   }
   else
   {
      if(rates[i].high >= rates[i-2].low) return false;
      bot = rates[i].high; top = rates[i-2].low;
      double mid_bot = MathMin(rates[i-1].open, rates[i-1].close);
      if(rates[i-1].high >= rates[i-2].low || mid_bot < rates[i].high) return false;
   }
   return SMC_GapPoints(top, bot, sym) >= (double)InpMinFVGPoints;
}

bool SMC_HasImpulseFvgAfter(const MqlRates &rates[], const int from_idx, const int end_idx,
                            const bool is_bull, const double atr_val, const string sym)
{
   for(int j = from_idx + 1; j <= end_idx && j < ArraySize(rates); j++)
   {
      double fvg_top = 0.0, fvg_bot = 0.0;
      if(SMC_IsFvg3Candle(rates, j, is_bull, fvg_top, fvg_bot, sym)) return true;
   }
   return false;
}

bool SMC_LiquiditySweepHigh(const MqlRates &rates[], const int sweep_idx, const int lookback_from, const int lookback_to)
{
   double swing = -1e100;
   for(int k = lookback_from; k < sweep_idx; k++)
      if(SMC_SwingHighAt(rates, k)) swing = MathMax(swing, rates[k].high);
   if(swing <= -1e50) return false;
   return (rates[sweep_idx].high > swing && rates[sweep_idx].close < swing);
}

bool SMC_LiquiditySweepLow(const MqlRates &rates[], const int sweep_idx, const int lookback_from, const int lookback_to)
{
   double swing = 1e100;
   for(int k = lookback_from; k < sweep_idx; k++)
      if(SMC_SwingLowAt(rates, k)) swing = MathMin(swing, rates[k].low);
   if(swing >= 1e50) return false;
   return (rates[sweep_idx].low < swing && rates[sweep_idx].close > swing);
}

bool SMC_ImpulseBreaksStructure(const MqlRates &rates[], const int imp_idx, const bool is_bull,
                                const int look_from, const int look_to)
{
   if(imp_idx < 0 || imp_idx >= ArraySize(rates)) return false;
   if(is_bull)
   {
      double swing_hi = -1e100;
      for(int k = look_from; k < imp_idx; k++)
         if(SMC_SwingHighAt(rates, k)) swing_hi = MathMax(swing_hi, rates[k].high);
      if(swing_hi <= -1e50) return SMC_BodyBullish(rates[imp_idx]);
      return rates[imp_idx].close > swing_hi;
   }
   double swing_lo = 1e100;
   for(int k = look_from; k < imp_idx; k++)
      if(SMC_SwingLowAt(rates, k)) swing_lo = MathMin(swing_lo, rates[k].low);
   if(swing_lo >= 1e50) return SMC_BodyBearish(rates[imp_idx]);
   return rates[imp_idx].close < swing_lo;
}

void AddSMCPoiZone(SSMCPoiZone &zones[], int &zone_cnt, const double top, const double bottom,
                   const bool is_bull, const datetime t, const int poi_kind, const bool prd_valid,
                   const datetime leg_start_time = 0)
{
   if(top <= bottom) return;
   for(int i = zone_cnt - 1; i >= MathMax(0, zone_cnt - 12); i--)
      if(zones[i].bar_time == t && zones[i].is_bull == is_bull && zones[i].poi_kind == poi_kind &&
         MathAbs(zones[i].top - top) < 1e-8 && MathAbs(zones[i].bottom - bottom) < 1e-8)
         return;

   if(zone_cnt >= 64)
   {
      for(int k = 0; k < 63; k++) zones[k] = zones[k + 1];
      zone_cnt = 63;
   }
   zones[zone_cnt].top          = top;
   zones[zone_cnt].bottom       = bottom;
   zones[zone_cnt].is_bull      = is_bull;
   zones[zone_cnt].is_mitigated = false;
   zones[zone_cnt].prd_valid    = prd_valid;
   zones[zone_cnt].bar_time       = t;
   zones[zone_cnt].leg_start_time = leg_start_time;
   zones[zone_cnt].poi_kind       = poi_kind;
   zone_cnt++;
}

void CompactSMCPoiZones(SSMCPoiZone &zones[], int &zone_cnt)
{
   int w = 0;
   for(int r = 0; r < zone_cnt; r++)
   {
      if(!zones[r].is_mitigated)
      {
         if(w != r) zones[w] = zones[r];
         w++;
      }
   }
   zone_cnt = w;
}

void SMC_MapBPRFromFvgs(const string sym, SSMCPoiZone &zones[], int &zone_cnt)
{
   if(!InpEnableBPR) return;
   for(int a = 0; a < zone_cnt; a++)
   {
      if(zones[a].poi_kind != 2) continue;
      for(int b = a + 1; b < zone_cnt; b++)
      {
         if(zones[b].poi_kind != 2) continue;
         if(zones[a].is_bull == zones[b].is_bull) continue;
         double o_bot = MathMax(zones[a].bottom, zones[b].bottom);
         double o_top = MathMin(zones[a].top, zones[b].top);
         if(o_top <= o_bot) continue;
         if(SMC_GapPoints(o_top, o_bot, sym) < (double)InpMinFVGPoints) continue;
         if(zones[a].leg_start_time != 0 && zones[b].leg_start_time != zones[a].leg_start_time) continue;
         bool bpr_bull = zones[a].is_bull || zones[b].is_bull;
         datetime tb = (zones[a].bar_time > zones[b].bar_time) ? zones[a].bar_time : zones[b].bar_time;
         AddSMCPoiZone(zones, zone_cnt, o_top, o_bot, bpr_bull, tb, 9, true, zones[a].leg_start_time);
      }
   }
}

void MapSMCLegPOIs(const MqlRates &rates[], const int start_idx, const int end_idx,
                   const bool is_bull, const double atr_val, const string sym,
                   SSMCPoiZone &zones[], int &zone_cnt)
{
   int total_r = ArraySize(rates);
   int s = MathMax(2, start_idx);
   int e = MathMin(total_r - 1, end_idx);
   if(e - s < 2 || atr_val <= 0.0) return;
   datetime leg_t = rates[s].time;
   double imp_mult = MathMax(0.3, InpImpulseAtrMult);
   int base_max = MathMax(1, MathMin(4, InpMaxBaseCandles));

   for(int i = s; i <= e - 1; i++)
   {
      double next_body = SMC_BodySize(rates[i + 1]);
      bool opp = is_bull ? SMC_BodyBearish(rates[i]) : SMC_BodyBullish(rates[i]);
      bool imp = is_bull ? SMC_BodyBullish(rates[i + 1]) : SMC_BodyBearish(rates[i + 1]);
      if(opp && imp && next_body >= imp_mult * atr_val)
      {
         bool has_fvg = !InpRequireImbalance || SMC_HasImpulseFvgAfter(rates, i, MathMin(i + 6, e), is_bull, atr_val, sym);
         bool mss_ok = SMC_ImpulseBreaksStructure(rates, i + 1, is_bull, MathMax(s, i - 12), i + 1);
         bool valid = has_fvg && mss_ok;
         AddSMCPoiZone(zones, zone_cnt, rates[i].high, rates[i].low, is_bull, rates[i].time, 1, valid, leg_t);
      }
   }

   for(int i = s + 2; i <= e; i++)
   {
      double fvg_top = 0.0, fvg_bot = 0.0;
      if(SMC_IsFvg3Candle(rates, i, is_bull, fvg_top, fvg_bot, sym))
         AddSMCPoiZone(zones, zone_cnt, fvg_top, fvg_bot, is_bull, rates[i - 1].time, 2, true, leg_t);
   }

   for(int i = s + 1; i <= e - 2; i++)
   {
      double imp1_body = SMC_BodySize(rates[i - 1]);
      bool imp1_dir = is_bull ? SMC_BodyBullish(rates[i - 1]) : SMC_BodyBearish(rates[i - 1]);
      if(!imp1_dir || imp1_body < imp_mult * atr_val) continue;
      for(int base_len = 1; base_len <= base_max; base_len++)
      {
         int imp2_idx = i + base_len;
         if(imp2_idx > e) break;
         bool base_ok = true;
         double b_hi = rates[i].high, b_lo = rates[i].low;
         for(int k = i; k < imp2_idx; k++)
         {
            double kb = SMC_BodySize(rates[k]);
            double kr = rates[k].high - rates[k].low;
            if(kr <= 0.0 || kb > 0.55 * atr_val || kb > 0.50 * kr) { base_ok = false; break; }
            if(rates[k].high > b_hi) b_hi = rates[k].high;
            if(rates[k].low  < b_lo) b_lo = rates[k].low;
         }
         if(!base_ok) continue;
         double imp2_body = SMC_BodySize(rates[imp2_idx]);
         bool imp2_dir = is_bull ? (rates[imp2_idx].close > rates[imp2_idx].open && rates[imp2_idx].close > b_hi)
                                 : (rates[imp2_idx].close < rates[imp2_idx].open && rates[imp2_idx].close < b_lo);
         if(imp2_dir && imp2_body >= imp_mult * atr_val)
         {
            bool imb = !InpRequireImbalance || SMC_HasImpulseFvgAfter(rates, imp2_idx, MathMin(imp2_idx + 4, e), is_bull, atr_val, sym);
            AddSMCPoiZone(zones, zone_cnt, b_hi, b_lo, is_bull, rates[i].time, is_bull ? 3 : 4, imb, leg_t);
         }
      }
   }

   int piv_from = MathMax(2, s - 2);
   int piv_to   = MathMin(e - 2, s + 8);
   for(int i = piv_from; i <= piv_to; i++)
   {
      double drop_or_rally = SMC_BodySize(rates[i - 1]);
      bool prev_opp = is_bull ? SMC_BodyBearish(rates[i - 1]) : SMC_BodyBullish(rates[i - 1]);
      if(!prev_opp || drop_or_rally < 0.5 * atr_val) continue;
      bool swept = is_bull ? SMC_LiquiditySweepLow(rates, i - 1, MathMax(0, i - 12), i - 1)
                           : SMC_LiquiditySweepHigh(rates, i - 1, MathMax(0, i - 12), i - 1);
      for(int base_len = 1; base_len <= base_max; base_len++)
      {
         int imp2_idx = i + base_len;
         if(imp2_idx > e) break;
         bool base_ok = true;
         double b_hi = rates[i].high, b_lo = rates[i].low;
         for(int k = i; k < imp2_idx; k++)
         {
            double kb = SMC_BodySize(rates[k]);
            double kr = rates[k].high - rates[k].low;
            if(kr <= 0.0 || kb > 0.55 * atr_val || kb > 0.50 * kr) { base_ok = false; break; }
            if(rates[k].high > b_hi) b_hi = rates[k].high;
            if(rates[k].low  < b_lo) b_lo = rates[k].low;
         }
         if(!base_ok) continue;
         double imp2_body = SMC_BodySize(rates[imp2_idx]);
         bool imp2_rev = is_bull ? (rates[imp2_idx].close > rates[imp2_idx].open && rates[imp2_idx].close > b_hi)
                                 : (rates[imp2_idx].close < rates[imp2_idx].open && rates[imp2_idx].close < b_lo);
         if(imp2_rev && imp2_body >= imp_mult * atr_val)
         {
            bool valid = swept && SMC_ImpulseBreaksStructure(rates, imp2_idx, is_bull, MathMax(s, imp2_idx - 12), imp2_idx);
            if(InpRequireImbalance)
               valid = valid && SMC_HasImpulseFvgAfter(rates, imp2_idx, MathMin(imp2_idx + 4, e), is_bull, atr_val, sym);
            AddSMCPoiZone(zones, zone_cnt, b_hi, b_lo, is_bull, rates[i].time, is_bull ? 5 : 6, valid, leg_t);
         }
      }
   }

   int bb_from = MathMax(2, s - 6);
   for(int i = bb_from; i <= e - 2; i++)
   {
      if(is_bull && SMC_BodyBearish(rates[i]) && rates[i + 1].close < rates[i + 1].open)
      {
         double bb_hi = rates[i].high, bb_lo = rates[i].low;
         bool swept = SMC_LiquiditySweepLow(rates, i, MathMax(s, i - 10), i);
         for(int k = i + 2; k <= e; k++)
         {
            if(rates[k].close > bb_hi && SMC_BodySize(rates[k]) >= imp_mult * atr_val)
            {
               bool bb_ok = swept && SMC_ImpulseBreaksStructure(rates, k, true, MathMax(s, k - 12), k);
               AddSMCPoiZone(zones, zone_cnt, bb_hi, bb_lo, true, rates[i].time, 7, bb_ok, leg_t);
               break;
            }
         }
      }
      if(!is_bull && SMC_BodyBullish(rates[i]) && rates[i + 1].close > rates[i + 1].open)
      {
         double bb_hi = rates[i].high, bb_lo = rates[i].low;
         bool swept = SMC_LiquiditySweepHigh(rates, i, MathMax(s, i - 10), i);
         for(int k = i + 2; k <= e; k++)
         {
            if(rates[k].close < bb_lo && SMC_BodySize(rates[k]) >= imp_mult * atr_val)
            {
               bool bb_ok = swept && SMC_ImpulseBreaksStructure(rates, k, false, MathMax(s, k - 12), k);
               AddSMCPoiZone(zones, zone_cnt, bb_hi, bb_lo, false, rates[i].time, 7, bb_ok, leg_t);
               break;
            }
         }
      }
   }

   int ifvg_from = MathMax(4, s - 4);
   for(int i = ifvg_from; i <= e - 1; i++)
   {
      if(is_bull && rates[i].high < rates[i - 2].low)
      {
         double gap_hi = rates[i - 2].low, gap_lo = rates[i].high;
         if(SMC_GapPoints(gap_hi, gap_lo, sym) >= (double)InpMinFVGPoints)
            for(int k = i + 1; k <= e; k++)
               if(rates[k].close > gap_hi) { AddSMCPoiZone(zones, zone_cnt, gap_hi, gap_lo, true, rates[i - 1].time, 8, true, leg_t); break; }
      }
      if(!is_bull && rates[i].low > rates[i - 2].high)
      {
         double gap_hi = rates[i].low, gap_lo = rates[i - 2].high;
         if(SMC_GapPoints(gap_hi, gap_lo, sym) >= (double)InpMinFVGPoints)
            for(int k = i + 1; k <= e; k++)
               if(rates[k].close < gap_lo) { AddSMCPoiZone(zones, zone_cnt, gap_hi, gap_lo, false, rates[i - 1].time, 8, true, leg_t); break; }
      }
   }

   double wick_min = MathMax(0.50, MathMin(0.90, InpMinRejectionWickPct / 100.0));
   for(int i = s; i <= e; i++)
   {
      double tr = rates[i].high - rates[i].low;
      if(tr <= 0.0) continue;
      double bt = MathMax(rates[i].open, rates[i].close);
      double bb = MathMin(rates[i].open, rates[i].close);
      double upper = rates[i].high - bt;
      double lower = bb - rates[i].low;
      if(is_bull && lower >= wick_min * tr && SMC_SwingLowAt(rates, i))
         AddSMCPoiZone(zones, zone_cnt, bt, rates[i].low, true, rates[i].time, 11, true, leg_t);
      if(!is_bull && upper >= wick_min * tr && SMC_SwingHighAt(rates, i))
         AddSMCPoiZone(zones, zone_cnt, rates[i].high, bb, false, rates[i].time, 11, true, leg_t);
   }

   for(int i = s + 1; i <= e - 1; i++)
   {
      for(int z = 0; z < zone_cnt; z++)
      {
         if(zones[z].poi_kind != 1 || zones[z].is_bull != is_bull) continue;
         double ob_top = zones[z].top, ob_bot = zones[z].bottom;
         if(rates[i].low > ob_top || rates[i].high < ob_bot) continue;
         double fill = MathMin(ob_top, rates[i].high) - MathMax(ob_bot, rates[i].low);
         double ob_w = ob_top - ob_bot;
         if(ob_w <= 0.0 || fill / ob_w > InpPropulsionOBFillPct / 100.0) continue;
         double nbody = SMC_BodySize(rates[i + 1]);
         bool imp = is_bull ? SMC_BodyBullish(rates[i + 1]) : SMC_BodyBearish(rates[i + 1]);
         if(imp && nbody >= imp_mult * atr_val)
            AddSMCPoiZone(zones, zone_cnt, rates[i].high, rates[i].low, is_bull, rates[i].time, 12, zones[z].prd_valid, leg_t);
      }
   }

   for(int i = s; i <= e; i++)
   {
      if(SMC_SwingHighAt(rates, i) && i + 1 <= e)
      {
         double lvl = rates[i].high;
         bool sweep = SMC_LiquiditySweepHigh(rates, i + 1, MathMax(s, i - 8), i);
         if(sweep) AddSMCPoiZone(zones, zone_cnt, lvl + 2 * SMC_PrdPoint(sym), lvl, false, rates[i].time, 14, true, leg_t);
      }
      if(SMC_SwingLowAt(rates, i) && i + 1 <= e)
      {
         double lvl = rates[i].low;
         bool sweep = SMC_LiquiditySweepLow(rates, i + 1, MathMax(s, i - 8), i);
         if(sweep) AddSMCPoiZone(zones, zone_cnt, lvl, lvl - 2 * SMC_PrdPoint(sym), true, rates[i].time, 15, true, leg_t);
      }
   }

   for(int i = s + 2; i <= e; i++)
   {
      double range = MathAbs(rates[i].close - rates[i - 2].close);
      if(range >= 1.4 * atr_val && SMC_BodySize(rates[i - 1]) < 0.25 * atr_val)
      {
         double t = MathMax(rates[i].high, rates[i - 2].high);
         double b = MathMin(rates[i].low, rates[i - 2].low);
         AddSMCPoiZone(zones, zone_cnt, t, b, is_bull, rates[i - 1].time, 13, true, leg_t);
      }
   }

   for(int i = s + 2; i <= e - 1; i++)
   {
      bool fail_cont = is_bull ? (rates[i - 2].high > rates[i].high && SMC_BodyBearish(rates[i]))
                               : (rates[i - 2].low < rates[i].low && SMC_BodyBullish(rates[i]));
      if(!fail_cont) continue;
      double mb_hi = rates[i - 1].high, mb_lo = rates[i - 1].low;
      bool valid = SMC_BodySize(rates[i]) >= 0.45 * atr_val;
      AddSMCPoiZone(zones, zone_cnt, mb_hi, mb_lo, !is_bull, rates[i - 1].time, 10, valid, leg_t);
   }

   SMC_MapBPRFromFvgs(sym, zones, zone_cnt);
}

string SMCPoiKindToStr(const int kind)
{
   if(kind == 1) return "OB";
   if(kind == 2) return "FVG";
   if(kind == 3) return "RBR";
   if(kind == 4) return "DBD";
   if(kind == 5) return "DBR";
   if(kind == 6) return "RBD";
   if(kind == 7) return "BB";
   if(kind == 8) return "IFVG";
   if(kind == 9) return "BPR";
   if(kind == 10) return "MB";
   if(kind == 11) return "RB";
   if(kind == 12) return "PB";
   if(kind == 13) return "LV";
   if(kind == 14) return "BSL";
   if(kind == 15) return "SSL";
   return "POI";
}

int SMCPoiKindTiePriority(const int kind)
{
   if(kind == 7) return 10;
   if(kind == 9) return 9;
   if(kind == 1) return 8;
   if(kind == 2) return 7;
   if(kind == 12) return 6;
   if(kind == 5 || kind == 6) return 5;
   if(kind == 3 || kind == 4) return 4;
   if(kind == 11) return 3;
   if(kind == 10) return 2;
   if(kind == 8) return 1;
   return 0;
}

void SMC_MitigateZonesOnBar(const double o, const double c, SSMCPoiZone &zones[], const int zone_cnt)
{
   double body_top = MathMax(o, c);
   double body_bot = MathMin(o, c);
   for(int z = 0; z < zone_cnt; z++)
   {
      if(zones[z].is_mitigated) continue;
      if(zones[z].poi_kind == 1 || zones[z].poi_kind == 3 || zones[z].poi_kind == 4 ||
         zones[z].poi_kind == 5 || zones[z].poi_kind == 6 || zones[z].poi_kind == 7)
      {
         if(zones[z].is_bull && body_top < zones[z].bottom) zones[z].is_mitigated = true;
         if(!zones[z].is_bull && body_bot > zones[z].top) zones[z].is_mitigated = true;
      }
      else
      {
         if(zones[z].is_bull && c < zones[z].bottom) zones[z].is_mitigated = true;
         if(!zones[z].is_bull && c > zones[z].top) zones[z].is_mitigated = true;
      }
   }
}

#endif // HYBRID_SMC_PRD_ZONES_MQH
