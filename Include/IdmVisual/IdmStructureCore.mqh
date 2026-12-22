// IdmVisual/IdmStructureCore.mqh — struktur chart-TF, CHoCH → IDM (greenfield, no 15%)
#ifndef IDM_STRUCTURE_CORE_MQH
#define IDM_STRUCTURE_CORE_MQH

#define IDM_MAX_EVENTS 32

struct SIdmEvent
{
   datetime choch_time;
   int      choch_dir;     // +1 bull CHoCH, -1 bear CHoCH
   datetime idm_time;
   double   level;
   int      leg_dir;       // +1 bull leg / IDM pivot low, -1 bear / pivot high
   bool     idm_confirmed;
   bool     idm_taken;
   datetime taken_time;
   bool     structure_valid; // true hanya setelah IDM taken
   double   valid_extreme;
   double   candidate_extreme;
   string   note;
};

inline bool Idm_IsPivotLow(const MqlRates &r[], const int p)
{
   if(p < 1 || p + 1 >= ArraySize(r)) return false;
   return r[p].low < r[p - 1].low && r[p].low < r[p + 1].low;
}

inline bool Idm_IsPivotHigh(const MqlRates &r[], const int p)
{
   if(p < 1 || p + 1 >= ArraySize(r)) return false;
   return r[p].high > r[p - 1].high && r[p].high > r[p + 1].high;
}

// ponytail: naungan parent + perantara breakout (downtrend: low<parent.low)
bool Idm_PassesShelter(const MqlRates &r[], const int p, const int valid_i, const int cand_i, const bool bear_leg)
{
   if(p <= cand_i || p >= valid_i) return false;
   for(int parent = p + 1; parent <= valid_i; parent++)
   {
      if(r[p].high > r[parent].high || r[p].low < r[parent].low)
         continue;
      bool exception = false;
      for(int mid = p + 1; mid < parent; mid++)
      {
         if(bear_leg && r[mid].low < r[parent].low) { exception = true; break; }
         if(!bear_leg && r[mid].high > r[parent].high) { exception = true; break; }
      }
      if(!exception) return false;
   }
   return true;
}

bool Idm_IntactAfterPivot(const MqlRates &r[], const int p, const int upto_newer, const bool bear_idm)
{
   for(int k = p - 1; k >= upto_newer; k--)
   {
      if(bear_idm && r[k].high >= r[p].high) return false;
      if(!bear_idm && r[k].low <= r[p].low) return false;
   }
   return true;
}

// CHoCH terakhir: scan bar lama → baru (indeks besar → kecil)
int Idm_FindLastCHoCH(const MqlRates &r[], const int count, int &out_dir)
{
   out_dir = 0;
   if(count < 30) return -1;
   int trend = 0;
   double prot_high = 0.0, prot_low = 0.0;
   int choch_i = -1;
   for(int i = count - 2; i >= 1; i--)
   {
      if(Idm_IsPivotHigh(r, i)) prot_high = r[i].high;
      if(Idm_IsPivotLow(r, i))  prot_low  = r[i].low;
      if(trend == 1 && prot_low > 0.0 && r[i].close < prot_low)
      {
         choch_i = i; out_dir = -1; trend = -1; prot_low = 0; prot_high = 0;
      }
      else if(trend == -1 && prot_high > 0.0 && r[i].close > prot_high)
      {
         choch_i = i; out_dir = 1; trend = 1; prot_low = 0; prot_high = 0;
      }
      else if(trend == 0)
      {
         if(prot_high > 0 && r[i].close > prot_high) trend = 1;
         else if(prot_low > 0 && r[i].close < prot_low) trend = -1;
      }
   }
   return choch_i;
}

int Idm_ReplayFromCHoCH(const MqlRates &r[], const int count, const int choch_i, const int choch_dir,
                        SIdmEvent &out_events[], const int max_events)
{
   ArrayResize(out_events, 0);
   if(choch_i < 1 || choch_dir == 0 || max_events < 1) return 0;

   int n_out = 0;
   int leg_dir = choch_dir;
   int valid_i = choch_i;
   double valid_ext = (leg_dir < 0) ? r[choch_i].high : r[choch_i].low;
   int cand_i = choch_i;
   double cand_ext = (leg_dir < 0) ? r[choch_i].low : r[choch_i].high;

   double idm_level = 0.0;
   int idm_p = -1;
   bool idm_ok = false;
   bool idm_taken = false;
   bool struct_valid = false;
   datetime idm_time = 0;
   datetime taken_time = 0;

   for(int j = choch_i - 1; j >= 1; j--)
   {
      if(leg_dir < 0)
      {
         if(r[j].low < cand_ext) { cand_ext = r[j].low; cand_i = j; }
         if(r[j].high > valid_ext) { valid_ext = r[j].high; valid_i = j; }
      }
      else
      {
         if(r[j].high > cand_ext) { cand_ext = r[j].high; cand_i = j; }
         if(r[j].low < valid_ext) { valid_ext = r[j].low; valid_i = j; }
      }

      if(!struct_valid)
      {
         if(!idm_ok)
         {
            const bool bear_idm = (leg_dir < 0);
            const int p_lo = MathMin(cand_i, valid_i);
            const int p_hi = MathMax(cand_i, valid_i);
            for(int p = p_hi - 1; p > p_lo; p--)
            {
               if(bear_idm && !Idm_IsPivotHigh(r, p)) continue;
               if(!bear_idm && !Idm_IsPivotLow(r, p)) continue;
               if(!Idm_PassesShelter(r, p, valid_i, cand_i, bear_idm)) continue;
               if(!Idm_IntactAfterPivot(r, p, j, bear_idm)) continue;
               idm_level = bear_idm ? r[p].high : r[p].low;
               idm_p = p;
               idm_time = r[p].time;
               idm_ok = true;
               break;
            }
         }
         if(idm_ok && !idm_taken)
         {
            if(leg_dir < 0 && r[j].high >= idm_level)
            {
               idm_taken = true; taken_time = r[j].time; struct_valid = true;
            }
            else if(leg_dir > 0 && r[j].low <= idm_level)
            {
               idm_taken = true; taken_time = r[j].time; struct_valid = true;
            }
         }
      }

      if(struct_valid && idm_ok && idm_taken && n_out < max_events)
      {
         SIdmEvent ev;
         ev.choch_time = r[choch_i].time;
         ev.choch_dir = choch_dir;
         ev.idm_time = idm_time;
         ev.level = idm_level;
         ev.leg_dir = leg_dir;
         ev.idm_confirmed = true;
         ev.idm_taken = true;
         ev.taken_time = taken_time;
         ev.structure_valid = true;
         ev.valid_extreme = valid_ext;
         ev.candidate_extreme = cand_ext;
         ev.note = (leg_dir < 0) ? "bear IDM" : "bull IDM";
         ArrayResize(out_events, n_out + 1);
         out_events[n_out++] = ev;
         struct_valid = false; idm_ok = false; idm_taken = false; idm_p = -1;
      }
   }

   if(!idm_ok && n_out < max_events)
   {
      const bool bear_idm = (leg_dir < 0);
      const int p_lo = MathMin(cand_i, valid_i);
      const int p_hi = MathMax(cand_i, valid_i);
      for(int p = p_hi - 1; p > p_lo; p--)
      {
         if(bear_idm && !Idm_IsPivotHigh(r, p)) continue;
         if(!bear_idm && !Idm_IsPivotLow(r, p)) continue;
         if(!Idm_PassesShelter(r, p, valid_i, cand_i, bear_idm)) continue;
         if(!Idm_IntactAfterPivot(r, p, 1, bear_idm)) continue;
         SIdmEvent ev;
         ev.choch_time = r[choch_i].time;
         ev.choch_dir = choch_dir;
         ev.idm_time = r[p].time;
         ev.level = bear_idm ? r[p].high : r[p].low;
         ev.leg_dir = leg_dir;
         ev.idm_confirmed = true;
         ev.idm_taken = false;
         ev.taken_time = 0;
         ev.structure_valid = false;
         ev.valid_extreme = valid_ext;
         ev.candidate_extreme = cand_ext;
         ev.note = "menunggu taken";
         ArrayResize(out_events, n_out + 1);
         out_events[n_out++] = ev;
         break;
      }
   }
   else if(idm_ok && !idm_taken && n_out < max_events)
   {
      SIdmEvent ev;
      ev.choch_time = r[choch_i].time;
      ev.choch_dir = choch_dir;
      ev.idm_time = idm_time;
      ev.level = idm_level;
      ev.leg_dir = leg_dir;
      ev.idm_confirmed = true;
      ev.idm_taken = false;
      ev.taken_time = 0;
      ev.structure_valid = false;
      ev.valid_extreme = valid_ext;
      ev.candidate_extreme = cand_ext;
      ev.note = "menunggu taken";
      ArrayResize(out_events, n_out + 1);
      out_events[n_out++] = ev;
   }

   return n_out;
}

#endif
