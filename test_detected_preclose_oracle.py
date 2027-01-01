#!/usr/bin/env python3
"""Oracle: pre-close window vs session schedule (mirror DetectedInPrecloseWindow)."""


def in_preclose(secs_until_close: int, lead_sec: int, has_session: bool) -> bool:
    if not has_session or secs_until_close < 0:
        return False
    if lead_sec <= 0:
        return False
    return secs_until_close <= lead_sec


def main() -> int:
    lead = 3600
    assert in_preclose(1800, lead, True)
    assert not in_preclose(7200, lead, True)
    assert not in_preclose(1800, lead, False)
    assert not in_preclose(-1, lead, True)
    print("test_detected_preclose_oracle: OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
