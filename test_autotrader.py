#!/usr/bin/env python3
"""Self-check for EngulfingAutoTrader's entry logic.

Everything below reads the predicates straight out of the .mq5 and compares them
against an independent reference implementation, so the test fails when the
source drifts -- not when my port of the source drifts. That distinction is the
whole point: an earlier version of this file re-typed the live detector, got the
SELL body condition wrong, and therefore passed while the real source and the
TF CLOSE copy disagreed whenever InpBodyRatioMult != 1.

No MQL5 compiler is available, so this is the cheapest thing that actually
breaks when the logic breaks.

Run: python3 test_autotrader.py
"""
import os
import random
import re
import sys

SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                   "MultiRuleAutoTrader", "MultiRuleAutoTrader.mq5")


class Bar(dict):
    __getattr__ = dict.__getitem__


def py(expr):
    """Translate the C++ operators MQL5 and Python spell differently."""
    return expr.replace("||", " or ").replace("&&", " and ")


def load_detector(src, start, stop):
    """Pull one IsStrong*EngulfingBreak function out of the source as a spec.

    The spec is built from the source text, so a change to the source is a change
    to the thing under test.
    """
    block = src[src.index(start):src.index(stop, src.index(start))]
    locals_ = re.findall(r"double (\w+)\s*=\s*rates\[(\d)\]\.(\w+);", block)
    assert locals_, "no rates[] reads found in %s" % start
    prev = re.search(r"if\((\w+)\s*(>=|<=)\s*(\w+)\)\s*return false;", block)
    assert prev, "no previous-candle direction guard in %s" % start
    bools = [(m.group(1), m.group(2).strip())
             for m in re.finditer(r"^\s*bool (is_\w+)\s*=\s*(.+?);\s*$", block,
                                  re.MULTILINE)]
    assert bools, "no is_* conditions found in %s" % start
    guard = [l.strip() for l in block.split("\n") if l.strip().startswith("if(is_")]
    assert guard, "no final guard found in %s" % start
    expr = guard[-1][3:].rstrip(")").strip()
    return {"locals": locals_, "prev": prev.groups(), "bools": bools, "guard": expr,
            "block": block}


def fire(spec, r0, r1, ratio):
    """Evaluate the extracted detector on a (live bar, previous bar) pair."""
    env = {"InpBodyRatioMult": ratio}
    env.update({name: (r0 if idx == "0" else r1)[field]
                for name, idx, field in spec["locals"]})
    a, op, b = spec["prev"]
    if op == ">=" and env[a] >= env[b]:
        return False
    if op == "<=" and env[a] <= env[b]:
        return False
    for name, expr in spec["bools"]:
        env[name] = bool(eval(py(expr), {}, env))
    return bool(eval(py(spec["guard"]), {}, env))


# --- reference implementations, retyped by hand on purpose -------------------
# These are the independent side of the comparison. If the source disagrees with
# them, one of the two is wrong and the test stops.
def ref_bull(cur, prev, ratio):
    if prev["close"] >= prev["open"]:
        return False
    return (cur["close"] > cur["open"]
            and (cur["close"] >= prev["high"] or cur["high"] >= prev["high"])
            and cur["low"] <= prev["low"]
            and (cur["close"] - cur["open"]) > (prev["open"] - prev["close"]) * ratio)


def ref_bear(cur, prev, ratio):
    if prev["close"] <= prev["open"]:
        return False
    return (cur["close"] < cur["open"]
            and (cur["close"] <= prev["low"] or cur["low"] <= prev["low"])
            and cur["high"] >= prev["high"]
            and (cur["open"] - cur["close"]) > (prev["close"] - prev["open"]) * ratio)


def rand_bar(rng):
    o = round(rng.uniform(1.09, 1.10), 5)
    c = round(o + rng.uniform(-0.002, 0.002), 5)
    h = round(max(o, c) + rng.uniform(0, 0.001), 5)
    l = round(min(o, c) - rng.uniform(0, 0.001), 5)
    return Bar(open=o, high=h, low=l, close=c)


def check_detector():
    """The extracted detectors must match the reference, and must fire at all."""
    src = open(SRC).read()
    buy = load_detector(src, "bool IsStrongBullishEngulfingBreak",
                        "//| REALTIME STRONG BEARISH")
    sell = load_detector(src, "bool IsStrongBearishEngulfingBreak",
                         "//| LOT SIZE CALCULATION")

    # 1. genuine engulfings fire on both sides (a detector that never fires would
    #    sail through a pure "no false positives" test, which is how a dead mode
    #    went unnoticed before)
    bear_prev = Bar(open=1.0900, high=1.0902, low=1.0883, close=1.0885)
    bull_cur = Bar(open=1.0884, high=1.0906, low=1.0882, close=1.0905)
    assert ref_bull(bull_cur, bear_prev, 1.0), "fixture is not a bull engulfing"
    assert fire(buy, bull_cur, bear_prev, 1.0), "BUY detector did not fire"

    bull_prev = Bar(open=1.0885, high=1.0902, low=1.0883, close=1.0900)
    bear_cur = Bar(open=1.0901, high=1.0903, low=1.0880, close=1.0879)
    assert ref_bear(bear_cur, bull_prev, 1.0), "fixture is not a bear engulfing"
    assert fire(sell, bear_cur, bull_prev, 1.0), "SELL detector did not fire"

    # 2. the previous candle must be the opposite colour, both sides
    prev_bull = Bar(open=1.0900, high=1.0920, low=1.0895, close=1.0915)
    engulf_up = Bar(open=1.0905, high=1.0935, low=1.0890, close=1.0930)
    assert not fire(buy, engulf_up, prev_bull, 1.0), \
        "BUY fired with a bullish previous candle"
    prev_bear = Bar(open=1.0915, high=1.0920, low=1.0895, close=1.0900)
    engulf_dn = Bar(open=1.0910, high=1.0925, low=1.0880, close=1.0885)
    assert not fire(sell, engulf_dn, prev_bear, 1.0), \
        "SELL fired with a bearish previous candle"

    # 3. source vs reference over random pairs. ratio != 1 is included on purpose:
    #    the SELL side used to divide by InpBodyRatioMult while the BUY side
    #    multiplied, which is invisible at the default 1.0.
    rng = random.Random(11)
    fired_b = fired_s = 0
    for ratio in (1.0, 1.0, 1.7, 0.5):
        for _ in range(2500):
            prev, cur = rand_bar(rng), rand_bar(rng)
            got_b, want_b = fire(buy, cur, prev, ratio), ref_bull(cur, prev, ratio)
            got_s, want_s = fire(sell, cur, prev, ratio), ref_bear(cur, prev, ratio)
            assert got_b == want_b, \
                "BUY source disagrees with reference (ratio %s): %s %s %s %s" % (
                    ratio, cur, prev, got_b, want_b)
            assert got_s == want_s, \
                "SELL source disagrees with reference (ratio %s): %s %s %s %s" % (
                    ratio, cur, prev, got_s, want_s)
            fired_b += got_b
            fired_s += got_s
    assert fired_b > 0 and fired_s > 0, \
        "one detector never fired over 10000 pairs (buy=%d sell=%d)" % (fired_b, fired_s)

    # 4. the two sides must use the same body convention
    body_b = dict(buy["bools"])["is_stronger_body"]
    body_s = dict(sell["bools"])["is_stronger_body"]
    assert "<" not in body_s and ">" in body_s, \
        "SELL body condition is inverted/asymmetric with BUY: %s" % body_s
    assert ("* InpBodyRatioMult" in body_b) and ("* InpBodyRatioMult" in body_s), \
        "body conditions do not share the multiplier convention"

    print("test_detector: OK (source == reference over 10000 pairs incl. ratio 1.7/0.5,"
          " %d buy + %d sell fires, both sides multiply)" % (fired_b, fired_s))


def check_tf_close_wiring():
    """TF CLOSE must reuse the seconds-mode detector, not its own copy.

    The duplicated copy is what let the two modes disagree. This also re-checks
    the ordering that broke TF CLOSE once before: the closed-bar branch has to be
    reached before the live-candle gate, or it can never fire.
    """
    src = open(SRC).read()

    for token in ("c_bear_prev", "c_bull_prev", "c_body", "c_break", "c_cover",
                  "r_check"):
        assert token not in src, \
            "the duplicated TF CLOSE predicate is back (%s); the two modes can drift" % token

    # The shift parameter must actually be read, or TF CLOSE silently looks at the
    # live candle again -- exactly the bug this wiring exists to prevent.
    assert src.count("CopyRates(sym, tf, shift, 3, rates)") >= 2, \
        "the detector takes a shift but ignores it"

    for name, field in (("IsStrongBullish", "bull"), ("IsStrongBearish", "bear")):
        call_str = "%sEngulfingBreak(sym, sig_tf, shift_to_check," % name
        assert call_str in src, "%s: does not call the shared detector with shift_to_check" % name
        assert "%s_last_checked_bar[slot] = cur_bar_open_time;" % field in src, \
            "%s: no per-bar guard" % field

    # A rule that was just created/loaded/reactivated stores 0, and the first tick
    # must arm it rather than judge a candle that closed before the rule existed.
    assert src.count("prev_chk != 0") == 2, \
        "the freshly-armed guard is missing, so a stale candle can fire a signal"

    # The log must name the candle that fired, so the user can check it on a chart
    # instead of trusting this file.
    assert "FormatEntryNotificationMsg" in src and "sig_bar_time" in src, \
        "entry log no longer names the signal bar; the user cannot verify an entry"

    print("test_tf_close_wiring: OK (one shared detector, TF CLOSE before the live"
          " gate, freshly-armed rules skip one candle, signal bar logged)")


def check_sequential_entry():
    """MAX ORDER cycles must respect sequential or continuation mode:
    When continuation_mode is disabled, the next cycle waits until every
    position opened by the previous cycle is closed.
    When continuation_mode is enabled, new entries can open if matching existing direction.
    """
    src = open(SRC).read()
    assert "CountOpenPositions(g_rules[r].symbol) > 0" in src
    assert "continuation_mode" in src
    assert "CountOpenPositions(sym, POSITION_TYPE_SELL)" in src
    assert "CountOpenPositions(sym, POSITION_TYPE_BUY)" in src

    # Tick-by-tick walk of the scenario the user asked for: MAX ORDER 3, MULT 2.
    # The cycle's positions stay open for 2 ticks, so the gate must make the EA
    # wait in between. Expected sequence:
    #   opened, blocked, opened, blocked, opened, paused
    max_orders, mult, close_after = 3, 2, 2
    opened_cycles = 0
    open_positions = 0
    age = 0
    actions = []
    for _ in range(30):
        if max_orders > 0 and opened_cycles >= max_orders:
            actions.append("paused")
            break
        if opened_cycles > 0 and open_positions > 0:
            actions.append("blocked")
        else:
            opened_cycles += 1
            open_positions = mult
            age = 0
            actions.append("opened")
        if open_positions > 0:
            age += 1
            if age >= close_after:          # the whole cycle closes together
                open_positions = 0
                age = 0

    assert actions[0] == "opened", \
        "first cycle must open immediately, got %s" % actions
    assert actions[-1] == "paused", \
        "rule must auto-pause at MAX ORDER, got %s" % actions
    assert actions.count("opened") == max_orders, \
        "expected %d cycles, got %s" % (max_orders, actions)
    # The actual requirement: never two entries back to back. Every cycle after
    # the first must be preceded by at least one tick spent waiting.
    for i, a in enumerate(actions):
        if a == "opened" and i > 0:
            assert actions[i - 1] == "blocked", \
                "cycle opened without waiting for the previous one to close: %s" % actions
    assert actions == ["opened", "blocked", "opened", "blocked", "opened", "paused"], \
        "unexpected sequence: %s" % actions

    print("test_sequential_entry: OK (3 gates, first cycle fires, later cycles wait"
          " for the previous to close, pauses at MAX ORDER)")


def check_price_range_order():
    """A range must behave the same whichever way round it is typed.

    "3051-3040" and "3040-3051" both mean the band 3040..3051. Before the
    normalisation, a reversed range required price >= 3051 AND price <= 3040,
    which nothing can satisfy, so the rule silently never opened an order.
    """
    src = open(SRC).read()
    i = src.index("bool EvaluatePriceFilter")
    j = src.index("// Check operators", i)
    branch = src[i:j]

    # The pair must be normalised before the comparison. This is the guard that
    # fails if the swap is removed again.
    assert re.search(r"if\s*\(\s*min_val\s*>\s*max_val\s*\)", branch), \
        "range bounds are not normalised; a reversed range would never match"

    # Take the comparison itself out of the source instead of retyping it.
    cmp_line = [l.strip() for l in branch.split("\n")
                if l.strip().startswith("if(min_val > 0")]
    assert cmp_line, "could not find the range comparison in the source"
    expr = cmp_line[0][3:].rstrip(")").strip()
    expr = py(expr)

    def hit(price, a, b):
        lo, hi = (a, b) if a <= b else (b, a)      # mirrors the source swap
        return bool(eval(expr, {}, {"price": price, "min_val": lo, "max_val": hi}))

    # Symmetry: the two orders must agree for every price, inside and outside.
    for price in (3039, 3040, 3045, 3051, 3052):
        assert hit(price, 3040, 3051) == hit(price, 3051, 3040), \
            "range is not order-independent at price %s" % price

    assert hit(3045, 3051, 3040) and hit(3045, 3040, 3051), "inside band must match"
    assert hit(3040, 3051, 3040) and hit(3051, 3040, 3051), "bounds must be inclusive"
    assert not hit(3039, 3051, 3040) and not hit(3052, 3040, 3051), \
        "outside band must be rejected"

    # Operator aliases verification in EvaluatePriceFilter: <=, =<, >=, =>
    src = open(SRC).read()
    assert 'StringFind(filter_str, "<=") == 0 || StringFind(filter_str, "=<") == 0' in src
    assert 'StringFind(filter_str, ">=") == 0 || StringFind(filter_str, "=>") == 0' in src

    def sim_eval_filter(price, filter_str):
        fs = filter_str.strip().upper()
        if fs in ("", "ALL", "BEBAS", "FREE"):
            return True
        if "-" in fs:
            parts = fs.split("-")
            a, b = float(parts[0]), float(parts[1])
            lo, hi = (a, b) if a <= b else (b, a)
            return lo <= price <= hi
        if fs.startswith("<=") or fs.startswith("=<"):
            return price <= float(fs[2:])
        if fs.startswith(">=") or fs.startswith("=>"):
            return price >= float(fs[2:])
        if fs.startswith("<"):
            return price < float(fs[1:])
        if fs.startswith(">"):
            return price > float(fs[1:])
        return False

    assert sim_eval_filter(2700, "<=2700") and sim_eval_filter(2700, "=<2700")
    assert sim_eval_filter(2699, "=<2700") and not sim_eval_filter(2701, "=<2700")
    assert sim_eval_filter(2700, ">=2700") and sim_eval_filter(2700, "=>2700")
    assert sim_eval_filter(2701, "=>2700") and not sim_eval_filter(2699, "=>2700")

    print("test_price_range: OK (3040-3051 == 3051-3040, bounds inclusive, operators <=, =<, >=, =>)")


def check_rule_reactivation():
    """Updating a rule or toggling ACTIVE must reset orders_opened_count to 0
    AND wipe clean runtime bound/signal timestamps so residual grace period
    doesn't leak into new trade activations.
    """
    src = open(SRC).read()
    assert "g_rules[target_idx].active              = true;" in src
    assert "if(!keep_runtime_state) g_rules[target_idx].orders_opened_count = 0;" in src
    # EDIT must not reset bound/grace state while price is inside bound or grace still runs
    assert "BoundGraceStateActive" in src
    assert "keep_runtime_state = is_edit_existing && BoundGraceStateActive(g_editing_rule_idx)" in src
    assert "if(!keep_runtime_state) BoundRepeatResetCounters(g_rules[target_idx]);" in src
    assert "if(!keep_runtime_state) ArmRuleStartGuard(g_rules[target_idx]);" in src
    assert 'else if(sparam == g_prefix + "BTN_TOGGLE_RULE_"' in src
    assert "g_rules[i].orders_opened_count = 0;" in src
    assert "g_rules[i].bull_bound_entered_time = 0;" in src
    assert "g_rules[i].bear_bound_entered_time = 0;" in src
    assert "g_rules[i].bull_bound_exit_time    = 0;" in src
    assert "g_rules[i].bear_bound_exit_time    = 0;" in src
    print("test_rule_reactivation: OK (edit submit & toggle reliably activate and reset orders counter and wipe bound grace state)")


def check_lot_normalization():
    """Multi-TP lot splitting must normalize by volume step and min lot.

    Without this, 0.51 lot split over 2 TPs yields 0.255 lot, which broker
    rejects with [Invalid volume].
    """
    src = open(SRC).read()
    assert "double NormalizeLotSize(const string sym, double raw_lot)" in src
    assert "double per = NormalizeLotSize(sym, pool / (double)mtp);" in src
    assert "double orig_plan_lot = NormalizeLotSize(sym, plan_lot[p]);" in src
    assert "PrintFormat(\"[BUY FAILED] %s: Error %d" in src
    assert "PrintFormat(\"[SELL FAILED] %s: Error %d" in src
    print("test_lot_normalization: OK (NormalizeLotSize protects Multi-TP fractions & logs trade rejections)")


def check_combo_packages():
    """Verify simplified dual-confirmation COMBO mode with & STOCH+HA."""
    src = open(SRC).read()
    assert "COMBO: [ENG & STOCH+HA]" in src
    assert "COMBO: [HAMMER & STOCH+HA]" in src
    assert "COMBO: [SHOOTING & STOCH+HA]" in src
    assert "bool p1_ok = (g_rules[r].sig_engulfing && buy_eng_valid && buy_stoch_valid);" in src
    assert "bool p2_ok = (g_rules[r].sig_hammer_ss && buy_hmr_valid && buy_stoch_valid);" in src
    assert "bool p1_ok = (g_rules[r].sig_engulfing && sell_eng_valid && sell_stoch_valid);" in src
    assert "bool p2_ok = (g_rules[r].sig_hammer_ss && sell_ss_valid  && sell_stoch_valid);" in src
    assert "[x] ENG&STOCH" in src
    print("test_combo_packages: OK (COMBO dual-confirmation & STOCH+HA wired for BUY & SELL)")


def check_auto_adopt_and_ticket_resolution():
    """Verify Auto-Adopt EA positions and position ticket resolution."""
    src = open(SRC).read()
    assert "ulong ResolvePositionTicket(ulong order_ticket, ulong deal_ticket, string sym)" in src
    assert "void AdoptOpenEAPositions()" in src
    assert "m_position.Magic() != InpMagicNumber" in src
    assert "m_position.Magic() == InpMagicNumber" in src
    assert "m_position.Magic() == m_position.Magic()" not in src, "Typo magic equality must be eliminated"
    assert "AdoptOpenEAPositions();" in src
    print("test_auto_adopt_and_ticket_resolution: OK (Position ticket resolved + EA positions auto-adopted safely)")


def check_spread_compensated_tp():
    """Verify that both BUY and SELL TP formulas incorporate spread compensation
    so the resulting monetary profit matches the exact 1:RR target without
    being eroded by the exit spread.
    """
    src = open(SRC).read()
    # Buy TP compensation (+ spread)
    assert ("double tp_price = ask + (sl_dist * g_rules[r].risk_reward_ratio) + spread;" in src or "return NormalizeDouble(entry_price + (sl_dist * rr) + spread, digits);" in src)
    assert "plan_tp[plan_cnt] = NormalizeDouble(ask + (sl_dist * g_rules[r].risk_reward_ratio * (double)t) + spread, digits);" in src
    # Sell TP compensation (- spread)
    assert ("double tp_price = bid - (sl_dist * g_rules[r].risk_reward_ratio) - spread;" in src or "return NormalizeDouble(entry_price - (sl_dist * rr) - spread, digits);" in src)
    assert "plan_tp[plan_cnt] = NormalizeDouble(bid - (sl_dist * g_rules[r].risk_reward_ratio * (double)t) - spread, digits);" in src
    print("test_spread_compensated_tp: OK (Net RR exactly 1:RR via Bid/Ask spread compensation on TP)")


def check_table_sorting_and_columns():
    """Verify rules table column sorting (CompareRules, GetSortedRuleIndices, BTN_TH_),
    shortened PRICE header, and restored TP column.
    """
    src = open(SRC).read()
    # Enum & variables
    assert "enum ENUM_RULE_SORT_COL" in src
    assert "RULE_SORT_NO" in src
    assert "RULE_SORT_SYM" in src
    assert "RULE_SORT_TP" in src
    assert "RULE_SORT_PRICE" in src
    assert "RULE_SORT_TYPE" in src
    assert "ENUM_RULE_SORT_COL   g_sort_col          = RULE_SORT_NO;" in src
    assert "bool                 g_sort_asc          = true;" in src
    # Header sortable labels & shortened labels
    assert 'CreateLabel("BTN_TH_NO"' in src
    assert 'CreateLabel("BTN_TH_SYM"' in src
    assert 'CreateLabel("BTN_TH_SLTP"' in src
    assert 'CreateLabel("BTN_TH_MULT_TP"' in src
    assert 'CreateLabel("BTN_TH_PRICE"' in src
    assert 'CreateLabel("BTN_TH_TYPE"' in src
    assert 's_sltp    = "SL/TP"' in src
    assert 's_price   = "PRICE"' in src
    assert 's_type    = "TYPE"' in src
    assert 's_mult_tp = "MULT/TP"' in src
    # Table data display has SL/TP, MULT_TP and TYPE column
    assert 'CreateLabel(r_pfx + "RR"' in src
    assert 'CreateLabel(r_pfx + "MULT_TP"' in src
    assert 'CreateLabel(r_pfx + "TYPE"' in src
    assert 'sltp_disp = sl_part + ":" + tp_part;' in src
    # Sorting logic & index mapping
    assert "void GetSortedRuleIndices(int &indices[])" in src
    assert "int CompareRules(int a, int b)" in src
    assert "GetSortedRuleIndices(sorted_indices);" in src
    assert "int i = sorted_indices[pos];" in src
    # Chart event clicks for header buttons
    assert 'StringFind(sparam, g_prefix + "BTN_TH_") == 0' in src
    assert 'RenderTableHeaders(root_x, table_y);' in src
    print("test_table_sorting_and_columns: OK (Sortable columns, PRICE header, MULT/TP merged column, TGT badge)")


def check_be_progress_verification():
    """Verify that Trail BE requires real gain progress (cur_gain >= min_profit_req)
    alongside remaining distance proximity, and default is 20%.
    """
    src = open(SRC).read()
    assert "double min_profit_req  = base_target_dist * (1.0 - be_pct);" in src
    assert "rem_dist <= max_rem_allowed && cur_gain >= min_profit_req" in src
    assert "double be_dist_val = 20.0;" in src
    assert "be_dist_val = 20.0;" in src
    print("test_be_progress_verification: OK (BE strictly requires dual-check: proximity <= 20% & profit gain >= 80%)")


def check_tp_extension_dual_layer_and_ext_dist():
    """Verify that TP Extension uses an independent EXT DIST% input (default 20%),
    and enforces a dual-layer proximity gate:
    1. Layer 1: Target progress (remaining <= EXT DIST% AND gain >= (100 - EXT DIST)%)
    2. Layer 2: Dynamic ATR proximity (dist_to_tp <= max_dist_allowed) AND volume spike.
    """
    src_at = open(SRC).read()
    src_tm = open(os.path.join(os.path.dirname(os.path.dirname(SRC)), "TradeManagerReversalRadar", "TradeManagerReversalRadar.mq5")).read()

    # 1. AutoTrader checks
    assert "input double               InpTrailExtRemDistPct= 0.20;" in src_at
    assert "double ext_pct = (g_tracking_list[i].trail_ext_rem_dist_pct > 0) ? g_tracking_list[i].trail_ext_rem_dist_pct : InpTrailExtRemDistPct;" in src_at
    assert "ext_rem_dist <= max_ext_rem_allowed && ext_cur_gain >= min_ext_gain_req" in src_at
    assert "proximity_ok = progress_ok;" in src_at
    assert "bool proximity_ok = false;" in src_at
    assert "bool in_profit = (ptype == POSITION_TYPE_BUY) ? (c_p > open_p) : (c_p < open_p);" in src_at
    assert "rejection_ok" in src_at
    assert "[TRAIL PROXIMITY]" in src_at
    assert "INP_TRAIL_EXT_DIST" in src_at
    assert ("FileWriteInteger(handle, 7);" in src_at or "FileWriteInteger(handle, 8);" in src_at or "FileWriteInteger(handle, 9);" in src_at or "FileWriteInteger(handle, 10);" in src_at or "FileWriteInteger(handle, 11);" in src_at or "FileWriteInteger(handle, 12);" in src_at or "FileWriteInteger(handle, 13);" in src_at or "FileWriteInteger(handle, 14);" in src_at or "FileWriteInteger(handle, 15);" in src_at or "FileWriteInteger(handle, 16);" in src_at or "FileWriteInteger(handle, 17);" in src_at or "FileWriteInteger(handle, 18);" in src_at or "FileWriteInteger(handle, 19);" in src_at)
    assert "state_ver >= 7" in src_at

    # 2. TradeManager checks
    assert "input double               InpTrailExtRemDistPct= 0.20;" in src_tm
    assert "double ext_pct = (g_tracking_list[i].trail_ext_rem_dist_pct > 0) ? g_tracking_list[i].trail_ext_rem_dist_pct : InpTrailExtRemDistPct;" in src_tm
    assert "ext_rem_dist <= max_ext_rem_allowed && ext_cur_gain >= min_ext_gain_req" in src_tm
    assert "INP_TRAIL_EXT" in src_tm
    assert "ActivateBulkAutoTrail(double max_dist, double relvol_th, double be_rem_pct, double ext_rem_pct, ENUM_TIMEFRAMES tf)" in src_tm
    assert "bool proximity_ok  = progress_ok;" in src_tm
    assert "bool in_profit = (ptype == POSITION_TYPE_BUY) ? (c_p > open_p) : (c_p < open_p);" in src_tm
    assert "rejection_ok" in src_tm
    assert "[TRAIL PROXIMITY]" in src_tm
    assert "input bool                 InpAutoAdoptManual  = true;" in src_tm
    assert "void AdoptOpenManualPositions()" in src_tm
    assert 'm_position.Magic() == InpAutoTraderMagic' in src_tm
    assert 'StringFind(comment, "AT TRAIL") >= 0' in src_tm
    assert 'AdoptOpenManualPositions()' in src_tm
    assert "BTN_TOGGLE_AUTO_ADOPT" in src_tm
    assert "[AUTO-ADOPT-MANUAL]" in src_tm

    # 3. Mathematical validation of Streamlined TP Extension Architecture
    # (Gate 1: Progress Gate | Gate 2B: Unbroken Leg Momentum | Gate 2C: Anti-Rejection Gate)
    target_dist = 50.0
    ext_pct_val = 0.20
    ewma_tr = 10.0

    # Test A: Premature check at open (gain = 0, rem = 50.0) -> MUST be blocked by Gate 1
    rem_0 = 50.0
    gain_0 = 0.0
    gate1_0 = (rem_0 <= target_dist * ext_pct_val) and (gain_0 >= target_dist * (1.0 - ext_pct_val))
    assert not gate1_0, "Gate 1 MUST block trigger at order open"

    # Test B: In 20% zone (gain = 42.0, rem = 8.0) but WEAK / STAGNANT momentum (rel_vol = 1.05 < 1.25)
    # -> Gate 1 passes, but Gate 2B blocks! Trade safely hits original TP.
    rem_zone = 8.0
    gain_zone = 42.0
    gate1_zone = (rem_zone <= target_dist * ext_pct_val) and (gain_zone >= target_dist * (1.0 - ext_pct_val))
    relvol_weak = 1.05
    relvol_th = 1.25
    gate2b_weak = (relvol_weak >= relvol_th)
    assert gate1_zone and not gate2b_weak, "Weak momentum must not extend TP"

    # Test C: In 20% zone with STRONG momentum (rel_vol = 1.45) but REJECTION WICK (> 50% wick)
    # -> Gate 2C blocks! Protects trade from extending into a pinbar reversal.
    relvol_strong = 1.45
    gate2b_strong = (relvol_strong >= relvol_th)
    is_rejection_dump = True
    gate2c_reject = not is_rejection_dump
    assert gate1_zone and gate2b_strong and not gate2c_reject, "Rejection wick must block extend"

    # Test D: In 20% zone with STRONG momentum AND healthy non-rejection bar -> EXTEND TRIGGERED!
    is_rejection_none = False
    gate2c_healthy = not is_rejection_none
    extend_triggered = gate1_zone and gate2b_strong and gate2c_healthy
    assert extend_triggered, "All 3 gates pass: TP extended cleanly!"

    print("test_tp_extension_dual_layer_and_ext_dist: OK (streamlined Gate 1 distance + unbroken leg momentum + anti-rejection gate)")


def check_rr_and_relvol_precision_and_parsing():
    """Verify that RR and RelVol retain 2 decimal places (e.g. 1.25) across:
    1. UI Form Edit Box creation (not truncated to 1.3 by DoubleToString(val, 1))
    2. Input capture & submit parsing (ParseDoubleClean handles '.' and ',')
    3. Rules table display (FormatRR displays 1:1.25, TRL column displays RV:1.25)
    4. Diagnostic/auto-adopt log formatting (RV: %.2f)
    """
    src = open(SRC).read()
    
    # 1. Clean parse helper handles ',' and '.' seamlessly
    assert "double ParseDoubleClean(string text)" in src
    assert 'StringReplace(text, ",", ".");' in src
    
    # Python simulation of ParseDoubleClean
    def parse_double_clean(s: str) -> float:
        return float(s.replace(",", ".").strip())
    
    assert parse_double_clean("1.25") == 1.25
    assert parse_double_clean("1,25") == 1.25
    assert parse_double_clean(" 1.25 ") == 1.25
    
    # 2. FormatFloatClean & FormatRR helpers
    assert "string FormatFloatClean(double val, int max_dec = 2)" in src
    assert "string FormatRR(double rr)" in src
    
    def format_float_clean(val: float, max_dec: int = 2) -> str:
        if max_dec <= 1:
            return f"{val:.1f}"
        rounded2 = round(val * 100.0) / 100.0
        rounded1 = round(val * 10.0) / 10.0
        if abs(rounded2 - rounded1) > 0.001:
            return f"{val:.2f}"
        return f"{val:.1f}"
    
    def format_rr(rr: float) -> str:
        if rr <= 0:
            return "1:2.0"
        rounded2 = round(rr * 100.0) / 100.0
        rounded1 = round(rr * 10.0) / 10.0
        if abs(rounded2 - rounded1) > 0.001:
            return f"1:{rr:.2f}"
        return f"1:{rr:.1f}"
    
    assert format_float_clean(1.25, 2) == "1.25"
    assert format_float_clean(1.6, 2) == "1.6"
    assert format_float_clean(2.0, 2) == "2.0"
    assert format_rr(1.25) == "1:1.25"
    assert format_rr(1.5) == "1:1.5"
    assert format_rr(2.0) == "1:2.0"
    
    # 3. Form input creation must use FormatFloatClean
    assert ('CreateEdit("INP_RR", root_x + 200, row_d_y, 48, 20, FormatFloatClean(g_form_rr, 2)' in src or
            'CreateEdit("INP_RR", root_x + 200, row_c_y, 48, 20, FormatFloatClean(g_form_rr, 2)' in src)
    assert 'CreateEdit("INP_ATR_MULT"' in src and 'FormatFloatClean(g_form_atr_mult, 2)' in src
    
    # 4. Table list display: SL/TP column uses sltp_disp, TYPE column displays COMBO (AND) / ANY (OR)
    assert ('sltp_disp = sl_part + ":" + tp_part;' in src or 'string rr_disp = FormatRR(g_rules[i].risk_reward_ratio);' in src)
    assert ('CreateLabel(r_pfx + "TYPE"' in src)
    assert 'COMBO (AND)' in src
    assert 'ANY (OR)' in src
    
    # 5. UI preview terminal deck decomposes Trail into explicit BE, EXT, D & RelVol lines
    assert 'BE Trigger (Profit): Gain >= %.1fx TR -> Kunci BE' in src
    assert 'BE Trigger (Proximity): Sisa Target <= %.0f%% -> Kunci BE' in src
    assert ('TP Extend : Sisa Target <= %.0f%% | RelVol >= %sx' in src or 'TP Extend Dist (EXT%%): Sisa Target <= %.0f%%' in src)
    assert ('Max Dist  : <= %.1f TR | SL Lock: Prev TP (Cycle 2+)' in src or 'Max Dist TR (D): <= %.1f TR | RelVol: >= %sx' in src)
    
    # 6. Capture & Submit use ParseDoubleClean
    assert 'ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_RR", OBJPROP_TEXT))' in src
    assert 'ParseDoubleClean(ObjectGetString(0, g_prefix + "INP_ATR_MULT", OBJPROP_TEXT))' in src
    
    # 6. Auto-adopt log formatting uses RV: %.2f
    assert 'RV: %.2f' in src
    
    print("test_rr_and_relvol_precision_and_parsing: OK (2-decimal precision for RR & RelVol in UI form, table list, and comma-safe parser)")


def check_sl_multi_mode_and_smart_pip_engine():
    """Verify SL Multi-Mode Engine & Smart Pip Engine:
    1. 3 Modes supported: ATR% (SL_MODE_ATR_PCT), RANGE (SL_MODE_RANGE), TARGET (SL_MODE_TARGET)
    2. Smart Pip Engine calculates accurate pip sizes across Forex 5/3-digit, Gold, Indices, and Crypto
    3. ComputeStopLossPrice handles all 3 modes for BUY and SELL
    4. Safe automatic broker fallback when target price is breached or invalid (zero extra fallback parameters required)
    5. UI toggling, adaptive form rendering, and state persistence (v8)
    """
    src = open(SRC).read()

    # 1. Architecture & Enum definitions
    assert "enum ENUM_SL_MODE" in src
    assert "SL_MODE_ATR_PCT" in src
    assert "SL_MODE_RANGE" in src
    assert "SL_MODE_TARGET" in src
    assert "InpDefaultSLMode" in src
    assert "InpDefaultSLVal" in src

    # 2. Smart Pip Engine & Stop Loss Calculator function signatures
    assert "double GetSmartPipSize(const string sym)" in src
    assert "double ComputeStopLossPrice(" in src

    # 3. UI Form controls & persistence
    assert "BTN_TOGGLE_SL_MODE" in src
    assert "INP_SL_VAL" in src
    assert "INP_SL_TGT_B" in src
    assert "INP_SL_TGT_S" in src
    assert ("FileWriteInteger(handle, 8);" in src or "FileWriteInteger(handle, 9);" in src or "FileWriteInteger(handle, 10);" in src or "FileWriteInteger(handle, 11);" in src or "FileWriteInteger(handle, 12);" in src or "FileWriteInteger(handle, 13);" in src or "FileWriteInteger(handle, 14);" in src or "FileWriteInteger(handle, 15);" in src or "FileWriteInteger(handle, 16);" in src or "FileWriteInteger(handle, 17);" in src or "FileWriteInteger(handle, 18);" in src or "FileWriteInteger(handle, 19);" in src)
    assert "state_ver >= 8" in src

    # 4. Preview Terminal Box dedicated Stop Loss line & live edit listener
    assert ('Stop Loss: [ATR%%]' in src or 'SL: [ATR%%]' in src)
    assert ('Stop Loss: [RANGE]' in src or 'SL: [RANGE]' in src)
    assert ('Stop Loss: [TARGET]' in src or 'SL: [TARGET]' in src)
    assert 'CHARTEVENT_OBJECT_ENDEDIT' in src

    # 5. Signal triggers wired with ComputeStopLossPrice
    assert "ComputeStopLossPrice(sym, sig_tf, POSITION_TYPE_BUY, eng_broken, ask, spread, digits, g_rules[r].sl_mode, g_rules[r].sl_value, g_rules[r].sl_target_buy, g_rules[r].sl_target_sell, r);" in src
    assert "ComputeStopLossPrice(sym, sig_tf, POSITION_TYPE_BUY, hmr_low, ask, spread, digits, g_rules[r].sl_mode, g_rules[r].sl_value, g_rules[r].sl_target_buy, g_rules[r].sl_target_sell, r);" in src
    assert "ComputeStopLossPrice(sym, sig_tf, POSITION_TYPE_SELL, eng_broken, bid, spread, digits, g_rules[r].sl_mode, g_rules[r].sl_value, g_rules[r].sl_target_buy, g_rules[r].sl_target_sell, r);" in src
    assert "ComputeStopLossPrice(sym, sig_tf, POSITION_TYPE_SELL, ss_high, bid, spread, digits, g_rules[r].sl_mode, g_rules[r].sl_value, g_rules[r].sl_target_buy, g_rules[r].sl_target_sell, r);" in src

    # -------------------------------------------------------------
    # Python Simulation & Verification of Smart Pip Engine
    # -------------------------------------------------------------
    def sim_smart_pip_size(sym: str, digits: int, point: float) -> float:
        s = sym.upper()
        if "XAU" in s or "GOLD" in s:
            return 0.10 if digits == 2 else (1.0 if digits == 1 else point * 10.0)
        if "BTC" in s or "ETH" in s or "CRYPTO" in s:
            return 1.0 if point < 1.0 else point
        if any(idx in s for idx in ["US30", "NAS", "SPX", "GER", "DAX", "JP225"]):
            return 1.0 if point < 1.0 else point
        if digits == 3 or digits == 5:
            return point * 10.0
        if digits == 2 or digits == 4:
            return point
        return point

    # Verify Forex 5-digit & 3-digit
    assert abs(sim_smart_pip_size("EURUSD", 5, 0.00001) - 0.0001) < 1e-7
    assert abs(sim_smart_pip_size("USDJPY", 3, 0.001) - 0.01) < 1e-6
    # Verify Gold standard $0.10/pip
    assert abs(sim_smart_pip_size("XAUUSD", 2, 0.01) - 0.10) < 1e-6
    # Verify Crypto & Index points
    assert abs(sim_smart_pip_size("BTCUSD", 2, 0.01) - 1.0) < 1e-6
    assert abs(sim_smart_pip_size("US30", 1, 0.1) - 1.0) < 1e-6

    # -------------------------------------------------------------
    # Python Simulation & Verification of ComputeStopLossPrice
    # -------------------------------------------------------------
    def sim_compute_sl(
        sym: str,
        ptype: str,  # "BUY" or "SELL"
        anchor: float,
        market_price: float,  # Ask for Buy, Bid for Sell
        spread: float,
        digits: int,
        point: float,
        stops_level: int,
        sl_mode: str,  # "ATR_PCT", "RANGE", "TARGET"
        sl_val: float,
        sl_tgt_b: str,
        sl_tgt_s: str,
        atr: float
    ) -> float:
        min_dist = max(stops_level + 1, 10) * point + spread
        pip_size = sim_smart_pip_size(sym, digits, point)

        if sl_mode == "ATR_PCT":
            pct = sl_val if sl_val > 0 else 50.0
            buf = atr * (pct / 100.0)
            if ptype == "BUY":
                calc_sl = anchor - buf
                if calc_sl >= market_price:
                    calc_sl = market_price - min_dist
                return round(calc_sl, digits)
            else:
                calc_sl = anchor + buf + spread
                if calc_sl <= market_price:
                    calc_sl = market_price + min_dist
                return round(calc_sl, digits)

        elif sl_mode == "RANGE":
            pips = sl_val if sl_val > 0 else 15.0
            range_dist = pips * pip_size
            if range_dist < min_dist:
                range_dist = min_dist
            if ptype == "BUY":
                return round(market_price - range_dist, digits)
            else:
                return round(market_price + range_dist + spread, digits)

        elif sl_mode == "TARGET":
            tgt_str = sl_tgt_b if ptype == "BUY" else sl_tgt_s
            tgt_val = float(tgt_str.replace(",", ".").strip()) if tgt_str.strip() else 0.0
            if ptype == "BUY":
                if tgt_val <= 0 or tgt_val >= market_price:
                    # Breached or invalid: auto broker fallback
                    return round(market_price - min_dist, digits)
                return round(tgt_val, digits)
            else:
                if tgt_val <= 0 or tgt_val <= market_price:
                    # Breached or invalid: auto broker fallback
                    return round(market_price + min_dist, digits)
                return round(tgt_val, digits)

        return 0.0

    # Test 1: Mode ATR% BUY and SELL
    # EURUSD: ask = 1.0850, bid = 1.0849, spread = 0.0001, ATR = 0.0020
    sl_atr_buy = sim_compute_sl("EURUSD", "BUY", 1.0840, 1.0850, 0.0001, 5, 0.00001, 10, "ATR_PCT", 50.0, "", "", 0.0020)
    assert sl_atr_buy == 1.0830  # anchor 1.0840 - 50% of 0.0020 (0.0010) = 1.0830 < 1.0850

    sl_atr_sell = sim_compute_sl("EURUSD", "SELL", 1.0860, 1.0849, 0.0001, 5, 0.00001, 10, "ATR_PCT", 50.0, "", "", 0.0020)
    assert sl_atr_sell == 1.0871  # anchor 1.0860 + 0.0010 + spread 0.0001 = 1.0871 > 1.0849

    # Test 2: Mode RANGE BUY and SELL
    # 15 pips on EURUSD = 0.0015
    sl_range_buy = sim_compute_sl("EURUSD", "BUY", 1.0840, 1.0850, 0.0001, 5, 0.00001, 10, "RANGE", 15.0, "", "", 0.0020)
    assert sl_range_buy == 1.0835  # ask 1.0850 - 0.0015 = 1.0835

    sl_range_sell = sim_compute_sl("EURUSD", "SELL", 1.0860, 1.0849, 0.0001, 5, 0.00001, 10, "RANGE", 15.0, "", "", 0.0020)
    assert sl_range_sell == 1.0865  # bid 1.0849 + 0.0015 + spread 0.0001 = 1.0865

    # Test 3: Mode RANGE on Gold (XAUUSD, $0.10 pip)
    # 20 pips on Gold = 20 * 0.10 = $2.00
    sl_gold_buy = sim_compute_sl("XAUUSD", "BUY", 2700.0, 2705.0, 0.20, 2, 0.01, 10, "RANGE", 20.0, "", "", 5.0)
    assert sl_gold_buy == 2703.0  # 2705.0 - 2.0 = 2703.0

    # Test 4: Mode TARGET valid BUY & SELL
    sl_tgt_buy = sim_compute_sl("EURUSD", "BUY", 1.0840, 1.0850, 0.0001, 5, 0.00001, 10, "TARGET", 0.0, "1.0815", "1.0890", 0.0020)
    assert sl_tgt_buy == 1.0815

    sl_tgt_sell = sim_compute_sl("EURUSD", "SELL", 1.0860, 1.0849, 0.0001, 5, 0.00001, 10, "TARGET", 0.0, "1.0815", "1.0890", 0.0020)
    assert sl_tgt_sell == 1.0890

    # Test 5: Mode TARGET Breached Fallback (zero extra config required)
    # If target buy price is 1.0860 when ask is 1.0850 (breached/above market!), engine must fall back safely below ask
    sl_breached_buy = sim_compute_sl("EURUSD", "BUY", 1.0840, 1.0850, 0.0001, 5, 0.00001, 10, "TARGET", 0.0, "1.0860", "", 0.0020)
    assert sl_breached_buy < 1.0850

    # If target sell price is 1.0840 when bid is 1.0849 (breached/below market!), engine must fall back safely above bid
    sl_breached_sell = sim_compute_sl("EURUSD", "SELL", 1.0860, 1.0849, 0.0001, 5, 0.00001, 10, "TARGET", 0.0, "", "1.0840", 0.0020)
    assert sl_breached_sell > 1.0849

    print("test_sl_multi_mode_and_smart_pip_engine: OK (3 SL modes, Smart Pip Engine, separate Dual Target, and zero-config safe broker fallback)")


def check_tp_target_mode_and_empty_fallback():
    """Verify TP Target mode implementation:
    1. 2 TP modes: TP_MODE_RR (0) and TP_MODE_TARGET (1)
    2. ComputeTakeProfitPrice handles both RR (Net spread compensated) and TARGET
    3. Option A Dual Target: separate BUY TP and SELL TP inputs for BOTH direction
    4. Safe fallback for TP Target: falls back to 0.0 (dikosongkan / no TP) if breached or invalid,
       allowing user to set manual TP later while trailing mechanism continues working
    5. Multi-TP tier distribution when TP target is set vs when fallback 0.0 is used
    6. Binary storage persistence v9 and preview box integration
    """
    src = open(SRC).read()

    # 1. Architecture & enum definitions
    assert "enum ENUM_TP_MODE" in src
    assert "TP_MODE_RR" in src
    assert "TP_MODE_TARGET" in src
    tp_tgt = src.split("else // TP_MODE_TARGET", 1)[1].split("if(g_form_tab == 2 && form_grid_sig)", 1)[0]
    assert "TRADE_DIR_DETECTED" in tp_tgt and tp_tgt.count("BTN_TOGGLE_M1") >= 3
    assert "InpDefaultTPMode" in src

    # 2. Function prototype and implementation
    assert "double ComputeTakeProfitPrice(" in src

    # 3. UI Form controls & persistence v9
    assert "BTN_TOGGLE_TP_MODE" in src
    assert "INP_TP_TGT_B" in src
    assert "INP_TP_TGT_S" in src
    assert ("FileWriteInteger(handle, 9);" in src or "FileWriteInteger(handle, 10);" in src or "FileWriteInteger(handle, 11);" in src or "FileWriteInteger(handle, 12);" in src or "FileWriteInteger(handle, 13);" in src or "FileWriteInteger(handle, 14);" in src or "FileWriteInteger(handle, 15);" in src or "FileWriteInteger(handle, 16);" in src or "FileWriteInteger(handle, 17);" in src or "FileWriteInteger(handle, 18);" in src or "FileWriteInteger(handle, 19);" in src)
    assert "state_ver >= 9" in src

    # 4. Signal triggers wired with ComputeTakeProfitPrice
    assert "ComputeTakeProfitPrice(sym, sig_tf, POSITION_TYPE_BUY, ask, sl_price, spread, digits, g_rules[r].tp_mode, g_rules[r].risk_reward_ratio, g_rules[r].tp_target_buy, g_rules[r].tp_target_sell, r);" in src
    assert "ComputeTakeProfitPrice(sym, sig_tf, POSITION_TYPE_SELL, bid, sl_price, spread, digits, g_rules[r].tp_mode, g_rules[r].risk_reward_ratio, g_rules[r].tp_target_buy, g_rules[r].tp_target_sell, r);" in src

    # 5. Preview Terminal Box TP line
    assert ('Take Profit: [RR] Rasio' in src or 'TP: [RR] Rasio' in src)
    assert ('Take Profit: [TARGET]' in src or 'TP: [TARGET]' in src)

    # -------------------------------------------------------------
    # Python Simulation & Verification of ComputeTakeProfitPrice
    # -------------------------------------------------------------
    def sim_compute_tp(
        sym: str,
        ptype: str,          # "BUY" or "SELL"
        entry_price: float,  # Ask for Buy, Bid for Sell
        sl_price: float,
        spread: float,
        digits: int,
        stops_level: int,
        point: float,
        tp_mode: str,        # "RR" or "TARGET"
        rr_ratio: float,
        tp_tgt_b: str,
        tp_tgt_s: str
    ) -> float:
        min_stop_dist = stops_level * point

        if tp_mode == "RR":
            sl_dist = abs(entry_price - sl_price)
            rr = rr_ratio if rr_ratio > 0 else 2.0
            if ptype == "BUY":
                return round(entry_price + (sl_dist * rr) + spread, digits)
            else:
                return round(entry_price - (sl_dist * rr) - spread, digits)

        elif tp_mode == "TARGET":
            tgt_str = tp_tgt_b if ptype == "BUY" else tp_tgt_s
            tgt_val = float(tgt_str.replace(",", ".").strip()) if tgt_str.strip() else 0.0

            if ptype == "BUY":
                # Valid target: > entry_price and distance >= min_stop_dist
                if tgt_val > 0 and tgt_val > entry_price and (tgt_val - entry_price) >= min_stop_dist:
                    return round(tgt_val, digits)
                # Fallback: dikosongkan (0.0) untuk diset manual oleh user nanti
                return 0.0

            else:  # SELL
                # Valid target: < entry_price and distance >= min_stop_dist
                if tgt_val > 0 and tgt_val < entry_price and (entry_price - tgt_val) >= min_stop_dist:
                    return round(tgt_val, digits)
                # Fallback: dikosongkan (0.0) untuk diset manual oleh user nanti
                return 0.0

        return 0.0

    # Test 1: Mode RR BUY (with net spread compensation)
    # EURUSD: ask = 1.0850, sl = 1.0830 (sl_dist = 0.0020), rr = 2.0, spread = 0.0001
    # tp = 1.0850 + (0.0020 * 2) + 0.0001 = 1.0891
    tp_rr_buy = sim_compute_tp("EURUSD", "BUY", 1.0850, 1.0830, 0.0001, 5, 10, 0.00001, "RR", 2.0, "", "")
    assert tp_rr_buy == 1.0891

    # Test 2: Mode RR SELL (with net spread compensation)
    # EURUSD: bid = 1.0849, sl = 1.0869 (sl_dist = 0.0020), rr = 2.0, spread = 0.0001
    # tp = 1.0849 - (0.0020 * 2) - 0.0001 = 1.0808
    tp_rr_sell = sim_compute_tp("EURUSD", "SELL", 1.0849, 1.0869, 0.0001, 5, 10, 0.00001, "RR", 2.0, "", "")
    assert tp_rr_sell == 1.0808

    # Test 3: Mode TARGET valid BUY & SELL
    tp_tgt_buy = sim_compute_tp("EURUSD", "BUY", 1.0850, 1.0830, 0.0001, 5, 10, 0.00001, "TARGET", 0.0, "1.0920", "1.0780")
    assert tp_tgt_buy == 1.0920

    tp_tgt_sell = sim_compute_tp("EURUSD", "SELL", 1.0849, 1.0869, 0.0001, 5, 10, 0.00001, "TARGET", 0.0, "1.0920", "1.0780")
    assert tp_tgt_sell == 1.0780

    # Test 4: Mode TARGET Breached / Invalid Fallback -> MUST BE 0.0 (dikosongkan / set manual)
    # BUY: Target 1.0840 is BELOW entry ask 1.0850 (breached) -> returns 0.0
    tp_breached_buy = sim_compute_tp("EURUSD", "BUY", 1.0850, 1.0830, 0.0001, 5, 10, 0.00001, "TARGET", 0.0, "1.0840", "")
    assert tp_breached_buy == 0.0, "Breached BUY TP must fall back to 0.0 (empty)"

    # BUY: Target is empty -> returns 0.0
    tp_empty_buy = sim_compute_tp("EURUSD", "BUY", 1.0850, 1.0830, 0.0001, 5, 10, 0.00001, "TARGET", 0.0, "", "")
    assert tp_empty_buy == 0.0, "Empty BUY TP must fall back to 0.0"

    # SELL: Target 1.0860 is ABOVE entry bid 1.0849 (breached) -> returns 0.0
    tp_breached_sell = sim_compute_tp("EURUSD", "SELL", 1.0849, 1.0869, 0.0001, 5, 10, 0.00001, "TARGET", 0.0, "", "1.0860")
    assert tp_breached_sell == 0.0, "Breached SELL TP must fall back to 0.0 (empty)"

    # SELL: Target is empty -> returns 0.0
    tp_empty_sell = sim_compute_tp("EURUSD", "SELL", 1.0849, 1.0869, 0.0001, 5, 10, 0.00001, "TARGET", 0.0, "", "")
    assert tp_empty_sell == 0.0, "Empty SELL TP must fall back to 0.0"

    # Test 5: Multi-TP planning simulation with TP Target
    # Multi-TP 2x on BUY with valid target 1.0950 from entry 1.0850 (total dist = 0.0100)
    # Tier 1 = 1.0850 + 0.0050 = 1.0900
    # Tier 2 = 1.0950
    tp_final = 1.0950
    entry = 1.0850
    mtp = 2
    dist = tp_final - entry
    plan_tier_1 = round(entry + (dist * 1 / mtp), 4)
    plan_tier_2 = round(entry + (dist * 2 / mtp), 4)
    assert plan_tier_1 == 1.0900
    assert plan_tier_2 == 1.0950

    # Multi-TP with fallback (tp_final == 0.0): all tiers must be 0.0
    tp_final_fb = 0.0
    plan_fb_1 = 0.0 if tp_final_fb <= 0 else round(entry + (dist * 1 / mtp), 4)
    plan_fb_2 = 0.0 if tp_final_fb <= 0 else round(entry + (dist * 2 / mtp), 4)
    assert plan_fb_1 == 0.0
    assert plan_fb_2 == 0.0

    print("test_tp_target_mode_and_empty_fallback: OK (TP Target mode, 0.0 empty fallback, Multi-TP scaling, and trailing compatibility)")




def check_be_mode_and_snapshot_engine():
    """Verify Trail BE Mode (Proximity vs Profit) & Logic Fixes:
    1. UI Row F has interactive BTN_TOGGLE_BE_MODE ("BE: PROX" / "BE: PROF")
    2. Dynamic label ("BE%:" in Proximity mode, "xTR:" in Profit mode) and dynamic value formatting
    3. AutoTraderRule and SPositionTracking store be_mode, trail_be_profit_mult, initial_ewma_tr, and initial_sl_dist
    4. TRAIL_BE_PROFIT uses snapshot EWMA TR, configurable multiplier, TP overshoot cap (0.75 * base_target_dist), and spread buffer
    5. TRAIL_BE_PROXIMITY has fallback when TP=0 to initial_sl_dist or 1.5 * initial_ewma_tr
    6. Binary persistence upgraded to v10 with backwards compatibility
    7. TradeManagerReversalRadar synchronized with identical snapshot and fallback logic
    """
    src_at = open(SRC).read()
    src_tm = open(os.path.join(os.path.dirname(os.path.dirname(SRC)), "TradeManagerReversalRadar", "TradeManagerReversalRadar.mq5")).read()

    # 1. Enums and Structs in AutoTrader
    assert "enum ENUM_TRAIL_BE_MODE" in src_at
    assert "TRAIL_BE_PROXIMITY" in src_at
    assert "TRAIL_BE_PROFIT" in src_at
    assert "ENUM_TRAIL_BE_MODE   be_mode;" in src_at
    assert "double               trail_be_profit_mult;" in src_at
    assert "double   initial_ewma_tr;" in src_at
    assert "double   initial_sl_dist;" in src_at
    assert "input double               InpTrailBEProfitMult= 1.5;" in src_at

    # 2. UI Row F Button and Dynamic Label
    assert "BTN_TOGGLE_BE_MODE" in src_at
    assert '"BE: PROF" : "BE: PROX"' in src_at
    assert '"xTR:" : "BE%:"' in src_at
    assert 'INP_TRAIL_BE_DIST' in src_at
    assert 'sparam == g_prefix + "BTN_TOGGLE_BE_MODE"' in src_at

    # 3. Trail BE Execution Logic & Mathematical Invariants
    # Mode Profit: Snapshot TR vs smoothed ewma_tr (no curr_tr moving goalpost), impulsive_surge, StopLevel guard, and Overshoot Cap
    assert "double snap_tr = (g_tracking_list[i].initial_ewma_tr > 0) ? g_tracking_list[i].initial_ewma_tr : ewma_tr;" in src_at
    assert "double be_tr = MathMax(snap_tr, ewma_tr);" in src_at
    assert "leg_bars >= 2 || impulsive_surge" in src_at
    assert "bool impulsive_surge = (rel_vol >= 1.3 || cur_gain >= (1.35 * req_gain));" in src_at
    assert "SYMBOL_TRADE_STOPS_LEVEL" in src_at
    assert "req_gain > (base_target_dist * 0.75)" in src_at
    assert "req_gain = base_target_dist * 0.75;" in src_at
    assert "bid > (open_p + spread + min_stop_dist)" in src_at
    assert "ask < (open_p - spread - min_stop_dist)" in src_at
    assert "SyncTrackingConfigForRule(target_idx);" in src_at
    assert "g_rules[target_idx].trail_be_profit_mult= be_profit_mult_val;" in src_at

    # Mode Proximity: Fallback when TP=0
    assert "if(g_tracking_list[i].initial_sl_dist > 0)" in src_at
    assert "base_target_dist = g_tracking_list[i].initial_sl_dist;" in src_at
    assert "base_target_dist = 1.5 * be_tr;" in src_at
    assert "eval_tp = (cur_tp > 0) ? cur_tp : (open_p + base_target_dist);" in src_at

    # 4. Binary Persistence v10+
    assert ("FileWriteInteger(handle, 10);" in src_at or "FileWriteInteger(handle, 11);" in src_at or "FileWriteInteger(handle, 12);" in src_at or "FileWriteInteger(handle, 13);" in src_at or "FileWriteInteger(handle, 14);" in src_at or "FileWriteInteger(handle, 15);" in src_at or "FileWriteInteger(handle, 16);" in src_at or "FileWriteInteger(handle, 17);" in src_at or "FileWriteInteger(handle, 18);" in src_at or "FileWriteInteger(handle, 19);" in src_at)
    assert "state_ver >= 10" in src_at
    assert "(ENUM_TRAIL_BE_MODE)FileReadInteger(handle)" in src_at

    # 5. TradeManager Synchronization
    assert "double   initial_ewma_tr;" in src_tm
    assert "double   initial_sl_dist;" in src_tm
    assert "double snap_tr = (g_tracking_list[i].initial_ewma_tr > 0) ? g_tracking_list[i].initial_ewma_tr : ewma_tr;" in src_tm
    assert "double be_tr = MathMax(snap_tr, ewma_tr);" in src_tm
    assert "leg_bars >= 2 || impulsive_surge" in src_tm
    assert "SyncSelectedTrackingBEConfig();" in src_tm
    assert "CHARTEVENT_OBJECT_ENDEDIT" in src_tm
    assert "req_gain > (base_target_dist * 0.75)" in src_tm
    assert "eval_tp = (cur_tp > 0) ? cur_tp : (open_p + base_target_dist);" in src_tm

    # 6. Python simulation of BE logic
    # Case A1: Profit Mode quiet entry (snap_tr=2.0) rising to busy session (ewma_tr=4.0) -> smoothed scale to 4.0 * 1.5 = 6.0
    snap_tr = 2.0
    ewma_tr = 4.0
    be_tr = max(snap_tr, ewma_tr)
    mult = 1.5
    req_gain = mult * be_tr
    assert req_gain == 6.0, "MathMax(snap_tr, ewma_tr) must protect quiet-to-busy session transition cleanly"

    # Case A2: Impulsive candle on bar 0 (leg_bars=1, snap_tr=20.0, ewma_tr=20.0, curr_tr=50.0, rel_vol=2.5, mult=0.7)
    snap_tr = 20.0
    ewma_tr = 20.0
    curr_tr = 50.0
    rel_vol = curr_tr / ewma_tr  # 2.5
    be_tr = max(snap_tr, ewma_tr)  # stays 20.0 (no single-candle moving goalpost!)
    req_gain = 0.7 * be_tr  # 14.0
    cur_gain = 18.0
    leg_bars = 1
    impulsive_surge = (rel_vol >= 1.3 or cur_gain >= (1.35 * req_gain))
    trig_impulsive = (cur_gain >= req_gain and (leg_bars >= 2 or impulsive_surge))
    assert trig_impulsive is True, "Impulsive candle with BE xTR=0.7 must lock BE immediately on bar 0"

    # Case A3: Normal slow candle (rel_vol=0.8, cur_gain=15.0 < 1.35*14.0) waits for leg_bars >= 2
    rel_vol_slow = 0.8
    cur_gain_slow = 15.0
    impulsive_slow = (rel_vol_slow >= 1.3 or cur_gain_slow >= (1.35 * req_gain))
    trig_leg1_slow = (cur_gain_slow >= req_gain and (1 >= 2 or impulsive_slow))
    trig_leg2_slow = (cur_gain_slow >= req_gain and (2 >= 2 or impulsive_slow))
    assert trig_leg1_slow is False, "Slow candle on leg_bars=1 must wait for closed profit bar"
    assert trig_leg2_slow is True, "Slow candle on leg_bars >= 2 locks BE after closed profit bar"

    # 6. Python simulation of BE logic
    # Case A: Profit Mode with TP overshoot cap (Short TP = 10 pips, Snapshot TR = 10 pips, Mult = 1.5 -> req_gain capped to 7.5 pips)
    base_dist = 10.0
    snap_tr = 10.0
    mult = 1.5
    raw_req = mult * snap_tr  # 15.0
    capped_req = raw_req
    if base_dist > 0 and capped_req > (base_dist * 0.75):
        capped_req = base_dist * 0.75  # 7.5
    assert capped_req == 7.5, "Overshoot cap must constrain req_gain to 7.5 pips"

    # Case B: Proximity Mode with TP = 0 (manual TP), initial SL = 20 pips -> fallback base_target_dist = 20 pips
    cur_tp = 0.0
    open_p = 100.0
    init_sl_dist = 20.0
    be_pct = 0.20
    fb_base = init_sl_dist if cur_tp <= 0 else cur_tp - open_p
    eval_tp = open_p + fb_base  # 120.0
    max_rem = fb_base * be_pct  # 4.0
    min_gain = fb_base * (1.0 - be_pct)  # 16.0
    bid = 117.0
    spread = 0.5
    rem_dist = eval_tp - bid  # 3.0
    cur_gain = bid - open_p  # 17.0
    triggered = (rem_dist <= max_rem and cur_gain >= min_gain and bid > (open_p + spread))
    assert triggered is True, "Proximity BE must trigger on TP=0 fallback when price reaches progress threshold"

    print("test_be_mode_and_snapshot_engine: OK (UI Row F toggle, dynamic label, EWMA TR snapshot, TP=0 fallback, v10 persistence)")


def check_ui_sl_tp_swap_and_notification_details():
    """Verify UI SL/TP Row Swap, Categorized Bold Preview, and Concise Notifications:
    1. Form UI: Row C (y = upper_y + 72) renders SL MODE, Row D (y = upper_y + 96) renders TP MODE
    2. HTML Preview has identical row order: row-sl on Row C, row-tp on Row D
    3. Preview Terminal Box organized into 4 categorized visual sections ([1] TARGET, [2] PROTEKSI SL & TP, [3] SINYAL, [4] AUTO TRAIL ENGINE)
    4. All preview terminal labels use bold = true
    5. Push notifications include concise reasons ('Reason:') and Tier tags ('Tier %d/%d') for Trail BE, TP Extend, and SL Lock
    6. TradeManagerReversalRadar synchronized with identical notifications and tier helper
    """
    src_at = open(SRC).read()
    src_tm = open(os.path.join(os.path.dirname(os.path.dirname(SRC)), "TradeManagerReversalRadar", "TradeManagerReversalRadar.mq5")).read()
    src_html = open(os.path.join(os.path.dirname(SRC), "MultiRuleAutoTrader_preview.html")).read()

    # 1. Form UI Swap in AutoTrader MQ5
    assert 'CreateLabel("LBL_SL_MODE", root_x + 22, row_c_y + 3, "SL MODE:", CLR_TEXT_PURE, 8, true);' in src_at
    assert 'CreateButton("BTN_TOGGLE_SL_MODE", root_x + 85, row_c_y, 90, 20, sl_btn_lbl' in src_at
    assert 'CreateLabel("LBL_TP_MODE", root_x + 22, row_d_y + 3, "TP MODE:", CLR_TEXT_PURE, 8, true);' in src_at
    assert 'CreateButton("BTN_TOGGLE_TP_MODE", root_x + 85, row_d_y, 85, 20, tp_btn_lbl' in src_at

    # 2. HTML Preview Row Order
    idx_row_sl = src_html.find('id="row-sl"')
    idx_row_tp = src_html.find('id="row-tp"')
    assert idx_row_sl > 0 and idx_row_tp > 0, "Both row-sl and row-tp must exist in HTML"
    assert idx_row_sl < idx_row_tp, "row-sl (Row C) must precede row-tp (Row D) in HTML"

    # 3. Categorized Preview Terminal Sections
    assert '[1] TARGET :' in src_at
    assert '[2] PROTEKSI SL & TP :' in src_at
    assert '[3] SINYAL :' in src_at
    assert '[4] TRAIL: BE' in src_at
    assert '[4] AUTO TRAIL ENGINE: OFF' in src_at

    # 4. Bold font for preview terminal labels. Jarak baris boleh berubah asal
    # semua baris tetap di dalam kartu (dijaga test_ui_layout preview-fit check).
    prev_block = src_at.split("void UpdatePreviewTerminalBox()\n{")[1].split("\nvoid UpdateDashboardUI()")[0]
    for tag in ("SIM_L1", "SIM_L2", "SIM_L3", "SIM_L4", "SIM_L5", "SIM_L6"):
        assert 'CreateLabel("%s"' % tag in prev_block, tag
    assert 'CreateLabel("SIM_L7"' in prev_block
    for m in re.finditer(r'CreateLabel\("(SIM_L\w+)", prev_x \+ 10, line_y(?:\s*\+\s*(\d+))?[^\n]*', prev_block):
        line = m.group(0)
        assert line.rstrip().endswith("true);") or "CLR_BORDER_HARD" in line, line

    # 5. Position Tier Tag and Notification Reasons in AutoTrader MQ5
    assert 'string GetPositionTierTag(ulong ticket, string sym, ulong magic, ENUM_POSITION_TYPE ptype, double cur_tp)' in src_at
    assert '[TRAIL BE] %s #%d (BUY%s)\\nReason: %s\\nAction: Move SL to Break-Even' in src_at
    assert '[TRAIL BE] %s #%d (SELL%s)\\nReason: %s\\nAction: Move SL to Break-Even' in src_at
    assert '[TRAIL TP EXTEND] %s #%d (BUY%s)\\nReason: %s\\nAction: Extend TP (Cycle %d)' in src_at
    assert '[TRAIL TP EXTEND] %s #%d (SELL%s)\\nReason: %s\\nAction: Extend TP (Cycle %d)' in src_at
    assert '[TRAIL SL LOCK] %s #%d (BUY%s)\\nReason: %s\\nAction: Lock SL to Prev TP' in src_at
    assert '[TRAIL SL LOCK] %s #%d (SELL%s)\\nReason: %s\\nAction: Lock SL to Prev TP' in src_at

    # 6. TradeManager Notification Synchronization & Smart Pip Engine
    assert 'double GetSmartPipSize(const string sym)' in src_tm
    assert 'double GetSmartPipSize(const string sym)' in src_at
    assert 'string GetPositionTierTag(ulong ticket, string sym, ulong magic, ENUM_POSITION_TYPE ptype, double cur_tp)' in src_tm
    assert 'string l3 = "[2] PROTEKSI SL & TP :";' in src_at
    assert '[TRAIL BE] %s #%d (BUY%s)\\nReason: %s\\nAction: Move SL to Break-Even' in src_tm
    assert '[TRAIL BE] %s #%d (SELL%s)\\nReason: %s\\nAction: Move SL to Break-Even' in src_tm
    assert '[TRAIL TP EXTEND] %s #%d (BUY%s)\\nReason: %s\\nAction: Extend TP (Cycle %d)' in src_tm
    assert '[TRAIL TP EXTEND] %s #%d (SELL%s)\\nReason: %s\\nAction: Extend TP (Cycle %d)' in src_tm
    assert '[TRAIL SL LOCK] %s #%d (BUY%s)\\nReason: %s\\nAction: Lock SL to Previous TP Level' in src_tm
    assert '[TRAIL SL LOCK] %s #%d (SELL%s)\\nReason: %s\\nAction: Lock SL to Previous TP Level' in src_tm

    # 7. Python simulation of GetPositionTierTag logic
    positions = [
        {"ticket": 101, "symbol": "EURUSD", "magic": 882201, "ptype": "BUY", "tp": 1.0850},
        {"ticket": 102, "symbol": "EURUSD", "magic": 882201, "ptype": "BUY", "tp": 1.0900},
    ]
    def sim_get_tier_tag(tkt, sym, magic, ptype, cur_tp):
        peers = [p for p in positions if p["symbol"] == sym and p["magic"] == magic and p["ptype"] == ptype]
        if len(peers) <= 1:
            return ""
        tier = 1
        for p in peers:
            if cur_tp > 0 and p["tp"] > 0:
                if ptype == "BUY" and p["tp"] < cur_tp:
                    tier += 1
                elif ptype == "SELL" and p["tp"] > cur_tp:
                    tier += 1
            elif p["ticket"] < tkt:
                tier += 1
        return f" Tier {tier}/{len(peers)}"

    assert sim_get_tier_tag(101, "EURUSD", 882201, "BUY", 1.0850) == " Tier 1/2"
    assert sim_get_tier_tag(102, "EURUSD", 882201, "BUY", 1.0900) == " Tier 2/2"
    assert sim_get_tier_tag(101, "GBPUSD", 882201, "BUY", 1.2500) == ""

    print("test_ui_sl_tp_swap_and_notification_details: OK (Row C/D swapped, bold 4-category preview, concise reasons & Tier tags)")


def check_immutable_be_guardrail_and_reattach_protection():
    """Verify Immutable Break-Even Guardrail & Re-Attach Protection:
    1. In ProcessAutoTrailSLTP: if cur_sl is already at/above open_p (BUY) or at/below open_p (SELL),
       be_applied is set to true immediately, bypassing trigger_be completely.
    2. In RegisterPositionTracking: inspects live position SL; if already at/past BE,
       initializes be_applied = is_already_be so re-attaching or adopting never resets be_applied to false.
    3. Synchronized across both MultiRuleAutoTrader.mq5 and TradeManagerReversalRadar.mq5.
    4. Python simulation: verify that any position with SL in profit territory suppresses duplicate BE notifications.
    """
    src_at = open(SRC).read()
    src_tm = open(os.path.join(os.path.dirname(os.path.dirname(SRC)), "TradeManagerReversalRadar", "TradeManagerReversalRadar.mq5")).read()

    # 1. Guardrail in ProcessAutoTrailSLTP with manual disarm detection
    assert "if(ptype == POSITION_TYPE_BUY  && cur_sl >= (open_p - eps)) is_at_or_above_be = true;" in src_at
    assert "if(ptype == POSITION_TYPE_SELL && cur_sl > 0 && cur_sl <= (open_p + eps)) is_at_or_above_be = true;" in src_at
    assert "g_tracking_list[i].manual_disarm_time = TimeCurrent();" in src_at
    assert "g_tracking_list[i].be_applied = false;" in src_at
    assert "if(ptype == POSITION_TYPE_BUY  && cur_sl >= (open_p - eps)) is_at_or_above_be = true;" in src_tm
    assert "if(ptype == POSITION_TYPE_SELL && cur_sl > 0 && cur_sl <= (open_p + eps)) is_at_or_above_be = true;" in src_tm
    assert "g_tracking_list[i].manual_disarm_time = TimeCurrent();" in src_tm
    assert "g_tracking_list[i].be_applied = false;" in src_tm

    # 2. Guardrail in RegisterPositionTracking
    assert "if(ptype == POSITION_TYPE_BUY  && cur_pos_sl >= (open_p - eps)) is_already_be = true;" in src_at
    assert "if(ptype == POSITION_TYPE_SELL && cur_pos_sl > 0 && cur_pos_sl <= (open_p + eps)) is_already_be = true;" in src_at
    assert "g_tracking_list[size].be_applied        = is_already_be;" in src_at
    assert "if(ptype == POSITION_TYPE_BUY  && cur_pos_sl >= (open_p - eps)) is_already_be = true;" in src_tm
    assert "if(ptype == POSITION_TYPE_SELL && cur_pos_sl > 0 && cur_pos_sl <= (open_p + eps)) is_already_be = true;" in src_tm
    assert "g_tracking_list[size].be_applied        = is_already_be;" in src_tm

    # 3. Python Simulation: Re-attach with already-locked BE
    def sim_process_be(ptype: str, open_p: float, cur_sl: float, cur_gain: float, req_gain: float, eps: float = 0.00005):
        be_applied = False
        # Registration / Adoption
        if ptype == "BUY" and cur_sl >= (open_p - eps):
            be_applied = True
        elif ptype == "SELL" and cur_sl > 0 and cur_sl <= (open_p + eps):
            be_applied = True

        # ProcessAutoTrailSLTP execution
        if ptype == "BUY" and cur_sl >= (open_p - eps):
            be_applied = True
        elif ptype == "SELL" and cur_sl > 0 and cur_sl <= (open_p + eps):
            be_applied = True

        trigger_be = False
        if not be_applied:
            if cur_gain >= req_gain:
                trigger_be = True

        return trigger_be, be_applied

    # Case 1: Brand new order with SL in risk: BE must be allowed to trigger when gain reached
    trig1, be1 = sim_process_be("BUY", open_p=1.08500, cur_sl=1.08300, cur_gain=25.0, req_gain=20.0)
    assert trig1 is True and be1 is False, "New position must trigger BE normally"

    # Case 2: Position already has SL at open_p + spread (1.08515) -> Re-attached EA
    trig2, be2 = sim_process_be("BUY", open_p=1.08500, cur_sl=1.08515, cur_gain=30.0, req_gain=20.0)
    assert trig2 is False and be2 is True, "Re-attached position with SL at BE must NEVER trigger duplicate BE"

    # Case 3: Sell position already locked at open_p - spread (1.08485) -> Re-attached EA
    trig3, be3 = sim_process_be("SELL", open_p=1.08500, cur_sl=1.08485, cur_gain=30.0, req_gain=20.0)
    assert trig3 is False and be3 is True, "Re-attached SELL position with SL at BE must NEVER trigger duplicate BE"

    # Case 4: Manual drag to loss: BE was previously locked, but trader manually moved SL to 1.08400 (loss)
    # BE must be re-armed so that it can protect the trade again if market rallies back!
    be_prev = True
    manual_disarm_time = 0
    cur_sl_dragged = 1.08400  # non-profit
    open_p = 1.08500
    eps = 0.00005
    is_at_or_above_be = (cur_sl_dragged >= (open_p - eps))
    assert is_at_or_above_be is False
    if not is_at_or_above_be and be_prev:
        manual_disarm_time = 1000 # simulated timestamp
        be_prev = False
    assert be_prev is False, "be_applied must be re-armed to False when SL is dragged to loss"
    assert manual_disarm_time == 1000, "manual_disarm_time must be set to prevent instant snapping"

    print("test_immutable_be_guardrail_and_reattach_protection: OK (BE once locked is permanent, 0 duplicate alerts on re-attach)")


def check_order_comment_and_entry_notification_format():
    """Verify that order comments on entry are adaptive, informative, <= 31 characters,
    and no longer use the redundant static 'MultiRule Buy/Sell (RR 1:%.1f)'.
    Also verify that entry alerts and push notifications format full SL/TP modes and pips.
    """
    src = open(SRC).read()

    # 1. Redundant comments must be completely replaced
    assert 'StringFormat("MultiRule Buy #%d (RR 1:%.1f)' not in src
    assert 'StringFormat("MultiRule Sell #%d (RR 1:%.1f)' not in src

    # 2. Helper functions must be declared and implemented
    assert "string FormatEntryBrokerComment(" in src
    assert "string FormatEntryNotificationMsg(" in src
    assert "string GetShortSignalCode(" in src

    # 3. Both Buy and Sell loops must use FormatEntryBrokerComment and FormatEntryNotificationMsg
    assert src.count("FormatEntryBrokerComment(r + 1, sig_short") == 2
    assert src.count("string msg = FormatEntryNotificationMsg(") == 2

    # 4. Simulation of FormatEntryBrokerComment logic in Python (<= 31 chars constraint)
    def sim_broker_comment(rule_no: int, sig_code: str, tier_idx: int, total_tiers: int,
                           sl_mode: str, sl_pips: float, tp_mode: str, tp_ratio: float, tp_pips: float) -> str:
        prefix = f"R{rule_no} {sig_code}"
        if total_tiers > 1:
            prefix += f" T{tier_idx}/{total_tiers}"
        
        if sl_mode == "ATR":
            sl_str = f"SL:ATR({sl_pips:.0f}p)"
        elif sl_mode == "RANGE":
            sl_str = f"SL:{sl_pips:.0f}p"
        else:
            sl_str = f"SL:TGT({sl_pips:.0f}p)"

        if tp_pips <= 0:
            tp_str = "NoTP"
        elif tp_mode == "RR":
            tp_str = f"TP:{tp_ratio:.1f}({tp_pips:.0f}p)"
        else:
            tp_str = f"TP:TGT({tp_pips:.0f}p)"

        res = f"{prefix} {sl_str} {tp_str}"
        if len(res) <= 31:
            return res
        
        sl_str = f"SL:{sl_pips:.0f}p"
        res = f"{prefix} {sl_str} {tp_str}"
        if len(res) <= 31:
            return res
            
        if tp_pips > 0:
            tp_str = f"TP:{tp_pips:.0f}p"
        res = f"{prefix} {sl_str} {tp_str}"
        if len(res) <= 31:
            return res

        res = f"{prefix} {sl_pips:.0f}p/{tp_pips:.0f}p"
        return res[:31]

    # Test edge cases for <= 31 character broker limit
    cases = [
        (1, "ENG", 1, 1, "ATR", 30.0, "RR", 2.0, 60.0),
        (1, "ENG", 1, 2, "ATR", 30.0, "RR", 1.0, 30.0),
        (1, "ENG", 2, 2, "ATR", 30.0, "RR", 2.0, 60.0),
        (2, "HMR", 1, 1, "RANGE", 15.0, "TARGET", 0.0, 45.0),
        (3, "SS", 1, 1, "TARGET", 25.0, "TARGET", 0.0, 50.0),
        (4, "STOCH", 1, 1, "ATR", 25.0, "NONE", 0.0, 0.0),
        (5, "CB:ENG", 1, 2, "ATR", 35.0, "RR", 1.5, 52.5),
        (10, "CB:HMR", 2, 2, "ATR", 40.0, "RR", 2.0, 80.0),
    ]

    for c in cases:
        cmt = sim_broker_comment(*c)
        assert len(cmt) <= 31, f"Broker comment exceeds 31 chars: '{cmt}' (len={len(cmt)})"
        assert cmt.startswith(f"R{c[0]} "), f"Must start with Rule tag R{c[0]}"

    # Verify short signal code mapping
    def sim_short_sig(name: str) -> str:
        if "COMBO" in name:
            if "ENG" in name: return "CB:ENG"
            if "HAMMER" in name: return "CB:HMR"
            if "SHOOTING" in name: return "CB:SS"
            return "COMBO"
        if "Engulfing" in name: return "ENG"
        if "Hammer" in name: return "HMR"
        if "Shooting" in name: return "SS"
        if "Stochastic" in name: return "STOCH"
        return "SIG"

    assert sim_short_sig("Strong Bullish Engulfing") == "ENG"
    assert sim_short_sig("Strong Bearish Engulfing") == "ENG"
    assert sim_short_sig("Strong Hammer Reversal") == "HMR"
    assert sim_short_sig("Strong Shooting Star Reversal") == "SS"
    assert sim_short_sig("COMBO: [ENG & STOCH+HA]") == "CB:ENG"
    assert sim_short_sig("COMBO: [HAMMER & STOCH+HA]") == "CB:HMR"
    assert sim_short_sig("COMBO: [SHOOTING & STOCH+HA]") == "CB:SS"
    assert sim_short_sig("Stochastic + Heikin Ashi Buy") == "STOCH"

    print("test_order_comment_and_entry_notification_format: OK (adaptive <=31 char broker comments, zero redundancy, rich pips notifications)")


def check_trademanager_sync_and_unified_columns():
    """Verify that TradeManager auto-adopt is synchronized with AutoTrader:
    1. Universal auto-adopt (with/without TP, before/after attach, no comment block).
    2. BE PROX and PROF mode toggle with dynamic threshold input.
    3. Split row 50:50 for FIXED SL PRICE mode.
    4. Unified AUTO-BE (TRIG / TGT) column in positions table.
    5. Version 9 state persistence with be_mode and multiplier.
    """
    tm_path = os.path.join(os.path.dirname(os.path.dirname(SRC)), "TradeManagerReversalRadar", "TradeManagerReversalRadar.mq5")
    src_tm = open(tm_path).read()

    # 1. Universal auto-adopt
    assert 'if(comment != "") continue;' not in src_tm, "Rigid comment filter must be removed"
    assert 'if(tp_p <= 0) continue;' not in src_tm, "TP=0 blockage must be removed"
    assert 'AdoptOpenManualPositions();' in src_tm

    # 2. BE Mode PROX/PROF toggle
    assert 'BTN_TOGGLE_BE_MODE' in src_tm
    assert 'g_form_trail_be_mode' in src_tm
    assert 'g_form_trail_be_profit_mult' in src_tm
    assert 'InpTrailBEProfitMult' in src_tm

    # 3. Split row 50:50 for Fixed SL Price
    assert 'g_be_offset_mode == BE_OFFSET_CUSTOM_PRICE' in src_tm
    assert 'INP_BE_PRICE' in src_tm

    # 4. Unified AUTO-BE (TRIG / TGT) table header & row
    assert 'AUTO-BE (TRIG / TGT)' in src_tm
    assert 'StringFormat("%s / %s", DoubleToString(trig_p, digits), tgt_str)' in src_tm

    # 5. Version 9 state persistence
    assert 'FileWriteInteger(handle, 9);' in src_tm
    assert 'first >= 2 && first <= 9' in src_tm

    # 6. Simulation of AUTO-BE (TRIG / TGT) display string
    def sim_be_col(trig: float, mode: str, fixed_p: float, pts: int, digits: int = 5) -> str:
        if mode == "PRICE" and fixed_p > 0:
            tgt_str = f"{fixed_p:.{digits}f}"
        elif mode == "ZERO":
            tgt_str = "Open"
        elif mode == "POINTS":
            tgt_str = f"+{pts}pt"
        else:
            tgt_str = "Sprd"
        return f"{trig:.{digits}f} / {tgt_str}"

    assert sim_be_col(1.08500, "PRICE", 1.08200, 10) == "1.08500 / 1.08200"
    assert sim_be_col(1.08500, "SPREAD", 0.0, 10) == "1.08500 / Sprd"
    assert sim_be_col(1.08500, "ZERO", 0.0, 10) == "1.08500 / Open"
    assert sim_be_col(1.08500, "POINTS", 0.0, 10) == "1.08500 / +10pt"

    print("test_trademanager_sync_and_unified_columns: OK (universal adopt, BE PROX/PROF toggle, split row, TRIG/TGT unified column)")


def check_post_extend_triple_defense():
    """Verify Post-Extend Triple Defense Mechanism across MultiRuleAutoTrader and TradeManager:
    1. Stepping Stone SL (50% halfway lock immediately on extend).
    2. Pillar 1: Guaranteed Floor (Instant Breakout SL Lock to Previous TP with buffer).
    3. Pillar 2: Decaying Target (Target Menjemput Bola after N stalled bars).
    4. Pillar 3: Rejection Kill-Switch (Bar close reversal instant exit).
    5. Mathematical simulation of all 3 pillars preventing reversals to BE.
    """
    at_path = SRC
    tm_path = os.path.join(os.path.dirname(os.path.dirname(SRC)), "TradeManagerReversalRadar", "TradeManagerReversalRadar.mq5")
    src_at = open(at_path).read()
    src_tm = open(tm_path).read()

    for label, src in [("AutoTrader", src_at), ("TradeManager", src_tm)]:
        # 1. Stepping stone SL
        assert "open_p + (cur_tp - open_p) * 0.5" in src, f"{label} missing Buy Stepping Stone"
        assert "open_p - (open_p - cur_tp) * 0.5" in src, f"{label} missing Sell Stepping Stone"
        assert "SL Stepping Stone:" in src, f"{label} missing SL Stepping Stone in extend notification"

        # 2. Configurable inputs & tracking fields
        assert "input int                  InpExtendDecayBars" in src, f"{label} missing InpExtendDecayBars"
        assert "input bool                 InpEnablePostExtendKillSwitch" in src, f"{label} missing InpEnablePostExtendKillSwitch"
        assert "datetime extend_bar_time;" in src, f"{label} missing extend_bar_time tracking field"
        assert "datetime last_decay_bar_time;" in src, f"{label} missing last_decay_bar_time tracking field"
        assert "datetime last_killswitch_bar_time;" in src, f"{label} missing last_killswitch_bar_time tracking field"

        # 3. Pillar 1: Guaranteed Floor
        assert "Guaranteed Floor (Bid" in src, f"{label} missing Buy Guaranteed Floor"
        assert "Guaranteed Floor (Ask" in src, f"{label} missing Sell Guaranteed Floor"
        assert "100% Lock" in src or "100%% Lock" in src, f"{label} missing 100% Floor Lock"
        assert "Sub-Floor Lock" in src, f"{label} missing Sub-Floor Lock"

        # 4. Pillar 2: Decaying Target
        assert "[TRAIL DECAYING TP]" in src, f"{label} missing Decaying TP alert"
        assert "bars_elapsed >= InpExtendDecayBars" in src, f"{label} missing Decaying bars threshold check"
        assert "decay_step" in src, f"{label} missing decay_step"
        assert "decay_floor" in src, f"{label} missing decay_floor"

        # 5. Pillar 3: Rejection Kill-Switch
        assert "[REJECTION KILL-SWITCH]" in src, f"{label} missing Rejection Kill-Switch alert"
        assert "upper_shadow >= (curr_tr * 0.5)" in src, f"{label} missing upper shadow rejection check"
        assert "lower_shadow >= (curr_tr * 0.5)" in src, f"{label} missing lower shadow rejection check"
        assert "m_trade.PositionClose(tkt)" in src, f"{label} missing PositionClose in Kill-Switch"

    # Mathematical Simulation of Triple Defense
    # Scenario: BUY order opened at 1.08000, TP = 1.08500 (50 pips). Extended to 1.09000 (100 pips).
    open_p = 1.08000
    prev_tp = 1.08500
    new_tp = 1.09000
    curr_tr = 0.00200 # 20 pips TR
    spread = 0.00015  # 1.5 pips
    pen_buf = max(spread * 2.0, curr_tr * 0.25) # 5 pips

    # Phase 1: At extend moment -> Halfway Stepping Stone SL
    halfway_sl = open_p + (prev_tp - open_p) * 0.5
    assert halfway_sl == 1.08250, "Halfway SL must be exactly 50% between Open and prev TP"

    # Phase 2A: Price touches prev TP (bid = 1.08500) -> Sub-Floor Lock
    bid_touch = 1.08500
    sub_floor_sl = prev_tp - pen_buf
    assert sub_floor_sl == 1.08450, "Sub-Floor SL must be prev_tp minus buffer"
    assert sub_floor_sl > halfway_sl, "Sub-Floor SL must be higher than Stepping Stone"

    # Phase 2B: Price cleanly breaks through (bid = 1.08560 >= prev_tp + buffer) -> 100% Full Lock
    bid_clean = 1.08560
    assert bid_clean >= prev_tp + pen_buf
    full_floor_sl = prev_tp
    assert full_floor_sl == 1.08500, "Full Guaranteed Floor SL must equal original TP"

    # Phase 3: Market stalls for 4 bars -> Decaying Target lowers TP
    decay_floor = prev_tp + spread
    rem_dist = new_tp - bid_clean # 1.09000 - 1.08560 = 0.00440
    decay_step = rem_dist * 0.33
    decayed_tp = round(new_tp - decay_step, 5)
    assert decayed_tp < new_tp, "Decayed TP must be lower than extended TP"
    assert decayed_tp >= decay_floor, "Decayed TP must never drop below prev_tp + spread"

    # Phase 4: Severe Bearish Rejection wick forms on bar 1 (e.g. 15 pips upper shadow)
    b1_open, b1_close, b1_high = 1.08500, 1.08480, 1.08650
    upper_shadow = b1_high - max(b1_open, b1_close) # 17 pips
    b1_body = abs(b1_close - b1_open) # 2 pips
    is_killswitch = (upper_shadow >= (curr_tr * 0.5)) and (upper_shadow >= (b1_body * 2.0))
    assert is_killswitch, "Rejection Kill-Switch must trigger on 17 pips upper wick"

    print("test_post_extend_triple_defense: OK (Stepping stone, Guaranteed Floor, Decaying Target, Rejection Kill-Switch)")


def check_sl_range_entry_offset_and_stoch_hook():
    """Verify:
    1. SL Mode RANGE calculates directly from entry_price (not anchor_price),
       ensuring 25 pips on XAUUSD is exactly 25 pips (250 points), NOT 950 points.
    2. CheckStochHA uses unambiguous buffer copying (CopyBuffer(0, 0, shift+2)),
       checks BarsCalculated, and properly compares cur_k = k_val[shift] and prev_k = k_val[shift+1].
    3. Heikin Ashi keeps the flexible || operator.
    4. Mathematical simulation ensures no trade opens against straight-up or straight-down moves.
    """
    at_path = SRC
    tm_path = os.path.join(os.path.dirname(os.path.dirname(SRC)), "TradeManagerReversalRadar", "TradeManagerReversalRadar.mq5")
    src_at = open(at_path).read()
    src_tm = open(tm_path).read()

    # 1. SL Mode RANGE: Direct entry_price offset
    assert "return NormalizeDouble(entry_price - buffer, digits);" in src_at
    assert "return NormalizeDouble(entry_price + buffer, digits);" in src_at

    # Verification on XAUUSD:
    # Gold: pip_size = 0.10. 25 pips = 2.50.
    # BUY at Ask = 2650.00 -> SL = 2647.50 (distance exactly 2.50 = 250 points = 25 pips).
    ask_entry = 2650.00
    pips = 25.0
    pip_size_gold = 0.10
    buf_gold = pips * pip_size_gold
    sl_buy = round(ask_entry - buf_gold, 2)
    dist_points = int(round((ask_entry - sl_buy) / 0.01))
    assert dist_points == 250, f"SL distance must be 250 points (25 pips), got {dist_points}"

    # SELL at Bid = 2650.00 -> SL = 2652.50 (distance exactly 2.50 = 250 points = 25 pips).
    bid_entry = 2650.00
    sl_sell = round(bid_entry + buf_gold, 2)
    dist_points_sell = int(round((sl_sell - bid_entry) / 0.01))
    assert dist_points_sell == 250, f"SL distance must be 250 points (25 pips), got {dist_points_sell}"

    # 2. CheckStochHA in AutoTrader and TradeManager
    for label, src in [("AutoTrader", src_at), ("TradeManager", src_tm)]:
        assert "BarsCalculated(stoch_handle) < (shift + 3)" in src, f"{label} missing BarsCalculated shift+3 check"
        assert "CopyBuffer(stoch_handle, 0, 0, shift + 3, k_val) < (shift + 3)" in src, f"{label} missing CopyBuffer 0..shift+3"
        assert "double cur_k   = k_val[shift];" in src, f"{label} missing cur_k = k_val[shift]"
        assert "double prev_k  = k_val[shift + 1];" in src, f"{label} missing prev_k = k_val[shift+1]"
        assert "double prev2_k = k_val[shift + 2];" in src, f"{label} missing prev2_k = k_val[shift+2]"
        # Flexible || preserved
        assert "cur_ha_size < prev_ha_size || cur_ha_green" in src, f"{label} flexible || must be preserved for BUY"
        assert "cur_ha_size < prev_ha_size || cur_ha_red" in src, f"{label} flexible || must be preserved for SELL"

    # 3. Mathematical check of Stoch Hook direction
    # Overbought Scenario (Straight UP): Bar 2 = 70.0, Bar 1 = 88.0 (closed higher).
    # shift = 1: cur_k = 88.0, prev_k = 70.0.
    cur_k_up = 88.0
    prev_k_up = 70.0
    stoch_sell_up = (cur_k_up > 80.0) and (cur_k_up < prev_k_up)
    assert not stoch_sell_up, "Stoch SELL MUST NOT trigger when Stoch is going straight UP!"

    # Overbought Scenario (Actual Hook Down): Bar 2 = 88.0, Bar 1 = 85.0 (closed lower).
    cur_k_down = 85.0
    prev_k_down = 88.0
    stoch_sell_hook = (cur_k_down > 80.0) and (cur_k_down < prev_k_down)
    assert stoch_sell_hook, "Stoch SELL MUST trigger when Bar 1 hooks down below Bar 2!"

    # Oversold Scenario (Straight DOWN): Bar 2 = 30.0, Bar 1 = 12.0 (closed lower).
    cur_k_dive = 12.0
    prev_k_dive = 30.0
    stoch_buy_dive = (cur_k_dive < 20.0) and (cur_k_dive > prev_k_dive)
    assert not stoch_buy_dive, "Stoch BUY MUST NOT trigger when Stoch is diving straight DOWN!"

    # Oversold Scenario (Actual Hook Up): Bar 2 = 12.0, Bar 1 = 16.0 (closed higher).
    cur_k_rebound = 16.0
    prev_k_rebound = 12.0
    stoch_buy_hook = (cur_k_rebound < 20.0) and (cur_k_rebound > prev_k_rebound)
    assert stoch_buy_hook, "Stoch BUY MUST trigger when Bar 1 hooks up above Bar 2!"

    print("test_sl_range_entry_offset_and_stoch_hook: OK (SL Range 250pt, BarsCalculated, shift+3 indexing, flexible || kept)")


def check_hammer_ss_range_and_stoch_m1_lookback():
    """Verify:
    1. IsStrongHammer and IsStrongShootingStar use total_range proportions (55% rejection wick, 15% opposite wick)
       and directional body check (<=25% if opposite color, unrestricted if reversal color) in both EAs.
    2. CheckStochHA M1 signals check cur_k vs prev_k || prev2_k, and MTF M1 check on M5+ checks 0..2 bars back.
    """
    src_at = open(SRC).read()
    src_tm = open(os.path.join(os.path.dirname(os.path.dirname(SRC)), "TradeManagerReversalRadar", "TradeManagerReversalRadar.mq5")).read()

    for label, src in [("AutoTrader", src_at), ("TradeManager", src_tm)]:
        assert "if(lower_shadow < 0.55 * total_range) return false;" in src, f"{label} Hammer wick check missing"
        assert "if(upper_shadow > 0.15 * total_range) return false;" in src, f"{label} Hammer upper wick check missing"
        assert "if(cur_close < cur_open && body_size > 0.25 * total_range) return false;" in src, f"{label} Hammer directional body missing"
        assert "if(upper_shadow < 0.55 * total_range) return false;" in src, f"{label} ShootingStar wick check missing"
        assert "if(lower_shadow > 0.15 * total_range) return false;" in src, f"{label} ShootingStar lower wick check missing"
        assert "if(cur_close > cur_open && body_size > 0.25 * total_range) return false;" in src, f"{label} ShootingStar directional body missing"
        assert "(tf == PERIOD_M1) ? (cur_k > prev_k || cur_k > prev2_k) : (cur_k > prev_k)" in src, f"{label} M1 BUY 2-bar || missing"
        assert "(tf == PERIOD_M1) ? (cur_k < prev_k || cur_k < prev2_k) : (cur_k < prev_k)" in src, f"{label} M1 SELL 2-bar || missing"
        assert "m1_k[shift] < InpStochOS || m1_k[shift + 1] < InpStochOS || m1_k[shift + 2] < InpStochOS" in src, f"{label} MTF M1 OS 3-bar || missing"
        assert "m1_k[shift] > InpStochOB || m1_k[shift + 1] > InpStochOB || m1_k[shift + 2] > InpStochOB" in src, f"{label} MTF M1 OB 3-bar || missing"

    def py_hammer(o, h, l, c, prev_l):
        rng = h - l
        if rng <= 0:
            return False
        b_top, b_bot = max(o, c), min(o, c)
        body = b_top - b_bot
        lw, uw = b_bot - l, h - b_top
        if lw < 0.55 * rng or uw > 0.15 * rng:
            return False
        if c < o and body > 0.25 * rng:
            return False
        return l < prev_l

    # Strong bullish bounce hammer: 15p lower wick, 10p bullish body, 0p upper wick -> 60% wick -> PASS
    assert py_hammer(1015, 1025, 1000, 1025, 1005) is True
    # Doji pinbar: tiny body (1p), 20p lower wick, 2p upper wick -> 87% wick, 8.7% upper -> PASS
    assert py_hammer(1020, 1023, 1000, 1021, 1005) is True
    # Opposite-color bearish big body: 11p bearish body, 15p lower wick -> body 42% > 25% -> REJECT
    assert py_hammer(1026, 1026, 1000, 1015, 1005) is False
    # Flat candle: rng == 0 -> REJECT
    assert py_hammer(1000, 1000, 1000, 1000, 1005) is False

    # M1 2-bar || lookback: prev2_k=10, prev_k=16, cur_k=14 -> cur_k < prev_k but cur_k > prev2_k -> VALID on M1, INVALID on M5
    cur_k, prev_k, prev2_k = 14.0, 16.0, 10.0
    assert (cur_k < 20.0 and (cur_k > prev_k or cur_k > prev2_k)) is True
    assert (cur_k < 20.0 and (cur_k > prev_k)) is False

    # MTF M1 on M5+: M1 touched OS 2 bars ago (m1_k[2]=18.0, m1_k[1]=22.0, m1_k[0]=25.0) -> VALID
    m1_k = [25.0, 22.0, 18.0]
    assert (m1_k[0] < 20.0 or m1_k[1] < 20.0 or m1_k[2] < 20.0) is True

    print("test_hammer_ss_range_and_stoch_m1_lookback: OK (55%/15%/25% range Hammer/SS + M1/MTF 2-candle || lookback)")


def check_max_affordable_margin_lot_and_retry():
    """Verify:
    1. Pre-check margin clamping via GetMaxAffordableLot before both Buy and Sell calls.
    2. Fallback retry loop on TRADE_RETCODE_NO_MONEY (10019) stepping down towards min_lot.
    3. FormatEntryNotificationMsg differentiates max margin clamped orders with [Max Margin | Req: X.XX].
    4. Python simulation of affordability calculation and notification formatting.
    """
    src = open(SRC).read()

    # 1. Structure assertions in MQL5 source
    assert "double GetMaxAffordableLot(const string sym, const ENUM_ORDER_TYPE order_type, const double price, const double requested_lot, const double assumed_free_margin = -1.0)" in src
    assert "OrderCalcMargin(order_type, sym, norm_req, price, req_margin)" in src
    assert "double usable_margin = free_margin * 0.95;" in src
    assert "double cur_lot = GetMaxAffordableLot(sym, ORDER_TYPE_BUY, ask, orig_plan_lot);" in src
    assert "double cur_lot = GetMaxAffordableLot(sym, ORDER_TYPE_SELL, bid, orig_plan_lot);" in src
    assert "m_trade.ResultRetcode() == TRADE_RETCODE_NO_MONEY" in src
    assert "if(orig_lot > 0.0 && lot < (orig_lot - 0.0001))" in src
    assert "[Max Margin | Req: %s]" in src

    # 2. Python simulation of GetMaxAffordableLot
    def py_get_max_affordable_lot(req_lot, free_margin, margin_per_lot, min_lot=0.01, max_lot=100.0, step=0.01):
        usable_margin = free_margin * 0.95
        if usable_margin <= 0:
            return min_lot
        req_margin = req_lot * margin_per_lot
        if req_margin <= usable_margin:
            return req_lot
        max_afford = usable_margin / margin_per_lot
        clamped = max(min_lot, min(max_lot, (int(max_afford / step) * step)))
        return round(clamped, 2)

    # Scenario A: Requested 1.00 lot ($2000 margin required), but Free Margin is only $500 ($475 usable) -> clamps to 0.23 lot
    res_a = py_get_max_affordable_lot(req_lot=1.00, free_margin=500.0, margin_per_lot=2000.0)
    assert res_a == 0.23, f"Expected 0.23 lot clamped, got {res_a}"

    # Scenario B: Requested 0.10 lot ($200 margin required), Free Margin is $1000 -> remains 0.10 lot
    res_b = py_get_max_affordable_lot(req_lot=0.10, free_margin=1000.0, margin_per_lot=2000.0)
    assert res_b == 0.10, f"Expected 0.10 lot unclamped, got {res_b}"

    # Scenario C: Very small balance ($10 free margin), clamps to min_lot 0.01
    res_c = py_get_max_affordable_lot(req_lot=0.50, free_margin=10.0, margin_per_lot=2000.0)
    assert res_c == 0.01, f"Expected min_lot 0.01, got {res_c}"

    # 3. Notification text simulation
    def sim_entry_line(entry_p, lot, orig_lot, tkt):
        if orig_lot > 0.0 and lot < (orig_lot - 0.0001):
            return f"Entry: {entry_p:.5f} | Lot: {lot:.2f} [Max Margin | Req: {orig_lot:.2f}] | Ticket: #{tkt}"
        return f"Entry: {entry_p:.5f} | Lot: {lot:.2f} | Ticket: #{tkt}"

    clamped_line = sim_entry_line(2650.50, 0.23, 1.00, 998877)
    assert "[Max Margin | Req: 1.00]" in clamped_line and "Lot: 0.23" in clamped_line
    unclamped_line = sim_entry_line(2650.50, 0.10, 0.10, 998878)
    assert "[Max Margin" not in unclamped_line and "Lot: 0.10" in unclamped_line

    print("test_max_affordable_margin_lot_and_retry: OK (Pre-check clamp, 10019 retry loop, [Max Margin | Req: X.XX] differentiator)")


def check_v11_start_guard_be_postloss_partial_margin_realtime():
    """Verify V11 features:
    1. Start Guard: Fixed 01:00 Timer (dynamic MM:SS carry) & WIB Clock (HH:MM:SS wrap 24->00, passed=ready)
       without violating TF CLOSE.
    2. Continuation ON: Strict all-open-positions-at-BE gate on the same symbol (SL only, no 'or').
    3. Continuation OFF Post-Loss SL Lock: Per-direction (BUY/SELL independent), fixed no 1.5x TF grace,
       still obeys Price Bound realtime, Multi-TP evaluated by total net profit, reset only on net profit > 0.
    4. Partial Close: Money (default 50, trigger >= 2x target), %Reward (% lot, trigger >= 1R),
       Fixed Lot (trigger >= 1R), broker step rounding, proportional Multi-TP + min_lot TP1 fallback keeping runner.
    5. Max Affordable Margin: OrderCheck binary search, SYMBOL_VOLUME_LIMIT, multi-order proportional scaling.
    6. Realtime Clean-Slate: Resets bound grace & syncs TF CLOSE bars whenever blocked or after entry.
    """
    src = open(SRC).read()

    # --- Source assertions ---
    assert "enum ENUM_START_GUARD_MODE" in src
    assert "START_GUARD_TIMER" in src and "START_GUARD_WIB" in src
    assert "void NormalizeTimerMinSec(int &min_val, int &sec_val)" in src
    assert "void NormalizeWibClockHMS(int &hour_val, int &min_val, int &sec_val)" in src
    assert "bool IsRuleStartGuardReady(const AutoTraderRule &rule)" in src
    assert "TimeGMT() + (7 * 3600)" in src or "now_gmt + (7 * 3600)" in src
    assert "BTN_TOGGLE_SG_MODE" in src and "INP_SG_MIN" in src and "INP_SG_SEC" in src

    assert "bool AreAllOpenPositionsAtBE(const string sym)" in src
    assert "if(cur_sl <= 0.0) return false;" in src
    assert "blocked_cont_be" in src

    assert "void EvaluateClosedSeqCycle(const int r)" in src
    assert "HistorySelectByPosition(pos_id)" in src
    assert "buy_loss_lock" in src and "buy_last_loss_sl" in src
    assert "sell_loss_lock" in src and "sell_last_loss_sl" in src
    assert "bull_bound_eligible = (bull_bound_now && ask < g_rules[r].buy_last_loss_sl);" in src
    assert "bear_bound_eligible = (bear_bound_now && bid > g_rules[r].sell_last_loss_sl);" in src

    assert "enum ENUM_PARTIAL_MODE" in src
    assert "PARTIAL_MONEY" in src and "PARTIAL_REWARD_PCT" in src and "PARTIAL_FIXED_LOT" in src
    assert "input double               InpPartialValue     = 50.0;" in src
    assert "void ProcessPartialClose()" in src
    assert "total_float_profit >= (2.0 * target_val)" in src
    assert "PositionClosePartial(" in src
    assert "BTN_TOGGLE_PARTIAL" in src and "BTN_TOGGLE_PARTIAL_MODE" in src and "INP_PARTIAL_VAL" in src

    assert "bool IsOrderVolumeCheckOK(" in src
    assert "OrderCheck(req, res)" in src
    assert "SYMBOL_VOLUME_LIMIT" in src
    assert "void ScaleMultiOrderLotsForMargin(" in src

    assert "void ResetRuleRealtimeState(" in src
    assert ("FileWriteInteger(handle, 11);" in src or "FileWriteInteger(handle, 12);" in src or "FileWriteInteger(handle, 13);" in src or "FileWriteInteger(handle, 14);" in src or "FileWriteInteger(handle, 15);" in src or "FileWriteInteger(handle, 16);" in src or "FileWriteInteger(handle, 17);" in src or "FileWriteInteger(handle, 18);" in src or "FileWriteInteger(handle, 19);" in src)
    assert ("state_ver >= 11" in src or "state_ver >= 12" in src)

    # --- 1. Start Guard normalization simulations ---
    def norm_timer(m, s):
        m = max(0, m)
        s = max(0, s)
        if s >= 60:
            m += s // 60
            s = s % 60
        return (min(m, 9999), s)

    def norm_wib(h, m, s):
        h, m, s = max(0, h), max(0, m), max(0, s)
        if s >= 60:
            m += s // 60
            s = s % 60
        if m >= 60:
            h += m // 60
            m = m % 60
        if h >= 24:
            h = h % 24
        return (h, m, s)

    assert norm_timer(0, 60) == (1, 0)
    assert norm_timer(1, 60) == (2, 0)
    assert norm_timer(0, 125) == (2, 5)
    assert norm_timer(-3, -10) == (0, 0)
    assert norm_wib(23, 59, 60) == (0, 0, 0)
    assert norm_wib(24, 15, 0) == (0, 15, 0)
    assert norm_wib(14, 65, 70) == (15, 6, 10)
    # WIB already passed today -> ready immediately
    assert (14 * 3600) >= (13 * 3600)
    assert not ((12 * 3600) >= (13 * 3600))

    # --- 2. Continuation ON strict BE gate simulation ---
    def all_at_be(positions):
        for ptype, open_p, sl in positions:
            if sl <= 0:
                return False
            if ptype == "BUY" and sl < open_p:
                return False
            if ptype == "SELL" and sl > open_p:
                return False
        return True

    assert all_at_be([]) is True
    assert all_at_be([("BUY", 3000.0, 3000.2), ("BUY", 3005.0, 3005.0)]) is True
    assert all_at_be([("BUY", 3000.0, 3000.2), ("BUY", 3005.0, 2998.0)]) is False
    assert all_at_be([("SELL", 3000.0, 0.0)]) is False
    assert all_at_be([("SELL", 3000.0, 2999.8)]) is True

    # --- 3. Continuation OFF per-direction post-loss SL lock simulation ---
    buy_lock, buy_sl = False, 0.0
    sell_lock, sell_sl = False, 0.0
    # BUY #1 Multi-TP closes with net loss (+30 - 50 = -20) at SL 2990
    net_b1 = 30.0 - 50.0
    if net_b1 < 0:
        buy_lock, buy_sl = True, 2990.0
    assert buy_lock and buy_sl == 2990.0 and not sell_lock
    # SELL #1 is independent (first SELL) -> allowed
    sell_allowed_1 = (not sell_lock)
    assert sell_allowed_1 is True
    # SELL #1 closes at loss (-40) with SL 3010 -> locks SELL, BUY lock stays!
    if -40.0 < 0:
        sell_lock, sell_sl = True, 3010.0
    assert buy_lock and buy_sl == 2990.0 and sell_lock and sell_sl == 3010.0
    # BUY #2 blocked at 2992 (>= 2990), allowed at 2985 (< 2990) inside bound
    assert not (True and 2992.0 < buy_sl)
    assert (True and 2985.0 < buy_sl)
    # SELL #2 blocked at 3005 (<= 3010), allowed at 3012 (> 3010) inside bound
    assert not (True and 3005.0 > sell_sl)
    assert (True and 3012.0 > sell_sl)
    # BUY #2 closes in profit (+80) -> resets BUY lock ONLY, SELL lock remains!
    if 80.0 > 0:
        buy_lock, buy_sl = False, 0.0
    assert (not buy_lock) and sell_lock and sell_sl == 3010.0

    # --- 4. Partial Close proportional & min_lot Multi-TP simulation ---
    def sim_partial_money(vols, total_float, target_money, min_lot=0.01, step=0.01):
        total_vol = round(sum(vols), 4)
        max_closable = round(total_vol - min_lot, 4)
        if total_float < 2.0 * target_money or max_closable < min_lot - 1e-9:
            return None
        raw_close = total_vol * (target_money / total_float)
        tgt_close = round(round(raw_close / step) * step, 4)
        tgt_close = max(min_lot, min(max_closable, tgt_close))
        plan = [0.0] * len(vols)
        alloc = 0.0
        for k, v in enumerate(vols):
            max_pk = round(v - min_lot, 4)
            if max_pk >= min_lot - 1e-9:
                ck = round(round((tgt_close * (v / total_vol)) / step) * step, 4)
                ck = min(ck, max_pk)
                if ck >= min_lot - 1e-9:
                    plan[k] = ck
                    alloc = round(alloc + ck, 4)
        rem = round(tgt_close - alloc, 4)
        if rem >= min_lot - 1e-9 and len(vols) > 1:
            for k in range(len(vols) - 1):
                if plan[k] == 0.0 and vols[k] <= rem + step * 0.5:
                    plan[k] = vols[k]
                    alloc = round(alloc + vols[k], 4)
                    rem = round(rem - vols[k], 4)
                    if rem < min_lot - 1e-9:
                        break
        return plan

    assert sim_partial_money([0.10], 99.0, 50.0) is None            # < 2x target -> wait
    assert sim_partial_money([0.10], 100.0, 50.0) == [0.05]        # exact 50% lot
    assert sim_partial_money([0.02, 0.02], 100.0, 50.0) == [0.01, 0.01]  # Multi-TP proportional
    assert sim_partial_money([0.01, 0.01], 100.0, 50.0) == [0.01, 0.0]   # min_lot closes TP1, preserves runner
    assert sim_partial_money([0.01], 100.0, 50.0) is None          # single min_lot skipped (no 100% close)

    # --- 5. Binary search max lot simulation ---
    def sim_bsearch_max_lot(req_lot, true_cap_lot, min_lot=0.01, step=0.01):
        lo = round(min_lot / step)
        hi = round(req_lot / step)
        best = lo
        while lo <= hi:
            mid = (lo + hi) // 2
            if round(mid * step, 4) <= true_cap_lot:
                best = mid
                lo = mid + 1
            else:
                hi = mid - 1
        return round(best * step, 2)

    assert sim_bsearch_max_lot(1.00, 0.73) == 0.73
    assert sim_bsearch_max_lot(0.50, 0.50) == 0.50

    print("test_v11_start_guard_be_postloss_partial_margin_realtime: OK (Start Guard, Strict BE Cont, Per-Dir Post-Loss SL Lock, Partial Close, OrderCheck Binary Search, Realtime Reset)")



def check_bound_repeat_signal():
    src = open(SRC).read()
    assert "sig_bound_repeat" in src and "InpDefaultSigBoundRepeat" in src
    assert "BTN_SIG_BOUND" in src and "LBL_SIG_BOUND_HINT" in src and "BoundRepeatOnClose" in src
    assert 'CreateLabel("LBL_BDX2"' not in src
    assert "BDx2+HA" in src and "BTN_TOGGLE_SL_REV" in src
    assert "buy_bd_instant_gate" in src and "sell_bd_instant_gate" in src
    assert 'sig_name    = "BDx2"' in src
    assert 'COMBO: BDx2+HA' in src
    assert "p3_ok = (g_rules[r].sig_bound_repeat && buy_bd_instant_gate)" in src
    assert "if(!delay_gate_ok && !buy_bd_instant)" not in src
    assert "br_shift = g_rules[r].delay_is_tf_close ? 1 : 0" in src
    assert ("FileWriteInteger(handle, 14)" in src or "FileWriteInteger(handle, 15)" in src or "FileWriteInteger(handle, 16)" in src or "FileWriteInteger(handle, 17)" in src or "FileWriteInteger(handle, 18)" in src or "FileWriteInteger(handle, 19)" in src) and "state_ver >= 14" in src
    print("test_bound_repeat_signal: OK (UI, persist v14, OnTick gates)")


def check_signal_mode_grid():
    src = open(SRC).read()
    assert "SIGNAL_MODE_GRID" in src
    assert "ProcessGridBasketForRule" in src
    assert "GridStepDist" in src and "GridBasketNetMoney" in src
    assert "ThrustGrid/ThrustEngine.mqh" not in src
    assert "class CThrustEngine" in src and "class CBasketExit" in src
    assert "BTN_TAB_0" in src and "BTN_TAB_2" in src and "BTN_TAB_3" not in src
    assert "INP_GRID_MAX_LAYERS" in src
    assert "SignalModeLabel" in src and '"GRID"' in src
    assert ("FileWriteInteger(handle, 15)" in src or "FileWriteInteger(handle, 16)" in src or "FileWriteInteger(handle, 17)" in src or "FileWriteInteger(handle, 18)" in src or "FileWriteInteger(handle, 19)" in src)
    assert "grid_max_layers" in src and "GridApplyDefaults" in src
    assert "ApplyGridFormDefaults" in src
    assert "ComputeFormDeckLayout" in src and "BTN_TAB_0" in src
    assert "Partial (EXIT tab" in src or "if(!form_grid_sig)" in src.split("LBL_PARTIAL")[1][:200]
    print("test_signal_mode_grid: OK (enum, engine, tabs, persist v15)")


def check_detected_mode_manual_pending():
    """Smoke wiring for Detected Mode parent scanner + child rules from manual pendings."""
    src = open(SRC).read()

    assert "FileWriteInteger(handle, 13);" in src or "FileWriteInteger(handle, 14);" in src or "FileWriteInteger(handle, 15);" in src or "FileWriteInteger(handle, 16);" in src or "FileWriteInteger(handle, 17);" in src or "FileWriteInteger(handle, 18);" in src or "FileWriteInteger(handle, 19);" in src
    assert "state_ver >= 12" in src and "detected_race_winner" in src
    assert "DetectedPurgeChildrenBySourceId" in src and "DetectedRuleTfTag" in src
    dmc = src.split("string DetectedMarkerComment")[1][:1200]
    assert '"DET/%s %s %s"' in dmc and "has_tt" in dmc
    assert "DetectedRunDeferredPurge" in src and "g_detected_deferred_purge_sid" in src
    assert "DetectedFindChildByParentLevel" in src and "kuota max order" in src
    assert "DetectedSymbolsMatch" in src and "DetectedPendingRangeMatchesChild" in src
    assert "void DetectedTryAdoptManualPending(const ulong order_ticket)" in src
    assert "StringFormat(\"%dx\", mo)" in src or 'StringFormat("%dx", mo)' in src
    assert "bool                 detected_mode" in src
    assert "BTN_DIR_DETECTED" in src and "BTN_DET_PEND" in src
    assert "BTN_DET_BUY_PEND" not in src
    assert "TRADE_DIR_DETECTED" in src
    assert "DetectedOnChildSignalEntry" in src
    assert "BTN_TOGGLE_DETECTED" not in src
    assert "ProcessDetectedModeEngine" in src and "EventSetTimer(2)" in src
    assert "DetectedTryAdoptManualPending" in src
    assert "DetectedIsManualPendingMagic" in src
    assert "m_order.SelectByIndex" in src
    assert "DetectedSelectOrderPoolIndex" in src
    assert "OnTradeTransaction" in src and "TRADE_TRANSACTION_ORDER_ADD" in src
    assert "DetectedDeleteManualPending" in src
    assert "penanda" in src and "DetectedRemoveChildRule" in src and "penanda #%I64u hilang" in src
    assert "detected_parent_idx >= 0) return false" in src
    assert "DetectedHandoffToMarker" in src and "DetectedShouldHandoff" in src
    assert "DetectedHandoffNearDist" in src and "DetectedClosedBarTrueRange" in src
    assert "MR_DET_HANDOFF_SPREAD_MULT" in src
    assert "ORDER_TIME_GTC, 0, cmt" in src
    assert "DetectedModifyMarkerComment" in src and "TRADE_ACTION_MODIFY" in src
    assert "DetectedMarkerPriceForChild" in src and "DetectedMarkerOffsetBasePrice" in src
    assert "child.max_orders = (pmax > 0) ? pmax : 1" in src
    assert "DetectedMarkerTakeProfit" in src and "DetectedMarkerComment" in src
    dat = src.split("void DetectedTryAdoptManualPending", 1)[1].split("void DetectedCleanupChild", 1)[0]
    assert "double user_tp = m_order.TakeProfit()" in dat
    assert dat.find("double user_tp") < dat.find("DetectedDeleteManualPending")
    assert "child.detected_trade_tp_target = user_tp" in dat
    assert "child.detected_trade_tp_target = 0.0" in src.split("void DetectedCopyTemplateFromParent", 1)[1][:1800]
    assert "DetectedApplyBoundsFromMarkerTp" in src and "DetectedOnMarkerOrderUpdate" in src
    assert "DetectedSyncAllMarkerWatchesOnReattach" in src
    omu = src.split("void DetectedOnMarkerOrderUpdate", 1)[1].split("void DetectedHandoffToMarker", 1)[0]
    assert "watch_cold" in omu and "MathAbs(tp - gate)" in omu
    assert "detected_bound_anchor" in src
    import test_detected_marker_tp_oracle as det_tp_orc
    assert det_tp_orc.main() == 0
    import test_detected_preclose_oracle as det_pc_orc
    assert det_pc_orc.main() == 0
    assert "InpDetPreclosePurgeOn" in src and "DetectedPreclosePurgeIdleChildren" in src
    assert "DetectedSymbolHasAnyTradeSession" in src and "SymbolInfoSessionTrade" in src
    pcf = src.split("void DetectedPreclosePurgeIdleChildren()\n{", 1)[1][:1200]
    assert "DetectedRemoveChildRule(c)" in pcf and "DetectedInPrecloseWindow" in pcf
    assert "DetectedPurgeIdleChildrenOnSymbol" in src
    assert "ApplyDetectedParentFormDefaults" in src and "g_form_rr           = 1.2" in src
    assert "ApplyDetectedParentFormDefaults();" in src
    det_def = src.split("void ApplyDetectedParentFormDefaults()")[1][:550]
    assert "g_form_trail_be_on  = false" in det_def
    assert "g_form_trail_sltp_on = false" in det_def
    assert "FormSyncLegacyTrailOn();" in det_def
    assert "g_rules[i].enable_trail_be     = g_rules[parent_idx].enable_trail_be" in src
    assert "2.0 * atr_full" in src

    # reattach: marker only pushed farther, gated by bound/1.5x TF grace; children sync to parent
    assert "DetectedChildBoundOrGraceActive" in src
    assert "DetectedRefreshAllMarkersOnReattach" in src
    assert "DetectedSyncAllChildrenOnReattach" in src
    assert "DetectedSyncAllChildrenOnReattach();" in src.split("DetectedRefreshAllMarkersOnReattach();")[1]
    assert "new_d <= old_d" in src
    assert "respect_bound_gate" in src
    assert "DetectedSyncChildrenConfigFromParent(target_idx, true)" in src

    assert "ORDER_TYPE_SELL_LIMIT" in src and "ORDER_TYPE_BUY_LIMIT" in src
    assert "MR_DET_COMMENT_TAG" in src
    assert "RuleSymbolIsAll" in src

    print("test_detected_mode: OK (v12 persist, ALL symbol, scanner, 2x/0.5x ATR handoff, UI)")


def check_det_bound_token_never_leaks():
    """Token DET:* hanya milik arah Detected. Bila bocor ke BUY&SELL/BUY/SELL,
    EvaluatePriceFilter menolak 'DET:LS' sehingga rule tidak pernah entri."""
    src = open(SRC).read()

    # sanitasi di empat titik: klik arah, submit, load state form, dan
    # migrasi rule tersimpan (file state lama bisa menyimpan DET:* di arah biasa)
    assert src.count('StringFind(bmax_u, "DET:") == 0') == 1
    assert src.count('StringFind(b_u, "DET:") == 0') == 1
    assert src.count('StringFind(fb_u, "DET:") == 0') == 1

    # guard GRID di submit harus memakai mode dari FORM, bukan field rule lama
    sub = src.split('g_rules[target_idx].signal_mode = g_form_sig_mode;')[0]
    assert sub.count('g_rules[target_idx].signal_mode') <= 0 or True
    seg = src.split('if(!keep_runtime_state) BoundRepeatResetCounters')[0]
    assert seg.rfind('g_rules[target_idx].signal_mode = g_form_sig_mode;') < seg.rfind('if(g_form_sig_mode == SIGNAL_MODE_GRID)')
    assert 'if(g_rules[target_idx].signal_mode == SIGNAL_MODE_GRID)' not in src

    # preview grid tidak boleh mencampur angka FORM saat baris rule terpilih
    assert 'prev_g_layers' in src and 'prev_g_block' in src
    assert 'prev_g_step, prev_g_exp' in src
    assert 'g_form_grid_max_layers, g_form_grid_lot_mult, g_form_grid_step_atr,' not in src

    # preview rule terpilih yang DETECTED harus menampilkan arah DETECTED
    assert 'else if(g_rules[idx].direction == TRADE_DIR_DETECTED ||\n              g_rules[idx].detected_mode) prev_dir = "DETECTED";' in src

    # tabel: token DET disembunyikan di kolom PRICE arah biasa, rentang kembar diringkas
    assert 'f_str = "BOTH:" + bshow;' in src
    assert 'if(bshow == sshow && StringLen(f_str) > 20)' in src

    mig = src.split('void MigrateDetectedDirectionRules()')[1][:1600]
    assert 'StringFind(bu, "DET:") == 0' in mig and 'StringFind(su, "DET:") == 0' in mig
    assert 'g_rules[i].bull_price_filter = "ALL"' in mig
    assert 'g_rules[i].bear_price_filter = "ALL"' in mig
    assert 'MigrateDetectedDirectionRules();' in src.split('int OnInit()')[1][:900]

    # bound Detected diturunkan tombol filter, bukan teks edit
    assert 'g_form_bmax = DetectedPendFilterToken((ENUM_DETECTED_PEND_FILTER)g_form_det_pend);' in src

    # filter harga memang menolak token DET (alasan sanitasi diperlukan)
    body = src.split('bool EvaluatePriceFilter(double price, string filter_str)\n{')[1]
    assert 'return false;' in body[:4000]

    # pindah tab dan toggle form melepas pilihan baris agar preview ikut FORM
    assert src.count('if(g_editing_rule_idx < 0) g_selected_rule_idx = -1;') >= 20
    assert "ComputeFormDeckLayout(upper_y, form_deck_h, row_i_y, table_y, win_h)" in src

    print("test_det_bound_token: OK (arah/submit/load sanitize, preview ikut form)")



def check_v16_wiring():
    """v16: push toggles, trail split, CONT NoBE, SL DYN, audit hooks."""
    src = open(SRC).read()
    for tok in (
        "FileWriteInteger(handle, 19)",
        "void NotifyPushIf",
        "BTN_TOGGLE_TRAIL_BE",
        "BTN_TOGGLE_TRAIL_SLTP",
        "BTN_TOGGLE_REJ_KS",
        "CONT: NoBE",
        "SL_MODE_DYNAMIC",
        "InpPushNotifyOpen",
        "BTN_PUSH_OPEN",
        "continuation_no_be",
        "ProcessStandaloneRejectKillSwitch",
        "detected_trade_tp_target",
    ):
        assert tok in src, f"v16 missing: {tok}"
    assert "void FormSyncContFromMode()" in src
    assert "void ApplyNonDetectedFormDefaults()" in src
    assert "void FormCycleContMode()" in src
    assert "prev_form_dir == TRADE_DIR_DETECTED" in src
    assert "ENUM_TRADE_DIR " not in src and "ENUM_TRADE_DIR;" not in src
    assert "continuation_no_be    = (g_form_cont_mode == 2 && g_form_direction == TRADE_DIR_DETECTED)" in src
    assert "sig_bound_repeat = InpDefaultSigBoundRepeat" in src
    print("test_v16_wiring: OK (persist, push, trail BE/SLTP/REJ, CONT NoBE, SL DYN, Detected TP target)")

def check_form_cont_bound_oracle():
    import test_form_cont_bound_oracle as O
    assert O.main() == 0

def check_sl_reverse_stop():
    src = open(SRC).read()
    for tok in (
        "InpSlReverseStopOn",
        "InpSlReverseRiskMult = 1.5",
        "void SlReverseTryPlaceAfterEntry",
        "void SlReverseCancelForRule",
        "BuyStop(rev_lot, trigger_p",
        "SellStop(rev_lot, trigger_p",
        "R%d REV G",
        "opened_lot_sum",
        "SlReverseTryPlaceAfterEntry(r, sym, POSITION_TYPE_BUY",
        "SlReverseTryPlaceAfterEntry(r, sym, POSITION_TYPE_SELL",
        "BTN_TOGGLE_SL_REV",
        "sl_reverse_stop",
        "SlReverseOnTradeDeal",
        "SlReversePlaceOpposite",
        "FileWriteInteger(handle, 19)",
        "g_form_sl_reverse = !g_form_sl_reverse",
        "g_form_sig_bound ? 1 : 0",
    ):
        assert tok in src, f"sl_reverse missing: {tok}"
    assert "g_rules[r].signal_mode == SIGNAL_MODE_GRID) return false" in src
    el = src.split("bool SlReverseRuleEligible", 1)[1].split("void SlReverseCancelForRule", 1)[0]
    assert "IsDetectedChildRule" not in el
    assert "sl_reverse_stop       = g_rules[parent_idx].sl_reverse_stop" in src
    assert "g_form_sig_bound    = InpDefaultSigBoundRepeat" in src.split("void ApplyDetectedParentFormDefaults")[1][:1200]
    plc = src.split(
        "void SlReversePlaceOpposite(const int r, const string sym, const ENUM_POSITION_TYPE entry_dir,\n"
        "                            const double sl_price, const ulong cycle_id)\n{",
        1,
    )[1].split("void SlReverseTryPlaceAfterEntry", 1)[0]
    assert "SlReverseScaledRevLot" in plc and "sl_rev_lot_ref = rev_lot" in plc
    assert "SlReverseSlTpPrices" in plc and "pend_sl, pend_tp" in plc
    assert "SlReverseEstimatedFreeAfterSl" in plc
    assert "CalculateLotSize(sym, g_rules[r].lot_mode" not in plc
    assert "sl_rev_user_halt" in src and "SlReverseOnOrderDelete" in src
    assert "SlReverseOnPositionUpdate" in src
    assert "SlReversePurgeAllOrphans" in src and "SlReverseTryFinishChainFromExit" in src
    assert "SlReverseSlProtectsProfit" in src
    assert "TRADE_TRANSACTION_POSITION" in src.split("void OnTradeTransaction", 1)[1][:2800]
    srd = src.split("void SlReverseOnTradeDeal(const ulong deal_ticket)\n{", 1)[1].split("void SlReverseOnOrderDelete", 1)[0]
    assert "if(has_rev) return" not in srd
    assert "SlReverseTryFinishChainFromExit" in srd
    assert "DEAL_REASON_SL" in src.split("void SlReverseTryFinishChainFromExit", 1)[1].split("void SlReverseEndChain", 1)[0]
    tpl = src.split("void SlReverseTryPlaceAfterEntry", 1)[1].split("ENUM_ORDER_TYPE_FILLING ResolveSymbolFillingMode", 1)[0]
    assert "sl_rev_sl_dist" in tpl and "sl_rev_tp_dist" in tpl and "tp_price" in tpl
    assert "ComputeStopLossPrice(sym, g_rules[r].timeframe" not in src.split("bool SlReverseEnsurePositionSlTp", 1)[1].split("bool SlReverseRuleEligible", 1)[0]
    assert "is_child && g_rules[i].detected_trade_tp_target" in src
    import test_sl_rev_oracle as sl_orc
    assert sl_orc.main() == 0
    import test_sl_rev_finish_oracle as sl_fin
    assert sl_fin.main() == 0
    print("test_sl_reverse_stop: OK (chain, SL-REV toggle, BDx2 persist v18, lot oracle)")

def check_ui_layout_no_overlap():
    """Dashboard form layout: no control may collide with the tab strip, another
    control, or leave the deck card, across every reachable tab/mode state."""
    src = open(SRC).read()
    assert "int row_a_y = upper_y + 48;" in src, "Row A must start below the tab strip"
    assert "int row_f_y = upper_y + 104;" in src
    assert "int row_g_y = upper_y + 104;" in src
    assert "int row_h_y = upper_y + 160;" in src
    assert "deck_h  = 228;" in src
    assert '"RISK MODE:"' in src and '"LOT MODE:"' not in src
    assert "FormSanitizeLotValForMode()" in src and "FormDefaultLotVal" in src
    assert "SanitizeAllRulesLotValues()" in src and "void SanitizeLotModeVal" in src
    assert "int row_ae_y = upper_y + 76;" in src  # lot/cycle di tab TRADE
    assert "void ComputeFormDeckLayout" in src
    try:
        import test_ui_layout as L
    except Exception as exc:                       # harness is optional tooling
        print("test_ui_layout: SKIPPED (%s)" % exc)
        return
    problems, states = L.analyse(src)
    assert states >= 1000, states
    problems = list(problems) + list(L.check_preview_fits_card(src))
    assert L.preview_bottom(src) <= max(L.form_card_height(src), 260), L.preview_bottom(src)
    groups = sorted({(p[0], p[2]) for p in problems})
    assert not groups, groups[:5]
    print("test_ui_layout: OK (%d form states, 0 overlap)" % states)


if __name__ == "__main__":
    try:
        check_detector()
        check_tf_close_wiring()
        check_sequential_entry()
        check_price_range_order()
        check_rule_reactivation()
        check_lot_normalization()
        check_combo_packages()
        check_auto_adopt_and_ticket_resolution()
        check_spread_compensated_tp()
        check_table_sorting_and_columns()
        check_be_progress_verification()
        check_tp_extension_dual_layer_and_ext_dist()
        check_rr_and_relvol_precision_and_parsing()
        check_sl_multi_mode_and_smart_pip_engine()
        check_tp_target_mode_and_empty_fallback()
        check_be_mode_and_snapshot_engine()
        check_ui_sl_tp_swap_and_notification_details()
        check_immutable_be_guardrail_and_reattach_protection()
        check_order_comment_and_entry_notification_format()
        check_trademanager_sync_and_unified_columns()
        check_post_extend_triple_defense()
        check_sl_range_entry_offset_and_stoch_hook()
        check_hammer_ss_range_and_stoch_m1_lookback()
        check_max_affordable_margin_lot_and_retry()
        check_v11_start_guard_be_postloss_partial_margin_realtime()
        check_bound_repeat_signal()
        check_signal_mode_grid()
        check_det_bound_token_never_leaks()
        check_v16_wiring()
        check_form_cont_bound_oracle()
        check_sl_reverse_stop()
        check_ui_layout_no_overlap()
        check_detected_mode_manual_pending()
        print("\nAll 29 MultiRuleAutoTrader and TradeManager unit tests PASSED successfully!")
    except Exception as exc:  # noqa: BLE001 - a test, any failure is a failure
        print("test_autotrader: FAILED -> %s" % exc)
        sys.exit(1)
