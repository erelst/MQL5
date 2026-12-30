#!/usr/bin/env python3
"""Exhaustive oracle for form CONT / BDx2 defaults (71d6732+).

Simulates the MQL5 form helpers and direction transitions without MT5.
Run: python3 test_form_cont_bound_oracle.py
"""
import itertools
import os
import re
import sys

SRC = os.path.join(
    os.path.dirname(os.path.abspath(__file__)),
    "MultiRuleAutoTrader",
    "MultiRuleAutoTrader.mq5",
)

TRADE_DIR_BOTH = 0
TRADE_DIR_BUY = 1
TRADE_DIR_SELL = 2
TRADE_DIR_DETECTED = 3

INP_CONT = False
INP_BOUND = True
INP_ENG = INP_HMR = INP_STOCH = True


def form_sync_cont_from_mode(cont_mode: int) -> tuple[int, bool]:
    continuation = cont_mode > 0
    return cont_mode, continuation


def form_direction_is_detected(direction: int) -> bool:
    return direction == TRADE_DIR_DETECTED


def form_clamp_cont_mode_for_direction(cont_mode: int, direction: int) -> tuple[int, bool]:
    if not form_direction_is_detected(direction) and cont_mode >= 2:
        cont_mode = 1 if cont_mode > 0 else 0
    return form_sync_cont_from_mode(cont_mode)


def apply_non_detected_form_defaults() -> dict:
    cm = 1 if INP_CONT else 0
    _, cont = form_sync_cont_from_mode(cm)
    return {
        "cont_mode": cm,
        "continuation": cont,
        "sig_bound": INP_BOUND,
        "sig_eng": INP_ENG,
        "sig_hmr": INP_HMR,
        "sig_stoch": INP_STOCH,
    }


def apply_detected_parent_form_defaults() -> dict:
    cm = 2
    _, cont = form_sync_cont_from_mode(cm)
    return {
        "cont_mode": cm,
        "continuation": cont,
        "sig_bound": INP_BOUND,
    }


def form_cycle_cont_mode(cont_mode: int, direction: int) -> tuple[int, bool]:
    if form_direction_is_detected(direction):
        cont_mode = (cont_mode + 1) % 3
    else:
        cont_mode = 0 if cont_mode > 0 else 1
    return form_sync_cont_from_mode(cont_mode)


def simulate_direction_click(prev_dir: int, new_dir: int, cont_mode: int, bound: bool) -> dict:
    if new_dir == TRADE_DIR_DETECTED:
        d = apply_detected_parent_form_defaults()
        return {"direction": new_dir, **d, "sig_bound": bound}
    out = {"direction": new_dir, "sig_bound": bound}
    if prev_dir == TRADE_DIR_DETECTED:
        out.update(apply_non_detected_form_defaults())
    else:
        cm, cont = form_clamp_cont_mode_for_direction(cont_mode, new_dir)
        out["cont_mode"] = cm
        out["continuation"] = cont
    return out


def ui_cont_lit(cont_mode: int) -> bool:
    return cont_mode > 0


def submit_continuation_no_be(cont_mode: int, direction: int) -> bool:
    return cont_mode == 2 and direction == TRADE_DIR_DETECTED


def load_cont_from_rule(
    continuation_mode: bool,
    continuation_no_be: bool,
    detected: bool,
    direction: int,
) -> tuple[int, bool]:
    if continuation_mode and continuation_no_be and (
        detected or direction == TRADE_DIR_DETECTED
    ):
        cm = 2
    elif continuation_mode:
        cm = 1
    else:
        cm = 0
    cm, cont = form_sync_cont_from_mode(cm)
    if not (detected or direction == TRADE_DIR_DETECTED):
        cm, cont = form_clamp_cont_mode_for_direction(cm, direction)
    return cm, cont


def check_source_wiring(src: str) -> None:
    required = [
        "void FormSyncContFromMode()",
        "void ApplyNonDetectedFormDefaults()",
        "void FormCycleContMode()",
        "void FormClampContModeForDirection()",
        "prev_form_dir == TRADE_DIR_DETECTED",
        "continuation_no_be    = (g_form_cont_mode == 2 && g_form_direction == TRADE_DIR_DETECTED)",
        "sig_bound_repeat = InpDefaultSigBoundRepeat",
        "(g_form_cont_mode > 0) ? CLR_TAB_ACTIVE_BG",
    ]
    for tok in required:
        assert tok in src, f"missing wiring: {tok}"


def test_repro_cont_nobe_non_detected_bug_fixed() -> None:
    st = simulate_direction_click(TRADE_DIR_DETECTED, TRADE_DIR_BUY, 2, False)
    assert st["cont_mode"] in (0, 1), st
    assert st["cont_mode"] != 2
    assert st["continuation"] == (st["cont_mode"] > 0)
    assert ui_cont_lit(st["cont_mode"]) == st["continuation"]
    assert st["sig_bound"] is True


def test_cont_label_sync_invariant() -> None:
    for direction in (TRADE_DIR_BUY, TRADE_DIR_SELL, TRADE_DIR_BOTH, TRADE_DIR_DETECTED):
        cm = 0
        for _ in range(12):
            cm, cont = form_cycle_cont_mode(cm, direction)
            assert cont == (cm > 0)
            assert ui_cont_lit(cm) == cont
            if direction != TRADE_DIR_DETECTED:
                assert cm <= 1


def test_exhaustive_direction_transitions() -> None:
    directions = (
        TRADE_DIR_BOTH,
        TRADE_DIR_BUY,
        TRADE_DIR_SELL,
        TRADE_DIR_DETECTED,
    )
    for prev, new, cm0, bound in itertools.product(directions, directions, (0, 1, 2), (False, True)):
        st = simulate_direction_click(prev, new, cm0, bound)
        if new != TRADE_DIR_DETECTED:
            assert st["cont_mode"] <= 1, (prev, new, cm0, st)
        if prev == TRADE_DIR_DETECTED and new != TRADE_DIR_DETECTED:
            assert st["sig_bound"] is True
            assert st["cont_mode"] in (0, 1)


def test_load_rule_edit_oracle() -> None:
    cases = [
        (True, True, True, TRADE_DIR_DETECTED, 2),
        (True, True, False, TRADE_DIR_BUY, 1),
        (False, True, False, TRADE_DIR_BUY, 0),
        (True, False, False, TRADE_DIR_BUY, 1),
    ]
    for cm_mode, no_be, det, direc, expect_cm in cases:
        cm, cont = load_cont_from_rule(cm_mode, no_be, det, direc)
        assert cm == expect_cm, (cm_mode, no_be, det, direc, cm)
        assert cont == (cm > 0)
        assert ui_cont_lit(cm) == cont


def test_submit_no_be_scope() -> None:
    for cm in (0, 1, 2):
        for d in (TRADE_DIR_BUY, TRADE_DIR_DETECTED):
            nb = submit_continuation_no_be(cm, d)
            if d != TRADE_DIR_DETECTED:
                assert not nb
            elif cm == 2:
                assert nb
            else:
                assert not nb


def test_persist_corrupt_cont_mode() -> None:
    for raw in (-1, 0, 1, 2, 3, 99):
        cm = raw if 0 <= raw <= 2 else 0
        cm, cont = form_sync_cont_from_mode(cm)
        cm, cont = form_clamp_cont_mode_for_direction(cm, TRADE_DIR_BUY)
        assert 0 <= cm <= 1
        assert cont == (cm > 0)


def test_migration_sig_bound_default() -> None:
    src = open(SRC, encoding="utf-8", errors="replace").read()
    assert re.search(
        r"else\s*\{\s*g_rules\[i\]\.sig_bound_repeat = InpDefaultSigBoundRepeat;",
        src,
        re.S,
    ), "pre-v14 migration must default to InpDefaultSigBoundRepeat"


def main() -> int:
    if not os.path.isfile(SRC):
        print("SKIP: mq5 not found", file=sys.stderr)
        return 1
    src = open(SRC, encoding="utf-8", errors="replace").read()
    check_source_wiring(src)
    test_repro_cont_nobe_non_detected_bug_fixed()
    test_cont_label_sync_invariant()
    test_exhaustive_direction_transitions()
    test_load_rule_edit_oracle()
    test_submit_no_be_scope()
    test_persist_corrupt_cont_mode()
    test_migration_sig_bound_default()
    n_trans = 4 * 4 * 3 * 2
    print(
        "test_form_cont_bound_oracle: OK "
        f"(repro fixed, 12-step cycle x4 dirs, {n_trans} direction transitions, "
        "edit load, submit scope, corrupt persist)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
