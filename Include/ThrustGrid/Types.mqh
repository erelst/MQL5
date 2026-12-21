// ThrustGrid/Types.mqh — enums & structs (greenfield)
#ifndef THRUSTGRID_TYPES_MQH
#define THRUSTGRID_TYPES_MQH

enum ENUM_TG_THRUST_STATE
{
   TG_THRUST_IDLE = 0,
   TG_THRUST_BUILDING,
   TG_THRUST_MATURE,
   TG_THRUST_EXHAUSTING,
   TG_THRUST_REVERSING
};

enum ENUM_TG_CYCLE_ACTION
{
   TG_ACT_HOLD = 0,
   TG_ACT_OPEN_CYCLE,
   TG_ACT_ADD_LAYER,
   TG_ACT_HEDGE_PARTIAL,
   TG_ACT_TRIM_FAR,
   TG_ACT_CLOSE_CYCLE,
   TG_ACT_START_COUNTER
};

enum ENUM_TG_REASON
{
   TG_REASON_NONE = 0,
   TG_REASON_GUARD_SPREAD,
   TG_REASON_GUARD_MARGIN,
   TG_REASON_GUARD_EQUITY,
   TG_REASON_GRID_STEP,
   TG_REASON_ZONE_TAP,
   TG_REASON_THRUST_BUILD,
   TG_REASON_THESIS_DEAD,
   TG_REASON_REVERSAL_STRONG,
   TG_REASON_TRAIL_FLOOR,
   TG_REASON_BASKET_TP,
   TG_REASON_HTF_INVALID
};

struct SThrustSnapshot
{
   ENUM_TG_THRUST_STATE state;
   int                   direction;      // +1 bull, -1 bear, 0 none
   int                   strength;     // 0..100
   int                   reversal_score;
   uint                  cause_mask;
   int                   itm_bars;
};

struct SScoreboard
{
   bool                  guards_ok;
   int                   htf_bias;
   bool                  thesis_alive;
   bool                  has_positions;
   bool                  zone_valid;
   bool                  idm_valid;
   bool                  idm_taken;
   SThrustSnapshot       thrust;
   double                basket_net;
   int                   buy_layers;
   int                   sell_layers;
   bool                  grid_step_hit;
   bool                  zone_near;
   int                   cycle_dir; // +1 buy, -1 sell
   double                margin_level;
};

struct SCycleDecision
{
   ENUM_TG_CYCLE_ACTION action;
   ENUM_TG_REASON       reason;
};

#endif
