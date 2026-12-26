#!/usr/bin/env python3
"""Oracle for GRID layer lot and step scaling (mirrors MR_GridBasket.mqh)."""


def grid_layer_lot(base: float, mult: float, layer_index: int) -> float:
    lot = base
    for _ in range(layer_index):
        lot *= mult
    return round(lot, 8)


def grid_step_dist(atr: float, step_atr_mult: float, layer_index: int, step_expand: float) -> float:
    step = atr * step_atr_mult
    for _ in range(layer_index):
        step *= step_expand
    return step


def main() -> None:
    assert grid_layer_lot(0.01, 1.4, 0) == 0.01
    assert abs(grid_layer_lot(0.01, 1.4, 1) - 0.014) < 1e-9
    assert abs(grid_layer_lot(0.01, 1.4, 2) - 0.0196) < 1e-9
    step0 = grid_step_dist(2.0, 1.0, 0, 1.15)
    step1 = grid_step_dist(2.0, 1.0, 1, 1.15)
    assert step0 == 2.0
    assert abs(step1 - 2.3) < 1e-9
    print("test_grid_basket_oracle: OK")


if __name__ == "__main__":
    main()
