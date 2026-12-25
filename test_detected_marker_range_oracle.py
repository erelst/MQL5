#!/usr/bin/env python3
"""Oracle for DetectedMarkerOffsetBasePrice branch rules (mirrors mq5 logic)."""

ORDER = {
    "ORDER_TYPE_SELL_LIMIT": "sell_limit",
    "ORDER_TYPE_BUY_STOP": "buy_stop",
    "ORDER_TYPE_BUY_LIMIT": "buy_limit",
    "ORDER_TYPE_SELL_STOP": "sell_stop",
}


def range_lo_hi(anchor: float, has_range: bool, width: float, high_side: bool, digits: int = 2):
    lo = hi = anchor
    if not has_range:
        return lo, hi
    if high_side:
        lo = anchor
        hi = round(anchor + width, digits)
    else:
        lo = round(anchor - width, digits)
        hi = anchor
    return lo, hi


def offset_base(anchor, has_range, width, high_side, ot_key: str, digits=2) -> float:
    lo, hi = range_lo_hi(anchor, has_range, width, high_side, digits)
    if not has_range:
        return anchor
    kind = ORDER[ot_key]
    if kind in ("sell_limit", "buy_stop"):
        return hi
    if kind in ("buy_limit", "sell_stop"):
        return lo
    return anchor


def marker_price(base: float, d: float, ot_key: str, digits=2) -> float:
    kind = ORDER[ot_key]
    if kind == "sell_limit":
        return round(base + d, digits)
    if kind == "buy_limit":
        return round(base - d, digits)
    if kind == "sell_stop":
        return round(base - d, digits)
    if kind == "buy_stop":
        return round(base + d, digits)
    return base


def test_sell_limit_range():
    # pending 4100, SL 4120 -> high side, width 20
    base = offset_base(4100, True, 20, True, "ORDER_TYPE_SELL_LIMIT")
    assert base == 4120.0
    m = marker_price(base, 100, "ORDER_TYPE_SELL_LIMIT")
    assert m == 4220.0
    # without range uses pending
    assert offset_base(4100, False, 0, False, "ORDER_TYPE_SELL_LIMIT") == 4100
    naive = marker_price(4100, 100, "ORDER_TYPE_SELL_LIMIT")
    assert m > naive


def test_buy_limit_range():
    # pending 4100, SL 4080 -> low side
    base = offset_base(4100, True, 20, False, "ORDER_TYPE_BUY_LIMIT")
    assert base == 4080.0
    m = marker_price(base, 50, "ORDER_TYPE_BUY_LIMIT")
    assert m == 4030.0


def test_all_order_types_range():
    anchor, w = 100.0, 10.0
    hi = anchor + w
    lo = anchor - w
    assert offset_base(anchor, True, w, True, "ORDER_TYPE_BUY_STOP") == hi
    assert offset_base(anchor, True, w, False, "ORDER_TYPE_SELL_STOP") == lo


def main():
    test_sell_limit_range()
    test_buy_limit_range()
    test_all_order_types_range()
    print("test_detected_marker_range_oracle: OK")


if __name__ == "__main__":
    main()
