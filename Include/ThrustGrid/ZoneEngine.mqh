// ThrustGrid/ZoneEngine.mqh — scan HTF (fase 2; stub)
#ifndef THRUSTGRID_ZONEENGINE_MQH
#define THRUSTGRID_ZONEENGINE_MQH

struct STGZone
{
   double   top;
   double   bottom;
   bool     is_bull;
   bool     valid;
   int      poi_kind;
   datetime bar_time;
   string   audit_note;
};

class CZoneEngine
{
private:
   ENUM_TIMEFRAMES m_htf;

public:
   void SetHTF(const ENUM_TIMEFRAMES htf) { m_htf = htf; }

   // TODO fase 2: OB/FVG/sweep dengan audit trail
   bool Refresh(const string sym, STGZone &out_near, const double price)
   {
      ZeroMemory(out_near);
      out_near.valid = false;
      out_near.audit_note = "stub";
      return false;
   }

   int HTFBias(const string sym)
   {
      MqlRates r[];
      if(CopyRates(sym, m_htf, 1, 5, r) < 5) return 0;
      ArraySetAsSeries(r, true);
      if(r[0].close > r[4].close) return 1;
      if(r[0].close < r[4].close) return -1;
      return 0;
   }
};

#endif
