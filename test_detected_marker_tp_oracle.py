#!/usr/bin/env python3
"""Oracle: TP pending awal vs TP penanda; bound gate pakai detected_bound_anchor."""

def bound_anchor_for_apply(rule):
    a = rule.get("detected_bound_anchor", 0.0)
    if a <= 0.0:
        a = rule.get("detected_anchor_price", 0.0)
    return a

def should_apply_bounds_from_tp_drag(watch, order_open, order_sl, order_tp_new, order_tp_old, pt=0.01):
    eps = pt * 2.0
    if watch["open"] <= 0 and watch["tp"] <= 0:
        return False
    if abs(order_open - watch["open"]) > eps or abs(order_sl - watch["sl"]) > eps:
        return False
    return abs(order_tp_new - order_tp_old) > eps


def should_apply_cold_watch(gate, tp_new, pt=0.01):
    """Reattach: watch empty, first ORDER_UPDATE with TP != bound gate."""
    eps = pt * 2.0
    return tp_new > 0.0 and abs(tp_new - gate) > eps


def main():
    r = {"detected_anchor_price": 1.08, "detected_bound_anchor": 1.085}
    assert abs(bound_anchor_for_apply(r) - 1.085) < 1e-9
    r2 = {"detected_anchor_price": 1.08, "detected_bound_anchor": 0.0}
    assert abs(bound_anchor_for_apply(r2) - 1.08) < 1e-9
    w = {"open": 1.09, "sl": 1.08, "tp": 1.09}
    assert should_apply_bounds_from_tp_drag(w, 1.09, 1.08, 1.10, 1.09, pt=0.001)
    # eps = 2*pt; open/SL must move more than eps to be ignored
    assert not should_apply_bounds_from_tp_drag(w, 1.093, 1.08, 1.10, 1.09, pt=0.001)
    assert not should_apply_bounds_from_tp_drag(w, 1.09, 1.083, 1.10, 1.09, pt=0.001)
    assert should_apply_cold_watch(1.08, 1.095, pt=0.001)
    assert not should_apply_cold_watch(1.08, 1.08, pt=0.001)
    print("test_detected_marker_tp_oracle: OK")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
