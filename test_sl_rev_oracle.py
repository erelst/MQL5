#!/usr/bin/env python3
"""Oracle: lot scaling rules mirrored from SlReverseScaledRevLot (approx)."""

def scaled_rev_lot(lot_ref, base_lot, mult=1.5, min_lot=0.01, step=0.01, normalize=lambda x: round(x, 2)):
    if abs(lot_ref - base_lot) <= step * 0.5 and lot_ref <= min_lot + step * 0.5:
        return normalize(min_lot * 2.0)
    return normalize(lot_ref * mult)

def chain(start, steps=4, mult=1.5):
    ref = start
    base = start
    lots = []
    for _ in range(steps):
        nxt = scaled_rev_lot(ref, base, mult=mult)
        lots.append(nxt)
        ref = nxt
    return lots

def main():
    assert chain(0.04) == [0.06, 0.09, 0.14, 0.21]  # 0.135->0.14 normalize step 0.01
    assert chain(0.01, steps=1) == [0.02]
    assert chain(0.02, steps=1) == [0.03]
    assert scaled_rev_lot(0.01, 0.01) == 0.02
    assert scaled_rev_lot(0.02, 0.01) == 0.03  # base no longer min only
    print("test_sl_rev_oracle: OK")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
