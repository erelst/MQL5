# Implementasi v16 (2026-12-29)

Marker di `MultiRuleAutoTrader.mq5`: `// audit-v16:`

## Fitur
- Persist **v16**: `enable_trail_be`, `enable_trail_sltp`, `continuation_no_be`, `enable_standalone_reject_ks`, `detected_trade_tp_target`, push UI flags
- **CONT** OFF / ON / **NoBE** (cycle tombol); default NoBE untuk child Detected saat adopt
- **TRAIL BE** (`BE:ON/OFF`) dan **TRAIL SL/TP** (`SLTP:ON/OFF`) terpisah di tab EXIT
- **REJ:ON/OFF** = rejection kill-switch mandiri (min 1R, bisa saat SLTP off); trail 3-guard KS tetap pakai `InpEnablePostExtendKillSwitch`
- Push **P+O / P-SL / P+TP / P-PT** di baris tab form (persist); input master `InpPushNotify*`
- **OnTradeTransaction**: push SL/TP hit
- **Partial**: `NotifyPushIf`; risiko fallback jika SL broker 0; BE otomatis ±spread jika TP=0 setelah partial
- **SL_MODE_DYNAMIC**: rata-rata pips ATR%+RANGE+(TARGET jika diisi)
- **Detected**: TP pending manual → `detected_trade_tp_target`; penanda komentar `TT:…`; penanda TP visual = titik pending (`detected_anchor_price`)
- **SIG**: string `BDx2` untuk ANY BDx2

## Skrip patch (histori)
`apply_v16_patch.py`, `apply_v16_patch2.py`, `apply_v16_patch3.py` — batch editor; boleh dihapus setelah review.

## Verifikasi
`python3 test_autotrader.py` 28/28, `python3 test_ui_layout.py` 27648 state.
