#!/usr/bin/env python3
"""Static verification for HybridICTSMC_GridHedge.mq5 (no MetaEditor)."""
import re
import sys
from pathlib import Path

SRC = Path(__file__).resolve().parent / "HybridICTSMC_GridHedge.mq5"

def strip_comments_and_strings(text: str) -> str:
    out = []
    i, n = 0, len(text)
    in_str = in_chr = in_line = in_blk = False
    while i < n:
        c, nxt = text[i], text[i + 1] if i + 1 < n else ""
        if in_line:
            if c == "\n": in_line = False; out.append(c)
            i += 1; continue
        if in_blk:
            if c == "*" and nxt == "/": in_blk = False; i += 2
            else:
                if c == "\n": out.append("\n")
                i += 1
            continue
        if in_str:
            if c == "\\" and i + 1 < n: i += 2; continue
            if c == '"': in_str = False
            i += 1; continue
        if in_chr:
            if c == "\\" and i + 1 < n: i += 2; continue
            if c == "'": in_chr = False
            i += 1; continue
        if c == "/" and nxt == "/": in_line = True; i += 2; continue
        if c == "/" and nxt == "*": in_blk = True; i += 2; continue
        if c == '"': in_str = True; i += 1; continue
        if c == "'": in_chr = True; i += 1; continue
        out.append(c); i += 1
    return "".join(out)


def check(cond, msg):
    if not cond:
        print(f"FAIL: {msg}"); sys.exit(1)


code = SRC.read_text(encoding="utf-8")
inc = (SRC.parent.parent / "Include" / "HybridSMC_PrdZones.mqh")
if inc.is_file():
    code = code + "\n" + inc.read_text(encoding="utf-8")
clean = strip_comments_and_strings(code)
lines = code.splitlines()

check(clean.count("{") == clean.count("}"), "Unbalanced braces")
check(clean.count("(") == clean.count(")"), "Unbalanced parens")

required = [
    "SAccountStats", "SaveStats", "LoadStats", "IsTesterMode",
    "GetStatsFileName", "GetStatsFullPath", "TERMINAL_DATA_PATH",
    "UpdateDashboardUI", "CreateDashboardUI", "ProcessDealStats",
    "ReplayMissedDeals", "GetOrBuildSMCBaseCache", "ManageBasketExit",
    "TryOpenHedge", "TryAddGridLayers", "TryInitialEntries",
    "OnTradeTransaction", "ACCOUNT_NAME", "ACCOUNT_LOGIN",
    "HGS_COMMENT_PREFIX", "win_baskets", "grid_orders", "max_bal_gain",
    "File persistensi", "STRATEGY TESTER: persistensi OFF",
    "HybridSMC_PrdZones.mqh", "prd_valid", "InpEnableBPR", "InpRequireImbalance",
    "MapSMCLegPOIs", "SMC_MitigateZonesOnBar", "BPR",
    "ExecutionPreflight", "PositionCloseBy", "OrderCalcMargin",
    "InpMaxSpreadATR_Ratio", "InpMaxCandleATR_Multiple", "STATS_SCHEMA 2",
    "IsPinBarM1", "IsMicroMssM1", "ManageHedgePositions", "DrawActiveZones",
    "SMC_ImpulseBreaksStructure", "leg_start_time",
    "InpExperimentalFlipEntry", "ExecBuy", "BasketLockedSide",
]
for tok in required:
    check(tok in code, f"Missing required token: {tok}")

check("if(g_is_tester) return" in code or "if(g_is_tester ||" in code, "Tester guard in SaveStats")
check("void SaveStats()" in code, "SaveStats not defined")
check("bool LoadStats()" in code, "LoadStats not defined")
check("last_processed_deal == 0) return" in code, "Replay guard for fresh stats")
check("INIT_FAILED" in code and "schema >= 2" in code, "Stats schema 2 + hedging init fail")
check("InpMaxSpreadATR_Ratio" in clean and clean.count("InpMaxSpreadATR_Ratio") >= 2, "Spread ATR ratio used")
check("g_peak_basket_profit" in code and "SyncStatsTrailingRuntime" in code, "Trailing persistence")
check("TRADE_RETCODE_TRADE_CONTEXT_BUSY" not in code and "TRADE_RETCODE_TOO_FREQUENT_REQUESTS" not in code,
      "Use official MQL5 retry retcodes only")
check("TRADE_RETCODE_TOO_MANY_REQUESTS" in code, "Too many requests retcode")
check("StringToUpper(_Symbol)" not in code, "StringToUpper needs mutable string copy")
check("ExecBuy(is_buy)" in code, "Experimental flip at OpenMarket only")

defined_funcs = set(re.findall(r"^\s*(?:void|int|bool|double|string|ulong)\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(", clean, re.M))
for fn in ["OnInit", "OnDeinit", "OnTick", "OnTimer", "CountEAPositions", "CalcBasketNetProfit"]:
    check(fn in defined_funcs, f"Missing function {fn}")

print(f"ALL HYBRID ICT_SMC CHECKS PASSED ({len(lines)} lines)")
