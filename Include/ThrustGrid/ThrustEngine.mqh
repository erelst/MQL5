// ThrustGrid/ThrustEngine.mqh — dorongan & reversal (fase 1 stub)
#ifndef THRUSTGRID_THRUSTENGINE_MQH
#define THRUSTGRID_THRUSTENGINE_MQH

#include <ThrustGrid/Types.mqh>

#define TG_CAUSE_FVG           1u
#define TG_CAUSE_SWEEP         2u
#define TG_CAUSE_BOS           4u
#define TG_CAUSE_ZONE_REACT    8u
#define TG_CAUSE_ATR_AGAINST  16u

class CThrustEngine
{
private:
   SThrustSnapshot m_snap;
   datetime        m_last_bar;

public:
   CThrustEngine() { ZeroMemory(m_snap); m_last_bar = 0; m_snap.state = TG_THRUST_IDLE; }

   void Reset() { ZeroMemory(m_snap); m_snap.state = TG_THRUST_IDLE; m_last_bar = 0; }

   const SThrustSnapshot &Snapshot() const { return m_snap; }

   // ponytail: update minimal dari bar LTF tertutup; logika penuh fase 2+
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
      if(atr > 0.0 && body >= 0.6 * atr) m_snap.cause_mask |= TG_CAUSE_BOS;
      if(htf_bias != 0 && dir == htf_bias) m_snap.cause_mask |= TG_CAUSE_ZONE_REACT;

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

#endif
