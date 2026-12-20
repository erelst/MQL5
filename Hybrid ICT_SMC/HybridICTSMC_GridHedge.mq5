//+------------------------------------------------------------------+
//|                                    HybridICTSMC_GridHedge.mq5      |
//|        Hybrid ICT/SMC Grid-Hedge Scalper EA (PRD V2)               |
//+------------------------------------------------------------------+
#property copyright "Hybrid ICT/SMC Grid-Hedge"
#property version   "2.11"
#property description "Grid + Dynamic Hedging berbasis ICT/SMC. Dashboard statistik persisten per akun."
#property strict

#include <Trade/Trade.mqh>
#include <Trade/PositionInfo.mqh>
#include <Trade/SymbolInfo.mqh>
#include <HybridSMC_PrdZones.mqh>

enum ENUM_GRID_STEP_MODE { GRID_STEP_FIXED = 0, GRID_STEP_DYNAMIC_ATR = 1 };
enum ENUM_GRID_DIR_MODE  { GRID_DIR_TWO_WAY = 0, GRID_DIR_BUY_ONLY = 1, GRID_DIR_SELL_ONLY = 2 };
enum ENUM_SMC_ENGINE_MODE { SMC_ENGINE_INCREMENTAL = 0, SMC_ENGINE_FULL = 1 };
enum ENUM_ASSET_PROFILE { ASSET_PROFILE_AUTO = 0, ASSET_PROFILE_FOREX = 1, ASSET_PROFILE_XAU = 2, ASSET_PROFILE_INDEX = 3, ASSET_PROFILE_CRYPTO = 4 };

#define HGS_COMMENT_PREFIX "HGS|"
#define STATS_SCHEMA 2
#define ZONE_DRAW_PREFIX "HICTSMC_Z_"
#define MAX_ZONE_DRAW 12

input group "=== GENERAL ==="
input ulong               InpMagicNumber            = 20261217;
input int                 InpSlippage               = 30;
input int                 InpMaxSpreadPoints        = 50;              // Max spread (points); ECN XAU ~30-50
input bool                InpLogEntryDiagnostics    = false;           // Log gate entry 1x per bar M5 (Journal)
input string              InpTradeSessionStart      = "01:00";
input string              InpTradeSessionEnd        = "22:00";
input bool                InpUseSymbolTradeSessions = true;           // Ikuti sesi TRADE simbol di broker (hindari market closed)
input double              InpMaxADX_Filter          = 30.0;
input ENUM_ASSET_PROFILE  InpAssetProfile           = ASSET_PROFILE_AUTO;
input double              InpMaxCandleATR_Multiple  = 2.5;
input bool                InpUseNYSessionFilter     = false;
input int                 InpForexRolloverBlockMin  = 0;               // 0=off; blok siklus baru ±menit 00:00 server
input double              InpCryptoWeekendSpreadMult = 1.5;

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
input double              InpMinRejectionWickPct    = 55.0;
input double              InpImpulseAtrMult         = 0.60;
input bool                InpEnableBPR              = true;
input double              InpPropulsionOBFillPct    = 50.0;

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

input group "=== EXPERIMENTAL (diagnosa arah) ==="
input bool                InpExperimentalFlipEntry  = false;  // true: hanya balik BUY/SELL di OpenMarket; logika sinyal tetap
input bool                InpPauseGridWhenHedged     = true;   // non-experimental: jangan tambah layer saat hedge aktif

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
   double   peak_basket_profit;
   double   trailing_floor;
   bool     trailing_active;
   datetime daily_loss_day;
   double   daily_realized_loss;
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
datetime       g_last_entry_diag_m5 = 0;
datetime       g_entry_blocked_until = 0;

int            g_h_atr_m5 = INVALID_HANDLE;
int            g_h_adx_m5 = INVALID_HANDLE;
ENUM_ASSET_PROFILE g_resolved_asset = ASSET_PROFILE_FOREX;
datetime       g_daily_loss_day = 0;
double         g_daily_realized_loss = 0.0;
ulong          g_hedge_ticket = 0;
double         g_hedge_best_price = 0.0;

// Forward declarations (SMC + trading)
int  GetOrBuildSMCBaseCache(const string sym, const ENUM_TIMEFRAMES tf, const int shift);
int  CountEAPositions();
void CountActiveLayers(int &grid_layers, int &hedge_cnt);
double CalcBasketNetProfit();
double GetAtrM5();
double GetAtrMa50();
double GetAdxM5();
ENUM_ASSET_PROFILE ResolveAssetProfile();
bool VolatilityOK(const bool new_cycle);
bool DailyLossOK();
bool MarginOK(const bool is_buy, const double lots);
bool ExecutionPreflight(const bool is_buy, const double lots, const bool new_cycle);
bool SendMarketOrder(const bool is_buy, const double lots, const string cmt);
bool IsPinBarM1(const bool want_buy, const int shift);
bool IsMicroMssM1(const bool want_buy, const int shift);
void DrawActiveZones();
void DestroyZoneDraw();
void ReconstructTrailingOnInit();
void ManageHedgePositions();
void AddDailyRealizedLoss(const double pnl);
bool ExecFlipActive();
bool ExecBuy(const bool signal_buy);
int  BasketLockedSide(); // 1=buy basket, -1=sell, 0=flat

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
SSMCStructureCache g_smc_cache[];
// --- SMC ENGINE (ExpV2 extract) ---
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
         MapSMCLegPOIs(rates, int_ext_idx, i, false, st.atr_val, st.sym, st.int_zones, st.int_zone_cnt);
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

            MapSMCLegPOIs(rates, new_hl_idx, i, true, st.atr_val, st.sym, st.int_zones, st.int_zone_cnt);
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
         MapSMCLegPOIs(rates, int_ext_idx, i, true, st.atr_val, st.sym, st.int_zones, st.int_zone_cnt);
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

            MapSMCLegPOIs(rates, new_lh_idx, i, false, st.atr_val, st.sym, st.int_zones, st.int_zone_cnt);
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

   // PRD body-close / partial mitigation gate (External & Internal)
   SMC_MitigateZonesOnBar(rates[i].open, c, st.zones, st.zone_cnt);
   SMC_MitigateZonesOnBar(rates[i].open, c, st.int_zones, st.int_zone_cnt);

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
         MapSMCLegPOIs(rates, ext_idx, i, false, st.atr_val, st.sym, st.zones, st.zone_cnt);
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

            MapSMCLegPOIs(rates, new_hl_idx, i, true, st.atr_val, st.sym, st.zones, st.zone_cnt);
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
         MapSMCLegPOIs(rates, ext_idx, i, true, st.atr_val, st.sym, st.zones, st.zone_cnt);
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

            MapSMCLegPOIs(rates, new_lh_idx, i, false, st.atr_val, st.sym, st.zones, st.zone_cnt);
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
void BootstrapExternalPOIsIfEmpty(const MqlRates &rates[], const int replay_end, SSMCStructureCache &st)
{
   if(st.zone_cnt > 0 || st.trend == 0 || st.atr_val <= 0.0 || replay_end < 3 || st.sym == "") return;
   int leg_start = 0;
   for(int b = 0; b <= replay_end; b++)
      if(rates[b].time == st.leg_start_time) { leg_start = b; break; }
   int from = MathMax(2, MathMin(leg_start, replay_end - 2));
   bool bull = (st.trend == 1);
   MapSMCLegPOIs(rates, from, replay_end, bull, st.atr_val, st.sym, st.zones, st.zone_cnt);
   MapSMCLegPOIs(rates, from, replay_end, !bull, st.atr_val, st.sym, st.zones, st.zone_cnt);
}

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

               BootstrapExternalPOIsIfEmpty(inc_rates, replay_end, g_smc_cache[cache_idx]);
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

   BootstrapExternalPOIsIfEmpty(rates, replay_end, g_smc_cache[cache_idx]);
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
   g_stats.peak_basket_profit = 0.0;
   g_stats.trailing_floor = 0.0;
   g_stats.trailing_active = false;
   g_stats.daily_loss_day = 0;
   g_stats.daily_realized_loss = 0.0;
}

bool StatsIdentityOK()
{
   if(g_stats.login != (long)AccountInfoInteger(ACCOUNT_LOGIN)) return false;
   if(g_stats.magic != InpMagicNumber) return false;
   if(g_stats.server != AccountInfoString(ACCOUNT_SERVER)) return false;
   return true;
}

void SyncStatsTrailingRuntime()
{
   g_stats.peak_basket_profit = g_peak_basket_profit;
   g_stats.trailing_floor = g_trailing_floor;
   g_stats.trailing_active = g_trailing_active;
   g_stats.daily_loss_day = g_daily_loss_day;
   g_stats.daily_realized_loss = g_daily_realized_loss;
}

void ApplyStatsTrailingRuntime()
{
   g_peak_basket_profit = g_stats.peak_basket_profit;
   g_trailing_floor = g_stats.trailing_floor;
   g_trailing_active = g_stats.trailing_active;
   g_daily_loss_day = g_stats.daily_loss_day;
   g_daily_realized_loss = g_stats.daily_realized_loss;
}

void SaveStats()
{
   if(g_is_tester) return;
   SyncStatsTrailingRuntime();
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
   FileWriteDouble(h, g_stats.peak_basket_profit);
   FileWriteDouble(h, g_stats.trailing_floor);
   FileWriteInteger(h, g_stats.trailing_active ? 1 : 0, INT_VALUE);
   FileWriteLong(h, (long)g_stats.daily_loss_day);
   FileWriteDouble(h, g_stats.daily_realized_loss);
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
   if(schema != 1 && schema != STATS_SCHEMA) { FileClose(h); ResetStatsFresh(); return false; }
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
   if(schema >= 2)
   {
      g_stats.peak_basket_profit = FileReadDouble(h);
      g_stats.trailing_floor = FileReadDouble(h);
      g_stats.trailing_active = (FileReadInteger(h, INT_VALUE) != 0);
      g_stats.daily_loss_day = (datetime)FileReadLong(h);
      g_stats.daily_realized_loss = FileReadDouble(h);
   }
   else
   {
      g_stats.peak_basket_profit = 0.0;
      g_stats.trailing_floor = 0.0;
      g_stats.trailing_active = false;
      g_stats.daily_loss_day = 0;
      g_stats.daily_realized_loss = 0.0;
   }
   FileClose(h);
   if(!StatsIdentityOK()) { ResetStatsFresh(); return false; }
   ApplyStatsTrailingRuntime();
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
   int x = 12, y = 16, w = 430, h = 350;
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
   CreateLabel("V10", x + 10, y + 216, "Spread / Net lot:", CLR_TEXT_MED, 8, true);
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
      long spr_d = CurrentSpreadPoints();
   double bv = 0.0, sv = 0.0;
   for(int di = PositionsTotal() - 1; di >= 0; di--)
   {
      if(!g_pos.SelectByIndex(di)) continue;
      if(g_pos.Symbol() != _Symbol) continue;
      if((ulong)g_pos.Magic() != InpMagicNumber) continue;
      if(g_pos.PositionType() == POSITION_TYPE_BUY) bv += g_pos.Volume(); else sv += g_pos.Volume();
   }
   ObjectSetString(0, g_prefix + "V10", OBJPROP_TEXT, StringFormat("Spread %I64d / %d | Net %.2f / %.2f | Hedge %s", spr_d, InpMaxSpreadPoints, bv, sv, (act_hedge > 0 ? "ON" : "OFF")));
   string st = g_ea_enabled ? (InpExperimentalFlipEntry ? "ACTIVE|FLIP" : "ACTIVE") : "PAUSED";
   ObjectSetString(0, g_prefix + "V9", OBJPROP_TEXT, st);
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
   AddDailyRealizedLoss(net);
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
      double atr = GetAtrM5();
      if(atr > 0.0) step_pts = atr / GetSmartPointStep() * InpATR_Multiplier;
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

long CurrentSpreadPoints()
{
   if(!g_sym.Name(_Symbol)) return -1;
   g_sym.RefreshRates();
   long spr = (long)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   if(spr <= 0)
   {
      double step = GetSmartPointStep();
      if(step > 0.0) spr = (long)MathRound((g_sym.Ask() - g_sym.Bid()) / step);
   }
   return spr;
}

bool SpreadOK()
{
   long spr = CurrentSpreadPoints();
   if(spr < 0) return false;
   if(spr > (long)InpMaxSpreadPoints) return false;
   double atr = GetAtrM5();
   if(atr > 0.0 && InpMaxSpreadATR_Ratio > 0.0)
   {
      double spr_px = (double)spr * GetSmartPointStep();
      if(spr_px / atr > InpMaxSpreadATR_Ratio) return false;
   }
   return true;
}

int TimeOfDaySeconds(const MqlDateTime &dt) { return dt.hour * 3600 + dt.min * 60 + dt.sec; }

bool BrokerSymbolSessionOK()
{
   if(!InpUseSymbolTradeSessions) return true;
   long mode = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   if(mode == SYMBOL_TRADE_MODE_DISABLED || mode == SYMBOL_TRADE_MODE_CLOSEONLY) return false;
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   int now_sec = TimeOfDaySeconds(dt);
   bool found_any = false;
   for(int sess = 0; sess < 32; sess++)
   {
      datetime from_dt = 0, to_dt = 0;
      if(!SymbolInfoSessionTrade(_Symbol, (ENUM_DAY_OF_WEEK)dt.day_of_week, sess, from_dt, to_dt))
         break;
      found_any = true;
      int from_sec = (int)((long)from_dt % 86400);
      int to_sec   = (int)((long)to_dt % 86400);
      if(from_sec <= to_sec)
      {
         if(now_sec >= from_sec && now_sec <= to_sec) return true;
      }
      else if(now_sec >= from_sec || now_sec <= to_sec)
         return true;
   }
   // Jika simbol tidak menyediakan jadwal sesi, jangan blokir (mis. simbol 24/7).
   return !found_any;
}

bool SessionOK()
{
   if(TimeCurrent() < g_entry_blocked_until) return false;
   MqlDateTime dt; TimeToStruct(TimeCurrent(), dt); int cur = dt.hour*60+dt.min;
   int sh=1,sm=0,eh=22,em=0;
   int c1=StringFind(InpTradeSessionStart,":"); if(c1>0){sh=(int)StringToInteger(StringSubstr(InpTradeSessionStart,0,c1)); sm=(int)StringToInteger(StringSubstr(InpTradeSessionStart,c1+1));}
   int c2=StringFind(InpTradeSessionEnd,":"); if(c2>0){eh=(int)StringToInteger(StringSubstr(InpTradeSessionEnd,0,c2)); em=(int)StringToInteger(StringSubstr(InpTradeSessionEnd,c2+1));}
   int st=sh*60+sm, en=eh*60+em;
   bool in_user = (st<=en) ? (cur>=st && cur<=en) : (cur>=st || cur<=en);
   if(!in_user) return false;
   return BrokerSymbolSessionOK();
}


ENUM_ASSET_PROFILE ResolveAssetProfile()
{
   if(InpAssetProfile != ASSET_PROFILE_AUTO) return InpAssetProfile;
   string s = _Symbol;
   StringToUpper(s);
   if(StringFind(s, "BTC") >= 0 || StringFind(s, "ETH") >= 0 || StringFind(s, "CRYPTO") >= 0) return ASSET_PROFILE_CRYPTO;
   if(StringFind(s, "US100") >= 0 || StringFind(s, "NAS") >= 0 || StringFind(s, "USTEC") >= 0 || StringFind(s, "US30") >= 0) return ASSET_PROFILE_INDEX;
   if(StringFind(s, "XAU") >= 0 || StringFind(s, "GOLD") >= 0) return ASSET_PROFILE_XAU;
   return ASSET_PROFILE_FOREX;
}

double EffectiveMinMarginLevel()
{
   if(g_resolved_asset == ASSET_PROFILE_INDEX) return InpMinMarginLevel_Index;
   if(g_resolved_asset == ASSET_PROFILE_CRYPTO) return InpMinMarginLevel_Crypto;
   return InpMinMarginLevel;
}

double BufInd(const int h, const int shift = 0)
{
   if(h == INVALID_HANDLE) return -1.0;
   double b[]; ArraySetAsSeries(b, true);
   if(CopyBuffer(h, 0, shift, 1, b) != 1) return -1.0;
   return b[0];
}

double GetAtrM5() { return BufInd(g_h_atr_m5, 1); }
double GetAtrMa50()
{
   double b[]; ArraySetAsSeries(b, true);
   if(CopyBuffer(g_h_atr_m5, 0, 1, 50, b) < 50) return -1.0;
   double s = 0.0;
   for(int i = 0; i < 50; i++) s += b[i];
   return s / 50.0;
}
double GetAdxM5() { return BufInd(g_h_adx_m5, 1); }

void RollDailyLossIfNewDay()
{
   MqlDateTime dt; TimeToStruct(TimeCurrent(), dt);
   datetime day0 = (datetime)(TimeCurrent() - (dt.hour * 3600 + dt.min * 60 + dt.sec));
   if(g_daily_loss_day != day0)
   {
      g_daily_loss_day = day0;
      g_daily_realized_loss = 0.0;
      MarkStatsDirty();
   }
}

void AddDailyRealizedLoss(const double pnl)
{
   if(pnl >= 0.0) return;
   RollDailyLossIfNewDay();
   g_daily_realized_loss += MathAbs(pnl);
   MarkStatsDirty();
   if(InpDailyLossLimitMoney > 0.0 && g_daily_realized_loss >= InpDailyLossLimitMoney)
      g_ea_enabled = false;
}

bool DailyLossOK()
{
   if(InpDailyLossLimitMoney <= 0.0) return true;
   RollDailyLossIfNewDay();
   return (g_daily_realized_loss < InpDailyLossLimitMoney);
}

bool AssetSessionExtrasOK(const bool new_cycle)
{
   if(!new_cycle) return true;
   MqlDateTime dt; TimeToStruct(TimeCurrent(), dt);
   if(g_resolved_asset == ASSET_PROFILE_CRYPTO && (dt.day_of_week == 0 || dt.day_of_week == 6))
   {
      long spr = CurrentSpreadPoints();
      if(spr >= 0 && spr > (long)(InpMaxSpreadPoints * InpCryptoWeekendSpreadMult)) return false;
   }
   if(InpUseNYSessionFilter && g_resolved_asset == ASSET_PROFILE_INDEX)
   {
      int cur = dt.hour * 60 + dt.min;
      int ny0 = 15 * 60 + 30, ny1 = 22 * 60;
      if(cur < ny0 || cur > ny1) return false;
   }
   if(InpForexRolloverBlockMin > 0 && (g_resolved_asset == ASSET_PROFILE_FOREX || g_resolved_asset == ASSET_PROFILE_XAU))
   {
      int mins = dt.hour * 60 + dt.min;
      if(mins < InpForexRolloverBlockMin || mins >= (24 * 60 - InpForexRolloverBlockMin)) return false;
   }
   return true;
}

bool VolatilityOK(const bool new_cycle)
{
   if(!new_cycle) return true;
   double atr = GetAtrM5();
   double atr_ma = GetAtrMa50();
   if(atr > 0.0 && atr_ma > 0.0 && InpMaxATRRatio_Filter > 0.0)
      if(atr / atr_ma > InpMaxATRRatio_Filter) return false;
   if(InpMaxCandleATR_Multiple > 0.0 && atr > 0.0)
   {
      MqlRates r[]; ArraySetAsSeries(r, true);
      if(CopyRates(_Symbol, PERIOD_M5, 1, 1, r) == 1)
      {
         double body = MathAbs(r[0].close - r[0].open);
         if(body > InpMaxCandleATR_Multiple * atr) return false;
      }
   }
   return true;
}

bool StructureBiasOK(const bool want_buy, const bool new_cycle)
{
   if(!new_cycle) return true;
   int idx = GetOrBuildSMCBaseCache(_Symbol, InpZoneTimeframe, 0);
   if(idx < 0) return true;
   int tr = g_smc_cache[idx].trend;
   if(tr == 0) return true;
   if(want_buy && tr < 0) return false;
   if(!want_buy && tr > 0) return false;
   return true;
}

bool AdxCounterTrendOK(const bool want_buy, const bool new_cycle)
{
   if(!new_cycle) return true;
   double adx = GetAdxM5();
   if(adx < 0.0 || adx <= InpMaxADX_Filter) return true;
   int idx = GetOrBuildSMCBaseCache(_Symbol, InpZoneTimeframe, 0);
   if(idx < 0) return true;
   int tr = g_smc_cache[idx].trend;
   if(tr == 0) return false;
   if(want_buy && tr < 0) return false;
   if(!want_buy && tr > 0) return false;
   return true;
}

bool MarginOK(const bool is_buy, const double lots)
{
   double ml = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
   double min_ml = EffectiveMinMarginLevel();
   if(ml > 0.0 && ml < min_ml) return false;
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   double margin_used = AccountInfoDouble(ACCOUNT_MARGIN);
   if(eq > 0.0 && InpMaxMarginUsagePercent > 0.0)
      if(margin_used / eq * 100.0 > InpMaxMarginUsagePercent) return false;
   ENUM_ORDER_TYPE ot = is_buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   g_sym.RefreshRates();
   double price = is_buy ? g_sym.Ask() : g_sym.Bid();
   double need = 0.0;
   if(!OrderCalcMargin(ot, _Symbol, lots, price, need)) return false;
   if(AccountInfoDouble(ACCOUNT_MARGIN_FREE) < need * 1.1) return false;
   return true;
}

bool ExecutionPreflight(const bool is_buy, const double lots, const bool new_cycle)
{
   if(!g_ea_enabled) return false;
   if(TimeCurrent() < g_entry_blocked_until) return false;
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED)) return false;
   if(!BrokerSymbolSessionOK()) return false;
   if(!SpreadOK()) return false;
   if(new_cycle && !SessionOK()) return false;
   if(!MarginOK(is_buy, lots)) return false;
   if(new_cycle && !DailyLossOK()) return false;
   if(new_cycle && !VolatilityOK(true)) return false;
   if(new_cycle && !AssetSessionExtrasOK(true)) return false;
   if(new_cycle && !StructureBiasOK(is_buy, true)) return false;
   if(new_cycle && !AdxCounterTrendOK(is_buy, true)) return false;
   return true;
}

bool SendMarketOrder(const bool is_buy, const double lots, const string cmt)
{
   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpSlippage);
   for(int attempt = 0; attempt < 3; attempt++)
   {
      bool ok = is_buy ? g_trade.Buy(lots, _Symbol, 0, 0, 0, cmt) : g_trade.Sell(lots, _Symbol, 0, 0, 0, cmt);
      uint rc = g_trade.ResultRetcode();
      bool done = (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL || rc == TRADE_RETCODE_PLACED);
      if(ok && done) return true;
      if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_TRADE_DISABLED ||
         rc == TRADE_RETCODE_CLIENT_DISABLES_AT || rc == TRADE_RETCODE_CONNECTION)
      {
         g_entry_blocked_until = TimeCurrent() + 60;
         return false;
      }
      if(rc == TRADE_RETCODE_REQUOTE || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_PRICE_CHANGED ||
         rc == TRADE_RETCODE_TIMEOUT || rc == TRADE_RETCODE_TOO_MANY_REQUESTS || rc == TRADE_RETCODE_LOCKED)
      {
         Sleep(100);
         continue;
      }
      return false;
   }
   return false;
}

bool IsPinBarM1(const bool want_buy, const int shift = 1)
{
   MqlRates r[]; ArraySetAsSeries(r, true);
   if(CopyRates(_Symbol, PERIOD_M1, shift, 1, r) != 1) return false;
   double tr = r[0].high - r[0].low; if(tr <= 0.0) return false;
   double bt = MathMax(r[0].open, r[0].close), bb = MathMin(r[0].open, r[0].close);
   double wick_min = MathMax(0.50, MathMin(0.90, InpMinRejectionWickPct / 100.0));
   if(want_buy)
   {
      double lower = bb - r[0].low;
      return (lower >= wick_min * tr && (bt - bb) <= 0.35 * tr);
   }
   double upper = r[0].high - bt;
   return (upper >= wick_min * tr && (bt - bb) <= 0.35 * tr);
}

bool IsMicroMssM1(const bool want_buy, const int shift = 1)
{
   MqlRates r[]; ArraySetAsSeries(r, true);
   if(CopyRates(_Symbol, PERIOD_M1, shift, 12, r) < 12) return false;
   if(want_buy)
   {
      double sh = r[1].high;
      for(int i = 2; i < 10; i++) sh = MathMax(sh, r[i].high);
      return (r[0].close > sh && r[0].close > r[0].open);
   }
   double sl = r[1].low;
   for(int j = 2; j < 10; j++) sl = MathMin(sl, r[j].low);
   return (r[0].close < sl && r[0].close < r[0].open);
}

void DestroyZoneDraw() { ObjectsDeleteAll(0, ZONE_DRAW_PREFIX); }

void DrawActiveZones()
{
   if(g_is_tester) return;
   DestroyZoneDraw();
   int idx = GetOrBuildSMCBaseCache(_Symbol, InpZoneTimeframe, 0);
   if(idx < 0) return;
   g_sym.RefreshRates();
   double mid = (g_sym.Ask() + g_sym.Bid()) * 0.5;
   int drawn = 0;
   for(int z = 0; z < g_smc_cache[idx].zone_cnt && drawn < MAX_ZONE_DRAW; z++)
   {
      SSMCPoiZone zone = g_smc_cache[idx].zones[z];
      if(zone.is_mitigated || !zone.prd_valid) continue;
      double top = zone.top, bot = zone.bottom; if(top < bot) { double t = top; top = bot; bot = t; }
      if(mid < bot - 500 * GetSmartPointStep() || mid > top + 500 * GetSmartPointStep()) continue;
      string name = ZONE_DRAW_PREFIX + IntegerToString(drawn);
      datetime t1 = zone.bar_time;
      datetime t2 = t1 + PeriodSeconds(InpZoneTimeframe) * 8;
      color clr = zone.is_bull ? CLR_BULL_NEON : CLR_BEAR_NEON;
      if(!ObjectCreate(0, name, OBJ_RECTANGLE, 0, t1, top, t2, bot))
         continue;
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, name, OBJPROP_STYLE, STYLE_DOT);
      ObjectSetInteger(0, name, OBJPROP_WIDTH, 1);
      ObjectSetInteger(0, name, OBJPROP_BACK, true);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      drawn++;
   }
   ChartRedraw();
}

void ReconstructTrailingOnInit()
{
   if(CountEAPositions() <= 0) return;
   double net = CalcBasketNetProfit();
   if(net > g_peak_basket_profit)
   {
      g_peak_basket_profit = net;
      if(g_trailing_active) g_trailing_floor = g_peak_basket_profit - InpTrailingProfit_StepMoney;
   }
}

bool FindHedgeTicket(ulong &ticket)
{
   ticket = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!g_pos.SelectByIndex(i)) continue;
      if(g_pos.Symbol() != _Symbol) continue;
      if((ulong)g_pos.Magic() != InpMagicNumber) continue;
      string kind; int layer; ParseHGSTag(g_pos.Comment(), kind, layer);
      if(kind == "H") { ticket = g_pos.Ticket(); return true; }
   }
   return false;
}

bool FindFarthestGridTicket(const bool grid_is_buy, ulong &ticket)
{
   ticket = 0; double best = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!g_pos.SelectByIndex(i)) continue;
      if(g_pos.Symbol() != _Symbol) continue;
      if((ulong)g_pos.Magic() != InpMagicNumber) continue;
      string kind; int layer; ParseHGSTag(g_pos.Comment(), kind, layer);
      if(kind != "I" && kind != "G") continue;
      if(grid_is_buy && g_pos.PositionType() != POSITION_TYPE_BUY) continue;
      if(!grid_is_buy && g_pos.PositionType() != POSITION_TYPE_SELL) continue;
      double op = g_pos.PriceOpen();
      if(ticket == 0) { ticket = g_pos.Ticket(); best = op; continue; }
      if(grid_is_buy && op < best) { best = op; ticket = g_pos.Ticket(); }
      if(!grid_is_buy && op > best) { best = op; ticket = g_pos.Ticket(); }
   }
   return (ticket > 0);
}

void TryHedgeLossTrim()
{
   ulong ht = 0; if(!FindHedgeTicket(ht)) return;
   if(!g_pos.SelectByTicket(ht)) return;
   double hp = g_pos.Profit() + g_pos.Swap() + g_pos.Commission();
   if(hp < InpTrailingProfit_StepMoney * 0.5) return;
   bool hedge_buy = (g_pos.PositionType() == POSITION_TYPE_BUY);
   ulong gt = 0; if(!FindFarthestGridTicket(!hedge_buy, gt)) return;
   if(!g_pos.SelectByTicket(gt)) return;
   double gp = g_pos.Profit() + g_pos.Swap() + g_pos.Commission();
   if(gp >= 0.0) return;
   g_trade.PositionCloseBy(ht, gt);
}

void ManageHedgePositions()
{
   if(!InpEnableHedging || InpHedgeTrailingPoints <= 0) return;
   ulong ht = 0; if(!FindHedgeTicket(ht)) { g_hedge_ticket = 0; return; }
   g_hedge_ticket = ht;
   if(!g_pos.SelectByTicket(ht)) return;
   g_sym.RefreshRates();
   double step = (double)InpHedgeTrailingPoints * GetSmartPointStep();
   if(g_pos.PositionType() == POSITION_TYPE_BUY)
   {
      if(g_hedge_best_price <= 0.0 || g_sym.Bid() > g_hedge_best_price) g_hedge_best_price = g_sym.Bid();
      if(g_sym.Bid() <= g_hedge_best_price - step)
      {
         g_trade.PositionClose(ht);
         g_hedge_best_price = 0.0;
      }
   }
   else
   {
      if(g_hedge_best_price <= 0.0 || g_sym.Ask() < g_hedge_best_price) g_hedge_best_price = g_sym.Ask();
      if(g_sym.Ask() >= g_hedge_best_price + step)
      {
         g_trade.PositionClose(ht);
         g_hedge_best_price = 0.0;
      }
   }
   TryHedgeLossTrim();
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
   if(want_buy)
      return IsStrongBullishEngulfingBreak(_Symbol, PERIOD_M1, 1, a, b) || IsPinBarM1(true, 1) || IsMicroMssM1(true, 1);
   return IsStrongBearishEngulfingBreak(_Symbol, PERIOD_M1, 1, a, b) || IsPinBarM1(false, 1) || IsMicroMssM1(false, 1);
}

bool PriceInZone(const double price, const bool want_buy)
{
   int idx = GetOrBuildSMCBaseCache(_Symbol, InpZoneTimeframe, 0); if(idx<0) return false;
   for(int z=0; z<g_smc_cache[idx].zone_cnt; z++)
   {
      SSMCPoiZone zone = g_smc_cache[idx].zones[z];
      if(zone.is_mitigated) continue;
      if(!zone.prd_valid) continue;
      if(want_buy && !zone.is_bull) continue;
      if(!want_buy && zone.is_bull) continue;
      double top=zone.top, bot=zone.bottom; if(top<bot){double t=top;top=bot;bot=t;}
      if(price>=bot && price<=top) return true;
   }
   return false;
}

bool ExecFlipActive() { return InpExperimentalFlipEntry; }

bool ExecBuy(const bool signal_buy)
{
   return InpExperimentalFlipEntry ? !signal_buy : signal_buy;
}

int BasketLockedSide()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!g_pos.SelectByIndex(i)) continue;
      if(g_pos.Symbol() != _Symbol) continue;
      if((ulong)g_pos.Magic() != InpMagicNumber) continue;
      string kind; int layer; ParseHGSTag(g_pos.Comment(), kind, layer);
      if(kind != "I") continue;
      return (g_pos.PositionType() == POSITION_TYPE_BUY) ? 1 : -1;
   }
   double bv = 0.0, sv = 0.0;
   for(int j = PositionsTotal() - 1; j >= 0; j--)
   {
      if(!g_pos.SelectByIndex(j)) continue;
      if(g_pos.Symbol() != _Symbol) continue;
      if((ulong)g_pos.Magic() != InpMagicNumber) continue;
      string k2; int l2; ParseHGSTag(g_pos.Comment(), k2, l2);
      if(k2 != "I" && k2 != "G") continue;
      if(g_pos.PositionType() == POSITION_TYPE_BUY) bv += g_pos.Volume(); else sv += g_pos.Volume();
   }
   if(bv > sv + 1e-12) return 1;
   if(sv > bv + 1e-12) return -1;
   return 0;
}

bool OpenMarket(const bool is_buy, const string tag, const double lots, const bool new_cycle = false)
{
   bool exec_buy = ExecBuy(is_buy);
   if(!ExecutionPreflight(exec_buy, lots, new_cycle)) return false;
   string cmt = HGS_COMMENT_PREFIX + tag;
   return SendMarketOrder(exec_buy, lots, cmt);
}

void CloseAllBasket(const string reason)
{
   for(int pass = 0; pass < 6; pass++)
   {
      ulong buy_t = 0, sell_t = 0;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         if(!g_pos.SelectByIndex(i)) continue;
         if(g_pos.Symbol() != _Symbol) continue;
         if((ulong)g_pos.Magic() != InpMagicNumber) continue;
         if(g_pos.PositionType() == POSITION_TYPE_BUY && buy_t == 0) buy_t = g_pos.Ticket();
         if(g_pos.PositionType() == POSITION_TYPE_SELL && sell_t == 0) sell_t = g_pos.Ticket();
      }
      if(buy_t > 0 && sell_t > 0) g_trade.PositionCloseBy(buy_t, sell_t);
      else break;
   }
   for(int j = PositionsTotal() - 1; j >= 0; j--)
   {
      if(!g_pos.SelectByIndex(j)) continue;
      if(g_pos.Symbol() != _Symbol) continue;
      if((ulong)g_pos.Magic() != InpMagicNumber) continue;
      g_trade.PositionClose(g_pos.Ticket());
   }
   g_trailing_active = false; g_peak_basket_profit = 0; g_trailing_floor = 0;
   g_hedge_best_price = 0.0; g_hedge_ticket = 0;
   MarkStatsDirty();
   Print("[HICTSMC] ", reason);
}

void ManageBasketExit()
{
   double net = CalcBasketNetProfit();
   if(net >= InpBasketTP_Money && !InpTrailingProfit_Enabled) { CloseAllBasket("BasketTP"); return; }
   if(!InpTrailingProfit_Enabled) return;
   if(!g_trailing_active && net >= InpTrailingProfit_StartMoney)
   {
      g_trailing_active=true; g_peak_basket_profit=net; g_trailing_floor=net-InpTrailingProfit_StepMoney; MarkStatsDirty();
   }
   if(g_trailing_active)
   {
      if(net > g_peak_basket_profit) { g_peak_basket_profit=net; g_trailing_floor=g_peak_basket_profit-InpTrailingProfit_StepMoney; MarkStatsDirty(); }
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
   if(!InpExperimentalFlipEntry)
   {
      int gl_pause = 0, hc_pause = 0;
      CountActiveLayers(gl_pause, hc_pause);
      if(InpPauseGridWhenHedged && hc_pause > 0) return;
   }
   int lock_side = InpExperimentalFlipEntry ? 0 : BasketLockedSide();
   int buy_layers=0, sell_layers=0;
   double last_buy=0, last_sell=0;
   int buy_layer_track=-1, sell_layer_track=-1;
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      if(!g_pos.SelectByIndex(i)) continue;
      if(g_pos.Symbol()!=_Symbol) continue;
      if((ulong)g_pos.Magic()!=InpMagicNumber) continue;
      string kind; int layer; ParseHGSTag(g_pos.Comment(),kind,layer);
      if(kind!="I" && kind!="G") continue;
      int eff_layer = (kind=="G") ? layer : 0;
      if(g_pos.PositionType()==POSITION_TYPE_BUY)
      {
         if(kind=="G") buy_layers=MathMax(buy_layers,layer);
         if(eff_layer>buy_layer_track){ buy_layer_track=eff_layer; last_buy=g_pos.PriceOpen(); }
      }
      else
      {
         if(kind=="G") sell_layers=MathMax(sell_layers,layer);
         if(eff_layer>sell_layer_track){ sell_layer_track=eff_layer; last_sell=g_pos.PriceOpen(); }
      }
   }
   g_sym.RefreshRates();
   bool allow_buy_grid = (InpGridDirMode != GRID_DIR_SELL_ONLY);
   bool allow_sell_grid = (InpGridDirMode != GRID_DIR_BUY_ONLY);
   if(!InpExperimentalFlipEntry && lock_side == 1) allow_sell_grid = false;
   if(!InpExperimentalFlipEntry && lock_side == -1) allow_buy_grid = false;
   if(allow_buy_grid && buy_layers<InpMaxGridOrders && last_buy>0)
   {
      double dist=GetGridStepPrice(buy_layers+1);
      if(g_sym.Bid()<=last_buy-dist) OpenMarket(true,"G"+IntegerToString(buy_layers+1),LotForLayer(buy_layers+2));
   }
   if(allow_sell_grid && sell_layers<InpMaxGridOrders && last_sell>0)
   {
      double dist=GetGridStepPrice(sell_layers+1);
      if(g_sym.Ask()>=last_sell+dist) OpenMarket(false,"G"+IntegerToString(sell_layers+1),LotForLayer(sell_layers+2));
   }
}

bool MarketFiltersOK()
{
   return VolatilityOK(true) && DailyLossOK() && MarginOK(true, LotForLayer(1))
          && StructureBiasOK(true, true) && AdxCounterTrendOK(true, true);
}

void LogEntryDiagnostics()
{
   if(!InpLogEntryDiagnostics) return;
   datetime m5 = iTime(_Symbol, PERIOD_M5, 0);
   if(m5 == 0 || m5 == g_last_entry_diag_m5) return;
   g_last_entry_diag_m5 = m5;
   int idx = GetOrBuildSMCBaseCache(_Symbol, InpZoneTimeframe, 0);
   int zc = 0, pv = 0;
   bool smc_valid = false;
   if(idx >= 0)
   {
      smc_valid = g_smc_cache[idx].valid;
      zc = g_smc_cache[idx].zone_cnt;
      for(int z = 0; z < zc; z++)
         if(g_smc_cache[idx].zones[z].prd_valid && !g_smc_cache[idx].zones[z].is_mitigated) pv++;
   }
   g_sym.RefreshRates();
   double mid = (g_sym.Ask() + g_sym.Bid()) * 0.5;
   long spr = CurrentSpreadPoints();
   PrintFormat("[HICTSMC DIAG] spread=%I64d/%d spr_ok=%s sess=%s brk_sess=%s filt=%s smc_valid=%s zones=%d prd_live=%d inZ_buy=%s inZ_sell=%s PA_buy=%s PA_sell=%s",
               spr, InpMaxSpreadPoints,
               SpreadOK() ? "Y" : "N", SessionOK() ? "Y" : "N", BrokerSymbolSessionOK() ? "Y" : "N", MarketFiltersOK() ? "Y" : "N",
               smc_valid ? "Y" : "N", zc, pv,
               PriceInZone(mid, true) ? "Y" : "N", PriceInZone(mid, false) ? "Y" : "N",
               PriceActionConfirm(true) ? "Y" : "N", PriceActionConfirm(false) ? "Y" : "N");
}

void TryInitialEntries()
{
   LogEntryDiagnostics();
   if(CountEAPositions()>0) return;
   if(!ExecutionPreflight(true, LotForLayer(1), true) && !ExecutionPreflight(false, LotForLayer(1), true)) return;
   g_sym.RefreshRates(); double mid=(g_sym.Ask()+g_sym.Bid())*0.5;
   if(InpGridDirMode!=GRID_DIR_SELL_ONLY && PriceInZone(mid,true) && PriceActionConfirm(true)) OpenMarket(true,"I0",LotForLayer(1), true);
   else if(InpGridDirMode!=GRID_DIR_BUY_ONLY && PriceInZone(mid,false) && PriceActionConfirm(false)) OpenMarket(false,"I0",LotForLayer(1), true);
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
   {
      Print("[HICTSMC] INIT_FAILED: akun harus HEDGING.");
      return INIT_FAILED;
   }
   g_resolved_asset = ResolveAssetProfile();
   g_h_atr_m5 = iATR(_Symbol, PERIOD_M5, InpATRPeriod);
   g_h_adx_m5 = iADX(_Symbol, PERIOD_M5, 14);
   if(g_h_atr_m5 == INVALID_HANDLE || g_h_adx_m5 == INVALID_HANDLE)
      Print("[HICTSMC WARNING] handle indikator M5 gagal");
   bool loaded = LoadStats();
   if(!loaded) { ResetStatsFresh(); SaveStats(); }
   else ReplayMissedDeals();
   g_stats_filename = GetStatsFileName();
   g_stats_fullpath = GetStatsFullPath();
   if(!g_is_tester) Print("[HICTSMC] File persistensi: ", g_stats_fullpath);
   ReconstructCycleOnInit();
   ReconstructTrailingOnInit();
   int warm = GetOrBuildSMCBaseCache(_Symbol, InpZoneTimeframe, 0);
   int zc = 0, pv = 0;
   if(warm >= 0)
   {
      zc = g_smc_cache[warm].zone_cnt;
      for(int z = 0; z < zc; z++)
         if(g_smc_cache[warm].zones[z].prd_valid && !g_smc_cache[warm].zones[z].is_mitigated) pv++;
   }
   PrintFormat("[HICTSMC] OnInit %s tester=%d experimental_flip=%d spread=%I64d maxSpread=%d SMC_valid=%s zones=%d prd_live=%d (zona=%s)",
               _Symbol, (int)g_is_tester, (int)InpExperimentalFlipEntry, CurrentSpreadPoints(), InpMaxSpreadPoints,
               (warm >= 0 && g_smc_cache[warm].valid) ? "Y" : "N", zc, pv, EnumToString(InpZoneTimeframe));
   CreateDashboardUI(); UpdateDashboardUI();
   EventSetTimer(1);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer(); SaveStats(); DestroyDashboardUI(); DestroyZoneDraw();
   if(g_h_atr_m5 != INVALID_HANDLE) IndicatorRelease(g_h_atr_m5);
   if(g_h_adx_m5 != INVALID_HANDLE) IndicatorRelease(g_h_adx_m5);
   ArrayResize(g_smc_cache, 0);
}

void OnTimer() { UpdateEquityBalancePeaks(); UpdateDashboardUI(); if(g_stats_dirty) SaveStats(); }

void OnTradeTransaction(const MqlTradeTransaction &trans,const MqlTradeRequest &req,const MqlTradeResult &res)
{
   if(trans.type==TRADE_TRANSACTION_DEAL_ADD) ProcessDealStats(trans.deal);
}

void OnTick()
{
   if(!g_sym.RefreshRates()) return;
   RiskEquityGuard();
   if(CountEAPositions()>0) { ManageBasketExit(); ManageHedgePositions(); TryAddGridLayers(); TryOpenHedge(); }
   else TryInitialEntries();
   datetime m5=iTime(_Symbol,PERIOD_M5,0);
   if(m5!=g_last_m5_bar){ g_last_m5_bar=m5; GetOrBuildSMCBaseCache(_Symbol,InpZoneTimeframe,0); DrawActiveZones(); }
   UpdateEquityBalancePeaks();
}
