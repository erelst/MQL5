#!/usr/bin/env python3
"""Static verification for ThrustGrid EA (no MetaEditor)."""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EA = ROOT / "ThrustGrid_EA" / "ThrustGrid_EA.mq5"
INC = ROOT / "Include" / "ThrustGrid"


def strip_comments(text: str) -> str:
    out, i, n = [], 0, len(text)
    in_str = in_line = in_blk = False
    while i < n:
        c = text[i]
        nxt = text[i + 1] if i + 1 < n else ""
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
        out.append(c)
        i += 1
    return "".join(out)


def check(cond, msg):
    if not cond:
        print(f"FAIL: {msg}")
        sys.exit(1)


code = EA.read_text(encoding="utf-8")
for mqh in INC.glob("*.mqh"):
    code += "\n" + mqh.read_text(encoding="utf-8")
clean = strip_comments(code)

check(clean.count("{") == clean.count("}"), "Unbalanced braces")
check("TG_StructureTF" in code and "PERIOD_M1" in code and "PERIOD_M15" in code, "TimeframeMap M1→M15")
check("TG_EvaluateCycle" in code, "CyclePolicy present")
check("CThrustEngine" in code, "ThrustEngine present")
check("CZoneEngine" in code and "TG_POI_OB" in code, "ZoneEngine HTF scan present")
check("TG_ACT_OPEN_CYCLE" in code, "Open cycle action present")
check("IsSwingHigh" in code and "reject_reason" in code, "Zone audit/reject present")
check("CIdmEngine" in code and "m_min_retrace_pct" in code, "IDM 15% engine present")
check("CBasketExit" in code and "m_thrust_hold_mult" in code, "Basket exit thrust-aware")
check("TG_ACT_HEDGE_PARTIAL" in code, "Recovery hedge action")
check("no_idm_taken" in code, "OB IDM gate")
check("HybridICTSMC" not in code, "No Hybrid EA include")
check("ThrustGrid" in code and "PRD" in (ROOT / "ThrustGrid_EA" / "PRD.md").read_text(encoding="utf-8"), "PRD exists")
check((ROOT / "ThrustGrid_EA" / "Intensi.md").is_file(), "Intensi.md exists")

# Hedge account check in EA
raw_ea = EA.read_text(encoding="utf-8")
check("ACCOUNT_MARGIN_MODE_RETAIL_HEDGING" in raw_ea, "Hedging guard in OnInit")

print("OK: ThrustGrid static checks passed")
