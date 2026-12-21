// ThrustGrid/ZoneEngine.mqh — scan zona HTF (greenfield, PRD §3.2)
#ifndef THRUSTGRID_ZONEENGINE_MQH
#define THRUSTGRID_ZONEENGINE_MQH

#define TG_POI_NONE 0
#define TG_POI_OB   1
#define TG_POI_FVG  2

#define TG_ZONE_VALID     1
#define TG_ZONE_MITIGATED 2
#define TG_ZONE_REJECTED  3

#define TG_MAX_ZONES 24

struct STGZone
{
   double   top;
   double   bottom;
   bool     is_bull;
   bool     valid;
   int      poi_kind;
   int      status;
   datetime bar_time;
   int      anchor_swing_idx;
   bool     sweep_flag;
   bool     bos_flag;
   double   displacement_atr;
   string   audit_note;
   string   reject_reason;
};

class CZoneEngine
{
private:
   ENUM_TIMEFRAMES m_htf;
   double          m_impulse_atr_mult;
   int             m_min_fvg_points;
   bool            m_require_imbalance;
   int             m_lookback;
   double          m_tap_atr_mult;
   datetime        m_last_htf_bar;
   bool            m_require_idm_taken;
   bool            m_idm_valid;
   bool            m_idm_taken;
   STGZone         m_zones[TG_MAX_ZONES];
   int             m_zone_count;

   double AtrAt(const string sym, const int shift)
   {
      int h = iATR(sym, m_htf, 14);
      if(h == INVALID_HANDLE) return 0.0;
      double b[];
      if(CopyBuffer(h, 0, shift, 1, b) != 1) { IndicatorRelease(h); return 0.0; }
      IndicatorRelease(h);
      return b[0];
   }

   bool IsSwingHigh(const MqlRates &r[], const int i, const int left, const int right)
   {
      if(i + right >= ArraySize(r) || i - left < 0) return false;
      for(int k = 1; k <= left; k++)
         if(r[i].high <= r[i - k].high) return false;
      for(int k = 1; k <= right; k++)
         if(r[i].high <= r[i + k].high) return false;
      return true;
   }

   bool IsSwingLow(const MqlRates &r[], const int i, const int left, const int right)
   {
      if(i + right >= ArraySize(r) || i - left < 0) return false;
      for(int k = 1; k <= left; k++)
         if(r[i].low >= r[i - k].low) return false;
      for(int k = 1; k <= right; k++)
         if(r[i].low >= r[i + k].low) return false;
      return true;
   }

   bool BullMitigated(const MqlRates &r[], const int newest_exclusive, const double distal)
   {
      for(int j = 0; j < newest_exclusive; j++)
         if(r[j].close < distal) return true;
      return false;
   }

   bool BearMitigated(const MqlRates &r[], const int newest_exclusive, const double distal)
   {
      for(int j = 0; j < newest_exclusive; j++)
         if(r[j].close > distal) return true;
      return false;
   }

   void PushZone(const STGZone &z)
   {
      if(m_zone_count >= TG_MAX_ZONES) return;
      m_zones[m_zone_count++] = z;
   }

   void Scan(const string sym)
   {
      m_zone_count = 0;
      MqlRates r[];
      const int need = m_lookback + 5;
      if(CopyRates(sym, m_htf, 1, need, r) < need) return;
      ArraySetAsSeries(r, true);

      const double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
      if(pt <= 0.0) return;

      for(int i = 2; i < m_lookback - 3; i++)
      {
         const double atr = AtrAt(sym, i);
         if(atr <= 0.0) continue;

         const double body = MathAbs(r[i].close - r[i].open);
         const bool bull_imp = (r[i].close > r[i].open) && body >= m_impulse_atr_mult * atr;
         const bool bear_imp = (r[i].close < r[i].open) && body >= m_impulse_atr_mult * atr;

         if(bull_imp && r[i + 1].close < r[i + 1].open)
         {
            STGZone z;
            ZeroMemory(z);
            z.poi_kind = TG_POI_OB;
            z.is_bull = true;
            z.top = r[i + 1].high;
            z.bottom = r[i + 1].low;
            z.bar_time = r[i + 1].time;
            z.displacement_atr = body / atr;

            int sh = -1;
            for(int s = i + 2; s < i + 15 && s < m_lookback; s++)
               if(IsSwingHigh(r, s, 2, 2)) { sh = s; break; }
            z.anchor_swing_idx = sh;
            if(sh >= 0 && r[i].close > r[sh].high) z.bos_flag = true;

            if(sh >= 0 && r[i + 1].low < r[sh].low && r[i + 1].close > r[sh].low)
               z.sweep_flag = true;

            if(!z.bos_flag && !z.sweep_flag)
            {
               z.status = TG_ZONE_REJECTED;
               z.reject_reason = "no_bos_or_sweep";
               PushZone(z);
               continue;
            }
           if(BullMitigated(r, i, z.bottom))
           {
              z.status = TG_ZONE_MITIGATED;
              z.reject_reason = "mitigated";
              PushZone(z);
              continue;
           }
            if(m_require_idm_taken && (!m_idm_valid || !m_idm_taken))
            {
               z.status = TG_ZONE_REJECTED;
               z.reject_reason = "no_idm_taken";
               z.audit_note = "OB bull menunggu IDM HTF tersapu";
               PushZone(z);
               continue;
            }
           z.valid = true;
            z.status = TG_ZONE_VALID;
            z.audit_note = StringFormat("OB bull sh=%d disp=%.2f bos=%d sw=%d",
                                        sh, z.displacement_atr, z.bos_flag, z.sweep_flag);
            PushZone(z);
         }

         if(bear_imp && r[i + 1].close > r[i + 1].open)
         {
            STGZone z;
            ZeroMemory(z);
            z.poi_kind = TG_POI_OB;
            z.is_bull = false;
            z.top = r[i + 1].high;
            z.bottom = r[i + 1].low;
            z.bar_time = r[i + 1].time;
            z.displacement_atr = body / atr;

            int sl = -1;
            for(int s = i + 2; s < i + 15 && s < m_lookback; s++)
               if(IsSwingLow(r, s, 2, 2)) { sl = s; break; }
            z.anchor_swing_idx = sl;
            if(sl >= 0 && r[i].close < r[sl].low) z.bos_flag = true;
            if(sl >= 0 && r[i + 1].high > r[sl].high && r[i + 1].close < r[sl].high)
               z.sweep_flag = true;

            if(!z.bos_flag && !z.sweep_flag)
            {
               z.status = TG_ZONE_REJECTED;
               z.reject_reason = "no_bos_or_sweep";
               PushZone(z);
               continue;
            }
           if(BearMitigated(r, i, z.top))
           {
              z.status = TG_ZONE_MITIGATED;
              z.reject_reason = "mitigated";
              PushZone(z);
              continue;
           }
            if(m_require_idm_taken && (!m_idm_valid || !m_idm_taken))
            {
               z.status = TG_ZONE_REJECTED;
               z.reject_reason = "no_idm_taken";
               z.audit_note = "OB bear menunggu IDM HTF tersapu";
               PushZone(z);
               continue;
            }
           z.valid = true;
            z.status = TG_ZONE_VALID;
            z.audit_note = StringFormat("OB bear sl=%d disp=%.2f bos=%d sw=%d",
                                        sl, z.displacement_atr, z.bos_flag, z.sweep_flag);
            PushZone(z);
         }

         if(i + 2 < m_lookback)
         {
            const double gap_bull = (r[i].low - r[i + 2].high) / pt;
            if(gap_bull >= m_min_fvg_points && r[i].close > r[i].open)
            {
               STGZone z;
               ZeroMemory(z);
               z.poi_kind = TG_POI_FVG;
               z.is_bull = true;
               z.bottom = r[i + 2].high;
               z.top = r[i].low;
               z.bar_time = r[i + 1].time;
               z.displacement_atr = body / atr;
               z.bos_flag = bull_imp;
               if(z.bottom >= z.top) { z.reject_reason = "bad_bounds"; PushZone(z); continue; }
               if(BullMitigated(r, i, z.bottom))
               {
                  z.status = TG_ZONE_MITIGATED;
                  z.reject_reason = "fvg_fill";
               }
               else
               {
                  z.valid = true;
                  z.status = TG_ZONE_VALID;
                  z.audit_note = StringFormat("FVG bull gap=%.0fpts", gap_bull);
               }
               PushZone(z);
            }
            const double gap_bear = (r[i + 2].low - r[i].high) / pt;
            if(gap_bear >= m_min_fvg_points && r[i].close < r[i].open)
            {
               STGZone z;
               ZeroMemory(z);
               z.poi_kind = TG_POI_FVG;
               z.is_bull = false;
               z.top = r[i + 2].low;
               z.bottom = r[i].high;
               z.bar_time = r[i + 1].time;
               z.displacement_atr = body / atr;
               z.bos_flag = bear_imp;
               if(z.top <= z.bottom) { z.reject_reason = "bad_bounds"; PushZone(z); continue; }
               if(BearMitigated(r, i, z.top))
               {
                  z.status = TG_ZONE_MITIGATED;
                  z.reject_reason = "fvg_fill";
               }
               else
               {
                  z.valid = true;
                  z.status = TG_ZONE_VALID;
                  z.audit_note = StringFormat("FVG bear gap=%.0fpts", gap_bear);
               }
               PushZone(z);
            }
         }
      }
   }

public:
   CZoneEngine()
   {
      m_htf = PERIOD_CURRENT;
      m_impulse_atr_mult = 0.60;
      m_min_fvg_points = 30;
      m_require_imbalance = false;
      m_lookback = 80;
      m_tap_atr_mult = 0.35;
     m_last_htf_bar = 0;
      m_require_idm_taken = false;
      m_idm_valid = false;
      m_idm_taken = false;
      m_zone_count = 0;
   }

   void Configure(const double impulse_atr_mult, const int min_fvg_points,
                  const bool require_imbalance, const int lookback, const double tap_atr_mult)
   {
      m_impulse_atr_mult = impulse_atr_mult;
      m_min_fvg_points = min_fvg_points;
      m_require_imbalance = require_imbalance;
      m_lookback = lookback;
      m_tap_atr_mult = tap_atr_mult;
   }

   void SetHTF(const ENUM_TIMEFRAMES htf) { m_htf = htf; }

   void SetIdmContext(const bool valid, const bool taken, const bool require_taken_for_ob)
   {
      m_idm_valid = valid;
      m_idm_taken = taken;
      m_require_idm_taken = require_taken_for_ob;
   }

   void Reset() { m_zone_count = 0; m_last_htf_bar = 0; }

   int ZoneCount() const { return m_zone_count; }

   bool Refresh(const string sym, STGZone &out_near, const double price, const bool log_audit)
   {
      ZeroMemory(out_near);
      datetime t = iTime(sym, m_htf, 1);
      if(t > 0 && t != m_last_htf_bar)
      {
         m_last_htf_bar = t;
         Scan(sym);
         if(log_audit)
         {
            for(int i = 0; i < m_zone_count; i++)
            {
               const STGZone z = m_zones[i];
               if(z.valid)
                  PrintFormat("[ThrustGrid][Zone] VALID kind=%d bull=%d %.5f-%.5f %s",
                              z.poi_kind, z.is_bull, z.bottom, z.top, z.audit_note);
               else if(z.reject_reason != "")
                  PrintFormat("[ThrustGrid][Zone] reject %s kind=%d", z.reject_reason, z.poi_kind);
            }
         }
      }

      double best_dist = 1e100;
      const double atr = AtrAt(sym, 1);
      const double tap = (atr > 0.0) ? atr * m_tap_atr_mult : SymbolInfoDouble(sym, SYMBOL_POINT) * 50;

      for(int i = 0; i < m_zone_count; i++)
      {
         if(!m_zones[i].valid) continue;
         if(price > m_zones[i].top + tap || price < m_zones[i].bottom - tap) continue;
         const double mid = (m_zones[i].top + m_zones[i].bottom) * 0.5;
         const double d = MathAbs(price - mid);
         if(d < best_dist)
         {
            best_dist = d;
            out_near = m_zones[i];
         }
      }
      return out_near.valid;
   }

   int HTFBias(const string sym)
   {
      MqlRates r[];
      if(CopyRates(sym, m_htf, 1, 30, r) < 30) return 0;
      ArraySetAsSeries(r, true);
      int last_sh = -1, last_sl = -1;
      for(int i = 5; i < 25; i++)
      {
         if(IsSwingHigh(r, i, 2, 2)) last_sh = i;
         if(IsSwingLow(r, i, 2, 2)) last_sl = i;
      }
      if(last_sh < 0 || last_sl < 0) return 0;
      if(r[1].close > r[last_sh].high) return 1;
      if(r[1].close < r[last_sl].low) return -1;
      if(r[1].close > r[last_sl].high && r[last_sh] < last_sl) return 1;
      if(r[1].close < r[last_sh].low && r[last_sl] < last_sh) return -1;
      return 0;
   }
};

#endif
