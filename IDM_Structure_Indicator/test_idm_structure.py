#!/usr/bin/env python3
"""Static checks for IDM_Structure indicator (no MetaEditor)."""
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
IND = ROOT / "IDM_Structure_Indicator" / "IDM_Structure.mq5"
CORE = ROOT / "Include" / "IdmVisual" / "IdmStructureCore.mqh"

def main() -> int:
    ind = IND.read_text(encoding="utf-8")
    core = CORE.read_text(encoding="utf-8")
    checks = [
        ("_Period" in ind, "chart TF not HTF map"),
        ("Idm_FindLastCHoCH" in ind and "Idm_PassesShelter" in core, "CHoCH + shelter"),
        ("structure_valid" in core and "idm_taken" in core, "valid after taken"),
        ("0.15" not in core and "retrace" not in core.lower(), "no 15% in core"),
        ("ThrustGrid_EA" not in ind, "separate from EA"),
    ]
    for ok, msg in checks:
        if not ok:
            print(f"FAIL: {msg}")
            return 1
    print("OK: IDM_Structure static checks passed")
    return 0

if __name__ == "__main__":
    sys.exit(main())
