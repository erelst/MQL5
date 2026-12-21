// ThrustGrid/IdmEngine.mqh — IDM (inducement) HTF, aturan diskusi user
#ifndef THRUSTGRID_IDMENGINE_MQH
#define THRUSTGRID_IDMENGINE_MQH

struct STGIdmState
{
   bool     valid;
   bool     taken;          // tersapu setelah konfirmasi
   int      trend_dir;      // +1 up-leg, -1 down-leg
   double   level;
   double   valid_extreme;  // high valid (downtrend) atau low valid (uptrend)
   double   candidate_ext;  // calon low (downtrend) atau calon high (uptrend)
   double   retrace_pct;
   datetime confirm_time;
   string   audit;
};

class CIdmEngine
{
private:
   double          m_min_retrace_pct; // 0.15 = 15%
   bool            m_req_pivot;
   STGIdmState     m_st;

   bool IsInsideBar(const MqlRates &r[], const int i)
   {
      if(i + 1 >= ArraySize(r) || i < 1) return false;
      return (r[i].high <= r[i + 1].high && r[i].low >= r[i + 1].low);
   }

   bool IsPivotLow(const MqlRates &r[], const int p)
   {
      if(p < 1 || p + 1 >= ArraySize(r)) return false;
      return r[p].low < r[p - 1].low && r[p].low < r[p + 1].low;
   }

   bool IsPivotHigh(const MqlRates &r[], const int p)
   {
      if(p < 1 || p + 1 >= ArraySize(r)) return false;
      return r[p].high > r[p - 1].high && r[p].high > r[p + 1].high;
   }

public:
   CIdmEngine()
   {
      m_min_retrace_pct = 0.15;
      m_req_pivot = true;
      ZeroMemory(m_st);
   }

   void Configure(const double min_retrace_percent, const bool req_pivot)
   {
      m_min_retrace_pct = min_retrace_percent / 100.0;
      m_req_pivot = req_pivot;
   }

   void Reset() { ZeroMemory(m_st); }

   const STGIdmState &State() const { return m_st; }

   // Scan leg HTF: downtrend = valid High + calon Low; uptrend = valid Low + calon High
   void ScanLeg(const MqlRates &r[], const int lookback)
   {
      ZeroMemory(m_st);
      const int n = MathMin(lookback, ArraySize(r) - 3);
      if(n < 20) return;

      int sh = -1, sl = -1;
      for(int i = 5; i < n - 5; i++)
      {
         bool is_sh = true, is_sl = true;
         for(int k = 1; k <= 2; k++)
         {
            if(r[i].high <= r[i - k].high || r[i].high <= r[i + k].high) is_sh = false;
            if(r[i].low >= r[i - k].low || r[i].low >= r[i + k].low) is_sl = false;
         }
         if(is_sh) sh = i;
         if(is_sl) sl = i;
      }
      if(sh < 0 || sl < 0) return;

      const bool down_leg = (sl < sh); // low lebih baru dari high
      const bool up_leg   = (sh < sl);

      if(down_leg)
      {
         m_st.trend_dir = -1;
         m_st.valid_extreme = r[sh].high;
         int ext_i = sl;
         for(int j = 1; j < sl; j++)
            if(r[j].low < r[ext_i].low) ext_i = j;
         m_st.candidate_ext = r[ext_i].low;
         const double span = m_st.valid_extreme - m_st.candidate_ext;
         if(span <= 0.0) return;

         for(int p = ext_i + 1; p < sh; p++)
         {
            if(m_req_pivot && !IsPivotHigh(r, p)) continue;
            if(IsInsideBar(r, p)) continue;
            const double retrace = (r[p].high - m_st.candidate_ext) / span;
            if(retrace < m_min_retrace_pct) continue;
            bool intact = true;
            for(int k = p + 1; k <= ext_i; k++)
               if(r[k].high >= r[p].high) { intact = false; break; }
            if(!intact) continue;
            m_st.valid = true;
            m_st.level = r[p].high;
            m_st.retrace_pct = retrace * 100.0;
            m_st.confirm_time = r[p].time;
            m_st.audit = StringFormat("IDM bear retr=%.1f%% hi=%.5f lo=%.5f", m_st.retrace_pct, m_st.valid_extreme, m_st.candidate_ext);
            break;
         }
      }
      else if(up_leg)
      {
         m_st.trend_dir = 1;
         m_st.valid_extreme = r[sl].low;
         int ext_i = sh;
         for(int j = 1; j < sh; j++)
            if(r[j].high > r[ext_i].high) ext_i = j;
         m_st.candidate_ext = r[ext_i].high;
         const double span = m_st.candidate_ext - m_st.valid_extreme;
         if(span <= 0.0) return;

         for(int p = ext_i + 1; p < sl; p++)
         {
            if(m_req_pivot && !IsPivotLow(r, p)) continue;
            if(IsInsideBar(r, p)) continue;
            const double retrace = (m_st.candidate_ext - r[p].low) / span;
            if(retrace < m_min_retrace_pct) continue;
            bool intact = true;
            for(int k = p + 1; k <= ext_i; k++)
               if(r[k].low <= r[p].low) { intact = false; break; }
            if(!intact) continue;
            m_st.valid = true;
            m_st.level = r[p].low;
            m_st.retrace_pct = retrace * 100.0;
            m_st.confirm_time = r[p].time;
            m_st.audit = StringFormat("IDM bull retr=%.1f%% lo=%.5f hi=%.5f", m_st.retrace_pct, m_st.valid_extreme, m_st.candidate_ext);
            break;
         }
      }
   }

   void UpdateTaken(const MqlRates &r[])
   {
      if(!m_st.valid || m_st.taken) return;
      if(r[1].time <= m_st.confirm_time) return;
      if(m_st.trend_dir < 0 && r[1].high >= m_st.level) m_st.taken = true;
      if(m_st.trend_dir > 0 && r[1].low <= m_st.level) m_st.taken = true;
   }
};

#endif
