#!/usr/bin/env python3
"""Oracle: SlReverseTryFinishChainFromExit + SlReverseSlProtectsProfit (mirror EA logic)."""

DEAL_REASON_TP = 3
DEAL_REASON_SL = 4


def sl_protects_profit(ptype_buy: bool, open_p: float, sl_p: float, pt=0.01) -> bool:
    eps = pt * 2.0
    if sl_p <= 0 or open_p <= 0:
        return False
    if ptype_buy:
        return sl_p >= open_p - eps
    return sl_p <= open_p + eps


def should_end_on_exit(
    deal_reason: int,
    cycle_pnl: float,
    one_r_money: float,
    open_chain_count: int,
) -> bool:
    if deal_reason == DEAL_REASON_TP:
        return True
    if one_r_money > 0 and cycle_pnl + 1e-6 >= one_r_money:
        return True
    if deal_reason == DEAL_REASON_SL and cycle_pnl + 1e-6 >= 0.0:
        return True
    if open_chain_count == 0:
        return True
    return False


def should_purge_orphan(rule_positions: int, had_rev: bool, chain_flag: bool) -> bool:
    if rule_positions > 0:
        return False
    return had_rev or chain_flag


def main() -> int:
    assert should_end_on_exit(DEAL_REASON_TP, 0.0, 10.0, 1)
    assert should_end_on_exit(DEAL_REASON_SL, 0.0, 10.0, 1)
    assert should_end_on_exit(5, 10.1, 10.0, 0)
    assert not should_end_on_exit(5, -5.0, 10.0, 2)
    assert should_end_on_exit(5, -5.0, 10.0, 0)
    assert sl_protects_profit(True, 1.10, 1.10)
    assert sl_protects_profit(False, 1.10, 1.09)
    assert not sl_protects_profit(True, 1.10, 1.05, pt=0.01)
    assert should_purge_orphan(0, True, False)
    assert not should_purge_orphan(1, True, True)
    print("test_sl_rev_finish_oracle: OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
