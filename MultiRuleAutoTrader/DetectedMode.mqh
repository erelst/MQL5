//+------------------------------------------------------------------+
//| Detected Mode: manual pending -> child rules + marker pendings    |
//+------------------------------------------------------------------+
#ifndef MR_DETECTED_MODE_MQH
#define MR_DETECTED_MODE_MQH

#define MR_DET_COMMENT_TAG "DET"

bool DetectedOrderTypeOk(const ENUM_ORDER_TYPE t)
{
   return (t == ORDER_TYPE_BUY_LIMIT || t == ORDER_TYPE_SELL_LIMIT ||
           t == ORDER_TYPE_BUY_STOP || t == ORDER_TYPE_SELL_STOP);
}

bool IsDetectedParentRule(const int r)
{
   return (r >= 0 && r < ArraySize(g_rules) && g_rules[r].detected_mode);
}

bool IsDetectedChildRule(const int r)
{
   return (r >= 0 && r < ArraySize(g_rules) && g_rules[r].detected_parent_idx >= 0);
}

void InitDetectedFields(AutoTraderRule &rule)
{
   rule.detected_mode            = false;
   rule.detected_parent_idx      = -1;
   rule.detected_source_id       = 0;
   rule.detected_marker_ticket   = 0;
   rule.detected_range_width     = 0.0;
   rule.detected_has_range       = false;
   rule.detected_range_high_side = true;
   rule.detected_marker_type     = ORDER_TYPE_BUY_LIMIT;
   rule.detected_anchor_price    = 0.0;
   rule.detected_marker_price    = 0.0;
}

bool DetectedParentSymbolMatch(const int parent, const string sym)
{
   string ps = g_rules[parent].symbol;
   StringToUpper(ps);
   if(ps == "ALL") return true;
   return (StringCompare(g_rules[parent].symbol, sym, false) == 0);
}

int DetectedFindChildBySourceId(const ulong source_id)
{
   for(int i = 0; i < ArraySize(g_rules); i++)
   {
      if(g_rules[i].detected_source_id == source_id && source_id > 0)
         return i;
   }
   return -1;
}

ENUM_TRADE_DIRECTION DetectedDirectionFromOrderType(const ENUM_ORDER_TYPE t)
{
   if(t == ORDER_TYPE_BUY_LIMIT || t == ORDER_TYPE_BUY_STOP) return TRADE_DIR_BUY;
   return TRADE_DIR_SELL;
}

string DetectedFmtPrice(const double p, const int digits)
{
   return DoubleToString(p, digits);
}

void DetectedApplyBounds(const int r)
{
   if(!IsDetectedChildRule(r)) return;
   int digits = (int)SymbolInfoInteger(g_rules[r].symbol, SYMBOL_DIGITS);
   double anchor = g_rules[r].detected_anchor_price;
   ENUM_ORDER_TYPE ot = g_rules[r].detected_marker_type;
   g_rules[r].bull_price_filter = "ALL";
   g_rules[r].bear_price_filter = "ALL";

   if(g_rules[r].detected_has_range)
   {
      double w = g_rules[r].detected_range_width;
      double lo, hi;
      if(g_rules[r].detected_range_high_side)
      {
         lo = anchor;
         hi = anchor + w;
      }
      else
      {
         lo = anchor - w;
         hi = anchor;
      }
      string band = DetectedFmtPrice(lo, digits) + "-" + DetectedFmtPrice(hi, digits);
      if(ot == ORDER_TYPE_BUY_LIMIT || ot == ORDER_TYPE_BUY_STOP)
         g_rules[r].bull_price_filter = band;
      else
         g_rules[r].bear_price_filter = band;
      return;
   }

   if(ot == ORDER_TYPE_SELL_LIMIT)
      g_rules[r].bear_price_filter = ">" + DetectedFmtPrice(anchor, digits);
   else if(ot == ORDER_TYPE_SELL_STOP)
      g_rules[r].bear_price_filter = "<" + DetectedFmtPrice(anchor, digits);
   else if(ot == ORDER_TYPE_BUY_LIMIT)
      g_rules[r].bull_price_filter = "<" + DetectedFmtPrice(anchor, digits);
   else if(ot == ORDER_TYPE_BUY_STOP)
      g_rules[r].bull_price_filter = ">" + DetectedFmtPrice(anchor, digits);
}

double DetectedFullAtr(const string sym, const ENUM_TIMEFRAMES tf)
{
   double atr50 = CalculateATR50(sym, AtrBaseTF(tf), InpATRPeriod);
   if(atr50 <= 0.0) return 0.0;
   return atr50 * 2.0;
}

double DetectedMarkerPriceFromUser(const ENUM_ORDER_TYPE ot, const double user_p, const double atr_full, const int digits)
{
   double d = 2.0 * atr_full;
   switch(ot)
   {
      case ORDER_TYPE_SELL_LIMIT: return NormalizeDouble(user_p + d, digits);
      case ORDER_TYPE_BUY_LIMIT:  return NormalizeDouble(user_p - d, digits);
      case ORDER_TYPE_SELL_STOP:  return NormalizeDouble(user_p - d, digits);
      case ORDER_TYPE_BUY_STOP:   return NormalizeDouble(user_p + d, digits);
      default: return user_p;
   }
}

bool DetectedOrderAlive(const ulong ticket)
{
   if(ticket == 0) return false;
   return OrderSelect(ticket);
}

bool DetectedMarkerOverlapsSl(const int child_idx, const double sl_price, const bool is_buy)
{
   double m = g_rules[child_idx].detected_marker_price;
   if(m <= 0.0 || sl_price <= 0.0) return false;
   double eps = SymbolInfoDouble(g_rules[child_idx].symbol, SYMBOL_POINT) * 2.0;
   if(is_buy)
      return (sl_price >= m - eps);
   return (sl_price <= m + eps);
}

int DetectedCountOpenForRule(const int rule_idx)
{
   string sym = g_rules[rule_idx].symbol;
   string needle = StringFormat("R%d", rule_idx + 1);
   int cnt = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i)) continue;
      if(m_position.Magic() != InpMagicNumber) continue;
      if(m_position.Symbol() != sym) continue;
      if(StringFind(m_position.Comment(), needle) != 0) continue;
      cnt++;
   }
   return cnt;
}

void DetectedDeleteMarker(const int child_idx)
{
   ulong t = g_rules[child_idx].detected_marker_ticket;
   if(t > 0 && OrderSelect(t))
   {
      if(OrderGetInteger(ORDER_MAGIC) == InpMagicNumber)
         m_trade.OrderDelete(t);
   }
   g_rules[child_idx].detected_marker_ticket = 0;
}

void DetectedFixParentIndicesAfterRemove(const int removed_idx)
{
   for(int i = 0; i < ArraySize(g_rules); i++)
   {
      if(g_rules[i].detected_parent_idx > removed_idx)
         g_rules[i].detected_parent_idx--;
      else if(g_rules[i].detected_parent_idx == removed_idx)
         g_rules[i].detected_parent_idx = -1;
   }
   if(g_editing_rule_idx > removed_idx) g_editing_rule_idx--;
   else if(g_editing_rule_idx == removed_idx) g_editing_rule_idx = -1;
   if(g_selected_rule_idx > removed_idx) g_selected_rule_idx--;
   else if(g_selected_rule_idx == removed_idx && ArraySize(g_rules) > 0)
      g_selected_rule_idx = MathMin(g_selected_rule_idx, ArraySize(g_rules) - 1);
}

void DetectedInsertRuleAt(const int at_idx, const AutoTraderRule &rule)
{
   int n = ArraySize(g_rules);
   ArrayResize(g_rules, n + 1);
   for(int i = n; i > at_idx; i--)
      g_rules[i] = g_rules[i - 1];
   g_rules[at_idx] = rule;
   for(int i = 0; i < ArraySize(g_rules); i++)
   {
      if(i == at_idx) continue;
      if(g_rules[i].detected_parent_idx >= at_idx)
         g_rules[i].detected_parent_idx++;
   }
}

void DetectedRemoveChildRule(const int child_idx)
{
   if(!IsDetectedChildRule(child_idx)) return;
   DetectedDeleteMarker(child_idx);
   int n = ArraySize(g_rules);
   for(int i = child_idx; i < n - 1; i++)
      g_rules[i] = g_rules[i + 1];
   ArrayResize(g_rules, n - 1);
   DetectedFixParentIndicesAfterRemove(child_idx);
}

void DetectedCopyTemplateFromParent(const int parent_idx, AutoTraderRule &child)
{
   child = g_rules[parent_idx];
   child.detected_mode = false;
   child.detected_parent_idx = parent_idx;
   child.detected_source_id = 0;
   child.detected_marker_ticket = 0;
   child.detected_range_width = 0.0;
   child.detected_has_range = false;
   child.detected_anchor_price = 0.0;
   child.detected_marker_price = 0.0;
   child.orders_opened_count = 0;
   child.active = true;
   child.bull_bound_entered_time = 0;
   child.bear_bound_entered_time = 0;
   child.bull_bound_exit_time = 0;
   child.bear_bound_exit_time = 0;
   for(int k = 0; k < 2; k++)
   {
      child.last_bull_bar[k] = 0;
      child.last_bear_bar[k] = 0;
      child.bull_last_checked_bar[k] = 0;
      child.bear_last_checked_bar[k] = 0;
   }
   child.buy_loss_lock = false;
   child.sell_loss_lock = false;
   ArmRuleStartGuard(child);
}

bool DetectedPlaceMarkerPending(const int child_idx)
{
   string sym = g_rules[child_idx].symbol;
   ENUM_TIMEFRAMES tf = g_rules[child_idx].timeframe;
   ENUM_ORDER_TYPE ot = g_rules[child_idx].detected_marker_type;
   double price = g_rules[child_idx].detected_marker_price;
   if(!m_symbol_info.Name(sym)) return false;
   m_symbol_info.RefreshRates();
   int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double spread = m_symbol_info.Ask() - m_symbol_info.Bid();
   ENUM_POSITION_TYPE ptype = (ot == ORDER_TYPE_BUY_LIMIT || ot == ORDER_TYPE_BUY_STOP) ? POSITION_TYPE_BUY : POSITION_TYPE_SELL;
   double sl = ComputeStopLossPrice(sym, tf, ptype, price, price, spread, digits,
                                    SL_MODE_ATR_PCT, 50.0, "", "", child_idx);
   double lot = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   string cmt = StringFormat("R%d %s", child_idx + 1, MR_DET_COMMENT_TAG);
   if(StringLen(cmt) > 31) cmt = StringFormat("R%dDET", child_idx + 1);
   m_trade.SetExpertMagicNumber(InpMagicNumber);
   bool ok = false;
   if(ot == ORDER_TYPE_BUY_LIMIT)
      ok = m_trade.BuyLimit(lot, price, sym, sl, 0.0, ORDER_TIME_GTC, 0, cmt);
   else if(ot == ORDER_TYPE_SELL_LIMIT)
      ok = m_trade.SellLimit(lot, price, sym, sl, 0.0, ORDER_TIME_GTC, 0, cmt);
   else if(ot == ORDER_TYPE_BUY_STOP)
      ok = m_trade.BuyStop(lot, price, sym, sl, 0.0, ORDER_TIME_GTC, 0, cmt);
   else if(ot == ORDER_TYPE_SELL_STOP)
      ok = m_trade.SellStop(lot, price, sym, sl, 0.0, ORDER_TIME_GTC, 0, cmt);
   if(!ok)
      return false;
   g_rules[child_idx].detected_marker_ticket = m_trade.ResultOrder();
   return (g_rules[child_idx].detected_marker_ticket > 0);
}

bool DetectedShiftMarkerAwayFromSl(const int child_idx, const double sl_price, const double atr_full)
{
   if(!DetectedOrderAlive(g_rules[child_idx].detected_marker_ticket)) return false;
   string sym = g_rules[child_idx].symbol;
   int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   ENUM_ORDER_TYPE ot = g_rules[child_idx].detected_marker_type;
   double new_p = g_rules[child_idx].detected_marker_price;
   bool is_buy = (ot == ORDER_TYPE_BUY_LIMIT || ot == ORDER_TYPE_BUY_STOP);
   if(is_buy)
      new_p = NormalizeDouble(sl_price - atr_full, digits);
   else
      new_p = NormalizeDouble(sl_price + atr_full, digits);
   if(MathAbs(new_p - g_rules[child_idx].detected_marker_price) < SymbolInfoDouble(sym, SYMBOL_POINT))
      return false;
   ulong ticket = g_rules[child_idx].detected_marker_ticket;
   if(!OrderSelect(ticket)) return false;
   double tp = OrderGetDouble(ORDER_TP);
   ENUM_TIMEFRAMES tf = g_rules[child_idx].timeframe;
   m_symbol_info.RefreshRates();
   double spread = m_symbol_info.Ask() - m_symbol_info.Bid();
   ENUM_POSITION_TYPE ptype = is_buy ? POSITION_TYPE_BUY : POSITION_TYPE_SELL;
   double new_sl = ComputeStopLossPrice(sym, tf, ptype, new_p, new_p, spread, digits,
                                        SL_MODE_ATR_PCT, 50.0, "", "", child_idx);
   if(m_trade.OrderModify(ticket, new_p, new_sl, tp, ORDER_TIME_GTC, 0))
   {
      g_rules[child_idx].detected_marker_price = new_p;
      return true;
   }
   return false;
}

void DetectedHandoffToMarker(const int child_idx, const double atr_full)
{
   if(g_rules[child_idx].orders_opened_count > 0) return;
   double marker_p = g_rules[child_idx].detected_marker_price;
   if(marker_p <= 0.0) return;
   if(!m_symbol_info.Name(g_rules[child_idx].symbol)) return;
   m_symbol_info.RefreshRates();
   double ask = m_symbol_info.Ask();
   double bid = m_symbol_info.Bid();
   double dist = MathMin(MathAbs(ask - marker_p), MathAbs(bid - marker_p));
   if(dist > 0.5 * atr_full) return;

   DetectedDeleteMarker(child_idx);
   g_rules[child_idx].detected_anchor_price = marker_p;
   DetectedApplyBounds(child_idx);
   g_rules[child_idx].bull_bound_entered_time = 0;
   g_rules[child_idx].bear_bound_entered_time = 0;
   g_rules[child_idx].bull_bound_exit_time = 0;
   g_rules[child_idx].bear_bound_exit_time = 0;

   int digits = (int)SymbolInfoInteger(g_rules[child_idx].symbol, SYMBOL_DIGITS);
   ENUM_ORDER_TYPE ot = g_rules[child_idx].detected_marker_type;
   double new_marker = DetectedMarkerPriceFromUser(ot, marker_p, atr_full, digits);
   g_rules[child_idx].detected_marker_price = new_marker;
   DetectedPlaceMarkerPending(child_idx);
   SaveStateToFile();
   UpdateDashboardUI();
}

void DetectedTryAdoptManualPending(const int parent_idx, const ulong order_ticket)
{
   if(!IsDetectedParentRule(parent_idx) || !g_rules[parent_idx].active) return;
   if(DetectedFindChildBySourceId(order_ticket) >= 0) return;
   if(!OrderSelect(order_ticket)) return;
   if(OrderGetInteger(ORDER_MAGIC) != 0) return;
   string sym = OrderGetString(ORDER_SYMBOL);
   SymbolSelect(sym, true);
   if(!DetectedParentSymbolMatch(parent_idx, sym)) return;
   ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
   if(!DetectedOrderTypeOk(ot)) return;

   double user_p = OrderGetDouble(ORDER_PRICE_OPEN);
   double user_sl = OrderGetDouble(ORDER_SL);
   if(!m_trade.OrderDelete(order_ticket))
      return;

   ENUM_TIMEFRAMES tf = g_rules[parent_idx].timeframe;
   double atr_full = DetectedFullAtr(sym, tf);
   if(atr_full <= 0.0) return;
   int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);

   AutoTraderRule child;
   DetectedCopyTemplateFromParent(parent_idx, child);
   child.symbol = sym;
   child.direction = DetectedDirectionFromOrderType(ot);
   child.detected_source_id = order_ticket;
   child.detected_marker_type = ot;
   child.detected_anchor_price = user_p;
   child.detected_has_range = (user_sl > 0.0);
   if(child.detected_has_range)
   {
      child.detected_range_width = MathAbs(user_p - user_sl);
      child.detected_range_high_side = (user_sl > user_p);
   }
   child.detected_marker_price = DetectedMarkerPriceFromUser(ot, user_p, atr_full, digits);
   DetectedApplyBounds(child);

   int insert_at = parent_idx + 1;
   while(insert_at < ArraySize(g_rules) && g_rules[insert_at].detected_parent_idx == parent_idx)
      insert_at++;
   DetectedInsertRuleAt(insert_at, child);
   int child_idx = insert_at;
   g_rules[child_idx].detected_source_id = order_ticket;
   DetectedPlaceMarkerPending(child_idx);
   SyncTrackingConfigForRule(child_idx);
   SaveStateToFile();
   UpdateDashboardUI();
   PrintFormat("Detected Mode: child rule #%d from manual pending on %s", child_idx + 1, sym);
}

void DetectedCleanupChild(const int child_idx)
{
   bool marker = DetectedOrderAlive(g_rules[child_idx].detected_marker_ticket);
   int pos_cnt = DetectedCountOpenForRule(child_idx);
   if(marker || pos_cnt > 0) return;
   DetectedRemoveChildRule(child_idx);
   SaveStateToFile();
   UpdateDashboardUI();
}

void DetectedCheckOverlapAll(const int child_idx)
{
   if(!IsDetectedChildRule(child_idx)) return;
   if(!DetectedOrderAlive(g_rules[child_idx].detected_marker_ticket)) return;
   string sym = g_rules[child_idx].symbol;
   string needle = StringFormat("R%d", child_idx + 1);
   ENUM_TIMEFRAMES tf = g_rules[child_idx].timeframe;
   double atr_full = DetectedFullAtr(sym, tf);
   if(atr_full <= 0.0) return;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i)) continue;
      if(m_position.Magic() != InpMagicNumber) continue;
      if(m_position.Symbol() != sym) continue;
      if(StringFind(m_position.Comment(), needle) != 0) continue;
      if(StringFind(m_position.Comment(), MR_DET_COMMENT_TAG) >= 0) continue;
      double sl = m_position.StopLoss();
      bool is_buy = (m_position.PositionType() == POSITION_TYPE_BUY);
      if(DetectedMarkerOverlapsSl(child_idx, sl, is_buy))
      {
         if(DetectedShiftMarkerAwayFromSl(child_idx, sl, atr_full))
            SaveStateToFile();
      }
   }
}

void DetectedReconcileMarkerTicket(const int child_idx)
{
   if(DetectedOrderAlive(g_rules[child_idx].detected_marker_ticket)) return;
   string sym = g_rules[child_idx].symbol;
   string needle = StringFormat("R%d", child_idx + 1);
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong t = OrderGetTicket(i);
      if(t == 0 || !OrderSelect(t)) continue;
      if(OrderGetInteger(ORDER_MAGIC) != InpMagicNumber) continue;
      if(OrderGetString(ORDER_SYMBOL) != sym) continue;
      if(StringFind(OrderGetString(ORDER_COMMENT), needle) < 0) continue;
      if(StringFind(OrderGetString(ORDER_COMMENT), MR_DET_COMMENT_TAG) < 0) continue;
      g_rules[child_idx].detected_marker_ticket = t;
      g_rules[child_idx].detected_marker_price = OrderGetDouble(ORDER_PRICE_OPEN);
      return;
   }
}

void ProcessDetectedModeEngine()
{
   for(int c = ArraySize(g_rules) - 1; c >= 0; c--)
   {
      if(!IsDetectedChildRule(c)) continue;
      DetectedReconcileMarkerTicket(c);
      DetectedCleanupChild(c);
   }

   for(int p = 0; p < ArraySize(g_rules); p++)
   {
      if(!IsDetectedParentRule(p) || !g_rules[p].active) continue;
      for(int o = OrdersTotal() - 1; o >= 0; o--)
      {
         ulong t = OrderGetTicket(o);
         if(t == 0 || !OrderSelect(t)) continue;
         DetectedTryAdoptManualPending(p, t);
      }
   }

   for(int c = 0; c < ArraySize(g_rules); c++)
   {
      if(!IsDetectedChildRule(c) || !g_rules[c].active) continue;
      int parent = g_rules[c].detected_parent_idx;
      if(parent < 0 || parent >= ArraySize(g_rules) || !g_rules[parent].active) continue;
      string sym = g_rules[c].symbol;
      ENUM_TIMEFRAMES tf = g_rules[c].timeframe;
      double atr_full = DetectedFullAtr(sym, tf);
      if(atr_full > 0.0)
         DetectedHandoffToMarker(c, atr_full);
      DetectedCheckOverlapAll(c);
   }
}

void DetectedRemoveParentAndChildren(const int parent_idx)
{
   for(int c = ArraySize(g_rules) - 1; c >= 0; c--)
   {
      if(IsDetectedChildRule(c) && g_rules[c].detected_parent_idx == parent_idx)
         DetectedRemoveChildRule(c);
   }
}

#endif
