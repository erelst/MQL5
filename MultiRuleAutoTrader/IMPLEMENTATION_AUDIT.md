# MultiRule AutoTrader — audit implementasi (stub)

Dokumentasi perilaku **sumber kebenaran** untuk pengguna:

- [`../multirule_user_manual.md`](../multirule_user_manual.md) — panduan lengkap (§7.5 SL-REV, §9 Detected, drag TP penanda / SL posisi).
- [`MultiRuleFeature.md`](MultiRuleFeature.md) — ringkasan fitur engineer.

Harness (repo root):

- `python3 test_autotrader.py` — 29 checks + layout 27648 states
- `python3 test_form_cont_bound_oracle.py`
- `python3 test_sl_rev_oracle.py` — lot ×1,5, 0,01→0,02
- `python3 test_sl_rev_finish_oracle.py` — flat / TP / SL BE / orphan
- `python3 test_detected_marker_tp_oracle.py` — bound anchor + filter drag TP

State persist: `EAT_MultiRules_<login>.bin` **v19** (mundur ke v16+; v19 menambah `detected_bound_anchor` per child Detected).

Terakhir diselaraskan: Des 2025 (`bed9e6e` SL-REV finish+orphan, `f5652f7` drag TP/SL, `e494ee9` DET/ adopt).
