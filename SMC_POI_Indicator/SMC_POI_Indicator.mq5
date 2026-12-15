//+------------------------------------------------------------------+
//|                                            SMC_POI_Indicator.mq5 |
//|   SMC + POI Pro Visualizer (External ExpV2 Parity + Internal)    |
//+------------------------------------------------------------------+
#property copyright "StopReverse SMC+POI Series"
#property version   "2.00"
#property description "Visualisasi Pro Dual-Layer SMC & 8 Zona POI (External Parity StopReverse_ExpV2 + Internal Sub-Structure & Live-Leg POI), HUD Card, serta Auto Pro Chart Theme (TradingView Dark Slate / Obsidian / Light)."
#property indicator_chart_window
#property indicator_buffers 5
#property indicator_plots   5

//--- Data Window & iCustom Buffers (External ExpV2 Parity, DRAW_NONE)
#property indicator_type1   DRAW_NONE
#property indicator_label1  "SMC Ext Trend (1=Bull,-1=Bear)"
#property indicator_type2   DRAW_NONE
#property indicator_label2  "Ext Event (1=BOS+,2=CHoCH+,-1=BOS-,-2=CHoCH-)"
#property indicator_type3   DRAW_NONE
#property indicator_label3  "Ext Active IDM Level"
#property indicator_type4   DRAW_NONE
#property indicator_label4  "Ext BOS Target"
#property indicator_type5   DRAW_NONE
#property indicator_label5  "Ext CHoCH Target"

//--- Enum untuk posisi HUD & Tema Chart Profesional
enum ENUM_HUD_CORNER
{
   HUD_TOP_RIGHT    = CORNER_RIGHT_UPPER, // Kanan Atas
   HUD_TOP_LEFT     = CORNER_LEFT_UPPER,  // Kiri Atas
   HUD_BOTTOM_RIGHT = CORNER_RIGHT_LOWER, // Kanan Bawah
   HUD_BOTTOM_LEFT  = CORNER_LEFT_LOWER   // Kiri Bawah
};

enum ENUM_PRO_CHART_THEME
{
   THEME_TV_DARK   = 0, // TradingView Dark Slate (#131722, Emerald/Coral)
   THEME_OBSIDIAN  = 1, // Obsidian Pro Dark (#0B0E14, Mint/Rose)
   THEME_LIGHT_PRO = 2, // Clean Light Pro (#F8FAFC, Teal/Crimson)
   THEME_NONE      = 3  // Jangan Ubah Tema Chart
};

//--- INPUTS
input group "=== 1. PRO CHART THEME & LAYOUT ==="
input ENUM_PRO_CHART_THEME InpChartTheme        = THEME_TV_DARK; // Tema Chart Profesional Otomatis
input bool                 InpHideGrid          = true;          // Sembunyikan Grid Chart
input bool                 InpHideVolume        = true;          // Sembunyikan Histogram Volume Bawah
input double               InpChartShiftPct     = 18.0;          // Ruang Kanan Chart Shift (10% - 35%)
input bool                 InpRestoreChartOnRemove = true;       // Kembalikan Tema Asli Saat Indikator Dilepas

input group "=== 2. EXTERNAL SMC ENGINE (PARITY EXPV2) ==="
input int                  InpATRPeriod          = 14;           // ATR Period (Wilder ATR untuk IDM & POI)
input int                  InpSMCHistoryBars     = 1500;         // Max Lookback Struktur Eksternal (Bar)
input double               InpSMCIdmAtrMult      = 1.00;         // Min Jarak IDM (x ATR, 0.0 = Off)
input bool                 InpSMCIdmRequirePivot = true;         // Wajib Candle IDM Menonjol Kiri & Kanan (Default ON)
input bool                 InpSMCIdmNoInsideBar  = true;         // Larang Inside Bar Sebagai Candle IDM (Default ON)
input double               InpSMCFibPct          = 55.0;         // Persentase Retrace Fibonacci (% Disc/Prem, Default 55%)

input group "=== 3. INTERNAL SUB-STRUCTURE (IDM-COUPLED PARITY EXPV2) ==="
input bool                 InpShowInternalSMC    = true;         // Aktifkan Struktur Internal (Ext IDM -> iIDM -> iBOS/iCHoCH/iPOI)
input int                  InpMaxInternalPOIs    = 14;           // Maks Kotak POI Internal Aktif di Layar

input group "=== 4. VISUALISASI TITIK & STRUKTUR ==="
input bool                 InpShowSwings         = true;         // Tampilkan Titik Swing (HH/HL/LH/LL & i-Swings)
input bool                 InpShowBOS            = true;         // Tampilkan Garis & Label BOS / iBOS
input bool                 InpShowCHoCH          = true;         // Tampilkan Garis & Label CHoCH / iCHoCH
input bool                 InpShowIDM            = true;         // Tampilkan Garis IDM & Titik IDM Sweep
input bool                 InpShowWickSweeps     = true;         // Tampilkan Titik Wick Sweep (Target Shift)
input bool                 InpShowActiveTargets  = true;         // Tampilkan Proyeksi Garis BOS & CHoCH Aktif
input bool                 InpShowEquilibrium    = true;         // Tampilkan Garis Equilibrium Fibo (Disc/Prem)
input bool                 InpShowOTE618         = true;         // Tampilkan Garis 61.8% Golden Zone (OTE)
input int                  InpMaxHistoryStruct   = 60;           // Maks Riwayat Garis BOS/CHoCH/IDM

input group "=== 5. VISUALISASI 8 ZONA POI ==="
input bool                 InpShowOB             = true;         // Tampilkan Zona Order Block (OB)
input bool                 InpShowFVG            = true;         // Tampilkan Zona Fair Value Gap (FVG)
input bool                 InpShowSD             = true;         // Tampilkan Zona S&D (RBR / DBD / DBR / RBD)
input bool                 InpShowBB             = true;         // Tampilkan Zona Breaker Block (BB)
input bool                 InpShowIFVG           = true;         // Tampilkan Zona Inversion FVG (IFVG)
input bool                 InpShowMitigatedPOI   = true;         // Tampilkan Zona Tembus / Termitigasi (Redup)
input int                  InpMaxMitigatedShow   = 15;           // Maks Zona Tembus yang Ditampilkan
input int                  InpMaxActivePOIs      = 32;           // Maks Zona POI Eksternal Aktif
input bool                 InpFillPOIBoxes       = true;         // Isi Warna Kotak POI (Di Belakang Candle)
input int                  InpRightProjectBars   = 12;           // Proyeksi Kanan Kotak & Target Aktif (Bar)

input group "=== 6. PALET WARNA PRO & HUD CARD ==="
input color                InpClrBullStruct      = C'56,189,248';  // Bullish Struktur (Sky Blue)
input color                InpClrBearStruct      = C'251,113,133'; // Bearish Struktur (Soft Rose)
input color                InpClrBullCHoCH       = C'45,212,191';  // CHoCH Bullish (Teal Bright)
input color                InpClrBearCHoCH       = C'244,114,182'; // CHoCH Bearish (Pink Accent)
input color                InpClrIDM             = C'251,191,36';  // IDM & IDM Sweep (Amber Gold)
input color                InpClrEQ50            = C'148,163,184'; // Garis Fibonacci EQ (Slate)
input color                InpClrOTE618          = C'217,119,6';   // Garis 61.8% OTE (Warm Gold)
input color                InpClrBullOB          = C'20,59,77';    // Isi Bull OB (Deep Cyan)
input color                InpClrBearOB          = C'74,29,40';    // Isi Bear OB (Deep Wine)
input color                InpClrBullFVG         = C'19,62,56';    // Isi Bull FVG (Deep Emerald)
input color                InpClrBearFVG         = C'75,50,25';    // Isi Bear FVG (Deep Amber)
input color                InpClrBullSD          = C'25,68,48';    // Isi Bull S&D (Forest Mint)
input color                InpClrBearSD          = C'79,42,29';    // Isi Bear S&D (Terracotta)
input color                InpClrBullBB          = C'46,34,82';    // Isi Bull BB / IFVG (Deep Indigo)
input color                InpClrBearBB          = C'74,29,71';    // Isi Bear BB / IFVG (Deep Plum)
input bool                 InpShowHUD            = true;           // Tampilkan HUD Card Status SMC+POI
input ENUM_HUD_CORNER      InpHUDCorner          = HUD_TOP_RIGHT;  // Posisi Pojok HUD Card
input int                  InpFontSize           = 8;              // Ukuran Font Label Chart

//--- Struct Data Visual, State & Theme Backup
struct SChartThemeBackup
{
   bool   saved;
   long   clr_bg;
   long   clr_fg;
   long   clr_grid;
   long   clr_bull;
   long   clr_bear;
   long   clr_up;
   long   clr_down;
   long   clr_line;
   long   clr_vol;
   long   clr_bid;
   long   clr_ask;
   long   show_grid;
   long   show_sep;
   long   show_vol;
   long   chart_mode;
   long   chart_shift;
   long   chart_fg;
   double shift_size;
};

struct SSMCPoiZone
{
   double   top;
   double   bottom;
   bool     is_bull;
   bool     is_mitigated;
   datetime bar_time;
   datetime end_time;      // Waktu tembus / dibatalkan CHoCH
   int      poi_kind;      // 1=OB, 2=FVG, 3=RBR, 4=DBD, 5=DBR, 6=RBD, 7=BB, 8=IFVG
   int      broken_reason; // 0=Fresh, 1=Body-Close Mitigated, 2=CHoCH Cleared
};

struct SSMCSwingMark
{
   datetime time;
   double   price;
   bool     is_high;
   string   label;         // "HH", "HL", "LH", "LL" / "iHH", "iHL", "iLH", "iLL"
};

struct SSMCStructLine
{
   datetime t1;
   datetime t2;
   double   price;
   bool     is_bull;
   int      kind;          // 1=BOS, 2=CHoCH, 3=IDM_SWEEP, 4=WICK_SWEEP
   string   label;
};

//--- Buffers (External ExpV2 Parity)
double ExtTrendBuf[];
double ExtEventBuf[];
double ExtIdmBuf[];
double ExtBosBuf[];
double ExtChochBuf[];

//--- State Global Indikator
SChartThemeBackup g_theme_backup;
string            g_prefix          = "";
datetime          g_last_bar_time   = 0;

// External State (ExpV2)
int               g_last_trend      = 0;
double            g_last_bos        = 0.0;
double            g_last_choch      = 0.0;
datetime          g_last_bos_time   = 0;
datetime          g_last_choch_time = 0;
double            g_last_leg_hi     = 0.0;
double            g_last_leg_lo     = 0.0;
datetime          g_last_ext_time   = 0;
datetime          g_last_orig_time  = 0;
bool              g_last_idm_valid  = false;
bool              g_last_idm_taken  = false;
double            g_last_idm_level  = 0.0;
datetime          g_last_idm_src_t  = 0;
double            g_last_atr        = 0.0;
int               g_last_active_cnt = 0;
SSMCPoiZone       g_active_zones[64];

// Internal State (IDM-Coupled Parity StopReverse_ExpV2)
int               g_int_trend       = 0;
bool              g_int_active      = false;
bool              g_int_aligned     = false;
double            g_int_bos         = 0.0;
double            g_int_choch       = 0.0;
datetime          g_int_bos_time    = 0;
datetime          g_int_choch_time  = 0;
bool              g_int_idm_valid   = false;
bool              g_int_idm_taken   = false;
double            g_int_idm_level   = 0.0;
datetime          g_int_idm_src_t   = 0;
int               g_int_active_cnt  = 0;
SSMCPoiZone       g_int_zones[64];

//+------------------------------------------------------------------+
//| Professional Chart Theme Manager (Backup / Apply / Restore)      |
//+------------------------------------------------------------------+
void BackupChartTheme()
{
   if(g_theme_backup.saved) return;
   g_theme_backup.clr_bg      = ChartGetInteger(0, CHART_COLOR_BACKGROUND);
   g_theme_backup.clr_fg      = ChartGetInteger(0, CHART_COLOR_FOREGROUND);
   g_theme_backup.clr_grid    = ChartGetInteger(0, CHART_COLOR_GRID);
   g_theme_backup.clr_bull    = ChartGetInteger(0, CHART_COLOR_CANDLE_BULL);
   g_theme_backup.clr_bear    = ChartGetInteger(0, CHART_COLOR_CANDLE_BEAR);
   g_theme_backup.clr_up      = ChartGetInteger(0, CHART_COLOR_CHART_UP);
   g_theme_backup.clr_down    = ChartGetInteger(0, CHART_COLOR_CHART_DOWN);
   g_theme_backup.clr_line    = ChartGetInteger(0, CHART_COLOR_CHART_LINE);
   g_theme_backup.clr_vol     = ChartGetInteger(0, CHART_COLOR_VOLUME);
   g_theme_backup.clr_bid     = ChartGetInteger(0, CHART_COLOR_BID);
   g_theme_backup.clr_ask     = ChartGetInteger(0, CHART_COLOR_ASK);
   g_theme_backup.show_grid   = ChartGetInteger(0, CHART_SHOW_GRID);
   g_theme_backup.show_sep    = ChartGetInteger(0, CHART_SHOW_PERIOD_SEP);
   g_theme_backup.show_vol    = ChartGetInteger(0, CHART_SHOW_VOLUMES);
   g_theme_backup.chart_mode  = ChartGetInteger(0, CHART_MODE);
   g_theme_backup.chart_shift = ChartGetInteger(0, CHART_SHIFT);
   g_theme_backup.chart_fg    = ChartGetInteger(0, CHART_FOREGROUND);
   g_theme_backup.shift_size  = ChartGetDouble(0, CHART_SHIFT_SIZE);
   g_theme_backup.saved       = true;
}

void ApplyChartTheme()
{
   if(InpChartTheme == THEME_NONE) return;
   BackupChartTheme();

   color bg, fg, grid, bull, bear, vol, bid, ask;
   if(InpChartTheme == THEME_OBSIDIAN)
   {
      bg   = C'11,14,20';    // #0B0E14
      fg   = C'148,163,184'; // #94A3B8
      grid = C'24,30,43';
      bull = C'16,185,129';  // #10B981
      bear = C'244,63,94';   // #F43F5E
      vol  = C'38,45,61';
      bid  = C'100,116,139';
      ask  = C'244,63,94';
   }
   else if(InpChartTheme == THEME_LIGHT_PRO)
   {
      bg   = C'248,250,252'; // #F8FAFC
      fg   = C'51,65,85';    // #334155
      grid = C'226,232,240';
      bull = C'13,148,136';  // #0D9488
      bear = C'225,29,72';   // #E11D48
      vol  = C'203,213,225';
      bid  = C'100,116,139';
      ask  = C'225,29,72';
   }
   else // THEME_TV_DARK (Default)
   {
      bg   = C'19,23,34';    // #131722 TradingView Dark Slate
      fg   = C'156,163,175'; // #9CA3AF
      grid = C'30,36,52';
      bull = C'38,166,154';  // #26A69A Emerald Teal
      bear = C'239,83,80';   // #EF5350 Coral Red
      vol  = C'42,48,66';
      bid  = C'107,114,128';
      ask  = C'239,83,80';
   }

   ChartSetInteger(0, CHART_COLOR_BACKGROUND, bg);
   ChartSetInteger(0, CHART_COLOR_FOREGROUND, fg);
   ChartSetInteger(0, CHART_COLOR_GRID, grid);
   ChartSetInteger(0, CHART_COLOR_CANDLE_BULL, bull);
   ChartSetInteger(0, CHART_COLOR_CHART_UP, bull);
   ChartSetInteger(0, CHART_COLOR_CANDLE_BEAR, bear);
   ChartSetInteger(0, CHART_COLOR_CHART_DOWN, bear);
   ChartSetInteger(0, CHART_COLOR_CHART_LINE, bull);
   ChartSetInteger(0, CHART_COLOR_VOLUME, vol);
   ChartSetInteger(0, CHART_COLOR_BID, bid);
   ChartSetInteger(0, CHART_COLOR_ASK, ask);

   ChartSetInteger(0, CHART_MODE, CHART_CANDLES);
   ChartSetInteger(0, CHART_FOREGROUND, false);
   ChartSetInteger(0, CHART_SHOW_GRID, !InpHideGrid);
   ChartSetInteger(0, CHART_SHOW_PERIOD_SEP, false);
   if(InpHideVolume)
      ChartSetInteger(0, CHART_SHOW_VOLUMES, CHART_VOLUME_HIDE);

   double shift_pct = MathMin(35.0, MathMax(10.0, InpChartShiftPct));
   ChartSetInteger(0, CHART_SHIFT, true);
   ChartSetDouble(0, CHART_SHIFT_SIZE, shift_pct);
}

void RestoreChartTheme()
{
   if(!g_theme_backup.saved) return;
   ChartSetInteger(0, CHART_COLOR_BACKGROUND, g_theme_backup.clr_bg);
   ChartSetInteger(0, CHART_COLOR_FOREGROUND, g_theme_backup.clr_fg);
   ChartSetInteger(0, CHART_COLOR_GRID, g_theme_backup.clr_grid);
   ChartSetInteger(0, CHART_COLOR_CANDLE_BULL, g_theme_backup.clr_bull);
   ChartSetInteger(0, CHART_COLOR_CANDLE_BEAR, g_theme_backup.clr_bear);
   ChartSetInteger(0, CHART_COLOR_CHART_UP, g_theme_backup.clr_up);
   ChartSetInteger(0, CHART_COLOR_CHART_DOWN, g_theme_backup.clr_down);
   ChartSetInteger(0, CHART_COLOR_CHART_LINE, g_theme_backup.clr_line);
   ChartSetInteger(0, CHART_COLOR_VOLUME, g_theme_backup.clr_vol);
   ChartSetInteger(0, CHART_COLOR_BID, g_theme_backup.clr_bid);
   ChartSetInteger(0, CHART_COLOR_ASK, g_theme_backup.clr_ask);
   ChartSetInteger(0, CHART_SHOW_GRID, g_theme_backup.show_grid);
   ChartSetInteger(0, CHART_SHOW_PERIOD_SEP, g_theme_backup.show_sep);
   ChartSetInteger(0, CHART_SHOW_VOLUMES, g_theme_backup.show_vol);
   ChartSetInteger(0, CHART_MODE, g_theme_backup.chart_mode);
   ChartSetInteger(0, CHART_SHIFT, g_theme_backup.chart_shift);
   ChartSetInteger(0, CHART_FOREGROUND, g_theme_backup.chart_fg);
   ChartSetDouble(0, CHART_SHIFT_SIZE, g_theme_backup.shift_size);
}

//+------------------------------------------------------------------+
//| Helper Nama & Warna                                              |
//+------------------------------------------------------------------+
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

bool IsPoiKindEnabled(const int kind)
{
   if(kind == 1) return InpShowOB;
   if(kind == 2) return InpShowFVG;
   if(kind >= 3 && kind <= 6) return InpShowSD;
   if(kind == 7) return InpShowBB;
   if(kind == 8) return InpShowIFVG;
   return true;
}

color GetPoiColor(const int kind, const bool is_bull)
{
   if(InpChartTheme == THEME_LIGHT_PRO)
   {
      if(kind == 1) return is_bull ? C'207,236,252' : C'253,216,222';
      if(kind == 2) return is_bull ? C'204,244,234' : C'254,233,200';
      if(kind >= 3 && kind <= 6) return is_bull ? C'212,245,222' : C'254,221,206';
      return is_bull ? C'226,217,252' : C'249,215,244';
   }
   if(kind == 1) return is_bull ? InpClrBullOB  : InpClrBearOB;
   if(kind == 2) return is_bull ? InpClrBullFVG : InpClrBearFVG;
   if(kind >= 3 && kind <= 6) return is_bull ? InpClrBullSD : InpClrBearSD;
   return is_bull ? InpClrBullBB : InpClrBearBB;
}

color GetPoiAccentTextColor(const int kind, const bool is_bull)
{
   if(InpChartTheme == THEME_LIGHT_PRO)
   {
      if(kind == 1) return is_bull ? C'3,105,161'   : C'190,18,60';
      if(kind == 2) return is_bull ? C'4,120,87'    : C'180,83,9';
      if(kind >= 3 && kind <= 6) return is_bull ? C'21,128,61' : C'194,65,12';
      return is_bull ? C'109,40,217' : C'162,28,175';
   }
   if(kind == 1) return is_bull ? C'56,189,248'  : C'251,113,133';
   if(kind == 2) return is_bull ? C'52,211,153'  : C'251,191,36';
   if(kind >= 3 && kind <= 6) return is_bull ? C'74,222,128' : C'251,146,60';
   return is_bull ? C'167,139,250' : C'244,114,182';
}

color ScaleColor(const color clr, const double factor)
{
   int r = (int)MathMin(255, MathMax(0, MathRound(((clr) & 0xFF) * factor)));
   int g = (int)MathMin(255, MathMax(0, MathRound((((clr) >> 8) & 0xFF) * factor)));
   int b = (int)MathMin(255, MathMax(0, MathRound((((clr) >> 16) & 0xFF) * factor)));
   return (color)((b << 16) | (g << 8) | r);
}

//+------------------------------------------------------------------+
//| Helper IDM & Inside Bar (Identik dengan StopReverse_ExpV2.mq5)   |
//+------------------------------------------------------------------+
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

bool FindNearestValidIDMBackwards(const MqlRates &rates[], const int leg_start_idx, const int ext_idx,
                                  const int trend_dir, const double leg_ext_price, const double min_dist,
                                  const bool req_pivot, const bool no_inside,
                                  double &out_idm_level, datetime &out_idm_time)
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
      out_idm_time  = rates[p].time;
      return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| Manajemen Zona POI & Riwayat Zona Tembus                         |
//+------------------------------------------------------------------+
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
   zones[zone_cnt].top           = top;
   zones[zone_cnt].bottom        = bottom;
   zones[zone_cnt].is_bull       = is_bull;
   zones[zone_cnt].is_mitigated  = false;
   zones[zone_cnt].bar_time      = t;
   zones[zone_cnt].end_time      = 0;
   zones[zone_cnt].poi_kind      = poi_kind;
   zones[zone_cnt].broken_reason = 0;
   zone_cnt++;
}

void RecordBrokenPoi(const SSMCPoiZone &z, const datetime break_time, const int reason,
                     SSMCPoiZone &broken_list[], int &broken_cnt, const int cap_broken)
{
   if(cap_broken <= 0) return;
   if(broken_cnt >= cap_broken)
   {
      for(int k = 0; k < cap_broken - 1; k++) broken_list[k] = broken_list[k + 1];
      broken_cnt = cap_broken - 1;
   }
   broken_list[broken_cnt]               = z;
   broken_list[broken_cnt].is_mitigated  = true;
   broken_list[broken_cnt].end_time      = break_time;
   broken_list[broken_cnt].broken_reason = reason;
   broken_cnt++;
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

   // 1. Order Block (OB, kind=1)
   for(int i = s; i <= e - 1; i++)
   {
      double next_body = MathAbs(rates[i + 1].close - rates[i + 1].open);
      if(is_bull && rates[i].close < rates[i].open && rates[i + 1].close > rates[i + 1].open && next_body >= 0.6 * atr_val)
         AddSMCPoiZone(zones, zone_cnt, rates[i].high, rates[i].low, true, rates[i].time, 1);
      if(!is_bull && rates[i].close > rates[i].open && rates[i + 1].close < rates[i + 1].open && next_body >= 0.6 * atr_val)
         AddSMCPoiZone(zones, zone_cnt, rates[i].high, rates[i].low, false, rates[i].time, 1);
   }

   // 2. Fair Value Gap (FVG, kind=2)
   for(int i = s + 2; i <= e; i++)
   {
      if(is_bull && rates[i].low > rates[i - 2].high)
         AddSMCPoiZone(zones, zone_cnt, rates[i].low, rates[i - 2].high, true, rates[i - 1].time, 2);
      if(!is_bull && rates[i].high < rates[i - 2].low)
         AddSMCPoiZone(zones, zone_cnt, rates[i - 2].low, rates[i].high, false, rates[i - 1].time, 2);
   }

   // 3. RBR (kind=3) & DBD (kind=4)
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

   // 4. DBR (kind=5) & RBD (kind=6)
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

   // 5. Breaker Block (BB, kind=7)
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

   // 6. Inversion Fair Value Gap (IFVG, kind=8)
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

void PushSwingMark(SSMCSwingMark &swings[], int &swing_cnt, const datetime t, const double price,
                   const bool is_high, const string lbl)
{
   if(t <= 0) return;
   for(int k = swing_cnt - 1; k >= MathMax(0, swing_cnt - 4); k--)
      if(swings[k].time == t && swings[k].is_high == is_high) return;

   int cap = ArraySize(swings);
   if(swing_cnt >= cap)
   {
      for(int k = 0; k < cap - 1; k++) swings[k] = swings[k + 1];
      swing_cnt = cap - 1;
   }
   swings[swing_cnt].time    = t;
   swings[swing_cnt].price   = price;
   swings[swing_cnt].is_high = is_high;
   swings[swing_cnt].label   = lbl;
   swing_cnt++;
}

void PushStructLine(SSMCStructLine &lines[], int &line_cnt, const datetime t1, const datetime t2,
                    const double price, const bool is_bull, const int kind, const string lbl)
{
   if(t1 <= 0 || t2 <= 0) return;
   int cap = ArraySize(lines);
   if(line_cnt >= cap)
   {
      for(int k = 0; k < cap - 1; k++) lines[k] = lines[k + 1];
      line_cnt = cap - 1;
   }
   lines[line_cnt].t1      = t1;
   lines[line_cnt].t2      = t2;
   lines[line_cnt].price   = price;
   lines[line_cnt].is_bull = is_bull;
   lines[line_cnt].kind    = kind;
   lines[line_cnt].label   = lbl;
   line_cnt++;
}

struct SSMCIntVisualState
{
   bool        active;
   int         trend;
   double      bos_target;
   double      choch_target;
   datetime    bos_time;
   datetime    choch_time;
   double      leg_high;
   double      leg_low;
   datetime    ext_time;
   datetime    leg_start_time;
   bool        idm_valid;
   bool        idm_taken;
   double      idm_level;
   datetime    idm_confirm_time;
   datetime    idm_src_time;
   datetime    idm_sweep_time;
   double      sweep_extreme;
   bool        post_sweep_bounced;
   int         last_event_dir;
   SSMCPoiZone zones[64];
   int         zone_cnt;
};

void ResetIntVisualState(SSMCIntVisualState &ist)
{
   ist.active             = false;
   ist.trend              = 0;
   ist.bos_target         = 0.0;
   ist.choch_target       = 0.0;
   ist.bos_time           = 0;
   ist.choch_time         = 0;
   ist.leg_high           = 0.0;
   ist.leg_low            = 0.0;
   ist.ext_time           = 0;
   ist.leg_start_time     = 0;
   ist.idm_valid          = false;
   ist.idm_taken          = false;
   ist.idm_level          = 0.0;
   ist.idm_confirm_time   = 0;
   ist.idm_src_time       = 0;
   ist.idm_sweep_time     = 0;
   ist.sweep_extreme      = 0.0;
   ist.post_sweep_bounced = false;
   ist.last_event_dir     = 0;
   ist.zone_cnt           = 0;
}

bool StepIDMVisualPullbackUpdate(const MqlRates &rates[], const int i, const int leg_start_idx, int &ext_idx,
                                 const int trend_dir, const double min_idm_dist, const bool req_pivot, const bool no_inside,
                                 double &leg_high, double &leg_low, datetime &ext_time,
                                 double &bos_target, datetime &bos_time,
                                 bool &idm_valid, bool &idm_taken, double &idm_level,
                                 datetime &idm_confirm_time, datetime &idm_src_time,
                                 SSMCStructLine &slines[], int &sline_cnt, const string idm_label)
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
         datetime back_t = 0;
         if(FindNearestValidIDMBackwards(rates, leg_start_idx, ext_idx, trend_dir, ext_cand, min_idm_dist, req_pivot, no_inside, back_idm, back_t))
         {
            idm_valid        = true;
            idm_level        = back_idm;
            idm_confirm_time = rates[i].time;
            idm_src_time     = back_t;
            bos_target       = ext_cand;
            bos_time         = ext_time;
         }
         else
         {
            idm_valid        = false;
            idm_level        = 0.0;
            idm_confirm_time = 0;
            idm_src_time     = 0;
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
      bos_time   = ext_time;
      PushStructLine(slines, sline_cnt, (idm_src_time > 0 ? idm_src_time : idm_confirm_time), rates[i].time,
                     idm_level, is_bull, 3, idm_label);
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
            idm_src_time     = rates[p].time;
            bos_target       = cur_ext;
            bos_time         = ext_time;
         }
         break;
      }
   }

   if(!idm_valid)
   {
      double back_idm = 0.0;
      datetime back_t = 0;
      if(FindNearestValidIDMBackwards(rates, leg_start_idx, ext_idx, trend_dir, cur_ext, min_idm_dist, req_pivot, no_inside, back_idm, back_t))
      {
         idm_valid        = true;
         idm_level        = back_idm;
         idm_confirm_time = rates[ext_idx].time;
         idm_src_time     = back_t;
         bos_target       = cur_ext;
         bos_time         = ext_time;
         if(rates[i].time > idm_confirm_time && (is_bull ? (rates[i].low <= idm_level) : (rates[i].high >= idm_level)))
         {
            idm_taken = true;
            PushStructLine(slines, sline_cnt, (idm_src_time > 0 ? idm_src_time : idm_confirm_time), rates[i].time,
                           idm_level, is_bull, 3, idm_label);
            return true;
         }
      }
   }
   return false;
}

void InitIntVisualFromExternal(const MqlRates &rates[], const int ext_trend, const double ext_hi, const double ext_lo,
                               const datetime ext_t, const int ext_idx, const int i,
                               const double min_idm_dist, const bool req_pivot, const bool no_inside,
                               SSMCIntVisualState &ist, SSMCStructLine &int_lines[], int &int_line_cnt)
{
   ResetIntVisualState(ist);
   if(!InpShowInternalSMC || ext_trend == 0 || ext_idx < 0 || ext_idx > i) return;

   ist.active         = true;
   ist.trend          = -ext_trend; // Reversal dari External
   ist.leg_start_time = ext_t;
   ist.choch_time     = ext_t;

   if(ist.trend == 1)
   {
      ist.leg_low      = ext_lo;
      ist.choch_target = ext_lo;
      double hi = rates[ext_idx].high;
      int hi_idx = ext_idx;
      for(int k = ext_idx; k <= i; k++)
         if(rates[k].high > hi) { hi = rates[k].high; hi_idx = k; }
      ist.leg_high   = hi;
      ist.bos_target = hi;
      ist.ext_time   = rates[hi_idx].time;
      ist.bos_time   = rates[hi_idx].time;

      double back_iidm = 0.0;
      datetime back_t = 0;
      if(FindNearestValidIDMBackwards(rates, ext_idx, hi_idx, 1, ist.leg_high, min_idm_dist, req_pivot, no_inside, back_iidm, back_t))
      {
         ist.idm_valid        = true;
         ist.idm_level        = back_iidm;
         ist.idm_confirm_time = rates[hi_idx].time;
         ist.idm_src_time     = back_t;
         if(i > hi_idx && rates[i].low <= ist.idm_level)
         {
            ist.idm_taken      = true;
            ist.idm_sweep_time = rates[i].time;
            ist.sweep_extreme  = rates[i].low;
            PushStructLine(int_lines, int_line_cnt, (back_t > 0 ? back_t : ist.idm_confirm_time), rates[i].time,
                           ist.idm_level, true, 3, "iIDM x");
         }
      }
   }
   else
   {
      ist.leg_high     = ext_hi;
      ist.choch_target = ext_hi;
      double lo = rates[ext_idx].low;
      int lo_idx = ext_idx;
      for(int k = ext_idx; k <= i; k++)
         if(rates[k].low < lo) { lo = rates[k].low; lo_idx = k; }
      ist.leg_low    = lo;
      ist.bos_target = lo;
      ist.ext_time   = rates[lo_idx].time;
      ist.bos_time   = rates[lo_idx].time;

      double back_iidm = 0.0;
      datetime back_t = 0;
      if(FindNearestValidIDMBackwards(rates, ext_idx, lo_idx, -1, ist.leg_low, min_idm_dist, req_pivot, no_inside, back_iidm, back_t))
      {
         ist.idm_valid        = true;
         ist.idm_level        = back_iidm;
         ist.idm_confirm_time = rates[lo_idx].time;
         ist.idm_src_time     = back_t;
         if(i > lo_idx && rates[i].high >= ist.idm_level)
         {
            ist.idm_taken      = true;
            ist.idm_sweep_time = rates[i].time;
            ist.sweep_extreme  = rates[i].high;
            PushStructLine(int_lines, int_line_cnt, (back_t > 0 ? back_t : ist.idm_confirm_time), rates[i].time,
                           ist.idm_level, false, 3, "iIDM x");
         }
      }
   }
}

void StepIntVisualBar(const MqlRates &rates[], const int i, const double atr_val, const double min_idm_dist,
                      const bool req_pivot, const bool no_inside, SSMCIntVisualState &ist,
                      SSMCPoiZone &int_broken[], int &int_broken_cnt, const int cap_broken,
                      SSMCSwingMark &int_swings[], int &int_swing_cnt,
                      SSMCStructLine &int_lines[], int &int_line_cnt)
{
   if(!InpShowInternalSMC || !ist.active || ist.trend == 0) return;

   double h = rates[i].high, l = rates[i].low, c = rates[i].close;
   int int_ext_idx   = MathMax(0, i - 1);
   int int_start_idx = 0;
   bool found_start  = false;
   for(int b = i; b >= 0; b--)
   {
      if(rates[b].time == ist.ext_time)       int_ext_idx = b;
      if(rates[b].time == ist.leg_start_time) { int_start_idx = b; found_start = true; break; }
   }
   if(!found_start) int_start_idx = MathMax(0, int_ext_idx - 2);

   bool iidm_just_taken = StepIDMVisualPullbackUpdate(rates, i, int_start_idx, int_ext_idx, ist.trend,
                                                      min_idm_dist, req_pivot, no_inside,
                                                      ist.leg_high, ist.leg_low, ist.ext_time,
                                                      ist.bos_target, ist.bos_time,
                                                      ist.idm_valid, ist.idm_taken, ist.idm_level,
                                                      ist.idm_confirm_time, ist.idm_src_time,
                                                      int_lines, int_line_cnt, "iIDM x");
   if(iidm_just_taken)
   {
      ist.idm_sweep_time     = rates[i].time;
      ist.sweep_extreme      = (ist.trend == 1) ? l : h;
      ist.post_sweep_bounced = false;
   }
   else if(ist.idm_taken)
   {
      if(ist.trend == 1)
      {
         if(!ist.post_sweep_bounced)
         {
            if(l < ist.sweep_extreme || ist.sweep_extreme <= 0.0) ist.sweep_extreme = l;
            if(rates[i].time > ist.idm_sweep_time && c > rates[i].open && h > rates[i - 1].high)
            {
               ist.post_sweep_bounced = true;
               if(ist.sweep_extreme > ist.choch_target)
               {
                  ist.choch_target = ist.sweep_extreme;
                  ist.choch_time   = ist.idm_sweep_time;
               }
            }
         }
      }
      else
      {
         if(!ist.post_sweep_bounced)
         {
            if(h > ist.sweep_extreme) ist.sweep_extreme = h;
            if(rates[i].time > ist.idm_sweep_time && c < rates[i].open && l < rates[i - 1].low)
            {
               ist.post_sweep_bounced = true;
               if(ist.choch_target <= 0.0 || ist.sweep_extreme < ist.choch_target)
               {
                  ist.choch_target = ist.sweep_extreme;
                  ist.choch_time   = ist.idm_sweep_time;
               }
            }
         }
      }
   }

   if(ist.trend == 1)
   {
      if(c < ist.choch_target)
      {
         PushStructLine(int_lines, int_line_cnt, (ist.choch_time > 0 ? ist.choch_time : ist.leg_start_time), rates[i].time,
                        ist.choch_target, false, 2, "iCHoCH");
         PushSwingMark(int_swings, int_swing_cnt, ist.ext_time, ist.leg_high, true, "iHH");
         for(int z = 0; z < ist.zone_cnt; z++)
            if(!ist.zones[z].is_mitigated)
               RecordBrokenPoi(ist.zones[z], rates[i].time, 2, int_broken, int_broken_cnt, cap_broken);

         ist.zone_cnt = 0;
         MapSMCLegPOIs(rates, int_ext_idx, i, false, atr_val, ist.zones, ist.zone_cnt);
         ist.trend              = -1;
         ist.choch_target       = ist.leg_high;
         ist.choch_time         = ist.ext_time;
         ist.bos_target         = l;
         ist.bos_time           = rates[i].time;
         ist.leg_high           = ist.choch_target;
         ist.leg_low            = l;
         ist.leg_start_time     = ist.ext_time;
         ist.ext_time           = rates[i].time;
         ist.idm_valid          = false;
         ist.idm_taken          = false;
         ist.idm_level          = 0.0;
         ist.idm_confirm_time   = 0;
         ist.idm_src_time       = 0;
         ist.idm_sweep_time     = 0;
         ist.sweep_extreme      = 0.0;
         ist.post_sweep_bounced = false;
         ist.last_event_dir     = -1;
         return;
      }

      if(ist.idm_taken)
      {
         if(c > ist.bos_target)
         {
            double new_hl = rates[int_start_idx].low;
            int new_hl_idx = int_start_idx;
            for(int k = int_start_idx; k <= i; k++)
               if(rates[k].low < new_hl) { new_hl = rates[k].low; new_hl_idx = k; }

            PushStructLine(int_lines, int_line_cnt, (ist.bos_time > 0 ? ist.bos_time : ist.ext_time), rates[i].time,
                           ist.bos_target, true, 1, "iBOS");
            PushSwingMark(int_swings, int_swing_cnt, (ist.bos_time > 0 ? ist.bos_time : ist.ext_time), ist.bos_target, true, "iHH");
            PushSwingMark(int_swings, int_swing_cnt, rates[new_hl_idx].time, new_hl, false, "iHL");

            MapSMCLegPOIs(rates, new_hl_idx, i, true, atr_val, ist.zones, ist.zone_cnt);
            ist.choch_target       = new_hl;
            ist.choch_time         = rates[new_hl_idx].time;
            ist.leg_low            = new_hl;
            ist.leg_high           = h;
            ist.bos_target         = h;
            ist.bos_time           = rates[i].time;
            ist.leg_start_time     = rates[new_hl_idx].time;
            ist.ext_time           = rates[i].time;
            ist.idm_valid          = false;
            ist.idm_taken          = false;
            ist.idm_level          = 0.0;
            ist.idm_confirm_time   = 0;
            ist.idm_src_time       = 0;
            ist.idm_sweep_time     = 0;
            ist.sweep_extreme      = 0.0;
            ist.post_sweep_bounced = false;
            double back_idm = 0.0;
            datetime back_t = 0;
            if(FindNearestValidIDMBackwards(rates, new_hl_idx, i, 1, ist.leg_high, min_idm_dist, req_pivot, no_inside, back_idm, back_t))
            {
               ist.idm_valid        = true;
               ist.idm_level        = back_idm;
               ist.idm_confirm_time = rates[i].time;
               ist.idm_src_time     = back_t;
            }
            return;
         }
         else if(h > ist.bos_target)
         {
            ist.bos_target = h;
            ist.bos_time   = rates[i].time;
         }
      }
   }
   else
   {
      if(c > ist.choch_target)
      {
         PushStructLine(int_lines, int_line_cnt, (ist.choch_time > 0 ? ist.choch_time : ist.leg_start_time), rates[i].time,
                        ist.choch_target, true, 2, "iCHoCH");
         PushSwingMark(int_swings, int_swing_cnt, ist.ext_time, ist.leg_low, false, "iLL");
         for(int z = 0; z < ist.zone_cnt; z++)
            if(!ist.zones[z].is_mitigated)
               RecordBrokenPoi(ist.zones[z], rates[i].time, 2, int_broken, int_broken_cnt, cap_broken);

         ist.zone_cnt = 0;
         MapSMCLegPOIs(rates, int_ext_idx, i, true, atr_val, ist.zones, ist.zone_cnt);
         ist.trend              = 1;
         ist.choch_target       = ist.leg_low;
         ist.choch_time         = ist.ext_time;
         ist.bos_target         = h;
         ist.bos_time           = rates[i].time;
         ist.leg_low            = ist.choch_target;
         ist.leg_high           = h;
         ist.leg_start_time     = ist.ext_time;
         ist.ext_time           = rates[i].time;
         ist.idm_valid          = false;
         ist.idm_taken          = false;
         ist.idm_level          = 0.0;
         ist.idm_confirm_time   = 0;
         ist.idm_src_time       = 0;
         ist.idm_sweep_time     = 0;
         ist.sweep_extreme      = 0.0;
         ist.post_sweep_bounced = false;
         ist.last_event_dir     = 1;
         return;
      }

      if(ist.idm_taken)
      {
         if(c < ist.bos_target)
         {
            double new_lh = rates[int_start_idx].high;
            int new_lh_idx = int_start_idx;
            for(int k = int_start_idx; k <= i; k++)
               if(rates[k].high > new_lh) { new_lh = rates[k].high; new_lh_idx = k; }

            PushStructLine(int_lines, int_line_cnt, (ist.bos_time > 0 ? ist.bos_time : ist.ext_time), rates[i].time,
                           ist.bos_target, false, 1, "iBOS");
            PushSwingMark(int_swings, int_swing_cnt, (ist.bos_time > 0 ? ist.bos_time : ist.ext_time), ist.bos_target, false, "iLL");
            PushSwingMark(int_swings, int_swing_cnt, rates[new_lh_idx].time, new_lh, true, "iLH");

            MapSMCLegPOIs(rates, new_lh_idx, i, false, atr_val, ist.zones, ist.zone_cnt);
            ist.choch_target       = new_lh;
            ist.choch_time         = rates[new_lh_idx].time;
            ist.leg_high           = new_lh;
            ist.leg_low            = l;
            ist.bos_target         = l;
            ist.bos_time           = rates[i].time;
            ist.leg_start_time     = rates[new_lh_idx].time;
            ist.ext_time           = rates[i].time;
            ist.idm_valid          = false;
            ist.idm_taken          = false;
            ist.idm_level          = 0.0;
            ist.idm_confirm_time   = 0;
            ist.idm_src_time       = 0;
            ist.idm_sweep_time     = 0;
            ist.sweep_extreme      = 0.0;
            ist.post_sweep_bounced = false;
            double back_idm = 0.0;
            datetime back_t = 0;
            if(FindNearestValidIDMBackwards(rates, new_lh_idx, i, -1, ist.leg_low, min_idm_dist, req_pivot, no_inside, back_idm, back_t))
            {
               ist.idm_valid        = true;
               ist.idm_level        = back_idm;
               ist.idm_confirm_time = rates[i].time;
               ist.idm_src_time     = back_t;
            }
            return;
         }
         else if(l < ist.bos_target)
         {
            ist.bos_target = l;
            ist.bos_time   = rates[i].time;
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Layer 1 + Layer 2 Step (100% Parity StopReverse_ExpV2.mq5)       |
//+------------------------------------------------------------------+
void StepSMCStructureBarVisual(const MqlRates &rates[], const int i, const int atr_p, const double idm_mult,
                                const bool req_pivot, const bool no_inside,
                                int &trend, double &bos_target, double &choch_target,
                                datetime &bos_time, datetime &choch_time,
                                double &leg_high, double &leg_low, datetime &ext_time, datetime &leg_start_time,
                                double &atr_val, bool &idm_valid, bool &idm_taken, double &idm_level,
                                datetime &idm_confirm_time, datetime &idm_src_time,
                                SSMCPoiZone &zones[], int &zone_cnt,
                                SSMCPoiZone &broken_zones[], int &broken_cnt, const int cap_broken,
                                SSMCSwingMark &swings[], int &swing_cnt,
                                SSMCStructLine &slines[], int &sline_cnt,
                                int &out_bar_event,
                                SSMCIntVisualState &ist,
                                SSMCPoiZone &int_broken[], int &int_broken_cnt,
                                SSMCSwingMark &int_swings[], int &int_swing_cnt,
                                SSMCStructLine &int_lines[], int &int_line_cnt)
{
   out_bar_event = 0;
   double tr = MathMax(rates[i].high - rates[i].low,
               MathMax(MathAbs(rates[i].high - rates[i - 1].close), MathAbs(rates[i].low - rates[i - 1].close)));
   atr_val = ((atr_val * (atr_p - 1)) + tr) / (double)atr_p;

   double h = rates[i].high, l = rates[i].low, c = rates[i].close;
   double min_idm_dist = (idm_mult > 0.0) ? (atr_val * idm_mult) : 0.0;

   // Body-Close Invalidation per zona (External & Internal)
   for(int z = 0; z < zone_cnt; z++)
   {
      if(zones[z].is_mitigated) continue;
      if((zones[z].is_bull && c < zones[z].bottom) || (!zones[z].is_bull && c > zones[z].top))
      {
         zones[z].is_mitigated = true;
         RecordBrokenPoi(zones[z], rates[i].time, 1, broken_zones, broken_cnt, cap_broken);
      }
   }
   for(int z = 0; z < ist.zone_cnt; z++)
   {
      if(ist.zones[z].is_mitigated) continue;
      if((ist.zones[z].is_bull && c < ist.zones[z].bottom) || (!ist.zones[z].is_bull && c > ist.zones[z].top))
      {
         ist.zones[z].is_mitigated = true;
         RecordBrokenPoi(ist.zones[z], rates[i].time, 1, int_broken, int_broken_cnt, cap_broken);
      }
   }

   int ext_idx       = i - 1;
   int leg_start_idx = 0;
   bool found_leg_start = false;
   for(int b = i; b >= 0; b--)
   {
      if(rates[b].time == ext_time)       ext_idx = b;
      if(rates[b].time == leg_start_time) { leg_start_idx = b; found_leg_start = true; break; }
   }
   if(!found_leg_start) leg_start_idx = 0;

   bool ext_idm_just_taken = StepIDMVisualPullbackUpdate(rates, i, leg_start_idx, ext_idx, trend,
                                                         min_idm_dist, req_pivot, no_inside,
                                                         leg_high, leg_low, ext_time,
                                                         bos_target, bos_time,
                                                         idm_valid, idm_taken, idm_level,
                                                         idm_confirm_time, idm_src_time,
                                                         slines, sline_cnt, "IDM x");

   if(trend == 1)
   {
      if(c < choch_target)
      {
         out_bar_event = -2;
         PushStructLine(slines, sline_cnt, (choch_time > 0 ? choch_time : leg_start_time), rates[i].time,
                        choch_target, false, 2, "CHoCH");
         PushSwingMark(swings, swing_cnt, ext_time, leg_high, true, "HH");

         for(int z = 0; z < zone_cnt; z++)
            if(!zones[z].is_mitigated)
               RecordBrokenPoi(zones[z], rates[i].time, 2, broken_zones, broken_cnt, cap_broken);

         zone_cnt = 0;
         MapSMCLegPOIs(rates, ext_idx, i, false, atr_val, zones, zone_cnt);
         trend            = -1;
         choch_target     = leg_high;
         choch_time       = ext_time;
         bos_target       = l;
         bos_time         = rates[i].time;
         leg_high         = choch_target;
         leg_low          = l;
         leg_start_time   = ext_time;
         ext_time         = rates[i].time;
         idm_valid        = false;
         idm_taken        = false;
         idm_level        = 0.0;
         idm_confirm_time = 0;
         idm_src_time     = 0;
         ResetIntVisualState(ist);
         return;
      }
      else if(l < choch_target)
      {
         PushStructLine(slines, sline_cnt, rates[i].time, rates[i].time, l, false, 4, "SWP");
         choch_target = l;
         choch_time   = rates[i].time;
      }

      if(idm_taken)
      {
         if(c > bos_target)
         {
            out_bar_event = 1;
            double new_hl = rates[leg_start_idx].low;
            int new_hl_idx = leg_start_idx;
            for(int k = leg_start_idx; k <= i; k++)
               if(rates[k].low < new_hl) { new_hl = rates[k].low; new_hl_idx = k; }

            PushStructLine(slines, sline_cnt, (bos_time > 0 ? bos_time : ext_time), rates[i].time,
                           bos_target, true, 1, "BOS");
            PushSwingMark(swings, swing_cnt, (bos_time > 0 ? bos_time : ext_time), bos_target, true, "HH");
            PushSwingMark(swings, swing_cnt, rates[new_hl_idx].time, new_hl, false, "HL");

            MapSMCLegPOIs(rates, new_hl_idx, i, true, atr_val, zones, zone_cnt);
            choch_target     = new_hl;
            choch_time       = rates[new_hl_idx].time;
            leg_low          = new_hl;
            leg_high         = h;
            bos_target       = h;
            bos_time         = rates[i].time;
            leg_start_time   = rates[new_hl_idx].time;
            ext_time         = rates[i].time;
            idm_valid        = false;
            idm_taken        = false;
            idm_level        = 0.0;
            idm_confirm_time = 0;
            idm_src_time     = 0;
            ResetIntVisualState(ist);
            double back_idm = 0.0;
            datetime back_t = 0;
            if(FindNearestValidIDMBackwards(rates, new_hl_idx, i, 1, leg_high, min_idm_dist, req_pivot, no_inside, back_idm, back_t))
            {
               idm_valid        = true;
               idm_level        = back_idm;
               idm_confirm_time = rates[i].time;
               idm_src_time     = back_t;
            }
            return;
         }
         else if(h > bos_target)
         {
            PushStructLine(slines, sline_cnt, rates[i].time, rates[i].time, h, true, 4, "SWP");
            bos_target = h;
            bos_time   = rates[i].time;
         }
      }
   }
   else
   {
      if(c > choch_target)
      {
         out_bar_event = 2;
         PushStructLine(slines, sline_cnt, (choch_time > 0 ? choch_time : leg_start_time), rates[i].time,
                        choch_target, true, 2, "CHoCH");
         PushSwingMark(swings, swing_cnt, ext_time, leg_low, false, "LL");

         for(int z = 0; z < zone_cnt; z++)
            if(!zones[z].is_mitigated)
               RecordBrokenPoi(zones[z], rates[i].time, 2, broken_zones, broken_cnt, cap_broken);

         zone_cnt = 0;
         MapSMCLegPOIs(rates, ext_idx, i, true, atr_val, zones, zone_cnt);
         trend            = 1;
         choch_target     = leg_low;
         choch_time       = ext_time;
         bos_target       = h;
         bos_time         = rates[i].time;
         leg_low          = choch_target;
         leg_high         = h;
         leg_start_time   = ext_time;
         ext_time         = rates[i].time;
         idm_valid        = false;
         idm_taken        = false;
         idm_level        = 0.0;
         idm_confirm_time = 0;
         idm_src_time     = 0;
         ResetIntVisualState(ist);
         return;
      }
      else if(h > choch_target)
      {
         PushStructLine(slines, sline_cnt, rates[i].time, rates[i].time, h, true, 4, "SWP");
         choch_target = h;
         choch_time   = rates[i].time;
      }

      if(idm_taken)
      {
         if(c < bos_target)
         {
            out_bar_event = -1;
            double new_lh = rates[leg_start_idx].high;
            int new_lh_idx = leg_start_idx;
            for(int k = leg_start_idx; k <= i; k++)
               if(rates[k].high > new_lh) { new_lh = rates[k].high; new_lh_idx = k; }

            PushStructLine(slines, sline_cnt, (bos_time > 0 ? bos_time : ext_time), rates[i].time,
                           bos_target, false, 1, "BOS");
            PushSwingMark(swings, swing_cnt, (bos_time > 0 ? bos_time : ext_time), bos_target, false, "LL");
            PushSwingMark(swings, swing_cnt, rates[new_lh_idx].time, new_lh, true, "LH");

            MapSMCLegPOIs(rates, new_lh_idx, i, false, atr_val, zones, zone_cnt);
            choch_target     = new_lh;
            choch_time       = rates[new_lh_idx].time;
            leg_high         = new_lh;
            leg_low          = l;
            bos_target       = l;
            bos_time         = rates[i].time;
            leg_start_time   = rates[new_lh_idx].time;
            ext_time         = rates[i].time;
            idm_valid        = false;
            idm_taken        = false;
            idm_level        = 0.0;
            idm_confirm_time = 0;
            idm_src_time     = 0;
            ResetIntVisualState(ist);
            double back_idm = 0.0;
            datetime back_t = 0;
            if(FindNearestValidIDMBackwards(rates, new_lh_idx, i, -1, leg_low, min_idm_dist, req_pivot, no_inside, back_idm, back_t))
            {
               idm_valid        = true;
               idm_level        = back_idm;
               idm_confirm_time = rates[i].time;
               idm_src_time     = back_t;
            }
            return;
         }
         else if(l < bos_target)
         {
            PushStructLine(slines, sline_cnt, rates[i].time, rates[i].time, l, false, 4, "SWP");
            bos_target = l;
            bos_time   = rates[i].time;
         }
      }
   }

   if(ext_idm_just_taken)
      InitIntVisualFromExternal(rates, trend, leg_high, leg_low, ext_time, ext_idx, i,
                                min_idm_dist, req_pivot, no_inside, ist, int_lines, int_line_cnt);
   else if(ist.active)
      StepIntVisualBar(rates, i, atr_val, min_idm_dist, req_pivot, no_inside, ist,
                       int_broken, int_broken_cnt, cap_broken, int_swings, int_swing_cnt, int_lines, int_line_cnt);
}

bool IsDuplicateOfExternalPoi(const SSMCPoiZone &iz)
{
   for(int e = 0; e < g_last_active_cnt; e++)
   {
      if(g_active_zones[e].is_mitigated) continue;
      if(g_active_zones[e].bar_time == iz.bar_time &&
         g_active_zones[e].poi_kind == iz.poi_kind &&
         g_active_zones[e].is_bull  == iz.is_bull &&
         MathAbs(g_active_zones[e].top - iz.top) < 1e-6 &&
         MathAbs(g_active_zones[e].bottom - iz.bottom) < 1e-6)
         return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| Chart Object Drawing Primitives                                  |
//+------------------------------------------------------------------+
void DrawTrendLine(const string name, const datetime t1, const double p1, const datetime t2, const double p2,
                   const color clr, const ENUM_LINE_STYLE style, const int width, const string tooltip)
{
   ObjectCreate(0, name, OBJ_TREND, 0, t1, p1, t2, p2);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
   ObjectSetInteger(0, name, OBJPROP_RAY_LEFT, false);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   ObjectSetString(0, name, OBJPROP_TOOLTIP, tooltip);
}

void DrawZoneRect(const string name, const datetime t1, const double p1, const datetime t2, const double p2,
                  const color clr, const bool fill, const ENUM_LINE_STYLE style, const int width, const string tooltip)
{
   ObjectCreate(0, name, OBJ_RECTANGLE, 0, t1, p1, t2, p2);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_FILL, fill);
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   ObjectSetString(0, name, OBJPROP_TOOLTIP, tooltip);
}

void DrawSwingDot(const string name, const datetime t, const double p,
                  const color clr, const bool above_bar, const int arrow_code, const int width, const string tooltip)
{
   ObjectCreate(0, name, OBJ_ARROW, 0, t, p);
   ObjectSetInteger(0, name, OBJPROP_ARROWCODE, arrow_code);
   ObjectSetInteger(0, name, OBJPROP_ANCHOR, above_bar ? ANCHOR_BOTTOM : ANCHOR_TOP);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   ObjectSetString(0, name, OBJPROP_TOOLTIP, tooltip);
}

void DrawChartText(const string name, const datetime t, const double p, const string txt,
                   const color clr, const int fsize, const ENUM_ANCHOR_POINT anchor)
{
   ObjectCreate(0, name, OBJ_TEXT, 0, t, p);
   ObjectSetString(0, name, OBJPROP_TEXT, txt);
   ObjectSetString(0, name, OBJPROP_FONT, "Consolas");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fsize);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_ANCHOR, anchor);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

double GetSMCFibThreshold(const double leg_hi, const double leg_lo, const int trend_dir)
{
   if(leg_hi <= leg_lo) return 0.0;
   double frac = MathMax(0.10, MathMin(0.90, InpSMCFibPct / 100.0));
   if(trend_dir == 1)  return leg_hi - (leg_hi - leg_lo) * frac;
   if(trend_dir == -1) return leg_lo + (leg_hi - leg_lo) * frac;
   return (leg_hi + leg_lo) * 0.5;
}

//+------------------------------------------------------------------+
//| Professional HUD Card (OBJ_RECTANGLE_LABEL + 5 Baris Informasi)  |
//+------------------------------------------------------------------+
void UpdateHUD(const double cur_high, const double cur_low, const double prev_high, const double prev_low, const double cur_close)
{
   if(!InpShowHUD) return;

   string tf_str = EnumToString((ENUM_TIMEFRAMES)_Period);
   if(StringFind(tf_str, "PERIOD_") == 0) tf_str = StringSubstr(tf_str, 7);

   string ext_tr = (g_last_trend == 1) ? "BULL" : ((g_last_trend == -1) ? "BEAR" : "WAIT");
   string int_tr = !g_int_active ? "WAIT ExtIDM"
                   : ((g_int_trend == 1 ? "BULL" : "BEAR") + (g_int_aligned ? "(ALIGN!)" : "(REV)"));
   string idm_st = g_last_idm_taken ? "TAKEN" : (g_last_idm_valid ? ("ACT@" + DoubleToString(g_last_idm_level, _Digits)) : "NONE");
   string iidm_st = !g_int_active ? "-"
                    : (g_int_idm_taken ? "TAKEN" : (g_int_idm_valid ? ("@" + DoubleToString(g_int_idm_level, _Digits)) : "NONE"));

   double eq50 = GetSMCFibThreshold(g_last_leg_hi, g_last_leg_lo, g_last_trend);
   string eq_pos = (eq50 > 0.0) ? ((g_last_trend == 1) ? ((cur_close <= eq50) ? "DISC" : "PREM")
                                                       : ((cur_close >= eq50) ? "PREM" : "DISC")) : "-";

   int ext_ok = 0;
   string touch_hit = "";
   double near_dist = 1e18;
   string near_str  = "None";

   for(int z = g_last_active_cnt - 1; z >= 0; z--)
   {
      if(g_active_zones[z].is_mitigated || !IsPoiKindEnabled(g_active_zones[z].poi_kind)) continue;
      double zmid = (g_active_zones[z].top + g_active_zones[z].bottom) * 0.5;
      bool same_d = (g_active_zones[z].is_bull && g_last_trend == 1) || (!g_active_zones[z].is_bull && g_last_trend == -1);
      bool fib_ok = (eq50 > 0.0) ? (g_active_zones[z].is_bull ? (zmid <= eq50) : (zmid >= eq50)) : true;
      if(same_d && fib_ok) ext_ok++;

      bool touched = (cur_low <= g_active_zones[z].top && cur_high >= g_active_zones[z].bottom) ||
                     (prev_low <= g_active_zones[z].top && prev_high >= g_active_zones[z].bottom);
      string tag = "Ext " + (g_active_zones[z].is_bull ? "Bull " : "Bear ") + SMCPoiKindToStr(g_active_zones[z].poi_kind);
      if(touched && touch_hit == "")
         touch_hit = tag + (fib_ok ? StringFormat(" [%.0f%% OK]", InpSMCFibPct) : " [WAIT EQ]");

      double d = MathAbs(zmid - cur_close);
      if(d < near_dist)
      {
         near_dist = d;
         double diff = zmid - cur_close;
         near_str  = StringFormat("%s @ %s (%s%s)", tag, DoubleToString(zmid, _Digits),
                                  (diff >= 0.0 ? "+" : "-"), DoubleToString(MathAbs(diff), _Digits));
      }
   }

   for(int z = g_int_active_cnt - 1; z >= 0; z--)
   {
      if(g_int_zones[z].is_mitigated || !IsPoiKindEnabled(g_int_zones[z].poi_kind)) continue;
      double zmid = (g_int_zones[z].top + g_int_zones[z].bottom) * 0.5;
      bool touched = (cur_low <= g_int_zones[z].top && cur_high >= g_int_zones[z].bottom) ||
                     (prev_low <= g_int_zones[z].top && prev_high >= g_int_zones[z].bottom);
      string tag = "Int " + (g_int_zones[z].is_bull ? "Bull " : "Bear ") + SMCPoiKindToStr(g_int_zones[z].poi_kind);
      if(touched && touch_hit == "")
         touch_hit = tag + " [LOCAL]";

      double d = MathAbs(zmid - cur_close);
      if(d < near_dist)
      {
         near_dist = d;
         double diff = zmid - cur_close;
         near_str  = StringFormat("%s @ %s (%s%s)", tag, DoubleToString(zmid, _Digits),
                                  (diff >= 0.0 ? "+" : "-"), DoubleToString(MathAbs(diff), _Digits));
      }
   }

   int line_cnt = 5;
   string lines[5];
   lines[0] = StringFormat("SMC+POI PRO | %s (%s) | EXT:%s | INT:%s", _Symbol, tf_str, ext_tr, int_tr);
   lines[1] = StringFormat("EXT BOS: %s | CHoCH: %s | IDM: %s",
                           (g_last_bos > 0.0 ? DoubleToString(g_last_bos, _Digits) : "-"),
                           (g_last_choch > 0.0 ? DoubleToString(g_last_choch, _Digits) : "-"),
                           idm_st);
   lines[2] = StringFormat("INT iBOS:%s iCH:%s iIDM:%s | F%.0f:%s(%s)",
                           (g_int_bos > 0.0 ? DoubleToString(g_int_bos, _Digits) : "-"),
                           (g_int_choch > 0.0 ? DoubleToString(g_int_choch, _Digits) : "-"),
                           iidm_st, InpSMCFibPct,
                           (eq50 > 0.0 ? DoubleToString(eq50, _Digits) : "-"),
                           eq_pos);
   lines[3] = StringFormat("Active POI: %d Ext (F%.0f%% OK:%d) | %d Int", g_last_active_cnt, InpSMCFibPct, ext_ok, g_int_active_cnt);
   lines[4] = (touch_hit != "") ? ("TOUCHING: " + touch_hit) : ("NEAREST: " + near_str);

   bool is_light    = (InpChartTheme == THEME_LIGHT_PRO);
   bool right_side  = (InpHUDCorner == HUD_TOP_RIGHT || InpHUDCorner == HUD_BOTTOM_RIGHT);
   bool bottom_side = (InpHUDCorner == HUD_BOTTOM_RIGHT || InpHUDCorner == HUD_BOTTOM_LEFT);

   int fsize   = MathMax(8, InpFontSize);
   int row_h   = fsize + 8;
   int pad_x   = 10;
   int pad_y   = 8;
   int margin  = 10;
   int max_ch  = 42;
   for(int k = 0; k < line_cnt; k++)
      if(StringLen(lines[k]) > max_ch) max_ch = StringLen(lines[k]);
   int card_w  = MathMax(380, max_ch * (int)MathRound(fsize * 0.95) + pad_x * 2 + 12);
   int card_h  = pad_y * 2 + line_cnt * row_h;

   // Kartu Latar Belakang HUD (OBJ_RECTANGLE_LABEL, anchor fixed upper-left)
   string bg_nm = g_prefix + "HUD_BG";
   if(ObjectFind(0, bg_nm) < 0)
      ObjectCreate(0, bg_nm, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, bg_nm, OBJPROP_CORNER, (ENUM_BASE_CORNER)InpHUDCorner);
   ObjectSetInteger(0, bg_nm, OBJPROP_XSIZE, card_w);
   ObjectSetInteger(0, bg_nm, OBJPROP_YSIZE, card_h);
   ObjectSetInteger(0, bg_nm, OBJPROP_XDISTANCE, right_side ? (card_w + margin) : margin);
   ObjectSetInteger(0, bg_nm, OBJPROP_YDISTANCE, bottom_side ? (card_h + margin) : margin);
   ObjectSetInteger(0, bg_nm, OBJPROP_BGCOLOR, is_light ? C'255,255,255' : C'22,27,39');
   ObjectSetInteger(0, bg_nm, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, bg_nm, OBJPROP_COLOR, is_light ? C'203,213,225' : C'51,65,85');
   ObjectSetInteger(0, bg_nm, OBJPROP_WIDTH, 1);
   ObjectSetInteger(0, bg_nm, OBJPROP_BACK, false);
   ObjectSetInteger(0, bg_nm, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, bg_nm, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, bg_nm, OBJPROP_ZORDER, 10);

   ENUM_ANCHOR_POINT anc = right_side ? (bottom_side ? ANCHOR_RIGHT_LOWER : ANCHOR_RIGHT_UPPER)
                                      : (bottom_side ? ANCHOR_LEFT_LOWER  : ANCHOR_LEFT_UPPER);

   for(int k = 0; k < line_cnt; k++)
   {
      string nm = g_prefix + "HUD_" + IntegerToString(k);
      if(ObjectFind(0, nm) < 0)
         ObjectCreate(0, nm, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, nm, OBJPROP_CORNER, (ENUM_BASE_CORNER)InpHUDCorner);
      ObjectSetInteger(0, nm, OBJPROP_ANCHOR, anc);
      ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, margin + pad_x);
      int y_idx = bottom_side ? (line_cnt - 1 - k) : k;
      ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, margin + pad_y + y_idx * row_h);
      ObjectSetString(0, nm, OBJPROP_FONT, "Consolas");
      ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, fsize);
      ObjectSetInteger(0, nm, OBJPROP_BACK, false);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, nm, OBJPROP_ZORDER, 11);
      ObjectSetString(0, nm, OBJPROP_TEXT, lines[k]);

      color c = is_light ? C'30,41,59' : C'226,232,240';
      if(k == 0)
         c = (g_last_trend == 1) ? InpClrBullStruct : ((g_last_trend == -1) ? InpClrBearStruct : InpClrEQ50);
      else if(k == 4)
         c = (touch_hit != "") ? (is_light ? C'180,83,9' : C'250,204,21') : (is_light ? C'15,118,110' : C'52,211,153');
      else if(k == 1 || k == 2 || k == 3)
         c = is_light ? C'71,85,105' : C'148,163,184';
      ObjectSetInteger(0, nm, OBJPROP_COLOR, c);
   }
}

//+------------------------------------------------------------------+
//| Gambar Ulang Seluruh Titik, Garis, & Zona POI (Dual-Layer)       |
//+------------------------------------------------------------------+
void RenderSMCVisuals(const datetime last_bar_t, const double cur_high, const double cur_low,
                      const double prev_high, const double prev_low, const double cur_close,
                      const SSMCSwingMark &swings[], const int swing_cnt,
                      const SSMCStructLine &slines[], const int sline_cnt,
                      const SSMCPoiZone &broken_zones[], const int broken_cnt,
                      const SSMCSwingMark &int_swings[], const int int_swing_cnt,
                      const SSMCStructLine &int_lines[], const int int_line_cnt,
                      const SSMCPoiZone &int_broken[], const int int_broken_cnt)
{
   ObjectsDeleteAll(0, g_prefix + "S_");

   int sec = MathMax(60, PeriodSeconds(_Period));
   bool shift_on = (ChartGetInteger(0, CHART_SHIFT) != 0);
   int proj_bars = shift_on ? MathMax(2, InpRightProjectBars) : 0;
   datetime proj_t  = last_bar_t + (datetime)(proj_bars * sec);
   datetime label_t = shift_on ? (last_bar_t + (datetime)(MathMax(1, proj_bars - 1) * sec)) : last_bar_t;
   double swing_pad = (g_last_atr > 0.0) ? (g_last_atr * 0.18) : (SymbolInfoDouble(_Symbol, SYMBOL_POINT) * 30.0);

   // ==================== LAYER 1: EXTERNAL (EXPV2 PARITY) ====================
   // 1. Garis Struktur Historis External (BOS, CHoCH, IDM Sweep, Wick Sweep)
   int start_l = MathMax(0, sline_cnt - MathMax(10, InpMaxHistoryStruct));
   for(int k = start_l; k < sline_cnt; k++)
   {
      int kd = slines[k].kind;
      if(kd == 1 && !InpShowBOS) continue;
      if(kd == 2 && !InpShowCHoCH) continue;
      if(kd == 3 && !InpShowIDM) continue;
      if(kd == 4 && !InpShowWickSweeps) continue;

      if(kd == 4)
      {
         DrawSwingDot(g_prefix + "S_SWP_" + IntegerToString(k), slines[k].t1, slines[k].price,
                      InpClrEQ50, slines[k].is_bull, 251, 1,
                      "Ext Wick Sweep @ " + DoubleToString(slines[k].price, _Digits));
         continue;
      }

      color lclr = InpClrIDM;
      ENUM_LINE_STYLE lst = STYLE_DOT;
      int lw = 1;
      if(kd == 1)      { lclr = slines[k].is_bull ? InpClrBullStruct : InpClrBearStruct; lst = STYLE_SOLID; lw = 2; }
      else if(kd == 2) { lclr = slines[k].is_bull ? InpClrBullCHoCH  : InpClrBearCHoCH;  lst = STYLE_DASH;  lw = 2; }

      DrawTrendLine(g_prefix + "S_LN_" + IntegerToString(k), slines[k].t1, slines[k].price, slines[k].t2, slines[k].price,
                    lclr, lst, lw, "Ext " + slines[k].label + " @ " + DoubleToString(slines[k].price, _Digits));
      datetime mid_t = (datetime)(((long)slines[k].t1 + (long)slines[k].t2) / 2);
      DrawChartText(g_prefix + "S_LNT_" + IntegerToString(k), mid_t, slines[k].price, slines[k].label,
                    lclr, MathMax(7, InpFontSize), slines[k].is_bull ? ANCHOR_LOWER : ANCHOR_UPPER);
   }

   // 2. Titik Swing External (HH, HL, LH, LL) + Calon Ekstrem Leg Aktif
   if(InpShowSwings)
   {
      int start_sw = MathMax(0, swing_cnt - MathMax(20, InpMaxHistoryStruct * 2));
      for(int s = start_sw; s < swing_cnt; s++)
      {
         color sc = (swings[s].label == "HH" || swings[s].label == "HL") ? InpClrBullStruct : InpClrBearStruct;
         double yp = swings[s].price + (swings[s].is_high ? swing_pad : -swing_pad);
         DrawSwingDot(g_prefix + "S_SWD_" + IntegerToString(s), swings[s].time, swings[s].price,
                      sc, swings[s].is_high, 159, 2, swings[s].label + " @ " + DoubleToString(swings[s].price, _Digits));
         DrawChartText(g_prefix + "S_SW_" + IntegerToString(s), swings[s].time, yp, swings[s].label,
                       sc, InpFontSize, swings[s].is_high ? ANCHOR_LOWER : ANCHOR_UPPER);
      }

      if(g_last_trend != 0 && g_last_ext_time > 0)
      {
         bool ext_hi = (g_last_trend == 1);
         double ep_dot = ext_hi ? g_last_leg_hi : g_last_leg_lo;
         double ep = ep_dot + (ext_hi ? swing_pad : -swing_pad);
         color ec = ext_hi ? InpClrBullStruct : InpClrBearStruct;
         DrawSwingDot(g_prefix + "S_SWD_CUR", g_last_ext_time, ep_dot, ec, ext_hi, 159, 2,
                      (ext_hi ? "Pending HH @ " : "Pending LL @ ") + DoubleToString(ep_dot, _Digits));
         DrawChartText(g_prefix + "S_SW_CUR", g_last_ext_time, ep, ext_hi ? "HH?" : "LL?",
                       ec, InpFontSize, ext_hi ? ANCHOR_LOWER : ANCHOR_UPPER);
      }
   }

   // 3. Proyeksi Target External (BOS, CHoCH, IDM Active, 50% EQ, 61.8% OTE)
   if(g_last_trend != 0)
   {
      if(InpShowActiveTargets && g_last_bos > 0.0 && g_last_bos_time > 0)
      {
         color bc = (g_last_trend == 1) ? InpClrBullStruct : InpClrBearStruct;
         string blbl = g_last_idm_taken ? "BOS Target (Ready)" : "BOS Target (Wait IDM)";
         DrawTrendLine(g_prefix + "S_ACT_BOS", g_last_bos_time, g_last_bos, proj_t, g_last_bos, bc, STYLE_DASHDOT, 1, blbl);
         DrawChartText(g_prefix + "S_ACT_BOST", label_t, g_last_bos, blbl, bc, InpFontSize,
                       (g_last_trend == 1) ? ANCHOR_RIGHT_LOWER : ANCHOR_RIGHT_UPPER);
      }
      if(InpShowActiveTargets && g_last_choch > 0.0 && g_last_choch_time > 0)
      {
         color cc = (g_last_trend == 1) ? InpClrBearCHoCH : InpClrBullCHoCH;
         DrawTrendLine(g_prefix + "S_ACT_CHOCH", g_last_choch_time, g_last_choch, proj_t, g_last_choch, cc, STYLE_DASHDOT, 1, "CHoCH Target");
         DrawChartText(g_prefix + "S_ACT_CHOCHT", label_t, g_last_choch, "CHoCH Target", cc, InpFontSize,
                       (g_last_trend == 1) ? ANCHOR_RIGHT_UPPER : ANCHOR_RIGHT_LOWER);
      }
      if(InpShowIDM && g_last_idm_valid && !g_last_idm_taken && g_last_idm_level > 0.0)
      {
         datetime it1 = (g_last_idm_src_t > 0) ? g_last_idm_src_t : last_bar_t;
         DrawTrendLine(g_prefix + "S_ACT_IDM", it1, g_last_idm_level, proj_t, g_last_idm_level, InpClrIDM, STYLE_DOT, 1, "Active IDM");
         DrawChartText(g_prefix + "S_ACT_IDMT", label_t, g_last_idm_level, "IDM (Active)", InpClrIDM, InpFontSize,
                       (g_last_trend == 1) ? ANCHOR_RIGHT_UPPER : ANCHOR_RIGHT_LOWER);
      }
      if(g_last_leg_hi > g_last_leg_lo)
      {
         datetime eq_t1 = (g_last_orig_time > 0) ? g_last_orig_time : last_bar_t;
         double eq50 = GetSMCFibThreshold(g_last_leg_hi, g_last_leg_lo, g_last_trend);
         if(InpShowEquilibrium)
         {
            DrawTrendLine(g_prefix + "S_ACT_EQ", eq_t1, eq50, proj_t, eq50, InpClrEQ50, STYLE_DASH, 1,
                          StringFormat("%.0f%% Fibonacci EQ", InpSMCFibPct));
            string eq_lbl = (g_last_trend == 1)
                            ? StringFormat("%.0f%% EQ (Below=Discount)", InpSMCFibPct)
                            : StringFormat("%.0f%% EQ (Above=Premium)", InpSMCFibPct);
            DrawChartText(g_prefix + "S_ACT_EQT", label_t, eq50, eq_lbl, InpClrEQ50, InpFontSize, ANCHOR_RIGHT_LOWER);
         }
         if(InpShowOTE618)
         {
            double deep_f = MathMax(0.618, MathMax(0.10, MathMin(0.90, InpSMCFibPct / 100.0)));
            double ote = (g_last_trend == 1) ? (g_last_leg_hi - (g_last_leg_hi - g_last_leg_lo) * deep_f)
                                             : (g_last_leg_lo + (g_last_leg_hi - g_last_leg_lo) * deep_f);
            DrawTrendLine(g_prefix + "S_ACT_OTE", eq_t1, ote, proj_t, ote, InpClrOTE618, STYLE_DOT, 1, "61.8% OTE");
            DrawChartText(g_prefix + "S_ACT_OTET", label_t, ote, "61.8% OTE", InpClrOTE618, InpFontSize, ANCHOR_RIGHT_UPPER);
         }
      }
   }

   // 4. Zona POI External Tembus / Termitigasi
   if(InpShowMitigatedPOI && broken_cnt > 0)
   {
      int start_b = MathMax(0, broken_cnt - MathMax(1, InpMaxMitigatedShow));
      for(int b = start_b; b < broken_cnt; b++)
      {
         if(!IsPoiKindEnabled(broken_zones[b].poi_kind)) continue;
         datetime t2 = (broken_zones[b].end_time > broken_zones[b].bar_time) ? broken_zones[b].end_time : (broken_zones[b].bar_time + sec);
         color bclr = ScaleColor(GetPoiAccentTextColor(broken_zones[b].poi_kind, broken_zones[b].is_bull), 0.55);
         string tag = (broken_zones[b].broken_reason == 2) ? "[CHoCH]" : "[BROKEN]";
         string pnm = (broken_zones[b].is_bull ? "Bull " : "Bear ") + SMCPoiKindToStr(broken_zones[b].poi_kind) + " " + tag;
         DrawZoneRect(g_prefix + "S_BRK_" + IntegerToString(b), broken_zones[b].bar_time, broken_zones[b].top,
                      t2, broken_zones[b].bottom, bclr, false, STYLE_DOT, 1, pnm);
         DrawChartText(g_prefix + "S_BRKT_" + IntegerToString(b), t2,
                       (broken_zones[b].top + broken_zones[b].bottom) * 0.5, pnm, bclr, MathMax(7, InpFontSize - 1), ANCHOR_RIGHT);
      }
   }

   // 5. Zona POI External Aktif (Fresh) + Status Fibo (default 55%)
   double fib_mid  = GetSMCFibThreshold(g_last_leg_hi, g_last_leg_lo, g_last_trend);
   double deep_f2  = MathMax(0.618, MathMax(0.10, MathMin(0.90, InpSMCFibPct / 100.0)));
   double fib_deep = (g_last_leg_hi > g_last_leg_lo)
                     ? ((g_last_trend == 1) ? (g_last_leg_hi - (g_last_leg_hi - g_last_leg_lo) * deep_f2)
                                            : (g_last_leg_lo + (g_last_leg_hi - g_last_leg_lo) * deep_f2))
                     : 0.0;

   int drawn_act = 0;
   int max_act   = MathMax(1, InpMaxActivePOIs);
   for(int z = g_last_active_cnt - 1; z >= 0 && drawn_act < max_act; z--)
   {
      if(g_active_zones[z].is_mitigated || !IsPoiKindEnabled(g_active_zones[z].poi_kind)) continue;
      double ztop = g_active_zones[z].top, zbot = g_active_zones[z].bottom, zmid = (ztop + zbot) * 0.5;
      bool same_dir = (g_active_zones[z].is_bull && g_last_trend == 1) || (!g_active_zones[z].is_bull && g_last_trend == -1);
      bool fib_ok   = (fib_mid > 0.0) ? (g_active_zones[z].is_bull ? (zmid <= fib_mid) : (zmid >= fib_mid)) : true;
      bool deep_ok  = (fib_deep > 0.0) ? (g_active_zones[z].is_bull ? (zmid <= fib_deep) : (zmid >= fib_deep)) : false;
      bool touched  = (cur_low <= ztop && cur_high >= zbot) || (prev_low <= ztop && prev_high >= zbot);

      string lbl = (g_active_zones[z].is_bull ? "Bull " : "Bear ") + SMCPoiKindToStr(g_active_zones[z].poi_kind);
      if(same_dir && fib_ok)
         lbl += (deep_ok ? " [61.8%*]" : (g_active_zones[z].is_bull ? " [DISC OK]" : " [PREM OK]"));
      else if(same_dir)
         lbl += " [WAIT EQ]";
      else
         lbl += " [CT]";
      if(touched) lbl += " *TOUCH*";

      color base_clr = GetPoiColor(g_active_zones[z].poi_kind, g_active_zones[z].is_bull);
      color box_clr  = (same_dir && fib_ok) ? base_clr : ScaleColor(base_clr, 0.78);
      color txt_clr  = touched ? C'250,204,21' : GetPoiAccentTextColor(g_active_zones[z].poi_kind, g_active_zones[z].is_bull);

      DrawZoneRect(g_prefix + "S_POI_" + IntegerToString(z), g_active_zones[z].bar_time, ztop,
                   proj_t, zbot, box_clr, InpFillPOIBoxes,
                   touched ? STYLE_SOLID : ((same_dir && fib_ok) ? STYLE_SOLID : STYLE_DASH),
                   touched ? 2 : 1, lbl);
      DrawChartText(g_prefix + "S_POIT_" + IntegerToString(z), label_t, zmid, lbl, txt_clr,
                    MathMax(7, InpFontSize), ANCHOR_RIGHT);
      drawn_act++;
   }

   // ==================== LAYER 2: INTERNAL SUB-STRUCTURE ====================
   if(InpShowInternalSMC)
   {
      int start_il = MathMax(0, int_line_cnt - MathMax(8, InpMaxHistoryStruct / 2));
      for(int k = start_il; k < int_line_cnt; k++)
      {
         int ikd = int_lines[k].kind;
         if(ikd == 1 && !InpShowBOS) continue;
         if(ikd == 2 && !InpShowCHoCH) continue;
         if(ikd == 3 && !InpShowIDM) continue;
         color iclr = (ikd == 3) ? ScaleColor(InpClrIDM, 0.85)
                      : ((ikd == 2)
                         ? (int_lines[k].is_bull ? InpClrBullCHoCH  : InpClrBearCHoCH)
                         : (int_lines[k].is_bull ? InpClrBullStruct : InpClrBearStruct));
         if(ikd != 3) iclr = ScaleColor(iclr, 0.85);
         DrawTrendLine(g_prefix + "S_ILN_" + IntegerToString(k), int_lines[k].t1, int_lines[k].price,
                       int_lines[k].t2, int_lines[k].price, iclr,
                       (ikd == 2 ? STYLE_DASH : STYLE_DOT), 1,
                       int_lines[k].label + " @ " + DoubleToString(int_lines[k].price, _Digits));
         datetime mid_t = (datetime)(((long)int_lines[k].t1 + (long)int_lines[k].t2) / 2);
         DrawChartText(g_prefix + "S_ILNT_" + IntegerToString(k), mid_t, int_lines[k].price,
                       int_lines[k].label, iclr, MathMax(7, InpFontSize - 1),
                       int_lines[k].is_bull ? ANCHOR_LOWER : ANCHOR_UPPER);
      }

      if(InpShowSwings)
      {
         int start_isw = MathMax(0, int_swing_cnt - MathMax(16, InpMaxHistoryStruct));
         for(int s = start_isw; s < int_swing_cnt; s++)
         {
            color sc = (int_swings[s].label == "iHH" || int_swings[s].label == "iHL") ? InpClrBullStruct : InpClrBearStruct;
            sc = ScaleColor(sc, 0.80);
            double yp = int_swings[s].price + (int_swings[s].is_high ? swing_pad * 0.75 : -swing_pad * 0.75);
            DrawSwingDot(g_prefix + "S_ISWD_" + IntegerToString(s), int_swings[s].time, int_swings[s].price,
                         sc, int_swings[s].is_high, 159, 1,
                         int_swings[s].label + " @ " + DoubleToString(int_swings[s].price, _Digits));
            DrawChartText(g_prefix + "S_ISW_" + IntegerToString(s), int_swings[s].time, yp,
                          int_swings[s].label, sc, MathMax(7, InpFontSize - 1),
                          int_swings[s].is_high ? ANCHOR_LOWER : ANCHOR_UPPER);
         }
      }

      if(g_int_active && g_int_trend != 0)
      {
         if(InpShowActiveTargets && g_int_bos > 0.0 && g_int_bos_time > 0)
         {
            color bc = ScaleColor((g_int_trend == 1) ? InpClrBullStruct : InpClrBearStruct, 0.85);
            string ibl = g_int_idm_taken ? "iBOS Target (Ready)" : "iBOS (Wait iIDM)";
            DrawTrendLine(g_prefix + "S_IACT_BOS", g_int_bos_time, g_int_bos, proj_t, g_int_bos, bc, STYLE_DOT, 1, ibl);
            DrawChartText(g_prefix + "S_IACT_BOST", label_t, g_int_bos, ibl, bc, MathMax(7, InpFontSize - 1),
                          (g_int_trend == 1) ? ANCHOR_RIGHT_LOWER : ANCHOR_RIGHT_UPPER);
         }
         if(InpShowActiveTargets && g_int_choch > 0.0 && g_int_choch_time > 0)
         {
            color cc = ScaleColor((g_int_trend == 1) ? InpClrBearCHoCH : InpClrBullCHoCH, 0.85);
            DrawTrendLine(g_prefix + "S_IACT_CH", g_int_choch_time, g_int_choch, proj_t, g_int_choch, cc, STYLE_DOT, 1, "Internal iCHoCH Target");
            DrawChartText(g_prefix + "S_IACT_CHT", label_t, g_int_choch, "iCHoCH Target", cc, MathMax(7, InpFontSize - 1),
                          (g_int_trend == 1) ? ANCHOR_RIGHT_UPPER : ANCHOR_RIGHT_LOWER);
         }
         if(InpShowIDM && g_int_idm_valid && !g_int_idm_taken && g_int_idm_level > 0.0)
         {
            datetime it1 = (g_int_idm_src_t > 0) ? g_int_idm_src_t : last_bar_t;
            color ic_idm = ScaleColor(InpClrIDM, 0.85);
            DrawTrendLine(g_prefix + "S_IACT_IDM", it1, g_int_idm_level, proj_t, g_int_idm_level, ic_idm, STYLE_DOT, 1, "Internal iIDM Active");
            DrawChartText(g_prefix + "S_IACT_IDMT", label_t, g_int_idm_level, "iIDM (Active)", ic_idm, MathMax(7, InpFontSize - 1),
                          (g_int_trend == 1) ? ANCHOR_RIGHT_UPPER : ANCHOR_RIGHT_LOWER);
         }
      }

      // Zona POI Internal Tembus (Redup)
      if(InpShowMitigatedPOI && int_broken_cnt > 0)
      {
         int cap_ib = MathMax(1, InpMaxMitigatedShow / 2);
         int start_ib = MathMax(0, int_broken_cnt - cap_ib);
         for(int b = start_ib; b < int_broken_cnt; b++)
         {
            if(!IsPoiKindEnabled(int_broken[b].poi_kind)) continue;
            datetime t2 = (int_broken[b].end_time > int_broken[b].bar_time) ? int_broken[b].end_time : (int_broken[b].bar_time + sec);
            color bclr = ScaleColor(GetPoiAccentTextColor(int_broken[b].poi_kind, int_broken[b].is_bull), 0.48);
            string tag = (int_broken[b].broken_reason == 2) ? "[iCHoCH]" : "[BROKEN]";
            string pnm = "i" + (int_broken[b].is_bull ? "Bull " : "Bear ") + SMCPoiKindToStr(int_broken[b].poi_kind) + " " + tag;
            DrawZoneRect(g_prefix + "S_IBRK_" + IntegerToString(b), int_broken[b].bar_time, int_broken[b].top,
                         t2, int_broken[b].bottom, bclr, false, STYLE_DOT, 1, pnm);
         }
      }

      // Zona POI Internal Aktif (Langsung Terlihat di Candle Layar)
      int drawn_int = 0;
      int max_int   = MathMax(1, InpMaxInternalPOIs);
      for(int z = g_int_active_cnt - 1; z >= 0 && drawn_int < max_int; z--)
      {
         if(g_int_zones[z].is_mitigated || !IsPoiKindEnabled(g_int_zones[z].poi_kind)) continue;
         if(IsDuplicateOfExternalPoi(g_int_zones[z])) continue;

         double ztop = g_int_zones[z].top, zbot = g_int_zones[z].bottom, zmid = (ztop + zbot) * 0.5;
         bool touched = (cur_low <= ztop && cur_high >= zbot) || (prev_low <= ztop && prev_high >= zbot);
         string lbl = "i" + (g_int_zones[z].is_bull ? "Bull " : "Bear ") + SMCPoiKindToStr(g_int_zones[z].poi_kind);
         if(touched) lbl += " *TOUCH*";

         color box_clr = GetPoiColor(g_int_zones[z].poi_kind, g_int_zones[z].is_bull);
         color txt_clr = touched ? C'250,204,21' : GetPoiAccentTextColor(g_int_zones[z].poi_kind, g_int_zones[z].is_bull);

         DrawZoneRect(g_prefix + "S_IPOI_" + IntegerToString(z), g_int_zones[z].bar_time, ztop,
                      proj_t, zbot, box_clr, InpFillPOIBoxes, touched ? STYLE_SOLID : STYLE_DOT,
                      touched ? 2 : 1, lbl);
         DrawChartText(g_prefix + "S_IPOIT_" + IntegerToString(z), label_t, zmid, lbl, txt_clr,
                       MathMax(7, InpFontSize - 1), ANCHOR_RIGHT);
         drawn_int++;
      }
   }

   UpdateHUD(cur_high, cur_low, prev_high, prev_low, cur_close);
}

//+------------------------------------------------------------------+
//| Lifecycle Indikator                                              |
//+------------------------------------------------------------------+
int OnInit()
{
   SetIndexBuffer(0, ExtTrendBuf, INDICATOR_DATA);
   SetIndexBuffer(1, ExtEventBuf, INDICATOR_DATA);
   SetIndexBuffer(2, ExtIdmBuf,   INDICATOR_DATA);
   SetIndexBuffer(3, ExtBosBuf,   INDICATOR_DATA);
   SetIndexBuffer(4, ExtChochBuf, INDICATOR_DATA);

   for(int p = 0; p < 5; p++)
   {
      PlotIndexSetInteger(p, PLOT_DRAW_TYPE, DRAW_NONE);
      PlotIndexSetDouble(p, PLOT_EMPTY_VALUE, (p <= 1) ? 0.0 : EMPTY_VALUE);
   }

   IndicatorSetString(INDICATOR_SHORTNAME, "SMC+POI Pro Visualizer (v2)");
   g_prefix        = StringFormat("SMCPOI_%I64u_%I64u_", ChartID(), GetTickCount64());
   g_last_bar_time = 0;
   g_theme_backup.saved = false;

   ApplyChartTheme();
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   if(g_prefix != "")
      ObjectsDeleteAll(0, g_prefix);
   if(InpRestoreChartOnRemove && (reason == REASON_REMOVE || reason == REASON_PARAMETERS))
      RestoreChartTheme();
   ChartRedraw(0);
}

int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long &tick_volume[],
                const long &volume[],
                const int &spread[])
{
   if(rates_total < 40) return 0;

   if(prev_calculated == 0)
   {
      ArrayInitialize(ExtTrendBuf, 0.0);
      ArrayInitialize(ExtEventBuf, 0.0);
      ArrayInitialize(ExtIdmBuf,   EMPTY_VALUE);
      ArrayInitialize(ExtBosBuf,   EMPTY_VALUE);
      ArrayInitialize(ExtChochBuf, EMPTY_VALUE);
      g_last_bar_time = 0;
   }
   else
   {
      for(int i = prev_calculated; i < rates_total; i++)
      {
         ExtTrendBuf[i] = 0.0;
         ExtEventBuf[i] = 0.0;
         ExtIdmBuf[i]   = EMPTY_VALUE;
         ExtBosBuf[i]   = EMPTY_VALUE;
         ExtChochBuf[i] = EMPTY_VALUE;
      }
   }

   datetime cur_bar_t = time[rates_total - 1];
   bool need_recalc   = (prev_calculated == 0 || cur_bar_t != g_last_bar_time);

   if(!need_recalc)
   {
      UpdateHUD(high[rates_total - 1], low[rates_total - 1],
                high[rates_total - 2], low[rates_total - 2], close[rates_total - 1]);
      return rates_total;
   }

   g_last_bar_time = cur_bar_t;

   int atr_p     = MathMax(5, InpATRPeriod);
   double idm_m  = MathMax(0.0, InpSMCIdmAtrMult);
   int max_hist  = MathMax(150, InpSMCHistoryBars);
   int win_start = MathMax(0, rates_total - max_hist);

   // --- Buffer & Array Layer 2 (IDM-Coupled Internal, dihitung serempak bersama Layer 1) ---
   int cap_broken = MathMax(1, InpMaxMitigatedShow);
   SSMCSwingMark  int_swings[];
   int            int_swing_cnt = 0;
   ArrayResize(int_swings, MathMax(40, InpMaxHistoryStruct * 2));
   SSMCStructLine int_lines[];
   int            int_line_cnt = 0;
   ArrayResize(int_lines, MathMax(40, InpMaxHistoryStruct * 2));
   SSMCPoiZone    int_broken[];
   int            int_broken_cnt = 0;
   ArrayResize(int_broken, cap_broken);

   SSMCIntVisualState int_st;
   ResetIntVisualState(int_st);
   g_int_trend      = 0;
   g_int_active     = false;
   g_int_aligned    = false;
   g_int_bos        = 0.0;
   g_int_choch      = 0.0;
   g_int_bos_time   = 0;
   g_int_choch_time = 0;
   g_int_idm_valid  = false;
   g_int_idm_taken  = false;
   g_int_idm_level  = 0.0;
   g_int_idm_src_t  = 0;
   g_int_active_cnt = 0;

   // --- Layer 1: External SMC + POI (100% Parity StopReverse_ExpV2) ---
   MqlRates rates[];
   int n = 0, replay_end = 0;
   int start_trend = 0, seed_idx = -1, seed_swing_idx = -1, seed_origin_idx = -1;
   double seed_bos = 0.0, seed_choch = 0.0;
   datetime seed_origin_t = 0;

   int pass_starts[2];
   pass_starts[0] = win_start;
   pass_starts[1] = 0;
   int passes = (win_start > 0) ? 2 : 1;

   for(int pass = 0; pass < passes; pass++)
   {
      int st = pass_starts[pass];
      n = rates_total - st;
      replay_end = n - 2;
      if(replay_end < atr_p + 10) continue;

      ArrayResize(rates, n);
      for(int b = 0; b < n; b++)
      {
         int src = st + b;
         rates[b].time        = time[src];
         rates[b].open        = open[src];
         rates[b].high        = high[src];
         rates[b].low         = low[src];
         rates[b].close       = close[src];
         rates[b].tick_volume = tick_volume[src];
         rates[b].real_volume = volume[src];
         rates[b].spread      = spread[src];
      }

      for(int i = atr_p + 5; i < replay_end - 3; i++)
      {
         double tr_s = 0.0;
         for(int a = i - atr_p + 1; a <= i; a++)
            tr_s += MathMax(rates[a].high - rates[a].low,
                    MathMax(MathAbs(rates[a].high - rates[a - 1].close), MathAbs(rates[a].low - rates[a - 1].close)));
         double atr_i = tr_s / (double)atr_p;
         if(atr_i <= 0.0) continue;

         double seed_min_dist = (idm_m > 0.0) ? (atr_i * idm_m) : 0.0;
         bool is_sh = (rates[i].high >= rates[i - 1].high && rates[i].high >= rates[i - 2].high &&
                       rates[i].high >= rates[i + 1].high && rates[i].high >= rates[i + 2].high);
         bool is_sl = (rates[i].low  <= rates[i - 1].low  && rates[i].low  <= rates[i - 2].low  &&
                       rates[i].low  <= rates[i + 1].low  && rates[i].low  <= rates[i + 2].low);

         if(is_sh)
         {
            for(int p = i + 2; p < replay_end - 1; p++)
            {
               if(rates[p].high > rates[i].high) break;
               if(IsValidIDMCandidate(rates, p, i, replay_end - 1, 1, rates[i].high, seed_min_dist, InpSMCIdmRequirePivot, InpSMCIdmNoInsideBar))
               {
                  double pb_low = rates[p].low;
                  int    pb_idx = p;
                  for(int k = p + 1; k <= replay_end; k++)
                  {
                     if(rates[k].close > rates[i].high)
                     {
                        start_trend     = 1;
                        seed_idx        = k;
                        seed_swing_idx  = i;
                        seed_origin_idx = pb_idx;
                        seed_bos        = rates[k].high;
                        seed_choch      = pb_low;
                        seed_origin_t   = rates[pb_idx].time;
                        win_start       = st;
                        break;
                     }
                     if(rates[k].low < pb_low) { pb_low = rates[k].low; pb_idx = k; }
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
               if(IsValidIDMCandidate(rates, p, i, replay_end - 1, -1, rates[i].low, seed_min_dist, InpSMCIdmRequirePivot, InpSMCIdmNoInsideBar))
               {
                  double pb_hi  = rates[p].high;
                  int    pb_idx = p;
                  for(int k = p + 1; k <= replay_end; k++)
                  {
                     if(rates[k].close < rates[i].low)
                     {
                        start_trend     = -1;
                        seed_idx        = k;
                        seed_swing_idx  = i;
                        seed_origin_idx = pb_idx;
                        seed_bos        = rates[k].low;
                        seed_choch      = pb_hi;
                        seed_origin_t   = rates[pb_idx].time;
                        win_start       = st;
                        break;
                     }
                     if(rates[k].high > pb_hi) { pb_hi = rates[k].high; pb_idx = k; }
                  }
                  if(start_trend != 0) break;
               }
            }
         }
         if(start_trend != 0) break;
      }
      if(start_trend != 0) break;
   }

   SSMCSwingMark swings[];
   int swing_cnt = 0;
   ArrayResize(swings, MathMax(40, InpMaxHistoryStruct * 3));

   SSMCStructLine slines[];
   int sline_cnt = 0;
   ArrayResize(slines, MathMax(40, InpMaxHistoryStruct * 2));

   SSMCPoiZone broken_zones[];
   int broken_cnt = 0;
   ArrayResize(broken_zones, cap_broken);

   int live_idx = rates_total - 1;

   if(start_trend == 0 || seed_idx < 0 || seed_idx > replay_end)
   {
      g_last_trend      = 0;
      g_last_active_cnt = 0;
      g_last_atr        = 0.0;
      RenderSMCVisuals(cur_bar_t, high[live_idx], low[live_idx],
                       high[live_idx - 1], low[live_idx - 1], close[live_idx],
                       swings, swing_cnt, slines, sline_cnt, broken_zones, broken_cnt,
                       int_swings, int_swing_cnt, int_lines, int_line_cnt, int_broken, int_broken_cnt);
      ChartRedraw(0);
      return rates_total;
   }

   int         trend            = start_trend;
   double      bos_target       = seed_bos;
   double      choch_target     = seed_choch;
   datetime    bos_time         = rates[seed_idx].time;
   datetime    choch_time       = seed_origin_t;
   double      leg_high         = (trend == 1) ? seed_bos   : seed_choch;
   double      leg_low          = (trend == 1) ? seed_choch : seed_bos;
   datetime    ext_time         = rates[seed_idx].time;
   datetime    leg_start_time   = (seed_origin_t > 0) ? seed_origin_t : rates[seed_idx].time;
   bool        idm_valid        = false;
   bool        idm_taken        = false;
   double      idm_level        = 0.0;
   datetime    idm_confirm_time = 0;
   datetime    idm_src_time     = 0;
   SSMCPoiZone zones[64];
   int         zone_cnt         = 0;

   double atr_val = 0.0;
   int atr_start = MathMax(1, seed_idx - atr_p + 1);
   for(int a = atr_start; a <= seed_idx; a++)
      atr_val += MathMax(rates[a].high - rates[a].low,
                 MathMax(MathAbs(rates[a].high - rates[a - 1].close), MathAbs(rates[a].low - rates[a - 1].close)));
   atr_val /= (double)MathMax(1, seed_idx - atr_start + 1);

   if(seed_swing_idx >= 0 && seed_origin_idx >= 0)
   {
      if(start_trend == 1)
      {
         PushStructLine(slines, sline_cnt, rates[seed_swing_idx].time, rates[seed_idx].time, rates[seed_swing_idx].high, true, 1, "BOS");
         PushSwingMark(swings, swing_cnt, rates[seed_swing_idx].time, rates[seed_swing_idx].high, true, "HH");
         PushSwingMark(swings, swing_cnt, rates[seed_origin_idx].time, seed_choch, false, "HL");
         MapSMCLegPOIs(rates, seed_origin_idx, seed_idx, true, atr_val, zones, zone_cnt);
      }
      else
      {
         PushStructLine(slines, sline_cnt, rates[seed_swing_idx].time, rates[seed_idx].time, rates[seed_swing_idx].low, false, 1, "BOS");
         PushSwingMark(swings, swing_cnt, rates[seed_swing_idx].time, rates[seed_swing_idx].low, false, "LL");
         PushSwingMark(swings, swing_cnt, rates[seed_origin_idx].time, seed_choch, true, "LH");
         MapSMCLegPOIs(rates, seed_origin_idx, seed_idx, false, atr_val, zones, zone_cnt);
      }
   }

   int seed_abs = win_start + seed_idx;
   ExtTrendBuf[seed_abs] = (double)trend;
   ExtEventBuf[seed_abs] = (trend == 1) ? 1.0 : -1.0;
   ExtBosBuf[seed_abs]   = bos_target;
   ExtChochBuf[seed_abs] = choch_target;

   for(int i = seed_idx + 1; i <= replay_end; i++)
   {
      int bar_ev = 0;
      StepSMCStructureBarVisual(rates, i, atr_p, idm_m, InpSMCIdmRequirePivot, InpSMCIdmNoInsideBar,
                                trend, bos_target, choch_target, bos_time, choch_time,
                                leg_high, leg_low, ext_time, leg_start_time,
                                atr_val, idm_valid, idm_taken, idm_level, idm_confirm_time, idm_src_time,
                                zones, zone_cnt, broken_zones, broken_cnt, cap_broken,
                                swings, swing_cnt, slines, sline_cnt, bar_ev,
                                int_st, int_broken, int_broken_cnt, int_swings, int_swing_cnt, int_lines, int_line_cnt);

      int abs_i = win_start + i;
      ExtTrendBuf[abs_i] = (double)trend;
      ExtEventBuf[abs_i] = (double)bar_ev;
      ExtIdmBuf[abs_i]   = (idm_valid && !idm_taken && idm_level > 0.0) ? idm_level : EMPTY_VALUE;
      ExtBosBuf[abs_i]   = (bos_target > 0.0) ? bos_target : EMPTY_VALUE;
      ExtChochBuf[abs_i] = (choch_target > 0.0) ? choch_target : EMPTY_VALUE;
   }

   CompactSMCPoiZones(zones, zone_cnt);
   CompactSMCPoiZones(int_st.zones, int_st.zone_cnt);

   g_int_active     = int_st.active;
   g_int_trend      = int_st.trend;
   g_int_aligned    = (int_st.active && int_st.trend != 0 && int_st.trend == trend);
   g_int_bos        = int_st.bos_target;
   g_int_choch      = int_st.choch_target;
   g_int_bos_time   = int_st.bos_time;
   g_int_choch_time = int_st.choch_time;
   g_int_idm_valid  = int_st.idm_valid;
   g_int_idm_taken  = int_st.idm_taken;
   g_int_idm_level  = int_st.idm_level;
   g_int_idm_src_t  = int_st.idm_src_time;
   g_int_active_cnt = int_st.zone_cnt;
   for(int z = 0; z < int_st.zone_cnt; z++)
      g_int_zones[z] = int_st.zones[z];

   g_last_trend      = trend;
   g_last_bos        = bos_target;
   g_last_choch      = choch_target;
   g_last_bos_time   = bos_time;
   g_last_choch_time = choch_time;
   g_last_leg_hi     = leg_high;
   g_last_leg_lo     = leg_low;
   g_last_ext_time   = ext_time;
   g_last_orig_time  = leg_start_time;
   g_last_idm_valid  = idm_valid;
   g_last_idm_taken  = idm_taken;
   g_last_idm_level  = idm_level;
   g_last_idm_src_t  = idm_src_time;
   g_last_atr        = atr_val;
   g_last_active_cnt = zone_cnt;
   for(int z = 0; z < zone_cnt; z++)
      g_active_zones[z] = zones[z];

   ExtTrendBuf[live_idx] = (double)trend;
   ExtEventBuf[live_idx] = 0.0;
   ExtIdmBuf[live_idx]   = (idm_valid && !idm_taken && idm_level > 0.0) ? idm_level : EMPTY_VALUE;
   ExtBosBuf[live_idx]   = (bos_target > 0.0) ? bos_target : EMPTY_VALUE;
   ExtChochBuf[live_idx] = (choch_target > 0.0) ? choch_target : EMPTY_VALUE;

   RenderSMCVisuals(cur_bar_t, high[live_idx], low[live_idx],
                    high[live_idx - 1], low[live_idx - 1], close[live_idx],
                    swings, swing_cnt, slines, sline_cnt, broken_zones, broken_cnt,
                    int_swings, int_swing_cnt, int_lines, int_line_cnt, int_broken, int_broken_cnt);
   ChartRedraw(0);

   return rates_total;
}
//+------------------------------------------------------------------+
