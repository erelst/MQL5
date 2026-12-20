#!/usr/bin/env python3
"""Comprehensive static & structural verification suite for StopReverse_ExpV2.mq5."""
import re
import sys

SRC = "/home/erel/MQL5/StopReverse/StopReverse_ExpV2.mq5"

with open(SRC, "r", encoding="utf-8") as f:
    code = f.read()
lines = code.splitlines()


def strip_comments_and_strings(text: str) -> str:
    out = []
    i, n = 0, len(text)
    in_str = False
    in_chr = False
    in_line_cmt = False
    in_blk_cmt = False
    while i < n:
        c = text[i]
        nxt = text[i + 1] if i + 1 < n else ""
        if in_line_cmt:
            if c == "\n":
                in_line_cmt = False
                out.append("\n")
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
            out.append('""')
            i += 1
            continue
        if c == "'":
            in_chr = True
            out.append("''")
            i += 1
            continue
        out.append(c)
        i += 1
    return "".join(out)


clean = strip_comments_and_strings(code)


def check(cond: bool, msg: str):
    if not cond:
        print(f"FAIL: {msg}")
        sys.exit(1)


# 1. Bracket & brace balance
check(clean.count("{") == clean.count("}"), f"Unbalanced braces: {{={clean.count('{')} }}={clean.count('}')}")
check(clean.count("(") == clean.count(")"), f"Unbalanced parens: (={clean.count('(')} )={clean.count(')')}")
check(clean.count("[") == clean.count("]"), f"Unbalanced brackets: [={clean.count('[')} ]={clean.count(']')}")

# 2. No stale V1 identifiers or deleted signals
stale_tokens = [
    "SXP|R",
    "SREXP_",
    "InpLotValue",
    "InpAnySigEng",
    "InpAnySigHmrSS",
    "InpAnySigStoch",
    "InpAnySigHLBreak",
    "InpComboSigEng",
    "InpComboSigHmrSS",
    "InpComboSigHLBreak",
    "InpNonSMCEmaMode",
    "InpNonSMCEmaPeriod",
    "InpHLBreakSwingBars",
    "IsPriceInActiveSMCPoiZone",
    "reentry_poi_valid",
    "poi_grace_sec",
    "g_nonsmc_ema_cache",
    "g_form_sig_eng",
    "g_form_sig_hmr",
    "g_form_sig_stoch",
    "g_form_sig_hlbrk",
    "g_form_combo_eng",
    "g_form_combo_hmr",
    "g_form_combo_hlbrk",
    "g_form_stop_buf_pct",
    "CheckNonSMCEmaFilter",
    "IsNearestHighLowBreakout",
    "IsSMCPOISignal",
    "GetNonSMCEmaHandle",
    "GetNonSMCEmaValue",
    "sig_engulfing",
    "sig_hammer_ss",
    "sig_stoch_ha",
    "sig_hl_breakout",
    "combo_sig_eng",
    "combo_sig_hmr",
    "combo_sig_hlbrk",
    "stop_buf_atr_pct",
]
for tok in stale_tokens:
    check(tok not in clean, f"Stale V1 token still present in code: {tok}")

# 3. Identity & Isolation
check('InpMagicNumber      = 883403' in code, "Magic number must be 883403")
check('g_prefix = "SREV2_"' in code, "UI prefix must be SREV2_")
check('SREV2_Rules_%I64d.bin' in code, "State file must be SREV2_Rules_<Account>.bin")
check('SREV2_Report_%04d-%02d.txt' in code, "Report file must be SREV2_Report_YYYY-MM.txt")
check('SV2|R%d|' in code, "Comment prefix must be SV2|R")
check('g_rules[ri].rule_id = ri + 1' not in code, "SyncRuleIdsAndSave must NOT renumber rule_id!")
check('bool PositionBelongsToRule(' in code, "Missing strict PositionBelongsToRule()")
check('bool AreRulesIdentical(' in code, "Missing AreRulesIdentical() duplicate check")
check('[DUPLICATE RULE]' in code, "Missing duplicate rule alert in BTN_SUBMIT_RULE")

# 4. Separate Risk Inputs & Enhanced Journal
check('input double                InpRiskMoney        = 50.0;' in code, "Missing InpRiskMoney = 50.0")
check('input double                InpRiskPct          = 0.50;' in code, "Missing InpRiskPct = 0.50")
check('input double                InpFixedLot         = 0.01;' in code, "Missing InpFixedLot = 0.01")
check('double GetDefaultLotValueForMode(' in code, "Missing GetDefaultLotValueForMode()")
check('string FormatRiskSummary(' in code, "Missing FormatRiskSummary()")

# 5. SL Current True Range (default still ATR)
check('InpDefaultSLMode    = SL_MODE_ATR_PCT;' in code, "Default SL mode must remain SL_MODE_ATR_PCT")
check('SL_MODE_CURR_TR    = 1' in code, "Missing SL_MODE_CURR_TR enum value")
check('double ref_tr = MathMax(tr0, tr1);' in code, "SL_MODE_CURR_TR must use Max(TR0, TR1)")
check('SL_MODE_M5_ATR     = 4' in code and 'CalculateATR100(sym, PERIOD_M5, InpATRPeriod)' in code, "Missing SL_MODE_M5_ATR")
check('SL_MODE_2BAR_RANGE = 5' in code and 'iHigh(sym, tf, 0) - iLow(sym, tf, 0)' in code and 'iHigh(sym, tf, 1) - iLow(sym, tf, 1)' in code, "Missing SL_MODE_2BAR_RANGE")

# 6. Initial-Entry & Stop-Order Martingale (Opsi A) + Dynamic Post-Fill SL/TP + Failsafe Reverse
check('int    start_step = g_rules[r].consecutive_losses;' in code, "ExecuteInitialEntry must use Opsi A start_step = consecutive_losses")
check('SendOrderWithNoMoneyRetry(sym, stop_type, true, plan_lot[k], trigger_p, 0.0, 0.0, cmt' in code, "Pending Stop Orders must be sent with SL=0 & TP=0")
check('bool ExecuteFailsafeReverseMarket(' in code, "Missing ExecuteFailsafeReverseMarket()")
check('[FAILSAFE REVERSE W%d' in code, "Missing failsafe reverse execution log")

# 7. Quiet Hours (Non-Crypto ON 21..0 UTC, Crypto OFF by default)
check('InpEnableQuietHours = true;' in code, "Non-Crypto Quiet Hours must default ON")
check('InpQuietStartUTC    = 21;' in code, "Non-Crypto Quiet Hours start must default 21 UTC")
check('InpQuietEndUTC      = 0;' in code, "Non-Crypto Quiet Hours end must default 0 UTC")
check('InpEnableCryptoQuietHours = false;' in code, "Crypto Quiet Hours must default OFF")
check('bool IsCryptoSymbol(' in code, "Missing IsCryptoSymbol()")
check('bool IsInQuietHoursUTC(' in code, "Missing IsInQuietHoursUTC()")

# 8. Pure BE Neutral Category
check('bool is_pure_be_exit =' in code, "Missing Pure BE Neutral classification")
check('[BE NEUTRAL]' in code, "Missing [BE NEUTRAL] log")
check('g_monthly.be_cycles' in code, "Missing be_cycles in monthly stats")
check('bool               locked_profit_floor;' in code, "Missing locked_profit_floor in SBETracking")

# 9. Burst ALL Default (3-Sensor Automatic Fusion + Auto-DOM) + Restored V1 Smart Re-Entry Parity
check('TICK_FLOW_BURST2   = 0' in code, "Missing TICK_FLOW_BURST2 enum value")
check('InpTickFlowLogic    = TICK_FLOW_ALL;' in code, "Default Tick Flow Logic must be TICK_FLOW_ALL (BURST ALL)")
check('InpTickUseDOM' not in code, "Manual InpTickUseDOM should be replaced by automatic ShouldUseDOMForSymbol()")
check('bool ShouldUseDOMForSymbol(' in code, "Missing automatic ShouldUseDOMForSymbol()")
check('MathRound((s_cur - s_prev) / pt_t)' in code, "Missing MQL5 Book (ask+bid) point-delta imbalance")
check('MathPow(prod, 1.0 / (double)active_cnt)' in code, "Missing 3-sensor geometric mean fusion")
check('input bool                  InpReentryUseTrend  = true;' in code, "Missing InpReentryUseTrend")
check('BTN_SMART_RE' in code, "Missing BTN_SMART_RE UI toggle")
check('Gate 5: Smart Re-Entry Guard' in code, "Missing Gate 5: Smart Re-Entry Guard in CheckDirectionSignal")
check('chosen_sig_name = "RE-ENTRY(WIN)";' in code, "Missing RE-ENTRY(WIN) label in CheckDirectionSignal")

# 10. Additive Realtime Tick-Burst Trailing TP (B3 gated behind B2)
check('input bool                  InpEnableRTTrailTP  = true;' in code, "Missing InpEnableRTTrailTP = true")
check('bool               b2_trail_triggered;' in code, "Missing b2_trail_triggered in SBETracking")
check('b2_gate_ok   = g_be_list[i].b2_trail_triggered;' in code, "Missing hardcoded STEP B3 after-B2 gate")
check('[RT TRAIL TP]' in code, "Missing [RT TRAIL TP] realtime trailing TP")
check('[TRAIL TP]' in code, "Legacy RelVol [TRAIL TP] must still exist alongside RT Trail TP")

# 11. SMC Dual-Layer + PRD zone gates + Shared Confirmation + Quality Scoring + Guards + News
check('#include <HybridSMC_PrdZones.mqh>' in code, "Missing HybridSMC_PrdZones.mqh include")
check('SMC_MitigateZonesOnBar(rates[i].open, c, st.zones, st.zone_cnt);' in code, "Missing PRD SMC_MitigateZonesOnBar for external zones")
check('SMC_MitigateZonesOnBar(rates[i].open, c, st.int_zones, st.int_zone_cnt);' in code, "Missing PRD SMC_MitigateZonesOnBar for internal zones")
check('if(!g_smc_cache[cidx].zones[z].prd_valid) continue;' in code, "Missing prd_valid gate on external POI scan")
check('input int                   InpMinFVGPoints       = 30;' in code, "Missing InpMinFVGPoints")
check('input bool                  InpRequireImbalance   = true;' in code, "Missing InpRequireImbalance")
check('input bool                  InpEnableBPR          = true;' in code, "Missing InpEnableBPR")
check('input double                InpSMCIdmAtrMult    = 1.00;' in code, "Missing InpSMCIdmAtrMult = 1.00")
check('input bool                  InpSMCIdmRequirePivot = true;' in code, "Missing InpSMCIdmRequirePivot = true")
check('input bool                  InpSMCIdmNoInsideBar  = true;' in code, "Missing InpSMCIdmNoInsideBar = true")
check('input double                InpSMCFibPct        = 55.0;' in code, "Missing InpSMCFibPct = 55.0")
check('double GetSMCFibThreshold(' in code, "Missing GetSMCFibThreshold()")
check('input bool                  InpSMCDualLayer       = false;' in code, "Missing InpSMCDualLayer = false default")
check('input bool                  InpSMCAllowCounterInt = false;' in code, "Missing InpSMCAllowCounterInt = false")
check('input bool                  InpSMCReqIdmForPoi    = true;' in code, "Missing InpSMCReqIdmForPoi = true")
check('input bool                  InpSMCBreakoutNeedConf= true;' in code, "Missing InpSMCBreakoutNeedConf = true")
check('input double                InpSMCOppPoiClearMult = 1.0;' in code, "Missing InpSMCOppPoiClearMult = 1.0")
check('[AUTO BE 70%]' not in code, "Premature AUTO BE 70% must be removed to preserve M1 TP1 R:R")
check('bool   rt_prog_ok   =' in code, "Missing RT Trail TP progress threshold gate matching V1")
check('bool EvaluateSharedConfirmations(' in code, "Missing EvaluateSharedConfirmations()")
check('bool EvaluateBestSignalCandidate(' in code, "Missing EvaluateBestSignalCandidate() quality scoring")
check('CalendarValueHistory(' in code, "Missing MQL5 Economic Calendar API")
check('CALENDAR_IMPORTANCE_HIGH' in code, "News filter must enforce CALENDAR_IMPORTANCE_HIGH only")
check('SREV2_NewsCache.bin' in code, "Missing FILE_COMMON News cache for Strategy Tester")

# 11b. Push Notifications (4 toggles including DD 20% + deduplication + 255-char safety)
check('input bool                  InpNotifDD          = true;' in code, "Missing InpNotifDD = true")
check('BTN_NOTIF_DD' in code and 'g_notif_dd' in code, "Missing BTN_NOTIF_DD UI toggle / g_notif_dd state")
check('if(g_notif_dd && !g_dd20_alert_sent && dd_from_ref >= 20.0)' in code, "CheckHardcodedDrawdownAlert must be gated by g_notif_dd")
check('if(!send_push) return;' in code, "DispatchPushAndAlert must silence Alert & SendNotification when toggle is OFF")
check('StringLen(msg) > 255' in code, "DispatchPushAndAlert must enforce MQL5 255-char SendNotification limit")
check('long GetPositionCloseReason(' in code, "Missing GetPositionCloseReason() for BE Neutral vs TP disambiguation")
check('void AccumulateWaveLossesOnce(' in code, "Missing AccumulateWaveLossesOnce() for accurate MAX LOSS sum")
check('bool WasTicketInRing(' in code and 'g_notified_close_pos' in code, "Missing notification deduplication ring buffer")

# 12. SaveStateToFile / LoadStateFromFile field count symmetry (Schema v13)
save_m = re.search(r"void SaveStateToFile\(\)\s*\{(.*?)\n\}", code, re.S)
load_m = re.search(r"void LoadStateFromFile\(\)\s*\{(.*?)\n\}", code, re.S)
check(save_m is not None and load_m is not None, "Could not parse SaveStateToFile/LoadStateFromFile")
save_ops = re.findall(r"(FileWriteInteger|FileWriteDouble|FileWriteLong|WriteBinString)\(", save_m.group(1))
load_ops = re.findall(r"(FileReadInteger|FileReadDouble|FileReadLong|ReadBinString)\(", load_m.group(1))
check(len(save_ops) == len(load_ops), f"Persistence mismatch: Save has {len(save_ops)} ops vs Load has {len(load_ops)} ops")
for idx, (s_op, l_op) in enumerate(zip(save_ops, load_ops), 1):
    s_t = s_op.replace("FileWrite", "").replace("WriteBin", "")
    l_t = l_op.replace("FileRead", "").replace("ReadBin", "")
    check(s_t == l_t, f"Persistence op #{idx} type mismatch: Save={s_op} vs Load={l_op}")

# 13. Check all custom function calls match defined functions (basic undefined call audit)
defined_funcs = set(re.findall(r"^(?:void|bool|int|double|string|ulong|datetime|ENUM_[A-Z_]+)\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(", clean, re.M))
for must_def in [
    "GetDefaultLotValueForMode",
    "FormatRiskSummary",
    "IsCryptoSymbol",
    "IsInQuietHoursUTC",
    "EvaluateSharedConfirmations",
    "SyncNewsCalendarCache",
    "IsHighImpactNewsWindow",
    "StepIDMPullbackUpdate",
    "InitInternalFromValidExternal",
    "StepInternalSMCStructureBar",
    "IsSMCPoiWidthSane",
    "HasCloseOpposingSMCPoi",
    "HasStrongSMCDisplacement",
    "ShouldAbortSMCReentry",
    "EvaluateBestSignalCandidate",
    "MeasureRealtimeOrderflow",
    "CheckRealtimeOrderflowBurst",
    "PositionBelongsToRule",
    "PlaceReverseStopOrders",
    "ExecuteFailsafeReverseMarket",
    "AreRulesIdentical",
    "ExecuteInitialEntry",
    "CheckDirectionSignal",
    "ScanAllRules",
]:
    check(must_def in defined_funcs, f"Function not defined: {must_def}")

# 14. All Inp* & g_* globals declared and used cleanly (using proper comment/string stripped code)
decl_inp = set(re.findall(r"\binput\s+[A-Za-z0-9_]+\s+(Inp[A-Za-z0-9_]+)", clean))
used_inp = set(re.findall(r"\b(Inp[A-Za-z0-9_]+)\b", clean))
check(len(used_inp - decl_inp) == 0, f"Undeclared Inp*: {used_inp - decl_inp}")

decl_g = set(re.findall(r"^[A-Za-z0-9_]+\s+(g_[A-Za-z0-9_]+)", clean, re.M))
used_g = set(re.findall(r"\b(g_[A-Za-z0-9_]+)\b", clean))
check(len(used_g - decl_g) == 0, f"Undeclared g_*: {used_g - decl_g}")

# 15. Built-in Profit-Peak Floor & Intrabar Peak-Drawback Kill-Switch + Experimental Disable Trail BE/SL/TP
check("peak_price" in clean, "Missing peak_price in SBETracking")
check("InpExpDisableAllTrailBE" in clean, "Missing InpExpDisableAllTrailBE input")
check("InpExpDisableAllTrailSL" in clean, "Missing InpExpDisableAllTrailSL input")
check("InpExpDisableAllTrailTP" in clean, "Missing InpExpDisableAllTrailTP input")

print(f"ALL EXPV2 CHECKS PASSED ({len(lines)} lines, {len(save_ops)} persistence ops, {len(decl_inp)} inputs verified in StopReverse_ExpV2.mq5)")
