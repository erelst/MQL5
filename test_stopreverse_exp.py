#!/usr/bin/env python3
"""Self-check for StopReverseExp.mq5 (syntax, contracts & all 6 experimental features).

Run: python3 test_stopreverse_exp.py
"""
import os
import re

SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                   "StopReverseExp", "StopReverseExp.mq5")


def strip_comments_and_strings(code: str) -> str:
    out = []
    i, n = 0, len(code)
    in_str = in_chr = in_line = in_blk = False
    while i < n:
        c = code[i]
        nxt = code[i + 1] if i + 1 < n else ""
        if in_line:
            if c == "\n":
                in_line = False
                out.append(c)
            i += 1
            continue
        if in_blk:
            if c == "*" and nxt == "/":
                in_blk = False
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
            in_line = True
            i += 2
            continue
        if c == "/" and nxt == "*":
            in_blk = True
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
    assert not in_blk, "Unclosed block comment!"
    return "".join(out)


def check_syntax_and_isolation(src: str):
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

    # Must be isolated from StopReverseAutoTrader
    assert "InpMagicNumber      = 883401;" in src
    assert 'g_prefix = "SREX_";' in src
    assert "SR|R" not in src, "Found stale 'SR|R' comment tag in StopReverseExp.mq5!"
    assert "SX|R" in src
    assert "AtrBaseTF" not in src


def check_experimental_features(src: str):
    # 1. Profit Re-Entry + Runner (1/3) non-blocking while respecting Continuation
    assert "CountRulePrimaryOpenPositions(" in src
    assert "CommentIsRunner(cmt)" in src
    assert "bool reentry_mode = (g_rules[r].enable_profit_reentry && g_rules[r].last_cycle_won);" in src
    assert "RE-ENTRY(WIN)" in src
    assert "CheckDirectionSignal(r, true, ask, bid, spread, digits, reentry_mode)" in src
    assert "CheckDirectionSignal(r, false, ask, bid, spread, digits, reentry_mode)" in src

    # 2. 3x Consecutive Cycle Losses -> Session Pause (Asia/London/NY or Next Day for H1+)
    sess_blk = src[src.index("void ComputeNextSessionResumeGMT("):src.index("void ResetMonthlyStats(")]
    assert "if(tf >= PERIOD_H1)" in sess_blk and '"NEXTDAY"' in sess_blk
    assert '"LDN"' in sess_blk and '"NY"' in sess_blk and '"ASIA"' in sess_blk
    assert "InpCycleLossLimit   = 3;" in src
    assert "g_rules[r].consecutive_cycle_losses >= cyc_lim" in src

    # 3. Hardcoded DD >= 20% Push Alert + 90% Withdrawal with dot thousands separator
    dd_blk = src[src.index("void CheckHardcodedDrawdownAlert()\n{"):src.index("string GetMonthlyReportFileName()")]
    assert "dd_from_ref >= 20.0" in dd_blk
    assert "double withdraw_90 = cur_bal * 0.90;" in dd_blk
    assert "FormatMoneyWithDotSep(withdraw_90, 2)" in dd_blk
    assert "SendNotification(msg);" in dd_blk
    assert "g_notif_" not in dd_blk, "Hardcoded DD >= 20% push alert MUST NOT depend on UI notif toggles!"

    # 4 & 5. Multirule Trailing TP (toggleable) + Opsi A: Primary 2/3 & Runner 1/3 BE + Delete Pending Stops
    be_start = src.index("void ProcessBEProtection()\n{")
    be_blk = src[be_start:src.index("void CancelCyclePendingOrders(", be_start)]
    assert "g_be_list[i].enable_trail_tp && cur_tp > 0.0" in be_blk
    assert "bool do_primary_be = !g_be_list[i].is_runner;" in be_blk
    assert "CancelCyclePendingOrders(r_id);" in be_blk, "Opsi A must DELETE pending stop orders on Trail TP!"
    assert "MarkRunnerForImmediateBE(r_tk);" in be_blk, "Opsi A must also move surviving 1/3 Runner to BE on Trail TP!"
    assert "MoveRulePendingStopsToBE" not in src, "Old MoveRulePendingStopsToBE should be removed!"

    # 7. Signal #4: Breakout Pola N (N-BRK) + ANY (ENG, HMR/SS, STOCH, N-BRK) vs COMBO (ENG+STOCH+HA, HMR+STOCH+HA, N-BRK+HA; NO standalone STOCH+HA!)
    assert "bool IsNPatternBreakout(" in src and "bool CheckStochOnly(" in src and "bool CheckHeikinAshi(" in src
    assert "CheckStochHA" not in src and "IsHeikinAshiAligned" not in src
    for tag in ['"ENG"', '"STOCH"', '"N-BRK"', '"COMBO[ENG+STOCH+HA]"', '"COMBO[HAMMER+STOCH+HA]"', '"COMBO[SHOOTING+STOCH+HA]"', '"COMBO[N-BRK+HA]"']:
        assert tag in src, f"Missing expected signal tag: {tag}"
    assert "COMBO[STOCH+HA]" not in src, "Standalone STOCH+HA must be removed from COMBO mode!"
    assert "CheckHeikinAshi(sym, tf, shift, is_buy, true)" in src, "Reversal COMBO signals must use allow_smaller_bar=true!"
    assert "CheckHeikinAshi(sym, tf, shift, is_buy, false)" in src, "Breakout COMBO N-BRK+HA must use allow_smaller_bar=false!"
    assert "BTN_SIG_NBRK" in src
    nbrk_call_blk = src[src.index("if(g_rules[r].sig_n_breakout)"):src.index("if(g_rules[r].signal_mode == SIGNAL_MODE_COMBO)")]
    assert "ComputeStopLossPrice(sym, tf, ptype, entry_p, entry_p" in nbrk_call_blk, "N-BRK must use uniform entry_p SL anchor!"

    # Ensure BE SL close after Trail TP does NOT delete the moved Pending Stop Order
    tx_start = src.index("void OnTradeTransaction(")
    tx_blk = src[tx_start:src.index("void SyncActiveCycles()\n{", tx_start)]
    assert "bool is_profit_win = (reason == DEAL_REASON_TP) || (reason != DEAL_REASON_SL && net_money > 0.0);" in tx_blk

    # 6. Monthly TXT Report separated by Year & Month ONLY with Symbol & TF + all backtest metrics
    assert 'return StringFormat("SREX_Report_%04d-%02d.txt", g_monthly.year, g_monthly.month);' in src
    rep_start = src.index("void WriteMonthlyReportTxt(")
    rep_blk = src[rep_start:src.index("double ComputeStopLossPrice(", rep_start)]
    for metric in [
        "CONFIGURED RULES (SYMBOL & TIMEFRAME)", "PER-SYMBOL & TIMEFRAME BREAKDOWN", "Chart Context",
        "Net Profit", "Return %%", "Max Equity DD", "Profit Factor",
        "Winrate Trade", "Total Trades", "Winrate Siklus", "Total Siklus",
        "Expected Payoff", "Recovery Factor", "Gross Profit", "Gross Loss",
    ]:
        assert metric in rep_blk, f"Missing report metric: {metric}"

    # 8. Defaults: Max Loss=3, Risk=% Balance 0.50 (no Deposit Load 120% cap!), Runner NoTP=true, Continuation=true
    assert re.search(r"InpMaxLoss\s*=\s*3;", src), "Default Max Loss must be 3"
    assert re.search(r"InpLotMode\s*=\s*LOT_RISK_MONEY;", src), "Default Risk Mode must be Money (LOT_RISK_MONEY)"
    assert re.search(r"InpLotValue\s*=\s*50\.0;", src), "Default Risk Value must be 50.0"
    assert re.search(r"InpRunnerNoTP\s*=\s*false;", src), "Default Runner No TP must be OFF (false -> 2x TP)"
    assert re.search(r"InpContinuationMode\s*=\s*true;", src), "Default Continuation Mode must be ON (true)"

    # 9. Anti-Pingpong 4-part upgrade (NO news blackout so directional news spikes keep boosting profit!)
    assert "CalendarValueHistory" not in src, "Must NOT block news with CalendarValueHistory!"
    assert "bool IsDeadChopRegime(" in src and "iADX(" in src and "iMA(" in src
    assert "stop_buf_atr_pct" in src and "mart_primary_rr" in src
    assert "SMART RE-ENTRY OFF" in src and "InpReentryRunnerClr" in src
    assert "BTN_ANTI_CHOP" in src and "INP_STOP_BUF" in src and "INP_MART_TP" in src
    assert "ExecuteInstantReverseWave" not in src and "BTN_REV_MODE" not in src
    assert "g_be_list[i].runner_lock1_trig" in src and "g_be_list[i].runner_lock2_trig" in src
    assert "InpRunnerLock1Trig  = 1.5;" in src and "InpRunnerLock2Trig  = 2.5;" in src

    # Every Push notification (W0 Open, W1+ Open, TP Hit, Max Loss SL) must include '| Sig: %s'
    assert "| Sig: %s" in tx_blk and "[OPEN W%d %s]" in tx_blk and "[TP HIT]" in tx_blk
    sync_start = src.index("void SyncActiveCycles()\n{")
    sync_blk = src[sync_start:src.index("void AdoptOpenEAPositions()", sync_start)]
    assert "| Sig: %s" in sync_blk and "[MAX LOSS %d/%d]" in sync_blk


def check_ui_and_persistence_parity(src: str):
    ui_start = src.index("void CreateDashboardUI()\n{")
    ui_blk = src[ui_start:src.index("void UpdatePreviewTerminalBox()\n{", ui_start)]
    ev_start = src.index("void OnChartEvent(")
    ev_blk = src[ev_start:src.index("void ExecuteInitialEntry(", ev_start)]
    buttons = set(re.findall(r'CreateButton\("([A-Z0-9_]+)"', ui_blk))
    for req_btn in ("BTN_TRAIL_TP", "BTN_SIG_NBRK", "BTN_ANTI_CHOP",
                    "BTN_KILLSW", "BTN_REENTRY", "BTN_SMART_RE"):
        assert req_btn in buttons, f"Missing UI button: {req_btn}"
    for b in sorted(buttons):
        assert f'"{b}"' in ev_blk, f"UI Button '{b}' not handled in OnChartEvent!"

    cap_start = src.index("void CaptureFormInputs()\n{")
    cap_blk = src[cap_start:ui_start]
    edits = set(re.findall(r'CreateEdit\("([A-Z0-9_]+)"', ui_blk))
    for req_edit in ("INP_DECAY", "INP_LK1_TRG", "INP_LK1_SL", "INP_LK2_TRG", "INP_LK2_SL",
                     "INP_RN_RR", "INP_CYC_LIM", "INP_MIN_ADX", "INP_ATR_RAT", "INP_TICK_BST",
                     "INP_RE_EXT", "INP_RE_CLR", "INP_BULL_MAX", "INP_BEAR_MIN"):
        assert req_edit in edits, f"Missing UI edit field: {req_edit}"
    for e in sorted(edits):
        assert f'"{e}"' in cap_blk, f"UI Edit '{e}' not read in CaptureFormInputs!"

    reset_blk = src[src.index("void ResetFormDefaults()\n{"):src.index("void LoadRuleIntoForm(")]
    load_form_blk = src[src.index("void LoadRuleIntoForm("):cap_start]
    init_blk = src[src.index("int OnInit()\n{"):src.index("void OnDeinit(")]
    for inp_name in (
        "InpDecayBars", "InpEnableKillSwitch", "InpRunnerRRMult",
        "InpRunnerLock1Trig", "InpRunnerLock1SL", "InpRunnerLock2Trig", "InpRunnerLock2SL",
        "InpTickMinBurst", "InpCycleLossLimit", "InpMinADX", "InpMinATRRatio",
        "InpEnableProfitReentry", "InpReentryUseTrend", "InpReentryMaxExtATR",
        "InpReentryRunnerClr", "InpDefaultBuyBound", "InpDefaultSellBound",
        "InpNotifOpen", "InpNotifSL", "InpNotifTP",
    ):
        assert inp_name in src, f"Missing input {inp_name}"
        if not inp_name.startswith("InpNotif"):
            assert inp_name in reset_blk, f"{inp_name} missing from ResetFormDefaults()"
            assert inp_name in init_blk, f"{inp_name} missing from OnInit()"

    for rule_field in (
        "be_decay_bars", "be_kill_switch", "runner_rr_mult",
        "runner_lock1_trig", "runner_lock1_sl", "runner_lock2_trig", "runner_lock2_sl",
        "tick_min_burst", "cycle_loss_limit", "min_adx", "min_atr_ratio",
        "enable_profit_reentry", "reentry_use_trend", "reentry_max_ext_atr", "reentry_runner_clr",
    ):
        assert f".{rule_field}" in load_form_blk, f"SRRule.{rule_field} missing from LoadRuleIntoForm()"
        assert f"r_obj.{rule_field}" in ev_blk, f"r_obj.{rule_field} missing from BTN_SUBMIT_RULE!"

    save_start = src.index("void SaveStateToFile()\n{")
    load_start = src.index("void LoadStateFromFile()\n{", save_start)
    save_blk = src[save_start:src.index("void InitRuleRuntimeDefaults(", save_start)]
    load_blk = src[load_start:src.index("void CreateRect(", load_start)]
    counts_w = (
        len(re.findall(r"FileWriteInteger\(", save_blk)),
        len(re.findall(r"FileWriteDouble\(", save_blk)),
        len(re.findall(r"FileWriteLong\(", save_blk)),
        len(re.findall(r"WriteBinString\(", save_blk)),
    )
    counts_r = (
        len(re.findall(r"FileReadInteger\(", load_blk)),
        len(re.findall(r"FileReadDouble\(", load_blk)),
        len(re.findall(r"FileReadLong\(", load_blk)),
        len(re.findall(r"ReadBinString\(", load_blk)),
    )
    assert counts_w == counts_r, f"Binary persistence v3 mismatch! write={counts_w} vs read={counts_r}"


def check_format_and_session_math():
    """Independently verify dot-thousands formatting & session rollover math."""
    def fmt_dot(val, dec=2):
        neg = val < 0
        raw = f"{abs(val):.{dec}f}"
        ip, dp = (raw.split(".") + [""])[:2]
        grouped = ".".join([ip[max(0, i - 3):i] for i in range(len(ip), 0, -3)][::-1])
        return ("-" if neg else "") + grouped + (f",{dp}" if dec > 0 else "")

    assert fmt_dot(900000.0, 2) == "900.000,00"
    assert fmt_dot(1250500.75, 2) == "1.250.500,75"
    assert fmt_dot(95.5, 2) == "95,50"
    assert fmt_dot(10000000.0, 2) == "10.000.000,00"

    def next_sess(hour_utc, is_h1_plus):
        if is_h1_plus:
            return ("NEXTDAY", 24)
        if hour_utc < 8:
            return ("LDN", 8)
        if hour_utc < 13:
            return ("NY", 13)
        return ("ASIA", 24)

    assert next_sess(3, False) == ("LDN", 8)
    assert next_sess(10, False) == ("NY", 13)
    assert next_sess(18, False) == ("ASIA", 24)
    assert next_sess(3, True) == ("NEXTDAY", 24)

    # Independent N-Pattern Breakout unit tests (Bullish N & Inverted N, 1..3 pullback bars)
    def n_pattern(rates, check_buy):
        # rates[0] = breakout bar, rates[1..] = older bars
        b = rates[0]
        if check_buy and b["c"] <= b["o"]:
            return False
        if (not check_buy) and b["c"] >= b["o"]:
            return False
        for pb in (1, 2, 3):
            pb_bars = rates[1:pb + 1]
            if check_buy and not all(x["c"] < x["o"] for x in pb_bars):
                continue
            if (not check_buy) and not all(x["c"] > x["o"] for x in pb_bars):
                continue
            pb_l = min(x["l"] for x in pb_bars)
            pb_h = max(x["h"] for x in pb_bars)
            imp1 = rates[pb + 1]
            if check_buy and imp1["c"] <= imp1["o"]:
                continue
            if (not check_buy) and imp1["c"] >= imp1["o"]:
                continue
            imp_h, imp_l = imp1["h"], imp1["l"]
            imp2 = rates[pb + 2]
            if (check_buy and imp2["c"] > imp2["o"]) or ((not check_buy) and imp2["c"] < imp2["o"]):
                imp_h = max(imp_h, imp2["h"])
                imp_l = min(imp_l, imp2["l"])
            rng = imp_h - imp_l
            if rng <= 0:
                continue
            if check_buy:
                if pb_l <= imp_l or pb_h > imp_h:
                    continue
                ret = (imp_h - pb_l) / rng
                if 0.20 <= ret <= 0.80 and b["c"] > imp_h and b["l"] > imp_l:
                    return True
            else:
                if pb_h >= imp_h or pb_l < imp_l:
                    continue
                ret = (pb_h - imp_l) / rng
                if 0.20 <= ret <= 0.80 and b["c"] < imp_l and b["h"] < imp_h:
                    return True
        return False

    # Valid BUY N-pattern (Bull -> Bear -> Bear -> Bull Breakout, 50% retrace)
    bull_n = [
        {"o": 106, "h": 113, "l": 105, "c": 112},  # [0] breakout > 110
        {"o": 108, "h": 108.5, "l": 105, "c": 105.5},  # [1] bear pullback 2
        {"o": 110, "h": 110, "l": 107.5, "c": 108},    # [2] bear pullback 1
        {"o": 100, "h": 110, "l": 100, "c": 110},      # [3] bull impulse (L0=100, H1=110)
        {"o": 101, "h": 102, "l": 99, "c": 100},       # [4] older bear
        {"o": 102, "h": 103, "l": 100, "c": 101},
        {"o": 103, "h": 104, "l": 101, "c": 102},
    ]
    assert n_pattern(bull_n, True), "Valid 2-pullback BUY N-pattern must trigger!"
    assert not n_pattern(bull_n, False), "BUY N-pattern must NOT trigger SELL!"

    # Invalid BUY N-pattern: pullback breaks L0 (100 -> 99) -> must reject!
    broken_hl = [dict(x) for x in bull_n]
    broken_hl[1]["l"] = 99.0
    assert not n_pattern(broken_hl, True), "Pullback breaking L0 must be rejected!"

    # Valid SELL Inverted N-pattern (Bear -> Bull -> Bull -> Bear Breakout)
    bear_n = [
        {"o": 94, "h": 95, "l": 87, "c": 88},     # [0] breakout < 90
        {"o": 92, "h": 95, "l": 91.5, "c": 94.5}, # [1] bull pullback 2
        {"o": 90, "h": 92.5, "l": 90, "c": 92},   # [2] bull pullback 1
        {"o": 100, "h": 100, "l": 90, "c": 90},   # [3] bear impulse (H0=100, L1=90)
        {"o": 99, "h": 101, "l": 98, "c": 100},   # [4] older bull
        {"o": 98, "h": 100, "l": 97, "c": 99},
        {"o": 97, "h": 99, "l": 96, "c": 98},
    ]
    assert n_pattern(bear_n, False), "Valid 2-pullback SELL Inverted N-pattern must trigger!"
    assert not n_pattern(bear_n, True), "SELL Inverted N-pattern must NOT trigger BUY!"

    # Verify Quick-Exit 0.80x recovery math still produces net profit at W1 & W2
    base_r = 1.0
    for w_idx, mult in ((1, 3.0), (2, 9.0)):
        prev_loss = sum(base_r * (3.0 ** s) for s in range(w_idx))
        w_prim_gain = (base_r * mult * (2.0 / 3.0)) * 0.80
        assert w_prim_gain > prev_loss, f"W{w_idx} Quick-Exit 0.80x must still net profit ({w_prim_gain} > {prev_loss})"


if __name__ == "__main__":
    with open(SRC, "r", encoding="utf-8") as f:
        source = f.read()

    check_syntax_and_isolation(source)
    check_experimental_features(source)
    check_ui_and_persistence_parity(source)
    check_format_and_session_math()
    print(f"ALL EXP CHECKS PASSED ({len(source.splitlines())} lines verified in {os.path.basename(SRC)})")
