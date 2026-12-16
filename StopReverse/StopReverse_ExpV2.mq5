//+------------------------------------------------------------------+
//|                                   StopReverse_ExpV2.mq5          |
//|                             Copyright 2026, Multi-Symbol Manager |
//|                                  https://github.com/1jehuang/jcode|
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, Multi-Symbol Manager"
#property link      "https://github.com/1jehuang/jcode"
#property version   "2.00"
#property description "Stop-Reverse ExpV2 (Default M1): Strict Multi-Rule Isolation, Dual-Layer SMC+POI (IDM-Coupled + Body-Close) + High-Impact News, Shared Conf & Scoring, Dynamic Post-Fill Stop SL/TP, Current TR SL, Quiet Hours, BST ALL Default (MQL5 Bid+Ask Imbalance), V1 Smart Re-Entry & 80%-Gated RT Burst Trail TP"

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\OrderInfo.mqh>
#include <Trade\SymbolInfo.mqh>

//+------------------------------------------------------------------+
//| ENUMS & STRUCTS                                                  |
//+------------------------------------------------------------------+
enum ENUM_TRADE_DIRECTION
{
   TRADE_DIR_BOTH = 0, // Buy and Sell
   TRADE_DIR_BUY  = 1, // Buy Only
   TRADE_DIR_SELL = 2  // Sell Only
};

enum ENUM_LOT_MODE
{
   LOT_FIXED      = 0, // Fixed Lot Size
   LOT_RISK_PCT   = 1, // Risk Percentage (% Balance per SL)
   LOT_RISK_MONEY = 2  // Risk Amount in Account Currency
};

enum ENUM_SIGNAL_MODE
{
   SIGNAL_MODE_ANY   = 0, // ANY (OHLC tanpa HA): SMC+POI, NEWS (High Impact)
   SIGNAL_MODE_COMBO = 1  // COMBO (+ HA): SMC+HA, NEWS+HA
};

enum ENUM_SMC_ENGINE_MODE
{
   SMC_ENGINE_FULL        = 0, // Full Scan per Bar Baru (Default, Non-Incremental)
   SMC_ENGINE_INCREMENTAL = 1  // Incremental O(1) Cache
};

enum ENUM_SL_MODE
{
   SL_MODE_ATR_PCT    = 0, // ATR Percentage (Default 100% ATR Rule TF)
   SL_MODE_CURR_TR    = 1, // Current True Range (% Max(TR Bar 0, TR Bar 1))
   SL_MODE_RANGE      = 2, // Range in Pips (Smart Pip Engine)
   SL_MODE_TARGET     = 3, // Exact Price Target (Fixed Level + Safe Fallback)
   SL_MODE_M5_ATR     = 4, // M5 ATR Percentage (100% ATR Period M5)
   SL_MODE_2BAR_RANGE = 5  // 2-Bar Candle Range (Range Bar 0 + Range Bar 1)
};

enum ENUM_TP_MODE
{
   TP_MODE_RR     = 0, // Risk:Reward Ratio (default 1:1)
   TP_MODE_TARGET = 1  // Exact Price Target (Fixed Level / 0 Fallback)
};

enum ENUM_START_GUARD_MODE
{
   START_GUARD_TIMER = 0, // Countdown Timer (MM:SS fixed)
   START_GUARD_WIB   = 1  // Schedule Clock (HH:MM:SS WIB / UTC+7)
};

enum ENUM_TICK_FLOW_LOGIC
{
   TICK_FLOW_BURST2   = 0, // BST2 (Vol + Spd, Tanpa Imbalance)
   TICK_FLOW_ALL      = 1, // BST ALL (Default AND: Imb + Vol + Spd)
   TICK_FLOW_ANY      = 2, // BST ANY (OR: Imb | Vol | Spd)
   TICK_FLOW_CALM_ALL = 3, // CLM ALL (AND: Calm Imb + Vol + Spd)
   TICK_FLOW_CALM_ANY = 4  // CLM ANY (OR: Calm Imb | Vol | Spd)
};

struct SRRule
{
   int                   rule_id;           // Immutable unique rule ID (survives rule deletion/restart)
   string                symbol;
   ENUM_TRADE_DIRECTION  direction;
   ENUM_TIMEFRAMES       timeframe;
   ENUM_LOT_MODE         lot_mode;
   double                lot_value;
   ENUM_SL_MODE          sl_mode;
   double                sl_value;          // Default 100.0 (% ATR) or pips (RANGE)
   string                sl_target_buy;
   string                sl_target_sell;
   ENUM_TP_MODE          tp_mode;
   double                risk_reward_ratio; // Default 1.0 (1:1)
   string                tp_target_buy;
   string                tp_target_sell;
   // Signal Selection — ANY (OHLC tanpa HA) & COMBO (+ HA): Hanya Strategi Utuh (SMC+POI & NEWS)
   bool                  sig_smc_poi;       // ANY: SMC+POI (Retracement POI + Breakout BOS/CHoCH)
   bool                  sig_news;          // ANY: NEWS High Impact (MQL5 Calendar + Shared Confirmations)
   bool                  combo_sig_smc;     // COMBO: SMC+POI + HA
   bool                  combo_sig_news;    // COMBO: NEWS High Impact + HA
   ENUM_SIGNAL_MODE      signal_mode;
   // Stop-Reverse Martingale & Split Entry
   double                martingale_mult;   // Default 3.0 (HANYA pada Stop Order kebalikan)
   int                   entry_split;       // Default 1 (atau 2: 2/3 primary + 1/3 runner)
   bool                  runner_no_tp;      // Toggle No TP for runner (1/3) entry
   int                   max_loss;          // Default 3 consecutive losses (W0->W1->W2) = 1 cycle loss
   // Modes & Guards
   bool                  continuation_mode; // True: allow entry ONLY if THIS rule's open positions have SL strictly in profit
   bool                  enable_be_guard;   // Safeguards from Multirule for positions already at BE
   int                   be_decay_bars;     // Decaying Target Bars (when TP > 0, 0=Off)
   bool                  be_kill_switch;    // Enable Bar-1 Rejection Kill-Switch (Works w/ No TP)
   double                runner_rr_mult;    // Runner (1/3) RR Multiplier when No TP = OFF (default 2.0)
   double                runner_lock1_trig; // Stepped No-TP Runner Lock Stage 1 Trigger (x TP1, default 1.5)
   double                runner_lock1_sl;   // Stepped No-TP Runner Lock Stage 1 SL (x TP1, default 0.5)
   double                runner_lock2_trig; // Stepped No-TP Runner Lock Stage 2 Trigger (x TP1, default 2.5)
   double                runner_lock2_sl;   // Stepped No-TP Runner Lock Stage 2 SL (x TP1, default 1.0)
   bool                  enable_trail_tp;   // Multirule TP Extension (RelVol Trailing TP)
   bool                  enable_rt_trail_tp;// Additive Realtime Tick-Burst Trailing TP (3 burst >= init)
   double                trail_ext_pct;     // Remaining TP distance % to trigger Trail TP (default 20%)
   double                trail_relvol;      // Min RelVol threshold for Trail TP (default 1.25x)
   int                   delay_tf_pct;      // % TF progress delay (0..99)
   bool                  delay_is_tf_close; // True = TF Close, False = % TF Progress
   ENUM_START_GUARD_MODE start_guard_mode;
   int                   start_guard_hour;
   int                   start_guard_min;
   int                   start_guard_sec;
   // Orderflow / Tick Filter
   bool                  enable_tick_filter;
   int                   tick_window_sec;   // Window seconds for real-time tick burst
   double                tick_imb_ratio;    // Min Bid/Ask imbalance ratio
   double                tick_vol_mult;     // Min Tick Volume spike multiplier vs baseline
   double                tick_speed_mult;   // Min Tick Speed multiplier vs baseline
   int                   tick_min_burst;    // Min ticks in burst window (default 5)
   // Anti-Pingpong & Spread Safety Guards
   double                min_sl_spread_mult;// Min SL distance >= N * Spread (default 2.0, 0 = off)
   double                max_spread_pips;   // Max Spread in Smart Pips (default 0.0 = off)
   int                   max_loss_cooldown_bars; // Cooldown bars (Rule TF) after Max Loss (default 3, 0 = off)
   int                   tick_flow_logic;   // 0=BST2, 1=BST ALL(Def), 2=BST ANY, 3=CLM ALL, 4=CLM ANY
   int                   cycle_loss_limit;  // Consecutive Cycle Losses -> Session Pause (default 3)
   bool                  use_anti_chop;     // Anti-Chop Regime Filter (ADX + ATR ratio, W0 & Re-Entry)
   double                min_adx;           // Anti-Chop & Smart Re-Entry Min ADX(14) Threshold (default 20)
   double                min_atr_ratio;     // Anti-Chop Min ATR(14)/ATR(50) Ratio (default 0.85)
   double                mart_primary_rr;   // Quick-Exit TP multiplier for W1+ Primary (default 0.80 x RR)
   bool                  enable_profit_reentry; // Profit Re-Entry (same dir on TP hit, ignores 1/3 runner)
   bool                  reentry_use_trend; // Smart Re-Entry Guard (ADX + EMA20 + <= MaxExt ATR)
   double                reentry_max_ext_atr; // Smart Re-Entry Max Distance from EMA20 (x ATR)
   double                reentry_runner_clr;// Smart Re-Entry Min Clearance Past Runner (x ATR)
   // Price Bounds & Limits
   string                bull_price_filter;
   string                bear_price_filter;
   int                   max_orders;        // 0 = Unlimited, >0 = auto-pause after N initial cycles
   int                   orders_opened_count;
   bool                  active;

   // --- Runtime / Persisted Cycle State ---
   datetime              rule_armed_gmt;
   datetime              max_loss_cooldown_until; // UTC timestamp when post-Max-Loss cooldown expires
   bool                  last_cycle_won;          // True after last cycle won at TP -> next cycle re-enters same dir
   ENUM_POSITION_TYPE    last_win_dir;            // Direction of last winning cycle for re-entry
   int                   consecutive_cycle_losses;// Counts consecutive full cycles hitting Max Loss (3 -> rule session pause)
   datetime              session_pause_until;     // UTC timestamp when 3x cycle-loss rule session pause expires
   string                session_pause_label;     // Label: LDN / NY / ASIA / NEXTDAY
   int                   sig_consec_losses[2];    // Per-signal consecutive losing cycles (0=SMC, 1=NEWS)
   datetime              sig_pause_until[2];      // Per-signal session pause expiry UTC (limited to that signal only)
   string                sig_pause_label[2];      // Per-signal session pause label: LDN / NY / ASIA / NEXTDAY
   bool                  was_entry_blocked;
   datetime              bull_bound_entered_time;
   datetime              bear_bound_entered_time;
   datetime              bull_bound_exit_time;
   datetime              bear_bound_exit_time;
   datetime              last_bull_bar;
   datetime              last_bear_bar;
   datetime              bull_last_checked_bar;
   datetime              bear_last_checked_bar;

   // --- Active Stop-Reverse Martingale Cycle State ---
   bool                  cycle_active;
   int                   cycle_step;             // 0 = Initial, 1 = Stop #1 (3x), 2 = Stop #2 (9x), ...
   int                   consecutive_losses;     // Counts consecutive losing waves up to max_loss
   double                cycle_loss_money;       // Accumulated net loss (negative) during current streak
   ENUM_POSITION_TYPE    wave_dir;               // Direction of current active wave
   double                wave_open_price;        // Reference entry price of current wave
   double                wave_sl_price;          // Reference SL price of current wave
   double                wave_tp1_price;         // Reference TP1 price of current wave
   double                wave_tp1_dist;          // Reference |TP1 - Open| distance
   double                wave_base_risk_money;   // Base initial wave risk in money (for LOT_RISK_PCT/MONEY)
   double                wave_base_lot;          // Base initial wave lot (for LOT_FIXED)
   string                wave_signal_name;       // Signal name that initiated this cycle (for all notifications)
   ulong                 wave_pos_tickets[16];   // Live position tickets in current wave
   bool                  wave_pos_is_runner[16]; // True for 1/3 runner slot
   int                   wave_pos_cnt;
   bool                  wave_stop_placed;       // True once opposite pending stop order(s) placed for current wave
   bool                  wave_loss_counted;      // True once current closed wave's loss has been counted
   datetime              wave_sl_closed_time;    // Server timestamp when wave closed at SL (for failsafe reverse)
   ulong                 pending_stop_tickets[16];
   bool                  pending_stop_is_runner[16];
   int                   pending_stop_cnt;
};

struct SBETracking
{
   ulong              ticket;
   int                rule_id;          // Immutable owner rule_id (never shifts on rule delete!)
   int                rule_idx;         // Cached array index (resolved dynamically via rule_id)
   string             symbol;
   ENUM_TIMEFRAMES    timeframe;
   string             signal_name;       // Signal type that opened this position (for TP/SL/BE notifications)
   bool               enable_be_guard;
   int                be_decay_bars;
   bool               be_kill_switch;
   double             runner_lock1_trig;
   double             runner_lock1_sl;
   double             runner_lock2_trig;
   double             runner_lock2_sl;
   bool               enable_trail_tp;
   bool               enable_rt_trail_tp;// Realtime Tick-Burst Trailing TP toggle
   double             trail_ext_pct;
   double             trail_relvol;
   double             init_burst_imb;    // Initial entry Bid/Ask Imbalance snapshot (or threshold)
   double             init_burst_vol;    // Initial entry Tick Volume spike snapshot (or threshold)
   double             init_burst_spd;    // Initial entry Tick Speed spike snapshot (or threshold)
   double             rt_last_ref_price; // Watermark price for realtime tick TP trailing
   double             initial_tp_dist;
   double             prev_tp_level;
   int                trail_cycle;
   bool               b2_trail_triggered; // True once STEP B2 (RelVol Trail TP) triggered at least once
   bool               is_runner;
   bool               is_no_tp;
   bool               need_be_after_tp1; // Set true once primary hits TP so runner MUST move to BE ± Spread
   bool               be_applied;        // True once SL is locked at pure BE or higher
   bool               locked_profit_floor;// True ONLY once SL is locked significantly above BE (Floor / Stage 1-2 Lock)
   bool               tp1_be_locked;     // True once No-TP runner hit 2.5x TP1 and moved SL to TP1 price
   bool               cleared_stop_on_tr;// True once Trail TP deleted pending stops & triggered 1/3 BE
   double             open_price;
   double             tp1_ref_price;     // Price of Entry #1 TP (milestone for 2.5x TP1 BE & Floor)
   double             tp1_dist;          // |TP1 - Open| distance
   double             floor_ref_price;   // Active floor reference for Guaranteed Floor pillar
   int                floor_stage;       // 0 = BE, 1 = Stage 1, 2+ = Stage 2 / higher stepped milestones
   datetime           be_bar_time;       // Bar time when BE was achieved (for Decaying Target)
   datetime           last_decay_bar_time;
   datetime           last_killswitch_bar_time;
   datetime           manual_disarm_time;// 15s cooldown if trader manually drags SL to loss zone
   datetime           rt_be_pending_time; // Exp: time RT Trail TP triggered, waiting 0.5x TF for candle-checked BE
   double             peak_price;         // Highest/lowest favorable price reached for Peak Floor & Intrabar Kill
   bool               active;
};

struct SNewsCacheEntry
{
   datetime event_time;
   string   currency;
   string   title;
};

struct SSigCandidate
{
   string   sig_name;
   double   sl_price;
   int      score;
   int      tie_prio;
   bool     has_poi;
   double   poi_top;
   double   poi_bottom;
};

struct StochHandleCache
{
   string          sym;
   ENUM_TIMEFRAMES tf;
   int             handle;
};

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
{
   int      year;
   int      month;
   double   start_balance;
   double   peak_equity;
   double   max_eq_dd_money;
   double   max_eq_dd_pct;
   datetime max_eq_dd_time;
   int      total_cycles;
   int      win_cycles;
   int      loss_cycles;
   int      be_cycles;          // Neutral BE exits (counted separately from Win/Loss!)
   int      wave_wins[4];
   int      cur_cyc_win_streak;
   int      cur_cyc_loss_streak;
   int      max_cyc_win_streak;
   int      max_cyc_loss_streak;
   int      session_pause_count;
   int      dd20_alert_count;
};

struct STesterDiag
{
   long     anti_chop_blocks;
   long     quiet_hour_blocks;
   long     smc_poi_hits;
   long     smc_int_hits;
   long     smc_brk_hits;
   long     opp_poi_blocks;
   long     news_hits;
   long     combo_ha_fails;
   long     trigger_hits;
   long     spread_blocks;
   long     tick_pass;
   long     tick_fail;
   long     tick_low_ticks;
   long     entries_opened;
   long     entries_by_sig[3]; // 0=SMC, 1=NEWS, 2=RE-ENTRY
   long     entries_cont;
   long     smart_reentry_reverts;
   long     failsafe_reverses;
   long     rt_trail_triggers;
   long     be_neutral_exits;
   bool     warned_low_ticks;
};

//+------------------------------------------------------------------+
//| INPUTS                                                           |
//+------------------------------------------------------------------+
input group "=== 1. CORE & RULE DEFAULTS ==="
input ENUM_TRADE_DIRECTION  InpTradeDirection   = TRADE_DIR_BOTH;    // Default Direction
input ENUM_TIMEFRAMES       InpTimeframe        = PERIOD_M1;         // Default Timeframe (1 Minute)
input ENUM_SL_MODE          InpDefaultSLMode    = SL_MODE_ATR_PCT;   // Default Stop Loss Mode (ATR% / Current TR / Range / Target / M5 ATR / 2-Bar Range)
input double                InpDefaultSLVal     = 100.0;             // Default SL Value (100% ATR / % Current TR / Pips)
input ENUM_TP_MODE          InpDefaultTPMode    = TP_MODE_RR;        // Default Take Profit Mode
input double                InpRiskRewardRatio  = 1.0;               // Default RR Ratio (1:1)
input int                   InpMaxOrders        = 0;                 // Default Max Cycles (0 = Unlimited)
input int                   InpSlippage         = 10;                // Max Slippage (Points)
input ulong                 InpMagicNumber      = 883403;            // Magic Number (StopReverse ExpV2 Isolated)

input group "=== 2. SIGNALS: SMC+POI & HIGH-IMPACT NEWS ==="
input ENUM_SIGNAL_MODE      InpDefaultSigMode   = SIGNAL_MODE_COMBO; // Default Signal Mode (ANY=OHLC / COMBO=+HA)
input bool                  InpIndependentSignals = false;           // Independent Signal Execution (Each Signal Opens Own Cycle)
input bool                  InpAnySigSMC        = true;              // [ANY] Enable SMC+POI (Retrace POI + BOS/CHoCH)
input bool                  InpAnySigNews       = true;              // [ANY] Enable NEWS High Impact (MQL5 Calendar)
input bool                  InpComboSigSMC      = true;              // [COMBO] Enable SMC+POI + HA (SMC+HA)
input bool                  InpComboSigNews     = true;              // [COMBO] Enable NEWS High Impact + HA (NEWS+HA)
input int                   InpNewsPreMinutes   = 5;                 // NEWS: Menit Sebelum Rilis High Impact
input int                   InpNewsPostMinutes  = 30;                // NEWS: Menit Sesudah Rilis High Impact
input bool                  InpNewsAutoCache    = true;              // NEWS: Auto-Export Cache Kalender ke FILE_COMMON (untuk Backtest)
input ENUM_SMC_ENGINE_MODE  InpSMCEngineMode    = SMC_ENGINE_FULL;   // SMC: Mode Mesin Struktur (FULL = Default, INCREMENTAL)
input double                InpSMCIdmAtrMult    = 1.00;              // SMC: Min Jarak IDM (x ATR Rule TF, 0.0 = Off)
input bool                  InpSMCIdmRequirePivot = true;            // SMC: Wajib Candle IDM Menonjol Kiri & Kanan (Default ON)
input bool                  InpSMCIdmNoInsideBar  = true;            // SMC: Larang Inside Bar Sebagai Candle IDM (Default ON)
input int                   InpSMCHistoryBars   = 1500;              // SMC: Max Lookback Struktur (Bar)
input double                InpSMCFibPct        = 55.0;              // SMC: Min Kedalaman Retrace Fibonacci (% Disc/Prem, Default 55%)
input bool                  InpSMCDualLayer       = false;           // SMC: Dual-Layer Confirmation Bonus (+15 Skor Ext POI, Default OFF)
input bool                  InpSMCAllowCounterInt = false;           // SMC: Izinkan Counter-Trend Internal (iBOS Lawan External)
input bool                  InpSMCReqIdmForPoi    = true;            // SMC: Wajib External IDM Taken untuk Entry POI External
input bool                  InpSMCBreakoutNeedConf= true;            // SMC: Breakout BOS/CHoCH Wajib Shared Conf / Strong Impulse
input double                InpSMCOppPoiClearMult = 1.0;             // SMC: Min Jarak Bersih ke Opposing POI (x SL, 0.0 = Off)
input int                   InpATRPeriod        = 14;                // ATR Period (Rule TF strictly, M1=M1)
input double                InpBodyRatioMult    = 1.0;               // Shared Confirm: Min Engulfing Body Ratio vs Prev Bar
input int                   InpStochLength      = 14;                // Shared Confirm: Stochastic Length
input int                   InpStochK           = 1;                 // Shared Confirm: Stochastic %K Smoothing
input int                   InpStochD           = 3;                 // Shared Confirm: Stochastic %D Smoothing
input double                InpStochOB          = 80.0;              // Shared Confirm: Stochastic Overbought
input double                InpStochOS          = 20.0;              // Shared Confirm: Stochastic Oversold
input int                   InpStochRecentBars  = 3;                 // Shared Confirm: Lookback Bar Stoch Pernah OB/OS (1-5)

input group "=== 3. RISK SIZING & STOP-REVERSE MARTINGALE ==="
input ENUM_LOT_MODE         InpLotMode          = LOT_RISK_MONEY;    // Default Risk Mode (Money / % / Fixed Lot)
input double                InpRiskMoney        = 50.0;              // Risk Amount (Account Currency, dipakai jika Risk Money)
input double                InpRiskPct          = 0.50;              // Risk Percentage (% Balance per SL, dipakai jika Risk %)
input double                InpFixedLot         = 0.01;              // Fixed Lot Size (dipakai jika Fixed Lot)
input double                InpMartingaleMult   = 3.0;               // Martingale Risk Multiplier (HANYA pada Stop Order Kebalikan)
input int                   InpEntrySplit       = 1;                 // Default Stop-Order Entry Split (1)
input bool                  InpRunnerNoTP       = false;             // Default No TP for Runner (OFF -> 2x TP)
input double                InpRunnerRRMult     = 2.0;               // Default Runner (1/3) RR Multiplier (when No TP=OFF)
input int                   InpMaxLoss          = 3;                 // Max Consecutive Losses per Cycle (Default 3: W0+W1+W2)
input bool                  InpContinuationMode = true;              // Default Continuation Mode (ON: Rule's SL strictly in profit)

input group "=== 4. ORDERFLOW BURST & ANTI-CHOP ==="
input bool                  InpEnableTickFilter = true;              // Default Enable Tick Orderflow Filter
input ENUM_TICK_FLOW_LOGIC  InpTickFlowLogic    = TICK_FLOW_ALL;     // Tick Flow Logic (Default: BST ALL = Imb + Vol + Spd)
input int                   InpTickWindowSec    = 10;                // Realtime Tick Burst Window (Seconds)
input double                InpTickImbRatio     = 1.30;              // Min Bid/Ask Imbalance Ratio
input double                InpTickVolMult      = 1.50;              // Min Tick Volume Spike Multiplier
input double                InpTickSpeedMult    = 1.50;              // Min Tick Speed Acceleration Multiplier
input int                   InpTickMinBurst     = 5;                 // Min Ticks in Burst Window
input bool                  InpUseAntiChop      = true;              // Enable Anti-Chop Filter (ADX + ATR Ratio)
input double                InpMinADX           = 20.0;              // Anti-Chop & Smart Re-Entry Min ADX(14) Threshold
input double                InpMinATRRatio      = 0.85;              // Anti-Chop Min ATR(14)/ATR(50) Ratio

input group "=== 5. BE SAFEGUARD & TRAILING TP ==="
input bool                  InpEnableBEGuard    = true;              // Default Enable BE Safeguards
input int                   InpDecayBars        = 4;                 // Decaying Target Bars (when TP > 0, 0=Off)
input bool                  InpEnableKillSwitch = true;              // Enable Bar-1 Rejection Kill-Switch (Works w/ No TP)
input double                InpRunnerLock1Trig  = 1.5;               // No-TP Runner Lock Stage 1 Trigger (x TP1)
input double                InpRunnerLock1SL    = 0.5;               // No-TP Runner Lock Stage 1 SL (x TP1)
input double                InpRunnerLock2Trig  = 2.5;               // No-TP Runner Lock Stage 2 Trigger (x TP1)
input double                InpRunnerLock2SL    = 1.0;               // No-TP Runner Lock Stage 2 SL (x TP1)
input bool                  InpEnableTrailTP    = true;              // Default Enable Trail TP (Multirule RelVol Extension)
input bool                  InpEnableRTTrailTP  = true;              // Default Enable Realtime Tick-Burst Trail TP (Tambahan)
input double                InpTrailExtRemPct   = 20.0;              // Default Trail TP Remaining Distance % (20%)
input double                InpRelVolThreshold  = 1.25;              // Default Trail TP RelVol Threshold (>= 1.25x)
input double                InpEWMALambda       = 0.90;              // EWMA TR Lambda Decay (0.88 - 0.92)
input int                   InpEWMABars         = 30;                // EWMA TR Baseline Bars
input double                InpExtendFactor     = 0.70;              // TP Extension Factor (excess * ATR * factor)
input double                InpMaxExtendATR     = 1.80;              // Max TP Extension (in ATR units)

input group "=== 6. DELAY, START GUARD, QUIET HOURS & SESSION PAUSE ==="
input int                   InpDelayTFPct       = 30;                // Default Entry Delay (% TF Progress, 0..99)
input bool                  InpDelayIsTfClose   = false;             // Default Delay Mode (false=%TF, true=TF Close)
input ENUM_START_GUARD_MODE InpStartGuardMode   = START_GUARD_TIMER; // Default Start Guard Mode
input int                   InpStartGuardHour   = 0;                 // Default Start Guard WIB Hour (0..23)
input int                   InpStartGuardMin    = 1;                 // Default Start Guard Minutes
input int                   InpStartGuardSec    = 0;                 // Default Start Guard Seconds
input bool                  InpEnableQuietHours = true;              // Larangan Penuh Jam Sepi — Non-Crypto (Forex/Gold/Index)
input int                   InpQuietStartUTC    = 21;                // Jam Mulai Sepi Non-Crypto (UTC, 21 = 04:00 WIB)
input int                   InpQuietEndUTC      = 0;                 // Jam Selesai Sepi Non-Crypto (UTC, 0 = 07:00 WIB)
input bool                  InpEnableCryptoQuietHours = false;       // Larangan Penuh Jam Sepi — Crypto (Default OFF, 24/7)
input int                   InpCryptoQuietStartUTC    = 22;          // Jam Mulai Sepi Crypto (UTC, jika aktif)
input int                   InpCryptoQuietEndUTC      = 1;           // Jam Selesai Sepi Crypto (UTC, jika aktif)
input int                   InpCycleLossLimit   = 3;                 // Consecutive Cycle Losses -> Session Pause
input int                   InpAsiaOpenUTC      = 0;                 // Asia Session Open Hour (UTC, 0 = 07:00 WIB)
input int                   InpLondonOpenUTC    = 8;                 // London Session Open Hour (UTC, 8 = 15:00 WIB)
input int                   InpNYOpenUTC        = 13;                // New York Session Open Hour (UTC, 13 = 20:00 WIB)

input group "=== 7. SPREAD SAFETY, ANTI-PINGPONG & PROFIT RE-ENTRY ==="
input double                InpMinSLSpreadMult  = 2.0;               // Min SL Distance vs Spread (Default 2.0, 0 = Off)
input double                InpMaxSpreadPips    = 0.0;               // Max Allowed Spread in Pips (0 = Off)
input int                   InpMaxLossCooldownBars = 3;              // Post-Max-Loss Cooldown Bars (Rule TF, 0 = Off)
input double                InpMartPrimaryRRMult= 0.80;              // W1+ Primary Quick-Exit TP Multiplier (x RR)
input bool                  InpEnableProfitReentry = true;           // Default Enable Profit Re-Entry (Same Dir on Win)
input bool                  InpReentryUseTrend  = true;              // Smart Re-Entry Guard (ADX + EMA20 + <=2x ATR)
input double                InpReentryMaxExtATR = 2.0;               // Smart Re-Entry Max Distance from EMA20 (x ATR)
input double                InpReentryRunnerClr = 0.50;              // Smart Re-Entry Min Clearance Past Runner (x ATR)
input string                InpDefaultBuyBound  = "ALL";             // Default Buy Price Bound (e.g. "ALL" or "<=2650")
input string                InpDefaultSellBound = "ALL";             // Default Sell Price Bound (e.g. "ALL" or ">=2600")

input group "=== 8. PUSH NOTIFICATIONS & ALERTS ==="
input bool                  InpNotifOpen        = true;              // Default Push Notif: Open Position
input bool                  InpNotifSL          = true;              // Default Push Notif: SL (Only on Max Loss)
input bool                  InpNotifTP          = true;              // Default Push Notif: TP (with Profit Money)
input bool                  InpNotifDD          = true;              // Default Push Notif: Drawdown >= 20% Alert
input bool                  InpEnableSoundAlerts= true;              // Enable Terminal Alert Popup

input group "=== 9. EXPERIMENTAL: TRAIL TP & BE TIMING ==="
input bool                  InpExpB2NoBE        = false;             // Experimental: B2 Trail TP Primary No BE (Only RT Trail TP Triggers BE)
input bool                  InpExpDelayedCandleBE=false;             // Experimental: Delayed BE (0.5x TF) + Bar-0 Candle Color Check
input bool                  InpExpPrimaryStepLock=false;             // Experimental: Apply Runner Stepped Lock (1.5x/2.5x TP1) to Primary
input bool                  InpExpRealtimeTrailSL=false;             // Experimental: Realtime Trail SL after Stepped Lock Max (Stage 2)
input bool                  InpExpPeakFloor      =false;             // Experimental: Pillar 1 Profit-Peak Floor (Lock 60% Peak Gain)
input bool                  InpExpIntrabarKill   =false;             // Experimental: Pillar 3 Intrabar Bar-0 Peak-Drawback Kill-Switch

// UI Colors (Dark Neon Palette matching Multirule)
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
//| GLOBALS & STATE                                                  |
//+------------------------------------------------------------------+
CTrade               m_trade;
CPositionInfo        m_position;
COrderInfo           m_order;
CSymbolInfo          m_symbol_info;

string               g_prefix = "SREV2_";
bool                 g_master_power_enabled = true;

// 20% Drawdown Withdrawal Alert State (toggleable via UI [x] DD 20% & InpNotifDD)
double               g_last_profit_cycle_balance = 0.0;
bool                 g_dd20_alert_sent           = false;

// Realtime Monthly Report State (persisted across restarts)
SMonthlyReportStats  g_monthly;
datetime             g_last_report_write_time    = 0;
bool                 g_is_tester                 = false;
STesterDiag          g_tdiag;

// High-Impact Economic Calendar Cache (Live MQL5 Calendar + FILE_COMMON for Tester)
SNewsCacheEntry      g_news_cache[];
datetime             g_news_last_sync            = 0;
datetime             g_news_retry_after          = 0;
bool                 g_news_tester_warned        = false;

// Global Interactive Push Notification Checkboxes (Default all ON)
bool                 g_notif_open = true;
bool                 g_notif_sl   = true;
bool                 g_notif_tp   = true;
bool                 g_notif_dd   = true;

// Active Form State
string                g_form_sym           = "";
ENUM_TRADE_DIRECTION  g_form_direction     = TRADE_DIR_BOTH;
ENUM_TIMEFRAMES       g_form_tf            = PERIOD_M1;
ENUM_LOT_MODE         g_form_lot_mode      = LOT_RISK_MONEY;
double                g_form_lot_val       = 50.0;
ENUM_SL_MODE          g_form_sl_mode       = SL_MODE_ATR_PCT;
double                g_form_sl_val        = 100.0;
string                g_form_sl_tgt_b      = "";
string                g_form_sl_tgt_s      = "";
ENUM_TP_MODE          g_form_tp_mode       = TP_MODE_RR;
double                g_form_rr            = 1.0;
string                g_form_tp_tgt_b      = "";
string                g_form_tp_tgt_s      = "";
bool                  g_form_sig_smc       = true;
bool                  g_form_sig_news      = true;
bool                  g_form_combo_smc     = true;
bool                  g_form_combo_news    = true;
ENUM_SIGNAL_MODE      g_form_sig_mode      = SIGNAL_MODE_COMBO;
double                g_form_mart_mult     = 3.0;
int                   g_form_entry_split   = 1;
bool                  g_form_runner_no_tp  = false;
int                   g_form_max_loss      = 3;
bool                  g_form_continuation  = true;
bool                  g_form_be_guard      = true;
int                   g_form_decay_bars    = 4;
bool                  g_form_kill_switch   = true;
double                g_form_runner_rr     = 2.0;
double                g_form_rn_lk1_trig   = 1.5;
double                g_form_rn_lk1_sl     = 0.5;
double                g_form_rn_lk2_trig   = 2.5;
double                g_form_rn_lk2_sl     = 1.0;
bool                  g_form_trail_tp      = true;
bool                  g_form_rt_trail_tp   = true;
double                g_form_ext_pct       = 20.0;
double                g_form_relvol        = 1.25;
int                   g_form_delay_pct     = 30;
bool                  g_form_delay_close   = false;
ENUM_START_GUARD_MODE g_form_sg_mode       = START_GUARD_TIMER;
int                   g_form_sg_hour       = 0;
int                   g_form_sg_min        = 1;
int                   g_form_sg_sec        = 0;
bool                  g_form_tick_on       = true;
int                   g_form_tick_win      = 10;
double                g_form_tick_imb      = 1.30;
double                g_form_tick_vol      = 1.50;
double                g_form_tick_spd      = 1.50;
int                   g_form_tick_burst    = 5;
double                g_form_min_sl_spd    = 2.0;
double                g_form_max_spd_pips  = 0.0;
int                   g_form_ml_cd_bars    = 3;
int                   g_form_tf_logic      = TICK_FLOW_ALL;
int                   g_form_cyc_loss_lim  = 3;
bool                  g_form_anti_chop     = true;
double                g_form_min_adx       = 20.0;
double                g_form_min_atr_rat   = 0.85;
double                g_form_mart_tp_mult  = 0.80;
bool                  g_form_profit_reentry= true;
bool                  g_form_reentry_smart = true;
double                g_form_reentry_ext   = 2.0;
double                g_form_reentry_clr   = 0.50;
string                g_form_bmax          = "ALL";
string                g_form_smin          = "ALL";
int                   g_form_max_orders    = 0;
int                   g_form_tab           = 0; // 0=TRADE&SIG, 1=MART&BE, 2=FILTERS, 3=PINGPONG&RE

int                   g_next_rule_id       = 1;

SRRule                g_rules[];
SBETracking           g_be_list[];
StochHandleCache      g_stoch_cache[];
StochHandleCache      g_adx_cache[];
StochHandleCache      g_ema_cache[];
SSMCStructureCache    g_smc_cache[];
string                g_book_subs[];
ulong                 g_processed_deals[128];
int                   g_processed_deal_head = 0;
ulong                 g_notified_open_pos[64];
int                   g_notified_open_head  = 0;
ulong                 g_notified_close_pos[64];
int                   g_notified_close_head = 0;
ulong                 g_loss_counted_pos[64];
int                   g_loss_counted_head   = 0;

int                   g_editing_rule_idx   = -1;
int                   g_rules_page         = 0;
int                   g_rows_per_page      = 6;
string                g_last_tick_diag     = "Waiting for ticks...";

// Forward declarations
void CreateDashboardUI();
void UpdateDashboardUI();
void UpdatePreviewTerminalBox();
void DestroyDashboardUI();
void SaveStateToFile();
void LoadStateFromFile();
void ProcessBEProtection();
void SyncActiveCycles();
void CancelCyclePendingOrders(const int r);
bool ParseSRComment(const string cmt, int &out_rule_idx, int &out_wave, bool &out_is_runner);
void CheckHardcodedDrawdownAlert();
void DispatchPushAndAlert(const string msg, const bool send_push);
void EnsureMonthlyRollover();
void RecordCycleOutcome(const int r, const bool won, const int won_wave);
void WriteMonthlyReportTxt(const bool force = false);
void SyncNewsCalendarCache(const bool force = false);
bool ExecuteFailsafeReverseMarket(const int r);

//+------------------------------------------------------------------+
//| STRING, PARSING & FORMATTING HELPERS                             |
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
   if(rr <= 0) return "1:1.0";
   return "1:" + FormatFloatClean(rr, 2);
}

string TimeframeToShortStr(const ENUM_TIMEFRAMES tf)
{
   switch(tf)
   {
      case PERIOD_M1:  return "M1";
      case PERIOD_M5:  return "M5";
      case PERIOD_M15: return "M15";
      case PERIOD_M30: return "M30";
      case PERIOD_H1:  return "H1";
      case PERIOD_H4:  return "H4";
      case PERIOD_D1:  return "D1";
      default:         return IntegerToString(PeriodSeconds(tf) / 60) + "m";
   }
}

ENUM_TIMEFRAMES MinutesToTimeframe(const int mins)
{
   if(mins <= 1)    return PERIOD_M1;
   if(mins <= 5)    return PERIOD_M5;
   if(mins <= 15)   return PERIOD_M15;
   if(mins <= 30)   return PERIOD_M30;
   if(mins <= 60)   return PERIOD_H1;
   if(mins <= 240)  return PERIOD_H4;
   return PERIOD_D1;
}

int TimeframeToMinutes(const ENUM_TIMEFRAMES tf)
{
   int sec = PeriodSeconds(tf);
   return (sec >= 60) ? (sec / 60) : 5;
}

string AccountCurrencySafe()
{
   string c = AccountInfoString(ACCOUNT_CURRENCY);
   return (c == "") ? "USD" : c;
}

string FindExactOrMarketWatchSymbol(string input_sym)
{
   StringTrimLeft(input_sym);
   StringTrimRight(input_sym);
   if(input_sym == "") return _Symbol;
   if(SymbolSelect(input_sym, true)) return input_sym;

   string upper_in = input_sym;
   StringToUpper(upper_in);
   int total = SymbolsTotal(false);
   for(int i = 0; i < total; i++)
   {
      string cand = SymbolName(i, false);
      string upper_c = cand;
      StringToUpper(upper_c);
      if(upper_c == upper_in || StringFind(upper_c, upper_in) == 0)
      {
         SymbolSelect(cand, true);
         return cand;
      }
   }
   return input_sym;
}

//+------------------------------------------------------------------+
//| UNIVERSAL SMART PIP ENGINE (FROM MULTIRULE)                      |
//+------------------------------------------------------------------+
double GetSmartPipSize(const string sym)
{
   int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(pt <= 0) pt = 0.00001;

   string s_upper = sym;
   StringToUpper(s_upper);

   if(StringFind(s_upper, "XAU") >= 0 || StringFind(s_upper, "GOLD") >= 0) return 0.10;
   if(StringFind(s_upper, "XAG") >= 0 || StringFind(s_upper, "SILVER") >= 0) return 0.01;

   if(StringFind(s_upper, "US30") >= 0 || StringFind(s_upper, "NAS") >= 0 ||
      StringFind(s_upper, "SPX") >= 0  || StringFind(s_upper, "GER") >= 0 ||
      StringFind(s_upper, "DAX") >= 0  || StringFind(s_upper, "DOW") >= 0 ||
      StringFind(s_upper, "OIL") >= 0  || StringFind(s_upper, "WTI") >= 0 ||
      StringFind(s_upper, "BRENT") >= 0 || StringFind(s_upper, "BTC") >= 0 ||
      StringFind(s_upper, "ETH") >= 0)
   {
      if(digits <= 2) return 1.0;
      return pt * 100.0;
   }

   if(digits == 3 || digits == 5) return pt * 10.0;
   if(digits == 4 || digits == 2) return pt;
   return (digits >= 4) ? (pt * 10.0) : pt;
}

//+------------------------------------------------------------------+
//| ATR & TRUE RANGE — STRICTLY FOLLOWS RULE TF (M1 USES M1 ATR!)    |
//+------------------------------------------------------------------+
double CalculateATR100(const string sym, const ENUM_TIMEFRAMES tf, const int period)
{
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   int copied = CopyRates(sym, tf, 1, period + 1, rates);
   if(copied < period + 1) return 0.0;

   double tr_sum = 0.0;
   for(int i = 0; i < period; i++)
   {
      double h_l  = rates[i].high - rates[i].low;
      double h_pc = MathAbs(rates[i].high - rates[i + 1].close);
      double l_pc = MathAbs(rates[i].low  - rates[i + 1].close);
      tr_sum += MathMax(h_l, MathMax(h_pc, l_pc));
   }
   return (tr_sum / (double)period);
}

double GetTrueRange(const string sym, const ENUM_TIMEFRAMES tf, const int shift = 0)
{
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   if(CopyRates(sym, tf, shift, 2, rates) < 2)
      return MathMax(0.0, iHigh(sym, tf, shift) - iLow(sym, tf, shift));
   double r1 = rates[0].high - rates[0].low;
   double r2 = MathAbs(rates[0].high - rates[1].close);
   double r3 = MathAbs(rates[0].low  - rates[1].close);
   return MathMax(r1, MathMax(r2, r3));
}

double GetEWMA_TR(const string sym, const ENUM_TIMEFRAMES tf, int bars_to_use = 30, double lambda = 0.90)
{
   if(bars_to_use < 5) bars_to_use = 5;
   if(lambda <= 0.0 || lambda >= 1.0) lambda = 0.90;
   double ewma = GetTrueRange(sym, tf, bars_to_use);
   for(int i = bars_to_use - 1; i >= 1; i--)
      ewma = lambda * ewma + (1.0 - lambda) * GetTrueRange(sym, tf, i);
   return ewma;
}

//+------------------------------------------------------------------+
//| DOT THOUSANDS FORMATTER (e.g. 1.250.000,50) + SESSION & DD ENGINE|
//+------------------------------------------------------------------+
string FormatMoneyWithDotSep(const double val, const int dec = 2)
{
   bool neg = (val < 0.0);
   double abs_v = MathAbs(val);
   string raw = DoubleToString(abs_v, MathMax(0, dec));
   int dot_pos = StringFind(raw, ".");
   string int_part = (dot_pos >= 0) ? StringSubstr(raw, 0, dot_pos) : raw;
   string dec_part = (dot_pos >= 0 && dec > 0) ? StringSubstr(raw, dot_pos + 1) : "";

   string grouped = "";
   int len = StringLen(int_part);
   for(int i = 0; i < len; i++)
   {
      int from_right = len - i;
      if(i > 0 && (from_right % 3) == 0) grouped += ".";
      grouped += StringSubstr(int_part, i, 1);
   }
   string res = (neg ? "-" : "") + grouped;
   if(dec > 0 && dec_part != "") res += "," + dec_part;
   return res;
}

// Compute next session open UTC (Asia -> London -> NY -> Asia) or Next Day 00:00 UTC for TF >= H1
void ComputeNextSessionResumeGMT(const ENUM_TIMEFRAMES tf, datetime &out_resume_gmt, string &out_label)
{
   datetime now_gmt = TimeGMT();
   MqlDateTime dt;
   TimeToStruct(now_gmt, dt);
   datetime today_00 = now_gmt - (dt.hour * 3600 + dt.min * 60 + dt.sec);

   if(tf >= PERIOD_H1)
   {
      out_resume_gmt = today_00 + 86400; // Next day 00:00 UTC (07:00 WIB)
      out_label      = "NEXTDAY";
      return;
   }

   int h_asia = MathMax(0, MathMin(23, InpAsiaOpenUTC));
   int h_ldn  = MathMax(0, MathMin(23, InpLondonOpenUTC));
   int h_ny   = MathMax(0, MathMin(23, InpNYOpenUTC));

   if(dt.hour < h_asia)
   {
      out_resume_gmt = today_00 + (h_asia * 3600);
      out_label      = "ASIA";
   }
   else if(dt.hour < h_ldn)
   {
      out_resume_gmt = today_00 + (h_ldn * 3600);
      out_label      = "LDN";
   }
   else if(dt.hour < h_ny)
   {
      out_resume_gmt = today_00 + (h_ny * 3600);
      out_label      = "NY";
   }
   else
   {
      out_resume_gmt = today_00 + 86400 + (h_asia * 3600);
      out_label      = "ASIA";
   }
}

void ResetMonthlyStats(const int yr, const int mon)
{
   g_monthly.year                = yr;
   g_monthly.month               = mon;
   g_monthly.start_balance       = AccountInfoDouble(ACCOUNT_BALANCE);
   g_monthly.peak_equity         = AccountInfoDouble(ACCOUNT_EQUITY);
   g_monthly.max_eq_dd_money     = 0.0;
   g_monthly.max_eq_dd_pct       = 0.0;
   g_monthly.max_eq_dd_time      = 0;
   g_monthly.total_cycles        = 0;
   g_monthly.win_cycles          = 0;
   g_monthly.loss_cycles         = 0;
   g_monthly.be_cycles           = 0;
   for(int w = 0; w < 4; w++) g_monthly.wave_wins[w] = 0;
   g_monthly.cur_cyc_win_streak  = 0;
   g_monthly.cur_cyc_loss_streak = 0;
   g_monthly.max_cyc_win_streak  = 0;
   g_monthly.max_cyc_loss_streak = 0;
   g_monthly.session_pause_count = 0;
   g_monthly.dd20_alert_count    = 0;
}

void EnsureMonthlyRollover()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   if(g_monthly.year != dt.year || g_monthly.month != dt.mon || g_monthly.start_balance <= 0.0)
   {
      ResetMonthlyStats(dt.year, dt.mon);
      SyncRuleIdsAndSave();
      WriteMonthlyReportTxt(true);
   }
}

void RecordCycleOutcome(const int r, const bool won, const int won_wave)
{
   EnsureMonthlyRollover();
   g_monthly.total_cycles++;
   if(won)
   {
      g_monthly.win_cycles++;
      int w_idx = MathMax(0, MathMin(3, won_wave));
      g_monthly.wave_wins[w_idx]++;
      g_monthly.cur_cyc_win_streak++;
      g_monthly.cur_cyc_loss_streak = 0;
      if(g_monthly.cur_cyc_win_streak > g_monthly.max_cyc_win_streak)
         g_monthly.max_cyc_win_streak = g_monthly.cur_cyc_win_streak;

      // Update baseline balance for hardcoded 20% DD alert after every profit cycle
      double bal = AccountInfoDouble(ACCOUNT_BALANCE);
      if(bal > 0.0)
      {
         g_last_profit_cycle_balance = bal;
         g_dd20_alert_sent           = false;
      }
   }
   else
   {
      g_monthly.loss_cycles++;
      g_monthly.cur_cyc_loss_streak++;
      g_monthly.cur_cyc_win_streak = 0;
      if(g_monthly.cur_cyc_loss_streak > g_monthly.max_cyc_loss_streak)
         g_monthly.max_cyc_loss_streak = g_monthly.cur_cyc_loss_streak;
   }
   SyncRuleIdsAndSave();
   WriteMonthlyReportTxt(true);
}

// HARDCODED MANDATORY PUSH NOTIFICATION when Equity Drawdown >= 20% vs Last Profit Cycle Balance
// Suggests withdrawing 90% of current Balance with currency and dot thousands separators.
void CheckHardcodedDrawdownAlert()
{
   EnsureMonthlyRollover();

   double cur_bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double cur_eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   if(cur_bal <= 0.0) return;

   if(g_last_profit_cycle_balance <= 0.0)
      g_last_profit_cycle_balance = cur_bal;

   // Update Realtime Monthly Peak Equity & Max Equity Drawdown
   bool new_dd_record = false;
   if(cur_eq > g_monthly.peak_equity)
      g_monthly.peak_equity = cur_eq;
   if(g_monthly.peak_equity > 0.0)
   {
      double eq_dd_m = MathMax(0.0, g_monthly.peak_equity - cur_eq);
      double eq_dd_p = (eq_dd_m / g_monthly.peak_equity) * 100.0;
      if(eq_dd_m > g_monthly.max_eq_dd_money)
      {
         g_monthly.max_eq_dd_money = eq_dd_m;
         g_monthly.max_eq_dd_time  = TimeCurrent();
         new_dd_record = true;
      }
      if(eq_dd_p > g_monthly.max_eq_dd_pct)
      {
         g_monthly.max_eq_dd_pct  = eq_dd_p;
         g_monthly.max_eq_dd_time = TimeCurrent();
         new_dd_record = true;
      }
   }

   // >= 20% Drawdown Check vs Last Profit Cycle Balance (toggleable via g_notif_dd / BTN_NOTIF_DD)
   double dd_from_ref = ((g_last_profit_cycle_balance - cur_eq) / g_last_profit_cycle_balance) * 100.0;
   if(g_notif_dd && !g_dd20_alert_sent && dd_from_ref >= 20.0)
   {
      g_dd20_alert_sent = true;
      g_monthly.dd20_alert_count++;
      string cur = AccountCurrencySafe();
      double withdraw_90 = cur_bal * 0.90;
      string msg = StringFormat(
         "[PERINGATAN DD >= 20%%] Drawdown %.2f%% dari Balance Siklus Profit Terakhir (%s %s) | "
         "Equity: %s %s | Balance: %s %s | SARAN PENARIKAN (90%% Balance): %s %s",
         dd_from_ref,
         FormatMoneyWithDotSep(g_last_profit_cycle_balance, 2), cur,
         FormatMoneyWithDotSep(cur_eq, 2), cur,
         FormatMoneyWithDotSep(cur_bal, 2), cur,
         FormatMoneyWithDotSep(withdraw_90, 2), cur
      );
      DispatchPushAndAlert(msg, g_notif_dd);
      SyncRuleIdsAndSave();
      WriteMonthlyReportTxt(true);
      return;
   }

   if(new_dd_record)
      WriteMonthlyReportTxt(false);
}

// REALTIME MONTHLY BACKTEST-STYLE REPORT (.TXT) SEPARATED BY YEAR & MONTH ONLY
string GetMonthlyReportFileName()
{
   return StringFormat("SREV2_Report_%04d-%02d.txt", g_monthly.year, g_monthly.month);
}

void WriteMonthlyReportTxt(const bool force = false)
{
   EnsureMonthlyRollover();
   datetime now_t = TimeCurrent();
   if(!force && (now_t - g_last_report_write_time) < 2) return;
   g_last_report_write_time = now_t;

   MqlDateTime mdt;
   ZeroMemory(mdt);
   mdt.year = g_monthly.year;
   mdt.mon  = g_monthly.month;
   mdt.day  = 1;
   datetime month_start = StructToTime(mdt);

   double gross_profit = 0.0, gross_loss = 0.0, net_profit = 0.0;
   double total_swap = 0.0, total_comm = 0.0;
   int    total_trades = 0, win_trades = 0, loss_trades = 0, be_trades = 0;
   int    long_trades = 0, long_wins = 0, short_trades = 0, short_wins = 0;
   double largest_win = 0.0, largest_loss = 0.0;
   int    cur_w = 0, cur_l = 0, max_consec_w = 0, max_consec_l = 0;

   double run_bal = g_monthly.start_balance;
   double peak_bal = run_bal;
   double max_bal_dd_m = 0.0, max_bal_dd_p = 0.0;

   string sym_names[32];
   int    sym_trades[32];
   int    sym_wins[32];
   double sym_net[32];
   int    sym_cnt = 0;

   // Select 45 days prior to month_start so opening deals (DEAL_ENTRY_IN) of positions carried into this month are also captured.
   // Fixes brokers that set DEAL_MAGIC = 0 and overwrite DEAL_COMMENT ("[tp ...]"/"[sl ...]") on server-triggered closing deals!
   datetime scan_from = (month_start > 45 * 86400) ? (month_start - 45 * 86400) : 0;
   if(HistorySelect(scan_from, now_t))
   {
      int deals = HistoryDealsTotal();
      ulong  ea_pos_ids[];
      string ea_pos_cmts[];
      int    ea_pos_cnt = 0;

      // Pass 1: Collect all position IDs opened by this EA (DEAL_ENTRY_IN always carries our Magic & original Comment)
      for(int d = 0; d < deals; d++)
      {
         ulong dtkt = HistoryDealGetTicket(d);
         if(dtkt == 0) continue;
         long entry = HistoryDealGetInteger(dtkt, DEAL_ENTRY);
         if(entry != DEAL_ENTRY_IN && entry != DEAL_ENTRY_INOUT) continue;
         if((ulong)HistoryDealGetInteger(dtkt, DEAL_MAGIC) != InpMagicNumber) continue;
         ulong pid = (ulong)HistoryDealGetInteger(dtkt, DEAL_POSITION_ID);
         if(pid == 0) continue;
         int sz = ea_pos_cnt;
         ArrayResize(ea_pos_ids,  sz + 1, 256);
         ArrayResize(ea_pos_cmts, sz + 1, 256);
         ea_pos_ids[sz]  = pid;
         ea_pos_cmts[sz] = HistoryDealGetString(dtkt, DEAL_COMMENT);
         ea_pos_cnt++;
      }

      // Pass 2: Evaluate all closing deals inside the current month belonging to this EA
      for(int d = 0; d < deals; d++)
      {
         ulong dtkt = HistoryDealGetTicket(d);
         if(dtkt == 0) continue;
         datetime dtime = (datetime)HistoryDealGetInteger(dtkt, DEAL_TIME);
         if(dtime < month_start) continue;
         long entry = HistoryDealGetInteger(dtkt, DEAL_ENTRY);
         if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY) continue;

         ulong dmagic = (ulong)HistoryDealGetInteger(dtkt, DEAL_MAGIC);
         ulong dpos   = (ulong)HistoryDealGetInteger(dtkt, DEAL_POSITION_ID);
         string dcmt  = HistoryDealGetString(dtkt, DEAL_COMMENT);

         bool belongs_to_ea = (dmagic == InpMagicNumber);
         if(dpos > 0)
         {
            for(int p = ea_pos_cnt - 1; p >= 0; p--)
            {
               if(ea_pos_ids[p] == dpos)
               {
                  belongs_to_ea = true;
                  if(ea_pos_cmts[p] != "") dcmt = ea_pos_cmts[p];
                  break;
               }
            }
         }
         if(!belongs_to_ea) continue;

         double prof = HistoryDealGetDouble(dtkt, DEAL_PROFIT);
         double swp  = HistoryDealGetDouble(dtkt, DEAL_SWAP);
         double com  = HistoryDealGetDouble(dtkt, DEAL_COMMISSION);
         double net  = prof + swp + com;
         long   dtype= HistoryDealGetInteger(dtkt, DEAL_TYPE); // Closing deal: SELL closes LONG, BUY closes SHORT
         string dsym = HistoryDealGetString(dtkt, DEAL_SYMBOL);
         string dtf_str = TimeframeToShortStr(_Period);
         int dr = -1, dw = -1; bool drn = false;
         if(ParseSRComment(dcmt, dr, dw, drn) && dr >= 0 && dr < ArraySize(g_rules))
            dtf_str = TimeframeToShortStr(g_rules[dr].timeframe);
         else
         {
            for(int rr = 0; rr < ArraySize(g_rules); rr++)
               if(g_rules[rr].symbol == dsym) { dtf_str = TimeframeToShortStr(g_rules[rr].timeframe); break; }
         }
         string sym_tf_key = dsym + " (" + dtf_str + ")";

         total_trades++;
         net_profit += net;
         total_swap += swp;
         total_comm += com;

         bool is_long = (dtype == DEAL_TYPE_SELL);
         if(is_long) long_trades++; else short_trades++;

         if(net > 0.0001)
         {
            win_trades++;
            gross_profit += net;
            if(is_long) long_wins++; else short_wins++;
            if(net > largest_win) largest_win = net;
            cur_w++; cur_l = 0;
            if(cur_w > max_consec_w) max_consec_w = cur_w;
         }
         else if(net < -0.0001)
         {
            loss_trades++;
            gross_loss += net; // negative
            if(net < largest_loss) largest_loss = net;
            cur_l++; cur_w = 0;
            if(cur_l > max_consec_l) max_consec_l = cur_l;
         }
         else
         {
            be_trades++;
            cur_w = 0; cur_l = 0;
         }

         run_bal += net;
         if(run_bal > peak_bal) peak_bal = run_bal;
         double bdd_m = MathMax(0.0, peak_bal - run_bal);
         double bdd_p = (peak_bal > 0.0) ? ((bdd_m / peak_bal) * 100.0) : 0.0;
         if(bdd_m > max_bal_dd_m) max_bal_dd_m = bdd_m;
         if(bdd_p > max_bal_dd_p) max_bal_dd_p = bdd_p;

         int sidx = -1;
         for(int s = 0; s < sym_cnt; s++)
            if(sym_names[s] == sym_tf_key) { sidx = s; break; }
         if(sidx < 0 && sym_cnt < 32)
         {
            sidx = sym_cnt++;
            sym_names[sidx]  = sym_tf_key;
            sym_trades[sidx] = 0;
            sym_wins[sidx]   = 0;
            sym_net[sidx]    = 0.0;
         }
         if(sidx >= 0)
         {
            sym_trades[sidx]++;
            if(net > 0.0001) sym_wins[sidx]++;
            sym_net[sidx] += net;
         }
      }
   }

   double cur_bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double cur_eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   string cur     = AccountCurrencySafe();

   double ret_pct     = (g_monthly.start_balance > 0.0) ? ((net_profit / g_monthly.start_balance) * 100.0) : 0.0;
   double pf          = (MathAbs(gross_loss) > 0.0001) ? (gross_profit / MathAbs(gross_loss)) : (gross_profit > 0.0 ? 99.99 : 0.0);
   double exp_payoff  = (total_trades > 0) ? (net_profit / (double)total_trades) : 0.0;
   double rec_factor  = (g_monthly.max_eq_dd_money > 0.0001) ? (net_profit / g_monthly.max_eq_dd_money) : 0.0;
   double wr_trade    = (total_trades > 0) ? ((double)win_trades / (double)total_trades * 100.0) : 0.0;
   double wr_long     = (long_trades  > 0) ? ((double)long_wins  / (double)long_trades  * 100.0) : 0.0;
   double wr_short    = (short_trades > 0) ? ((double)short_wins / (double)short_trades * 100.0) : 0.0;
   double avg_win     = (win_trades   > 0) ? (gross_profit / (double)win_trades) : 0.0;
   double avg_loss    = (loss_trades  > 0) ? (MathAbs(gross_loss) / (double)loss_trades) : 0.0;
   double actual_rr   = (avg_loss > 0.0001) ? (avg_win / avg_loss) : 0.0;
   double wr_cycle    = (g_monthly.total_cycles > 0) ? ((double)g_monthly.win_cycles / (double)g_monthly.total_cycles * 100.0) : 0.0;

   int h = FileOpen(GetMonthlyReportFileName(), FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(h == INVALID_HANDLE) return;

   FileWriteString(h, "======================================================================\r\n");
   FileWriteString(h, StringFormat("  STOP-REVERSE EXPV2 — REALTIME MONTHLY REPORT (%04d-%02d)\r\n", g_monthly.year, g_monthly.month));
   FileWriteString(h, "======================================================================\r\n");
   FileWriteString(h, StringFormat("Account       : %I64d (%s) | Magic: %I64u\r\n", AccountInfoInteger(ACCOUNT_LOGIN), cur, InpMagicNumber));
   FileWriteString(h, StringFormat("Chart Context : %s (%s)\r\n", _Symbol, TimeframeToShortStr(_Period)));
   FileWriteString(h, StringFormat("Last Updated  : %s (Server) | %s (UTC)\r\n", TimeToString(now_t, TIME_DATE|TIME_SECONDS), TimeToString(TimeGMT(), TIME_DATE|TIME_SECONDS)));
   FileWriteString(h, "----------------------------------------------------------------------\r\n");
   FileWriteString(h, "[0] CONFIGURED RULES (SYMBOL & TIMEFRAME)\r\n");
   if(ArraySize(g_rules) == 0)
      FileWriteString(h, "  (No rules configured)\r\n");
   else
   {
      for(int rr = 0; rr < ArraySize(g_rules); rr++)
      {
         string rdir = (g_rules[rr].direction == TRADE_DIR_BUY ? "BUY" : (g_rules[rr].direction == TRADE_DIR_SELL ? "SELL" : "BOTH"));
         FileWriteString(h, StringFormat("  Rule #%d : %-10s | TF: %-4s | Dir: %-4s | Status: %s\r\n",
                                         rr + 1, g_rules[rr].symbol, TimeframeToShortStr(g_rules[rr].timeframe),
                                         rdir, (g_rules[rr].active ? "ACTIVE" : "PAUSED")));
      }
   }
   FileWriteString(h, "----------------------------------------------------------------------\r\n");
   FileWriteString(h, "[1] PERFORMANCE SUMMARY\r\n");
   FileWriteString(h, StringFormat("Starting Balance (Month) : %s %s\r\n", FormatMoneyWithDotSep(g_monthly.start_balance, 2), cur));
   FileWriteString(h, StringFormat("Current Balance          : %s %s\r\n", FormatMoneyWithDotSep(cur_bal, 2), cur));
   FileWriteString(h, StringFormat("Current Equity           : %s %s\r\n", FormatMoneyWithDotSep(cur_eq, 2), cur));
   FileWriteString(h, StringFormat("Net Profit               : %s %s\r\n", FormatMoneyWithDotSep(net_profit, 2), cur));
   FileWriteString(h, StringFormat("Return %%                 : %.2f%%\r\n", ret_pct));
   FileWriteString(h, StringFormat("Gross Profit             : %s %s\r\n", FormatMoneyWithDotSep(gross_profit, 2), cur));
   FileWriteString(h, StringFormat("Gross Loss               : %s %s\r\n", FormatMoneyWithDotSep(gross_loss, 2), cur));
   FileWriteString(h, StringFormat("Total Swap / Commission  : %s / %s %s\r\n", FormatMoneyWithDotSep(total_swap, 2), FormatMoneyWithDotSep(total_comm, 2), cur));
   FileWriteString(h, StringFormat("Profit Factor            : %.2f\r\n", pf));
   FileWriteString(h, StringFormat("Expected Payoff          : %s %s\r\n", FormatMoneyWithDotSep(exp_payoff, 2), cur));
   FileWriteString(h, StringFormat("Recovery Factor          : %.2f\r\n", rec_factor));
   FileWriteString(h, StringFormat("Max Equity DD            : %s %s (%.2f%%) @ %s\r\n",
                                   FormatMoneyWithDotSep(g_monthly.max_eq_dd_money, 2), cur, g_monthly.max_eq_dd_pct,
                                   (g_monthly.max_eq_dd_time > 0 ? TimeToString(g_monthly.max_eq_dd_time, TIME_DATE|TIME_MINUTES) : "-")));
   FileWriteString(h, StringFormat("Max Balance DD           : %s %s (%.2f%%)\r\n", FormatMoneyWithDotSep(max_bal_dd_m, 2), cur, max_bal_dd_p));
   FileWriteString(h, StringFormat("Last Profit Cycle Ref    : %s %s\r\n", FormatMoneyWithDotSep(g_last_profit_cycle_balance, 2), cur));
   FileWriteString(h, "----------------------------------------------------------------------\r\n");
   FileWriteString(h, "[2] TRADE STATISTICS\r\n");
   FileWriteString(h, StringFormat("Total Trades             : %d (Win: %d | Loss: %d | BE: %d)\r\n", total_trades, win_trades, loss_trades, be_trades));
   FileWriteString(h, StringFormat("Winrate Trade            : %.2f%%\r\n", wr_trade));
   FileWriteString(h, StringFormat("Long Trades              : %d (Winrate: %.2f%%)\r\n", long_trades, wr_long));
   FileWriteString(h, StringFormat("Short Trades             : %d (Winrate: %.2f%%)\r\n", short_trades, wr_short));
   FileWriteString(h, StringFormat("Average Win              : %s %s\r\n", FormatMoneyWithDotSep(avg_win, 2), cur));
   FileWriteString(h, StringFormat("Average Loss             : -%s %s\r\n", FormatMoneyWithDotSep(avg_loss, 2), cur));
   FileWriteString(h, StringFormat("Actual Reward:Risk Ratio : 1 : %.2f\r\n", actual_rr));
   FileWriteString(h, StringFormat("Largest Profit Trade     : %s %s\r\n", FormatMoneyWithDotSep(largest_win, 2), cur));
   FileWriteString(h, StringFormat("Largest Loss Trade       : %s %s\r\n", FormatMoneyWithDotSep(largest_loss, 2), cur));
   FileWriteString(h, StringFormat("Max Consecutive Wins     : %d\r\n", max_consec_w));
   FileWriteString(h, StringFormat("Max Consecutive Losses   : %d\r\n", max_consec_l));
   FileWriteString(h, "----------------------------------------------------------------------\r\n");
   FileWriteString(h, "[3] CYCLE (SIKLUS) STATISTICS\r\n");
   FileWriteString(h, StringFormat("Total Siklus (Win/Loss)  : %d (Profit: %d | Loss/MaxLoss: %d | BE Neutral: %d)\r\n",
                                   g_monthly.total_cycles, g_monthly.win_cycles, g_monthly.loss_cycles, g_monthly.be_cycles));
   FileWriteString(h, StringFormat("Winrate Siklus           : %.2f%% (BE tidak dihitung Win/Loss)\r\n", wr_cycle));
   FileWriteString(h, StringFormat("Wave Win Distribution    : W0=%d | W1=%d | W2=%d | W3+=%d\r\n",
                                   g_monthly.wave_wins[0], g_monthly.wave_wins[1], g_monthly.wave_wins[2], g_monthly.wave_wins[3]));
   FileWriteString(h, StringFormat("Max Consec Cycle Wins    : %d\r\n", g_monthly.max_cyc_win_streak));
   FileWriteString(h, StringFormat("Max Consec Cycle Losses  : %d\r\n", g_monthly.max_cyc_loss_streak));
   FileWriteString(h, StringFormat("Session Pauses (3x Loss) : %d\r\n", g_monthly.session_pause_count));
   FileWriteString(h, StringFormat("Hardcoded DD>=20%% Alerts : %d\r\n", g_monthly.dd20_alert_count));
   FileWriteString(h, "----------------------------------------------------------------------\r\n");
   FileWriteString(h, "[4] PER-SYMBOL & TIMEFRAME BREAKDOWN\r\n");
   if(sym_cnt == 0)
      FileWriteString(h, "  (No closed trades recorded this month yet)\r\n");
   else
   {
      for(int s = 0; s < sym_cnt; s++)
      {
         double swr = (sym_trades[s] > 0) ? ((double)sym_wins[s] / (double)sym_trades[s] * 100.0) : 0.0;
         FileWriteString(h, StringFormat("  %-18s | Trades: %4d | Winrate: %6.2f%% | Net: %s %s\r\n",
                                         sym_names[s], sym_trades[s], swr, FormatMoneyWithDotSep(sym_net[s], 2), cur));
      }
   }
   FileWriteString(h, "======================================================================\r\n");
   FileClose(h);
}

//+------------------------------------------------------------------+
//| RISK DEFAULT HELPER, JOURNAL FORMATTER & QUIET HOURS (JAM SEPI)  |
//+------------------------------------------------------------------+
double GetDefaultLotValueForMode(const ENUM_LOT_MODE mode)
{
   if(mode == LOT_FIXED)      return MathMax(0.01, InpFixedLot);
   if(mode == LOT_RISK_PCT)   return MathMax(0.01, InpRiskPct);
   return MathMax(0.01, InpRiskMoney);
}

string FormatRiskSummary(const ENUM_LOT_MODE mode, const double lot_val, const double risk_money,
                         const double exec_lot, const double mult_x = 1.0)
{
   string cur = AccountCurrencySafe();
   string m_tag = (mult_x > 1.001) ? StringFormat(" [%.1fx]", mult_x) : "";
   if(mode == LOT_RISK_PCT)
      return StringFormat("Risk: %.2f%%%s (%.2f %s) | Lot: %.2f", lot_val * mult_x, m_tag, risk_money, cur, exec_lot);
   if(mode == LOT_RISK_MONEY)
      return StringFormat("Risk: %.2f %s%s | Lot: %.2f", risk_money, cur, m_tag, exec_lot);
   return StringFormat("Fixed Lot: %.2f%s (Est.Risk: %.2f %s)", exec_lot, m_tag, risk_money, cur);
}

bool IsCryptoSymbol(const string sym)
{
   string u = sym;
   StringToUpper(u);
   string path = SymbolInfoString(sym, SYMBOL_PATH);
   StringToUpper(path);
   string desc = SymbolInfoString(sym, SYMBOL_DESCRIPTION);
   StringToUpper(desc);

   if(StringFind(path, "CRYPTO") >= 0 || StringFind(desc, "CRYPTO") >= 0 || StringFind(desc, "BITCOIN") >= 0 || StringFind(desc, "ETHEREUM") >= 0)
      return true;

   string tokens[16] = {"BTC", "ETH", "SOL", "XRP", "BNB", "ADA", "DOGE", "LTC", "DOT", "AVAX", "LINK", "TON", "MATIC", "TRX", "SHIB", "BCH"};
   for(int i = 0; i < 16; i++)
      if(StringFind(u, tokens[i]) == 0 || StringFind(u, tokens[i] + "USD") >= 0 || StringFind(u, tokens[i] + "USDT") >= 0)
         return true;
   return false;
}

bool IsHourInRangeUTC(const int cur_hour, const int start_h, const int end_h)
{
   int s = MathMax(0, MathMin(23, start_h));
   int e = MathMax(0, MathMin(23, end_h));
   if(s == e) return false;
   if(s < e)  return (cur_hour >= s && cur_hour < e);
   return (cur_hour >= s || cur_hour < e);
}

bool IsInQuietHoursUTC(const string sym, const datetime now_gmt)
{
   MqlDateTime dt;
   TimeToStruct(now_gmt, dt);
   bool is_crypto = IsCryptoSymbol(sym);
   if(is_crypto)
   {
      if(!InpEnableCryptoQuietHours) return false;
      return IsHourInRangeUTC(dt.hour, InpCryptoQuietStartUTC, InpCryptoQuietEndUTC);
   }
   if(!InpEnableQuietHours) return false;
   return IsHourInRangeUTC(dt.hour, InpQuietStartUTC, InpQuietEndUTC);
}

//+------------------------------------------------------------------+
//| SL & TP CALCULATORS (DEFAULT: SL 100% ATR RULE TF, TP 1:1)       |
//+------------------------------------------------------------------+
double ComputeStopLossPrice(const string sym, const ENUM_TIMEFRAMES tf, const ENUM_POSITION_TYPE ptype,
                            const double anchor_price, const double entry_price, const double spread,
                            const int digits, const ENUM_SL_MODE sl_mode, const double sl_val,
                            const string sl_tgt_b, const string sl_tgt_s)
{
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(pt <= 0) pt = 0.00001;
   long stops_level = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
   double min_stop_dist = stops_level * pt + spread + (2.0 * pt);

   if(sl_mode == SL_MODE_ATR_PCT || sl_mode == SL_MODE_CURR_TR || sl_mode == SL_MODE_M5_ATR || sl_mode == SL_MODE_2BAR_RANGE)
   {
      double pct = (sl_val > 0.0) ? (sl_val / 100.0) : 1.0;
      double raw_dist = 0.0;
      if(sl_mode == SL_MODE_ATR_PCT)
         raw_dist = CalculateATR100(sym, tf, InpATRPeriod); // Strictly Rule TF
      else if(sl_mode == SL_MODE_CURR_TR)
      {
         double tr0 = GetTrueRange(sym, tf, 0);
         double tr1 = GetTrueRange(sym, tf, 1);
         double ref_tr = MathMax(tr0, tr1);
         raw_dist = ref_tr;
      }
      else if(sl_mode == SL_MODE_M5_ATR)
         raw_dist = CalculateATR100(sym, PERIOD_M5, InpATRPeriod); // Fixed M5 ATR
      else
      {
         double r0 = MathMax(0.0, iHigh(sym, tf, 0) - iLow(sym, tf, 0));
         double r1 = MathMax(0.0, iHigh(sym, tf, 1) - iLow(sym, tf, 1));
         raw_dist  = r0 + r1; // Candle range berjalan (Bar 0) + 1 candle sebelumnya (Bar 1)
      }
      if(raw_dist <= 0.0) raw_dist = CalculateATR100(sym, tf, InpATRPeriod);

      double buffer  = raw_dist * pct;
      double buy_spr = (anchor_price >= entry_price - pt) ? spread : 0.0;
      double res     = (ptype == POSITION_TYPE_BUY) ? (anchor_price - buffer - buy_spr) : (anchor_price + buffer + spread);
      if(ptype == POSITION_TYPE_BUY  && (entry_price - res) < min_stop_dist) res = entry_price - min_stop_dist;
      if(ptype == POSITION_TYPE_SELL && (res - entry_price) < min_stop_dist) res = entry_price + min_stop_dist;
      return NormalizeDouble(res, digits);
   }

   if(sl_mode == SL_MODE_RANGE)
   {
      double pips = (sl_val > 0.0) ? sl_val : 15.0;
      double buffer = MathMax(pips * GetSmartPipSize(sym), min_stop_dist);
      return (ptype == POSITION_TYPE_BUY) ? NormalizeDouble(entry_price - buffer, digits)
                                          : NormalizeDouble(entry_price + buffer, digits);
   }

   if(sl_mode == SL_MODE_TARGET)
   {
      if(ptype == POSITION_TYPE_BUY)
      {
         double tgt = ParseDoubleClean(sl_tgt_b);
         if(tgt > 0.0 && (entry_price - tgt) >= min_stop_dist)
            return NormalizeDouble(tgt, digits);
         double safe_sl = (entry_price - spread) - min_stop_dist;
         if(anchor_price > 0.0 && (anchor_price - 2.0 * pt) < safe_sl)
            safe_sl = anchor_price - 2.0 * pt;
         return NormalizeDouble(safe_sl, digits);
      }
      else
      {
         double tgt = ParseDoubleClean(sl_tgt_s);
         if(tgt > 0.0 && (tgt - entry_price) >= min_stop_dist)
            return NormalizeDouble(tgt, digits);
         double safe_sl = (entry_price + spread) + min_stop_dist;
         if(anchor_price > 0.0 && (anchor_price + spread + 2.0 * pt) > safe_sl)
            safe_sl = anchor_price + spread + 2.0 * pt;
         return NormalizeDouble(safe_sl, digits);
      }
   }

   double def_atr = CalculateATR100(sym, tf, InpATRPeriod);
   return (ptype == POSITION_TYPE_BUY) ? NormalizeDouble(anchor_price - def_atr, digits)
                                       : NormalizeDouble(anchor_price + def_atr + spread, digits);
}

double ComputeTakeProfitPrice(const string sym, const ENUM_POSITION_TYPE ptype,
                              const double entry_price, const double sl_price, const double spread,
                              const int digits, const ENUM_TP_MODE tp_mode, const double rr_ratio,
                              const string tp_tgt_b, const string tp_tgt_s, const double rr_mult = 1.0)
{
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(pt <= 0) pt = 0.00001;
   long stops_level = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
   double min_stop_dist = stops_level * pt;

   if(tp_mode == TP_MODE_RR)
   {
      double sl_dist = MathAbs(entry_price - sl_price);
      double rr = ((rr_ratio > 0.0) ? rr_ratio : 1.0) * rr_mult;
      if(ptype == POSITION_TYPE_BUY)
         return NormalizeDouble(entry_price + (sl_dist * rr) + spread, digits);
      else
         return NormalizeDouble(entry_price - (sl_dist * rr) - spread, digits);
   }

   if(tp_mode == TP_MODE_TARGET)
   {
      if(ptype == POSITION_TYPE_BUY)
      {
         double tgt = ParseDoubleClean(tp_tgt_b);
         if(tgt > 0.0 && tgt > entry_price && (tgt - entry_price) >= min_stop_dist)
         {
            double dist = (tgt - entry_price) * rr_mult;
            return NormalizeDouble(entry_price + dist, digits);
         }
         return 0.0;
      }
      else
      {
         double tgt = ParseDoubleClean(tp_tgt_s);
         if(tgt > 0.0 && tgt < entry_price && (entry_price - tgt) >= min_stop_dist)
         {
            double dist = (entry_price - tgt) * rr_mult;
            return NormalizeDouble(entry_price - dist, digits);
         }
         return 0.0;
      }
   }
   return 0.0;
}

//+------------------------------------------------------------------+
//| FLEXIBLE PRICE FILTER EVALUATION                                 |
//+------------------------------------------------------------------+
bool EvaluatePriceFilter(double price, string filter_str)
{
   StringTrimLeft(filter_str);
   StringTrimRight(filter_str);
   StringToUpper(filter_str);

   if(filter_str == "" || filter_str == "ALL" || filter_str == "BEBAS" || filter_str == "FREE")
      return true;

   int dash_pos = StringFind(filter_str, "-");
   if(dash_pos > 0)
   {
      double min_val = ParseDoubleClean(StringSubstr(filter_str, 0, dash_pos));
      double max_val = ParseDoubleClean(StringSubstr(filter_str, dash_pos + 1));
      if(min_val > max_val) { double t = min_val; min_val = max_val; max_val = t; }
      return (min_val > 0.0 && max_val > 0.0 && price >= min_val && price <= max_val);
   }

   if(StringFind(filter_str, "<=") == 0 || StringFind(filter_str, "=<") == 0)
      return (price <= ParseDoubleClean(StringSubstr(filter_str, 2)));
   if(StringFind(filter_str, ">=") == 0 || StringFind(filter_str, "=>") == 0)
      return (price >= ParseDoubleClean(StringSubstr(filter_str, 2)));
   if(StringFind(filter_str, "<") == 0)
      return (price < ParseDoubleClean(StringSubstr(filter_str, 1)));
   if(StringFind(filter_str, ">") == 0)
      return (price > ParseDoubleClean(StringSubstr(filter_str, 1)));

   return false;
}

//+------------------------------------------------------------------+
//| 3 SIGNAL DETECTORS (IDENTICAL CORE LOGIC TO MULTIRULE)           |
//+------------------------------------------------------------------+
bool IsStrongBullishEngulfingBreak(const string sym, const ENUM_TIMEFRAMES tf, const int shift,
                                   double &out_broken_low, double &out_cur_price)
{
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   if(CopyRates(sym, tf, shift, 3, rates) < 3) return false;

   double cur_open   = rates[0].open;
   double cur_close  = rates[0].close;
   double cur_high   = rates[0].high;
   double cur_low    = rates[0].low;
   double prev_open  = rates[1].open;
   double prev_close = rates[1].close;
   double prev_high  = rates[1].high;
   double prev_low   = rates[1].low;

   out_cur_price  = cur_close;
   out_broken_low = prev_low;

   if(prev_close >= prev_open) return false;

   bool is_bullish_running = (cur_close > cur_open);
   bool is_breaking_high   = (cur_close >= prev_high || cur_high >= prev_high);
   bool is_covering_low    = (cur_low <= prev_low);
   bool is_stronger_body   = ((cur_close - cur_open) > (prev_open - prev_close) * InpBodyRatioMult);

   return (is_bullish_running && is_breaking_high && is_covering_low && is_stronger_body);
}

bool IsStrongBearishEngulfingBreak(const string sym, const ENUM_TIMEFRAMES tf, const int shift,
                                   double &out_broken_high, double &out_cur_price)
{
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   if(CopyRates(sym, tf, shift, 3, rates) < 3) return false;

   double cur_open   = rates[0].open;
   double cur_close  = rates[0].close;
   double cur_high   = rates[0].high;
   double cur_low    = rates[0].low;
   double prev_open  = rates[1].open;
   double prev_close = rates[1].close;
   double prev_high  = rates[1].high;
   double prev_low   = rates[1].low;

   out_cur_price   = cur_close;
   out_broken_high = prev_high;

   if(prev_close <= prev_open) return false;

   bool is_bearish_running = (cur_close < cur_open);
   bool is_breaking_low    = (cur_close <= prev_low || cur_low <= prev_low);
   bool is_covering_high   = (cur_high >= prev_high);
   bool is_stronger_body   = ((cur_open - cur_close) > (prev_close - prev_open) * InpBodyRatioMult);

   return (is_bearish_running && is_breaking_low && is_covering_high && is_stronger_body);
}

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
   if(total_range <= 0.0) return false;

   double body_top     = MathMax(cur_open, cur_close);
   double body_bottom  = MathMin(cur_open, cur_close);
   double body_size    = body_top - body_bottom;
   double lower_shadow = body_bottom - cur_low;
   double upper_shadow = cur_high - body_top;

   if(lower_shadow < 0.55 * total_range) return false;
   if(upper_shadow > 0.15 * total_range) return false;
   if(cur_close < cur_open && body_size > 0.25 * total_range) return false;
   if(cur_low >= prev_low) return false;
   return true;
}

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
   if(total_range <= 0.0) return false;

   double body_top     = MathMax(cur_open, cur_close);
   double body_bottom  = MathMin(cur_open, cur_close);
   double body_size    = body_top - body_bottom;
   double upper_shadow = cur_high - body_top;
   double lower_shadow = body_bottom - cur_low;

   if(upper_shadow < 0.55 * total_range) return false;
   if(lower_shadow > 0.15 * total_range) return false;
   if(cur_close > cur_open && body_size > 0.25 * total_range) return false;
   if(cur_high <= prev_high) return false;
   return true;
}

int GetCachedIndicator(StochHandleCache &cache[], const string sym, const ENUM_TIMEFRAMES tf, const int kind)
{
   int total = ArraySize(cache);
   for(int i = 0; i < total; i++)
      if(cache[i].sym == sym && cache[i].tf == tf)
         return cache[i].handle;

   if(!SymbolInfoInteger(sym, SYMBOL_SELECT)) SymbolSelect(sym, true);
   int h = INVALID_HANDLE;
   if(kind == 0)      h = iStochastic(sym, tf, InpStochLength, InpStochD, InpStochK, MODE_SMA, STO_LOWHIGH);
   else if(kind == 1) h = iADX(sym, tf, 14);
   else if(kind == 2) h = iMA(sym, tf, 20, 0, MODE_EMA, PRICE_CLOSE);

   if(h != INVALID_HANDLE)
   {
      ArrayResize(cache, total + 1);
      cache[total].sym    = sym;
      cache[total].tf     = tf;
      cache[total].handle = h;
   }
   return h;
}

int GetStochHandle(const string sym, const ENUM_TIMEFRAMES tf)     { return GetCachedIndicator(g_stoch_cache,     sym, tf, 0); }
int GetAdxHandle(const string sym, const ENUM_TIMEFRAMES tf)       { return GetCachedIndicator(g_adx_cache,       sym, tf, 1); }
int GetEmaHandle(const string sym, const ENUM_TIMEFRAMES tf)       { return GetCachedIndicator(g_ema_cache,       sym, tf, 2); }

void ReleaseHandleArray(StochHandleCache &cache[])
{
   for(int i = 0; i < ArraySize(cache); i++)
      if(cache[i].handle != INVALID_HANDLE)
         IndicatorRelease(cache[i].handle);
   ArrayResize(cache, 0);
}

void ReleaseStochCache()
{
   ReleaseHandleArray(g_stoch_cache);
   ReleaseHandleArray(g_adx_cache);
   ReleaseHandleArray(g_ema_cache);
}

double GetAdxValue(const string sym, const ENUM_TIMEFRAMES tf, const int shift = 0)
{
   int h = GetAdxHandle(sym, tf);
   if(h == INVALID_HANDLE || BarsCalculated(h) < (shift + 2)) return -1.0;
   double buf[];
   if(CopyBuffer(h, 0, shift, 1, buf) < 1) return -1.0;
   return buf[0];
}

double GetEma20Value(const string sym, const ENUM_TIMEFRAMES tf, const int shift = 0)
{
   int h = GetEmaHandle(sym, tf);
   if(h == INVALID_HANDLE || BarsCalculated(h) < (shift + 2)) return 0.0;
   double buf[];
   if(CopyBuffer(h, 0, shift, 1, buf) < 1) return 0.0;
   return buf[0];
}

// Anti-Chop Filter (blocks NEW cycle opening ONLY if BOTH ADX < MinADX AND ATR(14) < MinRatio * ATR(50))
bool IsDeadChopRegime(const string sym, const ENUM_TIMEFRAMES tf, const double min_adx, const double min_atr_ratio)
{
   double adx = GetAdxValue(sym, tf, 0);
   if(adx < 0.0) return false; // Indicator still loading -> fail-open
   double atr14 = CalculateATR100(sym, tf, InpATRPeriod);
   double atr50 = CalculateATR100(sym, tf, 50);
   if(atr14 <= 0.0 || atr50 <= 0.0) return false;
   return (adx < min_adx && atr14 < (atr50 * min_atr_ratio));
}

int GetM1StochLookbackBars(const ENUM_TIMEFRAMES tf)
{
   int tf_mins = TimeframeToMinutes(tf);
   return MathMax(6, MathMin(60, tf_mins * 2 + 2));
}

bool IsStochReady(const string sym, const ENUM_TIMEFRAMES tf, const int shift)
{
   int need_tf = shift + MathMax(3, MathMin(5, InpStochRecentBars) + 2);
   int h = GetStochHandle(sym, tf);
   if(h == INVALID_HANDLE || BarsCalculated(h) < need_tf) return false;
   if(tf >= PERIOD_M5)
   {
      int need_m1 = GetM1StochLookbackBars(tf) + 2;
      int h1 = GetStochHandle(sym, PERIOD_M1);
      if(h1 == INVALID_HANDLE || BarsCalculated(h1) < need_m1) return false;
   }
   return true;
}

bool ShouldUseDOMForSymbol(const string sym)
{
   long cmode = SymbolInfoInteger(sym, SYMBOL_CHART_MODE);
   if(cmode == SYMBOL_CHART_MODE_LAST) return true;
   long calc = SymbolInfoInteger(sym, SYMBOL_TRADE_CALC_MODE);
   return (calc == SYMBOL_CALC_MODE_EXCH_STOCKS ||
           calc == SYMBOL_CALC_MODE_EXCH_STOCKS_MOEX ||
           calc == SYMBOL_CALC_MODE_FUTURES ||
           calc == SYMBOL_CALC_MODE_EXCH_FUTURES ||
           calc == SYMBOL_CALC_MODE_EXCH_FUTURES_FORTS ||
           calc == SYMBOL_CALC_MODE_EXCH_BONDS ||
           calc == SYMBOL_CALC_MODE_EXCH_BONDS_MOEX);
}

void PrewarmStochAndBooks()
{
   for(int r = 0; r < ArraySize(g_rules); r++)
   {
      string sym = g_rules[r].symbol;
      GetStochHandle(sym, g_rules[r].timeframe);
      if(g_rules[r].timeframe >= PERIOD_M5)
         GetStochHandle(sym, PERIOD_M1);
      if(g_rules[r].use_anti_chop) GetAdxHandle(sym, g_rules[r].timeframe);
      GetEmaHandle(sym, g_rules[r].timeframe);
      if(ShouldUseDOMForSymbol(sym) && (g_rules[r].enable_tick_filter || g_rules[r].enable_rt_trail_tp))
      {
         bool exists = false;
         for(int b = 0; b < ArraySize(g_book_subs); b++)
            if(g_book_subs[b] == sym) { exists = true; break; }
         if(!exists && MarketBookAdd(sym))
         {
            int sz = ArraySize(g_book_subs);
            ArrayResize(g_book_subs, sz + 1);
            g_book_subs[sz] = sym;
         }
      }
   }
}

void ReleaseMarketBooks()
{
   for(int b = 0; b < ArraySize(g_book_subs); b++)
      MarketBookRelease(g_book_subs[b]);
   ArrayResize(g_book_subs, 0);
}

// Stochastic Reversal Check (OHLC biasa)
// allow_recent_obos = false -> Sinyal STOCH mandiri (ANY): %K wajib masih di <OS / >OB saat bar sinyal & berbelok
// allow_recent_obos = true  -> COMBO ENG+S+HA / HMR+S+HA & POI SMC: cukup %K pernah di <OS / >OB dlm 1..InpStochRecentBars bar terakhir + berbelok searah
// Untuk TF >= M5, jendela pengecekan M1 OB/OS diskalakan proporsional terhadap TF rule (min 2 candle TF rule)
bool CheckStochOnly(const string sym, const ENUM_TIMEFRAMES tf, const int shift, const bool check_buy,
                    const bool allow_recent_obos = false)
{
   int recent_n = allow_recent_obos ? MathMax(1, MathMin(5, InpStochRecentBars)) : 0;
   int need_cnt = shift + MathMax(3, recent_n + 2);
   int stoch_handle = GetStochHandle(sym, tf);
   if(stoch_handle == INVALID_HANDLE || BarsCalculated(stoch_handle) < need_cnt) return false;

   double k_val[];
   if(CopyBuffer(stoch_handle, 0, 0, need_cnt, k_val) < need_cnt) return false;
   ArraySetAsSeries(k_val, true);

   double cur_k   = k_val[shift];
   double prev_k  = k_val[shift + 1];
   double prev2_k = k_val[shift + 2];

   if(check_buy)
   {
      bool stoch_turn = (tf == PERIOD_M1) ? (cur_k > prev_k || cur_k > prev2_k) : (cur_k > prev_k);
      if(!stoch_turn) return false;

      bool os_hit = false;
      for(int k = 0; k <= recent_n; k++)
      {
         if(k_val[shift + k] < InpStochOS) { os_hit = true; break; }
      }
      if(!os_hit) return false;

      if(tf >= PERIOD_M5)
      {
         int m1_bars = GetM1StochLookbackBars(tf);
         int m1_h = GetStochHandle(sym, PERIOD_M1);
         if(m1_h == INVALID_HANDLE || BarsCalculated(m1_h) < (m1_bars + 2)) return false;
         double m1_k[];
         if(CopyBuffer(m1_h, 0, 0, m1_bars, m1_k) < m1_bars) return false;
         ArraySetAsSeries(m1_k, true);
         int m1_start = (shift > 0) ? 1 : 0;
         bool m1_os = false;
         for(int m = m1_start; m < m1_bars; m++)
            if(m1_k[m] < InpStochOS) { m1_os = true; break; }
         if(!m1_os) return false;
      }
      return true;
   }
   else
   {
      bool stoch_turn = (tf == PERIOD_M1) ? (cur_k < prev_k || cur_k < prev2_k) : (cur_k < prev_k);
      if(!stoch_turn) return false;

      bool ob_hit = false;
      for(int k = 0; k <= recent_n; k++)
      {
         if(k_val[shift + k] > InpStochOB) { ob_hit = true; break; }
      }
      if(!ob_hit) return false;

      if(tf >= PERIOD_M5)
      {
         int m1_bars = GetM1StochLookbackBars(tf);
         int m1_h = GetStochHandle(sym, PERIOD_M1);
         if(m1_h == INVALID_HANDLE || BarsCalculated(m1_h) < (m1_bars + 2)) return false;
         double m1_k[];
         if(CopyBuffer(m1_h, 0, 0, m1_bars, m1_k) < m1_bars) return false;
         ArraySetAsSeries(m1_k, true);
         int m1_start = (shift > 0) ? 1 : 0;
         bool m1_ob = false;
         for(int m = m1_start; m < m1_bars; m++)
            if(m1_k[m] > InpStochOB) { m1_ob = true; break; }
         if(!m1_ob) return false;
      }
      return true;
   }
}

//+------------------------------------------------------------------+
//| SHARED CONFIRMATION ENGINE (ENGULFING + HAMMER/SS + STOCHASTIC)  |
//| Dipakai bersama oleh SMC+POI, NEWS High Impact & strategi future |
//+------------------------------------------------------------------+
bool EvaluateSharedConfirmations(const string sym, const ENUM_TIMEFRAMES tf, const int shift,
                                 const bool check_buy, double &out_anchor, int &out_conf_count,
                                 string &out_conf_detail)
{
   out_anchor      = 0.0;
   out_conf_count  = 0;
   out_conf_detail = "";

   double dummy_p = 0.0, eng_anchor = 0.0, hmr_anchor = 0.0;
   bool eng_ok = check_buy ? IsStrongBullishEngulfingBreak(sym, tf, shift, eng_anchor, dummy_p)
                           : IsStrongBearishEngulfingBreak(sym, tf, shift, eng_anchor, dummy_p);
   bool hmr_ok = check_buy ? IsStrongHammer(sym, tf, shift, hmr_anchor, dummy_p)
                           : IsStrongShootingStar(sym, tf, shift, hmr_anchor, dummy_p);
   bool stc_ok = CheckStochOnly(sym, tf, shift, check_buy, true);

   if(eng_ok)
   {
      out_conf_count++;
      out_anchor = eng_anchor;
      out_conf_detail = "ENG";
   }
   if(hmr_ok)
   {
      out_conf_count++;
      if(out_anchor <= 0.0) out_anchor = hmr_anchor;
      out_conf_detail = (out_conf_detail == "") ? (check_buy ? "HMR" : "SS") : (out_conf_detail + "+" + (check_buy ? "HMR" : "SS"));
   }
   if(stc_ok)
   {
      out_conf_count++;
      if(out_anchor <= 0.0) out_anchor = check_buy ? iLow(sym, tf, shift) : iHigh(sym, tf, shift);
      out_conf_detail = (out_conf_detail == "") ? "STC" : (out_conf_detail + "+STC");
   }
   return (out_conf_count > 0);
}

//+------------------------------------------------------------------+
//| HEIKIN ASHI CONFIRMATION (COMBO MODE)                            |
//| allow_smaller_bar=true  -> Reversal HA (size < prev OR green/red)|
//| allow_smaller_bar=false -> Breakout HA (green for BUY / red SELL)|
//+------------------------------------------------------------------+
bool CheckHeikinAshi(const string sym, const ENUM_TIMEFRAMES tf, const int shift,
                     const bool check_buy, const bool allow_smaller_bar)
{
   int bars_needed = 30 + shift;
   MqlRates raw_rates[];
   ArraySetAsSeries(raw_rates, false);
   if(CopyRates(sym, tf, 0, bars_needed, raw_rates) < bars_needed) return false;

   int n = ArraySize(raw_rates);
   double ha_open[], ha_close[], ha_high[], ha_low[];
   ArrayResize(ha_open, n); ArrayResize(ha_close, n);
   ArrayResize(ha_high, n); ArrayResize(ha_low, n);

   ha_open[0]  = (raw_rates[0].open + raw_rates[0].close) / 2.0;
   ha_close[0] = (raw_rates[0].open + raw_rates[0].high + raw_rates[0].low + raw_rates[0].close) / 4.0;
   ha_high[0]  = MathMax(raw_rates[0].high, MathMax(ha_open[0], ha_close[0]));
   ha_low[0]   = MathMin(raw_rates[0].low,  MathMin(ha_open[0], ha_close[0]));

   for(int b = 1; b < n; b++)
   {
      ha_close[b] = (raw_rates[b].open + raw_rates[b].high + raw_rates[b].low + raw_rates[b].close) / 4.0;
      ha_open[b]  = (ha_open[b - 1] + ha_close[b - 1]) / 2.0;
      ha_high[b]  = MathMax(raw_rates[b].high, MathMax(ha_open[b], ha_close[b]));
      ha_low[b]   = MathMin(raw_rates[b].low,  MathMin(ha_open[b], ha_close[b]));
   }

   int cur_idx  = n - 1 - shift;
   int prev_idx = cur_idx - 1;
   if(prev_idx < 0) return false;

   double cur_ha_size  = ha_high[cur_idx]  - ha_low[cur_idx];
   double prev_ha_size = ha_high[prev_idx] - ha_low[prev_idx];
   bool cur_ha_green   = (ha_close[cur_idx] > ha_open[cur_idx]);
   bool cur_ha_red     = (ha_close[cur_idx] < ha_open[cur_idx]);

   if(allow_smaller_bar)
      return check_buy ? (cur_ha_size < prev_ha_size || cur_ha_green)
                       : (cur_ha_size < prev_ha_size || cur_ha_red);
   return check_buy ? cur_ha_green : cur_ha_red;
}

//+------------------------------------------------------------------+
//| HIGH-IMPACT NEWS ECONOMIC CALENDAR ENGINE (LIVE + TESTER CACHE)  |
//| - Live/Demo: MQL5 CalendarValueHistory (IMPORTANCE_HIGH only)    |
//|   + auto-export ke FILE_COMMON (SREV2_NewsCache.bin)             |
//| - Strategy Tester: otomatis baca SREV2_NewsCache.bin karena      |
//|   MT5 memblokir API Kalender langsung di Tester (Error 4014)     |
//+------------------------------------------------------------------+
string GetNewsCacheFileName()
{
   return "SREV2_NewsCache.bin";
}

void GetSymbolRelevantCurrencies(const string sym, string &cur1, string &cur2)
{
   cur1 = SymbolInfoString(sym, SYMBOL_CURRENCY_BASE);
   cur2 = SymbolInfoString(sym, SYMBOL_CURRENCY_PROFIT);
   StringToUpper(cur1);
   StringToUpper(cur2);

   string u = sym;
   StringToUpper(u);
   // Crypto, Gold/Silver, US Indices mostly react strongly to USD High-Impact News
   if(IsCryptoSymbol(sym) || StringFind(u, "XAU") == 0 || StringFind(u, "GOLD") >= 0 ||
      StringFind(u, "XAG") == 0 || StringFind(u, "US30") >= 0 || StringFind(u, "NAS100") >= 0 ||
      StringFind(u, "USTEC") >= 0 || StringFind(u, "US500") >= 0 || StringFind(u, "SPX") >= 0)
   {
      if(cur1 != "USD" && cur2 != "USD") cur2 = "USD";
   }
   if(cur1 == "" && cur2 == "") cur1 = "USD";
}

void SaveNewsCacheToCommon()
{
   int h = FileOpen(GetNewsCacheFileName(), FILE_WRITE | FILE_BIN | FILE_COMMON);
   if(h == INVALID_HANDLE) return;
   int cnt = ArraySize(g_news_cache);
   FileWriteInteger(h, 1, INT_VALUE);
   FileWriteInteger(h, cnt, INT_VALUE);
   for(int i = 0; i < cnt; i++)
   {
      FileWriteLong(h, (long)g_news_cache[i].event_time);
      int clen = StringLen(g_news_cache[i].currency);
      FileWriteInteger(h, clen, INT_VALUE);
      if(clen > 0) FileWriteString(h, g_news_cache[i].currency, clen);
      int tlen = StringLen(g_news_cache[i].title);
      FileWriteInteger(h, tlen, INT_VALUE);
      if(tlen > 0) FileWriteString(h, g_news_cache[i].title, tlen);
   }
   FileClose(h);
}

void LoadNewsCacheFromCommon()
{
   int h = FileOpen(GetNewsCacheFileName(), FILE_READ | FILE_BIN | FILE_COMMON);
   if(h == INVALID_HANDLE)
   {
      if(g_is_tester && !g_news_tester_warned)
      {
         g_news_tester_warned = true;
         Print("[NEWS TESTER INFO] File cache kalender 'SREV2_NewsCache.bin' (FILE_COMMON) belum ditemukan. Pasang EA ini 1x di chart Live/Demo terlebih dahulu agar cache berita High Impact otomatis tersimpan untuk Strategy Tester.");
      }
      return;
   }
   int ver = FileReadInteger(h, INT_VALUE);
   if(ver != 1) { FileClose(h); return; }
   int cnt = FileReadInteger(h, INT_VALUE);
   if(cnt < 0 || cnt > 50000) { FileClose(h); return; }
   ArrayResize(g_news_cache, cnt);
   for(int i = 0; i < cnt; i++)
   {
      g_news_cache[i].event_time = (datetime)FileReadLong(h);
      int clen = FileReadInteger(h, INT_VALUE);
      g_news_cache[i].currency = (clen > 0 && clen <= 32) ? FileReadString(h, clen) : "";
      int tlen = FileReadInteger(h, INT_VALUE);
      g_news_cache[i].title = (tlen > 0 && tlen <= 256) ? FileReadString(h, tlen) : "";
   }
   FileClose(h);
   PrintFormat("[NEWS CACHE LOADED] %d High-Impact events loaded from FILE_COMMON (%s).", cnt, GetNewsCacheFileName());
}

void SyncNewsCalendarCache(const bool force = false)
{
   if(g_is_tester)
   {
      if(ArraySize(g_news_cache) == 0 && (force || !g_news_tester_warned))
         LoadNewsCacheFromCommon();
      return;
   }

   datetime now_t = TimeTradeServer();
   if(now_t <= 0) now_t = TimeCurrent();
   if(!force)
   {
      if(g_news_last_sync > 0 && (now_t - g_news_last_sync) < 3600)
         return;
      if(g_news_last_sync == 0 && g_news_retry_after > 0 && now_t < g_news_retry_after)
         return;
   }

   // Tarik bertahap per 90 hari hingga 3 tahun ke belakang agar bebas timeout (5401) & mencakup backtest multi-tahun
   datetime start_t = now_t - (1095 * 86400);
   datetime end_t   = now_t + (14 * 86400);
   const int chunk_sec = 90 * 86400;

   SNewsCacheEntry tmp[];
   ArrayResize(tmp, 0, 4096);
   int kept = 0;
   int last_err = 0;

   for(datetime c_from = start_t; c_from < end_t; c_from += chunk_sec)
   {
      datetime c_to = MathMin(end_t, c_from + chunk_sec);
      MqlCalendarValue vals[];
      ResetLastError();
      int total = CalendarValueHistory(vals, c_from, c_to);
      if(total < 0)
      {
         last_err = GetLastError();
         continue;
      }
      for(int i = 0; i < total; i++)
      {
         MqlCalendarEvent ev;
         if(!CalendarEventById(vals[i].event_id, ev)) continue;
         if(ev.importance != CALENDAR_IMPORTANCE_HIGH) continue;

         MqlCalendarCountry cntry;
         if(!CalendarCountryById(ev.country_id, cntry)) continue;
         string ccy = cntry.currency;
         StringToUpper(ccy);
         if(ccy == "") continue;

         ArrayResize(tmp, kept + 1, 4096);
         tmp[kept].event_time = vals[i].time;
         tmp[kept].currency   = ccy;
         tmp[kept].title      = ev.name;
         kept++;
      }
   }

   if(kept <= 0)
   {
      // Jangan kunci g_news_last_sync 1 jam jika kalender belum siap/gagal; retry cepat 15 detik lagi
      g_news_retry_after = now_t + 15;
      if(ArraySize(g_news_cache) == 0) LoadNewsCacheFromCommon();
      PrintFormat("[NEWS CALENDAR SYNC RETRY] 0 High-Impact events (err=%d) -> retry in 15s.", last_err);
      return;
   }

   ArrayResize(g_news_cache, kept);
   for(int i = 0; i < kept; i++)
      g_news_cache[i] = tmp[i];

   g_news_last_sync   = now_t;
   g_news_retry_after = 0;
   if(InpNewsAutoCache)
      SaveNewsCacheToCommon();
   PrintFormat("[NEWS CALENDAR SYNC] %d High-Impact events synced [%s .. %s] (AutoCache=%s).",
               kept, TimeToString(start_t, TIME_DATE), TimeToString(end_t, TIME_DATE),
               (InpNewsAutoCache ? "ON" : "OFF"));
}

bool IsHighImpactNewsWindow(const string sym, const datetime now_server, string &out_title)
{
   out_title = "";
   int cnt = ArraySize(g_news_cache);
   if(cnt <= 0) return false;

   string cur1 = "", cur2 = "";
   GetSymbolRelevantCurrencies(sym, cur1, cur2);
   int pre_sec  = MathMax(0, InpNewsPreMinutes)  * 60;
   int post_sec = MathMax(0, InpNewsPostMinutes) * 60;

   for(int i = cnt - 1; i >= 0; i--)
   {
      datetime et = g_news_cache[i].event_time;
      if(now_server < (et - pre_sec) || now_server > (et + post_sec)) continue;
      string ccy = g_news_cache[i].currency;
      if((cur1 != "" && ccy == cur1) || (cur2 != "" && ccy == cur2))
      {
         out_title = ccy + ":" + g_news_cache[i].title;
         return true;
      }
   }
   return false;
}

//+------------------------------------------------------------------+
//| SIGNAL #5: SMC + POI ENGINE (OHLC BIASA + INCREMENTAL O(1) CACHE)|
//| - Seed Historis 1x di awal, lalu update inkremental O(1) per bar |
//| - IDM: Pullback >= 2 bar + jarak >= InpSMCIdmAtrMult * ATR       |
//|   (0.0 = Off) + opsi terpisah InpSMCIdmRequirePivot (default OFF)|
//|   & InpSMCIdmNoInsideBar (default OFF), pencarian mundur & maju  |
//|   (terambil sah via wick sweep maupun Equal High/Low)            |
//| - BOS & CHoCH: Wajib Body Break; wick sweep menggeser target     |
//| - 8 Zona POI S&D: OB, FVG, RBR, DBD, DBR, RBD, BB, IFVG          |
//| - Jalur 1 (Breakout BOS/CHoCH): Tanpa filter 50% Fibo            |
//| - Jalur 2 (Retracement POI): Searah tren + 50% Fibo (Discount /  |
//|   Premium) + zona POI fresh + konfirmasi ENG / HMR-SS / STOCH    |
//| - Evaluasi bar pemicu mengikuti shift Delay Mode EA              |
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

int SMCPoiKindTiePriority(const int kind)
{
   if(kind == 5 || kind == 6) return 70; // DBR / RBD
   if(kind == 3 || kind == 4) return 60; // RBR / DBD
   if(kind == 7 || kind == 8) return 50; // BB / IFVG
   if(kind == 1)              return 40; // OB
   if(kind == 2)              return 30; // FVG
   return 10;
}

double GetSMCFibThreshold(const double leg_hi, const double leg_lo, const bool is_bull)
{
   if(leg_hi <= leg_lo) return 0.0;
   double frac = MathMax(0.10, MathMin(0.90, InpSMCFibPct / 100.0));
   return is_bull ? (leg_hi - (leg_hi - leg_lo) * frac) : (leg_lo + (leg_hi - leg_lo) * frac);
}

bool IsSMCPoiWidthSane(const double ztop, const double zbot, const double spread, const double atr_val)
{
   double zw = ztop - zbot;
   if(zw <= 0.0) return false;
   if(spread > 0.0 && zw < spread * 1.5) return false;
   if(atr_val > 0.0 && zw > atr_val * 2.5) return false;
   return true;
}

bool HasCloseOpposingSMCPoi(const int cidx, const bool check_buy, const double entry_p, const double clear_dist)
{
   if(cidx < 0 || InpSMCOppPoiClearMult <= 0.0 || clear_dist <= 0.0) return false;
   for(int z = 0; z < g_smc_cache[cidx].zone_cnt; z++)
   {
      if(g_smc_cache[cidx].zones[z].is_mitigated) continue;
      if(g_smc_cache[cidx].zones[z].is_bull == check_buy) continue;
      double ztop = g_smc_cache[cidx].zones[z].top;
      double zbot = g_smc_cache[cidx].zones[z].bottom;
      if(check_buy  && ((entry_p >= zbot && entry_p <= ztop) || (zbot > entry_p && (zbot - entry_p) < clear_dist))) return true;
      if(!check_buy && ((entry_p >= zbot && entry_p <= ztop) || (ztop < entry_p && (entry_p - ztop) < clear_dist))) return true;
   }
   if(InpSMCDualLayer)
   {
      for(int z = 0; z < g_smc_cache[cidx].int_zone_cnt; z++)
      {
         if(g_smc_cache[cidx].int_zones[z].is_mitigated) continue;
         if(g_smc_cache[cidx].int_zones[z].is_bull == check_buy) continue;
         double ztop = g_smc_cache[cidx].int_zones[z].top;
         double zbot = g_smc_cache[cidx].int_zones[z].bottom;
         if(check_buy  && ((entry_p >= zbot && entry_p <= ztop) || (zbot > entry_p && (zbot - entry_p) < clear_dist))) return true;
         if(!check_buy && ((entry_p >= zbot && entry_p <= ztop) || (ztop < entry_p && (entry_p - ztop) < clear_dist))) return true;
      }
   }
   return false;
}

bool HasStrongSMCDisplacement(const double o, const double h, const double l, const double c,
                              const double atr_val, const bool is_buy)
{
   if(atr_val <= 0.0) return false;
   double body = is_buy ? (c - o) : (o - c);
   if(body < atr_val) return false;
   double ext_wick = is_buy ? (h - c) : (c - l);
   return (ext_wick <= 0.35 * body);
}

bool ShouldAbortSMCReentry(const string sym, const ENUM_TIMEFRAMES tf, const bool buy_win,
                           const double ref_p, string &out_reason)
{
   out_reason = "";
   int cidx = GetOrBuildSMCBaseCache(sym, tf, 0);
   if(cidx < 0 || !g_smc_cache[cidx].valid) return false;

   int win_dir = buy_win ? 1 : -1;
   if(g_smc_cache[cidx].trend != 0 && g_smc_cache[cidx].trend != win_dir)
   {
      out_reason = "ExtTrendFlip";
      return true;
   }
   for(int z = 0; z < g_smc_cache[cidx].zone_cnt; z++)
   {
      if(g_smc_cache[cidx].zones[z].is_mitigated) continue;
      if(g_smc_cache[cidx].zones[z].is_bull == buy_win) continue;
      if(ref_p >= g_smc_cache[cidx].zones[z].bottom && ref_p <= g_smc_cache[cidx].zones[z].top)
      {
         out_reason = "HitOppExtPOI[" + SMCPoiKindToStr(g_smc_cache[cidx].zones[z].poi_kind) + "]";
         return true;
      }
   }
   return false;
}

// Evaluasi SELURUH kandidat sinyal aktif (SMC Dual-Layer POI/Alignment, Breakout BOS/CHoCH, dan NEWS High Impact),
// beri skor kelengkapan syarat (Confluence Score), lalu pilih kandidat dengan skor TERTINGGI dulu;
// jika skor seri barulah diurutkan berdasarkan tie_prio!
bool EvaluateBestSignalCandidate(const int r, const bool check_buy, const int shift,
                                 const double entry_p, const double spread, const int digits,
                                 const bool en_smc, const bool en_news, const bool is_combo_mode,
                                 SSigCandidate &out_best, bool &out_blocked_by_min_sl,
                                 bool &out_combo_ha_failed)
{
   out_best.sig_name   = "";
   out_best.sl_price   = 0.0;
   out_best.score      = -1;
   out_best.tie_prio   = -1;
   out_best.has_poi    = false;
   out_best.poi_top    = 0.0;
   out_best.poi_bottom = 0.0;
   out_blocked_by_min_sl = false;
   out_combo_ha_failed   = false;

   string sym = g_rules[r].symbol;
   ENUM_TIMEFRAMES tf = g_rules[r].timeframe;
   ENUM_POSITION_TYPE ptype = check_buy ? POSITION_TYPE_BUY : POSITION_TYPE_SELL;

   MqlRates eval_bars[];
   ArraySetAsSeries(eval_bars, true);
   if(CopyRates(sym, tf, shift, 2, eval_bars) < 2) return false;

   double h = eval_bars[0].high, l = eval_bars[0].low, c = eval_bars[0].close, o = eval_bars[0].open;
   double prev_h = eval_bars[1].high, prev_l = eval_bars[1].low;
   double min_sl_req = (g_rules[r].min_sl_spread_mult > 0.0 && spread > 0.0) ? (spread * g_rules[r].min_sl_spread_mult) : 0.0;

   // Shared Confirmation Layer (ENG, HMR/SS, STOCH) — dipakai bersama oleh SMC & NEWS
   double conf_anchor = 0.0;
   int    conf_count  = 0;
   string conf_detail = "";
   bool   has_shared_conf = EvaluateSharedConfirmations(sym, tf, shift, check_buy, conf_anchor, conf_count, conf_detail);
   bool   ha_ok = is_combo_mode ? CheckHeikinAshi(sym, tf, shift, check_buy, true) : true;

   SSigCandidate cands[16];
   int cand_cnt = 0;
   bool any_raw_hit = false;
   bool any_passed_ha = false;

   // --- 1. SMC + POI DUAL-LAYER CANDIDATES ---
   if(en_smc)
   {
      int cidx = GetOrBuildSMCBaseCache(sym, tf, shift);
      if(cidx >= 0 && g_smc_cache[cidx].valid)
      {
         int    trend        = g_smc_cache[cidx].trend;
         double bos_target   = g_smc_cache[cidx].bos_target;
         double choch_target = g_smc_cache[cidx].choch_target;
         double leg_high     = g_smc_cache[cidx].leg_high;
         double leg_low      = g_smc_cache[cidx].leg_low;
         double atr_val      = g_smc_cache[cidx].atr_val;
         bool   idm_taken    = g_smc_cache[cidx].idm_taken;
         bool   dir_matches  = (check_buy && trend == 1) || (!check_buy && trend == -1);
         bool   strong_disp  = HasStrongSMCDisplacement(o, h, l, c, atr_val, check_buy);
         bool   brk_conf_ok  = (!InpSMCBreakoutNeedConf || has_shared_conf || strong_disp);
         double fib_mid      = GetSMCFibThreshold(leg_high, leg_low, check_buy);
         double deep_frac    = MathMax(0.618, MathMax(0.10, MathMin(0.90, InpSMCFibPct / 100.0)));
         double fib_deep     = (leg_high > leg_low)
                               ? (check_buy ? (leg_high - (leg_high - leg_low) * deep_frac) : (leg_low + (leg_high - leg_low) * deep_frac))
                               : 0.0;
         bool   int_aligned  = (InpSMCDualLayer && g_smc_cache[cidx].int_active && g_smc_cache[cidx].int_trend == trend);

         // 1A. External Retracement POI (wajib External IDM Taken jika InpSMCReqIdmForPoi aktif!)
         if(dir_matches && leg_high > leg_low && has_shared_conf && (!InpSMCReqIdmForPoi || idm_taken))
         {
            int overlap_cnt = 0;
            int matched_idx[16];
            int matched_cnt = 0;
            for(int z = g_smc_cache[cidx].zone_cnt - 1; z >= 0; z--)
            {
               if(g_smc_cache[cidx].zones[z].is_mitigated) continue;
               if(g_smc_cache[cidx].zones[z].is_bull != check_buy) continue;
               double ztop = g_smc_cache[cidx].zones[z].top;
               double zbot = g_smc_cache[cidx].zones[z].bottom;
               if(!IsSMCPoiWidthSane(ztop, zbot, spread, atr_val)) continue;
               double zmid = (ztop + zbot) * 0.5;
               bool fib_ok = check_buy ? (zmid <= fib_mid) : (zmid >= fib_mid);
               if(!fib_ok) continue;

               bool touched_cur  = (l <= ztop && h >= zbot);
               bool touched_prev = (prev_l <= ztop && prev_h >= zbot);
               if(touched_cur || touched_prev)
               {
                  overlap_cnt++;
                  if(matched_cnt < 16) matched_idx[matched_cnt++] = z;
               }
            }

            for(int m = 0; m < matched_cnt && cand_cnt < 16; m++)
            {
               int z = matched_idx[m];
               double ztop = g_smc_cache[cidx].zones[z].top;
               double zbot = g_smc_cache[cidx].zones[z].bottom;
               double zmid = (ztop + zbot) * 0.5;
               int    zk   = g_smc_cache[cidx].zones[z].poi_kind;

               any_raw_hit = true;
               if(g_is_tester) g_tdiag.smc_poi_hits++;
               if(!ha_ok) continue;
               any_passed_ha = true;

               double sl_ref = (conf_anchor > 0.0) ? conf_anchor : entry_p;
               double sl_p   = ComputeStopLossPrice(sym, tf, ptype, sl_ref, entry_p, spread, digits,
                                                    g_rules[r].sl_mode, g_rules[r].sl_value,
                                                    g_rules[r].sl_target_buy, g_rules[r].sl_target_sell);
               double sl_d = MathAbs(entry_p - sl_p);
               if(min_sl_req > 0.0 && sl_d < min_sl_req) continue;
               if(InpSMCOppPoiClearMult > 0.0 && HasCloseOpposingSMCPoi(cidx, check_buy, entry_p, sl_d * InpSMCOppPoiClearMult))
               {
                  if(g_is_tester) g_tdiag.opp_poi_blocks++;
                  continue;
               }

               int sc = 35;
               sc += (15 * conf_count);
               sc += (10 * MathMin(3, MathMax(0, overlap_cnt - 1)));
               bool deep_fib = check_buy ? (zmid <= fib_deep) : (zmid >= fib_deep);
               if(deep_fib) sc += 10;
               if(idm_taken) sc += 10;
               if(int_aligned) sc += 15; // Tier 1 Synergy: External POI + Internal Alignment!
               if(is_combo_mode && ha_ok) sc += 10;
               if(spread > 0.0 && sl_d >= spread * 3.0) sc += 5;

               string pstr = SMCPoiKindToStr(zk);
               cands[cand_cnt].sig_name   = is_combo_mode ? ("COMBO[SMC[" + pstr + "]+HA]") : ("SMC[" + pstr + "]");
               cands[cand_cnt].sl_price   = sl_p;
               cands[cand_cnt].score      = sc;
               cands[cand_cnt].tie_prio   = SMCPoiKindTiePriority(zk);
               cands[cand_cnt].has_poi    = true;
               cands[cand_cnt].poi_top    = ztop;
               cands[cand_cnt].poi_bottom = zbot;
               cand_cnt++;
            }
         }

         // 1B. Validated Breakout CHoCH / BOS External (Wajib Shared Conf atau Strong Displacement jika InpSMCBreakoutNeedConf=true!)
         bool is_choch = (trend == 1 && !check_buy && c < choch_target) ||
                         (trend == -1 && check_buy && c > choch_target);
         bool is_bos   = (trend == 1 && check_buy && idm_taken && c > bos_target) ||
                         (trend == -1 && !check_buy && idm_taken && c < bos_target);

         if((is_choch || is_bos) && brk_conf_ok && cand_cnt < 16)
         {
            any_raw_hit = true;
            if(g_is_tester) g_tdiag.smc_brk_hits++;
            if(ha_ok)
            {
               any_passed_ha = true;
               double sl_p = ComputeStopLossPrice(sym, tf, ptype, entry_p, entry_p, spread, digits,
                                                  g_rules[r].sl_mode, g_rules[r].sl_value,
                                                  g_rules[r].sl_target_buy, g_rules[r].sl_target_sell);
               double sl_d = MathAbs(entry_p - sl_p);
               if(min_sl_req <= 0.0 || sl_d >= min_sl_req)
               {
                  if(InpSMCOppPoiClearMult > 0.0 && HasCloseOpposingSMCPoi(cidx, check_buy, entry_p, sl_d * InpSMCOppPoiClearMult))
                  {
                     if(g_is_tester) g_tdiag.opp_poi_blocks++;
                  }
                  else
                  {
                     int sc = 25;
                     sc += (15 * conf_count);
                     if(strong_disp) sc += 10;
                     else if(atr_val > 0.0 && MathAbs(c - o) >= 0.7 * atr_val) sc += 5;
                     if(is_combo_mode && ha_ok) sc += 10;
                     if(spread > 0.0 && sl_d >= spread * 3.0) sc += 5;

                     string bstr = is_choch ? "CHOCH" : "BOS";
                     cands[cand_cnt].sig_name   = is_combo_mode ? ("COMBO[SMC[" + bstr + "]+HA]") : ("SMC[" + bstr + "]");
                     cands[cand_cnt].sl_price   = sl_p;
                     cands[cand_cnt].score      = sc;
                     cands[cand_cnt].tie_prio   = is_choch ? 25 : 20;
                     cands[cand_cnt].has_poi    = false;
                     cands[cand_cnt].poi_top    = 0.0;
                     cands[cand_cnt].poi_bottom = 0.0;
                     cand_cnt++;
                  }
               }
            }
         }
      }
   }

   // --- 2. HIGH-IMPACT NEWS CANDIDATE (MQL5 Economic Calendar + Shared Confirmations wajib!) ---
   if(en_news && cand_cnt < 16)
   {
      string news_title = "";
      datetime now_srv = TimeCurrent();
      if(IsHighImpactNewsWindow(sym, now_srv, news_title) && has_shared_conf)
      {
         any_raw_hit = true;
         if(g_is_tester) g_tdiag.news_hits++;
         if(ha_ok)
         {
            any_passed_ha = true;
            double sl_ref = (conf_anchor > 0.0) ? conf_anchor : entry_p;
            double sl_p   = ComputeStopLossPrice(sym, tf, ptype, sl_ref, entry_p, spread, digits,
                                                 g_rules[r].sl_mode, g_rules[r].sl_value,
                                                 g_rules[r].sl_target_buy, g_rules[r].sl_target_sell);
            double sl_d = MathAbs(entry_p - sl_p);
            if(min_sl_req <= 0.0 || sl_d >= min_sl_req)
            {
               int sc = 35; // High-Impact News catalyst + Shared Confirmation
               sc += (15 * conf_count);
               if(is_combo_mode && ha_ok) sc += 10;
               if(spread > 0.0 && sl_d >= spread * 3.0) sc += 5;

               cands[cand_cnt].sig_name   = is_combo_mode ? ("COMBO[NEWS[" + conf_detail + "]+HA]") : ("NEWS[" + conf_detail + "]");
               cands[cand_cnt].sl_price   = sl_p;
               cands[cand_cnt].score      = sc;
               cands[cand_cnt].tie_prio   = 80; // Tie-breaker tertinggi saat skor seri di jendela News High Impact
               cands[cand_cnt].has_poi    = false;
               cands[cand_cnt].poi_top    = 0.0;
               cands[cand_cnt].poi_bottom = 0.0;
               cand_cnt++;
            }
         }
      }
   }

   if(cand_cnt <= 0)
   {
      if(any_passed_ha) out_blocked_by_min_sl = true;
      else if(any_raw_hit && is_combo_mode && !ha_ok) out_combo_ha_failed = true;
      return false;
   }

   // Pilih kandidat PALING MEMENUHI SYARAT (score tertinggi) lebih dulu;
   // jika ada lebih dari satu kandidat dengan score sama, baru diurutkan via tie_prio!
   int best_i = 0;
   for(int i = 1; i < cand_cnt; i++)
   {
      if(cands[i].score > cands[best_i].score ||
         (cands[i].score == cands[best_i].score && cands[i].tie_prio > cands[best_i].tie_prio))
      {
         best_i = i;
      }
   }
   out_best = cands[best_i];
   return true;
}

//+------------------------------------------------------------------+
//| REALTIME TICK ORDERFLOW FILTER & BURST METRICS SNAPSHOT          |
//| REALTIME TICK ORDERFLOW FILTER (3-SENSOR AUTOMATIC FUSION)       |
//| 1. Bid/Ask Imbalance (Hanya sensor aktif yg digabung via geomean:|
//|    Trade Flag Delta, Quote Δ(Ask+Bid) MQL5 Book, Auto-DOM Bursa) |
//| 2. Tick Volume Spike vs baseline windows (Auto real/tick vol)    |
//| 3. Tick Speed Acceleration (ticks/sec burst vs baseline)         |
//| Default Mode: TICK_FLOW_ALL (BST ALL: Imb + Vol + Speed)         |
//+------------------------------------------------------------------+
double ComputeDirectionalRatio(const bool is_buy, const double buy_val, const double sell_val)
{
   double lhs = is_buy ? buy_val  : sell_val;
   double rhs = is_buy ? sell_val : buy_val;
   double r   = (rhs > 0.0) ? (lhs / rhs) : (lhs > 0.0 ? 9.99 : 0.0);
   return MathMax(0.05, MathMin(9.99, r));
}

bool MeasureRealtimeOrderflow(const string sym, const bool is_buy,
                              const int window_sec, const int min_burst_ticks,
                              double &out_imb, double &out_vol_x, double &out_spd_x,
                              int &out_burst_ticks, int &out_fast_ticks, bool &out_use_dom,
                              string &out_err)
{
   out_imb = 0.0; out_vol_x = 0.0; out_spd_x = 0.0;
   out_burst_ticks = 0; out_fast_ticks = 0; out_use_dom = false; out_err = "";

   int w_sec = MathMax(3, window_sec);
   int min_burst = MathMax(1, min_burst_ticks);
   int base_windows = 5;
   int total_sec = w_sec * (base_windows + 1);

   MqlTick last_tick;
   if(!SymbolInfoTick(sym, last_tick))
   {
      out_err = "No live tick";
      return false;
   }

   double pt_t = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(pt_t <= 0.0) pt_t = 0.00001;

   ulong now_ms   = (ulong)last_tick.time_msc;
   ulong from_ms  = (now_ms > (ulong)total_sec * 1000) ? (now_ms - (ulong)total_sec * 1000) : 0;
   ulong burst_ms = (now_ms > (ulong)w_sec * 1000)     ? (now_ms - (ulong)w_sec * 1000)     : 0;
   int   fast_sec = MathMax(2, w_sec / 2);
   ulong fast_ms  = (now_ms > (ulong)fast_sec * 1000)  ? (now_ms - (ulong)fast_sec * 1000)  : 0;

   MqlTick ticks[];
   int cnt = CopyTicksRange(sym, ticks, COPY_TICKS_ALL, from_ms, now_ms);
   if(cnt < min_burst)
   {
      out_err = StringFormat("Ticks=%d (<%d)", cnt, min_burst);
      if(g_is_tester)
      {
         g_tdiag.tick_low_ticks++;
         if(!g_tdiag.warned_low_ticks && g_tdiag.tick_low_ticks >= 25 && g_tdiag.tick_pass == 0)
         {
            g_tdiag.warned_low_ticks = true;
            PrintFormat("[TESTER WARNING] Tick Flow aktif (MinBurst=%d dalam %ds), tetapi CopyTicksRange=%d tick. Pastikan Modeling Mode = 'Every tick based on real ticks' agar Tick Flow dapat terpenuhi (atau matikan InpEnableTickFilter jika menguji mode OHLC).",
                        min_burst, w_sec, cnt);
         }
      }
      return false;
   }

   double base_vol = 0.0, burst_vol = 0.0;
   int    base_ticks = 0, burst_ticks = 0, fast_ticks = 0;
   double tr_buy = 0.0, tr_sell = 0.0;
   int    tr_ticks = 0;
   double qt_buy = 0.0, qt_sell = 0.0;

   for(int i = 0; i < cnt; i++)
   {
      double tv = (ticks[i].volume_real > 0.0) ? ticks[i].volume_real
                : ((ticks[i].volume > 0) ? (double)ticks[i].volume : 1.0);
      ulong tms = (ulong)ticks[i].time_msc;

      if(tms < burst_ms)
      {
         base_vol += tv;
         base_ticks++;
      }
      else
      {
         burst_vol += tv;
         burst_ticks++;
         if(tms >= fast_ms) fast_ticks++;

         // Sensor 1: Trade Flags Delta (terpisah satuan volume agar tidak tercampur dengan point)
         bool is_buy_tick  = ((ticks[i].flags & TICK_FLAG_BUY)  != 0);
         bool is_sell_tick = ((ticks[i].flags & TICK_FLAG_SELL) != 0);
         if(is_buy_tick && !is_sell_tick)
         {
            tr_buy += tv;
            tr_ticks++;
         }
         else if(is_sell_tick && !is_buy_tick)
         {
            tr_sell += tv;
            tr_ticks++;
         }

         // Sensor 2: Quote Bid+Ask Delta MQL5 Book (Forex/ECN/Zero-Spread/Standard & Bursa)
         if(i > 0 && ((ticks[i].flags & (TICK_FLAG_ASK | TICK_FLAG_BID)) != 0 ||
                      ticks[i].bid != ticks[i - 1].bid || ticks[i].ask != ticks[i - 1].ask))
         {
            double s_cur  = (ticks[i].ask > 0.0)     ? (ticks[i].ask + ticks[i].bid)         : (ticks[i].bid * 2.0);
            double s_prev = (ticks[i - 1].ask > 0.0) ? (ticks[i - 1].ask + ticks[i - 1].bid) : (ticks[i - 1].bid * 2.0);
            double d_pts  = MathRound((s_cur - s_prev) / pt_t);
            if(d_pts > 0.0)      qt_buy  += d_pts;
            else if(d_pts < 0.0) qt_sell += (-d_pts);
         }
      }
   }

   // Sensor 3: Auto-DOM hanya untuk instrumen bursa asli (Last/Exchange) yang DOM-nya multi-level & tidak dummy
   double dom_bid_vol = 0.0, dom_ask_vol = 0.0;
   bool   has_dom = false;
   if(ShouldUseDOMForSymbol(sym))
   {
      MqlBookInfo book[];
      if(MarketBookGet(sym, book) && ArraySize(book) > 2)
      {
         for(int b = 0; b < ArraySize(book); b++)
         {
            double bv = (book[b].volume_real > 0.0) ? book[b].volume_real : (double)book[b].volume;
            if(book[b].type == BOOK_TYPE_BUY  || book[b].type == BOOK_TYPE_BUY_MARKET)  dom_bid_vol += bv;
            if(book[b].type == BOOK_TYPE_SELL || book[b].type == BOOK_TYPE_SELL_MARKET) dom_ask_vol += bv;
         }
         if(dom_bid_vol > 0.0 && dom_ask_vol > 0.0 && MathAbs(dom_bid_vol - dom_ask_vol) > 1e-6)
            has_dom = true;
      }
   }

   bool has_trade = (tr_ticks >= 3 && (tr_buy + tr_sell) > 0.0);
   bool has_quote = ((qt_buy + qt_sell) > 0.0);

   double prod = 1.0;
   int    active_cnt = 0;
   if(has_trade) { prod *= ComputeDirectionalRatio(is_buy, tr_buy, tr_sell);           active_cnt++; }
   if(has_quote) { prod *= ComputeDirectionalRatio(is_buy, qt_buy, qt_sell);           active_cnt++; }
   if(has_dom)   { prod *= ComputeDirectionalRatio(is_buy, dom_bid_vol, dom_ask_vol);  active_cnt++; }

   out_use_dom = has_dom;
   out_imb     = (active_cnt > 0) ? MathPow(prod, 1.0 / (double)active_cnt) : 0.0;

   double avg_base_vol = (base_vol > 0.0) ? (base_vol / (double)base_windows) : 1.0;
   out_vol_x           = burst_vol / avg_base_vol;

   double base_sec   = (double)(w_sec * base_windows);
   double base_speed = (base_ticks > 0) ? ((double)base_ticks / base_sec) : (1.0 / base_sec);
   double cur_speed  = (double)fast_ticks / (double)fast_sec;
   out_spd_x         = (base_speed > 0.0) ? (cur_speed / base_speed) : 0.0;
   out_burst_ticks   = burst_ticks;
   out_fast_ticks    = fast_ticks;
   return true;
}

bool CheckRealtimeOrderflowBurst(const string sym, const bool is_buy,
                                 const int window_sec, const double imb_ratio,
                                 const double vol_mult, const double speed_mult,
                                 const int min_burst_ticks, const int tick_flow_logic,
                                 string &out_diag,
                                 double &out_imb, double &out_vol_x, double &out_spd_x)
{
   int burst_ticks = 0, fast_ticks = 0;
   bool use_dom = false;
   string err = "";
   if(!MeasureRealtimeOrderflow(sym, is_buy, window_sec, min_burst_ticks,
                                out_imb, out_vol_x, out_spd_x, burst_ticks, fast_ticks, use_dom, err))
   {
      out_diag = err;
      return false;
   }

   int min_burst = MathMax(1, min_burst_ticks);
   bool imb_ok   = (out_imb >= imb_ratio);
   bool vol_ok   = (burst_ticks >= min_burst && out_vol_x >= vol_mult);
   bool speed_ok = (fast_ticks >= 2 && out_spd_x >= speed_mult);

   out_diag = StringFormat("%s Imb=%.2fx(>=%.2f) Vol=%.2fx(>=%.2f) Spd=%.2fx(>=%.2f)",
                           use_dom ? "DOM" : "TCK", out_imb, imb_ratio, out_vol_x, vol_mult, out_spd_x, speed_mult);
   g_last_tick_diag = out_diag;

   if(tick_flow_logic == TICK_FLOW_BURST2)
      return (vol_ok && speed_ok);
   if(tick_flow_logic == TICK_FLOW_CALM_ALL)
      return ((out_imb < imb_ratio) && (out_vol_x < vol_mult) && (out_spd_x < speed_mult));
   if(tick_flow_logic == TICK_FLOW_CALM_ANY)
      return ((out_imb < imb_ratio) || (out_vol_x < vol_mult) || (out_spd_x < speed_mult));
   if(tick_flow_logic == TICK_FLOW_ANY)
      return (burst_ticks >= min_burst && (imb_ok || vol_ok || speed_ok));
   return (imb_ok && vol_ok && speed_ok);
}

//+------------------------------------------------------------------+
//| LOT NORMALIZATION, RISK SIZING & "NO MONEY" ENGINE (MULTIRULE)   |
//+------------------------------------------------------------------+
double NormalizeLotSize(const string sym, const double raw_lot)
{
   double min_lot  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double max_lot  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
   double lot_step = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(min_lot  <= 0.0) min_lot  = 0.01;
   if(lot_step <= 0.0) lot_step = 0.01;

   int lot_digits = 2;
   if(lot_step >= 1.0)        lot_digits = 0;
   else if(lot_step >= 0.1)   lot_digits = 1;
   else if(lot_step >= 0.01)  lot_digits = 2;
   else if(lot_step >= 0.001) lot_digits = 3;
   else                       lot_digits = 4;

   double norm_lot = MathFloor((raw_lot + 1e-9) / lot_step) * lot_step;
   if(norm_lot < min_lot) norm_lot = min_lot;
   if(max_lot > 0.0 && norm_lot > max_lot) norm_lot = max_lot;
   return NormalizeDouble(norm_lot, lot_digits);
}

double ComputeRiskMoney(const ENUM_LOT_MODE mode, const double lot_val)
{
   if(mode == LOT_RISK_PCT)   return AccountInfoDouble(ACCOUNT_BALANCE) * (lot_val / 100.0);
   if(mode == LOT_RISK_MONEY) return lot_val;
   return 0.0;
}

double RiskMoneyToLot(const string sym, const double risk_money, const double entry_price, const double sl_price)
{
   if(risk_money <= 0.0) return NormalizeLotSize(sym, 0.01);
   double sl_dist = MathAbs(entry_price - sl_price);
   double tick_sz = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   double tick_vl = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE);
   if(sl_dist <= 0.0 || tick_sz <= 0.0 || tick_vl <= 0.0) return NormalizeLotSize(sym, 0.01);

   double loss_per_lot = (sl_dist / tick_sz) * tick_vl;
   if(loss_per_lot <= 0.0) return NormalizeLotSize(sym, 0.01);
   return NormalizeLotSize(sym, risk_money / loss_per_lot);
}

double CalculateLotSize(const string sym, const ENUM_LOT_MODE mode, const double lot_val,
                        const double entry_price, const double sl_price, double &out_risk_money)
{
   if(mode == LOT_FIXED)
   {
      double l = NormalizeLotSize(sym, lot_val);
      double sl_dist = MathAbs(entry_price - sl_price);
      double tick_sz = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
      double tick_vl = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE);
      out_risk_money = (tick_sz > 0.0 && tick_vl > 0.0) ? ((sl_dist / tick_sz) * tick_vl * l) : 0.0;
      return l;
   }
   out_risk_money = ComputeRiskMoney(mode, lot_val);
   return RiskMoneyToLot(sym, out_risk_money, entry_price, sl_price);
}

ENUM_ORDER_TYPE_FILLING ResolveSymbolFillingMode(const string sym)
{
   long filling = SymbolInfoInteger(sym, SYMBOL_FILLING_MODE);
   if((filling & SYMBOL_FILLING_FOK) != 0) return ORDER_FILLING_FOK;
   if((filling & SYMBOL_FILLING_IOC) != 0) return ORDER_FILLING_IOC;
   return ORDER_FILLING_RETURN;
}

double GetSymbolOpenExposureVolume(const string sym)
{
   double vol = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
      if(m_position.SelectByIndex(i) && m_position.Symbol() == sym)
         vol += m_position.Volume();
   for(int j = OrdersTotal() - 1; j >= 0; j--)
   {
      ulong ot = OrderGetTicket(j);
      if(ot > 0 && OrderGetString(ORDER_SYMBOL) == sym)
         vol += OrderGetDouble(ORDER_VOLUME_CURRENT);
   }
   return vol;
}

bool IsOrderVolumeCheckOK(const string sym, const ENUM_ORDER_TYPE order_type, const double price,
                          const double volume, const double min_free_cushion, const bool is_pending = false)
{
   MqlTradeRequest req;
   MqlTradeCheckResult res;
   ZeroMemory(req); ZeroMemory(res);
   req.action       = is_pending ? TRADE_ACTION_PENDING : TRADE_ACTION_DEAL;
   req.symbol       = sym;
   req.volume       = volume;
   req.type         = order_type;
   req.price        = price;
   req.deviation    = InpSlippage;
   req.magic        = InpMagicNumber;
   req.type_filling = ResolveSymbolFillingMode(sym);
   if(is_pending) req.type_time = ORDER_TIME_GTC;

   if(!OrderCheck(req, res)) return false;
   if(res.retcode != 0 && res.retcode != TRADE_RETCODE_DONE) return false;
   if(res.margin_free < min_free_cushion) return false;
   return true;
}

ENUM_ORDER_TYPE MarginCalcOrderType(const ENUM_ORDER_TYPE t)
{
   if(t == ORDER_TYPE_BUY_STOP || t == ORDER_TYPE_BUY_LIMIT) return ORDER_TYPE_BUY;
   if(t == ORDER_TYPE_SELL_STOP || t == ORDER_TYPE_SELL_LIMIT) return ORDER_TYPE_SELL;
   return t;
}

double GetMaxAffordableLot(const string sym, const ENUM_ORDER_TYPE order_type, const double price,
                           const double requested_lot, const bool is_pending = false)
{
   double min_lot  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double max_lot  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
   double lot_step = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(min_lot  <= 0.0) min_lot  = 0.01;
   if(lot_step <= 0.0) lot_step = 0.01;

   double capped_req = requested_lot;
   double vol_limit = SymbolInfoDouble(sym, SYMBOL_VOLUME_LIMIT);
   if(vol_limit > 0.0)
   {
      double rem_limit = vol_limit - GetSymbolOpenExposureVolume(sym);
      if(rem_limit < capped_req) capped_req = rem_limit;
   }
   double norm_req = NormalizeLotSize(sym, capped_req);
   if(norm_req <= min_lot) return min_lot;

   double free_margin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(free_margin <= 0.0) return min_lot;

   double usable_margin = free_margin * 0.95;
   double tight_cushion = free_margin * 0.02;

   double req_margin = 0.0;
   double candidate_hi = norm_req;
   ENUM_ORDER_TYPE calc_type = MarginCalcOrderType(order_type);
   if(OrderCalcMargin(calc_type, sym, norm_req, price, req_margin) && req_margin > 0.0)
   {
      if(req_margin <= usable_margin && IsOrderVolumeCheckOK(sym, order_type, price, norm_req, tight_cushion, is_pending))
         return norm_req;

      double margin_per_lot = req_margin / norm_req;
      if(margin_per_lot > 0.0)
      {
         double est_lot = NormalizeLotSize(sym, (free_margin * 0.98) / margin_per_lot);
         if(est_lot < norm_req) candidate_hi = MathMax(min_lot, est_lot);
      }
   }

   if(IsOrderVolumeCheckOK(sym, order_type, price, candidate_hi, tight_cushion, is_pending))
      return candidate_hi;

   if(!IsOrderVolumeCheckOK(sym, order_type, price, min_lot, 0.0, is_pending))
      return min_lot;

   long lo_steps = MathMax((long)1, (long)MathRound(min_lot / lot_step));
   long hi_steps = MathMax(lo_steps, (long)MathRound(candidate_hi / lot_step));
   long best_steps = lo_steps;

   while(lo_steps <= hi_steps)
   {
      long mid_steps = lo_steps + (hi_steps - lo_steps) / 2;
      double test_lot = NormalizeLotSize(sym, (double)mid_steps * lot_step);
      if(IsOrderVolumeCheckOK(sym, order_type, price, test_lot, tight_cushion, is_pending))
      {
         best_steps = mid_steps;
         lo_steps = mid_steps + 1;
      }
      else
         hi_steps = mid_steps - 1;
   }

   double best_lot = NormalizeLotSize(sym, (double)best_steps * lot_step);
   if(best_lot < min_lot) best_lot = min_lot;
   if(max_lot > 0.0 && best_lot > max_lot) best_lot = max_lot;
   if(best_lot > norm_req) best_lot = norm_req;
   return best_lot;
}

void ScaleMultiOrderLotsForMargin(const string sym, const ENUM_ORDER_TYPE order_type, const double price,
                                  double &plan_lot[], const int plan_cnt)
{
   double total_req_vol = 0.0;
   for(int p = 0; p < plan_cnt; p++)
      total_req_vol += NormalizeLotSize(sym, plan_lot[p]);
   if(plan_cnt <= 1 || total_req_vol <= 0.0) return;

   double min_lot  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double lot_step = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(min_lot  <= 0.0) min_lot  = 0.01;
   if(lot_step <= 0.0) lot_step = 0.01;

   double free_margin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(free_margin <= 0.0) return;
   double usable_total_margin = free_margin * 0.96;

   double total_req_margin = 0.0;
   if(!OrderCalcMargin(MarginCalcOrderType(order_type), sym, total_req_vol, price, total_req_margin) || total_req_margin <= 0.0)
      return;

   double max_allowed_vol = total_req_vol;
   double vol_limit = SymbolInfoDouble(sym, SYMBOL_VOLUME_LIMIT);
   if(vol_limit > 0.0)
   {
      double rem_lim = vol_limit - GetSymbolOpenExposureVolume(sym);
      if(rem_lim < max_allowed_vol) max_allowed_vol = MathMax(min_lot, rem_lim);
   }
   if(total_req_margin > usable_total_margin)
   {
      double afford_vol = usable_total_margin / (total_req_margin / total_req_vol);
      if(afford_vol < max_allowed_vol) max_allowed_vol = afford_vol;
   }
   if(max_allowed_vol >= total_req_vol - (lot_step * 0.5)) return;

   double scale = max_allowed_vol / total_req_vol;
   for(int p = 0; p < plan_cnt; p++)
      plan_lot[p] = NormalizeLotSize(sym, plan_lot[p] * scale);
}

//+------------------------------------------------------------------+
//| START GUARD, CONTINUATION & POSITION HELPERS                     |
//+------------------------------------------------------------------+
void NormalizeTimerMinSec(int &min_val, int &sec_val)
{
   if(min_val < 0) min_val = 0;
   if(sec_val < 0) sec_val = 0;
   if(sec_val >= 60) { min_val += sec_val / 60; sec_val = sec_val % 60; }
   if(min_val > 9999) min_val = 9999;
}

void NormalizeWibClockHMS(int &hour_val, int &min_val, int &sec_val)
{
   if(hour_val < 0) hour_val = 0;
   if(min_val  < 0) min_val  = 0;
   if(sec_val  < 0) sec_val  = 0;
   if(sec_val  >= 60) { min_val  += sec_val  / 60; sec_val  = sec_val  % 60; }
   if(min_val  >= 60) { hour_val += min_val  / 60; min_val  = min_val  % 60; }
   if(hour_val >= 24) { hour_val  = hour_val % 24; }
}

void ArmRuleStartGuard(SRRule &rule)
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

bool IsRuleStartGuardReady(const SRRule &rule)
{
   datetime now_gmt = TimeGMT();
   if(rule.start_guard_mode == START_GUARD_TIMER)
      return (rule.rule_armed_gmt <= 0 || now_gmt >= rule.rule_armed_gmt);

   datetime now_wib = now_gmt + (7 * 3600);
   MqlDateTime dt;
   TimeToStruct(now_wib, dt);
   int now_sec = (dt.hour * 3600) + (dt.min * 60) + dt.sec;
   int tgt_sec = (rule.start_guard_hour * 3600) + (rule.start_guard_min * 60) + rule.start_guard_sec;
   return (now_sec >= tgt_sec);
}

int FindRuleIndexById(const int rid)
{
   for(int i = 0; i < ArraySize(g_rules); i++)
      if(g_rules[i].rule_id == rid) return i;
   return -1;
}

bool CommentMatchesRule(const string cmt, const int rule_id)
{
   string tag = StringFormat("SV2|R%d|", rule_id);
   return (StringFind(cmt, tag) == 0);
}

bool CommentIsRunner(const string cmt)
{
   return (StringFind(cmt, "|RN") > 0);
}

// Strict owner resolution for open position: checks live comment first, then opening deal comment
// Guarantees manual trades, other EAs, and OTHER rules on the same symbol are 100% IGNORED!
bool PositionBelongsToRule(const ulong pos_tkt, const string live_cmt, const int rule_id)
{
   if(CommentMatchesRule(live_cmt, rule_id)) return true;
   if(StringFind(live_cmt, "SV2|R") == 0)    return false; // Explicitly belongs to another rule_id!
   ulong om = 0; string oc = "", os = ""; double op = 0.0;
   if(GetPositionOpenDealMeta(pos_tkt, om, oc, op, os))
      return (om == InpMagicNumber && CommentMatchesRule(oc, rule_id));
   return false;
}

string SignalNameToCommentTag(const string sig_name)
{
   if(StringFind(sig_name, "SMC[") == 0)      return sig_name; // e.g. SMC[OB], SMC[FVG], SMC[BOS], SMC[CHOCH]
   if(sig_name == "SMC+POI")                  return "SMC";
   if(StringFind(sig_name, "NEWS[") == 0)     return "NEWS";
   if(StringFind(sig_name, "COMBO[NEWS") == 0) return "NEWS+HA";
   if(StringFind(sig_name, "COMBO[SMC[") == 0)
   {
      string inner = StringSubstr(sig_name, 6, StringLen(sig_name) - 10);
      StringReplace(inner, "iCHoCH", "iCH");
      StringReplace(inner, "CHOCH", "CH");
      StringReplace(inner, "IFVG", "IFV");
      return inner + "+HA";
   }
   if(sig_name == "COMBO[SMC+POI+HA]")        return "SMC+HA";
   if(StringFind(sig_name, "RE-ENTRY") == 0)  return "RE";
   return "SIG";
}

string ExtractSignalFromComment(const string cmt)
{
   if(StringFind(cmt, "SV2|R") != 0) return "";
   string parts[];
   int n = StringSplit(cmt, '|', parts);
   if(n >= 5)
   {
      string raw = parts[4];
      string low = raw;
      StringToLower(low);
      int b_sl = StringFind(low, "[sl");
      int b_tp = StringFind(low, "[tp");
      int b_so = StringFind(low, "[so");
      int cut  = -1;
      if(b_sl > 0 && (cut < 0 || b_sl < cut)) cut = b_sl;
      if(b_tp > 0 && (cut < 0 || b_tp < cut)) cut = b_tp;
      if(b_so > 0 && (cut < 0 || b_so < cut)) cut = b_so;
      if(cut > 0) raw = StringSubstr(raw, 0, cut);
      StringTrimRight(raw);
      return raw;
   }
   return "";
}

// Retrieve original EA Magic, Comment, Open Price, & Symbol for a position via HistorySelectByPosition
// Crucial on brokers where server-triggered TP/SL closing deals have DEAL_MAGIC == 0 & overwritten DEAL_COMMENT!
bool GetPositionOpenDealMeta(const ulong pos_id, ulong &out_magic, string &out_open_cmt,
                             double &out_open_price, string &out_sym)
{
   out_magic      = 0;
   out_open_cmt   = "";
   out_open_price = 0.0;
   out_sym        = "";
   if(pos_id == 0 || !HistorySelectByPosition(pos_id)) return false;
   int total = HistoryDealsTotal();
   for(int d = 0; d < total; d++)
   {
      ulong dt = HistoryDealGetTicket(d);
      if(dt == 0) continue;
      long ent = HistoryDealGetInteger(dt, DEAL_ENTRY);
      if(ent == DEAL_ENTRY_IN || ent == DEAL_ENTRY_INOUT)
      {
         out_magic      = (ulong)HistoryDealGetInteger(dt, DEAL_MAGIC);
         out_open_cmt   = HistoryDealGetString(dt, DEAL_COMMENT);
         out_open_price = HistoryDealGetDouble(dt, DEAL_PRICE);
         out_sym        = HistoryDealGetString(dt, DEAL_SYMBOL);
         return true;
      }
   }
   return false;
}

// IMMUTABLE rule_id: NEVER renumbers existing rules so multi-rule same-symbol ownership never collides on delete!
void SyncRuleIdsAndSave()
{
   for(int ri = 0; ri < ArraySize(g_rules); ri++)
   {
      if(g_rules[ri].rule_id <= 0)
         g_rules[ri].rule_id = g_next_rule_id++;
      if(g_rules[ri].rule_id >= g_next_rule_id)
         g_next_rule_id = g_rules[ri].rule_id + 1;
   }
   // Keep g_be_list[].rule_idx synced to each position's immutable rule_id
   for(int b = 0; b < ArraySize(g_be_list); b++)
      if(g_be_list[b].active && g_be_list[b].rule_id > 0)
         g_be_list[b].rule_idx = FindRuleIndexById(g_be_list[b].rule_id);
   SaveStateToFile();
}

int CountRuleOpenPositions(const int r, const ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)-1)
{
   string sym = g_rules[r].symbol;
   int rid    = g_rules[r].rule_id;
   int count  = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i)) continue;
      if(m_position.Symbol() != sym || m_position.Magic() != InpMagicNumber) continue;
      if(!PositionBelongsToRule(m_position.Ticket(), m_position.Comment(), rid)) continue;
      if(ptype == (ENUM_POSITION_TYPE)-1 || m_position.PositionType() == ptype) count++;
   }
   return count;
}

// Counts ONLY primary (2/3 or W0) open positions of THIS rule, ignoring surviving 1/3 runners
int CountRulePrimaryOpenPositions(const int r, const ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)-1)
{
   string sym = g_rules[r].symbol;
   int rid    = g_rules[r].rule_id;
   int count  = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i)) continue;
      if(m_position.Symbol() != sym || m_position.Magic() != InpMagicNumber) continue;
      string cmt = m_position.Comment();
      if(!PositionBelongsToRule(m_position.Ticket(), cmt, rid)) continue;
      if(CommentIsRunner(cmt)) continue;
      if(ptype == (ENUM_POSITION_TYPE)-1 || m_position.PositionType() == ptype) count++;
   }
   return count;
}

int CountRulePendingStopOrders(const int r)
{
   string sym = g_rules[r].symbol;
   int rid    = g_rules[r].rule_id;
   int count  = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      if(!m_order.SelectByIndex(i)) continue;
      if(m_order.Symbol() != sym || m_order.Magic() != InpMagicNumber) continue;
      ENUM_ORDER_TYPE ot = m_order.OrderType();
      if(ot != ORDER_TYPE_BUY_STOP && ot != ORDER_TYPE_SELL_STOP) continue;
      if(!CommentMatchesRule(m_order.Comment(), rid)) continue;
      count++;
   }
   return count;
}

// Continuation ONLY checks open positions strictly belonging to THIS rule (ignores manual, other EAs & other rules!)
bool AreRuleOpenPositionsSLInProfit(const int r)
{
   string sym = g_rules[r].symbol;
   int rid    = g_rules[r].rule_id;
   double pt  = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(pt <= 0.0) pt = _Point;
   if(pt <= 0.0) pt = 0.00001;
   double eps = pt * 0.5;

   int found = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i)) continue;
      if(m_position.Symbol() != sym || m_position.Magic() != InpMagicNumber) continue;
      if(!PositionBelongsToRule(m_position.Ticket(), m_position.Comment(), rid)) continue;
      found++;

      double open_p = m_position.PriceOpen();
      double cur_sl = m_position.StopLoss();
      ENUM_POSITION_TYPE ptype = m_position.PositionType();

      if(cur_sl <= 0.0) return false;
      if(ptype == POSITION_TYPE_BUY  && cur_sl <= (open_p + eps)) return false;
      if(ptype == POSITION_TYPE_SELL && cur_sl >= (open_p - eps)) return false;
   }
   return (found > 0);
}

void ResetRuleRealtimeState(const int r)
{
   g_rules[r].bull_bound_entered_time = 0;
   g_rules[r].bear_bound_entered_time = 0;
   g_rules[r].bull_bound_exit_time    = 0;
   g_rules[r].bear_bound_exit_time    = 0;
   datetime bar_t = (datetime)SeriesInfoInteger(g_rules[r].symbol, g_rules[r].timeframe, SERIES_LASTBAR_DATE);
   if(bar_t > 0)
   {
      g_rules[r].bull_last_checked_bar = bar_t;
      g_rules[r].bear_last_checked_bar = bar_t;
   }
}

ulong ResolvePositionTicket(const ulong order_ticket, const ulong deal_ticket, const string sym)
{
   if(order_ticket > 0 && PositionSelectByTicket(order_ticket))
      return order_ticket;
   if(deal_ticket > 0 && HistoryDealSelect(deal_ticket))
   {
      ulong pos_id = (ulong)HistoryDealGetInteger(deal_ticket, DEAL_POSITION_ID);
      if(pos_id > 0 && PositionSelectByTicket(pos_id)) return pos_id;
   }
   ulong best_tkt = 0;
   datetime best_t = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i)) continue;
      if(m_position.Symbol() == sym && m_position.Magic() == InpMagicNumber)
      {
         if(m_position.Time() >= best_t)
         {
            best_t = m_position.Time();
            best_tkt = m_position.Ticket();
         }
      }
   }
   return best_tkt;
}

//+------------------------------------------------------------------+
//| NOTIFICATIONS (SEPARATE OPEN / SL(MAXLOSS) / TP / DD 20% TOGGLES)|
//+------------------------------------------------------------------+
void DispatchPushAndAlert(const string msg, const bool send_push)
{
   Print(msg);
   if(!send_push) return;
   if(InpEnableSoundAlerts) Alert(msg);
   if(!IsTesterMode())
   {
      string push_msg = (StringLen(msg) > 255) ? StringSubstr(msg, 0, 255) : msg;
      if(!SendNotification(push_msg))
      {
         int err = GetLastError();
         if(err != 0)
            PrintFormat("[NOTIF WARN] SendNotification failed (Err=%d) | Check Tools->Options->Notifications", err);
      }
   }
}

bool WasTicketInRing(const ulong &buf[], const ulong ticket)
{
   if(ticket == 0) return false;
   int n = ArraySize(buf);
   for(int i = 0; i < n; i++)
      if(buf[i] == ticket) return true;
   return false;
}

void MarkTicketInRing(ulong &buf[], int &head, const ulong ticket)
{
   if(ticket == 0) return;
   int n = ArraySize(buf);
   if(n <= 0) return;
   buf[head % n] = ticket;
   head = (head + 1) % n;
}

bool WasDealProcessed(const ulong deal_ticket)
{
   return WasTicketInRing(g_processed_deals, deal_ticket);
}

void MarkDealProcessed(const ulong deal_ticket)
{
   MarkTicketInRing(g_processed_deals, g_processed_deal_head, deal_ticket);
}

//+------------------------------------------------------------------+
//| BE TRACKING REGISTRATION & ADAPTED 3 SAFEGUARDS (POINT 3 & 7)    |
//+------------------------------------------------------------------+
void RegisterBETracking(const ulong ticket, const int rule_idx, const string sym, const ENUM_TIMEFRAMES tf,
                        const bool enable_be_guard, const bool is_runner, const bool is_no_tp,
                        const double open_p, const double tp1_ref_p, const double tp1_dist,
                        const string sig_name = "",
                        const double init_imb = 0.0, const double init_vol = 0.0, const double init_spd = 0.0)
{
   bool   has_r    = (rule_idx >= 0 && rule_idx < ArraySize(g_rules));
   int    rid      = has_r ? g_rules[rule_idx].rule_id           : 0;
   int    decay_b  = has_r ? g_rules[rule_idx].be_decay_bars     : InpDecayBars;
   bool   kill_sw  = has_r ? g_rules[rule_idx].be_kill_switch    : InpEnableKillSwitch;
   double lk1_t    = has_r ? g_rules[rule_idx].runner_lock1_trig : InpRunnerLock1Trig;
   double lk1_s    = has_r ? g_rules[rule_idx].runner_lock1_sl   : InpRunnerLock1SL;
   double lk2_t    = has_r ? g_rules[rule_idx].runner_lock2_trig : InpRunnerLock2Trig;
   double lk2_s    = has_r ? g_rules[rule_idx].runner_lock2_sl   : InpRunnerLock2SL;
   bool   tr_tp_on = has_r ? g_rules[rule_idx].enable_trail_tp   : InpEnableTrailTP;
   bool   rt_tp_on = has_r ? g_rules[rule_idx].enable_rt_trail_tp: InpEnableRTTrailTP;
   double tr_ext   = has_r ? g_rules[rule_idx].trail_ext_pct     : InpTrailExtRemPct;
   double tr_rv    = has_r ? g_rules[rule_idx].trail_relvol      : InpRelVolThreshold;
   double b_imb    = (init_imb > 0.0) ? init_imb : (has_r ? g_rules[rule_idx].tick_imb_ratio  : InpTickImbRatio);
   double b_vol    = (init_vol > 0.0) ? init_vol : (has_r ? g_rules[rule_idx].tick_vol_mult   : InpTickVolMult);
   double b_spd    = (init_spd > 0.0) ? init_spd : (has_r ? g_rules[rule_idx].tick_speed_mult : InpTickSpeedMult);
   string eff_sig  = sig_name;
   if(eff_sig == "" && has_r) eff_sig = g_rules[rule_idx].wave_signal_name;
   if(eff_sig == "") eff_sig = "SIGNAL";
   double init_tp_d = tp1_dist;
   if(m_position.SelectByTicket(ticket) && m_position.TakeProfit() > 0.0)
      init_tp_d = MathAbs(m_position.TakeProfit() - m_position.PriceOpen());

   for(int i = 0; i < ArraySize(g_be_list); i++)
   {
      if(g_be_list[i].ticket == ticket)
      {
         g_be_list[i].rule_id           = rid;
         g_be_list[i].rule_idx          = rule_idx;
         if(sig_name != "") g_be_list[i].signal_name = sig_name;
         g_be_list[i].enable_be_guard   = enable_be_guard;
         g_be_list[i].be_decay_bars     = decay_b;
         g_be_list[i].be_kill_switch    = kill_sw;
         g_be_list[i].runner_lock1_trig = lk1_t;
         g_be_list[i].runner_lock1_sl   = lk1_s;
         g_be_list[i].runner_lock2_trig = lk2_t;
         g_be_list[i].runner_lock2_sl   = lk2_s;
         g_be_list[i].enable_trail_tp   = tr_tp_on;
         g_be_list[i].enable_rt_trail_tp= rt_tp_on;
         g_be_list[i].trail_ext_pct     = tr_ext;
         g_be_list[i].trail_relvol      = tr_rv;
         if(init_imb > 0.0) g_be_list[i].init_burst_imb = b_imb;
         if(init_vol > 0.0) g_be_list[i].init_burst_vol = b_vol;
         if(init_spd > 0.0) g_be_list[i].init_burst_spd = b_spd;
         g_be_list[i].is_runner         = is_runner;
         g_be_list[i].is_no_tp          = is_no_tp;
         if(tp1_ref_p > 0.0) g_be_list[i].tp1_ref_price   = tp1_ref_p;
         if(tp1_dist  > 0.0) g_be_list[i].tp1_dist        = tp1_dist;
         if(init_tp_d > 0.0 && g_be_list[i].initial_tp_dist <= 0.0) g_be_list[i].initial_tp_dist = init_tp_d;
         g_be_list[i].active            = true;
         return;
      }
   }

   int sz = ArraySize(g_be_list);
   ArrayResize(g_be_list, sz + 1);
   g_be_list[sz].ticket                   = ticket;
   g_be_list[sz].rule_id                  = rid;
   g_be_list[sz].rule_idx                 = rule_idx;
   g_be_list[sz].symbol                   = sym;
   g_be_list[sz].timeframe                = tf;
   g_be_list[sz].signal_name              = eff_sig;
   g_be_list[sz].enable_be_guard          = enable_be_guard;
   g_be_list[sz].be_decay_bars            = decay_b;
   g_be_list[sz].be_kill_switch           = kill_sw;
   g_be_list[sz].runner_lock1_trig        = lk1_t;
   g_be_list[sz].runner_lock1_sl          = lk1_s;
   g_be_list[sz].runner_lock2_trig        = lk2_t;
   g_be_list[sz].runner_lock2_sl          = lk2_s;
   g_be_list[sz].enable_trail_tp          = tr_tp_on;
   g_be_list[sz].enable_rt_trail_tp       = rt_tp_on;
   g_be_list[sz].trail_ext_pct            = tr_ext;
   g_be_list[sz].trail_relvol             = tr_rv;
   g_be_list[sz].init_burst_imb           = b_imb;
   g_be_list[sz].init_burst_vol           = b_vol;
   g_be_list[sz].init_burst_spd           = b_spd;
   g_be_list[sz].rt_last_ref_price        = open_p;
   g_be_list[sz].initial_tp_dist          = init_tp_d;
   g_be_list[sz].prev_tp_level            = 0.0;
   g_be_list[sz].trail_cycle              = 0;
   g_be_list[sz].b2_trail_triggered       = false;
   g_be_list[sz].is_runner                = is_runner;
   g_be_list[sz].is_no_tp                 = is_no_tp;
   g_be_list[sz].need_be_after_tp1        = false;
   g_be_list[sz].be_applied               = false;
   g_be_list[sz].locked_profit_floor      = false;
   g_be_list[sz].tp1_be_locked            = false;
   g_be_list[sz].cleared_stop_on_tr       = false;
   g_be_list[sz].open_price               = open_p;
   g_be_list[sz].tp1_ref_price            = tp1_ref_p;
   g_be_list[sz].tp1_dist                 = tp1_dist;
   g_be_list[sz].floor_ref_price          = 0.0;
   g_be_list[sz].floor_stage              = 0;
   g_be_list[sz].be_bar_time              = 0;
   g_be_list[sz].last_decay_bar_time      = 0;
   g_be_list[sz].last_killswitch_bar_time = 0;
   g_be_list[sz].manual_disarm_time       = 0;
   g_be_list[sz].rt_be_pending_time       = 0;
   g_be_list[sz].peak_price               = open_p;
   g_be_list[sz].active                   = true;
}

string GetTrackedSignalName(const ulong ticket, const int r)
{
   for(int i = 0; i < ArraySize(g_be_list); i++)
      if(g_be_list[i].ticket == ticket && g_be_list[i].signal_name != "")
         return g_be_list[i].signal_name;
   if(r >= 0 && r < ArraySize(g_rules) && g_rules[r].wave_signal_name != "")
      return g_rules[r].wave_signal_name;
   return "STOP-REV";
}

void MarkRunnerForImmediateBE(const ulong runner_ticket)
{
   for(int i = 0; i < ArraySize(g_be_list); i++)
   {
      if(g_be_list[i].ticket == runner_ticket && g_be_list[i].active)
      {
         g_be_list[i].need_be_after_tp1 = true;
         return;
      }
   }
}

void SyncBEGuardConfigForRule(const int r)
{
   int rid = g_rules[r].rule_id;
   for(int i = 0; i < ArraySize(g_be_list); i++)
   {
      if(g_be_list[i].active && (g_be_list[i].rule_id == rid || (g_be_list[i].rule_id == 0 && g_be_list[i].rule_idx == r)))
      {
         g_be_list[i].rule_id           = rid;
         g_be_list[i].rule_idx          = r;
         g_be_list[i].enable_be_guard   = g_rules[r].enable_be_guard;
         g_be_list[i].be_decay_bars     = g_rules[r].be_decay_bars;
         g_be_list[i].be_kill_switch    = g_rules[r].be_kill_switch;
         g_be_list[i].runner_lock1_trig = g_rules[r].runner_lock1_trig;
         g_be_list[i].runner_lock1_sl   = g_rules[r].runner_lock1_sl;
         g_be_list[i].runner_lock2_trig = g_rules[r].runner_lock2_trig;
         g_be_list[i].runner_lock2_sl   = g_rules[r].runner_lock2_sl;
         g_be_list[i].enable_trail_tp   = g_rules[r].enable_trail_tp;
         g_be_list[i].enable_rt_trail_tp= g_rules[r].enable_rt_trail_tp;
         g_be_list[i].trail_ext_pct     = g_rules[r].trail_ext_pct;
         g_be_list[i].trail_relvol      = g_rules[r].trail_relvol;
         g_be_list[i].timeframe         = g_rules[r].timeframe;
      }
   }
}

// Adapted 3 Safeguards from Multirule (No Auto-Trail / No TP Extension):
// 1. Works for No TP positions (cur_tp == 0) via tp1_ref_price & Bar-1 Rejection Kill-Switch
// 2. Runner mandatory BE (± Spread) on Primary TP hit (Point 2)
// 3. Runner No-TP automatic BE to Entry #1 TP price at 2.5x TP1 profit (Point 3)
// 4. Guaranteed Floor (post-BE/milestone) + Decaying Target (if TP > 0) + Rejection Kill-Switch (works w/ No TP)
// Shared helper for STEP B2 [TRAIL TP] & STEP B3 [RT TRAIL TP] (Paritas V1 + Safety Gate):
// NEVER extends TP unless SL can safely sit at >= BE (open +/- spread); sets BE without choking TP1 early,
// keeps prev_tp_level & trail_cycle synced so Guaranteed Floor locks 100% TP1 on penetration.
bool ApplyTrailTPExtension(const int be_idx, const ulong tkt, const string sym, const ENUM_TIMEFRAMES t_tf,
                           const ENUM_POSITION_TYPE ptype, const int digits, const double open_p,
                           const double bid, const double ask, const double pt, const double eps,
                           const double min_safe_dist, const double be_offset,
                           double &cur_sl, double &cur_tp, const double new_tp, double &out_old_tp,
                           const bool allow_be = true)
{
   out_old_tp = cur_tp;
   bool tp_valid = (ptype == POSITION_TYPE_BUY) ? (new_tp > cur_tp + pt) : (new_tp < cur_tp - pt);
   if(!tp_valid) return false;

   double new_sl = cur_sl;
   if(allow_be)
   {
      double be_sl = (ptype == POSITION_TYPE_BUY) ? NormalizeDouble(open_p + be_offset, digits)
                                                  : NormalizeDouble(open_p - be_offset, digits);
      if(ptype == POSITION_TYPE_BUY)
      {
         if((bid - be_sl) >= min_safe_dist && (new_sl <= 0.0 || be_sl > new_sl + eps))
            new_sl = be_sl;
         if(new_sl <= open_p + eps) return false; // Refuse TP extension if SL cannot even move >= BE!
      }
      else
      {
         if((be_sl - ask) >= min_safe_dist && (new_sl <= 0.0 || be_sl < new_sl - eps))
            new_sl = be_sl;
         if(new_sl <= 0.0 || new_sl >= open_p - eps) return false;
      }
   }

   if(!m_trade.PositionModify(tkt, new_sl, new_tp)) return false;

   cur_tp = new_tp;
   cur_sl = new_sl;
   g_be_list[be_idx].prev_tp_level = out_old_tp;
   g_be_list[be_idx].trail_cycle++;

   if(allow_be)
   {
      g_be_list[be_idx].be_applied = true;
      if(g_be_list[be_idx].be_bar_time == 0) g_be_list[be_idx].be_bar_time = iTime(sym, t_tf, 0);

      if(!g_be_list[be_idx].is_runner && !g_be_list[be_idx].cleared_stop_on_tr)
      {
         int r_idx = (g_be_list[be_idx].rule_id > 0) ? FindRuleIndexById(g_be_list[be_idx].rule_id)
                                                     : g_be_list[be_idx].rule_idx;
         if(r_idx >= 0 && r_idx < ArraySize(g_rules))
         {
            CancelCyclePendingOrders(r_idx);
            g_rules[r_idx].wave_stop_placed = true;
            for(int k = 0; k < g_rules[r_idx].wave_pos_cnt; k++)
            {
               ulong r_tk = g_rules[r_idx].wave_pos_tickets[k];
               if(r_tk != tkt && g_rules[r_idx].wave_pos_is_runner[k] && PositionSelectByTicket(r_tk))
                  MarkRunnerForImmediateBE(r_tk);
            }
            m_position.SelectByTicket(tkt);
            g_be_list[be_idx].cleared_stop_on_tr = true;
            SyncRuleIdsAndSave();
         }
      }
   }
   return true;
}

void ProcessBEProtection()
{
   int sz = ArraySize(g_be_list);
   for(int i = sz - 1; i >= 0; i--)
   {
      if(!g_be_list[i].active) continue;

      ulong tkt = g_be_list[i].ticket;
      if(!m_position.SelectByTicket(tkt))
      {
         g_be_list[i].active = false;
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
      double spread  = MathMax(0.0, ask - bid);
      int    digits  = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      double pt      = SymbolInfoDouble(sym, SYMBOL_POINT);
      if(pt <= 0.0) pt = 0.00001;
      double eps     = pt * 0.5;
      long   stops_l = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
      double min_safe_dist = MathMax(stops_l * pt, spread * 1.5) + pt;
      double be_offset     = MathMax(spread, pt); // Guarantee SL strictly in profit even on 0-spread accounts

      if(g_be_list[i].peak_price <= 0.0) g_be_list[i].peak_price = open_p;
      if(ptype == POSITION_TYPE_BUY  && bid > g_be_list[i].peak_price) g_be_list[i].peak_price = bid;
      if(ptype == POSITION_TYPE_SELL && ask < g_be_list[i].peak_price) g_be_list[i].peak_price = ask;

      m_trade.SetExpertMagicNumber(m_position.Magic());

      // Check 1-way BE state & 15s manual disarm cooldown (from Multirule)
      bool sl_is_be = (ptype == POSITION_TYPE_BUY)  ? (cur_sl > 0.0 && cur_sl >= (open_p - eps))
                                                    : (cur_sl > 0.0 && cur_sl <= (open_p + eps));
      if(sl_is_be)
      {
         if(!g_be_list[i].be_applied)
         {
            g_be_list[i].be_applied  = true;
            g_be_list[i].be_bar_time = iTime(sym, g_be_list[i].timeframe, 0);
         }
      }
      else if(g_be_list[i].be_applied)
      {
         // Trader manually moved SL back into loss territory -> 15s cooldown
         g_be_list[i].manual_disarm_time = TimeCurrent();
         g_be_list[i].be_applied         = false;
      }

      bool in_cooldown = (g_be_list[i].manual_disarm_time > 0 && (TimeCurrent() - g_be_list[i].manual_disarm_time) < 15);
      if(in_cooldown) continue;

      // STEP A (Point 2): Runner MUST move SL to BE ± Spread once Primary hits TP
      if(g_be_list[i].need_be_after_tp1 && !g_be_list[i].be_applied)
      {
         double be_sl = (ptype == POSITION_TYPE_BUY) ? NormalizeDouble(open_p + be_offset, digits)
                                                     : NormalizeDouble(open_p - be_offset, digits);
         bool can_modify = (ptype == POSITION_TYPE_BUY)
                           ? (bid - be_sl >= min_safe_dist && be_sl > cur_sl + eps)
                           : (be_sl - ask >= min_safe_dist && (cur_sl == 0.0 || be_sl < cur_sl - eps));
         if(can_modify)
         {
            if(m_trade.PositionModify(tkt, be_sl, cur_tp))
            {
               cur_sl = be_sl;
               g_be_list[i].be_applied       = true;
               g_be_list[i].need_be_after_tp1 = false;
               g_be_list[i].be_bar_time      = iTime(sym, g_be_list[i].timeframe, 0);
               PrintFormat("[RUNNER BE] %s #%I64u moved to BE (%s Spread) at %.5f after Primary TP.",
                           sym, tkt, (ptype == POSITION_TYPE_BUY ? "+" : "-"), be_sl);
            }
         }
      }

      // STEP B (Point 3 + Stepped Runner Lock):
      // Configurable Stage 1 (default 1.5x TP1 -> +0.5x TP1) & Stage 2 (default 2.5x TP1 -> 1.0x TP1)
      // When InpExpPrimaryStepLock is true, also applies to Primary positions!
      bool step_b_eligible = InpExpPrimaryStepLock
                             ? (g_be_list[i].tp1_dist > 0.0 && g_be_list[i].tp1_ref_price > 0.0)
                             : (g_be_list[i].is_runner && (g_be_list[i].is_no_tp || cur_tp <= 0.0) &&
                                g_be_list[i].tp1_dist > 0.0 && g_be_list[i].tp1_ref_price > 0.0);
      if(step_b_eligible)
      {
         double gain_now = (ptype == POSITION_TYPE_BUY) ? (bid - open_p) : (open_p - ask);
         double lk1_t = (g_be_list[i].runner_lock1_trig > 0.0) ? g_be_list[i].runner_lock1_trig : InpRunnerLock1Trig;
         double lk1_s = MathMax(0.0, g_be_list[i].runner_lock1_sl);
         double lk2_t = MathMax(lk1_t, (g_be_list[i].runner_lock2_trig > 0.0) ? g_be_list[i].runner_lock2_trig : InpRunnerLock2Trig);
         double lk2_s = MathMax(lk1_s, (g_be_list[i].runner_lock2_sl > 0.0) ? g_be_list[i].runner_lock2_sl : InpRunnerLock2SL);

         if(g_be_list[i].floor_stage == 0 && !g_be_list[i].tp1_be_locked && lk1_t > 0.0 && gain_now >= (g_be_list[i].tp1_dist * lk1_t))
         {
            double lock1_p = (ptype == POSITION_TYPE_BUY) ? (open_p + g_be_list[i].tp1_dist * lk1_s)
                                                          : (open_p - g_be_list[i].tp1_dist * lk1_s);
            double lock_sl = NormalizeDouble(lock1_p, digits);
            if(ptype == POSITION_TYPE_BUY  && (bid - lock_sl) < min_safe_dist) lock_sl = NormalizeDouble(bid - min_safe_dist, digits);
            if(ptype == POSITION_TYPE_SELL && (lock_sl - ask) < min_safe_dist) lock_sl = NormalizeDouble(ask + min_safe_dist, digits);

            bool improves = (ptype == POSITION_TYPE_BUY) ? (lock_sl > cur_sl + eps) : (cur_sl == 0.0 || lock_sl < cur_sl - eps);
            if(improves && m_trade.PositionModify(tkt, lock_sl, cur_tp))
            {
               cur_sl = lock_sl;
               g_be_list[i].be_applied          = true;
               g_be_list[i].locked_profit_floor = true;
               g_be_list[i].floor_stage         = 1;
               g_be_list[i].floor_ref_price     = lock1_p;
               PrintFormat("[RUNNER %.2fx TP LOCK] %s #%I64u reached %.2fx TP1 -> SL locked to +%.2fx TP1 (%.5f)",
                           lk1_t, sym, tkt, lk1_t, lk1_s, lock_sl);
            }
         }

         if(!g_be_list[i].tp1_be_locked && lk2_t > 0.0 && gain_now >= (g_be_list[i].tp1_dist * lk2_t))
         {
            double lock2_p = (MathAbs(lk2_s - 1.0) < 1e-6) ? g_be_list[i].tp1_ref_price
                             : ((ptype == POSITION_TYPE_BUY) ? (open_p + g_be_list[i].tp1_dist * lk2_s)
                                                             : (open_p - g_be_list[i].tp1_dist * lk2_s));
            double lock_sl = NormalizeDouble(lock2_p, digits);
            if(ptype == POSITION_TYPE_BUY  && (bid - lock_sl) < min_safe_dist) lock_sl = NormalizeDouble(bid - min_safe_dist, digits);
            if(ptype == POSITION_TYPE_SELL && (lock_sl - ask) < min_safe_dist) lock_sl = NormalizeDouble(ask + min_safe_dist, digits);

            bool improves = (ptype == POSITION_TYPE_BUY) ? (lock_sl > cur_sl + eps) : (cur_sl == 0.0 || lock_sl < cur_sl - eps);
            if(improves && m_trade.PositionModify(tkt, lock_sl, cur_tp))
            {
               cur_sl = lock_sl;
               g_be_list[i].tp1_be_locked       = true;
               g_be_list[i].be_applied          = true;
               g_be_list[i].locked_profit_floor = true;
               g_be_list[i].floor_ref_price     = lock2_p;
               g_be_list[i].floor_stage         = 2;
               PrintFormat("[RUNNER %.2fx TP LOCK] %s #%I64u reached %.2fx TP1 -> SL locked to +%.2fx TP1 (%.5f)",
                           lk2_t, sym, tkt, lk2_t, lk2_s, lock_sl);
            }
         }
      }

      // STEP B2 (Exp Feature 4 & 5): Multirule Trailing TP (TP Extension Only, NO Trail SL!)
      // - If Primary (2/3 or W0) triggers Trail TP: MUST move SL to BE (± Spread) AND move opposite Pending Stop to BE!
      // - If Runner (1/3) triggers Trail TP (when TP > 0): extends TP ONLY, does NOT alter BE rules!
      if(g_be_list[i].enable_trail_tp && cur_tp > 0.0)
      {
         ENUM_TIMEFRAMES t_tf = g_be_list[i].timeframe; // Strictly Rule TF
         double curr_tr_ext = GetTrueRange(sym, t_tf, 0);
         for(int s = 1; s <= 4; s++)
         {
            double c_p = iClose(sym, t_tf, s);
            if(c_p <= 0.0) break;
            bool bar_profit = (ptype == POSITION_TYPE_BUY) ? (c_p > open_p) : (c_p < open_p);
            if(!bar_profit) break;
            double tr_s = GetTrueRange(sym, t_tf, s);
            if(tr_s > curr_tr_ext) curr_tr_ext = tr_s;
         }
         double ewma_tr = GetEWMA_TR(sym, t_tf, InpEWMABars, InpEWMALambda);
         if(ewma_tr <= 0.0) ewma_tr = pt * 10.0;
         double rel_vol = curr_tr_ext / ewma_tr;
         double atr_ref = CalculateATR100(sym, t_tf, InpATRPeriod);
         if(atr_ref <= 0.0) atr_ref = ewma_tr;

         double base_tp_d = (g_be_list[i].initial_tp_dist > 0.0) ? g_be_list[i].initial_tp_dist : MathAbs(cur_tp - open_p);
         double ext_pct_r = (g_be_list[i].trail_ext_pct > 0.0) ? (g_be_list[i].trail_ext_pct / 100.0) : (InpTrailExtRemPct / 100.0);
         double rv_thresh = (g_be_list[i].trail_relvol > 0.0) ? g_be_list[i].trail_relvol : InpRelVolThreshold;

         double ext_rem  = (ptype == POSITION_TYPE_BUY) ? (cur_tp - bid) : (ask - cur_tp);
         double ext_gain = (ptype == POSITION_TYPE_BUY) ? (bid - open_p) : (open_p - ask);
         bool progress_ok = (base_tp_d > 0.0) && (ext_rem <= base_tp_d * ext_pct_r) && (ext_gain >= base_tp_d * (1.0 - ext_pct_r));

         double b0_o = iOpen(sym, t_tf, 0), b0_h = iHigh(sym, t_tf, 0), b0_l = iLow(sym, t_tf, 0);
         bool live_rej = (ptype == POSITION_TYPE_BUY)  ? (bid < b0_o && (b0_h - bid) > (curr_tr_ext * 0.5))
                                                       : (ask > b0_o && (ask - b0_l) > (curr_tr_ext * 0.5));

         if(progress_ok && rel_vol >= rv_thresh && !live_rej)
         {
            double excess = rel_vol - rv_thresh;
            double ext_amt = MathMin(excess * atr_ref * InpExtendFactor, InpMaxExtendATR * atr_ref);
            if(ext_amt < base_tp_d * 0.5) ext_amt = base_tp_d * 0.5;

            double new_tp = (ptype == POSITION_TYPE_BUY) ? NormalizeDouble(cur_tp + ext_amt, digits)
                                                         : NormalizeDouble(cur_tp - ext_amt, digits);
            double old_tp_log = cur_tp;
            if(ApplyTrailTPExtension(i, tkt, sym, t_tf, ptype, digits, open_p, bid, ask, pt, eps,
                                     min_safe_dist, be_offset, cur_sl, cur_tp, new_tp, old_tp_log, !InpExpB2NoBE))
            {
               g_be_list[i].b2_trail_triggered = true;
               bool do_primary_be = !g_be_list[i].is_runner && !InpExpB2NoBE;
               PrintFormat("[TRAIL TP] %s #%I64u (%s %s) Cycle %d | RelVol=%.2fx | TP %.5f -> %.5f | SL=%.5f%s",
                           sym, tkt, (ptype == POSITION_TYPE_BUY ? "BUY" : "SELL"),
                           (g_be_list[i].is_runner ? "RUNNER" : "PRIMARY"), g_be_list[i].trail_cycle,
                           rel_vol, old_tp_log, cur_tp, cur_sl,
                           (do_primary_be ? " | Stops Deleted + Profit/BE Lock" : " | Profit/BE Lock"));
            }
         }
      }

      // STEP B3 (ExpV2 Additive): Dynamic Realtime Tick-Burst Trailing TP
      // Disamakan dengan ambang progres Trail TP V1 (default >= 80% jarak TP1 via TrailExtRemPct = 20%)
      // serta opsi wajib menunggu STEP B2 (RelVol) terpicu lebih dulu agar TP1 tidak terpotong prematur!
      if(g_be_list[i].enable_rt_trail_tp && cur_tp > 0.0)
      {
         double live_p = (ptype == POSITION_TYPE_BUY) ? bid : ask;
         double base_tp_d_rt = (g_be_list[i].initial_tp_dist > 0.0) ? g_be_list[i].initial_tp_dist : MathAbs(cur_tp - open_p);
         double ext_pct_rt   = (g_be_list[i].trail_ext_pct > 0.0) ? (g_be_list[i].trail_ext_pct / 100.0) : (InpTrailExtRemPct / 100.0);
         double ext_rem_rt   = (ptype == POSITION_TYPE_BUY) ? (cur_tp - bid) : (ask - cur_tp);
         double ext_gain_rt  = (ptype == POSITION_TYPE_BUY) ? (bid - open_p) : (open_p - ask);
         bool   rt_prog_ok   = (base_tp_d_rt > 0.0) && (ext_rem_rt <= base_tp_d_rt * ext_pct_rt) && (ext_gain_rt >= base_tp_d_rt * (1.0 - ext_pct_rt));
         bool   b2_gate_ok   = g_be_list[i].b2_trail_triggered;

         if(!b2_gate_ok || !rt_prog_ok)
         {
            // Belum memenuhi syarat (tunggu B2 terpicu dan/atau zona 80% TP1) -> geser watermark halus tanpa CopyTicksRange!
            if(!b2_gate_ok || g_be_list[i].rt_last_ref_price <= 0.0) g_be_list[i].rt_last_ref_price = live_p;
            else if(ptype == POSITION_TYPE_BUY  && live_p > g_be_list[i].rt_last_ref_price) g_be_list[i].rt_last_ref_price = live_p;
            else if(ptype == POSITION_TYPE_SELL && live_p < g_be_list[i].rt_last_ref_price) g_be_list[i].rt_last_ref_price = live_p;
         }
         else
         {
            if(g_be_list[i].rt_last_ref_price <= 0.0) g_be_list[i].rt_last_ref_price = live_p;
            double delta = (ptype == POSITION_TYPE_BUY) ? (live_p - g_be_list[i].rt_last_ref_price)
                                                        : (g_be_list[i].rt_last_ref_price - live_p);
            double min_step = MathMax(GetSmartPipSize(sym), spread);
            if(min_step <= 0.0) min_step = pt * 10.0;

            if(delta >= min_step)
            {
               // Advance watermark smoothly regardless so resumed burst never leaps stale distance
               g_be_list[i].rt_last_ref_price = live_p;

               int r_idx_rt = (g_be_list[i].rule_id > 0) ? FindRuleIndexById(g_be_list[i].rule_id) : g_be_list[i].rule_idx;
               int w_sec_rt = (r_idx_rt >= 0 && r_idx_rt < ArraySize(g_rules)) ? g_rules[r_idx_rt].tick_window_sec : InpTickWindowSec;
               int mb_rt    = (r_idx_rt >= 0 && r_idx_rt < ArraySize(g_rules)) ? g_rules[r_idx_rt].tick_min_burst  : InpTickMinBurst;

               double rt_imb = 0.0, rt_vol = 0.0, rt_spd = 0.0;
               int rt_bt = 0, rt_ft = 0; bool rt_dom = false; string rt_err = "";
               if(MeasureRealtimeOrderflow(sym, (ptype == POSITION_TYPE_BUY), w_sec_rt, mb_rt,
                                           rt_imb, rt_vol, rt_spd, rt_bt, rt_ft, rt_dom, rt_err))
               {
                  bool burst3_ok = (rt_imb >= g_be_list[i].init_burst_imb &&
                                    rt_vol >= g_be_list[i].init_burst_vol &&
                                    rt_spd >= g_be_list[i].init_burst_spd);
                  if(burst3_ok)
                  {
                     double new_tp = (ptype == POSITION_TYPE_BUY) ? NormalizeDouble(cur_tp + delta, digits)
                                                                  : NormalizeDouble(cur_tp - delta, digits);
                     double old_tp_log = cur_tp;
                     if(ApplyTrailTPExtension(i, tkt, sym, g_be_list[i].timeframe, ptype, digits, open_p,
                                              bid, ask, pt, eps, min_safe_dist, be_offset,
                                              cur_sl, cur_tp, new_tp, old_tp_log, !InpExpDelayedCandleBE))
                     {
                        if(InpExpDelayedCandleBE && !g_be_list[i].be_applied && g_be_list[i].rt_be_pending_time == 0)
                           g_be_list[i].rt_be_pending_time = TimeCurrent();
                        if(InpExpRealtimeTrailSL)
                        {
                           bool step_lock_on = (InpExpPrimaryStepLock || (g_be_list[i].is_runner && (g_be_list[i].is_no_tp || cur_tp <= 0.0))) &&
                                               (g_be_list[i].tp1_dist > 0.0 && g_be_list[i].tp1_ref_price > 0.0) &&
                                               (((g_be_list[i].runner_lock2_trig > 0.0) ? g_be_list[i].runner_lock2_trig : InpRunnerLock2Trig) > 0.0);
                           bool rt_sl_allowed = (!step_lock_on) || (g_be_list[i].tp1_be_locked && g_be_list[i].floor_stage >= 2);
                           if(rt_sl_allowed)
                           {
                              double rt_sl = (ptype == POSITION_TYPE_BUY) ? NormalizeDouble(cur_sl + delta, digits)
                                                                          : NormalizeDouble(cur_sl - delta, digits);
                              if(ptype == POSITION_TYPE_BUY  && (bid - rt_sl) < min_safe_dist) rt_sl = NormalizeDouble(bid - min_safe_dist, digits);
                              if(ptype == POSITION_TYPE_SELL && (rt_sl - ask) < min_safe_dist) rt_sl = NormalizeDouble(ask + min_safe_dist, digits);
                              bool sl_imp = (ptype == POSITION_TYPE_BUY) ? (rt_sl > cur_sl + eps) : (cur_sl == 0.0 || rt_sl < cur_sl - eps);
                              if(sl_imp && m_trade.PositionModify(tkt, rt_sl, cur_tp))
                              {
                                 cur_sl = rt_sl;
                                 PrintFormat("[EXP RT TRAIL SL] %s #%I64u (%s) SL trailed by %.5f -> %.5f",
                                             sym, tkt, (ptype == POSITION_TYPE_BUY ? "BUY" : "SELL"), delta, cur_sl);
                              }
                           }
                        }
                        if(g_is_tester) g_tdiag.rt_trail_triggers++;
                        PrintFormat("[RT TRAIL TP] %s #%I64u (%s) Burst(%.2f/%.2f/%.2f >= %.2f/%.2f/%.2f) | TP %.5f -> %.5f | SL=%.5f",
                                    sym, tkt, (ptype == POSITION_TYPE_BUY ? "BUY" : "SELL"),
                                    rt_imb, rt_vol, rt_spd,
                                    g_be_list[i].init_burst_imb, g_be_list[i].init_burst_vol, g_be_list[i].init_burst_spd,
                                    old_tp_log, cur_tp, cur_sl);
                     }
                  }
               }
            }
         }
      }

      // STEP B4 (Exp): Delayed Trail BE (0.5x TF Rule) + Candle Color Confirmation
      if(InpExpDelayedCandleBE && !g_be_list[i].be_applied && g_be_list[i].rt_be_pending_time > 0)
      {
         int half_tf_be = MathMax(1, PeriodSeconds(g_be_list[i].timeframe) / 2);
         if((TimeCurrent() - g_be_list[i].rt_be_pending_time) >= half_tf_be)
         {
            double b0_o = iOpen(sym, g_be_list[i].timeframe, 0);
            double b0_c = iClose(sym, g_be_list[i].timeframe, 0);
            bool color_ok = (ptype == POSITION_TYPE_BUY) ? (b0_c > b0_o) : (b0_c < b0_o);
            g_be_list[i].rt_be_pending_time = 0; // Reset either way (cancel & wait for next trigger if color wrong)
            if(color_ok)
            {
               double be_sl = (ptype == POSITION_TYPE_BUY) ? NormalizeDouble(open_p + be_offset, digits)
                                                           : NormalizeDouble(open_p - be_offset, digits);
               bool can_mod = (ptype == POSITION_TYPE_BUY)
                              ? (bid - be_sl >= min_safe_dist && be_sl > cur_sl + eps)
                              : (be_sl - ask >= min_safe_dist && (cur_sl == 0.0 || be_sl < cur_sl - eps));
               if(can_mod && m_trade.PositionModify(tkt, be_sl, cur_tp))
               {
                  cur_sl = be_sl;
                  g_be_list[i].be_applied  = true;
                  g_be_list[i].be_bar_time = iTime(sym, g_be_list[i].timeframe, 0);
                  if(!g_be_list[i].is_runner && !g_be_list[i].cleared_stop_on_tr)
                  {
                     int r_idx_be = (g_be_list[i].rule_id > 0) ? FindRuleIndexById(g_be_list[i].rule_id) : g_be_list[i].rule_idx;
                     if(r_idx_be >= 0 && r_idx_be < ArraySize(g_rules))
                     {
                        CancelCyclePendingOrders(r_idx_be);
                        g_rules[r_idx_be].wave_stop_placed = true;
                        for(int k = 0; k < g_rules[r_idx_be].wave_pos_cnt; k++)
                        {
                           ulong r_tk = g_rules[r_idx_be].wave_pos_tickets[k];
                           if(r_tk != tkt && g_rules[r_idx_be].wave_pos_is_runner[k] && PositionSelectByTicket(r_tk))
                              MarkRunnerForImmediateBE(r_tk);
                        }
                        m_position.SelectByTicket(tkt);
                        g_be_list[i].cleared_stop_on_tr = true;
                        SyncRuleIdsAndSave();
                     }
                  }
                  PrintFormat("[EXP DELAYED BE] %s #%I64u (%s) moved to BE (%s Spread) at %.5f after 0.5x TF + candle color OK",
                              sym, tkt, (ptype == POSITION_TYPE_BUY ? "BUY" : "SELL"),
                              (ptype == POSITION_TYPE_BUY ? "+" : "-"), be_sl);
               }
            }
            else
            {
               PrintFormat("[EXP DELAYED BE CANCEL] %s #%I64u (%s) candle color opposite after 0.5x TF -> waiting next RT Trail TP",
                           sym, tkt, (ptype == POSITION_TYPE_BUY ? "BUY" : "SELL"));
            }
         }
      }

      // STEP C (Point 7): Multirule 3-Pillar BE Safeguards (active whenever position is already at BE)
      if(!g_be_list[i].enable_be_guard || !g_be_list[i].be_applied) continue;

      ENUM_TIMEFRAMES tf = g_be_list[i].timeframe; // Strictly Rule TF
      double curr_tr = GetTrueRange(sym, tf, 0);
      double pen_buf = MathMax(spread * 2.0, curr_tr * 0.25);

      // --- PILLAR 1: GUARANTEED FLOOR (Works WITH or WITHOUT TP!) ---
      // For No-TP runner: preserves 2.5x rule first; once tp1_be_locked, protects TP1 floor & stepped +1x TP1 milestones
      // For TP > 0 positions at BE: if price penetrates TP1_ref + buffer (e.g. 2xRR runner), locks sub-floor / 100% TP1 floor
      if(g_be_list[i].tp1_dist > 0.0)
      {
         double target_floor = 0.0;
         if(g_be_list[i].is_runner && (g_be_list[i].is_no_tp || cur_tp <= 0.0))
         {
            if(g_be_list[i].tp1_be_locked)
            {
               // Ensure full lock at Stage 2 SL and step up every +1.0x TP1 beyond Stage 2 trigger
               double lk2_t = MathMax(0.1, (g_be_list[i].runner_lock2_trig > 0.0) ? g_be_list[i].runner_lock2_trig : InpRunnerLock2Trig);
               double lk2_s = MathMax(0.1, (g_be_list[i].runner_lock2_sl > 0.0) ? g_be_list[i].runner_lock2_sl : InpRunnerLock2SL);
               double gain = (ptype == POSITION_TYPE_BUY) ? (bid - open_p) : (open_p - ask);
               int extra_steps = (int)MathFloor((gain - (g_be_list[i].tp1_dist * lk2_t)) / g_be_list[i].tp1_dist);
               if(extra_steps < 0) extra_steps = 0;
               double desired_mult = lk2_s + (double)extra_steps;
               double milestone_p = (ptype == POSITION_TYPE_BUY)
                                    ? (open_p + g_be_list[i].tp1_dist * desired_mult)
                                    : (open_p - g_be_list[i].tp1_dist * desired_mult);
               bool clean_pen = (ptype == POSITION_TYPE_BUY) ? (bid >= milestone_p + pen_buf) : (ask <= milestone_p - pen_buf);
               if(clean_pen) target_floor = NormalizeDouble(milestone_p, digits);
            }
         }
         else if(cur_tp > 0.0 && (g_be_list[i].prev_tp_level > 0.0 || g_be_list[i].tp1_ref_price > 0.0))
         {
            // Runner with 2x RR TP or Trail-TP-extended position (already at BE): lock SL to prev_tp / TP1 once cleanly penetrated
            double ref_p = (g_be_list[i].trail_cycle >= 1 && g_be_list[i].prev_tp_level > 0.0)
                           ? g_be_list[i].prev_tp_level : g_be_list[i].tp1_ref_price;
            bool tp_above_ref = (ptype == POSITION_TYPE_BUY) ? (cur_tp > ref_p + eps) : (cur_tp < ref_p - eps);
            if(tp_above_ref)
            {
               if(ptype == POSITION_TYPE_BUY)
               {
                  if(bid >= ref_p + pen_buf)      target_floor = NormalizeDouble(ref_p, digits);
                  else if(bid >= ref_p)           target_floor = NormalizeDouble(MathMax(open_p + be_offset, ref_p - pen_buf), digits);
               }
               else
               {
                  if(ask <= ref_p - pen_buf)      target_floor = NormalizeDouble(ref_p, digits);
                  else if(ask <= ref_p)           target_floor = NormalizeDouble(MathMin(open_p - be_offset, ref_p + pen_buf), digits);
               }
            }
         }

         if(InpExpPeakFloor && g_be_list[i].tp1_dist > 0.0)
         {
            double pk_gain = (ptype == POSITION_TYPE_BUY) ? (g_be_list[i].peak_price - open_p) : (open_p - g_be_list[i].peak_price);
            if(pk_gain >= g_be_list[i].tp1_dist || g_be_list[i].trail_cycle >= 1)
            {
               double pk_floor = (ptype == POSITION_TYPE_BUY)
                                 ? NormalizeDouble(open_p + pk_gain * 0.60, digits)
                                 : NormalizeDouble(open_p - pk_gain * 0.60, digits);
               if(target_floor <= 0.0 ||
                  (ptype == POSITION_TYPE_BUY  && pk_floor > target_floor + eps) ||
                  (ptype == POSITION_TYPE_SELL && pk_floor < target_floor - eps))
                  target_floor = pk_floor;
            }
         }

         if(target_floor > 0.0)
         {
            if(ptype == POSITION_TYPE_BUY)
            {
               if(bid - target_floor < min_safe_dist) target_floor = NormalizeDouble(bid - min_safe_dist, digits);
               if(target_floor > cur_sl + eps && m_trade.PositionModify(tkt, target_floor, cur_tp))
               {
                  cur_sl = target_floor;
                  g_be_list[i].locked_profit_floor = true;
                  PrintFormat("[BE GUARD FLOOR] %s #%I64u BUY SL locked to %.5f", sym, tkt, cur_sl);
               }
            }
            else
            {
               if(target_floor - ask < min_safe_dist) target_floor = NormalizeDouble(ask + min_safe_dist, digits);
               if((cur_sl == 0.0 || target_floor < cur_sl - eps) && m_trade.PositionModify(tkt, target_floor, cur_tp))
               {
                  cur_sl = target_floor;
                  g_be_list[i].locked_profit_floor = true;
                  PrintFormat("[BE GUARD FLOOR] %s #%I64u SELL SL locked to %.5f", sym, tkt, cur_sl);
               }
            }
         }
      }

      datetime cur_bar_0 = iTime(sym, tf, 0);

      // --- PILLAR 2: DECAYING TARGET (Applies only when TP > 0; skipped gracefully on No TP) ---
      int decay_bars = g_be_list[i].be_decay_bars;
      if(cur_tp > 0.0 && decay_bars > 0)
      {
         if(g_be_list[i].be_bar_time == 0) g_be_list[i].be_bar_time = cur_bar_0;
         int bars_elapsed = iBarShift(sym, tf, g_be_list[i].be_bar_time, false);
         if(bars_elapsed >= decay_bars && g_be_list[i].last_decay_bar_time != cur_bar_0)
         {
            if(ptype == POSITION_TYPE_BUY)
            {
               double decay_floor = NormalizeDouble(MathMax(open_p + be_offset, cur_sl) + spread, digits);
               double rem_dist = cur_tp - bid;
               if(cur_tp > decay_floor && rem_dist > min_safe_dist * 2.0)
               {
                  double target_tp = NormalizeDouble(cur_tp - (rem_dist * 0.33), digits);
                  if(target_tp < decay_floor) target_tp = decay_floor;
                  if(target_tp < bid + min_safe_dist) target_tp = NormalizeDouble(bid + min_safe_dist, digits);
                  if(target_tp < cur_tp - pt && m_trade.PositionModify(tkt, cur_sl, target_tp))
                  {
                     cur_tp = target_tp;
                     g_be_list[i].last_decay_bar_time = cur_bar_0;
                     PrintFormat("[BE GUARD DECAY] %s #%I64u BUY TP decayed to %.5f after %d bars", sym, tkt, cur_tp, bars_elapsed);
                  }
               }
            }
            else
            {
               double decay_floor = NormalizeDouble(MathMin(open_p - be_offset, (cur_sl > 0.0 ? cur_sl : open_p - be_offset)) - spread, digits);
               double rem_dist = ask - cur_tp;
               if(cur_tp < decay_floor && rem_dist > min_safe_dist * 2.0)
               {
                  double target_tp = NormalizeDouble(cur_tp + (rem_dist * 0.33), digits);
                  if(target_tp > decay_floor) target_tp = decay_floor;
                  if(target_tp > ask - min_safe_dist) target_tp = NormalizeDouble(ask - min_safe_dist, digits);
                  if(target_tp > cur_tp + pt && m_trade.PositionModify(tkt, cur_sl, target_tp))
                  {
                     cur_tp = target_tp;
                     g_be_list[i].last_decay_bar_time = cur_bar_0;
                     PrintFormat("[BE GUARD DECAY] %s #%I64u SELL TP decayed to %.5f after %d bars", sym, tkt, cur_tp, bars_elapsed);
                  }
               }
            }
         }
      }

      // --- PILLAR 3: REJECTION KILL-SWITCH (Bar 1 Close Reversal Exit — WORKS 100% WITH NO TP!) ---
      if(InpExpIntrabarKill && g_be_list[i].be_kill_switch && g_be_list[i].tp1_dist > 0.0)
      {
         double pk_gain_k = (ptype == POSITION_TYPE_BUY) ? (g_be_list[i].peak_price - open_p) : (open_p - g_be_list[i].peak_price);
         double cur_gain_k = (ptype == POSITION_TYPE_BUY) ? (bid - open_p) : (open_p - ask);
         if(pk_gain_k >= g_be_list[i].tp1_dist * 0.80 && cur_gain_k > be_offset && cur_gain_k <= pk_gain_k * 0.55)
         {
            if(m_trade.PositionClose(tkt))
            {
               PrintFormat("[EXP INTRABAR KILL] %s #%I64u (%s) closed on 45%% peak drawback at %.5f (PeakGain=%.5f)",
                           sym, tkt, (ptype == POSITION_TYPE_BUY ? "BUY" : "SELL"), (ptype == POSITION_TYPE_BUY ? bid : ask), pk_gain_k);
               g_be_list[i].active = false;
               continue;
            }
         }
      }
      if(g_be_list[i].be_kill_switch && g_be_list[i].last_killswitch_bar_time != cur_bar_0)
      {
         double b1_open  = iOpen(sym, tf, 1);
         double b1_close = iClose(sym, tf, 1);
         double b1_high  = iHigh(sym, tf, 1);
         double b1_low   = iLow(sym, tf, 1);
         double b1_body  = MathAbs(b1_close - b1_open);
         double b1_tr    = MathMax(curr_tr, GetTrueRange(sym, tf, 1));

         bool kill_fired = false;
         if(ptype == POSITION_TYPE_BUY)
         {
            double upper_shadow = b1_high - MathMax(b1_open, b1_close);
            if(b1_tr > 0.0 && upper_shadow >= (b1_tr * 0.5) && (upper_shadow >= (b1_body * 2.0) || b1_close < b1_open))
               if(bid > (open_p + be_offset)) kill_fired = true;
         }
         else
         {
            double lower_shadow = MathMin(b1_open, b1_close) - b1_low;
            if(b1_tr > 0.0 && lower_shadow >= (b1_tr * 0.5) && (lower_shadow >= (b1_body * 2.0) || b1_close > b1_open))
               if(ask < (open_p - be_offset)) kill_fired = true;
         }

         g_be_list[i].last_killswitch_bar_time = cur_bar_0;
         if(kill_fired && m_trade.PositionClose(tkt))
         {
            PrintFormat("[BE GUARD KILL-SWITCH] %s #%I64u (%s) closed on Bar-1 rejection wick at %.5f",
                        sym, tkt, (ptype == POSITION_TYPE_BUY ? "BUY" : "SELL"), (ptype == POSITION_TYPE_BUY ? bid : ask));
            g_be_list[i].active = false;
         }
      }
   }
}

//+------------------------------------------------------------------+
//| STOP-REVERSE MARTINGALE ENGINE (POINTS 2, 3, 4 & 5)              |
//+------------------------------------------------------------------+
void CancelCyclePendingOrders(const int r)
{
   string sym = g_rules[r].symbol;
   m_trade.SetExpertMagicNumber(InpMagicNumber);

   // Cancel explicitly tracked pending tickets first
   for(int k = 0; k < g_rules[r].pending_stop_cnt; k++)
   {
      ulong ot = g_rules[r].pending_stop_tickets[k];
      if(ot > 0 && m_order.Select(ot))
      {
         if(m_trade.OrderDelete(ot))
            PrintFormat("[CLEAN STOP] Rule #%d %s deleted pending stop #%I64u", r + 1, sym, ot);
      }
   }

   // Safety sweep: remove any remaining EA pending stop orders strictly tagged for THIS rule_id on sym
   string rule_tag = StringFormat("SV2|R%d|", g_rules[r].rule_id);
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      if(!m_order.SelectByIndex(i)) continue;
      if(m_order.Symbol() != sym || m_order.Magic() != InpMagicNumber) continue;
      ENUM_ORDER_TYPE ot = m_order.OrderType();
      if(ot != ORDER_TYPE_BUY_STOP && ot != ORDER_TYPE_SELL_STOP) continue;
      if(StringFind(m_order.Comment(), rule_tag) == 0)
         m_trade.OrderDelete(m_order.Ticket());
   }
   g_rules[r].pending_stop_cnt = 0;
   g_rules[r].wave_stop_placed = false;
}

// Per-Signal Group Mapping (0=SMC+POI, 1=NEWS, -1=RE-ENTRY)
int ResolveSignalGroupIndex(const string sig_name)
{
   if(sig_name == "" || StringFind(sig_name, "RE-ENTRY") == 0 || sig_name == "RE" || sig_name == "STOP-REV")
      return -1;
   if(StringFind(sig_name, "SMC") >= 0)
      return 0;
   if(StringFind(sig_name, "NEWS") >= 0)
      return 1;
   return -1;
}

string SignalGroupIndexToLabel(const int sgrp)
{
   if(sgrp == 0) return "SMC+POI";
   if(sgrp == 1) return "NEWS";
   return "SIGNAL";
}

bool IsSignalGroupSessionPaused(const int r, const int sgrp, const datetime now_gmt)
{
   if(r < 0 || r >= ArraySize(g_rules) || sgrp < 0 || sgrp >= 2) return false;
   if(g_rules[r].sig_pause_until[sgrp] > 0)
   {
      if(now_gmt < g_rules[r].sig_pause_until[sgrp])
         return true;
      g_rules[r].sig_pause_until[sgrp]   = 0;
      g_rules[r].sig_pause_label[sgrp]   = "";
      g_rules[r].sig_consec_losses[sgrp] = 0;
      SaveStateToFile();
   }
   return false;
}

void RecordSignalCycleOutcome(const int r, const string sig_name, const bool won)
{
   if(r < 0 || r >= ArraySize(g_rules)) return;
   int sgrp = ResolveSignalGroupIndex(sig_name);
   if(sgrp < 0 || sgrp >= 2) return;

   if(won)
   {
      g_rules[r].sig_consec_losses[sgrp] = 0;
      return;
   }

   g_rules[r].sig_consec_losses[sgrp]++;
   int lim = MathMax(1, g_rules[r].max_loss);
   if(g_rules[r].sig_consec_losses[sgrp] >= lim)
   {
      datetime resume_gmt = 0;
      string sess_lbl = "";
      ComputeNextSessionResumeGMT(g_rules[r].timeframe, resume_gmt, sess_lbl);
      g_rules[r].sig_pause_until[sgrp]   = resume_gmt;
      g_rules[r].sig_pause_label[sgrp]   = sess_lbl;
      g_rules[r].sig_consec_losses[sgrp] = 0;
      PrintFormat("[SIGNAL SESSION PAUSE] Rule #%d (ID=%d) %s (%s) | Signal [%s] reached %d/%d consecutive losses -> [%s] paused until %s",
                  r + 1, g_rules[r].rule_id, g_rules[r].symbol, TimeframeToShortStr(g_rules[r].timeframe),
                  SignalGroupIndexToLabel(sgrp), lim, lim, SignalGroupIndexToLabel(sgrp), sess_lbl);
   }
}

void ResetRuleCycle(const int r)
{
   g_rules[r].cycle_active         = false;
   g_rules[r].cycle_step           = 0;
   g_rules[r].consecutive_losses   = 0;
   g_rules[r].cycle_loss_money     = 0.0;
   g_rules[r].wave_pos_cnt         = 0;
   g_rules[r].pending_stop_cnt     = 0;
   g_rules[r].wave_stop_placed     = false;
   g_rules[r].wave_loss_counted    = false;
   g_rules[r].wave_sl_closed_time  = 0;
   g_rules[r].wave_open_price      = 0.0;
   g_rules[r].wave_sl_price        = 0.0;
   g_rules[r].wave_tp1_price       = 0.0;
   g_rules[r].wave_tp1_dist        = 0.0;
}

bool SendOrderWithNoMoneyRetry(const string sym, const ENUM_ORDER_TYPE order_type, const bool is_pending,
                               const double req_lot, const double price, const double sl, const double tp,
                               const string comment, double &out_exec_lot, ulong &out_order_tkt, ulong &out_deal_tkt)
{
   m_trade.SetExpertMagicNumber(InpMagicNumber);
   m_trade.SetDeviationInPoints(InpSlippage);
   m_trade.SetTypeFilling(ResolveSymbolFillingMode(sym));

   double cur_lot = GetMaxAffordableLot(sym, order_type, price, req_lot, is_pending);
   bool ok = false;
   if(!is_pending)
   {
      ok = (order_type == ORDER_TYPE_BUY) ? m_trade.Buy(cur_lot, sym, price, sl, tp, comment)
                                          : m_trade.Sell(cur_lot, sym, price, sl, tp, comment);
   }
   else
   {
      ok = (order_type == ORDER_TYPE_BUY_STOP) ? m_trade.BuyStop(cur_lot, price, sym, sl, tp, ORDER_TIME_GTC, 0, comment)
                                               : m_trade.SellStop(cur_lot, price, sym, sl, tp, ORDER_TIME_GTC, 0, comment);
   }

   if(!ok && (m_trade.ResultRetcode() == TRADE_RETCODE_NO_MONEY || m_trade.ResultRetcode() == TRADE_RETCODE_LIMIT_VOLUME))
   {
      double min_l  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
      double step_l = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
      if(min_l  <= 0.0) min_l  = 0.01;
      if(step_l <= 0.0) step_l = 0.01;
      double hi_lot = cur_lot;

      for(int attempt = 0; attempt < 12; attempt++)
      {
         double retry_lot = GetMaxAffordableLot(sym, order_type, price, NormalizeLotSize(sym, hi_lot - step_l), is_pending);
         if(retry_lot >= hi_lot)
         {
            double half_step = MathMax(step_l, (hi_lot - min_l) * 0.5);
            retry_lot = NormalizeLotSize(sym, hi_lot - half_step);
         }
         if(retry_lot < min_l || retry_lot >= hi_lot) break;

         cur_lot = retry_lot;
         hi_lot  = retry_lot;
         if(!is_pending)
            ok = (order_type == ORDER_TYPE_BUY) ? m_trade.Buy(cur_lot, sym, price, sl, tp, comment)
                                                : m_trade.Sell(cur_lot, sym, price, sl, tp, comment);
         else
            ok = (order_type == ORDER_TYPE_BUY_STOP) ? m_trade.BuyStop(cur_lot, price, sym, sl, tp, ORDER_TIME_GTC, 0, comment)
                                                     : m_trade.SellStop(cur_lot, price, sym, sl, tp, ORDER_TIME_GTC, 0, comment);
         if(ok) break;
         if(m_trade.ResultRetcode() != TRADE_RETCODE_NO_MONEY && m_trade.ResultRetcode() != TRADE_RETCODE_LIMIT_VOLUME) break;
      }
   }

   out_exec_lot  = cur_lot;
   out_order_tkt = ok ? m_trade.ResultOrder() : 0;
   out_deal_tkt  = ok ? m_trade.ResultDeal()  : 0;
   return ok;
}

// ExpV2 Stop-Reverse Martingale Placement:
// - Martingale ONLY on opposite Stop Order(s)
// - Exact SL Trigger (0 buffer): SELL_STOP @ SL_BUY (both Bid), BUY_STOP @ SL_SELL (both Ask)
// - Pending Stop Order sent with SL = 0 & TP = 0; dynamic SL & TP are set immediately AFTER fill using latest ATR/TR!
void PlaceReverseStopOrders(const int r)
{
   int next_step = g_rules[r].cycle_step + 1;
   int max_loss  = MathMax(1, g_rules[r].max_loss);
   if(next_step >= max_loss)
   {
      g_rules[r].wave_stop_placed = true;
      return;
   }

   string sym = g_rules[r].symbol;
   if(!m_symbol_info.Name(sym)) return;
   m_symbol_info.RefreshRates();

   double ask    = m_symbol_info.Ask();
   double bid    = m_symbol_info.Bid();
   double spread = MathMax(0.0, ask - bid);
   int    digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double pt     = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(pt <= 0.0) pt = 0.00001;
   long stops_lvl = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
   double min_stop = (stops_lvl * pt) + (2.0 * pt);

   bool next_is_buy = (g_rules[r].wave_dir == POSITION_TYPE_SELL);
   ENUM_ORDER_TYPE stop_type     = next_is_buy ? ORDER_TYPE_BUY_STOP : ORDER_TYPE_SELL_STOP;
   ENUM_POSITION_TYPE next_ptype = next_is_buy ? POSITION_TYPE_BUY   : POSITION_TYPE_SELL;

   // Exact SL Trigger (Bid-to-Bid for BUY->SELL_STOP, Ask-to-Ask for SELL->BUY_STOP) so SL & Stop Order trigger simultaneously!
   double trigger_p = NormalizeDouble(g_rules[r].wave_sl_price, digits);
   if(trigger_p <= 0.0) return;

   if(next_is_buy)
   {
      if(trigger_p < ask + min_stop) trigger_p = NormalizeDouble(ask + min_stop, digits);
   }
   else
   {
      if(trigger_p > bid - min_stop) trigger_p = NormalizeDouble(bid - min_stop, digits);
   }

   // Estimate SL distance using latest rule SL mode + min_sl_spread_mult floor so Martingale lot never explodes on low-ATR M1 bars
   double est_sl = ComputeStopLossPrice(sym, g_rules[r].timeframe, next_ptype, trigger_p, trigger_p, spread, digits,
                                        g_rules[r].sl_mode, g_rules[r].sl_value, g_rules[r].sl_target_buy, g_rules[r].sl_target_sell);
   if(MathAbs(trigger_p - est_sl) <= 0.0) est_sl = NormalizeDouble(g_rules[r].wave_open_price, digits);
   double min_sl_floor = (g_rules[r].min_sl_spread_mult > 0.0 && spread > 0.0) ? (spread * g_rules[r].min_sl_spread_mult) : 0.0;
   if(min_sl_floor > 0.0 && MathAbs(trigger_p - est_sl) < min_sl_floor)
      est_sl = NormalizeDouble(next_is_buy ? (trigger_p - min_sl_floor) : (trigger_p + min_sl_floor), digits);

   double mult_pow = MathPow(MathMax(1.0, g_rules[r].martingale_mult), (double)next_step);
   double target_risk_m = g_rules[r].wave_base_risk_money * mult_pow;
   double total_lot = 0.0;
   if(g_rules[r].lot_mode == LOT_FIXED)
      total_lot = NormalizeLotSize(sym, g_rules[r].wave_base_lot * mult_pow);
   else
      total_lot = RiskMoneyToLot(sym, target_risk_m, trigger_p, est_sl);

   int split_n = MathMax(1, MathMin(16, g_rules[r].entry_split));
   double min_lot = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   if(min_lot <= 0.0) min_lot = 0.01;

   int eff_split = split_n;
   if(eff_split > 1 && total_lot < (min_lot * (double)eff_split) - 1e-9)
   {
      eff_split = MathMax(1, (int)MathFloor((total_lot + 1e-9) / min_lot));
      PrintFormat("[SPLIT AUTO-MERGE] Rule #%d (ID=%d) %s W%d total_lot=%.2f < %dx min_lot(%.2f) -> merged to %d order(s)",
                  r + 1, g_rules[r].rule_id, sym, next_step, total_lot, split_n, min_lot, eff_split);
   }

   double plan_lot[16];
   bool   plan_runner[16];

   if(eff_split == 1)
   {
      plan_lot[0]    = total_lot;
      plan_runner[0] = false;
   }
   else
   {
      double primary_pool = total_lot * (2.0 / 3.0);
      double each_primary = NormalizeLotSize(sym, primary_pool / (double)(eff_split - 1));
      double used_primary = 0.0;
      for(int k = 0; k < eff_split - 1; k++)
      {
         plan_lot[k]    = each_primary;
         plan_runner[k] = false;
         used_primary  += each_primary;
      }
      double runner_raw = total_lot - used_primary;
      plan_lot[eff_split - 1]    = NormalizeLotSize(sym, (runner_raw > 0.0 ? runner_raw : total_lot / 3.0));
      plan_runner[eff_split - 1] = true;
   }

   ScaleMultiOrderLotsForMargin(sym, stop_type, trigger_p, plan_lot, eff_split);

   if(eff_split > 1)
   {
      double sum_plan = 0.0;
      for(int k = 0; k < eff_split; k++) sum_plan += plan_lot[k];
      double max_single = GetMaxAffordableLot(sym, stop_type, trigger_p, sum_plan, true);
      if(max_single < (min_lot * (double)eff_split) - 1e-9)
      {
         eff_split      = 1;
         plan_lot[0]    = max_single;
         plan_runner[0] = false;
      }
   }

   CancelCyclePendingOrders(r);
   int placed = 0;
   for(int k = 0; k < eff_split; k++)
   {
      string role_tag = plan_runner[k] ? "RN" : StringFormat("P%d", k + 1);
      string sig_tag  = SignalNameToCommentTag(g_rules[r].wave_signal_name);
      string cmt      = StringFormat("SV2|R%d|W%d|%s|%s", g_rules[r].rule_id, next_step, role_tag, sig_tag);
      double exec_lot = 0.0;
      ulong ord_tkt = 0, deal_tkt = 0;
      // Pending Stop Order placed with SL = 0.0 & TP = 0.0 (dynamic SL/TP applied immediately on fill!)
      if(SendOrderWithNoMoneyRetry(sym, stop_type, true, plan_lot[k], trigger_p, 0.0, 0.0, cmt, exec_lot, ord_tkt, deal_tkt))
      {
         g_rules[r].pending_stop_tickets[placed]   = ord_tkt;
         g_rules[r].pending_stop_is_runner[placed] = plan_runner[k];
         placed++;
         string rsum = FormatRiskSummary(g_rules[r].lot_mode, g_rules[r].lot_value, target_risk_m, exec_lot, mult_pow);
         PrintFormat("[STOP REVERSE] Rule #%d (ID=%d) %s W%d %s #%I64u | %s | %s | Trigger @ Exact SL=%.5f (Dynamic SL/TP set on fill)",
                     r + 1, g_rules[r].rule_id, sym, next_step, role_tag, ord_tkt,
                     (next_is_buy ? "BUY_STOP" : "SELL_STOP"), rsum, trigger_p);
      }
      else
      {
         PrintFormat("[STOP REVERSE FAILED] Rule #%d (ID=%d) %s W%d %s Err=%d (%s) Lot=%.2f @ %.5f",
                     r + 1, g_rules[r].rule_id, sym, next_step, role_tag, m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription(),
                     plan_lot[k], trigger_p);
      }
   }
   g_rules[r].pending_stop_cnt = placed;
   g_rules[r].wave_stop_placed = (placed > 0);
   SyncRuleIdsAndSave();
}

// ExpV2 Unconditional Failsafe Reverse Market Order:
// Fires if wave hits SL and opposite Pending Stop Order failed/was skipped (slippage/gap/reject) while losses < max_loss!
bool ExecuteFailsafeReverseMarket(const int r)
{
   int next_step = g_rules[r].cycle_step + 1;
   int max_loss  = MathMax(1, g_rules[r].max_loss);
   if(next_step >= max_loss) return false;

   string sym = g_rules[r].symbol;
   if(!m_symbol_info.Name(sym)) return false;
   m_symbol_info.RefreshRates();

   double ask    = m_symbol_info.Ask();
   double bid    = m_symbol_info.Bid();
   double spread = MathMax(0.0, ask - bid);
   int    digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);

   bool next_is_buy = (g_rules[r].wave_dir == POSITION_TYPE_SELL);
   ENUM_ORDER_TYPE mkt_type      = next_is_buy ? ORDER_TYPE_BUY    : ORDER_TYPE_SELL;
   ENUM_POSITION_TYPE next_ptype = next_is_buy ? POSITION_TYPE_BUY : POSITION_TYPE_SELL;
   double entry_p = next_is_buy ? ask : bid;

   double dyn_sl = ComputeStopLossPrice(sym, g_rules[r].timeframe, next_ptype, entry_p, entry_p, spread, digits,
                                        g_rules[r].sl_mode, g_rules[r].sl_value, g_rules[r].sl_target_buy, g_rules[r].sl_target_sell);
   double prim_rr_m = (g_rules[r].mart_primary_rr > 0.0) ? g_rules[r].mart_primary_rr : 1.0;
   double tp1_p = ComputeTakeProfitPrice(sym, next_ptype, entry_p, dyn_sl, spread, digits,
                                         g_rules[r].tp_mode, g_rules[r].risk_reward_ratio,
                                         g_rules[r].tp_target_buy, g_rules[r].tp_target_sell, prim_rr_m);
   if(tp1_p <= 0.0)
      tp1_p = ComputeTakeProfitPrice(sym, next_ptype, entry_p, dyn_sl, spread, digits, TP_MODE_RR, g_rules[r].risk_reward_ratio, "", "", prim_rr_m);

   double rn_rr_m = (g_rules[r].runner_rr_mult > 0.0) ? g_rules[r].runner_rr_mult : InpRunnerRRMult;
   double tp2_p = g_rules[r].runner_no_tp ? 0.0
                  : ComputeTakeProfitPrice(sym, next_ptype, entry_p, dyn_sl, spread, digits,
                                           g_rules[r].tp_mode, g_rules[r].risk_reward_ratio,
                                           g_rules[r].tp_target_buy, g_rules[r].tp_target_sell, rn_rr_m);
   if(!g_rules[r].runner_no_tp && tp2_p <= 0.0)
      tp2_p = ComputeTakeProfitPrice(sym, next_ptype, entry_p, dyn_sl, spread, digits, TP_MODE_RR, g_rules[r].risk_reward_ratio, "", "", rn_rr_m);

   double mult_pow = MathPow(MathMax(1.0, g_rules[r].martingale_mult), (double)next_step);
   double target_risk_m = g_rules[r].wave_base_risk_money * mult_pow;
   double total_lot = (g_rules[r].lot_mode == LOT_FIXED)
                      ? NormalizeLotSize(sym, g_rules[r].wave_base_lot * mult_pow)
                      : RiskMoneyToLot(sym, target_risk_m, entry_p, dyn_sl);

   int split_n = MathMax(1, MathMin(16, g_rules[r].entry_split));
   double min_lot = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   if(min_lot <= 0.0) min_lot = 0.01;
   int eff_split = split_n;
   if(eff_split > 1 && total_lot < (min_lot * (double)eff_split) - 1e-9)
      eff_split = MathMax(1, (int)MathFloor((total_lot + 1e-9) / min_lot));

   double plan_lot[16], plan_tp[16];
   bool   plan_runner[16];
   if(eff_split == 1)
   {
      plan_lot[0] = total_lot; plan_tp[0] = tp1_p; plan_runner[0] = false;
   }
   else
   {
      double each_p = NormalizeLotSize(sym, (total_lot * (2.0 / 3.0)) / (double)(eff_split - 1));
      double used_p = 0.0;
      for(int k = 0; k < eff_split - 1; k++) { plan_lot[k] = each_p; plan_tp[k] = tp1_p; plan_runner[k] = false; used_p += each_p; }
      plan_lot[eff_split - 1] = NormalizeLotSize(sym, MathMax(min_lot, total_lot - used_p));
      plan_tp[eff_split - 1]  = tp2_p;
      plan_runner[eff_split - 1] = true;
   }
   ScaleMultiOrderLotsForMargin(sym, mkt_type, entry_p, plan_lot, eff_split);

   CancelCyclePendingOrders(r);
   int opened = 0;
   double actual_open_ref = entry_p;
   ulong  new_tkts[16];
   bool   new_rn[16];

   for(int k = 0; k < eff_split; k++)
   {
      string role_tag = plan_runner[k] ? "RN" : StringFormat("P%d", k + 1);
      string sig_tag  = SignalNameToCommentTag(g_rules[r].wave_signal_name);
      string cmt      = StringFormat("SV2|R%d|W%d|%s|%s", g_rules[r].rule_id, next_step, role_tag, sig_tag);
      double exec_lot = 0.0; ulong ord_tkt = 0, deal_tkt = 0;
      if(SendOrderWithNoMoneyRetry(sym, mkt_type, false, plan_lot[k], entry_p, dyn_sl, plan_tp[k], cmt, exec_lot, ord_tkt, deal_tkt))
      {
         if(deal_tkt > 0) MarkDealProcessed(deal_tkt);
         ulong ptkt = ResolvePositionTicket(ord_tkt, deal_tkt, sym);
         if(ptkt == 0) ptkt = ord_tkt;
         MarkTicketInRing(g_notified_open_pos, g_notified_open_head, ptkt);
         if(m_position.SelectByTicket(ptkt)) actual_open_ref = m_position.PriceOpen();
         new_tkts[opened] = ptkt;
         new_rn[opened]   = plan_runner[k];
         opened++;
         double tp1_d = (tp1_p > 0.0) ? MathAbs(tp1_p - actual_open_ref) : MathAbs(actual_open_ref - dyn_sl);
         RegisterBETracking(ptkt, r, sym, g_rules[r].timeframe, g_rules[r].enable_be_guard,
                            plan_runner[k], (plan_tp[k] <= 0.0), actual_open_ref, tp1_p, tp1_d, g_rules[r].wave_signal_name);
         string rsum = FormatRiskSummary(g_rules[r].lot_mode, g_rules[r].lot_value, target_risk_m, exec_lot, mult_pow);
         string msg  = StringFormat("[FAILSAFE REVERSE W%d %s] %s (%s) #%I64u %s | Sig: %s | %s | Open: %.5f | SL: %.5f | TP: %s",
                                    next_step, (plan_runner[k] ? "RUNNER" : "PRIMARY"), sym, TimeframeToShortStr(g_rules[r].timeframe),
                                    ptkt, (next_is_buy ? "BUY" : "SELL"), g_rules[r].wave_signal_name, rsum,
                                    actual_open_ref, dyn_sl, (plan_tp[k] > 0.0 ? DoubleToString(plan_tp[k], digits) : "NO TP"));
         DispatchPushAndAlert(msg, g_notif_open);
      }
   }

   if(opened <= 0) return false;
   if(g_is_tester) g_tdiag.failsafe_reverses++;

   double tp1_d_ref = (tp1_p > 0.0) ? MathAbs(tp1_p - actual_open_ref) : MathAbs(actual_open_ref - dyn_sl);
   g_rules[r].cycle_active        = true;
   g_rules[r].cycle_step          = next_step;
   g_rules[r].consecutive_losses  = MathMax(g_rules[r].consecutive_losses, next_step);
   g_rules[r].wave_dir            = next_ptype;
   g_rules[r].wave_open_price     = actual_open_ref;
   g_rules[r].wave_sl_price       = dyn_sl;
   g_rules[r].wave_tp1_price      = tp1_p;
   g_rules[r].wave_tp1_dist       = tp1_d_ref;
   g_rules[r].wave_pos_cnt        = opened;
   for(int k = 0; k < opened; k++) { g_rules[r].wave_pos_tickets[k] = new_tkts[k]; g_rules[r].wave_pos_is_runner[k] = new_rn[k]; }
   g_rules[r].wave_stop_placed    = false;
   g_rules[r].wave_loss_counted   = false;
   g_rules[r].wave_sl_closed_time = 0;
   PlaceReverseStopOrders(r);
   return true;
}

// Parse immutable rule_id & wave from deterministic comment format "SV2|R<rule_id>|W<wave>|<role>|<SIG>"
bool ParseSRComment(const string cmt, int &out_rule_idx, int &out_wave, bool &out_is_runner)
{
   if(StringFind(cmt, "SV2|R") != 0) return false;
   string parts[];
   int n = StringSplit(cmt, '|', parts);
   if(n < 4) return false;
   int rid       = (int)StringToInteger(StringSubstr(parts[1], 1));
   out_rule_idx  = FindRuleIndexById(rid);
   out_wave      = (int)StringToInteger(StringSubstr(parts[2], 1));
   out_is_runner = (StringFind(parts[3], "RN") == 0);
   return (out_rule_idx >= 0 && out_rule_idx < ArraySize(g_rules));
}

double GetPositionRealizedNetMoney(const ulong pos_id)
{
   if(pos_id == 0 || !HistorySelectByPosition(pos_id)) return 0.0;
   double net = 0.0;
   int total = HistoryDealsTotal();
   for(int d = 0; d < total; d++)
   {
      ulong dt = HistoryDealGetTicket(d);
      if(dt == 0) continue;
      net += HistoryDealGetDouble(dt, DEAL_PROFIT)
           + HistoryDealGetDouble(dt, DEAL_SWAP)
           + HistoryDealGetDouble(dt, DEAL_COMMISSION)
           + HistoryDealGetDouble(dt, DEAL_FEE);
   }
   return net;
}

long GetPositionCloseReason(const ulong pos_id)
{
   if(pos_id == 0 || !HistorySelectByPosition(pos_id)) return -1;
   for(int d = HistoryDealsTotal() - 1; d >= 0; d--)
   {
      ulong dt = HistoryDealGetTicket(d);
      if(dt == 0) continue;
      long et = HistoryDealGetInteger(dt, DEAL_ENTRY);
      if(et == DEAL_ENTRY_OUT || et == DEAL_ENTRY_OUT_BY)
         return HistoryDealGetInteger(dt, DEAL_REASON);
   }
   return -1;
}

void AccumulateWaveLossesOnce(const int r)
{
   for(int k = 0; k < g_rules[r].wave_pos_cnt; k++)
   {
      ulong wt = g_rules[r].wave_pos_tickets[k];
      if(wt == 0 || WasTicketInRing(g_loss_counted_pos, wt)) continue;
      double pnet = GetPositionRealizedNetMoney(wt);
      if(pnet < 0.0)
      {
         MarkTicketInRing(g_loss_counted_pos, g_loss_counted_head, wt);
         g_rules[r].cycle_loss_money += pnet;
      }
   }
}

bool IsTicketInCurrentWave(const int r, const ulong pos_id)
{
   for(int k = 0; k < g_rules[r].wave_pos_cnt; k++)
      if(g_rules[r].wave_pos_tickets[k] == pos_id) return true;
   return false;
}

// Best-practice post-fill dynamic SL/TP applier for W1+ reverse stop positions:
// 1. Caps dynamic SL distance so ATR expansion cannot exceed the wave's pre-sized lot risk budget.
// 2. Clamps SL/TP strictly against live Bid/Ask +/- Max(STOPS_LEVEL, FREEZE_LEVEL) to prevent Error 10016.
// 3. Falls back to SL-only modify if combined SL+TP fails so no live wave is ever left unprotected.
bool ApplyDynamicPostFillSLTP(const int r, const ulong pos_id, const int deal_wave, const bool is_runner,
                              double &out_sl, double &out_tp)
{
   out_sl = 0.0;
   out_tp = 0.0;
   if(!m_position.SelectByTicket(pos_id)) return false;

   string             sym      = m_position.Symbol();
   ENUM_POSITION_TYPE ptype    = m_position.PositionType();
   double             pos_open = m_position.PriceOpen();
   double             pos_vol  = m_position.Volume();
   out_sl                      = m_position.StopLoss();
   out_tp                      = m_position.TakeProfit();

   bool need_tp = !(is_runner && g_rules[r].runner_no_tp);
   // Guard: if SyncActiveCycles or OnTradeTransaction ALREADY applied valid SL & TP, NEVER re-modify or wipe TP!
   if(out_sl > 0.0 && (!need_tp || out_tp > 0.0))
      return true;

   double ask_now = SymbolInfoDouble(sym, SYMBOL_ASK);
   double bid_now = SymbolInfoDouble(sym, SYMBOL_BID);
   double spread  = MathMax(0.0, ask_now - bid_now);
   int    digits  = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double pt      = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(pt <= 0.0) pt = 0.00001;
   long   stops_l  = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
   long   freeze_l = SymbolInfoInteger(sym, SYMBOL_TRADE_FREEZE_LEVEL);
   double min_stop = (MathMax((double)stops_l, (double)freeze_l) * pt) + (2.0 * pt);

   double dyn_sl = out_sl;
   if(dyn_sl <= 0.0)
   {
      dyn_sl = ComputeStopLossPrice(sym, g_rules[r].timeframe, ptype, pos_open, pos_open, spread, digits,
                                    g_rules[r].sl_mode, g_rules[r].sl_value,
                                    g_rules[r].sl_target_buy, g_rules[r].sl_target_sell);
      double min_sl_floor = (g_rules[r].min_sl_spread_mult > 0.0 && spread > 0.0) ? (spread * g_rules[r].min_sl_spread_mult) : 0.0;
      if(dyn_sl > 0.0 && min_sl_floor > 0.0 && MathAbs(pos_open - dyn_sl) < min_sl_floor)
         dyn_sl = NormalizeDouble((ptype == POSITION_TYPE_BUY) ? (pos_open - min_sl_floor) : (pos_open + min_sl_floor), digits);

      // Calibrate dynamic SL to pre-sized lot risk budget so post-fill ATR spike never bloats W1/W2 risk & TP
      if(dyn_sl > 0.0 && g_rules[r].lot_mode != LOT_FIXED && g_rules[r].wave_base_risk_money > 0.0 && pos_vol > 0.0)
      {
         double mult_pow = MathPow(MathMax(1.0, g_rules[r].martingale_mult), (double)MathMax(0, deal_wave));
         int    split_n  = MathMax(1, g_rules[r].entry_split);
         double share    = (split_n <= 1) ? 1.0 : (is_runner ? (1.0 / 3.0) : ((2.0 / 3.0) / (double)(split_n - 1)));
         double pos_risk = g_rules[r].wave_base_risk_money * mult_pow * share;
         double tick_sz  = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
         double tick_vl  = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE);
         if(tick_sz > 0.0 && tick_vl > 0.0)
         {
            double max_sl_d    = (pos_risk * tick_sz) / (tick_vl * pos_vol);
            double safe_min_sl = MathMax(min_stop + spread, spread * MathMax(1.5, g_rules[r].min_sl_spread_mult));
            double raw_sl_d    = MathAbs(pos_open - dyn_sl);
            if(max_sl_d >= safe_min_sl && raw_sl_d > max_sl_d)
               dyn_sl = NormalizeDouble((ptype == POSITION_TYPE_BUY) ? (pos_open - max_sl_d) : (pos_open + max_sl_d), digits);
         }
      }
   }

   double prim_rr_m = (g_rules[r].mart_primary_rr > 0.0) ? g_rules[r].mart_primary_rr : 1.0;
   double rn_rr_m   = (g_rules[r].runner_rr_mult > 0.0)  ? g_rules[r].runner_rr_mult  : InpRunnerRRMult;
   double rr_m      = is_runner ? rn_rr_m : prim_rr_m;
   double dyn_tp    = out_tp;
   if(need_tp && dyn_tp <= 0.0)
   {
      dyn_tp = ComputeTakeProfitPrice(sym, ptype, pos_open, dyn_sl, spread, digits,
                                      g_rules[r].tp_mode, g_rules[r].risk_reward_ratio,
                                      g_rules[r].tp_target_buy, g_rules[r].tp_target_sell, rr_m);
      if(dyn_tp <= 0.0)
         dyn_tp = ComputeTakeProfitPrice(sym, ptype, pos_open, dyn_sl, spread, digits,
                                         TP_MODE_RR, g_rules[r].risk_reward_ratio, "", "", rr_m);
   }

   // Clamp strictly against live Bid/Ask per MQL5 stops_level rules
   if(ptype == POSITION_TYPE_BUY)
   {
      if(out_sl <= 0.0 && dyn_sl > 0.0 && dyn_sl > bid_now - min_stop) dyn_sl = NormalizeDouble(bid_now - min_stop, digits);
      if(out_tp <= 0.0 && dyn_tp > 0.0 && dyn_tp < MathMax(ask_now, bid_now) + min_stop) dyn_tp = NormalizeDouble(MathMax(ask_now, bid_now) + min_stop, digits);
   }
   else
   {
      if(out_sl <= 0.0 && dyn_sl > 0.0 && dyn_sl < ask_now + min_stop) dyn_sl = NormalizeDouble(ask_now + min_stop, digits);
      if(out_tp <= 0.0 && dyn_tp > 0.0 && dyn_tp > MathMin(bid_now, ask_now) - min_stop) dyn_tp = NormalizeDouble(MathMin(bid_now, ask_now) - min_stop, digits);
   }

   if(dyn_sl <= 0.0) return false;
   if(MathAbs(dyn_sl - out_sl) < pt * 0.5 && MathAbs(dyn_tp - out_tp) < pt * 0.5)
      return true;

   m_trade.SetExpertMagicNumber(InpMagicNumber);
   if(m_trade.PositionModify(pos_id, dyn_sl, dyn_tp))
   {
      out_sl = dyn_sl;
      out_tp = dyn_tp;
      return true;
   }
   // Fallback ONLY when position currently has NO SL and NO TP (never wipe an existing TP!)
   if(out_sl <= 0.0 && out_tp <= 0.0 && dyn_tp > 0.0 && m_trade.PositionModify(pos_id, dyn_sl, 0.0))
   {
      out_sl = dyn_sl;
      out_tp = 0.0;
      PrintFormat("[DYN SL/TP PARTIAL] %s #%I64u W%d SL=%.5f set (TP=%.5f pending retry, Err=%d)",
                  sym, pos_id, deal_wave, dyn_sl, dyn_tp, m_trade.ResultRetcode());
      return true;
   }
   PrintFormat("[DYN SL/TP WARN] %s #%I64u W%d modify failed Err=%d (%s) SL=%.5f TP=%.5f",
               sym, pos_id, deal_wave, m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription(), dyn_sl, dyn_tp);
   return false;
}

//+------------------------------------------------------------------+
//| ON TRADE TRANSACTION: INSTANT SL / TP / STOP-ORDER HANDLING      |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
   ulong deal_tkt = trans.deal;
   if(deal_tkt == 0 || WasDealProcessed(deal_tkt)) return;
   if(!HistoryDealSelect(deal_tkt)) return;

   long   entry_type = HistoryDealGetInteger(deal_tkt, DEAL_ENTRY);
   long   reason     = HistoryDealGetInteger(deal_tkt, DEAL_REASON);
   ulong  pos_id     = (ulong)HistoryDealGetInteger(deal_tkt, DEAL_POSITION_ID);
   ulong  deal_magic = (ulong)HistoryDealGetInteger(deal_tkt, DEAL_MAGIC);
   string sym        = HistoryDealGetString(deal_tkt, DEAL_SYMBOL);
   string cmt        = HistoryDealGetString(deal_tkt, DEAL_COMMENT);
   double deal_price = HistoryDealGetDouble(deal_tkt, DEAL_PRICE);
   double deal_vol   = HistoryDealGetDouble(deal_tkt, DEAL_VOLUME);

   // On server-triggered TP / SL / Stop-Out closing deals, many brokers set DEAL_MAGIC = 0 and overwrite DEAL_COMMENT ("[tp ...]"/"[sl ...]").
   // Always inspect the position's opening deal (DEAL_ENTRY_IN) via HistorySelectByPosition() so TP/SL deals are NEVER missed!
   ulong  open_magic = deal_magic;
   string open_cmt   = cmt;
   double open_price = 0.0;
   string open_sym   = sym;
   if(pos_id > 0 && (entry_type == DEAL_ENTRY_OUT || entry_type == DEAL_ENTRY_OUT_BY || deal_magic == 0 || StringFind(cmt, "SV2|R") != 0))
   {
      ulong  om = 0;
      string oc = "", os = "";
      double op = 0.0;
      if(GetPositionOpenDealMeta(pos_id, om, oc, op, os))
      {
         if(om != 0) open_magic = om;
         if(oc != "") open_cmt = oc;
         if(op > 0.0) open_price = op;
         if(os != "" && sym == "") sym = os;
      }
      if(StringFind(open_cmt, "SV2|R") != 0 && entry_type == DEAL_ENTRY_IN && m_position.SelectByTicket(pos_id))
      {
         if(m_position.Magic() != 0) open_magic = m_position.Magic();
         if(m_position.Comment() != "") open_cmt = m_position.Comment();
      }
   }

   bool tracked_in_be   = false;
   int  be_rule_idx     = -1;
   bool be_is_runner    = false;
   bool be_was_applied  = false;
   bool be_locked_floor = false;
   string be_sig_name   = "";
   for(int b = 0; b < ArraySize(g_be_list); b++)
   {
      if(g_be_list[b].ticket == pos_id)
      {
         tracked_in_be   = true;
         be_rule_idx     = (g_be_list[b].rule_id > 0) ? FindRuleIndexById(g_be_list[b].rule_id) : g_be_list[b].rule_idx;
         be_is_runner    = g_be_list[b].is_runner;
         be_was_applied  = g_be_list[b].be_applied;
         be_locked_floor = g_be_list[b].locked_profit_floor;
         be_sig_name     = g_be_list[b].signal_name;
         if(open_price <= 0.0) open_price = g_be_list[b].open_price;
         break;
      }
   }

   if(deal_magic != InpMagicNumber && open_magic != InpMagicNumber && !tracked_in_be)
      return;

   MarkDealProcessed(deal_tkt);

   int r = -1, deal_wave = -1;
   bool is_runner = false;
   if(!ParseSRComment(open_cmt, r, deal_wave, is_runner) || r < 0 || r >= ArraySize(g_rules))
   {
      r = -1;
      for(int i = 0; i < ArraySize(g_rules); i++)
      {
         if(g_rules[i].symbol != sym) continue;
         for(int k = 0; k < g_rules[i].wave_pos_cnt; k++)
            if(g_rules[i].wave_pos_tickets[k] == pos_id)
            { r = i; deal_wave = g_rules[i].cycle_step; is_runner = g_rules[i].wave_pos_is_runner[k]; break; }
         if(r >= 0) break;
      }
      if(r < 0 && tracked_in_be && be_rule_idx >= 0 && be_rule_idx < ArraySize(g_rules))
      {
         r = be_rule_idx;
         is_runner = be_is_runner;
      }
      // Strict multi-rule isolation: NEVER fallback to first rule with matching symbol!
   }
   if(r < 0 || r >= ArraySize(g_rules)) return;

   // --- CASE 1: PENDING STOP ORDER TRIGGERED INTO LIVE POSITION (DEAL_ENTRY_IN) ---
   // ExpV2: Stop Order was placed with SL=0 & TP=0; now immediately compute & set LATEST dynamic SL & TP!
   if(entry_type == DEAL_ENTRY_IN && deal_wave > 0 && !WasTicketInRing(g_notified_open_pos, pos_id))
   {
      if(m_position.SelectByTicket(pos_id))
      {
         MarkTicketInRing(g_notified_open_pos, g_notified_open_head, pos_id);
         ENUM_POSITION_TYPE ptype = m_position.PositionType();
         double pos_open = m_position.PriceOpen();
         double pos_sl   = m_position.StopLoss();
         double pos_tp   = m_position.TakeProfit();
         double ask_now  = SymbolInfoDouble(sym, SYMBOL_ASK);
         double bid_now  = SymbolInfoDouble(sym, SYMBOL_BID);
         double spread   = MathMax(0.0, ask_now - bid_now);
         int    digits   = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);

         double prim_rr_m = (g_rules[r].mart_primary_rr > 0.0) ? g_rules[r].mart_primary_rr : 1.0;
         ApplyDynamicPostFillSLTP(r, pos_id, deal_wave, is_runner, pos_sl, pos_tp);

         double tp1_p = (!is_runner && pos_tp > 0.0) ? pos_tp
                        : ComputeTakeProfitPrice(sym, ptype, pos_open, pos_sl, spread, digits,
                                                 TP_MODE_RR, g_rules[r].risk_reward_ratio, "", "", prim_rr_m);
         double tp1_d = (tp1_p > 0.0) ? MathAbs(tp1_p - pos_open) : MathAbs(pos_open - pos_sl);

         if(deal_wave > g_rules[r].cycle_step || !g_rules[r].cycle_active)
         {
            g_rules[r].cycle_active        = true;
            g_rules[r].cycle_step          = deal_wave;
            g_rules[r].consecutive_losses  = MathMax(g_rules[r].consecutive_losses, deal_wave);
            g_rules[r].wave_dir            = ptype;
            g_rules[r].wave_open_price     = pos_open;
            g_rules[r].wave_sl_price       = pos_sl;
            g_rules[r].wave_tp1_price      = tp1_p;
            g_rules[r].wave_tp1_dist       = tp1_d;
            g_rules[r].wave_pos_cnt        = 0;
            g_rules[r].wave_stop_placed    = false;
            g_rules[r].wave_loss_counted   = false;
            g_rules[r].wave_sl_closed_time = 0;
            g_rules[r].pending_stop_cnt    = 0;
         }
         else if(pos_sl > 0.0 && g_rules[r].wave_sl_price <= 0.0)
         {
            g_rules[r].wave_sl_price = pos_sl;
         }

         if(!IsTicketInCurrentWave(r, pos_id) && g_rules[r].wave_pos_cnt < 16)
         {
            int idx = g_rules[r].wave_pos_cnt;
            g_rules[r].wave_pos_tickets[idx]   = pos_id;
            g_rules[r].wave_pos_is_runner[idx] = is_runner;
            g_rules[r].wave_pos_cnt++;
         }

         string wave_sig = (g_rules[r].wave_signal_name != "") ? g_rules[r].wave_signal_name : ExtractSignalFromComment(open_cmt);
         if(wave_sig == "") wave_sig = "STOP-REV";
         RegisterBETracking(pos_id, r, sym, g_rules[r].timeframe, g_rules[r].enable_be_guard,
                            is_runner, (pos_tp <= 0.0), pos_open, tp1_p, tp1_d, wave_sig);
         SyncRuleIdsAndSave();

         double mult_pow = MathPow(MathMax(1.0, g_rules[r].martingale_mult), (double)deal_wave);
         double est_risk = g_rules[r].wave_base_risk_money * mult_pow;
         string rsum = FormatRiskSummary(g_rules[r].lot_mode, g_rules[r].lot_value, est_risk, deal_vol, mult_pow);
         string open_msg = StringFormat("[OPEN W%d %s] %s (%s) #%I64u %s | Sig: %s | %s | Open: %.5f | DynSL: %.5f | DynTP: %s",
                                        deal_wave, (is_runner ? "RUNNER" : "PRIMARY"), sym, TimeframeToShortStr(g_rules[r].timeframe),
                                        pos_id, (ptype == POSITION_TYPE_BUY ? "BUY" : "SELL"), wave_sig, rsum,
                                        pos_open, pos_sl,
                                        (pos_tp > 0.0 ? DoubleToString(pos_tp, digits) : "NO TP"));
         DispatchPushAndAlert(open_msg, g_notif_open);

         // Immediately place next wave's reverse stop order using the newly assigned dynamic SL!
         if(!g_rules[r].wave_stop_placed && g_rules[r].wave_sl_price > 0.0)
            PlaceReverseStopOrders(r);
      }
      return;
   }

   // --- CASE 2: POSITION CLOSED (BE NEUTRAL, TP, PROFIT-SL, OR LOSS SL) ---
   if(entry_type == DEAL_ENTRY_OUT || entry_type == DEAL_ENTRY_OUT_BY)
   {
      double net_money  = GetPositionRealizedNetMoney(pos_id);
      string cur        = AccountCurrencySafe();
      bool in_active_wave = IsTicketInCurrentWave(r, pos_id);
      double spread_now = MathMax(0.0, SymbolInfoDouble(sym, SYMBOL_ASK) - SymbolInfoDouble(sym, SYMBOL_BID));
      double pt_now     = SymbolInfoDouble(sym, SYMBOL_POINT);
      if(pt_now <= 0.0) pt_now = 0.00001;
      bool is_near_be   = (open_price > 0.0 && MathAbs(deal_price - open_price) <= MathMax(spread_now * 2.5, pt_now * 5.0));

      // 2A. PURE BE EXIT (NEUTRAL): SL was moved to pure BE (Open ± Spread) and NOT raised to high locked profit floor!
      // ExpV2 Rule: BE is counted as NEITHER SL/Loss NOR TP/Win -> clean cycle reset to 1x, no Re-Entry, no loss count!
      bool is_pure_be_exit = (reason == DEAL_REASON_SL) && ((be_was_applied && !be_locked_floor) || (!be_locked_floor && is_near_be));
      if(is_pure_be_exit)
      {
         string pos_sig = GetTrackedSignalName(pos_id, r);
         if(in_active_wave && g_rules[r].cycle_active)
         {
            CancelCyclePendingOrders(r);
            ResetRuleCycle(r);
            g_rules[r].last_cycle_won = false;
            g_monthly.be_cycles++;
            if(g_is_tester) g_tdiag.be_neutral_exits++;
            SyncRuleIdsAndSave();
         }
         PrintFormat("[BE NEUTRAL] %s (%s) #%I64u Rule #%d (ID=%d) | Sig: %s | Net: %.2f %s | Close: %.5f | Not counted as SL or TP (Risk Reset 1x)",
                     sym, TimeframeToShortStr(g_rules[r].timeframe), pos_id, r + 1, g_rules[r].rule_id, pos_sig, net_money, cur, deal_price);
         WriteMonthlyReportTxt(true);
         UpdateDashboardUI();
         return;
      }

      // Genuine Profit Win: TP hit, Kill-Switch/manual profit, or High Locked Profit SL (Runner Lock / BE Guard Floor)
      bool is_locked_profit_sl = (reason == DEAL_REASON_SL && be_locked_floor && net_money > 0.0001);
      bool is_profit_win       = (reason == DEAL_REASON_TP) || (reason != DEAL_REASON_SL && net_money > 0.0001) || is_locked_profit_sl;

      // 2B. HIT TAKE PROFIT / PROFIT EXIT (CYCLE WIN OR RUNNER PROFIT!)
      if(is_profit_win)
      {
         string pos_sig = GetTrackedSignalName(pos_id, r);
         if(pos_sig == "STOP-REV" || pos_sig == "")
         {
            string cmt_sig = ExtractSignalFromComment(open_cmt);
            if(cmt_sig != "") pos_sig = cmt_sig;
            else if(be_sig_name != "") pos_sig = be_sig_name;
         }

         bool runner_still_open = false;
         if(in_active_wave && g_rules[r].cycle_active)
         {
            int won_wave = g_rules[r].cycle_step;
            ENUM_POSITION_TYPE won_dir = g_rules[r].wave_dir;

            CancelCyclePendingOrders(r);

            for(int k = 0; k < g_rules[r].wave_pos_cnt; k++)
            {
               ulong tk = g_rules[r].wave_pos_tickets[k];
               if(tk != pos_id && g_rules[r].wave_pos_is_runner[k] && PositionSelectByTicket(tk))
               {
                  MarkRunnerForImmediateBE(tk);
                  runner_still_open = true;
               }
            }

            string won_sig_name = (g_rules[r].wave_signal_name != "") ? g_rules[r].wave_signal_name : pos_sig;
            bool keep_reentry   = g_rules[r].enable_profit_reentry;
            RecordSignalCycleOutcome(r, won_sig_name, true);
            ResetRuleCycle(r);
            g_rules[r].last_cycle_won           = keep_reentry;
            g_rules[r].last_win_dir             = won_dir;
            g_rules[r].consecutive_cycle_losses = 0;
            RecordCycleOutcome(r, true, won_wave);
         }

         if(!WasTicketInRing(g_notified_close_pos, pos_id))
         {
            MarkTicketInRing(g_notified_close_pos, g_notified_close_head, pos_id);
            string hdr_tag   = (reason == DEAL_REASON_TP) ? "TP HIT" : (is_locked_profit_sl ? "PROFIT SL" : "PROFIT EXIT");
            string role_note = in_active_wave ? " | Stop Orders Cleared" : (is_runner ? " | Runner Profit" : " | Profit Closed");
            string tp_msg    = StringFormat("[%s] %s (%s) #%I64u | Sig: %s | Profit: +%.2f %s | Close: %.5f%s%s",
                                            hdr_tag, sym, TimeframeToShortStr(g_rules[r].timeframe), pos_id, pos_sig, net_money, cur, deal_price,
                                            role_note, (runner_still_open ? " | Runner -> BE" : ""));
            DispatchPushAndAlert(tp_msg, g_notif_tp);
         }

         if(runner_still_open) ProcessBEProtection();
         WriteMonthlyReportTxt(true);
         return;
      }

      // 2C. CLOSED AT LOSS (SL) — accumulate once per losing ticket across active martingale streak
      if(net_money < 0.0 && !WasTicketInRing(g_loss_counted_pos, pos_id) &&
         g_rules[r].cycle_active && (in_active_wave || (deal_wave >= 0 && deal_wave < g_rules[r].cycle_step)))
      {
         MarkTicketInRing(g_loss_counted_pos, g_loss_counted_head, pos_id);
         g_rules[r].cycle_loss_money += net_money;
         SyncRuleIdsAndSave();
      }
      WriteMonthlyReportTxt(true);
   }
}

//+------------------------------------------------------------------+
//| SYNC ACTIVE CYCLES ON EVERY TICK (STOP ORDER, FAILSAFE & MAXLOSS)|
//+------------------------------------------------------------------+
void SyncActiveCycles()
{
   for(int r = 0; r < ArraySize(g_rules); r++)
   {
      if(!g_rules[r].cycle_active) continue;

      string sym = g_rules[r].symbol;

      // 1. If current wave has open positions: retry any missing SL/TP first, then ensure reverse Stop Order is placed!
      int open_in_wave = 0;
      for(int k = 0; k < g_rules[r].wave_pos_cnt; k++)
      {
         ulong wt = g_rules[r].wave_pos_tickets[k];
         if(wt > 0 && m_position.SelectByTicket(wt))
         {
            open_in_wave++;
            bool r_rn    = g_rules[r].wave_pos_is_runner[k];
            bool need_tp = !(r_rn && g_rules[r].runner_no_tp);
            if(m_position.StopLoss() <= 0.0 || (need_tp && m_position.TakeProfit() <= 0.0))
            {
               double r_sl = 0.0, r_tp = 0.0;
               if(ApplyDynamicPostFillSLTP(r, wt, g_rules[r].cycle_step, r_rn, r_sl, r_tp) && r_sl > 0.0)
               {
                  double pop_r = m_position.PriceOpen();
                  if(g_rules[r].wave_sl_price <= 0.0) g_rules[r].wave_sl_price = r_sl;
                  if(!r_rn && r_tp > 0.0)
                  {
                     g_rules[r].wave_tp1_price = r_tp;
                     g_rules[r].wave_tp1_dist  = MathAbs(r_tp - pop_r);
                  }
                  RegisterBETracking(wt, r, sym, g_rules[r].timeframe, g_rules[r].enable_be_guard,
                                     r_rn, (r_tp <= 0.0), pop_r, g_rules[r].wave_tp1_price,
                                     g_rules[r].wave_tp1_dist, g_rules[r].wave_signal_name);
                  SyncRuleIdsAndSave();
               }
            }
         }
      }

      if(open_in_wave > 0 && !g_rules[r].wave_stop_placed && g_rules[r].wave_sl_price > 0.0)
      {
         PlaceReverseStopOrders(r);
         continue;
      }

      // 2. If all positions of current wave are now closed:
      if(open_in_wave == 0)
      {
         // Check if any next-wave position already opened on this rule (catch race condition or missed DEAL_ENTRY_IN)
         int next_wave_num = -1;
         for(int i = PositionsTotal() - 1; i >= 0; i--)
         {
            if(!m_position.SelectByIndex(i)) continue;
            if(m_position.Symbol() != sym || m_position.Magic() != InpMagicNumber) continue;
            int pr = -1, pw = -1; bool prn = false;
            if(ParseSRComment(m_position.Comment(), pr, pw, prn) && pr == r && pw > g_rules[r].cycle_step)
            {
               if(pw > next_wave_num) next_wave_num = pw;
            }
         }
         if(next_wave_num > g_rules[r].cycle_step)
         {
            AccumulateWaveLossesOnce(r);
            g_rules[r].cycle_step          = next_wave_num;
            g_rules[r].consecutive_losses  = MathMax(g_rules[r].consecutive_losses, next_wave_num);
            g_rules[r].wave_pos_cnt        = 0;
            g_rules[r].wave_stop_placed    = false;
            g_rules[r].wave_loss_counted   = false;
            g_rules[r].wave_sl_closed_time = 0;
            g_rules[r].pending_stop_cnt    = 0;
            for(int i = PositionsTotal() - 1; i >= 0; i--)
            {
               if(!m_position.SelectByIndex(i)) continue;
               if(m_position.Symbol() != sym || m_position.Magic() != InpMagicNumber) continue;
               int pr = -1, pw = -1; bool prn = false;
               if(!ParseSRComment(m_position.Comment(), pr, pw, prn) || pr != r || pw != next_wave_num) continue;
               ulong ptkt = m_position.Ticket();
               double pop = m_position.PriceOpen(), psl = m_position.StopLoss(), ptp = m_position.TakeProfit();
               ENUM_POSITION_TYPE pty = m_position.PositionType();
               // Fallback: if dynamic SL wasn't set yet on fill, apply calibrated dynamic SL & TP now!
               if(psl <= 0.0)
                  ApplyDynamicPostFillSLTP(r, ptkt, next_wave_num, prn, psl, ptp);
               if(g_rules[r].wave_pos_cnt < 16)
               {
                  int idx = g_rules[r].wave_pos_cnt;
                  g_rules[r].wave_pos_tickets[idx]   = ptkt;
                  g_rules[r].wave_pos_is_runner[idx] = prn;
                  g_rules[r].wave_pos_cnt++;
               }
               g_rules[r].wave_dir        = pty;
               g_rules[r].wave_open_price = pop;
               if(psl > 0.0) g_rules[r].wave_sl_price = psl;
               if(!prn && ptp > 0.0)
               {
                  g_rules[r].wave_tp1_price = ptp;
                  g_rules[r].wave_tp1_dist  = MathAbs(ptp - pop);
               }
               double tp1_ref_fb = (g_rules[r].wave_tp1_price > 0.0) ? g_rules[r].wave_tp1_price : ptp;
               double tp1_dst_fb = (tp1_ref_fb > 0.0) ? MathAbs(tp1_ref_fb - pop) : MathAbs(pop - psl);
               RegisterBETracking(ptkt, r, sym, g_rules[r].timeframe, g_rules[r].enable_be_guard,
                                  prn, (ptp <= 0.0), pop, tp1_ref_fb, tp1_dst_fb, g_rules[r].wave_signal_name);
            }
            SyncRuleIdsAndSave();
            continue;
         }

         // Check if wave closed at Pure BE (already at BE without high profit floor) -> Neutral exit!
         bool any_pure_be  = false;
         bool any_sl_close = false;
         bool any_tp_close = false;
         bool already_close_notified = false;
         for(int k = 0; k < g_rules[r].wave_pos_cnt; k++)
         {
            ulong wt = g_rules[r].wave_pos_tickets[k];
            if(WasTicketInRing(g_notified_close_pos, wt)) already_close_notified = true;
            long cr = GetPositionCloseReason(wt);
            if(cr == DEAL_REASON_SL) any_sl_close = true;
            if(cr == DEAL_REASON_TP) any_tp_close = true;
            for(int b = 0; b < ArraySize(g_be_list); b++)
               if(g_be_list[b].ticket == wt && g_be_list[b].be_applied && !g_be_list[b].locked_profit_floor)
                  { any_pure_be = true; break; }
         }

         double wave_net = 0.0;
         for(int k = 0; k < g_rules[r].wave_pos_cnt; k++)
            wave_net += GetPositionRealizedNetMoney(g_rules[r].wave_pos_tickets[k]);

         if(any_pure_be && any_sl_close && !any_tp_close)
         {
            for(int k = 0; k < g_rules[r].wave_pos_cnt; k++)
               MarkTicketInRing(g_notified_close_pos, g_notified_close_head, g_rules[r].wave_pos_tickets[k]);
            CancelCyclePendingOrders(r);
            ResetRuleCycle(r);
            g_rules[r].last_cycle_won = false;
            g_monthly.be_cycles++;
            if(g_is_tester) g_tdiag.be_neutral_exits++;
            SyncRuleIdsAndSave();
            continue;
         }

         if(wave_net < -0.0001)
         {
            AccumulateWaveLossesOnce(r);
            int max_loss = MathMax(1, g_rules[r].max_loss);
            if(!g_rules[r].wave_loss_counted)
            {
               int losses_now = MathMax(g_rules[r].consecutive_losses + 1, g_rules[r].cycle_step + 1);
               g_rules[r].consecutive_losses  = losses_now;
               g_rules[r].wave_loss_counted   = true;
               g_rules[r].wave_sl_closed_time = TimeCurrent();

               if(losses_now >= max_loss)
               {
                  CancelCyclePendingOrders(r);
                  double total_loss_abs = MathAbs(g_rules[r].cycle_loss_money);
                  if(total_loss_abs < MathAbs(wave_net)) total_loss_abs = MathAbs(wave_net);

                  string sl_sig = (g_rules[r].wave_signal_name != "") ? g_rules[r].wave_signal_name : "STOP-REV";
                  RecordSignalCycleOutcome(r, sl_sig, false);

                  g_rules[r].last_cycle_won = false;
                  g_rules[r].consecutive_cycle_losses++;
                  string sess_note = "";
                  int cyc_lim = MathMax(1, g_rules[r].cycle_loss_limit);
                  if(g_rules[r].consecutive_cycle_losses >= cyc_lim)
                  {
                     datetime resume_gmt = 0;
                     string sess_lbl = "";
                     ComputeNextSessionResumeGMT(g_rules[r].timeframe, resume_gmt, sess_lbl);
                     g_rules[r].session_pause_until      = resume_gmt;
                     g_rules[r].session_pause_label      = sess_lbl;
                     g_rules[r].consecutive_cycle_losses = 0;
                     g_monthly.session_pause_count++;
                     sess_note = StringFormat(" | %dx CYCLE LOSS -> WAIT %s", cyc_lim, sess_lbl);
                  }

                  string cd_note = (g_rules[r].max_loss_cooldown_bars > 0 && sess_note == "")
                                   ? StringFormat(" | Cooldown %d bars", g_rules[r].max_loss_cooldown_bars) : "";
                  string sl_msg  = StringFormat("[MAX LOSS %d/%d] %s (%s) Rule #%d (ID=%d) | Sig: %s | Total Loss: -%.2f %s | Risk Reset%s%s",
                                               losses_now, max_loss, sym, TimeframeToShortStr(g_rules[r].timeframe), r + 1, g_rules[r].rule_id,
                                               sl_sig, total_loss_abs, AccountCurrencySafe(), cd_note, sess_note);
                  DispatchPushAndAlert(sl_msg, g_notif_sl);
                  ResetRuleCycle(r);
                  if(g_rules[r].max_loss_cooldown_bars > 0)
                     g_rules[r].max_loss_cooldown_until = TimeGMT() + (g_rules[r].max_loss_cooldown_bars * PeriodSeconds(g_rules[r].timeframe));
                  RecordCycleOutcome(r, false, -1);
                  UpdateDashboardUI();
                  continue;
               }
               SyncRuleIdsAndSave();
            }

            // ExpV2 Unconditional Failsafe Reverse:
            // If losses < max_loss and opposite Stop Order is missing OR still unfilled after SL closed (>= 1s),
            // execute immediate opposite Market Order so cycle ALWAYS continues to TP or Max Loss!
            int pend_cnt_now = CountRulePendingStopOrders(r);
            bool stale_unfilled = (pend_cnt_now > 0 && g_rules[r].wave_sl_closed_time > 0 && (TimeCurrent() - g_rules[r].wave_sl_closed_time) >= 1);
            if(pend_cnt_now == 0 || stale_unfilled)
            {
               if(!ExecuteFailsafeReverseMarket(r))
               {
                  // Margin exhausted / broker rejected failsafe -> deactivate active wave while preserving consecutive_losses for next initial entry!
                  CancelCyclePendingOrders(r);
                  g_rules[r].cycle_active = false;
                  g_rules[r].wave_pos_cnt = 0;
                  SyncRuleIdsAndSave();
               }
            }
         }
         else if(wave_net > 0.0001)
         {
            int won_wave = g_rules[r].cycle_step;
            ENUM_POSITION_TYPE won_dir = g_rules[r].wave_dir;
            string won_sig = (g_rules[r].wave_signal_name != "") ? g_rules[r].wave_signal_name : "STOP-REV";
            bool keep_reentry = g_rules[r].enable_profit_reentry;

            for(int k = 0; k < g_rules[r].wave_pos_cnt; k++)
               MarkTicketInRing(g_notified_close_pos, g_notified_close_head, g_rules[r].wave_pos_tickets[k]);

            CancelCyclePendingOrders(r);
            RecordSignalCycleOutcome(r, won_sig, true);
            ResetRuleCycle(r);
            g_rules[r].last_cycle_won           = keep_reentry;
            g_rules[r].last_win_dir             = won_dir;
            g_rules[r].consecutive_cycle_losses = 0;
            RecordCycleOutcome(r, true, won_wave);

            if(!already_close_notified)
            {
               string hdr_fb = any_tp_close ? "TP HIT" : (any_sl_close ? "PROFIT SL" : "PROFIT EXIT");
               string tp_msg = StringFormat("[%s] %s (%s) Rule #%d (ID=%d) | Sig: %s | Profit: +%.2f %s | Stop Orders Cleared",
                                            hdr_fb, sym, TimeframeToShortStr(g_rules[r].timeframe), r + 1, g_rules[r].rule_id, won_sig, wave_net, AccountCurrencySafe());
               DispatchPushAndAlert(tp_msg, g_notif_tp);
            }
            UpdateDashboardUI();
         }
         else
         {
            CancelCyclePendingOrders(r);
            ResetRuleCycle(r);
            g_rules[r].last_cycle_won = false;
            g_monthly.be_cycles++;
            SyncRuleIdsAndSave();
         }
      }
   }
}

//+------------------------------------------------------------------+
//| AUTO-ADOPT OPEN POSITIONS ON RESTART                             |
//+------------------------------------------------------------------+
void AdoptOpenEAPositions()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i)) continue;
      if(m_position.Magic() != InpMagicNumber) continue;

      ulong tkt = m_position.Ticket();
      bool tracked = false;
      for(int k = 0; k < ArraySize(g_be_list); k++)
         if(g_be_list[k].ticket == tkt && g_be_list[k].active) { tracked = true; break; }
      if(tracked) continue;

      string sym = m_position.Symbol();
      int r = -1, wave = 0;
      bool is_rn = false;
      string live_cmt = m_position.Comment();
      if(!ParseSRComment(live_cmt, r, wave, is_rn))
      {
         ulong om = 0; string oc = "", os = ""; double op = 0.0;
         if(GetPositionOpenDealMeta(tkt, om, oc, op, os) && om == InpMagicNumber)
            ParseSRComment(oc, r, wave, is_rn);
      }
      // Strict multi-rule isolation: NEVER adopt into an unrelated rule just because symbol matches!
      if(r < 0 || r >= ArraySize(g_rules)) continue;
      ENUM_TIMEFRAMES tf = (r >= 0) ? g_rules[r].timeframe : InpTimeframe;
      bool be_on         = (r >= 0) ? g_rules[r].enable_be_guard : InpEnableBEGuard;
      double open_p      = m_position.PriceOpen();
      double sl_p        = m_position.StopLoss();
      double tp_p        = m_position.TakeProfit();
      double spread      = MathMax(0.0, SymbolInfoDouble(sym, SYMBOL_ASK) - SymbolInfoDouble(sym, SYMBOL_BID));
      int digits         = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      double rr          = (r >= 0) ? g_rules[r].risk_reward_ratio : InpRiskRewardRatio;
      double tp1_p       = (!is_rn && tp_p > 0.0) ? tp_p
                           : ((sl_p > 0.0) ? ComputeTakeProfitPrice(sym, m_position.PositionType(), open_p, sl_p, spread, digits, TP_MODE_RR, rr, "", "", 1.0) : 0.0);
      double tp1_d       = (tp1_p > 0.0) ? MathAbs(tp1_p - open_p) : MathAbs(open_p - sl_p);

      string adopted_sig = ExtractSignalFromComment(m_position.Comment());
      RegisterBETracking(tkt, r, sym, tf, be_on, is_rn, (tp_p <= 0.0), open_p, tp1_p, tp1_d, adopted_sig);
   }
}

//+------------------------------------------------------------------+
//| RECONSTRUCT ACTIVE MARTINGALE CYCLES ON RESTART (FROM MT5 + .BIN)|
//+------------------------------------------------------------------+
void ReconstructCyclesOnInit()
{
   for(int r = 0; r < ArraySize(g_rules); r++)
   {
      string sym = g_rules[r].symbol;
      int    rid = g_rules[r].rule_id;

      // 1. Scan pending stop orders tagged for this rule
      int pend_cnt = 0, pend_wave = -1;
      for(int j = OrdersTotal() - 1; j >= 0; j--)
      {
         if(!m_order.SelectByIndex(j)) continue;
         if(m_order.Symbol() != sym || m_order.Magic() != InpMagicNumber) continue;
         ENUM_ORDER_TYPE ot = m_order.OrderType();
         if(ot != ORDER_TYPE_BUY_STOP && ot != ORDER_TYPE_SELL_STOP) continue;
         int pr = -1, pw = -1; bool prn = false;
         if(ParseSRComment(m_order.Comment(), pr, pw, prn) && pr == r)
         {
            if(pend_cnt < 16)
            {
               g_rules[r].pending_stop_tickets[pend_cnt]   = m_order.Ticket();
               g_rules[r].pending_stop_is_runner[pend_cnt] = prn;
               pend_cnt++;
            }
            if(pw > pend_wave) pend_wave = pw;
         }
      }
      g_rules[r].pending_stop_cnt = pend_cnt;

      // 2. Scan live open positions tagged for this rule (exclude already-BE independent runners if no pending stop)
      int max_live_wave = -1;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         if(!m_position.SelectByIndex(i)) continue;
         if(m_position.Symbol() != sym || m_position.Magic() != InpMagicNumber) continue;
         int pr = -1, pw = -1; bool prn = false;
         if(!ParseSRComment(m_position.Comment(), pr, pw, prn) || pr != r) continue;
         // If pending stop exists for wave pend_wave, active wave is pend_wave - 1; otherwise take highest wave still in loss-risk
         if(pend_wave > 0 && pw == (pend_wave - 1)) { max_live_wave = pw; break; }
         double open_p = m_position.PriceOpen(), sl_p = m_position.StopLoss();
         bool sl_in_profit = (m_position.PositionType() == POSITION_TYPE_BUY) ? (sl_p > open_p) : (sl_p > 0.0 && sl_p < open_p);
         if(!sl_in_profit && pw > max_live_wave) max_live_wave = pw;
      }

      if(max_live_wave >= 0)
      {
         g_rules[r].cycle_active       = true;
         g_rules[r].cycle_step         = MathMax(g_rules[r].cycle_step, max_live_wave);
         g_rules[r].consecutive_losses = MathMax(g_rules[r].consecutive_losses, g_rules[r].cycle_step);
         g_rules[r].wave_pos_cnt       = 0;
         for(int i = PositionsTotal() - 1; i >= 0; i--)
         {
            if(!m_position.SelectByIndex(i)) continue;
            if(m_position.Symbol() != sym || m_position.Magic() != InpMagicNumber) continue;
            int pr = -1, pw = -1; bool prn = false;
            if(!ParseSRComment(m_position.Comment(), pr, pw, prn) || pr != r || pw != max_live_wave) continue;
            double p_op = m_position.PriceOpen(), p_sl = m_position.StopLoss();
            bool p_be   = (m_position.PositionType() == POSITION_TYPE_BUY) ? (p_sl > p_op) : (p_sl > 0.0 && p_sl < p_op);
            if(p_be && pend_wave <= 0) continue; // Detached BE position stays independent in g_be_list[]
            if(g_rules[r].wave_pos_cnt < 16)
            {
               int idx = g_rules[r].wave_pos_cnt;
               g_rules[r].wave_pos_tickets[idx]   = m_position.Ticket();
               g_rules[r].wave_pos_is_runner[idx] = prn;
               g_rules[r].wave_pos_cnt++;
            }
            g_rules[r].wave_dir        = m_position.PositionType();
            g_rules[r].wave_open_price = m_position.PriceOpen();
            if(g_rules[r].wave_signal_name == "")
            {
               string rest_sig = ExtractSignalFromComment(m_position.Comment());
               if(rest_sig != "") g_rules[r].wave_signal_name = rest_sig;
            }
            if(m_position.StopLoss() > 0.0) g_rules[r].wave_sl_price = m_position.StopLoss();
            if(!prn && m_position.TakeProfit() > 0.0)
            {
               g_rules[r].wave_tp1_price = m_position.TakeProfit();
               g_rules[r].wave_tp1_dist  = MathAbs(m_position.TakeProfit() - m_position.PriceOpen());
            }
         }
         g_rules[r].wave_stop_placed = (pend_cnt > 0 || (g_rules[r].cycle_step + 1) >= MathMax(1, g_rules[r].max_loss));
         PrintFormat("[CYCLE RESTORED] Rule #%d (ID=%d) %s | W%d | Open=%d | Pending=%d | Losses=%d | LossMoney=%.2f",
                     r + 1, rid, sym, g_rules[r].cycle_step, g_rules[r].wave_pos_cnt, pend_cnt,
                     g_rules[r].consecutive_losses, g_rules[r].cycle_loss_money);
      }
      else if(g_rules[r].cycle_active && pend_cnt == 0)
      {
         // Saved cycle already finished while terminal was offline -> clean reset so rule isn't stuck
         ResetRuleCycle(r);
      }
   }
}

//+------------------------------------------------------------------+
//| BINARY STATE PERSISTENCE (PER ACCOUNT — SCHEMA V3 EXP)           |
//+------------------------------------------------------------------+
bool IsTesterMode()
{
   return (MQLInfoInteger(MQL_TESTER) != 0 || MQLInfoInteger(MQL_OPTIMIZATION) != 0);
}

string GetStateFileName()
{
   return StringFormat("SREV2_Rules_%I64d.bin", AccountInfoInteger(ACCOUNT_LOGIN));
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

void SaveStateToFile()
{
   if(IsTesterMode()) return;
   int h = FileOpen(GetStateFileName(), FILE_WRITE | FILE_BIN);
   if(h == INVALID_HANDLE) return;

   FileWriteInteger(h, 13, INT_VALUE); // Schema Version 13 (+ g_notif_dd toggle)
   FileWriteInteger(h, g_master_power_enabled ? 1 : 0, INT_VALUE);
   FileWriteInteger(h, g_notif_open ? 1 : 0, INT_VALUE);
   FileWriteInteger(h, g_notif_sl   ? 1 : 0, INT_VALUE);
   FileWriteInteger(h, g_notif_tp   ? 1 : 0, INT_VALUE);
   FileWriteInteger(h, g_notif_dd   ? 1 : 0, INT_VALUE);
   FileWriteInteger(h, g_next_rule_id, INT_VALUE);
   FileWriteDouble(h,  g_last_profit_cycle_balance);
   FileWriteInteger(h, g_dd20_alert_sent ? 1 : 0, INT_VALUE);

   // Persist Monthly Report Stats
   FileWriteInteger(h, g_monthly.year, INT_VALUE);
   FileWriteInteger(h, g_monthly.month, INT_VALUE);
   FileWriteDouble(h,  g_monthly.start_balance);
   FileWriteDouble(h,  g_monthly.peak_equity);
   FileWriteDouble(h,  g_monthly.max_eq_dd_money);
   FileWriteDouble(h,  g_monthly.max_eq_dd_pct);
   FileWriteLong(h,    (long)g_monthly.max_eq_dd_time);
   FileWriteInteger(h, g_monthly.total_cycles, INT_VALUE);
   FileWriteInteger(h, g_monthly.win_cycles, INT_VALUE);
   FileWriteInteger(h, g_monthly.loss_cycles, INT_VALUE);
   FileWriteInteger(h, g_monthly.be_cycles, INT_VALUE);
   FileWriteInteger(h, g_monthly.wave_wins[0], INT_VALUE);
   FileWriteInteger(h, g_monthly.wave_wins[1], INT_VALUE);
   FileWriteInteger(h, g_monthly.wave_wins[2], INT_VALUE);
   FileWriteInteger(h, g_monthly.wave_wins[3], INT_VALUE);
   FileWriteInteger(h, g_monthly.cur_cyc_win_streak, INT_VALUE);
   FileWriteInteger(h, g_monthly.cur_cyc_loss_streak, INT_VALUE);
   FileWriteInteger(h, g_monthly.max_cyc_win_streak, INT_VALUE);
   FileWriteInteger(h, g_monthly.max_cyc_loss_streak, INT_VALUE);
   FileWriteInteger(h, g_monthly.session_pause_count, INT_VALUE);
   FileWriteInteger(h, g_monthly.dd20_alert_count, INT_VALUE);

   int total = ArraySize(g_rules);
   FileWriteInteger(h, total, INT_VALUE);
   for(int i = 0; i < total; i++)
   {
      FileWriteInteger(h, g_rules[i].rule_id, INT_VALUE);
      WriteBinString(h, g_rules[i].symbol);
      FileWriteInteger(h, (int)g_rules[i].direction, INT_VALUE);
      FileWriteInteger(h, (int)g_rules[i].timeframe, INT_VALUE);
      FileWriteInteger(h, (int)g_rules[i].lot_mode, INT_VALUE);
      FileWriteDouble(h,  g_rules[i].lot_value);
      FileWriteInteger(h, (int)g_rules[i].sl_mode, INT_VALUE);
      FileWriteDouble(h,  g_rules[i].sl_value);
      WriteBinString(h, g_rules[i].sl_target_buy);
      WriteBinString(h, g_rules[i].sl_target_sell);
      FileWriteInteger(h, (int)g_rules[i].tp_mode, INT_VALUE);
      FileWriteDouble(h,  g_rules[i].risk_reward_ratio);
      WriteBinString(h, g_rules[i].tp_target_buy);
      WriteBinString(h, g_rules[i].tp_target_sell);
      FileWriteInteger(h, g_rules[i].sig_smc_poi ? 1 : 0, INT_VALUE);
      FileWriteInteger(h, g_rules[i].sig_news    ? 1 : 0, INT_VALUE);
      FileWriteInteger(h, g_rules[i].combo_sig_smc  ? 1 : 0, INT_VALUE);
      FileWriteInteger(h, g_rules[i].combo_sig_news ? 1 : 0, INT_VALUE);
      FileWriteInteger(h, (int)g_rules[i].signal_mode, INT_VALUE);
      FileWriteDouble(h,  g_rules[i].martingale_mult);
      FileWriteInteger(h, g_rules[i].entry_split, INT_VALUE);
      FileWriteInteger(h, g_rules[i].runner_no_tp ? 1 : 0, INT_VALUE);
      FileWriteInteger(h, g_rules[i].max_loss, INT_VALUE);
      FileWriteInteger(h, g_rules[i].continuation_mode ? 1 : 0, INT_VALUE);
      FileWriteInteger(h, g_rules[i].enable_be_guard ? 1 : 0, INT_VALUE);
      FileWriteInteger(h, g_rules[i].enable_trail_tp ? 1 : 0, INT_VALUE);
      FileWriteInteger(h, g_rules[i].enable_rt_trail_tp ? 1 : 0, INT_VALUE);
      FileWriteDouble(h,  g_rules[i].trail_ext_pct);
      FileWriteDouble(h,  g_rules[i].trail_relvol);
      FileWriteInteger(h, g_rules[i].delay_tf_pct, INT_VALUE);
      FileWriteInteger(h, g_rules[i].delay_is_tf_close ? 1 : 0, INT_VALUE);
      FileWriteInteger(h, (int)g_rules[i].start_guard_mode, INT_VALUE);
      FileWriteInteger(h, g_rules[i].start_guard_hour, INT_VALUE);
      FileWriteInteger(h, g_rules[i].start_guard_min, INT_VALUE);
      FileWriteInteger(h, g_rules[i].start_guard_sec, INT_VALUE);
      FileWriteInteger(h, g_rules[i].enable_tick_filter ? 1 : 0, INT_VALUE);
      FileWriteInteger(h, g_rules[i].tick_window_sec, INT_VALUE);
      FileWriteDouble(h,  g_rules[i].tick_imb_ratio);
      FileWriteDouble(h,  g_rules[i].tick_vol_mult);
      FileWriteDouble(h,  g_rules[i].tick_speed_mult);
      FileWriteInteger(h, g_rules[i].tick_min_burst, INT_VALUE);
      FileWriteInteger(h, g_rules[i].tick_flow_logic, INT_VALUE);
      FileWriteDouble(h,  g_rules[i].min_sl_spread_mult);
      FileWriteDouble(h,  g_rules[i].max_spread_pips);
      FileWriteInteger(h, g_rules[i].max_loss_cooldown_bars, INT_VALUE);
      FileWriteInteger(h, g_rules[i].cycle_loss_limit, INT_VALUE);
      FileWriteInteger(h, g_rules[i].use_anti_chop ? 1 : 0, INT_VALUE);
      FileWriteDouble(h,  g_rules[i].min_adx);
      FileWriteDouble(h,  g_rules[i].min_atr_ratio);
      FileWriteDouble(h,  g_rules[i].mart_primary_rr);
      FileWriteInteger(h, g_rules[i].enable_profit_reentry ? 1 : 0, INT_VALUE);
      FileWriteInteger(h, g_rules[i].reentry_use_trend ? 1 : 0, INT_VALUE);
      FileWriteDouble(h,  g_rules[i].reentry_max_ext_atr);
      FileWriteDouble(h,  g_rules[i].reentry_runner_clr);
      FileWriteInteger(h, g_rules[i].be_decay_bars, INT_VALUE);
      FileWriteInteger(h, g_rules[i].be_kill_switch ? 1 : 0, INT_VALUE);
      FileWriteDouble(h,  g_rules[i].runner_rr_mult);
      FileWriteDouble(h,  g_rules[i].runner_lock1_trig);
      FileWriteDouble(h,  g_rules[i].runner_lock1_sl);
      FileWriteDouble(h,  g_rules[i].runner_lock2_trig);
      FileWriteDouble(h,  g_rules[i].runner_lock2_sl);
      WriteBinString(h, g_rules[i].bull_price_filter);
      WriteBinString(h, g_rules[i].bear_price_filter);
      FileWriteInteger(h, g_rules[i].max_orders, INT_VALUE);
      FileWriteInteger(h, g_rules[i].orders_opened_count, INT_VALUE);
      FileWriteInteger(h, g_rules[i].active ? 1 : 0, INT_VALUE);
      // Persisted Cycle, Re-Entry & Session Pause State
      FileWriteInteger(h, g_rules[i].cycle_active ? 1 : 0, INT_VALUE);
      FileWriteInteger(h, g_rules[i].cycle_step, INT_VALUE);
      FileWriteInteger(h, g_rules[i].consecutive_losses, INT_VALUE);
      FileWriteDouble(h,  g_rules[i].cycle_loss_money);
      FileWriteInteger(h, (int)g_rules[i].wave_dir, INT_VALUE);
      FileWriteDouble(h,  g_rules[i].wave_open_price);
      FileWriteDouble(h,  g_rules[i].wave_sl_price);
      FileWriteDouble(h,  g_rules[i].wave_tp1_price);
      FileWriteDouble(h,  g_rules[i].wave_tp1_dist);
      FileWriteDouble(h,  g_rules[i].wave_base_risk_money);
      FileWriteDouble(h,  g_rules[i].wave_base_lot);
      FileWriteLong(h,    (long)g_rules[i].max_loss_cooldown_until);
      FileWriteInteger(h, g_rules[i].last_cycle_won ? 1 : 0, INT_VALUE);
      FileWriteInteger(h, (int)g_rules[i].last_win_dir, INT_VALUE);
      FileWriteInteger(h, g_rules[i].consecutive_cycle_losses, INT_VALUE);
      FileWriteLong(h,    (long)g_rules[i].session_pause_until);
      WriteBinString(h, g_rules[i].session_pause_label);
      WriteBinString(h, g_rules[i].wave_signal_name);
      FileWriteInteger(h, g_rules[i].wave_loss_counted ? 1 : 0, INT_VALUE);
      for(int sg = 0; sg < 2; sg++)
      {
         FileWriteInteger(h, g_rules[i].sig_consec_losses[sg], INT_VALUE);
         FileWriteLong(h,    (long)g_rules[i].sig_pause_until[sg]);
         WriteBinString(h,   g_rules[i].sig_pause_label[sg]);
      }
   }
   FileClose(h);
}

void InitRuleRuntimeDefaults(SRRule &rule)
{
   rule.rule_armed_gmt           = 0;
   rule.max_loss_cooldown_until  = 0;
   rule.last_cycle_won           = false;
   rule.last_win_dir             = POSITION_TYPE_BUY;
   rule.consecutive_cycle_losses = 0;
   rule.session_pause_until      = 0;
   rule.session_pause_label      = "";
   rule.was_entry_blocked        = false;
   rule.bull_bound_entered_time  = 0;
   rule.bear_bound_entered_time  = 0;
   rule.bull_bound_exit_time     = 0;
   rule.bear_bound_exit_time     = 0;
   rule.last_bull_bar            = 0;
   rule.last_bear_bar            = 0;
   rule.bull_last_checked_bar    = 0;
   rule.bear_last_checked_bar    = 0;
   rule.cycle_active             = false;
   rule.cycle_step               = 0;
   rule.consecutive_losses       = 0;
   rule.cycle_loss_money         = 0.0;
   rule.wave_dir                 = POSITION_TYPE_BUY;
   rule.wave_open_price          = 0.0;
   rule.wave_sl_price            = 0.0;
   rule.wave_tp1_price           = 0.0;
   rule.wave_tp1_dist            = 0.0;
   rule.wave_base_risk_money     = 0.0;
   rule.wave_base_lot            = 0.0;
   rule.wave_signal_name         = "";
   rule.wave_pos_cnt             = 0;
   rule.wave_stop_placed         = false;
   rule.wave_loss_counted        = false;
   rule.wave_sl_closed_time      = 0;
   rule.pending_stop_cnt         = 0;
   for(int sg = 0; sg < 2; sg++)
   {
      rule.sig_consec_losses[sg] = 0;
      rule.sig_pause_until[sg]   = 0;
      rule.sig_pause_label[sg]   = "";
   }
}

bool AreRulesIdentical(const SRRule &a, const SRRule &b)
{
   if(a.symbol != b.symbol) return false;
   if(a.direction != b.direction) return false;
   if(a.timeframe != b.timeframe) return false;
   if(a.lot_mode != b.lot_mode) return false;
   if(MathAbs(a.lot_value - b.lot_value) > 1e-6) return false;
   if(a.sl_mode != b.sl_mode) return false;
   if(MathAbs(a.sl_value - b.sl_value) > 1e-6) return false;
   if(a.sl_target_buy != b.sl_target_buy || a.sl_target_sell != b.sl_target_sell) return false;
   if(a.tp_mode != b.tp_mode) return false;
   if(MathAbs(a.risk_reward_ratio - b.risk_reward_ratio) > 1e-6) return false;
   if(a.tp_target_buy != b.tp_target_buy || a.tp_target_sell != b.tp_target_sell) return false;
   if(a.signal_mode != b.signal_mode) return false;
   if(a.sig_smc_poi != b.sig_smc_poi || a.sig_news != b.sig_news) return false;
   if(a.combo_sig_smc != b.combo_sig_smc || a.combo_sig_news != b.combo_sig_news) return false;
   if(MathAbs(a.martingale_mult - b.martingale_mult) > 1e-6) return false;
   if(a.entry_split != b.entry_split || a.runner_no_tp != b.runner_no_tp || a.max_loss != b.max_loss) return false;
   if(a.continuation_mode != b.continuation_mode || a.enable_be_guard != b.enable_be_guard) return false;
   if(a.be_decay_bars != b.be_decay_bars || a.be_kill_switch != b.be_kill_switch) return false;
   if(MathAbs(a.runner_rr_mult - b.runner_rr_mult) > 1e-6) return false;
   if(MathAbs(a.runner_lock1_trig - b.runner_lock1_trig) > 1e-6 || MathAbs(a.runner_lock1_sl - b.runner_lock1_sl) > 1e-6) return false;
   if(MathAbs(a.runner_lock2_trig - b.runner_lock2_trig) > 1e-6 || MathAbs(a.runner_lock2_sl - b.runner_lock2_sl) > 1e-6) return false;
   if(a.enable_trail_tp != b.enable_trail_tp || a.enable_rt_trail_tp != b.enable_rt_trail_tp) return false;
   if(MathAbs(a.trail_ext_pct - b.trail_ext_pct) > 1e-6 || MathAbs(a.trail_relvol - b.trail_relvol) > 1e-6) return false;
   if(a.delay_tf_pct != b.delay_tf_pct || a.delay_is_tf_close != b.delay_is_tf_close) return false;
   if(a.start_guard_mode != b.start_guard_mode || a.start_guard_hour != b.start_guard_hour ||
      a.start_guard_min != b.start_guard_min || a.start_guard_sec != b.start_guard_sec) return false;
   if(a.enable_tick_filter != b.enable_tick_filter || a.tick_window_sec != b.tick_window_sec ||
      a.tick_min_burst != b.tick_min_burst || a.tick_flow_logic != b.tick_flow_logic) return false;
   if(MathAbs(a.tick_imb_ratio - b.tick_imb_ratio) > 1e-6 || MathAbs(a.tick_vol_mult - b.tick_vol_mult) > 1e-6 ||
      MathAbs(a.tick_speed_mult - b.tick_speed_mult) > 1e-6) return false;
   if(MathAbs(a.min_sl_spread_mult - b.min_sl_spread_mult) > 1e-6 || MathAbs(a.max_spread_pips - b.max_spread_pips) > 1e-6) return false;
   if(a.max_loss_cooldown_bars != b.max_loss_cooldown_bars || a.cycle_loss_limit != b.cycle_loss_limit) return false;
   if(a.use_anti_chop != b.use_anti_chop || MathAbs(a.min_adx - b.min_adx) > 1e-6 || MathAbs(a.min_atr_ratio - b.min_atr_ratio) > 1e-6) return false;
   if(MathAbs(a.mart_primary_rr - b.mart_primary_rr) > 1e-6 || a.enable_profit_reentry != b.enable_profit_reentry) return false;
   if(a.reentry_use_trend != b.reentry_use_trend || MathAbs(a.reentry_max_ext_atr - b.reentry_max_ext_atr) > 1e-6 ||
      MathAbs(a.reentry_runner_clr - b.reentry_runner_clr) > 1e-6) return false;
   if(a.bull_price_filter != b.bull_price_filter || a.bear_price_filter != b.bear_price_filter || a.max_orders != b.max_orders) return false;
   return true;
}

void LoadStateFromFile()
{
   if(IsTesterMode()) return;
   int h = FileOpen(GetStateFileName(), FILE_READ | FILE_BIN);
   if(h == INVALID_HANDLE) return;

   int ver = FileReadInteger(h, INT_VALUE);
   if(ver != 12 && ver != 13) { FileClose(h); return; }

   g_master_power_enabled      = (FileReadInteger(h, INT_VALUE) != 0);
   g_notif_open                = (FileReadInteger(h, INT_VALUE) != 0);
   g_notif_sl                  = (FileReadInteger(h, INT_VALUE) != 0);
   g_notif_tp                  = (FileReadInteger(h, INT_VALUE) != 0);
   if(ver >= 13) g_notif_dd    = (FileReadInteger(h, INT_VALUE) != 0);
   g_next_rule_id              = MathMax(1, FileReadInteger(h, INT_VALUE));
   g_last_profit_cycle_balance = FileReadDouble(h);
   g_dd20_alert_sent           = (FileReadInteger(h, INT_VALUE) != 0);

   g_monthly.year                = FileReadInteger(h, INT_VALUE);
   g_monthly.month               = FileReadInteger(h, INT_VALUE);
   g_monthly.start_balance       = FileReadDouble(h);
   g_monthly.peak_equity         = FileReadDouble(h);
   g_monthly.max_eq_dd_money     = FileReadDouble(h);
   g_monthly.max_eq_dd_pct       = FileReadDouble(h);
   g_monthly.max_eq_dd_time      = (datetime)FileReadLong(h);
   g_monthly.total_cycles        = FileReadInteger(h, INT_VALUE);
   g_monthly.win_cycles          = FileReadInteger(h, INT_VALUE);
   g_monthly.loss_cycles         = FileReadInteger(h, INT_VALUE);
   g_monthly.be_cycles           = FileReadInteger(h, INT_VALUE);
   g_monthly.wave_wins[0]        = FileReadInteger(h, INT_VALUE);
   g_monthly.wave_wins[1]        = FileReadInteger(h, INT_VALUE);
   g_monthly.wave_wins[2]        = FileReadInteger(h, INT_VALUE);
   g_monthly.wave_wins[3]        = FileReadInteger(h, INT_VALUE);
   g_monthly.cur_cyc_win_streak  = FileReadInteger(h, INT_VALUE);
   g_monthly.cur_cyc_loss_streak = FileReadInteger(h, INT_VALUE);
   g_monthly.max_cyc_win_streak  = FileReadInteger(h, INT_VALUE);
   g_monthly.max_cyc_loss_streak = FileReadInteger(h, INT_VALUE);
   g_monthly.session_pause_count = FileReadInteger(h, INT_VALUE);
   g_monthly.dd20_alert_count    = FileReadInteger(h, INT_VALUE);

   int total = FileReadInteger(h, INT_VALUE);
   if(total < 0 || total > 100) { FileClose(h); return; }
   ArrayResize(g_rules, total);

   for(int i = 0; i < total; i++)
   {
      InitRuleRuntimeDefaults(g_rules[i]);
      g_rules[i].rule_id                  = FileReadInteger(h, INT_VALUE);
      if(g_rules[i].rule_id >= g_next_rule_id) g_next_rule_id = g_rules[i].rule_id + 1;
      g_rules[i].symbol                   = ReadBinString(h);
      g_rules[i].direction                = (ENUM_TRADE_DIRECTION)FileReadInteger(h, INT_VALUE);
      g_rules[i].timeframe                = (ENUM_TIMEFRAMES)FileReadInteger(h, INT_VALUE);
      g_rules[i].lot_mode                 = (ENUM_LOT_MODE)FileReadInteger(h, INT_VALUE);
      g_rules[i].lot_value                = FileReadDouble(h);
      g_rules[i].sl_mode                  = (ENUM_SL_MODE)FileReadInteger(h, INT_VALUE);
      g_rules[i].sl_value                 = FileReadDouble(h);
      g_rules[i].sl_target_buy            = ReadBinString(h);
      g_rules[i].sl_target_sell           = ReadBinString(h);
      g_rules[i].tp_mode                  = (ENUM_TP_MODE)FileReadInteger(h, INT_VALUE);
      g_rules[i].risk_reward_ratio        = FileReadDouble(h);
      g_rules[i].tp_target_buy            = ReadBinString(h);
      g_rules[i].tp_target_sell           = ReadBinString(h);
      g_rules[i].sig_smc_poi              = (FileReadInteger(h, INT_VALUE) != 0);
      g_rules[i].sig_news                 = (FileReadInteger(h, INT_VALUE) != 0);
      g_rules[i].combo_sig_smc            = (FileReadInteger(h, INT_VALUE) != 0);
      g_rules[i].combo_sig_news           = (FileReadInteger(h, INT_VALUE) != 0);
      g_rules[i].signal_mode              = (ENUM_SIGNAL_MODE)FileReadInteger(h, INT_VALUE);
      g_rules[i].martingale_mult          = FileReadDouble(h);
      g_rules[i].entry_split              = FileReadInteger(h, INT_VALUE);
      g_rules[i].runner_no_tp             = (FileReadInteger(h, INT_VALUE) != 0);
      g_rules[i].max_loss                 = FileReadInteger(h, INT_VALUE);
      g_rules[i].continuation_mode        = (FileReadInteger(h, INT_VALUE) != 0);
      g_rules[i].enable_be_guard          = (FileReadInteger(h, INT_VALUE) != 0);
      g_rules[i].enable_trail_tp          = (FileReadInteger(h, INT_VALUE) != 0);
      g_rules[i].enable_rt_trail_tp       = (FileReadInteger(h, INT_VALUE) != 0);
      g_rules[i].trail_ext_pct            = FileReadDouble(h);
      g_rules[i].trail_relvol             = FileReadDouble(h);
      g_rules[i].delay_tf_pct             = FileReadInteger(h, INT_VALUE);
      g_rules[i].delay_is_tf_close        = (FileReadInteger(h, INT_VALUE) != 0);
      g_rules[i].start_guard_mode         = (ENUM_START_GUARD_MODE)FileReadInteger(h, INT_VALUE);
      g_rules[i].start_guard_hour         = FileReadInteger(h, INT_VALUE);
      g_rules[i].start_guard_min          = FileReadInteger(h, INT_VALUE);
      g_rules[i].start_guard_sec          = FileReadInteger(h, INT_VALUE);
      g_rules[i].enable_tick_filter       = (FileReadInteger(h, INT_VALUE) != 0);
      g_rules[i].tick_window_sec          = FileReadInteger(h, INT_VALUE);
      g_rules[i].tick_imb_ratio           = FileReadDouble(h);
      g_rules[i].tick_vol_mult            = FileReadDouble(h);
      g_rules[i].tick_speed_mult          = FileReadDouble(h);
      g_rules[i].tick_min_burst           = FileReadInteger(h, INT_VALUE);
      g_rules[i].tick_flow_logic          = FileReadInteger(h, INT_VALUE);
      g_rules[i].min_sl_spread_mult       = FileReadDouble(h);
      g_rules[i].max_spread_pips          = FileReadDouble(h);
      g_rules[i].max_loss_cooldown_bars   = FileReadInteger(h, INT_VALUE);
      g_rules[i].cycle_loss_limit         = FileReadInteger(h, INT_VALUE);
      g_rules[i].use_anti_chop            = (FileReadInteger(h, INT_VALUE) != 0);
      g_rules[i].min_adx                  = FileReadDouble(h);
      g_rules[i].min_atr_ratio            = FileReadDouble(h);
      g_rules[i].mart_primary_rr          = FileReadDouble(h);
      g_rules[i].enable_profit_reentry    = (FileReadInteger(h, INT_VALUE) != 0);
      g_rules[i].reentry_use_trend        = (FileReadInteger(h, INT_VALUE) != 0);
      g_rules[i].reentry_max_ext_atr      = FileReadDouble(h);
      g_rules[i].reentry_runner_clr       = FileReadDouble(h);
      g_rules[i].be_decay_bars            = FileReadInteger(h, INT_VALUE);
      g_rules[i].be_kill_switch           = (FileReadInteger(h, INT_VALUE) != 0);
      g_rules[i].runner_rr_mult           = FileReadDouble(h);
      g_rules[i].runner_lock1_trig        = FileReadDouble(h);
      g_rules[i].runner_lock1_sl          = FileReadDouble(h);
      g_rules[i].runner_lock2_trig        = FileReadDouble(h);
      g_rules[i].runner_lock2_sl          = FileReadDouble(h);
      g_rules[i].bull_price_filter        = ReadBinString(h);
      g_rules[i].bear_price_filter        = ReadBinString(h);
      g_rules[i].max_orders               = FileReadInteger(h, INT_VALUE);
      g_rules[i].orders_opened_count      = FileReadInteger(h, INT_VALUE);
      g_rules[i].active                   = (FileReadInteger(h, INT_VALUE) != 0);
      g_rules[i].cycle_active             = (FileReadInteger(h, INT_VALUE) != 0);
      g_rules[i].cycle_step               = FileReadInteger(h, INT_VALUE);
      g_rules[i].consecutive_losses       = FileReadInteger(h, INT_VALUE);
      g_rules[i].cycle_loss_money         = FileReadDouble(h);
      g_rules[i].wave_dir                 = (ENUM_POSITION_TYPE)FileReadInteger(h, INT_VALUE);
      g_rules[i].wave_open_price          = FileReadDouble(h);
      g_rules[i].wave_sl_price            = FileReadDouble(h);
      g_rules[i].wave_tp1_price           = FileReadDouble(h);
      g_rules[i].wave_tp1_dist            = FileReadDouble(h);
      g_rules[i].wave_base_risk_money     = FileReadDouble(h);
      g_rules[i].wave_base_lot            = FileReadDouble(h);
      g_rules[i].max_loss_cooldown_until  = (datetime)FileReadLong(h);
      g_rules[i].last_cycle_won           = (FileReadInteger(h, INT_VALUE) != 0);
      g_rules[i].last_win_dir             = (ENUM_POSITION_TYPE)FileReadInteger(h, INT_VALUE);
      g_rules[i].consecutive_cycle_losses = FileReadInteger(h, INT_VALUE);
      g_rules[i].session_pause_until      = (datetime)FileReadLong(h);
      g_rules[i].session_pause_label      = ReadBinString(h);
      g_rules[i].wave_signal_name         = ReadBinString(h);
      g_rules[i].wave_loss_counted        = (FileReadInteger(h, INT_VALUE) != 0);
      for(int sg = 0; sg < 2; sg++)
      {
         g_rules[i].sig_consec_losses[sg] = FileReadInteger(h, INT_VALUE);
         g_rules[i].sig_pause_until[sg]   = (datetime)FileReadLong(h);
         g_rules[i].sig_pause_label[sg]   = ReadBinString(h);
      }
      SymbolSelect(g_rules[i].symbol, true);
   }
   FileClose(h);
}

//+------------------------------------------------------------------+
//| UI PRIMITIVES                                                    |
//+------------------------------------------------------------------+
void CreateRect(const string name, const int x, const int y, const int w, const int h, const color bg, const color border)
{
   string n = g_prefix + name;
   if(ObjectFind(0, n) < 0)
   {
      ObjectCreate(0, n, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, n, OBJPROP_BACK, false);
   }
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_COLOR, border);
   ObjectSetInteger(0, n, OBJPROP_BORDER_TYPE, BORDER_FLAT);
}

void CreateLabel(const string name, const int x, const int y, const string text, const color clr, const int fsize = 8, const bool bold = false)
{
   string n = g_prefix + name;
   if(ObjectFind(0, n) < 0)
   {
      ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, n, OBJPROP_BACK, false);
   }
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetString(0,  n, OBJPROP_TEXT, text);
   ObjectSetInteger(0, n, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, fsize);
   ObjectSetString(0,  n, OBJPROP_FONT, bold ? "Segoe UI Bold" : "Segoe UI");
}

void CreateButton(const string name, const int x, const int y, const int w, const int h, const string text,
                  const color bg, const color txt_clr, const color border)
{
   string n = g_prefix + name;
   if(ObjectFind(0, n) < 0)
   {
      ObjectCreate(0, n, OBJ_BUTTON, 0, 0, 0);
      ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, n, OBJPROP_BACK, false);
   }
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
   ObjectSetString(0,  n, OBJPROP_TEXT, text);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_COLOR, txt_clr);
   ObjectSetInteger(0, n, OBJPROP_BORDER_COLOR, border);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 8);
   ObjectSetString(0,  n, OBJPROP_FONT, "Segoe UI Bold");
}

void CreateEdit(const string name, const int x, const int y, const int w, const int h, const string text, const color bg, const color txt_clr)
{
   string n = g_prefix + name;
   if(ObjectFind(0, n) < 0)
   {
      ObjectCreate(0, n, OBJ_EDIT, 0, 0, 0);
      ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, n, OBJPROP_READONLY, false);
      ObjectSetInteger(0, n, OBJPROP_ALIGN, ALIGN_CENTER);
      ObjectSetString(0,  n, OBJPROP_FONT, "Segoe UI Semibold");
      ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 8);
   }
   ObjectSetString(0,  n, OBJPROP_TEXT, text);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_COLOR, txt_clr);
   ObjectSetInteger(0, n, OBJPROP_BORDER_COLOR, CLR_BORDER_HARD);
}

void DestroyDashboardUI()
{
   ObjectsDeleteAll(0, g_prefix);
}

void ResetFormDefaults()
{
   g_form_sym           = _Symbol;
   g_form_direction     = InpTradeDirection;
   g_form_tf            = InpTimeframe;
   g_form_lot_mode      = InpLotMode;
   g_form_lot_val       = GetDefaultLotValueForMode(InpLotMode);
   g_form_sl_mode       = InpDefaultSLMode;
   g_form_sl_val        = InpDefaultSLVal;
   g_form_sl_tgt_b      = "";
   g_form_sl_tgt_s      = "";
   g_form_tp_mode       = InpDefaultTPMode;
   g_form_rr            = InpRiskRewardRatio;
   g_form_tp_tgt_b      = "";
   g_form_tp_tgt_s      = "";
   g_form_sig_smc       = InpAnySigSMC;
   g_form_sig_news      = InpAnySigNews;
   g_form_combo_smc     = InpComboSigSMC;
   g_form_combo_news    = InpComboSigNews;
   g_form_sig_mode      = InpDefaultSigMode;
   g_form_mart_mult     = InpMartingaleMult;
   g_form_entry_split   = InpEntrySplit;
   g_form_runner_no_tp  = InpRunnerNoTP;
   g_form_max_loss      = InpMaxLoss;
   g_form_continuation  = InpContinuationMode;
   g_form_be_guard      = InpEnableBEGuard;
   g_form_decay_bars    = InpDecayBars;
   g_form_kill_switch   = InpEnableKillSwitch;
   g_form_runner_rr     = InpRunnerRRMult;
   g_form_rn_lk1_trig   = InpRunnerLock1Trig;
   g_form_rn_lk1_sl     = InpRunnerLock1SL;
   g_form_rn_lk2_trig   = InpRunnerLock2Trig;
   g_form_rn_lk2_sl     = InpRunnerLock2SL;
   g_form_trail_tp      = InpEnableTrailTP;
   g_form_rt_trail_tp   = InpEnableRTTrailTP;
   g_form_ext_pct       = InpTrailExtRemPct;
   g_form_relvol        = InpRelVolThreshold;
   g_form_delay_pct     = InpDelayTFPct;
   g_form_delay_close   = InpDelayIsTfClose;
   g_form_sg_mode       = InpStartGuardMode;
   g_form_sg_hour       = InpStartGuardHour;
   g_form_sg_min        = InpStartGuardMin;
   g_form_sg_sec        = InpStartGuardSec;
   g_form_tick_on       = InpEnableTickFilter;
   g_form_tick_win      = InpTickWindowSec;
   g_form_tick_imb      = InpTickImbRatio;
   g_form_tick_vol      = InpTickVolMult;
   g_form_tick_spd      = InpTickSpeedMult;
   g_form_tick_burst    = InpTickMinBurst;
   g_form_min_sl_spd    = InpMinSLSpreadMult;
   g_form_max_spd_pips  = InpMaxSpreadPips;
   g_form_ml_cd_bars    = InpMaxLossCooldownBars;
   g_form_tf_logic      = (int)InpTickFlowLogic;
   g_form_cyc_loss_lim  = InpCycleLossLimit;
   g_form_anti_chop     = InpUseAntiChop;
   g_form_min_adx       = InpMinADX;
   g_form_min_atr_rat   = InpMinATRRatio;
   g_form_mart_tp_mult  = InpMartPrimaryRRMult;
   g_form_profit_reentry= InpEnableProfitReentry;
   g_form_reentry_smart = InpReentryUseTrend;
   g_form_reentry_ext   = InpReentryMaxExtATR;
   g_form_reentry_clr   = InpReentryRunnerClr;
   g_form_bmax          = InpDefaultBuyBound;
   g_form_smin          = InpDefaultSellBound;
   g_form_max_orders    = InpMaxOrders;
}

void LoadRuleIntoForm(const int idx)
{
   if(idx < 0 || idx >= ArraySize(g_rules)) return;
   g_editing_rule_idx   = idx;
   g_form_sym           = g_rules[idx].symbol;
   g_form_direction     = g_rules[idx].direction;
   g_form_tf            = g_rules[idx].timeframe;
   g_form_lot_mode      = g_rules[idx].lot_mode;
   g_form_lot_val       = g_rules[idx].lot_value;
   g_form_sl_mode       = g_rules[idx].sl_mode;
   g_form_sl_val        = g_rules[idx].sl_value;
   g_form_sl_tgt_b      = g_rules[idx].sl_target_buy;
   g_form_sl_tgt_s      = g_rules[idx].sl_target_sell;
   g_form_tp_mode       = g_rules[idx].tp_mode;
   g_form_rr            = g_rules[idx].risk_reward_ratio;
   g_form_tp_tgt_b      = g_rules[idx].tp_target_buy;
   g_form_tp_tgt_s      = g_rules[idx].tp_target_sell;
   g_form_sig_smc       = g_rules[idx].sig_smc_poi;
   g_form_sig_news      = g_rules[idx].sig_news;
   g_form_combo_smc     = g_rules[idx].combo_sig_smc;
   g_form_combo_news    = g_rules[idx].combo_sig_news;
   g_form_sig_mode      = g_rules[idx].signal_mode;
   g_form_mart_mult     = g_rules[idx].martingale_mult;
   g_form_entry_split   = g_rules[idx].entry_split;
   g_form_runner_no_tp  = g_rules[idx].runner_no_tp;
   g_form_max_loss      = g_rules[idx].max_loss;
   g_form_continuation  = g_rules[idx].continuation_mode;
   g_form_be_guard      = g_rules[idx].enable_be_guard;
   g_form_decay_bars    = g_rules[idx].be_decay_bars;
   g_form_kill_switch   = g_rules[idx].be_kill_switch;
   g_form_runner_rr     = g_rules[idx].runner_rr_mult;
   g_form_rn_lk1_trig   = g_rules[idx].runner_lock1_trig;
   g_form_rn_lk1_sl     = g_rules[idx].runner_lock1_sl;
   g_form_rn_lk2_trig   = g_rules[idx].runner_lock2_trig;
   g_form_rn_lk2_sl     = g_rules[idx].runner_lock2_sl;
   g_form_trail_tp      = g_rules[idx].enable_trail_tp;
   g_form_rt_trail_tp   = g_rules[idx].enable_rt_trail_tp;
   g_form_ext_pct       = g_rules[idx].trail_ext_pct;
   g_form_relvol        = g_rules[idx].trail_relvol;
   g_form_delay_pct     = g_rules[idx].delay_tf_pct;
   g_form_delay_close   = g_rules[idx].delay_is_tf_close;
   g_form_sg_mode       = g_rules[idx].start_guard_mode;
   g_form_sg_hour       = g_rules[idx].start_guard_hour;
   g_form_sg_min        = g_rules[idx].start_guard_min;
   g_form_sg_sec        = g_rules[idx].start_guard_sec;
   g_form_tick_on       = g_rules[idx].enable_tick_filter;
   g_form_tick_win      = g_rules[idx].tick_window_sec;
   g_form_tick_imb      = g_rules[idx].tick_imb_ratio;
   g_form_tick_vol      = g_rules[idx].tick_vol_mult;
   g_form_tick_spd      = g_rules[idx].tick_speed_mult;
   g_form_tick_burst    = g_rules[idx].tick_min_burst;
   g_form_min_sl_spd    = g_rules[idx].min_sl_spread_mult;
   g_form_max_spd_pips  = g_rules[idx].max_spread_pips;
   g_form_ml_cd_bars    = g_rules[idx].max_loss_cooldown_bars;
   g_form_tf_logic      = g_rules[idx].tick_flow_logic;
   g_form_cyc_loss_lim  = g_rules[idx].cycle_loss_limit;
   g_form_anti_chop     = g_rules[idx].use_anti_chop;
   g_form_min_adx       = g_rules[idx].min_adx;
   g_form_min_atr_rat   = g_rules[idx].min_atr_ratio;
   g_form_mart_tp_mult  = g_rules[idx].mart_primary_rr;
   g_form_profit_reentry= g_rules[idx].enable_profit_reentry;
   g_form_reentry_smart = g_rules[idx].reentry_use_trend;
   g_form_reentry_ext   = g_rules[idx].reentry_max_ext_atr;
   g_form_reentry_clr   = g_rules[idx].reentry_runner_clr;
   g_form_bmax          = g_rules[idx].bull_price_filter;
   g_form_smin          = g_rules[idx].bear_price_filter;
   g_form_max_orders    = g_rules[idx].max_orders;
}

string GetEditTextSafe(const string name, const string fallback)
{
   string n = g_prefix + name;
   if(ObjectFind(0, n) < 0) return fallback;
   return ObjectGetString(0, n, OBJPROP_TEXT);
}

void CaptureFormInputs()
{
   string sym_raw = GetEditTextSafe("INP_SYM", g_form_sym);
   if(sym_raw != "") g_form_sym = FindExactOrMarketWatchSymbol(sym_raw);

   if(g_form_sl_mode == SL_MODE_TARGET)
   {
      g_form_sl_tgt_b = GetEditTextSafe("INP_SL_TGT_B", g_form_sl_tgt_b);
      g_form_sl_tgt_s = GetEditTextSafe("INP_SL_TGT_S", g_form_sl_tgt_s);
   }
   else
   {
      double v = ParseDoubleClean(GetEditTextSafe("INP_SL_VAL", FormatFloatClean(g_form_sl_val, 1)));
      if(v > 0.0) g_form_sl_val = v;
   }

   if(g_form_tp_mode == TP_MODE_TARGET)
   {
      g_form_tp_tgt_b = GetEditTextSafe("INP_TP_TGT_B", g_form_tp_tgt_b);
      g_form_tp_tgt_s = GetEditTextSafe("INP_TP_TGT_S", g_form_tp_tgt_s);
   }
   else
   {
      double rr = ParseDoubleClean(GetEditTextSafe("INP_RR", FormatFloatClean(g_form_rr, 2)));
      if(rr > 0.0) g_form_rr = rr;
   }

   int tf_m = (int)StringToInteger(GetEditTextSafe("INP_TF", IntegerToString(TimeframeToMinutes(g_form_tf))));
   if(tf_m > 0) g_form_tf = MinutesToTimeframe(tf_m);

   string max_s = GetEditTextSafe("INP_MAX_ORD", (g_form_max_orders <= 0 ? "UNL" : IntegerToString(g_form_max_orders)));
   StringToUpper(max_s);
   g_form_max_orders = (max_s == "UNL" || max_s == "" || StringToInteger(max_s) <= 0) ? 0 : (int)StringToInteger(max_s);

   double lv = ParseDoubleClean(GetEditTextSafe("INP_LOT", FormatFloatClean(g_form_lot_val, 2)));
   if(lv > 0.0) g_form_lot_val = lv;

   double mm = ParseDoubleClean(GetEditTextSafe("INP_MART", FormatFloatClean(g_form_mart_mult, 2)));
   if(mm >= 1.0) g_form_mart_mult = mm;

   int sp = (int)StringToInteger(GetEditTextSafe("INP_SPLIT", IntegerToString(g_form_entry_split)));
   if(sp >= 1 && sp <= 16) g_form_entry_split = sp;

   int ml = (int)StringToInteger(GetEditTextSafe("INP_MAXLOSS", IntegerToString(g_form_max_loss)));
   if(ml >= 1 && ml <= 20) g_form_max_loss = ml;

   if(!g_form_delay_close)
   {
      int dp = (int)StringToInteger(GetEditTextSafe("INP_DELAY_PCT", IntegerToString(g_form_delay_pct)));
      g_form_delay_pct = MathMax(0, MathMin(99, dp));
   }

   if(g_form_sg_mode == START_GUARD_TIMER)
   {
      g_form_sg_min = (int)StringToInteger(GetEditTextSafe("INP_SG_MIN", IntegerToString(g_form_sg_min)));
      g_form_sg_sec = (int)StringToInteger(GetEditTextSafe("INP_SG_SEC", IntegerToString(g_form_sg_sec)));
      NormalizeTimerMinSec(g_form_sg_min, g_form_sg_sec);
   }
   else
   {
      g_form_sg_hour = (int)StringToInteger(GetEditTextSafe("INP_SG_HOUR", IntegerToString(g_form_sg_hour)));
      g_form_sg_min  = (int)StringToInteger(GetEditTextSafe("INP_SG_MIN",  IntegerToString(g_form_sg_min)));
      g_form_sg_sec  = (int)StringToInteger(GetEditTextSafe("INP_SG_SEC",  IntegerToString(g_form_sg_sec)));
      NormalizeWibClockHMS(g_form_sg_hour, g_form_sg_min, g_form_sg_sec);
   }

   int tw = (int)StringToInteger(GetEditTextSafe("INP_TICK_WIN", IntegerToString(g_form_tick_win)));
   if(tw >= 3 && tw <= 120) g_form_tick_win = tw;
   double ti = ParseDoubleClean(GetEditTextSafe("INP_TICK_IMB", FormatFloatClean(g_form_tick_imb, 2)));
   if(ti >= 1.0) g_form_tick_imb = ti;
   double tv = ParseDoubleClean(GetEditTextSafe("INP_TICK_VOL", FormatFloatClean(g_form_tick_vol, 2)));
   if(tv >= 1.0) g_form_tick_vol = tv;
   double ts = ParseDoubleClean(GetEditTextSafe("INP_TICK_SPD", FormatFloatClean(g_form_tick_spd, 2)));
   if(ts >= 1.0) g_form_tick_spd = ts;
   int tb = (int)StringToInteger(GetEditTextSafe("INP_TICK_BST", IntegerToString(g_form_tick_burst)));
   if(tb >= 1 && tb <= 500) g_form_tick_burst = tb;

   double msl = ParseDoubleClean(GetEditTextSafe("INP_MIN_SLSPD", FormatFloatClean(g_form_min_sl_spd, 1)));
   g_form_min_sl_spd = MathMax(0.0, msl);
   double msp = ParseDoubleClean(GetEditTextSafe("INP_MAX_SPD", FormatFloatClean(g_form_max_spd_pips, 1)));
   g_form_max_spd_pips = MathMax(0.0, msp);
   int mcd = (int)StringToInteger(GetEditTextSafe("INP_ML_CD", IntegerToString(g_form_ml_cd_bars)));
   g_form_ml_cd_bars = MathMax(0, MathMin(100, mcd));

   int db = (int)StringToInteger(GetEditTextSafe("INP_DECAY", IntegerToString(g_form_decay_bars)));
   g_form_decay_bars = MathMax(0, MathMin(100, db));
   double rn_rr = ParseDoubleClean(GetEditTextSafe("INP_RN_RR", FormatFloatClean(g_form_runner_rr, 2)));
   if(rn_rr >= 0.5 && rn_rr <= 20.0) g_form_runner_rr = rn_rr;
   double l1t = ParseDoubleClean(GetEditTextSafe("INP_LK1_TRG", FormatFloatClean(g_form_rn_lk1_trig, 2)));
   if(l1t >= 0.0) g_form_rn_lk1_trig = l1t;
   double l1s = ParseDoubleClean(GetEditTextSafe("INP_LK1_SL", FormatFloatClean(g_form_rn_lk1_sl, 2)));
   if(l1s >= 0.0) g_form_rn_lk1_sl = l1s;
   double l2t = ParseDoubleClean(GetEditTextSafe("INP_LK2_TRG", FormatFloatClean(g_form_rn_lk2_trig, 2)));
   if(l2t >= g_form_rn_lk1_trig) g_form_rn_lk2_trig = l2t;
   double l2s = ParseDoubleClean(GetEditTextSafe("INP_LK2_SL", FormatFloatClean(g_form_rn_lk2_sl, 2)));
   if(l2s >= g_form_rn_lk1_sl) g_form_rn_lk2_sl = l2s;

   double ep = ParseDoubleClean(GetEditTextSafe("INP_EXT_PCT", FormatFloatClean(g_form_ext_pct, 0)));
   if(ep >= 5.0 && ep <= 80.0) g_form_ext_pct = ep;
   double rv = ParseDoubleClean(GetEditTextSafe("INP_RELVOL", FormatFloatClean(g_form_relvol, 2)));
   if(rv >= 1.0) g_form_relvol = rv;
   int cl = (int)StringToInteger(GetEditTextSafe("INP_CYC_LIM", IntegerToString(g_form_cyc_loss_lim)));
   if(cl >= 1 && cl <= 20) g_form_cyc_loss_lim = cl;

   double madx = ParseDoubleClean(GetEditTextSafe("INP_MIN_ADX", FormatFloatClean(g_form_min_adx, 1)));
   if(madx >= 0.0 && madx <= 100.0) g_form_min_adx = madx;
   double arat = ParseDoubleClean(GetEditTextSafe("INP_ATR_RAT", FormatFloatClean(g_form_min_atr_rat, 2)));
   if(arat >= 0.1 && arat <= 3.0) g_form_min_atr_rat = arat;
   double mt = ParseDoubleClean(GetEditTextSafe("INP_MART_TP", FormatFloatClean(g_form_mart_tp_mult, 2)));
   if(mt >= 0.5 && mt <= 2.0) g_form_mart_tp_mult = mt;

   double re_ext = ParseDoubleClean(GetEditTextSafe("INP_RE_EXT", FormatFloatClean(g_form_reentry_ext, 1)));
   if(re_ext >= 0.2 && re_ext <= 10.0) g_form_reentry_ext = re_ext;
   double re_clr = ParseDoubleClean(GetEditTextSafe("INP_RE_CLR", FormatFloatClean(g_form_reentry_clr, 2)));
   if(re_clr >= 0.0 && re_clr <= 5.0) g_form_reentry_clr = re_clr;

   g_form_bmax = GetEditTextSafe("INP_BULL_MAX", g_form_bmax);
   g_form_smin = GetEditTextSafe("INP_BEAR_MIN", g_form_smin);
}

//+------------------------------------------------------------------+
//| INTERACTIVE DASHBOARD UI                                         |
//+------------------------------------------------------------------+
void CreateDashboardUI()
{
   DestroyDashboardUI();

   int root_x = 20, root_y = 20;
   int win_w  = 1080, win_h = 664;

   CreateRect("WIN_BG",  root_x, root_y, win_w, win_h, CLR_PANEL_BG, CLR_BORDER_HARD);
   CreateRect("WIN_TOP", root_x, root_y, win_w, 36,    CLR_CARD_BG,  CLR_BORDER_HARD);
   CreateLabel("WIN_TITLE", root_x + 14, root_y + 9, "STOP-REVERSE EXPV2 TRADER", CLR_GOLD_NEON, 10, true);
   CreateLabel("WIN_TAG",   root_x + 214, root_y + 11, "[SMC+NEWS | DYN STOP | BST ALL]", CLR_CYAN_NEON, 8, true);

   // 4 Separate Push Notification Checkboxes right in top bar (Default ALL ON)
   CreateLabel("LBL_NOTIF_TOP", root_x + 498, root_y + 11, "PUSH:", CLR_TEXT_MED, 8, true);
   CreateButton("BTN_NOTIF_OPEN", root_x + 538, root_y + 8, 80, 20, g_notif_open ? "[x] OPEN" : "[ ] OPEN",
                g_notif_open ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG, g_notif_open ? CLR_CYAN_NEON : CLR_TEXT_MED, g_notif_open ? CLR_CYAN_NEON : CLR_BORDER_HARD);
   CreateButton("BTN_NOTIF_SL",   root_x + 622, root_y + 8, 104, 20, g_notif_sl ? "[x] SL (MAX)" : "[ ] SL (MAX)",
                g_notif_sl ? CLR_POWER_OFF_BG : CLR_PANEL_BG, g_notif_sl ? CLR_BEAR_NEON : CLR_TEXT_MED, g_notif_sl ? CLR_BEAR_NEON : CLR_BORDER_HARD);
   CreateButton("BTN_NOTIF_TP",   root_x + 730, root_y + 8, 120, 20, g_notif_tp ? "[x] TP (MONEY)" : "[ ] TP (MONEY)",
                g_notif_tp ? CLR_POWER_ON_BG : CLR_PANEL_BG, g_notif_tp ? CLR_BULL_NEON : CLR_TEXT_MED, g_notif_tp ? CLR_BULL_NEON : CLR_BORDER_HARD);
   CreateButton("BTN_NOTIF_DD",   root_x + 854, root_y + 8, 98, 20, g_notif_dd ? "[x] DD 20%" : "[ ] DD 20%",
                g_notif_dd ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG, g_notif_dd ? CLR_GOLD_NEON : CLR_TEXT_MED, g_notif_dd ? CLR_GOLD_NEON : CLR_BORDER_HARD);

   CreateButton("BTN_TOGGLE_MASTER", root_x + win_w - 116, root_y + 6, 102, 24,
                g_master_power_enabled ? "ALL ACTIVE" : "ALL PAUSED",
                g_master_power_enabled ? CLR_POWER_ON_BG : CLR_POWER_OFF_BG,
                g_master_power_enabled ? CLR_BULL_NEON : CLR_BEAR_NEON,
                g_master_power_enabled ? CLR_BULL_NEON : CLR_BEAR_NEON);

   int upper_y = root_y + 44;
   int form_w  = 570;
   int card_h  = 316;
   int prev_x  = root_x + form_w + 22;
   int prev_w  = win_w - form_w - 36;

   // --- 1A. LEFT FORM DECK ---
   CreateRect("CARD_FORM", root_x + 14, upper_y, form_w, card_h, CLR_CARD_BG, CLR_BORDER_HARD);
   CreateLabel("LBL_FORM_HDR", root_x + 22, upper_y + 5,
               (g_editing_rule_idx >= 0 ? StringFormat("EDIT RULE #%d CONFIGURATION", g_editing_rule_idx + 1) : "ADD STOP-REVERSE RULE"),
               (g_editing_rule_idx >= 0 ? CLR_GOLD_NEON : CLR_CYAN_NEON), 9, true);

   // Categorized Form Pagination Tabs
   int tab_y = upper_y + 24;
   CreateButton("BTN_TAB_0", root_x + 22,  tab_y, 128, 20, "1. TRADE & SIG",
                (g_form_tab == 0 ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG), (g_form_tab == 0 ? CLR_GOLD_NEON : CLR_TEXT_MED), (g_form_tab == 0 ? CLR_GOLD_NEON : CLR_BORDER_HARD));
   CreateButton("BTN_TAB_1", root_x + 154, tab_y, 128, 20, "2. MART & BE",
                (g_form_tab == 1 ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG), (g_form_tab == 1 ? CLR_GOLD_NEON : CLR_TEXT_MED), (g_form_tab == 1 ? CLR_GOLD_NEON : CLR_BORDER_HARD));
   CreateButton("BTN_TAB_2", root_x + 286, tab_y, 128, 20, "3. FILTERS",
                (g_form_tab == 2 ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG), (g_form_tab == 2 ? CLR_GOLD_NEON : CLR_TEXT_MED), (g_form_tab == 2 ? CLR_GOLD_NEON : CLR_BORDER_HARD));
   CreateButton("BTN_TAB_3", root_x + 418, tab_y, 138, 20, "4. PINGPONG & RE",
                (g_form_tab == 3 ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG), (g_form_tab == 3 ? CLR_GOLD_NEON : CLR_TEXT_MED), (g_form_tab == 3 ? CLR_GOLD_NEON : CLR_BORDER_HARD));

   int ry = upper_y + 54;
   string cur = AccountCurrencySafe();

   if(g_form_tab == 0)
   {
   // Row A: Symbol & Direction
   ry = upper_y + 54;
   CreateLabel("LBL_SYM", root_x + 22, ry + 3, "SYMBOL:", CLR_TEXT_PURE, 8, true);
   CreateEdit("INP_SYM",  root_x + 84, ry, 86, 20, g_form_sym, CLR_CANVAS_BG, CLR_CYAN_NEON);
   CreateButton("BTN_DIR_BOTH", root_x + 178, ry, 114, 20, "BUY & SELL",
                (g_form_direction == TRADE_DIR_BOTH ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG),
                (g_form_direction == TRADE_DIR_BOTH ? CLR_CYAN_NEON : CLR_TEXT_MED),
                (g_form_direction == TRADE_DIR_BOTH ? CLR_CYAN_NEON : CLR_BORDER_HARD));
   CreateButton("BTN_DIR_BUY",  root_x + 298, ry, 114, 20, "BUY ONLY",
                (g_form_direction == TRADE_DIR_BUY ? CLR_POWER_ON_BG : CLR_PANEL_BG),
                (g_form_direction == TRADE_DIR_BUY ? CLR_BULL_NEON : CLR_TEXT_MED),
                (g_form_direction == TRADE_DIR_BUY ? CLR_BULL_NEON : CLR_BORDER_HARD));
   CreateButton("BTN_DIR_SELL", root_x + 418, ry, 114, 20, "SELL ONLY",
                (g_form_direction == TRADE_DIR_SELL ? CLR_POWER_OFF_BG : CLR_PANEL_BG),
                (g_form_direction == TRADE_DIR_SELL ? CLR_BEAR_NEON : CLR_TEXT_MED),
                (g_form_direction == TRADE_DIR_SELL ? CLR_BEAR_NEON : CLR_BORDER_HARD));

   // Row B: Signals & Mode — ONLY Full Strategies: SMC+POI & NEWS (High Impact) + Shared Confirmation Engine
   ry = upper_y + 82;
   CreateLabel("LBL_SIGS", root_x + 22, ry + 3, "SIGNALS:", CLR_TEXT_PURE, 8, true);
   if(g_form_sig_mode == SIGNAL_MODE_COMBO)
   {
      CreateButton("BTN_CSIG_SMC",   root_x + 84,  ry, 126, 20, g_form_combo_smc  ? "[x] SMC+POI+HA" : "[ ] SMC+POI+HA",
                   g_form_combo_smc  ? CLR_POWER_ON_BG   : CLR_PANEL_BG, g_form_combo_smc  ? CLR_CYAN_NEON : CLR_TEXT_MED, g_form_combo_smc  ? CLR_CYAN_NEON : CLR_BORDER_HARD);
      CreateButton("BTN_CSIG_NEWS",  root_x + 216, ry, 134, 20, g_form_combo_news ? "[x] NEWS(HI)+HA" : "[ ] NEWS(HI)+HA",
                   g_form_combo_news ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG, g_form_combo_news ? CLR_GOLD_NEON : CLR_TEXT_MED, g_form_combo_news ? CLR_GOLD_NEON : CLR_BORDER_HARD);
      CreateButton("BTN_SIG_MODE",   root_x + 468, ry, 92, 20, "MODE: COMBO", CLR_TAB_ACTIVE_BG, CLR_GOLD_NEON, CLR_GOLD_NEON);
   }
   else
   {
      CreateButton("BTN_SIG_SMC",   root_x + 84,  ry, 126, 20, g_form_sig_smc  ? "[x] SMC+POI"    : "[ ] SMC+POI",
                   g_form_sig_smc  ? CLR_POWER_ON_BG   : CLR_PANEL_BG, g_form_sig_smc  ? CLR_CYAN_NEON : CLR_TEXT_MED, g_form_sig_smc  ? CLR_CYAN_NEON : CLR_BORDER_HARD);
      CreateButton("BTN_SIG_NEWS",  root_x + 216, ry, 134, 20, g_form_sig_news ? "[x] NEWS (HIGH)" : "[ ] NEWS (HIGH)",
                   g_form_sig_news ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG, g_form_sig_news ? CLR_GOLD_NEON : CLR_TEXT_MED, g_form_sig_news ? CLR_GOLD_NEON : CLR_BORDER_HARD);
      CreateButton("BTN_SIG_MODE",  root_x + 468, ry, 92, 20, "MODE: ANY", CLR_PANEL_BG, CLR_CYAN_NEON, CLR_CYAN_NEON);
   }

   // Row C: SL Mode (ATR% 100% default / CURRENT TR / RANGE / TARGET)
   ry = upper_y + 110;
   CreateLabel("LBL_SL", root_x + 22, ry + 3, "SL MODE:", CLR_TEXT_PURE, 8, true);
   string sl_lbl = (g_form_sl_mode == SL_MODE_CURR_TR    ? "SL: CURR TR"
                  : (g_form_sl_mode == SL_MODE_RANGE      ? "SL: RANGE"
                  : (g_form_sl_mode == SL_MODE_TARGET     ? "SL: TARGET"
                  : (g_form_sl_mode == SL_MODE_M5_ATR     ? "SL: M5 ATR"
                  : (g_form_sl_mode == SL_MODE_2BAR_RANGE ? "SL: 2BAR RNG" : "SL: ATR%")))));
   color  sl_clr = (g_form_sl_mode == SL_MODE_CURR_TR || g_form_sl_mode == SL_MODE_TARGET) ? CLR_BULL_NEON
                  : ((g_form_sl_mode == SL_MODE_RANGE || g_form_sl_mode == SL_MODE_2BAR_RANGE) ? CLR_GOLD_NEON : CLR_CYAN_NEON);
   CreateButton("BTN_SL_MODE", root_x + 84, ry, 92, 20, sl_lbl, CLR_CANVAS_BG, sl_clr, CLR_BORDER_HARD);
   if(g_form_sl_mode == SL_MODE_TARGET)
   {
      CreateLabel("LBL_SL_TB", root_x + 180, ry + 3, "BUY SL:", CLR_BULL_NEON, 7, true);
      CreateEdit("INP_SL_TGT_B", root_x + 228, ry, 84, 20, g_form_sl_tgt_b, CLR_CANVAS_BG, CLR_TEXT_PURE);
      CreateLabel("LBL_SL_TS", root_x + 320, ry + 3, "SELL SL:", CLR_BEAR_NEON, 7, true);
      CreateEdit("INP_SL_TGT_S", root_x + 372, ry, 84, 20, g_form_sl_tgt_s, CLR_CANVAS_BG, CLR_TEXT_PURE);
   }
   else
   {
      string sl_ulbl = (g_form_sl_mode == SL_MODE_RANGE      ? "PIPS:"
                      : (g_form_sl_mode == SL_MODE_CURR_TR    ? "% TR:"
                      : (g_form_sl_mode == SL_MODE_M5_ATR     ? "% M5A:"
                      : (g_form_sl_mode == SL_MODE_2BAR_RANGE ? "% 2BR:" : "% ATR:"))));
      string sl_hint = (g_form_sl_mode == SL_MODE_RANGE      ? "Smart Pip Engine"
                      : (g_form_sl_mode == SL_MODE_CURR_TR    ? "Max(TR Bar0, Bar1) Rule TF (def 100%)"
                      : (g_form_sl_mode == SL_MODE_M5_ATR     ? "ATR(14) Fixed M5 (def 100%)"
                      : (g_form_sl_mode == SL_MODE_2BAR_RANGE ? "Range(Bar0) + Range(Bar1) (def 100%)"
                      : "Rule TF ATR (M1=M1, def 100%)"))));
      CreateLabel("LBL_SL_V", root_x + 182, ry + 3, sl_ulbl, CLR_TEXT_MED, 7, true);
      CreateEdit("INP_SL_VAL", root_x + 226, ry, 54, 20, FormatFloatClean(g_form_sl_val, 1), CLR_CANVAS_BG, sl_clr);
      CreateLabel("LBL_SL_H", root_x + 288, ry + 3, sl_hint, CLR_TEXT_MED, 7, false);
   }

   // Row D: TP Mode (RR 1:1 default / TARGET), TF & Max Cycles
   ry = upper_y + 138;
   CreateLabel("LBL_TP", root_x + 22, ry + 3, "TP MODE:", CLR_TEXT_PURE, 8, true);
   CreateButton("BTN_TP_MODE", root_x + 84, ry, 90, 20, (g_form_tp_mode == TP_MODE_TARGET ? "TP: TARGET" : "TP: RR"),
                CLR_CANVAS_BG, (g_form_tp_mode == TP_MODE_TARGET ? CLR_BULL_NEON : CLR_CYAN_NEON), CLR_BORDER_HARD);
   if(g_form_tp_mode == TP_MODE_TARGET)
   {
      CreateLabel("LBL_TP_TB", root_x + 180, ry + 3, "B TP:", CLR_BULL_NEON, 7, true);
      CreateEdit("INP_TP_TGT_B", root_x + 212, ry, 68, 20, g_form_tp_tgt_b, CLR_CANVAS_BG, CLR_TEXT_PURE);
      CreateLabel("LBL_TP_TS", root_x + 286, ry + 3, "S TP:", CLR_BEAR_NEON, 7, true);
      CreateEdit("INP_TP_TGT_S", root_x + 318, ry, 68, 20, g_form_tp_tgt_s, CLR_CANVAS_BG, CLR_TEXT_PURE);
      CreateLabel("LBL_TF", root_x + 392, ry + 3, "TF:", CLR_TEXT_PURE, 8, true);
      CreateEdit("INP_TF", root_x + 414, ry, 34, 20, IntegerToString(TimeframeToMinutes(g_form_tf)), CLR_CANVAS_BG, CLR_CYAN_NEON);
      CreateLabel("LBL_MAX", root_x + 454, ry + 3, "MAX:", CLR_TEXT_PURE, 8, true);
      CreateEdit("INP_MAX_ORD", root_x + 488, ry, 36, 20, (g_form_max_orders <= 0 ? "UNL" : IntegerToString(g_form_max_orders)), CLR_CANVAS_BG, CLR_GOLD_NEON);
      CreateButton("BTN_MAX_ORD", root_x + 528, ry, 34, 20, (g_form_max_orders <= 0 ? "UNL" : IntegerToString(g_form_max_orders) + "x"), CLR_PANEL_BG, CLR_CYAN_NEON, CLR_BORDER_HARD);
   }
   else
   {
      CreateLabel("LBL_RR", root_x + 182, ry + 3, "RR:", CLR_TEXT_PURE, 8, true);
      CreateEdit("INP_RR", root_x + 206, ry, 50, 20, FormatFloatClean(g_form_rr, 2), CLR_CANVAS_BG, CLR_CYAN_NEON);
      CreateLabel("LBL_TF", root_x + 266, ry + 3, "TF(m):", CLR_TEXT_PURE, 8, true);
      CreateEdit("INP_TF", root_x + 308, ry, 40, 20, IntegerToString(TimeframeToMinutes(g_form_tf)), CLR_CANVAS_BG, CLR_CYAN_NEON);
      CreateLabel("LBL_MAX", root_x + 360, ry + 3, "MAX CYCLES:", CLR_TEXT_PURE, 8, true);
      CreateEdit("INP_MAX_ORD", root_x + 444, ry, 42, 20, (g_form_max_orders <= 0 ? "UNL" : IntegerToString(g_form_max_orders)), CLR_CANVAS_BG, CLR_GOLD_NEON);
      CreateButton("BTN_MAX_ORD", root_x + 490, ry, 42, 20, (g_form_max_orders <= 0 ? "UNL" : IntegerToString(g_form_max_orders) + "x"), CLR_PANEL_BG, CLR_CYAN_NEON, CLR_BORDER_HARD);
   }

   // Row E1: Risk Mode (% / Money / Fixed)
   ry = upper_y + 166;
   CreateLabel("LBL_RISK", root_x + 22, ry + 3, "RISK:", CLR_TEXT_PURE, 8, true);
   string lm_str = (g_form_lot_mode == LOT_RISK_PCT ? "% RISK" : (g_form_lot_mode == LOT_RISK_MONEY ? cur : "FIXED LOT"));
   color  lm_clr = (g_form_lot_mode == LOT_RISK_PCT ? CLR_GOLD_NEON : (g_form_lot_mode == LOT_RISK_MONEY ? CLR_BULL_NEON : CLR_CYAN_NEON));
   CreateButton("BTN_LOT_MODE", root_x + 84, ry, 86, 20, lm_str, CLR_CANVAS_BG, lm_clr, CLR_BORDER_HARD);
   CreateEdit("INP_LOT", root_x + 176, ry, 60, 20, FormatFloatClean(g_form_lot_val, 2), CLR_CANVAS_BG, CLR_TEXT_PURE);
   CreateLabel("LBL_RISKH", root_x + 244, ry + 3, "(% Balance / Money / Fixed Lot)", CLR_TEXT_MED, 7, false);
   }
   else if(g_form_tab == 1)
   {
   // Row E2: Continuation Mode & BE Guard
   ry = upper_y + 54;
   CreateLabel("LBL_GUARDS", root_x + 22, ry + 3, "GUARDS:", CLR_TEXT_PURE, 8, true);
   CreateButton("BTN_CONT", root_x + 84, ry, 150, 20, g_form_continuation ? "CONT: ON (SL>PROFIT)" : "CONT: OFF (SEQ)",
                g_form_continuation ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG, g_form_continuation ? CLR_GOLD_NEON : CLR_TEXT_MED,
                g_form_continuation ? CLR_GOLD_NEON : CLR_BORDER_HARD);
   CreateButton("BTN_BE_GUARD", root_x + 242, ry, 160, 20, g_form_be_guard ? "BE GUARD: ON (3-PIL)" : "BE GUARD: OFF",
                g_form_be_guard ? CLR_POWER_ON_BG : CLR_PANEL_BG, g_form_be_guard ? CLR_BULL_NEON : CLR_TEXT_MED,
                g_form_be_guard ? CLR_BULL_NEON : CLR_BORDER_HARD);

   // Row F: Martingale Mult, Entry Split, Runner No TP Toggle, Max Loss
   ry = upper_y + 82;
   CreateLabel("LBL_MART", root_x + 22, ry + 3, "MART x:", CLR_GOLD_NEON, 8, true);
   CreateEdit("INP_MART", root_x + 84, ry, 42, 20, FormatFloatClean(g_form_mart_mult, 1), CLR_CANVAS_BG, CLR_GOLD_NEON);
   CreateLabel("LBL_SPLIT", root_x + 134, ry + 3, "SPLIT:", CLR_TEXT_PURE, 8, true);
   CreateEdit("INP_SPLIT", root_x + 174, ry, 34, 20, IntegerToString(g_form_entry_split), CLR_CANVAS_BG, CLR_CYAN_NEON);
   CreateButton("BTN_RUNNER_NOTP", root_x + 216, ry, 156, 20,
                g_form_runner_no_tp ? "RUNNER 1/3: NO TP" : ("RUNNER 1/3: " + FormatFloatClean(g_form_runner_rr, 1) + "xRR"),
                g_form_runner_no_tp ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG, g_form_runner_no_tp ? CLR_GOLD_NEON : CLR_CYAN_NEON,
                g_form_runner_no_tp ? CLR_GOLD_NEON : CLR_BORDER_HARD);
   CreateLabel("LBL_MAXL", root_x + 382, ry + 3, "MAX LOSS:", CLR_BEAR_NEON, 8, true);
   CreateEdit("INP_MAXLOSS", root_x + 454, ry, 36, 20, IntegerToString(g_form_max_loss), CLR_CANVAS_BG, CLR_BEAR_NEON);
   CreateLabel("LBL_MAXL_U", root_x + 494, ry + 3, "x", CLR_TEXT_MED, 8, false);

   // Row I3: BE Guard Details (Decay Bars, Kill-Switch) & Stepped Runner Lock + Runner RR
   ry = upper_y + 110;
   CreateLabel("LBL_BERUN", root_x + 22, ry + 3, "BE/RUN:", CLR_BULL_NEON, 8, true);
   CreateLabel("LBL_DEC", root_x + 84, ry + 3, "DCY:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_DECAY", root_x + 112, ry, 26, 20, IntegerToString(g_form_decay_bars), CLR_CANVAS_BG, CLR_CYAN_NEON);
   CreateButton("BTN_KILLSW", root_x + 142, ry, 70, 20, g_form_kill_switch ? "KILLSW:ON" : "KILLSW:OFF",
                g_form_kill_switch ? CLR_POWER_ON_BG : CLR_PANEL_BG, g_form_kill_switch ? CLR_BULL_NEON : CLR_TEXT_MED,
                g_form_kill_switch ? CLR_BULL_NEON : CLR_BORDER_HARD);
   CreateLabel("LBL_LK1", root_x + 216, ry + 3, "LK1:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_LK1_TRG", root_x + 242, ry, 32, 20, FormatFloatClean(g_form_rn_lk1_trig, 1), CLR_CANVAS_BG, CLR_GOLD_NEON);
   CreateLabel("LBL_LK1A", root_x + 275, ry + 3, ">", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_LK1_SL",  root_x + 286, ry, 32, 20, FormatFloatClean(g_form_rn_lk1_sl, 1), CLR_CANVAS_BG, CLR_BULL_NEON);
   CreateLabel("LBL_LK2", root_x + 324, ry + 3, "LK2:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_LK2_TRG", root_x + 350, ry, 32, 20, FormatFloatClean(g_form_rn_lk2_trig, 1), CLR_CANVAS_BG, CLR_GOLD_NEON);
   CreateLabel("LBL_LK2A", root_x + 383, ry + 3, ">", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_LK2_SL",  root_x + 394, ry, 32, 20, FormatFloatClean(g_form_rn_lk2_sl, 1), CLR_CANVAS_BG, CLR_BULL_NEON);
   CreateLabel("LBL_RNRR", root_x + 432, ry + 3, "RNx:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_RN_RR", root_x + 460, ry, 36, 20, FormatFloatClean(g_form_runner_rr, 1), CLR_CANVAS_BG, CLR_CYAN_NEON);

   // Row I4: Trailing TP (RelVol + Additive Realtime Burst) + Cycle-Loss Session Pause Limit
   ry = upper_y + 138;
   CreateLabel("LBL_TRTP", root_x + 22, ry + 3, "TRAIL TP:", CLR_GOLD_NEON, 8, true);
   CreateButton("BTN_TRAIL_TP", root_x + 84, ry, 44, 20, g_form_trail_tp ? "ON" : "OFF",
                g_form_trail_tp ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG, g_form_trail_tp ? CLR_GOLD_NEON : CLR_TEXT_MED,
                g_form_trail_tp ? CLR_GOLD_NEON : CLR_BORDER_HARD);
   CreateButton("BTN_RT_TRAIL_TP", root_x + 132, ry, 62, 20, g_form_rt_trail_tp ? "RT: ON" : "RT: OFF",
                g_form_rt_trail_tp ? CLR_POWER_ON_BG : CLR_PANEL_BG, g_form_rt_trail_tp ? CLR_BULL_NEON : CLR_TEXT_MED,
                g_form_rt_trail_tp ? CLR_BULL_NEON : CLR_BORDER_HARD);
   CreateLabel("LBL_EXTP", root_x + 200, ry + 3, "EXT%:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_EXT_PCT", root_x + 234, ry, 34, 20, FormatFloatClean(g_form_ext_pct, 0), CLR_CANVAS_BG, CLR_GOLD_NEON);
   CreateLabel("LBL_RV", root_x + 274, ry + 3, "RV:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_RELVOL", root_x + 296, ry, 38, 20, FormatFloatClean(g_form_relvol, 2), CLR_CANVAS_BG, CLR_CYAN_NEON);
   CreateLabel("LBL_CYCL", root_x + 340, ry + 3, "CYC LIM:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_CYC_LIM", root_x + 392, ry, 30, 20, IntegerToString(g_form_cyc_loss_lim), CLR_CANVAS_BG, CLR_BEAR_NEON);
   CreateLabel("LBL_TRH", root_x + 428, ry + 3, "->SessPause", CLR_TEXT_MED, 7, false);
   }
   else if(g_form_tab == 2)
   {
   // Row G: Delay Mode (% TF Progress vs TF Close)
   ry = upper_y + 54;
   CreateLabel("LBL_DELAY", root_x + 22, ry + 3, "DELAY:", CLR_TEXT_PURE, 8, true);
   CreateButton("BTN_DELAY_MODE", root_x + 84, ry, 120, 20, g_form_delay_close ? "TF CLOSE" : "% TF PROGRESS",
                CLR_CANVAS_BG, g_form_delay_close ? CLR_GOLD_NEON : CLR_CYAN_NEON, CLR_BORDER_HARD);
   if(!g_form_delay_close)
   {
      CreateLabel("LBL_DPCT", root_x + 214, ry + 3, "% TF DELAY:", CLR_TEXT_MED, 7, true);
      CreateEdit("INP_DELAY_PCT", root_x + 284, ry, 42, 20, IntegerToString(g_form_delay_pct), CLR_CANVAS_BG, CLR_GOLD_NEON);
      CreateLabel("LBL_DHINT", root_x + 332, ry + 3, "% umur candle (0 = instan)", CLR_TEXT_MED, 7, false);
   }
   else
   {
      CreateLabel("LBL_DHINT", root_x + 214, ry + 3, "Hanya baca candle yang baru close (Bar 1)", CLR_TEXT_MED, 7, false);
   }

   // Row H: Start Guard (Timer vs WIB)
   ry = upper_y + 82;
   CreateLabel("LBL_SG", root_x + 22, ry + 3, "START:", CLR_TEXT_PURE, 8, true);
   CreateButton("BTN_SG_MODE", root_x + 84, ry, 78, 20, (g_form_sg_mode == START_GUARD_WIB ? "JAM WIB" : "TIMER"),
                CLR_CANVAS_BG, (g_form_sg_mode == START_GUARD_WIB ? CLR_GOLD_NEON : CLR_CYAN_NEON), CLR_BORDER_HARD);
   if(g_form_sg_mode == START_GUARD_TIMER)
   {
      NormalizeTimerMinSec(g_form_sg_min, g_form_sg_sec);
      CreateLabel("LBL_SGM", root_x + 170, ry + 3, "MIN:", CLR_TEXT_MED, 7, true);
      CreateEdit("INP_SG_MIN", root_x + 200, ry, 36, 20, StringFormat("%02d", g_form_sg_min), CLR_CANVAS_BG, CLR_CYAN_NEON);
      CreateLabel("LBL_SGS", root_x + 244, ry + 3, "SEC:", CLR_TEXT_MED, 7, true);
      CreateEdit("INP_SG_SEC", root_x + 274, ry, 36, 20, StringFormat("%02d", g_form_sg_sec), CLR_CANVAS_BG, CLR_GOLD_NEON);
      CreateLabel("LBL_SGH", root_x + 318, ry + 3, "Jeda awal setelah aktif/edit", CLR_TEXT_MED, 7, false);
   }
   else
   {
      NormalizeWibClockHMS(g_form_sg_hour, g_form_sg_min, g_form_sg_sec);
      CreateLabel("LBL_SGW", root_x + 170, ry + 3, "WIB:", CLR_GOLD_NEON, 7, true);
      CreateEdit("INP_SG_HOUR", root_x + 202, ry, 32, 20, StringFormat("%02d", g_form_sg_hour), CLR_CANVAS_BG, CLR_GOLD_NEON);
      CreateLabel("LBL_C1", root_x + 236, ry + 2, ":", CLR_TEXT_PURE, 9, true);
      CreateEdit("INP_SG_MIN",  root_x + 244, ry, 32, 20, StringFormat("%02d", g_form_sg_min),  CLR_CANVAS_BG, CLR_GOLD_NEON);
      CreateLabel("LBL_C2", root_x + 278, ry + 2, ":", CLR_TEXT_PURE, 9, true);
      CreateEdit("INP_SG_SEC",  root_x + 286, ry, 32, 20, StringFormat("%02d", g_form_sg_sec),  CLR_CANVAS_BG, CLR_GOLD_NEON);
      CreateLabel("LBL_SGH", root_x + 326, ry + 3, "Aktif mulai jam WIB (UTC+7)", CLR_TEXT_MED, 7, false);
   }

   // Row I: Point 8 Realtime Tick Orderflow Filter (1 Combined Unit, Toggleable in UI)
   ry = upper_y + 110;
   CreateLabel("LBL_TFILT", root_x + 22, ry + 3, "TICK FLOW:", CLR_TEXT_PURE, 8, true);
   CreateButton("BTN_TICK_ON", root_x + 84, ry, 44, 20, g_form_tick_on ? "ON" : "OFF",
                g_form_tick_on ? CLR_POWER_ON_BG : CLR_PANEL_BG, g_form_tick_on ? CLR_BULL_NEON : CLR_TEXT_MED,
                g_form_tick_on ? CLR_BULL_NEON : CLR_BORDER_HARD);
   CreateLabel("LBL_TW", root_x + 134, ry + 3, "W:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_TICK_WIN", root_x + 150, ry, 28, 20, IntegerToString(g_form_tick_win), CLR_CANVAS_BG, CLR_CYAN_NEON);
   CreateLabel("LBL_TI", root_x + 184, ry + 3, "IMB:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_TICK_IMB", root_x + 212, ry, 36, 20, FormatFloatClean(g_form_tick_imb, 2), CLR_CANVAS_BG, CLR_GOLD_NEON);
   CreateLabel("LBL_TV", root_x + 254, ry + 3, "VOL:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_TICK_VOL", root_x + 282, ry, 36, 20, FormatFloatClean(g_form_tick_vol, 2), CLR_CANVAS_BG, CLR_BULL_NEON);
   CreateLabel("LBL_TS", root_x + 324, ry + 3, "SPD:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_TICK_SPD", root_x + 352, ry, 36, 20, FormatFloatClean(g_form_tick_spd, 2), CLR_CANVAS_BG, CLR_CYAN_NEON);
   CreateLabel("LBL_TB", root_x + 394, ry + 3, "BST:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_TICK_BST", root_x + 422, ry, 28, 20, IntegerToString(g_form_tick_burst), CLR_CANVAS_BG, CLR_GOLD_NEON);
   string tf_lbl = "TF: BST2";
   color  tf_clr = CLR_BULL_NEON;
   if(g_form_tf_logic == TICK_FLOW_ALL)      { tf_lbl = "TF: BST ALL"; tf_clr = CLR_CYAN_NEON; }
   if(g_form_tf_logic == TICK_FLOW_ANY)      { tf_lbl = "TF: BST ANY"; tf_clr = CLR_GOLD_NEON; }
   if(g_form_tf_logic == TICK_FLOW_CALM_ALL) { tf_lbl = "TF: CLM ALL"; tf_clr = CLR_BULL_NEON; }
   if(g_form_tf_logic == TICK_FLOW_CALM_ANY) { tf_lbl = "TF: CLM ANY"; tf_clr = CLR_TEXT_PURE; }
   CreateButton("BTN_TF_LOGIC", root_x + 456, ry, 78, 20, tf_lbl,
                (g_form_tf_logic == TICK_FLOW_ALL) ? CLR_POWER_ON_BG : CLR_PANEL_BG, tf_clr, tf_clr);
   }
   else
   {
   // Row I2: Anti-Pingpong & Spread Safety Guards
   ry = upper_y + 54;
   CreateLabel("LBL_SAFE", root_x + 22, ry + 3, "SAFETY:", CLR_TEXT_PURE, 8, true);
   CreateLabel("LBL_SLSPD", root_x + 84, ry + 3, "MIN SL/SPD:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_MIN_SLSPD", root_x + 154, ry, 40, 20, FormatFloatClean(g_form_min_sl_spd, 1), CLR_CANVAS_BG, CLR_CYAN_NEON);
   CreateLabel("LBL_MAXSPD", root_x + 202, ry + 3, "MAX SPD(p):", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_MAX_SPD", root_x + 276, ry, 42, 20, FormatFloatClean(g_form_max_spd_pips, 1), CLR_CANVAS_BG, CLR_GOLD_NEON);
   CreateLabel("LBL_MLCD", root_x + 326, ry + 3, "MAXLOSS CD(b):", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_ML_CD", root_x + 422, ry, 38, 20, IntegerToString(g_form_ml_cd_bars), CLR_CANVAS_BG, CLR_BEAR_NEON);
   CreateLabel("LBL_SFH", root_x + 466, ry + 3, "(0 = Off)", CLR_TEXT_MED, 7, false);

   // Row I5: Anti-Pingpong & Chop Regime Tuning (ADX + ATR Ratio, Stop Buffer, Quick-Exit W1+ TP)
   ry = upper_y + 82;
   CreateLabel("LBL_APING", root_x + 22, ry + 3, "PINGPONG:", CLR_CYAN_NEON, 8, true);
   CreateButton("BTN_ANTI_CHOP", root_x + 84, ry, 74, 20, g_form_anti_chop ? "CHOP: ON" : "CHOP: OFF",
                g_form_anti_chop ? CLR_POWER_ON_BG : CLR_PANEL_BG, g_form_anti_chop ? CLR_BULL_NEON : CLR_TEXT_MED,
                g_form_anti_chop ? CLR_BULL_NEON : CLR_BORDER_HARD);
   CreateLabel("LBL_MADX", root_x + 162, ry + 3, "ADX:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_MIN_ADX", root_x + 190, ry, 34, 20, FormatFloatClean(g_form_min_adx, 1), CLR_CANVAS_BG, CLR_CYAN_NEON);
   CreateLabel("LBL_ATRR", root_x + 228, ry + 3, "RAT:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_ATR_RAT", root_x + 254, ry, 36, 20, FormatFloatClean(g_form_min_atr_rat, 2), CLR_CANVAS_BG, CLR_GOLD_NEON);
   CreateLabel("LBL_MTP", root_x + 296, ry + 3, "W1TP:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_MART_TP", root_x + 330, ry, 38, 20, FormatFloatClean(g_form_mart_tp_mult, 2), CLR_CANVAS_BG, CLR_CYAN_NEON);
   CreateLabel("LBL_APING_H", root_x + 374, ry + 3, "(Exact SL Stop: HC)", CLR_GOLD_NEON, 7, true);

   // Row I6: Profit Re-Entry & Smart Re-Entry Guard (v1 Parity: EMA20 + ADX + MaxExt + RunnerClr)
   ry = upper_y + 110;
   CreateLabel("LBL_RE", root_x + 22, ry + 3, "RE-ENTRY:", CLR_GOLD_NEON, 8, true);
   CreateButton("BTN_REENTRY", root_x + 84, ry, 64, 20, g_form_profit_reentry ? "RE: ON" : "RE: OFF",
                g_form_profit_reentry ? CLR_POWER_ON_BG : CLR_PANEL_BG, g_form_profit_reentry ? CLR_BULL_NEON : CLR_TEXT_MED,
                g_form_profit_reentry ? CLR_BULL_NEON : CLR_BORDER_HARD);
   CreateButton("BTN_SMART_RE", root_x + 152, ry, 86, 20, g_form_reentry_smart ? "SMART: ON" : "SMART: OFF",
                g_form_reentry_smart ? CLR_TAB_ACTIVE_BG : CLR_PANEL_BG, g_form_reentry_smart ? CLR_GOLD_NEON : CLR_TEXT_MED,
                g_form_reentry_smart ? CLR_GOLD_NEON : CLR_BORDER_HARD);
   CreateLabel("LBL_RE_EXT", root_x + 244, ry + 3, "EMA EXT:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_RE_EXT", root_x + 296, ry, 36, 20, FormatFloatClean(g_form_reentry_ext, 1), CLR_CANVAS_BG, CLR_CYAN_NEON);
   CreateLabel("LBL_RE_CLR", root_x + 338, ry + 3, "RN CLR:", CLR_TEXT_MED, 7, true);
   CreateEdit("INP_RE_CLR", root_x + 384, ry, 38, 20, FormatFloatClean(g_form_reentry_clr, 2), CLR_CANVAS_BG, CLR_GOLD_NEON);
   CreateLabel("LBL_RE_H", root_x + 428, ry + 3, "(xATR SameDir Win)", CLR_TEXT_MED, 7, false);

   // Row J: Price Bounds
   ry = upper_y + 138;
   CreateLabel("LBL_BMAX", root_x + 22, ry + 3, "BUY BOUND:", CLR_BULL_NEON, 8, true);
   CreateEdit("INP_BULL_MAX", root_x + 104, ry, 160, 20, g_form_bmax, CLR_CANVAS_BG, CLR_TEXT_PURE);
   CreateLabel("LBL_SMIN", root_x + 278, ry + 3, "SELL BOUND:", CLR_BEAR_NEON, 8, true);
   CreateEdit("INP_BEAR_MIN", root_x + 364, ry, 168, 20, g_form_smin, CLR_CANVAS_BG, CLR_TEXT_PURE);
   }

   CreateLabel("LBL_HINT_FLOW", root_x + 22, upper_y + 200,
               "*Multi-Rule Same-Symbol Independent | Dyn Stop SL/TP | Pure BE Neutral | Hardcode DD>=20%",
               CLR_TEXT_MED, 7, false);

   // Row K: Action Buttons
   int btn_y = upper_y + 224;
   if(g_editing_rule_idx >= 0)
   {
      CreateButton("BTN_SUBMIT_RULE", root_x + 22, btn_y, 310, 28, "UPDATE RULE #" + IntegerToString(g_editing_rule_idx + 1), CLR_TAB_ACTIVE_BG, CLR_GOLD_NEON, CLR_GOLD_NEON);
      CreateButton("BTN_DEFAULT",     root_x + 340, btn_y, 100, 28, "DEFAULT", CLR_CARD_BG, CLR_CYAN_NEON, CLR_BORDER_HARD);
      CreateButton("BTN_CANCEL_EDIT", root_x + 448, btn_y, 100, 28, "CANCEL",  CLR_CARD_BG, CLR_TEXT_MED,  CLR_BORDER_HARD);
   }
   else
   {
      CreateButton("BTN_SUBMIT_RULE", root_x + 22, btn_y, 418, 28, "+ ADD EXP RULE", CLR_TAB_ACTIVE_BG, CLR_CYAN_NEON, CLR_CYAN_NEON);
      CreateButton("BTN_DEFAULT",     root_x + 448, btn_y, 100, 28, "DEFAULT", CLR_CARD_BG, CLR_CYAN_NEON, CLR_BORDER_HARD);
   }

   // Row L: Account Hedging Status Check & Diagnostics
   bool is_hedging = (AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
   string acc_note = is_hedging
                     ? StringFormat("Account: HEDGING OK | Magic: %I64u | Report: %s", InpMagicNumber, GetMonthlyReportFileName())
                     : "WARNING: Account NETTING terdeteksi! Split 2 Entri & Stop Reverse butuh akun HEDGING.";
   CreateLabel("LBL_ACC_STATUS", root_x + 22, upper_y + 264, acc_note, is_hedging ? CLR_BULL_NEON : CLR_BEAR_NEON, 8, true);
   CreateLabel("LBL_TICK_DIAG",  root_x + 22, upper_y + 286, "Last Tick Flow: " + g_last_tick_diag, CLR_TEXT_MED, 7, false);

   // --- 1B. RIGHT LIVE PREVIEW & MARTINGALE SIMULATOR ---
   CreateRect("CARD_SIM", prev_x, upper_y, prev_w, card_h, CLR_CANVAS_BG, CLR_BORDER_HARD);
   CreateRect("SIM_TOP",  prev_x, upper_y, prev_w, 24,     CLR_CARD_BG,   CLR_BORDER_HARD);
   CreateLabel("SIM_TITLE", prev_x + 10, upper_y + 5, "LIVE PREVIEW & MARTINGALE LADDER", CLR_CYAN_NEON, 8, true);
   CreateLabel("SIM_TAG",   prev_x + prev_w - 86, upper_y + 5, "[LIVE SIM]", CLR_GOLD_NEON, 8, true);

   // --- 2. BOTTOM RULES TABLE ---
   int table_y = upper_y + card_h + 8;
   int table_h = win_h - (table_y - root_y) - 14;
   CreateRect("CARD_TABLE", root_x + 14, table_y, win_w - 28, table_h, CLR_CANVAS_BG, CLR_BORDER_HARD);
   CreateRect("TH_BG",      root_x + 14, table_y, win_w - 28, 24,      CLR_CARD_BG,   CLR_BORDER_HARD);

   CreateLabel("TH_NO",    root_x + 22,  table_y + 5, "NO",       CLR_CYAN_NEON, 8, true);
   CreateLabel("TH_SYM",   root_x + 54,  table_y + 5, "SYMBOL",   CLR_CYAN_NEON, 8, true);
   CreateLabel("TH_DIR",   root_x + 142, table_y + 5, "DIR",      CLR_CYAN_NEON, 8, true);
   CreateLabel("TH_RISK",  root_x + 206, table_y + 5, "RISK",     CLR_CYAN_NEON, 8, true);
   CreateLabel("TH_SLTP",  root_x + 292, table_y + 5, "SL / TP",  CLR_CYAN_NEON, 8, true);
   CreateLabel("TH_TF",    root_x + 412, table_y + 5, "TF",       CLR_CYAN_NEON, 8, true);
   CreateLabel("TH_MART",  root_x + 452, table_y + 5, "MART/SPL", CLR_CYAN_NEON, 8, true);
   CreateLabel("TH_GUARD", root_x + 566, table_y + 5, "GUARDS",   CLR_CYAN_NEON, 8, true);
   CreateLabel("TH_CYCLE", root_x + 716, table_y + 5, "CYCLE/LOSS", CLR_CYAN_NEON, 8, true);
   CreateLabel("TH_STAT",  root_x + 846, table_y + 5, "STATUS",   CLR_CYAN_NEON, 8, true);
   CreateLabel("TH_ACT",   root_x + 936, table_y + 5, "ACTIONS",  CLR_CYAN_NEON, 8, true);

   UpdatePreviewTerminalBox();
   UpdateDashboardUI();
   ChartRedraw();
}

void UpdatePreviewTerminalBox()
{
   int prev_x = 20 + 570 + 22;
   int y      = 20 + 44 + 28;
   int lh     = 17;

   string sym = FindExactOrMarketWatchSymbol(g_form_sym);
   double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   double bid = SymbolInfoDouble(sym, SYMBOL_BID);
   double spread = MathMax(0.0, ask - bid);
   double pip_sz = MathMax(0.00001, GetSmartPipSize(sym));
   double atr100 = CalculateATR100(sym, g_form_tf, InpATRPeriod);
   double m5_atr = CalculateATR100(sym, PERIOD_M5, InpATRPeriod);
   double cur_tr = MathMax(GetTrueRange(sym, g_form_tf, 0), GetTrueRange(sym, g_form_tf, 1));
   double r2bar  = MathMax(0.0, iHigh(sym, g_form_tf, 0) - iLow(sym, g_form_tf, 0))
                 + MathMax(0.0, iHigh(sym, g_form_tf, 1) - iLow(sym, g_form_tf, 1));
   double sl_dist = (g_form_sl_mode == SL_MODE_RANGE)       ? (g_form_sl_val * pip_sz)
                  : ((g_form_sl_mode == SL_MODE_CURR_TR)    ? ((cur_tr > 0.0 ? cur_tr : atr100) * (g_form_sl_val / 100.0))
                  : ((g_form_sl_mode == SL_MODE_M5_ATR)     ? ((m5_atr > 0.0 ? m5_atr : atr100) * (g_form_sl_val / 100.0))
                  : ((g_form_sl_mode == SL_MODE_2BAR_RANGE) ? ((r2bar  > 0.0 ? r2bar  : atr100) * (g_form_sl_val / 100.0))
                  : (atr100 * (g_form_sl_val / 100.0)))));
   if(sl_dist <= 0.0) sl_dist = 10.0 * pip_sz;
   double base_risk_m = 0.0;
   double base_lot = CalculateLotSize(sym, g_form_lot_mode, g_form_lot_val, ask, ask - sl_dist, base_risk_m);
   string cur = AccountCurrencySafe();

   CreateLabel("SIM_L_1", prev_x + 12, y, StringFormat("Symbol: %s | TF: %s | ATR: %.1fp | M5A: %.1fp | Spd: %.1fp",
               sym, TimeframeToShortStr(g_form_tf), atr100 / pip_sz, m5_atr / pip_sz, spread / pip_sz), CLR_TEXT_PURE, 8, true);
   y += lh;
   string sl_mstr = (g_form_sl_mode == SL_MODE_ATR_PCT    ? FormatFloatClean(g_form_sl_val, 0) + "% ATR"
                   : (g_form_sl_mode == SL_MODE_CURR_TR    ? FormatFloatClean(g_form_sl_val, 0) + "% TR"
                   : (g_form_sl_mode == SL_MODE_M5_ATR     ? FormatFloatClean(g_form_sl_val, 0) + "% M5A"
                   : (g_form_sl_mode == SL_MODE_2BAR_RANGE ? FormatFloatClean(g_form_sl_val, 0) + "% 2BR"
                   : (g_form_sl_mode == SL_MODE_RANGE      ? FormatFloatClean(g_form_sl_val, 1) + "p" : "TARGET")))));
   CreateLabel("SIM_L_2", prev_x + 12, y, StringFormat("SL: %s (%.1fp) | TP: %s | Delay: %s",
               sl_mstr, sl_dist / pip_sz,
               (g_form_tp_mode == TP_MODE_RR ? FormatRR(g_form_rr) : "TARGET"),
               (g_form_delay_close ? "TF CLOSE" : IntegerToString(g_form_delay_pct) + "% TF")), CLR_CYAN_NEON, 8, false);
   y += lh;
   CreateLabel("SIM_L_3", prev_x + 12, y, StringFormat("Base Risk: %.2f %s | Base Lot: %.2f | Max Loss: %dx",
               base_risk_m, cur, base_lot, g_form_max_loss), CLR_GOLD_NEON, 8, true);
   y += lh + 2;

   CreateLabel("SIM_L_4", prev_x + 12, y, "--- STOP-ORDER MARTINGALE LADDER (PREVIEW) ---", CLR_TEXT_MED, 8, true);
   y += lh;

   int show_waves = MathMin(4, MathMax(1, g_form_max_loss));
   for(int w_clr = show_waves; w_clr < 4; w_clr++)
      ObjectDelete(0, g_prefix + "SIM_L_W" + IntegerToString(w_clr));
   double cum_risk = 0.0;
   double rr_eff = MathMax(0.1, g_form_rr);
   for(int w = 0; w < show_waves; w++)
   {
      double mult = MathPow(MathMax(1.0, g_form_mart_mult), (double)w);
      double w_risk = base_risk_m * mult;
      double w_lot  = NormalizeLotSize(sym, base_lot * mult);
      double prev_loss = cum_risk;
      cum_risk += w_risk;

      double prim_risk = (w == 0 || g_form_entry_split < 2) ? w_risk : (w_risk * (2.0 / 3.0));
      double w_rr_m    = (w == 0) ? 1.0 : MathMax(0.5, g_form_mart_tp_mult);
      double net_rec   = (prim_risk * rr_eff * w_rr_m) - prev_loss;
      string rec_tag   = (net_rec >= 0.0) ? StringFormat("Net +%.1f", net_rec) : StringFormat("Net %.1f!", net_rec);
      color  line_clr  = (net_rec < 0.0) ? CLR_BEAR_NEON : (w == 0 ? CLR_BULL_NEON : CLR_TEXT_PURE);

      string line = "";
      if(w == 0)
         line = StringFormat("W0 (1x): Lot %.2f | R:%.1f | %s", w_lot, w_risk, rec_tag);
      else
      {
         double p_lot = (g_form_entry_split >= 2) ? NormalizeLotSize(sym, w_lot * (2.0 / 3.0)) : w_lot;
         double r_lot = (g_form_entry_split >= 2) ? NormalizeLotSize(sym, MathMax(0.0, w_lot - p_lot)) : 0.0;
         string r_tp  = g_form_runner_no_tp ? "NoTP" : FormatRR(rr_eff * MathMax(0.5, g_form_runner_rr));
         line = StringFormat("W%d(%.0fx @%.2fx): %.2f+%.2f(%s) | %s", w, mult, w_rr_m, p_lot, r_lot, r_tp, rec_tag);
      }
      CreateLabel("SIM_L_W" + IntegerToString(w), prev_x + 12, y, line, line_clr, 8, false);
      y += lh;
   }

   y += 2;
   CreateLabel("SIM_L_CUM", prev_x + 12, y, StringFormat("Max Streak (%d losses): -%.2f %s -> Reset 1x | CD: %dm",
               g_form_max_loss, cum_risk, cur, g_form_ml_cd_bars), CLR_BEAR_NEON, 8, true);
   y += lh + 3;

   CreateLabel("SIM_L_G1", prev_x + 12, y, StringFormat("Continuation: %s | BE Guard: %s (Dcy:%db Kill:%s)",
               (g_form_continuation ? "ON (SL>Profit)" : "OFF (Seq)"),
               (g_form_be_guard ? "ON" : "OFF"), g_form_decay_bars, (g_form_kill_switch ? "ON" : "OFF")), CLR_CYAN_NEON, 8, false);
   y += lh;
   CreateLabel("SIM_L_G2", prev_x + 12, y, StringFormat("Tick Flow: %s | W:%ds Imb>=%.2f Vol>=%.2fx Spd>=%.2fx Bst>=%d",
               (g_form_tick_on ? "ON" : "OFF"), g_form_tick_win, g_form_tick_imb, g_form_tick_vol, g_form_tick_spd, g_form_tick_burst), CLR_GOLD_NEON, 8, false);
   y += lh;
   CreateLabel("SIM_L_G3", prev_x + 12, y, StringFormat("TrailTP: %s | RT-BurstTP: %s | CycLim: %dx | Push O:%s SL:%s TP:%s DD:%s",
               (g_form_trail_tp ? "ON" : "OFF"), (g_form_rt_trail_tp ? "ON" : "OFF"), g_form_cyc_loss_lim,
               (g_notif_open ? "Y" : "N"), (g_notif_sl ? "Y" : "N"), (g_notif_tp ? "Y" : "N"), (g_notif_dd ? "Y" : "N")), CLR_BULL_NEON, 8, false);
   y += lh;
   double cur_eq = AccountInfoDouble(ACCOUNT_EQUITY);
   double dd_ref = (g_last_profit_cycle_balance > 0.0) ? MathMax(0.0, ((g_last_profit_cycle_balance - cur_eq) / g_last_profit_cycle_balance) * 100.0) : 0.0;
   CreateLabel("SIM_L_G4", prev_x + 12, y, StringFormat("DD vs LastWin: %.2f%% (Alert >=20%%:%s) | Cycles: %d (W:%d L:%d BE:%d)",
               dd_ref, (g_notif_dd ? "ON" : "OFF"), g_monthly.total_cycles, g_monthly.win_cycles, g_monthly.loss_cycles, g_monthly.be_cycles),
               (dd_ref >= 15.0 ? CLR_BEAR_NEON : CLR_TEXT_MED), 8, false);
   y += lh;
   CreateLabel("SIM_L_G5", prev_x + 12, y, StringFormat("Rev: EXACT SL + DYN SL/TP + FAILSAFE | Quiet:%s/%s",
               (InpEnableQuietHours ? "FX-ON" : "FX-OFF"), (InpEnableCryptoQuietHours ? "CR-ON" : "CR-OFF")), CLR_CYAN_NEON, 7, false);
   y += lh;
   CreateLabel("SIM_L_G6", prev_x + 12, y, StringFormat("Runner Lock: %.1fx->%.1fx | %.1fx->%.1fx | ReEntry:%s Smart:%s Ext:%.1fx Clr:%.2fx",
               g_form_rn_lk1_trig, g_form_rn_lk1_sl, g_form_rn_lk2_trig, g_form_rn_lk2_sl,
               (g_form_profit_reentry ? "ON" : "OFF"), (g_form_reentry_smart ? "ON" : "OFF"),
               g_form_reentry_ext, g_form_reentry_clr), CLR_GOLD_NEON, 7, false);

   if(ObjectFind(0, g_prefix + "LBL_TICK_DIAG") >= 0)
      ObjectSetString(0, g_prefix + "LBL_TICK_DIAG", OBJPROP_TEXT, "Last Tick Flow: " + g_last_tick_diag);
}

void UpdateDashboardUI()
{
   ObjectsDeleteAll(0, g_prefix + "ROW_");
   ObjectsDeleteAll(0, g_prefix + "BTN_ROW_");
   ObjectsDeleteAll(0, g_prefix + "BTN_PAGE_");
   ObjectsDeleteAll(0, g_prefix + "LBL_PAGE");

   int root_x  = 20;
   int table_y = 20 + 44 + 316 + 8;
   int total   = ArraySize(g_rules);
   int max_pg  = (total > 0) ? ((total - 1) / g_rows_per_page) : 0;
   if(g_rules_page > max_pg) g_rules_page = max_pg;
   if(g_rules_page < 0)      g_rules_page = 0;

   int start_idx = g_rules_page * g_rows_per_page;
   int end_idx   = MathMin(total, start_idx + g_rows_per_page);
   string cur    = AccountCurrencySafe();

   for(int i = start_idx; i < end_idx; i++)
   {
      int row_slot = i - start_idx;
      int ry = table_y + 28 + (row_slot * 34);
      color row_bg = (i == g_editing_rule_idx) ? CLR_ROW_SELECTED : ((row_slot % 2 == 0) ? CLR_CARD_BG : CLR_CARD_ALT);
      CreateRect("ROW_BG_" + IntegerToString(i), root_x + 16, ry, 1048, 30, row_bg, CLR_BORDER_SOFT);

      string dir_s = (g_rules[i].direction == TRADE_DIR_BUY ? "BUY" : (g_rules[i].direction == TRADE_DIR_SELL ? "SELL" : "BOTH"));
      color  dir_c = (g_rules[i].direction == TRADE_DIR_BUY ? CLR_BULL_NEON : (g_rules[i].direction == TRADE_DIR_SELL ? CLR_BEAR_NEON : CLR_CYAN_NEON));

      string risk_s = (g_rules[i].lot_mode == LOT_RISK_PCT) ? (FormatFloatClean(g_rules[i].lot_value, 1) + "%")
                    : ((g_rules[i].lot_mode == LOT_RISK_MONEY) ? (FormatFloatClean(g_rules[i].lot_value, 1) + " " + cur)
                    : (FormatFloatClean(g_rules[i].lot_value, 2) + "L"));

      string sl_s = (g_rules[i].sl_mode == SL_MODE_ATR_PCT    ? (FormatFloatClean(g_rules[i].sl_value, 0) + "%A")
                  : (g_rules[i].sl_mode == SL_MODE_CURR_TR    ? (FormatFloatClean(g_rules[i].sl_value, 0) + "%TR")
                  : (g_rules[i].sl_mode == SL_MODE_M5_ATR     ? (FormatFloatClean(g_rules[i].sl_value, 0) + "%M5A")
                  : (g_rules[i].sl_mode == SL_MODE_2BAR_RANGE ? (FormatFloatClean(g_rules[i].sl_value, 0) + "%2BR")
                  : (g_rules[i].sl_mode == SL_MODE_RANGE      ? (FormatFloatClean(g_rules[i].sl_value, 0) + "p") : "TGT")))));
      string tp_s = (g_rules[i].tp_mode == TP_MODE_RR) ? FormatRR(g_rules[i].risk_reward_ratio) : "TGT";

      string mart_s = StringFormat("%.0fx / %d%s", g_rules[i].martingale_mult, g_rules[i].entry_split, (g_rules[i].runner_no_tp ? " NT" : ""));
      string grd_s  = StringFormat("%s%s%s%s%s", (g_rules[i].enable_tick_filter ? "TF " : ""),
                                   (g_rules[i].continuation_mode ? "CT " : ""), (g_rules[i].enable_be_guard ? "BE " : ""),
                                   (g_rules[i].enable_trail_tp ? "TP " : ""), (g_rules[i].enable_rt_trail_tp ? "RT" : ""));
      if(grd_s == "") grd_s = "-";
      string cyc_s  = StringFormat("W%d L:%d/%d C:%d", g_rules[i].cycle_step, g_rules[i].consecutive_losses, g_rules[i].max_loss, g_rules[i].consecutive_cycle_losses);
      if(g_rules[i].session_pause_until > TimeGMT())
         cyc_s = "WAIT " + g_rules[i].session_pause_label;
      else if(g_rules[i].max_loss_cooldown_until > TimeGMT())
      {
         int rem = (int)(g_rules[i].max_loss_cooldown_until - TimeGMT());
         cyc_s = StringFormat("CD %02d:%02d", rem / 60, rem % 60);
      }
      else if(g_rules[i].last_cycle_won && !g_rules[i].cycle_active)
         cyc_s = (g_rules[i].last_win_dir == POSITION_TYPE_BUY ? "RE:BUY" : "RE:SELL");

      color row_id_pal[6] = {CLR_CYAN_NEON, CLR_GOLD_NEON, CLR_BULL_NEON, clrViolet, clrCoral, clrDeepSkyBlue};
      color row_id_clr    = row_id_pal[i % 6];
      CreateLabel("ROW_NO_"    + IntegerToString(i), root_x + 22,  ry + 8, IntegerToString(i + 1), row_id_clr, 8, true);
      CreateLabel("ROW_SYM_"   + IntegerToString(i), root_x + 54,  ry + 8, g_rules[i].symbol, CLR_TEXT_PURE, 8, true);
      CreateLabel("ROW_DIR_"   + IntegerToString(i), root_x + 142, ry + 8, dir_s, dir_c, 8, true);
      CreateLabel("ROW_RISK_"  + IntegerToString(i), root_x + 206, ry + 8, risk_s, CLR_GOLD_NEON, 8, false);
      CreateLabel("ROW_SLTP_"  + IntegerToString(i), root_x + 292, ry + 8, sl_s + " / " + tp_s, CLR_TEXT_PURE, 8, false);
      CreateLabel("ROW_TF_"    + IntegerToString(i), root_x + 412, ry + 8, TimeframeToShortStr(g_rules[i].timeframe), CLR_CYAN_NEON, 8, true);
      CreateLabel("ROW_MART_"  + IntegerToString(i), root_x + 452, ry + 8, mart_s, CLR_GOLD_NEON, 8, false);
      CreateLabel("ROW_GRD_"   + IntegerToString(i), root_x + 566, ry + 8, grd_s, CLR_CYAN_NEON, 8, false);
      CreateLabel("ROW_CYC_"   + IntegerToString(i), root_x + 716, ry + 8, cyc_s, (g_rules[i].consecutive_losses > 0 ? CLR_BEAR_NEON : CLR_BULL_NEON), 8, true);

      CreateButton("BTN_ROW_STAT_" + IntegerToString(i), root_x + 840, ry + 4, 76, 22,
                   g_rules[i].active ? "ACTIVE" : "PAUSED",
                   g_rules[i].active ? CLR_POWER_ON_BG : CLR_POWER_OFF_BG,
                   g_rules[i].active ? CLR_BULL_NEON : CLR_BEAR_NEON,
                   g_rules[i].active ? CLR_BULL_NEON : CLR_BEAR_NEON);
      CreateButton("BTN_ROW_EDIT_" + IntegerToString(i), root_x + 924, ry + 4, 58, 22, "EDIT", CLR_PANEL_BG, CLR_GOLD_NEON, CLR_BORDER_HARD);
      CreateButton("BTN_ROW_DEL_"  + IntegerToString(i), root_x + 988, ry + 4, 34, 22, "X",    CLR_POWER_OFF_BG, CLR_BEAR_NEON, CLR_BEAR_NEON);
   }

   if(total > g_rows_per_page)
   {
      int pg_y = table_y + 236;
      CreateButton("BTN_PAGE_PREV", root_x + 420, pg_y, 70, 20, "< PREV", CLR_CARD_BG, CLR_CYAN_NEON, CLR_BORDER_HARD);
      CreateLabel("LBL_PAGE", root_x + 505, pg_y + 3, StringFormat("Page %d / %d", g_rules_page + 1, max_pg + 1), CLR_TEXT_PURE, 8, true);
      CreateButton("BTN_PAGE_NEXT", root_x + 595, pg_y, 70, 20, "NEXT >", CLR_CARD_BG, CLR_CYAN_NEON, CLR_BORDER_HARD);
   }
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| CHART EVENT HANDLER (FULL INTERACTIVE UI)                        |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id == CHARTEVENT_OBJECT_ENDEDIT)
   {
      if(StringFind(sparam, g_prefix) == 0)
      {
         CaptureFormInputs();
         UpdatePreviewTerminalBox();
         ChartRedraw();
      }
      return;
   }

   if(id != CHARTEVENT_OBJECT_CLICK) return;
   if(StringFind(sparam, g_prefix) != 0) return;

   string btn = StringSubstr(sparam, StringLen(g_prefix));
   ObjectSetInteger(0, sparam, OBJPROP_STATE, false);

   // Top Bar Toggles
   if(btn == "BTN_TOGGLE_MASTER")
   {
      g_master_power_enabled = !g_master_power_enabled;
      SyncRuleIdsAndSave();
      CreateDashboardUI();
      return;
   }
   if(btn == "BTN_NOTIF_OPEN") { CaptureFormInputs(); g_notif_open = !g_notif_open; SyncRuleIdsAndSave(); CreateDashboardUI(); return; }
   if(btn == "BTN_NOTIF_SL")   { CaptureFormInputs(); g_notif_sl   = !g_notif_sl;   SyncRuleIdsAndSave(); CreateDashboardUI(); return; }
   if(btn == "BTN_NOTIF_TP")   { CaptureFormInputs(); g_notif_tp   = !g_notif_tp;   SyncRuleIdsAndSave(); CreateDashboardUI(); return; }
   if(btn == "BTN_NOTIF_DD")   { CaptureFormInputs(); g_notif_dd   = !g_notif_dd;   SyncRuleIdsAndSave(); CreateDashboardUI(); return; }

   // Capture current text fields before any toggle rebuilds UI
   CaptureFormInputs();

   if(btn == "BTN_TAB_0") { g_form_tab = 0; CreateDashboardUI(); return; }
   if(btn == "BTN_TAB_1") { g_form_tab = 1; CreateDashboardUI(); return; }
   if(btn == "BTN_TAB_2") { g_form_tab = 2; CreateDashboardUI(); return; }
   if(btn == "BTN_TAB_3") { g_form_tab = 3; CreateDashboardUI(); return; }

   if(btn == "BTN_DIR_BOTH") { g_form_direction = TRADE_DIR_BOTH; CreateDashboardUI(); return; }
   if(btn == "BTN_DIR_BUY")  { g_form_direction = TRADE_DIR_BUY;  CreateDashboardUI(); return; }
   if(btn == "BTN_DIR_SELL") { g_form_direction = TRADE_DIR_SELL; CreateDashboardUI(); return; }

   if(btn == "BTN_SIG_SMC")    { g_form_sig_smc    = !g_form_sig_smc;    CreateDashboardUI(); return; }
   if(btn == "BTN_SIG_NEWS")   { g_form_sig_news   = !g_form_sig_news;   CreateDashboardUI(); return; }
   if(btn == "BTN_CSIG_SMC")   { g_form_combo_smc  = !g_form_combo_smc;  CreateDashboardUI(); return; }
   if(btn == "BTN_CSIG_NEWS")  { g_form_combo_news = !g_form_combo_news; CreateDashboardUI(); return; }
   if(btn == "BTN_SIG_MODE")
   {
      g_form_sig_mode = (g_form_sig_mode == SIGNAL_MODE_ANY) ? SIGNAL_MODE_COMBO : SIGNAL_MODE_ANY;
      CreateDashboardUI();
      return;
   }

   if(btn == "BTN_SL_MODE")
   {
      g_form_sl_mode = (ENUM_SL_MODE)(((int)g_form_sl_mode + 1) % 6);
      if(g_form_sl_mode != SL_MODE_RANGE && g_form_sl_mode != SL_MODE_TARGET && g_form_sl_val < 20.0) g_form_sl_val = 100.0;
      if(g_form_sl_mode == SL_MODE_RANGE && g_form_sl_val >= 80.0) g_form_sl_val = 15.0;
      CreateDashboardUI();
      return;
   }
   if(btn == "BTN_TP_MODE")
   {
      g_form_tp_mode = (g_form_tp_mode == TP_MODE_RR) ? TP_MODE_TARGET : TP_MODE_RR;
      CreateDashboardUI();
      return;
   }
   if(btn == "BTN_MAX_ORD")
   {
      g_form_max_orders = (g_form_max_orders <= 0) ? 1 : 0;
      CreateDashboardUI();
      return;
   }
   if(btn == "BTN_LOT_MODE")
   {
      g_form_lot_mode = (ENUM_LOT_MODE)(((int)g_form_lot_mode + 1) % 3);
      g_form_lot_val  = GetDefaultLotValueForMode(g_form_lot_mode);
      CreateDashboardUI();
      return;
   }
   if(btn == "BTN_CONT")        { g_form_continuation   = !g_form_continuation;   CreateDashboardUI(); return; }
   if(btn == "BTN_BE_GUARD")    { g_form_be_guard       = !g_form_be_guard;       CreateDashboardUI(); return; }
   if(btn == "BTN_KILLSW")      { g_form_kill_switch    = !g_form_kill_switch;    CreateDashboardUI(); return; }
   if(btn == "BTN_TRAIL_TP")    { g_form_trail_tp       = !g_form_trail_tp;       CreateDashboardUI(); return; }
   if(btn == "BTN_RT_TRAIL_TP") { g_form_rt_trail_tp    = !g_form_rt_trail_tp;    CreateDashboardUI(); return; }
   if(btn == "BTN_ANTI_CHOP")   { g_form_anti_chop      = !g_form_anti_chop;      CreateDashboardUI(); return; }
   if(btn == "BTN_TF_LOGIC")    { g_form_tf_logic = (g_form_tf_logic + 1) % 5;    CreateDashboardUI(); return; }
   if(btn == "BTN_REENTRY")     { g_form_profit_reentry = !g_form_profit_reentry; CreateDashboardUI(); return; }
   if(btn == "BTN_SMART_RE")    { g_form_reentry_smart  = !g_form_reentry_smart;  CreateDashboardUI(); return; }
   if(btn == "BTN_RUNNER_NOTP") { g_form_runner_no_tp   = !g_form_runner_no_tp;   CreateDashboardUI(); return; }
   if(btn == "BTN_DELAY_MODE")  { g_form_delay_close  = !g_form_delay_close;  CreateDashboardUI(); return; }
   if(btn == "BTN_SG_MODE")
   {
      g_form_sg_mode = (g_form_sg_mode == START_GUARD_TIMER) ? START_GUARD_WIB : START_GUARD_TIMER;
      CreateDashboardUI();
      return;
   }
   if(btn == "BTN_TICK_ON")     { g_form_tick_on      = !g_form_tick_on;      CreateDashboardUI(); return; }

   if(btn == "BTN_DEFAULT")
   {
      ResetFormDefaults();
      CreateDashboardUI();
      return;
   }
   if(btn == "BTN_CANCEL_EDIT")
   {
      g_editing_rule_idx = -1;
      CreateDashboardUI();
      return;
   }

   if(btn == "BTN_SUBMIT_RULE")
   {
      SRRule r_obj;
      r_obj.symbol             = FindExactOrMarketWatchSymbol(g_form_sym);
      r_obj.direction          = g_form_direction;
      r_obj.timeframe          = g_form_tf;
      r_obj.lot_mode           = g_form_lot_mode;
      r_obj.lot_value          = MathMax(0.01, g_form_lot_val);
      r_obj.sl_mode            = g_form_sl_mode;
      r_obj.sl_value           = MathMax(1.0, g_form_sl_val);
      r_obj.sl_target_buy      = g_form_sl_tgt_b;
      r_obj.sl_target_sell     = g_form_sl_tgt_s;
      r_obj.tp_mode            = g_form_tp_mode;
      r_obj.risk_reward_ratio  = MathMax(0.1, g_form_rr);
      r_obj.tp_target_buy      = g_form_tp_tgt_b;
      r_obj.tp_target_sell     = g_form_tp_tgt_s;
      r_obj.sig_smc_poi        = g_form_sig_smc;
      r_obj.sig_news           = g_form_sig_news;
      r_obj.combo_sig_smc      = g_form_combo_smc;
      r_obj.combo_sig_news     = g_form_combo_news;
      r_obj.signal_mode        = g_form_sig_mode;
      r_obj.martingale_mult    = MathMax(1.0, g_form_mart_mult);
      r_obj.entry_split        = MathMax(1, MathMin(16, g_form_entry_split));
      r_obj.runner_no_tp       = g_form_runner_no_tp;
      r_obj.max_loss           = MathMax(1, g_form_max_loss);
      r_obj.continuation_mode  = g_form_continuation;
      r_obj.enable_be_guard    = g_form_be_guard;
      r_obj.be_decay_bars      = MathMax(0, g_form_decay_bars);
      r_obj.be_kill_switch     = g_form_kill_switch;
      r_obj.runner_rr_mult     = MathMax(0.5, g_form_runner_rr);
      r_obj.runner_lock1_trig  = MathMax(0.0, g_form_rn_lk1_trig);
      r_obj.runner_lock1_sl    = MathMax(0.0, g_form_rn_lk1_sl);
      r_obj.runner_lock2_trig  = MathMax(r_obj.runner_lock1_trig, g_form_rn_lk2_trig);
      r_obj.runner_lock2_sl    = MathMax(r_obj.runner_lock1_sl, g_form_rn_lk2_sl);
      r_obj.enable_trail_tp    = g_form_trail_tp;
      r_obj.enable_rt_trail_tp = g_form_rt_trail_tp;
      r_obj.trail_ext_pct      = MathMax(5.0, MathMin(80.0, g_form_ext_pct));
      r_obj.trail_relvol       = MathMax(1.0, g_form_relvol);
      r_obj.delay_tf_pct       = MathMax(0, MathMin(99, g_form_delay_pct));
      r_obj.delay_is_tf_close  = g_form_delay_close;
      r_obj.start_guard_mode   = g_form_sg_mode;
      r_obj.start_guard_hour   = g_form_sg_hour;
      r_obj.start_guard_min    = g_form_sg_min;
      r_obj.start_guard_sec    = g_form_sg_sec;
      r_obj.enable_tick_filter = g_form_tick_on;
      r_obj.tick_window_sec    = MathMax(3, g_form_tick_win);
      r_obj.tick_imb_ratio     = MathMax(1.0, g_form_tick_imb);
      r_obj.tick_vol_mult      = MathMax(1.0, g_form_tick_vol);
      r_obj.tick_speed_mult    = MathMax(1.0, g_form_tick_spd);
      r_obj.tick_min_burst     = MathMax(1, g_form_tick_burst);
      r_obj.min_sl_spread_mult = MathMax(0.0, g_form_min_sl_spd);
      r_obj.max_spread_pips    = MathMax(0.0, g_form_max_spd_pips);
      r_obj.max_loss_cooldown_bars = MathMax(0, g_form_ml_cd_bars);
      r_obj.tick_flow_logic       = g_form_tf_logic;
      r_obj.cycle_loss_limit      = MathMax(1, g_form_cyc_loss_lim);
      r_obj.use_anti_chop         = g_form_anti_chop;
      r_obj.min_adx               = MathMax(0.0, g_form_min_adx);
      r_obj.min_atr_ratio         = MathMax(0.1, g_form_min_atr_rat);
      r_obj.mart_primary_rr       = MathMax(0.5, MathMin(2.0, g_form_mart_tp_mult));
      r_obj.enable_profit_reentry = g_form_profit_reentry;
      r_obj.reentry_use_trend     = g_form_reentry_smart;
      r_obj.reentry_max_ext_atr   = MathMax(0.2, g_form_reentry_ext);
      r_obj.reentry_runner_clr    = MathMax(0.0, g_form_reentry_clr);
      r_obj.bull_price_filter     = (g_form_bmax == "" ? "ALL" : g_form_bmax);
      r_obj.bear_price_filter     = (g_form_smin == "" ? "ALL" : g_form_smin);
      r_obj.max_orders            = g_form_max_orders;
      r_obj.orders_opened_count   = 0;
      r_obj.active                = true;
      InitRuleRuntimeDefaults(r_obj);
      ArmRuleStartGuard(r_obj);
      SymbolSelect(r_obj.symbol, true);

      // Multi-Rule Same-Symbol Validation: allow same symbol freely, reject ONLY if 100% identical to an existing rule!
      for(int dup = 0; dup < ArraySize(g_rules); dup++)
      {
         if(dup == g_editing_rule_idx) continue;
         if(AreRulesIdentical(g_rules[dup], r_obj))
         {
            string dup_msg = StringFormat("[DUPLICATE RULE] Rule %s identik 100%% dengan Rule #%d! Ubah minimal 1 parameter untuk menambahkan rule di simbol sama.",
                                          r_obj.symbol, dup + 1);
            Print(dup_msg);
            Alert(dup_msg);
            return;
         }
      }

      if(g_editing_rule_idx >= 0 && g_editing_rule_idx < ArraySize(g_rules))
      {
         int eidx = g_editing_rule_idx;
         r_obj.rule_id = g_rules[eidx].rule_id; // Keep immutable rule_id on edit
         if(g_rules[eidx].symbol == r_obj.symbol)
         {
            r_obj.last_cycle_won           = g_rules[eidx].last_cycle_won;
            r_obj.last_win_dir             = g_rules[eidx].last_win_dir;
            r_obj.consecutive_cycle_losses = g_rules[eidx].consecutive_cycle_losses;
            r_obj.session_pause_until      = g_rules[eidx].session_pause_until;
            r_obj.session_pause_label      = g_rules[eidx].session_pause_label;
            for(int sg = 0; sg < 2; sg++)
            {
               r_obj.sig_consec_losses[sg] = g_rules[eidx].sig_consec_losses[sg];
               r_obj.sig_pause_until[sg]   = g_rules[eidx].sig_pause_until[sg];
               r_obj.sig_pause_label[sg]   = g_rules[eidx].sig_pause_label[sg];
            }
            if(g_rules[eidx].cycle_active)
            {
               r_obj.cycle_active         = g_rules[eidx].cycle_active;
               r_obj.cycle_step           = g_rules[eidx].cycle_step;
               r_obj.consecutive_losses   = g_rules[eidx].consecutive_losses;
               r_obj.cycle_loss_money     = g_rules[eidx].cycle_loss_money;
               r_obj.wave_dir             = g_rules[eidx].wave_dir;
               r_obj.wave_open_price      = g_rules[eidx].wave_open_price;
               r_obj.wave_sl_price        = g_rules[eidx].wave_sl_price;
               r_obj.wave_tp1_price       = g_rules[eidx].wave_tp1_price;
               r_obj.wave_tp1_dist        = g_rules[eidx].wave_tp1_dist;
               r_obj.wave_base_risk_money = g_rules[eidx].wave_base_risk_money;
               r_obj.wave_base_lot        = g_rules[eidx].wave_base_lot;
               r_obj.wave_signal_name     = g_rules[eidx].wave_signal_name;
               r_obj.wave_pos_cnt         = g_rules[eidx].wave_pos_cnt;
               r_obj.wave_stop_placed     = g_rules[eidx].wave_stop_placed;
               r_obj.wave_loss_counted    = g_rules[eidx].wave_loss_counted;
               r_obj.wave_sl_closed_time  = g_rules[eidx].wave_sl_closed_time;
               r_obj.pending_stop_cnt     = g_rules[eidx].pending_stop_cnt;
               for(int k = 0; k < 16; k++)
               {
                  r_obj.wave_pos_tickets[k]       = g_rules[eidx].wave_pos_tickets[k];
                  r_obj.wave_pos_is_runner[k]     = g_rules[eidx].wave_pos_is_runner[k];
                  r_obj.pending_stop_tickets[k]   = g_rules[eidx].pending_stop_tickets[k];
                  r_obj.pending_stop_is_runner[k] = g_rules[eidx].pending_stop_is_runner[k];
               }
            }
         }
         g_rules[eidx] = r_obj;
         SyncBEGuardConfigForRule(eidx);
         g_editing_rule_idx = -1;
      }
      else
      {
         r_obj.rule_id = g_next_rule_id++;
         int sz = ArraySize(g_rules);
         ArrayResize(g_rules, sz + 1);
         g_rules[sz] = r_obj;
      }
      PrewarmStochAndBooks();
      SyncRuleIdsAndSave();
      CreateDashboardUI();
      return;
   }

   if(btn == "BTN_PAGE_PREV" && g_rules_page > 0) { g_rules_page--; UpdateDashboardUI(); return; }
   if(btn == "BTN_PAGE_NEXT")                     { g_rules_page++; UpdateDashboardUI(); return; }

   // Row Buttons: STATUS / EDIT / DELETE
   if(StringFind(btn, "BTN_ROW_STAT_") == 0)
   {
      int idx = (int)StringToInteger(StringSubstr(btn, 13));
      if(idx >= 0 && idx < ArraySize(g_rules))
      {
         g_rules[idx].active = !g_rules[idx].active;
         if(g_rules[idx].active)
         {
            // Manual PAUSED -> ACTIVE: clear pending stops, reset cycle, re-entry flag, session pause & cooldown
            CancelCyclePendingOrders(idx);
            ResetRuleCycle(idx);
            g_rules[idx].orders_opened_count      = 0;
            g_rules[idx].max_loss_cooldown_until  = 0;
            g_rules[idx].last_cycle_won           = false;
            g_rules[idx].consecutive_cycle_losses = 0;
            g_rules[idx].session_pause_until      = 0;
            g_rules[idx].session_pause_label      = "";
            for(int sg = 0; sg < 2; sg++)
            {
               g_rules[idx].sig_consec_losses[sg] = 0;
               g_rules[idx].sig_pause_until[sg]   = 0;
               g_rules[idx].sig_pause_label[sg]   = "";
            }
            ArmRuleStartGuard(g_rules[idx]);
            PrintFormat("[MANUAL RESET] Rule #%d %s re-activated -> pending stops cleared & cycle reset to W0 L:0/%d",
                        idx + 1, g_rules[idx].symbol, g_rules[idx].max_loss);
         }
         SyncRuleIdsAndSave();
         UpdateDashboardUI();
      }
      return;
   }
   if(StringFind(btn, "BTN_ROW_EDIT_") == 0)
   {
      int idx = (int)StringToInteger(StringSubstr(btn, 13));
      LoadRuleIntoForm(idx);
      CreateDashboardUI();
      return;
   }
   if(StringFind(btn, "BTN_ROW_DEL_") == 0)
   {
      int idx = (int)StringToInteger(StringSubstr(btn, 12));
      int total = ArraySize(g_rules);
      if(idx >= 0 && idx < total)
      {
         CancelCyclePendingOrders(idx);
         for(int k = idx; k < total - 1; k++) g_rules[k] = g_rules[k + 1];
         ArrayResize(g_rules, total - 1);
         if(g_editing_rule_idx == idx) g_editing_rule_idx = -1;
         else if(g_editing_rule_idx > idx) g_editing_rule_idx--;
         SyncRuleIdsAndSave();
         CreateDashboardUI();
      }
      return;
   }
}

//+------------------------------------------------------------------+
//| EXECUTE INITIAL WAVE ENTRY + IMMEDIATE OPPOSITE STOP ORDERS      |
//+------------------------------------------------------------------+
void ExecuteInitialEntry(const int r, const bool is_buy, const string sig_name,
                         const double sl_price, const double ask, const double bid,
                         const double spread, const int digits,
                         const double snap_imb = 0.0, const double snap_vol = 0.0, const double snap_spd = 0.0)
{
   string sym = g_rules[r].symbol;
   double entry_p = is_buy ? ask : bid;
   ENUM_POSITION_TYPE ptype = is_buy ? POSITION_TYPE_BUY : POSITION_TYPE_SELL;
   ENUM_ORDER_TYPE otype    = is_buy ? ORDER_TYPE_BUY    : ORDER_TYPE_SELL;

   double tp_p = ComputeTakeProfitPrice(sym, ptype, entry_p, sl_price, spread, digits,
                                        g_rules[r].tp_mode, g_rules[r].risk_reward_ratio,
                                        g_rules[r].tp_target_buy, g_rules[r].tp_target_sell, 1.0);
   double norm_sl = NormalizeDouble(sl_price, digits);
   double norm_tp = NormalizeDouble(tp_p, digits);
   if(MathAbs(entry_p - norm_sl) <= 0.0) return;

   double base_risk_m = 0.0;
   double base_lot = CalculateLotSize(sym, g_rules[r].lot_mode, g_rules[r].lot_value, entry_p, norm_sl, base_risk_m);

   bool has_open_before = (CountRuleOpenPositions(r) > 0);
   bool is_cont_detach  = (has_open_before && g_rules[r].cycle_active && AreRuleOpenPositionsSLInProfit(r));
   if(is_cont_detach)
   {
      CancelCyclePendingOrders(r);
      ResetRuleCycle(r);
   }

   // Opsi A (v1 Parity): If resuming after a streak where pending stop/failsafe didn't fill (< max_loss), apply current step multiplier
   int    start_step = g_rules[r].consecutive_losses;
   double mult_pow   = MathPow(MathMax(1.0, g_rules[r].martingale_mult), (double)start_step);
   double eff_risk_m = base_risk_m * mult_pow;
   double req_lot    = (g_rules[r].lot_mode == LOT_FIXED)
                       ? NormalizeLotSize(sym, base_lot * mult_pow)
                       : RiskMoneyToLot(sym, eff_risk_m, entry_p, norm_sl);

   bool is_reentry_sig = (StringFind(sig_name, "RE-ENTRY") == 0);
   bool is_cont_entry  = false;
   string p_role = "P1";
   if(is_reentry_sig)
      p_role = "P1[RE]";
   else if(has_open_before)
   {
      p_role = "P1[CONT]";
      is_cont_entry = true;
   }
   string sig_tag = SignalNameToCommentTag(sig_name);
   string cmt = StringFormat("SV2|R%d|W%d|%s|%s", g_rules[r].rule_id, start_step, p_role, sig_tag);
   double exec_lot = 0.0;
   ulong ord_tkt = 0, deal_tkt = 0;

   if(!SendOrderWithNoMoneyRetry(sym, otype, false, req_lot, entry_p, norm_sl, norm_tp, cmt, exec_lot, ord_tkt, deal_tkt))
   {
      PrintFormat("[ENTRY FAILED] Rule #%d (ID=%d) %s %s Err=%d (%s) Lot=%.2f",
                  r + 1, g_rules[r].rule_id, sym, (is_buy ? "BUY" : "SELL"), m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription(), req_lot);
      return;
   }
   if(deal_tkt > 0) MarkDealProcessed(deal_tkt);

   if(g_is_tester)
   {
      g_tdiag.entries_opened++;
      if(is_cont_entry) g_tdiag.entries_cont++;
      int sgrp_d = ResolveSignalGroupIndex(sig_name);
      if(sgrp_d >= 0 && sgrp_d < 2) g_tdiag.entries_by_sig[sgrp_d]++;
      else                          g_tdiag.entries_by_sig[2]++;
   }

   ulong pos_tkt = ResolvePositionTicket(ord_tkt, deal_tkt, sym);
   ulong final_tkt = (pos_tkt > 0) ? pos_tkt : ord_tkt;
   MarkTicketInRing(g_notified_open_pos, g_notified_open_head, final_tkt);
   double actual_open = entry_p;
   if(m_position.SelectByTicket(final_tkt)) actual_open = m_position.PriceOpen();
   double tp1_dist = (norm_tp > 0.0) ? MathAbs(norm_tp - actual_open) : MathAbs(actual_open - norm_sl);

   // Register active martingale cycle (at start_step from consecutive_losses)
   g_rules[r].cycle_active         = true;
   g_rules[r].cycle_step           = start_step;
   g_rules[r].wave_dir             = ptype;
   g_rules[r].wave_open_price      = actual_open;
   g_rules[r].wave_sl_price        = norm_sl;
   g_rules[r].wave_tp1_price       = norm_tp;
   g_rules[r].wave_tp1_dist        = tp1_dist;
   g_rules[r].wave_base_risk_money = base_risk_m;
   g_rules[r].wave_base_lot        = base_lot;
   g_rules[r].wave_signal_name     = sig_name;
   g_rules[r].wave_pos_tickets[0]  = final_tkt;
   g_rules[r].wave_pos_is_runner[0]= false;
   g_rules[r].wave_pos_cnt         = 1;
   g_rules[r].wave_stop_placed     = false;
   g_rules[r].wave_loss_counted    = false;
   g_rules[r].wave_sl_closed_time  = 0;

   // Pass initial entry burst snapshot (or rule default thresholds if opened without burst) for Realtime Trail TP!
   double eff_imb = (snap_imb > 0.0) ? snap_imb : g_rules[r].tick_imb_ratio;
   double eff_vol = (snap_vol > 0.0) ? snap_vol : g_rules[r].tick_vol_mult;
   double eff_spd = (snap_spd > 0.0) ? snap_spd : g_rules[r].tick_speed_mult;
   RegisterBETracking(final_tkt, r, sym, g_rules[r].timeframe, g_rules[r].enable_be_guard,
                      false, (norm_tp <= 0.0), actual_open, norm_tp, tp1_dist, sig_name,
                      eff_imb, eff_vol, eff_spd);

   string rsum = FormatRiskSummary(g_rules[r].lot_mode, g_rules[r].lot_value, eff_risk_m, exec_lot, mult_pow);
   string msg = StringFormat("[OPEN %s] %s #%I64u Rule #%d (ID=%d | %s) | Sig: %s | %s | Open: %.5f | SL: %.5f | TP: %s",
                             (is_buy ? "BUY" : "SELL"), sym, final_tkt, r + 1, g_rules[r].rule_id,
                             TimeframeToShortStr(g_rules[r].timeframe), sig_name, rsum, actual_open, norm_sl,
                             (norm_tp > 0.0 ? DoubleToString(norm_tp, digits) : "NO TP"));
   DispatchPushAndAlert(msg, g_notif_open);

   // Immediately place opposite Pending Stop Order(s) at exact SL (SL=0, TP=0 -> dynamic SL/TP set after fill!)
   PlaceReverseStopOrders(r);

   g_rules[r].bull_bound_entered_time = 0;
   g_rules[r].bull_bound_exit_time    = 0;
   g_rules[r].bear_bound_entered_time = 0;
   g_rules[r].bear_bound_exit_time    = 0;
   g_rules[r].orders_opened_count++;

   if(g_rules[r].max_orders > 0 && g_rules[r].orders_opened_count >= g_rules[r].max_orders)
      g_rules[r].active = false;

   SyncRuleIdsAndSave();
   UpdateDashboardUI();
}

//+------------------------------------------------------------------+
//| EVALUATE ONE DIRECTION SIGNALS (OR PROFIT RE-ENTRY) + ORDERFLOW  |
//+------------------------------------------------------------------+
void CheckDirectionSignal(const int r, const bool is_buy, const double ask, const double bid,
                          const double spread, const int digits, const bool reentry_no_signal = false)
{
   string sym = g_rules[r].symbol;
   ENUM_TIMEFRAMES tf = g_rules[r].timeframe;
   int tf_sec = PeriodSeconds(tf);
   datetime cur_bar_time = (datetime)SeriesInfoInteger(sym, tf, SERIES_LASTBAR_DATE);
   if(cur_bar_time <= 0) return;

   double entry_p = is_buy ? ask : bid;
   ENUM_POSITION_TYPE ptype = is_buy ? POSITION_TYPE_BUY : POSITION_TYPE_SELL;

   // Delay Bar Timing Guard (applies to BOTH normal initial signals & v1-parity Profit Re-Entry!)
   int shift = 0;
   bool delay_ok = false;
   bool tf_close_pending_confirm = false;

   if(g_rules[r].delay_is_tf_close)
   {
      shift = 1;
      datetime prev_chk = is_buy ? g_rules[r].bull_last_checked_bar : g_rules[r].bear_last_checked_bar;
      if(prev_chk == 0)
      {
         if(is_buy) g_rules[r].bull_last_checked_bar = cur_bar_time;
         else       g_rules[r].bear_last_checked_bar = cur_bar_time;
         return;
      }
      if(prev_chk != cur_bar_time)
      {
         int bar_age = MathMax(0, (int)(TimeCurrent() - cur_bar_time));
         int confirm_win = MathMin(MathMax(3, g_rules[r].tick_window_sec), MathMax(3, tf_sec / 2));
         if(g_rules[r].enable_tick_filter && bar_age <= confirm_win)
         {
            delay_ok = true;
            tf_close_pending_confirm = true;
         }
         else
         {
            if(is_buy) g_rules[r].bull_last_checked_bar = cur_bar_time;
            else       g_rules[r].bear_last_checked_bar = cur_bar_time;
            delay_ok = true;
         }
      }
   }
   else
   {
      shift = 0;
      int age = MathMax(0, (int)(TimeCurrent() - cur_bar_time));
      double age_pct = ((double)age / (double)MathMax(1, tf_sec)) * 100.0;
      datetime last_bar = is_buy ? g_rules[r].last_bull_bar : g_rules[r].last_bear_bar;
      if(age_pct >= g_rules[r].delay_tf_pct && last_bar != cur_bar_time)
         delay_ok = true;
   }
   if(!delay_ok) return;

   bool   trigger         = false;
   string chosen_sig_name = "";
   double chosen_sl       = 0.0;

   if(reentry_no_signal)
   {
      // v1-Parity Profit Re-Entry: follows Smart Re-Entry Guard, Anti-Chop, Delay bar, Spread Safety & Rule Tick Flow
      trigger         = true;
      chosen_sig_name = "RE-ENTRY(WIN)";
      chosen_sl       = ComputeStopLossPrice(sym, tf, ptype, entry_p, entry_p, spread, digits,
                                             g_rules[r].sl_mode, g_rules[r].sl_value,
                                             g_rules[r].sl_target_buy, g_rules[r].sl_target_sell);
   }
   else
   {
      bool is_combo_mode = (g_rules[r].signal_mode == SIGNAL_MODE_COMBO);
      datetime now_gmt_sig = TimeGMT();
      bool blk_smc  = IsSignalGroupSessionPaused(r, 0, now_gmt_sig);
      bool blk_news = IsSignalGroupSessionPaused(r, 1, now_gmt_sig);

      bool en_smc  = !blk_smc  && (is_combo_mode ? g_rules[r].combo_sig_smc  : g_rules[r].sig_smc_poi);
      bool en_news = !blk_news && (is_combo_mode ? g_rules[r].combo_sig_news : g_rules[r].sig_news);

      SSigCandidate best;
      bool blocked_min_sl = false, combo_ha_fail = false;
      trigger = EvaluateBestSignalCandidate(r, is_buy, shift, entry_p, spread, digits,
                                            en_smc, en_news, is_combo_mode,
                                            best, blocked_min_sl, combo_ha_fail);
      if(blocked_min_sl && g_is_tester) g_tdiag.spread_blocks++;
      if(combo_ha_fail  && g_is_tester) g_tdiag.combo_ha_fails++;
      if(trigger)
      {
         chosen_sig_name = best.sig_name;
         chosen_sl       = best.sl_price;
      }
   }

   if(!trigger)
   {
      if(tf_close_pending_confirm)
      {
         if(is_buy) g_rules[r].bull_last_checked_bar = cur_bar_time;
         else       g_rules[r].bear_last_checked_bar = cur_bar_time;
      }
      return;
   }

   if(g_is_tester) g_tdiag.trigger_hits++;

   // Spread Safety Guard (applies to both normal initial signals & Re-Entry)
   double sl_dist_check = MathAbs(entry_p - chosen_sl);
   if(g_rules[r].min_sl_spread_mult > 0.0 && spread > 0.0 && sl_dist_check < (spread * g_rules[r].min_sl_spread_mult))
   {
      if(g_is_tester) g_tdiag.spread_blocks++;
      return;
   }
   if(g_rules[r].max_spread_pips > 0.0)
   {
      double pip_sz = MathMax(0.00001, GetSmartPipSize(sym));
      if((spread / pip_sz) > g_rules[r].max_spread_pips)
      {
         if(g_is_tester) g_tdiag.spread_blocks++;
         return;
      }
   }

   // Realtime Orderflow Tick Filter (applies Rule's Tick Flow Mode to both normal initial signals & Re-Entry)
   double snap_imb = 0.0, snap_vol = 0.0, snap_spd = 0.0;
   if(g_rules[r].enable_tick_filter)
   {
      string diag = "";
      if(!CheckRealtimeOrderflowBurst(sym, is_buy, g_rules[r].tick_window_sec,
                                      g_rules[r].tick_imb_ratio, g_rules[r].tick_vol_mult,
                                      g_rules[r].tick_speed_mult, g_rules[r].tick_min_burst,
                                      g_rules[r].tick_flow_logic, diag, snap_imb, snap_vol, snap_spd))
      {
         if(g_is_tester) g_tdiag.tick_fail++;
         return;
      }
      if(g_is_tester) g_tdiag.tick_pass++;
   }

   if(is_buy) { g_rules[r].last_bull_bar = cur_bar_time; g_rules[r].bull_last_checked_bar = cur_bar_time; }
   else       { g_rules[r].last_bear_bar = cur_bar_time; g_rules[r].bear_last_checked_bar = cur_bar_time; }

   ExecuteInitialEntry(r, is_buy, chosen_sig_name, chosen_sl, ask, bid, spread, digits,
                       snap_imb, snap_vol, snap_spd);
}

//+------------------------------------------------------------------+
//| LIFECYCLE HANDLERS                                               |
//+------------------------------------------------------------------+
void PrintTesterDiagnostics()
{
   if(!g_is_tester) return;
   string mode_s = (InpDefaultSigMode == SIGNAL_MODE_COMBO) ? "COMBO" : "ANY";
   string smc_m  = (InpSMCEngineMode == SMC_ENGINE_FULL) ? "FULL" : "INC";
   Print("================ [STOP-REVERSE EXPV2 TESTER DIAGNOSTICS] ================");
   PrintFormat("Mode: %s | TF: %s | SMC_Engine: %s | QuietBlk: %I64d | AntiChopBlk: %I64d | SmartReEntryRevert: %I64d | EntriesOpened: %I64d",
               mode_s, TimeframeToShortStr(InpTimeframe), smc_m, g_tdiag.quiet_hour_blocks, g_tdiag.anti_chop_blocks, g_tdiag.smart_reentry_reverts, g_tdiag.entries_opened);
   PrintFormat("RawHits  -> SMC_POI: %I64d | SMC_INT: %I64d | SMC_BRK: %I64d | OppPOIBlk: %I64d | NEWS: %I64d | ComboHA_Fail: %I64d",
               g_tdiag.smc_poi_hits, g_tdiag.smc_int_hits, g_tdiag.smc_brk_hits, g_tdiag.opp_poi_blocks, g_tdiag.news_hits, g_tdiag.combo_ha_fails);
   PrintFormat("PostSig  -> Triggered: %I64d | SpreadBlk: %I64d | TickPass: %I64d | TickFail: %I64d (LowTicks: %I64d)",
               g_tdiag.trigger_hits, g_tdiag.spread_blocks, g_tdiag.tick_pass, g_tdiag.tick_fail, g_tdiag.tick_low_ticks);
   PrintFormat("Entries  -> SMC: %I64d | NEWS: %I64d | RE-ENTRY: %I64d (Cont: %I64d) | FailsafeRev: %I64d | RT_Trail: %I64d | BE_Neutral: %I64d",
               g_tdiag.entries_by_sig[0], g_tdiag.entries_by_sig[1], g_tdiag.entries_by_sig[2],
               g_tdiag.entries_cont, g_tdiag.failsafe_reverses, g_tdiag.rt_trail_triggers, g_tdiag.be_neutral_exits);
   Print("=========================================================================");
}

int OnInit()
{
   g_is_tester = IsTesterMode();
   ZeroMemory(g_tdiag);
   ArrayResize(g_rules, 0);
   ArrayResize(g_be_list, 0);
   ArrayResize(g_smc_cache, 0);
   ArrayResize(g_news_cache, 0);
   ArrayInitialize(g_processed_deals, 0);
   ArrayInitialize(g_notified_open_pos, 0);
   ArrayInitialize(g_notified_close_pos, 0);
   ArrayInitialize(g_loss_counted_pos, 0);
   m_trade.SetExpertMagicNumber(InpMagicNumber);
   m_trade.SetDeviationInPoints(InpSlippage);

   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      Print("[EXPV2 WARNING] Akun terdeteksi bukan HEDGING! Multi-Rule pada simbol sama & Split Order memerlukan akun HEDGING.");

   g_notif_open = InpNotifOpen;
   g_notif_sl   = InpNotifSL;
   g_notif_tp   = InpNotifTP;
   g_notif_dd   = InpNotifDD;
   ZeroMemory(g_monthly);
   ResetFormDefaults();
   LoadStateFromFile();
   if(g_last_profit_cycle_balance <= 0.0)
      g_last_profit_cycle_balance = AccountInfoDouble(ACCOUNT_BALANCE);
   EnsureMonthlyRollover();
   SyncNewsCalendarCache(true);

   if(ArraySize(g_rules) == 0)
   {
      ArrayResize(g_rules, 1);
      g_rules[0].rule_id            = g_next_rule_id++;
      g_rules[0].symbol             = _Symbol;
      g_rules[0].direction          = InpTradeDirection;
      g_rules[0].timeframe          = InpTimeframe;
      g_rules[0].lot_mode           = InpLotMode;
      g_rules[0].lot_value          = GetDefaultLotValueForMode(InpLotMode);
      g_rules[0].sl_mode            = InpDefaultSLMode;
      g_rules[0].sl_value           = InpDefaultSLVal;
      g_rules[0].sl_target_buy      = "";
      g_rules[0].sl_target_sell     = "";
      g_rules[0].tp_mode            = InpDefaultTPMode;
      g_rules[0].risk_reward_ratio  = InpRiskRewardRatio;
      g_rules[0].tp_target_buy      = "";
      g_rules[0].tp_target_sell     = "";
      g_rules[0].sig_smc_poi        = InpAnySigSMC;
      g_rules[0].sig_news           = InpAnySigNews;
      g_rules[0].combo_sig_smc      = InpComboSigSMC;
      g_rules[0].combo_sig_news     = InpComboSigNews;
      g_rules[0].signal_mode        = InpDefaultSigMode;
      g_rules[0].martingale_mult    = InpMartingaleMult;
      g_rules[0].entry_split        = InpEntrySplit;
      g_rules[0].runner_no_tp       = InpRunnerNoTP;
      g_rules[0].max_loss           = InpMaxLoss;
      g_rules[0].continuation_mode  = InpContinuationMode;
      g_rules[0].enable_be_guard    = InpEnableBEGuard;
      g_rules[0].be_decay_bars      = InpDecayBars;
      g_rules[0].be_kill_switch     = InpEnableKillSwitch;
      g_rules[0].runner_rr_mult     = InpRunnerRRMult;
      g_rules[0].runner_lock1_trig  = InpRunnerLock1Trig;
      g_rules[0].runner_lock1_sl    = InpRunnerLock1SL;
      g_rules[0].runner_lock2_trig  = InpRunnerLock2Trig;
      g_rules[0].runner_lock2_sl    = InpRunnerLock2SL;
      g_rules[0].enable_trail_tp    = InpEnableTrailTP;
      g_rules[0].enable_rt_trail_tp = InpEnableRTTrailTP;
      g_rules[0].trail_ext_pct      = InpTrailExtRemPct;
      g_rules[0].trail_relvol       = InpRelVolThreshold;
      g_rules[0].delay_tf_pct       = InpDelayTFPct;
      g_rules[0].delay_is_tf_close  = InpDelayIsTfClose;
      g_rules[0].start_guard_mode   = InpStartGuardMode;
      g_rules[0].start_guard_hour   = InpStartGuardHour;
      g_rules[0].start_guard_min    = InpStartGuardMin;
      g_rules[0].start_guard_sec    = InpStartGuardSec;
      g_rules[0].enable_tick_filter = InpEnableTickFilter;
      g_rules[0].tick_window_sec    = InpTickWindowSec;
      g_rules[0].tick_imb_ratio     = InpTickImbRatio;
      g_rules[0].tick_vol_mult      = InpTickVolMult;
      g_rules[0].tick_speed_mult    = InpTickSpeedMult;
      g_rules[0].tick_min_burst     = InpTickMinBurst;
      g_rules[0].min_sl_spread_mult = InpMinSLSpreadMult;
      g_rules[0].max_spread_pips    = InpMaxSpreadPips;
      g_rules[0].max_loss_cooldown_bars = InpMaxLossCooldownBars;
      g_rules[0].tick_flow_logic        = (int)InpTickFlowLogic;
      g_rules[0].cycle_loss_limit       = InpCycleLossLimit;
      g_rules[0].use_anti_chop          = InpUseAntiChop;
      g_rules[0].min_adx                = InpMinADX;
      g_rules[0].min_atr_ratio          = InpMinATRRatio;
      g_rules[0].mart_primary_rr        = InpMartPrimaryRRMult;
      g_rules[0].enable_profit_reentry  = InpEnableProfitReentry;
      g_rules[0].reentry_use_trend      = InpReentryUseTrend;
      g_rules[0].reentry_max_ext_atr    = InpReentryMaxExtATR;
      g_rules[0].reentry_runner_clr     = InpReentryRunnerClr;
      g_rules[0].bull_price_filter      = InpDefaultBuyBound;
      g_rules[0].bear_price_filter      = InpDefaultSellBound;
      g_rules[0].max_orders             = InpMaxOrders;
      g_rules[0].orders_opened_count    = 0;
      g_rules[0].active                 = true;
      InitRuleRuntimeDefaults(g_rules[0]);
      ArmRuleStartGuard(g_rules[0]);

      if(InpIndependentSignals)
      {
         bool has_smc  = (InpDefaultSigMode == SIGNAL_MODE_COMBO) ? InpComboSigSMC  : InpAnySigSMC;
         bool has_news = (InpDefaultSigMode == SIGNAL_MODE_COMBO) ? InpComboSigNews : InpAnySigNews;
         if(has_smc && has_news)
         {
            g_rules[0].sig_news       = false;
            g_rules[0].combo_sig_news = false;

            ArrayResize(g_rules, 2);
            g_rules[1]                = g_rules[0];
            g_rules[1].rule_id        = 2;
            g_rules[1].sig_smc_poi    = false;
            g_rules[1].combo_sig_smc  = false;
            g_rules[1].sig_news       = InpAnySigNews;
            g_rules[1].combo_sig_news = InpComboSigNews;
            InitRuleRuntimeDefaults(g_rules[1]);
            ArmRuleStartGuard(g_rules[1]);
         }
      }
   }

   PrewarmStochAndBooks();
   AdoptOpenEAPositions();
   ReconstructCyclesOnInit();
   WriteMonthlyReportTxt(true);
   CreateDashboardUI();
   EventSetTimer(1);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   WriteMonthlyReportTxt(true);
   SyncRuleIdsAndSave();
   PrintTesterDiagnostics();
   ReleaseStochCache();
   ArrayResize(g_smc_cache, 0);
   ArrayResize(g_news_cache, 0);
   ArrayResize(g_rules, 0);
   ArrayResize(g_be_list, 0);
   ReleaseMarketBooks();
   DestroyDashboardUI();
}

void ScanAllRules()
{
   CheckHardcodedDrawdownAlert();
   if(!g_master_power_enabled) return;

   AdoptOpenEAPositions();
   SyncActiveCycles();     // Active cycles & reverse stop orders run UNCONDITIONALLY (never blocked by Quiet Hours!)
   ProcessBEProtection();

   datetime now_gmt = TimeGMT();
   int total_rules = ArraySize(g_rules);
   for(int r = 0; r < total_rules; r++)
   {
      if(!g_rules[r].active) continue;

      if(g_rules[r].max_orders > 0 && g_rules[r].orders_opened_count >= g_rules[r].max_orders)
      {
         g_rules[r].active = false;
         SyncRuleIdsAndSave();
         UpdateDashboardUI();
         continue;
      }

      string sym = g_rules[r].symbol;
      if(!m_symbol_info.Name(sym)) continue;
      m_symbol_info.RefreshRates();

      double ask    = m_symbol_info.Ask();
      double bid    = m_symbol_info.Bid();
      double spread = MathMax(0.0, ask - bid);
      int    digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);

      // Gate 0: Full Ban Quiet Hours (Jam Sepi — dibedakan Non-Crypto vs Crypto; hanya blokir entri baru & Re-Entry!)
      if(IsInQuietHoursUTC(sym, now_gmt))
      {
         if(g_is_tester) g_tdiag.quiet_hour_blocks++;
         ResetRuleRealtimeState(r);
         continue;
      }

      // Gate 1: Start Guard, Post-Max-Loss Cooldown & 3x Cycle-Loss Session Pause
      bool blocked_sg   = !IsRuleStartGuardReady(g_rules[r]);
      bool blocked_cd   = (g_rules[r].max_loss_cooldown_until > 0 && now_gmt < g_rules[r].max_loss_cooldown_until);
      bool blocked_sess = (g_rules[r].session_pause_until > 0 && now_gmt < g_rules[r].session_pause_until);
      if(g_rules[r].session_pause_until > 0 && now_gmt >= g_rules[r].session_pause_until)
      {
         g_rules[r].session_pause_until = 0;
         g_rules[r].session_pause_label = "";
         SyncRuleIdsAndSave();
      }

      bool reentry_mode = (g_rules[r].enable_profit_reentry && g_rules[r].last_cycle_won);
      if(!g_rules[r].enable_profit_reentry && g_rules[r].last_cycle_won)
         g_rules[r].last_cycle_won = false;
      int  open_all     = CountRuleOpenPositions(r);
      int  open_primary = CountRulePrimaryOpenPositions(r);
      bool all_open_be  = (open_all > 0 && AreRuleOpenPositionsSLInProfit(r));

      // Gate 2: Active Martingale Cycle of THIS rule ONLY (other rules / manual / other EAs NEVER block!)
      bool blocked_cycle = (g_rules[r].cycle_active || CountRulePendingStopOrders(r) > 0);
      if(blocked_cycle && g_rules[r].continuation_mode && all_open_be)
      {
         if(CountRulePendingStopOrders(r) > 0)
         {
            CancelCyclePendingOrders(r);
            g_rules[r].wave_stop_placed = true;
            SyncRuleIdsAndSave();
         }
         blocked_cycle = false;
      }

      // Gate 3: Open Positions of THIS rule ONLY & Continuation Mode
      bool blocked_open = false;
      if(reentry_mode)
      {
         if(open_primary > 0)
         {
            if(!g_rules[r].continuation_mode || !all_open_be)
               blocked_open = true;
         }
         else if(open_all > 0)
         {
            if(!all_open_be)
               blocked_open = true;
         }
      }
      else
      {
         if(!g_rules[r].continuation_mode && open_all > 0)
            blocked_open = true;
         else if(g_rules[r].continuation_mode && open_all > 0 && !all_open_be)
            blocked_open = true;
      }

      if(blocked_sg || blocked_cd || blocked_sess || blocked_cycle || blocked_open)
      {
         ResetRuleRealtimeState(r);
         g_rules[r].was_entry_blocked = true;
         continue;
      }
      g_rules[r].was_entry_blocked = false;

      // Gate 4: Anti-Chop Regime Filter (blocks NEW W0/Re-Entry ONLY if BOTH ADX < MinADX AND ATR(14) < MinRatio*ATR(50))
      if(g_rules[r].use_anti_chop &&
         IsDeadChopRegime(sym, g_rules[r].timeframe, g_rules[r].min_adx, g_rules[r].min_atr_ratio))
      {
         if(g_is_tester) g_tdiag.anti_chop_blocks++;
         ResetRuleRealtimeState(r);
         continue;
      }

      // Gate 5: Smart Re-Entry Guard (v1 Parity + SMC End-of-Trend Brake on Opposing POI / Ext Flip)
      if(reentry_mode && g_rules[r].reentry_use_trend)
      {
         double ema20 = GetEma20Value(sym, g_rules[r].timeframe, 0);
         double atr14 = CalculateATR100(sym, g_rules[r].timeframe, InpATRPeriod);
         double adx14 = GetAdxValue(sym, g_rules[r].timeframe, 0);
         if(ema20 > 0.0 && atr14 > 0.0)
         {
            bool buy_win  = (g_rules[r].last_win_dir == POSITION_TYPE_BUY);
            double ref_p  = buy_win ? bid : ask;
            bool trend_ok = buy_win ? (ref_p > ema20) : (ref_p < ema20);
            bool adx_ok   = (adx14 < 0.0 || adx14 >= g_rules[r].min_adx);
            bool ext_ok   = (MathAbs(ref_p - ema20) <= (atr14 * g_rules[r].reentry_max_ext_atr));

            bool smc_active_rule = (g_rules[r].signal_mode == SIGNAL_MODE_COMBO) ? g_rules[r].combo_sig_smc : g_rules[r].sig_smc_poi;
            string smc_abort_rsn = "";
            bool smc_abort = smc_active_rule && ShouldAbortSMCReentry(sym, g_rules[r].timeframe, buy_win, ref_p, smc_abort_rsn);

            if(!trend_ok || !adx_ok || !ext_ok || smc_abort)
            {
               g_rules[r].last_cycle_won = false;
               reentry_mode = false;
               if(g_is_tester) g_tdiag.smart_reentry_reverts++;
               SyncRuleIdsAndSave();
               PrintFormat("[SMART RE-ENTRY OFF] Rule #%d (ID=%d) %s invalid (%s EMA=%.5f ADX=%.1f) -> reverted to Signal mode",
                           r + 1, g_rules[r].rule_id, sym, (smc_abort ? smc_abort_rsn : "EMA/ADX"), ema20, adx14);
            }
            else if(open_all > 0 && open_primary == 0)
            {
               bool runner_clear = true;
               for(int p = PositionsTotal() - 1; p >= 0; p--)
               {
                  if(!m_position.SelectByIndex(p)) continue;
                  if(m_position.Symbol() != sym || m_position.Magic() != InpMagicNumber) continue;
                  if(!PositionBelongsToRule(m_position.Ticket(), m_position.Comment(), g_rules[r].rule_id)) continue;
                  double dist_r = buy_win ? (bid - m_position.PriceOpen()) : (m_position.PriceOpen() - ask);
                  if(dist_r < atr14 * g_rules[r].reentry_runner_clr) { runner_clear = false; break; }
               }
               if(!runner_clear) continue;
            }
         }
      }

      // Price Bounds (with 1.5x TF grace matching Multirule)
      datetime now_t = TimeCurrent();
      int grace_sec  = (int)(1.5 * PeriodSeconds(g_rules[r].timeframe));

      bool allow_buy  = (g_rules[r].direction == TRADE_DIR_BOTH || g_rules[r].direction == TRADE_DIR_BUY);
      bool allow_sell = (g_rules[r].direction == TRADE_DIR_BOTH || g_rules[r].direction == TRADE_DIR_SELL);

      if(reentry_mode)
      {
         if(g_rules[r].last_win_dir == POSITION_TYPE_BUY)  allow_sell = false;
         if(g_rules[r].last_win_dir == POSITION_TYPE_SELL) allow_buy  = false;
      }

      // Continuation direction lock: ONLY checks open positions of THIS rule
      if(open_all > 0)
      {
         if(CountRuleOpenPositions(r, POSITION_TYPE_SELL) > 0) allow_buy  = false;
         if(CountRuleOpenPositions(r, POSITION_TYPE_BUY)  > 0) allow_sell = false;
      }

      if(allow_buy)
      {
         bool bull_now = EvaluatePriceFilter(ask, g_rules[r].bull_price_filter);
         bool bull_ok  = false;
         if(g_rules[r].bull_price_filter == "" || g_rules[r].bull_price_filter == "ALL") bull_ok = true;
         else if(bull_now)
         {
            g_rules[r].bull_bound_entered_time = now_t;
            g_rules[r].bull_bound_exit_time    = 0;
            bull_ok = true;
         }
         else if(g_rules[r].bull_bound_entered_time > 0)
         {
            if(g_rules[r].bull_bound_exit_time == 0) g_rules[r].bull_bound_exit_time = now_t;
            if((now_t - g_rules[r].bull_bound_exit_time) <= grace_sec) bull_ok = true;
            else g_rules[r].bull_bound_entered_time = 0;
         }

         if(bull_ok) CheckDirectionSignal(r, true, ask, bid, spread, digits, reentry_mode);
      }

      if(g_rules[r].cycle_active || CountRulePendingStopOrders(r) > 0) continue;

      if(allow_sell)
      {
         bool bear_now = EvaluatePriceFilter(bid, g_rules[r].bear_price_filter);
         bool bear_ok  = false;
         if(g_rules[r].bear_price_filter == "" || g_rules[r].bear_price_filter == "ALL") bear_ok = true;
         else if(bear_now)
         {
            g_rules[r].bear_bound_entered_time = now_t;
            g_rules[r].bear_bound_exit_time    = 0;
            bear_ok = true;
         }
         else if(g_rules[r].bear_bound_entered_time > 0)
         {
            if(g_rules[r].bear_bound_exit_time == 0) g_rules[r].bear_bound_exit_time = now_t;
            if((now_t - g_rules[r].bear_bound_exit_time) <= grace_sec) bear_ok = true;
            else g_rules[r].bear_bound_entered_time = 0;
         }

         if(bear_ok) CheckDirectionSignal(r, false, ask, bid, spread, digits, reentry_mode);
      }
   }
}

void OnTimer()
{
   SyncNewsCalendarCache(false);
   // Keep multi-symbol rules, DD alert, cycle sync & BE safeguards responsive; skip UI redraw in non-visual Tester
   ScanAllRules();
   if(g_is_tester && MQLInfoInteger(MQL_VISUAL_MODE) == 0) return;

   UpdatePreviewTerminalBox();
   datetime now_gmt = TimeGMT();
   for(int i = 0; i < ArraySize(g_rules); i++)
   {
      string lbl = g_prefix + "ROW_CYC_" + IntegerToString(i);
      if(ObjectFind(0, lbl) < 0) continue;
      string cyc_s = StringFormat("W%d L:%d/%d C:%d", g_rules[i].cycle_step, g_rules[i].consecutive_losses, g_rules[i].max_loss, g_rules[i].consecutive_cycle_losses);
      if(g_rules[i].session_pause_until > now_gmt)
         cyc_s = "WAIT " + g_rules[i].session_pause_label;
      else if(g_rules[i].max_loss_cooldown_until > now_gmt)
      {
         int rem = (int)(g_rules[i].max_loss_cooldown_until - now_gmt);
         cyc_s = StringFormat("CD %02d:%02d", rem / 60, rem % 60);
      }
      else if(g_rules[i].last_cycle_won && !g_rules[i].cycle_active)
         cyc_s = (g_rules[i].last_win_dir == POSITION_TYPE_BUY ? "RE:BUY" : "RE:SELL");
      ObjectSetString(0, lbl, OBJPROP_TEXT, cyc_s);
   }
}

void OnTick()
{
   ScanAllRules();
}
//+------------------------------------------------------------------+
