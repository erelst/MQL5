#!/usr/bin/env python3
"""Oracle for BoundRepeatOnClose half-kali state machine (mirrors mq5)."""

def step(half: int, inside: bool, out_al: bool) -> tuple[int, float]:
    kali = 0.0
    if inside:
        if half == 0:
            half = 1
        elif half == 2:
            kali = 1.0
            half = 0
    elif out_al:
        if half == 1:
            kali = 1.0
            half = 0
        elif half == 0:
            half = 2
    return half, kali


def test_sell_limit_two_cycles():
    """Inside, outside-down pair twice -> 2 kali."""
    half = 0
    total = 0.0
    seq = [(True, False), (False, True), (True, False), (False, True)]
    for inside, out_al in seq:
        half, add = step(half, inside, out_al)
        total += add
    assert total == 2.0, total


def test_consecutive_inside_half():
    half = 0
    total = 0.0
    for _ in range(3):
        half, add = step(half, True, False)
        total += add
    assert total == 0.0
    assert half == 1


def test_consecutive_outside_half():
    half = 0
    total = 0.0
    for _ in range(2):
        half, add = step(half, False, True)
        total += add
    assert total == 0.0
    assert half == 2


def main():
    test_sell_limit_two_cycles()
    test_consecutive_inside_half()
    test_consecutive_outside_half()
    print("test_bound_repeat_oracle: OK")


if __name__ == "__main__":
    main()
