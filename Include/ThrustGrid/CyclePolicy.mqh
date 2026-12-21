// ThrustGrid/CyclePolicy.mqh — keputusan tunggal (prioritas PRD §2 / §3.6)
#ifndef THRUSTGRID_CYCLEPOLICY_MQH
#define THRUSTGRID_CYCLEPOLICY_MQH

#include <ThrustGrid/Types.mqh>

SCycleDecision TG_EvaluateCycle(const SScoreboard &sb, const int block_reversal_score)
{
   SCycleDecision d;
   d.action = TG_ACT_HOLD;
   d.reason = TG_REASON_NONE;

   if(!sb.guards_ok)
   {
      d.reason = TG_REASON_GUARD_EQUITY;
      return d;
   }

   if(!sb.has_positions)
   {
      if(sb.thrust.state >= TG_THRUST_BUILDING && sb.thrust.strength >= 25)
      {
         d.action = TG_ACT_OPEN_CYCLE;
         d.reason = TG_REASON_THRUST_BUILD;
         return d;
      }
      if(sb.zone_valid && sb.zone_near)
      {
         d.action = TG_ACT_OPEN_CYCLE;
         d.reason = TG_REASON_ZONE_TAP;
         return d;
      }
      return d;
   }

   if(!sb.zone_valid && sb.zone_near && !sb.thesis_alive)
   {
      d.action = TG_ACT_CLOSE_CYCLE;
      d.reason = TG_REASON_HTF_INVALID;
      return d;
   }

  if(sb.thrust.reversal_score >= 75 && !sb.thesis_alive)
  {
     d.action = TG_ACT_CLOSE_CYCLE;
     d.reason = TG_REASON_REVERSAL_STRONG;
     return d;
  }

   if(sb.has_positions && sb.thrust.reversal_score >= block_reversal_score
      && sb.thrust.reversal_score < 75 && !sb.thesis_alive)
   {
      d.action = TG_ACT_HEDGE_PARTIAL;
      d.reason = TG_REASON_REVERSAL_STRONG;
      return d;
   }

   if(sb.grid_step_hit && sb.thrust.reversal_score < block_reversal_score)
   {
      if(sb.thesis_alive || sb.zone_near)
      {
         d.action = TG_ACT_ADD_LAYER;
         d.reason = sb.zone_near ? TG_REASON_ZONE_TAP : TG_REASON_GRID_STEP;
         return d;
      }
      if(!sb.thesis_alive)
      {
         d.reason = TG_REASON_THESIS_DEAD;
         return d;
      }
   }

   if(sb.thrust.reversal_score >= block_reversal_score && sb.thrust.state == TG_THRUST_REVERSING)
      d.reason = TG_REASON_REVERSAL_STRONG;

   return d;
}

#endif
