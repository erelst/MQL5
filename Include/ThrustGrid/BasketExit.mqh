// ThrustGrid/BasketExit.mqh — exit basket modest + trailing dorongan
#ifndef THRUSTGRID_BASKETEXIT_MQH
#define THRUSTGRID_BASKETEXIT_MQH

#include <ThrustGrid/Types.mqh>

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

   const SBasketTrailState &State() const { return m_st; }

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

#endif
