// ThrustGrid/TimeframeMap.mqh
#ifndef THRUSTGRID_TIMEFRAMEMAP_MQH
#define THRUSTGRID_TIMEFRAMEMAP_MQH

// Struktur HTF untuk chart LTF (diskusi: M1→M15, M5→H1, …)
ENUM_TIMEFRAMES TG_StructureTF(const ENUM_TIMEFRAMES ltf)
{
   switch(ltf)
   {
      case PERIOD_M1:  return PERIOD_M15;
      case PERIOD_M2:  return PERIOD_M30;
      case PERIOD_M3:  return PERIOD_M15;
      case PERIOD_M4:  return PERIOD_H1;
      case PERIOD_M5:  return PERIOD_H1;
      case PERIOD_M6:  return PERIOD_H1;
      case PERIOD_M10: return PERIOD_H2;
      case PERIOD_M12: return PERIOD_H3;
      case PERIOD_M15: return PERIOD_H4;
      case PERIOD_M20: return PERIOD_H5;
      case PERIOD_M30: return PERIOD_H8;
      case PERIOD_H1:  return PERIOD_D1;
      case PERIOD_H2:  return PERIOD_D1;
      case PERIOD_H3:  return PERIOD_D1;
      case PERIOD_H4:  return PERIOD_D1;
      case PERIOD_H6:  return PERIOD_D1;
      case PERIOD_H8:  return PERIOD_D1;
      case PERIOD_H12: return PERIOD_W1;
      default:         return ltf;
   }
}

string TG_TimeframeToTag(const ENUM_TIMEFRAMES tf)
{
   switch(tf)
   {
      case PERIOD_M1:  return "M1";
      case PERIOD_M5:  return "M5";
      case PERIOD_M15: return "M15";
      case PERIOD_H1:  return "H1";
      case PERIOD_H4:  return "H4";
      case PERIOD_D1:  return "D1";
      default:         return "TF";
   }
}

#endif
