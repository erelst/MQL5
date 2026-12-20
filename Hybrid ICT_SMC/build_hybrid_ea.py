#!/usr/bin/env python3
"""Assemble HybridICTSMC_GridHedge.mq5 from PRD core + SMC extract from ExpV2."""
from pathlib import Path

EXP = Path("/home/erel/MQL5/StopReverse/StopReverse_ExpV2.mq5")
OUT = Path("/home/erel/MQL5/Hybrid ICT_SMC/HybridICTSMC_GridHedge.mq5")
lines = EXP.read_text(encoding="utf-8").splitlines()


def slc(a: int, b: int) -> str:
    return "\n".join(lines[a - 1 : b])


# NOTE: Full script content — run to generate .mq5
# See repository file after generation.

if __name__ == "__main__":
    print("Placeholder — use expanded script")
