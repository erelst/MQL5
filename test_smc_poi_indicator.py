#!/usr/bin/env python3
"""Static, structural, Pro-Theme, Dual-Layer, and ExpV2-parity verification suite for SMC_POI_Indicator.mq5."""
import re
import sys

IND_SRC = "/home/erel/MQL5/SMC_POI_Indicator/SMC_POI_Indicator.mq5"
EA_SRC  = "/home/erel/MQL5/StopReverse/StopReverse_ExpV2.mq5"

with open(IND_SRC, "r", encoding="utf-8") as f:
    ind_code = f.read()
with open(EA_SRC, "r", encoding="utf-8") as f:
    ea_code = f.read()


def strip_comments_and_strings(text: str) -> str:
    out = []
    i, n = 0, len(text)
    in_str = in_chr = in_line = in_blk = False
    while i < n:
        c = text[i]
        nxt = text[i + 1] if i + 1 < n else ""
        if in_line:
            if c == "\n":
                in_line = False
                out.append("\n")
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


def check(cond: bool, msg: str):
    if not cond:
        print(f"FAIL: {msg}")
        sys.exit(1)


clean_ind = strip_comments_and_strings(ind_code)

# 1. Brace & parenthesis balance
check(clean_ind.count("{") == clean_ind.count("}"), "Unbalanced curly braces in indicator")
check(clean_ind.count("(") == clean_ind.count(")"), "Unbalanced parentheses in indicator")

# 2. Indicator properties & lifecycle
check("#property indicator_chart_window" in ind_code, "Must render in main chart window")
check("#property indicator_buffers 5" in ind_code, "Must declare 5 indicator buffers")
check("#property indicator_plots   5" in ind_code, "Must declare 5 indicator plots")
for fn in ["int OnInit()", "void OnDeinit(const int reason)", "int OnCalculate("]:
    check(fn in ind_code, f"Missing lifecycle handler: {fn}")
check("ObjectsDeleteAll(0, g_prefix)" in ind_code, "OnDeinit must clean all chart objects via prefix")

# 3. Valid MQL5 enums (OBJ_TEXT uses ENUM_ANCHOR_POINT ANCHOR_LOWER/UPPER, never ANCHOR_TOP/BOTTOM)
draw_text_calls = re.findall(r"DrawChartText\([^;]+\);", clean_ind, re.S)
check(len(draw_text_calls) >= 8, "Expected multiple DrawChartText calls")
for call in draw_text_calls:
    check("ANCHOR_TOP" not in call and "ANCHOR_BOTTOM" not in call,
          f"Invalid ENUM_ANCHOR_POINT in DrawChartText: {call}")
check("OBJ_RECTANGLE" in ind_code and "OBJPROP_BACK, true" in ind_code,
      "POI rectangles must be placed behind candles (OBJPROP_BACK=true)")
check("DRAW_NONE" in ind_code and "SetIndexBuffer(" in ind_code,
      "Must map DRAW_NONE Data Window buffers")

# 4. Pro Chart Theme & HUD Card checks
for token in [
    "enum ENUM_PRO_CHART_THEME",
    "THEME_TV_DARK",
    "THEME_OBSIDIAN",
    "THEME_LIGHT_PRO",
    "THEME_NONE",
    "BackupChartTheme()",
    "ApplyChartTheme()",
    "RestoreChartTheme()",
    "CHART_COLOR_BACKGROUND",
    "CHART_COLOR_CANDLE_BULL",
    "CHART_COLOR_CANDLE_BEAR",
    "CHART_SHIFT_SIZE",
    "CHART_SHOW_VOLUMES",
    "CHART_VOLUME_HIDE",
    "OBJ_RECTANGLE_LABEL",
    "NEAREST: ",
]:
    check(token in ind_code, f"Missing Pro Theme / HUD Card token: {token}")

# 5. Dual-Layer IDM-Coupled Internal SMC checks (External IDM -> Internal Reversal -> iIDM)
for token in [
    "InpShowInternalSMC",
    "InitIntVisualFromExternal",
    "StepIntVisualBar",
    "StepIDMVisualPullbackUpdate",
    "IsDuplicateOfExternalPoi",
    '"iBOS"',
    '"iCHoCH"',
    '"iIDM x"',
    '"iHH"',
    '"iHL"',
    '"iLH"',
    '"iLL"',
    "WAIT ExtIDM",
    "ChartGetInteger(0, CHART_SHIFT)",
]:
    check(token in ind_code, f"Missing Dual-Layer Internal SMC token: {token}")

# 6. Verify user defaults
inputs = re.findall(r"^\s*input\s+.+?;", ind_code, re.M)
check(len(inputs) >= 46, f"Expected >= 46 inputs, found {len(inputs)}")
check(re.search(r"InpShowMitigatedPOI\s*=\s*true", ind_code) is not None,
      "Mitigated/broken POI zones must be ON by default")
check(re.search(r"InpShowInternalSMC\s*=\s*true", ind_code) is not None,
      "Internal SMC layer must be ON by default")
check(re.search(r"InpChartTheme\s*=\s*THEME_TV_DARK", ind_code) is not None,
      "Default chart theme must be THEME_TV_DARK")
check("[DISC OK]" in ind_code and "[PREM OK]" in ind_code and "[WAIT EQ]" in ind_code and "[61.8%*]" in ind_code,
      "Must label POIs with 50% EQ and 61.8% OTE status")

# 7. External SMC+POI Logic Parity with StopReverse_ExpV2.mq5
for kind_num, kind_str in [(1, "OB"), (2, "FVG"), (3, "RBR"), (4, "DBD"), (5, "DBR"), (6, "RBD"), (7, "BB"), (8, "IFVG")]:
    check(f'if(kind == {kind_num}) return "{kind_str}";' in ind_code, f"Missing POI kind {kind_num}={kind_str}")
    check(f'if(kind == {kind_num}) return "{kind_str}";' in ea_code, f"EA missing POI kind {kind_num}={kind_str}")

for shared_fn in [
    "SMCPoiKindToStr",
    "IsInsideBarAt",
    "FindNearestNonInsideLeft",
    "FindNearestNonInsideRight",
    "IsValidIDMCandidate",
    "FindNearestValidIDMBackwards",
    "AddSMCPoiZone",
    "CompactSMCPoiZones",
    "MapSMCLegPOIs",
]:
    check(shared_fn in ind_code, f"Indicator missing SMC helper: {shared_fn}")
    check(shared_fn in ea_code, f"EA missing SMC helper: {shared_fn}")

for token in [
    "InpSMCIdmAtrMult      = 1.00",
    "InpSMCIdmRequirePivot = true",
    "InpSMCIdmNoInsideBar  = true",
    "InpSMCHistoryBars     = 1500",
    "InpSMCFibPct          = 55.0",
    "GetSMCFibThreshold",
    "InpATRPeriod          = 14",
    "0.6 * atr_val",
    "0.55 * atr_val",
    "0.50 * kr",
    "0.5 * atr_val",
    "zones[z].is_bull && c < zones[z].bottom",
    "!zones[z].is_bull && c > zones[z].top",
    "replay_end = n - 2",
]:
    check(token in ind_code, f"Parity token missing in indicator: {token}")

print(f"ALL INDICATOR V2+ CHECKS PASSED ({len(ind_code.splitlines())} lines, {len(inputs)} inputs verified in SMC_POI_Indicator.mq5)")
