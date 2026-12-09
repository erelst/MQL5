#!/usr/bin/env python3
"""Self-check for StopReverseAutoTrader.mq5 (syntax, contracts & core trading logic).

Run: python3 test_stopreverse.py
"""
import os
import re
import sys

SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                   "StopReverseAutoTrader", "StopReverseAutoTrader.mq5")


def strip_comments_and_strings(code: str) -> str:
    out = []
    i, n = 0, len(code)
    in_str = False
    in_chr = False
    in_line_cmt = False
    in_blk_cmt = False
    while i < n:
        c = code[i]
        nxt = code[i + 1] if i + 1 < n else ""
        if in_line_cmt:
            if c == "\n":
                in_line_cmt = False
                out.append(c)
            i += 1
            continue
        if in_blk_cmt:
            if c == "*" and nxt == "/":
                in_blk_cmt = False
                i += 2
            else:
                if c == "\n":
                    out.append("\n")
                i += 1
            continue
        if in_str:
            if c == "\\" and i + 1 < n:
                i += 2
                continue
            if c == '"':
                in_str = False
            i += 1
            continue
        if in_chr:
            if c == "\\" and i + 1 < n:
                i += 2
                continue
            if c == "'":
                in_chr = False
            i += 1
            continue
        if c == "/" and nxt == "/":
            in_line_cmt = True
            i += 2
            continue
        if c == "/" and nxt == "*":
            in_blk_cmt = True
            i += 2
            continue
        if c == '"':
            in_str = True
            i += 1
            continue
        if c == "'":
            in_chr = True
            i += 1
            continue
        out.append(c)
        i += 1
    assert not in_str, "Unclosed string literal!"
    assert not in_blk_cmt, "Unclosed block comment!"
    return "".join(out)


def check_syntax_balance(src: str):
    clean = strip_comments_and_strings(src)
    pairs = {"{": "}", "(": ")", "[": "]"}
    stack = []
    line = 1
    for ch in clean:
        if ch == "\n":
            line += 1
        if ch in pairs:
            stack.append((ch, line))
        elif ch in pairs.values():
            assert stack, f"Unexpected closing '{ch}' at line {line}"
            op, op_line = stack.pop()
            assert pairs[op] == ch, f"Mismatched '{op}' (line {op_line}) vs '{ch}' (line {line})"
    assert not stack, f"Unclosed delimiter(s): {stack[:5]}"


def check_defaults_and_rule_tf_atr(src: str):
    # Point 1: Default SL 100% ATR, Default TP 1:1, ATR uses exact Rule TF (no M1->M5 override)
    assert re.search(r"InpDefaultSLVal\s*=\s*100\.0;", src), "Default SL must be 100% ATR"
    assert re.search(r"InpRiskRewardRatio\s*=\s*1\.0;", src), "Default TP RR must be 1:1"
    assert re.search(r"InpMartingaleMult\s*=\s*3\.0;", src), "Default Martingale mult must be 3.0"
    assert re.search(r"InpEntrySplit\s*=\s*2;", src), "Default Entry Split must be 2"
    assert re.search(r"InpMaxLoss\s*=\s*4;", src), "Default Max Loss must be 4"
    assert re.search(r"InpNotifOpen\s*=\s*true;", src), "Default Notif Open must be true"
    assert re.search(r"InpNotifSL\s*=\s*true;", src), "Default Notif SL must be true"
    assert re.search(r"InpNotifTP\s*=\s*true;", src), "Default Notif TP must be true"

    assert "AtrBaseTF" not in src, "Must NOT use Multirule's AtrBaseTF (M1->M5 override)!"
    assert "CalculateATR100(sym, tf, InpATRPeriod)" in src, "ATR must use exact Rule TF"

    # Point 1: Stoch+HA M5+ still requires M1 OB/OS
    stoch_blk = src[src.index("bool CheckStochHA("):src.index("bool CheckRealtimeOrderflowBurst(")]
    assert "if(tf >= PERIOD_M5)" in stoch_blk, "Stoch+HA M5+ must require M1 OB/OS check"
    assert "m1_k[shift] < InpStochOS" in stoch_blk and "m1_k[shift] > InpStochOB" in stoch_blk


def check_stop_reverse_martingale_and_notifs(src: str):
    # Point 2 & 3 & 4: Stop Order opposite direction, 2/3 & 1/3 split, runner No TP toggle, BE ± spread, 2.5x TP1 -> TP1
    place_blk = src[src.index("void PlaceReverseStopOrders("):src.index("bool ParseSRComment(")]
    assert "if(next_step >= max_loss)" in place_blk, "Must stop placing stop orders once next_step >= max_loss"
    assert "ORDER_TYPE_BUY_STOP : ORDER_TYPE_SELL_STOP" in place_blk
    assert "g_rules[r].wave_sl_price" in place_blk and "g_rules[r].wave_open_price" in place_blk
    assert "2.0 / 3.0" in place_blk, "Must split 2/3 primary & 1/3 runner"
    assert "g_rules[r].runner_no_tp ? 0.0" in place_blk, "Must support Runner No TP toggle"
    assert "ScaleMultiOrderLotsForMargin" in place_blk, "Must scale multi-order lots for margin"
    assert "SendOrderWithNoMoneyRetry" in place_blk, "Must retry on NO_MONEY / LIMIT_VOLUME"

    # Verify No-Money binary search & retry exist
    assert "TRADE_RETCODE_NO_MONEY" in src and "TRADE_RETCODE_LIMIT_VOLUME" in src
    assert "double GetMaxAffordableLot(" in src and "OrderCheck(req, res)" in src

    # Point 3 & 7: ProcessBEProtection works WITHOUT TP (No TP runner 2.5x TP1 + 3 Safeguards)
    be_blk = src[src.index("void ProcessBEProtection()"):src.index("void CancelCyclePendingOrders(")]
    assert "g_be_list[i].tp1_dist * 2.5" in be_blk, "No-TP runner must lock SL to TP1 at 2.5x TP1"
    assert "if(cur_tp <= 0) continue;" not in be_blk, "BE Safeguards must NOT bail out when cur_tp <= 0 (No TP)!"
    assert "PILLAR 1: GUARANTEED FLOOR" in be_blk
    assert "PILLAR 2: DECAYING TARGET" in be_blk and "if(cur_tp > 0.0 && InpDecayBars > 0)" in be_blk
    assert "PILLAR 3: REJECTION KILL-SWITCH" in be_blk

    # Point 6: Strict SL-in-profit Continuation gate (per-rule isolated)
    cont_blk = src[src.index("bool AreRuleOpenPositionsSLInProfit("):src.index("void ResetRuleRealtimeState(")]
    assert "cur_sl <= (open_p + eps)" in cont_blk and "cur_sl >= (open_p - eps)" in cont_blk, \
        "Continuation must strictly require SL in profit zone, not merely floating profit"
    assert "CommentMatchesRule(cmt, rid)" in cont_blk, "Must isolate open positions by immutable rule_id"

    # Hardening Checks: Slippage TP Recal, Mini-Lot Split Auto-Merge, TF CLOSE + TICK FLOW confirm window, Safety Guards, Cycle Restore
    assert "SLIPPAGE TP RECAL" in src, "Missing Post-Slippage Auto-TP Recalibration"
    assert "SPLIT AUTO-MERGE" in src and "SPLIT MARGIN MERGE" in src, "Missing Mini-Lot / Tight-Margin Split Protection"
    assert "tf_close_pending_confirm" in src, "Missing TF CLOSE + TICK FLOW confirmation window"
    assert "void ReconstructCyclesOnInit()" in src and "CYCLE RESTORED" in src, "Missing restart cycle reconstruction"
    assert "min_sl_spread_mult" in src and "max_spread_pips" in src and "max_loss_cooldown_until" in src, \
        "Missing Anti-Pingpong Safety Guards"
    assert "int FindRuleIndexById(" in src and "g_next_rule_id" in src, "Missing immutable rule_id isolation"

    # Manual PAUSED -> ACTIVE reset on individual rule (NOT on master switch)
    stat_blk = src[src.index('if(StringFind(btn, "BTN_ROW_STAT_") == 0)'):src.index('if(StringFind(btn, "BTN_ROW_EDIT_") == 0)')]
    assert "CancelCyclePendingOrders(idx);" in stat_blk and "ResetRuleCycle(idx);" in stat_blk, \
        "Manual PAUSED->ACTIVE must clear pending stops and reset Martingale cycle"
    master_blk = src[src.index('if(btn == "BTN_TOGGLE_MASTER")'):src.index('if(btn == "BTN_NOTIF_OPEN")')]
    assert "ResetRuleCycle" not in master_blk, "Master ALL PAUSED/ACTIVE must NOT reset rule cycles"

    # Point 8: Combined Tick Orderflow Filter
    tick_blk = src[src.index("bool CheckRealtimeOrderflowBurst("):src.index("double NormalizeLotSize(")]
    assert "MarketBookGet" in tick_blk and "CopyTicksRange" in tick_blk
    assert "return (imb_ok && vol_ok && speed_ok);" in tick_blk, "All 3 tick conditions must be 1 combined unit"

    # Point 9: Push notifications (SL ONLY on max_loss with total Money, TP with Money)
    tx_start = src.index("void OnTradeTransaction(")
    sync_start = src.index("void SyncActiveCycles()\n{", tx_start)
    tx_blk = src[tx_start:sync_start]
    assert "DispatchPushAndAlert(tp_msg, g_notif_tp)" in tx_blk and "Profit: +%.2f %s" in tx_blk
    assert "g_notif_sl" not in tx_blk, "SL notification must NOT fire on every intermediate SL!"
    sync_blk = src[sync_start:src.index("void AdoptOpenEAPositions()", sync_start)]
    assert "if(losses_now >= max_loss)" in sync_blk
    assert "DispatchPushAndAlert(sl_msg, g_notif_sl)" in sync_blk and "Total Loss: -%.2f %s" in sync_blk


def check_ui_and_event_wiring(src: str):
    # Every button created in CreateDashboardUI must be handled in OnChartEvent
    ui_start = src.index("void CreateDashboardUI()\n{")
    ui_blk = src[ui_start:src.index("void UpdatePreviewTerminalBox()\n{", ui_start)]
    ev_start = src.index("void OnChartEvent(")
    ev_blk = src[ev_start:src.index("void ExecuteInitialEntry(", ev_start)]
    buttons = set(re.findall(r'CreateButton\("([A-Z0-9_]+)"', ui_blk))
    assert len(buttons) >= 18, f"Expected >= 18 interactive buttons, got {len(buttons)}"
    for b in sorted(buttons):
        assert f'"{b}"' in ev_blk, f"UI Button '{b}' is NOT handled in OnChartEvent!"

    # Check persistence save/load field parity (exact same count of writes & reads)
    save_start = src.index("void SaveStateToFile()\n{")
    load_start = src.index("void LoadStateFromFile()\n{", save_start)
    save_blk = src[save_start:src.index("void InitRuleRuntimeDefaults(", save_start)]
    load_blk = src[load_start:src.index("void CreateRect(", load_start)]
    w_int = len(re.findall(r"FileWriteInteger\(", save_blk))
    r_int = len(re.findall(r"FileReadInteger\(", load_blk))
    w_dbl = len(re.findall(r"FileWriteDouble\(", save_blk))
    r_dbl = len(re.findall(r"FileReadDouble\(", load_blk))
    w_lng = len(re.findall(r"FileWriteLong\(", save_blk))
    r_lng = len(re.findall(r"FileReadLong\(", load_blk))
    w_str = len(re.findall(r"WriteBinString\(", save_blk))
    r_str = len(re.findall(r"ReadBinString\(", load_blk))
    assert (w_int, w_dbl, w_lng, w_str) == (r_int, r_dbl, r_lng, r_str), \
        f"Binary persistence mismatch! write={(w_int, w_dbl, w_lng, w_str)} vs read={(r_int, r_dbl, r_lng, r_str)}"

    # Check every required UI control exists
    required_ui = [
        "BTN_NOTIF_OPEN", "BTN_NOTIF_SL", "BTN_NOTIF_TP",
        "BTN_SIG_MODE", "BTN_SIG_ENG", "BTN_SIG_HMR", "BTN_SIG_STOCH",
        "BTN_SL_MODE", "BTN_TP_MODE", "BTN_LOT_MODE",
        "BTN_CONT", "BTN_BE_GUARD", "BTN_RUNNER_NOTP",
        "BTN_DELAY_MODE", "BTN_SG_MODE", "BTN_TICK_ON",
        "INP_MART", "INP_SPLIT", "INP_MAXLOSS",
        "INP_MIN_SLSPD", "INP_MAX_SPD", "INP_ML_CD",
    ]
    for ctrl in required_ui:
        assert f'"{ctrl}"' in ui_blk, f"Missing required UI control: {ctrl}"


def check_martingale_math_simulation():
    """Simulate 4-loss streak & win recovery math independently."""
    base_risk = 10.0
    mult = 3.0
    max_loss = 4
    waves = []
    for step in range(max_loss):
        w_risk = base_risk * (mult ** step)
        if step == 0:
            waves.append((w_risk, 0.0))  # single initial entry
        else:
            p_risk = w_risk * (2.0 / 3.0)
            r_risk = w_risk * (1.0 / 3.0)
            waves.append((p_risk, r_risk))
        can_place_next = (step + 1) < max_loss
        if step < max_loss - 1:
            assert can_place_next
        else:
            assert not can_place_next, "Wave 3 (4th loss) must NOT place Wave 4 Stop Order!"

    total_loss = sum(p + r for p, r in waves)
    assert abs(total_loss - 400.0) < 1e-6, f"Expected 10+30+90+270=400, got {total_loss}"

    # Verify winning on Wave 1 (3x, 2/3 primary @ 1:1 RR) covers Wave 0 loss (+20 vs -10 = +10 net!) + runner free at BE!
    w1_primary_profit = waves[1][0] * 1.0
    assert w1_primary_profit > waves[0][0], "2/3 of 3x (=2x) at 1:1 RR must exceed 1x Wave 0 loss!"


if __name__ == "__main__":
    with open(SRC, "r", encoding="utf-8") as f:
        source = f.read()

    check_syntax_balance(source)
    check_defaults_and_rule_tf_atr(source)
    check_stop_reverse_martingale_and_notifs(source)
    check_ui_and_event_wiring(source)
    check_martingale_math_simulation()
    print(f"ALL CHECKS PASSED ({len(source.splitlines())} lines verified in {os.path.basename(SRC)})")
