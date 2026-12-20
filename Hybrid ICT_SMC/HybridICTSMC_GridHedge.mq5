//+------------------------------------------------------------------+
//|                                    HybridICTSMC_GridHedge.mq5      |
//|        Hybrid ICT/SMC Grid-Hedge Scalper EA (PRD V2)               |
//+------------------------------------------------------------------+
#property copyright "Hybrid ICT/SMC Grid-Hedge"
#property version   "2.00"
#property description "Grid + Dynamic Hedging berbasis ICT/SMC. Dashboard statistik persisten per akun."
#property strict

#include <Trade/Trade.mqh>
#include <Trade/PositionInfo.mqh>
#include <Trade/SymbolInfo.mqh>

enum ENUM_GRID_STEP_MODE { GRID_STEP_FIXED = 0, GRID_STEP_DYNAMIC_ATR = 1 };
enum ENUM_GRID_DIR_MODE  { GRID_DIR_TWO_WAY = 0, GRID_DIR_BUY_ONLY = 1, GRID_DIR_SELL_ONLY = 2 };
enum ENUM_SMC_ENGINE_MODE { SMC_ENGINE_INCREMENTAL = 0, SMC_ENGINE_FULL = 1 };

#define HGS_COMMENT_PREFIX "HGS|"
#define STATS_SCHEMA 1

input group "=== GENERAL ==="
input ulong               InpMagicNumber            = 20261217;
input int                 InpSlippage               = 30;
input int                 InpMaxSpreadPoints        = 20;
input string              InpTradeSessionStart      = "01:00";
input string              InpTradeSessionEnd        = "22:00";
input double              InpMaxADX_Filter          = 30.0;

input group "=== ICT/SMC ZONES ==="
input ENUM_TIMEFRAMES     InpZoneTimeframe          = PERIOD_M5;
input int                 InpMinFVGPoints           = 30;
input int                 InpMaxBaseCandles         = 4;
input bool                InpRequireImbalance       = true;
input int                 InpATRPeriod              = 14;
input int                 InpSMCHistoryBars         = 1500;
input double              InpSMCIdmAtrMult          = 1.00;
input bool                InpSMCIdmRequirePivot     = true;
input bool                InpSMCIdmNoInsideBar      = true;
input ENUM_SMC_ENGINE_MODE InpSMCEngineMode         = SMC_ENGINE_INCREMENTAL;
input double              InpBodyRatioMult          = 1.0;

input group "=== GRID ==="
input ENUM_GRID_DIR_MODE  InpGridDirMode            = GRID_DIR_TWO_WAY;
input ENUM_GRID_STEP_MODE InpGridStepMode           = GRID_STEP_DYNAMIC_ATR;
input int                 InpBaseGridStepPoints     = 80;
input double              InpATR_Multiplier         = 1.5;
input double              InpAssetStepMultiplier     = 1.0;
input double              InpGridStepExpansion      = 1.15;
input double              InpInitialLot             = 0.01;
input double              InpLotMultiplier          = 1.3;
input int                 InpMaxGridOrders          = 10;
input double              InpMaxLotPerOrder         = 5.0;

input group "=== HEDGE ==="
input bool                InpEnableHedging          = true;
input int                 InpHedgeTriggerLayer      = 5;
input double              InpHedgeRatioPercent      = 80.0;
input int                 InpHedgeTrailingPoints    = 50;
input double              InpHedgeEquityLossPct     = 2.0;

input group "=== RISK & EXIT ==="
input double              InpBasketTP_Money         = 5.0;
input bool                InpTrailingProfit_Enabled = true;
input double              InpTrailingProfit_StartMoney = 5.0;
input double              InpTrailingProfit_StepMoney  = 2.0;
input double              InpMaxEquityDD_Percent    = 15.0;
input double              InpMinMarginLevel         = 500.0;
input double              InpMaxATRRatio_Filter     = 2.2;
input double              InpMaxSpreadATR_Ratio     = 0.15;
input double              InpMaxMarginUsagePercent  = 20.0;
input double              InpMinMarginLevel_Index   = 800.0;
input double              InpMinMarginLevel_Crypto  = 1000.0;
input double              InpDailyLossLimitMoney    = 0.0;

#define CLR_PANEL_BG   C'8,10,14'
#define CLR_CARD_BG    C'16,19,27'
#define CLR_BORDER_HARD C'42,55,82'
#define CLR_TEXT_PURE  C'255,255,255'
#define CLR_TEXT_MED   C'180,198,231'
#define CLR_CYAN_NEON  C'0,229,255'
#define CLR_BULL_NEON  C'0,230,118'
#define CLR_BEAR_NEON  C'255,46,77'
#define CLR_GOLD_NEON  C'255,179,0'
#define CLR_POWER_ON_BG C'8,34,18'
#define CLR_POWER_OFF_BG C'34,8,18'

struct SAccountStats
{
   int      schema;
   long     login;
   string   account_name;
   string   server;
   string   currency;
   ulong    magic;
   double   baseline_balance;
   double   peak_equity;
   double   max_eq_dd_money;
   double   max_eq_dd_pct;
   datetime max_eq_dd_time;
   double   peak_balance;
   double   trough_balance;
   double   max_bal_dd_money;
   double   max_bal_dd_pct;
   double   max_bal_gain_money;
   double   max_bal_gain_pct;
   int      total_trades;
   int      win_trades;
   int      loss_trades;
   int      be_trades;
   int      grid_orders;
   int      hedge_orders;
   int      total_baskets;
   int      win_baskets;
   int      loss_baskets;
   int      be_baskets;
   ulong    last_processed_deal;
   datetime last_saved;
};

struct SBasketCycle
{
   bool     active;
   datetime started;
   double   open_net_snapshot;
};

CTrade         g_trade;
CPositionInfo  g_pos;
CSymbolInfo    g_sym;

string         g_prefix = "HYB_";
bool           g_is_tester = false;
bool           g_stats_dirty = false;
string         g_stats_filename = "";
string         g_stats_fullpath = "";
SAccountStats  g_stats;
SBasketCycle   g_cycle;
ulong          g_closed_pos_ids[256];
double         g_closed_pos_net[256];
int            g_closed_pos_cnt = 0;

bool           g_ea_enabled = true;
datetime       g_last_m5_bar = 0;

double         g_peak_basket_profit = 0.0;
double         g_trailing_floor = 0.0;
bool           g_trailing_active = false;

// Forward declarations (SMC + trading)
int  GetOrBuildSMCBaseCache(const string sym, const ENUM_TIMEFRAMES tf, const int shift);
int  CountEAPositions();
void CountActiveLayers(int &grid_layers, int &hedge_cnt);
double CalcBasketNetProfit();

struct SSMCPoiZone
{
   double   top;
   double   bottom;
   bool     is_bull;
   bool     is_mitigated;
   datetime bar_time;
   int      poi_kind;       // 1=OB, 2=FVG, 3=RBR, 4=DBD, 5=DBR, 6=RBD, 7=BB, 8=IFVG
};

struct SSMCStructureCache
{
   string          sym;
   ENUM_TIMEFRAMES tf;
   int             shift;
   datetime        bar0_time;
   datetime        last_closed_bar_time; // Incremental O(1) cursor: last bar already replayed into base state
   double          idm_mult;
   bool            idm_req_pivot;
   bool            idm_no_inside;
   bool            valid;
   int             trend;          // 1 = Bullish, -1 = Bearish, 0 = None
   double          bos_target;
   double          choch_target;
   double          leg_high;
   double          leg_low;
   datetime        ext_time;       // Timestamp of current leg extreme
   datetime        leg_start_time; // Timestamp of current leg origin
   double          atr_val;        // Running Wilder ATR(14)
   bool            idm_valid;
   bool            idm_taken;
   double          idm_level;
   datetime        idm_confirm_time; // Bar timestamp when active IDM was confirmed (sweep allowed strictly after)
   int             zone_cnt;
   SSMCPoiZone     zones[64];
   // Layer 2: IDM-Coupled Internal Sub-Structure (aktif hanya setelah External IDM tersapu!)
   bool            int_active;
   int             int_trend;          // +1 = Bullish, -1 = Bearish, 0 = Inactive
   double          int_bos_target;
   double          int_choch_target;
   double          int_leg_high;
   double          int_leg_low;
   datetime        int_ext_time;
   datetime        int_leg_start_time;
   bool            int_idm_valid;
   bool            int_idm_taken;
   double          int_idm_level;
   datetime        int_idm_confirm_time;
   datetime        int_idm_sweep_time;
   double          int_sweep_extreme;
   bool            int_post_sweep_bounced;
   int             int_last_event_dir;
   datetime        int_last_choch_time;
   int             int_zone_cnt;
   SSMCPoiZone     int_zones[64];
};

struct SMonthlyReportStats
SSMCStructureCache g_smc_cache[];
// --- SMC ENGINE (ExpV2 extract) ---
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
   return "POI";
}

bool IsInsideBarAt(const MqlRates &rates[], const int idx)
{
   if(idx < 1 || idx >= ArraySize(rates)) return false;
   return (rates[idx].high <= rates[idx - 1].high && rates[idx].low >= rates[idx - 1].low);
}

int FindNearestNonInsideLeft(const MqlRates &rates[], const int p, const int min_idx)
{
   for(int k = p - 1; k >= min_idx; k--)
      if(!IsInsideBarAt(rates, k)) return k;
   return -1;
}

int FindNearestNonInsideRight(const MqlRates &rates[], const int p, const int max_idx)
{
   int lim = MathMin(max_idx, ArraySize(rates) - 1);
   for(int k = p + 1; k <= lim; k++)
      if(!IsInsideBarAt(rates, k)) return k;
   return -1;
}

// Validasi Kandidat Candle IDM sesuai saklar aktif:
// - no_inside = true  -> tolak inside bar (dan pembanding kiri-kanan ikut melewati inside bar jika req_pivot aktif)
// - req_pivot = true  -> wajib menonjol lebih rendah/tinggi dari candle kiri & kanannya
// - min_dist > 0.0    -> jarak dari leg_ext_price minimal >= min_dist (0.0 = filter ATR mati)
bool IsValidIDMCandidate(const MqlRates &rates[], const int p, const int min_left_idx, const int max_right_idx,
                         const int trend_dir, const double leg_ext_price, const double min_dist,
                         const bool req_pivot, const bool no_inside)
{
   int total_r = ArraySize(rates);
   if(p < 1 || p >= total_r) return false;
   if(no_inside && IsInsideBarAt(rates, p)) return false;

   if(trend_dir == 1)
   {
      if(min_dist > 0.0 && (leg_ext_price - rates[p].low) < min_dist) return false;
   }
   else
   {
      if(min_dist > 0.0 && (rates[p].high - leg_ext_price) < min_dist) return false;
   }

   if(req_pivot)
   {
      if(p <= min_left_idx || p >= max_right_idx || p + 1 >= total_r) return false;
      int left_nb  = no_inside ? FindNearestNonInsideLeft(rates, p, min_left_idx)  : (p - 1);
      int right_nb = no_inside ? FindNearestNonInsideRight(rates, p, max_right_idx) : (p + 1);
      if(left_nb < min_left_idx || right_nb < 0 || right_nb > max_right_idx) return false;

      if(trend_dir == 1)
      {
         if(rates[p].low >= rates[left_nb].low || rates[p].low >= rates[right_nb].low) return false;
      }
      else
      {
         if(rates[p].high <= rates[left_nb].high || rates[p].high <= rates[right_nb].high) return false;
      }
   }
   else
   {
      if(p < min_left_idx || p > max_right_idx) return false;
   }
   return true;
}

// Cari IDM valid & terdekat secara MUNDUR ke belakang dari titik calon High/Low (ext_idx)
// Melewati candle yang gagal memenuhi syarat aktif (inside bar / pivot / jarak ATR / sudah tersapu)
bool FindNearestValidIDMBackwards(const MqlRates &rates[], const int leg_start_idx, const int ext_idx,
                                  const int trend_dir, const double leg_ext_price, const double min_dist,
                                  const bool req_pivot, const bool no_inside, double &out_idm_level)
{
   int lo_bound = MathMax(1, leg_start_idx);
   if(ext_idx - lo_bound < 2) return false;

   int start_p = req_pivot ? (ext_idx - 1) : (ext_idx - 2);
   for(int p = start_p; p > lo_bound; p--)
   {
      if(!IsValidIDMCandidate(rates, p, lo_bound, ext_idx, trend_dir, leg_ext_price, min_dist, req_pivot, no_inside))
         continue;

      bool span_ok = ((ext_idx - p) >= 2);
      if(!span_ok)
      {
         int left_check = MathMax(lo_bound, p - 10);
         for(int pk = p - 2; pk >= left_check; pk--)
         {
            if(trend_dir == 1 && (rates[pk].high - rates[p].low) >= min_dist) { span_ok = true; break; }
            if(trend_dir == -1 && (rates[p].high - rates[pk].low) >= min_dist) { span_ok = true; break; }
         }
      }
      if(!span_ok) continue;

      bool intact = true;
      for(int k = p + 1; k <= ext_idx; k++)
      {
         if(trend_dir == 1  && rates[k].low  <= rates[p].low)  { intact = false; break; }
         if(trend_dir == -1 && rates[k].high >= rates[p].high) { intact = false; break; }
      }
      if(!intact) continue;

      out_idm_level = (trend_dir == 1) ? rates[p].low : rates[p].high;
      return true;
   }
   return false;
}

void AddSMCPoiZone(SSMCPoiZone &zones[], int &zone_cnt, const double top, const double bottom,
                   const bool is_bull, const datetime t, const int poi_kind)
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
   zones[zone_cnt].bar_time     = t;
   zones[zone_cnt].poi_kind     = poi_kind;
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

void MapSMCLegPOIs(const MqlRates &rates[], const int start_idx, const int end_idx,
                   const bool is_bull, const double atr_val, SSMCPoiZone &zones[], int &zone_cnt)
{
   int total_r = ArraySize(rates);
   int s = MathMax(2, start_idx);
   int e = MathMin(total_r - 1, end_idx);
   if(e - s < 2 || atr_val <= 0.0) return;

   // 1. Order Block (OB, kind=1): candle lawan terakhir sebelum dorongan impulsif
   for(int i = s; i <= e - 1; i++)
   {
      double next_body = MathAbs(rates[i + 1].close - rates[i + 1].open);
      if(is_bull && rates[i].close < rates[i].open && rates[i + 1].close > rates[i + 1].open && next_body >= 0.6 * atr_val)
         AddSMCPoiZone(zones, zone_cnt, rates[i].high, rates[i].low, true, rates[i].time, 1);
      if(!is_bull && rates[i].close > rates[i].open && rates[i + 1].close < rates[i + 1].open && next_body >= 0.6 * atr_val)
         AddSMCPoiZone(zones, zone_cnt, rates[i].high, rates[i].low, false, rates[i].time, 1);
   }

   // 2. Fair Value Gap (FVG, kind=2): celah ketimpangan harga 3 candle impulsif
   for(int i = s + 2; i <= e; i++)
   {
      if(is_bull && rates[i].low > rates[i - 2].high)
         AddSMCPoiZone(zones, zone_cnt, rates[i].low, rates[i - 2].high, true, rates[i - 1].time, 2);
      if(!is_bull && rates[i].high < rates[i - 2].low)
         AddSMCPoiZone(zones, zone_cnt, rates[i - 2].low, rates[i].high, false, rates[i - 1].time, 2);
   }

   // 3. RBR (Demand Continuation, kind=3) & DBD (Supply Continuation, kind=4):
   //    Impuls searah -> 1..3 Base candle berbadan kecil -> Impuls searah
   for(int i = s + 1; i <= e - 2; i++)
   {
      double imp1_body = MathAbs(rates[i - 1].close - rates[i - 1].open);
      bool imp1_dir = is_bull ? (rates[i - 1].close > rates[i - 1].open) : (rates[i - 1].close < rates[i - 1].open);
      if(!imp1_dir || imp1_body < 0.6 * atr_val) continue;

      for(int base_len = 1; base_len <= 3; base_len++)
      {
         int imp2_idx = i + base_len;
         if(imp2_idx > e) break;

         bool base_ok = true;
         double b_hi = rates[i].high, b_lo = rates[i].low;
         for(int k = i; k < imp2_idx; k++)
         {
            double kb = MathAbs(rates[k].close - rates[k].open);
            double kr = rates[k].high - rates[k].low;
            if(kr <= 0.0 || kb > 0.55 * atr_val || kb > 0.50 * kr) { base_ok = false; break; }
            if(rates[k].high > b_hi) b_hi = rates[k].high;
            if(rates[k].low  < b_lo) b_lo = rates[k].low;
         }
         if(!base_ok) continue;

         double imp2_body = MathAbs(rates[imp2_idx].close - rates[imp2_idx].open);
         bool imp2_dir = is_bull ? (rates[imp2_idx].close > rates[imp2_idx].open && rates[imp2_idx].close > b_hi)
                                 : (rates[imp2_idx].close < rates[imp2_idx].open && rates[imp2_idx].close < b_lo);
         if(imp2_dir && imp2_body >= 0.6 * atr_val)
            AddSMCPoiZone(zones, zone_cnt, b_hi, b_lo, is_bull, rates[i].time, is_bull ? 3 : 4);
      }
   }

   // 4. DBR (Drop-Base-Rally Demand Reversal, kind=5) & RBD (Rally-Base-Drop Supply Reversal, kind=6):
   //    Impuls lawan di ujung ayunan -> 1..3 Base candle berbadan kecil -> Impuls berbalik arah
   int piv_from = MathMax(2, s - 2);
   int piv_to   = MathMin(e - 2, s + 6);
   for(int i = piv_from; i <= piv_to; i++)
   {
      double drop_or_rally = MathAbs(rates[i - 1].close - rates[i - 1].open);
      bool prev_opp = is_bull ? (rates[i - 1].close < rates[i - 1].open) : (rates[i - 1].close > rates[i - 1].open);
      if(!prev_opp || drop_or_rally < 0.5 * atr_val) continue;

      for(int base_len = 1; base_len <= 3; base_len++)
      {
         int imp2_idx = i + base_len;
         if(imp2_idx > e) break;

         bool base_ok = true;
         double b_hi = rates[i].high, b_lo = rates[i].low;
         for(int k = i; k < imp2_idx; k++)
         {
            double kb = MathAbs(rates[k].close - rates[k].open);
            double kr = rates[k].high - rates[k].low;
            if(kr <= 0.0 || kb > 0.55 * atr_val || kb > 0.50 * kr) { base_ok = false; break; }
            if(rates[k].high > b_hi) b_hi = rates[k].high;
            if(rates[k].low  < b_lo) b_lo = rates[k].low;
         }
         if(!base_ok) continue;

         double imp2_body = MathAbs(rates[imp2_idx].close - rates[imp2_idx].open);
         bool imp2_rev = is_bull ? (rates[imp2_idx].close > rates[imp2_idx].open && rates[imp2_idx].close > b_hi)
                                 : (rates[imp2_idx].close < rates[imp2_idx].open && rates[imp2_idx].close < b_lo);
         if(imp2_rev && imp2_body >= 0.6 * atr_val)
            AddSMCPoiZone(zones, zone_cnt, b_hi, b_lo, is_bull, rates[i].time, is_bull ? 5 : 6);
      }
   }

   // 5. Breaker Block (BB, kind=7): OB lawan yang gagal menahan harga lalu ditembus body break searah tren baru
   int bb_from = MathMax(2, s - 4);
   for(int i = bb_from; i <= e - 2; i++)
   {
      if(is_bull && rates[i].close > rates[i].open && rates[i + 1].close < rates[i + 1].open)
      {
         double bb_hi = rates[i].high, bb_lo = rates[i].low;
         for(int k = i + 2; k <= e; k++)
         {
            if(rates[k].close > bb_hi)
            {
               AddSMCPoiZone(zones, zone_cnt, bb_hi, bb_lo, true, rates[i].time, 7);
               break;
            }
         }
      }
      if(!is_bull && rates[i].close < rates[i].open && rates[i + 1].close > rates[i + 1].open)
      {
         double bb_hi = rates[i].high, bb_lo = rates[i].low;
         for(int k = i + 2; k <= e; k++)
         {
            if(rates[k].close < bb_lo)
            {
               AddSMCPoiZone(zones, zone_cnt, bb_hi, bb_lo, false, rates[i].time, 7);
               break;
            }
         }
      }
   }

   // 6. Inversion Fair Value Gap (IFVG, kind=8): FVG lawan yang tertembus body break searah tren baru
   int ifvg_from = MathMax(4, s - 4);
   for(int i = ifvg_from; i <= e - 1; i++)
   {
      if(is_bull && rates[i].high < rates[i - 2].low)
      {
         double gap_hi = rates[i - 2].low, gap_lo = rates[i].high;
         for(int k = i + 1; k <= e; k++)
         {
            if(rates[k].close > gap_hi)
            {
               AddSMCPoiZone(zones, zone_cnt, gap_hi, gap_lo, true, rates[i - 1].time, 8);
               break;
            }
         }
      }
      if(!is_bull && rates[i].low > rates[i - 2].high)
      {
         double gap_hi = rates[i].low, gap_lo = rates[i - 2].high;
         for(int k = i + 1; k <= e; k++)
         {
            if(rates[k].close < gap_lo)
            {
               AddSMCPoiZone(zones, zone_cnt, gap_hi, gap_lo, false, rates[i - 1].time, 8);
               break;
            }
         }
      }
   }
}

void ResetInternalSMCState(SSMCStructureCache &st)
{
   st.int_active             = false;
   st.int_trend              = 0;
   st.int_bos_target         = 0.0;
   st.int_choch_target       = 0.0;
   st.int_leg_high           = 0.0;
   st.int_leg_low            = 0.0;
   st.int_ext_time           = 0;
   st.int_leg_start_time     = 0;
   st.int_idm_valid          = false;
   st.int_idm_taken          = false;
   st.int_idm_level          = 0.0;
   st.int_idm_confirm_time   = 0;
   st.int_idm_sweep_time     = 0;
   st.int_sweep_extreme      = 0.0;
   st.int_post_sweep_bounced = false;
   st.int_last_event_dir     = 0;
   st.int_last_choch_time    = 0;
   st.int_zone_cnt           = 0;
}

// Helper terpadu IDM (Pullback >= 2 bar + Sapuan Wick / Equal H-L) untuk External & Internal
// Mengembalikan true HANYA pada bar i tepat saat idm_taken berubah dari false -> true.
bool StepIDMPullbackUpdate(const MqlRates &rates[], const int i, const int leg_start_idx, int &ext_idx,
                           const int trend_dir, const double min_idm_dist, const bool req_pivot, const bool no_inside,
                           double &leg_high, double &leg_low, datetime &ext_time, double &bos_target,
                           bool &idm_valid, bool &idm_taken, double &idm_level, datetime &idm_confirm_time)
{
   bool is_bull = (trend_dir == 1);
   double ext_cand = is_bull ? rates[i].high : rates[i].low;
   bool new_ext = is_bull ? (ext_cand > leg_high) : (ext_cand < leg_low);
   if(new_ext)
   {
      if(is_bull) leg_high = ext_cand;
      else        leg_low  = ext_cand;
      ext_idx  = i;
      ext_time = rates[i].time;
      if(!idm_taken)
      {
         double back_idm = 0.0;
         if(FindNearestValidIDMBackwards(rates, leg_start_idx, ext_idx, trend_dir, ext_cand, min_idm_dist, req_pivot, no_inside, back_idm))
         {
            idm_valid        = true;
            idm_level        = back_idm;
            idm_confirm_time = rates[i].time;
            bos_target       = ext_cand;
         }
         else
         {
            idm_valid        = false;
            idm_level        = 0.0;
            idm_confirm_time = 0;
         }
      }
      return false;
   }

   if(idm_taken) return false;

   double cur_ext = is_bull ? leg_high : leg_low;
   bool swept = idm_valid && rates[i].time > idm_confirm_time &&
                (is_bull ? (rates[i].low <= idm_level) : (rates[i].high >= idm_level));
   if(swept)
   {
      idm_taken  = true;
      bos_target = cur_ext;
      return true;
   }

   int min_fwd_i = req_pivot ? (ext_idx + 3) : (ext_idx + 2);
   if(i >= min_fwd_i)
   {
      int p_start = req_pivot ? (i - 1) : i;
      for(int p = p_start; p >= ext_idx + 2; p--)
      {
         if(!IsValidIDMCandidate(rates, p, ext_idx, i, trend_dir, cur_ext, min_idm_dist, req_pivot, no_inside))
            continue;
         bool intact_f = true;
         for(int k = p + 1; k <= i; k++)
         {
            if(is_bull  && rates[k].low  <= rates[p].low)  { intact_f = false; break; }
            if(!is_bull && rates[k].high >= rates[p].high) { intact_f = false; break; }
         }
         if(!intact_f) continue;

         double p_lvl = is_bull ? rates[p].low : rates[p].high;
         bool should_update = (!idm_valid || idm_confirm_time <= ext_time) ||
                              (req_pivot && (is_bull ? (p_lvl > idm_level) : (p_lvl < idm_level)));
         if(should_update)
         {
            idm_valid        = true;
            idm_level        = p_lvl;
            idm_confirm_time = rates[i].time;
            bos_target       = cur_ext;
         }
         break;
      }
   }

   if(!idm_valid)
   {
      double back_idm = 0.0;
      if(FindNearestValidIDMBackwards(rates, leg_start_idx, ext_idx, trend_dir, cur_ext, min_idm_dist, req_pivot, no_inside, back_idm))
      {
         idm_valid        = true;
         idm_level        = back_idm;
         idm_confirm_time = rates[ext_idx].time;
         bos_target       = cur_ext;
         if(rates[i].time > idm_confirm_time && (is_bull ? (rates[i].low <= idm_level) : (rates[i].high >= idm_level)))
         {
            idm_taken = true;
            return true;
         }
      }
   }
   return false;
}

// Inisialisasi Struktur Internal tepat saat External IDM terambil:
// Tren awal Internal SELALU reversal dari tren External untuk mengawal fase pullback.
void InitInternalFromValidExternal(const MqlRates &rates[], const int ext_idx, const int i,
                                   const double min_idm_dist, const bool req_pivot, const bool no_inside,
                                   SSMCStructureCache &st)
{
   ResetInternalSMCState(st);
   if(st.trend == 0 || ext_idx < 0 || ext_idx > i) return;

   st.int_active         = true;
   st.int_trend          = -st.trend; // Reversal dari External
   st.int_leg_start_time = st.ext_time;

   if(st.int_trend == 1) // External Bearish -> Valid Low (eLL) -> Internal Uptrend cari iIDM Uptrend
   {
      st.int_leg_low      = st.leg_low;
      st.int_choch_target = st.leg_low;
      double hi = rates[ext_idx].high;
      int hi_idx = ext_idx;
      for(int k = ext_idx; k <= i; k++)
         if(rates[k].high > hi) { hi = rates[k].high; hi_idx = k; }
      st.int_leg_high   = hi;
      st.int_bos_target = hi;
      st.int_ext_time   = rates[hi_idx].time;

      double back_iidm = 0.0;
      if(FindNearestValidIDMBackwards(rates, ext_idx, hi_idx, 1, st.int_leg_high, min_idm_dist, req_pivot, no_inside, back_iidm))
      {
         st.int_idm_valid        = true;
         st.int_idm_level        = back_iidm;
         st.int_idm_confirm_time = rates[hi_idx].time;
         if(i > hi_idx && rates[i].low <= st.int_idm_level)
         {
            st.int_idm_taken      = true;
            st.int_idm_sweep_time = rates[i].time;
            st.int_sweep_extreme  = rates[i].low;
         }
      }
   }
   else // External Bullish -> Valid High (eHH) -> Internal Downtrend cari iIDM Downtrend
   {
      st.int_leg_high     = st.leg_high;
      st.int_choch_target = st.leg_high;
      double lo = rates[ext_idx].low;
      int lo_idx = ext_idx;
      for(int k = ext_idx; k <= i; k++)
         if(rates[k].low < lo) { lo = rates[k].low; lo_idx = k; }
      st.int_leg_low    = lo;
      st.int_bos_target = lo;
      st.int_ext_time   = rates[lo_idx].time;

      double back_iidm = 0.0;
      if(FindNearestValidIDMBackwards(rates, ext_idx, lo_idx, -1, st.int_leg_low, min_idm_dist, req_pivot, no_inside, back_iidm))
      {
         st.int_idm_valid        = true;
         st.int_idm_level        = back_iidm;
         st.int_idm_confirm_time = rates[lo_idx].time;
         if(i > lo_idx && rates[i].high >= st.int_idm_level)
         {
            st.int_idm_taken      = true;
            st.int_idm_sweep_time = rates[i].time;
            st.int_sweep_extreme  = rates[i].high;
         }
      }
   }
}

void StepInternalSMCStructureBar(const MqlRates &rates[], const int i, const double min_idm_dist,
                                 const bool req_pivot, const bool no_inside, SSMCStructureCache &st)
{
   if(!st.int_active || st.int_trend == 0) return;

   double h = rates[i].high, l = rates[i].low, c = rates[i].close;
   int int_ext_idx   = MathMax(0, i - 1);
   int int_start_idx = 0;
   bool found_start  = false;
   for(int b = i; b >= 0; b--)
   {
      if(rates[b].time == st.int_ext_time)       int_ext_idx = b;
      if(rates[b].time == st.int_leg_start_time) { int_start_idx = b; found_start = true; break; }
   }
   if(!found_start) int_start_idx = MathMax(0, int_ext_idx - 2);

   bool iidm_just_taken = StepIDMPullbackUpdate(rates, i, int_start_idx, int_ext_idx, st.int_trend,
                                                min_idm_dist, req_pivot, no_inside,
                                                st.int_leg_high, st.int_leg_low, st.int_ext_time, st.int_bos_target,
                                                st.int_idm_valid, st.int_idm_taken, st.int_idm_level, st.int_idm_confirm_time);
   if(iidm_just_taken)
   {
      st.int_idm_sweep_time     = rates[i].time;
      st.int_sweep_extreme      = (st.int_trend == 1) ? l : h;
      st.int_post_sweep_bounced = false;
   }
   else if(st.int_idm_taken)
   {
      if(st.int_trend == 1)
      {
         if(!st.int_post_sweep_bounced)
         {
            if(l < st.int_sweep_extreme || st.int_sweep_extreme <= 0.0) st.int_sweep_extreme = l;
            if(rates[i].time > st.int_idm_sweep_time && c > rates[i].open && h > rates[i - 1].high)
            {
               st.int_post_sweep_bounced = true;
               if(st.int_sweep_extreme > st.int_choch_target) st.int_choch_target = st.int_sweep_extreme;
            }
         }
      }
      else
      {
         if(!st.int_post_sweep_bounced)
         {
            if(h > st.int_sweep_extreme) st.int_sweep_extreme = h;
            if(rates[i].time > st.int_idm_sweep_time && c < rates[i].open && l < rates[i - 1].low)
            {
               st.int_post_sweep_bounced = true;
               if(st.int_choch_target <= 0.0 || st.int_sweep_extreme < st.int_choch_target) st.int_choch_target = st.int_sweep_extreme;
            }
         }
      }
   }

   if(st.int_trend == 1)
   {
      // iCHoCH Bearish (tidak menghapus zona External)
      if(c < st.int_choch_target)
      {
         st.int_zone_cnt = 0;
         MapSMCLegPOIs(rates, int_ext_idx, i, false, st.atr_val, st.int_zones, st.int_zone_cnt);
         st.int_trend              = -1;
         st.int_choch_target       = st.int_leg_high;
         st.int_bos_target         = l;
         st.int_leg_high           = st.int_choch_target;
         st.int_leg_low            = l;
         st.int_leg_start_time     = st.int_ext_time;
         st.int_ext_time           = rates[i].time;
         st.int_idm_valid          = false;
         st.int_idm_taken          = false;
         st.int_idm_level          = 0.0;
         st.int_idm_confirm_time   = 0;
         st.int_idm_sweep_time     = 0;
         st.int_sweep_extreme      = 0.0;
         st.int_post_sweep_bounced = false;
         st.int_last_event_dir     = -1;
         st.int_last_choch_time    = rates[i].time;
         return;
      }

      // iBOS Bullish (hanya jika iIDM Uptrend sudah tersapu!)
      if(st.int_idm_taken)
      {
         if(c > st.int_bos_target)
         {
            double new_hl = rates[int_start_idx].low;
            int new_hl_idx = int_start_idx;
            for(int k = int_start_idx; k <= i; k++)
               if(rates[k].low < new_hl) { new_hl = rates[k].low; new_hl_idx = k; }

            MapSMCLegPOIs(rates, new_hl_idx, i, true, st.atr_val, st.int_zones, st.int_zone_cnt);
            st.int_choch_target       = new_hl;
            st.int_leg_low            = new_hl;
            st.int_leg_high           = h;
            st.int_bos_target         = h;
            st.int_leg_start_time     = rates[new_hl_idx].time;
            st.int_ext_time           = rates[i].time;
            st.int_idm_valid          = false;
            st.int_idm_taken          = false;
            st.int_idm_level          = 0.0;
            st.int_idm_confirm_time   = 0;
            st.int_idm_sweep_time     = 0;
            st.int_sweep_extreme      = 0.0;
            st.int_post_sweep_bounced = false;
            double back_idm = 0.0;
            if(FindNearestValidIDMBackwards(rates, new_hl_idx, i, 1, st.int_leg_high, min_idm_dist, req_pivot, no_inside, back_idm))
            {
               st.int_idm_valid        = true;
               st.int_idm_level        = back_idm;
               st.int_idm_confirm_time = rates[i].time;
            }
            return;
         }
         else if(h > st.int_bos_target)
            st.int_bos_target = h;
      }
   }
   else
   {
      // iCHoCH Bullish (tidak menghapus zona External)
      if(c > st.int_choch_target)
      {
         st.int_zone_cnt = 0;
         MapSMCLegPOIs(rates, int_ext_idx, i, true, st.atr_val, st.int_zones, st.int_zone_cnt);
         st.int_trend              = 1;
         st.int_choch_target       = st.int_leg_low;
         st.int_bos_target         = h;
         st.int_leg_low            = st.int_choch_target;
         st.int_leg_high           = h;
         st.int_leg_start_time     = st.int_ext_time;
         st.int_ext_time           = rates[i].time;
         st.int_idm_valid          = false;
         st.int_idm_taken          = false;
         st.int_idm_level          = 0.0;
         st.int_idm_confirm_time   = 0;
         st.int_idm_sweep_time     = 0;
         st.int_sweep_extreme      = 0.0;
         st.int_post_sweep_bounced = false;
         st.int_last_event_dir     = 1;
         st.int_last_choch_time    = rates[i].time;
         return;
      }

      // iBOS Bearish (hanya jika iIDM Downtrend sudah tersapu!)
      if(st.int_idm_taken)
      {
         if(c < st.int_bos_target)
         {
            double new_lh = rates[int_start_idx].high;
            int new_lh_idx = int_start_idx;
            for(int k = int_start_idx; k <= i; k++)
               if(rates[k].high > new_lh) { new_lh = rates[k].high; new_lh_idx = k; }

            MapSMCLegPOIs(rates, new_lh_idx, i, false, st.atr_val, st.int_zones, st.int_zone_cnt);
            st.int_choch_target       = new_lh;
            st.int_leg_high           = new_lh;
            st.int_leg_low            = l;
            st.int_bos_target         = l;
            st.int_leg_start_time     = rates[new_lh_idx].time;
            st.int_ext_time           = rates[i].time;
            st.int_idm_valid          = false;
            st.int_idm_taken          = false;
            st.int_idm_level          = 0.0;
            st.int_idm_confirm_time   = 0;
            st.int_idm_sweep_time     = 0;
            st.int_sweep_extreme      = 0.0;
            st.int_post_sweep_bounced = false;
            double back_idm = 0.0;
            if(FindNearestValidIDMBackwards(rates, new_lh_idx, i, -1, st.int_leg_low, min_idm_dist, req_pivot, no_inside, back_idm))
            {
               st.int_idm_valid        = true;
               st.int_idm_level        = back_idm;
               st.int_idm_confirm_time = rates[i].time;
            }
            return;
         }
         else if(l < st.int_bos_target)
            st.int_bos_target = l;
      }
   }
}

// Proses maju 1 bar tertutup ke dalam state mesin SMC Dual-Layer (External + IDM-Coupled Internal)
void StepSMCStructureBar(const MqlRates &rates[], const int i, const int atr_p, const double idm_mult,
                         const bool req_pivot, const bool no_inside, SSMCStructureCache &st)
{
   double tr = MathMax(rates[i].high - rates[i].low,
               MathMax(MathAbs(rates[i].high - rates[i - 1].close), MathAbs(rates[i].low - rates[i - 1].close)));
   st.atr_val = ((st.atr_val * (atr_p - 1)) + tr) / (double)atr_p;

   double h = rates[i].high, l = rates[i].low, c = rates[i].close;
   double min_idm_dist = (idm_mult > 0.0) ? (st.atr_val * idm_mult) : 0.0;

   // Body-Close Invalidation per zona pada bar historis tertutup (External & Internal)
   for(int z = 0; z < st.zone_cnt; z++)
   {
      if(st.zones[z].is_mitigated) continue;
      if(st.zones[z].is_bull  && c < st.zones[z].bottom) st.zones[z].is_mitigated = true;
      if(!st.zones[z].is_bull && c > st.zones[z].top)    st.zones[z].is_mitigated = true;
   }
   for(int z = 0; z < st.int_zone_cnt; z++)
   {
      if(st.int_zones[z].is_mitigated) continue;
      if(st.int_zones[z].is_bull  && c < st.int_zones[z].bottom) st.int_zones[z].is_mitigated = true;
      if(!st.int_zones[z].is_bull && c > st.int_zones[z].top)    st.int_zones[z].is_mitigated = true;
   }

   int ext_idx       = i - 1;
   int leg_start_idx = 0;
   bool found_leg_start = false;
   for(int b = i; b >= 0; b--)
   {
      if(rates[b].time == st.ext_time)       ext_idx = b;
      if(rates[b].time == st.leg_start_time) { leg_start_idx = b; found_leg_start = true; break; }
   }
   if(!found_leg_start) leg_start_idx = 0;

   bool ext_idm_just_taken = StepIDMPullbackUpdate(rates, i, leg_start_idx, ext_idx, st.trend,
                                                   min_idm_dist, req_pivot, no_inside,
                                                   st.leg_high, st.leg_low, st.ext_time, st.bos_target,
                                                   st.idm_valid, st.idm_taken, st.idm_level, st.idm_confirm_time);

   if(st.trend == 1)
   {
      // CHoCH Bearish External
      if(c < st.choch_target)
      {
         st.zone_cnt = 0;
         MapSMCLegPOIs(rates, ext_idx, i, false, st.atr_val, st.zones, st.zone_cnt);
         st.trend            = -1;
         st.choch_target     = st.leg_high;
         st.bos_target       = l;
         st.leg_high         = st.choch_target;
         st.leg_low          = l;
         st.leg_start_time   = st.ext_time;
         st.ext_time         = rates[i].time;
         st.idm_valid        = false;
         st.idm_taken        = false;
         st.idm_level        = 0.0;
         st.idm_confirm_time = 0;
         ResetInternalSMCState(st);
         return;
      }
      else if(l < st.choch_target)
         st.choch_target = l;

      // BOS Bullish External
      if(st.idm_taken)
      {
         if(c > st.bos_target)
         {
            double new_hl = rates[leg_start_idx].low;
            int new_hl_idx = leg_start_idx;
            for(int k = leg_start_idx; k <= i; k++)
               if(rates[k].low < new_hl) { new_hl = rates[k].low; new_hl_idx = k; }

            MapSMCLegPOIs(rates, new_hl_idx, i, true, st.atr_val, st.zones, st.zone_cnt);
            st.choch_target     = new_hl;
            st.leg_low          = new_hl;
            st.leg_high         = h;
            st.bos_target       = h;
            st.leg_start_time   = rates[new_hl_idx].time;
            st.ext_time         = rates[i].time;
            st.idm_valid        = false;
            st.idm_taken        = false;
            st.idm_level        = 0.0;
            st.idm_confirm_time = 0;
            ResetInternalSMCState(st);
            double back_idm = 0.0;
            if(FindNearestValidIDMBackwards(rates, new_hl_idx, i, 1, st.leg_high, min_idm_dist, req_pivot, no_inside, back_idm))
            {
               st.idm_valid        = true;
               st.idm_level        = back_idm;
               st.idm_confirm_time = rates[i].time;
            }
            return;
         }
         else if(h > st.bos_target)
            st.bos_target = h;
      }
   }
   else
   {
      // CHoCH Bullish External
      if(c > st.choch_target)
      {
         st.zone_cnt = 0;
         MapSMCLegPOIs(rates, ext_idx, i, true, st.atr_val, st.zones, st.zone_cnt);
         st.trend            = 1;
         st.choch_target     = st.leg_low;
         st.bos_target       = h;
         st.leg_low          = st.choch_target;
         st.leg_high         = h;
         st.leg_start_time   = st.ext_time;
         st.ext_time         = rates[i].time;
         st.idm_valid        = false;
         st.idm_taken        = false;
         st.idm_level        = 0.0;
         st.idm_confirm_time = 0;
         ResetInternalSMCState(st);
         return;
      }
      else if(h > st.choch_target)
         st.choch_target = h;

      // BOS Bearish External
      if(st.idm_taken)
      {
         if(c < st.bos_target)
         {
            double new_lh = rates[leg_start_idx].high;
            int new_lh_idx = leg_start_idx;
            for(int k = leg_start_idx; k <= i; k++)
               if(rates[k].high > new_lh) { new_lh = rates[k].high; new_lh_idx = k; }

            MapSMCLegPOIs(rates, new_lh_idx, i, false, st.atr_val, st.zones, st.zone_cnt);
            st.choch_target     = new_lh;
            st.leg_high         = new_lh;
            st.leg_low          = l;
            st.bos_target       = l;
            st.leg_start_time   = rates[new_lh_idx].time;
            st.ext_time         = rates[i].time;
            st.idm_valid        = false;
            st.idm_taken        = false;
            st.idm_level        = 0.0;
            st.idm_confirm_time = 0;
            ResetInternalSMCState(st);
            double back_idm = 0.0;
            if(FindNearestValidIDMBackwards(rates, new_lh_idx, i, -1, st.leg_low, min_idm_dist, req_pivot, no_inside, back_idm))
            {
               st.idm_valid        = true;
               st.idm_level        = back_idm;
               st.idm_confirm_time = rates[i].time;
            }
            return;
         }
         else if(l < st.bos_target)
            st.bos_target = l;
      }
   }

   // Update Layer 2 Internal (aktif hanya setelah External IDM terambil; inisialisasi selalu reversal dari External)
   if(ext_idm_just_taken)
      InitInternalFromValidExternal(rates, ext_idx, i, min_idm_dist, req_pivot, no_inside, st);
   else if(st.int_active)
      StepInternalSMCStructureBar(rates, i, min_idm_dist, req_pivot, no_inside, st);
}

// Bangun / perbarui cache struktur SMC secara inkremental O(1) per candle baru:
// - Seed historis dijalankan 1x di awal
// - Setiap candle baru cukup maju 1 langkah tanpa replay ribuan bar dari nol
int GetOrBuildSMCBaseCache(const string sym, const ENUM_TIMEFRAMES tf, const int shift)
{
   datetime bar0_t = (datetime)SeriesInfoInteger(sym, tf, SERIES_LASTBAR_DATE);
   if(bar0_t <= 0) return -1;

   double idm_mult  = MathMax(0.0, InpSMCIdmAtrMult);
   bool   req_pivot = InpSMCIdmRequirePivot;
   bool   no_inside = InpSMCIdmNoInsideBar;

   int cache_idx = -1;
   for(int i = 0; i < ArraySize(g_smc_cache); i++)
   {
      if(g_smc_cache[i].sym == sym && g_smc_cache[i].tf == tf && g_smc_cache[i].shift == shift)
      {
         cache_idx = i;
         bool cfg_same = (MathAbs(g_smc_cache[i].idm_mult - idm_mult) < 1e-6 &&
                          g_smc_cache[i].idm_req_pivot == req_pivot &&
                          g_smc_cache[i].idm_no_inside == no_inside);
         if(g_smc_cache[i].bar0_time == bar0_t && cfg_same)
            return i; // O(1) cache hit dalam bar berjalan!
         break;
      }
   }
   if(cache_idx < 0)
   {
      cache_idx = ArraySize(g_smc_cache);
      ArrayResize(g_smc_cache, cache_idx + 1);
      g_smc_cache[cache_idx].valid                = false;
      g_smc_cache[cache_idx].last_closed_bar_time = 0;
      g_smc_cache[cache_idx].idm_confirm_time     = 0;
      g_smc_cache[cache_idx].idm_mult             = -1.0;
      g_smc_cache[cache_idx].idm_req_pivot        = false;
      g_smc_cache[cache_idx].idm_no_inside        = false;
      ResetInternalSMCState(g_smc_cache[cache_idx]);
   }

   g_smc_cache[cache_idx].sym       = sym;
   g_smc_cache[cache_idx].tf        = tf;
   g_smc_cache[cache_idx].shift     = shift;
   g_smc_cache[cache_idx].bar0_time = bar0_t;

   int atr_p    = MathMax(5, InpATRPeriod);
   int max_hist = MathMax(200, InpSMCHistoryBars);

   bool cfg_matches_cache = (MathAbs(g_smc_cache[cache_idx].idm_mult - idm_mult) < 1e-6 &&
                             g_smc_cache[cache_idx].idm_req_pivot == req_pivot &&
                             g_smc_cache[cache_idx].idm_no_inside == no_inside);

   // FAST INCREMENTAL UPDATE PATH (hanya aktif jika InpSMCEngineMode == SMC_ENGINE_INCREMENTAL):
   if(InpSMCEngineMode == SMC_ENGINE_INCREMENTAL && g_smc_cache[cache_idx].valid && g_smc_cache[cache_idx].last_closed_bar_time > 0 && cfg_matches_cache)
   {
      int leg_bars_ago = (g_smc_cache[cache_idx].leg_start_time > 0)
                         ? iBarShift(sym, tf, g_smc_cache[cache_idx].leg_start_time, false)
                         : 100;
      if(leg_bars_ago < 0) leg_bars_ago = 100;
      int last_bars_ago = iBarShift(sym, tf, g_smc_cache[cache_idx].last_closed_bar_time, false);
      if(last_bars_ago < 0) last_bars_ago = 100;
      int span_need = MathMax(leg_bars_ago, last_bars_ago);
      int inc_req   = MathMax(120, MathMin(max_hist, span_need + 30));

      MqlRates inc_rates[];
      ArraySetAsSeries(inc_rates, false);
      int copied = CopyRates(sym, tf, 0, inc_req, inc_rates);
      if(copied >= 10)
      {
         int replay_end = copied - 1 - shift - 1;
         if(replay_end >= 2)
         {
            datetime target_last_t = inc_rates[replay_end].time;
            if(target_last_t == g_smc_cache[cache_idx].last_closed_bar_time)
               return cache_idx;

            int last_idx = -1;
            for(int b = replay_end; b >= 1; b--)
            {
               if(inc_rates[b].time == g_smc_cache[cache_idx].last_closed_bar_time)
               {
                  last_idx = b;
                  break;
               }
            }

            int max_inc_gap = MathMax(120, MathMin(600, max_hist / 2));
            if(last_idx >= 1 && last_idx < replay_end && (replay_end - last_idx) <= max_inc_gap)
            {
               for(int i = last_idx + 1; i <= replay_end; i++)
                  StepSMCStructureBar(inc_rates, i, atr_p, idm_mult, req_pivot, no_inside, g_smc_cache[cache_idx]);

               CompactSMCPoiZones(g_smc_cache[cache_idx].zones, g_smc_cache[cache_idx].zone_cnt);
               CompactSMCPoiZones(g_smc_cache[cache_idx].int_zones, g_smc_cache[cache_idx].int_zone_cnt);
               g_smc_cache[cache_idx].last_closed_bar_time = inc_rates[replay_end].time;
               return cache_idx;
            }
         }
      }
   }

   // ONE-TIME HISTORICAL SEED SCAN (berjalan 1x saat start atau saat opsi IDM berubah)
   g_smc_cache[cache_idx].idm_mult      = idm_mult;
   g_smc_cache[cache_idx].idm_req_pivot = req_pivot;
   g_smc_cache[cache_idx].idm_no_inside = no_inside;
   g_smc_cache[cache_idx].valid         = false;
   g_smc_cache[cache_idx].trend         = 0;
   g_smc_cache[cache_idx].zone_cnt      = 0;
   ResetInternalSMCState(g_smc_cache[cache_idx]);

   int avail_bars = iBars(sym, tf);
   if(avail_bars < 40) return cache_idx;

   int chunk_sizes[3] = {300, max_hist, avail_bars};
   MqlRates rates[];
   ArraySetAsSeries(rates, false);

   int n = 0;
   int start_trend = 0;
   int seed_idx = -1;
   double seed_bos = 0.0, seed_choch = 0.0;
   datetime seed_origin_t = 0;

   for(int c = 0; c < 3; c++)
   {
      int req = MathMin(avail_bars, chunk_sizes[c]);
      int copied = CopyRates(sym, tf, 0, req, rates);
      if(copied < 40) return cache_idx;
      n = copied;
      int replay_end = n - 1 - shift - 1;
      if(replay_end < 25) return cache_idx;

      for(int i = atr_p + 5; i < replay_end - 3; i++)
      {
         double tr_s = 0.0;
         for(int a = i - atr_p + 1; a <= i; a++)
            tr_s += MathMax(rates[a].high - rates[a].low,
                    MathMax(MathAbs(rates[a].high - rates[a - 1].close), MathAbs(rates[a].low - rates[a - 1].close)));
         double atr_i = tr_s / (double)atr_p;
         if(atr_i <= 0.0) continue;

         double seed_min_dist = (idm_mult > 0.0) ? (atr_i * idm_mult) : 0.0;

         bool is_sh = (rates[i].high >= rates[i - 1].high && rates[i].high >= rates[i - 2].high &&
                       rates[i].high >= rates[i + 1].high && rates[i].high >= rates[i + 2].high);
         bool is_sl = (rates[i].low  <= rates[i - 1].low  && rates[i].low  <= rates[i - 2].low  &&
                       rates[i].low  <= rates[i + 1].low  && rates[i].low  <= rates[i + 2].low);

         if(is_sh)
         {
            for(int p = i + 2; p < replay_end - 1; p++)
            {
               if(rates[p].high > rates[i].high) break;
               if(IsValidIDMCandidate(rates, p, i, replay_end - 1, 1, rates[i].high, seed_min_dist, req_pivot, no_inside))
               {
                  double pb_low = rates[p].low;
                  for(int k = p + 1; k <= replay_end; k++)
                  {
                     if(rates[k].close > rates[i].high)
                     {
                        start_trend   = 1;
                        seed_idx      = k;
                        seed_bos      = rates[k].high;
                        seed_choch    = pb_low;
                        seed_origin_t = rates[p].time;
                        break;
                     }
                     if(rates[k].low < pb_low) pb_low = rates[k].low;
                  }
                  if(start_trend != 0) break;
               }
            }
         }
         else if(is_sl)
         {
            for(int p = i + 2; p < replay_end - 1; p++)
            {
               if(rates[p].low < rates[i].low) break;
               if(IsValidIDMCandidate(rates, p, i, replay_end - 1, -1, rates[i].low, seed_min_dist, req_pivot, no_inside))
               {
                  double pb_hi = rates[p].high;
                  for(int k = p + 1; k <= replay_end; k++)
                  {
                     if(rates[k].close < rates[i].low)
                     {
                        start_trend   = -1;
                        seed_idx      = k;
                        seed_bos      = rates[k].low;
                        seed_choch    = pb_hi;
                        seed_origin_t = rates[p].time;
                        break;
                     }
                     if(rates[k].high > pb_hi) pb_hi = rates[k].high;
                  }
                  if(start_trend != 0) break;
               }
            }
         }
         if(start_trend != 0) break;
      }
      if(start_trend != 0 || (InpSMCEngineMode == SMC_ENGINE_INCREMENTAL && req >= max_hist)) break;
   }

   int replay_end = n - 1 - shift - 1;
   if(start_trend == 0 || seed_idx < 0 || seed_idx > replay_end) return cache_idx;

   g_smc_cache[cache_idx].trend            = start_trend;
   g_smc_cache[cache_idx].bos_target       = seed_bos;
   g_smc_cache[cache_idx].choch_target     = seed_choch;
   g_smc_cache[cache_idx].leg_high         = (start_trend == 1) ? seed_bos   : seed_choch;
   g_smc_cache[cache_idx].leg_low          = (start_trend == 1) ? seed_choch : seed_bos;
   g_smc_cache[cache_idx].ext_time         = rates[seed_idx].time;
   g_smc_cache[cache_idx].leg_start_time   = (seed_origin_t > 0) ? seed_origin_t : rates[seed_idx].time;
   g_smc_cache[cache_idx].idm_valid        = false;
   g_smc_cache[cache_idx].idm_taken        = false;
   g_smc_cache[cache_idx].idm_level        = 0.0;
   g_smc_cache[cache_idx].idm_confirm_time = 0;
   g_smc_cache[cache_idx].zone_cnt         = 0;
   ResetInternalSMCState(g_smc_cache[cache_idx]);

   double atr_val = 0.0;
   int atr_start = MathMax(1, seed_idx - atr_p + 1);
   for(int a = atr_start; a <= seed_idx; a++)
      atr_val += MathMax(rates[a].high - rates[a].low,
                 MathMax(MathAbs(rates[a].high - rates[a - 1].close), MathAbs(rates[a].low - rates[a - 1].close)));
   atr_val /= (double)MathMax(1, seed_idx - atr_start + 1);
   g_smc_cache[cache_idx].atr_val = atr_val;

   for(int i = seed_idx + 1; i <= replay_end; i++)
      StepSMCStructureBar(rates, i, atr_p, idm_mult, req_pivot, no_inside, g_smc_cache[cache_idx]);

   CompactSMCPoiZones(g_smc_cache[cache_idx].zones, g_smc_cache[cache_idx].zone_cnt);
   CompactSMCPoiZones(g_smc_cache[cache_idx].int_zones, g_smc_cache[cache_idx].int_zone_cnt);
   g_smc_cache[cache_idx].valid                = true;
   g_smc_cache[cache_idx].last_closed_bar_time = rates[replay_end].time;

   return cache_idx;
}

//+------------------------------------------------------------------+
//| RUNTIME: persistence, dashboard, grid/hedge, events               |
//+------------------------------------------------------------------+
bool IsTesterMode()
{
   return (MQLInfoInteger(MQL_TESTER) != 0 || MQLInfoInteger(MQL_OPTIMIZATION) != 0);
}

string AccountCurrencySafe()
{
   string c = AccountInfoString(ACCOUNT_CURRENCY);
   return (c == "") ? "USD" : c;
}

string SanitizeServerToken(string s)
{
   StringReplace(s, ":", "_");
   StringReplace(s, " ", "_");
   StringReplace(s, "\\", "_");
   StringReplace(s, "/", "_");
   return s;
}

string FormatMoney(const double v, const int dec = 2) { return DoubleToString(v, dec); }

string GetStatsFileName()
{
   return StringFormat("HICTSMC_%I64d_%I64u_%s.bin",
                       AccountInfoInteger(ACCOUNT_LOGIN),
                       InpMagicNumber,
                       SanitizeServerToken(AccountInfoString(ACCOUNT_SERVER)));
}

string GetStatsFullPath()
{
   return TerminalInfoString(TERMINAL_DATA_PATH) + "\\MQL5\\Files\\" + GetStatsFileName();
}

void WriteBinString(const int h, const string s)
{
   int len = StringLen(s);
   FileWriteInteger(h, len, INT_VALUE);
   if(len > 0) FileWriteString(h, s, len);
}

string ReadBinString(const int h)
{
   int len = FileReadInteger(h, INT_VALUE);
   if(len <= 0 || len > 512) return "";
   return FileReadString(h, len);
}

void MarkStatsDirty() { g_stats_dirty = true; }

void ResetStatsFresh()
{
   ZeroMemory(g_stats);
   g_stats.schema = STATS_SCHEMA;
   g_stats.login = (long)AccountInfoInteger(ACCOUNT_LOGIN);
   g_stats.account_name = AccountInfoString(ACCOUNT_NAME);
   g_stats.server = AccountInfoString(ACCOUNT_SERVER);
   g_stats.currency = AccountCurrencySafe();
   g_stats.magic = InpMagicNumber;
   g_stats.baseline_balance = AccountInfoDouble(ACCOUNT_BALANCE);
   g_stats.peak_equity = AccountInfoDouble(ACCOUNT_EQUITY);
   g_stats.peak_balance = g_stats.baseline_balance;
   g_stats.trough_balance = g_stats.baseline_balance;
   g_stats.last_processed_deal = 0;
}

bool StatsIdentityOK()
{
   if(g_stats.login != (long)AccountInfoInteger(ACCOUNT_LOGIN)) return false;
   if(g_stats.magic != InpMagicNumber) return false;
   if(g_stats.server != AccountInfoString(ACCOUNT_SERVER)) return false;
   return true;
}

void SaveStats()
{
   if(g_is_tester) return;
   int h = FileOpen(g_stats_filename, FILE_WRITE | FILE_BIN);
   if(h == INVALID_HANDLE) { Print("[HICTSMC] SaveStats gagal: ", g_stats_filename); return; }
   g_stats.schema = STATS_SCHEMA;
   g_stats.last_saved = TimeCurrent();
   FileWriteInteger(h, g_stats.schema, INT_VALUE);
   FileWriteLong(h, g_stats.login);
   WriteBinString(h, g_stats.account_name);
   WriteBinString(h, g_stats.server);
   WriteBinString(h, g_stats.currency);
   FileWriteLong(h, (long)g_stats.magic);
   FileWriteDouble(h, g_stats.baseline_balance);
   FileWriteDouble(h, g_stats.peak_equity);
   FileWriteDouble(h, g_stats.max_eq_dd_money);
   FileWriteDouble(h, g_stats.max_eq_dd_pct);
   FileWriteLong(h, (long)g_stats.max_eq_dd_time);
   FileWriteDouble(h, g_stats.peak_balance);
   FileWriteDouble(h, g_stats.trough_balance);
   FileWriteDouble(h, g_stats.max_bal_dd_money);
   FileWriteDouble(h, g_stats.max_bal_dd_pct);
   FileWriteDouble(h, g_stats.max_bal_gain_money);
   FileWriteDouble(h, g_stats.max_bal_gain_pct);
   FileWriteInteger(h, g_stats.total_trades, INT_VALUE);
   FileWriteInteger(h, g_stats.win_trades, INT_VALUE);
   FileWriteInteger(h, g_stats.loss_trades, INT_VALUE);
   FileWriteInteger(h, g_stats.be_trades, INT_VALUE);
   FileWriteInteger(h, g_stats.grid_orders, INT_VALUE);
   FileWriteInteger(h, g_stats.hedge_orders, INT_VALUE);
   FileWriteInteger(h, g_stats.total_baskets, INT_VALUE);
   FileWriteInteger(h, g_stats.win_baskets, INT_VALUE);
   FileWriteInteger(h, g_stats.loss_baskets, INT_VALUE);
   FileWriteInteger(h, g_stats.be_baskets, INT_VALUE);
   FileWriteLong(h, (long)g_stats.last_processed_deal);
   FileWriteLong(h, (long)g_stats.last_saved);
   FileClose(h);
   g_stats_dirty = false;
}

bool LoadStats()
{
   if(g_is_tester) { ResetStatsFresh(); return false; }
   g_stats_filename = GetStatsFileName();
   g_stats_fullpath = GetStatsFullPath();
   if(!FileIsExist(g_stats_filename)) { ResetStatsFresh(); return false; }
   int h = FileOpen(g_stats_filename, FILE_READ | FILE_BIN);
   if(h == INVALID_HANDLE) { ResetStatsFresh(); return false; }
   int schema = FileReadInteger(h, INT_VALUE);
   if(schema != STATS_SCHEMA) { FileClose(h); ResetStatsFresh(); return false; }
   g_stats.schema = schema;
   g_stats.login = (long)FileReadLong(h);
   g_stats.account_name = ReadBinString(h);
   g_stats.server = ReadBinString(h);
   g_stats.currency = ReadBinString(h);
   g_stats.magic = (ulong)FileReadLong(h);
   g_stats.baseline_balance = FileReadDouble(h);
   g_stats.peak_equity = FileReadDouble(h);
   g_stats.max_eq_dd_money = FileReadDouble(h);
   g_stats.max_eq_dd_pct = FileReadDouble(h);
   g_stats.max_eq_dd_time = (datetime)FileReadLong(h);
   g_stats.peak_balance = FileReadDouble(h);
   g_stats.trough_balance = FileReadDouble(h);
   g_stats.max_bal_dd_money = FileReadDouble(h);
   g_stats.max_bal_dd_pct = FileReadDouble(h);
   g_stats.max_bal_gain_money = FileReadDouble(h);
   g_stats.max_bal_gain_pct = FileReadDouble(h);
   g_stats.total_trades = FileReadInteger(h, INT_VALUE);
   g_stats.win_trades = FileReadInteger(h, INT_VALUE);
   g_stats.loss_trades = FileReadInteger(h, INT_VALUE);
   g_stats.be_trades = FileReadInteger(h, INT_VALUE);
   g_stats.grid_orders = FileReadInteger(h, INT_VALUE);
   g_stats.hedge_orders = FileReadInteger(h, INT_VALUE);
   g_stats.total_baskets = FileReadInteger(h, INT_VALUE);
   g_stats.win_baskets = FileReadInteger(h, INT_VALUE);
   g_stats.loss_baskets = FileReadInteger(h, INT_VALUE);
   g_stats.be_baskets = FileReadInteger(h, INT_VALUE);
   g_stats.last_processed_deal = (ulong)FileReadLong(h);
   g_stats.last_saved = (datetime)FileReadLong(h);
   FileClose(h);
   if(!StatsIdentityOK()) { ResetStatsFresh(); return false; }
   return true;
}

void CreateRect(string name, int x, int y, int w, int h, color bg, color border)
{
   name = g_prefix + name;
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_BACK, false);
   }
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, name, OBJPROP_COLOR, border);
}

void CreateLabel(string name, int x, int y, string text, color clr, int fs = 8, bool bold = false)
{
   name = g_prefix + name;
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   }
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fs);
   ObjectSetString(0, name, OBJPROP_FONT, bold ? "Segoe UI Bold" : "Segoe UI");
}

void DestroyDashboardUI() { ObjectsDeleteAll(0, g_prefix); ChartRedraw(); }

void CreateDashboardUI()
{
   DestroyDashboardUI();
   int x = 12, y = 16, w = 430, h = 330;
   CreateRect("PANEL", x, y, w, h, CLR_PANEL_BG, CLR_BORDER_HARD);
   CreateLabel("TITLE", x + 10, y + 8, "HYBRID ICT/SMC GRID-HEDGE V2", CLR_GOLD_NEON, 10, true);
   CreateLabel("V1", x + 10, y + 32, "Account:", CLR_TEXT_PURE, 8, true);
   CreateLabel("V2", x + 10, y + 50, "Equity / Balance:", CLR_CYAN_NEON, 8, true);
   CreateLabel("V3", x + 10, y + 68, "Trades / Winrate:", CLR_TEXT_PURE, 8, true);
   CreateLabel("V4", x + 10, y + 86, "Basket Winrate:", CLR_TEXT_PURE, 8, true);
   CreateLabel("V5", x + 10, y + 104, "Grid / Hedge:", CLR_TEXT_PURE, 8, true);
   CreateLabel("V6", x + 10, y + 122, "Balance Gain:", CLR_BULL_NEON, 8, true);
   CreateLabel("V7", x + 10, y + 140, "Drawdown:", CLR_BEAR_NEON, 8, true);
   CreateLabel("V8", x + 10, y + 158, "Basket PnL / Trail:", CLR_GOLD_NEON, 8, true);
   CreateLabel("V9", x + 10, y + 176, "Status:", CLR_CYAN_NEON, 8, true);
   CreateLabel("VF", x + 10, y + 198, "File persistensi:", CLR_TEXT_MED, 7, false);
}

int CountEAPositions()
{
   int cnt = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!g_pos.SelectByIndex(i)) continue;
      if(g_pos.Symbol() != _Symbol) continue;
      if((ulong)g_pos.Magic() != InpMagicNumber) continue;
      cnt++;
   }
   return cnt;
}

double CalcBasketNetProfit()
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

void CountActiveLayers(int &grid_layers, int &hedge_cnt)
{
   grid_layers = 0; hedge_cnt = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!g_pos.SelectByIndex(i)) continue;
      if(g_pos.Symbol() != _Symbol) continue;
      if((ulong)g_pos.Magic() != InpMagicNumber) continue;
      string kind; int layer; ParseHGSTag(g_pos.Comment(), kind, layer);
      if(kind == "G" && layer > grid_layers) grid_layers = layer;
      if(kind == "H") hedge_cnt++;
   }
}

void UpdateDashboardUI()
{
   string cur = AccountCurrencySafe();
   long login = AccountInfoInteger(ACCOUNT_LOGIN);
   string acc = AccountInfoString(ACCOUNT_NAME);
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double wr = (g_stats.total_trades > 0) ? (100.0 * g_stats.win_trades / g_stats.total_trades) : 0.0;
   double bwr = (g_stats.total_baskets > 0) ? (100.0 * g_stats.win_baskets / g_stats.total_baskets) : 0.0;
   double net_gain = bal - g_stats.baseline_balance;
   double cur_eq_dd = (g_stats.peak_equity > 0.0) ? MathMax(0.0, (g_stats.peak_equity - eq) / g_stats.peak_equity * 100.0) : 0.0;
   int act_grid = 0, act_hedge = 0; CountActiveLayers(act_grid, act_hedge);
   double basket_net = CalcBasketNetProfit();
   ObjectSetString(0, g_prefix + "V1", OBJPROP_TEXT, StringFormat("%s | Login: %I64d", acc, login));
   ObjectSetString(0, g_prefix + "V2", OBJPROP_TEXT, StringFormat("%s %s | Bal %s %s", FormatMoney(eq,2), cur, FormatMoney(bal,2), cur));
   ObjectSetString(0, g_prefix + "V3", OBJPROP_TEXT, StringFormat("%d (W%d L%d BE%d) | %.1f%%", g_stats.total_trades, g_stats.win_trades, g_stats.loss_trades, g_stats.be_trades, wr));
   ObjectSetString(0, g_prefix + "V4", OBJPROP_TEXT, StringFormat("%d (W%d L%d BE%d) | %.1f%%", g_stats.total_baskets, g_stats.win_baskets, g_stats.loss_baskets, g_stats.be_baskets, bwr));
   ObjectSetString(0, g_prefix + "V5", OBJPROP_TEXT, StringFormat("Grid %d (aktif %d) | Hedge %d (aktif %d)", g_stats.grid_orders, act_grid, g_stats.hedge_orders, act_hedge));
   ObjectSetString(0, g_prefix + "V6", OBJPROP_TEXT, StringFormat("Net +%s | Max run-up +%s (%.2f%%)", FormatMoney(net_gain,2), FormatMoney(g_stats.max_bal_gain_money,2), g_stats.max_bal_gain_pct));
   ObjectSetString(0, g_prefix + "V7", OBJPROP_TEXT, StringFormat("Eq max %.2f%% (%s) | Bal max %.2f%% | now %.2f%%", g_stats.max_eq_dd_pct, FormatMoney(g_stats.max_eq_dd_money,2), g_stats.max_bal_dd_pct, cur_eq_dd));
   ObjectSetString(0, g_prefix + "V8", OBJPROP_TEXT, StringFormat("Float %s | Trail %s floor %s", FormatMoney(basket_net,2), (g_trailing_active?"ON":"OFF"), FormatMoney(g_trailing_floor,2)));
   ObjectSetString(0, g_prefix + "V9", OBJPROP_TEXT, g_ea_enabled ? "ACTIVE" : "PAUSED");
   if(g_is_tester)
      ObjectSetString(0, g_prefix + "VF", OBJPROP_TEXT, "STRATEGY TESTER: persistensi OFF");
   else
      ObjectSetString(0, g_prefix + "VF", OBJPROP_TEXT, g_stats_fullpath);
   ChartRedraw();
}

bool CommentBelongsToEA(const string cmt) { return (StringFind(cmt, HGS_COMMENT_PREFIX) == 0); }

bool ParseHGSTag(const string cmt, string &kind, int &layer)
{
   kind = ""; layer = 0;
   if(!CommentBelongsToEA(cmt)) return false;
   int p = StringFind(cmt, "|"); if(p < 0) return false;
   string tag = StringSubstr(cmt, p + 1); if(StringLen(tag) < 1) return false;
   kind = StringSubstr(tag, 0, 1);
   if(kind == "G" && StringLen(tag) > 1) layer = (int)StringToInteger(StringSubstr(tag, 1));
   return true;
}

bool AlreadyClosedPos(const ulong pid)
{
   for(int i = 0; i < g_closed_pos_cnt; i++) if(g_closed_pos_ids[i] == pid) return true;
   return false;
}

double PositionNetClosed(const ulong position_id)
{
   if(position_id == 0 || !HistorySelectByPosition(position_id)) return 0.0;
   double net = 0.0;
   for(int d = 0; d < HistoryDealsTotal(); d++)
   {
      ulong dt = HistoryDealGetTicket(d); if(dt == 0) continue;
      if((ulong)HistoryDealGetInteger(dt, DEAL_POSITION_ID) != position_id) continue;
      net += HistoryDealGetDouble(dt, DEAL_PROFIT) + HistoryDealGetDouble(dt, DEAL_SWAP)
           + HistoryDealGetDouble(dt, DEAL_COMMISSION) + HistoryDealGetDouble(dt, DEAL_FEE);
   }
   return net;
}

void StartBasketCycle()
{
   g_cycle.active = true;
   g_cycle.started = TimeCurrent();
   g_cycle.open_net_snapshot = CalcBasketNetProfit();
   g_closed_pos_cnt = 0;
}

void RegisterClosedTrade(const double net)
{
   g_stats.total_trades++;
   if(net > 0.0001) g_stats.win_trades++;
   else if(net < -0.0001) g_stats.loss_trades++;
   else g_stats.be_trades++;
   MarkStatsDirty();
}

void RegisterBasketOutcome(const double net)
{
   g_stats.total_baskets++;
   if(net > 0.0001) g_stats.win_baskets++;
   else if(net < -0.0001) g_stats.loss_baskets++;
   else g_stats.be_baskets++;
   MarkStatsDirty();
}

void FinalizeBasketIfFlat()
{
   if(!g_cycle.active || CountEAPositions() > 0) return;
   double cycle_net = 0.0;
   for(int i = 0; i < g_closed_pos_cnt; i++) cycle_net += g_closed_pos_net[i];
   RegisterBasketOutcome(cycle_net);
   g_cycle.active = false;
   g_closed_pos_cnt = 0;
}

void UpdateEquityBalancePeaks()
{
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   if(eq > g_stats.peak_equity) { g_stats.peak_equity = eq; MarkStatsDirty(); }
   if(g_stats.peak_equity > 0.0)
   {
      double dd_m = MathMax(0.0, g_stats.peak_equity - eq);
      double dd_p = dd_m / g_stats.peak_equity * 100.0;
      if(dd_m > g_stats.max_eq_dd_money)
      {
         g_stats.max_eq_dd_money = dd_m; g_stats.max_eq_dd_pct = dd_p;
         g_stats.max_eq_dd_time = TimeCurrent(); MarkStatsDirty();
      }
   }
   if(bal > g_stats.peak_balance) { g_stats.peak_balance = bal; MarkStatsDirty(); }
   if(bal < g_stats.trough_balance) { g_stats.trough_balance = bal; MarkStatsDirty(); }
   if(g_stats.peak_balance > 0.0)
   {
      double bdd_m = MathMax(0.0, g_stats.peak_balance - bal);
      double bdd_p = bdd_m / g_stats.peak_balance * 100.0;
      if(bdd_m > g_stats.max_bal_dd_money) { g_stats.max_bal_dd_money = bdd_m; g_stats.max_bal_dd_pct = bdd_p; MarkStatsDirty(); }
   }
   if(g_stats.trough_balance > 0.0)
   {
      double gain_m = MathMax(0.0, bal - g_stats.trough_balance);
      double gain_p = gain_m / g_stats.trough_balance * 100.0;
      if(gain_m > g_stats.max_bal_gain_money) { g_stats.max_bal_gain_money = gain_m; g_stats.max_bal_gain_pct = gain_p; MarkStatsDirty(); }
   }
}

void ProcessDealStats(const ulong deal_ticket)
{
   if(deal_ticket == 0 || !HistoryDealSelect(deal_ticket)) return;
   if((ulong)HistoryDealGetInteger(deal_ticket, DEAL_MAGIC) != InpMagicNumber) return;
   if(HistoryDealGetString(deal_ticket, DEAL_SYMBOL) != _Symbol) return;
   long entry = HistoryDealGetInteger(deal_ticket, DEAL_ENTRY);
   string cmt = HistoryDealGetString(deal_ticket, DEAL_COMMENT);
   if(entry == DEAL_ENTRY_IN || entry == DEAL_ENTRY_INOUT)
   {
      string kind; int layer; ParseHGSTag(cmt, kind, layer);
      if(kind == "G") { g_stats.grid_orders++; MarkStatsDirty(); }
      else if(kind == "H") { g_stats.hedge_orders++; MarkStatsDirty(); }
      if(CommentBelongsToEA(cmt) && !g_cycle.active) StartBasketCycle();
      g_stats.last_processed_deal = deal_ticket;
      return;
   }
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY) return;
   ulong pos_id = (ulong)HistoryDealGetInteger(deal_ticket, DEAL_POSITION_ID);
   if(pos_id == 0 || AlreadyClosedPos(pos_id)) return;
   if(PositionSelectByTicket(pos_id)) return;
   double net = PositionNetClosed(pos_id);
   RegisterClosedTrade(net);
   if(g_closed_pos_cnt < 256)
   {
      g_closed_pos_ids[g_closed_pos_cnt] = pos_id;
      g_closed_pos_net[g_closed_pos_cnt] = net;
      g_closed_pos_cnt++;
   }
   g_stats.last_processed_deal = deal_ticket;
   FinalizeBasketIfFlat();
}

void ReplayMissedDeals()
{
   if(g_is_tester || g_stats.last_processed_deal == 0) return;
   datetime from_t = TimeCurrent() - 120 * 86400;
   if(!HistorySelect(from_t, TimeCurrent())) return;
   for(int d = 0; d < HistoryDealsTotal(); d++)
   {
      ulong dt = HistoryDealGetTicket(d);
      if(dt > g_stats.last_processed_deal) ProcessDealStats(dt);
   }
}

double GetSmartPointStep()
{
   double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT); if(pt <= 0) pt = 0.00001;
   return pt * InpAssetStepMultiplier;
}

double GetGridStepPrice(const int layer_index)
{
   double step_pts = (double)InpBaseGridStepPoints;
   if(InpGridStepMode == GRID_STEP_DYNAMIC_ATR)
   {
      int h = iATR(_Symbol, PERIOD_M5, InpATRPeriod);
      if(h != INVALID_HANDLE) { double b[]; if(CopyBuffer(h,0,0,1,b)==1 && b[0]>0) step_pts = b[0]/GetSmartPointStep()*InpATR_Multiplier; IndicatorRelease(h); }
   }
   double mult = MathPow(InpGridStepExpansion, MathMax(0, layer_index - 1));
   return step_pts * GetSmartPointStep() * mult;
}

double NormalizeLots(const double raw)
{
   double min_l = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double max_l = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double v = MathMax(min_l, MathMin(max_l, raw));
   if(step > 0) v = MathFloor(v/step)*step;
   return MathMin(v, InpMaxLotPerOrder);
}

double LotForLayer(const int layer) { double lot = InpInitialLot; for(int i=1;i<layer;i++) lot*=InpLotMultiplier; return NormalizeLots(lot); }

bool SpreadOK()
{
   if(!g_sym.Name(_Symbol)) return false; g_sym.RefreshRates();
   return ((g_sym.Ask()-g_sym.Bid())/GetSmartPointStep() <= InpMaxSpreadPoints);
}

bool SessionOK()
{
   MqlDateTime dt; TimeToStruct(TimeCurrent(), dt); int cur = dt.hour*60+dt.min;
   int sh=1,sm=0,eh=22,em=0;
   int c1=StringFind(InpTradeSessionStart,":"); if(c1>0){sh=(int)StringToInteger(StringSubstr(InpTradeSessionStart,0,c1)); sm=(int)StringToInteger(StringSubstr(InpTradeSessionStart,c1+1));}
   int c2=StringFind(InpTradeSessionEnd,":"); if(c2>0){eh=(int)StringToInteger(StringSubstr(InpTradeSessionEnd,0,c2)); em=(int)StringToInteger(StringSubstr(InpTradeSessionEnd,c2+1));}
   int st=sh*60+sm, en=eh*60+em;
   if(st<=en) return (cur>=st && cur<=en);
   return (cur>=st || cur<=en);
}

bool IsStrongBullishEngulfingBreak(const string sym, const ENUM_TIMEFRAMES tf, const int shift, double &a, double &b)
{
   MqlRates r[]; ArraySetAsSeries(r,true); if(CopyRates(sym,tf,shift,3,r)<3) return false;
   a=r[0].close; b=r[1].low;
   if(r[1].close>=r[1].open) return false;
   return (r[0].close>r[0].open && (r[0].close>=r[1].high||r[0].high>=r[1].high) && r[0].low<=r[1].low && (r[0].close-r[0].open)>(r[1].open-r[1].close)*InpBodyRatioMult);
}

bool IsStrongBearishEngulfingBreak(const string sym, const ENUM_TIMEFRAMES tf, const int shift, double &a, double &b)
{
   MqlRates r[]; ArraySetAsSeries(r,true); if(CopyRates(sym,tf,shift,3,r)<3) return false;
   a=r[0].close; b=r[1].high;
   if(r[1].close<=r[1].open) return false;
   return (r[0].close<r[0].open && (r[0].close<=r[1].low||r[0].low<=r[1].low) && r[0].high>=r[1].high && (r[0].open-r[0].close)>(r[1].close-r[1].open)*InpBodyRatioMult);
}

bool PriceActionConfirm(const bool want_buy)
{
   double a,b;
   if(want_buy) return IsStrongBullishEngulfingBreak(_Symbol,PERIOD_M1,1,a,b);
   return IsStrongBearishEngulfingBreak(_Symbol,PERIOD_M1,1,a,b);
}

bool PriceInZone(const double price, const bool want_buy)
{
   int idx = GetOrBuildSMCBaseCache(_Symbol, InpZoneTimeframe, 0); if(idx<0) return false;
   for(int z=0; z<g_smc_cache[idx].zone_cnt; z++)
   {
      SSMCPoiZone zone = g_smc_cache[idx].zones[z];
      if(zone.is_mitigated) continue;
      if(want_buy && !zone.is_bull) continue;
      if(!want_buy && zone.is_bull) continue;
      double top=zone.top, bot=zone.bottom; if(top<bot){double t=top;top=bot;bot=t;}
      if(price>=bot && price<=top) return true;
   }
   return false;
}

bool OpenMarket(const bool is_buy, const string tag, const double lots)
{
   string cmt = HGS_COMMENT_PREFIX + tag;
   g_trade.SetExpertMagicNumber(InpMagicNumber); g_trade.SetDeviationInPoints(InpSlippage);
   return is_buy ? g_trade.Buy(lots,_Symbol,0,0,0,cmt) : g_trade.Sell(lots,_Symbol,0,0,0,cmt);
}

void CloseAllBasket(const string reason)
{
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      if(!g_pos.SelectByIndex(i)) continue;
      if(g_pos.Symbol()!=_Symbol) continue;
      if((ulong)g_pos.Magic()!=InpMagicNumber) continue;
      g_trade.PositionClose(g_pos.Ticket());
   }
   g_trailing_active=false; g_peak_basket_profit=0; g_trailing_floor=0;
   Print("[HICTSMC] ", reason);
}

void ManageBasketExit()
{
   double net = CalcBasketNetProfit();
   if(net >= InpBasketTP_Money && !InpTrailingProfit_Enabled) { CloseAllBasket("BasketTP"); return; }
   if(!InpTrailingProfit_Enabled) return;
   if(!g_trailing_active && net >= InpTrailingProfit_StartMoney)
   {
      g_trailing_active=true; g_peak_basket_profit=net; g_trailing_floor=net-InpTrailingProfit_StepMoney;
   }
   if(g_trailing_active)
   {
      if(net > g_peak_basket_profit) { g_peak_basket_profit=net; g_trailing_floor=g_peak_basket_profit-InpTrailingProfit_StepMoney; }
      if(net <= g_trailing_floor) CloseAllBasket("TrailingFloor");
   }
}

void TryOpenHedge()
{
   if(!InpEnableHedging) return;
   int gl=0, hc=0; CountActiveLayers(gl,hc); if(hc>0) return;
   double bv=0, sv=0;
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      if(!g_pos.SelectByIndex(i)) continue;
      if(g_pos.Symbol()!=_Symbol) continue;
      if((ulong)g_pos.Magic()!=InpMagicNumber) continue;
      if(g_pos.PositionType()==POSITION_TYPE_BUY) bv+=g_pos.Volume(); else sv+=g_pos.Volume();
   }
   double net=bv-sv;
   bool layer_trig = (gl >= InpHedgeTriggerLayer);
   double bal=AccountInfoDouble(ACCOUNT_BALANCE), eq=AccountInfoDouble(ACCOUNT_EQUITY);
   bool eq_trig = (bal>0 && (bal-eq)/bal*100.0 >= InpHedgeEquityLossPct);
   if(!layer_trig && !eq_trig) return;
   double hv = NormalizeLots(MathAbs(net)*InpHedgeRatioPercent/100.0);
   if(hv<=0) return;
   if(net>0) OpenMarket(false,"H",hv); else if(net<0) OpenMarket(true,"H",hv);
}

void TryAddGridLayers()
{
   int buy_layers=0, sell_layers=0; double last_buy=0, last_sell=0;
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      if(!g_pos.SelectByIndex(i)) continue;
      if(g_pos.Symbol()!=_Symbol) continue;
      if((ulong)g_pos.Magic()!=InpMagicNumber) continue;
      string kind; int layer; ParseHGSTag(g_pos.Comment(),kind,layer);
      if(kind!="I" && kind!="G") continue;
      if(g_pos.PositionType()==POSITION_TYPE_BUY){ buy_layers=MathMax(buy_layers,(kind=="G")?layer:0); last_buy=g_pos.PriceOpen(); }
      else { sell_layers=MathMax(sell_layers,(kind=="G")?layer:0); last_sell=g_pos.PriceOpen(); }
   }
   g_sym.RefreshRates();
   if(InpGridDirMode!=GRID_DIR_SELL_ONLY && buy_layers<InpMaxGridOrders && last_buy>0)
   {
      double dist=GetGridStepPrice(buy_layers+1);
      if(g_sym.Bid()<=last_buy-dist) OpenMarket(true,"G"+IntegerToString(buy_layers+1),LotForLayer(buy_layers+2));
   }
   if(InpGridDirMode!=GRID_DIR_BUY_ONLY && sell_layers<InpMaxGridOrders && last_sell>0)
   {
      double dist=GetGridStepPrice(sell_layers+1);
      if(g_sym.Ask()>=last_sell+dist) OpenMarket(false,"G"+IntegerToString(sell_layers+1),LotForLayer(sell_layers+2));
   }
}

bool MarketFiltersOK()
{
   double ml = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
   if(ml > 0.0 && ml < InpMinMarginLevel) return false;
   int adx_h = iADX(_Symbol, PERIOD_M5, 14);
   if(adx_h != INVALID_HANDLE)
   {
      double b[];
      if(CopyBuffer(adx_h, 0, 0, 1, b) == 1 && b[0] > InpMaxADX_Filter) { IndicatorRelease(adx_h); return false; }
      IndicatorRelease(adx_h);
   }
   return true;
}

void TryInitialEntries()
{
   if(CountEAPositions()>0 || !g_ea_enabled || !SpreadOK() || !SessionOK() || !MarketFiltersOK()) return;
   g_sym.RefreshRates(); double mid=(g_sym.Ask()+g_sym.Bid())*0.5;
   if(InpGridDirMode!=GRID_DIR_SELL_ONLY && PriceInZone(mid,true) && PriceActionConfirm(true)) OpenMarket(true,"I0",LotForLayer(1));
   else if(InpGridDirMode!=GRID_DIR_BUY_ONLY && PriceInZone(mid,false) && PriceActionConfirm(false)) OpenMarket(false,"I0",LotForLayer(1));
}

void RiskEquityGuard()
{
   double bal=AccountInfoDouble(ACCOUNT_BALANCE), eq=AccountInfoDouble(ACCOUNT_EQUITY);
   if(bal<=0) return;
   if((bal-eq)/bal*100.0 >= InpMaxEquityDD_Percent) { CloseAllBasket("HardEquityStop"); g_ea_enabled=false; }
}

void ReconstructCycleOnInit() { if(CountEAPositions()>0) StartBasketCycle(); }

int OnInit()
{
   g_is_tester = IsTesterMode();
   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpSlippage);
   if(!g_sym.Name(_Symbol)) return INIT_FAILED;
   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      Print("[HICTSMC WARNING] Akun bukan HEDGING.");
   bool loaded = LoadStats();
   if(!loaded) { ResetStatsFresh(); SaveStats(); }
   else ReplayMissedDeals();
   g_stats_filename = GetStatsFileName();
   g_stats_fullpath = GetStatsFullPath();
   if(!g_is_tester) Print("[HICTSMC] File persistensi: ", g_stats_fullpath);
   ReconstructCycleOnInit();
   CreateDashboardUI(); UpdateDashboardUI();
   EventSetTimer(1);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason) { EventKillTimer(); SaveStats(); DestroyDashboardUI(); ArrayResize(g_smc_cache,0); }

void OnTimer() { UpdateEquityBalancePeaks(); UpdateDashboardUI(); if(g_stats_dirty) SaveStats(); }

void OnTradeTransaction(const MqlTradeTransaction &trans,const MqlTradeRequest &req,const MqlTradeResult &res)
{
   if(trans.type==TRADE_TRANSACTION_DEAL_ADD) ProcessDealStats(trans.deal);
}

void OnTick()
{
   if(!g_sym.RefreshRates()) return;
   RiskEquityGuard();
   if(CountEAPositions()>0) { ManageBasketExit(); TryAddGridLayers(); TryOpenHedge(); }
   else TryInitialEntries();
   datetime m5=iTime(_Symbol,PERIOD_M5,0);
   if(m5!=g_last_m5_bar){ g_last_m5_bar=m5; GetOrBuildSMCBaseCache(_Symbol,InpZoneTimeframe,0); }
   UpdateEquityBalancePeaks();
}
