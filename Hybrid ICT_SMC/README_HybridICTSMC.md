# Hybrid ICT/SMC Grid-Hedge EA (V2)

**Panduan lengkap:** lihat [`HybridICTSMC_user_manual.md`](HybridICTSMC_user_manual.md) (instalasi, dasbor, siklus trading, persistensi, FAQ).

## File utama
- `HybridICTSMC_GridHedge.mq5` — EA untuk MetaTrader 5 (akun **Hedging**).
- `MQL5/Include/HybridSMC_PrdZones.mqh` — mesin pemetaan zona ICT/SMC **baku PRD** (flag `prd_valid`, BPR, BB sweep, dan gate parameter). Dipakai juga oleh `StopReverse_ExpV2.mq5`.

## Cara pakai
1. Salin folder `Hybrid ICT_SMC` ke `MQL5/Experts/` (atau compile dari path repo ini).
2. Compile di MetaEditor, attach ke chart M1 (simbol target).
3. Pastikan `InpMagicNumber` unik per instance EA.

## Dashboard (chart)
Menampilkan:
- **Nama akun** dan **Login ID**
- **Equity** dan **Balance** (real-time)
- **Trades** + **Winrate** per posisi tertutup
- **Basket Winrate** per siklus (semua posisi EA di simbol tertutup)
- **Grid** (lifetime order layer `HGS|G*`, plus layer aktif) dan **Hedge** (`HGS|H`, terpisah)
- **Balance Gain**: net dari baseline + max balance run-up (kebalikan drawdown saldo)
- **Drawdown**: max equity DD, max balance DD, DD equity saat ini
- **File persistensi** (path penuh saat live/demo)

## Persistensi
- File: `HICTSMC_<login>_<magic>_<server>.bin`
- Lokasi: `<TERMINAL_DATA_PATH>\MQL5\Files\`
- Tetap ada setelah restart MT5 atau re-attach EA.
- **Strategy Tester**: persistensi **OFF** (tidak baca/tulis file live).
- Rename/hapus file manual → statistik reset, file baru dibuat saat attach.

## Definisi metrik
| Metrik | Arti |
|--------|------|
| Trade | Satu posisi tertutup penuh (net = profit+swap+commission+fee) |
| Winrate trade | Win / total trades |
| Siklus / Basket | Dari pembukaan posisi EA pertama hingga semua posisi EA di simbol tertutup |
| Winrate basket | Win basket / total basket |
| Grid count | Order entry dengan tag `HGS|G<layer>` (bukan initial `I0`, bukan hedge) |
| Hedge count | Order entry `HGS|H` |

## Pengujian lokal (tanpa MetaEditor)
```bash
python3 test_hybrid_ict_smc.py
```

## Garapan kode

- `HybridICTSMC_GridHedge.mq5` adalah **satu-satunya sumber EA** (self-contained; tidak ada fragmen build terpisah).
- Jika mengedit EA, langsung edit `.mq5`, lalu jalankan `python3 test_hybrid_ict_smc.py`.

## Backtest
Gunakan Strategy Tester, mode hedging, Every Tick Based on Real Ticks. Kompilasi dan backtest dilakukan di mesin MT5 Anda.
