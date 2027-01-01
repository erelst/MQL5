//+------------------------------------------------------------------+
//|                                   MultiRuleAutoTrader.mq5        |
//|                             Copyright 2026, Multi-Symbol Manager |
//|                                  https://github.com/1jehuang/jcode|
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, Multi-Symbol Manager"
#property link      "https://github.com/1jehuang/jcode"
#property version   "3.00"
#property description "Multi-Rule Auto Execution EA on Realtime Reversals with Flexible Price Bounds & Max Orders Control"

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\SymbolInfo.mqh>
#include <Trade\OrderInfo.mqh>

//+------------------------------------------------------------------+
//| GRID: thrust stub + basket exit (in-EA; no Include/ThrustGrid)     |
//+------------------------------------------------------------------+
enum ENUM_TG_THRUST_STATE
{
   TG_THRUST_IDLE = 0,
   TG_THRUST_BUILDING,
   TG_THRUST_MATURE,
   TG_THRUST_EXHAUSTING,
   TG_THRUST_REVERSING
};

enum ENUM_TG_REASON
{
   TG_REASON_NONE = 0,
   TG_REASON_TRAIL_FLOOR,
   TG_REASON_BASKET_TP
};

struct SThrustSnapshot
{
   ENUM_TG_THRUST_STATE state;
   int                  direction;
   int                  strength;
   int                  reversal_score;
   uint                 cause_mask;
   int                  itm_bars;
};

class CThrustEngine
{
private:
   SThrustSnapshot m_snap;
   datetime        m_last_bar;

public:
   CThrustEngine() { ZeroMemory(m_snap); m_last_bar = 0; m_snap.state = TG_THRUST_IDLE; }
   void Reset() { ZeroMemory(m_snap); m_snap.state = TG_THRUST_IDLE; m_last_bar = 0; }
   SThrustSnapshot Snapshot() { return m_snap; }

   bool UpdateOnNewBar(const string sym, const ENUM_TIMEFRAMES ltf, const int htf_bias)
   {
      datetime t = iTime(sym, ltf, 1);
      if(t <= 0 || t == m_last_bar) return false;
      m_last_bar = t;
      MqlRates r[];
      if(CopyRates(sym, ltf, 1, 3, r) < 3) return false;
      ArraySetAsSeries(r, true);
      const double body = MathAbs(r[0].close - r[0].open);
      const int dir = (r[0].close > r[0].open) ? 1 : ((r[0].close < r[0].open) ? -1 : 0);
      int atr_handle = iATR(sym, ltf, 14);
      double atr_buf[];
      double atr = 0.0;
      if(atr_handle != INVALID_HANDLE && CopyBuffer(atr_handle, 0, 1, 1, atr_buf) == 1)
         atr = atr_buf[0];
      if(atr_handle != INVALID_HANDLE) IndicatorRelease(atr_handle);
      m_snap.direction = dir;
      m_snap.itm_bars = (dir != 0) ? m_snap.itm_bars + 1 : 0;
      if(atr > 0.0 && body >= 0.6 * atr) m_snap.cause_mask |= 4u;
      m_snap.strength = (int)MathMin(100.0, (atr > 0.0) ? (body / atr) * 40.0 + m_snap.itm_bars * 5.0 : 10.0);
      if(m_snap.itm_bars >= 4 && m_snap.strength >= 35)
         m_snap.state = TG_THRUST_BUILDING;
      else if(m_snap.itm_bars >= 8)
         m_snap.state = TG_THRUST_MATURE;
      if(dir != 0 && htf_bias != 0 && dir != htf_bias)
      {
         m_snap.reversal_score = (int)MathMin(100, m_snap.reversal_score + 15);
         if(m_snap.reversal_score >= 45) m_snap.state = TG_THRUST_REVERSING;
      }
      else if(m_snap.reversal_score > 0)
         m_snap.reversal_score = MathMax(0, m_snap.reversal_score - 5);
      return true;
   }
};

struct SBasketTrailState
{
   bool   armed;
   double peak_net;
   double floor_net;
};

class CBasketExit
{
private:
   SBasketTrailState m_st;
   double            m_basket_tp;
   double            m_trail_start;
   double            m_base_step;
   double            m_thrust_hold_mult;

public:
   CBasketExit()
   {
      ZeroMemory(m_st);
      m_basket_tp = 5.0;
      m_trail_start = 3.0;
      m_base_step = 1.5;
      m_thrust_hold_mult = 2.5;
   }
   void Configure(const double basket_tp, const double trail_start,
                  const double base_step, const double thrust_hold_mult)
   {
      m_basket_tp = basket_tp;
      m_trail_start = trail_start;
      m_base_step = base_step;
      m_thrust_hold_mult = thrust_hold_mult;
   }
   void Reset() { ZeroMemory(m_st); }
   bool Evaluate(const double net, const SThrustSnapshot &thrust, const int cycle_dir, ENUM_TG_REASON &out_reason)
   {
      out_reason = TG_REASON_NONE;
      if(net >= m_basket_tp && !m_st.armed)
      {
         m_st.armed = true;
         m_st.peak_net = net;
         m_st.floor_net = net - m_base_step;
         return false;
      }
      if(!m_st.armed)
      {
         if(net >= m_trail_start)
         {
            m_st.armed = true;
            m_st.peak_net = net;
            m_st.floor_net = net - m_base_step;
         }
         return false;
      }
      if(net > m_st.peak_net) m_st.peak_net = net;
      double step = m_base_step;
      const bool thrust_ok = (cycle_dir > 0 && thrust.direction > 0 && thrust.state >= TG_THRUST_BUILDING)
                        || (cycle_dir < 0 && thrust.direction < 0 && thrust.state >= TG_THRUST_BUILDING);
      if(thrust_ok && thrust.reversal_score < 45) step *= m_thrust_hold_mult;
      if(thrust.state == TG_THRUST_REVERSING || thrust.reversal_score >= 55) step = m_base_step;
      m_st.floor_net = m_st.peak_net - step;
      if(net <= m_st.floor_net)
      {
         out_reason = (net >= m_basket_tp) ? TG_REASON_BASKET_TP : TG_REASON_TRAIL_FLOOR;
         return true;
      }
      return false;
   }
};

//+------------------------------------------------------------------+
//| GRID basket helpers (in-EA; bound = zone)                          |
//+------------------------------------------------------------------+
struct SGridRuntime
{
   int      layers;
   int      leg_dir;
   double   last_layer_price;
   double   next_lot;
   ulong    cycle_id;
   datetime cooldown_until;
};

double GridStepDist(const string sym, const ENUM_TIMEFRAMES tf, const double atr_mult, const int layer_idx, const double step_expand)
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

double GridBasketNetMoney(const string sym, const ulong magic, const int rule_one_based, const ulong cycle_id)
{
   double net = 0.0;
   const string tag = "MR#" + IntegerToString(rule_one_based);
   const string gtag = (cycle_id > 0) ? ("G" + IntegerToString((int)cycle_id)) : "";
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      if(PositionGetString(POSITION_SYMBOL) != sym) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != magic) continue;
      string cmt = PositionGetString(POSITION_COMMENT);
      if(StringFind(cmt, tag) < 0) continue;
      if(cycle_id > 0 && StringFind(cmt, gtag) < 0) continue;
      net += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   }
   return net;
}

int GridCountLayers(const string sym, const ulong magic, const int rule_one_based, const ulong cycle_id)
{
   int n = 0;
   const string tag = "MR#" + IntegerToString(rule_one_based);
   const string gtag = (cycle_id > 0) ? ("G" + IntegerToString((int)cycle_id)) : "";
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      if(PositionGetString(POSITION_SYMBOL) != sym) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != magic) continue;
      string cmt = PositionGetString(POSITION_COMMENT);
      if(StringFind(cmt, tag) < 0) continue;
      if(cycle_id > 0 && StringFind(cmt, gtag) < 0) continue;
      n++;
   }
   return n;
}


//+------------------------------------------------------------------+
//| ENUMS & STRUCTS                                                  |
//+------------------------------------------------------------------+
enum ENUM_TRADE_DIRECTION
{
   TRADE_DIR_BOTH, // Buy and Sell
   TRADE_DIR_BUY,  // Buy Only
   TRADE_DIR_SELL,     // Sell Only
   TRADE_DIR_DETECTED  // Scan manual pendings
};

enum ENUM_DETECTED_PEND_FILTER
{
   DET_PEND_BOTH = 0,
   DET_PEND_LIMIT,
   DET_PEND_STOP
};

enum ENUM_LOT_MODE
{
   LOT_FIXED,      // Fixed Lot Size
   LOT_RISK_PCT,   // Risk Percentage (% Balance per SL)
   LOT_RISK_MONEY  // Risk Amount in Account Currency (USD, EUR, USC, etc.)
};

enum ENUM_SIGNAL_MODE
{
   SIGNAL_MODE_ANY,   // ANY (OR): Entri jika salah satu sinyal valid
   SIGNAL_MODE_COMBO, // COMBO (AND): Entri jika semua sinyal terpilih valid
   SIGNAL_MODE_GRID    // GRID: basket grid + martingale dalam price bound
};

enum ENUM_TRAIL_BE_MODE
{
   TRAIL_BE_PROXIMITY, // Opsi 1 (Rekomendasi): Berbasis Sisa Jarak ke TP (<= 20% dari Target Awal)
   TRAIL_BE_PROFIT     // Opsi 2: Berbasis Profit Berjalan (>= 1.5x EWMA TR dari Open)
};

enum ENUM_SL_MODE
{
   SL_MODE_ATR_PCT = 0, // ATR Percentage (default 50% ATR)
   SL_MODE_RANGE   = 1, // Range in Pips (Smart Pip Engine)
   SL_MODE_TARGET  = 2, // Exact Price Target (Fixed Level)
   SL_MODE_DYNAMIC = 3  // Average pips: ATR% + RANGE + TARGET (if set)
};

enum ENUM_TP_MODE
{
   TP_MODE_RR     = 0, // Risk:Reward Ratio (Default)
   TP_MODE_TARGET = 1  // Exact Price Target (Fixed Level / Resistance / Support)
};

enum ENUM_START_GUARD_MODE
{
   START_GUARD_TIMER = 0, // Countdown Timer (MM:SS fixed, default 01:00)
   START_GUARD_WIB   = 1  // Schedule Clock (HH:MM:SS WIB / UTC+7)
};

enum ENUM_PARTIAL_MODE
{
   PARTIAL_MONEY      = 0, // Money in Account Currency (Default, 50)
   PARTIAL_REWARD_PCT = 1, // %Reward (% of volume lot)
   PARTIAL_FIXED_LOT  = 2  // Fixed Lot size
};

enum ENUM_RULE_SORT_COL
{
   RULE_SORT_NO,
   RULE_SORT_SYM,
   RULE_SORT_DIR,
   RULE_SORT_LOT,
   RULE_SORT_RR,
   RULE_SORT_TF,
   RULE_SORT_MAX,
   RULE_SORT_MULT,
   RULE_SORT_TP,
   RULE_SORT_DELAY,
   RULE_SORT_PRICE,
   RULE_SORT_TYPE,
   RULE_SORT_STATUS
};

struct AutoTraderRule
{
   string               symbol;
   ENUM_TRADE_DIRECTION direction;
   double               risk_reward_ratio;
   ENUM_TIMEFRAMES      timeframe;
   ENUM_LOT_MODE        lot_mode;
   double               lot_value;
   bool                 enable_trail;      // legacy OR; v16: enable_trail_be|enable_trail_sltp
   bool                 enable_trail_be;
   bool                 enable_trail_sltp;
   bool                 continuation_no_be;   // CONT ON: skip all-positions-BE gate
   bool                 enable_standalone_reject_ks;
   double               detected_trade_tp_target; // pending manual TP -> EA target
   double               trail_max_dist;    // Max Proximity to TP in EWMA TR units (default 1.10)
   double               atr_multiplier;    // Relative Volatility Threshold (default 1.60)
   double               trail_be_rem_dist_pct; // Sisa jarak ke target TP untuk BE (default 0.20)
   double               trail_ext_rem_dist_pct;// Sisa jarak ke target TP untuk TP Extend (default 0.20)
   ENUM_TRAIL_BE_MODE   be_mode;              // BE Mode: TRAIL_BE_PROXIMITY or TRAIL_BE_PROFIT
   double               trail_be_profit_mult; // Multiplier EWMA TR untuk BE Profit (default 1.5)
   string               bull_price_filter; // e.g. "< 1.0850", "<= 1.0820", "4040-4078", "ALL"
   string               bear_price_filter; // e.g. "> 1.0900", ">= 1.0910", "4040-4078", "ALL"
   int                  max_orders;        // 1 = 1x open then paused, 0/-1 = Unlimited
   int                  entry_multiplier;  // Number of positions to open per trigger (1 = 1 order)
   int                  multi_tp;          // Number of TP tiers per entry (1 = single TP / no splitting)
   int                  delay_tf_pct;      // % TF progress delay (0..99%, 30 = default)
   bool                 delay_is_tf_close; // true = wait for TF candle close, false = % TF progress
   bool                 continuation_mode; // true = allow multiple entries in same direction, false = sequential (default false)
   int                  orders_opened_count; // Tracks total opened orders for this rule lifecycle
   bool                 active;
   ENUM_SL_MODE         sl_mode;           // SL Mode: ATR%, RANGE, TARGET
   double               sl_value;          // SL Value (% for ATR, pips for RANGE)
   string               sl_target_buy;     // Exact SL price target for BUY
   string               sl_target_sell;    // Exact SL price target for SELL
   ENUM_TP_MODE         tp_mode;           // TP Mode: RR (Default) or TARGET
   string               tp_target_buy;     // Exact TP price target for BUY
   string               tp_target_sell;    // Exact TP price target for SELL
   // Signal Selection Flags
   bool                 sig_engulfing;     // Strong Engulfing Reversal
   bool                 sig_hammer_ss;     // Strong Hammer (Buy) / Strong Shooting Star (Sell)
   bool                 sig_stoch_ha;      // Stochastic + Heikin Ashi Reversal
   bool                 sig_bound_repeat;  // Bound exit x2 instant re-entry (Any/Combo)
   bool                 sl_reverse_stop;     // Opposite STOP @ SL chain (ExpV2)
   ENUM_SIGNAL_MODE     signal_mode;       // ANY (OR) vs COMBO (AND)
   bool                 allow_m1_fallback; // M1 signal fallback for M5 rules (default true)
   // V11: Start Guard & Partial Close Configuration
   ENUM_START_GUARD_MODE start_guard_mode; // START_GUARD_TIMER (default) vs START_GUARD_WIB
   int                  start_guard_hour;  // WIB hour (0..23)
   int                  start_guard_min;   // Timer minutes (>=0) or WIB minutes (0..59)
   int                  start_guard_sec;   // Seconds (0..59)
   bool                 enable_partial;    // Enable Partial Close
   ENUM_PARTIAL_MODE    partial_mode;      // PARTIAL_MONEY / PARTIAL_REWARD_PCT / PARTIAL_FIXED_LOT
   double               partial_value;     // Partial target value (default 50.0)
   // Runtime State (RAM only - not in .bin)
   datetime             rule_armed_gmt;    // Target UTC time when Timer expires (0 = ready)
   bool                 was_entry_blocked; // Tracks blocked->ready transition for realtime reset
   bool                 buy_loss_lock;     // Continuation OFF: true if last BUY cycle closed at net loss
   double               buy_last_loss_sl;  // SL of last losing BUY cycle (next BUY must be Ask < this)
   bool                 sell_loss_lock;    // Continuation OFF: true if last SELL cycle closed at net loss
   double               sell_last_loss_sl; // SL of last losing SELL cycle (next SELL must be Bid > this)
   bool                 seq_cycle_active;  // Tracks active sequential cycle for Multi-TP net profit eval
   ENUM_POSITION_TYPE   seq_cycle_dir;     // Direction of active sequential cycle
   double               seq_cycle_sl;      // SL reference of active sequential cycle
   ulong                seq_cycle_tickets[16]; // Position tickets belonging to active sequential cycle
   int                  seq_cycle_ticket_cnt;
   bool                 sl_rev_chain;
   double               sl_rev_base_lot;
   double               sl_rev_1r_money;
   ulong                sl_rev_cycle_id;
   double               sl_rev_cycle_pnl;
   double               sl_rev_lot_ref;    // lot kaki terakhir -> kali berikutnya x mult
   double               sl_rev_sl_dist;    // jarak harga |entry-SL| entri EA awal
   double               sl_rev_tp_dist;    // jarak harga |entry-TP| entri EA awal (0 jika tanpa TP)
   bool                 sl_rev_user_halt;    // user hapus pending REV: jangan pasang lagi
   datetime             bull_bound_entered_time; // When price was inside bull bound
   datetime             bear_bound_entered_time; // When price was inside bear bound
   datetime             bull_bound_exit_time;    // When price left bull bound (starts 1.5x TF grace)
   datetime             bear_bound_exit_time;    // When price left bear bound (starts 1.5x TF grace)
   int                  br_buy_half;
   int                  br_sell_half;
   double               br_buy_kali;
   double               br_sell_kali;
   bool                 br_buy_was_in;
   bool                 br_sell_was_in;
   datetime             br_buy_count_bar;
   datetime             br_sell_count_bar;
   datetime             last_bull_bar[2];        // [0]=own TF, [1]=M1 fallback (M5 rules only)
   datetime             last_bear_bar[2];
   datetime             bull_last_checked_bar[2];// TF Close check per signal TF
   datetime             bear_last_checked_bar[2];
   // V12: Detected Mode (parent scanner / child from manual pending)
   bool                 detected_mode;
   int                  detected_parent_idx;     // -1 = not a child
   ulong                detected_source_id;      // manual order ticket (dedup)
   ulong                detected_marker_ticket;
   double               detected_range_width;
   bool                 detected_has_range;
   bool                 detected_range_high_side;
   ENUM_ORDER_TYPE      detected_marker_type;
   double               detected_anchor_price;
   double               detected_bound_anchor;     // gate bound (drag TP penanda); fallback anchor
   double               detected_marker_watch_open;
   double               detected_marker_watch_sl;
   double               detected_marker_watch_tp;
   double               detected_marker_price;
   bool                 detected_race_winner; // child: only winner trades / has penanda
   // GRID mode (persisted v15)
   int                  grid_max_layers;
   double               grid_lot_mult;
   double               grid_step_atr_mult;
   double               grid_step_expand;
   double               grid_basket_tp_money;
   double               grid_trail_start_money;
   double               grid_trail_step_money;
   double               grid_thrust_hold_mult;
   double               grid_emergency_sl_money;
   int                  grid_cut_reversal_score;
   int                  grid_block_layer_score;
   bool                 grid_allow_counter;
};


struct SPositionTracking
{
   ulong    ticket;
   string   symbol;
   ENUM_TIMEFRAMES timeframe;
   ulong    cycle_id;          // Groups positions opened together (Multi-TP / Entry Mult)
   bool     enable_trail;
   bool     enable_trail_be;
   bool     enable_trail_sltp;
   bool     enable_partial;    // Whether Partial Close runs for this position
   ENUM_PARTIAL_MODE partial_mode; // Money / %Reward / Fixed Lot
   double   partial_value;     // Partial close target value
   bool     partial_done;      // Guard: partial close runs at most once per cycle
   double   initial_volume;    // Opening lot size snapshot
   double   initial_risk_money;// Estimated initial risk in account currency (for 1R trigger)
   double   initial_atr100;
   double   initial_tp_dist;
   double   prev_tp_level;
   int      trail_cycle;
   double   trail_max_dist;
   double   atr_multiplier;
   double   trail_be_rem_dist_pct; // Remaining target ratio for BE lock (default 0.20)
   double   trail_ext_rem_dist_pct;// Remaining target ratio for TP Extend (default 0.20)
   ENUM_TRAIL_BE_MODE be_mode;        // Trail BE Mode (Proximity vs Profit)
   double   trail_be_profit_mult;  // Multiplier EWMA TR untuk BE Profit (default 1.5)
   double   initial_ewma_tr;       // Snapshot EWMA TR saat order dibuka / tracking dimulai
   double   initial_sl_dist;       // Snapshot jarak SL awal untuk fallback jika TP=0
   bool     be_applied;       // Track if BE has already been locked
   datetime manual_disarm_time; // Cooldown timestamp jika trader menggeser manual SL kembali ke area rugi
   datetime extend_bar_time;    // Timestamp open bar saat TP di-extend (untuk Decaying Target)
   datetime last_decay_bar_time;// Timestamp bar terakhir saat TP decay diaplikasikan
   datetime last_killswitch_bar_time; // Timestamp bar terakhir saat killswitch dievaluasi
   bool     active;
};

//+------------------------------------------------------------------+
//| INPUTS                                                           |
//+------------------------------------------------------------------+
input group "=== DEFAULT NEW RULE SETTINGS ==="
input ENUM_TRADE_DIRECTION InpTradeDirection   = TRADE_DIR_BOTH; // Default Direction
input double               InpRiskRewardRatio  = 2.0;            // Default RR Ratio (1:RR)
input int                  InpMaxOrders        = 1;              // Default Max Orders (1 = 1x open then paused, 0 = Unlimited)
input int                  InpEntryMultiplier  = 1;              // Default Entri Multiplier (Multi-Position per Trigger)
input int                  InpMultiTP          = 2;              // Default Multi TP (Tiered Take Profit per entry; 1 = single TP, 2 = default)
input bool                 InpContinuationMode = false;          // Default Continuation Mode (false = Sequential, true = Continuation)
input int                  InpDelayTFPct       = 30;             // Default Entry Delay (% TF Progress, 0..99)
input bool                 InpDelayIsTfClose   = false;          // Default Entry Delay Mode (false = % TF Progress, true = TF Close)
input ENUM_START_GUARD_MODE InpStartGuardMode  = START_GUARD_TIMER; // Default Start Guard Mode (Timer vs WIB Clock)
input int                  InpStartGuardHour   = 0;              // Default Start Guard Hour (WIB 0..23)
input int                  InpStartGuardMin    = 1;              // Default Start Guard Minutes (Timer: 1m)
input int                  InpStartGuardSec    = 0;              // Default Start Guard Seconds (0..59)
input int                  InpSlippage         = 10;             // Max Slippage (Points)
input ulong                InpMagicNumber      = 882201;         // Magic Number

input group "=== SIGNALS & COMBO CONFIGURATION ==="
input bool                 InpDefaultSigEng    = true;           // Default Enable Engulfing Reversal
input bool                 InpDefaultSigHmrSS  = true;           // Default Enable Hammer/Shooting Star
input bool                 InpDefaultSigStochHA= true;           // Default Enable Stoch + Heikin Ashi
input bool                 InpDefaultSigBoundRepeat = true;       // Default Bound exit x2 re-entry
input ENUM_SIGNAL_MODE     InpDefaultSigMode   = SIGNAL_MODE_ANY;// Default Signal Mode (ANY/COMBO/GRID)

input group "=== GRID BASKET (mode GRID) ==="
input int                  InpGridMaxLayers    = 8;              // Max grid layers per cycle
input double               InpGridLotMult      = 1.40;           // Lot multiplier per layer
input double               InpGridStepAtrMult  = 1.00;           // Grid step = ATR(14) x mult
input double               InpGridStepExpand   = 1.15;           // Step expansion per layer
input double               InpGridBasketTpMoney= 15.0;           // Basket TP (account currency)
input double               InpGridTrailStart   = 8.0;            // Basket trail arm (money)
input double               InpGridTrailStep    = 4.0;            // Basket trail floor step
input double               InpGridThrustHoldMult= 2.5;           // Widen trail when thrust OK
input double               InpGridEmergencySl  = 0.0;            // Basket SL money (0=off)
input int                  InpGridCutReversal  = 55;             // Cut basket reversal score
input int                  InpGridBlockLayer   = 45;             // Block new layer reversal score
input bool                 InpGridAllowCounter = true;           // Allow counter leg (thesis baru)

input group "=== STOP LOSS & TAKE PROFIT SETTINGS ==="
input ENUM_SL_MODE         InpDefaultSLMode    = SL_MODE_ATR_PCT; // Default Stop Loss Mode
input double               InpDefaultSLVal     = 50.0;            // Default SL Value (50% ATR or 15 Pips)
input ENUM_TP_MODE         InpDefaultTPMode    = TP_MODE_RR;      // Default Take Profit Mode

input group "=== AUTO TRAIL SL & TP (EWMA TR ENGINE) ==="
input bool                 InpEnableTrail      = true;           // Default Enable Trail SL & TP
input ENUM_TRAIL_BE_MODE   InpTrailBEMode      = TRAIL_BE_PROXIMITY; // Default Trail BE Mode
input double               InpTrailBEProfitMult= 1.5;            // Default Trail BE Profit Multiplier (x EWMA TR)
input double               InpTrailBERemDistPct= 0.20;           // Default Trail BE Remaining TP Distance Ratio (0.20 = 20%)
input double               InpTrailExtRemDistPct= 0.20;          // Default TP Extension Remaining TP Distance Ratio (0.20 = 20%)
input double               InpMaxDistATR       = 1.10;           // Default Max Proximity to TP (in EWMA TR units)
input double               InpRelVolThreshold  = 1.25;           // Default RelVol Threshold (>= 1.25x)
input double               InpEWMALambda       = 0.90;           // EWMA TR Lambda Decay (0.88 - 0.92)
input int                  InpEWMABars         = 30;             // EWMA TR Baseline Bars
input double               InpExtendFactor     = 0.70;           // TP Extension Factor (excess * ATR * factor)
input double               InpMaxExtendATR     = 1.80;           // Max TP Extension (in ATR units)
input int                  InpExtendDecayBars  = 4;              // Max Bars Before TP Decay (0 = Disabled, 3..5 recommended)
input bool                 InpEnablePostExtendKillSwitch = true; // Enable Rejection Kill-Switch (Bar Close Reversal Exit)

input group "=== STOCHASTIC & HEIKIN ASHI ==="
input int                  InpStochLength      = 14;             // Stochastic Length
input int                  InpStochK           = 1;              // %K Smoothing
input int                  InpStochD           = 3;              // %D Smoothing
input double               InpStochOB          = 80.0;           // Overbought Level
input double               InpStochOS          = 20.0;           // Oversold Level

input group "=== NOTIFICATIONS & ALERTS ==="
input bool                 InpPushNotifyOpen    = true;           // Push: position opened
input bool                 InpPushNotifySL      = false;          // Push: SL hit
input bool                 InpPushNotifyTP      = true;           // Push: TP hit
input bool                 InpPushNotifyPartial = true;           // Push: partial close
input bool                 InpEnablePushAlerts = true;           // Master: allow SendNotification
input bool                 InpEnableSoundAlerts= true;           // Enable Terminal / Sound Alerts

input group "=== MONEY MANAGEMENT ==="
input ENUM_LOT_MODE        InpLotMode          = LOT_RISK_PCT;   // Default Lot Mode
input double               InpFixedLot         = 0.01;           // Default Fixed Lot Size
input double               InpRiskPercent      = 1.0;            // Default Risk Percent (% Balance)
input double               InpRiskMoney        = 30.0;           // Default Risk Amount in Account Currency
input bool                 InpEnablePartial    = true;           // Default Enable Partial Close
input ENUM_PARTIAL_MODE    InpPartialMode      = PARTIAL_MONEY;  // Default Partial Close Mode
input double               InpPartialValue     = 50.0;           // Default Partial Close Value (50 Money / %Reward / Fixed Lot)

input group "=== SL REVERSE STOP (ExpV2-style) ==="
input bool                 InpSlReverseStopOn   = true;           // Place opposite STOP at position SL on entry
input double               InpSlReverseRiskMult = 1.5;            // Reverse stop size x initial entry risk (lot / % / money)

input group "=== DETECTED PRE-CLOSE (anti-gap) ==="
input bool                 InpDetPreclosePurgeOn  = true;         // Hapus penanda+child idle sebelum tutup sesi
input int                  InpDetPrecloseLeadMin  = 60;           // Menit sebelum tutup sesi trade simbol

input group "=== ATR & BODY SETTINGS ==="
input ENUM_TIMEFRAMES      InpTimeframe        = PERIOD_M5;      // Default Timeframe (5 = M5)
input int                  InpATRPeriod        = 14;             // ATR Period for 50% calculation
input double               InpBodyRatioMult    = 1.0;            // Min Body Ratio vs Previous Candle

// UI Colors
#define CLR_CANVAS_BG       C'0,0,0'
#define CLR_PANEL_BG        C'8,10,14'
#define CLR_CARD_BG         C'16,19,27'
#define CLR_CARD_ALT        C'20,25,36'
#define CLR_BORDER_HARD     C'42,55,82'
#define CLR_BORDER_SOFT     C'28,36,54'
#define CLR_TEXT_PURE       C'255,255,255'
#define CLR_TEXT_MED        C'180,198,231'
#define CLR_CYAN_NEON       C'0,229,255'
#define CLR_BULL_NEON       C'0,230,118'
#define CLR_BEAR_NEON       C'255,46,77'
#define CLR_GOLD_NEON       C'255,179,0'
#define CLR_TAB_ACTIVE_BG   C'34,21,8'
#define CLR_POWER_ON_BG     C'8,34,18'
#define CLR_POWER_OFF_BG    C'34,8,18'
#define CLR_ROW_SELECTED    C'20,38,60'

//+------------------------------------------------------------------+
//| GLOBALS & DYNAMIC STATE                                          |
//+------------------------------------------------------------------+
CTrade               m_trade;
COrderInfo             m_order;
CPositionInfo        m_position;
CSymbolInfo          m_symbol_info;

string               g_prefix = "EAT_";
bool                 g_master_power_enabled = true;
ulong                g_detected_deferred_purge_sid = 0;

// Active Form & Preview States (Persistent across rule additions)
string               g_form_sym         = _Symbol;
ENUM_TRADE_DIRECTION g_form_direction   = TRADE_DIR_BOTH;
double               g_form_rr          = 2.00;
ENUM_TIMEFRAMES      g_form_tf          = PERIOD_M5;
ENUM_LOT_MODE        g_form_lot_mode    = LOT_RISK_PCT;
double               g_form_lot_val     = 1.0;
ENUM_SL_MODE         g_form_sl_mode     = SL_MODE_ATR_PCT;
double               g_form_sl_val      = 50.0;
string               g_form_sl_target_buy = "";
string               g_form_sl_target_sell= "";
ENUM_TP_MODE         g_form_tp_mode       = TP_MODE_RR;
string               g_form_tp_target_buy = "";
string               g_form_tp_target_sell= "";
bool                 g_form_trail_be_on = true;
bool                 g_form_trail_sltp_on = true;
bool                 g_form_trail_on    = true; // mirror: be||sltp for legacy UI readers
bool                 g_form_standalone_reject_ks = false;
int                  g_form_cont_mode     = 0; // 0=OFF 1=CONT ON 2=CONT NoBE
bool                 g_push_notify_open = true;
bool                 g_push_notify_sl   = false;
bool                 g_push_notify_tp   = true;
bool                 g_push_notify_partial = true;
double               g_form_trail_dist  = 1.10; // Max Proximity in EWMA TR units
double               g_form_atr_mult    = 1.25; // RelVol Threshold
double               g_form_be_dist_pct = 20.0; // Sisa Jarak TP % untuk BE (default 20%)
double               g_form_ext_dist_pct= 20.0; // Sisa Jarak TP % untuk TP Extend (default 20%)
ENUM_TRAIL_BE_MODE   g_form_be_mode     = TRAIL_BE_PROXIMITY;
double               g_form_be_profit_mult = 1.5; // Multiplier EWMA TR untuk BE Profit
bool                 g_form_m1_fallback = true; // M1 fallback for M5 timeframe rules
int                  g_form_max_orders  = 1;
int                  g_form_entry_mult  = 1;
int                  g_form_multi_tp   = 2;     // Default Multi TP = 2
bool                 g_form_continuation= false; // Default Continuation = OFF
int                  g_form_delay_pct   = 30; // % TF progress delay (0..99)
bool                 g_form_delay_close = false;
ENUM_START_GUARD_MODE g_form_sg_mode    = START_GUARD_TIMER;
int                  g_form_sg_hour     = 0;
int                  g_form_sg_min      = 1;
int                  g_form_sg_sec      = 0;
bool                 g_form_partial_on  = true;
ENUM_PARTIAL_MODE    g_form_partial_mode= PARTIAL_MONEY;
double               g_form_partial_val = 50.0;
ulong                g_next_cycle_id    = 1;
bool                 g_form_sig_eng     = true;
bool                 g_form_sig_hmr     = true;
bool                 g_form_sig_stoch   = true;
bool                 g_form_sig_bound   = true;
bool                 g_form_sl_reverse  = true;  // SL-REV chain toggle (default from input)
static bool          g_sl_rev_internal_cancel = false;
static ulong         g_sl_rev_pos_watch_ticket = 0;
static double        g_sl_rev_pos_watch_sl = 0.0;

ENUM_SIGNAL_MODE     g_form_sig_mode    = SIGNAL_MODE_ANY;
string               g_form_bmax        = "ALL";
string               g_form_smin        = "ALL";
int                  g_form_det_pend      = DET_PEND_BOTH;
int                  g_form_tab           = 0; // 0=TRADE(+lot/cycle) 1=SIGNAL 2=EXIT

// GRID form mirrors
int                  g_form_grid_max_layers = 8;
double               g_form_grid_lot_mult   = 1.40;
double               g_form_grid_step_atr   = 1.00;
double               g_form_grid_step_exp   = 1.15;
double               g_form_grid_basket_tp  = 15.0;
double               g_form_grid_trail_start= 8.0;
double               g_form_grid_trail_step = 4.0;
double               g_form_grid_thrust_mult= 2.5;
double               g_form_grid_emerg_sl   = 0.0;
int                  g_form_grid_cut_rev    = 55;
int                  g_form_grid_block_rev  = 45;
bool                 g_form_grid_counter    = true;

SGridRuntime         g_grid_rt[];
CThrustEngine        g_grid_thrust[];
CBasketExit          g_grid_bexit[];

int                  g_selected_rule_idx = 0;
int                  g_editing_rule_idx  = -1; // -1 = Add mode, >=0 = Edit mode
int                  g_rules_page        = 0;
const int            RULES_PER_PAGE      = 5;

ENUM_RULE_SORT_COL   g_sort_col          = RULE_SORT_NO;
bool                 g_sort_asc          = true;

AutoTraderRule       g_rules[];
SPositionTracking    g_tracking_list[];

// Forward declarations
void ComputeFormDeckLayout(const int upper_y, int &deck_h, int &row_i_y, int &table_y, int &win_h);
void CreateDashboardUI();
void UpdateDashboardUI();
void UpdatePreviewTerminalBox();
void DestroyDashboardUI();
void RenderTableHeaders(int root_x, int table_y);
void GetSortedRuleIndices(int &indices[]);
int  CompareRules(int a, int b);

void MigRulesV16TrailCont()
{
   int n = ArraySize(g_rules);
   for(int i = 0; i < n; i++)
   {
      if(!g_rules[i].enable_trail_be && !g_rules[i].enable_trail_sltp)
      {
         g_rules[i].enable_trail_be  = g_rules[i].enable_trail;
         g_rules[i].enable_trail_sltp = g_rules[i].enable_trail;
      }
      RuleSyncLegacyTrailFlag(g_rules[i]);
      if(IsDetectedParentRule(i) && g_rules[i].continuation_mode)
         g_rules[i].continuation_no_be = true;
      if(!IsDetectedParentRule(i) && !IsDetectedChildRule(i))
      {
         if(!g_rules[i].continuation_mode)
            g_rules[i].continuation_no_be = false;
         else if(g_rules[i].continuation_no_be)
            g_rules[i].continuation_no_be = false;
      }
      if(IsDetectedParentRule(i) && !g_rules[i].enable_trail)
      {
         g_rules[i].enable_trail_be = false;
         g_rules[i].enable_trail_sltp = false;
         g_rules[i].enable_standalone_reject_ks = false;
      }
   }
   g_push_notify_open = InpPushNotifyOpen;
   g_push_notify_sl = InpPushNotifySL;
   g_push_notify_tp = InpPushNotifyTP;
   g_push_notify_partial = InpPushNotifyPartial;
}

void SaveStateToFile();
void LoadStateFromFile();
void ProcessAutoTrailSLTP();
void ProcessPartialClose();
void NormalizeTimerMinSec(int &min_val, int &sec_val);
void NormalizeWibClockHMS(int &hour_val, int &min_val, int &sec_val);
void ArmRuleStartGuard(AutoTraderRule &rule);
bool IsRuleStartGuardReady(const AutoTraderRule &rule);
bool AreAllOpenPositionsAtBE(const string sym);
void ResetRuleRealtimeState(const int r, const ENUM_TIMEFRAMES &cand_tf[], const int cand_total);
void EvaluateClosedSeqCycle(const int r);
bool HasPositionPartialCloseHistory(const ulong pos_id);
double ComputeMoneyForPriceDist(const string sym, const double price_dist, const double volume);
string GetPositionTierTag(ulong ticket, string sym, ulong magic, ENUM_POSITION_TYPE ptype, double cur_tp);
string GetShortSignalCode(string sig_name);
string FormatEntryBrokerComment(int rule_no, string sig_code, int tier_idx, int total_tiers, ENUM_SL_MODE sl_mode, double sl_pips, ENUM_TP_MODE tp_mode, double tp_ratio, double tp_pips);
double GetMaxAffordableLot(const string sym, const ENUM_ORDER_TYPE order_type, const double price, const double requested_lot, const double assumed_free_margin = -1.0);
void SlReverseCancelForRule(const int r, const string sym);
void SlReverseEndChain(const int r, const string sym);
bool SlReverseRuleEligible(const int r);
void SlReversePlaceOpposite(const int r, const string sym, const ENUM_POSITION_TYPE entry_dir,
                            const double sl_price, const ulong cycle_id);
void SlReverseTryPlaceAfterEntry(const int r, const string sym, const ENUM_POSITION_TYPE entry_dir,
                                 const double sl_price, const double entry_price, const double entry_lot_sum,
                                 const double tp_price, const ulong cycle_id);
void SlReverseOnTradeDeal(const ulong deal_ticket);
void SlReverseOnOrderDelete(const ulong order_ticket);
void SlReverseOnPositionUpdate(const ulong position_ticket);
void SlReversePurgeAllOrphans();
void SlReverseTryFinishChainFromExit(const int r, const string sym, const long deal_reason);
void DetectedOnMarkerOrderUpdate(const ulong order_ticket);
void DetectedMarkerSyncWatch(const int child_idx);
void ScaleMultiOrderLotsForMargin(const string sym, const ENUM_ORDER_TYPE order_type, const double price, double &plan_lot[], const int &plan_ent[], const int plan_cnt);
string FormatEntryNotificationMsg(string ptype_str, string sym, ENUM_TIMEFRAMES tf, int rule_no, string sig_code, int tier_idx, int total_tiers, ulong tkt, double lot, double entry_p, double sl_p, double sl_pips, ENUM_SL_MODE sl_mode, double tp_p, double tp_pips, ENUM_TP_MODE tp_mode, double tp_ratio, datetime bar_time, double orig_lot = 0.0);
void RegisterPositionTracking(ulong ticket, string sym, ENUM_TIMEFRAMES tf, double atr100, double open_p, double tp_p, double trail_dist, double atr_mult, double be_rem_dist_pct, double ext_rem_dist_pct, ENUM_TRAIL_BE_MODE be_mode = TRAIL_BE_PROXIMITY, double be_profit_mult = 1.5, ulong cycle_id = 0, bool enable_trail = true, bool enable_trail_be = true, bool enable_trail_sltp = true, bool enable_partial = false, ENUM_PARTIAL_MODE partial_mode = PARTIAL_MONEY, double partial_value = 50.0);
ulong ResolvePositionTicket(ulong order_ticket, ulong deal_ticket, string sym);
void AdoptOpenEAPositions();

void MigrateDetectedDirectionRules()
{
   for(int i = 0; i < ArraySize(g_rules); i++)
   {
      if(g_rules[i].detected_parent_idx >= 0)
      {
         g_rules[i].detected_mode = false;
         continue;
      }
      if(g_rules[i].direction == TRADE_DIR_DETECTED)
         g_rules[i].detected_mode = true;
      if(g_rules[i].detected_mode && g_rules[i].direction != TRADE_DIR_DETECTED)
         g_rules[i].direction = TRADE_DIR_DETECTED;
      if(g_rules[i].detected_mode || g_rules[i].direction == TRADE_DIR_DETECTED)
      {
         g_rules[i].detected_parent_idx = -1;
         if(StringFind(g_rules[i].bull_price_filter, "DET:") != 0)
         {
            string det_tok = "DET:LS";
            g_rules[i].bull_price_filter = det_tok;
            g_rules[i].bear_price_filter = det_tok;
         }
      }
      else
      {
         // Rule non-Detected tidak boleh menyimpan token DET:*: EvaluatePriceFilter
         // menolaknya, sehingga rule akan diam dan tidak pernah membuka posisi.
         string bu = g_rules[i].bull_price_filter;
         string su = g_rules[i].bear_price_filter;
         StringToUpper(bu);
         StringToUpper(su);
         bool fixed = false;
         if(StringFind(bu, "DET:") == 0) { g_rules[i].bull_price_filter = "ALL"; fixed = true; }
         if(StringFind(su, "DET:") == 0) { g_rules[i].bear_price_filter = "ALL"; fixed = true; }
         if(fixed)
            PrintFormat("MultiRule: rule #%d bound token DET:* di arah non-Detected direset ke ALL", i + 1);
      }
   }
}

void ProcessDetectedModeEngine();
void DetectedRemoveParentAndChildren(const int parent_idx);
void DetectedRemoveChildRule(const int child_idx);
void DetectedRunDeferredPurge();
void DetectedRefreshMarkerPending(const int child_idx);
void DetectedSyncChildrenConfigFromParent(const int parent_idx, const bool respect_bound_gate = false);
bool DetectedChildBoundOrGraceActive(const int child_idx);
void DetectedRefreshAllMarkersOnReattach();
void DetectedSyncAllChildrenOnReattach();
void DetectedSyncAllMarkerWatchesOnReattach();
void DetectedPreclosePurgeIdleChildren();
string SignalModeLabel(const ENUM_SIGNAL_MODE mode);
string FindExactOrMarketWatchSymbol(string input_sym);
bool EvaluatePriceFilter(double price, string filter_str);
bool BoundGraceStateActive(const int rule_idx);
double ParseDoubleClean(string text);
string FormatFloatClean(double val, int max_dec = 2);
string FormatRR(double rr);
double GetSmartPipSize(const string sym);
double ComputeStopLossPrice(const string sym, const ENUM_TIMEFRAMES tf, const ENUM_POSITION_TYPE ptype, const double anchor_price, const double entry_price, const double spread, const int digits, const ENUM_SL_MODE sl_mode, const double sl_val, const string sl_tgt_b, const string sl_tgt_s, const int rule_idx);
double ComputeTakeProfitPrice(const string sym, const ENUM_TIMEFRAMES tf, const ENUM_POSITION_TYPE ptype, const double entry_price, const double sl_price, const double spread, const int digits, const ENUM_TP_MODE tp_mode, const double rr_ratio, const string tp_tgt_b, const string tp_tgt_s, const int rule_idx = -1);
double GetTrueRange(const string sym, const ENUM_TIMEFRAMES tf, int shift = 0);
double GetEWMA_TR(const string sym, const ENUM_TIMEFRAMES tf, int barsToUse = 30, double lambda = 0.90);
bool CheckAndExtendTP(ulong ticket, double relVolThreshold, double maxDistATR, double extendFactor, double maxExtendATR, double lambda);
bool IsStrongHammer(const string sym, const ENUM_TIMEFRAMES tf, const int shift, double &out_low, double &out_cur_price);
bool IsStrongShootingStar(const string sym, const ENUM_TIMEFRAMES tf, const int shift, double &out_high, double &out_cur_price);
bool CheckStochHA(const string sym, const ENUM_TIMEFRAMES tf, const int shift, bool check_buy);

//+------------------------------------------------------------------+
//| CLEAN STRING & NUMERIC PARSING / FORMATTING HELPERS              |
//+------------------------------------------------------------------+
double ParseDoubleClean(string text)
{
   StringReplace(text, ",", ".");
   StringTrimLeft(text);
   StringTrimRight(text);
   return StringToDouble(text);
}

string FormatFloatClean(double val, int max_dec = 2)
{
   if(max_dec <= 1) return DoubleToString(val, 1);
   double rounded2 = MathRound(val * 100.0) / 100.0;
   double rounded1 = MathRound(val * 10.0) / 10.0;
   if(MathAbs(rounded2 - rounded1) > 0.001)
      return DoubleToString(val, 2);
   return DoubleToString(val, 1);
}

string FormatRR(double rr)
{
   if(rr <= 0) return "1:2.0";
   double rounded2 = MathRound(rr * 100.0) / 100.0;
   double rounded1 = MathRound(rr * 10.0) / 10.0;
   if(MathAbs(rounded2 - rounded1) > 0.001)
      return StringFormat("1:%.2f", rr);
   return StringFormat("1:%.1f", rr);
}

//+------------------------------------------------------------------+
//| UNIVERSAL SMART PIP ENGINE                                       |
//| Mengenali ukuran 1 pip pada Forex, Gold, Indeks, Crypto, dll.    |
//+------------------------------------------------------------------+
double GetSmartPipSize(const string sym)
{
   int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(pt <= 0) pt = 0.00001;
   
   string s_upper = sym;
   StringToUpper(s_upper);
   
   // 1. Gold & Precious Metals (XAU, GOLD, XAG)
   // Standar pasar emas dunia: 1 pip = $0.10 (10 cents)
   if(StringFind(s_upper, "XAU") >= 0 || StringFind(s_upper, "GOLD") >= 0)
   {
      return 0.10;
   }
   if(StringFind(s_upper, "XAG") >= 0 || StringFind(s_upper, "SILVER") >= 0)
   {
      return 0.01;
   }
   
   // 2. Indices & Commodities (US30, NAS100, SPX, GER40, DAX, OIL, dll.)
   // 1 pip = 1.0 index point
   if(StringFind(s_upper, "US30") >= 0 || StringFind(s_upper, "NAS") >= 0 || 
      StringFind(s_upper, "SPX") >= 0  || StringFind(s_upper, "GER") >= 0 || 
      StringFind(s_upper, "DAX") >= 0  || StringFind(s_upper, "DOW") >= 0 ||
      StringFind(s_upper, "OIL") >= 0  || StringFind(s_upper, "WTI") >= 0 ||
      StringFind(s_upper, "BRENT") >= 0)
   {
      if(digits <= 2) return 1.0;
      return (digits == 0) ? 1.0 : (pt * 100.0);
   }
   
   // 3. Crypto (BTC, ETH, dll.)
   if(StringFind(s_upper, "BTC") >= 0 || StringFind(s_upper, "ETH") >= 0)
   {
      if(digits <= 2) return 1.0;
      return pt * 100.0;
   }
   
   // 4. Standard Forex Currency Pairs
   // 5 digit (cth: EURUSD 1.08520) atau 3 digit JPY (cth: USDJPY 152.345): 1 Pip = 10 * Point
   if(digits == 3 || digits == 5)
   {
      return pt * 10.0;
   }
   // 4 digit atau 2 digit broker lama: 1 Pip = 1 * Point
   if(digits == 4 || digits == 2)
   {
      return pt * 1.0;
   }
   
   if(digits >= 4) return pt * 10.0;
   return pt;
}

//+------------------------------------------------------------------+
//| COMPUTE STOP LOSS PRICE ACROSS 3 SL MODES                        |
//| ATR% (Dinamis), RANGE (Smart Pip), TARGET (Exact + Safe Fallback)|
//+------------------------------------------------------------------+
double ComputeStopLossPrice(const string sym, const ENUM_TIMEFRAMES tf, const ENUM_POSITION_TYPE ptype,
                            const double anchor_price, const double entry_price, const double spread,
                            const int digits, const ENUM_SL_MODE sl_mode, const double sl_val,
                            const string sl_tgt_b, const string sl_tgt_s, const int rule_idx)
{
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(pt <= 0) pt = 0.00001;
   
   // 1. SL MODE: ATR%
   if(sl_mode == SL_MODE_ATR_PCT)
   {
      double pct = (sl_val > 0) ? (sl_val / 100.0) : 0.50;
      double full_atr = CalculateATR100(sym, AtrBaseTF(tf), InpATRPeriod);
      double buffer = full_atr * pct;
      if(ptype == POSITION_TYPE_BUY)
         return NormalizeDouble(anchor_price - buffer, digits);
      else
         return NormalizeDouble(anchor_price + buffer + spread, digits);
   }
   
   // 2. SL MODE: RANGE (Smart Pip Engine)
   if(sl_mode == SL_MODE_RANGE)
   {
      double pips = (sl_val > 0) ? sl_val : 15.0;
      double pip_size = GetSmartPipSize(sym);
      double buffer = pips * pip_size;
      long stops_level = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
      double min_stop_dist = stops_level * pt + spread + (2.0 * pt);
      if(buffer < min_stop_dist) buffer = min_stop_dist;
      if(ptype == POSITION_TYPE_BUY)
         return NormalizeDouble(entry_price - buffer, digits);
      else
         return NormalizeDouble(entry_price + buffer, digits);
   }
   
   // 3. SL MODE: TARGET (Exact Price Target dengan Automatic Lowest Safe Broker Fallback)
   if(sl_mode == SL_MODE_TARGET)
   {
      long stops_level = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
      double min_stop_dist = stops_level * pt + spread + (2.0 * pt);
      
      if(ptype == POSITION_TYPE_BUY)
      {
         double tgt_price = ParseDoubleClean(sl_tgt_b);
         // Target sah jika diisi > 0 dan posisinya berada di bawah harga entri (Ask)
         if(tgt_price > 0 && entry_price > tgt_price)
         {
            return NormalizeDouble(tgt_price, digits);
         }
         // Fallback otomatis jika terlewati / invalid: ambil batas SL aman terendah
         double safe_sl = (entry_price - spread) - min_stop_dist; // bid - min_stop_dist
         if(anchor_price > 0 && (anchor_price - (2.0 * pt)) < safe_sl)
            safe_sl = anchor_price - (2.0 * pt);
         double final_sl = NormalizeDouble(safe_sl, digits);
         PrintFormat("[SL TARGET FALLBACK] %s BUY Rule #%d: Entry=%.5f telah melewati SL Target (%.5f). Fallback ke SL aman terendah: %.5f",
                     sym, rule_idx + 1, entry_price, tgt_price, final_sl);
         return final_sl;
      }
      else // SELL
      {
         double tgt_price = ParseDoubleClean(sl_tgt_s);
         // Target sah jika diisi > 0 dan posisinya berada di atas harga entri (Bid)
         if(tgt_price > 0 && entry_price < tgt_price)
         {
            return NormalizeDouble(tgt_price, digits);
         }
         // Fallback otomatis jika terlewati / invalid: ambil batas SL aman terendah
         double safe_sl = (entry_price + spread) + min_stop_dist; // ask + min_stop_dist
         if(anchor_price > 0 && (anchor_price + spread + (2.0 * pt)) > safe_sl)
            safe_sl = anchor_price + spread + (2.0 * pt);
         double final_sl = NormalizeDouble(safe_sl, digits);
         PrintFormat("[SL TARGET FALLBACK] %s SELL Rule #%d: Entry=%.5f telah melewati SL Target (%.5f). Fallback ke SL aman terendah: %.5f",
                     sym, rule_idx + 1, entry_price, tgt_price, final_sl);
         return final_sl;
      }
   }

   if(sl_mode == SL_MODE_DYNAMIC)
   {
      double pip_sz = GetSmartPipSize(sym);
      if(pip_sz <= 0) pip_sz = pt;
      int n = 0;
      double sum_pips = 0.0;
      double d1 = ComputeStopLossPrice(sym, tf, ptype, anchor_price, entry_price, spread, digits, SL_MODE_ATR_PCT, sl_val, sl_tgt_b, sl_tgt_s, rule_idx);
      if(d1 > 0) { sum_pips += MathAbs(entry_price - d1) / pip_sz; n++; }
      double d2 = ComputeStopLossPrice(sym, tf, ptype, anchor_price, entry_price, spread, digits, SL_MODE_RANGE, sl_val, sl_tgt_b, sl_tgt_s, rule_idx);
      if(d2 > 0) { sum_pips += MathAbs(entry_price - d2) / pip_sz; n++; }
      double tgt_raw = (ptype == POSITION_TYPE_BUY) ? ParseDoubleClean(sl_tgt_b) : ParseDoubleClean(sl_tgt_s);
      if(tgt_raw > 0)
      {
         double d3 = ComputeStopLossPrice(sym, tf, ptype, anchor_price, entry_price, spread, digits, SL_MODE_TARGET, sl_val, sl_tgt_b, sl_tgt_s, rule_idx);
         if(d3 > 0) { sum_pips += MathAbs(entry_price - d3) / pip_sz; n++; }
      }
      if(n < 1) n = 1;
      return ComputeStopLossPrice(sym, tf, ptype, anchor_price, entry_price, spread, digits, SL_MODE_RANGE, sum_pips / (double)n, "", "", rule_idx);
   }
   
   // Default general fallback
   double def_atr = CalculateATR50(sym, AtrBaseTF(tf), InpATRPeriod);
   return (ptype == POSITION_TYPE_BUY) ? NormalizeDouble(anchor_price - def_atr, digits)
                                       : NormalizeDouble(anchor_price + def_atr + spread, digits);
}

//+------------------------------------------------------------------+
//| COMPUTE TAKE PROFIT PRICE ACROSS 2 TP MODES                      |
//| RR (Net Spread Compensated) vs TARGET (Exact Price / 0 Fallback) |
//+------------------------------------------------------------------+
double ComputeTakeProfitPrice(const string sym, const ENUM_TIMEFRAMES tf, const ENUM_POSITION_TYPE ptype,
                             const double entry_price, const double sl_price, const double spread,
                             const int digits, const ENUM_TP_MODE tp_mode, const double rr_ratio,
                             const string tp_tgt_b, const string tp_tgt_s, const int rule_idx)
{
   if(rule_idx >= 0 && rule_idx < ArraySize(g_rules) && g_rules[rule_idx].detected_trade_tp_target > 0.0)
   {
      double dt = NormalizeDouble(g_rules[rule_idx].detected_trade_tp_target, digits);
      if(ptype == POSITION_TYPE_BUY && dt > entry_price) return dt;
      if(ptype == POSITION_TYPE_SELL && dt < entry_price) return dt;
   }
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(pt <= 0) pt = 0.00001;
   
   // 1. TP MODE: RR (Net Spread Compensated)
   if(tp_mode == TP_MODE_RR)
   {
      double sl_dist = MathAbs(entry_price - sl_price);
      double rr = (rr_ratio > 0) ? rr_ratio : 2.0;
      if(ptype == POSITION_TYPE_BUY)
      {
         return NormalizeDouble(entry_price + (sl_dist * rr) + spread, digits);
      }
      else
      {
         return NormalizeDouble(entry_price - (sl_dist * rr) - spread, digits);
      }
   }
   
   // 2. TP MODE: TARGET (Exact Price Target with Safe Fallback to 0.0 / No TP)
   if(tp_mode == TP_MODE_TARGET)
   {
      long stops_level = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
      double min_stop_dist = stops_level * pt;
      
      if(ptype == POSITION_TYPE_BUY)
      {
         double tgt_price = ParseDoubleClean(tp_tgt_b);
         // Valid target: diisi > 0 dan posisinya berada di atas harga entri (Ask) minimal jarak stops_level
         if(tgt_price > 0 && tgt_price > entry_price && (tgt_price - entry_price) >= min_stop_dist)
         {
            return NormalizeDouble(tgt_price, digits);
         }
         // Fallback sesuai preferensi pengguna: TP dikosongkan (0.0) agar bisa diset manual nanti
         PrintFormat("[TP TARGET FALLBACK] %s BUY Rule #%d: Entry=%.5f telah melewati TP Target (%.5f) atau target kosong/invalid. TP dikosongkan (0.0) untuk diset manual.",
                     sym, rule_idx + 1, entry_price, tgt_price);
         return 0.0;
      }
      else // SELL
      {
         double tgt_price = ParseDoubleClean(tp_tgt_s);
         // Valid target: diisi > 0 dan posisinya berada di bawah harga entri (Bid) minimal jarak stops_level
         if(tgt_price > 0 && tgt_price < entry_price && (entry_price - tgt_price) >= min_stop_dist)
         {
            return NormalizeDouble(tgt_price, digits);
         }
         // Fallback sesuai preferensi pengguna: TP dikosongkan (0.0) agar bisa diset manual nanti
         PrintFormat("[TP TARGET FALLBACK] %s SELL Rule #%d: Entry=%.5f telah melewati TP Target (%.5f) atau target kosong/invalid. TP dikosongkan (0.0) untuk diset manual.",
                     sym, rule_idx + 1, entry_price, tgt_price);
         return 0.0;
      }
   }
   
   return 0.0;
}

//+------------------------------------------------------------------+
//| FLEXIBLE PRICE FILTER EVALUATION (<, >, <=, >=, RANGE, ALL)       |
//+------------------------------------------------------------------+
bool EvaluatePriceFilter(double price, string filter_str)
{
   StringTrimLeft(filter_str);
   StringTrimRight(filter_str);
   StringToUpper(filter_str);
   
   if(filter_str == "" || filter_str == "ALL" || filter_str == "BEBAS" || filter_str == "FREE")
      return true;
      
   // Check range format e.g. "4040-4078" or "1.0820-1.0850"
   int dash_pos = StringFind(filter_str, "-");
   if(dash_pos > 0)
   {
      string s_min = StringSubstr(filter_str, 0, dash_pos);
      string s_max = StringSubstr(filter_str, dash_pos + 1);
      StringTrimLeft(s_min); StringTrimRight(s_min);
      StringTrimLeft(s_max); StringTrimRight(s_max);
      
      double min_val = StringToDouble(s_min);
      double max_val = StringToDouble(s_max);
      // Order does not matter: "3051-3040" is the same band as "3040-3051".
      // Without this, a reversed range required price >= 3051 AND price <= 3040,
      // which is impossible, so the rule silently never opened an order.
      if(min_val > max_val)
      {
         double tmp = min_val;
         min_val = max_val;
         max_val = tmp;
      }
      if(min_val > 0 && max_val > 0 && price >= min_val && price <= max_val)
         return true;
      return false;
   }
   
   // Check operators: <=, >=, =<, =>, <, >
   if(StringFind(filter_str, "<=") == 0 || StringFind(filter_str, "=<") == 0)
   {
      double val = StringToDouble(StringSubstr(filter_str, 2));
      return (price <= val);
   }
   if(StringFind(filter_str, ">=") == 0 || StringFind(filter_str, "=>") == 0)
   {
      double val = StringToDouble(StringSubstr(filter_str, 2));
      return (price >= val);
   }
   if(StringFind(filter_str, "<") == 0)
   {
      double val = StringToDouble(StringSubstr(filter_str, 1));
      return (price < val);
   }
   if(StringFind(filter_str, ">") == 0)
   {
      double val = StringToDouble(StringSubstr(filter_str, 1));
      return (price > val);
   }
   
   // Strict Validation: Plain number without operator or range is rejected
   return false;
}

// EDIT rule/parent: true bila harga masih di dalam bound atau masih dalam
// toleransi 1.5x TF. Selama true, state runtime tidak boleh direset agar
// mekanisme yang sedang berjalan tidak terulang dari awal.
bool BoundGraceStateActive(const int rule_idx)
{
   if(rule_idx < 0 || rule_idx >= ArraySize(g_rules)) return false;
   if(g_rules[rule_idx].bull_bound_entered_time > 0 || g_rules[rule_idx].bear_bound_entered_time > 0)
      return true;
   string sym = g_rules[rule_idx].symbol;
   if(sym == "" || sym == "ALL" || !m_symbol_info.Name(sym)) return false;
   m_symbol_info.RefreshRates();
   double ask = m_symbol_info.Ask();
   double bid = m_symbol_info.Bid();
   if(EvaluatePriceFilter(ask, g_rules[rule_idx].bull_price_filter)) return true;
   if(EvaluatePriceFilter(bid, g_rules[rule_idx].bear_price_filter)) return true;
   return false;
}

bool BoundRepeatFilterUsable(string filter_str)
{
   StringTrimLeft(filter_str);
   StringTrimRight(filter_str);
   StringToUpper(filter_str);
   if(filter_str == "" || filter_str == "ALL" || filter_str == "BEBAS" || filter_str == "FREE")
      return false;
   return true;
}

void BoundRepeatResetCounters(AutoTraderRule &rule)
{
   rule.br_buy_half = 0;
   rule.br_sell_half = 0;
   rule.br_buy_kali = 0.0;
   rule.br_sell_kali = 0.0;
   rule.br_buy_was_in = false;
   rule.br_sell_was_in = false;
   rule.br_buy_count_bar = 0;
   rule.br_sell_count_bar = 0;
}

bool BoundRepeatOutsideAligned(const bool is_buy, double close_p, string filter_str)
{
   if(!BoundRepeatFilterUsable(filter_str)) return false;
   if(EvaluatePriceFilter(close_p, filter_str)) return false;
   string f = filter_str;
   StringTrimLeft(f);
   StringTrimRight(f);
   StringToUpper(f);
   int dash_pos = StringFind(f, "-");
   if(dash_pos > 0)
   {
      double min_val = StringToDouble(StringSubstr(f, 0, dash_pos));
      double max_val = StringToDouble(StringSubstr(f, dash_pos + 1));
      if(min_val > max_val) { double tmp = min_val; min_val = max_val; max_val = tmp; }
      if(is_buy) return (close_p > max_val);
      return (close_p < min_val);
   }
   if(StringFind(f, "<=") == 0 || StringFind(f, "=<") == 0)
   {
      double val = StringToDouble(StringSubstr(f, 2));
      if(is_buy) return (close_p >= val);
      return (close_p < val);
   }
   if(StringFind(f, ">=") == 0 || StringFind(f, "=>") == 0)
   {
      double val = StringToDouble(StringSubstr(f, 2));
      if(is_buy) return (close_p > val);
      return (close_p <= val);
   }
   if(StringFind(f, "<") == 0)
   {
      double val = StringToDouble(StringSubstr(f, 1));
      if(is_buy) return (close_p >= val);
      return (close_p < val);
   }
   if(StringFind(f, ">") == 0)
   {
      double val = StringToDouble(StringSubstr(f, 1));
      if(is_buy) return (close_p > val);
      return (close_p <= val);
   }
   return false;
}

void BoundRepeatOnClose(const int r, const bool is_buy, const double close_p, const datetime bar_id)
{
   if(r < 0 || r >= ArraySize(g_rules) || !g_rules[r].sig_bound_repeat) return;
   string filt = is_buy ? g_rules[r].bull_price_filter : g_rules[r].bear_price_filter;
   if(!BoundRepeatFilterUsable(filt)) return;
   if(is_buy)
   {
      if(g_rules[r].br_buy_count_bar == bar_id) return;
      g_rules[r].br_buy_count_bar = bar_id;
   }
   else
   {
      if(g_rules[r].br_sell_count_bar == bar_id) return;
      g_rules[r].br_sell_count_bar = bar_id;
   }
   bool inside = EvaluatePriceFilter(close_p, filt);
   bool out_al = BoundRepeatOutsideAligned(is_buy, close_p, filt);
   if(is_buy)
   {
      int half = g_rules[r].br_buy_half;
      if(inside)
      {
         if(half == 0) half = 1;
         else if(half == 2) { g_rules[r].br_buy_kali += 1.0; half = 0; }
      }
      else if(out_al)
      {
         if(half == 1) { g_rules[r].br_buy_kali += 1.0; half = 0; }
         else if(half == 0) half = 2;
      }
      g_rules[r].br_buy_half = half;
   }
   else
   {
      int half = g_rules[r].br_sell_half;
      if(inside)
      {
         if(half == 0) half = 1;
         else if(half == 2) { g_rules[r].br_sell_kali += 1.0; half = 0; }
      }
      else if(out_al)
      {
         if(half == 1) { g_rules[r].br_sell_kali += 1.0; half = 0; }
         else if(half == 0) half = 2;
      }
      g_rules[r].br_sell_half = half;
   }
}


bool BoundRepeatBarClosePrice(const string sym, const ENUM_TIMEFRAMES tf, const int shift, const bool use_ha, double &out_close)
{
   out_close = 0.0;
   if(use_ha && GetHeikinAshiClose(sym, tf, shift, out_close))
      return true;
   out_close = iClose(sym, tf, shift);
   return (out_close > 0.0);
}

bool GetHeikinAshiClose(const string sym, const ENUM_TIMEFRAMES tf, const int shift, double &out_close)
{
   int bars_needed = 30 + shift;
   MqlRates raw_rates[];
   ArraySetAsSeries(raw_rates, false);
   if(CopyRates(sym, tf, 0, bars_needed, raw_rates) < bars_needed) return false;
   int n = ArraySize(raw_rates);
   double ha_open[];
   double ha_close[];
   ArrayResize(ha_open, n);
   ArrayResize(ha_close, n);
   ha_open[0] = (raw_rates[0].open + raw_rates[0].close) / 2.0;
   ha_close[0] = (raw_rates[0].open + raw_rates[0].high + raw_rates[0].low + raw_rates[0].close) / 4.0;
   for(int b = 1; b < n; b++)
   {
      ha_close[b] = (raw_rates[b].open + raw_rates[b].high + raw_rates[b].low + raw_rates[b].close) / 4.0;
      ha_open[b]  = (ha_open[b-1] + ha_close[b-1]) / 2.0;
   }
   int idx = n - 1 - shift;
   if(idx < 0) return false;
   out_close = ha_close[idx];
   return true;
}

//+------------------------------------------------------------------+
//| FAST DIRECT ATR CALCULATION                                      |
//+------------------------------------------------------------------+
double CalculateATR100(const string sym, const ENUM_TIMEFRAMES tf, int period)
{
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   int copied = CopyRates(sym, tf, 1, period + 1, rates);
   if(copied < period) return 0.0;
   
   double tr_sum = 0.0;
   for(int i = 0; i < period; i++)
   {
      double h_l = rates[i].high - rates[i].low;
      double h_pc = MathAbs(rates[i].high - rates[i + 1].close);
      double l_pc = MathAbs(rates[i].low - rates[i + 1].close);
      double tr = MathMax(h_l, MathMax(h_pc, l_pc));
      tr_sum += tr;
   }
   return (tr_sum / (double)period);
}

double CalculateATR50(const string sym, const ENUM_TIMEFRAMES tf, int period)
{
   return CalculateATR100(sym, tf, period) * 0.5;
}

// ponytail: M1 is the only exception -> ATR(14) basis comes from M5 candles
ENUM_TIMEFRAMES AtrBaseTF(const ENUM_TIMEFRAMES rule_tf)
{
   return (rule_tf == PERIOD_M1) ? PERIOD_M5 : rule_tf;
}

// ponytail: M5 rule also accepts M1 engulfing signals; every other TF stays exclusive
int CandidateTFs(const ENUM_TIMEFRAMES rule_tf, const bool allow_m1, ENUM_TIMEFRAMES &out[])
{
   if(rule_tf == PERIOD_M5 && allow_m1)
   {
      ArrayResize(out, 2);
      out[0] = PERIOD_M5;   // priority: the rule's own TF first
      out[1] = PERIOD_M1;   // fallback early signal
      return 2;
   }
   ArrayResize(out, 1);
   out[0] = rule_tf;
   return 1;
}

//+------------------------------------------------------------------+
//| REALTIME STRONG BULLISH ENGULFING BREAK DETECTION                |
//+------------------------------------------------------------------+
// ponytail: shift=0 reads the live candle (seconds mode), shift=1 the bar that
// just closed (TF CLOSE mode). One predicate for both modes: the hand-typed
// TF CLOSE copy this replaces had drifted (SELL body divided in live mode).
bool IsStrongBullishEngulfingBreak(const string sym, const ENUM_TIMEFRAMES tf, const int shift,
                                   double &out_atr_50, double &out_broken_low, double &out_cur_price)
{
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   if(CopyRates(sym, tf, shift, 3, rates) < 3) return false;
   
   double cur_open  = rates[0].open;
   double cur_close = rates[0].close;
   double cur_high  = rates[0].high;
   double cur_low   = rates[0].low;
   double prev_open = rates[1].open;
   double prev_close= rates[1].close;
   double prev_high = rates[1].high;
   double prev_low  = rates[1].low;
   
   out_cur_price   = cur_close;
   out_broken_low  = prev_low;
   
   if(prev_close >= prev_open) return false;
   
   bool is_bullish_running = (cur_close > cur_open);
   bool is_breaking_high   = (cur_close >= prev_high || cur_high >= prev_high);
   bool is_covering_low    = (cur_low <= prev_low);
   bool is_stronger_body   = ((cur_close - cur_open) > (prev_open - prev_close) * InpBodyRatioMult);
   
   if(is_bullish_running && is_breaking_high && is_covering_low && is_stronger_body)
      return true;
   return false;
}

//+------------------------------------------------------------------+
//| REALTIME STRONG BEARISH ENGULFING BREAK DETECTION                |
//+------------------------------------------------------------------+
bool IsStrongBearishEngulfingBreak(const string sym, const ENUM_TIMEFRAMES tf, const int shift,
                                   double &out_atr_50, double &out_broken_high, double &out_cur_price)
{
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   if(CopyRates(sym, tf, shift, 3, rates) < 3) return false;
   
   double cur_open  = rates[0].open;
   double cur_close = rates[0].close;
   double cur_high  = rates[0].high;
   double cur_low   = rates[0].low;
   double prev_open = rates[1].open;
   double prev_close= rates[1].close;
   double prev_high = rates[1].high;
   double prev_low  = rates[1].low;
   
   out_cur_price    = cur_close;
   out_broken_high  = prev_high;
   
   if(prev_close <= prev_open) return false;
   
   bool is_bearish_running = (cur_close < cur_open);
   bool is_breaking_low    = (cur_close <= prev_low || cur_low <= prev_low);
   bool is_covering_high   = (cur_high >= prev_high);
   // ponytail: unified with the BUY side (multiply). This used to divide, so
   // seconds mode and TF CLOSE disagreed whenever InpBodyRatioMult != 1.
   bool is_stronger_body   = ((cur_open - cur_close) > (prev_close - prev_open) * InpBodyRatioMult);
   
   if(is_bearish_running && is_breaking_low && is_covering_high && is_stronger_body)
      return true;
   return false;
}

//+------------------------------------------------------------------+
//| REALTIME STRONG HAMMER REVERSAL DETECTION (BUY ONLY)             |
//+------------------------------------------------------------------+
// Syarat (Best Practice Berbasis Total Range + Arah Body):
// 1. Lower shadow >= 55% total range (menolak jebakan body pantulan kuat)
// 2. Upper shadow <= 15% total range (kebal terhadap Doji)
// 3. Jika body berlawanan arah (bearish), body wajib <= 25% total range
// 4. Low candle hammer harus lebih rendah dari low candle sebelumnya (sweep low)
bool IsStrongHammer(const string sym, const ENUM_TIMEFRAMES tf, const int shift,
                    double &out_low, double &out_cur_price)
{
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   if(CopyRates(sym, tf, shift, 3, rates) < 3) return false;
   
   double cur_open  = rates[0].open;
   double cur_close = rates[0].close;
   double cur_high  = rates[0].high;
   double cur_low   = rates[0].low;
   double prev_low  = rates[1].low;
   
   out_cur_price = cur_close;
   out_low       = cur_low;
   
   double total_range = cur_high - cur_low;
   if(total_range <= 0) return false;
   
   double body_top    = MathMax(cur_open, cur_close);
   double body_bottom = MathMin(cur_open, cur_close);
   double body_size   = body_top - body_bottom;
   
   double lower_shadow = body_bottom - cur_low;
   double upper_shadow = cur_high - body_top;
   
   // Syarat 1: Lower shadow >= 55% total range
   if(lower_shadow < 0.55 * total_range) return false;
   
   // Syarat 2: Upper shadow <= 15% total range
   if(upper_shadow > 0.15 * total_range) return false;
   
   // Syarat 3: Jika body bearish (melawan arah Buy), ukuran body maksimal 25% total range
   if(cur_close < cur_open && body_size > 0.25 * total_range) return false;
   
   // Syarat 4: Low candle hammer harus lebih rendah dari low candle sebelumnya (sweep low)
   if(cur_low >= prev_low) return false;
   
   return true;
}

//+------------------------------------------------------------------+
//| REALTIME STRONG SHOOTING STAR REVERSAL DETECTION (SELL ONLY)     |
//+------------------------------------------------------------------+
// Syarat (Best Practice Berbasis Total Range + Arah Body):
// 1. Upper shadow >= 55% total range (menolak jebakan body pantulan kuat)
// 2. Lower shadow <= 15% total range (kebal terhadap Doji)
// 3. Jika body berlawanan arah (bullish), body wajib <= 25% total range
// 4. High candle shooting star harus lebih tinggi dari high candle sebelumnya (sweep high)
bool IsStrongShootingStar(const string sym, const ENUM_TIMEFRAMES tf, const int shift,
                          double &out_high, double &out_cur_price)
{
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   if(CopyRates(sym, tf, shift, 3, rates) < 3) return false;
   
   double cur_open  = rates[0].open;
   double cur_close = rates[0].close;
   double cur_high  = rates[0].high;
   double cur_low   = rates[0].low;
   double prev_high = rates[1].high;
   
   out_cur_price = cur_close;
   out_high      = cur_high;
   
   double total_range = cur_high - cur_low;
   if(total_range <= 0) return false;
   
   double body_top    = MathMax(cur_open, cur_close);
   double body_bottom = MathMin(cur_open, cur_close);
   double body_size   = body_top - body_bottom;
   
   double upper_shadow = cur_high - body_top;
   double lower_shadow = body_bottom - cur_low;
   
   // Syarat 1: Upper shadow >= 55% total range
   if(upper_shadow < 0.55 * total_range) return false;
   
   // Syarat 2: Lower shadow <= 15% total range
   if(lower_shadow > 0.15 * total_range) return false;
   
   // Syarat 3: Jika body bullish (melawan arah Sell), ukuran body maksimal 25% total range
   if(cur_close > cur_open && body_size > 0.25 * total_range) return false;
   
   // Syarat 4: High candle shooting star harus lebih tinggi dari high candle sebelumnya (sweep high)
   if(cur_high <= prev_high) return false;
   
   return true;
}

//+------------------------------------------------------------------+
//| PERSISTENT STOCHASTIC HANDLE CACHE (PER SYMBOL + TIMEFRAME)      |
//+------------------------------------------------------------------+
struct StochHandleCache
{
   string          sym;
   ENUM_TIMEFRAMES tf;
   int             handle;
};
StochHandleCache g_stoch_cache[];

bool RuleSymbolIsAll(const string sym_in)
{
   string s = sym_in;
   StringTrimLeft(s);
   StringTrimRight(s);
   StringToUpper(s);
   return (s == "ALL");
}

int GetStochHandle(const string sym, const ENUM_TIMEFRAMES tf)
{
   if(RuleSymbolIsAll(sym))
      return INVALID_HANDLE;
   int total = ArraySize(g_stoch_cache);
   for(int i = 0; i < total; i++)
   {
      if(g_stoch_cache[i].sym == sym && g_stoch_cache[i].tf == tf)
         return g_stoch_cache[i].handle;
   }
   if(!SymbolInfoInteger(sym, SYMBOL_SELECT))
      SymbolSelect(sym, true);
   int h = iStochastic(sym, tf, InpStochLength, InpStochD, InpStochK, MODE_SMA, STO_LOWHIGH);
   if(h != INVALID_HANDLE)
   {
      ArrayResize(g_stoch_cache, total + 1);
      g_stoch_cache[total].sym    = sym;
      g_stoch_cache[total].tf     = tf;
      g_stoch_cache[total].handle = h;
   }
   return h;
}

void ReleaseStochCache()
{
   int total = ArraySize(g_stoch_cache);
   for(int i = 0; i < total; i++)
   {
      if(g_stoch_cache[i].handle != INVALID_HANDLE)
         IndicatorRelease(g_stoch_cache[i].handle);
   }
   ArrayResize(g_stoch_cache, 0);
}

bool IsStochReady(const string sym, const ENUM_TIMEFRAMES tf, const int shift)
{
   int stoch_handle = GetStochHandle(sym, tf);
   if(stoch_handle == INVALID_HANDLE) return false;
   if(BarsCalculated(stoch_handle) < (shift + 3)) return false;
   if(tf >= PERIOD_M5)
   {
      int m1_handle = GetStochHandle(sym, PERIOD_M1);
      if(m1_handle == INVALID_HANDLE) return false;
      if(BarsCalculated(m1_handle) < (shift + 3)) return false;
   }
   return true;
}

void PrewarmAllRuleStochHandles()
{
   int total = ArraySize(g_rules);
   for(int r = 0; r < total; r++)
   {
      if(!g_rules[r].sig_stoch_ha) continue;
      if(RuleSymbolIsAll(g_rules[r].symbol)) continue;
      if(g_rules[r].detected_mode || g_rules[r].direction == TRADE_DIR_DETECTED) continue;
      ENUM_TIMEFRAMES cands[];
      int cnt = CandidateTFs(g_rules[r].timeframe, g_rules[r].allow_m1_fallback, cands);
      for(int c = 0; c < cnt; c++)
      {
         GetStochHandle(g_rules[r].symbol, cands[c]);
         if(cands[c] >= PERIOD_M5)
            GetStochHandle(g_rules[r].symbol, PERIOD_M1);
      }
   }
}

//+------------------------------------------------------------------+
//| STOCHASTIC + HEIKIN ASHI MOMENTUM REVERSAL CHECK                 |
//+------------------------------------------------------------------+
bool CheckStochHA(const string sym, const ENUM_TIMEFRAMES tf, const int shift, bool check_buy)
{
   // 1. Stochastic Indicator Check (using persistent cached handle)
   int stoch_handle = GetStochHandle(sym, tf);
   if(stoch_handle == INVALID_HANDLE) return false;
   
   if(BarsCalculated(stoch_handle) < (shift + 3))
      return false;
   
   double k_val[];
   if(CopyBuffer(stoch_handle, 0, 0, shift + 3, k_val) < (shift + 3))
      return false;
   
   ArraySetAsSeries(k_val, true);
   double cur_k   = k_val[shift];
   double prev_k  = k_val[shift + 1];
   double prev2_k = k_val[shift + 2];
   
   // 2. Heikin Ashi Calculation
   // Need at least 30 bars to get reliable HA open smoothing
   int bars_needed = 30 + shift;
   MqlRates raw_rates[];
   ArraySetAsSeries(raw_rates, false); // Oldest to newest for HA recursion
   if(CopyRates(sym, tf, 0, bars_needed, raw_rates) < bars_needed) return false;
   
   int n = ArraySize(raw_rates);
   double ha_open[];
   double ha_close[];
   double ha_high[];
   double ha_low[];
   ArrayResize(ha_open, n);
   ArrayResize(ha_close, n);
   ArrayResize(ha_high, n);
   ArrayResize(ha_low, n);
   
   ha_open[0]  = (raw_rates[0].open + raw_rates[0].close) / 2.0;
   ha_close[0] = (raw_rates[0].open + raw_rates[0].high + raw_rates[0].low + raw_rates[0].close) / 4.0;
   ha_high[0]  = MathMax(raw_rates[0].high, MathMax(ha_open[0], ha_close[0]));
   ha_low[0]   = MathMin(raw_rates[0].low, MathMin(ha_open[0], ha_close[0]));
   
   for(int b = 1; b < n; b++)
   {
      ha_close[b] = (raw_rates[b].open + raw_rates[b].high + raw_rates[b].low + raw_rates[b].close) / 4.0;
      ha_open[b]  = (ha_open[b-1] + ha_close[b-1]) / 2.0;
      ha_high[b]  = MathMax(raw_rates[b].high, MathMax(ha_open[b], ha_close[b]));
      ha_low[b]   = MathMin(raw_rates[b].low, MathMin(ha_open[b], ha_close[b]));
   }
   
   int cur_idx  = n - 1 - shift;
   int prev_idx = cur_idx - 1;
   if(prev_idx < 0) return false;
   
   double cur_ha_size  = ha_high[cur_idx] - ha_low[cur_idx];
   double prev_ha_size = ha_high[prev_idx] - ha_low[prev_idx];
   bool cur_ha_green   = (ha_close[cur_idx] > ha_open[cur_idx]);
   bool cur_ha_red     = (ha_close[cur_idx] < ha_open[cur_idx]);
   
   if(check_buy)
   {
      // buyCondition = k < stochOversold and (M1: k > k[1] || k > k[2]; M5+: k > k[1]) and (haSize < haSize[1] or haColor == color.green)
      bool stoch_turn = (tf == PERIOD_M1) ? (cur_k > prev_k || cur_k > prev2_k) : (cur_k > prev_k);
      bool stoch_buy  = (cur_k < InpStochOS && stoch_turn);
      bool ha_buy     = (cur_ha_size < prev_ha_size || cur_ha_green);
      if(!stoch_buy || !ha_buy) return false;
      
      // Syarat tambahan MTF: jika sinyal di M5 ke atas, M1 wajib menyentuh oversold (termasuk 2 candle sebelumnya)
      if(tf >= PERIOD_M5)
      {
         int m1_handle = GetStochHandle(sym, PERIOD_M1);
         if(m1_handle == INVALID_HANDLE) return false;
         if(BarsCalculated(m1_handle) < (shift + 3)) return false;
         double m1_k[];
         if(CopyBuffer(m1_handle, 0, 0, shift + 3, m1_k) < (shift + 3)) return false;
         ArraySetAsSeries(m1_k, true);
         bool m1_os = (m1_k[shift] < InpStochOS || m1_k[shift + 1] < InpStochOS || m1_k[shift + 2] < InpStochOS);
         if(!m1_os) return false;
      }
      return true;
   }
   else
   {
      // sellCondition = k > stochOverbought and (M1: k < k[1] || k < k[2]; M5+: k < k[1]) and (haSize < haSize[1] or haColor == color.red)
      bool stoch_turn = (tf == PERIOD_M1) ? (cur_k < prev_k || cur_k < prev2_k) : (cur_k < prev_k);
      bool stoch_sell = (cur_k > InpStochOB && stoch_turn);
      bool ha_sell    = (cur_ha_size < prev_ha_size || cur_ha_red);
      if(!stoch_sell || !ha_sell) return false;
      
      // Syarat tambahan MTF: jika sinyal di M5 ke atas, M1 wajib menyentuh overbought (termasuk 2 candle sebelumnya)
      if(tf >= PERIOD_M5)
      {
         int m1_handle = GetStochHandle(sym, PERIOD_M1);
         if(m1_handle == INVALID_HANDLE) return false;
         if(BarsCalculated(m1_handle) < (shift + 3)) return false;
         double m1_k[];
         if(CopyBuffer(m1_handle, 0, 0, shift + 3, m1_k) < (shift + 3)) return false;
         ArraySetAsSeries(m1_k, true);
         bool m1_ob = (m1_k[shift] > InpStochOB || m1_k[shift + 1] > InpStochOB || m1_k[shift + 2] > InpStochOB);
         if(!m1_ob) return false;
      }
      return true;
   }
}

//+------------------------------------------------------------------+
//| NORMALIZE LOT BY SYMBOL VOLUME STEP & MIN/MAX LIMITS             |
//+------------------------------------------------------------------+
double NormalizeLotSize(const string sym, double raw_lot)
{
   double min_lot  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double max_lot  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
   double lot_step = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(lot_step <= 0) lot_step = 0.01;
   
   // Determine precision from lot_step (e.g., 0.1 -> 1 digit, 0.01 -> 2 digits, 0.001 -> 3 digits)
   int lot_digits = 2;
   if(lot_step >= 1.0) lot_digits = 0;
   else if(lot_step >= 0.1) lot_digits = 1;
   else if(lot_step >= 0.01) lot_digits = 2;
   else if(lot_step >= 0.001) lot_digits = 3;
   else lot_digits = 4;
   
   double norm_lot = MathFloor(raw_lot / lot_step) * lot_step;
   if(norm_lot < min_lot) norm_lot = min_lot;
   if(max_lot > 0 && norm_lot > max_lot) norm_lot = max_lot;
   return NormalizeDouble(norm_lot, lot_digits);
}

//+------------------------------------------------------------------+
//| LOT SIZE CALCULATION (FIXED, RISK %, OR RISK MONEY)              |
//+------------------------------------------------------------------+
double CalculateLotSize(const string sym, ENUM_LOT_MODE mode, double lot_val, double entry_price, double sl_price)
{
   if(mode == LOT_FIXED) return NormalizeLotSize(sym, lot_val);
   
   double risk_amount = 0.0;
   if(mode == LOT_RISK_PCT)
      risk_amount = AccountInfoDouble(ACCOUNT_BALANCE) * (lot_val / 100.0);
   else if(mode == LOT_RISK_MONEY)
      risk_amount = lot_val; // Direct money risk in account currency
      
   if(risk_amount <= 0) return NormalizeLotSize(sym, 0.01);
   
   double sl_distance = MathAbs(entry_price - sl_price);
   if(sl_distance <= 0) return NormalizeLotSize(sym, 0.01);
   
   double tick_size  = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   double tick_value = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE);
   if(tick_size <= 0 || tick_value <= 0) return NormalizeLotSize(sym, 0.01);
   
   double point_loss_per_lot = (sl_distance / tick_size) * tick_value;
   if(point_loss_per_lot <= 0) return NormalizeLotSize(sym, 0.01);
   
   double calculated_lot = risk_amount / point_loss_per_lot;
   return NormalizeLotSize(sym, calculated_lot);
}


//+------------------------------------------------------------------+
//| Opposite STOP at entry SL (ExpV2-style, 1x reverse risk mult)     |
//+------------------------------------------------------------------+
bool SlReverseCommentMatchesRule(const string cmt, const int rule_one_based)
{
   string prefix = StringFormat("R%d REV", rule_one_based);
   return (StringFind(cmt, prefix) == 0);
}

int SlReverseParseRuleNo(const string cmt)
{
   if(StringLen(cmt) < 2 || cmt[0] != 'R') return -1;
   int i = 1;
   string digs = "";
   while(i < StringLen(cmt))
   {
      ushort ch = StringGetCharacter(cmt, i);
      if(ch < '0' || ch > '9') break;
      digs += CharToString((uchar)ch);
      i++;
   }
   if(digs == "") return -1;
   int one = (int)StringToInteger(digs);
   return one - 1;
}

bool SlReverseDealCommentMatchesChain(const string cmt, const int r, const ulong cycle_id)
{
   if(SlReverseParseRuleNo(cmt) != r) return false;
   if(StringFind(cmt, "REV") < 0) return true;
   string gid = StringFormat("G%u", (uint)(cycle_id % 1000000000u));
   return (StringFind(cmt, gid) >= 0);
}

int SlReverseCountOpenChain(const int r)
{
   int rn = r + 1;
   string tag = StringFormat("R%d", rn);
   int cnt = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if(PositionGetString(POSITION_SYMBOL) != g_rules[r].symbol) continue;
      string c = PositionGetString(POSITION_COMMENT);
      if(StringFind(c, tag) != 0) continue;
      if(!g_rules[r].sl_rev_chain || SlReverseDealCommentMatchesChain(c, r, g_rules[r].sl_rev_cycle_id))
         cnt++;
   }
   return cnt;
}

int SlReverseCountRulePositions(const int r)
{
   if(r < 0 || r >= ArraySize(g_rules)) return 0;
   int rn = r + 1;
   string tag = StringFormat("R%d", rn);
   int cnt = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if(PositionGetString(POSITION_SYMBOL) != g_rules[r].symbol) continue;
      string c = PositionGetString(POSITION_COMMENT);
      if(StringFind(c, tag) != 0) continue;
      cnt++;
   }
   return cnt;
}

bool SlReverseSlProtectsProfit(const ENUM_POSITION_TYPE ptype, const double open_p, const double sl_p, const double pt)
{
   if(sl_p <= 0.0 || open_p <= 0.0) return false;
   double eps = pt * 2.0;
   if(ptype == POSITION_TYPE_BUY)  return (sl_p >= open_p - eps);
   if(ptype == POSITION_TYPE_SELL) return (sl_p <= open_p + eps);
   return false;
}

void SlReversePurgeOrphansForRule(const int r)
{
   if(r < 0 || r >= ArraySize(g_rules)) return;
   if(SlReverseCountRulePositions(r) > 0) return;
   string sym = g_rules[r].symbol;
   bool had_rev = false;
   int rn = r + 1;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong t = OrderGetTicket(i);
      if(t == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != sym) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagicNumber) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(ot != ORDER_TYPE_BUY_STOP && ot != ORDER_TYPE_SELL_STOP) continue;
      if(!SlReverseCommentMatchesRule(OrderGetString(ORDER_COMMENT), rn)) continue;
      had_rev = true;
      break;
   }
   if(!had_rev && !g_rules[r].sl_rev_chain) return;
   SlReverseEndChain(r, sym);
   if(had_rev)
      PrintFormat("[SL-REV] Rule #%d: REV dibersihkan (tidak ada posisi siklus).", r + 1);
}

void SlReversePurgeAllOrphans()
{
   for(int r = 0; r < ArraySize(g_rules); r++)
      SlReversePurgeOrphansForRule(r);
}

void SlReverseTryFinishChainFromExit(const int r, const string sym, const long deal_reason)
{
   if(r < 0 || r >= ArraySize(g_rules) || !g_rules[r].sl_rev_chain) return;
   if(deal_reason == DEAL_REASON_TP)
   {
      SlReverseEndChain(r, sym);
      return;
   }
   if(g_rules[r].sl_rev_1r_money > 0.0 && g_rules[r].sl_rev_cycle_pnl + 1e-6 >= g_rules[r].sl_rev_1r_money)
   {
      SlReverseEndChain(r, sym);
      return;
   }
   if(deal_reason == DEAL_REASON_SL && g_rules[r].sl_rev_cycle_pnl + 1e-6 >= 0.0)
   {
      SlReverseEndChain(r, sym);
      return;
   }
   if(SlReverseCountOpenChain(r) == 0)
      SlReverseEndChain(r, sym);
}

void SlReverseEndChain(const int r, const string sym)
{
   if(r < 0 || r >= ArraySize(g_rules)) return;
   SlReverseCancelForRule(r, sym);
   g_rules[r].sl_rev_chain = false;
   g_rules[r].sl_rev_cycle_pnl = 0.0;
   g_rules[r].sl_rev_lot_ref = 0.0;
   g_rules[r].sl_rev_sl_dist = 0.0;
   g_rules[r].sl_rev_tp_dist = 0.0;
   g_rules[r].sl_rev_user_halt = false;
   g_sl_rev_pos_watch_ticket = 0;
   g_sl_rev_pos_watch_sl = 0.0;
}

double SlReverseEstimatedFreeAfterSl(const int r, const string sym)
{
   double eff = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(r < 0 || r >= ArraySize(g_rules)) return eff;
   int rn = r + 1;
   string tag = StringFormat("R%d", rn);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if(PositionGetString(POSITION_SYMBOL) != sym) continue;
      string c = PositionGetString(POSITION_COMMENT);
      if(StringFind(c, tag) != 0) continue;
      if(!SlReverseDealCommentMatchesChain(c, r, g_rules[r].sl_rev_cycle_id)) continue;
      double open_p = PositionGetDouble(POSITION_PRICE_OPEN);
      double vol = PositionGetDouble(POSITION_VOLUME);
      ENUM_POSITION_TYPE pt = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      ENUM_ORDER_TYPE otype = (pt == POSITION_TYPE_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      double pos_margin = 0.0;
      if(OrderCalcMargin(otype, sym, vol, open_p, pos_margin) && pos_margin > 0.0)
         eff += pos_margin;
      double close_p = PositionGetDouble(POSITION_SL);
      if(close_p <= 0.0) close_p = open_p;
      double profit = 0.0;
      if(OrderCalcProfit(otype, sym, vol, open_p, close_p, profit))
         eff += profit;
   }
   return MathMax(0.0, eff);
}

double SlReverseScaledRevLot(const int r, const string sym, const double lot_ref)
{
   double mult = MathMax(1.0, InpSlReverseRiskMult);
   double min_lot = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   if(min_lot <= 0.0) min_lot = 0.01;
   double lot_step = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(lot_step <= 0.0) lot_step = 0.01;
   if(MathAbs(lot_ref - g_rules[r].sl_rev_base_lot) <= lot_step * 0.5 && lot_ref <= min_lot + lot_step * 0.5)
   {
      double dbl = NormalizeLotSize(sym, min_lot * 2.0);
      if(dbl > 0.0) return dbl;
   }
   return NormalizeLotSize(sym, lot_ref * mult);
}

bool SlReverseChainDistReady(const int r)
{
   return (r >= 0 && r < ArraySize(g_rules) && g_rules[r].sl_rev_sl_dist > 0.0);
}

void SlReverseSlTpPrices(const int r, const bool rev_is_buy, const double anchor_p, const int digits,
                         double &out_sl, double &out_tp)
{
   out_sl = 0.0;
   out_tp = 0.0;
   if(!SlReverseChainDistReady(r) || anchor_p <= 0.0) return;
   double sd = g_rules[r].sl_rev_sl_dist;
   double td = g_rules[r].sl_rev_tp_dist;
   if(rev_is_buy)
   {
      out_sl = NormalizeDouble(anchor_p - sd, digits);
      if(td > 0.0) out_tp = NormalizeDouble(anchor_p + td, digits);
   }
   else
   {
      out_sl = NormalizeDouble(anchor_p + sd, digits);
      if(td > 0.0) out_tp = NormalizeDouble(anchor_p - td, digits);
   }
}

bool SlReverseEnsurePositionSlTp(const int r, const ulong pos_ticket)
{
   if(!PositionSelectByTicket(pos_ticket)) return false;
   if(PositionGetDouble(POSITION_SL) > 0.0) return true;
   if(!SlReverseChainDistReady(r)) return false;
   string sym = PositionGetString(POSITION_SYMBOL);
   ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
   double open_p = PositionGetDouble(POSITION_PRICE_OPEN);
   int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   bool is_buy = (ptype == POSITION_TYPE_BUY);
   double sl = 0.0, tp = 0.0;
   SlReverseSlTpPrices(r, is_buy, open_p, digits, sl, tp);
   if(sl <= 0.0) return false;
   m_trade.SetExpertMagicNumber(InpMagicNumber);
   return m_trade.PositionModify(pos_ticket, sl, tp);
}


bool SlReverseRuleEligible(const int r)
{
   if(!g_rules[r].sl_reverse_stop || InpSlReverseRiskMult <= 0.0) return false;
   if(r < 0 || r >= ArraySize(g_rules)) return false;
   if(g_rules[r].signal_mode == SIGNAL_MODE_GRID) return false;
   return true;
}

void SlReverseCancelForRule(const int r, const string sym)
{
   int rn = r + 1;
   g_sl_rev_internal_cancel = true;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong t = OrderGetTicket(i);
      if(t == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != sym) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagicNumber) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(ot != ORDER_TYPE_BUY_STOP && ot != ORDER_TYPE_SELL_STOP) continue;
      string cmt = OrderGetString(ORDER_COMMENT);
      if(!SlReverseCommentMatchesRule(cmt, rn)) continue;
      m_trade.OrderDelete(t);
  }
   g_sl_rev_internal_cancel = false;
}

void SlReversePlaceOpposite(const int r, const string sym, const ENUM_POSITION_TYPE entry_dir,
                            const double sl_price, const ulong cycle_id)
{
   if(!SlReverseRuleEligible(r) || sl_price <= 0.0 || !SlReverseChainDistReady(r)) return;
   if(g_rules[r].sl_rev_user_halt) return;
   double lot_ref = g_rules[r].sl_rev_lot_ref;
   if(lot_ref <= 0.0) return;
   if(!m_symbol_info.Name(sym)) return;
   m_symbol_info.RefreshRates();
   double ask = m_symbol_info.Ask();
   double bid = m_symbol_info.Bid();
   int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(pt <= 0.0) pt = 0.00001;
   long stops_lvl = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
   double min_stop = (stops_lvl * pt) + (2.0 * pt);

   bool rev_is_buy = (entry_dir == POSITION_TYPE_SELL);
   ENUM_ORDER_TYPE stop_type = rev_is_buy ? ORDER_TYPE_BUY_STOP : ORDER_TYPE_SELL_STOP;

   double trigger_p = NormalizeDouble(sl_price, digits);
   if(rev_is_buy)
   {
      if(trigger_p < ask + min_stop) trigger_p = NormalizeDouble(ask + min_stop, digits);
   }
   else
   {
      if(trigger_p > bid - min_stop) trigger_p = NormalizeDouble(bid - min_stop, digits);
   }

   double mult = MathMax(1.0, InpSlReverseRiskMult);
   double rev_lot = SlReverseScaledRevLot(r, sym, lot_ref);
   if(rev_lot <= 0.0) return;

   double pend_sl = 0.0, pend_tp = 0.0;
   SlReverseSlTpPrices(r, rev_is_buy, trigger_p, digits, pend_sl, pend_tp);

   SlReverseCancelForRule(r, sym);
   m_trade.SetExpertMagicNumber(InpMagicNumber);
   m_trade.SetDeviationInPoints(InpSlippage);
   m_trade.SetTypeFilling(ResolveSymbolFillingMode(sym));
   double est_free = SlReverseEstimatedFreeAfterSl(r, sym);
   rev_lot = GetMaxAffordableLot(sym, stop_type, trigger_p, rev_lot, est_free);
   string cmt = StringFormat("R%d REV G%u", r + 1, (uint)(cycle_id % 1000000000u));
   bool ok = rev_is_buy
      ? m_trade.BuyStop(rev_lot, trigger_p, sym, pend_sl, pend_tp, ORDER_TIME_GTC, 0, cmt)
      : m_trade.SellStop(rev_lot, trigger_p, sym, pend_sl, pend_tp, ORDER_TIME_GTC, 0, cmt);
   if(ok)
   {
      g_rules[r].sl_rev_lot_ref = rev_lot;
      PrintFormat("[SL-REV STOP] Rule #%d %s %s @ %.5f lot=%.2f (ref %.2f x%.2f)",
                  r + 1, sym, rev_is_buy ? "BUY_STOP" : "SELL_STOP", trigger_p, rev_lot, lot_ref, mult);
   }
   else
      PrintFormat("[SL-REV STOP FAIL] Rule #%d %s err=%d %s", r + 1, sym, m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
}

void SlReverseTryPlaceAfterEntry(const int r, const string sym, const ENUM_POSITION_TYPE entry_dir,
                                 const double sl_price, const double entry_price, const double entry_lot_sum,
                                 const double tp_price, const ulong cycle_id)
{
   if(!SlReverseRuleEligible(r) || sl_price <= 0.0 || entry_lot_sum <= 0.0 || entry_price <= 0.0) return;
   g_rules[r].sl_rev_user_halt = false;
   g_rules[r].sl_rev_chain = true;
   g_rules[r].sl_rev_base_lot = entry_lot_sum;
   g_rules[r].sl_rev_cycle_id = cycle_id;
   g_rules[r].sl_rev_cycle_pnl = 0.0;
   g_rules[r].sl_rev_lot_ref = entry_lot_sum;
   g_rules[r].sl_rev_sl_dist = MathAbs(entry_price - sl_price);
   g_rules[r].sl_rev_tp_dist = 0.0;
   if(tp_price > 0.0)
   {
      if(entry_dir == POSITION_TYPE_BUY && tp_price > entry_price)
         g_rules[r].sl_rev_tp_dist = tp_price - entry_price;
      else if(entry_dir == POSITION_TYPE_SELL && tp_price < entry_price)
         g_rules[r].sl_rev_tp_dist = entry_price - tp_price;
   }
   g_rules[r].sl_rev_1r_money = ComputeMoneyForPriceDist(sym, g_rules[r].sl_rev_sl_dist, entry_lot_sum);
   if(g_rules[r].sl_rev_1r_money <= 0.0 && g_rules[r].lot_mode != LOT_FIXED)
      g_rules[r].sl_rev_1r_money = (g_rules[r].lot_mode == LOT_RISK_MONEY) ? g_rules[r].lot_value : AccountInfoDouble(ACCOUNT_BALANCE) * (g_rules[r].lot_value / 100.0);
   SlReversePlaceOpposite(r, sym, entry_dir, sl_price, cycle_id);
}

//+------------------------------------------------------------------+
//| RESOLVE BROKER SYMBOL FILLING MODE FOR ORDERCHECK                |
//+------------------------------------------------------------------+
ENUM_ORDER_TYPE_FILLING ResolveSymbolFillingMode(const string sym)
{
   long filling = SymbolInfoInteger(sym, SYMBOL_FILLING_MODE);
   if((filling & SYMBOL_FILLING_FOK) != 0) return ORDER_FILLING_FOK;
   if((filling & SYMBOL_FILLING_IOC) != 0) return ORDER_FILLING_IOC;
   return ORDER_FILLING_RETURN;
}

//+------------------------------------------------------------------+
//| CHECK CURRENT TOTAL VOLUME EXPOSURE ON SYMBOL (FOR VOLUME LIMIT) |
//+------------------------------------------------------------------+
double GetSymbolOpenExposureVolume(const string sym)
{
   double vol = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(m_position.SelectByIndex(i) && m_position.Symbol() == sym)
         vol += m_position.Volume();
   }
   for(int j = OrdersTotal() - 1; j >= 0; j--)
   {
      ulong ot = OrderGetTicket(j);
      if(ot > 0 && OrderGetString(ORDER_SYMBOL) == sym)
         vol += OrderGetDouble(ORDER_VOLUME_CURRENT);
   }
   return vol;
}

//+------------------------------------------------------------------+
//| VERIFY VOLUME WITH BROKER ORDERCHECK (MARGIN & VOLUME LIMITS)    |
//+------------------------------------------------------------------+
bool IsOrderVolumeCheckOK(const string sym, const ENUM_ORDER_TYPE order_type, const double price, const double volume, const double min_free_cushion)
{
   MqlTradeRequest req;
   MqlTradeCheckResult res;
   ZeroMemory(req);
   ZeroMemory(res);
   req.action       = TRADE_ACTION_DEAL;
   req.symbol       = sym;
   req.volume       = volume;
   req.type         = order_type;
   req.price        = price;
   req.deviation    = InpSlippage;
   req.magic        = InpMagicNumber;
   req.type_filling = ResolveSymbolFillingMode(sym);
   if(!OrderCheck(req, res))
      return false;
   if(res.retcode != 0 && res.retcode != TRADE_RETCODE_DONE)
      return false;
   if(res.margin_free < min_free_cushion)
      return false;
   return true;
}

//+------------------------------------------------------------------+
//| GET MAXIMUM AFFORDABLE LOT SIZE BASED ON FREE MARGIN & LIMITS    |
//+------------------------------------------------------------------+
double GetMaxAffordableLot(const string sym, const ENUM_ORDER_TYPE order_type, const double price, const double requested_lot, const double assumed_free_margin = -1.0)
{
   double min_lot  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double max_lot  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
   double lot_step = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(min_lot <= 0)  min_lot  = 0.01;
   if(lot_step <= 0) lot_step = 0.01;
   
   double capped_req = requested_lot;
   double vol_limit = SymbolInfoDouble(sym, SYMBOL_VOLUME_LIMIT);
   if(vol_limit > 0.0)
   {
      double remaining_limit = vol_limit - GetSymbolOpenExposureVolume(sym);
      if(remaining_limit < capped_req) capped_req = remaining_limit;
   }
   double norm_req = NormalizeLotSize(sym, capped_req);
   if(norm_req <= min_lot) return min_lot;
   
   double free_margin = (assumed_free_margin > 0.0) ? assumed_free_margin : AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(free_margin <= 0.0) return min_lot;
   
   // Safety cushion of 5% for fast-path; tight 2% cushion when clamping via OrderCheck binary search
   double usable_margin = free_margin * 0.95;
   double tight_cushion = free_margin * 0.02;
   
   double req_margin = 0.0;
   double candidate_hi = norm_req;
   if(OrderCalcMargin(order_type, sym, norm_req, price, req_margin) && req_margin > 0.0)
   {
      if(req_margin <= usable_margin && IsOrderVolumeCheckOK(sym, order_type, price, norm_req, tight_cushion))
         return norm_req; // Fully affordable and verified by broker OrderCheck
      
      // Estimate proportional upper bound, then verify & maximize via OrderCheck binary search
      double margin_per_lot = req_margin / norm_req;
      if(margin_per_lot > 0.0)
      {
         double max_afford = (free_margin * 0.98) / margin_per_lot;
         double est_lot = NormalizeLotSize(sym, max_afford);
         if(est_lot < norm_req) candidate_hi = MathMax(min_lot, est_lot);
      }
   }
   
   // Verify candidate_hi directly first
   if(IsOrderVolumeCheckOK(sym, order_type, price, candidate_hi, tight_cushion))
      return candidate_hi;
   
   // Binary search over discrete volume steps [min_lot, candidate_hi] using local OrderCheck
   long lo_steps = (long)MathRound(min_lot / lot_step);
   long hi_steps = (long)MathRound(candidate_hi / lot_step);
   if(lo_steps < 1) lo_steps = 1;
   if(hi_steps < lo_steps) hi_steps = lo_steps;
   long best_steps = lo_steps;
   
   // First check if min_lot itself is affordable
   if(!IsOrderVolumeCheckOK(sym, order_type, price, min_lot, 0.0))
      return min_lot;
   
   while(lo_steps <= hi_steps)
   {
      long mid_steps = lo_steps + (hi_steps - lo_steps) / 2;
      double test_lot = NormalizeLotSize(sym, (double)mid_steps * lot_step);
      if(IsOrderVolumeCheckOK(sym, order_type, price, test_lot, tight_cushion))
      {
         best_steps = mid_steps;
         lo_steps = mid_steps + 1;
      }
      else
      {
         hi_steps = mid_steps - 1;
      }
   }
   
   double best_lot = NormalizeLotSize(sym, (double)best_steps * lot_step);
   if(best_lot < min_lot) best_lot = min_lot;
   if(max_lot > 0 && best_lot > max_lot) best_lot = max_lot;
   if(best_lot > norm_req) best_lot = norm_req;
   return best_lot;
}

//+------------------------------------------------------------------+
//| ALLOCATE MAX AFFORDABLE MARGIN PROPORTIONALLY FOR MULTI-ORDER    |
//+------------------------------------------------------------------+
void ScaleMultiOrderLotsForMargin(const string sym, const ENUM_ORDER_TYPE order_type, const double price,
                                  double &plan_lot[], const int &plan_ent[], const int plan_cnt)
{
   int total_orders = 0;
   double total_req_vol = 0.0;
   for(int p = 0; p < plan_cnt; p++)
   {
      total_orders  += plan_ent[p];
      total_req_vol += NormalizeLotSize(sym, plan_lot[p]) * (double)plan_ent[p];
   }
   if(total_orders <= 1 || total_req_vol <= 0.0) return;
   
   double min_lot  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double lot_step = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(min_lot <= 0)  min_lot  = 0.01;
   if(lot_step <= 0) lot_step = 0.01;
   
   double free_margin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(free_margin <= 0.0) return;
   double usable_total_margin = free_margin * 0.96;
   
   double total_req_margin = 0.0;
   if(!OrderCalcMargin(order_type, sym, total_req_vol, price, total_req_margin) || total_req_margin <= 0.0)
      return;
   
   // Check broker volume limit across the combined multi-order bundle
   double vol_limit = SymbolInfoDouble(sym, SYMBOL_VOLUME_LIMIT);
   double max_allowed_vol = total_req_vol;
   if(vol_limit > 0.0)
   {
      double rem_lim = vol_limit - GetSymbolOpenExposureVolume(sym);
      if(rem_lim < max_allowed_vol) max_allowed_vol = MathMax(min_lot, rem_lim);
   }
   if(total_req_margin > usable_total_margin)
   {
      double margin_per_lot = total_req_margin / total_req_vol;
      double afford_vol = usable_total_margin / margin_per_lot;
      if(afford_vol < max_allowed_vol) max_allowed_vol = afford_vol;
   }
   
   if(max_allowed_vol >= total_req_vol - (lot_step * 0.5)) return; // Full bundle fits cleanly
   
   double scale = max_allowed_vol / total_req_vol;
   for(int p = 0; p < plan_cnt; p++)
   {
      double scaled = MathFloor((plan_lot[p] * scale) / lot_step) * lot_step;
      if(scaled < min_lot) scaled = min_lot;
      plan_lot[p] = NormalizeLotSize(sym, scaled);
   }
}

//+------------------------------------------------------------------+
//| START GUARD TIME NORMALIZATION & READINESS (TIMER vs WIB CLOCK)  |
//+------------------------------------------------------------------+
void NormalizeTimerMinSec(int &min_val, int &sec_val)
{
   if(min_val < 0) min_val = 0;
   if(sec_val < 0) sec_val = 0;
   if(sec_val >= 60)
   {
      min_val += sec_val / 60;
      sec_val  = sec_val % 60;
   }
   if(min_val > 9999) min_val = 9999;
}

void NormalizeWibClockHMS(int &hour_val, int &min_val, int &sec_val)
{
   if(hour_val < 0) hour_val = 0;
   if(min_val < 0)  min_val  = 0;
   if(sec_val < 0)  sec_val  = 0;
   if(sec_val >= 60)
   {
      min_val += sec_val / 60;
      sec_val  = sec_val % 60;
   }
   if(min_val >= 60)
   {
      hour_val += min_val / 60;
      min_val   = min_val % 60;
   }
   if(hour_val >= 24)
   {
      hour_val = hour_val % 24;
   }
}

void ArmRuleStartGuard(AutoTraderRule &rule)
{
   if(rule.start_guard_mode == START_GUARD_TIMER)
   {
      NormalizeTimerMinSec(rule.start_guard_min, rule.start_guard_sec);
      int total_sec = (rule.start_guard_min * 60) + rule.start_guard_sec;
      rule.rule_armed_gmt = (total_sec > 0) ? (TimeGMT() + total_sec) : 0;
   }
   else
   {
      NormalizeWibClockHMS(rule.start_guard_hour, rule.start_guard_min, rule.start_guard_sec);
      rule.rule_armed_gmt = 0;
   }
}

bool IsRuleStartGuardReady(const AutoTraderRule &rule)
{
   datetime now_gmt = TimeGMT();
   if(rule.start_guard_mode == START_GUARD_TIMER)
   {
      if(rule.rule_armed_gmt <= 0) return true;
      return (now_gmt >= rule.rule_armed_gmt);
   }
   // START_GUARD_WIB: UTC+7; if target HH:MM:SS already passed today, allow entry immediately
   datetime now_wib = now_gmt + (7 * 3600);
   MqlDateTime dt;
   TimeToStruct(now_wib, dt);
   int now_sec = (dt.hour * 3600) + (dt.min * 60) + dt.sec;
   int tgt_sec = (rule.start_guard_hour * 3600) + (rule.start_guard_min * 60) + rule.start_guard_sec;
   return (now_sec >= tgt_sec);
}

//+------------------------------------------------------------------+
//| STRICT BREAK-EVEN CHECK FOR CONTINUATION ON (SAME SYMBOL)        |
//+------------------------------------------------------------------+
bool AreAllOpenPositionsAtBE(const string sym)
{
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(pt <= 0) pt = _Point;
   if(pt <= 0) pt = 0.00001;
   double eps = pt * 0.5;
   
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i)) continue;
      if(m_position.Symbol() != sym || m_position.Magic() != InpMagicNumber) continue;
      
      double open_p = m_position.PriceOpen();
      double cur_sl = m_position.StopLoss();
      ENUM_POSITION_TYPE ptype = m_position.PositionType();
      
      if(cur_sl <= 0.0) return false;
      if(ptype == POSITION_TYPE_BUY  && cur_sl < (open_p - eps)) return false;
      if(ptype == POSITION_TYPE_SELL && cur_sl > (open_p + eps)) return false;
   }
   return true;
}

//+------------------------------------------------------------------+
//| CLEAN-SLATE REALTIME RESET WHEN RULE IS BLOCKED OR TRANSITIONS   |
//+------------------------------------------------------------------+
void ResetRuleRealtimeState(const int r, const ENUM_TIMEFRAMES &cand_tf[], const int cand_total)
{
   g_rules[r].bull_bound_entered_time = 0;
   g_rules[r].bear_bound_entered_time = 0;
   g_rules[r].bull_bound_exit_time    = 0;
   g_rules[r].bear_bound_exit_time    = 0;
   for(int c = 0; c < cand_total && c < 2; c++)
   {
      datetime bar_t = (datetime)SeriesInfoInteger(g_rules[r].symbol, cand_tf[c], SERIES_LASTBAR_DATE);
      if(bar_t > 0)
      {
         g_rules[r].bull_last_checked_bar[c] = bar_t;
         g_rules[r].bear_last_checked_bar[c] = bar_t;
      }
   }
}

//+------------------------------------------------------------------+
//| EVALUATE COMPLETED SEQUENTIAL CYCLE (MULTI-TP NET PROFIT)        |
//| Updates per-direction post-loss SL lock (BUY / SELL independent) |
//+------------------------------------------------------------------+
void EvaluateClosedSeqCycle(const int r)
{
   if(!g_rules[r].seq_cycle_active || g_rules[r].seq_cycle_ticket_cnt <= 0)
      return;
   
   bool any_still_open = false;
   for(int k = 0; k < g_rules[r].seq_cycle_ticket_cnt; k++)
   {
      ulong tkt = g_rules[r].seq_cycle_tickets[k];
      if(tkt == 0) continue;
      if(PositionSelectByTicket(tkt))
      {
         any_still_open = true;
         double live_sl = PositionGetDouble(POSITION_SL);
         if(live_sl > 0.0)
            g_rules[r].seq_cycle_sl = live_sl;
      }
   }
   if(any_still_open) return; // Wait until entire cycle (all Multi-TP tiers) is closed
   
   double total_net_profit = 0.0;
   double last_close_price = 0.0;
   double final_sl = g_rules[r].seq_cycle_sl;
   
   for(int k = 0; k < g_rules[r].seq_cycle_ticket_cnt; k++)
   {
      ulong pos_id = g_rules[r].seq_cycle_tickets[k];
      if(pos_id == 0) continue;
      if(HistorySelectByPosition(pos_id))
      {
         int deals = HistoryDealsTotal();
         for(int d = 0; d < deals; d++)
         {
            ulong dtkt = HistoryDealGetTicket(d);
            if(dtkt == 0) continue;
            total_net_profit += HistoryDealGetDouble(dtkt, DEAL_PROFIT)
                              + HistoryDealGetDouble(dtkt, DEAL_SWAP)
                              + HistoryDealGetDouble(dtkt, DEAL_COMMISSION);
            long entry_type = HistoryDealGetInteger(dtkt, DEAL_ENTRY);
            if(entry_type == DEAL_ENTRY_OUT || entry_type == DEAL_ENTRY_INOUT || entry_type == DEAL_ENTRY_OUT_BY)
            {
               double d_sl = HistoryDealGetDouble(dtkt, DEAL_SL);
               if(d_sl > 0.0) final_sl = d_sl;
               last_close_price = HistoryDealGetDouble(dtkt, DEAL_PRICE);
            }
         }
      }
   }
   
   double ref_sl = (final_sl > 0.0) ? final_sl : last_close_price;
   if(total_net_profit < 0.0 && ref_sl > 0.0)
   {
      if(g_rules[r].seq_cycle_dir == POSITION_TYPE_BUY)
      {
         g_rules[r].buy_loss_lock    = true;
         g_rules[r].buy_last_loss_sl = ref_sl;
         PrintFormat("[POST-LOSS LOCK] Rule #%d %s BUY cycle closed at loss (%.2f). Next BUY must be Ask < %.5f (fixed, no 1.5x TF grace).",
                     r + 1, g_rules[r].symbol, total_net_profit, ref_sl);
      }
      else
      {
         g_rules[r].sell_loss_lock    = true;
         g_rules[r].sell_last_loss_sl = ref_sl;
         PrintFormat("[POST-LOSS LOCK] Rule #%d %s SELL cycle closed at loss (%.2f). Next SELL must be Bid > %.5f (fixed, no 1.5x TF grace).",
                     r + 1, g_rules[r].symbol, total_net_profit, ref_sl);
      }
   }
   else if(total_net_profit > 0.0)
   {
      SlReverseEndChain(r, g_rules[r].symbol);
      if(g_rules[r].seq_cycle_dir == POSITION_TYPE_BUY && g_rules[r].buy_loss_lock)
      {
         g_rules[r].buy_loss_lock    = false;
         g_rules[r].buy_last_loss_sl = 0.0;
         PrintFormat("[POST-LOSS RESET] Rule #%d %s BUY cycle closed in profit (+%.2f). BUY entry conditions restored to normal.",
                     r + 1, g_rules[r].symbol, total_net_profit);
      }
      else if(g_rules[r].seq_cycle_dir == POSITION_TYPE_SELL && g_rules[r].sell_loss_lock)
      {
         g_rules[r].sell_loss_lock    = false;
         g_rules[r].sell_last_loss_sl = 0.0;
         PrintFormat("[POST-LOSS RESET] Rule #%d %s SELL cycle closed in profit (+%.2f). SELL entry conditions restored to normal.",
                     r + 1, g_rules[r].symbol, total_net_profit);
      }
   }
   
   g_rules[r].seq_cycle_active     = false;
   g_rules[r].seq_cycle_ticket_cnt = 0;
}

//+------------------------------------------------------------------+
//| HELPERS FOR PARTIAL CLOSE MONEY/RISK & RE-ATTACH SAFETY          |
//+------------------------------------------------------------------+
double ComputeMoneyForPriceDist(const string sym, const double price_dist, const double volume)
{
   if(price_dist <= 0.0 || volume <= 0.0) return 0.0;
   double tick_size  = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   double tick_value = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE);
   if(tick_size <= 0.0 || tick_value <= 0.0) return 0.0;
   return (price_dist / tick_size) * tick_value * volume;
}

bool HasPositionPartialCloseHistory(const ulong pos_id)
{
   if(pos_id == 0 || !HistorySelectByPosition(pos_id)) return false;
   int deals = HistoryDealsTotal();
   for(int d = 0; d < deals; d++)
   {
      ulong dtkt = HistoryDealGetTicket(d);
      if(dtkt == 0) continue;
      long entry_type = HistoryDealGetInteger(dtkt, DEAL_ENTRY);
      if(entry_type == DEAL_ENTRY_OUT || entry_type == DEAL_ENTRY_INOUT)
         return true; // Position already has an outgoing partial-close deal
   }
   return false;
}

//+------------------------------------------------------------------+
//| COUNT OPEN TRADES FOR THIS EA ON THIS SYMBOL                     |
//+------------------------------------------------------------------+
int CountOpenPositions(const string sym, ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)-1)
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(m_position.SelectByIndex(i))
      {
         if(m_position.Symbol() == sym && m_position.Magic() == InpMagicNumber)
         {
            if(ptype == (ENUM_POSITION_TYPE)-1 || m_position.PositionType() == ptype)
               count++;
         }
      }
   }
   return count;
}

//+------------------------------------------------------------------+
//| TRUE RANGE & EWMA TR REALTIME VOLATILITY ENGINE                  |
//+------------------------------------------------------------------+
double GetTrueRange(const string sym, const ENUM_TIMEFRAMES tf, int shift = 0)
{
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   if(CopyRates(sym, tf, shift, 2, rates) < 2)
   {
      double h = iHigh(sym, tf, shift);
      double l = iLow(sym, tf, shift);
      return MathMax(0.0, h - l);
   }
   double cur_h  = rates[0].high;
   double cur_l  = rates[0].low;
   double prev_c = rates[1].close;
   
   double r1 = cur_h - cur_l;
   double r2 = MathAbs(cur_h - prev_c);
   double r3 = MathAbs(cur_l - prev_c);
   return MathMax(r1, MathMax(r2, r3));
}

double GetEWMA_TR(const string sym, const ENUM_TIMEFRAMES tf, int barsToUse = 30, double lambda = 0.90)
{
   if(barsToUse < 5) barsToUse = 5;
   if(lambda <= 0.0 || lambda >= 1.0) lambda = 0.90;
   
   // Seed EWMA with oldest completed bar in window
   double ewma = GetTrueRange(sym, tf, barsToUse);
   for(int i = barsToUse - 1; i >= 1; i--)
   {
      double tr = GetTrueRange(sym, tf, i);
      ewma = lambda * ewma + (1.0 - lambda) * tr;
   }
   return ewma;
}

//+------------------------------------------------------------------+
//| POSITION TICKET RESOLVER & AUTO-ADOPTION SYSTEM                  |
//+------------------------------------------------------------------+
ulong ResolvePositionTicket(ulong order_ticket, ulong deal_ticket, string sym)
{
   // 1. Coba verifikasi apakah order_ticket langsung valid sebagai tiket posisi di broker
   if(order_ticket > 0 && PositionSelectByTicket(order_ticket))
      return order_ticket;
      
   // 2. Coba periksa deal history untuk mendapatkan DEAL_POSITION_ID
   if(deal_ticket > 0 && HistoryDealSelect(deal_ticket))
   {
      ulong pos_id = (ulong)HistoryDealGetInteger(deal_ticket, DEAL_POSITION_ID);
      if(pos_id > 0 && PositionSelectByTicket(pos_id))
         return pos_id;
   }
   
   // 3. Fallback: Cari posisi terbuka paling baru di simbol ini milik Magic EA kita
   ulong best_ticket = 0;
   datetime best_time = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tkt = PositionGetTicket(i);
      if(tkt > 0)
      {
         if(PositionGetString(POSITION_SYMBOL) == sym && PositionGetInteger(POSITION_MAGIC) == InpMagicNumber)
         {
            datetime pos_time = (datetime)PositionGetInteger(POSITION_TIME);
            if(pos_time >= best_time)
            {
               best_time = pos_time;
               best_ticket = tkt;
            }
         }
      }
   }
   return best_ticket;
}

void AdoptOpenEAPositions()
{
   // Murni mengadopsi posisi yang dibuka oleh EA ini (m_position.Magic() == InpMagicNumber).
   // Order manual (magic 0) atau EA lain TIDAK AKAN disentuh!
   int total_pos = PositionsTotal();
   if(total_pos == 0) return;
   
   int total_rules = ArraySize(g_rules);
   
   for(int i = 0; i < total_pos; i++)
   {
      ulong tkt = PositionGetTicket(i);
      if(tkt == 0) continue;
      
      if(!m_position.SelectByTicket(tkt)) continue;
      
      // Strict Filter: Hanya posisi milik EA kita
      if(m_position.Magic() != InpMagicNumber) continue;
      
      string sym = m_position.Symbol();
      ENUM_POSITION_TYPE ptype = m_position.PositionType();
      double open_p = m_position.PriceOpen();
      double tp_p   = m_position.TakeProfit();
      datetime open_t = (datetime)m_position.Time();
      
      // Cek apakah tiket posisi ini sudah aktif dalam tracking list
      bool already_tracked = false;
      int t_size = ArraySize(g_tracking_list);
      for(int k = 0; k < t_size; k++)
      {
         if(g_tracking_list[k].ticket == tkt && g_tracking_list[k].active)
         {
            already_tracked = true;
            break;
         }
      }
      if(already_tracked) continue;
      
      // Cari konfigurasi rule yang paling relevan untuk simbol ini
      ENUM_TIMEFRAMES adopted_tf = _Period;
      double trail_dist = InpMaxDistATR;
      double atr_mult   = InpRelVolThreshold;
      double be_rem_pct = InpTrailBERemDistPct;
      double ext_rem_pct= InpTrailExtRemDistPct;
      ENUM_TRAIL_BE_MODE be_mode = InpTrailBEMode;
      double be_profit_mult      = InpTrailBEProfitMult;
      bool trail_enabled         = true;
      bool partial_enabled       = InpEnablePartial;
      ENUM_PARTIAL_MODE p_mode   = InpPartialMode;
      double p_val               = InpPartialValue;
      
      bool found_rule = false;
      for(int r = 0; r < total_rules; r++)
      {
         if(g_rules[r].symbol == sym)
         {
            // Cocokkan arah jika memungkinkan
            if((ptype == POSITION_TYPE_BUY  && (g_rules[r].direction == TRADE_DIR_BUY  || g_rules[r].direction == TRADE_DIR_BOTH)) ||
               (ptype == POSITION_TYPE_SELL && (g_rules[r].direction == TRADE_DIR_SELL || g_rules[r].direction == TRADE_DIR_BOTH)))
            {
               adopted_tf      = g_rules[r].timeframe;
               trail_dist      = g_rules[r].trail_max_dist;
               atr_mult        = g_rules[r].atr_multiplier;
               be_mode         = g_rules[r].be_mode;
               be_profit_mult  = (g_rules[r].trail_be_profit_mult > 0) ? g_rules[r].trail_be_profit_mult : InpTrailBEProfitMult;
               be_rem_pct      = g_rules[r].trail_be_rem_dist_pct;
               ext_rem_pct     = g_rules[r].trail_ext_rem_dist_pct;
               trail_enabled   = g_rules[r].enable_trail;
               partial_enabled = g_rules[r].enable_partial;
               p_mode          = g_rules[r].partial_mode;
               p_val           = g_rules[r].partial_value;
               found_rule      = true;
               break;
            }
         }
      }
      
      if(!found_rule)
      {
         // Jika rule spesifik dihapus tapi posisinya masih open, pakai default trail rule
         trail_enabled   = true;
         partial_enabled = InpEnablePartial;
         adopted_tf      = _Period;
      }
      
      if(!trail_enabled && !partial_enabled) continue;
      
      // Group adopted sibling positions (opened within 5s on same symbol & direction) under one cycle_id
      ulong adopt_cycle_id = 0;
      for(int k = 0; k < t_size; k++)
      {
         if(!g_tracking_list[k].active || g_tracking_list[k].symbol != sym) continue;
         if(PositionSelectByTicket(g_tracking_list[k].ticket))
         {
            if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == ptype)
            {
               datetime peer_t = (datetime)PositionGetInteger(POSITION_TIME);
               if(MathAbs((long)(open_t - peer_t)) <= 5)
               {
                  adopt_cycle_id = g_tracking_list[k].cycle_id;
                  break;
               }
            }
         }
      }
      m_position.SelectByTicket(tkt);
      if(adopt_cycle_id == 0) adopt_cycle_id = ++g_next_cycle_id;
      
      double atr100 = CalculateATR100(sym, AtrBaseTF(adopted_tf), InpATRPeriod);
      RegisterPositionTracking(tkt, sym, adopted_tf, atr100, open_p, tp_p, trail_dist, atr_mult, be_rem_pct, ext_rem_pct, be_mode, be_profit_mult, adopt_cycle_id, trail_enabled, trail_enabled, trail_enabled, partial_enabled, p_mode, p_val);
      PrintFormat("[AUTO-ADOPT] Position #%I64u on %s (Magic: %I64u) adopted (TF: %s | Trail: %s | Partial: %s | BE Mode: %s | D: %.1f | RV: %.2f)",
                  tkt, sym, (ulong)m_position.Magic(), EnumToString(adopted_tf), trail_enabled ? "ON" : "OFF", partial_enabled ? "ON" : "OFF",
                  (be_mode == TRAIL_BE_PROFIT ? "PROFIT" : "PROXIMITY"), trail_dist, atr_mult);
   }
}

//+------------------------------------------------------------------+
//| POSITION TRACKING MANAGEMENT (AUTO TRAIL SL/TP & PARTIAL CLOSE)  |
//+------------------------------------------------------------------+
void RegisterPositionTracking(ulong ticket, string sym, ENUM_TIMEFRAMES tf, double atr100, double open_p, double tp_p, double trail_dist, double atr_mult, double be_rem_dist_pct, double ext_rem_dist_pct, ENUM_TRAIL_BE_MODE be_mode = TRAIL_BE_PROXIMITY, double be_profit_mult = 1.5, ulong cycle_id = 0, bool enable_trail = true, bool enable_trail_be = true, bool enable_trail_sltp = true, bool enable_partial = false, ENUM_PARTIAL_MODE partial_mode = PARTIAL_MONEY, double partial_value = 50.0)
{
   double rem_pct = (be_rem_dist_pct > 0) ? (be_rem_dist_pct > 1.0 ? be_rem_dist_pct / 100.0 : be_rem_dist_pct) : InpTrailBERemDistPct;
   double ext_pct = (ext_rem_dist_pct > 0) ? (ext_rem_dist_pct > 1.0 ? ext_rem_dist_pct / 100.0 : ext_rem_dist_pct) : InpTrailExtRemDistPct;
   double init_ewma = GetEWMA_TR(sym, AtrBaseTF(tf), InpEWMABars, InpEWMALambda);
   if(init_ewma <= 0) init_ewma = atr100;
   if(init_ewma <= 0) init_ewma = SymbolInfoDouble(sym, SYMBOL_POINT) * 10;
   
   double init_sl_dist = 0.0;
   double init_vol     = 0.0;
   double init_risk    = 0.0;
   bool is_already_be  = false;
   bool already_partial= HasPositionPartialCloseHistory(ticket);
   if(m_position.SelectByTicket(ticket))
   {
      double cur_pos_sl = m_position.StopLoss();
      ENUM_POSITION_TYPE ptype = m_position.PositionType();
      init_vol = m_position.Volume();
      if(cur_pos_sl > 0)
      {
         init_sl_dist = MathAbs(open_p - cur_pos_sl);
         init_risk    = ComputeMoneyForPriceDist(sym, init_sl_dist, init_vol);
      }
      else if(tp_p > 0.0)
      {
         init_sl_dist = MathAbs(tp_p - open_p) * 0.5;
         if(init_sl_dist > 0.0) init_risk = ComputeMoneyForPriceDist(sym, init_sl_dist, init_vol);
      }
      if(init_risk <= 0.0 && atr100 > 0.0)
      {
         init_sl_dist = atr100 * 0.5;
         init_risk = ComputeMoneyForPriceDist(sym, init_sl_dist, init_vol);
      }
      
      double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
      if(pt <= 0) pt = _Point;
      if(pt <= 0) pt = 0.00001;
      double eps = pt * 0.5;
      if(ptype == POSITION_TYPE_BUY  && cur_pos_sl >= (open_p - eps)) is_already_be = true;
      if(ptype == POSITION_TYPE_SELL && cur_pos_sl > 0 && cur_pos_sl <= (open_p + eps)) is_already_be = true;
   }
   ulong eff_cycle_id = (cycle_id > 0) ? cycle_id : ++g_next_cycle_id;

   int size = ArraySize(g_tracking_list);
   for(int i = 0; i < size; i++)
   {
      if(g_tracking_list[i].ticket == ticket)
      {
         bool was_active = g_tracking_list[i].active;
         g_tracking_list[i].symbol            = sym;
         g_tracking_list[i].timeframe         = tf;
         g_tracking_list[i].enable_trail      = enable_trail;
         g_tracking_list[i].enable_trail_be   = enable_trail_be;
         g_tracking_list[i].enable_trail_sltp = enable_trail_sltp;
         g_tracking_list[i].enable_partial    = enable_partial;
         g_tracking_list[i].partial_mode      = partial_mode;
         g_tracking_list[i].partial_value     = partial_value;
         g_tracking_list[i].trail_max_dist    = (trail_dist > 0) ? trail_dist : InpMaxDistATR;
         g_tracking_list[i].atr_multiplier    = (atr_mult > 0)   ? atr_mult   : InpRelVolThreshold;
         g_tracking_list[i].trail_be_rem_dist_pct  = rem_pct;
         g_tracking_list[i].trail_ext_rem_dist_pct = ext_pct;
         g_tracking_list[i].be_mode           = be_mode;
         g_tracking_list[i].trail_be_profit_mult = (be_profit_mult > 0) ? be_profit_mult : 1.5;
         if(!was_active)
         {
            g_tracking_list[i].cycle_id          = eff_cycle_id;
            g_tracking_list[i].partial_done      = already_partial;
            g_tracking_list[i].initial_volume    = init_vol;
            g_tracking_list[i].initial_risk_money= init_risk;
            g_tracking_list[i].initial_atr100    = atr100;
            g_tracking_list[i].initial_tp_dist   = (tp_p > 0) ? MathAbs(tp_p - open_p) : 0.0;
            g_tracking_list[i].prev_tp_level     = 0.0;
            g_tracking_list[i].trail_cycle       = 0;
            g_tracking_list[i].initial_ewma_tr   = init_ewma;
            if(init_sl_dist > 0) g_tracking_list[i].initial_sl_dist = init_sl_dist;
            g_tracking_list[i].be_applied        = is_already_be;
            g_tracking_list[i].manual_disarm_time= 0;
            g_tracking_list[i].extend_bar_time   = 0;
            g_tracking_list[i].last_decay_bar_time = 0;
            g_tracking_list[i].last_killswitch_bar_time = 0;
         }
         else
         {
            if(g_tracking_list[i].cycle_id == 0) g_tracking_list[i].cycle_id = eff_cycle_id;
            if(g_tracking_list[i].initial_ewma_tr <= 0) g_tracking_list[i].initial_ewma_tr = init_ewma;
            if(g_tracking_list[i].initial_tp_dist <= 0 && tp_p > 0) g_tracking_list[i].initial_tp_dist = MathAbs(tp_p - open_p);
            if(init_sl_dist > 0 && g_tracking_list[i].initial_sl_dist <= 0) g_tracking_list[i].initial_sl_dist = init_sl_dist;
            if(init_risk > 0 && g_tracking_list[i].initial_risk_money <= 0) g_tracking_list[i].initial_risk_money = init_risk;
            if(is_already_be) g_tracking_list[i].be_applied = true;
            if(already_partial) g_tracking_list[i].partial_done = true;
         }
         g_tracking_list[i].active            = true;
         return;
      }
   }
   
   ArrayResize(g_tracking_list, size + 1);
   g_tracking_list[size].ticket            = ticket;
   g_tracking_list[size].symbol            = sym;
   g_tracking_list[size].timeframe         = tf;
   g_tracking_list[size].cycle_id          = eff_cycle_id;
   g_tracking_list[size].enable_trail      = enable_trail;
   g_tracking_list[size].enable_trail_be   = enable_trail_be;
   g_tracking_list[size].enable_trail_sltp = enable_trail_sltp;
   g_tracking_list[size].enable_partial    = enable_partial;
   g_tracking_list[size].partial_mode      = partial_mode;
   g_tracking_list[size].partial_value     = partial_value;
   g_tracking_list[size].partial_done      = already_partial;
   g_tracking_list[size].initial_volume    = init_vol;
   g_tracking_list[size].initial_risk_money= init_risk;
   g_tracking_list[size].initial_atr100    = atr100;
   g_tracking_list[size].initial_tp_dist   = (tp_p > 0) ? MathAbs(tp_p - open_p) : 0.0;
   g_tracking_list[size].prev_tp_level     = 0.0;
   g_tracking_list[size].trail_cycle       = 0;
   g_tracking_list[size].trail_max_dist    = (trail_dist > 0) ? trail_dist : InpMaxDistATR;
   g_tracking_list[size].atr_multiplier    = (atr_mult > 0)   ? atr_mult   : InpRelVolThreshold;
   g_tracking_list[size].trail_be_rem_dist_pct  = rem_pct;
   g_tracking_list[size].trail_ext_rem_dist_pct = ext_pct;
   g_tracking_list[size].be_mode           = be_mode;
   g_tracking_list[size].trail_be_profit_mult = (be_profit_mult > 0) ? be_profit_mult : 1.5;
   g_tracking_list[size].initial_ewma_tr   = init_ewma;
   g_tracking_list[size].initial_sl_dist   = init_sl_dist;
   g_tracking_list[size].be_applied        = is_already_be;
   g_tracking_list[size].manual_disarm_time= 0;
   g_tracking_list[size].extend_bar_time   = 0;
   g_tracking_list[size].last_decay_bar_time = 0;
   g_tracking_list[size].last_killswitch_bar_time = 0;
   g_tracking_list[size].active            = true;
}

void SyncTrackingConfigForRule(int r)
{
   if(r < 0 || r >= ArraySize(g_rules)) return;
   string sym = g_rules[r].symbol;
   ENUM_TRADE_DIRECTION dir = g_rules[r].direction;
   double rem_pct = (g_rules[r].trail_be_rem_dist_pct > 0) ? (g_rules[r].trail_be_rem_dist_pct > 1.0 ? g_rules[r].trail_be_rem_dist_pct / 100.0 : g_rules[r].trail_be_rem_dist_pct) : InpTrailBERemDistPct;
   double ext_pct = (g_rules[r].trail_ext_rem_dist_pct > 0) ? (g_rules[r].trail_ext_rem_dist_pct > 1.0 ? g_rules[r].trail_ext_rem_dist_pct / 100.0 : g_rules[r].trail_ext_rem_dist_pct) : InpTrailExtRemDistPct;
   double mult    = (g_rules[r].trail_be_profit_mult > 0) ? g_rules[r].trail_be_profit_mult : InpTrailBEProfitMult;
   int size = ArraySize(g_tracking_list);
   for(int i = 0; i < size; i++)
   {
      if(!g_tracking_list[i].active || g_tracking_list[i].symbol != sym) continue;
      if(!m_position.SelectByTicket(g_tracking_list[i].ticket)) continue;
      ENUM_POSITION_TYPE ptype = m_position.PositionType();
      if(dir == TRADE_DIR_BUY  && ptype != POSITION_TYPE_BUY)  continue;
      if(dir == TRADE_DIR_SELL && ptype != POSITION_TYPE_SELL) continue;
      g_tracking_list[i].timeframe              = g_rules[r].timeframe;
      g_tracking_list[i].enable_trail           = (g_rules[r].enable_trail_be || g_rules[r].enable_trail_sltp);
      g_tracking_list[i].enable_trail_be        = g_rules[r].enable_trail_be;
      g_tracking_list[i].enable_trail_sltp      = g_rules[r].enable_trail_sltp;
      g_tracking_list[i].enable_partial         = g_rules[r].enable_partial;
      g_tracking_list[i].partial_mode           = g_rules[r].partial_mode;
      g_tracking_list[i].partial_value          = g_rules[r].partial_value;
      g_tracking_list[i].trail_max_dist         = (g_rules[r].trail_max_dist > 0) ? g_rules[r].trail_max_dist : InpMaxDistATR;
      g_tracking_list[i].atr_multiplier         = (g_rules[r].atr_multiplier > 0) ? g_rules[r].atr_multiplier : InpRelVolThreshold;
      g_tracking_list[i].trail_be_rem_dist_pct  = rem_pct;
      g_tracking_list[i].trail_ext_rem_dist_pct = ext_pct;
      g_tracking_list[i].be_mode                = g_rules[r].be_mode;
      g_tracking_list[i].trail_be_profit_mult   = mult;
   }
}

//+------------------------------------------------------------------+
//| Detected Mode (inline)                                            |
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| Detected Mode: manual pending -> child rules + marker pendings    |
//+------------------------------------------------------------------+

#define MR_DET_COMMENT_TAG "DET"
#define MR_DET_HANDOFF_SPREAD_MULT 5.0
#define MR_DET_HANDOFF_EMERGENCY_PT 5.0

string DetectedPendFilterToken(const ENUM_DETECTED_PEND_FILTER f)
{
   if(f == DET_PEND_LIMIT) return "DET:LIM";
   if(f == DET_PEND_STOP)  return "DET:STP";
   return "DET:LS";
}

ENUM_DETECTED_PEND_FILTER DetectedPendFilterFromToken(string s)
{
   StringTrimLeft(s);
   StringTrimRight(s);
   StringToUpper(s);
   if(s == "DET:LIM") return DET_PEND_LIMIT;
   if(s == "DET:STP")  return DET_PEND_STOP;
   return DET_PEND_BOTH;
}

string DetectedPendFilterBtnLabel(const ENUM_DETECTED_PEND_FILTER f)
{
   if(f == DET_PEND_LIMIT) return "LIMIT ONLY";
   if(f == DET_PEND_STOP)  return "STOP ONLY";
   return "LIMIT & STOP";
}

void CycleDetectedPendFilter(int &slot)
{
   slot++;
   if(slot > DET_PEND_STOP) slot = DET_PEND_BOTH;
}

bool DetectedParentPendingOk(const int parent, const ENUM_ORDER_TYPE ot)
{
   string tok = g_rules[parent].bull_price_filter;
   if(StringFind(tok, "DET:") != 0)
      tok = g_rules[parent].bear_price_filter;
   ENUM_DETECTED_PEND_FILTER pf = DetectedPendFilterFromToken(tok);
   bool is_lim = (ot == ORDER_TYPE_BUY_LIMIT || ot == ORDER_TYPE_SELL_LIMIT);
   bool is_stp = (ot == ORDER_TYPE_BUY_STOP || ot == ORDER_TYPE_SELL_STOP);
   if(pf == DET_PEND_LIMIT) return is_lim;
   if(pf == DET_PEND_STOP)  return is_stp;
   return is_lim || is_stp;
}

void DetectedOnChildSignalEntry(const int child_idx)
{
   if(!IsDetectedChildRule(child_idx)) return;
   if(g_rules[child_idx].orders_opened_count < 1) return;
   ulong sid = g_rules[child_idx].detected_source_id;
   int sib_cnt = 0;
   if(sid > 0)
   {
      for(int s = 0; s < ArraySize(g_rules); s++)
         if(IsDetectedChildRule(s) && g_rules[s].detected_source_id == sid)
            sib_cnt++;
   }
   bool race_group = (sib_cnt > 1);
   int mo = g_rules[child_idx].max_orders;
   bool quota_done = (mo <= 0) || (g_rules[child_idx].orders_opened_count >= mo);

   if(race_group)
   {
      PrintFormat("Detected: sinyal menang child #%d — purge grup race %I64u", child_idx + 1, sid);
      if(sid > 0)
         g_detected_deferred_purge_sid = sid;
      for(int c = 0; c < ArraySize(g_rules); c++)
      {
         if(!IsDetectedChildRule(c)) continue;
         if(g_rules[c].detected_source_id != sid) continue;
         DetectedDeleteMarker(c);
      }
   }
   else if(quota_done)
   {
      PrintFormat("Detected: child #%d kuota %dx habis — bersihkan child", child_idx + 1, mo);
      DetectedDeleteMarker(child_idx);
      if(sid > 0)
         g_detected_deferred_purge_sid = sid;
      else
         DetectedRemoveChildRule(child_idx);
   }
   else
   {
      PrintFormat("Detected: child #%d entri %d/%d — penanda dihapus, child menunggu sinyal lagi",
                  child_idx + 1, g_rules[child_idx].orders_opened_count, mo);
      DetectedDeleteMarker(child_idx);
   }
   SaveStateToFile();
   UpdateDashboardUI();
}


bool DetectedDeleteManualPending(const ulong ticket)
{
   if(!DetectedOrderInfoSelectByTicket(ticket)) return false;
   m_trade.SetExpertMagicNumber(InpMagicNumber);
   if(m_trade.OrderDelete(ticket))
      return true;
   MqlTradeRequest req;
   MqlTradeResult res;
   ZeroMemory(req);
   ZeroMemory(res);
   req.action = TRADE_ACTION_REMOVE;
   req.order  = ticket;
   req.symbol = m_order.Symbol();
   if(OrderSend(req, res) && res.retcode == TRADE_RETCODE_DONE)
      return true;
   return false;
}

bool DetectedModifyMarkerComment(const ulong ticket, const string cmt)
{
   if(!DetectedOrderInfoSelectByTicket(ticket)) return false;
   MqlTradeRequest req;
   MqlTradeResult res;
   ZeroMemory(req);
   ZeroMemory(res);
   req.action     = TRADE_ACTION_MODIFY;
   req.order      = ticket;
   req.symbol     = m_order.Symbol();
   req.price      = m_order.PriceOpen();
   req.sl         = m_order.StopLoss();
   req.tp         = m_order.TakeProfit();
   req.type       = m_order.OrderType();
   req.type_time  = (ENUM_ORDER_TYPE_TIME)m_order.TypeTime();
   req.expiration = m_order.TimeExpiration();
   req.magic      = InpMagicNumber;
   req.comment    = cmt;
   m_trade.SetTypeFillingBySymbol(req.symbol);
   if(OrderSend(req, res) && res.retcode == TRADE_RETCODE_DONE)
      return true;
   return false;
}

bool DetectedOrderInfoSelectByTicket(const ulong ticket)
{
   if(ticket == 0) return false;
   if(m_order.Select(ticket)) return true;
   if(OrderSelect(ticket) && m_order.Select(ticket)) return true;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
      if(m_order.SelectByIndex(i) && m_order.Ticket() == ticket)
         return true;
   return false;
}

bool DetectedSelectOrderPoolIndex(const int idx)
{
   if(idx < 0 || idx >= OrdersTotal()) return false;
   if(m_order.SelectByIndex(idx)) return true;
   ulong t = OrderGetTicket(idx);
   if(t == 0) return false;
   if(m_order.Select(t)) return true;
   if(OrderSelect(t))
      return m_order.Select(t);
   return false;
}

bool DetectedIsManualPendingMagic(const ulong mag)
{
   return (mag != InpMagicNumber);
}

bool DetectedIsOurMarkerPending()
{
   if(m_order.Magic() != InpMagicNumber) return false;
   string c = m_order.Comment();
   return (StringGetCharacter(c, 0) == 'R' && StringFind(c, MR_DET_COMMENT_TAG) >= 0);
}

bool DetectedOrderTypeOk(const ENUM_ORDER_TYPE t)
{
   return (t == ORDER_TYPE_BUY_LIMIT || t == ORDER_TYPE_SELL_LIMIT ||
           t == ORDER_TYPE_BUY_STOP || t == ORDER_TYPE_SELL_STOP);
}

bool IsDetectedParentRule(const int r)
{
   if(r < 0 || r >= ArraySize(g_rules)) return false;
   if(g_rules[r].detected_parent_idx >= 0) return false;
   return (g_rules[r].detected_mode || g_rules[r].direction == TRADE_DIR_DETECTED);
}

bool IsDetectedChildRule(const int r)
{
   return (r >= 0 && r < ArraySize(g_rules) && g_rules[r].detected_parent_idx >= 0);
}

void InitDetectedFields(AutoTraderRule &rule)
{
   rule.detected_mode            = false;
   rule.detected_parent_idx      = -1;
   rule.detected_source_id       = 0;
   rule.detected_marker_ticket   = 0;
   rule.detected_range_width     = 0.0;
   rule.detected_has_range       = false;
   rule.detected_range_high_side = true;
   rule.detected_marker_type     = ORDER_TYPE_BUY_LIMIT;
   rule.detected_anchor_price    = 0.0;
   rule.detected_bound_anchor      = 0.0;
   rule.detected_marker_watch_open = 0.0;
   rule.detected_marker_watch_sl   = 0.0;
   rule.detected_marker_watch_tp   = 0.0;
   rule.detected_marker_price    = 0.0;
   rule.detected_race_winner       = false;
   rule.detected_trade_tp_target = 0.0;
   rule.enable_trail_be = rule.enable_trail;
   rule.enable_trail_sltp = rule.enable_trail;
   rule.continuation_no_be = false;
   rule.enable_standalone_reject_ks = false;
}


void ApplyGridFormDefaults(const bool detected_parent = false)
{
   g_form_trail_on       = false;
   g_form_trail_be_on    = false;
   g_form_trail_sltp_on  = false;
   FormSyncLegacyTrailOn();
   g_form_partial_on     = false;
   g_form_entry_mult     = 1;
   g_form_multi_tp       = 1;
   g_form_grid_max_layers = detected_parent ? 6 : InpGridMaxLayers;
   g_form_grid_lot_mult   = InpGridLotMult;
   g_form_grid_step_atr     = InpGridStepAtrMult;
   g_form_grid_step_exp     = InpGridStepExpand;
   g_form_grid_basket_tp    = InpGridBasketTpMoney;
   g_form_grid_trail_start  = InpGridTrailStart;
   g_form_grid_trail_step   = InpGridTrailStep;
   g_form_grid_thrust_mult  = InpGridThrustHoldMult;
   g_form_grid_emerg_sl     = InpGridEmergencySl;
   g_form_grid_cut_rev      = InpGridCutReversal;
   g_form_grid_block_rev    = InpGridBlockLayer;
   g_form_grid_counter      = InpGridAllowCounter;
}

void ApplyDetectedParentFormDefaults()
{
   g_form_sig_eng      = InpDefaultSigEng;
   g_form_sig_hmr      = InpDefaultSigHmrSS;
   g_form_sig_stoch    = InpDefaultSigStochHA;
   g_form_sig_bound    = InpDefaultSigBoundRepeat;
   g_form_max_orders   = 0;
   g_form_rr           = 1.2;
   g_form_tp_mode      = TP_MODE_RR;
   g_form_continuation = true;
   g_form_cont_mode = 2;
   g_form_multi_tp     = 1;
   g_form_trail_on     = false;
   g_form_trail_be_on  = false;
   g_form_trail_sltp_on = false;
   g_form_standalone_reject_ks = false;
   FormSyncLegacyTrailOn();
   g_form_delay_close  = true;
   g_form_partial_on   = false;
   g_form_sg_mode      = START_GUARD_TIMER;
   g_form_sg_hour      = 0;
   g_form_sg_min       = 0;
   g_form_sg_sec       = 0;
}

void FormSyncContFromMode()
{
   g_form_continuation = (g_form_cont_mode > 0);
}

double FormDefaultLotVal(const ENUM_LOT_MODE mode)
{
   if(mode == LOT_FIXED) return InpFixedLot;
   if(mode == LOT_RISK_MONEY) return InpRiskMoney;
   return InpRiskPercent;
}

void SanitizeLotModeVal(ENUM_LOT_MODE &mode, double &val)
{
   if(mode != LOT_FIXED && mode != LOT_RISK_PCT && mode != LOT_RISK_MONEY)
      mode = InpLotMode;
   if(val <= 0.0)
   {
      val = FormDefaultLotVal(mode);
      return;
   }
   if(mode == LOT_RISK_MONEY)
   {
      // ponytail: jangan timpa nilai user (mis. 15 USC); hanya sisa fixed-lot 0.01
      if(val <= 0.0 || MathAbs(val - InpFixedLot) < 1e-9)
         val = InpRiskMoney;
   }
   else if(mode == LOT_RISK_PCT)
   {
      if(val > 100.0 || MathAbs(val - InpFixedLot) < 1e-9)
         val = InpRiskPercent;
   }
}

void FormSanitizeLotValForMode()
{
   SanitizeLotModeVal(g_form_lot_mode, g_form_lot_val);
}

void SanitizeAllRulesLotValues()
{
   for(int i = 0; i < ArraySize(g_rules); i++)
      SanitizeLotModeVal(g_rules[i].lot_mode, g_rules[i].lot_value);
}

string FormLotEditText()
{
   if(g_form_lot_mode == LOT_RISK_PCT)
      return DoubleToString(g_form_lot_val, 1);
   return DoubleToString(g_form_lot_val, 2);
}

bool FormDirectionIsDetectedParent()
{
   return (g_form_direction == TRADE_DIR_DETECTED);
}

void FormClampContModeForDirection()
{
   if(!FormDirectionIsDetectedParent() && g_form_cont_mode >= 2)
      g_form_cont_mode = (g_form_cont_mode > 0 || g_form_continuation) ? 1 : 0;
   FormSyncContFromMode();
}

void ApplyNonDetectedFormDefaults()
{
   g_form_cont_mode = InpContinuationMode ? 1 : 0;
   FormSyncContFromMode();
   g_form_max_orders   = InpMaxOrders;
   g_form_multi_tp     = InpMultiTP;
   g_form_rr           = InpRiskRewardRatio;
   g_form_sig_eng      = InpDefaultSigEng;
   g_form_sig_hmr      = InpDefaultSigHmrSS;
   g_form_sig_stoch    = InpDefaultSigStochHA;
   g_form_sig_bound    = InpDefaultSigBoundRepeat;
   g_form_lot_mode     = InpLotMode;
   g_form_lot_val      = FormDefaultLotVal(InpLotMode);
}

void FormCycleContMode()
{
   if(FormDirectionIsDetectedParent())
   {
      g_form_cont_mode++;
      if(g_form_cont_mode > 2) g_form_cont_mode = 0;
   }
   else
      g_form_cont_mode = (g_form_cont_mode > 0) ? 0 : 1;
   FormSyncContFromMode();
}

bool DetectedParentSymbolMatch(const int parent, const string sym)
{
   string ps = g_rules[parent].symbol;
   StringTrimLeft(ps);
   StringTrimRight(ps);
   string pu = ps;
   StringToUpper(pu);
   if(pu == "ALL") return true;
   string p_fix = FindExactOrMarketWatchSymbol(g_rules[parent].symbol);
   if(p_fix == "") p_fix = g_rules[parent].symbol;
   string o_fix = FindExactOrMarketWatchSymbol(sym);
   if(o_fix == "") o_fix = sym;
   if(StringCompare(p_fix, o_fix, false) == 0) return true;
   if(StringCompare(g_rules[parent].symbol, sym, false) == 0) return true;
   string pu2 = p_fix; StringToUpper(pu2);
   string ou2 = o_fix; StringToUpper(ou2);
   if(StringFind(ou2, pu2) == 0 || StringFind(pu2, ou2) == 0) return true;
   return false;
}

int DetectedFindChildBySourceId(const ulong source_id)
{
   for(int i = 0; i < ArraySize(g_rules); i++)
   {
      if(g_rules[i].detected_source_id == source_id && source_id > 0
         && IsDetectedChildRule(i))
         return i;
   }
   return -1;
}

int DetectedFindChildByParentSource(const int parent_idx, const ulong source_id)
{
   if(parent_idx < 0 || source_id == 0) return -1;
   for(int i = 0; i < ArraySize(g_rules); i++)
   {
      if(IsDetectedChildRule(i) && g_rules[i].detected_parent_idx == parent_idx
         && g_rules[i].detected_source_id == source_id)
         return i;
   }
   return -1;
}

bool DetectedAnchorPricesMatch(const string sym, const double a, const double b, const int digits)
{
   if(a <= 0.0 || b <= 0.0) return false;
   double na = NormalizeDouble(a, digits);
   double nb = NormalizeDouble(b, digits);
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(pt <= 0) pt = _Point;
   if(pt <= 0) return (na == nb);
   return (MathAbs(na - nb) <= pt * 0.5);
}

bool DetectedSymbolsMatch(const string sym_a, const string sym_b)
{
   string a = FindExactOrMarketWatchSymbol(sym_a);
   if(a == "") a = sym_a;
   string b = FindExactOrMarketWatchSymbol(sym_b);
   if(b == "") b = sym_b;
   if(StringCompare(a, b, false) == 0) return true;
   string au = a; StringToUpper(au);
   string bu = b; StringToUpper(bu);
   if(StringFind(bu, au) == 0 || StringFind(au, bu) == 0) return true;
   return false;
}

bool DetectedPendingRangeMatchesChild(const int child_idx, const double user_p, const double user_sl, const int digits)
{
   if(!IsDetectedChildRule(child_idx)) return false;
   bool want_range = (user_sl > 0.0);
   if(g_rules[child_idx].detected_has_range != want_range) return false;
   if(!want_range) return true;
   double w = MathAbs(user_p - user_sl);
   bool high = (user_sl > user_p);
   string sym = g_rules[child_idx].symbol;
   if(!DetectedAnchorPricesMatch(sym, g_rules[child_idx].detected_range_width, w, digits)) return false;
   return (g_rules[child_idx].detected_range_high_side == high);
}

int DetectedFindChildByParentLevel(const int parent_idx, const string sym, const ENUM_ORDER_TYPE ot,
                                   const double anchor_price, const double user_sl, const int digits)
{
   if(parent_idx < 0) return -1;
   for(int i = 0; i < ArraySize(g_rules); i++)
   {
      if(!IsDetectedChildRule(i)) continue;
      if(g_rules[i].detected_parent_idx != parent_idx) continue;
      if(g_rules[i].detected_marker_type != ot) continue;
      if(!DetectedSymbolsMatch(g_rules[i].symbol, sym)) continue;
      if(!DetectedAnchorPricesMatch(sym, g_rules[i].detected_anchor_price, anchor_price, digits)) continue;
      if(!DetectedPendingRangeMatchesChild(i, anchor_price, user_sl, digits)) continue;
      return i;
   }
   return -1;
}

void DetectedRefreshMarkerPending(const int child_idx)
{
   if(!IsDetectedChildRule(child_idx)) return;
   ulong mk = g_rules[child_idx].detected_marker_ticket;
   if(mk > 0 && DetectedOrderAlive(mk))
   {
      if(DetectedOrderInfoSelectByTicket(mk))
      {
         string cmt = DetectedMarkerComment(child_idx);
         if(StringCompare(m_order.Comment(), cmt) != 0)
         {
            if(!DetectedModifyMarkerComment(mk, cmt))
               PrintFormat("Detected: gagal ubah komentar penanda #%I64u err=%d", mk, GetLastError());
            else
               DetectedMarkerSyncWatch(child_idx);
         }
         else
            DetectedMarkerSyncWatch(child_idx);
         return;
      }
   }
   if(g_rules[child_idx].detected_marker_price > 0.0)
      DetectedPlaceMarkerPending(child_idx);
}

ENUM_TRADE_DIRECTION DetectedDirectionFromOrderType(const ENUM_ORDER_TYPE t)
{
   if(t == ORDER_TYPE_BUY_LIMIT || t == ORDER_TYPE_BUY_STOP) return TRADE_DIR_BUY;
   return TRADE_DIR_SELL;
}

string DetectedFmtPrice(const double p, const int digits)
{
   return DoubleToString(p, digits);
}

string DetectedChildBoundLabel(const int r)
{
   if(r < 0 || r >= ArraySize(g_rules)) return "";
   string b = g_rules[r].bull_price_filter;
   string s = g_rules[r].bear_price_filter;
   if(b != "" && b != "ALL" && b != "BEBAS") return b;
   if(s != "" && s != "ALL" && s != "BEBAS") return s;
   return "";
}

string DetectedRuleTfTag(const int rule_idx)
{
   ENUM_TIMEFRAMES tf = g_rules[rule_idx].timeframe;
   string base = "TF";
   if(tf == PERIOD_M1) base = "M1";
   else if(tf == PERIOD_M5) base = "M5";
   else if(tf == PERIOD_M15) base = "M15";
   else if(tf == PERIOD_M30) base = "M30";
   else if(tf == PERIOD_H1) base = "H1";
   else if(tf == PERIOD_H4) base = "H4";
   else if(tf == PERIOD_D1) base = "D1";
   if(tf == PERIOD_M5 && g_rules[rule_idx].allow_m1_fallback)
      return base + "+M1";
   return base;
}

string DetectedMarkerComment(const int child_idx)
{
   string bound = DetectedChildBoundLabel(child_idx);
   string tft = DetectedRuleTfTag(child_idx);
   if(bound == "") bound = "ALL";
   int mo = g_rules[child_idx].max_orders;
   string mo_tag = (mo > 0) ? StringFormat("%dx", mo) : "UNL";
   bool has_tt = (g_rules[child_idx].detected_trade_tp_target > 0.0);
   string cmt = "";
   if(has_tt)
      cmt = StringFormat("DET/%s %s %s", bound, tft, mo_tag);
   else
      cmt = StringFormat("%s %s %s %s", MR_DET_COMMENT_TAG, bound, tft, mo_tag);
   if(StringLen(cmt) > 31)
   {
      if(has_tt)
         cmt = StringFormat("DET/%s %s", bound, mo_tag);
      else
         cmt = StringFormat("%s %s %s", MR_DET_COMMENT_TAG, bound, mo_tag);
   }
   if(StringLen(cmt) > 31)
      cmt = StringSubstr(cmt, 0, 31);
   if(StringLen(cmt) < 3)
      cmt = has_tt ? "DET/" : MR_DET_COMMENT_TAG;
   return cmt;
}

double DetectedMarkerTakeProfit(const int child_idx, const double entry_price, const int digits)
{
   double tp = NormalizeDouble(g_rules[child_idx].detected_anchor_price, digits); // TP penanda = titik pending awal
   if(tp <= 0.0 || entry_price <= 0.0) return 0.0;
   ENUM_ORDER_TYPE ot = g_rules[child_idx].detected_marker_type;
   bool is_buy = (ot == ORDER_TYPE_BUY_LIMIT || ot == ORDER_TYPE_BUY_STOP);
   if(is_buy && tp <= entry_price) return 0.0;
   if(!is_buy && tp >= entry_price) return 0.0;
   return tp;
}

void DetectedApplyBounds(const int r)
{
   if(!IsDetectedChildRule(r)) return;
   int digits = (int)SymbolInfoInteger(g_rules[r].symbol, SYMBOL_DIGITS);
   double anchor = g_rules[r].detected_bound_anchor;
   if(anchor <= 0.0) anchor = g_rules[r].detected_anchor_price;
   ENUM_ORDER_TYPE ot = g_rules[r].detected_marker_type;
   g_rules[r].bull_price_filter = "ALL";
   g_rules[r].bear_price_filter = "ALL";

   if(g_rules[r].detected_has_range)
   {
      double w = g_rules[r].detected_range_width;
      double lo, hi;
      if(g_rules[r].detected_range_high_side)
      {
         lo = anchor;
         hi = anchor + w;
      }
      else
      {
         lo = anchor - w;
         hi = anchor;
      }
      string band = DetectedFmtPrice(lo, digits) + "-" + DetectedFmtPrice(hi, digits);
      if(ot == ORDER_TYPE_BUY_LIMIT || ot == ORDER_TYPE_BUY_STOP)
         g_rules[r].bull_price_filter = band;
      else
         g_rules[r].bear_price_filter = band;
      return;
   }

   if(ot == ORDER_TYPE_SELL_LIMIT)
      g_rules[r].bear_price_filter = ">" + DetectedFmtPrice(anchor, digits);
   else if(ot == ORDER_TYPE_SELL_STOP)
      g_rules[r].bear_price_filter = "<" + DetectedFmtPrice(anchor, digits);
   else if(ot == ORDER_TYPE_BUY_LIMIT)
      g_rules[r].bull_price_filter = "<" + DetectedFmtPrice(anchor, digits);
   else if(ot == ORDER_TYPE_BUY_STOP)
      g_rules[r].bull_price_filter = ">" + DetectedFmtPrice(anchor, digits);
}

double DetectedFullAtr(const string sym, const ENUM_TIMEFRAMES tf)
{
   if(sym == "" || RuleSymbolIsAll(sym)) return 0.0;
   SymbolSelect(sym, true);
   ENUM_TIMEFRAMES base = AtrBaseTF(tf);
   double atr50 = CalculateATR50(sym, base, InpATRPeriod);
   if(atr50 <= 0.0)
   {
      int h = iATR(sym, base, InpATRPeriod);
      if(h != INVALID_HANDLE)
      {
         double buf[];
         ArraySetAsSeries(buf, true);
         if(CopyBuffer(h, 0, 1, 1, buf) == 1 && buf[0] > 0.0)
            atr50 = buf[0] * 0.5;
         IndicatorRelease(h);
      }
   }
   if(atr50 <= 0.0)
   {
      double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
      if(pt > 0.0)
         atr50 = pt * 50.0; // ponytail: last resort so adopt can proceed off-watchlist
   }
   if(atr50 <= 0.0) return 0.0;
   return atr50 * 2.0;
}

double DetectedClosedBarTrueRange(const string sym, const ENUM_TIMEFRAMES tf)
{
   ENUM_TIMEFRAMES base = AtrBaseTF(tf);
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   if(CopyRates(sym, base, 1, 2, rates) < 2) return 0.0;
   double h = rates[0].high;
   double l = rates[0].low;
   double prev_c = rates[1].close;
   double tr1 = h - l;
   double tr2 = MathAbs(h - prev_c);
   double tr3 = MathAbs(l - prev_c);
   return MathMax(tr1, MathMax(tr2, tr3));
}

double DetectedHandoffNearDist(const string sym, const ENUM_TIMEFRAMES tf, const double atr_full, const double spread)
{
   double d = 0.5 * atr_full;
   double tr = DetectedClosedBarTrueRange(sym, tf);
   if(tr > 0.0) d = MathMax(d, tr);
   if(spread > 0.0) d = MathMax(d, spread * MR_DET_HANDOFF_SPREAD_MULT);
   return d;
}

double DetectedMarkerOffsetDist(const string sym, const double atr_full, const double spread)
{
   double d = 2.0 * atr_full;
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(pt <= 0) pt = _Point;
   double floor_d = spread * MR_DET_HANDOFF_SPREAD_MULT;
   if(floor_d < pt * 10.0) floor_d = pt * 10.0;
   return MathMax(d, floor_d);
}

bool DetectedShouldHandoff(const int child_idx, const double marker_p, const double ask, const double bid,
                           const double atr_full, double &out_dist, double &out_near)
{
   string sym = g_rules[child_idx].symbol;
   ENUM_TIMEFRAMES tf = g_rules[child_idx].timeframe;
   double spread = ask - bid;
   if(spread < 0.0) spread = 0.0;
   out_dist = MathMin(MathAbs(ask - marker_p), MathAbs(bid - marker_p));
   out_near = DetectedHandoffNearDist(sym, tf, atr_full, spread);
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(pt <= 0) pt = _Point;
   double emergency = spread + pt * MR_DET_HANDOFF_EMERGENCY_PT;
   if(out_dist <= emergency) return true;
   return (out_dist <= out_near);
}

void DetectedChildRangeLoHi(const int child_idx, const int digits, double &lo, double &hi)
{
   lo = 0.0;
   hi = 0.0;
   if(child_idx < 0 || child_idx >= ArraySize(g_rules)) return;
   double anchor = g_rules[child_idx].detected_anchor_price;
   lo = anchor;
   hi = anchor;
   if(!g_rules[child_idx].detected_has_range) return;
   double w = g_rules[child_idx].detected_range_width;
   if(g_rules[child_idx].detected_range_high_side)
   {
      lo = anchor;
      hi = NormalizeDouble(anchor + w, digits);
   }
   else
   {
      lo = NormalizeDouble(anchor - w, digits);
      hi = anchor;
   }
}

double DetectedMarkerOffsetBasePrice(const int child_idx, const int digits)
{
   double lo = 0.0, hi = 0.0;
   DetectedChildRangeLoHi(child_idx, digits, lo, hi);
   if(!IsDetectedChildRule(child_idx)) return 0.0;
   ENUM_ORDER_TYPE ot = g_rules[child_idx].detected_marker_type;
   if(!g_rules[child_idx].detected_has_range)
      return g_rules[child_idx].detected_anchor_price;
   if(ot == ORDER_TYPE_SELL_LIMIT || ot == ORDER_TYPE_BUY_STOP) return hi;
   if(ot == ORDER_TYPE_BUY_LIMIT || ot == ORDER_TYPE_SELL_STOP) return lo;
   return g_rules[child_idx].detected_anchor_price;
}

double DetectedMarkerPriceForChild(const int child_idx, const double atr_full)
{
   if(!IsDetectedChildRule(child_idx)) return 0.0;
   string sym = g_rules[child_idx].symbol;
   ENUM_ORDER_TYPE ot = g_rules[child_idx].detected_marker_type;
   int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double base_p = DetectedMarkerOffsetBasePrice(child_idx, digits);
   if(base_p <= 0.0) return 0.0;
   SymbolSelect(sym, true);
   if(!m_symbol_info.Name(sym)) return base_p;
   m_symbol_info.RefreshRates();
   double spread = m_symbol_info.Ask() - m_symbol_info.Bid();
   if(spread < 0.0) spread = 0.0;
   double d = DetectedMarkerOffsetDist(sym, atr_full, spread);
   switch(ot)
   {
      case ORDER_TYPE_SELL_LIMIT: return NormalizeDouble(base_p + d, digits);
      case ORDER_TYPE_BUY_LIMIT:  return NormalizeDouble(base_p - d, digits);
      case ORDER_TYPE_SELL_STOP:  return NormalizeDouble(base_p - d, digits);
      case ORDER_TYPE_BUY_STOP:   return NormalizeDouble(base_p + d, digits);
      default: return base_p;
   }
}

double DetectedMarkerPriceFromUser(const string sym, const ENUM_ORDER_TYPE ot, const double user_p, const double atr_full, const int digits)
{
   SymbolSelect(sym, true);
   if(!m_symbol_info.Name(sym)) return user_p;
   m_symbol_info.RefreshRates();
   double spread = m_symbol_info.Ask() - m_symbol_info.Bid();
   if(spread < 0.0) spread = 0.0;
   double d = DetectedMarkerOffsetDist(sym, atr_full, spread);
   switch(ot)
   {
      case ORDER_TYPE_SELL_LIMIT: return NormalizeDouble(user_p + d, digits);
      case ORDER_TYPE_BUY_LIMIT:  return NormalizeDouble(user_p - d, digits);
      case ORDER_TYPE_SELL_STOP:  return NormalizeDouble(user_p - d, digits);
      case ORDER_TYPE_BUY_STOP:   return NormalizeDouble(user_p + d, digits);
      default: return user_p;
   }
}

bool DetectedOrderAlive(const ulong ticket)
{
   return DetectedOrderInfoSelectByTicket(ticket);
}

bool DetectedMarkerOverlapsSl(const int child_idx, const double sl_price, const bool is_buy)
{
   double m = g_rules[child_idx].detected_marker_price;
   if(m <= 0.0 || sl_price <= 0.0) return false;
   double eps = SymbolInfoDouble(g_rules[child_idx].symbol, SYMBOL_POINT) * 2.0;
   if(is_buy)
      return (sl_price >= m - eps);
   return (sl_price <= m + eps);
}

int DetectedCountOpenForRule(const int rule_idx)
{
   string sym = g_rules[rule_idx].symbol;
   string needle = StringFormat("R%d", rule_idx + 1);
   int cnt = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i)) continue;
      if(m_position.Magic() != InpMagicNumber) continue;
      if(m_position.Symbol() != sym) continue;
      if(StringFind(m_position.Comment(), needle) != 0) continue;
      cnt++;
   }
   return cnt;
}

void DetectedDeleteMarker(const int child_idx)
{
   ulong t = g_rules[child_idx].detected_marker_ticket;
   if(t > 0 && OrderSelect(t))
   {
      if(OrderGetInteger(ORDER_MAGIC) == InpMagicNumber)
         m_trade.OrderDelete(t);
   }
   g_rules[child_idx].detected_marker_ticket = 0;
}

void DetectedFixParentIndicesAfterRemove(const int removed_idx)
{
   for(int i = 0; i < ArraySize(g_rules); i++)
   {
      if(g_rules[i].detected_parent_idx > removed_idx)
         g_rules[i].detected_parent_idx--;
      else if(g_rules[i].detected_parent_idx == removed_idx)
         g_rules[i].detected_parent_idx = -1;
   }
   if(g_editing_rule_idx > removed_idx) g_editing_rule_idx--;
   else if(g_editing_rule_idx == removed_idx) g_editing_rule_idx = -1;
   if(g_selected_rule_idx > removed_idx) g_selected_rule_idx--;
   else if(g_selected_rule_idx == removed_idx && ArraySize(g_rules) > 0)
      g_selected_rule_idx = MathMin(g_selected_rule_idx, ArraySize(g_rules) - 1);
}

void DetectedInsertRuleAt(const int at_idx, const AutoTraderRule &rule)
{
   int n = ArraySize(g_rules);
   ArrayResize(g_rules, n + 1);
   for(int i = n; i > at_idx; i--)
      g_rules[i] = g_rules[i - 1];
   g_rules[at_idx] = rule;
   for(int i = 0; i < ArraySize(g_rules); i++)
   {
      if(i == at_idx) continue;
      if(g_rules[i].detected_parent_idx >= at_idx)
         g_rules[i].detected_parent_idx++;
   }
}

void DetectedRemoveChildRule(const int child_idx)
{
   if(!IsDetectedChildRule(child_idx)) return;
   DetectedDeleteMarker(child_idx);
   int n = ArraySize(g_rules);
   for(int i = child_idx; i < n - 1; i++)
      g_rules[i] = g_rules[i + 1];
   ArrayResize(g_rules, n - 1);
   DetectedFixParentIndicesAfterRemove(child_idx);
}

void DetectedCopyTemplateFromParent(const int parent_idx, AutoTraderRule &child)
{
   child = g_rules[parent_idx];
   child.detected_mode = false;
   child.detected_parent_idx = parent_idx;
   child.detected_source_id = 0;
   child.detected_marker_ticket = 0;
   child.detected_range_width = 0.0;
   child.detected_has_range = false;
   child.detected_anchor_price = 0.0;
   child.detected_bound_anchor = 0.0;
   child.detected_marker_watch_open = 0.0;
   child.detected_marker_watch_sl = 0.0;
   child.detected_marker_watch_tp = 0.0;
   child.detected_marker_price = 0.0;
   child.detected_race_winner = false;
   child.detected_trade_tp_target = 0.0;
   BoundRepeatResetCounters(child);
   child.orders_opened_count = 0;
   int pmax = g_rules[parent_idx].max_orders;
   child.max_orders = (pmax > 0) ? pmax : 1;
   child.active = true;
   child.bull_bound_entered_time = 0;
   child.bear_bound_entered_time = 0;
   child.bull_bound_exit_time = 0;
   child.bear_bound_exit_time = 0;
   for(int k = 0; k < 2; k++)
   {
      child.last_bull_bar[k] = 0;
      child.last_bear_bar[k] = 0;
      child.bull_last_checked_bar[k] = 0;
      child.bear_last_checked_bar[k] = 0;
   }
   child.buy_loss_lock = false;
   child.sell_loss_lock = false;
   ArmRuleStartGuard(child);
}

bool DetectedPlaceMarkerPending(const int child_idx)
{
   string sym = g_rules[child_idx].symbol;
   ENUM_TIMEFRAMES tf = g_rules[child_idx].timeframe;
   ENUM_ORDER_TYPE ot = g_rules[child_idx].detected_marker_type;
   double price = g_rules[child_idx].detected_marker_price;
   if(!m_symbol_info.Name(sym)) return false;
   m_symbol_info.RefreshRates();
   int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double spread = m_symbol_info.Ask() - m_symbol_info.Bid();
   ENUM_POSITION_TYPE ptype = (ot == ORDER_TYPE_BUY_LIMIT || ot == ORDER_TYPE_BUY_STOP) ? POSITION_TYPE_BUY : POSITION_TYPE_SELL;
   double sl = ComputeStopLossPrice(sym, tf, ptype, price, price, spread, digits,
                                    SL_MODE_ATR_PCT, 50.0, "", "", child_idx);
   double tp = DetectedMarkerTakeProfit(child_idx, price, digits);
   double lot = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   string cmt = DetectedMarkerComment(child_idx);
   m_trade.SetExpertMagicNumber(InpMagicNumber);
   bool ok = false;
   if(ot == ORDER_TYPE_BUY_LIMIT)
      ok = m_trade.BuyLimit(lot, price, sym, sl, tp, ORDER_TIME_GTC, 0, cmt);
   else if(ot == ORDER_TYPE_SELL_LIMIT)
      ok = m_trade.SellLimit(lot, price, sym, sl, tp, ORDER_TIME_GTC, 0, cmt);
   else if(ot == ORDER_TYPE_BUY_STOP)
      ok = m_trade.BuyStop(lot, price, sym, sl, tp, ORDER_TIME_GTC, 0, cmt);
   else if(ot == ORDER_TYPE_SELL_STOP)
      ok = m_trade.SellStop(lot, price, sym, sl, tp, ORDER_TIME_GTC, 0, cmt);
   if(!ok)
      return false;
   g_rules[child_idx].detected_marker_ticket = m_trade.ResultOrder();
   if(g_rules[child_idx].detected_marker_ticket > 0)
      DetectedMarkerSyncWatch(child_idx);
   return (g_rules[child_idx].detected_marker_ticket > 0);
}



void DetectedMarkerSyncWatch(const int child_idx)
{
   if(!IsDetectedChildRule(child_idx)) return;
   ulong mk = g_rules[child_idx].detected_marker_ticket;
   if(mk == 0 || !DetectedOrderInfoSelectByTicket(mk)) return;
   g_rules[child_idx].detected_marker_watch_open = m_order.PriceOpen();
   g_rules[child_idx].detected_marker_watch_sl   = m_order.StopLoss();
   g_rules[child_idx].detected_marker_watch_tp   = m_order.TakeProfit();
}

void DetectedApplyBoundsFromMarkerTp(const int child_idx, const double new_tp)
{
   if(!IsDetectedChildRule(child_idx)) return;
   if(g_rules[child_idx].orders_opened_count > 0) return;
   if(DetectedCountOpenForRule(child_idx) > 0) return;
   string sym = g_rules[child_idx].symbol;
   int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double tp = NormalizeDouble(new_tp, digits);
   if(tp <= 0.0) return;
   g_rules[child_idx].detected_bound_anchor = tp;
   g_rules[child_idx].bull_bound_entered_time = 0;
   g_rules[child_idx].bear_bound_entered_time = 0;
   g_rules[child_idx].bull_bound_exit_time = 0;
   g_rules[child_idx].bear_bound_exit_time = 0;
   DetectedApplyBounds(child_idx);
   ulong mk = g_rules[child_idx].detected_marker_ticket;
   if(mk > 0 && DetectedOrderInfoSelectByTicket(mk))
   {
      string cmt = DetectedMarkerComment(child_idx);
      if(StringCompare(m_order.Comment(), cmt) != 0)
      {
         if(!DetectedModifyMarkerComment(mk, cmt))
            PrintFormat("Detected: gagal ubah komentar penanda (TP drag) #%I64u err=%d", mk, GetLastError());
         else
            DetectedMarkerSyncWatch(child_idx);
      }
   }
   UpdateDashboardUI();
   SaveStateToFile();
}

void DetectedOnMarkerOrderUpdate(const ulong order_ticket)
{
   if(order_ticket == 0) return;
   int child = -1;
   for(int i = 0; i < ArraySize(g_rules); i++)
   {
      if(!IsDetectedChildRule(i)) continue;
      if(g_rules[i].detected_marker_ticket == order_ticket) { child = i; break; }
   }
   if(child < 0) return;
   if(!DetectedOrderInfoSelectByTicket(order_ticket)) return;
   if(StringFind(m_order.Comment(), MR_DET_COMMENT_TAG) < 0) return;
   string sym = m_order.Symbol();
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(pt <= 0.0) pt = 0.00001;
   double eps = pt * 2.0;
   double op = m_order.PriceOpen();
   double sl = m_order.StopLoss();
   double tp = m_order.TakeProfit();
   double wop = g_rules[child].detected_marker_watch_open;
   double wsl = g_rules[child].detected_marker_watch_sl;
   double wtp = g_rules[child].detected_marker_watch_tp;
   bool watch_cold = (wop <= 0.0 && wtp <= 0.0);
   int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double gate = g_rules[child].detected_bound_anchor;
   if(gate <= 0.0) gate = g_rules[child].detected_anchor_price;
   gate = NormalizeDouble(gate, digits);
   if(watch_cold)
   {
      DetectedMarkerSyncWatch(child);
      if(tp > 0.0 && MathAbs(tp - gate) > eps)
         DetectedApplyBoundsFromMarkerTp(child, tp);
      return;
   }
   if(MathAbs(op - wop) > eps || MathAbs(sl - wsl) > eps)
   {
      DetectedMarkerSyncWatch(child);
      return;
   }
   if(MathAbs(tp - wtp) <= eps) return;
   DetectedMarkerSyncWatch(child);
   DetectedApplyBoundsFromMarkerTp(child, tp);
}

void DetectedHandoffToMarker(const int child_idx, const double atr_full)
{
   if(g_rules[child_idx].orders_opened_count > 0) return;
   double marker_p = g_rules[child_idx].detected_marker_price;
   if(marker_p <= 0.0) return;
   if(!m_symbol_info.Name(g_rules[child_idx].symbol)) return;
   m_symbol_info.RefreshRates();
   double ask = m_symbol_info.Ask();
   double bid = m_symbol_info.Bid();
   double dist = 0.0, near_d = 0.0;
   if(!DetectedShouldHandoff(child_idx, marker_p, ask, bid, atr_full, dist, near_d)) return;

   string sym = g_rules[child_idx].symbol;
   double old_anchor = g_rules[child_idx].detected_anchor_price;
   PrintFormat("Detected: handoff child #%d %s dist=%.5f near=%.5f anchor %.5f -> %.5f",
               child_idx + 1, sym, dist, near_d, old_anchor, marker_p);

   DetectedDeleteMarker(child_idx);
   g_rules[child_idx].detected_anchor_price = marker_p;
   g_rules[child_idx].detected_bound_anchor = marker_p;
   DetectedApplyBounds(child_idx);
   g_rules[child_idx].bull_bound_entered_time = 0;
   g_rules[child_idx].bear_bound_entered_time = 0;
   g_rules[child_idx].bull_bound_exit_time = 0;
   g_rules[child_idx].bear_bound_exit_time = 0;

   int digits = (int)SymbolInfoInteger(g_rules[child_idx].symbol, SYMBOL_DIGITS);
   double new_marker = DetectedMarkerPriceForChild(child_idx, atr_full);
   g_rules[child_idx].detected_marker_price = new_marker;
   DetectedPlaceMarkerPending(child_idx);
   SaveStateToFile();
   UpdateDashboardUI();
}

// True while child masih di dalam bound atau masih dalam toleransi 1.5x TF.
// Selama true, penanda dan konfigurasi child tidak boleh diubah.
bool DetectedChildBoundOrGraceActive(const int child_idx)
{
   if(!IsDetectedChildRule(child_idx)) return false;
   if(g_rules[child_idx].bull_bound_entered_time > 0 || g_rules[child_idx].bear_bound_entered_time > 0)
      return true;
   string sym = g_rules[child_idx].symbol;
   if(!m_symbol_info.Name(sym)) return true;
   m_symbol_info.RefreshRates();
   double ask = m_symbol_info.Ask();
   double bid = m_symbol_info.Bid();
   bool bull_in = EvaluatePriceFilter(ask, g_rules[child_idx].bull_price_filter);
   bool bear_in = EvaluatePriceFilter(bid, g_rules[child_idx].bear_price_filter);
   if(bull_in || bear_in) return true;
   return false;
}

// Reattach: hitung ulang penanda semua child dengan ATR terbaru.
// Hanya geser jika jarak baru LEBIH JAUH dari price bound; sama/dekat = biarkan.
void DetectedRefreshAllMarkersOnReattach()
{
   for(int c = 0; c < ArraySize(g_rules); c++)
   {
      if(!IsDetectedChildRule(c)) continue;
      if(g_rules[c].detected_marker_ticket == 0) continue;
      if(DetectedChildBoundOrGraceActive(c)) continue;
      if(DetectedCountOpenForRule(c) > 0) continue;
      ENUM_TIMEFRAMES tf = g_rules[c].timeframe;
      double atr_full = DetectedFullAtr(g_rules[c].symbol, tf);
      if(atr_full <= 0.0) continue;
      double old_p = g_rules[c].detected_marker_price;
      double new_p = DetectedMarkerPriceForChild(c, atr_full);
      if(old_p <= 0.0 || new_p <= 0.0) continue;
      double base_p = DetectedMarkerOffsetBasePrice(c, (int)SymbolInfoInteger(g_rules[c].symbol, SYMBOL_DIGITS));
      double old_d = MathAbs(base_p - old_p);
      double new_d = MathAbs(base_p - new_p);
      if(new_d <= old_d + (SymbolInfoDouble(g_rules[c].symbol, SYMBOL_POINT) * 0.5)) continue;
      PrintFormat("Detected: reattach geser penanda child #%d %s jarak %.5f -> %.5f",
                  c + 1, g_rules[c].symbol, old_d, new_d);
      DetectedDeleteMarker(c);
      g_rules[c].detected_marker_price = new_p;
      if(!DetectedPlaceMarkerPending(c))
         PrintFormat("Detected: reattach penanda child #%d gagal err=%d", c + 1, GetLastError());
   }
}

// Reattach: ikuti parent terbaru untuk child yang belum tersentuh bound/toleransi.
void DetectedSyncAllChildrenOnReattach()
{
   for(int p = 0; p < ArraySize(g_rules); p++)
   {
      if(!IsDetectedParentRule(p)) continue;
      bool has_eligible = false;
      for(int c = 0; c < ArraySize(g_rules); c++)
      {
         if(!IsDetectedChildRule(c) || g_rules[c].detected_parent_idx != p) continue;
         if(DetectedChildBoundOrGraceActive(c)) continue;
         has_eligible = true;
         break;
      }
      if(has_eligible) DetectedSyncChildrenConfigFromParent(p, true);
   }
}

void DetectedPurgeChildrenBySourceId(const ulong source_id)
{
   if(source_id == 0) return;
   for(int c = ArraySize(g_rules) - 1; c >= 0; c--)
   {
      if(!IsDetectedChildRule(c)) continue;
      if(g_rules[c].detected_source_id != source_id) continue;
      DetectedDeleteMarker(c);
      DetectedRemoveChildRule(c);
   }
}

void DetectedRunDeferredPurge()
{
   if(g_detected_deferred_purge_sid == 0) return;
   ulong sid = g_detected_deferred_purge_sid;
   g_detected_deferred_purge_sid = 0;
   DetectedPurgeChildrenBySourceId(sid);
   SaveStateToFile();
   UpdateDashboardUI();
}

void DetectedPurgeIdleChildrenOnSymbol(const string sym, const int keep_child_idx = -1)
{
   for(int c = ArraySize(g_rules) - 1; c >= 0; c--)
   {
      if(!IsDetectedChildRule(c)) continue;
      if(c == keep_child_idx) continue;
      if(StringCompare(g_rules[c].symbol, sym, false) != 0) continue;
      if(DetectedCountOpenForRule(c) > 0) continue;
      PrintFormat("Detected: child #%d (parent #%d) dihapus — siklus %s selesai/tidak menang.",
                  c + 1, g_rules[c].detected_parent_idx + 1, sym);
      DetectedRemoveChildRule(c);
   }
}

void DetectedSyncChildrenConfigFromParent(const int parent_idx, const bool respect_bound_gate = false)
{
   if(!IsDetectedParentRule(parent_idx)) return;
   for(int i = 0; i < ArraySize(g_rules); i++)
   {
      if(!IsDetectedChildRule(i) || g_rules[i].detected_parent_idx != parent_idx) continue;
      if(respect_bound_gate && DetectedChildBoundOrGraceActive(i)) continue;
      g_rules[i].enable_trail_be     = g_rules[parent_idx].enable_trail_be;
      g_rules[i].enable_trail_sltp   = g_rules[parent_idx].enable_trail_sltp;
     g_rules[i].enable_standalone_reject_ks = g_rules[parent_idx].enable_standalone_reject_ks;
      g_rules[i].sl_reverse_stop       = g_rules[parent_idx].sl_reverse_stop;
     RuleSyncLegacyTrailFlag(g_rules[i]);
      g_rules[i].enable_trail        = g_rules[parent_idx].enable_trail;
      g_rules[i].enable_partial      = g_rules[parent_idx].enable_partial;
      g_rules[i].partial_mode        = g_rules[parent_idx].partial_mode;
      g_rules[i].partial_value       = g_rules[parent_idx].partial_value;
      g_rules[i].trail_max_dist      = g_rules[parent_idx].trail_max_dist;
      g_rules[i].atr_multiplier      = g_rules[parent_idx].atr_multiplier;
      g_rules[i].trail_be_rem_dist_pct = g_rules[parent_idx].trail_be_rem_dist_pct;
      g_rules[i].trail_ext_rem_dist_pct = g_rules[parent_idx].trail_ext_rem_dist_pct;
      g_rules[i].be_mode             = g_rules[parent_idx].be_mode;
      g_rules[i].trail_be_profit_mult = g_rules[parent_idx].trail_be_profit_mult;
      if(g_rules[parent_idx].signal_mode == SIGNAL_MODE_GRID)
      {
         g_rules[i].signal_mode = SIGNAL_MODE_GRID;
         g_rules[i].grid_max_layers = g_rules[parent_idx].grid_max_layers;
         g_rules[i].grid_lot_mult = g_rules[parent_idx].grid_lot_mult;
         g_rules[i].grid_step_atr_mult = g_rules[parent_idx].grid_step_atr_mult;
         g_rules[i].grid_step_expand = g_rules[parent_idx].grid_step_expand;
         g_rules[i].grid_basket_tp_money = g_rules[parent_idx].grid_basket_tp_money;
         g_rules[i].grid_trail_start_money = g_rules[parent_idx].grid_trail_start_money;
         g_rules[i].grid_trail_step_money = g_rules[parent_idx].grid_trail_step_money;
         g_rules[i].grid_thrust_hold_mult = g_rules[parent_idx].grid_thrust_hold_mult;
         g_rules[i].grid_emergency_sl_money = g_rules[parent_idx].grid_emergency_sl_money;
         g_rules[i].grid_cut_reversal_score = g_rules[parent_idx].grid_cut_reversal_score;
         g_rules[i].grid_block_layer_score = g_rules[parent_idx].grid_block_layer_score;
         g_rules[i].grid_allow_counter = g_rules[parent_idx].grid_allow_counter;
      }
      SyncTrackingConfigForRule(i);
      if(!respect_bound_gate) DetectedRefreshMarkerPending(i);
   }
}

void DetectedTryAdoptManualPending(const ulong order_ticket)
{
   if(DetectedFindChildBySourceId(order_ticket) >= 0) return;
   if(!DetectedOrderInfoSelectByTicket(order_ticket)) return;
   ulong o_magic = m_order.Magic();
   if(o_magic == InpMagicNumber)
   {
      if(DetectedIsOurMarkerPending()) return;
      return;
   }
   string sym = m_order.Symbol();
   SymbolSelect(sym, true);
   ENUM_ORDER_TYPE ot = m_order.OrderType();
   if(!DetectedOrderTypeOk(ot)) return;

   double user_p = m_order.PriceOpen();
   double user_sl = m_order.StopLoss();
   double user_tp = m_order.TakeProfit();
   if(user_tp <= 0.0) user_tp = 0.0;
   int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);

   bool any_parent = false;
   for(int p0 = 0; p0 < ArraySize(g_rules); p0++)
   {
      if(!IsDetectedParentRule(p0) || !g_rules[p0].active) continue;
      if(!DetectedParentSymbolMatch(p0, sym)) continue;
      if(!DetectedParentPendingOk(p0, ot)) continue;
      any_parent = true;
      break;
   }
   if(!any_parent) return;

   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
   {
      static datetime s_det_algot_warn = 0;
      if(TimeCurrent() - s_det_algot_warn >= 60)
      {
         s_det_algot_warn = TimeCurrent();
         Print("Detected Mode: nyalakan Algo Trading (tombol AutoTrading + izin pada EA) agar pending manual bisa di-adopt.");
      }
      return;
   }

   if(!DetectedDeleteManualPending(order_ticket))
   {
      PrintFormat("Detected: cannot delete manual pending %I64u err=%d %s", order_ticket, GetLastError(), m_trade.ResultRetcodeDescription());
      return;
   }

   bool any = false;
   for(int p = 0; p < ArraySize(g_rules); p++)
   {
      if(!IsDetectedParentRule(p) || !g_rules[p].active) continue;
      if(!DetectedParentSymbolMatch(p, sym)) continue;
      if(!DetectedParentPendingOk(p, ot)) continue;

      int exist_c = DetectedFindChildByParentLevel(p, sym, ot, user_p, user_sl, digits);
      if(exist_c >= 0)
      {
         g_rules[exist_c].max_orders++;
         g_rules[exist_c].active = true;
         if(user_tp > 0.0)
            g_rules[exist_c].detected_trade_tp_target = user_tp;
         DetectedRefreshMarkerPending(exist_c);
         any = true;
         PrintFormat("Detected: parent #%d child #%d %s kuota max order -> %dx (level sama)",
                     p + 1, exist_c + 1, sym, g_rules[exist_c].max_orders);
         continue;
      }

      ENUM_TIMEFRAMES tf = g_rules[p].timeframe;
      double atr_full = DetectedFullAtr(sym, tf);
      if(atr_full <= 0.0)
      {
         PrintFormat("Detected: skip parent #%d child on %s (ATR not ready)", p + 1, sym);
         continue;
      }

      AutoTraderRule child;
      DetectedCopyTemplateFromParent(p, child);
      child.symbol = sym;
      child.direction = DetectedDirectionFromOrderType(ot);
      child.detected_source_id = order_ticket;
      child.detected_marker_type = ot;
      child.detected_anchor_price = user_p;
      child.detected_bound_anchor = user_p;
      child.detected_has_range = (user_sl > 0.0);
      if(child.detected_has_range)
      {
         child.detected_range_width = MathAbs(user_p - user_sl);
         child.detected_range_high_side = (user_sl > user_p);
      }
      child.detected_race_winner = true;
      child.continuation_mode = true;
      child.continuation_no_be = true;
      child.detected_trade_tp_target = user_tp;

      int insert_at = p + 1;
      while(insert_at < ArraySize(g_rules) && g_rules[insert_at].detected_parent_idx == p)
         insert_at++;
      DetectedInsertRuleAt(insert_at, child);
      int child_idx = insert_at;
      DetectedApplyBounds(child_idx);
      g_rules[child_idx].detected_marker_price = DetectedMarkerPriceForChild(child_idx, atr_full);
      if(!DetectedPlaceMarkerPending(child_idx))
         PrintFormat("Detected: parent #%d child #%d penanda gagal err=%d %s", p + 1, child_idx + 1, GetLastError(), m_trade.ResultRetcodeDescription());
      else
         DetectedRefreshMarkerPending(child_idx);
      SyncTrackingConfigForRule(child_idx);
      any = true;
      PrintFormat("Detected: parent #%d child #%d %s bound=%s tf=%s mo=%dx marker=%I64u",
                  p + 1, child_idx + 1, sym, DetectedChildBoundLabel(child_idx), DetectedRuleTfTag(child_idx),
                  g_rules[child_idx].max_orders, g_rules[child_idx].detected_marker_ticket);
   }

   if(any)
   {
      SaveStateToFile();
      UpdateDashboardUI();
   }
}

void DetectedCleanupChild(const int child_idx)
{
   int pos_cnt = DetectedCountOpenForRule(child_idx);
   if(pos_cnt > 0) return;

   ulong mk = g_rules[child_idx].detected_marker_ticket;
   if(mk > 0 && DetectedOrderAlive(mk)) return;

   if(mk > 0)
   {
      ulong sid = g_rules[child_idx].detected_source_id;
      DetectedPurgeChildrenBySourceId(sid);
      SaveStateToFile();
      UpdateDashboardUI();
      PrintFormat("Detected: child rule dihapus (penanda #%I64u hilang).", mk);
      return;
   }

   if(g_rules[child_idx].detected_marker_price > 0.0)
   {
      if(DetectedPlaceMarkerPending(child_idx))
      {
         SaveStateToFile();
         UpdateDashboardUI();
      }
      return;
   }

   DetectedRemoveChildRule(child_idx);
   SaveStateToFile();
   UpdateDashboardUI();
}



void DetectedReconcileMarkerTicket(const int child_idx)
{
   if(DetectedOrderAlive(g_rules[child_idx].detected_marker_ticket)) return;
   string sym = g_rules[child_idx].symbol;
   double mk_p = g_rules[child_idx].detected_marker_price;
   ulong best_t = 0;
   double best_d = 1.0e18;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      if(!DetectedSelectOrderPoolIndex(i)) continue;
      ulong t = m_order.Ticket();
      if(t == 0) continue;
      if(m_order.Magic() != InpMagicNumber) continue;
      if(!DetectedSymbolsMatch(m_order.Symbol(), sym)) continue;
      if(StringFind(m_order.Comment(), MR_DET_COMMENT_TAG) < 0) continue;
      if(m_order.OrderType() != g_rules[child_idx].detected_marker_type) continue;
      double op = m_order.PriceOpen();
      double d = (mk_p > 0.0) ? MathAbs(op - mk_p) : 0.0;
      double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
      if(pt <= 0) pt = _Point;
      if(mk_p > 0.0 && d > pt * 3.0) continue;
      if(d < best_d) { best_d = d; best_t = t; }
   }
   if(best_t > 0)
   {
      g_rules[child_idx].detected_marker_ticket = best_t;
      if(DetectedOrderInfoSelectByTicket(best_t))
         g_rules[child_idx].detected_marker_price = m_order.PriceOpen();
   }
}


void DetectedSyncAllMarkerWatchesOnReattach()
{
   for(int c = 0; c < ArraySize(g_rules); c++)
   {
      if(!IsDetectedChildRule(c)) continue;
      DetectedReconcileMarkerTicket(c);
      if(g_rules[c].detected_marker_ticket == 0) continue;
      if(!DetectedOrderAlive(g_rules[c].detected_marker_ticket)) continue;
      DetectedMarkerSyncWatch(c);
   }
}

int DetectedSessionSecsOfDay(const datetime dt)
{
   return (int)((long)dt % 86400);
}

datetime DetectedDayStartServer(const datetime t)
{
   MqlDateTime s;
   TimeToStruct(t, s);
   s.hour = 0;
   s.min  = 0;
   s.sec  = 0;
   return StructToTime(s);
}

bool DetectedSymbolHasAnyTradeSession(const string sym)
{
   string ms = FindExactOrMarketWatchSymbol(sym);
   if(ms == "") ms = sym;
   for(int dow = 0; dow <= 6; dow++)
   {
      for(int sess = 0; sess < 32; sess++)
      {
         datetime f = 0, t = 0;
         if(!SymbolInfoSessionTrade(ms, (ENUM_DAY_OF_WEEK)dow, sess, f, t))
            break;
         return true;
      }
   }
   return false;
}

// Detik hingga tutup sesi trade berikutnya (server); -1 = simbol tanpa jadwal (mis. crypto 24/7).
int DetectedSecsUntilNextSessionClose(const string sym, const datetime now)
{
   if(!DetectedSymbolHasAnyTradeSession(sym)) return -1;
   string ms = FindExactOrMarketWatchSymbol(sym);
   if(ms == "") ms = sym;
   datetime best = 0;
   for(int day_off = 0; day_off < 8; day_off++)
   {
      datetime day_start = DetectedDayStartServer(now) + (datetime)((long)day_off * 86400);
      MqlDateTime dts;
      TimeToStruct(day_start, dts);
      ENUM_DAY_OF_WEEK dow = (ENUM_DAY_OF_WEEK)dts.day_of_week;
      for(int sess = 0; sess < 32; sess++)
      {
         datetime from_dt = 0, to_dt = 0;
         if(!SymbolInfoSessionTrade(ms, dow, sess, from_dt, to_dt))
            break;
         int from_s = DetectedSessionSecsOfDay(from_dt);
         int to_s   = DetectedSessionSecsOfDay(to_dt);
         datetime close_at = day_start + (datetime)to_s;
         if(from_s > to_s)
            close_at = day_start + (datetime)(86400 + to_s);
         if(close_at > now && (best == 0 || close_at < best))
            best = close_at;
      }
   }
   if(best == 0) return -1;
   return (int)(best - now);
}

bool DetectedInPrecloseWindow(const string sym, const datetime now, const int lead_sec)
{
   if(lead_sec <= 0) return false;
   int secs = DetectedSecsUntilNextSessionClose(sym, now);
   if(secs < 0) return false;
   return (secs <= lead_sec);
}

void DetectedPreclosePurgeIdleChildren()
{
   if(!InpDetPreclosePurgeOn) return;
   int lead_min = InpDetPrecloseLeadMin;
   if(lead_min < 1) lead_min = 60;
   int lead_sec = lead_min * 60;
   datetime now = TimeTradeServer();
   bool any = false;
   for(int c = ArraySize(g_rules) - 1; c >= 0; c--)
   {
      if(!IsDetectedChildRule(c)) continue;
      if(DetectedCountOpenForRule(c) > 0) continue;
      string sym = g_rules[c].symbol;
      string ms = FindExactOrMarketWatchSymbol(sym);
      if(ms != "") sym = ms;
      ENUM_SYMBOL_TRADE_MODE tmode = (ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(sym, SYMBOL_TRADE_MODE);
      bool trade_off = (tmode == SYMBOL_TRADE_MODE_DISABLED || tmode == SYMBOL_TRADE_MODE_CLOSEONLY);
      if(!trade_off && !DetectedInPrecloseWindow(sym, now, lead_sec)) continue;
      if(!trade_off && !DetectedSymbolHasAnyTradeSession(sym)) continue;
      PrintFormat("[DET preclose] child #%d %s hapus penanda+child (lead %d m, tutup ~%d s)",
                  c + 1, sym, lead_min, DetectedSecsUntilNextSessionClose(sym, now));
      DetectedRemoveChildRule(c);
      any = true;
   }
   if(any)
   {
      SaveStateToFile();
      UpdateDashboardUI();
   }
}

void DetectedDiagPendingScan(const int parent_idx)
{
   static datetime s_last = 0;
   if(TimeCurrent() - s_last < 30) return;
   s_last = TimeCurrent();
   int n = OrdersTotal();
	   int eligible = 0;
	   int pos_n = PositionsTotal();
	   PrintFormat("Detected parent #%d sym=%s active=%d power=%d algo=%d pool=%d pos=%d",
	      parent_idx + 1, g_rules[parent_idx].symbol, g_rules[parent_idx].active,
	      g_master_power_enabled ? 1 : 0,
	      (TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) && MQLInfoInteger(MQL_TRADE_ALLOWED)) ? 1 : 0, n, pos_n);
	   if(n == 0 && pos_n > 0)
	      Print("Detected: pool=0 dengan pos>0 — hanya pending limit/stop yang di-adopt, bukan posisi market.");
	   if(n == 0 && pos_n == 0)
	      Print("Detected: pool=0 — tidak ada pending di terminal PC; limit/stop dari HP harus muncul di tab Trade.");
   for(int i = 0; i < n && i < 12; i++)
   {
      if(!DetectedSelectOrderPoolIndex(i)) continue;
      ulong t = m_order.Ticket();
      string why = "ok";
      if(m_order.Magic() == InpMagicNumber)
         why = (DetectedIsOurMarkerPending() ? "marker" : "ea_magic");
      else if(!DetectedOrderTypeOk(m_order.OrderType())) why = "type";
      else if(!DetectedParentSymbolMatch(parent_idx, m_order.Symbol())) why = "sym";
      else if(!DetectedParentPendingOk(parent_idx, m_order.OrderType())) why = "bounds";
      else { eligible++; why = "ADOPT"; }
      PrintFormat("  pending %I64u %s type=%d magic=%I64u -> %s", t, m_order.Symbol(), m_order.OrderType(), m_order.Magic(), why);
   }
   if(n > 0 && eligible == 0)
      Print("Detected: pending ada di pool tapi tidak lolos filter (lihat -> ea_magic/bounds/sym/type).");
}
void ProcessDetectedModeEngine()
{
   int active_parents = 0;
   for(int p0 = 0; p0 < ArraySize(g_rules); p0++)
      if(IsDetectedParentRule(p0) && g_rules[p0].active) active_parents++;
   if(active_parents == 0 && OrdersTotal() > 0)
   {
      static datetime s_np = 0;
      if(TimeCurrent() - s_np >= 60)
      {
         s_np = TimeCurrent();
         PrintFormat("Detected: ada %d pending di terminal tapi tidak ada parent DETECTED ACTIVE.", OrdersTotal());
      }
   }

   for(int c = ArraySize(g_rules) - 1; c >= 0; c--)
   {
      if(!IsDetectedChildRule(c)) continue;
      DetectedReconcileMarkerTicket(c);
      DetectedCleanupChild(c);
   }

   for(int p = 0; p < ArraySize(g_rules); p++)
      if(IsDetectedParentRule(p) && g_rules[p].active)
         DetectedDiagPendingScan(p);
   for(int o = OrdersTotal() - 1; o >= 0; o--)
   {
      if(!DetectedSelectOrderPoolIndex(o)) continue;
      ulong otkt = m_order.Ticket();
      if(otkt == 0) continue;
      DetectedTryAdoptManualPending(otkt);
   }

   for(int c = 0; c < ArraySize(g_rules); c++)
   {
      if(!IsDetectedChildRule(c) || !g_rules[c].active) continue;
      int parent = g_rules[c].detected_parent_idx;
      if(parent < 0 || parent >= ArraySize(g_rules) || !g_rules[parent].active) continue;
      string sym = g_rules[c].symbol;
      ENUM_TIMEFRAMES tf = g_rules[c].timeframe;
      double atr_full = DetectedFullAtr(sym, tf);
      if(atr_full > 0.0)
         DetectedHandoffToMarker(c, atr_full);
   }
}

void DetectedRemoveParentAndChildren(const int parent_idx)
{
   for(int c = ArraySize(g_rules) - 1; c >= 0; c--)
   {
      if(IsDetectedChildRule(c) && g_rules[c].detected_parent_idx == parent_idx)
         DetectedRemoveChildRule(c);
   }
}


//+------------------------------------------------------------------+
//| POSITION TIER IDENTIFIER HELPER (FOR MULTI-TP NOTIFICATIONS)    |
//+------------------------------------------------------------------+
string GetPositionTierTag(ulong ticket, string sym, ulong magic, ENUM_POSITION_TYPE ptype, double cur_tp)
{
   int total_peers = 0;
   int my_tier = 1;
   for(int p = PositionsTotal() - 1; p >= 0; p--)
   {
      if(m_position.SelectByIndex(p))
      {
         if(m_position.Symbol() == sym && m_position.Magic() == magic && m_position.PositionType() == ptype)
         {
            total_peers++;
            double other_tp = m_position.TakeProfit();
            if(other_tp > 0 && cur_tp > 0)
            {
               if(ptype == POSITION_TYPE_BUY  && other_tp < cur_tp) my_tier++;
               if(ptype == POSITION_TYPE_SELL && other_tp > cur_tp) my_tier++;
            }
            else if(m_position.Ticket() < ticket)
            {
               my_tier++;
            }
         }
      }
   }
   m_position.SelectByTicket(ticket);
   if(total_peers <= 1) return "";
   return StringFormat(" Tier %d/%d", my_tier, total_peers);
}

//+------------------------------------------------------------------+
//| GetShortSignalCode: Singkatan ringkas sinyal untuk broker comment |
//+------------------------------------------------------------------+
string GetShortSignalCode(string sig_name)
{
   if(StringFind(sig_name, "COMBO") >= 0)
   {
      if(StringFind(sig_name, "ENG") >= 0) return "CB:ENG";
      if(StringFind(sig_name, "HAMMER") >= 0) return "CB:HMR";
      if(StringFind(sig_name, "BDx2+HA") >= 0) return "CB:BDHA";
      if(StringFind(sig_name, "SHOOTING") >= 0) return "CB:SS";
      return "COMBO";
   }
   if(StringFind(sig_name, "Engulfing") >= 0) return "ENG";
   if(StringFind(sig_name, "Hammer") >= 0) return "HMR";
   if(StringFind(sig_name, "Shooting") >= 0) return "SS";
   if(StringFind(sig_name, "Stochastic") >= 0) return "STOCH";
   if(StringFind(sig_name, "BOUND") >= 0 || StringFind(sig_name, "Bound Repeat") >= 0) return "BDx2";
   if(StringFind(sig_name, "BDx2") >= 0) return "BDx2";
   return "SIG";
}

//+------------------------------------------------------------------+
//| FormatEntryBrokerComment: Format komentar broker MT5 (<= 31 char)|
//+------------------------------------------------------------------+
string FormatEntryBrokerComment(int rule_no, string sig_code, int tier_idx, int total_tiers, ENUM_SL_MODE sl_mode, double sl_pips, ENUM_TP_MODE tp_mode, double tp_ratio, double tp_pips)
{
   string prefix = StringFormat("R%d %s", rule_no, sig_code);
   if(total_tiers > 1)
      prefix += StringFormat(" T%d/%d", tier_idx, total_tiers);
   
   string sl_str = "";
   if(sl_mode == SL_MODE_ATR_PCT)
      sl_str = StringFormat("SL:ATR(%.0fp)", sl_pips);
   else if(sl_mode == SL_MODE_RANGE)
      sl_str = StringFormat("SL:%.0fp", sl_pips);
   else
      sl_str = StringFormat("SL:TGT(%.0fp)", sl_pips);
      
   string tp_str = "";
   if(tp_pips <= 0)
      tp_str = "NoTP";
   else if(tp_mode == TP_MODE_RR)
      tp_str = StringFormat("TP:%.1f(%.0fp)", tp_ratio, tp_pips);
   else
      tp_str = StringFormat("TP:TGT(%.0fp)", tp_pips);
      
   string res = StringFormat("%s %s %s", prefix, sl_str, tp_str);
   if(StringLen(res) <= 31) return res;
   
   // Level 2: persingkat SL menjadi SL:Xp
   sl_str = StringFormat("SL:%.0fp", sl_pips);
   res = StringFormat("%s %s %s", prefix, sl_str, tp_str);
   if(StringLen(res) <= 31) return res;
   
   // Level 3: persingkat TP menjadi TP:Xp
   if(tp_pips > 0)
      tp_str = StringFormat("TP:%.0fp", tp_pips);
   res = StringFormat("%s %s %s", prefix, sl_str, tp_str);
   if(StringLen(res) <= 31) return res;
   
   // Level 4: fallback ultra-ringkas (<= 31 char)
   res = StringFormat("%s %.0fp/%.0fp", prefix, sl_pips, tp_pips);
   if(StringLen(res) > 31)
      res = StringSubstr(res, 0, 31);
   return res;
}

//+------------------------------------------------------------------+
//| FormatEntryNotificationMsg: Pesan entri terperinci multi-channel |
//+------------------------------------------------------------------+
string FormatEntryNotificationMsg(string ptype_str, string sym, ENUM_TIMEFRAMES tf, int rule_no, string sig_code, int tier_idx, int total_tiers, ulong tkt, double lot, double entry_p, double sl_p, double sl_pips, ENUM_SL_MODE sl_mode, double tp_p, double tp_pips, ENUM_TP_MODE tp_mode, double tp_ratio, datetime bar_time, double orig_lot = 0.0)
{
   string tf_str = StringSubstr(EnumToString(tf), 7);
   string header = StringFormat("[%s] %s %s | R%d [%s]", ptype_str, sym, tf_str, rule_no, sig_code);
   if(total_tiers > 1)
      header += StringFormat(" (%s Tier %d/%d)", ptype_str, tier_idx, total_tiers);
   
   int lot_digits = 2;
   double lot_step = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(lot_step < 0.01 && lot_step > 0.0) lot_digits = 3;
   
   string line_entry = "";
   if(orig_lot > 0.0 && lot < (orig_lot - 0.0001))
   {
      line_entry = StringFormat("Entry: %.5f | Lot: %s [Max Margin | Req: %s] | Ticket: #%s",
                                entry_p, DoubleToString(lot, lot_digits), DoubleToString(orig_lot, lot_digits), (string)tkt);
   }
   else
   {
      line_entry = StringFormat("Entry: %.5f | Lot: %s | Ticket: #%s",
                                entry_p, DoubleToString(lot, lot_digits), (string)tkt);
   }
   
   string sl_mode_name = (sl_mode == SL_MODE_ATR_PCT) ? "ATR" : (sl_mode == SL_MODE_RANGE ? "RANGE" : "TARGET");
   string line_sl = StringFormat("SL: %s [%.5f / %.1f pips]", sl_mode_name, sl_p, sl_pips);
   
   string line_tp = "";
   if(tp_p <= 0)
   {
      line_tp = "TP: Tanpa TP (Manual / Trailing BE Active)";
   }
   else if(tp_mode == TP_MODE_RR)
   {
      line_tp = StringFormat("TP: RR %.1f [%.5f / %.1f pips]", tp_ratio, tp_p, tp_pips);
   }
   else
   {
      line_tp = StringFormat("TP: TARGET [%.5f / %.1f pips]", tp_p, tp_pips);
   }
   
   string line_bar = "Signal bar: " + TimeToString(bar_time);
   
   return StringFormat("%s\n%s\n%s\n%s\n%s", header, line_entry, line_sl, line_tp, line_bar);
}

//+------------------------------------------------------------------+
// audit-v16: push + 1R helpers
void NotifyPushIf(const bool gate, const string msg)
{
   if(!InpEnablePushAlerts || !gate) return;
   if(InpEnableSoundAlerts) Alert(msg);
   SendNotification(msg);
}

bool TrackingProfitAtLeast1R(const int idx, const double open_p, const ENUM_POSITION_TYPE ptype, const double bid, const double ask)
{
   if(idx < 0 || idx >= ArraySize(g_tracking_list)) return false;
   double risk = g_tracking_list[idx].initial_risk_money;
   if(risk <= 0.0) return true;
   double fl = 0.0;
   if(m_position.SelectByTicket(g_tracking_list[idx].ticket))
      fl = m_position.Profit() + m_position.Swap();
   return (fl >= risk - 0.01);
}

void RuleSyncLegacyTrailFlag(AutoTraderRule &rule)
{
   rule.enable_trail = (rule.enable_trail_be || rule.enable_trail_sltp);
}

void FormSyncLegacyTrailOn()
{
   g_form_trail_on = (g_form_trail_be_on || g_form_trail_sltp_on);
}

bool ContinuationRequiresBE(const AutoTraderRule &rule)
{
   return (rule.continuation_mode && !rule.continuation_no_be);
}

//| PARTIAL CLOSE ENGINE (MONEY / %REWARD LOT / FIXED LOT + MULTI-TP)|
//+------------------------------------------------------------------+
void ProcessPartialClose()
{
   int size = ArraySize(g_tracking_list);
   if(size == 0) return;
   
   ulong visited_cycles[];
   int visited_cnt = 0;
   
   for(int i = 0; i < size; i++)
   {
      if(!g_tracking_list[i].active || !g_tracking_list[i].enable_partial || g_tracking_list[i].partial_done)
         continue;
      if(g_tracking_list[i].partial_value <= 0.0)
         continue;
      
      ulong cid = g_tracking_list[i].cycle_id;
      if(cid == 0) cid = g_tracking_list[i].ticket;
      
      bool already_visited = false;
      for(int v = 0; v < visited_cnt; v++)
      {
         if(visited_cycles[v] == cid) { already_visited = true; break; }
      }
      if(already_visited) continue;
      ArrayResize(visited_cycles, visited_cnt + 1);
      visited_cycles[visited_cnt++] = cid;
      
      // Collect all open positions belonging to this cycle
      int    idxs[32];
      ulong  tkts[32];
      double vols[32];
      double profs[32];
      double tps[32];
      int    cnt = 0;
      
      string sym = g_tracking_list[i].symbol;
      ENUM_PARTIAL_MODE p_mode = g_tracking_list[i].partial_mode;
      double target_val        = g_tracking_list[i].partial_value;
      ENUM_POSITION_TYPE ptype = POSITION_TYPE_BUY;
      double total_float_profit = 0.0;
      double total_vol          = 0.0;
      double total_init_risk    = 0.0;
      double total_init_tp_money= 0.0;
      
      for(int j = 0; j < size && cnt < 32; j++)
      {
         if(!g_tracking_list[j].active || !g_tracking_list[j].enable_partial || g_tracking_list[j].partial_done)
            continue;
         ulong jcid = (g_tracking_list[j].cycle_id > 0) ? g_tracking_list[j].cycle_id : g_tracking_list[j].ticket;
         if(jcid != cid) continue;
         
         if(!m_position.SelectByTicket(g_tracking_list[j].ticket))
         {
            g_tracking_list[j].active = false;
            continue;
         }
         
         ptype = m_position.PositionType();
         double vol  = m_position.Volume();
         double prof = m_position.Profit() + m_position.Swap();
         double tp_p = m_position.TakeProfit();
         double op_p = m_position.PriceOpen();
         
         idxs[cnt]  = j;
         tkts[cnt]  = g_tracking_list[j].ticket;
         vols[cnt]  = vol;
         profs[cnt] = prof;
         tps[cnt]   = tp_p;
         cnt++;
         
         total_float_profit += prof;
         total_vol          += vol;
         total_init_risk    += g_tracking_list[j].initial_risk_money;
         double tp_dist = (tp_p > 0.0) ? MathAbs(tp_p - op_p) : g_tracking_list[j].initial_tp_dist;
         if(tp_dist > 0.0)
            total_init_tp_money += ComputeMoneyForPriceDist(sym, tp_dist, vol);
      }
      
      if(cnt == 0 || total_float_profit <= 0.0 || total_vol <= 0.0) continue;
      
      double min_lot  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
      double lot_step = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
      if(min_lot <= 0.0)  min_lot  = 0.01;
      if(lot_step <= 0.0) lot_step = 0.01;
      
      int lot_digits = 2;
      if(lot_step >= 1.0) lot_digits = 0;
      else if(lot_step >= 0.1) lot_digits = 1;
      else if(lot_step >= 0.01) lot_digits = 2;
      else if(lot_step >= 0.001) lot_digits = 3;
      else lot_digits = 4;
      
      // Must always leave at least min_lot open across the cycle (strictly partial, never 100% close)
      double max_closable_total = total_vol - min_lot;
      if(max_closable_total < min_lot - 1e-9) continue;
      
      // Evaluate trigger condition & raw total lot to close
      bool trigger_ok = false;
      double raw_total_close = 0.0;
      
      if(p_mode == PARTIAL_MONEY)
      {
         // Total floating profit must be at least 2x the target partial Money
         if(total_float_profit >= (2.0 * target_val))
         {
            trigger_ok = true;
            double ratio = target_val / total_float_profit;
            raw_total_close = total_vol * ratio;
         }
      }
      else if(p_mode == PARTIAL_REWARD_PCT)
      {
         // %Reward = % of volume lot; trigger at >= 1R initial risk (capped at 80% of TP money if TP is tight)
         double trig_money = total_init_risk;
         if(total_init_tp_money > 0.0 && (trig_money <= 0.0 || trig_money > (total_init_tp_money * 0.80)))
            trig_money = total_init_tp_money * 0.80;
         if(trig_money > 0.0 && total_float_profit >= trig_money)
         {
            trigger_ok = true;
            double pct = MathMin(MathMax(target_val, 0.0), 99.0) / 100.0;
            raw_total_close = total_vol * pct;
         }
      }
      else if(p_mode == PARTIAL_FIXED_LOT)
      {
         // Fixed lot; trigger at >= 1R initial risk (capped at 80% of TP money if TP is tight)
         double trig_money = total_init_risk;
         if(total_init_tp_money > 0.0 && (trig_money <= 0.0 || trig_money > (total_init_tp_money * 0.80)))
            trig_money = total_init_tp_money * 0.80;
         if(trig_money > 0.0 && total_float_profit >= trig_money)
         {
            trigger_ok = true;
            raw_total_close = target_val;
         }
      }
      
      if(!trigger_ok || raw_total_close <= 0.0) continue;
      
      // Normalize/round total close volume to broker step, clamped to [min_lot, max_closable_total]
      double target_close_total = MathRound(raw_total_close / lot_step) * lot_step;
      if(target_close_total < min_lot) target_close_total = min_lot;
      if(target_close_total > max_closable_total)
         target_close_total = MathFloor(max_closable_total / lot_step) * lot_step;
      target_close_total = NormalizeDouble(target_close_total, lot_digits);
      if(target_close_total < min_lot) continue;
      
      // Sort cycle positions from closest TP (TP1) to farthest TP (Runner) so min_lot fallback closes TP1 first
      for(int a = 0; a < cnt - 1; a++)
      {
         for(int b = a + 1; b < cnt; b++)
         {
            bool swap_needed = false;
            if(tps[a] > 0 && tps[b] > 0)
            {
               if(ptype == POSITION_TYPE_BUY  && tps[b] < tps[a]) swap_needed = true;
               if(ptype == POSITION_TYPE_SELL && tps[b] > tps[a]) swap_needed = true;
            }
            else if(tkts[b] < tkts[a]) swap_needed = true;
            
            if(swap_needed)
            {
               int ti = idxs[a]; idxs[a] = idxs[b]; idxs[b] = ti;
               ulong tt = tkts[a]; tkts[a] = tkts[b]; tkts[b] = tt;
               double tv = vols[a]; vols[a] = vols[b]; vols[b] = tv;
               double tp = profs[a]; profs[a] = profs[b]; profs[b] = tp;
               double ttp = tps[a]; tps[a] = tps[b]; tps[b] = ttp;
            }
         }
      }
      
      // Proportional allocation across tiers (Pass 1: keep >= min_lot per tier)
      double plan_close[32];
      double allocated = 0.0;
      for(int k = 0; k < cnt; k++)
      {
         plan_close[k] = 0.0;
         double ideal_k = target_close_total * (vols[k] / total_vol);
         double max_partial_k = vols[k] - min_lot;
         if(max_partial_k >= min_lot - 1e-9)
         {
            double ck = MathRound(ideal_k / lot_step) * lot_step;
            if(ck > max_partial_k) ck = MathFloor(max_partial_k / lot_step) * lot_step;
            if(ck >= min_lot - 1e-9)
            {
               plan_close[k] = NormalizeDouble(ck, lot_digits);
               allocated    += plan_close[k];
            }
         }
      }
      
      // Pass 2: Distribute any unallocated remainder (including Multi-TP min_lot fallback closing TP1 while keeping Runner)
      double remaining = NormalizeDouble(target_close_total - allocated, lot_digits);
      if(remaining >= min_lot - 1e-9)
      {
         for(int k = 0; k < cnt && remaining >= min_lot - 1e-9; k++)
         {
            double spare = NormalizeDouble((vols[k] - min_lot) - plan_close[k], lot_digits);
            if(spare >= lot_step - 1e-9)
            {
               double add_k = MathMin(remaining, spare);
               add_k = MathFloor(add_k / lot_step) * lot_step;
               if(add_k >= lot_step - 1e-9 && (plan_close[k] + add_k) >= min_lot - 1e-9)
               {
                  plan_close[k] = NormalizeDouble(plan_close[k] + add_k, lot_digits);
                  allocated     = NormalizeDouble(allocated + add_k, lot_digits);
                  remaining     = NormalizeDouble(remaining - add_k, lot_digits);
               }
            }
         }
      }
      if(remaining >= min_lot - 1e-9 && cnt > 1)
      {
         // Close closest TP tier(s) fully (up to cnt - 2) while strictly preserving farthest runner (cnt - 1)
         for(int k = 0; k < cnt - 1 && remaining >= min_lot - 1e-9; k++)
         {
            if(plan_close[k] <= 0.0 && vols[k] <= remaining + (lot_step * 0.5))
            {
               plan_close[k] = NormalizeDouble(vols[k], lot_digits);
               allocated     = NormalizeDouble(allocated + vols[k], lot_digits);
               remaining     = NormalizeDouble(remaining - vols[k], lot_digits);
            }
         }
      }
      
      if(allocated < min_lot - 1e-9) continue;
      
      // Execute partial closes
      int closed_ops = 0;
      double total_closed_lot = 0.0;
      double est_realized_money = 0.0;
      m_trade.SetExpertMagicNumber(InpMagicNumber);
      
      for(int k = 0; k < cnt; k++)
      {
         if(plan_close[k] < min_lot - 1e-9) continue;
         bool ok = false;
         if(plan_close[k] >= vols[k] - (lot_step * 0.5))
            ok = m_trade.PositionClose(tkts[k]);
         else
            ok = m_trade.PositionClosePartial(tkts[k], plan_close[k]);
         
         if(ok)
         {
            closed_ops++;
            total_closed_lot   += plan_close[k];
            est_realized_money += profs[k] * (plan_close[k] / vols[k]);
         }
         else
         {
            PrintFormat("[PARTIAL CLOSE FAILED] %s #%I64u Lot: %.3f | Error %d (%s)",
                        sym, tkts[k], plan_close[k], m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
         }
      }
      
      if(closed_ops > 0)
      {
         for(int k = 0; k < cnt; k++)
            g_tracking_list[idxs[k]].partial_done = true;
         
         string cur_code = AccountInfoString(ACCOUNT_CURRENCY);
         if(cur_code == "") cur_code = "USD";
         string mode_str = (p_mode == PARTIAL_MONEY) ? StringFormat("Money %.2f %s", target_val, cur_code)
                         : (p_mode == PARTIAL_REWARD_PCT ? StringFormat("%.1f%% Lot", target_val)
                                                         : StringFormat("Fixed %.2f Lot", target_val));
         string msg = StringFormat("[PARTIAL CLOSE] %s (%s | %d pos)\nMode: %s | Float: %.2f %s\nClosed: %s Lot (~%.2f %s)",
                                   sym, (ptype == POSITION_TYPE_BUY ? "BUY" : "SELL"), cnt, mode_str,
                                   total_float_profit, cur_code, DoubleToString(total_closed_lot, lot_digits),
                                   est_realized_money, cur_code);
         NotifyPushIf(g_push_notify_partial, msg);
         Print(msg);
         m_symbol_info.Name(sym);
         m_symbol_info.RefreshRates();
         double spr_p = m_symbol_info.Ask() - m_symbol_info.Bid();
         int dig_p = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
         for(int pk = 0; pk < cnt; pk++)
         {
            if(!m_position.SelectByTicket(tkts[pk])) continue;
            if(m_position.TakeProfit() > 0.0) continue;
            double op = m_position.PriceOpen();
            ENUM_POSITION_TYPE ptp = m_position.PositionType();
            double be_sl = (ptp == POSITION_TYPE_BUY) ? NormalizeDouble(op + spr_p, dig_p) : NormalizeDouble(op - spr_p, dig_p);
            double csl = m_position.StopLoss();
            if(ptp == POSITION_TYPE_BUY && be_sl > csl) m_trade.PositionModify(tkts[pk], be_sl, 0);
            else if(ptp == POSITION_TYPE_SELL && (csl == 0 || be_sl < csl)) m_trade.PositionModify(tkts[pk], be_sl, 0);
         }
      }
   }
}

void ProcessAutoTrailSLTP()
{
   int size = ArraySize(g_tracking_list);
   if(size == 0) return;
   
   for(int i = size - 1; i >= 0; i--)
   {
      if(!g_tracking_list[i].active) continue;
      bool trail_be_on  = g_tracking_list[i].enable_trail_be || g_tracking_list[i].enable_trail;
      bool trail_sltp_on = g_tracking_list[i].enable_trail_sltp || g_tracking_list[i].enable_trail;
      if(!trail_be_on && !trail_sltp_on) continue;
      
      ulong tkt = g_tracking_list[i].ticket;
      if(!m_position.SelectByTicket(tkt))
      {
         g_tracking_list[i].active = false;
         continue;
      }
      
      string sym = m_position.Symbol();
      if(!m_symbol_info.Name(sym)) continue;
      m_symbol_info.RefreshRates();
      
      ENUM_POSITION_TYPE ptype = m_position.PositionType();
      double open_p  = m_position.PriceOpen();
      double cur_sl  = m_position.StopLoss();
      double cur_tp  = m_position.TakeProfit();
      double bid     = m_symbol_info.Bid();
      double ask     = m_symbol_info.Ask();
      double spread  = ask - bid;
      int digits     = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      bool proximity_ok = false;
      
      m_trade.SetExpertMagicNumber(m_position.Magic());
      
      ENUM_TIMEFRAMES tf = AtrBaseTF(g_tracking_list[i].timeframe);
      // ponytail: scan unbroken profit leg (max 4 bars back: shift 1..4) where candle closed in profit territory.
      // If any bar closed at/beyond open_p (loss/breakeven), the profit leg breaks immediately.
      double curr_tr = GetTrueRange(sym, tf, 0); // start with live candle (shift 0)
      int leg_bars = 1;
      for(int s = 1; s <= 4; s++)
      {
         double c_p = iClose(sym, tf, s);
         if(c_p <= 0) break;
         bool in_profit = (ptype == POSITION_TYPE_BUY) ? (c_p > open_p) : (c_p < open_p);
         if(!in_profit) break; // chain broken by dip into loss/BE
         double tr_s = GetTrueRange(sym, tf, s);
         if(tr_s > curr_tr) curr_tr = tr_s;
         leg_bars++;
      }
      double ewma_tr  = GetEWMA_TR(sym, tf, InpEWMABars, InpEWMALambda);
      if(ewma_tr <= 0) ewma_tr = SymbolInfoDouble(sym, SYMBOL_POINT) * 10;
      double rel_vol  = curr_tr / ewma_tr;
      
      double atr_ref = CalculateATR100(sym, tf, InpATRPeriod);
      if(atr_ref <= 0) atr_ref = ewma_tr;
      
      // ===================================================================
      // 1. TRAIL BE (BREAK-EVEN): BERBASIS PROXIMITY ATAU PROFIT (DENGAN SNAPSHOT)
      // ===================================================================
      double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
      if(pt <= 0) pt = _Point;
      if(pt <= 0) pt = 0.00001;
      double eps = pt * 0.5;

      // Guardrail mutlak: Jika SL posisi di broker SUDAH berada di level BE atau profit ("sudah ya sudah"):
      // Tandai be_applied = true secara permanen dan lewati evaluasi BE agar tidak pernah trigger atau spam notifikasi ulang.
      // Namun jika SL digeser MANUAL oleh trader kembali ke area rugi (non-profit), re-arm be_applied = false dengan jeda 15s.
      bool is_at_or_above_be = false;
      if(ptype == POSITION_TYPE_BUY  && cur_sl >= (open_p - eps)) is_at_or_above_be = true;
      if(ptype == POSITION_TYPE_SELL && cur_sl > 0 && cur_sl <= (open_p + eps)) is_at_or_above_be = true;

      if(is_at_or_above_be)
      {
         g_tracking_list[i].be_applied = true;
      }
      else
      {
         if(g_tracking_list[i].be_applied)
         {
            g_tracking_list[i].manual_disarm_time = TimeCurrent();
            g_tracking_list[i].be_applied = false;
         }
      }

      bool trigger_be = false;
      string be_reason = "";
      if(trail_be_on && !g_tracking_list[i].be_applied && g_tracking_list[i].trail_cycle == 0)
      {
         if(g_tracking_list[i].manual_disarm_time > 0 && (TimeCurrent() - g_tracking_list[i].manual_disarm_time) < 15)
         {
            // Masa jeda 15 detik setelah ditarik manual ke titik rugi: jangan ganggu SL trader
         }
         else
         {
         ENUM_TRAIL_BE_MODE be_mode = g_tracking_list[i].be_mode;
         double base_target_dist = g_tracking_list[i].initial_tp_dist;
         if(base_target_dist <= 0 && cur_tp > 0) base_target_dist = MathAbs(cur_tp - open_p);
         double pip_sz = GetSmartPipSize(sym);
         if(pip_sz <= 0) pip_sz = _Point;

         if(be_mode == TRAIL_BE_PROFIT)
         {
            // Opsi 2: Running profit >= Multiplier * max(Snapshot EWMA TR, Current EWMA TR)
            // MathMax(snap_tr, ewma_tr) melindungi dari transisi sesi sepi -> ramai tanpa moving goalpost 1 candle impulsif
            double snap_tr = (g_tracking_list[i].initial_ewma_tr > 0) ? g_tracking_list[i].initial_ewma_tr : ewma_tr;
            double be_tr = MathMax(snap_tr, ewma_tr);
            double mult  = (g_tracking_list[i].trail_be_profit_mult > 0) ? g_tracking_list[i].trail_be_profit_mult : InpTrailBEProfitMult;
            double req_gain = mult * be_tr;
            
            // ponytail: jika ada target TP awal dan TP relatif dekat, batasi req_gain agar tidak melebihi 75% jarak TP
            if(base_target_dist > 0 && req_gain > (base_target_dist * 0.75))
               req_gain = base_target_dist * 0.75;
               
            long stop_lvl_pts = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
            double min_stop_dist = (stop_lvl_pts > 0) ? (stop_lvl_pts * pt) : 0.0;
               
            // leg_bars >= 2 menunggu 1 lilin profit close pada gerak normal,
            // atau impulsive_surge (rel_vol >= 1.3 atau gain >= 1.35x req_gain) mengunci BE langsung saat candle impulsif
            if(ptype == POSITION_TYPE_BUY)
            {
               double cur_gain = bid - open_p;
               bool impulsive_surge = (rel_vol >= 1.3 || cur_gain >= (1.35 * req_gain));
               if(cur_gain >= req_gain && (leg_bars >= 2 || impulsive_surge) && bid > (open_p + spread + min_stop_dist))
               {
                  trigger_be = true;
                  if(leg_bars < 2 && impulsive_surge)
                     be_reason = StringFormat("Impulsive Surge (Gain %.1fp >= %.1fp | RV %.2fx)", cur_gain / pip_sz, req_gain / pip_sz, rel_vol);
                  else
                     be_reason = StringFormat("Profit Filter (Gain %.1fp >= %.1fp | Leg: %d)", cur_gain / pip_sz, req_gain / pip_sz, leg_bars);
               }
            }
            else if(ptype == POSITION_TYPE_SELL)
            {
               double cur_gain = open_p - ask;
               bool impulsive_surge = (rel_vol >= 1.3 || cur_gain >= (1.35 * req_gain));
               if(cur_gain >= req_gain && (leg_bars >= 2 || impulsive_surge) && ask < (open_p - spread - min_stop_dist))
               {
                  trigger_be = true;
                  if(leg_bars < 2 && impulsive_surge)
                     be_reason = StringFormat("Impulsive Surge (Gain %.1fp >= %.1fp | RV %.2fx)", cur_gain / pip_sz, req_gain / pip_sz, rel_vol);
                  else
                     be_reason = StringFormat("Profit Filter (Gain %.1fp >= %.1fp | Leg: %d)", cur_gain / pip_sz, req_gain / pip_sz, leg_bars);
               }
            }
         }
         else
         {
            // Opsi 1 (Default): Sisa jarak ke TP <= persentase target awal & posisi sudah profit
            // ponytail: fallback jika TP=0 (manual TP), gunakan initial_sl_dist atau 1.5x snapshot TR
            bool is_tp_zero = (base_target_dist <= 0);
            if(base_target_dist <= 0)
            {
               if(g_tracking_list[i].initial_sl_dist > 0)
                  base_target_dist = g_tracking_list[i].initial_sl_dist;
               else
               {
                  double be_tr = (g_tracking_list[i].initial_ewma_tr > 0) ? g_tracking_list[i].initial_ewma_tr : ewma_tr;
                  base_target_dist = 1.5 * be_tr;
               }
            }
            
            if(base_target_dist > 0)
            {
               double be_pct = (g_tracking_list[i].trail_be_rem_dist_pct > 0) ? g_tracking_list[i].trail_be_rem_dist_pct : InpTrailBERemDistPct;
               double max_rem_allowed = base_target_dist * be_pct;
               double min_profit_req  = base_target_dist * (1.0 - be_pct);
               if(ptype == POSITION_TYPE_BUY)
               {
                  double eval_tp = (cur_tp > 0) ? cur_tp : (open_p + base_target_dist);
                  double rem_dist = eval_tp - bid;
                  double cur_gain = bid - open_p;
                  if(rem_dist <= max_rem_allowed && cur_gain >= min_profit_req && bid > (open_p + spread))
                  {
                     trigger_be = true;
                     if(is_tp_zero)
                        be_reason = StringFormat("TP=0 Fallback (Gain %.1fp >= %.1fp)", cur_gain / pip_sz, min_profit_req / pip_sz);
                     else
                        be_reason = StringFormat("Proximity (Sisa TP %.0f%% <= %.0f%%)", (rem_dist / base_target_dist) * 100.0, be_pct * 100.0);
                  }
               }
               else if(ptype == POSITION_TYPE_SELL)
               {
                  double eval_tp = (cur_tp > 0) ? cur_tp : (open_p - base_target_dist);
                  double rem_dist = ask - eval_tp;
                  double cur_gain = open_p - ask;
                  if(rem_dist <= max_rem_allowed && cur_gain >= min_profit_req && ask < (open_p - spread))
                  {
                     trigger_be = true;
                     if(is_tp_zero)
                        be_reason = StringFormat("TP=0 Fallback (Gain %.1fp >= %.1fp)", cur_gain / pip_sz, min_profit_req / pip_sz);
                     else
                        be_reason = StringFormat("Proximity (Sisa TP %.0f%% <= %.0f%%)", (rem_dist / base_target_dist) * 100.0, be_pct * 100.0);
                  }
               }
            }
         }
         }
         
         if(trigger_be)
         {
            string tier_tag = GetPositionTierTag(tkt, sym, m_position.Magic(), ptype, cur_tp);
            double be_sl = 0.0;
            if(ptype == POSITION_TYPE_BUY)
            {
               be_sl = NormalizeDouble(open_p + spread, digits);
               if(be_sl > cur_sl)
               {
                  if(m_trade.PositionModify(tkt, be_sl, cur_tp))
                  {
                     g_tracking_list[i].be_applied = true;
                     string msg = StringFormat("[TRAIL BE] %s #%d (BUY%s)\nReason: %s\nAction: Move SL to Break-Even\nNew SL: %.5f | Locked: +Spread", sym, tkt, tier_tag, be_reason, be_sl);
                     if(InpEnableSoundAlerts) Alert(msg);
                     if(InpEnablePushAlerts)  SendNotification(msg);
                  }
               }
               else g_tracking_list[i].be_applied = true;
            }
            else if(ptype == POSITION_TYPE_SELL)
            {
               be_sl = NormalizeDouble(open_p - spread, digits);
               if(cur_sl == 0 || be_sl < cur_sl)
               {
                  if(m_trade.PositionModify(tkt, be_sl, cur_tp))
                  {
                     g_tracking_list[i].be_applied = true;
                     string msg = StringFormat("[TRAIL BE] %s #%d (SELL%s)\nReason: %s\nAction: Move SL to Break-Even\nNew SL: %.5f | Locked: -Spread", sym, tkt, tier_tag, be_reason, be_sl);
                     if(InpEnableSoundAlerts) Alert(msg);
                     if(InpEnablePushAlerts)  SendNotification(msg);
                  }
               }
               else g_tracking_list[i].be_applied = true;
            }
         }
      }
      
      // ===================================================================
      // 2. TRAIL TP EXTENSION: JARAK DEKAT TP + LONJAKAN VOLATILITAS NYATA
      // Pada Multi-TP (ada posisi lain dengan magic & arah sama pada simbol ini):
      // - TP1 (target terdekat) DILARANG di-extend agar profit pertama pasti secured.
      // - Hanya target paling ekstrem (tertinggi untuk BUY, terendah untuk SELL) yang di-extend!
      // ===================================================================
      if(trail_sltp_on && cur_tp > 0)
      {
      bool is_eligible_tp_runner = true;
      for(int p_chk = PositionsTotal() - 1; p_chk >= 0; p_chk--)
      {
         if(m_position.SelectByIndex(p_chk))
         {
            if(m_position.Symbol() == sym && m_position.Magic() == InpMagicNumber)
            {
               if(m_position.PositionType() == ptype && m_position.Ticket() != tkt)
               {
                  double other_tp = m_position.TakeProfit();
                  if(other_tp > 0)
                  {
                     if(ptype == POSITION_TYPE_BUY  && other_tp > cur_tp) { is_eligible_tp_runner = false; break; }
                     if(ptype == POSITION_TYPE_SELL && other_tp < cur_tp) { is_eligible_tp_runner = false; break; }
                  }
               }
            }
         }
      }
      // Re-select posisi tkt yang sedang diproses
      if(!m_position.SelectByTicket(tkt)) continue;

      // -------------------------------------------------------------------
      // DUAL-LAYER PROXIMITY GATE:
      // Lapis 1: Progres % Target TP (harga WAJIB sudah berjalan maju >= 80%,
      //          sisa <= EXT DIST%, mencegah trigger prematur pada scalping/TP pendek)
      // Lapis 2: Dinamika EWMA TR & Ledakan RelVol (momentum lilin market)
      // -------------------------------------------------------------------
      double base_target_dist = g_tracking_list[i].initial_tp_dist;
      if(base_target_dist <= 0) base_target_dist = MathAbs(cur_tp - open_p);

      double ext_pct = (g_tracking_list[i].trail_ext_rem_dist_pct > 0) ? g_tracking_list[i].trail_ext_rem_dist_pct : InpTrailExtRemDistPct;
      double max_ext_rem_allowed = base_target_dist * ext_pct;
      double min_ext_gain_req    = base_target_dist * (1.0 - ext_pct);

      double ext_rem_dist = 0.0;
      double ext_cur_gain = 0.0;
      if(ptype == POSITION_TYPE_BUY)
      {
         ext_rem_dist = cur_tp - bid;
         ext_cur_gain = bid - open_p;
      }
      else if(ptype == POSITION_TYPE_SELL)
      {
         ext_rem_dist = ask - cur_tp;
         ext_cur_gain = open_p - ask;
      }

      bool progress_ok = (base_target_dist > 0) ? (ext_rem_dist <= max_ext_rem_allowed && ext_cur_gain >= min_ext_gain_req) : true;

      double dist_to_tp = 0.0;
      if(ptype == POSITION_TYPE_BUY)  dist_to_tp = MathAbs(cur_tp - bid) / ewma_tr;
      if(ptype == POSITION_TYPE_SELL) dist_to_tp = MathAbs(cur_tp - ask) / ewma_tr;
      
      double max_dist_allowed = (g_tracking_list[i].trail_max_dist > 0) ? g_tracking_list[i].trail_max_dist : InpMaxDistATR;
      double relvol_threshold = (g_tracking_list[i].atr_multiplier > 0)  ? g_tracking_list[i].atr_multiplier : InpRelVolThreshold;
      
      // ponytail: live rejection check - prevent extend if live bar forms >50% rejection wick dumping from TP
      double b0_open = iOpen(sym, tf, 0);
      double b0_high = iHigh(sym, tf, 0);
      double b0_low  = iLow(sym, tf, 0);
      bool is_rejection = false;
      if(ptype == POSITION_TYPE_BUY  && bid < b0_open && (b0_high - bid) > (curr_tr * 0.5)) is_rejection = true;
      if(ptype == POSITION_TYPE_SELL && ask > b0_open && (ask - b0_low)  > (curr_tr * 0.5)) is_rejection = true;
      bool rejection_ok = !is_rejection;

      // ponytail: Gate 1 (progress_ok via EXT DIST%) is the sole distance gate.
      // Gate 2A (dist_to_tp <= max_dist_allowed) removed to eliminate distance conflicts with EXT DIST%.
      proximity_ok = progress_ok;
      bool volatility_ok = (rel_vol >= relvol_threshold);
      
      if(progress_ok && !(volatility_ok && rejection_ok && is_eligible_tp_runner))
      {
         // ponytail: throttled diagnostic print so trader sees exact reason why TP hasn't extended
         static datetime s_last_diag = 0;
         if(TimeCurrent() - s_last_diag >= 3)
         {
            PrintFormat("[TRAIL PROXIMITY] %s #%d in Zone (sisa %.1f%%): RelVol=%.2f (need >=%.2f) | DistTR=%.2f | LegBars=%d | Reject=%s | Runner=%s",
                        sym, tkt, (ext_rem_dist / base_target_dist) * 100.0, rel_vol, relvol_threshold, dist_to_tp,
                        leg_bars, is_rejection ? "YES" : "NO", is_eligible_tp_runner ? "YES" : "NO (Protected TP1)");
            s_last_diag = TimeCurrent();
         }
      }
      
      if(is_eligible_tp_runner && proximity_ok && volatility_ok && rejection_ok)
      {
         double excess = rel_vol - relvol_threshold;
         double extend_amount = excess * atr_ref * InpExtendFactor;
         extend_amount = MathMin(extend_amount, InpMaxExtendATR * atr_ref);
         if(extend_amount < g_tracking_list[i].initial_tp_dist * 0.5)
            extend_amount = g_tracking_list[i].initial_tp_dist * 0.5; // Minimum 0.5x base target
         
         double new_tp = 0.0;
         double new_sl = cur_sl;
         
         if(ptype == POSITION_TYPE_BUY)
         {
            new_tp = NormalizeDouble(cur_tp + extend_amount, digits);
            if(new_tp > cur_tp)
            {
               if(g_tracking_list[i].trail_cycle == 0)
               {
                  double halfway_sl = NormalizeDouble(open_p + (cur_tp - open_p) * 0.5, digits);
                  double be_sl = NormalizeDouble(open_p + spread, digits);
                  double target_sl = MathMax(halfway_sl, be_sl);
                  if(target_sl > cur_sl) new_sl = target_sl;
               }
               else if(g_tracking_list[i].trail_cycle >= 1)
               {
                  double prev_tp = g_tracking_list[i].prev_tp_level;
                  if(prev_tp > cur_sl) new_sl = NormalizeDouble(prev_tp, digits);
               }
               
               if(m_trade.PositionModify(tkt, new_sl, new_tp))
               {
                  g_tracking_list[i].prev_tp_level     = cur_tp;
                  g_tracking_list[i].trail_cycle++;
                  g_tracking_list[i].be_applied        = true;
                  g_tracking_list[i].extend_bar_time   = iTime(sym, tf, 0);
                  g_tracking_list[i].last_decay_bar_time = 0;
                  string tier_tag = GetPositionTierTag(tkt, sym, m_position.Magic(), ptype, cur_tp);
                  double pip_sz = GetSmartPipSize(sym);
                  if(pip_sz <= 0) pip_sz = _Point;
                  string ext_reason = StringFormat("Vol Spike (RelVol %.2fx >= %.2fx) | Sisa TP %.0f%% <= %.0f%%",
                                                   rel_vol, g_tracking_list[i].atr_multiplier,
                                                   (ext_rem_dist / base_target_dist) * 100.0, ext_pct * 100.0);
                  string msg = StringFormat("[TRAIL TP EXTEND] %s #%d (BUY%s)\nReason: %s\nAction: Extend TP (Cycle %d)\nNew TP: %.5f (+%.1fp) | SL Stepping Stone: %.5f",
                                            sym, tkt, tier_tag, ext_reason, g_tracking_list[i].trail_cycle, new_tp, extend_amount / pip_sz, new_sl);
                  if(InpEnableSoundAlerts) Alert(msg);
                  if(InpEnablePushAlerts)  SendNotification(msg);
               }
            }
         }
         else if(ptype == POSITION_TYPE_SELL)
         {
            new_tp = NormalizeDouble(cur_tp - extend_amount, digits);
            if(new_tp < cur_tp)
            {
               if(g_tracking_list[i].trail_cycle == 0)
               {
                  double halfway_sl = NormalizeDouble(open_p - (open_p - cur_tp) * 0.5, digits);
                  double be_sl = NormalizeDouble(open_p - spread, digits);
                  double target_sl = MathMin(halfway_sl, be_sl);
                  if(cur_sl == 0 || target_sl < cur_sl) new_sl = target_sl;
               }
               else if(g_tracking_list[i].trail_cycle >= 1)
               {
                  double prev_tp = g_tracking_list[i].prev_tp_level;
                  if(cur_sl == 0 || prev_tp < cur_sl) new_sl = NormalizeDouble(prev_tp, digits);
               }
               
               if(m_trade.PositionModify(tkt, new_sl, new_tp))
               {
                  g_tracking_list[i].prev_tp_level     = cur_tp;
                  g_tracking_list[i].trail_cycle++;
                  g_tracking_list[i].be_applied        = true;
                  g_tracking_list[i].extend_bar_time   = iTime(sym, tf, 0);
                  g_tracking_list[i].last_decay_bar_time = 0;
                  string tier_tag = GetPositionTierTag(tkt, sym, m_position.Magic(), ptype, cur_tp);
                  double pip_sz = GetSmartPipSize(sym);
                  if(pip_sz <= 0) pip_sz = _Point;
                  string ext_reason = StringFormat("Vol Spike (RelVol %.2fx >= %.2fx) | Sisa TP %.0f%% <= %.0f%%",
                                                   rel_vol, g_tracking_list[i].atr_multiplier,
                                                   (ext_rem_dist / base_target_dist) * 100.0, ext_pct * 100.0);
                  string msg = StringFormat("[TRAIL TP EXTEND] %s #%d (SELL%s)\nReason: %s\nAction: Extend TP (Cycle %d)\nNew TP: %.5f (-%.1fp) | SL Stepping Stone: %.5f",
                                            sym, tkt, tier_tag, ext_reason, g_tracking_list[i].trail_cycle, new_tp, extend_amount / pip_sz, new_sl);
                  if(InpEnableSoundAlerts) Alert(msg);
                  if(InpEnablePushAlerts)  SendNotification(msg);
               }
            }
         }
      }
      
      }
      // ===================================================================
      if(!trail_sltp_on) continue;
      // 3. POST-EXTEND TRIPLE DEFENSE (CYCLE >= 1)
      //    Pillar 1: Guaranteed Floor (Instant Previous TP Breakout Lock)
      //    Pillar 2: Decaying Target (Target Menjemput Bola after N bars)
      //    Pillar 3: Rejection Kill-Switch (Bar Close Reversal Instant Exit)
      // ===================================================================
      if(g_tracking_list[i].trail_cycle >= 1 && TrackingProfitAtLeast1R(i, open_p, ptype, bid, ask))
      {
         double prev_tp = g_tracking_list[i].prev_tp_level;
         if(prev_tp > 0)
         {
            double stops_level = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
            double min_safe_dist = MathMax(stops_level, spread * 1.5);
            string tier_tag = GetPositionTierTag(tkt, sym, m_position.Magic(), ptype, cur_tp);
            
            // --- PILLAR 1: GUARANTEED FLOOR (INSTANT PREVIOUS TP BREAKOUT LOCK) ---
            double pen_buf = MathMax(spread * 2.0, curr_tr * 0.25);
            if(ptype == POSITION_TYPE_BUY)
            {
               // Stage 1B: Full 100% Lock once Bid has cleanly penetrated prev_tp
               if(bid >= (prev_tp + pen_buf))
               {
                  double lock_sl = NormalizeDouble(prev_tp, digits);
                  if(bid - lock_sl < min_safe_dist) lock_sl = NormalizeDouble(bid - min_safe_dist, digits);
                  if(lock_sl > cur_sl)
                  {
                     if(m_trade.PositionModify(tkt, lock_sl, cur_tp))
                     {
                        string lock_reason = StringFormat("Guaranteed Floor (Bid %.5f >= Prev TP + Buffer) -> 100%% Lock", bid);
                        string msg = StringFormat("[TRAIL SL LOCK] %s #%d (BUY%s)\nReason: %s\nAction: Lock SL to Prev TP\nNew SL: %.5f", sym, tkt, tier_tag, lock_reason, lock_sl);
                        if(InpEnableSoundAlerts) Alert(msg);
                        if(InpEnablePushAlerts)  SendNotification(msg);
                        cur_sl = lock_sl;
                     }
                  }
               }
               // Stage 1A: Sub-Floor Lock when Bid touches prev_tp but before full penetration
               else if(bid >= prev_tp)
               {
                  double sub_sl = NormalizeDouble(prev_tp - pen_buf, digits);
                  if(bid - sub_sl < min_safe_dist) sub_sl = NormalizeDouble(bid - min_safe_dist, digits);
                  if(sub_sl > cur_sl)
                  {
                     if(m_trade.PositionModify(tkt, sub_sl, cur_tp))
                     {
                        string lock_reason = StringFormat("Guaranteed Floor (Bid %.5f >= Prev TP) -> Sub-Floor Lock", bid);
                        string msg = StringFormat("[TRAIL SL LOCK] %s #%d (BUY%s)\nReason: %s\nAction: Lock SL to Prev TP\nNew SL: %.5f", sym, tkt, tier_tag, lock_reason, sub_sl);
                        if(InpEnableSoundAlerts) Alert(msg);
                        if(InpEnablePushAlerts)  SendNotification(msg);
                        cur_sl = sub_sl;
                     }
                  }
               }
               // Fallback: If price approaches within proximity zone of new TP, ensure SL is locked to prev_tp
               else if(proximity_ok)
               {
                  double lock_sl = NormalizeDouble(prev_tp, digits);
                  if(lock_sl > cur_sl)
                  {
                     if(m_trade.PositionModify(tkt, lock_sl, cur_tp))
                     {
                        string lock_reason = StringFormat("In Zone (Cycle %d) -> SL Dikunci ke Prev TP (%.5f)", g_tracking_list[i].trail_cycle, prev_tp);
                        string msg = StringFormat("[TRAIL SL LOCK] %s #%d (BUY%s)\nReason: %s\nAction: Lock SL to Prev TP\nNew SL: %.5f", sym, tkt, tier_tag, lock_reason, lock_sl);
                        if(InpEnableSoundAlerts) Alert(msg);
                        if(InpEnablePushAlerts)  SendNotification(msg);
                        cur_sl = lock_sl;
                     }
                  }
               }
            }
            else if(ptype == POSITION_TYPE_SELL)
            {
               // Stage 1B: Full 100% Lock once Ask has cleanly penetrated prev_tp
               if(ask <= (prev_tp - pen_buf))
               {
                  double lock_sl = NormalizeDouble(prev_tp, digits);
                  if(lock_sl - ask < min_safe_dist) lock_sl = NormalizeDouble(ask + min_safe_dist, digits);
                  if(cur_sl == 0 || lock_sl < cur_sl)
                  {
                     if(m_trade.PositionModify(tkt, lock_sl, cur_tp))
                     {
                        string lock_reason = StringFormat("Guaranteed Floor (Ask %.5f <= Prev TP - Buffer) -> 100%% Lock", ask);
                        string msg = StringFormat("[TRAIL SL LOCK] %s #%d (SELL%s)\nReason: %s\nAction: Lock SL to Prev TP\nNew SL: %.5f", sym, tkt, tier_tag, lock_reason, lock_sl);
                        if(InpEnableSoundAlerts) Alert(msg);
                        if(InpEnablePushAlerts)  SendNotification(msg);
                        cur_sl = lock_sl;
                     }
                  }
               }
               // Stage 1A: Sub-Floor Lock when Ask touches prev_tp but before full penetration
               else if(ask <= prev_tp)
               {
                  double sub_sl = NormalizeDouble(prev_tp + pen_buf, digits);
                  if(sub_sl - ask < min_safe_dist) sub_sl = NormalizeDouble(ask + min_safe_dist, digits);
                  if(cur_sl == 0 || sub_sl < cur_sl)
                  {
                     if(m_trade.PositionModify(tkt, sub_sl, cur_tp))
                     {
                        string lock_reason = StringFormat("Guaranteed Floor (Ask %.5f <= Prev TP) -> Sub-Floor Lock", ask);
                        string msg = StringFormat("[TRAIL SL LOCK] %s #%d (SELL%s)\nReason: %s\nAction: Lock SL to Prev TP\nNew SL: %.5f", sym, tkt, tier_tag, lock_reason, sub_sl);
                        if(InpEnableSoundAlerts) Alert(msg);
                        if(InpEnablePushAlerts)  SendNotification(msg);
                        cur_sl = sub_sl;
                     }
                  }
               }
               // Fallback: If price approaches within proximity zone of new TP, ensure SL is locked to prev_tp
               else if(proximity_ok)
               {
                  double lock_sl = NormalizeDouble(prev_tp, digits);
                  if(cur_sl == 0 || lock_sl < cur_sl)
                  {
                     if(m_trade.PositionModify(tkt, lock_sl, cur_tp))
                     {
                        string lock_reason = StringFormat("In Zone (Cycle %d) -> SL Dikunci ke Prev TP (%.5f)", g_tracking_list[i].trail_cycle, prev_tp);
                        string msg = StringFormat("[TRAIL SL LOCK] %s #%d (SELL%s)\nReason: %s\nAction: Lock SL to Prev TP\nNew SL: %.5f", sym, tkt, tier_tag, lock_reason, lock_sl);
                        if(InpEnableSoundAlerts) Alert(msg);
                        if(InpEnablePushAlerts)  SendNotification(msg);
                        cur_sl = lock_sl;
                     }
                  }
               }
            }
            
            // --- PILLAR 2: DECAYING TARGET (TARGET MENJEMPUT BOLA) ---
            datetime cur_bar_0 = iTime(sym, tf, 0);
            if(g_tracking_list[i].extend_bar_time == 0) g_tracking_list[i].extend_bar_time = cur_bar_0;
            int bars_elapsed = iBarShift(sym, tf, g_tracking_list[i].extend_bar_time, false);
            if(InpExtendDecayBars > 0 && bars_elapsed >= InpExtendDecayBars && g_tracking_list[i].last_decay_bar_time != cur_bar_0)
            {
               if(ptype == POSITION_TYPE_BUY)
               {
                  double decay_floor = NormalizeDouble(prev_tp + spread, digits);
                  double rem_dist = cur_tp - bid;
                  if(cur_tp > decay_floor && rem_dist > (min_safe_dist * 2.0))
                  {
                     double decay_step = rem_dist * 0.33;
                     double target_tp = NormalizeDouble(cur_tp - decay_step, digits);
                     if(target_tp < decay_floor) target_tp = decay_floor;
                     if(target_tp < bid + min_safe_dist) target_tp = NormalizeDouble(bid + min_safe_dist, digits);
                     
                     if(target_tp < cur_tp - _Point)
                     {
                        if(m_trade.PositionModify(tkt, cur_sl, target_tp))
                        {
                           g_tracking_list[i].last_decay_bar_time = cur_bar_0;
                           string d_reason = StringFormat("Stalled %d bars -> Decaying TP %.5f -> %.5f", bars_elapsed, cur_tp, target_tp);
                           string msg = StringFormat("[TRAIL DECAYING TP] %s #%d (BUY%s)\nReason: %s\nAction: Lower TP to Capture Profit", sym, tkt, tier_tag, d_reason);
                           if(InpEnableSoundAlerts) Alert(msg);
                           if(InpEnablePushAlerts)  SendNotification(msg);
                           cur_tp = target_tp;
                        }
                     }
                  }
               }
               else if(ptype == POSITION_TYPE_SELL)
               {
                  double decay_floor = NormalizeDouble(prev_tp - spread, digits);
                  double rem_dist = ask - cur_tp;
                  if(cur_tp < decay_floor && rem_dist > (min_safe_dist * 2.0))
                  {
                     double decay_step = rem_dist * 0.33;
                     double target_tp = NormalizeDouble(cur_tp + decay_step, digits);
                     if(target_tp > decay_floor) target_tp = decay_floor;
                     if(target_tp > ask - min_safe_dist) target_tp = NormalizeDouble(ask - min_safe_dist, digits);
                     
                     if(target_tp > cur_tp + _Point)
                     {
                        if(m_trade.PositionModify(tkt, cur_sl, target_tp))
                        {
                           g_tracking_list[i].last_decay_bar_time = cur_bar_0;
                           string d_reason = StringFormat("Stalled %d bars -> Decaying TP %.5f -> %.5f", bars_elapsed, cur_tp, target_tp);
                           string msg = StringFormat("[TRAIL DECAYING TP] %s #%d (SELL%s)\nReason: %s\nAction: Raise TP to Capture Profit", sym, tkt, tier_tag, d_reason);
                           if(InpEnableSoundAlerts) Alert(msg);
                           if(InpEnablePushAlerts)  SendNotification(msg);
                           cur_tp = target_tp;
                        }
                     }
                  }
               }
            }
            
            // --- PILLAR 3: REJECTION KILL-SWITCH (BAR CLOSE REVERSAL EXIT) ---
            if(InpEnablePostExtendKillSwitch && g_tracking_list[i].last_killswitch_bar_time != cur_bar_0)
            {
               double b1_open  = iOpen(sym, tf, 1);
               double b1_close = iClose(sym, tf, 1);
               double b1_high  = iHigh(sym, tf, 1);
               double b1_low   = iLow(sym, tf, 1);
               double b1_body  = MathAbs(b1_close - b1_open);
               
               bool kill_switch_fired = false;
               string kill_reason = "";
               double pip_sz = GetSmartPipSize(sym);
               if(pip_sz <= 0) pip_sz = _Point;
               
               if(ptype == POSITION_TYPE_BUY)
               {
                  double upper_shadow = b1_high - MathMax(b1_open, b1_close);
                  if(upper_shadow >= (curr_tr * 0.5) && (upper_shadow >= (b1_body * 2.0) || b1_close < b1_open))
                  {
                     if(bid > (open_p + spread))
                     {
                        kill_switch_fired = true;
                        kill_reason = StringFormat("Bar 1 Bearish Rejection Wick (%.1fp >= 2x Body | TR: %.1fp)", upper_shadow / pip_sz, curr_tr / pip_sz);
                     }
                  }
               }
               else if(ptype == POSITION_TYPE_SELL)
               {
                  double lower_shadow = MathMin(b1_open, b1_close) - b1_low;
                  if(lower_shadow >= (curr_tr * 0.5) && (lower_shadow >= (b1_body * 2.0) || b1_close > b1_open))
                  {
                     if(ask < (open_p - spread))
                     {
                        kill_switch_fired = true;
                        kill_reason = StringFormat("Bar 1 Bullish Rejection Wick (%.1fp >= 2x Body | TR: %.1fp)", lower_shadow / pip_sz, curr_tr / pip_sz);
                     }
                  }
               }
               
               if(kill_switch_fired && TrackingProfitAtLeast1R(i, open_p, ptype, bid, ask))
               {
                  g_tracking_list[i].last_killswitch_bar_time = cur_bar_0;
                  if(m_trade.PositionClose(tkt))
                  {
                     string msg = StringFormat("[REJECTION KILL-SWITCH] %s #%d (%s%s)\nReason: %s\nAction: Immediate Close at Profit\nPrice: %.5f",
                                               sym, tkt, (ptype == POSITION_TYPE_BUY ? "BUY" : "SELL"), tier_tag, kill_reason, (ptype == POSITION_TYPE_BUY ? bid : ask));
                     if(InpEnableSoundAlerts) Alert(msg);
                     if(InpEnablePushAlerts)  SendNotification(msg);
                     continue;
                  }
               }
               else
               {
                  g_tracking_list[i].last_killswitch_bar_time = cur_bar_0;
               }
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| SYMBOL MATCHER HELPER                                            |
//+------------------------------------------------------------------+
string SignalModeLabel(const ENUM_SIGNAL_MODE mode)
{
   if(mode == SIGNAL_MODE_COMBO) return "COMBO (AND)";
   if(mode == SIGNAL_MODE_GRID) return "GRID";
   return "ANY (OR)";
}

string FindExactOrMarketWatchSymbol(string input_sym)
{
   StringTrimLeft(input_sym);
   StringTrimRight(input_sym);
   if(input_sym == "") return "";
   string probe = input_sym;
   StringToUpper(probe);
   if(probe == "ALL") return "ALL";
   
   // First check if symbol exists in Market Watch using SymbolSelect to add it if needed
   if(!SymbolSelect(input_sym, true))
   {
      // SymbolSelect failed, symbol doesn't exist - check all symbols for match
      int total_symbols = SymbolsTotal(false);
      string input_upper = input_sym;
      StringToUpper(input_upper);
      
      for(int i = 0; i < total_symbols; i++)
      {
         string cur_name = SymbolName(i, false);
         string cur_upper = cur_name;
         StringToUpper(cur_upper);
         if(cur_upper == input_upper || StringFind(cur_upper, input_upper) >= 0)
         {
            SymbolSelect(cur_name, true);
            return cur_name;
         }
      }
      return "";
   }
   
   // If SymbolSelect succeeded, symbol now exists in Market Watch
   return input_sym;
}

//+------------------------------------------------------------------+
//| TABLE SORTING LOGIC FOR RULES LIST                               |
//+------------------------------------------------------------------+
int CompareRules(int a, int b)
{
   if(g_sort_col == RULE_SORT_NO)
   {
      if(a < b) return g_sort_asc ? -1 : 1;
      if(a > b) return g_sort_asc ? 1 : -1;
      return 0;
   }
   
   int res = 0;
   switch(g_sort_col)
   {
      case RULE_SORT_SYM:
      {
         string sa = g_rules[a].symbol;
         string sb = g_rules[b].symbol;
         if(sa < sb) res = -1;
         else if(sa > sb) res = 1;
         break;
      }
      case RULE_SORT_DIR:
      {
         int da = (int)g_rules[a].direction;
         int db = (int)g_rules[b].direction;
         if(da < db) res = -1;
         else if(da > db) res = 1;
         break;
      }
      case RULE_SORT_LOT:
      {
         double la = g_rules[a].lot_value;
         double lb = g_rules[b].lot_value;
         if(la < lb) res = -1;
         else if(la > lb) res = 1;
         break;
      }
      case RULE_SORT_RR:
      {
         double rra = g_rules[a].risk_reward_ratio;
         double rrb = g_rules[b].risk_reward_ratio;
         if(rra < rrb) res = -1;
         else if(rra > rrb) res = 1;
         break;
      }
      case RULE_SORT_TF:
      {
         int tfa = PeriodSeconds(g_rules[a].timeframe);
         int tfb = PeriodSeconds(g_rules[b].timeframe);
         if(tfa < tfb) res = -1;
         else if(tfa > tfb) res = 1;
         break;
      }
      case RULE_SORT_MAX:
      {
         int ma = g_rules[a].max_orders;
         int mb = g_rules[b].max_orders;
         if(ma < mb) res = -1;
         else if(ma > mb) res = 1;
         break;
      }
      case RULE_SORT_MULT:
      case RULE_SORT_TP:
      {
         int mua = g_rules[a].entry_multiplier;
         int mub = g_rules[b].entry_multiplier;
         if(mua < mub) res = -1;
         else if(mua > mub) res = 1;
         else
         {
            int tpa = g_rules[a].multi_tp;
            int tpb = g_rules[b].multi_tp;
            if(tpa < tpb) res = -1;
            else if(tpa > tpb) res = 1;
         }
         break;
      }
      case RULE_SORT_DELAY:
      {
         int da = g_rules[a].delay_is_tf_close ? 100 : g_rules[a].delay_tf_pct;
         int db = g_rules[b].delay_is_tf_close ? 100 : g_rules[b].delay_tf_pct;
         if(da < db) res = -1;
         else if(da > db) res = 1;
         break;
      }
      case RULE_SORT_PRICE:
      {
         string pa = g_rules[a].bull_price_filter + g_rules[a].bear_price_filter;
         string pb = g_rules[b].bull_price_filter + g_rules[b].bear_price_filter;
         if(pa < pb) res = -1;
         else if(pa > pb) res = 1;
         break;
      }
      case RULE_SORT_TYPE:
      {
         int ma = (int)g_rules[a].signal_mode;
         int mb = (int)g_rules[b].signal_mode;
         if(ma < mb) res = -1;
         else if(ma > mb) res = 1;
         break;
      }
      case RULE_SORT_STATUS:
      {
         int sta = g_rules[a].active ? 1 : 0;
         int stb = g_rules[b].active ? 1 : 0;
         if(sta < stb) res = -1;
         else if(sta > stb) res = 1;
         break;
      }
      default:
         break;
   }
   
   if(res == 0)
   {
      if(a < b) res = -1;
      else if(a > b) res = 1;
      return res; // tie-breaker always keeps stable order
   }
   
   return g_sort_asc ? res : -res;
}

void GetSortedRuleIndices(int &indices[])
{
   int n = ArraySize(g_rules);
   ArrayResize(indices, n);
   for(int i = 0; i < n; i++) indices[i] = i;
   if(n <= 1) return;
   
   // Insertion sort for stable in-place index ordering
   for(int i = 1; i < n; i++)
   {
      int key = indices[i];
      int j = i - 1;
      while(j >= 0 && CompareRules(indices[j], key) > 0)
      {
         indices[j + 1] = indices[j];
         j--;
      }
      indices[j + 1] = key;
   }
}

//+------------------------------------------------------------------+
//| UI PRIMITIVE HELPERS                                             |
//+------------------------------------------------------------------+
void CreateRect(string name, int x, int y, int w, int h, color bg_color, color border_color)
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
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bg_color);
   ObjectSetInteger(0, name, OBJPROP_COLOR, border_color);
   ObjectSetInteger(0, name, OBJPROP_BORDER_TYPE, BORDER_FLAT);
}

void CreateLabel(string name, int x, int y, string text, color clr, int font_size = 8, bool bold = false)
{
   name = g_prefix + name;
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_BACK, false);
   }
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, font_size);
   ObjectSetString(0, name, OBJPROP_FONT, bold ? "Segoe UI Bold" : "Segoe UI");
}

void CreateButton(string name, int x, int y, int w, int h, string text, color bg_clr, color text_clr, color border_clr)
{
   name = g_prefix + name;
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_BUTTON, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_BACK, false);
   }
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bg_clr);
   ObjectSetInteger(0, name, OBJPROP_COLOR, text_clr);
   ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, border_clr);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 8);
   ObjectSetString(0, name, OBJPROP_FONT, "Segoe UI Bold");
}

void CreateEdit(string name, int x, int y, int w, int h, string text, color bg_clr, color text_clr)
{
   name = g_prefix + name;
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_EDIT, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_READONLY, false);
      ObjectSetInteger(0, name, OBJPROP_ALIGN, ALIGN_CENTER);
      ObjectSetString(0, name, OBJPROP_FONT, "Segoe UI Semibold");
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 8);
      ObjectSetString(0, name, OBJPROP_TEXT, text);
   }
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bg_clr);
   ObjectSetInteger(0, name, OBJPROP_COLOR, text_clr);
   ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, CLR_BORDER_HARD);
}

//+------------------------------------------------------------------+
//| Dashboard layout — tinggi kartu mengikuti tab (tanpa ruang kosong) |
//+------------------------------------------------------------------+
void ComputeFormDeckLayout(const int upper_y, int &deck_h, int &row_i_y, int &table_y, int &win_h)
{
   if(g_form_tab < 0 || g_form_tab > 2)
      g_form_tab = 0;
   // Satu tinggi kartu untuk tab TRADE / SIGNAL / EXIT (footer +32)
   row_i_y = upper_y + 196;
   deck_h  = 228;
   table_y = upper_y + deck_h + 5;
   win_h     = table_y + 270 + 26;
}

//+------------------------------------------------------------------+
//| DASHBOARD UI RENDERING                                           |
//+------------------------------------------------------------------+
void CreateDashboardUI()
{
   DestroyDashboardUI();
   
   int root_x = 20;
   int root_y = 20;
   int win_w  = 1040;
   int upper_y = root_y + 44;
   int form_deck_h = 232;
   int row_i_y     = upper_y + 200;
   int table_y     = upper_y + 237;
   int win_h       = 560;
   
   const bool form_grid_sig = (g_form_sig_mode == SIGNAL_MODE_GRID);
   ComputeFormDeckLayout(upper_y, form_deck_h, row_i_y, table_y, win_h);
   
   CreateRect("WIN_BG", root_x, root_y, win_w, win_h, CLR_PANEL_BG, CLR_BORDER_HARD);
   CreateRect("WIN_TOP", root_x, root_y, win_w, 36, CLR_CARD_BG, CLR_BORDER_HARD);
   CreateLabel("WIN_TITLE", root_x + 14, root_y + 9, "MULTIRULE AUTO TRADER", CLR_TEXT_PURE, 10, true);
   CreateLabel("WIN_TAG", root_x + 200, root_y + 10, "[REVERSAL MULTI-RULE]", CLR_CYAN_NEON, 8, true);
   
   string status_txt = g_master_power_enabled ? "ALL ACTIVE" : "ALL PAUSED";
   color status_bg  = g_master_power_enabled ? CLR_POWER_ON_BG : CLR_POWER_OFF_BG;
   color status_clr = g_master_power_enabled ? CLR_BULL_NEON : CLR_BEAR_NEON;
   const int master_w = 100;
   const int master_x = root_x + win_w - master_w - 15;
   const int master_y = root_y + 6;
   // Push cluster di kanan header, persis di kiri ALL ACTIVE (gaya ExpV2)
   int nx = master_x - 10;
   const int w_part = 88, w_tp = 52, w_sl = 52, w_open = 72;
   nx -= w_part;
   CreateButton("BTN_PUSH_PART", nx, root_y + 8, w_part, 20,
                g_push_notify_partial ? "[x] PARTIAL" : "[ ] PARTIAL",
                g_push_notify_partial ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG,
                g_push_notify_partial ? CLR_CYAN_NEON : CLR_TEXT_MED,
                g_push_notify_partial ? CLR_CYAN_NEON : CLR_BORDER_HARD);
   nx -= 4 + w_tp;
   CreateButton("BTN_PUSH_TP", nx, root_y + 8, w_tp, 20,
                g_push_notify_tp ? "[x] TP" : "[ ] TP",
                g_push_notify_tp ? CLR_POWER_ON_BG : CLR_PANEL_BG,
                g_push_notify_tp ? CLR_BULL_NEON : CLR_TEXT_MED,
                g_push_notify_tp ? CLR_BULL_NEON : CLR_BORDER_HARD);
   nx -= 4 + w_sl;
   CreateButton("BTN_PUSH_SL", nx, root_y + 8, w_sl, 20,
                g_push_notify_sl ? "[x] SL" : "[ ] SL",
                g_push_notify_sl ? CLR_POWER_OFF_BG : CLR_PANEL_BG,
                g_push_notify_sl ? CLR_BEAR_NEON : CLR_TEXT_MED,
                g_push_notify_sl ? CLR_BEAR_NEON : CLR_BORDER_HARD);
   nx -= 4 + w_open;
   CreateButton("BTN_PUSH_OPEN", nx, root_y + 8, w_open, 20,
                g_push_notify_open ? "[x] OPEN" : "[ ] OPEN",
                g_push_notify_open ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG,
                g_push_notify_open ? CLR_CYAN_NEON : CLR_TEXT_MED,
                g_push_notify_open ? CLR_CYAN_NEON : CLR_BORDER_HARD);
   nx -= 36;
   CreateLabel("LBL_NOTIF_TOP", nx, root_y + 11, "PUSH:", CLR_TEXT_MED, 8, true);
   CreateButton("BTN_TOGGLE_MASTER", master_x, master_y, master_w, 24, status_txt, status_bg, status_clr, status_clr);
   int form_w  = 540; // Perlebar form kiri agar teks tidak terpotong dan tidak tumpang tindih
   int prev_w  = win_w - form_w - 36;
   int prev_x  = root_x + form_w + 22;
   
   // 1A. Form Deck (Kiri) - Diperlebar
   CreateRect("CARD_FORM_DECK", root_x + 14, upper_y, form_w, form_deck_h, CLR_CARD_BG, CLR_BORDER_HARD);
   
   string form_header_txt = (g_editing_rule_idx >= 0) ? StringFormat("EDIT RULE #%d CONFIGURATION", g_editing_rule_idx + 1) : "ADD AUTO TRADER RULE";
   color form_header_clr = (g_editing_rule_idx >= 0) ? CLR_GOLD_NEON : CLR_CYAN_NEON;
   CreateLabel("LBL_FORM_HEADER", root_x + 22, upper_y + 6, form_header_txt, form_header_clr, 9, true);
   
   int tab_y = upper_y + 22;
   CreateButton("BTN_TAB_0", root_x + 22,  tab_y, 118, 20, "1. TRADE",
                (g_form_tab == 0 ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG), (g_form_tab == 0 ? CLR_GOLD_NEON : CLR_TEXT_MED), (g_form_tab == 0 ? CLR_GOLD_NEON : CLR_BORDER_HARD));
   CreateButton("BTN_TAB_1", root_x + 144, tab_y, 118, 20, "2. SIGNAL",
                (g_form_tab == 1 ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG), (g_form_tab == 1 ? CLR_GOLD_NEON : CLR_TEXT_MED), (g_form_tab == 1 ? CLR_GOLD_NEON : CLR_BORDER_HARD));
   CreateButton("BTN_TAB_2", root_x + 266, tab_y, 118, 20, "3. EXIT",
                (g_form_tab == 2 ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG), (g_form_tab == 2 ? CLR_GOLD_NEON : CLR_TEXT_MED), (g_form_tab == 2 ? CLR_GOLD_NEON : CLR_BORDER_HARD));
   // Row A: Symbol & Direction Toggle Buttons (y = upper_y + 48; di bawah baris tab +22..+42)
   if(g_form_tab == 0)
   {
   int row_a_y = upper_y + 48;
   CreateLabel("LBL_SYM", root_x + 22, row_a_y + 3, "SYMBOL:", CLR_TEXT_PURE, 8, true);
   CreateEdit("INP_SYM", root_x + 85, row_a_y, 118, 20, g_form_sym, CLR_CANVAS_BG, CLR_CYAN_NEON);
   
   color btn_both_bg = (g_form_direction == TRADE_DIR_BOTH) ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG;
   color btn_both_cl = (g_form_direction == TRADE_DIR_BOTH) ? CLR_CYAN_NEON : CLR_TEXT_MED;
   color btn_buy_bg  = (g_form_direction == TRADE_DIR_BUY) ? CLR_POWER_ON_BG : CLR_PANEL_BG;
   color btn_buy_cl  = (g_form_direction == TRADE_DIR_BUY) ? CLR_BULL_NEON : CLR_TEXT_MED;
   color btn_sell_bg = (g_form_direction == TRADE_DIR_SELL) ? CLR_POWER_OFF_BG : CLR_PANEL_BG;
   color btn_sell_cl = (g_form_direction == TRADE_DIR_SELL) ? CLR_BEAR_NEON : CLR_TEXT_MED;
   color btn_det_bg  = (g_form_direction == TRADE_DIR_DETECTED) ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG;
   color btn_det_cl  = (g_form_direction == TRADE_DIR_DETECTED) ? CLR_GOLD_NEON : CLR_TEXT_MED;
   
   CreateButton("BTN_DIR_BOTH", root_x + 210, row_a_y, 76, 20, "BUY & SELL", btn_both_bg, btn_both_cl, btn_both_cl);
   CreateButton("BTN_DIR_BUY",  root_x + 292, row_a_y, 76, 20, "BUY ONLY",  btn_buy_bg,  btn_buy_cl,  btn_buy_cl);
   CreateButton("BTN_DIR_SELL", root_x + 374, row_a_y, 76, 20, "SELL ONLY", btn_sell_bg, btn_sell_cl, btn_sell_cl);
   CreateButton("BTN_DIR_DETECTED", root_x + 456, row_a_y, 80, 20, "DETECTED", btn_det_bg, btn_det_cl, btn_det_cl);
   if(form_grid_sig)
   {
      ObjectSetString(0, g_prefix + "BTN_DIR_BUY", OBJPROP_TEXT, "BUY");
      ObjectSetString(0, g_prefix + "BTN_DIR_SELL", OBJPROP_TEXT, "SELL");
   }
   else
   {
      ObjectSetString(0, g_prefix + "BTN_DIR_BUY", OBJPROP_TEXT, "BUY ONLY");
      ObjectSetString(0, g_prefix + "BTN_DIR_SELL", OBJPROP_TEXT, "SELL ONLY");
   }

   // Row A2: Lot / cycle (eks tab CYCLE — digabung agar tab sparse tidak kosong)
   int row_ae_y = upper_y + 76;
   CreateLabel("LBL_LOT_MODE", root_x + 22, row_ae_y + 3, "RISK MODE:", CLR_TEXT_PURE, 8, true);
   string cur_code_a2 = AccountInfoString(ACCOUNT_CURRENCY);
   if(cur_code_a2 == "") cur_code_a2 = "USD";
   string lot_mode_str_a2 = "FIXED LOT";
   color lot_mode_clr_a2 = CLR_CYAN_NEON;
   if(g_form_lot_mode == LOT_RISK_PCT)
   {
      lot_mode_str_a2 = "% RISK";
      lot_mode_clr_a2 = CLR_GOLD_NEON;
   }
   else if(g_form_lot_mode == LOT_RISK_MONEY)
   {
      lot_mode_str_a2 = cur_code_a2;
      lot_mode_clr_a2 = CLR_BULL_NEON;
   }
   CreateButton("BTN_TOGGLE_LOT_MODE", root_x + 85, row_ae_y, 75, 20, lot_mode_str_a2, CLR_CANVAS_BG, lot_mode_clr_a2, CLR_BORDER_HARD);
   FormSanitizeLotValForMode();
   CreateEdit("INP_LOT", root_x + 165, row_ae_y, 50, 20, FormLotEditText(), CLR_CANVAS_BG, CLR_TEXT_PURE);
   if(!form_grid_sig)
   {
      CreateLabel("LBL_ENTRI_MULT", root_x + 225, row_ae_y + 3, "ENTRY MULT:", CLR_TEXT_PURE, 8, true);
      CreateEdit("INP_ENTRI_MULT", root_x + 305, row_ae_y, 35, 20, IntegerToString(g_form_entry_mult), CLR_CANVAS_BG, CLR_GOLD_NEON);
      CreateLabel("LBL_MULTI_TP", root_x + 348, row_ae_y + 3, "MULTI TP:", CLR_TEXT_PURE, 8, true);
      CreateEdit("INP_MULTI_TP", root_x + 405, row_ae_y, 30, 20, IntegerToString(g_form_multi_tp), CLR_CANVAS_BG, CLR_GOLD_NEON);
   }
   string cont_str_a2 = (g_form_cont_mode==2)?"CONT: NoBE":((g_form_cont_mode==1)?"CONT: ON":"CONT: OFF");
   color  cont_bg_a2  = (g_form_cont_mode > 0) ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG;
   color  cont_clr_a2 = (g_form_cont_mode == 2) ? CLR_CYAN_NEON : ((g_form_cont_mode > 0) ? CLR_GOLD_NEON : CLR_TEXT_MED);
   CreateButton("BTN_TOGGLE_CONT", root_x + 442, row_ae_y, 82, 20, cont_str_a2, cont_bg_a2, cont_clr_a2, cont_clr_a2);
   }

   // SIGNAL tab: MODE under label; signals stacked; SL-REV kanan (slot MODE lama)
   if(g_form_tab == 1 && !form_grid_sig)
   {
      int row_lbl  = upper_y + 48;
   int row_mode = upper_y + 66;
   int row_s1   = upper_y + 90;
   int row_s2   = upper_y + 112;
   int row_s3   = upper_y + 134;
   int row_s4   = upper_y + 156;

   CreateLabel("LBL_SIGS", root_x + 22, row_lbl + 3, "SIGNALS:", CLR_TEXT_PURE, 8, true);
   if(g_form_sig_mode == SIGNAL_MODE_COMBO)
      CreateButton("BTN_TOGGLE_SIG_MODE", root_x + 85, row_mode, 128, 20, "MODE: COMBO", CLR_TAB_ACTIVE_BG, CLR_GOLD_NEON, CLR_GOLD_NEON);
   else
      CreateButton("BTN_TOGGLE_SIG_MODE", root_x + 85, row_mode, 128, 20, "MODE: ANY", CLR_PANEL_BG, CLR_CYAN_NEON, CLR_CYAN_NEON);

   string rev_lbl = g_form_sl_reverse ? "SL-REV: ON" : "SL-REV: OFF";
   color rev_bg = g_form_sl_reverse ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG;
   color rev_cl = g_form_sl_reverse ? CLR_BEAR_NEON : CLR_TEXT_MED;
   CreateButton("BTN_TOGGLE_SL_REV", root_x + 320, row_s1, 108, 20, rev_lbl, rev_bg, rev_cl, rev_cl);

   if(g_form_sig_mode == SIGNAL_MODE_COMBO)
   {
      color p1_bg = g_form_sig_eng ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG;
      color p1_cl = g_form_sig_eng ? CLR_CYAN_NEON : CLR_TEXT_MED;
      string p1_txt = g_form_sig_eng ? "[x] ENG&STOCH" : "[ ] ENG&STOCH";
      CreateButton("BTN_SIG_ENG", root_x + 85, row_s1, 118, 20, p1_txt, p1_bg, p1_cl, p1_cl);
      string p2_txt = "[x] HMR&STOCH";
      if(g_form_direction == TRADE_DIR_BUY)  p2_txt = g_form_sig_hmr ? "[x] HMR&STOCH" : "[ ] HMR&STOCH";
      else if(g_form_direction == TRADE_DIR_SELL) p2_txt = g_form_sig_hmr ? "[x] SS&STOCH" : "[ ] SS&STOCH";
      else p2_txt = g_form_sig_hmr ? "[x] HMR/SS" : "[ ] HMR/SS";
      color p2_bg = g_form_sig_hmr ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG;
      color p2_cl = g_form_sig_hmr ? CLR_GOLD_NEON : CLR_TEXT_MED;
      CreateButton("BTN_SIG_HMR", root_x + 85, row_s2, 118, 20, p2_txt, p2_bg, p2_cl, p2_cl);
      color bound_bg = g_form_sig_bound ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG;
      color bound_cl = g_form_sig_bound ? CLR_BEAR_NEON : CLR_TEXT_MED;
      string bound_txt = g_form_sig_bound ? "[x] BDx2+HA" : "[ ] BDx2+HA";
      CreateButton("BTN_SIG_BOUND", root_x + 85, row_s3, 118, 20, bound_txt, bound_bg, bound_cl, bound_cl);
      CreateLabel("LBL_SIG_BOUND_HINT", root_x + 85 + 118 + 6, row_s3 + 3, "2x bound", CLR_TEXT_MED, 7, false);
   }
   else
   {
      color eng_bg = g_form_sig_eng ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG;
      color eng_cl = g_form_sig_eng ? CLR_CYAN_NEON : CLR_TEXT_MED;
      CreateButton("BTN_SIG_ENG", root_x + 85, row_s1, 118, 20, g_form_sig_eng ? "[x] ENG" : "[ ] ENG", eng_bg, eng_cl, eng_cl);
      string hmr_label = g_form_sig_hmr ? "[x] HMR/SS" : "[ ] HMR/SS";
      if(g_form_direction == TRADE_DIR_BUY)  hmr_label = g_form_sig_hmr ? "[x] HAMMER" : "[ ] HAMMER";
      else if(g_form_direction == TRADE_DIR_SELL) hmr_label = g_form_sig_hmr ? "[x] SHOOTING" : "[ ] SHOOTING";
      color hmr_bg = g_form_sig_hmr ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG;
      color hmr_cl = g_form_sig_hmr ? CLR_GOLD_NEON : CLR_TEXT_MED;
      CreateButton("BTN_SIG_HMR", root_x + 85, row_s2, 118, 20, hmr_label, hmr_bg, hmr_cl, hmr_cl);
      color stoch_bg = g_form_sig_stoch ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG;
      color stoch_cl = g_form_sig_stoch ? CLR_BULL_NEON : CLR_TEXT_MED;
      CreateButton("BTN_SIG_STOCH", root_x + 85, row_s3, 118, 20, g_form_sig_stoch ? "[x] STOCH" : "[ ] STOCH", stoch_bg, stoch_cl, stoch_cl);
      color bound_bg = g_form_sig_bound ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG;
      color bound_cl = g_form_sig_bound ? CLR_BEAR_NEON : CLR_TEXT_MED;
      CreateButton("BTN_SIG_BOUND", root_x + 85, row_s4, 118, 20, g_form_sig_bound ? "[x] BDx2" : "[ ] BDx2", bound_bg, bound_cl, bound_cl);
      CreateLabel("LBL_SIG_BOUND_HINT", root_x + 85 + 118 + 6, row_s4 + 3, "2x bound", CLR_TEXT_MED, 7, false);
   }
   }

   if(g_form_tab == 1 && form_grid_sig)
   {
   int row_gb_y = upper_y + 48;
   CreateLabel("LBL_GRID_SIG", root_x + 22, row_gb_y + 3, "GRID:", CLR_TEXT_PURE, 8, true);
   string smg = "MODE: GRID";
   CreateButton("BTN_TOGGLE_SIG_MODE", root_x + 85, row_gb_y, 155, 20, smg, CLR_TAB_ACTIVE_BG, CLR_GOLD_NEON, CLR_GOLD_NEON);
   CreateLabel("LBL_GRID_HINT1", root_x + 250, row_gb_y + 3, "Bound=zona; basket grid+martingale", CLR_TEXT_MED, 7, false);
   int row_g1_y = upper_y + 76;
   CreateLabel("LBL_GRID_MAXL", root_x + 22, row_g1_y + 3, "MAX LAYER:", CLR_TEXT_PURE, 8, true);
   CreateEdit("INP_GRID_MAX_LAYERS", root_x + 100, row_g1_y, 40, 20, IntegerToString(g_form_grid_max_layers), CLR_CANVAS_BG, CLR_GOLD_NEON);
   CreateLabel("LBL_GRID_MULT", root_x + 150, row_g1_y + 3, "MULT:", CLR_TEXT_PURE, 8, true);
   CreateEdit("INP_GRID_LOT_MULT", root_x + 195, row_g1_y, 45, 20, FormatFloatClean(g_form_grid_lot_mult, 2), CLR_CANVAS_BG, CLR_GOLD_NEON);
   CreateLabel("LBL_GRID_STEP", root_x + 250, row_g1_y + 3, "STEPxATR:", CLR_TEXT_PURE, 8, true);
   CreateEdit("INP_GRID_STEP_ATR", root_x + 318, row_g1_y, 45, 20, FormatFloatClean(g_form_grid_step_atr, 2), CLR_CANVAS_BG, CLR_CYAN_NEON);
   CreateLabel("LBL_GRID_EXPAND", root_x + 372, row_g1_y + 3, "EXP:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_GRID_STEP_EXP", root_x + 405, row_g1_y, 40, 20, FormatFloatClean(g_form_grid_step_exp, 2), CLR_CANVAS_BG, CLR_CYAN_NEON);
   }

   // Row C: Stop Loss Mode & Value / Target
   if(g_form_tab == 2 && !form_grid_sig)
   {
   int row_c_y = upper_y + 48;
   CreateLabel("LBL_SL_MODE", root_x + 22, row_c_y + 3, "SL MODE:", CLR_TEXT_PURE, 8, true);
   
   string sl_btn_lbl = "SL: ATR%";
   color  sl_btn_clr = CLR_CYAN_NEON;
   if(g_form_sl_mode == SL_MODE_RANGE)
   {
      sl_btn_lbl = "SL: RANGE";
      sl_btn_clr = CLR_GOLD_NEON;
   }
   else if(g_form_sl_mode == SL_MODE_TARGET)
   {
      sl_btn_lbl = "SL: TARGET";
      sl_btn_clr = CLR_BULL_NEON;
   }
   else if(g_form_sl_mode == SL_MODE_DYNAMIC)
   {
      sl_btn_lbl = "SL: DYN";
      sl_btn_clr = CLR_GOLD_NEON;
   }
   CreateButton("BTN_TOGGLE_SL_MODE", root_x + 85, row_c_y, 90, 20, sl_btn_lbl, CLR_CANVAS_BG, sl_btn_clr, CLR_BORDER_HARD);
   
   if(g_form_sl_mode == SL_MODE_ATR_PCT)
   {
      CreateLabel("LBL_SL_VAL", root_x + 185, row_c_y + 3, "% ATR:", CLR_TEXT_MED, 7, true);
      CreateEdit("INP_SL_VAL", root_x + 225, row_c_y, 50, 20, FormatFloatClean(g_form_sl_val, 1), CLR_CANVAS_BG, CLR_CYAN_NEON);
      CreateLabel("LBL_SL_HINT", root_x + 285, row_c_y + 3, "% penyangga dari ATR lilin (def: 50%)", CLR_TEXT_MED, 7, false);
   }
   else if(g_form_sl_mode == SL_MODE_RANGE)
   {
      CreateLabel("LBL_SL_VAL", root_x + 185, row_c_y + 3, "PIPS:", CLR_TEXT_MED, 7, true);
      CreateEdit("INP_SL_VAL", root_x + 225, row_c_y, 50, 20, FormatFloatClean(g_form_sl_val, 1), CLR_CANVAS_BG, CLR_GOLD_NEON);
      CreateLabel("LBL_SL_HINT", root_x + 285, row_c_y + 3, "Jarak pips universal (Smart Pip Engine)", CLR_TEXT_MED, 7, false);
   }
   else if(g_form_sl_mode == SL_MODE_TARGET)
   {
      if(g_form_direction == TRADE_DIR_BOTH || g_form_direction == TRADE_DIR_DETECTED)
      {
         CreateLabel("LBL_SL_TGT_B", root_x + 180, row_c_y + 3, "BUY SL:", CLR_BULL_NEON, 7, true);
         CreateEdit("INP_SL_TGT_B", root_x + 230, row_c_y, 80, 20, g_form_sl_target_buy, CLR_CANVAS_BG, CLR_TEXT_PURE);
         
         CreateLabel("LBL_SL_TGT_S", root_x + 320, row_c_y + 3, "SELL SL:", CLR_BEAR_NEON, 7, true);
         CreateEdit("INP_SL_TGT_S", root_x + 375, row_c_y, 80, 20, g_form_sl_target_sell, CLR_CANVAS_BG, CLR_TEXT_PURE);
         CreateLabel("LBL_SL_HINT", root_x + 465, row_c_y + 3, "*auto safe fallback", CLR_TEXT_MED, 6, false);
      }
      else if(g_form_direction == TRADE_DIR_BUY)
      {
         CreateLabel("LBL_SL_TGT_B", root_x + 185, row_c_y + 3, "BUY SL TARGET:", CLR_BULL_NEON, 7, true);
         CreateEdit("INP_SL_TGT_B", root_x + 285, row_c_y, 110, 20, g_form_sl_target_buy, CLR_CANVAS_BG, CLR_TEXT_PURE);
         CreateLabel("LBL_SL_HINT", root_x + 405, row_c_y + 3, "*fallback safe SL jika terlewati", CLR_TEXT_MED, 7, false);
      }
      else if(g_form_direction == TRADE_DIR_SELL)
      {
         CreateLabel("LBL_SL_TGT_S", root_x + 185, row_c_y + 3, "SELL SL TARGET:", CLR_BEAR_NEON, 7, true);
         CreateEdit("INP_SL_TGT_S", root_x + 285, row_c_y, 110, 20, g_form_sl_target_sell, CLR_CANVAS_BG, CLR_TEXT_PURE);
         CreateLabel("LBL_SL_HINT", root_x + 405, row_c_y + 3, "*fallback safe SL jika terlewati", CLR_TEXT_MED, 7, false);
      }
   }
   else if(g_form_sl_mode == SL_MODE_DYNAMIC)
   {
      CreateLabel("LBL_SL_VAL", root_x + 185, row_c_y + 3, "%ATR/PIP:", CLR_TEXT_MED, 7, true);
      CreateEdit("INP_SL_VAL", root_x + 235, row_c_y, 45, 20, FormatFloatClean(g_form_sl_val, 1), CLR_CANVAS_BG, CLR_GOLD_NEON);
      CreateLabel("LBL_SL_HINT", root_x + 288, row_c_y + 3, "DYN: avg pips ATR%+RANGE(+TARGET jika diisi)", CLR_TEXT_MED, 7, false);
      if(g_form_direction == TRADE_DIR_BOTH || g_form_direction == TRADE_DIR_DETECTED)
      {
         CreateEdit("INP_SL_TGT_B", root_x + 430, row_c_y, 70, 20, g_form_sl_target_buy, CLR_CANVAS_BG, CLR_TEXT_PURE);
         CreateEdit("INP_SL_TGT_S", root_x + 505, row_c_y, 70, 20, g_form_sl_target_sell, CLR_CANVAS_BG, CLR_TEXT_PURE);
      }
      else if(g_form_direction == TRADE_DIR_BUY)
         CreateEdit("INP_SL_TGT_B", root_x + 340, row_c_y, 80, 20, g_form_sl_target_buy, CLR_CANVAS_BG, CLR_TEXT_PURE);
      else if(g_form_direction == TRADE_DIR_SELL)
         CreateEdit("INP_SL_TGT_S", root_x + 340, row_c_y, 80, 20, g_form_sl_target_sell, CLR_CANVAS_BG, CLR_TEXT_PURE);
   }
   
   // Row D: Take Profit Mode & Ratio / Target & Timeframe (y = upper_y + 76)
   int row_d_y = upper_y + 76;
   CreateLabel("LBL_TP_MODE", root_x + 22, row_d_y + 3, "TP MODE:", CLR_TEXT_PURE, 8, true);
   string tp_btn_lbl = (g_form_tp_mode == TP_MODE_TARGET) ? "TP: TARGET" : "TP: RR";
   color  tp_btn_clr = (g_form_tp_mode == TP_MODE_TARGET) ? CLR_BULL_NEON : CLR_CYAN_NEON;
   CreateButton("BTN_TOGGLE_TP_MODE", root_x + 85, row_d_y, 85, 20, tp_btn_lbl, CLR_CANVAS_BG, tp_btn_clr, CLR_BORDER_HARD);
   
   if(g_form_tp_mode == TP_MODE_RR)
   {
      CreateLabel("LBL_RR", root_x + 175, row_d_y + 3, "RR:", CLR_TEXT_PURE, 8, true);
      CreateEdit("INP_RR", root_x + 200, row_d_y, 48, 20, FormatFloatClean(g_form_rr, 2), CLR_CANVAS_BG, CLR_CYAN_NEON);
      
      CreateLabel("LBL_TF", root_x + 252, row_d_y + 3, "TF:", CLR_TEXT_PURE, 8, true);
      int tf_min = 5;
      if(g_form_tf == PERIOD_M1) tf_min = 1;
      else if(g_form_tf == PERIOD_M5) tf_min = 5;
      else if(g_form_tf == PERIOD_M15) tf_min = 15;
      else if(g_form_tf == PERIOD_M30) tf_min = 30;
      else if(g_form_tf == PERIOD_H1) tf_min = 60;
      else if(g_form_tf == PERIOD_H4) tf_min = 240;
      else if(g_form_tf == PERIOD_D1) tf_min = 1440;
      CreateEdit("INP_TF", root_x + 275, row_d_y, 30, 20, IntegerToString(tf_min), CLR_CANVAS_BG, CLR_CYAN_NEON);
      
      if(g_form_tf == PERIOD_M5)
      {
         string m1_lbl = g_form_m1_fallback ? "M1: ON" : "M1: OFF";
         color m1_bg   = g_form_m1_fallback ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG;
         color m1_clr  = g_form_m1_fallback ? CLR_BULL_NEON : CLR_TEXT_MED;
         CreateButton("BTN_TOGGLE_M1", root_x + 310, row_d_y, 45, 20, m1_lbl, m1_bg, m1_clr, m1_clr);
      }
      
      CreateLabel("LBL_MAX_ORD", root_x + 360, row_d_y + 3, "MAX:", CLR_TEXT_PURE, 8, true);
      string max_ord_str = (g_form_max_orders <= 0) ? "UNL" : IntegerToString(g_form_max_orders);
      CreateEdit("INP_MAX_ORD", root_x + 395, row_d_y, 35, 20, max_ord_str, CLR_CANVAS_BG, CLR_GOLD_NEON);
      string max_btn_lbl = (g_form_max_orders <= 0) ? "UNL" : IntegerToString(g_form_max_orders) + "x";
      CreateButton("BTN_TOGGLE_MAX_ORD", root_x + 435, row_d_y, 30, 20, max_btn_lbl, CLR_PANEL_BG, CLR_CYAN_NEON, CLR_BORDER_HARD);
   }
   else // TP_MODE_TARGET
   {
      if(g_form_direction == TRADE_DIR_BOTH || g_form_direction == TRADE_DIR_DETECTED)
      {
         CreateLabel("LBL_TP_TGT_B", root_x + 175, row_d_y + 3, "B TP:", CLR_BULL_NEON, 7, true);
         CreateEdit("INP_TP_TGT_B", root_x + 205, row_d_y, 60, 20, g_form_tp_target_buy, CLR_CANVAS_BG, CLR_TEXT_PURE);
         
         CreateLabel("LBL_TP_TGT_S", root_x + 270, row_d_y + 3, "S TP:", CLR_BEAR_NEON, 7, true);
         CreateEdit("INP_TP_TGT_S", root_x + 300, row_d_y, 60, 20, g_form_tp_target_sell, CLR_CANVAS_BG, CLR_TEXT_PURE);
         
         CreateLabel("LBL_TF", root_x + 365, row_d_y + 3, "TF:", CLR_TEXT_PURE, 8, true);
         int tf_min = 5;
         if(g_form_tf == PERIOD_M1) tf_min = 1;
         else if(g_form_tf == PERIOD_M5) tf_min = 5;
         else if(g_form_tf == PERIOD_M15) tf_min = 15;
         else if(g_form_tf == PERIOD_M30) tf_min = 30;
         else if(g_form_tf == PERIOD_H1) tf_min = 60;
         else if(g_form_tf == PERIOD_H4) tf_min = 240;
         else if(g_form_tf == PERIOD_D1) tf_min = 1440;
        CreateEdit("INP_TF", root_x + 388, row_d_y, 25, 20, IntegerToString(tf_min), CLR_CANVAS_BG, CLR_CYAN_NEON);
        
         int max_lbl_x = root_x + 418;
         if(g_form_tf == PERIOD_M5)
         {
            string m1_lbl = g_form_m1_fallback ? "M1: ON" : "M1: OFF";
            color m1_bg   = g_form_m1_fallback ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG;
            color m1_clr  = g_form_m1_fallback ? CLR_BULL_NEON : CLR_TEXT_MED;
            CreateButton("BTN_TOGGLE_M1", root_x + 415, row_d_y, 45, 20, m1_lbl, m1_bg, m1_clr, m1_clr);
            max_lbl_x = root_x + 463;
         }
         CreateLabel("LBL_MAX_ORD", max_lbl_x, row_d_y + 3, "MAX:", CLR_TEXT_PURE, 8, true);
         string max_ord_str = (g_form_max_orders <= 0) ? "UNL" : IntegerToString(g_form_max_orders);
         CreateEdit("INP_MAX_ORD", max_lbl_x + 30, row_d_y, 30, 20, max_ord_str, CLR_CANVAS_BG, CLR_GOLD_NEON);
         string max_btn_lbl = (g_form_max_orders <= 0) ? "UNL" : IntegerToString(g_form_max_orders) + "x";
         CreateButton("BTN_TOGGLE_MAX_ORD", max_lbl_x + 65, row_d_y, 28, 20, max_btn_lbl, CLR_PANEL_BG, CLR_CYAN_NEON, CLR_BORDER_HARD);
      }
      else if(g_form_direction == TRADE_DIR_BUY)
      {
         CreateLabel("LBL_TP_TGT_B", root_x + 175, row_d_y + 3, "BUY TP:", CLR_BULL_NEON, 7, true);
         CreateEdit("INP_TP_TGT_B", root_x + 230, row_d_y, 85, 20, g_form_tp_target_buy, CLR_CANVAS_BG, CLR_TEXT_PURE);
         
         CreateLabel("LBL_TF", root_x + 320, row_d_y + 3, "TF:", CLR_TEXT_PURE, 8, true);
         int tf_min = 5;
         if(g_form_tf == PERIOD_M1) tf_min = 1;
         else if(g_form_tf == PERIOD_M5) tf_min = 5;
         else if(g_form_tf == PERIOD_M15) tf_min = 15;
         else if(g_form_tf == PERIOD_M30) tf_min = 30;
         else if(g_form_tf == PERIOD_H1) tf_min = 60;
         else if(g_form_tf == PERIOD_H4) tf_min = 240;
         else if(g_form_tf == PERIOD_D1) tf_min = 1440;
         CreateEdit("INP_TF", root_x + 342, row_d_y, 30, 20, IntegerToString(tf_min), CLR_CANVAS_BG, CLR_CYAN_NEON);
         
         if(g_form_tf == PERIOD_M5)
         {
            string m1_lbl = g_form_m1_fallback ? "M1: ON" : "M1: OFF";
            color m1_bg   = g_form_m1_fallback ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG;
            color m1_clr  = g_form_m1_fallback ? CLR_BULL_NEON : CLR_TEXT_MED;
            CreateButton("BTN_TOGGLE_M1", root_x + 375, row_d_y, 45, 20, m1_lbl, m1_bg, m1_clr, m1_clr);
         }
         
         CreateLabel("LBL_MAX_ORD", root_x + 425, row_d_y + 3, "MAX:", CLR_TEXT_PURE, 8, true);
         string max_ord_str = (g_form_max_orders <= 0) ? "UNL" : IntegerToString(g_form_max_orders);
         CreateEdit("INP_MAX_ORD", root_x + 455, row_d_y, 30, 20, max_ord_str, CLR_CANVAS_BG, CLR_GOLD_NEON);
         string max_btn_lbl = (g_form_max_orders <= 0) ? "UNL" : IntegerToString(g_form_max_orders) + "x";
         CreateButton("BTN_TOGGLE_MAX_ORD", root_x + 490, row_d_y, 28, 20, max_btn_lbl, CLR_PANEL_BG, CLR_CYAN_NEON, CLR_BORDER_HARD);
      }
      else // TRADE_DIR_SELL
      {
         CreateLabel("LBL_TP_TGT_S", root_x + 175, row_d_y + 3, "SELL TP:", CLR_BEAR_NEON, 7, true);
         CreateEdit("INP_TP_TGT_S", root_x + 230, row_d_y, 85, 20, g_form_tp_target_sell, CLR_CANVAS_BG, CLR_TEXT_PURE);
         
         CreateLabel("LBL_TF", root_x + 320, row_d_y + 3, "TF:", CLR_TEXT_PURE, 8, true);
         int tf_min = 5;
         if(g_form_tf == PERIOD_M1) tf_min = 1;
         else if(g_form_tf == PERIOD_M5) tf_min = 5;
         else if(g_form_tf == PERIOD_M15) tf_min = 15;
         else if(g_form_tf == PERIOD_M30) tf_min = 30;
         else if(g_form_tf == PERIOD_H1) tf_min = 60;
         else if(g_form_tf == PERIOD_H4) tf_min = 240;
         else if(g_form_tf == PERIOD_D1) tf_min = 1440;
         CreateEdit("INP_TF", root_x + 342, row_d_y, 30, 20, IntegerToString(tf_min), CLR_CANVAS_BG, CLR_CYAN_NEON);
         
         if(g_form_tf == PERIOD_M5)
         {
            string m1_lbl = g_form_m1_fallback ? "M1: ON" : "M1: OFF";
            color m1_bg   = g_form_m1_fallback ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG;
            color m1_clr  = g_form_m1_fallback ? CLR_BULL_NEON : CLR_TEXT_MED;
            CreateButton("BTN_TOGGLE_M1", root_x + 375, row_d_y, 45, 20, m1_lbl, m1_bg, m1_clr, m1_clr);
         }
         
         CreateLabel("LBL_MAX_ORD", root_x + 425, row_d_y + 3, "MAX:", CLR_TEXT_PURE, 8, true);
         string max_ord_str = (g_form_max_orders <= 0) ? "UNL" : IntegerToString(g_form_max_orders);
         CreateEdit("INP_MAX_ORD", root_x + 455, row_d_y, 30, 20, max_ord_str, CLR_CANVAS_BG, CLR_GOLD_NEON);
         string max_btn_lbl = (g_form_max_orders <= 0) ? "UNL" : IntegerToString(g_form_max_orders) + "x";
         CreateButton("BTN_TOGGLE_MAX_ORD", root_x + 490, row_d_y, 28, 20, max_btn_lbl, CLR_PANEL_BG, CLR_CYAN_NEON, CLR_BORDER_HARD);
      }
   }
   
   }
   if(g_form_tab == 2 && form_grid_sig)
   {
   int row_gx_y = upper_y + 48;
   string smg2 = "MODE: GRID";
   CreateButton("BTN_TOGGLE_SIG_MODE", root_x + 85, row_gx_y, 155, 20, smg2, CLR_TAB_ACTIVE_BG, CLR_GOLD_NEON, CLR_GOLD_NEON);
   int row_gx2_y = upper_y + 76;
   CreateLabel("LBL_GRID_BTP", root_x + 22, row_gx2_y + 3, "BASKET TP:", CLR_TEXT_PURE, 8, true);
   CreateEdit("INP_GRID_BASKET_TP", root_x + 100, row_gx2_y, 50, 20, FormatFloatClean(g_form_grid_basket_tp, 1), CLR_CANVAS_BG, CLR_GOLD_NEON);
   CreateLabel("LBL_GRID_TSTART", root_x + 160, row_gx2_y + 3, "TRAIL:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_GRID_TRAIL_START", root_x + 205, row_gx2_y, 45, 20, FormatFloatClean(g_form_grid_trail_start, 1), CLR_CANVAS_BG, CLR_CYAN_NEON);
   CreateLabel("LBL_GRID_TSTEP", root_x + 258, row_gx2_y + 3, "STEP:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_GRID_TRAIL_STEP", root_x + 300, row_gx2_y, 40, 20, FormatFloatClean(g_form_grid_trail_step, 1), CLR_CANVAS_BG, CLR_CYAN_NEON);
   int row_gx3_y = upper_y + 104;
   CreateLabel("LBL_GRID_CUT", root_x + 22, row_gx3_y + 3, "CUT REV:", CLR_TEXT_PURE, 8, true);
   CreateEdit("INP_GRID_CUT_REV", root_x + 90, row_gx3_y, 35, 20, IntegerToString(g_form_grid_cut_rev), CLR_CANVAS_BG, CLR_BEAR_NEON);
   CreateLabel("LBL_GRID_BLK", root_x + 135, row_gx3_y + 3, "BLK LAYER:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_GRID_BLOCK_REV", root_x + 205, row_gx3_y, 35, 20, IntegerToString(g_form_grid_block_rev), CLR_CANVAS_BG, CLR_BEAR_NEON);
   CreateLabel("LBL_GRID_EMERG", root_x + 250, row_gx3_y + 3, "SL BASKET:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_GRID_EMERG_SL", root_x + 318, row_gx3_y, 50, 20, FormatFloatClean(g_form_grid_emerg_sl, 1), CLR_CANVAS_BG, CLR_TEXT_MED);
   CreateLabel("LBL_GRID_EXIT_HINT", root_x + 22, row_gx3_y + 26, "Tutup kolektif basket; hedge OFF fase 1", CLR_TEXT_MED, 7, false);
   }

   // Row F: Trailing EWMA TR Settings (y = upper_y + 104)
   if(g_form_tab == 2 && !form_grid_sig)
   {
   int row_f_y = upper_y + 104;
   CreateLabel("LBL_TRAIL", root_x + 22, row_f_y + 3, "TRAIL EWMA:", CLR_TEXT_PURE, 8, true);
   string trail_be_str = g_form_trail_be_on ? "BE:ON" : "BE:OFF";
   CreateButton("BTN_TOGGLE_TRAIL_BE", root_x + 95, row_f_y, 48, 20, trail_be_str, CLR_CANVAS_BG, g_form_trail_be_on ? CLR_GOLD_NEON : CLR_TEXT_MED, CLR_BORDER_HARD);
   string sltp_str = g_form_trail_sltp_on ? "SLTP:ON" : "SLTP:OFF";
   CreateButton("BTN_TOGGLE_TRAIL_SLTP", root_x + 147, row_f_y, 58, 20, sltp_str, CLR_CANVAS_BG, g_form_trail_sltp_on ? CLR_GOLD_NEON : CLR_TEXT_MED, CLR_BORDER_HARD);
   string rks = g_form_standalone_reject_ks ? "REJ:ON" : "REJ:OFF";
   CreateButton("BTN_TOGGLE_REJ_KS", root_x + 210, row_f_y, 52, 20, rks, CLR_CANVAS_BG, g_form_standalone_reject_ks ? CLR_BEAR_NEON : CLR_TEXT_MED, CLR_BORDER_HARD);

   int row_f2_y = upper_y + 132;
   string be_mode_btn = (g_form_be_mode == TRAIL_BE_PROFIT) ? "BE: PROF" : "BE: PROX";
   color  be_mode_clr = (g_form_be_mode == TRAIL_BE_PROFIT) ? CLR_GOLD_NEON : CLR_CYAN_NEON;
   CreateButton("BTN_TOGGLE_BE_MODE", root_x + 22, row_f2_y, 62, 20, be_mode_btn, CLR_CANVAS_BG, be_mode_clr, CLR_BORDER_HARD);
   string be_lbl_str = (g_form_be_mode == TRAIL_BE_PROFIT) ? "xTR:" : "BE%:";
   string be_val_str = (g_form_be_mode == TRAIL_BE_PROFIT) ? DoubleToString(g_form_be_profit_mult, 1) : IntegerToString((int)MathRound(g_form_be_dist_pct));
   CreateLabel("LBL_BE_DIST", root_x + 90, row_f2_y + 3, be_lbl_str, CLR_TEXT_MED, 7, true);
   CreateEdit("INP_TRAIL_BE_DIST", root_x + 118, row_f2_y, 34, 20, be_val_str, CLR_CANVAS_BG, be_mode_clr);
   CreateLabel("LBL_EXT_DIST", root_x + 158, row_f2_y + 3, "EXT%:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_TRAIL_EXT_DIST", root_x + 190, row_f2_y, 30, 20, IntegerToString((int)MathRound(g_form_ext_dist_pct)), CLR_CANVAS_BG, CLR_GOLD_NEON);
   CreateLabel("LBL_TRAIL_DIST", root_x + 226, row_f2_y + 3, "MAX TR:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_TRAIL_DIST", root_x + 268, row_f2_y, 35, 20, DoubleToString(g_form_trail_dist, 1), CLR_CANVAS_BG, CLR_GOLD_NEON);
   CreateLabel("LBL_ATR_MULT_LBL", root_x + 318, row_f2_y + 3, "RELVOL:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_ATR_MULT", root_x + 365, row_f2_y, 42, 20, FormatFloatClean(g_form_atr_mult, 2), CLR_CANVAS_BG, CLR_CYAN_NEON);
   // Partial (EXIT tab, reversal)
   int row_part_y = upper_y + 160;
   {
   string cur_code_p2 = AccountInfoString(ACCOUNT_CURRENCY);
   if(cur_code_p2 == "") cur_code_p2 = "USD";
   CreateLabel("LBL_PARTIAL", root_x + 22, row_part_y + 3, "PARTIAL:", CLR_TEXT_PURE, 8, true);
   string part_on_lbl = g_form_partial_on ? "ON" : "OFF";
   color  part_on_clr = g_form_partial_on ? CLR_BULL_NEON : CLR_TEXT_MED;
   CreateButton("BTN_TOGGLE_PARTIAL", root_x + 85, row_part_y, 38, 20, part_on_lbl, CLR_CANVAS_BG, part_on_clr, CLR_BORDER_HARD);
   string part_mode_lbl = cur_code_p2;
   color  part_mode_clr = CLR_BULL_NEON;
   string part_hint     = "Trigger >= 2x target (Multi-TP proporsional)";
   if(g_form_partial_mode == PARTIAL_REWARD_PCT)
   {
      part_mode_lbl = "%REWARD";
      part_mode_clr = CLR_GOLD_NEON;
      part_hint     = "% volume lot (Trigger >= 1R)";
   }
   else if(g_form_partial_mode == PARTIAL_FIXED_LOT)
   {
      part_mode_lbl = "FIXED LOT";
      part_mode_clr = CLR_CYAN_NEON;
      part_hint     = "Fixed lot (Trigger >= 1R)";
   }
   CreateButton("BTN_TOGGLE_PARTIAL_MODE", root_x + 128, row_part_y, 82, 20, part_mode_lbl, CLR_CANVAS_BG, part_mode_clr, CLR_BORDER_HARD);
   CreateEdit("INP_PARTIAL_VAL", root_x + 216, row_part_y, 54, 20, FormatFloatClean(g_form_partial_val, 2), CLR_CANVAS_BG, CLR_TEXT_PURE);
   CreateLabel("LBL_PARTIAL_HINT", root_x + 278, row_part_y + 3, part_hint, CLR_TEXT_MED, 7, false);
   }
   }
   // Row G: % TF Progress Delay vs TF Close (y = upper_y + 76)
   if(g_form_tab == 0)
   {
   int row_g_y = upper_y + 104;
   CreateLabel("LBL_DELAY_MODE", root_x + 22, row_g_y + 3, "DELAY MODE:", CLR_TEXT_PURE, 8, true);
   string delay_mode_str = g_form_delay_close ? "TF CLOSE" : "% TF PROGRESS";
   color delay_mode_clr = g_form_delay_close ? CLR_GOLD_NEON : CLR_CYAN_NEON;
   CreateButton("BTN_TOGGLE_DELAY_MODE", root_x + 105, row_g_y, 115, 20, delay_mode_str, CLR_CANVAS_BG, delay_mode_clr, CLR_BORDER_HARD);
   
   if(!g_form_delay_close)
   {
      CreateLabel("LBL_DELAY_SEC", root_x + 230, row_g_y + 3, "% TF DELAY:", CLR_TEXT_PURE, 8, true);
      CreateEdit("INP_DELAY_SEC", root_x + 310, row_g_y, 45, 20, IntegerToString(g_form_delay_pct), CLR_CANVAS_BG, CLR_GOLD_NEON);
      CreateLabel("LBL_SEC_UNIT", root_x + 360, row_g_y + 3, "% umur lilin (0=instan)", CLR_TEXT_MED, 7, false);
   }
   
   // Row G2: Start Guard — Timer (MM:SS) vs WIB Clock (HH:MM:SS) (y = upper_y + 104)
   int row_g2_y = upper_y + 132;
   CreateLabel("LBL_SG_MODE", root_x + 22, row_g2_y + 3, "START GUARD:", CLR_TEXT_PURE, 8, true);
   string sg_btn_lbl = (g_form_sg_mode == START_GUARD_WIB) ? "JAM WIB" : "TIMER";
   color  sg_btn_clr = (g_form_sg_mode == START_GUARD_WIB) ? CLR_GOLD_NEON : CLR_CYAN_NEON;
   CreateButton("BTN_TOGGLE_SG_MODE", root_x + 105, row_g2_y, 76, 20, sg_btn_lbl, CLR_CANVAS_BG, sg_btn_clr, CLR_BORDER_HARD);
   
   if(g_form_sg_mode == START_GUARD_TIMER)
   {
      NormalizeTimerMinSec(g_form_sg_min, g_form_sg_sec);
      CreateLabel("LBL_SG_MIN", root_x + 188, row_g2_y + 3, "MIN:", CLR_TEXT_MED, 7, true);
      CreateEdit("INP_SG_MIN", root_x + 216, row_g2_y, 36, 20, StringFormat("%02d", g_form_sg_min), CLR_CANVAS_BG, CLR_CYAN_NEON);
      CreateLabel("LBL_SG_SEC", root_x + 258, row_g2_y + 3, "SEC:", CLR_TEXT_MED, 7, true);
      CreateEdit("INP_SG_SEC", root_x + 286, row_g2_y, 36, 20, StringFormat("%02d", g_form_sg_sec), CLR_CANVAS_BG, CLR_GOLD_NEON);
      CreateLabel("LBL_SG_HINT", root_x + 330, row_g2_y + 3, "Timer fixed rule baru (def 01:00)", CLR_TEXT_MED, 7, false);
   }
   else
   {
      NormalizeWibClockHMS(g_form_sg_hour, g_form_sg_min, g_form_sg_sec);
      CreateLabel("LBL_SG_HOUR", root_x + 188, row_g2_y + 3, "WIB:", CLR_GOLD_NEON, 7, true);
      CreateEdit("INP_SG_HOUR", root_x + 218, row_g2_y, 32, 20, StringFormat("%02d", g_form_sg_hour), CLR_CANVAS_BG, CLR_GOLD_NEON);
      CreateLabel("LBL_SG_COL1", root_x + 252, row_g2_y + 2, ":", CLR_TEXT_PURE, 9, true);
      CreateEdit("INP_SG_MIN", root_x + 259, row_g2_y, 32, 20, StringFormat("%02d", g_form_sg_min), CLR_CANVAS_BG, CLR_GOLD_NEON);
      CreateLabel("LBL_SG_COL2", root_x + 293, row_g2_y + 2, ":", CLR_TEXT_PURE, 9, true);
      CreateEdit("INP_SG_SEC", root_x + 300, row_g2_y, 32, 20, StringFormat("%02d", g_form_sg_sec), CLR_CANVAS_BG, CLR_GOLD_NEON);
      CreateLabel("LBL_SG_HINT", root_x + 340, row_g2_y + 3, "Boleh entri setelah jam WIB", CLR_TEXT_MED, 7, false);
   }
   
   // Row H: Price Bounds (langsung di bawah START GUARD +28)
   int row_h_y = upper_y + 160;
   if(g_form_direction == TRADE_DIR_BOTH)
   {
      CreateLabel("LBL_BULL_MAX", root_x + 22, row_h_y + 3, "BUY BOUND:", CLR_BULL_NEON, 8, true);
      CreateEdit("INP_BULL_MAX", root_x + 100, row_h_y, 150, 20, g_form_bmax, CLR_CANVAS_BG, CLR_TEXT_PURE);
      
      CreateLabel("LBL_BEAR_MIN", root_x + 265, row_h_y + 3, "SELL BOUND:", CLR_BEAR_NEON, 8, true);
      CreateEdit("INP_BEAR_MIN", root_x + 345, row_h_y, 150, 20, g_form_smin, CLR_CANVAS_BG, CLR_TEXT_PURE);
   }
   else if(g_form_direction == TRADE_DIR_BUY)
   {
      CreateLabel("LBL_BULL_MAX", root_x + 22, row_h_y + 3, "BUY BOUND (cth: <1.0850 atau 4040-4078):", CLR_BULL_NEON, 8, true);
      CreateEdit("INP_BULL_MAX", root_x + 280, row_h_y, 220, 20, g_form_bmax, CLR_CANVAS_BG, CLR_TEXT_PURE);
   }
   else if(g_form_direction == TRADE_DIR_SELL)
   {
      CreateLabel("LBL_BEAR_MIN", root_x + 22, row_h_y + 3, "SELL BOUND (cth: >1.0900 atau 4040-4078):", CLR_BEAR_NEON, 8, true);
      CreateEdit("INP_BEAR_MIN", root_x + 280, row_h_y, 220, 20, g_form_smin, CLR_CANVAS_BG, CLR_TEXT_PURE);
   }
   else if(g_form_direction == TRADE_DIR_DETECTED)
   {
      string pend_lbl = DetectedPendFilterBtnLabel((ENUM_DETECTED_PEND_FILTER)g_form_det_pend);
      CreateLabel("LBL_DET_PEND", root_x + 22, row_h_y + 3, "BOUNDS:", CLR_GOLD_NEON, 8, true);
      CreateButton("BTN_DET_PEND", root_x + 90, row_h_y, 200, 20, pend_lbl, CLR_TAB_ACTIVE_BG, CLR_GOLD_NEON, CLR_GOLD_NEON);
   }
   if(g_form_direction != TRADE_DIR_DETECTED)
      CreateLabel("LBL_GRACE_NOTE", root_x + 22, row_h_y + 24, "*Toleransi keluar area: 1.5x TF (nonaktif saat post-loss SL lock)", CLR_TEXT_MED, 7, false);
   else
      CreateLabel("LBL_GRACE_NOTE", root_x + 22, row_h_y + 24, "Detected: simbol default ALL (bisa diubah). Pending manual magic 0.", CLR_TEXT_MED, 7, false);
   }
   
   // Row I: Form Action Buttons — footer kartu (row_i_y dari ComputeFormDeckLayout)
   if(g_editing_rule_idx >= 0)
   {
      CreateButton("BTN_SUBMIT_RULE", root_x + 22, row_i_y, 280, 28, "UPDATE RULE #" + IntegerToString(g_editing_rule_idx + 1), CLR_TAB_ACTIVE_BG, CLR_GOLD_NEON, CLR_GOLD_NEON);
      CreateButton("BTN_DEFAULT_RULE", root_x + 310, row_i_y, 100, 28, "DEFAULT", CLR_CARD_BG, CLR_CYAN_NEON, CLR_BORDER_HARD);
      CreateButton("BTN_CANCEL_EDIT", root_x + 418, row_i_y, 95, 28, "CANCEL", CLR_CARD_BG, CLR_TEXT_MED, CLR_BORDER_HARD);
   }
   else
   {
      CreateButton("BTN_SUBMIT_RULE", root_x + 22, row_i_y, 385, 28, "+ ADD AUTO TRADER RULE", CLR_TAB_ACTIVE_BG, CLR_CYAN_NEON, CLR_CYAN_NEON);
      CreateButton("BTN_DEFAULT_RULE", root_x + 415, row_i_y, 100, 28, "DEFAULT", CLR_CARD_BG, CLR_CYAN_NEON, CLR_BORDER_HARD);
   }
   
   // 1B. Live Simulation & Active Settings Box (Kanan) - Lebih Ramping & Bermanfaat
   CreateRect("CARD_SIM_BOX", prev_x, upper_y, prev_w, form_deck_h, CLR_CANVAS_BG, CLR_BORDER_HARD);
   CreateRect("SIM_BOX_TOP", prev_x, upper_y, prev_w, 24, CLR_CARD_BG, CLR_BORDER_HARD);
   CreateLabel("SIM_BOX_TITLE", prev_x + 10, upper_y + 5, "ACTIVE SETTINGS & TRAIL SIMULATION", CLR_CYAN_NEON, 8, true);
   CreateLabel("SIM_BOX_TAG", prev_x + prev_w - 95, upper_y + 5, "[LIVE ENGINE]", CLR_GOLD_NEON, 8, true);
   
   // ================= SECTION 2: RULES TABLE (BOTTOM) =================
   CreateRect("CARD_TABLE", root_x + 14, table_y, win_w - 28, 270, CLR_CANVAS_BG, CLR_BORDER_HARD);
   
   // Table Header Bar (Dynamic Sort Buttons)
   CreateRect("TH_BG", root_x + 14, table_y, win_w - 28, 24, CLR_CARD_BG, CLR_BORDER_HARD);
   RenderTableHeaders(root_x, table_y);
   
   UpdatePreviewTerminalBox();
   UpdateDashboardUI();
   ChartRedraw();
}

void RenderTableHeaders(int root_x, int table_y)
{
   ObjectsDeleteAll(0, g_prefix + "BTN_TH_");
   ObjectsDeleteAll(0, g_prefix + "TH_");
   
   string s_no      = "NO"      + (g_sort_col == RULE_SORT_NO     ? (g_sort_asc ? " ▲" : " ▼") : "");
   string s_sym     = "SYMBOL"  + (g_sort_col == RULE_SORT_SYM    ? (g_sort_asc ? " ▲" : " ▼") : "");
   string s_dir     = "DIR"     + (g_sort_col == RULE_SORT_DIR    ? (g_sort_asc ? " ▲" : " ▼") : "");
   string s_lot     = "LOT"     + (g_sort_col == RULE_SORT_LOT    ? (g_sort_asc ? " ▲" : " ▼") : "");
   string s_sltp    = "SL/TP"   + (g_sort_col == RULE_SORT_RR     ? (g_sort_asc ? " ▲" : " ▼") : "");
   string s_tf      = "TF"      + (g_sort_col == RULE_SORT_TF     ? (g_sort_asc ? " ▲" : " ▼") : "");
   string s_max     = "MAX"     + (g_sort_col == RULE_SORT_MAX    ? (g_sort_asc ? " ▲" : " ▼") : "");
   string s_mult_tp = "MULT/TP" + ((g_sort_col == RULE_SORT_MULT || g_sort_col == RULE_SORT_TP) ? (g_sort_asc ? " ▲" : " ▼") : "");
   string s_delay   = "DELAY"   + (g_sort_col == RULE_SORT_DELAY  ? (g_sort_asc ? " ▲" : " ▼") : "");
   string s_price   = "PRICE"   + (g_sort_col == RULE_SORT_PRICE  ? (g_sort_asc ? " ▲" : " ▼") : "");
   string s_type    = "TYPE"    + (g_sort_col == RULE_SORT_TYPE   ? (g_sort_asc ? " ▲" : " ▼") : "");
   string s_stat    = "STATUS"  + (g_sort_col == RULE_SORT_STATUS ? (g_sort_asc ? " ▲" : " ▼") : "");

   CreateLabel("BTN_TH_NO",      root_x + 18,  table_y + 5, s_no,      (g_sort_col == RULE_SORT_NO)     ? CLR_GOLD_NEON : CLR_TEXT_MED, 9, true);
   CreateLabel("BTN_TH_SYM",     root_x + 52,  table_y + 5, s_sym,     (g_sort_col == RULE_SORT_SYM)    ? CLR_GOLD_NEON : CLR_TEXT_MED, 9, true);
   CreateLabel("BTN_TH_DIR",     root_x + 142, table_y + 5, s_dir,     (g_sort_col == RULE_SORT_DIR)    ? CLR_GOLD_NEON : CLR_TEXT_MED, 9, true);
   CreateLabel("BTN_TH_LOT",     root_x + 224, table_y + 5, s_lot,     (g_sort_col == RULE_SORT_LOT)    ? CLR_GOLD_NEON : CLR_TEXT_MED, 9, true);
   CreateLabel("BTN_TH_SLTP",    root_x + 294, table_y + 5, s_sltp,    (g_sort_col == RULE_SORT_RR)     ? CLR_GOLD_NEON : CLR_TEXT_MED, 9, true);
   CreateLabel("BTN_TH_TF",      root_x + 360, table_y + 5, s_tf,      (g_sort_col == RULE_SORT_TF)     ? CLR_GOLD_NEON : CLR_TEXT_MED, 9, true);
   CreateLabel("BTN_TH_MAX",     root_x + 424, table_y + 5, s_max,     (g_sort_col == RULE_SORT_MAX)    ? CLR_GOLD_NEON : CLR_TEXT_MED, 9, true);
   CreateLabel("BTN_TH_MULT_TP", root_x + 482, table_y + 5, s_mult_tp, (g_sort_col == RULE_SORT_MULT || g_sort_col == RULE_SORT_TP) ? CLR_GOLD_NEON : CLR_GOLD_NEON, 9, true);
   CreateLabel("BTN_TH_DELAY",   root_x + 556, table_y + 5, s_delay,   (g_sort_col == RULE_SORT_DELAY)  ? CLR_GOLD_NEON : CLR_CYAN_NEON, 9, true);
   CreateLabel("BTN_TH_PRICE",   root_x + 614, table_y + 5, s_price,   (g_sort_col == RULE_SORT_PRICE)  ? CLR_GOLD_NEON : CLR_TEXT_MED, 9, true);
   CreateLabel("BTN_TH_TYPE",    root_x + 756, table_y + 5, s_type,    (g_sort_col == RULE_SORT_TYPE)   ? CLR_GOLD_NEON : CLR_TEXT_MED, 9, true);
   CreateLabel("BTN_TH_STATUS",  root_x + 872, table_y + 5, s_stat,    (g_sort_col == RULE_SORT_STATUS) ? CLR_GOLD_NEON : CLR_TEXT_MED, 9, true);
   CreateLabel("TH_ACT",         root_x + 950, table_y + 5, "ACTIONS", CLR_TEXT_MED, 9, true);
}

void UpdatePreviewTerminalBox()
{
   int root_x  = 20;
   int root_y  = 20;
   int win_w   = 1040;
   int upper_y = root_y + 44;
   int form_w  = 540;
   int prev_w  = win_w - form_w - 36;
   int prev_x  = root_x + form_w + 22;
   int form_deck_h_prv = 232;
   int row_i_prv = 0, table_prv = 0, win_prv = 0;
   ComputeFormDeckLayout(upper_y, form_deck_h_prv, row_i_prv, table_prv, win_prv);
   const bool prv_compact = (form_deck_h_prv < 200);
   int line_y  = upper_y + 32;
   int dy      = prv_compact ? 10 : 14;
   int dy7     = prv_compact ? 9 : 14;
   int max_off = form_deck_h_prv - 38;
   
   ObjectsDeleteAll(0, g_prefix + "SIM_L");
   
   string prev_sym   = g_form_sym;
   string prev_dir   = "BUY & SELL";
   if(g_form_direction == TRADE_DIR_BUY) prev_dir = "BUY ONLY";
   else if(g_form_direction == TRADE_DIR_SELL) prev_dir = "SELL ONLY";
   else if(g_form_direction == TRADE_DIR_DETECTED) prev_dir = "DETECTED";
   
   string prev_tf    = StringSubstr(EnumToString(g_form_tf), 7);
   // Konsisten dengan preview rule terpilih dan kolom tabel: M5 menandai fallback M1
   if(g_form_tf == PERIOD_M5)
      prev_tf += g_form_m1_fallback ? "+M1" : " ONLY";
   double prev_rr    = g_form_rr;
   string prev_lot   = (g_form_lot_mode == LOT_FIXED) ? DoubleToString(g_form_lot_val, 2) + " Lot" : 
                       (g_form_lot_mode == LOT_RISK_PCT ? DoubleToString(g_form_lot_val, 1) + "% Risk" : 
                       DoubleToString(g_form_lot_val, 2) + " " + (AccountInfoString(ACCOUNT_CURRENCY) != "" ? AccountInfoString(ACCOUNT_CURRENCY) : "Money"));
   bool   prev_trail = g_form_trail_on;
   double prev_dist  = g_form_trail_dist;
   double prev_atr_m = g_form_atr_mult;
   int    prev_mult  = g_form_entry_mult;
   int    prev_mtp   = g_form_multi_tp;
   string prev_sm    = SignalModeLabel(g_form_sig_mode);
   bool   prev_eng   = g_form_sig_eng;
   bool   prev_hmr   = g_form_sig_hmr;
   bool   prev_stoch = g_form_sig_stoch;
   double prev_be_pct = g_form_be_dist_pct;
   double prev_ext_pct= g_form_ext_dist_pct;
   ENUM_TRAIL_BE_MODE prev_be_mode      = g_form_be_mode;
   double       prev_be_profit_mult     = g_form_be_profit_mult;
   ENUM_SL_MODE prev_sl_mode        = g_form_sl_mode;
   double       prev_sl_val         = g_form_sl_val;
   string       prev_sl_target_buy  = g_form_sl_target_buy;
   string       prev_sl_target_sell = g_form_sl_target_sell;
   ENUM_TP_MODE prev_tp_mode        = g_form_tp_mode;
   string       prev_tp_target_buy  = g_form_tp_target_buy;
   string       prev_tp_target_sell = g_form_tp_target_sell;
   ENUM_START_GUARD_MODE prev_sg_mode = g_form_sg_mode;
   int          prev_sg_h           = g_form_sg_hour;
   int          prev_sg_m           = g_form_sg_min;
   int          prev_sg_s           = g_form_sg_sec;
   bool         prev_part_on        = g_form_partial_on;
   ENUM_PARTIAL_MODE prev_part_mode = g_form_partial_mode;
   double       prev_part_val       = g_form_partial_val;
   bool         prev_cont           = g_form_continuation;
   int          prev_cont_mode      = g_form_cont_mode;
   bool         prev_trail_be       = g_form_trail_be_on;
   bool         prev_trail_sltp     = g_form_trail_sltp_on;
   bool         prev_reject_ks      = g_form_standalone_reject_ks;
   bool         prev_b_lock         = false;
   double       prev_b_sl           = 0.0;
   bool         prev_s_lock         = false;
   double       prev_s_sl           = 0.0;
   // Nilai grid untuk preview: default dari FORM, ditimpa dari rule terpilih
   // supaya baris [3] SINYAL dan [1] tidak mencampur dua sumber.
   int    prev_g_layers = g_form_grid_max_layers;
   double prev_g_mult   = g_form_grid_lot_mult;
   double prev_g_step   = g_form_grid_step_atr;
   double prev_g_exp    = g_form_grid_step_exp;
   double prev_g_tp     = g_form_grid_basket_tp;
   int    prev_g_cut    = g_form_grid_cut_rev;
   int    prev_g_block  = g_form_grid_block_rev;
   string prev_rule_tag = (g_editing_rule_idx >= 0) ? StringFormat("[RULE #%d EDIT]", g_editing_rule_idx + 1) : "[FORM INPUT]";
   
   int total_rules = ArraySize(g_rules);
   if(g_selected_rule_idx >= 0 && g_selected_rule_idx < total_rules && g_editing_rule_idx < 0)
   {
      int idx = g_selected_rule_idx;
      prev_sl_mode        = g_rules[idx].sl_mode;
      prev_sl_val         = g_rules[idx].sl_value;
      prev_sl_target_buy  = g_rules[idx].sl_target_buy;
      prev_sl_target_sell = g_rules[idx].sl_target_sell;
      prev_tp_mode        = g_rules[idx].tp_mode;
      prev_tp_target_buy  = g_rules[idx].tp_target_buy;
      prev_tp_target_sell = g_rules[idx].tp_target_sell;
      prev_sg_mode        = g_rules[idx].start_guard_mode;
      prev_sg_h           = g_rules[idx].start_guard_hour;
      prev_sg_m           = g_rules[idx].start_guard_min;
      prev_sg_s           = g_rules[idx].start_guard_sec;
      prev_part_on        = g_rules[idx].enable_partial;
      prev_part_mode      = g_rules[idx].partial_mode;
      prev_part_val       = g_rules[idx].partial_value;
      prev_cont           = g_rules[idx].continuation_mode;
      prev_cont_mode      = g_rules[idx].continuation_mode ? (g_rules[idx].continuation_no_be ? 2 : 1) : 0;
      prev_trail_be       = g_rules[idx].enable_trail_be;
      prev_trail_sltp     = g_rules[idx].enable_trail_sltp;
      prev_reject_ks      = g_rules[idx].enable_standalone_reject_ks;
      prev_b_lock         = g_rules[idx].buy_loss_lock;
      prev_b_sl           = g_rules[idx].buy_last_loss_sl;
      prev_s_lock         = g_rules[idx].sell_loss_lock;
      prev_s_sl           = g_rules[idx].sell_last_loss_sl;
      prev_sym   = g_rules[idx].symbol;
      prev_tf    = StringSubstr(EnumToString(g_rules[idx].timeframe), 7);
      if(g_rules[idx].timeframe == PERIOD_M5)
         prev_tf += g_rules[idx].allow_m1_fallback ? "+M1" : " ONLY";
      prev_rr    = g_rules[idx].risk_reward_ratio;
      prev_lot   = (g_rules[idx].lot_mode == LOT_FIXED) ? DoubleToString(g_rules[idx].lot_value, 2) + " Lot" : 
                   (g_rules[idx].lot_mode == LOT_RISK_PCT ? DoubleToString(g_rules[idx].lot_value, 1) + "% Risk" : 
                   DoubleToString(g_rules[idx].lot_value, 2) + " " + (AccountInfoString(ACCOUNT_CURRENCY) != "" ? AccountInfoString(ACCOUNT_CURRENCY) : "Money"));
      prev_trail = g_rules[idx].enable_trail;
      prev_dist  = g_rules[idx].trail_max_dist;
      prev_atr_m = g_rules[idx].atr_multiplier;
      prev_be_pct= g_rules[idx].trail_be_rem_dist_pct * 100.0;
      prev_ext_pct= g_rules[idx].trail_ext_rem_dist_pct * 100.0;
      prev_be_mode        = g_rules[idx].be_mode;
      prev_be_profit_mult = (g_rules[idx].trail_be_profit_mult > 0) ? g_rules[idx].trail_be_profit_mult : 1.5;
      prev_mult  = g_rules[idx].entry_multiplier;
      prev_mtp   = g_rules[idx].multi_tp;
      prev_sm    = SignalModeLabel(g_rules[idx].signal_mode);
      prev_eng   = g_rules[idx].sig_engulfing;
      prev_hmr   = g_rules[idx].sig_hammer_ss;
      prev_stoch = g_rules[idx].sig_stoch_ha;
      if(g_rules[idx].direction == TRADE_DIR_BUY)  prev_dir = "BUY ONLY";
      else if(g_rules[idx].direction == TRADE_DIR_SELL) prev_dir = "SELL ONLY";
      else if(g_rules[idx].direction == TRADE_DIR_DETECTED ||
              g_rules[idx].detected_mode) prev_dir = "DETECTED";
      else prev_dir = "BUY & SELL";
      prev_g_layers = g_rules[idx].grid_max_layers;
      prev_g_mult   = g_rules[idx].grid_lot_mult;
      prev_g_step   = g_rules[idx].grid_step_atr_mult;
      prev_g_exp    = g_rules[idx].grid_step_expand;
      prev_g_tp     = g_rules[idx].grid_basket_tp_money;
      prev_g_cut    = g_rules[idx].grid_cut_reversal_score;
      prev_g_block  = g_rules[idx].grid_block_layer_score;
      prev_rule_tag = StringFormat("[RULE #%d PREVIEW]", idx + 1);
   }
   
   string sig_list = "";
   if(g_form_sig_mode == SIGNAL_MODE_GRID || prev_sm == "GRID")
   {
      string cur_g = AccountInfoString(ACCOUNT_CURRENCY);
      if(cur_g == "") cur_g = "USD";
      sig_list = StringFormat("GRID | maxL %d mult %.2f step %.2fxATR | TP %.0f %s | cut>=%d block>=%d",
                              prev_g_layers, prev_g_mult, prev_g_step,
                              prev_g_tp, cur_g, prev_g_cut, prev_g_block);
   }
   else if(prev_sm == "COMBO (AND)" || prev_sm == "MODE: COMBO")
   {
      if(prev_eng) sig_list += (sig_list == "" ? "" : " | ") + "ENG & STOCH+HA";
      if(prev_hmr) sig_list += (sig_list == "" ? "" : " | ") + (prev_dir == "SELL ONLY" ? "SHOOTING & STOCH+HA" : (prev_dir == "BUY ONLY" ? "HAMMER & STOCH+HA" : "HMR/SS & STOCH+HA"));
   }
   else
   {
      if(prev_eng)   sig_list += (sig_list == "" ? "" : " + ") + "ENGULF";
      if(prev_hmr)   sig_list += (sig_list == "" ? "" : " + ") + "HAMMER/SS";
      if(prev_stoch) sig_list += (sig_list == "" ? "" : " + ") + "STOCH+HA";
   }
   if(sig_list == "") sig_list = "NONE";
   
   string sl_desc = "";
   color  sl_clr  = CLR_CYAN_NEON;
   if(prev_sl_mode == SL_MODE_ATR_PCT)
   {
      double pct = prev_sl_val > 0 ? prev_sl_val : 50.0;
      sl_desc = StringFormat("SL: [ATR%%] %.0f%% ATR (Buffer Volatilitas Dinamis)", pct);
      sl_clr  = CLR_CYAN_NEON;
   }
   else if(prev_sl_mode == SL_MODE_RANGE)
   {
      double pips = prev_sl_val > 0 ? prev_sl_val : 15.0;
      sl_desc = StringFormat("SL: [RANGE] %.1f Pips (Smart Pip Engine Universal)", pips);
      sl_clr  = CLR_GOLD_NEON;
   }
   else if(prev_sl_mode == SL_MODE_DYNAMIC)
   {
      sl_clr = CLR_GOLD_NEON;
      sl_desc = StringFormat("SL: [DYNAMIC] avg pips (ATR %%.0f + RANGE + optional TARGET)", prev_sl_val > 0 ? prev_sl_val : 50.0);
   }
   else if(prev_sl_mode == SL_MODE_TARGET)
   {
      sl_clr = CLR_BULL_NEON;
      if(prev_dir == "BUY ONLY")
         sl_desc = StringFormat("SL: [TARGET] Buy SL: %s (Safe Fallback)", prev_sl_target_buy != "" ? prev_sl_target_buy : "SafeAuto");
      else if(prev_dir == "SELL ONLY")
         sl_desc = StringFormat("SL: [TARGET] Sell SL: %s (Safe Fallback)", prev_sl_target_sell != "" ? prev_sl_target_sell : "SafeAuto");
      else
         sl_desc = StringFormat("SL: [TARGET] B: %s | S: %s (Safe Fallback)", prev_sl_target_buy != "" ? prev_sl_target_buy : "SafeAuto", prev_sl_target_sell != "" ? prev_sl_target_sell : "SafeAuto");
   }
   
   string tp_desc = "";
   color  tp_clr  = CLR_CYAN_NEON;
   if(prev_tp_mode == TP_MODE_RR)
   {
      tp_desc = StringFormat("TP: [RR] Rasio %s (Net Spread Compensated)", FormatRR(prev_rr));
      tp_clr  = CLR_CYAN_NEON;
   }
   else if(prev_tp_mode == TP_MODE_TARGET)
   {
      tp_clr = CLR_BULL_NEON;
      if(prev_dir == "BUY ONLY")
         tp_desc = StringFormat("TP: [TARGET] Buy TP: %s%s", prev_tp_target_buy != "" ? prev_tp_target_buy : "Tanpa TP", prev_tp_target_buy == "" ? " (Manual)" : "");
      else if(prev_dir == "SELL ONLY")
         tp_desc = StringFormat("TP: [TARGET] Sell TP: %s%s", prev_tp_target_sell != "" ? prev_tp_target_sell : "Tanpa TP", prev_tp_target_sell == "" ? " (Manual)" : "");
      else
         tp_desc = StringFormat("TP: [TARGET] B: %s | S: %s", prev_tp_target_buy != "" ? prev_tp_target_buy : "Manual", prev_tp_target_sell != "" ? prev_tp_target_sell : "Manual");
   }

   // 4 CATEGORIZED VISUAL SECTIONS (All Bold)
   // [1] TARGET & EKSEKUSI
   string l1 = StringFormat("[1] TARGET : %s (%s) | %s | %s", prev_sym, prev_tf, prev_dir, prev_rule_tag);
   string l2;
   if(g_form_sig_mode == SIGNAL_MODE_GRID || prev_sm == "GRID")
      l2 = StringFormat("    Lot awal: %s | Step %.2fxATR exp %.2f | Mode: %s", prev_lot, prev_g_step, prev_g_exp, prev_sm);
   else
      l2 = StringFormat("    Lot: %s | Multi TP: %dx | Entry: %dx | Mode: %s", prev_lot, prev_mtp, prev_mult, prev_sm);
   
   // [2] PROTEKSI SL & TP (SL First, TP Second)
   string l3 = "[2] PROTEKSI SL & TP :";
   string l4 = StringFormat("    • %s", sl_desc);
   string l5 = StringFormat("    • %s", tp_desc);
   
   // [3] SINYAL, GUARD & PARTIAL
   string cur_code_p = AccountInfoString(ACCOUNT_CURRENCY);
   if(cur_code_p == "") cur_code_p = "USD";
   string sg_str = (prev_sg_mode == START_GUARD_WIB)
                   ? StringFormat("WIB >= %02d:%02d:%02d", prev_sg_h, prev_sg_m, prev_sg_s)
                   : StringFormat("Timer %02d:%02d", prev_sg_m, prev_sg_s);
   string cont_info = (prev_cont_mode == 2) ? "CONT: NoBE" : ((prev_cont_mode == 1) ? "CONT: ON (Wajib All BE)" : "CONT: OFF (Post-Loss SL Lock)");
   if(!prev_cont && (prev_b_lock || prev_s_lock))
   {
      cont_info = "LOCK:";
      if(prev_b_lock) cont_info += StringFormat(" B<%.2f", prev_b_sl);
      if(prev_s_lock) cont_info += StringFormat(" S>%.2f", prev_s_sl);
   }
   string part_str = "Partial: OFF";
   if(prev_part_on)
   {
      if(prev_part_mode == PARTIAL_MONEY)
         part_str = StringFormat("Partial: %s %s (Trig >= %s)", FormatFloatClean(prev_part_val, 2), cur_code_p, FormatFloatClean(prev_part_val * 2.0, 2));
      else if(prev_part_mode == PARTIAL_REWARD_PCT)
         part_str = StringFormat("Partial: %s%% Lot (Trig >= 1R)", FormatFloatClean(prev_part_val, 1));
      else
         part_str = StringFormat("Partial: %s Lot (Trig >= 1R)", FormatFloatClean(prev_part_val, 2));
   }
   string l6  = StringFormat("[3] SINYAL : %s", sig_list);
   string l6b = StringFormat("    Guard: %s | %s", sg_str, cont_info);
   string l6c = StringFormat("    %s (Multi-TP Proporsional)", part_str);
   string l_sep = "-------------------------------------------------------------";
   
   // Jarak baris dipadatkan agar seluruh preview muat di kartu 232px
   // (sebelumnya baris terakhir jatuh di upper_y+262, keluar kartu).
   int y1 = line_y;
   int y2 = y1 + dy + (prv_compact ? 0 : 0);
   CreateLabel("SIM_L1", prev_x + 10, y1, l1, CLR_TEXT_PURE, 8, true);
   y2 = y1 + dy;
   CreateLabel("SIM_L2", prev_x + 10, y2, l2, CLR_GOLD_NEON, 8, true);
   y2 += dy;
   CreateLabel("SIM_L3", prev_x + 10, y2, l3, CLR_CYAN_NEON, 8, true);
   y2 += dy;
   CreateLabel("SIM_L4", prev_x + 10, y2, l4, sl_clr, 8, true);
   y2 += dy;
   CreateLabel("SIM_L5", prev_x + 10, y2, l5, tp_clr, 8, true);
   y2 += dy;
   CreateLabel("SIM_L6", prev_x + 10, y2, l6, CLR_CYAN_NEON, 8, true);
   y2 += dy7;
   CreateLabel("SIM_L6B", prev_x + 10, y2, l6b, CLR_GOLD_NEON, 7, true);
   y2 += dy7;
   CreateLabel("SIM_L6C", prev_x + 10, y2, l6c, prev_part_on ? CLR_BULL_NEON : CLR_TEXT_MED, 7, true);
   y2 += dy7;
   if(y2 <= line_y + max_off)
      CreateLabel("SIM_LSEP", prev_x + 10, y2, l_sep, CLR_BORDER_HARD, 7, false);
   y2 += (prv_compact ? 6 : 10);
   
   if(prev_trail || prev_trail_be || prev_trail_sltp || prev_reject_ks)
   {
      string l7 = StringFormat("[4] TRAIL: BE %s | SLTP %s | REJ-KS %s",
                               prev_trail_be ? "ON" : "OFF", prev_trail_sltp ? "ON" : "OFF", prev_reject_ks ? "ON" : "OFF");
      string l8 = "";
      if(prev_be_mode == TRAIL_BE_PROFIT)
         l8 = StringFormat("    • BE Trigger (Profit): Gain >= %.1fx TR -> Kunci BE", prev_be_profit_mult);
      else
         l8 = StringFormat("    • BE Trigger (Proximity): Sisa Target <= %.0f%% -> Kunci BE", prev_be_pct);
      string l9 = StringFormat("    • TP Extend : Sisa Target <= %.0f%% | RelVol >= %sx", prev_ext_pct, FormatFloatClean(prev_atr_m, 2));
      string l10= StringFormat("    • Max Dist  : <= %.1f TR | SL Lock: Prev TP (Cycle 2+)", prev_dist);
      string l11= "*Multi TP: Tiap tier dilindungi & ditrail independen";
      
      if(y2 <= line_y + max_off)
         CreateLabel("SIM_L7", prev_x + 10, y2, l7, CLR_GOLD_NEON, 8, true);
      y2 += dy7;
      if(y2 <= line_y + max_off)
         CreateLabel("SIM_L8", prev_x + 10, y2, l8, CLR_CYAN_NEON, 8, true);
      y2 += dy7;
      if(y2 <= line_y + max_off)
         CreateLabel("SIM_L9", prev_x + 10, y2, l9, CLR_BULL_NEON, 8, true);
      y2 += dy7;
      if(y2 <= line_y + max_off)
         CreateLabel("SIM_L10", prev_x + 10, y2, l10, CLR_TEXT_PURE, 8, true);
      if(!prv_compact && y2 + dy7 <= line_y + max_off)
         CreateLabel("SIM_L11", prev_x + 10, y2 + dy7, l11, CLR_TEXT_MED, 7, true);
   }
   else
   {
      if(y2 <= line_y + max_off)
         CreateLabel("SIM_L7", prev_x + 10, y2, "[4] AUTO TRAIL ENGINE: OFF", CLR_BEAR_NEON, 8, true);
      y2 += dy7;
      if(y2 <= line_y + max_off)
         CreateLabel("SIM_L8", prev_x + 10, y2, "    TP/SL tetap tanpa trailing.", CLR_TEXT_MED, 8, true);
      y2 += dy7;
      if(y2 <= line_y + max_off)
         CreateLabel("SIM_L9", prev_x + 10, y2, "*Klik baris rule di tabel bawah untuk preview", CLR_TEXT_MED, 7, true);
   }
}

void UpdateDashboardUI()
{
   int root_x  = 20;
   int root_y  = 20;
   int win_w   = 1040;
   int upper_y = root_y + 44;
   int form_deck_h = 232;
   int row_i_y = upper_y + 200;
   int table_y = upper_y + 237;
   int win_h = 560;
   ComputeFormDeckLayout(upper_y, form_deck_h, row_i_y, table_y, win_h);
   int start_y = table_y + 28;
   
   RenderTableHeaders(root_x, table_y);
   
   ObjectsDeleteAll(0, g_prefix + "ROW_");
   ObjectsDeleteAll(0, g_prefix + "BTN_EDIT_RULE_");
   ObjectsDeleteAll(0, g_prefix + "BTN_DEL_RULE_");
   ObjectsDeleteAll(0, g_prefix + "BTN_TOGGLE_RULE_");
   ObjectsDeleteAll(0, g_prefix + "BTN_RULES_PREV");
   ObjectsDeleteAll(0, g_prefix + "BTN_RULES_NEXT");
   ObjectsDeleteAll(0, g_prefix + "LBL_RULES_PAGE");
   
   int total_rules = ArraySize(g_rules);
   
   if(total_rules == 0)
   {
      CreateLabel("ROW_EMPTY", root_x + 350, start_y + 20, "Belum ada aturan Auto Trader. Tambahkan rule di atas!", CLR_TEXT_MED, 9, false);
      ChartRedraw();
      return;
   }
   
   int max_pages = (total_rules + RULES_PER_PAGE - 1) / RULES_PER_PAGE;
   if(g_rules_page >= max_pages) g_rules_page = max_pages - 1;
   if(g_rules_page < 0) g_rules_page = 0;
   
   int sorted_indices[];
   GetSortedRuleIndices(sorted_indices);
   
   int start_idx = g_rules_page * RULES_PER_PAGE;
   int end_idx   = start_idx + RULES_PER_PAGE;
   if(end_idx > total_rules) end_idx = total_rules;
   
   for(int pos = start_idx, r = 0; pos < end_idx; pos++, r++)
   {
      int i = sorted_indices[pos];
      int cur_y = start_y + (r * 42);
      string r_pfx = StringFormat("ROW_%d_", i);
      bool is_selected = (g_selected_rule_idx == i || g_editing_rule_idx == i);
      
      color row_bg = is_selected ? CLR_ROW_SELECTED : ((r % 2 == 0) ? CLR_CARD_BG : CLR_PANEL_BG);
      CreateRect(r_pfx + "BG", root_x + 14, cur_y, win_w - 28, 34, row_bg, is_selected ? CLR_GOLD_NEON : CLR_BORDER_SOFT);
      
      bool is_child = (g_rules[i].detected_parent_idx >= 0);
      if(is_child)
         CreateLabel(r_pfx + "TREE", root_x + 18, cur_y + 8, "\x2514", CLR_GOLD_NEON, 10, true);
      CreateLabel(r_pfx + "NO", root_x + (is_child ? 34 : 18), cur_y + 8, StringFormat("#%d", i + 1), CLR_TEXT_PURE, 9, true);
      string sym_disp = g_rules[i].symbol;
      if(is_child)
         sym_disp = "  " + sym_disp;
      else if(g_rules[i].detected_mode || g_rules[i].direction == TRADE_DIR_DETECTED)
         sym_disp = sym_disp + "*";
      CreateLabel(r_pfx + "SYM", root_x + 52, cur_y + 8, sym_disp, CLR_TEXT_PURE, 9, true);
      
      string dir_str = "BUY & SELL";
      color  dir_clr = CLR_CYAN_NEON;
      if(g_rules[i].direction == TRADE_DIR_BUY)  { dir_str = "BUY ONLY";  dir_clr = CLR_BULL_NEON; }
      else if(g_rules[i].direction == TRADE_DIR_SELL) { dir_str = "SELL ONLY"; dir_clr = CLR_BEAR_NEON; }
      else if(g_rules[i].direction == TRADE_DIR_DETECTED) { dir_str = "DETECTED"; dir_clr = CLR_GOLD_NEON; }
      CreateLabel(r_pfx + "DIR", root_x + 142, cur_y + 8, dir_str, dir_clr, 9, true);
      
      string lot_str = (g_rules[i].lot_mode == LOT_FIXED) ? DoubleToString(g_rules[i].lot_value, 2) + "L" : 
                       (g_rules[i].lot_mode == LOT_RISK_PCT ? DoubleToString(g_rules[i].lot_value, 1) + "%R" : 
                       DoubleToString(g_rules[i].lot_value, 1) + (AccountInfoString(ACCOUNT_CURRENCY) != "" ? AccountInfoString(ACCOUNT_CURRENCY) : "M"));
      CreateLabel(r_pfx + "LOT", root_x + 224, cur_y + 8, lot_str, CLR_TEXT_PURE, 9, true);
      
      string sl_part = StringFormat("%.0f%%", (g_rules[i].sl_value > 0 ? g_rules[i].sl_value : 50.0));
      if(g_rules[i].sl_mode == SL_MODE_RANGE)
         sl_part = StringFormat("%.0fp", g_rules[i].sl_value);
      else if(g_rules[i].sl_mode == SL_MODE_TARGET)
         sl_part = "TGT";
      else if(g_rules[i].sl_mode == SL_MODE_DYNAMIC)
         sl_part = "DYN";
      
      string tp_part = "2";
      if(g_rules[i].tp_mode == TP_MODE_TARGET)
         tp_part = "TGT";
      else
         tp_part = FormatFloatClean(g_rules[i].risk_reward_ratio, 2);
      if(is_child && g_rules[i].detected_trade_tp_target > 0.0)
      {
         int tp_dg = (int)SymbolInfoInteger(g_rules[i].symbol, SYMBOL_DIGITS);
         tp_part = DetectedFmtPrice(g_rules[i].detected_trade_tp_target, tp_dg);
      }
         
      string sltp_disp = sl_part + ":" + tp_part;
      
      color sltp_clr = CLR_CYAN_NEON;
      if(g_rules[i].tp_mode == TP_MODE_TARGET)
         sltp_clr = CLR_BULL_NEON;
      else if(g_rules[i].sl_mode == SL_MODE_TARGET)
         sltp_clr = CLR_GOLD_NEON;
      CreateLabel(r_pfx + "RR", root_x + 294, cur_y + 8, sltp_disp, sltp_clr, 9, true);
      
      string str_tf = StringSubstr(EnumToString(g_rules[i].timeframe), 7);
      if(g_rules[i].timeframe == PERIOD_M5)
         str_tf += g_rules[i].allow_m1_fallback ? "+M1" : "";
      CreateLabel(r_pfx + "TF", root_x + 360, cur_y + 8, "[" + str_tf + "]", CLR_GOLD_NEON, 9, true);
      
      string max_ord_disp = (g_rules[i].max_orders <= 0) ? "UNL" : StringFormat("%d/%dx", g_rules[i].orders_opened_count, g_rules[i].max_orders);
      color max_ord_clr = (g_rules[i].max_orders > 0 && g_rules[i].orders_opened_count >= g_rules[i].max_orders) ? CLR_BEAR_NEON : CLR_TEXT_PURE;
      CreateLabel(r_pfx + "MAX", root_x + 424, cur_y + 8, max_ord_disp, max_ord_clr, 9, true);
      
      int mult_disp = (g_rules[i].entry_multiplier <= 0) ? 1 : g_rules[i].entry_multiplier;
      int mtp_disp  = (g_rules[i].multi_tp <= 0) ? 1 : g_rules[i].multi_tp;
      string mult_tp_str = StringFormat("%dx/%dx", mult_disp, mtp_disp);
      CreateLabel(r_pfx + "MULT_TP", root_x + 482, cur_y + 8, mult_tp_str, CLR_GOLD_NEON, 9, true);
      
      string delay_disp = g_rules[i].delay_is_tf_close ? "Close" : (IntegerToString(g_rules[i].delay_tf_pct) + "%");
      CreateLabel(r_pfx + "DELAY", root_x + 556, cur_y + 8, delay_disp, CLR_CYAN_NEON, 9, true);
      
      string f_str = "";
      if(g_rules[i].direction == TRADE_DIR_DETECTED || (g_rules[i].detected_mode && g_rules[i].detected_parent_idx < 0))
      {
         f_str = DetectedPendFilterBtnLabel(DetectedPendFilterFromToken(g_rules[i].bull_price_filter));
      }
      else if(g_rules[i].direction == TRADE_DIR_BUY)
      {
         string bshow = g_rules[i].bull_price_filter;
         if(bshow == "") bshow = "ALL";
         // Token DET:* tidak sah di arah biasa; samarkan agar tabel tidak
         // menampilkan "B:DET:LS" untuk rule yang (karena file lama) masih menyimpannya.
         string bup = bshow;
         StringToUpper(bup);
         if(StringFind(bup, "DET:") == 0) bshow = "ALL";
         f_str = "B:" + bshow;
      }
      else if(g_rules[i].direction == TRADE_DIR_SELL)
      {
         string sshow = g_rules[i].bear_price_filter;
         if(sshow == "") sshow = "ALL";
         string sup = sshow;
         StringToUpper(sup);
         if(StringFind(sup, "DET:") == 0) sshow = "ALL";
         f_str = "S:" + sshow;
      }
      else
      {
         string bshow = g_rules[i].bull_price_filter;
         string sshow = g_rules[i].bear_price_filter;
         if(bshow == "") bshow = "ALL";
         if(sshow == "") sshow = "ALL";
         string bup = bshow;
         StringToUpper(bup);
         string sup = sshow;
         StringToUpper(sup);
         if(StringFind(bup, "DET:") == 0) bshow = "ALL";
         if(StringFind(sup, "DET:") == 0) sshow = "ALL";
         f_str = "B:" + bshow + " | S:" + sshow;
         // Kolom PRICE sempit (142px); dua rentang penuh berlebih. Ringkas bila
         // keduanya identik (umum di zona) supaya tidak menimpa kolom TYPE.
         if(bshow == sshow && StringLen(f_str) > 20)
            f_str = "BOTH:" + bshow;
      }
      CreateLabel(r_pfx + "FLT", root_x + 614, cur_y + 8, f_str, CLR_TEXT_PURE, 9, true);
      
      string type_str = SignalModeLabel(g_rules[i].signal_mode);
      color  type_clr = (g_rules[i].signal_mode == SIGNAL_MODE_COMBO) ? CLR_GOLD_NEON : CLR_CYAN_NEON;
      if(g_rules[i].detected_mode || g_rules[i].direction == TRADE_DIR_DETECTED)
      {
         type_str = "DET PARENT";
         type_clr = CLR_GOLD_NEON;
      }
      else if(is_child)
      {
         type_str = StringFormat("DET #%d", g_rules[i].detected_parent_idx + 1);
         type_clr = CLR_GOLD_NEON;
      }
      CreateLabel(r_pfx + "TYPE", root_x + 756, cur_y + 8, type_str, type_clr, 9, true);
      
      string r_status_txt = g_rules[i].active ? "ACTIVE" : "PAUSED";
      color  r_status_bg  = g_rules[i].active ? CLR_POWER_ON_BG : CLR_POWER_OFF_BG;
      color  r_status_clr = g_rules[i].active ? CLR_BULL_NEON : CLR_BEAR_NEON;
      CreateButton("BTN_TOGGLE_RULE_" + IntegerToString(i), root_x + 868, cur_y + 5, 62, 24, r_status_txt, r_status_bg, r_status_clr, r_status_clr);
      
      if(!is_child)
         CreateButton("BTN_EDIT_RULE_" + IntegerToString(i), root_x + 946, cur_y + 5, 38, 24, "EDIT", is_selected ? CLR_TAB_ACTIVE_BG : CLR_CARD_BG, is_selected ? CLR_GOLD_NEON : CLR_CYAN_NEON, is_selected ? CLR_GOLD_NEON : CLR_BORDER_HARD);
      CreateButton("BTN_DEL_RULE_"  + IntegerToString(i), root_x + 990, cur_y + 5, 24, 24, "X",  C'34,8,18', CLR_BEAR_NEON, CLR_BEAR_NEON);
   }
   
   // Render pagination buttons dynamically if rules exceed RULES_PER_PAGE
   if(max_pages > 1)
   {
      int pag_y = table_y + 242;
      CreateButton("BTN_RULES_PREV", root_x + win_w - 180, pag_y, 50, 20, "< PREV", CLR_CARD_BG, g_rules_page > 0 ? CLR_CYAN_NEON : CLR_TEXT_MED, CLR_BORDER_HARD);
      CreateLabel("LBL_RULES_PAGE", root_x + win_w - 120, pag_y + 3, StringFormat("Hal %d/%d", g_rules_page + 1, max_pages), CLR_TEXT_PURE, 8, true);
      CreateButton("BTN_RULES_NEXT", root_x + win_w - 65, pag_y, 50, 20, "NEXT >", CLR_CARD_BG, g_rules_page < max_pages - 1 ? CLR_CYAN_NEON : CLR_TEXT_MED, CLR_BORDER_HARD);
   }
   
   ChartRedraw();
}

void DestroyDashboardUI()
{
   ObjectsDeleteAll(0, g_prefix);
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| PERSISTENCE (SAVE / LOAD STATE TO FILE - FORMAT V4)              |
//+------------------------------------------------------------------+
void SaveStateToFile()
{
   string filename = "EAT_MultiRules_" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) + ".bin";
   int handle = FileOpen(filename, FILE_WRITE|FILE_BIN);
   if(handle != INVALID_HANDLE)
   {
      FileWriteInteger(handle, g_master_power_enabled ? 1 : 0);
      FileWriteInteger(handle, 19); // v19 detected_bound_anchor + form sig_bound
      
      int total_rules = ArraySize(g_rules);
      FileWriteInteger(handle, total_rules);
      
      for(int i = 0; i < total_rules; i++)
      {
         int sym_len = StringLen(g_rules[i].symbol);
         FileWriteInteger(handle, sym_len);
         if(sym_len > 0) FileWriteString(handle, g_rules[i].symbol, sym_len);
            
         FileWriteInteger(handle, (int)g_rules[i].direction);
         FileWriteDouble(handle, g_rules[i].risk_reward_ratio);
         FileWriteInteger(handle, (int)g_rules[i].timeframe);
         FileWriteInteger(handle, (int)g_rules[i].lot_mode);
         FileWriteDouble(handle, g_rules[i].lot_value);
         FileWriteInteger(handle, g_rules[i].enable_trail ? 1 : 0);
         FileWriteDouble(handle, g_rules[i].trail_max_dist);
         FileWriteDouble(handle, g_rules[i].atr_multiplier);
         
         int bf_len = StringLen(g_rules[i].bull_price_filter);
         FileWriteInteger(handle, bf_len);
         if(bf_len > 0) FileWriteString(handle, g_rules[i].bull_price_filter, bf_len);
         
         int sf_len = StringLen(g_rules[i].bear_price_filter);
         FileWriteInteger(handle, sf_len);
         if(sf_len > 0) FileWriteString(handle, g_rules[i].bear_price_filter, sf_len);
         
         FileWriteInteger(handle, g_rules[i].max_orders);
         FileWriteInteger(handle, g_rules[i].entry_multiplier);
         FileWriteInteger(handle, g_rules[i].multi_tp);
         FileWriteInteger(handle, g_rules[i].delay_tf_pct);
         FileWriteInteger(handle, g_rules[i].delay_is_tf_close ? 1 : 0);
         FileWriteInteger(handle, g_rules[i].orders_opened_count);
         FileWriteInteger(handle, g_rules[i].active ? 1 : 0);
         
         // V5 additions per rule
         FileWriteInteger(handle, g_rules[i].sig_engulfing ? 1 : 0);
         FileWriteInteger(handle, g_rules[i].sig_hammer_ss ? 1 : 0);
         FileWriteInteger(handle, g_rules[i].sig_stoch_ha  ? 1 : 0);
         FileWriteInteger(handle, (int)g_rules[i].signal_mode);
         FileWriteDouble(handle, g_rules[i].trail_be_rem_dist_pct);
         FileWriteInteger(handle, g_rules[i].allow_m1_fallback ? 1 : 0);

         // V6 additions per rule
         FileWriteInteger(handle, g_rules[i].continuation_mode ? 1 : 0);

         // V7 additions per rule
         FileWriteDouble(handle, g_rules[i].trail_ext_rem_dist_pct);

         // V8 additions per rule
         FileWriteInteger(handle, (int)g_rules[i].sl_mode);
         FileWriteDouble(handle, g_rules[i].sl_value);
         int stb_len = StringLen(g_rules[i].sl_target_buy);
         FileWriteInteger(handle, stb_len);
         if(stb_len > 0) FileWriteString(handle, g_rules[i].sl_target_buy, stb_len);
         int sts_len = StringLen(g_rules[i].sl_target_sell);
         FileWriteInteger(handle, sts_len);
         if(sts_len > 0) FileWriteString(handle, g_rules[i].sl_target_sell, sts_len);

         // V9 additions per rule
         FileWriteInteger(handle, (int)g_rules[i].tp_mode);
         int tpb_len = StringLen(g_rules[i].tp_target_buy);
         FileWriteInteger(handle, tpb_len);
         if(tpb_len > 0) FileWriteString(handle, g_rules[i].tp_target_buy, tpb_len);
         int tps_len = StringLen(g_rules[i].tp_target_sell);
         FileWriteInteger(handle, tps_len);
         if(tps_len > 0) FileWriteString(handle, g_rules[i].tp_target_sell, tps_len);

         // V10 additions per rule
         FileWriteInteger(handle, (int)g_rules[i].be_mode);
         FileWriteDouble(handle, g_rules[i].trail_be_profit_mult);

         // V11 additions per rule (Start Guard & Partial Close)
         FileWriteInteger(handle, (int)g_rules[i].start_guard_mode);
         FileWriteInteger(handle, g_rules[i].start_guard_hour);
         FileWriteInteger(handle, g_rules[i].start_guard_min);
         FileWriteInteger(handle, g_rules[i].start_guard_sec);
         FileWriteInteger(handle, g_rules[i].enable_partial ? 1 : 0);
         FileWriteInteger(handle, (int)g_rules[i].partial_mode);
         FileWriteDouble(handle, g_rules[i].partial_value);

        FileWriteInteger(handle, g_rules[i].detected_mode ? 1 : 0);
        FileWriteInteger(handle, g_rules[i].detected_parent_idx);
         FileWriteInteger(handle, (int)g_rules[i].detected_source_id);
         FileWriteInteger(handle, (int)g_rules[i].detected_marker_ticket);
         FileWriteDouble(handle, g_rules[i].detected_range_width);
         FileWriteInteger(handle, g_rules[i].detected_has_range ? 1 : 0);
         FileWriteInteger(handle, g_rules[i].detected_range_high_side ? 1 : 0);
         FileWriteInteger(handle, (int)g_rules[i].detected_marker_type);
         FileWriteDouble(handle, g_rules[i].detected_anchor_price);
         FileWriteDouble(handle, g_rules[i].detected_bound_anchor);
         FileWriteDouble(handle, g_rules[i].detected_marker_price);
         FileWriteInteger(handle, g_rules[i].detected_race_winner ? 1 : 0);
         FileWriteInteger(handle, g_rules[i].sig_bound_repeat ? 1 : 0);
         FileWriteInteger(handle, g_rules[i].br_buy_half);
         FileWriteInteger(handle, g_rules[i].br_sell_half);
         FileWriteDouble(handle, g_rules[i].br_buy_kali);
         FileWriteDouble(handle, g_rules[i].br_sell_kali);
         FileWriteInteger(handle, g_rules[i].grid_max_layers);
         FileWriteDouble(handle, g_rules[i].grid_lot_mult);
         FileWriteDouble(handle, g_rules[i].grid_step_atr_mult);
         FileWriteDouble(handle, g_rules[i].grid_step_expand);
         FileWriteDouble(handle, g_rules[i].grid_basket_tp_money);
         FileWriteDouble(handle, g_rules[i].grid_trail_start_money);
         FileWriteDouble(handle, g_rules[i].grid_trail_step_money);
         FileWriteDouble(handle, g_rules[i].grid_thrust_hold_mult);
         FileWriteDouble(handle, g_rules[i].grid_emergency_sl_money);
         FileWriteInteger(handle, g_rules[i].grid_cut_reversal_score);
         FileWriteInteger(handle, g_rules[i].grid_block_layer_score);
         FileWriteInteger(handle, g_rules[i].grid_allow_counter ? 1 : 0);
         FileWriteInteger(handle, g_rules[i].enable_trail_be ? 1 : 0);
         FileWriteInteger(handle, g_rules[i].enable_trail_sltp ? 1 : 0);
         FileWriteInteger(handle, g_rules[i].continuation_no_be ? 1 : 0);
         FileWriteInteger(handle, g_rules[i].enable_standalone_reject_ks ? 1 : 0);
        FileWriteDouble(handle, g_rules[i].detected_trade_tp_target);
         FileWriteInteger(handle, g_rules[i].sl_reverse_stop ? 1 : 0);
      }

      // 3. Persistent Add/Edit form state (so re-attach keeps last typed values)
      int form_sym_len = StringLen(g_form_sym);
      FileWriteInteger(handle, form_sym_len);
      if(form_sym_len > 0) FileWriteString(handle, g_form_sym, form_sym_len);

      FileWriteInteger(handle, (int)g_form_tf);
      FileWriteDouble(handle, g_form_rr);

      int form_bf_len = StringLen(g_form_bmax);
      FileWriteInteger(handle, form_bf_len);
      if(form_bf_len > 0) FileWriteString(handle, g_form_bmax, form_bf_len);

      int form_sf_len = StringLen(g_form_smin);
      FileWriteInteger(handle, form_sf_len);
      if(form_sf_len > 0) FileWriteString(handle, g_form_smin, form_sf_len);

      FileWriteInteger(handle, g_form_delay_pct);
      FileWriteInteger(handle, g_form_delay_close ? 1 : 0);

      FileWriteInteger(handle, g_form_max_orders);
      FileWriteInteger(handle, g_form_entry_mult);
      FileWriteInteger(handle, g_form_multi_tp);

      FileWriteInteger(handle, (int)g_form_direction);
      FileWriteInteger(handle, (int)g_form_lot_mode);
      FileWriteDouble(handle, g_form_lot_val);
      FileWriteInteger(handle, g_form_trail_on ? 1 : 0);
      FileWriteDouble(handle, g_form_trail_dist);
      FileWriteDouble(handle, g_form_atr_mult);

      // V5 additions for form state
      FileWriteInteger(handle, g_form_sig_eng ? 1 : 0);
      FileWriteInteger(handle, g_form_sig_hmr ? 1 : 0);
      FileWriteInteger(handle, g_form_sig_stoch ? 1 : 0);
      FileWriteInteger(handle, (int)g_form_sig_mode);
      FileWriteDouble(handle, g_form_be_dist_pct);
      FileWriteInteger(handle, g_form_m1_fallback ? 1 : 0);

      // V6 additions for form state
      FileWriteInteger(handle, g_form_continuation ? 1 : 0);

      // V7 additions for form state
      FileWriteDouble(handle, g_form_ext_dist_pct);

      // V8 additions for form state
      FileWriteInteger(handle, (int)g_form_sl_mode);
      FileWriteDouble(handle, g_form_sl_val);
      int f_stb_len = StringLen(g_form_sl_target_buy);
      FileWriteInteger(handle, f_stb_len);
      if(f_stb_len > 0) FileWriteString(handle, g_form_sl_target_buy, f_stb_len);
      int f_sts_len = StringLen(g_form_sl_target_sell);
      FileWriteInteger(handle, f_sts_len);
      if(f_sts_len > 0) FileWriteString(handle, g_form_sl_target_sell, f_sts_len);

      // V9 additions for form state
      FileWriteInteger(handle, (int)g_form_tp_mode);
      int f_tpb_len = StringLen(g_form_tp_target_buy);
      FileWriteInteger(handle, f_tpb_len);
      if(f_tpb_len > 0) FileWriteString(handle, g_form_tp_target_buy, f_tpb_len);
      int f_tps_len = StringLen(g_form_tp_target_sell);
      FileWriteInteger(handle, f_tps_len);
      if(f_tps_len > 0) FileWriteString(handle, g_form_tp_target_sell, f_tps_len);

      // V10 additions for form state
      FileWriteInteger(handle, (int)g_form_be_mode);
      FileWriteDouble(handle, g_form_be_profit_mult);

      // V11 additions for form state
      FileWriteInteger(handle, (int)g_form_sg_mode);
      FileWriteInteger(handle, g_form_sg_hour);
      FileWriteInteger(handle, g_form_sg_min);
      FileWriteInteger(handle, g_form_sg_sec);
      FileWriteInteger(handle, g_form_partial_on ? 1 : 0);
      FileWriteInteger(handle, (int)g_form_partial_mode);
      FileWriteDouble(handle, g_form_partial_val);

      FileWriteInteger(handle, g_form_det_pend);
      FileWriteInteger(handle, g_form_det_pend);  // ponytail: dup field for older v12 readers
      FileWriteInteger(handle, g_form_tab);
      FileWriteInteger(handle, g_form_grid_max_layers);
      FileWriteDouble(handle, g_form_grid_lot_mult);
      FileWriteDouble(handle, g_form_grid_step_atr);
      FileWriteDouble(handle, g_form_grid_step_exp);
      FileWriteDouble(handle, g_form_grid_basket_tp);
      FileWriteDouble(handle, g_form_grid_trail_start);
      FileWriteDouble(handle, g_form_grid_trail_step);
      FileWriteDouble(handle, g_form_grid_thrust_mult);
      FileWriteDouble(handle, g_form_grid_emerg_sl);
      FileWriteInteger(handle, g_form_grid_cut_rev);
      FileWriteInteger(handle, g_form_grid_block_rev);
      FileWriteInteger(handle, g_form_grid_counter ? 1 : 0);
      FileWriteInteger(handle, g_form_trail_be_on ? 1 : 0);
      FileWriteInteger(handle, g_form_trail_sltp_on ? 1 : 0);
      FileWriteInteger(handle, g_form_standalone_reject_ks ? 1 : 0);
      FileWriteInteger(handle, g_form_cont_mode);
      FileWriteInteger(handle, g_push_notify_open ? 1 : 0);
      FileWriteInteger(handle, g_push_notify_sl ? 1 : 0);
      FileWriteInteger(handle, g_push_notify_tp ? 1 : 0);
      FileWriteInteger(handle, g_form_sl_reverse ? 1 : 0);
      FileWriteInteger(handle, g_form_sig_bound ? 1 : 0);
      FileWriteInteger(handle, g_push_notify_partial ? 1 : 0);

      FileClose(handle);
   }
}

void LoadStateFromFile()
{
   string filename = "EAT_MultiRules_" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) + ".bin";
   if(!FileIsExist(filename))
   {
      ArrayResize(g_rules, 1);
      g_rules[0].symbol            = _Symbol;
      g_rules[0].direction         = InpTradeDirection;
      g_rules[0].risk_reward_ratio = InpRiskRewardRatio;
      g_rules[0].timeframe         = InpTimeframe;
      g_rules[0].lot_mode          = InpLotMode;
     g_rules[0].lot_value         = (InpLotMode == LOT_FIXED) ? InpFixedLot : (InpLotMode == LOT_RISK_MONEY ? InpRiskMoney : InpRiskPercent);
      g_rules[0].enable_trail      = InpEnableTrail;
      g_rules[0].trail_max_dist    = InpMaxDistATR;
      g_rules[0].atr_multiplier    = InpRelVolThreshold;
      g_rules[0].bull_price_filter = "ALL";
      g_rules[0].bear_price_filter = "ALL";
      g_rules[0].max_orders        = InpMaxOrders;
      g_rules[0].entry_multiplier  = InpEntryMultiplier;
      g_rules[0].multi_tp          = InpMultiTP;
      g_rules[0].delay_tf_pct      = InpDelayTFPct;
      g_rules[0].delay_is_tf_close = InpDelayIsTfClose;
      g_rules[0].orders_opened_count = 0;
      g_rules[0].active            = true;
      g_rules[0].sig_engulfing     = InpDefaultSigEng;
      g_rules[0].sig_hammer_ss     = InpDefaultSigHmrSS;
      g_rules[0].sig_stoch_ha      = InpDefaultSigStochHA;
      g_rules[0].sig_bound_repeat  = InpDefaultSigBoundRepeat;
      g_rules[0].sl_reverse_stop   = InpSlReverseStopOn;
      g_rules[0].signal_mode       = InpDefaultSigMode;
      BoundRepeatResetCounters(g_rules[0]);
      GridApplyDefaults(g_rules[0]);
      g_rules[0].trail_be_rem_dist_pct = InpTrailBERemDistPct;
      g_rules[0].trail_ext_rem_dist_pct = InpTrailExtRemDistPct;
      g_rules[0].allow_m1_fallback = true;
      g_rules[0].continuation_mode = InpContinuationMode;
      g_rules[0].sl_mode           = InpDefaultSLMode;
      g_rules[0].sl_value          = InpDefaultSLVal;
      g_rules[0].sl_target_buy     = "";
      g_rules[0].sl_target_sell    = "";
      g_rules[0].tp_mode           = InpDefaultTPMode;
      g_rules[0].tp_target_buy     = "";
      g_rules[0].tp_target_sell    = "";
      g_rules[0].be_mode           = InpTrailBEMode;
      g_rules[0].trail_be_profit_mult = InpTrailBEProfitMult;
      g_rules[0].start_guard_mode  = InpStartGuardMode;
      g_rules[0].start_guard_hour  = InpStartGuardHour;
      g_rules[0].start_guard_min   = InpStartGuardMin;
      g_rules[0].start_guard_sec   = InpStartGuardSec;
      g_rules[0].enable_partial    = InpEnablePartial;
      g_rules[0].partial_mode      = InpPartialMode;
      g_rules[0].partial_value     = InpPartialValue;
      ArmRuleStartGuard(g_rules[0]);
      g_rules[0].was_entry_blocked = false;
      g_rules[0].buy_loss_lock     = false;
      g_rules[0].buy_last_loss_sl  = 0.0;
      g_rules[0].sell_loss_lock    = false;
      g_rules[0].sell_last_loss_sl = 0.0;
      g_rules[0].seq_cycle_active  = false;
      g_rules[0].seq_cycle_dir     = POSITION_TYPE_BUY;
      g_rules[0].seq_cycle_sl      = 0.0;
      g_rules[0].seq_cycle_ticket_cnt = 0;
      g_rules[0].bull_bound_entered_time = 0;
      g_rules[0].bear_bound_entered_time = 0;
      g_rules[0].bull_bound_exit_time    = 0;
      g_rules[0].bear_bound_exit_time    = 0;
      for(int k = 0; k < 2; k++)
      {
         g_rules[0].last_bull_bar[k] = 0;
         g_rules[0].last_bear_bar[k] = 0;
         g_rules[0].bull_last_checked_bar[k] = 0;
         g_rules[0].bear_last_checked_bar[k] = 0;
      }
      InitDetectedFields(g_rules[0]);
      return;
   }
   
   int handle = FileOpen(filename, FILE_READ|FILE_BIN);
   if(handle != INVALID_HANDLE)
   {
      g_master_power_enabled = (FileReadInteger(handle) == 1);
      int state_ver = FileReadInteger(handle); // v4 = 4; v3 = 3; v2 = 2; v1 legacy
      int total_rules;
      if(state_ver >= 2)
         total_rules = FileReadInteger(handle);
      else
         total_rules = state_ver;
      if(total_rules < 0 || total_rules > 1000) { FileClose(handle); return; }
      ArrayResize(g_rules, total_rules);
      
      for(int i = 0; i < total_rules; i++)
      {
         int sym_len = FileReadInteger(handle);
         if(sym_len > 0) g_rules[i].symbol = FileReadString(handle, sym_len);
         else g_rules[i].symbol = "";
            
         g_rules[i].direction         = (ENUM_TRADE_DIRECTION)FileReadInteger(handle);
         g_rules[i].risk_reward_ratio = FileReadDouble(handle);
         g_rules[i].timeframe         = (ENUM_TIMEFRAMES)FileReadInteger(handle);
         g_rules[i].lot_mode          = (ENUM_LOT_MODE)FileReadInteger(handle);
         g_rules[i].lot_value         = FileReadDouble(handle);
         g_rules[i].enable_trail      = (FileReadInteger(handle) == 1);
         g_rules[i].trail_max_dist    = FileReadDouble(handle);
         g_rules[i].atr_multiplier    = FileReadDouble(handle);
         
         int bf_len = FileReadInteger(handle);
         if(bf_len > 0) g_rules[i].bull_price_filter = FileReadString(handle, bf_len);
         else g_rules[i].bull_price_filter = "ALL";
         
         int sf_len = FileReadInteger(handle);
         if(sf_len > 0) g_rules[i].bear_price_filter = FileReadString(handle, sf_len);
         else g_rules[i].bear_price_filter = "ALL";
         
         g_rules[i].max_orders        = FileReadInteger(handle);
         g_rules[i].entry_multiplier  = FileReadInteger(handle);
         if(g_rules[i].entry_multiplier <= 0) g_rules[i].entry_multiplier = 1;
         g_rules[i].multi_tp          = FileReadInteger(handle);
         if(g_rules[i].multi_tp <= 0) g_rules[i].multi_tp = 1;
         g_rules[i].delay_tf_pct      = FileReadInteger(handle);
         g_rules[i].delay_is_tf_close = (FileReadInteger(handle) == 1);
         g_rules[i].orders_opened_count = FileReadInteger(handle);
         g_rules[i].active            = (FileReadInteger(handle) == 1);
         
         if(state_ver >= 10)
         {
            g_rules[i].sig_engulfing = (FileReadInteger(handle) == 1);
            g_rules[i].sig_hammer_ss = (FileReadInteger(handle) == 1);
            g_rules[i].sig_stoch_ha  = (FileReadInteger(handle) == 1);
            g_rules[i].signal_mode   = (ENUM_SIGNAL_MODE)FileReadInteger(handle);
            g_rules[i].trail_be_rem_dist_pct = FileReadDouble(handle);
            g_rules[i].allow_m1_fallback = (FileReadInteger(handle) == 1);
            g_rules[i].continuation_mode = (FileReadInteger(handle) == 1);
            g_rules[i].trail_ext_rem_dist_pct = FileReadDouble(handle);
            g_rules[i].sl_mode       = (ENUM_SL_MODE)FileReadInteger(handle);
            g_rules[i].sl_value      = FileReadDouble(handle);
            int stb_len = FileReadInteger(handle);
            if(stb_len > 0) g_rules[i].sl_target_buy = FileReadString(handle, stb_len);
            else g_rules[i].sl_target_buy = "";
            int sts_len = FileReadInteger(handle);
            if(sts_len > 0) g_rules[i].sl_target_sell = FileReadString(handle, sts_len);
            else g_rules[i].sl_target_sell = "";
            g_rules[i].tp_mode       = (ENUM_TP_MODE)FileReadInteger(handle);
            int tpb_len = FileReadInteger(handle);
            if(tpb_len > 0) g_rules[i].tp_target_buy = FileReadString(handle, tpb_len);
            else g_rules[i].tp_target_buy = "";
            int tps_len = FileReadInteger(handle);
            if(tps_len > 0) g_rules[i].tp_target_sell = FileReadString(handle, tps_len);
            else g_rules[i].tp_target_sell = "";
            g_rules[i].be_mode       = (ENUM_TRAIL_BE_MODE)FileReadInteger(handle);
            g_rules[i].trail_be_profit_mult = FileReadDouble(handle);
            if(state_ver >= 11)
            {
               g_rules[i].start_guard_mode = (ENUM_START_GUARD_MODE)FileReadInteger(handle);
               g_rules[i].start_guard_hour = FileReadInteger(handle);
               g_rules[i].start_guard_min  = FileReadInteger(handle);
               g_rules[i].start_guard_sec  = FileReadInteger(handle);
               g_rules[i].enable_partial   = (FileReadInteger(handle) == 1);
               g_rules[i].partial_mode     = (ENUM_PARTIAL_MODE)FileReadInteger(handle);
               g_rules[i].partial_value    = FileReadDouble(handle);
               if(state_ver >= 12 && !FileIsEnding(handle))
               {
                 g_rules[i].detected_mode = (FileReadInteger(handle) == 1);
                 g_rules[i].detected_parent_idx = (int)FileReadInteger(handle);
                 g_rules[i].detected_source_id = (ulong)FileReadInteger(handle);
                 g_rules[i].detected_marker_ticket = (ulong)FileReadInteger(handle);
                  g_rules[i].detected_range_width = FileReadDouble(handle);
                  g_rules[i].detected_has_range = (FileReadInteger(handle) == 1);
                  g_rules[i].detected_range_high_side = (FileReadInteger(handle) == 1);
                  g_rules[i].detected_marker_type = (ENUM_ORDER_TYPE)FileReadInteger(handle);
                  g_rules[i].detected_anchor_price = FileReadDouble(handle);
                  if(state_ver >= 19 && !FileIsEnding(handle))
                     g_rules[i].detected_bound_anchor = FileReadDouble(handle);
                  else if(IsDetectedChildRule(i) && g_rules[i].detected_anchor_price > 0.0)
                     g_rules[i].detected_bound_anchor = g_rules[i].detected_anchor_price;
                  else
                     g_rules[i].detected_bound_anchor = 0.0;
                  g_rules[i].detected_marker_price = FileReadDouble(handle);
                  if(state_ver >= 13 && !FileIsEnding(handle))
                     g_rules[i].detected_race_winner = (FileReadInteger(handle) == 1);
                  else if(IsDetectedChildRule(i))
                     g_rules[i].detected_race_winner = (g_rules[i].detected_marker_ticket > 0);
                  else
                     g_rules[i].detected_race_winner = false;
               }
               else
                  InitDetectedFields(g_rules[i]);
            }
            else
            {
               g_rules[i].start_guard_mode = InpStartGuardMode;
               g_rules[i].start_guard_hour = InpStartGuardHour;
               g_rules[i].start_guard_min  = InpStartGuardMin;
               g_rules[i].start_guard_sec  = InpStartGuardSec;
               g_rules[i].enable_partial   = InpEnablePartial;
               g_rules[i].partial_mode     = InpPartialMode;
               g_rules[i].partial_value    = InpPartialValue;
               InitDetectedFields(g_rules[i]);
            }
               if(state_ver >= 14 && !FileIsEnding(handle))
               {
                  g_rules[i].sig_bound_repeat = (FileReadInteger(handle) == 1);
                  g_rules[i].br_buy_half = FileReadInteger(handle);
                  g_rules[i].br_sell_half = FileReadInteger(handle);
                  g_rules[i].br_buy_kali = FileReadDouble(handle);
                  g_rules[i].br_sell_kali = FileReadDouble(handle);
               }
              else
              {
                  g_rules[i].sig_bound_repeat = InpDefaultSigBoundRepeat;
                  BoundRepeatResetCounters(g_rules[i]);
              }
               if(state_ver >= 15 && !FileIsEnding(handle))
               {
                  g_rules[i].grid_max_layers = FileReadInteger(handle);
                  g_rules[i].grid_lot_mult = FileReadDouble(handle);
                  g_rules[i].grid_step_atr_mult = FileReadDouble(handle);
                  g_rules[i].grid_step_expand = FileReadDouble(handle);
                  g_rules[i].grid_basket_tp_money = FileReadDouble(handle);
                  g_rules[i].grid_trail_start_money = FileReadDouble(handle);
                  g_rules[i].grid_trail_step_money = FileReadDouble(handle);
                  g_rules[i].grid_thrust_hold_mult = FileReadDouble(handle);
                  g_rules[i].grid_emergency_sl_money = FileReadDouble(handle);
                  g_rules[i].grid_cut_reversal_score = FileReadInteger(handle);
                  g_rules[i].grid_block_layer_score = FileReadInteger(handle);
                  g_rules[i].grid_allow_counter = (FileReadInteger(handle) == 1);
               }
               if(state_ver >= 16 && !FileIsEnding(handle))
               {
                  g_rules[i].enable_trail_be = (FileReadInteger(handle) == 1);
                  g_rules[i].enable_trail_sltp = (FileReadInteger(handle) == 1);
                  g_rules[i].continuation_no_be = (FileReadInteger(handle) == 1);
                  g_rules[i].enable_standalone_reject_ks = (FileReadInteger(handle) == 1);
                g_rules[i].detected_trade_tp_target = FileReadDouble(handle);
               }
               else if(state_ver >= 15)
               {
                  g_rules[i].enable_trail_be = g_rules[i].enable_trail;
                  g_rules[i].enable_trail_sltp = g_rules[i].enable_trail;
                  g_rules[i].continuation_no_be = false;
                  g_rules[i].enable_standalone_reject_ks = false;
                  g_rules[i].detected_trade_tp_target = 0.0;
               }
               else if(state_ver >= 14)
                  GridApplyDefaults(g_rules[i]);
               if(state_ver >= 17 && !FileIsEnding(handle))
                  g_rules[i].sl_reverse_stop = (FileReadInteger(handle) == 1);
               else
                  g_rules[i].sl_reverse_stop = InpSlReverseStopOn;
         }
         else if(state_ver >= 9)
         {
            g_rules[i].sig_engulfing = (FileReadInteger(handle) == 1);
            g_rules[i].sig_hammer_ss = (FileReadInteger(handle) == 1);
            g_rules[i].sig_stoch_ha  = (FileReadInteger(handle) == 1);
            g_rules[i].signal_mode   = (ENUM_SIGNAL_MODE)FileReadInteger(handle);
            g_rules[i].trail_be_rem_dist_pct = FileReadDouble(handle);
            g_rules[i].allow_m1_fallback = (FileReadInteger(handle) == 1);
            g_rules[i].continuation_mode = (FileReadInteger(handle) == 1);
            g_rules[i].trail_ext_rem_dist_pct = FileReadDouble(handle);
            g_rules[i].sl_mode       = (ENUM_SL_MODE)FileReadInteger(handle);
            g_rules[i].sl_value      = FileReadDouble(handle);
            int stb_len = FileReadInteger(handle);
            if(stb_len > 0) g_rules[i].sl_target_buy = FileReadString(handle, stb_len);
            else g_rules[i].sl_target_buy = "";
            int sts_len = FileReadInteger(handle);
            if(sts_len > 0) g_rules[i].sl_target_sell = FileReadString(handle, sts_len);
            else g_rules[i].sl_target_sell = "";
            g_rules[i].tp_mode       = (ENUM_TP_MODE)FileReadInteger(handle);
            int tpb_len = FileReadInteger(handle);
            if(tpb_len > 0) g_rules[i].tp_target_buy = FileReadString(handle, tpb_len);
            else g_rules[i].tp_target_buy = "";
            int tps_len = FileReadInteger(handle);
            if(tps_len > 0) g_rules[i].tp_target_sell = FileReadString(handle, tps_len);
            else g_rules[i].tp_target_sell = "";
            g_rules[i].be_mode       = InpTrailBEMode;
            g_rules[i].trail_be_profit_mult = InpTrailBEProfitMult;
         }
         else if(state_ver >= 8)
         {
            g_rules[i].sig_engulfing = (FileReadInteger(handle) == 1);
            g_rules[i].sig_hammer_ss = (FileReadInteger(handle) == 1);
            g_rules[i].sig_stoch_ha  = (FileReadInteger(handle) == 1);
            g_rules[i].signal_mode   = (ENUM_SIGNAL_MODE)FileReadInteger(handle);
            g_rules[i].trail_be_rem_dist_pct = FileReadDouble(handle);
            g_rules[i].allow_m1_fallback = (FileReadInteger(handle) == 1);
            g_rules[i].continuation_mode = (FileReadInteger(handle) == 1);
            g_rules[i].trail_ext_rem_dist_pct = FileReadDouble(handle);
            g_rules[i].sl_mode       = (ENUM_SL_MODE)FileReadInteger(handle);
            g_rules[i].sl_value      = FileReadDouble(handle);
            int stb_len = FileReadInteger(handle);
            if(stb_len > 0) g_rules[i].sl_target_buy = FileReadString(handle, stb_len);
            else g_rules[i].sl_target_buy = "";
            int sts_len = FileReadInteger(handle);
            if(sts_len > 0) g_rules[i].sl_target_sell = FileReadString(handle, sts_len);
            else g_rules[i].sl_target_sell = "";
            g_rules[i].tp_mode       = InpDefaultTPMode;
            g_rules[i].tp_target_buy = "";
            g_rules[i].tp_target_sell= "";
            g_rules[i].be_mode       = InpTrailBEMode;
            g_rules[i].trail_be_profit_mult = InpTrailBEProfitMult;
         }
         else if(state_ver >= 7)
         {
            g_rules[i].sig_engulfing = (FileReadInteger(handle) == 1);
            g_rules[i].sig_hammer_ss = (FileReadInteger(handle) == 1);
            g_rules[i].sig_stoch_ha  = (FileReadInteger(handle) == 1);
            g_rules[i].signal_mode   = (ENUM_SIGNAL_MODE)FileReadInteger(handle);
            g_rules[i].trail_be_rem_dist_pct = FileReadDouble(handle);
            g_rules[i].allow_m1_fallback = (FileReadInteger(handle) == 1);
            g_rules[i].continuation_mode = (FileReadInteger(handle) == 1);
            g_rules[i].trail_ext_rem_dist_pct = FileReadDouble(handle);
            g_rules[i].sl_mode       = InpDefaultSLMode;
            g_rules[i].sl_value      = InpDefaultSLVal;
            g_rules[i].sl_target_buy = "";
            g_rules[i].sl_target_sell= "";
            g_rules[i].be_mode       = InpTrailBEMode;
            g_rules[i].trail_be_profit_mult = InpTrailBEProfitMult;
         }
         else if(state_ver >= 6)
         {
            g_rules[i].sig_engulfing = (FileReadInteger(handle) == 1);
            g_rules[i].sig_hammer_ss = (FileReadInteger(handle) == 1);
            g_rules[i].sig_stoch_ha  = (FileReadInteger(handle) == 1);
            g_rules[i].signal_mode   = (ENUM_SIGNAL_MODE)FileReadInteger(handle);
            g_rules[i].trail_be_rem_dist_pct = FileReadDouble(handle);
            g_rules[i].allow_m1_fallback = (FileReadInteger(handle) == 1);
            g_rules[i].continuation_mode = (FileReadInteger(handle) == 1);
            g_rules[i].trail_ext_rem_dist_pct = InpTrailExtRemDistPct;
            g_rules[i].be_mode       = InpTrailBEMode;
            g_rules[i].trail_be_profit_mult = InpTrailBEProfitMult;
         }
         else if(state_ver >= 5)
         {
            g_rules[i].sig_engulfing = (FileReadInteger(handle) == 1);
            g_rules[i].sig_hammer_ss = (FileReadInteger(handle) == 1);
            g_rules[i].sig_stoch_ha  = (FileReadInteger(handle) == 1);
            g_rules[i].signal_mode   = (ENUM_SIGNAL_MODE)FileReadInteger(handle);
            g_rules[i].trail_be_rem_dist_pct = FileReadDouble(handle);
            g_rules[i].allow_m1_fallback = (FileReadInteger(handle) == 1);
            g_rules[i].continuation_mode = false;
         }
         else if(state_ver >= 4)
         {
            g_rules[i].sig_engulfing = (FileReadInteger(handle) == 1);
            g_rules[i].sig_hammer_ss = (FileReadInteger(handle) == 1);
            g_rules[i].sig_stoch_ha  = (FileReadInteger(handle) == 1);
            g_rules[i].signal_mode   = (ENUM_SIGNAL_MODE)FileReadInteger(handle);
            g_rules[i].trail_be_rem_dist_pct = InpTrailBERemDistPct;
            g_rules[i].allow_m1_fallback = true;
            g_rules[i].continuation_mode = false;
         }
         else
         {
            g_rules[i].sig_engulfing = true;
            g_rules[i].sig_hammer_ss = true;
            g_rules[i].sig_stoch_ha  = true;
            g_rules[i].signal_mode   = SIGNAL_MODE_ANY;
            g_rules[i].trail_be_rem_dist_pct = InpTrailBERemDistPct;
            g_rules[i].allow_m1_fallback = true;
            g_rules[i].continuation_mode = false;
         }
         
         if(state_ver < 10)
         {
            g_rules[i].start_guard_mode = InpStartGuardMode;
            g_rules[i].start_guard_hour = InpStartGuardHour;
            g_rules[i].start_guard_min  = InpStartGuardMin;
            g_rules[i].start_guard_sec  = InpStartGuardSec;
            g_rules[i].enable_partial   = InpEnablePartial;
            g_rules[i].partial_mode     = InpPartialMode;
            g_rules[i].partial_value    = InpPartialValue;
         }
         g_rules[i].rule_armed_gmt       = 0; // Existing rules loaded from disk stay ready on re-attach
         g_rules[i].was_entry_blocked    = false;
         g_rules[i].buy_loss_lock        = false;
         g_rules[i].buy_last_loss_sl     = 0.0;
         g_rules[i].sell_loss_lock       = false;
         g_rules[i].sell_last_loss_sl    = 0.0;
         g_rules[i].seq_cycle_active     = false;
         g_rules[i].seq_cycle_dir        = POSITION_TYPE_BUY;
         g_rules[i].seq_cycle_sl         = 0.0;
         g_rules[i].seq_cycle_ticket_cnt = 0;
         g_rules[i].bull_bound_entered_time = 0;
         g_rules[i].bear_bound_entered_time = 0;
         g_rules[i].bull_bound_exit_time    = 0;
         g_rules[i].bear_bound_exit_time    = 0;
         for(int k = 0; k < 2; k++)
         {
            g_rules[i].last_bull_bar[k] = 0;
            g_rules[i].last_bear_bar[k] = 0;
            g_rules[i].bull_last_checked_bar[k] = 0;
            g_rules[i].bear_last_checked_bar[k] = 0;
         }
      }
      
      // 3. Persistent Add/Edit form state
      if(state_ver >= 3 && FileIsEnding(handle) == false)
      {
         int form_sym_len = FileReadInteger(handle);
         string form_sym = "";
         if(form_sym_len > 0) form_sym = FileReadString(handle, form_sym_len);
         if(form_sym != "") g_form_sym = form_sym;

         int form_tf_val = FileReadInteger(handle);
         if(form_tf_val > 0) g_form_tf = (ENUM_TIMEFRAMES)form_tf_val;

         double form_rr_val = FileReadDouble(handle);
         if(form_rr_val > 0) g_form_rr = form_rr_val;

         int form_bf_len = FileReadInteger(handle);
         string form_bull = "ALL";
         if(form_bf_len > 0) form_bull = FileReadString(handle, form_bf_len);
         g_form_bmax = (form_bull != "") ? form_bull : "ALL";

         int form_sf_len = FileReadInteger(handle);
         string form_bear = "ALL";
         if(form_sf_len > 0) form_bear = FileReadString(handle, form_sf_len);
         g_form_smin = (form_bear != "") ? form_bear : "ALL";

         // File state lama bisa menyimpan token DET:* pada arah non-Detected.
         if(g_form_direction != TRADE_DIR_DETECTED)
         {
            string fb_u = g_form_bmax;
            string fs_u = g_form_smin;
            StringToUpper(fb_u);
            StringToUpper(fs_u);
            if(StringFind(fb_u, "DET:") == 0) g_form_bmax = "ALL";
            if(StringFind(fs_u, "DET:") == 0) g_form_smin = "ALL";
         }

         g_form_delay_pct   = FileReadInteger(handle);
         g_form_delay_close = (FileReadInteger(handle) == 1);

         g_form_max_orders  = FileReadInteger(handle);
         g_form_entry_mult  = FileReadInteger(handle);
         g_form_multi_tp   = FileReadInteger(handle);

         g_form_direction   = (ENUM_TRADE_DIRECTION)FileReadInteger(handle);
         g_form_lot_mode    = (ENUM_LOT_MODE)FileReadInteger(handle);
         g_form_lot_val     = FileReadDouble(handle);
         FormSanitizeLotValForMode();
         g_form_trail_on    = (FileReadInteger(handle) == 1);
         g_form_trail_dist  = FileReadDouble(handle);
         g_form_atr_mult    = FileReadDouble(handle);
         
         if(state_ver >= 9 && FileIsEnding(handle) == false)
         {
            g_form_sig_eng   = (FileReadInteger(handle) == 1);
            g_form_sig_hmr   = (FileReadInteger(handle) == 1);
            g_form_sig_stoch = (FileReadInteger(handle) == 1);
            g_form_sig_mode  = (ENUM_SIGNAL_MODE)FileReadInteger(handle);
            g_form_be_dist_pct = FileReadDouble(handle);
            g_form_m1_fallback = (FileReadInteger(handle) == 1);
            g_form_continuation= (FileReadInteger(handle) == 1);
            g_form_ext_dist_pct= FileReadDouble(handle);
            if(FileIsEnding(handle) == false)
            {
               g_form_sl_mode = (ENUM_SL_MODE)FileReadInteger(handle);
               g_form_sl_val  = FileReadDouble(handle);
               int f_stb_len  = FileReadInteger(handle);
               if(f_stb_len > 0) g_form_sl_target_buy = FileReadString(handle, f_stb_len);
               else g_form_sl_target_buy = "";
               int f_sts_len  = FileReadInteger(handle);
               if(f_sts_len > 0) g_form_sl_target_sell = FileReadString(handle, f_sts_len);
               else g_form_sl_target_sell = "";
               
               if(FileIsEnding(handle) == false)
               {
                  g_form_tp_mode = (ENUM_TP_MODE)FileReadInteger(handle);
                  int f_tpb_len  = FileReadInteger(handle);
                  if(f_tpb_len > 0) g_form_tp_target_buy = FileReadString(handle, f_tpb_len);
                  else g_form_tp_target_buy = "";
                  int f_tps_len  = FileReadInteger(handle);
                  if(f_tps_len > 0) g_form_tp_target_sell = FileReadString(handle, f_tps_len);
                  else g_form_tp_target_sell = "";
                  
                  if(state_ver >= 10 && FileIsEnding(handle) == false)
                  {
                     g_form_be_mode        = (ENUM_TRAIL_BE_MODE)FileReadInteger(handle);
                     g_form_be_profit_mult = FileReadDouble(handle);
                     if(state_ver >= 11 && FileIsEnding(handle) == false)
                     {
                        g_form_sg_mode      = (ENUM_START_GUARD_MODE)FileReadInteger(handle);
                        g_form_sg_hour      = FileReadInteger(handle);
                        g_form_sg_min       = FileReadInteger(handle);
                        g_form_sg_sec       = FileReadInteger(handle);
                       g_form_partial_on   = (FileReadInteger(handle) == 1);
                       g_form_partial_mode = (ENUM_PARTIAL_MODE)FileReadInteger(handle);
                       g_form_partial_val  = FileReadDouble(handle);
                        if(state_ver >= 12 && FileIsEnding(handle) == false)
                        {
                           g_form_det_pend = FileReadInteger(handle);
                           if(!FileIsEnding(handle))
                              FileReadInteger(handle); // legacy 2nd field (v12 early builds)
                           if(g_form_det_pend < DET_PEND_BOTH || g_form_det_pend > DET_PEND_STOP) g_form_det_pend = DET_PEND_BOTH;
                           if(state_ver >= 15 && !FileIsEnding(handle))
                           {
                              g_form_tab = FileReadInteger(handle);
                              if(g_form_tab < 0 || g_form_tab > 2) g_form_tab = 0;
                              g_form_grid_max_layers = FileReadInteger(handle);
                              g_form_grid_lot_mult = FileReadDouble(handle);
                              g_form_grid_step_atr = FileReadDouble(handle);
                              g_form_grid_step_exp = FileReadDouble(handle);
                              g_form_grid_basket_tp = FileReadDouble(handle);
                              g_form_grid_trail_start = FileReadDouble(handle);
                              g_form_grid_trail_step = FileReadDouble(handle);
                              g_form_grid_thrust_mult = FileReadDouble(handle);
                              g_form_grid_emerg_sl = FileReadDouble(handle);
                              g_form_grid_cut_rev = FileReadInteger(handle);
                              g_form_grid_block_rev = FileReadInteger(handle);
                              g_form_grid_counter = (FileReadInteger(handle) == 1);
                           }
                           if(state_ver >= 16 && !FileIsEnding(handle))
                           {
                              g_form_trail_be_on = (FileReadInteger(handle) == 1);
                              g_form_trail_sltp_on = (FileReadInteger(handle) == 1);
                             g_form_standalone_reject_ks = (FileReadInteger(handle) == 1);
                             g_form_cont_mode = FileReadInteger(handle);
                              if(g_form_cont_mode < 0 || g_form_cont_mode > 2) g_form_cont_mode = 0;
                              FormSyncContFromMode();
                              FormClampContModeForDirection();
                              g_push_notify_open = (FileReadInteger(handle) == 1);
                              g_push_notify_sl = (FileReadInteger(handle) == 1);
                              g_push_notify_tp = (FileReadInteger(handle) == 1);
                              if(state_ver < 17)
                                 g_push_notify_partial = (FileReadInteger(handle) == 1);
                              FormSyncLegacyTrailOn();
                           }
                           if(state_ver >= 17 && !FileIsEnding(handle))
                              g_form_sl_reverse = (FileReadInteger(handle) == 1);
                           else
                              g_form_sl_reverse = InpSlReverseStopOn;
                           if(state_ver >= 18 && !FileIsEnding(handle))
                              g_form_sig_bound = (FileReadInteger(handle) == 1);
                           else if(state_ver >= 9)
                              g_form_sig_bound = InpDefaultSigBoundRepeat;
                           if(state_ver >= 17 && !FileIsEnding(handle))
                              g_push_notify_partial = (FileReadInteger(handle) == 1);
                        }
                     }
                     else
                     {
                        g_form_sg_mode      = InpStartGuardMode;
                        g_form_sg_hour      = InpStartGuardHour;
                        g_form_sg_min       = InpStartGuardMin;
                        g_form_sg_sec       = InpStartGuardSec;
                        g_form_partial_on   = InpEnablePartial;
                        g_form_partial_mode = InpPartialMode;
                        g_form_partial_val  = InpPartialValue;
                     }
                  }
                  else
                  {
                     g_form_be_mode        = InpTrailBEMode;
                     g_form_be_profit_mult = InpTrailBEProfitMult;
                  }
               }
            }
         }
         else if(state_ver >= 8 && FileIsEnding(handle) == false)
         {
            g_form_sig_eng   = (FileReadInteger(handle) == 1);
            g_form_sig_hmr   = (FileReadInteger(handle) == 1);
            g_form_sig_stoch = (FileReadInteger(handle) == 1);
            g_form_sig_mode  = (ENUM_SIGNAL_MODE)FileReadInteger(handle);
            g_form_be_dist_pct = FileReadDouble(handle);
            g_form_m1_fallback = (FileReadInteger(handle) == 1);
            g_form_continuation= (FileReadInteger(handle) == 1);
            g_form_ext_dist_pct= FileReadDouble(handle);
            if(FileIsEnding(handle) == false)
            {
               g_form_sl_mode = (ENUM_SL_MODE)FileReadInteger(handle);
               g_form_sl_val  = FileReadDouble(handle);
               int f_stb_len  = FileReadInteger(handle);
               if(f_stb_len > 0) g_form_sl_target_buy = FileReadString(handle, f_stb_len);
               else g_form_sl_target_buy = "";
               int f_sts_len  = FileReadInteger(handle);
               if(f_sts_len > 0) g_form_sl_target_sell = FileReadString(handle, f_sts_len);
               else g_form_sl_target_sell = "";
            }
         }
         else if(state_ver >= 7 && FileIsEnding(handle) == false)
         {
            g_form_sig_eng   = (FileReadInteger(handle) == 1);
            g_form_sig_hmr   = (FileReadInteger(handle) == 1);
            g_form_sig_stoch = (FileReadInteger(handle) == 1);
            g_form_sig_mode  = (ENUM_SIGNAL_MODE)FileReadInteger(handle);
            g_form_be_dist_pct = FileReadDouble(handle);
            g_form_m1_fallback = (FileReadInteger(handle) == 1);
            g_form_continuation= (FileReadInteger(handle) == 1);
            g_form_ext_dist_pct= FileReadDouble(handle);
         }
         else if(state_ver >= 6 && FileIsEnding(handle) == false)
         {
            g_form_sig_eng   = (FileReadInteger(handle) == 1);
            g_form_sig_hmr   = (FileReadInteger(handle) == 1);
            g_form_sig_stoch = (FileReadInteger(handle) == 1);
            g_form_sig_mode  = (ENUM_SIGNAL_MODE)FileReadInteger(handle);
            g_form_be_dist_pct = FileReadDouble(handle);
            g_form_m1_fallback = (FileReadInteger(handle) == 1);
            g_form_continuation= (FileReadInteger(handle) == 1);
            g_form_ext_dist_pct= InpTrailExtRemDistPct * 100.0;
         }
         else if(state_ver >= 5 && FileIsEnding(handle) == false)
         {
            g_form_sig_eng   = (FileReadInteger(handle) == 1);
            g_form_sig_hmr   = (FileReadInteger(handle) == 1);
            g_form_sig_stoch = (FileReadInteger(handle) == 1);
            g_form_sig_mode  = (ENUM_SIGNAL_MODE)FileReadInteger(handle);
            g_form_be_dist_pct = FileReadDouble(handle);
            g_form_m1_fallback = (FileReadInteger(handle) == 1);
            g_form_continuation= false;
         }
         else if(state_ver >= 4 && FileIsEnding(handle) == false)
         {
            g_form_sig_eng   = (FileReadInteger(handle) == 1);
            g_form_sig_hmr   = (FileReadInteger(handle) == 1);
            g_form_sig_stoch = (FileReadInteger(handle) == 1);
            g_form_sig_mode  = (ENUM_SIGNAL_MODE)FileReadInteger(handle);
         }
     }
      FormSanitizeLotValForMode();
      SanitizeAllRulesLotValues();
      FileClose(handle);
   }
}

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   m_trade.SetExpertMagicNumber(InpMagicNumber);
   m_trade.SetDeviationInPoints(InpSlippage);
   
   LoadStateFromFile();
   FormSanitizeLotValForMode();
   SanitizeAllRulesLotValues();
   MigRulesV16TrailCont();
   PrewarmAllRuleStochHandles();
   
   ChartSetInteger(0, CHART_SHOW_GRID, false);
   ChartSetInteger(0, CHART_EVENT_OBJECT_CREATE, true);
   ChartSetInteger(0, CHART_EVENT_OBJECT_DELETE, true);
   
   CreateDashboardUI();
   
   AdoptOpenEAPositions();
   EventSetTimer(2);
   MigrateDetectedDirectionRules();
   EnsureGridArrays();
   DetectedSyncAllChildrenOnReattach();
   DetectedRefreshAllMarkersOnReattach();
   DetectedSyncAllMarkerWatchesOnReattach();
   SlReversePurgeAllOrphans();
   ProcessDetectedModeEngine();
   EnsureGridArrays();
   
   PrintFormat("MultiRuleAutoTrader Initialized | Multi-Rules Active: %d rules loaded", ArraySize(g_rules));
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   CaptureFormInputs();
   SaveStateToFile();
   ReleaseStochCache();
   DestroyDashboardUI();
   Print("MultiRuleAutoTrader Deinitialized.");
}

//+------------------------------------------------------------------+
//| CAPTURE FORM INPUTS TO PERSIST VALUES ACROSS DASHBOARD REBUILDS  |
//+------------------------------------------------------------------+
void CaptureFormInputs()
{
   string cur_sym = ObjectGetString(0, g_prefix + "INP_SYM", OBJPROP_TEXT);
   if(cur_sym != "") g_form_sym = cur_sym;
   
   double cur_rr = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_RR", OBJPROP_TEXT));
   if(cur_rr > 0) g_form_rr = cur_rr;
   
   int cur_tf = (int)StringToInteger(ObjectGetString(0, g_prefix + "INP_TF", OBJPROP_TEXT));
   if(cur_tf == 1)      g_form_tf = PERIOD_M1;
   else if(cur_tf == 5) g_form_tf = PERIOD_M5;
   else if(cur_tf == 15) g_form_tf = PERIOD_M15;
   else if(cur_tf == 30) g_form_tf = PERIOD_M30;
   else if(cur_tf == 60) g_form_tf = PERIOD_H1;
   else if(cur_tf == 240) g_form_tf = PERIOD_H4;
   else if(cur_tf == 1440) g_form_tf = PERIOD_D1;
   
   double cur_lot = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_LOT", OBJPROP_TEXT));
   if(cur_lot > 0) g_form_lot_val = cur_lot;
   FormSanitizeLotValForMode();
   
   double cur_tdist = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_TRAIL_DIST", OBJPROP_TEXT));
   if(cur_tdist > 0) g_form_trail_dist = cur_tdist;
   
   double cur_amult = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_ATR_MULT", OBJPROP_TEXT));
   if(cur_amult > 0) g_form_atr_mult = cur_amult;
   
   if(ObjectFind(0, g_prefix + "INP_TRAIL_BE_DIST") >= 0)
   {
      double cur_be_val = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_TRAIL_BE_DIST", OBJPROP_TEXT));
      if(g_form_be_mode == TRAIL_BE_PROFIT)
      {
         if(cur_be_val > 0) g_form_be_profit_mult = cur_be_val;
      }
      else
      {
         if(cur_be_val > 0 && cur_be_val <= 100) g_form_be_dist_pct = cur_be_val;
      }
   }
   if(ObjectFind(0, g_prefix + "INP_TRAIL_EXT_DIST") >= 0)
   {
      double cur_ext_dist = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_TRAIL_EXT_DIST", OBJPROP_TEXT));
      if(cur_ext_dist > 0 && cur_ext_dist <= 100) g_form_ext_dist_pct = cur_ext_dist;
   }
   
   if(ObjectFind(0, g_prefix + "INP_SL_VAL") >= 0)
   {
      double sl_v = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_SL_VAL", OBJPROP_TEXT));
      if(sl_v > 0) g_form_sl_val = sl_v;
   }
   if(ObjectFind(0, g_prefix + "INP_SL_TGT_B") >= 0)
   {
      g_form_sl_target_buy = ObjectGetString(0, g_prefix + "INP_SL_TGT_B", OBJPROP_TEXT);
   }
   if(ObjectFind(0, g_prefix + "INP_SL_TGT_S") >= 0)
   {
      g_form_sl_target_sell = ObjectGetString(0, g_prefix + "INP_SL_TGT_S", OBJPROP_TEXT);
   }
   if(ObjectFind(0, g_prefix + "INP_TP_TGT_B") >= 0)
   {
      g_form_tp_target_buy = ObjectGetString(0, g_prefix + "INP_TP_TGT_B", OBJPROP_TEXT);
   }
   if(ObjectFind(0, g_prefix + "INP_TP_TGT_S") >= 0)
   {
      g_form_tp_target_sell = ObjectGetString(0, g_prefix + "INP_TP_TGT_S", OBJPROP_TEXT);
   }
   
   string mord_str = ObjectGetString(0, g_prefix + "INP_MAX_ORD", OBJPROP_TEXT);
   if(mord_str != "")
   {
      int cur_mord = (int)StringToInteger(mord_str);
      if(cur_mord >= 0) g_form_max_orders = cur_mord;
   }
   
   int cur_entri_mult = (int)StringToInteger(ObjectGetString(0, g_prefix + "INP_ENTRI_MULT", OBJPROP_TEXT));
   if(cur_entri_mult > 0) g_form_entry_mult = cur_entri_mult;
   
   int cur_multi_tp = (int)StringToInteger(ObjectGetString(0, g_prefix + "INP_MULTI_TP", OBJPROP_TEXT));
   if(cur_multi_tp > 0) g_form_multi_tp = cur_multi_tp;
   
   if(!g_form_delay_close)
   {
      string delay_str = ObjectGetString(0, g_prefix + "INP_DELAY_SEC", OBJPROP_TEXT);
      if(delay_str != "")
      {
         int cur_pct = (int)StringToInteger(delay_str);
         if(cur_pct >= 0 && cur_pct <= 99) g_form_delay_pct = cur_pct;
      }
   }
   
   // Capture & dynamically normalize Start Guard (Timer MM:SS or WIB HH:MM:SS)
   if(g_form_sg_mode == START_GUARD_TIMER)
   {
      if(ObjectFind(0, g_prefix + "INP_SG_MIN") >= 0)
         g_form_sg_min = (int)StringToInteger(ObjectGetString(0, g_prefix + "INP_SG_MIN", OBJPROP_TEXT));
      if(ObjectFind(0, g_prefix + "INP_SG_SEC") >= 0)
         g_form_sg_sec = (int)StringToInteger(ObjectGetString(0, g_prefix + "INP_SG_SEC", OBJPROP_TEXT));
      NormalizeTimerMinSec(g_form_sg_min, g_form_sg_sec);
      if(ObjectFind(0, g_prefix + "INP_SG_MIN") >= 0)
         ObjectSetString(0, g_prefix + "INP_SG_MIN", OBJPROP_TEXT, StringFormat("%02d", g_form_sg_min));
      if(ObjectFind(0, g_prefix + "INP_SG_SEC") >= 0)
         ObjectSetString(0, g_prefix + "INP_SG_SEC", OBJPROP_TEXT, StringFormat("%02d", g_form_sg_sec));
   }
   else
   {
      if(ObjectFind(0, g_prefix + "INP_SG_HOUR") >= 0)
         g_form_sg_hour = (int)StringToInteger(ObjectGetString(0, g_prefix + "INP_SG_HOUR", OBJPROP_TEXT));
      if(ObjectFind(0, g_prefix + "INP_SG_MIN") >= 0)
         g_form_sg_min = (int)StringToInteger(ObjectGetString(0, g_prefix + "INP_SG_MIN", OBJPROP_TEXT));
      if(ObjectFind(0, g_prefix + "INP_SG_SEC") >= 0)
         g_form_sg_sec = (int)StringToInteger(ObjectGetString(0, g_prefix + "INP_SG_SEC", OBJPROP_TEXT));
      NormalizeWibClockHMS(g_form_sg_hour, g_form_sg_min, g_form_sg_sec);
      if(ObjectFind(0, g_prefix + "INP_SG_HOUR") >= 0)
         ObjectSetString(0, g_prefix + "INP_SG_HOUR", OBJPROP_TEXT, StringFormat("%02d", g_form_sg_hour));
      if(ObjectFind(0, g_prefix + "INP_SG_MIN") >= 0)
         ObjectSetString(0, g_prefix + "INP_SG_MIN", OBJPROP_TEXT, StringFormat("%02d", g_form_sg_min));
      if(ObjectFind(0, g_prefix + "INP_SG_SEC") >= 0)
         ObjectSetString(0, g_prefix + "INP_SG_SEC", OBJPROP_TEXT, StringFormat("%02d", g_form_sg_sec));
   }
   
   // Capture Partial Close value
   if(ObjectFind(0, g_prefix + "INP_PARTIAL_VAL") >= 0)
   {
      double p_val = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_PARTIAL_VAL", OBJPROP_TEXT));
      if(p_val > 0.0) g_form_partial_val = p_val;
   }
   
   if(ObjectFind(0, g_prefix + "INP_BULL_MAX") >= 0)
   {
      string b_val = ObjectGetString(0, g_prefix + "INP_BULL_MAX", OBJPROP_TEXT);
      if(b_val != "") g_form_bmax = b_val;
   }
   if(ObjectFind(0, g_prefix + "INP_BEAR_MIN") >= 0)
   {
      string s_val = ObjectGetString(0, g_prefix + "INP_BEAR_MIN", OBJPROP_TEXT);
      if(s_val != "") g_form_smin = s_val;
   }


   if(ObjectFind(0, g_prefix + "INP_GRID_MAX_LAYERS") >= 0)
   {
      int glm = (int)StringToInteger(ObjectGetString(0, g_prefix + "INP_GRID_MAX_LAYERS", OBJPROP_TEXT));
      if(glm > 0) g_form_grid_max_layers = glm;
      double v;
      v = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_GRID_LOT_MULT", OBJPROP_TEXT)); if(v > 0) g_form_grid_lot_mult = v;
      v = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_GRID_STEP_ATR", OBJPROP_TEXT)); if(v > 0) g_form_grid_step_atr = v;
      v = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_GRID_STEP_EXP", OBJPROP_TEXT)); if(v > 0) g_form_grid_step_exp = v;
      v = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_GRID_BASKET_TP", OBJPROP_TEXT)); if(v > 0) g_form_grid_basket_tp = v;
      v = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_GRID_TRAIL_START", OBJPROP_TEXT)); if(v >= 0) g_form_grid_trail_start = v;
      v = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_GRID_TRAIL_STEP", OBJPROP_TEXT)); if(v > 0) g_form_grid_trail_step = v;
      v = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_GRID_EMERG_SL", OBJPROP_TEXT)); if(v >= 0) g_form_grid_emerg_sl = v;
      int cr = (int)StringToInteger(ObjectGetString(0, g_prefix + "INP_GRID_CUT_REV", OBJPROP_TEXT)); if(cr > 0) g_form_grid_cut_rev = cr;
      int br = (int)StringToInteger(ObjectGetString(0, g_prefix + "INP_GRID_BLOCK_REV", OBJPROP_TEXT)); if(br > 0) g_form_grid_block_rev = br;
   }
}

//+------------------------------------------------------------------+
//| ChartEvent function                                              |
//+------------------------------------------------------------------+
void OnChartEvent(const int id,
                  const long &lparam,
                  const double &dparam,
                  const string &sparam)
{
   if(id == CHARTEVENT_OBJECT_ENDEDIT)
   {
      CaptureFormInputs();
      if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
      UpdatePreviewTerminalBox();
      ChartRedraw();
      return;
   }
   
   if(id == CHARTEVENT_OBJECT_CLICK)
   {
      if(sparam == g_prefix + "BTN_TOGGLE_MASTER")
      {
         g_master_power_enabled = !g_master_power_enabled;
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_PUSH_OPEN")
      { g_push_notify_open = !g_push_notify_open; SaveStateToFile(); CreateDashboardUI(); return; }
      else if(sparam == g_prefix + "BTN_PUSH_SL")
      { g_push_notify_sl = !g_push_notify_sl; SaveStateToFile(); CreateDashboardUI(); return; }
      else if(sparam == g_prefix + "BTN_PUSH_TP")
      { g_push_notify_tp = !g_push_notify_tp; SaveStateToFile(); CreateDashboardUI(); return; }
      else if(sparam == g_prefix + "BTN_PUSH_PART")
      { g_push_notify_partial = !g_push_notify_partial; SaveStateToFile(); CreateDashboardUI(); return; }
      else if(sparam == g_prefix + "BTN_TOGGLE_TP_MODE")
      {
         CaptureFormInputs();
         if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
         if(g_form_tp_mode == TP_MODE_RR)
            g_form_tp_mode = TP_MODE_TARGET;
         else
            g_form_tp_mode = TP_MODE_RR;
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_TOGGLE_SL_MODE")
      {
         CaptureFormInputs();
         if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
         if(g_form_sl_mode == SL_MODE_ATR_PCT)
         {
            g_form_sl_mode = SL_MODE_RANGE;
            if(g_form_sl_val == 50.0) g_form_sl_val = 15.0; // smart default for pips
         }
         else if(g_form_sl_mode == SL_MODE_RANGE)
         {
            g_form_sl_mode = SL_MODE_TARGET;
         }
         else if(g_form_sl_mode == SL_MODE_TARGET)
         {
            g_form_sl_mode = SL_MODE_DYNAMIC;
         }
         else
         {
            g_form_sl_mode = SL_MODE_ATR_PCT;
            if(g_form_sl_val == 15.0) g_form_sl_val = 50.0; // smart default for ATR%
         }
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_DIR_BOTH" || sparam == g_prefix + "BTN_DIR_BUY" || sparam == g_prefix + "BTN_DIR_SELL" || sparam == g_prefix + "BTN_DIR_DETECTED")
      {
        CaptureFormInputs();
        if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
        
         ENUM_TRADE_DIRECTION prev_form_dir = g_form_direction;
        if(sparam == g_prefix + "BTN_DIR_BOTH") g_form_direction = TRADE_DIR_BOTH;
         else if(sparam == g_prefix + "BTN_DIR_BUY") g_form_direction = TRADE_DIR_BUY;
         else if(sparam == g_prefix + "BTN_DIR_SELL") g_form_direction = TRADE_DIR_SELL;
        else if(sparam == g_prefix + "BTN_DIR_DETECTED")
        {
           g_form_direction = TRADE_DIR_DETECTED;
           g_form_sym = "ALL";
           if(g_form_det_pend < DET_PEND_BOTH || g_form_det_pend > DET_PEND_STOP) g_form_det_pend = DET_PEND_BOTH;
           ApplyDetectedParentFormDefaults();
        }
       if(g_form_direction != TRADE_DIR_DETECTED)
        {
            if(prev_form_dir == TRADE_DIR_DETECTED)
               ApplyNonDetectedFormDefaults();
            else
               FormClampContModeForDirection();
            string su = g_form_sym;
            StringTrimLeft(su);
            StringTrimRight(su);
            StringToUpper(su);
            if(su == "ALL") g_form_sym = _Symbol;
            // Token DET:* milik Detected; jangan bocor ke bound arah biasa
            // (EvaluatePriceFilter menolak 'DET:LS' -> rule tak pernah entri).
            string bmax_u = g_form_bmax;
            string smin_u = g_form_smin;
            StringToUpper(bmax_u);
            StringToUpper(smin_u);
            if(StringFind(bmax_u, "DET:") == 0) g_form_bmax = "ALL";
            if(StringFind(smin_u, "DET:") == 0) g_form_smin = "ALL";
         }
        else
         {
            // Bound Detected selalu turunan tombol filter pending
            g_form_bmax = DetectedPendFilterToken((ENUM_DETECTED_PEND_FILTER)g_form_det_pend);
            g_form_smin = g_form_bmax;
         }
        
        CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_DET_PEND")
      {
         CaptureFormInputs();
         if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
         CycleDetectedPendFilter(g_form_det_pend);
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_SIG_ENG")
      {
         CaptureFormInputs();
         if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
         g_form_sig_eng = !g_form_sig_eng;
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_SIG_HMR")
      {
         CaptureFormInputs();
         if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
         g_form_sig_hmr = !g_form_sig_hmr;
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_SIG_BOUND")
      {
         CaptureFormInputs();
         if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
         g_form_sig_bound = !g_form_sig_bound;
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_TOGGLE_SL_REV")
      {
         CaptureFormInputs();
         if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
         g_form_sl_reverse = !g_form_sl_reverse;
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_SIG_STOCH")
      {
         CaptureFormInputs();
         if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
         g_form_sig_stoch = !g_form_sig_stoch;
         CreateDashboardUI();
         return;
      }
      // Pindah tab = menyusun rule baru; lepas pilihan baris agar preview ikut FORM
      else if(sparam == g_prefix + "BTN_TAB_0") { CaptureFormInputs(); g_form_tab = 0; if(g_editing_rule_idx < 0) g_selected_rule_idx = -1; CreateDashboardUI(); return; }
      else if(sparam == g_prefix + "BTN_TAB_1") { CaptureFormInputs(); g_form_tab = 1; if(g_editing_rule_idx < 0) g_selected_rule_idx = -1; CreateDashboardUI(); return; }
      else if(sparam == g_prefix + "BTN_TAB_2") { CaptureFormInputs(); g_form_tab = 2; if(g_editing_rule_idx < 0) g_selected_rule_idx = -1; CreateDashboardUI(); return; }
      else if(sparam == g_prefix + "BTN_TOGGLE_SIG_MODE")
      {
         CaptureFormInputs();
         if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
         if(g_form_sig_mode == SIGNAL_MODE_ANY)
         {
            g_form_sig_mode = SIGNAL_MODE_COMBO;
            g_form_sig_eng   = true;
            g_form_sig_hmr   = true;
            g_form_sig_stoch = true;
         }
         else if(g_form_sig_mode == SIGNAL_MODE_COMBO)
         {
            g_form_sig_mode = SIGNAL_MODE_GRID;
            ApplyGridFormDefaults(g_form_direction == TRADE_DIR_DETECTED);
         }
         else
         {
            g_form_sig_mode = SIGNAL_MODE_ANY;
            g_form_sig_eng   = true;
            g_form_sig_hmr   = true;
            g_form_sig_stoch = true;
         }
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_TOGGLE_LOT_MODE")
      {
         CaptureFormInputs();
         if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
         if(g_form_lot_mode == LOT_FIXED)
         {
            g_form_lot_mode = LOT_RISK_PCT;
            g_form_lot_val = FormDefaultLotVal(LOT_RISK_PCT);
         }
         else if(g_form_lot_mode == LOT_RISK_PCT)
         {
            g_form_lot_mode = LOT_RISK_MONEY;
            g_form_lot_val = FormDefaultLotVal(LOT_RISK_MONEY);
         }
         else
         {
            g_form_lot_mode = LOT_FIXED;
            g_form_lot_val = FormDefaultLotVal(LOT_FIXED);
         }
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_TOGGLE_CONT")
      {
         CaptureFormInputs();
         if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
         FormCycleContMode();
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_TOGGLE_DELAY_MODE")
      {
         CaptureFormInputs();
         if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
         g_form_delay_close = !g_form_delay_close;
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_TOGGLE_SG_MODE")
      {
         CaptureFormInputs();
         if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
         if(g_form_sg_mode == START_GUARD_TIMER)
         {
            g_form_sg_mode = START_GUARD_WIB;
            if(g_form_sg_hour == 0 && g_form_sg_min == 1 && g_form_sg_sec == 0)
            {
               MqlDateTime dt_wib;
               TimeToStruct(TimeGMT() + (7 * 3600), dt_wib);
               g_form_sg_hour = dt_wib.hour;
               g_form_sg_min  = dt_wib.min;
               g_form_sg_sec  = 0;
            }
            NormalizeWibClockHMS(g_form_sg_hour, g_form_sg_min, g_form_sg_sec);
         }
         else
         {
            g_form_sg_mode = START_GUARD_TIMER;
            g_form_sg_hour = 0;
            g_form_sg_min  = InpStartGuardMin;
            g_form_sg_sec  = InpStartGuardSec;
            NormalizeTimerMinSec(g_form_sg_min, g_form_sg_sec);
         }
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_TOGGLE_PARTIAL")
      {
         CaptureFormInputs();
         if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
         g_form_partial_on = !g_form_partial_on;
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_TOGGLE_PARTIAL_MODE")
      {
         CaptureFormInputs();
         if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
         if(g_form_partial_mode == PARTIAL_MONEY)
         {
            g_form_partial_mode = PARTIAL_REWARD_PCT;
            g_form_partial_val  = 50.0;
         }
         else if(g_form_partial_mode == PARTIAL_REWARD_PCT)
         {
            g_form_partial_mode = PARTIAL_FIXED_LOT;
            g_form_partial_val  = 0.01;
         }
         else
         {
            g_form_partial_mode = PARTIAL_MONEY;
            g_form_partial_val  = InpPartialValue;
         }
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_TOGGLE_MAX_ORD")
      {
         CaptureFormInputs();
         if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
         if(g_form_max_orders <= 0) g_form_max_orders = 1;
         else g_form_max_orders = 0; // Unlimited
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_TOGGLE_M1")
      {
         CaptureFormInputs();
         if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
         g_form_m1_fallback = !g_form_m1_fallback;
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_TOGGLE_TRAIL_BE")
      {
         CaptureFormInputs();
         if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
         g_form_trail_be_on = !g_form_trail_be_on;
         FormSyncLegacyTrailOn();
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_TOGGLE_TRAIL_SLTP")
      {
         CaptureFormInputs();
         if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
         g_form_trail_sltp_on = !g_form_trail_sltp_on;
         FormSyncLegacyTrailOn();
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_TOGGLE_REJ_KS")
      {
         CaptureFormInputs();
         g_form_standalone_reject_ks = !g_form_standalone_reject_ks;
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_TOGGLE_BE_MODE")
      {
         CaptureFormInputs();
         if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
         g_form_be_mode = (g_form_be_mode == TRAIL_BE_PROXIMITY) ? TRAIL_BE_PROFIT : TRAIL_BE_PROXIMITY;
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_CANCEL_EDIT")
      {
         g_editing_rule_idx = -1;
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_DEFAULT_RULE")
      {
         g_form_sym        = _Symbol;
         g_form_direction  = InpTradeDirection;
         g_form_rr         = InpRiskRewardRatio;
         g_form_tf         = InpTimeframe;
         g_form_lot_mode   = InpLotMode;
         g_form_lot_val    = (InpLotMode == LOT_FIXED) ? InpFixedLot : (InpLotMode == LOT_RISK_MONEY ? InpRiskMoney : InpRiskPercent);
         g_form_trail_on   = InpEnableTrail;
         g_form_trail_dist = InpMaxDistATR;
         g_form_atr_mult   = InpRelVolThreshold;
         g_form_be_dist_pct= 20.0;
         g_form_ext_dist_pct= 20.0;
         g_form_be_mode    = InpTrailBEMode;
         g_form_be_profit_mult = InpTrailBEProfitMult;
         g_form_m1_fallback= true;
         g_form_max_orders = InpMaxOrders;
         g_form_entry_mult = InpEntryMultiplier;
         g_form_multi_tp  = InpMultiTP;
         g_form_cont_mode = InpContinuationMode ? 1 : 0;
         FormSyncContFromMode();
         g_form_delay_pct  = InpDelayTFPct;
         g_form_delay_close= InpDelayIsTfClose;
         g_form_sg_mode    = InpStartGuardMode;
         g_form_sg_hour    = InpStartGuardHour;
         g_form_sg_min     = InpStartGuardMin;
         g_form_sg_sec     = InpStartGuardSec;
         g_form_partial_on = InpEnablePartial;
         g_form_partial_mode = InpPartialMode;
         g_form_partial_val  = InpPartialValue;
         g_form_sig_eng    = InpDefaultSigEng;
         g_form_sig_hmr    = InpDefaultSigHmrSS;
         g_form_sig_stoch  = InpDefaultSigStochHA;
         g_form_sig_bound  = InpDefaultSigBoundRepeat;
         g_form_sl_reverse = InpSlReverseStopOn;
         g_form_sig_mode   = InpDefaultSigMode;
         g_form_bmax       = "ALL";
         g_form_smin       = "ALL";
         g_form_sl_mode    = InpDefaultSLMode;
         g_form_sl_val     = InpDefaultSLVal;
         g_form_sl_target_buy = "";
         g_form_sl_target_sell= "";
         g_form_tp_mode    = InpDefaultTPMode;
         g_form_tp_target_buy = "";
         g_form_tp_target_sell= "";
         g_editing_rule_idx = -1;
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_RULES_PREV")
      {
         CaptureFormInputs();
         if(g_rules_page > 0) g_rules_page--;
         CreateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_RULES_NEXT")
      {
         CaptureFormInputs();
         int total_rules = ArraySize(g_rules);
         int max_pages = (total_rules + RULES_PER_PAGE - 1) / RULES_PER_PAGE;
         if(g_rules_page < max_pages - 1) g_rules_page++;
         CreateDashboardUI();
         return;
      }
      else if(StringFind(sparam, g_prefix + "BTN_TH_") == 0)
      {
         CaptureFormInputs();
         if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;
         string col_key = StringSubstr(sparam, StringLen(g_prefix + "BTN_TH_"));
         ENUM_RULE_SORT_COL target_col = RULE_SORT_NO;
         if(col_key == "NO")         target_col = RULE_SORT_NO;
         else if(col_key == "SYM")   target_col = RULE_SORT_SYM;
         else if(col_key == "DIR")   target_col = RULE_SORT_DIR;
         else if(col_key == "LOT")   target_col = RULE_SORT_LOT;
         else if(col_key == "RR" || col_key == "SLTP" || col_key == "SL_TP") target_col = RULE_SORT_RR;
         else if(col_key == "TF")    target_col = RULE_SORT_TF;
         else if(col_key == "MAX")   target_col = RULE_SORT_MAX;
         else if(col_key == "MULT" || col_key == "MULT_TP" || col_key == "TP") target_col = RULE_SORT_MULT;
         else if(col_key == "DELAY") target_col = RULE_SORT_DELAY;
         else if(col_key == "PRICE") target_col = RULE_SORT_PRICE;
         else if(col_key == "TYPE" || col_key == "TRAIL") target_col = RULE_SORT_TYPE;
         else if(col_key == "STATUS")target_col = RULE_SORT_STATUS;
         
         if(g_sort_col == target_col)
         {
            g_sort_asc = !g_sort_asc; // Toggle ASC / DESC
         }
         else
         {
            g_sort_col = target_col;
            g_sort_asc = true; // Default to ascending on new column
         }
         
         g_rules_page = 0; // Return to first page on sort change
         UpdateDashboardUI();
         return;
      }
      else if(sparam == g_prefix + "BTN_SUBMIT_RULE")
      {
         CaptureFormInputs();
        string raw_sym = ObjectGetString(0, g_prefix + "INP_SYM", OBJPROP_TEXT);
         if(raw_sym != "") g_form_sym = raw_sym;
         string valid_sym = "ALL";
         if(g_form_direction == TRADE_DIR_DETECTED)
         {
            string du = g_form_sym;
            StringTrimLeft(du);
            StringTrimRight(du);
            StringToUpper(du);
            valid_sym = (du == "ALL" || g_form_sym == "") ? "ALL" : FindExactOrMarketWatchSymbol(g_form_sym);
            if(valid_sym == "") valid_sym = "ALL";
         }
         else
            valid_sym = FindExactOrMarketWatchSymbol(g_form_sym);
         if(g_form_direction != TRADE_DIR_DETECTED && valid_sym == "")
         {
            Alert("Simbol '" + raw_sym + "' tidak ditemukan di Market Watch!");
            return;
         }
         
         double rr_val = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_RR", OBJPROP_TEXT));
         if(rr_val <= 0) rr_val = 2.0;
         
         int tf_input = (int)StringToInteger(ObjectGetString(0, g_prefix + "INP_TF", OBJPROP_TEXT));
         ENUM_TIMEFRAMES tf_val = PERIOD_M5;
         if(tf_input == 1) tf_val = PERIOD_M1;
         else if(tf_input == 5) tf_val = PERIOD_M5;
         else if(tf_input == 15) tf_val = PERIOD_M15;
         else if(tf_input == 30) tf_val = PERIOD_M30;
         else if(tf_input == 60) tf_val = PERIOD_H1;
         else if(tf_input == 240) tf_val = PERIOD_H4;
         else if(tf_input == 1440) tf_val = PERIOD_D1;
         
         double lot_val = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_LOT", OBJPROP_TEXT));
         if(lot_val <= 0 && g_form_lot_val > 0) lot_val = g_form_lot_val;
         if(lot_val <= 0) lot_val = FormDefaultLotVal(g_form_lot_mode);
         
         double trail_dist = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_TRAIL_DIST", OBJPROP_TEXT));
         if(trail_dist <= 0) trail_dist = InpMaxDistATR;
         
         double atr_mult = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_ATR_MULT", OBJPROP_TEXT));
         if(atr_mult <= 0) atr_mult = InpRelVolThreshold;
         
         double be_dist_val = 20.0;
         if(g_form_be_dist_pct > 0 && g_form_be_dist_pct <= 100) be_dist_val = g_form_be_dist_pct;
         double be_profit_mult_val = (g_form_be_profit_mult > 0) ? g_form_be_profit_mult : 1.5;
         if(ObjectFind(0, g_prefix + "INP_TRAIL_BE_DIST") >= 0)
         {
            double parsed_be = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_TRAIL_BE_DIST", OBJPROP_TEXT));
            if(g_form_be_mode == TRAIL_BE_PROFIT)
            {
               if(parsed_be > 0) be_profit_mult_val = parsed_be;
            }
            else
            {
               if(parsed_be > 0 && parsed_be <= 100) be_dist_val = parsed_be;
            }
         }
         if(be_dist_val <= 0 || be_dist_val > 100) be_dist_val = 20.0;

         double ext_dist_val = 20.0;
         if(ObjectFind(0, g_prefix + "INP_TRAIL_EXT_DIST") >= 0)
            ext_dist_val = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_TRAIL_EXT_DIST", OBJPROP_TEXT));
         if(ext_dist_val <= 0 || ext_dist_val > 100) ext_dist_val = 20.0;
         
         double sl_val_input = 50.0;
         if(ObjectFind(0, g_prefix + "INP_SL_VAL") >= 0)
            sl_val_input = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_SL_VAL", OBJPROP_TEXT));
         if(sl_val_input <= 0)
            sl_val_input = (g_form_sl_mode == SL_MODE_RANGE) ? 15.0 : 50.0;
            
         string sl_tgt_b_val = "";
         if(ObjectFind(0, g_prefix + "INP_SL_TGT_B") >= 0)
            sl_tgt_b_val = ObjectGetString(0, g_prefix + "INP_SL_TGT_B", OBJPROP_TEXT);
            
         string sl_tgt_s_val = "";
         if(ObjectFind(0, g_prefix + "INP_SL_TGT_S") >= 0)
            sl_tgt_s_val = ObjectGetString(0, g_prefix + "INP_SL_TGT_S", OBJPROP_TEXT);
            
         string tp_tgt_b_val = "";
         if(ObjectFind(0, g_prefix + "INP_TP_TGT_B") >= 0)
            tp_tgt_b_val = ObjectGetString(0, g_prefix + "INP_TP_TGT_B", OBJPROP_TEXT);
            
         string tp_tgt_s_val = "";
         if(ObjectFind(0, g_prefix + "INP_TP_TGT_S") >= 0)
            tp_tgt_s_val = ObjectGetString(0, g_prefix + "INP_TP_TGT_S", OBJPROP_TEXT);
         
         int max_ord_val = (int)StringToInteger(ObjectGetString(0, g_prefix + "INP_MAX_ORD", OBJPROP_TEXT));
         
         int mult_val = (int)StringToInteger(ObjectGetString(0, g_prefix + "INP_ENTRI_MULT", OBJPROP_TEXT));
         if(mult_val <= 0) mult_val = 1;
         
         int multi_tp_val = (int)StringToInteger(ObjectGetString(0, g_prefix + "INP_MULTI_TP", OBJPROP_TEXT));
         if(multi_tp_val <= 0) multi_tp_val = 1;
         
         int delay_pct_val = g_form_delay_pct;
         if(!g_form_delay_close)
            delay_pct_val = (int)StringToInteger(ObjectGetString(0, g_prefix + "INP_DELAY_SEC", OBJPROP_TEXT));
         if(delay_pct_val < 0) delay_pct_val = 0;
         if(delay_pct_val > 99) delay_pct_val = 99;
         
         int sg_h_val = g_form_sg_hour;
         int sg_m_val = g_form_sg_min;
         int sg_s_val = g_form_sg_sec;
         if(g_form_sg_mode == START_GUARD_TIMER)
         {
            if(ObjectFind(0, g_prefix + "INP_SG_MIN") >= 0)
               sg_m_val = (int)StringToInteger(ObjectGetString(0, g_prefix + "INP_SG_MIN", OBJPROP_TEXT));
            if(ObjectFind(0, g_prefix + "INP_SG_SEC") >= 0)
               sg_s_val = (int)StringToInteger(ObjectGetString(0, g_prefix + "INP_SG_SEC", OBJPROP_TEXT));
            NormalizeTimerMinSec(sg_m_val, sg_s_val);
            sg_h_val = 0;
         }
         else
         {
            if(ObjectFind(0, g_prefix + "INP_SG_HOUR") >= 0)
               sg_h_val = (int)StringToInteger(ObjectGetString(0, g_prefix + "INP_SG_HOUR", OBJPROP_TEXT));
            if(ObjectFind(0, g_prefix + "INP_SG_MIN") >= 0)
               sg_m_val = (int)StringToInteger(ObjectGetString(0, g_prefix + "INP_SG_MIN", OBJPROP_TEXT));
            if(ObjectFind(0, g_prefix + "INP_SG_SEC") >= 0)
               sg_s_val = (int)StringToInteger(ObjectGetString(0, g_prefix + "INP_SG_SEC", OBJPROP_TEXT));
            NormalizeWibClockHMS(sg_h_val, sg_m_val, sg_s_val);
         }
         
         double partial_val_input = g_form_partial_val;
         if(ObjectFind(0, g_prefix + "INP_PARTIAL_VAL") >= 0)
            partial_val_input = ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_PARTIAL_VAL", OBJPROP_TEXT));
         if(partial_val_input <= 0.0)
            partial_val_input = (g_form_partial_mode == PARTIAL_FIXED_LOT) ? 0.01 : 50.0;
         
         string b_filter = "ALL";
         string s_filter = "ALL";
         
         if(g_form_direction == TRADE_DIR_DETECTED)
         {
            if(g_form_det_pend < DET_PEND_BOTH || g_form_det_pend > DET_PEND_STOP) g_form_det_pend = DET_PEND_BOTH;
            b_filter = DetectedPendFilterToken((ENUM_DETECTED_PEND_FILTER)g_form_det_pend);
            s_filter = b_filter;
         }
         else if(g_form_direction == TRADE_DIR_BOTH)
         {
            b_filter = ObjectGetString(0, g_prefix + "INP_BULL_MAX", OBJPROP_TEXT);
            s_filter = ObjectGetString(0, g_prefix + "INP_BEAR_MIN", OBJPROP_TEXT);
         }
         else if(g_form_direction == TRADE_DIR_BUY)
         {
            b_filter = ObjectGetString(0, g_prefix + "INP_BULL_MAX", OBJPROP_TEXT);
         }
         else if(g_form_direction == TRADE_DIR_SELL)
         {
            s_filter = ObjectGetString(0, g_prefix + "INP_BEAR_MIN", OBJPROP_TEXT);
         }
         
         // Token DET:* hanya sah di arah Detected; arah biasa tak bisa
         // mengevaluasi 'DET:LS' (EvaluatePriceFilter menolak) -> rule diam.
         if(g_form_direction != TRADE_DIR_DETECTED)
         {
            string b_u = b_filter;
            string s_u = s_filter;
            StringToUpper(b_u);
            StringToUpper(s_u);
            if(StringFind(b_u, "DET:") == 0) b_filter = "ALL";
            if(StringFind(s_u, "DET:") == 0) s_filter = "ALL";
         }

         // Strict Validation of Price Filters
         if(b_filter != "" && b_filter != "ALL" && b_filter != "BEBAS" && StringFind(b_filter, "DET:") != 0)
         {
            double dummy_test = 0.0;
            if(!EvaluatePriceFilter(dummy_test, b_filter) && StringFind(b_filter, "-") < 0 && StringFind(b_filter, "<") < 0 && StringFind(b_filter, ">") < 0)
            {
               Alert("Format Price Bound BUY salah! Harus menggunakan operator (<, >, <=, >=) atau rentang (Min-Max, cth: 4040-4078), atau ketik 'ALL'.");
               return;
            }
         }
         
         if(s_filter != "" && s_filter != "ALL" && s_filter != "BEBAS" && StringFind(s_filter, "DET:") != 0)
         {
            double dummy_test = 0.0;
            if(!EvaluatePriceFilter(dummy_test, s_filter) && StringFind(s_filter, "-") < 0 && StringFind(s_filter, "<") < 0 && StringFind(s_filter, ">") < 0)
            {
               Alert("Format Price Bound SELL salah! Harus menggunakan operator (<, >, <=, >=) atau rentang (Min-Max, cth: 4040-4078), atau ketik 'ALL'.");
               return;
            }
         }
         
         // Capture form state to persist after submit
         g_form_sym       = valid_sym;
         g_form_rr        = rr_val;
         g_form_tf        = tf_val;
         g_form_lot_val   = lot_val;
         g_form_trail_dist = trail_dist;
         g_form_atr_mult  = atr_mult;
         g_form_be_dist_pct = be_dist_val;
         g_form_be_profit_mult = be_profit_mult_val;
         g_form_ext_dist_pct= ext_dist_val;
         g_form_entry_mult= mult_val;
         g_form_multi_tp = multi_tp_val;
         g_form_delay_pct = delay_pct_val;
         g_form_sg_hour   = sg_h_val;
         g_form_sg_min    = sg_m_val;
         g_form_sg_sec    = sg_s_val;
         g_form_partial_val = partial_val_input;
         g_form_max_orders= max_ord_val;
         g_form_bmax      = b_filter;
         g_form_smin      = s_filter;
         g_form_sl_val    = sl_val_input;
         g_form_sl_target_buy = sl_tgt_b_val;
         g_form_sl_target_sell= sl_tgt_s_val;
         g_form_tp_target_buy = tp_tgt_b_val;
         g_form_tp_target_sell= tp_tgt_s_val;
         
         int target_idx = g_editing_rule_idx;
         if(target_idx < 0)
         {
            target_idx = ArraySize(g_rules);
            ArrayResize(g_rules, target_idx + 1);
         }
         
         // Both adding new rule and updating existing rule activate the rule.
         // Edit only resets runtime state when price is outside bound and the
         // 1.5x TF grace is done; otherwise the running mechanism keeps going.
         bool is_edit_existing = (g_editing_rule_idx >= 0 && g_editing_rule_idx < ArraySize(g_rules));
         bool keep_runtime_state = is_edit_existing && BoundGraceStateActive(g_editing_rule_idx);
         g_rules[target_idx].active              = true;
         if(!keep_runtime_state) g_rules[target_idx].orders_opened_count = 0;
         
         g_rules[target_idx].symbol              = valid_sym;
         g_rules[target_idx].direction           = g_form_direction;
         g_rules[target_idx].risk_reward_ratio   = rr_val;
         g_rules[target_idx].timeframe           = tf_val;
        g_rules[target_idx].lot_mode            = g_form_lot_mode;
        g_rules[target_idx].lot_value           = lot_val;
         SanitizeLotModeVal(g_rules[target_idx].lot_mode, g_rules[target_idx].lot_value);
         g_rules[target_idx].enable_trail_be     = g_form_trail_be_on;
         g_rules[target_idx].enable_trail_sltp   = g_form_trail_sltp_on;
         RuleSyncLegacyTrailFlag(g_rules[target_idx]);
         g_rules[target_idx].enable_trail        = g_form_trail_on;
         g_rules[target_idx].trail_max_dist      = trail_dist;
         g_rules[target_idx].atr_multiplier      = atr_mult;
         g_rules[target_idx].trail_be_rem_dist_pct = be_dist_val / 100.0;
         g_rules[target_idx].trail_ext_rem_dist_pct = ext_dist_val / 100.0;
         g_rules[target_idx].be_mode             = g_form_be_mode;
         g_rules[target_idx].trail_be_profit_mult= be_profit_mult_val;
         g_rules[target_idx].allow_m1_fallback   = g_form_m1_fallback;
         g_rules[target_idx].bull_price_filter   = b_filter;
         g_rules[target_idx].bear_price_filter   = s_filter;
         g_rules[target_idx].sl_mode             = g_form_sl_mode;
         g_rules[target_idx].sl_value            = sl_val_input;
         g_rules[target_idx].sl_target_buy       = sl_tgt_b_val;
         g_rules[target_idx].sl_target_sell      = sl_tgt_s_val;
         g_rules[target_idx].tp_mode             = g_form_tp_mode;
         g_rules[target_idx].tp_target_buy       = tp_tgt_b_val;
         g_rules[target_idx].tp_target_sell      = tp_tgt_s_val;
         g_rules[target_idx].max_orders          = max_ord_val;
         g_rules[target_idx].entry_multiplier    = mult_val;
         g_rules[target_idx].multi_tp          = multi_tp_val;
         g_rules[target_idx].delay_tf_pct        = delay_pct_val;
         g_rules[target_idx].delay_is_tf_close   = g_form_delay_close;
         g_rules[target_idx].sig_engulfing       = g_form_sig_eng;
         g_rules[target_idx].sig_hammer_ss       = g_form_sig_hmr;
         g_rules[target_idx].sig_stoch_ha        = g_form_sig_stoch;
         g_rules[target_idx].sig_bound_repeat    = g_form_sig_bound;
         g_rules[target_idx].sl_reverse_stop     = g_form_sl_reverse;
         // Guard harus memakai mode dari FORM: signal_mode baru di-assign di
         // bawah, sehingga cek lama membaca mode rule sebelumnya. Akibatnya rule
         // GRID baru bisa mewarisi trail/partial/multiplier dari form reversal.
         g_rules[target_idx].signal_mode = g_form_sig_mode;
         if(g_form_sig_mode == SIGNAL_MODE_GRID)
         {
            g_rules[target_idx].enable_trail = false;
            g_rules[target_idx].enable_partial = false;
            g_rules[target_idx].entry_multiplier = 1;
            g_rules[target_idx].multi_tp = 1;
         }
         g_rules[target_idx].grid_max_layers        = g_form_grid_max_layers;
         g_rules[target_idx].grid_lot_mult          = g_form_grid_lot_mult;
         g_rules[target_idx].grid_step_atr_mult     = g_form_grid_step_atr;
         g_rules[target_idx].grid_step_expand       = g_form_grid_step_exp;
         g_rules[target_idx].grid_basket_tp_money   = g_form_grid_basket_tp;
         g_rules[target_idx].grid_trail_start_money = g_form_grid_trail_start;
         g_rules[target_idx].grid_trail_step_money  = g_form_grid_trail_step;
         g_rules[target_idx].grid_thrust_hold_mult  = g_form_grid_thrust_mult;
         g_rules[target_idx].grid_emergency_sl_money= g_form_grid_emerg_sl;
         g_rules[target_idx].grid_cut_reversal_score= g_form_grid_cut_rev;
         g_rules[target_idx].grid_block_layer_score = g_form_grid_block_rev;
         g_rules[target_idx].grid_allow_counter     = g_form_grid_counter;
         if(!keep_runtime_state) BoundRepeatResetCounters(g_rules[target_idx]);
        g_rules[target_idx].continuation_mode   = g_form_continuation;
         g_rules[target_idx].continuation_no_be    = (g_form_cont_mode == 2 && g_form_direction == TRADE_DIR_DETECTED);
        g_rules[target_idx].enable_standalone_reject_ks = g_form_standalone_reject_ks;
         RuleSyncLegacyTrailFlag(g_rules[target_idx]);
         g_rules[target_idx].start_guard_mode    = g_form_sg_mode;
         g_rules[target_idx].start_guard_hour    = sg_h_val;
         g_rules[target_idx].start_guard_min     = sg_m_val;
         g_rules[target_idx].start_guard_sec     = sg_s_val;
         g_rules[target_idx].enable_partial      = g_form_partial_on;
         g_rules[target_idx].partial_mode        = g_form_partial_mode;
         g_rules[target_idx].partial_value       = partial_val_input;
         if(!keep_runtime_state) ArmRuleStartGuard(g_rules[target_idx]);
         g_rules[target_idx].was_entry_blocked   = false;
         if(!keep_runtime_state)
         {
            g_rules[target_idx].buy_loss_lock       = false;
            g_rules[target_idx].buy_last_loss_sl    = 0.0;
            g_rules[target_idx].sell_loss_lock      = false;
            g_rules[target_idx].sell_last_loss_sl   = 0.0;
            g_rules[target_idx].seq_cycle_active    = false;
            g_rules[target_idx].seq_cycle_dir       = POSITION_TYPE_BUY;
            g_rules[target_idx].seq_cycle_sl        = 0.0;
            g_rules[target_idx].seq_cycle_ticket_cnt= 0;
            g_rules[target_idx].bull_bound_entered_time = 0;
            g_rules[target_idx].bear_bound_entered_time = 0;
            g_rules[target_idx].bull_bound_exit_time    = 0;
            g_rules[target_idx].bear_bound_exit_time    = 0;
            for(int k = 0; k < 2; k++)
            {
               g_rules[target_idx].last_bull_bar[k] = 0;
               g_rules[target_idx].last_bear_bar[k] = 0;
               g_rules[target_idx].bull_last_checked_bar[k] = 0;
               g_rules[target_idx].bear_last_checked_bar[k] = 0;
            }
         }

         g_rules[target_idx].detected_mode = (g_form_direction == TRADE_DIR_DETECTED);
         if(g_form_direction == TRADE_DIR_DETECTED)
         {
            g_rules[target_idx].detected_parent_idx = -1;
            g_rules[target_idx].direction = TRADE_DIR_DETECTED;
            g_rules[target_idx].symbol = valid_sym;
            g_rules[target_idx].bull_price_filter = b_filter;
            g_rules[target_idx].bear_price_filter = s_filter;
         }
         else
         {
            g_rules[target_idx].detected_mode = false;
            if(g_rules[target_idx].detected_parent_idx < 0)
               InitDetectedFields(g_rules[target_idx]);
         }
        
        if(is_edit_existing)
            g_selected_rule_idx = target_idx;
         else
            g_selected_rule_idx = -1;
         g_editing_rule_idx  = -1;
         g_form_lot_val      = lot_val;
         SyncTrackingConfigForRule(target_idx);
         if(IsDetectedParentRule(target_idx))
            DetectedSyncChildrenConfigFromParent(target_idx, true);
         SaveStateToFile();
         CreateDashboardUI();
         if(g_form_direction == TRADE_DIR_DETECTED || g_rules[target_idx].detected_mode)
            ProcessDetectedModeEngine();
         Alert(StringFormat("Auto Trader Rule untuk %s berhasil disimpan!", valid_sym));
         return;
      }
      
      int total_rules = ArraySize(g_rules);
      for(int i = 0; i < total_rules; i++)
      {
         string r_pfx = StringFormat("ROW_%d_", i);
         if(sparam == g_prefix + r_pfx + "BG" || sparam == g_prefix + r_pfx + "SYM" || 
            sparam == g_prefix + r_pfx + "NO" || sparam == g_prefix + r_pfx + "DIR" ||
            sparam == g_prefix + r_pfx + "LOT" || sparam == g_prefix + r_pfx + "RR" ||
            sparam == g_prefix + r_pfx + "TF" || sparam == g_prefix + r_pfx + "FLT" ||
            sparam == g_prefix + r_pfx + "TYPE" || sparam == g_prefix + r_pfx + "TRL" ||
            sparam == g_prefix + r_pfx + "MTP" || sparam == g_prefix + r_pfx + "MAX" || sparam == g_prefix + r_pfx + "MULT" ||
            sparam == g_prefix + r_pfx + "MULT_TP" || sparam == g_prefix + r_pfx + "DELAY")
         {
            g_selected_rule_idx = i;
            UpdatePreviewTerminalBox();
            UpdateDashboardUI();
            return;
         }
        else if(sparam == g_prefix + "BTN_EDIT_RULE_" + IntegerToString(i))
        {
            if(IsDetectedChildRule(i)) return;
            g_editing_rule_idx  = i;
            g_selected_rule_idx = i;
            g_form_sym          = g_rules[i].symbol;
            g_form_direction    = g_rules[i].direction;
            g_form_rr           = g_rules[i].risk_reward_ratio;
            g_form_tf           = g_rules[i].timeframe;
            g_form_lot_mode     = g_rules[i].lot_mode;
           g_form_lot_val      = g_rules[i].lot_value;
            FormSanitizeLotValForMode();
            g_form_trail_be_on = g_rules[i].enable_trail_be;
            g_form_trail_sltp_on = g_rules[i].enable_trail_sltp;
           g_form_standalone_reject_ks = g_rules[i].enable_standalone_reject_ks;
            if(g_rules[i].continuation_mode && g_rules[i].continuation_no_be
               && (g_rules[i].detected_mode || g_rules[i].direction == TRADE_DIR_DETECTED))
               g_form_cont_mode = 2;
            else if(g_rules[i].continuation_mode)
               g_form_cont_mode = 1;
            else
               g_form_cont_mode = 0;
            FormSyncContFromMode();
            g_form_trail_on     = g_rules[i].enable_trail;
            FormSyncLegacyTrailOn();
            g_form_trail_dist   = g_rules[i].trail_max_dist;
            g_form_atr_mult     = g_rules[i].atr_multiplier;
            g_form_be_dist_pct  = (g_rules[i].trail_be_rem_dist_pct > 0) ? g_rules[i].trail_be_rem_dist_pct * 100.0 : 20.0;
            g_form_ext_dist_pct = (g_rules[i].trail_ext_rem_dist_pct > 0) ? g_rules[i].trail_ext_rem_dist_pct * 100.0 : 20.0;
            g_form_be_mode      = g_rules[i].be_mode;
            g_form_be_profit_mult = (g_rules[i].trail_be_profit_mult > 0) ? g_rules[i].trail_be_profit_mult : InpTrailBEProfitMult;
            g_form_m1_fallback  = g_rules[i].allow_m1_fallback;
            g_form_entry_mult   = g_rules[i].entry_multiplier;
            g_form_multi_tp    = g_rules[i].multi_tp;
            g_form_delay_pct    = g_rules[i].delay_tf_pct;
            g_form_delay_close  = g_rules[i].delay_is_tf_close;
            g_form_sg_mode      = g_rules[i].start_guard_mode;
            g_form_sg_hour      = g_rules[i].start_guard_hour;
            g_form_sg_min       = g_rules[i].start_guard_min;
            g_form_sg_sec       = g_rules[i].start_guard_sec;
            g_form_partial_on   = g_rules[i].enable_partial;
            g_form_partial_mode = g_rules[i].partial_mode;
            g_form_partial_val  = g_rules[i].partial_value;
            g_form_sig_eng      = g_rules[i].sig_engulfing;
            g_form_sig_hmr      = g_rules[i].sig_hammer_ss;
            g_form_sig_stoch    = g_rules[i].sig_stoch_ha;
            g_form_sig_bound    = g_rules[i].sig_bound_repeat;
            g_form_sl_reverse   = g_rules[i].sl_reverse_stop;
            g_form_sig_mode     = g_rules[i].signal_mode;
            g_form_grid_max_layers = g_rules[i].grid_max_layers;
            g_form_grid_lot_mult   = g_rules[i].grid_lot_mult;
            g_form_grid_step_atr     = g_rules[i].grid_step_atr_mult;
            g_form_grid_step_exp     = g_rules[i].grid_step_expand;
            g_form_grid_basket_tp    = g_rules[i].grid_basket_tp_money;
            g_form_grid_trail_start  = g_rules[i].grid_trail_start_money;
            g_form_grid_trail_step   = g_rules[i].grid_trail_step_money;
            g_form_grid_thrust_mult  = g_rules[i].grid_thrust_hold_mult;
            g_form_grid_emerg_sl     = g_rules[i].grid_emergency_sl_money;
            g_form_grid_cut_rev      = g_rules[i].grid_cut_reversal_score;
            g_form_grid_block_rev    = g_rules[i].grid_block_layer_score;
           g_form_grid_counter      = g_rules[i].grid_allow_counter;
            g_form_max_orders   = g_rules[i].max_orders;
            g_form_bmax         = g_rules[i].bull_price_filter;
            g_form_smin         = g_rules[i].bear_price_filter;
            g_form_sl_mode      = g_rules[i].sl_mode;
            g_form_sl_val       = g_rules[i].sl_value;
            g_form_sl_target_buy= g_rules[i].sl_target_buy;
            g_form_sl_target_sell= g_rules[i].sl_target_sell;
            g_form_tp_mode      = g_rules[i].tp_mode;
            g_form_tp_target_buy= g_rules[i].tp_target_buy;
           g_form_tp_target_sell= g_rules[i].tp_target_sell;
            if(g_rules[i].detected_mode || g_rules[i].direction == TRADE_DIR_DETECTED)
            {
               g_form_direction = TRADE_DIR_DETECTED;
               g_form_sym = g_rules[i].symbol;
              g_form_det_pend = (int)DetectedPendFilterFromToken(g_rules[i].bull_price_filter);
           }
            else
               FormClampContModeForDirection();
            CreateDashboardUI();
            return;
        }
        else if(sparam == g_prefix + "BTN_DEL_RULE_" + IntegerToString(i))
        {
            if(g_rules[i].detected_mode)
               DetectedRemoveParentAndChildren(i);
           else if(IsDetectedChildRule(i))
           {
              DetectedRemoveChildRule(i);
              SaveStateToFile();
              CreateDashboardUI();
              return;
           }
            for(int j = 0; j < total_rules; j++)
            {
               if(j == i) continue;
               if(g_rules[j].detected_parent_idx > i)
                  g_rules[j].detected_parent_idx--;
            }
            for(int d = i; d < total_rules - 1; d++)
               g_rules[d] = g_rules[d + 1];
            ArrayResize(g_rules, total_rules - 1);
            
            if(g_editing_rule_idx == i) g_editing_rule_idx = -1;
            else if(g_editing_rule_idx > i) g_editing_rule_idx--;
            
            if(g_selected_rule_idx >= ArraySize(g_rules))
               g_selected_rule_idx = ArraySize(g_rules) - 1;
            if(g_selected_rule_idx < 0) g_selected_rule_idx = 0;
            
            SaveStateToFile();
            CreateDashboardUI();
            return;
         }
         else if(sparam == g_prefix + "BTN_TOGGLE_RULE_" + IntegerToString(i))
         {
            g_rules[i].active = !g_rules[i].active;
            if(g_rules[i].active)
            {
               g_rules[i].orders_opened_count = 0; // Reset counter whenever manually reactivated
               ArmRuleStartGuard(g_rules[i]);
               g_rules[i].was_entry_blocked    = false;
               g_rules[i].buy_loss_lock        = false;
               g_rules[i].buy_last_loss_sl     = 0.0;
               g_rules[i].sell_loss_lock       = false;
               g_rules[i].sell_last_loss_sl    = 0.0;
               g_rules[i].seq_cycle_active     = false;
               g_rules[i].seq_cycle_ticket_cnt = 0;
               // Clean-slate runtime bound & signal history to prevent residual grace period or old bars from triggering
               g_rules[i].bull_bound_entered_time = 0;
               g_rules[i].bear_bound_entered_time = 0;
               g_rules[i].bull_bound_exit_time    = 0;
               g_rules[i].bear_bound_exit_time    = 0;
               for(int k = 0; k < 2; k++)
               {
                  g_rules[i].last_bull_bar[k] = 0;
                  g_rules[i].last_bear_bar[k] = 0;
                  g_rules[i].bull_last_checked_bar[k] = 0;
                  g_rules[i].bear_last_checked_bar[k] = 0;
               }
               BoundRepeatResetCounters(g_rules[i]);
            }
            g_selected_rule_idx = i;
            SaveStateToFile();
            UpdatePreviewTerminalBox();
            UpdateDashboardUI();
            return;
         }
      }
   }
}

void OnTimer()
{
   ProcessDetectedModeEngine();
   DetectedRunDeferredPurge();
   DetectedPreclosePurgeIdleChildren();
}

void SlReverseOnTradeDeal(const ulong deal_ticket)
{
   if(deal_ticket == 0 || !HistoryDealSelect(deal_ticket)) return;
   if((ulong)HistoryDealGetInteger(deal_ticket, DEAL_MAGIC) != InpMagicNumber) return;
   string sym = HistoryDealGetString(deal_ticket, DEAL_SYMBOL);
   string cmt = HistoryDealGetString(deal_ticket, DEAL_COMMENT);
   int r = SlReverseParseRuleNo(cmt);
   if(r < 0 || r >= ArraySize(g_rules)) return;
   long dent = HistoryDealGetInteger(deal_ticket, DEAL_ENTRY);

   if(dent == DEAL_ENTRY_IN)
   {
      if(StringFind(cmt, "REV") < 0) return;
      if(!SlReverseRuleEligible(r) || !g_rules[r].sl_rev_chain) return;
      double fill_vol = HistoryDealGetDouble(deal_ticket, DEAL_VOLUME);
      if(fill_vol > 0.0)
         g_rules[r].sl_rev_lot_ref = fill_vol;
      ulong pos_id = (ulong)HistoryDealGetInteger(deal_ticket, DEAL_POSITION_ID);
      ulong pos_tkt = pos_id;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong t = PositionGetTicket(i);
         if(t > 0 && PositionSelectByTicket(t) && (ulong)PositionGetInteger(POSITION_IDENTIFIER) == pos_id)
         {
            pos_tkt = t;
            break;
         }
      }
      SlReverseEnsurePositionSlTp(r, pos_tkt);
      double sl = 0.0;
      if(PositionSelectByTicket(pos_tkt))
      {
         sl = PositionGetDouble(POSITION_SL);
         ENUM_POSITION_TYPE pt = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         if(sl > 0.0)
            SlReversePlaceOpposite(r, sym, pt, sl, g_rules[r].sl_rev_cycle_id);
      }
      return;
   }

   if(dent != DEAL_ENTRY_OUT && dent != DEAL_ENTRY_INOUT && dent != DEAL_ENTRY_OUT_BY) return;
   if(!SlReverseDealCommentMatchesChain(cmt, r, g_rules[r].sl_rev_cycle_id))
   {
      SlReversePurgeOrphansForRule(r);
      return;
   }
   long dr = HistoryDealGetInteger(deal_ticket, DEAL_REASON);
   if(g_rules[r].sl_rev_chain)
   {
      double pnl = HistoryDealGetDouble(deal_ticket, DEAL_PROFIT)
                 + HistoryDealGetDouble(deal_ticket, DEAL_SWAP)
                 + HistoryDealGetDouble(deal_ticket, DEAL_COMMISSION);
      g_rules[r].sl_rev_cycle_pnl += pnl;
      SlReverseTryFinishChainFromExit(r, sym, dr);
   }
   else
      SlReversePurgeOrphansForRule(r);
}

void SlReverseOnOrderDelete(const ulong order_ticket)
{
   if(order_ticket == 0) return;
   if(!HistoryOrderSelect(order_ticket)) return;
   if((ulong)HistoryOrderGetInteger(order_ticket, ORDER_MAGIC) != InpMagicNumber) return;
   ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)HistoryOrderGetInteger(order_ticket, ORDER_TYPE);
   if(ot != ORDER_TYPE_BUY_STOP && ot != ORDER_TYPE_SELL_STOP) return;
   string cmt = HistoryOrderGetString(order_ticket, ORDER_COMMENT);
   int r = SlReverseParseRuleNo(cmt);
   if(r < 0 || r >= ArraySize(g_rules)) return;
   if(StringFind(cmt, "REV") < 0) return;
   if(!SlReverseCommentMatchesRule(cmt, r + 1)) return;
   if(!g_rules[r].sl_rev_chain) return;
   if(g_sl_rev_internal_cancel) return;
   g_rules[r].sl_rev_user_halt = true;
   PrintFormat("[SL-REV] Rule #%d: pending REV dihapus user — chain dihentikan (posisi tetap).", r + 1);
}

void SlReverseOnPositionUpdate(const ulong position_ticket)
{
   if(position_ticket == 0 || !PositionSelectByTicket(position_ticket)) return;
   if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) return;
   string cmt = PositionGetString(POSITION_COMMENT);
   int r = SlReverseParseRuleNo(cmt);
   if(r < 0 || r >= ArraySize(g_rules)) return;
   if(!SlReverseRuleEligible(r) || !g_rules[r].sl_rev_chain || g_rules[r].sl_rev_user_halt) return;
   if(!SlReverseDealCommentMatchesChain(cmt, r, g_rules[r].sl_rev_cycle_id)) return;
   string sym = PositionGetString(POSITION_SYMBOL);
   double sl = PositionGetDouble(POSITION_SL);
   if(sl <= 0.0) return;
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(pt <= 0.0) pt = 0.00001;
   ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
   double open = PositionGetDouble(POSITION_PRICE_OPEN);
   if(SlReverseSlProtectsProfit(ptype, open, sl, pt))
   {
      SlReverseEndChain(r, sym);
      PrintFormat("[SL-REV] Rule #%d: SL di BE/profit — chain diakhiri.", r + 1);
      return;
   }
   if(position_ticket == g_sl_rev_pos_watch_ticket && MathAbs(sl - g_sl_rev_pos_watch_sl) <= pt * 0.5)
      return;
   g_sl_rev_pos_watch_ticket = position_ticket;
   g_sl_rev_pos_watch_sl = sl;
   double tp = PositionGetDouble(POSITION_TP);
   g_rules[r].sl_rev_sl_dist = MathAbs(open - sl);
   if(tp > 0.0)
   {
      if(ptype == POSITION_TYPE_BUY && tp > open)
         g_rules[r].sl_rev_tp_dist = tp - open;
      else if(ptype == POSITION_TYPE_SELL && tp < open)
         g_rules[r].sl_rev_tp_dist = open - tp;
   }
   SlReversePlaceOpposite(r, sym, ptype, sl, g_rules[r].sl_rev_cycle_id);
}

void OnTradeTransaction(const MqlTradeTransaction& trans,
                        const MqlTradeRequest& request,
                        const MqlTradeResult& result)
{
   if(trans.type == TRADE_TRANSACTION_DEAL_ADD && trans.deal > 0)
   {
      SlReverseOnTradeDeal(trans.deal);
      if(HistoryDealSelect(trans.deal))
      {
         long dent = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
         if(dent == DEAL_ENTRY_OUT || dent == DEAL_ENTRY_INOUT)
         {
            long dr = HistoryDealGetInteger(trans.deal, DEAL_REASON);
            if((ulong)HistoryDealGetInteger(trans.deal, DEAL_MAGIC) == InpMagicNumber)
            {
               string dmsg = "";
               string ds = HistoryDealGetString(trans.deal, DEAL_SYMBOL);
               double dp = HistoryDealGetDouble(trans.deal, DEAL_PRICE);
               if(dr == DEAL_REASON_SL) dmsg = StringFormat("[SL HIT] %s @ %.5f", ds, dp);
               else if(dr == DEAL_REASON_TP) dmsg = StringFormat("[TP HIT] %s @ %.5f", ds, dp);
               if(dmsg != "")
               {
                  if(dr == DEAL_REASON_SL) NotifyPushIf(g_push_notify_sl, dmsg);
                  else NotifyPushIf(g_push_notify_tp, dmsg);
                  Print(dmsg);
               }
            }
         }
      }
   }
   if(trans.type == TRADE_TRANSACTION_ORDER_DELETE && trans.order > 0)
      SlReverseOnOrderDelete(trans.order);
   if(trans.type == TRADE_TRANSACTION_ORDER_UPDATE && trans.order > 0)
      DetectedOnMarkerOrderUpdate(trans.order);
   if(trans.type == TRADE_TRANSACTION_POSITION && trans.position > 0)
      SlReverseOnPositionUpdate(trans.position);
   if(trans.type == TRADE_TRANSACTION_ORDER_ADD ||
      trans.type == TRADE_TRANSACTION_ORDER_UPDATE ||
      trans.type == TRADE_TRANSACTION_ORDER_DELETE)
      ProcessDetectedModeEngine();
}


void EnsureGridArrays()
{
   int n = ArraySize(g_rules);
   if(ArraySize(g_grid_rt) != n) ArrayResize(g_grid_rt, n);
   if(ArraySize(g_grid_thrust) != n) ArrayResize(g_grid_thrust, n);
   if(ArraySize(g_grid_bexit) != n) ArrayResize(g_grid_bexit, n);
}

void GridApplyDefaults(AutoTraderRule &rule)
{
   rule.grid_max_layers        = InpGridMaxLayers;
   rule.grid_lot_mult          = InpGridLotMult;
   rule.grid_step_atr_mult     = InpGridStepAtrMult;
   rule.grid_step_expand       = InpGridStepExpand;
   rule.grid_basket_tp_money   = InpGridBasketTpMoney;
   rule.grid_trail_start_money = InpGridTrailStart;
   rule.grid_trail_step_money  = InpGridTrailStep;
   rule.grid_thrust_hold_mult  = InpGridThrustHoldMult;
   rule.grid_emergency_sl_money= InpGridEmergencySl;
   rule.grid_cut_reversal_score= InpGridCutReversal;
   rule.grid_block_layer_score = InpGridBlockLayer;
   rule.grid_allow_counter     = InpGridAllowCounter;
}

void GridResetRuntimeIdx(const int r)
{
   if(r < 0 || r >= ArraySize(g_grid_rt)) return;
   ZeroMemory(g_grid_rt[r]);
   g_grid_thrust[r].Reset();
   g_grid_bexit[r].Reset();
}

bool GridCloseBasket(const int r, const string reason)
{
   if(r < 0 || r >= ArraySize(g_rules)) return false;
   string sym = g_rules[r].symbol;
   ulong cid = g_grid_rt[r].cycle_id;
   const string tag = "MR#" + IntegerToString(r + 1);
   const string gtag = (cid > 0) ? ("G" + IntegerToString((int)cid)) : "";
   bool any = false;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      if(PositionGetString(POSITION_SYMBOL) != sym) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      string cmt = PositionGetString(POSITION_COMMENT);
      if(StringFind(cmt, tag) < 0) continue;
      if(cid > 0 && StringFind(cmt, gtag) < 0) continue;
      if(m_trade.PositionClose(t)) any = true;
   }
   if(any)
      PrintFormat("GRID Rule #%d %s: tutup basket %s", r + 1, sym, reason);
   GridResetRuntimeIdx(r);
   g_grid_rt[r].cooldown_until = TimeCurrent() + PeriodSeconds(g_rules[r].timeframe);
   return any;
}

void ProcessGridBasketForRule(const int r)
{
   if(r < 0 || r >= ArraySize(g_rules)) return;
   if(g_rules[r].signal_mode != SIGNAL_MODE_GRID) return;
   EnsureGridArrays();

   string sym = g_rules[r].symbol;
   if(RuleSymbolIsAll(sym)) return;
   ENUM_TIMEFRAMES tf = g_rules[r].timeframe;
   if(!m_symbol_info.Name(sym)) return;
   m_symbol_info.RefreshRates();
   double ask = m_symbol_info.Ask();
   double bid = m_symbol_info.Bid();

   if(!IsRuleStartGuardReady(g_rules[r])) return;
   if(TimeCurrent() < g_grid_rt[r].cooldown_until) return;

   // thrust update each tick (stub HTF bias 0)
   g_grid_thrust[r].UpdateOnNewBar(sym, tf, 0);
   SThrustSnapshot thrust = g_grid_thrust[r].Snapshot();

   ulong cid = g_grid_rt[r].cycle_id;
   double net = GridBasketNetMoney(sym, InpMagicNumber, r + 1, cid);
   int live_layers = GridCountLayers(sym, InpMagicNumber, r + 1, cid);
   g_grid_rt[r].layers = live_layers;

   g_grid_bexit[r].Configure(g_rules[r].grid_basket_tp_money, g_rules[r].grid_trail_start_money,
                             g_rules[r].grid_trail_step_money, g_rules[r].grid_thrust_hold_mult);
   ENUM_TG_REASON ex_reason = TG_REASON_NONE;
   int cycle_dir = g_grid_rt[r].leg_dir;
   if(cycle_dir == 0 && g_rules[r].direction == TRADE_DIR_BUY) cycle_dir = 1;
   if(cycle_dir == 0 && g_rules[r].direction == TRADE_DIR_SELL) cycle_dir = -1;

   if(live_layers > 0)
   {
      if(g_rules[r].grid_emergency_sl_money > 0.0 && net <= -MathAbs(g_rules[r].grid_emergency_sl_money))
      {
         GridCloseBasket(r, "emergency SL basket");
         return;
      }
      if(thrust.reversal_score >= g_rules[r].grid_cut_reversal_score)
      {
         GridCloseBasket(r, "cut thrust reversing");
         return;
      }
      if(g_grid_bexit[r].Evaluate(net, thrust, cycle_dir, ex_reason))
      {
         GridCloseBasket(r, "basket exit");
         return;
      }
   }

   // --- bound + grace (simplified: reuse bull/bear eligible flags via existing bound state machine done in reversal path is heavy ---
   // ponytail: require price filter pass for leg direction
   bool buy_zone = EvaluatePriceFilter(ask, g_rules[r].bull_price_filter);
   bool sell_zone = EvaluatePriceFilter(bid, g_rules[r].bear_price_filter);

   int open_dir = cycle_dir;
   if(live_layers == 0)
   {
      if(g_rules[r].direction == TRADE_DIR_BUY) open_dir = 1;
      else if(g_rules[r].direction == TRADE_DIR_SELL) open_dir = -1;
      else return;
      if(open_dir > 0 && !buy_zone) return;
      if(open_dir < 0 && !sell_zone) return;
      if(thrust.reversal_score >= g_rules[r].grid_block_layer_score) return;
   }
   else
   {
      if(thrust.reversal_score >= g_rules[r].grid_block_layer_score) return;
      double step = GridStepDist(sym, tf, g_rules[r].grid_step_atr_mult, live_layers, g_rules[r].grid_step_expand);
      if(step <= 0) return;
      if(open_dir > 0 && ask > g_grid_rt[r].last_layer_price - step) return;
      if(open_dir < 0 && bid < g_grid_rt[r].last_layer_price + step) return;
      if(live_layers >= g_rules[r].grid_max_layers) return;
   }

   // delay gate layer 0 only
   if(live_layers == 0)
   {
      bool delay_ok = true;
      if(g_rules[r].delay_is_tf_close)
      {
         datetime bt = (datetime)SeriesInfoInteger(sym, tf, SERIES_LASTBAR_DATE);
         delay_ok = (bt != g_rules[r].last_bull_bar[0]);
      }
      else if(g_rules[r].delay_tf_pct > 0)
      {
         datetime ct = iTime(sym, tf, 0);
         int tf_sec = (int)PeriodSeconds(tf);
         if(tf_sec > 0)
         {
            int elapsed = (int)(TimeCurrent() - ct);
            delay_ok = (elapsed * 100 >= g_rules[r].delay_tf_pct * tf_sec);
         }
      }
      if(!delay_ok) return;
   }

   double lot = (live_layers == 0) ? 0.0 : g_grid_rt[r].next_lot;
   if(live_layers == 0)
   {
      lot = CalculateLotSize(sym, g_rules[r].lot_mode, g_rules[r].lot_value, (open_dir > 0 ? ask : bid), 0.0);
      if(lot <= 0) return;
   }
   else if(lot <= 0) lot = NormalizeLotSize(sym, g_rules[r].lot_value);

   if(live_layers == 0)
   {
      cid = ++g_next_cycle_id;
      g_grid_rt[r].cycle_id = cid;
      g_grid_rt[r].leg_dir = open_dir;
      g_grid_bexit[r].Reset();
   }

   string cmt = StringFormat("MR#%d|G%d|L%d", r + 1, (int)cid, live_layers + 1);
   bool ok = false;
   if(open_dir > 0) ok = m_trade.Buy(lot, sym, ask, 0.0, 0.0, cmt);
   else ok = m_trade.Sell(lot, sym, bid, 0.0, 0.0, cmt);
   if(!ok)
   {
      PrintFormat("GRID Rule #%d open fail err=%d", r + 1, GetLastError());
      return;
   }
   g_grid_rt[r].layers = live_layers + 1;
   g_grid_rt[r].last_layer_price = (open_dir > 0) ? ask : bid;
   g_grid_rt[r].next_lot = NormalizeLotSize(sym, lot * g_rules[r].grid_lot_mult);
   if(live_layers == 0)
   {
      datetime bt = (datetime)SeriesInfoInteger(sym, tf, SERIES_LASTBAR_DATE);
      g_rules[r].last_bull_bar[0] = bt;
   }
   SaveStateToFile();
}

//+------------------------------------------------------------------+
//| Expert tick function (Multi-Rule Realtime Tick Scanning)         |
//+------------------------------------------------------------------+

// audit-v16: standalone rejection kill-switch (min 1R), independent of TRAIL SL/TP toggle
int RuleIndexFromCommentStandalone(const string cmt)
{
   int px = StringFind(cmt, "MR#");
   if(px >= 0)
   {
      string num = "";
      for(int k = px + 3; k < StringLen(cmt); k++)
      {
         ushort ch = StringGetCharacter(cmt, k);
         if(ch < '0' || ch > '9') break;
         num += StringSubstr(cmt, k, 1);
      }
      if(num != "") return (int)StringToInteger(num) - 1;
   }
   if(StringFind(cmt, "R") == 0) return (int)StringToInteger(StringSubstr(cmt, 1)) - 1;
   return -1;
}

void ProcessStandaloneRejectKillSwitch()
{
   int sz = ArraySize(g_tracking_list);
   for(int i = sz - 1; i >= 0; i--)
   {
      if(!g_tracking_list[i].active) continue;
      ulong tkt = g_tracking_list[i].ticket;
      if(!m_position.SelectByTicket(tkt)) continue;
      if(g_tracking_list[i].enable_trail_sltp) continue;
      string sym = m_position.Symbol();
      ENUM_TIMEFRAMES tf = g_tracking_list[i].timeframe;
      ENUM_POSITION_TYPE ptype = m_position.PositionType();
      double open_p = m_position.PriceOpen();
      if(!m_symbol_info.Name(sym)) continue;
      m_symbol_info.RefreshRates();
      double spread = m_symbol_info.Ask() - m_symbol_info.Bid();
      double bid = m_symbol_info.Bid();
      double ask = m_symbol_info.Ask();
      int r = RuleIndexFromCommentStandalone(m_position.Comment());
      if(r < 0 || r >= ArraySize(g_rules) || !g_rules[r].enable_standalone_reject_ks) continue;
      if(!TrackingProfitAtLeast1R(i, open_p, ptype, bid, ask)) continue;
      datetime cur_bar_0 = (datetime)SeriesInfoInteger(sym, tf, SERIES_LASTBAR_DATE);
      if(g_tracking_list[i].last_killswitch_bar_time == cur_bar_0) continue;
      double curr_tr = GetEWMA_TR(sym, AtrBaseTF(tf), InpEWMABars, InpEWMALambda);
      if(curr_tr <= 0) curr_tr = g_tracking_list[i].initial_ewma_tr;
      double b1_open = iOpen(sym, tf, 1), b1_close = iClose(sym, tf, 1), b1_high = iHigh(sym, tf, 1), b1_low = iLow(sym, tf, 1);
      double b1_body = MathAbs(b1_close - b1_open);
      double pip_sz = GetSmartPipSize(sym); if(pip_sz <= 0) pip_sz = _Point;
      bool fire = false;
      string krs = "";
      if(ptype == POSITION_TYPE_BUY)
      {
         double us = b1_high - MathMax(b1_open, b1_close);
         if(us >= curr_tr * 0.5 && (us >= b1_body * 2.0 || b1_close < b1_open) && bid > open_p + spread) { fire = true; krs = "bear wick"; }
      }
      else if(ptype == POSITION_TYPE_SELL)
      {
         double ls = MathMin(b1_open, b1_close) - b1_low;
         if(ls >= curr_tr * 0.5 && (ls >= b1_body * 2.0 || b1_close > b1_open) && ask < open_p - spread) { fire = true; krs = "bull wick"; }
      }
      g_tracking_list[i].last_killswitch_bar_time = cur_bar_0;
      if(fire && m_trade.PositionClose(tkt))
      {
         string msg = StringFormat("[REJ KS STANDALONE] %s #%d %s | %s", sym, tkt, (ptype==POSITION_TYPE_BUY?"BUY":"SELL"), krs);
         NotifyPushIf(true, msg); Print(msg);
      }
   }
}

void OnTick()
{
   ProcessDetectedModeEngine();
   if(!g_master_power_enabled) return;
   AdoptOpenEAPositions();
   ProcessPartialClose();
   ProcessStandaloneRejectKillSwitch();
   ProcessAutoTrailSLTP();
   
   if(ArraySize(g_rules) == 0) return;
   
   for(int r = 0; r < ArraySize(g_rules); r++)
   {
      if(r >= ArraySize(g_rules)) break;
      if(!g_rules[r].active) continue;
      if(IsDetectedParentRule(r)) continue;
      if(g_rules[r].signal_mode == SIGNAL_MODE_GRID)
      {
         ProcessGridBasketForRule(r);
         continue;
      }

      if(IsDetectedChildRule(r))
      {
         int pidx = g_rules[r].detected_parent_idx;
         if(pidx < 0 || pidx >= ArraySize(g_rules) || !g_rules[pidx].active) continue;
      }
      
      // Evaluate completed sequential cycle (Multi-TP net profit) before any entry checks
      EvaluateClosedSeqCycle(r);
      
      // Check max orders limit (e.g. max_orders = 1 means 1x open then paused)
      if(g_rules[r].signal_mode != SIGNAL_MODE_GRID && g_rules[r].max_orders > 0 && g_rules[r].orders_opened_count >= g_rules[r].max_orders)
      {
         if(g_rules[r].active)
         {
            g_rules[r].active = false; // Auto pause
            SaveStateToFile();
            UpdateDashboardUI();
            PrintFormat("Auto Trader Rule #%d (%s) auto-paused: reached max orders limit (%d)", r + 1, g_rules[r].symbol, g_rules[r].max_orders);
         }
         continue;
      }
      
      string sym = g_rules[r].symbol;
      if(RuleSymbolIsAll(sym)) continue;
      ENUM_TIMEFRAMES tf = g_rules[r].timeframe;
      
      if(!m_symbol_info.Name(sym)) continue;
      m_symbol_info.RefreshRates();
      
      double ask = m_symbol_info.Ask();
      double bid = m_symbol_info.Bid();
      double spread = ask - bid;
      int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      
      ENUM_TIMEFRAMES cand_tf[];
      int cand_total = CandidateTFs(tf, g_rules[r].allow_m1_fallback, cand_tf);
      
      // ===================================================================
      // REALTIME ENTRY GATES + CLEAN-SLATE RESET WHEN BLOCKED
      // 1. Start Guard (Timer 01:00 default or WIB Clock)
      // 2. Continuation OFF: blocked while ANY EA position is open on symbol
      // 3. Continuation ON: blocked unless ALL open EA positions on symbol have SL at Break-Even
      // While blocked, reset price bound grace & sync TF Close bar markers so NO stale
      // condition from prior entries or locked periods can trigger once unblocked.
      // ===================================================================
      bool blocked_start_guard = !IsRuleStartGuardReady(g_rules[r]);
      bool blocked_seq_open    = (!g_rules[r].continuation_mode && CountOpenPositions(g_rules[r].symbol) > 0);
      bool blocked_cont_be     = (ContinuationRequiresBE(g_rules[r]) && CountOpenPositions(g_rules[r].symbol) > 0 && !AreAllOpenPositionsAtBE(g_rules[r].symbol));
      
      if(blocked_start_guard || blocked_seq_open || blocked_cont_be)
      {
         ResetRuleRealtimeState(r, cand_tf, cand_total);
         g_rules[r].was_entry_blocked = true;
         continue;
      }
      if(g_rules[r].was_entry_blocked)
      {
         g_rules[r].was_entry_blocked = false;
      }
      
      // Realtime ATR 50%: basis = own TF, except M1 which uses M5 candles
      ENUM_TIMEFRAMES atr_tf = AtrBaseTF(tf);
      double atr_50 = CalculateATR50(sym, atr_tf, InpATRPeriod);
      if(atr_50 <= 0) continue;
      
      // ===================================================================
      // PRICE BOUND (WITH 1.5x TF GRACE) & POST-LOSS FIXED SL LOCK
      // ===================================================================
      // Toleransi 1.5x TF:
      // - Harus pernah masuk zona bound terlebih dahulu (entered_time > 0).
      // - Saat keluar dari bound, exit_time dicatat dan memberi toleransi 1.5x TF durasi.
      // - Jika Continuation OFF dan arah tersebut pasca-loss (buy_loss_lock / sell_loss_lock):
      //   aturan 1.5x TF TIDAK berlaku; wajib patuh Price Bound realtime DAN
      //   entry < last_loss_sl (BUY) / entry > last_loss_sl (SELL) secara fixed tanpa toleransi.
      datetime now_time = TimeCurrent();
      int rule_tf_sec   = PeriodSeconds(tf);
      int grace_period  = (int)(1.5 * rule_tf_sec);
      
      bool buy_blocked_by_opp_sell = (g_rules[r].continuation_mode && CountOpenPositions(sym, POSITION_TYPE_SELL) > 0);
      bool buy_post_loss_active    = (!g_rules[r].continuation_mode && g_rules[r].buy_loss_lock && g_rules[r].buy_last_loss_sl > 0.0);
      
      bool bull_bound_now = EvaluatePriceFilter(ask, g_rules[r].bull_price_filter);
      bool bull_bound_eligible = false;
      if(buy_blocked_by_opp_sell)
      {
         g_rules[r].bull_bound_entered_time = 0;
         g_rules[r].bull_bound_exit_time    = 0;
         for(int c = 0; c < cand_total && c < 2; c++)
         {
            datetime bt = (datetime)SeriesInfoInteger(sym, cand_tf[c], SERIES_LASTBAR_DATE);
            if(bt > 0) g_rules[r].bull_last_checked_bar[c] = bt;
         }
         bull_bound_eligible = false;
      }
      else if(buy_post_loss_active)
      {
         // Post-loss fixed rule: NO 1.5x TF grace, must obey Price Bound realtime AND Ask < buy_last_loss_sl
         g_rules[r].bull_bound_entered_time = 0;
         g_rules[r].bull_bound_exit_time    = 0;
         bull_bound_eligible = (bull_bound_now && ask < g_rules[r].buy_last_loss_sl);
      }
      else if(g_rules[r].bull_price_filter == "" || g_rules[r].bull_price_filter == "ALL" || g_rules[r].bull_price_filter == "BEBAS")
      {
         bull_bound_eligible = true;
      }
      else
      {
         if(bull_bound_now)
         {
            g_rules[r].bull_bound_entered_time = now_time;
            g_rules[r].bull_bound_exit_time    = 0; // Reset exit timer while inside
            bull_bound_eligible = true;
         }
         else
         {
            // Currently outside: check if previously entered and still within 1.5x TF grace
            if(g_rules[r].bull_bound_entered_time > 0)
            {
               if(g_rules[r].bull_bound_exit_time == 0)
                  g_rules[r].bull_bound_exit_time = now_time;
               
               if((now_time - g_rules[r].bull_bound_exit_time) <= grace_period)
                  bull_bound_eligible = true;
               else
                  g_rules[r].bull_bound_entered_time = 0; // Grace expired, must re-enter
            }
         }
      }
      
      bool sell_blocked_by_opp_buy = (g_rules[r].continuation_mode && CountOpenPositions(sym, POSITION_TYPE_BUY) > 0);
      bool sell_post_loss_active   = (!g_rules[r].continuation_mode && g_rules[r].sell_loss_lock && g_rules[r].sell_last_loss_sl > 0.0);
      
      bool bear_bound_now = EvaluatePriceFilter(bid, g_rules[r].bear_price_filter);
      bool bear_bound_eligible = false;
      if(sell_blocked_by_opp_buy)
      {
         g_rules[r].bear_bound_entered_time = 0;
         g_rules[r].bear_bound_exit_time    = 0;
         for(int c = 0; c < cand_total && c < 2; c++)
         {
            datetime bt = (datetime)SeriesInfoInteger(sym, cand_tf[c], SERIES_LASTBAR_DATE);
            if(bt > 0) g_rules[r].bear_last_checked_bar[c] = bt;
         }
         bear_bound_eligible = false;
      }
      else if(sell_post_loss_active)
      {
         // Post-loss fixed rule: NO 1.5x TF grace, must obey Price Bound realtime AND Bid > sell_last_loss_sl
         g_rules[r].bear_bound_entered_time = 0;
         g_rules[r].bear_bound_exit_time    = 0;
         bear_bound_eligible = (bear_bound_now && bid > g_rules[r].sell_last_loss_sl);
      }
      else if(g_rules[r].bear_price_filter == "" || g_rules[r].bear_price_filter == "ALL" || g_rules[r].bear_price_filter == "BEBAS")
      {
         bear_bound_eligible = true;
      }
      else
      {
         if(bear_bound_now)
         {
            g_rules[r].bear_bound_entered_time = now_time;
            g_rules[r].bear_bound_exit_time    = 0;
            bear_bound_eligible = true;
         }
         else
         {
            if(g_rules[r].bear_bound_entered_time > 0)
            {
               if(g_rules[r].bear_bound_exit_time == 0)
                  g_rules[r].bear_bound_exit_time = now_time;
               
               if((now_time - g_rules[r].bear_bound_exit_time) <= grace_period)
                  bear_bound_eligible = true;
               else
                  g_rules[r].bear_bound_entered_time = 0;
            }
         }
      }
      
      bool buy_bd_instant_gate = (g_rules[r].sig_bound_repeat
         && g_rules[r].br_buy_kali >= 2.0
         && bull_bound_now
         && BoundRepeatFilterUsable(g_rules[r].bull_price_filter));
      bool sell_bd_instant_gate = (g_rules[r].sig_bound_repeat
         && g_rules[r].br_sell_kali >= 2.0
         && bear_bound_now
         && BoundRepeatFilterUsable(g_rules[r].bear_price_filter));

      // A. CHECK BUY REVERSAL SIGNALS
      if((g_rules[r].direction == TRADE_DIR_BOTH || g_rules[r].direction == TRADE_DIR_BUY) && (bull_bound_eligible || buy_bd_instant_gate))
      {
         for(int c = 0; c < cand_total; c++)
         {
            if(g_rules[r].signal_mode != SIGNAL_MODE_GRID && g_rules[r].max_orders > 0 && g_rules[r].orders_opened_count >= g_rules[r].max_orders)
               break;
            // Continuation gate for BUY: blocked if any SELL position is open; or if non-continuation and ANY position open; or if continuation ON and any open position not at BE
            if(!g_rules[r].continuation_mode && CountOpenPositions(sym) > 0)
               break;
            if(g_rules[r].continuation_mode && CountOpenPositions(sym, POSITION_TYPE_SELL) > 0)
               break;
            if(ContinuationRequiresBE(g_rules[r]) && CountOpenPositions(sym) > 0 && !AreAllOpenPositionsAtBE(sym))
               break;
            
            ENUM_TIMEFRAMES sig_tf = cand_tf[c];
            int sig_tf_sec = PeriodSeconds(sig_tf);
            double broken_level = 0.0;
            double cur_price = 0.0;
            double atr_dummy = 0.0;
            
            datetime cur_bar_open_time = (datetime)SeriesInfoInteger(sym, sig_tf, SERIES_LASTBAR_DATE);
            int slot = (c == 0) ? 0 : 1;
            
            int shift_to_check = 0;
            bool delay_gate_ok = false;
            
            if(g_rules[r].delay_is_tf_close)
            {
               shift_to_check = 1;
               if(g_rules[r].sig_stoch_ha && !IsStochReady(sym, sig_tf, shift_to_check))
                  continue; // Do not consume bull_last_checked_bar before Stochastic thread finishes calculating
               datetime prev_chk = g_rules[r].bull_last_checked_bar[slot];
               if(prev_chk != cur_bar_open_time)
               {
                  g_rules[r].bull_last_checked_bar[slot] = cur_bar_open_time;
                  if(prev_chk != 0) delay_gate_ok = true;
               }
            }
            else
            {
               shift_to_check = 0;
               // % TF Progress Gate (Skenario A)
               // Lilin harus sudah berjalan minimal delay_tf_pct% dari durasinya
               int candle_age = (int)(now_time - cur_bar_open_time);
               if(candle_age < 0) candle_age = 0;
               double age_pct = ((double)candle_age / (double)sig_tf_sec) * 100.0;
               int req_pct = g_rules[r].delay_tf_pct;
               if(req_pct < 0) req_pct = 0;
               if(req_pct > 99) req_pct = 99;
               
               if(age_pct >= req_pct && g_rules[r].last_bull_bar[slot] != cur_bar_open_time)
                  delay_gate_ok = true;
            }
            
            if(g_rules[r].sig_bound_repeat && delay_gate_ok && c == 0)
            {
               double br_c = 0.0;
               bool use_ha = (g_rules[r].signal_mode == SIGNAL_MODE_COMBO);
               int br_shift = g_rules[r].delay_is_tf_close ? 1 : 0;
               datetime br_bar = g_rules[r].delay_is_tf_close
                                 ? (datetime)(cur_bar_open_time - sig_tf_sec)
                                 : cur_bar_open_time;
               if(BoundRepeatBarClosePrice(sym, sig_tf, br_shift, use_ha, br_c))
                  BoundRepeatOnClose(r, true, br_c, br_bar);
            }
            
            if(!delay_gate_ok) continue;
            
            // Check Individual Signals for BUY
            bool buy_eng_valid   = false;
            double eng_sl_level  = 0.0;
            if(g_rules[r].sig_engulfing)
            {
               double eng_broken = 0.0;
               if(IsStrongBullishEngulfingBreak(sym, sig_tf, shift_to_check, atr_dummy, eng_broken, cur_price))
               {
                  buy_eng_valid = true;
                  eng_sl_level  = ComputeStopLossPrice(sym, sig_tf, POSITION_TYPE_BUY, eng_broken, ask, spread, digits, g_rules[r].sl_mode, g_rules[r].sl_value, g_rules[r].sl_target_buy, g_rules[r].sl_target_sell, r);
               }
            }
            
            bool buy_hmr_valid  = false;
            double hmr_sl_level = 0.0;
            if(g_rules[r].sig_hammer_ss)
            {
               double hmr_low = 0.0;
               if(IsStrongHammer(sym, sig_tf, shift_to_check, hmr_low, cur_price))
               {
                  buy_hmr_valid = true;
                  hmr_sl_level  = ComputeStopLossPrice(sym, sig_tf, POSITION_TYPE_BUY, hmr_low, ask, spread, digits, g_rules[r].sl_mode, g_rules[r].sl_value, g_rules[r].sl_target_buy, g_rules[r].sl_target_sell, r);
               }
            }
            
            bool buy_stoch_valid = false;
            if(g_rules[r].sig_stoch_ha)
            {
               if(CheckStochHA(sym, sig_tf, shift_to_check, true))
                  buy_stoch_valid = true;
            }
            
            // Evaluate Execution Mode: ANY (OR) vs COMBO (Dual Confirmation)
            bool trigger_buy = false;
            string sig_name = "";
            double chosen_sl = 0.0;
            
            if(g_rules[r].signal_mode == SIGNAL_MODE_COMBO)
            {
               // COMBO: Konfirmasi ganda berbasis pasangan wajib dengan STOCH+HA
               // Paket 1: ENG & STOCH+HA
               // Paket 2: HAMMER & STOCH+HA
               // Jika kedua paket aktif, menerima mana saja yang terbentuk duluan (or keduanya)
               bool p1_ok = (g_rules[r].sig_engulfing && buy_eng_valid && buy_stoch_valid);
               bool p2_ok = (g_rules[r].sig_hammer_ss && buy_hmr_valid && buy_stoch_valid);
               bool p3_ok = (g_rules[r].sig_bound_repeat && buy_bd_instant_gate);
               
               if(p1_ok)
               {
                  trigger_buy = true;
                  sig_name    = "COMBO: [ENG & STOCH+HA]";
                  chosen_sl   = eng_sl_level;
               }
               else if(p2_ok)
               {
                  trigger_buy = true;
                  sig_name    = "COMBO: [HAMMER & STOCH+HA]";
                  chosen_sl   = hmr_sl_level;
               }
               else if(p3_ok)
               {
                  trigger_buy = true;
                  sig_name    = "COMBO: BDx2+HA";
                  double dummy_anchor = ask - (atr_50 * 2.0);
                  chosen_sl   = ComputeStopLossPrice(sym, sig_tf, POSITION_TYPE_BUY, dummy_anchor, ask, spread, digits, g_rules[r].sl_mode, g_rules[r].sl_value, g_rules[r].sl_target_buy, g_rules[r].sl_target_sell, r);
               }
            }
            else
            {
               // ANY (OR): Salah satu sinyal aktif terpenuhi
               if(g_rules[r].sig_engulfing && buy_eng_valid)
               {
                  trigger_buy = true;
                  sig_name    = "Strong Bullish Engulfing";
                  chosen_sl   = eng_sl_level;
               }
               else if(g_rules[r].sig_hammer_ss && buy_hmr_valid)
               {
                  trigger_buy = true;
                  sig_name    = "Strong Hammer Reversal";
                  chosen_sl   = hmr_sl_level;
               }
               else if(g_rules[r].sig_stoch_ha && buy_stoch_valid)
               {
                  trigger_buy = true;
                  sig_name    = "Stochastic + Heikin Ashi Buy";
                  double dummy_anchor = ask - (atr_50 * 2.0);
                  chosen_sl   = ComputeStopLossPrice(sym, sig_tf, POSITION_TYPE_BUY, dummy_anchor, ask, spread, digits, g_rules[r].sl_mode, g_rules[r].sl_value, g_rules[r].sl_target_buy, g_rules[r].sl_target_sell, r);
               }
               else if(buy_bd_instant_gate)
               {
                  trigger_buy = true;
                  sig_name    = "BDx2";
                  double dummy_anchor = ask - (atr_50 * 2.0);
                  chosen_sl   = ComputeStopLossPrice(sym, sig_tf, POSITION_TYPE_BUY, dummy_anchor, ask, spread, digits, g_rules[r].sl_mode, g_rules[r].sl_value, g_rules[r].sl_target_buy, g_rules[r].sl_target_sell, r);
               }
            }
            
            if(!trigger_buy) continue;
            
            g_rules[r].last_bull_bar[slot] = cur_bar_open_time;
            
            datetime sig_bar_time = g_rules[r].delay_is_tf_close
                                    ? (datetime)(cur_bar_open_time - sig_tf_sec)
                                    : cur_bar_open_time;
            double sl_price = chosen_sl;
            double sl_dist  = ask - sl_price;
            if(sl_dist <= 0) continue;
            
            // Net RR Spread Compensation / TP Target Calculation:
            double tp_price = ComputeTakeProfitPrice(sym, sig_tf, POSITION_TYPE_BUY, ask, sl_price, spread, digits, g_rules[r].tp_mode, g_rules[r].risk_reward_ratio, g_rules[r].tp_target_buy, g_rules[r].tp_target_sell, r);
            sl_price = NormalizeDouble(sl_price, digits);
            tp_price = NormalizeDouble(tp_price, digits);
            double lots = CalculateLotSize(sym, g_rules[r].lot_mode, g_rules[r].lot_value, ask, sl_price);
            
            int mult = g_rules[r].entry_multiplier;
            if(mult <= 0) mult = 1;
            int mtp = g_rules[r].multi_tp;
            if(mtp <= 0) mtp = 1;
            if(mtp > 16) mtp = 16;
            
            int   plan_cnt = 0;
            double plan_tp[16];
            double plan_lot[16];
            int   plan_ent[16];
            
            if(mtp > 1 && mult >= mtp)
            {
               int base_n = mult / mtp;
               int rem_n = mult % mtp;
               for(int t = 1; t <= mtp; t++)
               {
                  int cnt = base_n + ((t <= rem_n) ? 1 : 0);
                  if(cnt <= 0) continue;
                  if(g_rules[r].tp_mode == TP_MODE_TARGET)
                  {
                     if(tp_price <= 0) plan_tp[plan_cnt] = 0.0;
                     else
                     {
                        double tp_dist = tp_price - ask;
                        plan_tp[plan_cnt] = (t == mtp) ? tp_price : NormalizeDouble(ask + (tp_dist * (double)t / (double)mtp), digits);
                     }
                  }
                  else
                  {
                     plan_tp[plan_cnt] = NormalizeDouble(ask + (sl_dist * g_rules[r].risk_reward_ratio * (double)t) + spread, digits);
                  }
                  plan_lot[plan_cnt] = lots;
                  plan_ent[plan_cnt] = cnt;
                  plan_cnt++;
               }
            }
            else if(mtp > 1)
            {
               double pool = lots * (double)mult;
               double per = NormalizeLotSize(sym, pool / (double)mtp);
               for(int t = 1; t <= mtp; t++)
               {
                  if(g_rules[r].tp_mode == TP_MODE_TARGET)
                  {
                     if(tp_price <= 0) plan_tp[plan_cnt] = 0.0;
                     else
                     {
                        double tp_dist = tp_price - ask;
                        plan_tp[plan_cnt] = (t == mtp) ? tp_price : NormalizeDouble(ask + (tp_dist * (double)t / (double)mtp), digits);
                     }
                  }
                  else
                  {
                     plan_tp[plan_cnt] = NormalizeDouble(ask + (sl_dist * g_rules[r].risk_reward_ratio * (double)t) + spread, digits);
                  }
                  plan_lot[plan_cnt] = per;
                  plan_ent[plan_cnt] = 1;
                  plan_cnt++;
               }
            }
            else
            {
               plan_tp[0] = tp_price;
               plan_lot[0] = lots;
               plan_ent[0] = mult;
               plan_cnt = 1;
            }
            
            double unscaled_lot[16];
            for(int u = 0; u < plan_cnt; u++) unscaled_lot[u] = NormalizeLotSize(sym, plan_lot[u]);
            ScaleMultiOrderLotsForMargin(sym, ORDER_TYPE_BUY, ask, plan_lot, plan_ent, plan_cnt);
            
            double pip_sz = GetSmartPipSize(sym);
            if(pip_sz <= 0) pip_sz = _Point;
            double sl_pips = (pip_sz > 0) ? MathAbs(ask - sl_price) / pip_sz : 0.0;
            string sig_short = GetShortSignalCode(sig_name);
            
            ulong entry_cycle_id = ++g_next_cycle_id;
            ulong opened_tickets[16];
            int opened = 0;
            double opened_lot_sum = 0.0;
            int m_ord = 0;
            for(int p = 0; p < plan_cnt; p++)
            {
               double cur_tp = plan_tp[p];
               double tp_pips = (cur_tp > 0 && pip_sz > 0) ? MathAbs(cur_tp - ask) / pip_sz : 0.0;
               double effective_rr = g_rules[r].risk_reward_ratio * (double)(p + 1);

               for(int e = 0; e < plan_ent[p]; e++)
               {
                  int m = m_ord;
                  m_ord++;
                  double orig_plan_lot = NormalizeLotSize(sym, plan_lot[p]);
                  double cur_lot = GetMaxAffordableLot(sym, ORDER_TYPE_BUY, ask, orig_plan_lot);
                  double notify_req_lot = unscaled_lot[p];
                  string order_comment = FormatEntryBrokerComment(r + 1, sig_short, p + 1, plan_cnt, g_rules[r].sl_mode, sl_pips, g_rules[r].tp_mode, effective_rr, tp_pips);
                  
                  bool trade_ok = m_trade.Buy(cur_lot, sym, ask, sl_price, cur_tp, order_comment);
                  if(!trade_ok && (m_trade.ResultRetcode() == TRADE_RETCODE_NO_MONEY || m_trade.ResultRetcode() == TRADE_RETCODE_LIMIT_VOLUME))
                  {
                     double min_l  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
                     double step_l = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
                     if(min_l <= 0)  min_l  = 0.01;
                     if(step_l <= 0) step_l = 0.01;
                     double hi_lot = cur_lot;
                     for(int attempt = 0; attempt < 12; attempt++)
                     {
                        double retry_lot = GetMaxAffordableLot(sym, ORDER_TYPE_BUY, ask, NormalizeLotSize(sym, hi_lot - step_l));
                        if(retry_lot >= hi_lot)
                        {
                           double half_step = MathMax(step_l, (hi_lot - min_l) * 0.5);
                           retry_lot = NormalizeLotSize(sym, hi_lot - half_step);
                        }
                        if(retry_lot < min_l || retry_lot >= hi_lot) break;
                        
                        cur_lot = retry_lot;
                        hi_lot  = retry_lot;
                        trade_ok = m_trade.Buy(cur_lot, sym, ask, sl_price, cur_tp, order_comment);
                        if(trade_ok) break;
                        if(m_trade.ResultRetcode() != TRADE_RETCODE_NO_MONEY && m_trade.ResultRetcode() != TRADE_RETCODE_LIMIT_VOLUME) break;
                     }
                  }
                  
                  if(trade_ok)
                  {
                     ulong ord_tkt  = m_trade.ResultOrder();
                     ulong deal_tkt = m_trade.ResultDeal();
                     ulong pos_tkt  = ResolvePositionTicket(ord_tkt, deal_tkt, sym);
                     ulong final_tkt = (pos_tkt > 0 ? pos_tkt : ord_tkt);
                     if(opened < 16) opened_tickets[opened] = final_tkt;
                     opened++;
                     opened_lot_sum += cur_lot;
                     
                     double atr100 = atr_50 * 2.0;
                     if(g_rules[r].enable_trail || g_rules[r].enable_partial)
                        RegisterPositionTracking(final_tkt, sym, tf, atr100, ask, cur_tp, g_rules[r].trail_max_dist, g_rules[r].atr_multiplier, g_rules[r].trail_be_rem_dist_pct, g_rules[r].trail_ext_rem_dist_pct, g_rules[r].be_mode, g_rules[r].trail_be_profit_mult, entry_cycle_id, (g_rules[r].enable_trail_be || g_rules[r].enable_trail_sltp), g_rules[r].enable_trail_be, g_rules[r].enable_trail_sltp, g_rules[r].enable_partial, g_rules[r].partial_mode, g_rules[r].partial_value);
                     
                     string msg = FormatEntryNotificationMsg("BUY", sym, sig_tf, r + 1, sig_short, p + 1, plan_cnt, final_tkt, cur_lot, ask, sl_price, sl_pips, g_rules[r].sl_mode, cur_tp, tp_pips, g_rules[r].tp_mode, effective_rr, sig_bar_time, notify_req_lot);
                     NotifyPushIf(g_push_notify_open, msg);
                     Print(msg);
                  }
                  else
                  {
                     PrintFormat("[BUY FAILED] %s: Error %d (%s) | Lot: %.3f | Ask: %.5f | SL: %.5f | TP: %.5f",
                                 sym, m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription(),
                                 cur_lot, ask, sl_price, cur_tp);
                  }
               }
            }
            
            if(opened > 0)
            {
               if(!g_rules[r].continuation_mode)
               {
                  g_rules[r].seq_cycle_active     = true;
                  g_rules[r].seq_cycle_dir        = POSITION_TYPE_BUY;
                  g_rules[r].seq_cycle_sl         = sl_price;
                  g_rules[r].seq_cycle_ticket_cnt = MathMin(opened, 16);
                  for(int tk = 0; tk < g_rules[r].seq_cycle_ticket_cnt; tk++)
                     g_rules[r].seq_cycle_tickets[tk] = opened_tickets[tk];
               }
               // Clear bound grace timers so subsequent entries must pass conditions realtime
               g_rules[r].bull_bound_entered_time = 0;
               g_rules[r].bull_bound_exit_time    = 0;
               g_rules[r].bear_bound_entered_time = 0;
               g_rules[r].bear_bound_exit_time    = 0;
               if(StringFind(sig_name, "BDx2") >= 0 || StringFind(sig_name, "Bound Repeat") >= 0)
                  BoundRepeatResetCounters(g_rules[r]);
               
               g_rules[r].orders_opened_count++;
               DetectedOnChildSignalEntry(r);
               SlReverseTryPlaceAfterEntry(r, sym, POSITION_TYPE_BUY, sl_price, ask, opened_lot_sum, tp_price, entry_cycle_id);
               if(g_rules[r].signal_mode != SIGNAL_MODE_GRID && g_rules[r].max_orders > 0 && g_rules[r].orders_opened_count >= g_rules[r].max_orders)
               {
                  g_rules[r].active = false;
                  PrintFormat("Auto Trader Rule #%d (%s) auto-paused immediately: reached max orders limit (%d)", r + 1, g_rules[r].symbol, g_rules[r].max_orders);
               }
               SaveStateToFile();
               UpdateDashboardUI();
            }
         }
      }
      
      // B. CHECK SELL REVERSAL SIGNALS
      if((g_rules[r].direction == TRADE_DIR_BOTH || g_rules[r].direction == TRADE_DIR_SELL) && (bear_bound_eligible || sell_bd_instant_gate))
      {
         for(int c = 0; c < cand_total; c++)
         {
            if(g_rules[r].signal_mode != SIGNAL_MODE_GRID && g_rules[r].max_orders > 0 && g_rules[r].orders_opened_count >= g_rules[r].max_orders)
               break;
            // Continuation gate for SELL: blocked if any BUY position is open; or if non-continuation and ANY position open; or if continuation ON and any open position not at BE
            if(!g_rules[r].continuation_mode && CountOpenPositions(sym) > 0)
               break;
            if(g_rules[r].continuation_mode && CountOpenPositions(sym, POSITION_TYPE_BUY) > 0)
               break;
            if(ContinuationRequiresBE(g_rules[r]) && CountOpenPositions(sym) > 0 && !AreAllOpenPositionsAtBE(sym))
               break;
            
            ENUM_TIMEFRAMES sig_tf = cand_tf[c];
            int sig_tf_sec = PeriodSeconds(sig_tf);
            double broken_level = 0.0;
            double cur_price = 0.0;
            double atr_dummy = 0.0;
            
            datetime cur_bar_open_time = (datetime)SeriesInfoInteger(sym, sig_tf, SERIES_LASTBAR_DATE);
            int slot = (c == 0) ? 0 : 1;
            
            int shift_to_check = 0;
            bool delay_gate_ok = false;
            
            if(g_rules[r].delay_is_tf_close)
            {
               shift_to_check = 1;
               if(g_rules[r].sig_stoch_ha && !IsStochReady(sym, sig_tf, shift_to_check))
                  continue; // Do not consume bear_last_checked_bar before Stochastic thread finishes calculating
               datetime prev_chk = g_rules[r].bear_last_checked_bar[slot];
               if(prev_chk != cur_bar_open_time)
               {
                  g_rules[r].bear_last_checked_bar[slot] = cur_bar_open_time;
                  if(prev_chk != 0) delay_gate_ok = true;
               }
            }
            else
            {
               shift_to_check = 0;
               int candle_age = (int)(now_time - cur_bar_open_time);
               if(candle_age < 0) candle_age = 0;
               double age_pct = ((double)candle_age / (double)sig_tf_sec) * 100.0;
               int req_pct = g_rules[r].delay_tf_pct;
               if(req_pct < 0) req_pct = 0;
               if(req_pct > 99) req_pct = 99;
               
               if(age_pct >= req_pct && g_rules[r].last_bear_bar[slot] != cur_bar_open_time)
                  delay_gate_ok = true;
            }
            
            if(g_rules[r].sig_bound_repeat && delay_gate_ok && c == 0)
            {
               double br_c = 0.0;
               bool use_ha = (g_rules[r].signal_mode == SIGNAL_MODE_COMBO);
               int br_shift = g_rules[r].delay_is_tf_close ? 1 : 0;
               datetime br_bar = g_rules[r].delay_is_tf_close
                                 ? (datetime)(cur_bar_open_time - sig_tf_sec)
                                 : cur_bar_open_time;
               if(BoundRepeatBarClosePrice(sym, sig_tf, br_shift, use_ha, br_c))
                  BoundRepeatOnClose(r, false, br_c, br_bar);
            }
            
            if(!delay_gate_ok) continue;
            
            // Check Individual Signals for SELL
            bool sell_eng_valid   = false;
            double eng_sl_level   = 0.0;
            if(g_rules[r].sig_engulfing)
            {
               double eng_broken = 0.0;
               if(IsStrongBearishEngulfingBreak(sym, sig_tf, shift_to_check, atr_dummy, eng_broken, cur_price))
               {
                  sell_eng_valid = true;
                  eng_sl_level   = ComputeStopLossPrice(sym, sig_tf, POSITION_TYPE_SELL, eng_broken, bid, spread, digits, g_rules[r].sl_mode, g_rules[r].sl_value, g_rules[r].sl_target_buy, g_rules[r].sl_target_sell, r);
               }
            }
            
            bool sell_ss_valid   = false;
            double ss_sl_level   = 0.0;
            if(g_rules[r].sig_hammer_ss)
            {
               double ss_high = 0.0;
               if(IsStrongShootingStar(sym, sig_tf, shift_to_check, ss_high, cur_price))
               {
                  sell_ss_valid = true;
                  ss_sl_level   = ComputeStopLossPrice(sym, sig_tf, POSITION_TYPE_SELL, ss_high, bid, spread, digits, g_rules[r].sl_mode, g_rules[r].sl_value, g_rules[r].sl_target_buy, g_rules[r].sl_target_sell, r);
               }
            }
            
            bool sell_stoch_valid = false;
            if(g_rules[r].sig_stoch_ha)
            {
               if(CheckStochHA(sym, sig_tf, shift_to_check, false))
                  sell_stoch_valid = true;
            }
            
            // Evaluate Execution Mode: ANY (OR) vs COMBO (AND)
            bool trigger_sell = false;
            string sig_name   = "";
            double chosen_sl  = 0.0;
            
            if(g_rules[r].signal_mode == SIGNAL_MODE_COMBO)
            {
               // COMBO: Konfirmasi ganda berbasis pasangan wajib dengan STOCH+HA
               // Paket 1: ENG & STOCH+HA
               // Paket 2: SHOOTING & STOCH+HA
               // Jika kedua paket aktif, menerima mana saja yang terbentuk duluan (or keduanya)
               bool p1_ok = (g_rules[r].sig_engulfing && sell_eng_valid && sell_stoch_valid);
               bool p2_ok = (g_rules[r].sig_hammer_ss && sell_ss_valid  && sell_stoch_valid);
               bool p3_ok = (g_rules[r].sig_bound_repeat && sell_bd_instant_gate);
               
               if(p1_ok)
               {
                  trigger_sell = true;
                  sig_name     = "COMBO: [ENG & STOCH+HA]";
                  chosen_sl    = eng_sl_level;
               }
               else if(p2_ok)
               {
                  trigger_sell = true;
                  sig_name     = "COMBO: [SHOOTING & STOCH+HA]";
                  chosen_sl    = ss_sl_level;
               }
               else if(p3_ok)
               {
                  trigger_sell = true;
                  sig_name     = "COMBO: BDx2+HA";
                  double dummy_anchor = bid + (atr_50 * 2.0);
                  chosen_sl    = ComputeStopLossPrice(sym, sig_tf, POSITION_TYPE_SELL, dummy_anchor, bid, spread, digits, g_rules[r].sl_mode, g_rules[r].sl_value, g_rules[r].sl_target_buy, g_rules[r].sl_target_sell, r);
               }
            }
            else
            {
               if(g_rules[r].sig_engulfing && sell_eng_valid)
               {
                  trigger_sell = true;
                  sig_name     = "Strong Bearish Engulfing";
                  chosen_sl    = eng_sl_level;
               }
               else if(g_rules[r].sig_hammer_ss && sell_ss_valid)
               {
                  trigger_sell = true;
                  sig_name     = "Strong Shooting Star Reversal";
                  chosen_sl    = ss_sl_level;
               }
               else if(g_rules[r].sig_stoch_ha && sell_stoch_valid)
               {
                  trigger_sell = true;
                  sig_name     = "Stochastic + Heikin Ashi Sell";
                  double dummy_anchor = bid + (atr_50 * 2.0);
                  chosen_sl    = ComputeStopLossPrice(sym, sig_tf, POSITION_TYPE_SELL, dummy_anchor, bid, spread, digits, g_rules[r].sl_mode, g_rules[r].sl_value, g_rules[r].sl_target_buy, g_rules[r].sl_target_sell, r);
               }
               else if(sell_bd_instant_gate)
               {
                  trigger_sell = true;
                  sig_name     = "BDx2";
                  double dummy_anchor = bid + (atr_50 * 2.0);
                  chosen_sl    = ComputeStopLossPrice(sym, sig_tf, POSITION_TYPE_SELL, dummy_anchor, bid, spread, digits, g_rules[r].sl_mode, g_rules[r].sl_value, g_rules[r].sl_target_buy, g_rules[r].sl_target_sell, r);
               }
            }
            
            if(!trigger_sell) continue;
            
            g_rules[r].last_bear_bar[slot] = cur_bar_open_time;
            
            datetime sig_bar_time = g_rules[r].delay_is_tf_close
                                    ? (datetime)(cur_bar_open_time - sig_tf_sec)
                                    : cur_bar_open_time;
            double sl_price = chosen_sl;
            double sl_dist  = sl_price - bid;
            if(sl_dist <= 0) continue;
            
            // Net RR Spread Compensation / TP Target Calculation:
            double tp_price = ComputeTakeProfitPrice(sym, sig_tf, POSITION_TYPE_SELL, bid, sl_price, spread, digits, g_rules[r].tp_mode, g_rules[r].risk_reward_ratio, g_rules[r].tp_target_buy, g_rules[r].tp_target_sell, r);
            sl_price = NormalizeDouble(sl_price, digits);
            tp_price = NormalizeDouble(tp_price, digits);
            double lots = CalculateLotSize(sym, g_rules[r].lot_mode, g_rules[r].lot_value, bid, sl_price);
            
            int mult_s = g_rules[r].entry_multiplier;
            if(mult_s <= 0) mult_s = 1;
            int mtp = g_rules[r].multi_tp;
            if(mtp <= 0) mtp = 1;
            if(mtp > 16) mtp = 16;
            
            int   plan_cnt = 0;
            double plan_tp[16];
            double plan_lot[16];
            int   plan_ent[16];
            
            if(mtp > 1 && mult_s >= mtp)
            {
               int base_n = mult_s / mtp;
               int rem_n = mult_s % mtp;
               for(int t = 1; t <= mtp; t++)
               {
                  int cnt = base_n + ((t <= rem_n) ? 1 : 0);
                  if(cnt <= 0) continue;
                  if(g_rules[r].tp_mode == TP_MODE_TARGET)
                  {
                     if(tp_price <= 0) plan_tp[plan_cnt] = 0.0;
                     else
                     {
                        double tp_dist = bid - tp_price;
                        plan_tp[plan_cnt] = (t == mtp) ? tp_price : NormalizeDouble(bid - (tp_dist * (double)t / (double)mtp), digits);
                     }
                  }
                  else
                  {
                     plan_tp[plan_cnt] = NormalizeDouble(bid - (sl_dist * g_rules[r].risk_reward_ratio * (double)t) - spread, digits);
                  }
                  plan_lot[plan_cnt] = lots;
                  plan_ent[plan_cnt] = cnt;
                  plan_cnt++;
               }
            }
            else if(mtp > 1)
            {
               double pool = lots * (double)mult_s;
               double per = NormalizeLotSize(sym, pool / (double)mtp);
               for(int t = 1; t <= mtp; t++)
               {
                  if(g_rules[r].tp_mode == TP_MODE_TARGET)
                  {
                     if(tp_price <= 0) plan_tp[plan_cnt] = 0.0;
                     else
                     {
                        double tp_dist = bid - tp_price;
                        plan_tp[plan_cnt] = (t == mtp) ? tp_price : NormalizeDouble(bid - (tp_dist * (double)t / (double)mtp), digits);
                     }
                  }
                  else
                  {
                     plan_tp[plan_cnt] = NormalizeDouble(bid - (sl_dist * g_rules[r].risk_reward_ratio * (double)t) - spread, digits);
                  }
                  plan_lot[plan_cnt] = per;
                  plan_ent[plan_cnt] = 1;
                  plan_cnt++;
               }
            }
            else
            {
               plan_tp[0] = tp_price;
               plan_lot[0] = lots;
               plan_ent[0] = mult_s;
               plan_cnt = 1;
            }
            
            double unscaled_lot[16];
            for(int u = 0; u < plan_cnt; u++) unscaled_lot[u] = NormalizeLotSize(sym, plan_lot[u]);
            ScaleMultiOrderLotsForMargin(sym, ORDER_TYPE_SELL, bid, plan_lot, plan_ent, plan_cnt);
            
            double pip_sz = GetSmartPipSize(sym);
            if(pip_sz <= 0) pip_sz = _Point;
            double sl_pips = (pip_sz > 0) ? MathAbs(bid - sl_price) / pip_sz : 0.0;
            string sig_short = GetShortSignalCode(sig_name);

            ulong entry_cycle_id = ++g_next_cycle_id;
            ulong opened_tickets[16];
            int opened = 0;
            double opened_lot_sum = 0.0;
            int m_ord = 0;
            for(int p = 0; p < plan_cnt; p++)
            {
               double cur_tp = plan_tp[p];
               double tp_pips = (cur_tp > 0 && pip_sz > 0) ? MathAbs(bid - cur_tp) / pip_sz : 0.0;
               double effective_rr = g_rules[r].risk_reward_ratio * (double)(p + 1);

               for(int e = 0; e < plan_ent[p]; e++)
               {
                  int m = m_ord;
                  m_ord++;
                  double orig_plan_lot = NormalizeLotSize(sym, plan_lot[p]);
                  double cur_lot = GetMaxAffordableLot(sym, ORDER_TYPE_SELL, bid, orig_plan_lot);
                  double notify_req_lot = unscaled_lot[p];
                  string order_comment = FormatEntryBrokerComment(r + 1, sig_short, p + 1, plan_cnt, g_rules[r].sl_mode, sl_pips, g_rules[r].tp_mode, effective_rr, tp_pips);
                  
                  bool trade_ok = m_trade.Sell(cur_lot, sym, bid, sl_price, cur_tp, order_comment);
                  if(!trade_ok && (m_trade.ResultRetcode() == TRADE_RETCODE_NO_MONEY || m_trade.ResultRetcode() == TRADE_RETCODE_LIMIT_VOLUME))
                  {
                     double min_l  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
                     double step_l = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
                     if(min_l <= 0)  min_l  = 0.01;
                     if(step_l <= 0) step_l = 0.01;
                     double hi_lot = cur_lot;
                     for(int attempt = 0; attempt < 12; attempt++)
                     {
                        double retry_lot = GetMaxAffordableLot(sym, ORDER_TYPE_SELL, bid, NormalizeLotSize(sym, hi_lot - step_l));
                        if(retry_lot >= hi_lot)
                        {
                           double half_step = MathMax(step_l, (hi_lot - min_l) * 0.5);
                           retry_lot = NormalizeLotSize(sym, hi_lot - half_step);
                        }
                        if(retry_lot < min_l || retry_lot >= hi_lot) break;
                        
                        cur_lot = retry_lot;
                        hi_lot  = retry_lot;
                        trade_ok = m_trade.Sell(cur_lot, sym, bid, sl_price, cur_tp, order_comment);
                        if(trade_ok) break;
                        if(m_trade.ResultRetcode() != TRADE_RETCODE_NO_MONEY && m_trade.ResultRetcode() != TRADE_RETCODE_LIMIT_VOLUME) break;
                     }
                  }
                  
                  if(trade_ok)
                  {
                     ulong ord_tkt  = m_trade.ResultOrder();
                     ulong deal_tkt = m_trade.ResultDeal();
                     ulong pos_tkt  = ResolvePositionTicket(ord_tkt, deal_tkt, sym);
                     ulong final_tkt = (pos_tkt > 0 ? pos_tkt : ord_tkt);
                     if(opened < 16) opened_tickets[opened] = final_tkt;
                     opened++;
                     opened_lot_sum += cur_lot;
                     
                     double atr100 = atr_50 * 2.0;
                     if(g_rules[r].enable_trail || g_rules[r].enable_partial)
                        RegisterPositionTracking(final_tkt, sym, tf, atr100, bid, cur_tp, g_rules[r].trail_max_dist, g_rules[r].atr_multiplier, g_rules[r].trail_be_rem_dist_pct, g_rules[r].trail_ext_rem_dist_pct, g_rules[r].be_mode, g_rules[r].trail_be_profit_mult, entry_cycle_id, (g_rules[r].enable_trail_be || g_rules[r].enable_trail_sltp), g_rules[r].enable_trail_be, g_rules[r].enable_trail_sltp, g_rules[r].enable_partial, g_rules[r].partial_mode, g_rules[r].partial_value);
                     
                     string msg = FormatEntryNotificationMsg("SELL", sym, sig_tf, r + 1, sig_short, p + 1, plan_cnt, final_tkt, cur_lot, bid, sl_price, sl_pips, g_rules[r].sl_mode, cur_tp, tp_pips, g_rules[r].tp_mode, effective_rr, sig_bar_time, notify_req_lot);
                     NotifyPushIf(g_push_notify_open, msg);
                     Print(msg);
                  }
                  else
                  {
                     PrintFormat("[SELL FAILED] %s: Error %d (%s) | Lot: %.3f | Bid: %.5f | SL: %.5f | TP: %.5f",
                                 sym, m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription(),
                                 cur_lot, bid, sl_price, cur_tp);
                  }
               }
            }
            
            if(opened > 0)
            {
               if(!g_rules[r].continuation_mode)
               {
                  g_rules[r].seq_cycle_active     = true;
                  g_rules[r].seq_cycle_dir        = POSITION_TYPE_SELL;
                  g_rules[r].seq_cycle_sl         = sl_price;
                  g_rules[r].seq_cycle_ticket_cnt = MathMin(opened, 16);
                  for(int tk = 0; tk < g_rules[r].seq_cycle_ticket_cnt; tk++)
                     g_rules[r].seq_cycle_tickets[tk] = opened_tickets[tk];
               }
               // Clear bound grace timers so subsequent entries must pass conditions realtime
               g_rules[r].bull_bound_entered_time = 0;
               g_rules[r].bull_bound_exit_time    = 0;
               g_rules[r].bear_bound_entered_time = 0;
               g_rules[r].bear_bound_exit_time    = 0;
               if(StringFind(sig_name, "BDx2") >= 0 || StringFind(sig_name, "Bound Repeat") >= 0)
                  BoundRepeatResetCounters(g_rules[r]);
               
               g_rules[r].orders_opened_count++;
               DetectedOnChildSignalEntry(r);
               SlReverseTryPlaceAfterEntry(r, sym, POSITION_TYPE_SELL, sl_price, bid, opened_lot_sum, tp_price, entry_cycle_id);
               if(g_rules[r].signal_mode != SIGNAL_MODE_GRID && g_rules[r].max_orders > 0 && g_rules[r].orders_opened_count >= g_rules[r].max_orders)
               {
                  g_rules[r].active = false;
                  PrintFormat("Auto Trader Rule #%d (%s) auto-paused immediately: reached max orders limit (%d)", r + 1, g_rules[r].symbol, g_rules[r].max_orders);
               }
               SaveStateToFile();
               UpdateDashboardUI();
            }
         }
      }
   }
   DetectedRunDeferredPurge();
}
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
