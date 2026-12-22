//+------------------------------------------------------------------+
//| IDM_Structure.mq5 — garis IDM pada TF chart (bukan ThrustGrid)    |
//+------------------------------------------------------------------+
#property copyright "ThrustGrid project"
#property version   "1.0.0"
#property indicator_chart_window
#property indicator_plots 0

#include <IdmVisual/IdmStructureCore.mqh>

input int    InpLookback     = 500;
input int    InpMaxLines     = 3;
input color  InpColorPending = clrOrange;
input color  InpColorTaken   = clrLime;
input color  InpColorChoch   = clrMagenta;
input int    InpLineWidth    = 2;

const string OBJ_PFX = "IDMSTR_";

void DeleteObjects()
{
   const int total = ObjectsTotal(0, 0, -1);
   for(int i = total - 1; i >= 0; i--)
   {
      string name = ObjectName(0, i, 0, -1);
      if(StringFind(name, OBJ_PFX) == 0)
         ObjectDelete(0, name);
   }
}

bool HLine(const string name, const datetime t1, const double price, const color col, const ENUM_LINE_STYLE style)
{
   if(ObjectFind(0, name) < 0)
   {
      if(!ObjectCreate(0, name, OBJ_TREND, 0, t1, price, TimeCurrent(), price))
         return false;
   }
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, true);
   ObjectSetInteger(0, name, OBJPROP_COLOR, col);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, InpLineWidth);
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   ObjectSetDouble(0, name, OBJPROP_PRICE, 0, price);
   ObjectSetDouble(0, name, OBJPROP_PRICE, 1, price);
   ObjectSetInteger(0, name, OBJPROP_TIME, 0, t1);
   ObjectSetInteger(0, name, OBJPROP_TIME, 1, TimeCurrent());
   ObjectSetString(0, name, OBJPROP_TOOLTIP, name);
   return true;
}

void LabelAt(const string name, const datetime t, const double price, const string text, const color col)
{
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_TEXT, 0, t, price);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_COLOR, col);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 8);
}

int OnInit()
{
   IndicatorSetString(INDICATOR_SHORTNAME, "IDM Structure (" + EnumToString(_Period) + ")");
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   DeleteObjects();
}

int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long &tick_volume[],
                const long &volume[],
                const int &spread[])
{
   if(rates_total < 50) return 0;

   MqlRates rates[];
   const int need = MathMin(InpLookback, rates_total);
   if(CopyRates(_Symbol, _Period, 0, need, rates) < need) return prev_calculated;
   ArraySetAsSeries(rates, true);

   int choch_dir = 0;
   const int choch_i = Idm_FindLastCHoCH(rates, need, choch_dir);

   SIdmEvent ev[];
   const int n = Idm_ReplayFromCHoCH(rates, need, choch_i, choch_dir, ev, InpMaxLines);

   DeleteObjects();

   if(choch_i >= 1)
   {
      const string cn = OBJ_PFX + "CHoCH";
      const double cy = (choch_dir < 0) ? rates[choch_i].high : rates[choch_i].low;
      LabelAt(cn, rates[choch_i].time, cy,
              (choch_dir < 0) ? "CHoCH↓" : "CHoCH↑", InpColorChoch);
   }

   for(int i = 0; i < n; i++)
   {
      const string ln = OBJ_PFX + "L" + IntegerToString(i);
      const color col = ev[i].idm_taken ? InpColorTaken : InpColorPending;
      const ENUM_LINE_STYLE st = ev[i].idm_taken ? STYLE_SOLID : STYLE_DOT;
      HLine(ln, ev[i].idm_time, ev[i].level, col, st);
      string tag = StringFormat("IDM %s @%.5f", ev[i].note, ev[i].level);
      if(ev[i].structure_valid)
         tag += " | struktur VALID";
      LabelAt(ln + "_t", ev[i].idm_time, ev[i].level, tag, col);
   }

   if(n == 0 && choch_i < 1)
      Comment("IDM Structure: CHoCH belum terdeteksi (perlu lookback lebih)");
   else
      Comment(StringFormat("IDM Structure %s | CHoCH %s | event=%d",
                           EnumToString(_Period),
                           choch_i >= 1 ? TimeToString(rates[choch_i].time) : "—",
                           n));

   return rates_total;
}
