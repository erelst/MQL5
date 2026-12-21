# Product Requirements Document (PRD) — ThrustGrid EA v1.0 (greenfield)

> **Dokumen ini untuk:** tim dev dan power user. **Intensi & diskusi:** [`Intensi.md`](Intensi.md). **Panduan trader:** `ThrustGrid_user_manual.md` (ikut dibuat bertahap).

## 1. Ringkasan eksekutif

| Item | Nilai |
|------|--------|
| **Nama produk** | ThrustGrid EA — Grid + martingale terkontrol dengan mesin dorongan & zona HTF |
| **Platform** | MetaTrader 5 (Build 4000+), akun **Hedging** wajib |
| **Chart default** | M1 (fase 1), struktur **M15** |
| **Instrumen fase 1** | XAUUSD (kalibrasi); multi-aset fase 2 |
| **Tujuan** | Profit akhir terlepas arah pasar via banyak siklus basket modest, grid + progresi lot terbatas, hold profit saat dorongan sehat, recovery terstruktur saat thesis mati |
| **Non-goals** | Menyalin atau memperbaiki `HybridICTSMC_GridHedge.mq5`; menyentuh EA lain dalam repo |

---

## 2. Arsitektur OnTick (modular, ponytail)

```text
OnTick
  1. Guards        — spread, sesi, margin, daily loss, hard equity
  2. TimeframeMap  — LTF = chart period, HTF = struktur (M1→M15, …)
  3. Scoreboard    — HTF bias, zona valid, thrust LTF, basket health, regime
  4. ZoneEngine    — scan HTF, audit trail per zona
  5. ThrustEngine  — leg + causes + reversal score (LTF + konfirmasi HTF)
  6. CyclePolicy   — satu fungsi keputusan: layer / hold / hedge / trim / close / counter
  7. Execution     — CTrade, basket net, komentar TG|layer|reason
  8. Journal       — reason enum + skor (backtest audit)
```

**Prioritas keputusan (tidak boleh dilanggar urutan):**

1. Hard guards (equity, margin, spread ekstrem)
2. Invalidasi struktur HTF / zona terkait siklus
3. Thrust REVERSING kuat vs exposure
4. Aksi bisnis (layer, exit trailing, recovery)

---

## 3. Spesifikasi fungsional

### 3.1 TimeframeMap

| LTF (chart) | HTF struktur |
|-------------|--------------|
| M1 | M15 |
| M5 | H1 |
| M15 | H4 |
| H1 | D1 |
| M30 | H8 (jika dipakai) |
| H4 | D1 (eksplisit jika chart H4) |

API: `TG_StructureTF(ENUM_TIMEFRAMES ltf) → ENUM_TIMEFRAMES htf`.

Semua zona ICT/SMC untuk bias dan validitas entry **hanya** dari bar HTF tertutup (`copy rates`, index ≥ 1).

### 3.2 ZoneEngine (HTF, kredibilitas trader)

**Tujuan:** zona yang dilabel EA dapat dipertanggungjawabkan pada chart (mengatasi kegagalan Hybrid).

**Tipe zona fase 1 (minimal):** OB, FVG, sweep BSL/SSL + reclaim. Fase 1b: BB, DBR/RBD.

**Gate wajib per tipe** (ringkas):

- **OB:** candle berlawanan arah sebelum impuls; impuls ≥ `ImpulseAtrMult × ATR(HTF)`; BOS/MSS pada leg; FVG/imbalance mengikuti impuls jika `RequireImbalance=true`.
- **FVG:** 3-candle gap bersih, `≥ MinFVGPoints`, belum mitigasi penuh.
- **Sweep:** wick menembus swing HTF, close reclaim; dicatat `sweep_time`, `swing_ref`.

**Output:** `SZone` dengan `valid`, `poi_kind`, `top`, `bottom`, `audit_id`, string log struktur (swing index, bar time impuls).

**Acceptance kredibilitas (manual QA):**

- Sample 20 zona acak dari log backtest: ≥ 85% layak digambar trader sebagai zona SMC tanpa alasan lain.
- Tidak ada OB dari satu candle tanpa impuls berikutnya.

### 3.3 ThrustEngine (LTF chart + bias HTF)

**State:** `IDLE | BUILDING | MATURE | EXHAUSTING | REVERSING`.

**Input per bar LTF baru:** rates LTF, ATR LTF/M5, bias HTF (+1/0/-1), zona terdekat HTF.

**Skor:** `thrust_strength` (0–100), `reversal_score` (0–100), bitmask **penyebab** (`CAUSE_FVG`, `CAUSE_SWEEP`, `CAUSE_BOS`, `CAUSE_ZONE_REACT`, `CAUSE_ATR_SPIKE_AGAINST`).

**Unbroken leg / ITM:** jumlah bar berturut searah leg tanpa retracement melewati threshold (parameter `MinRetraceATR`).

### 3.4 Grid & lot progression

| Parameter | Default fase 1 | Catatan |
|-----------|------------------|--------|
| `InitialLot` | 0.01 atau risk % | |
| `LotMultiplier` | 1.40 | 1.35–1.45 disarankan |
| `MaxGridOrders` | 8 | per sisi siklus |
| `MaxLotPerOrder` | broker-safe | |
| `GridStepMode` | ATR × mult | alternatif fixed points per profil aset |
| `GridStepExpansion` | 1.15 | layer lanjutan |

**Initial entry:** zona HTF valid + konfirmasi PA LTF **atau** thrust BUILDING searah dengan skor ≥ `MinEntryScore` (grid mekanis tanpa zona diperbolehkan hanya jika thrust+regime OK — konfigurasi `AllowMechanicalEntry`).

**Add layer:** step jarak tercapai **AND** CyclePolicy mengizinkan (`REASON_GRID_STEP`, `REASON_ZONE_TAP`, dll.). **Floating rugi bukan veto otomatis.**

### 3.5 Exit — basket modest + trailing sadar dorongan

1. `BasketTP_Money` — target modest (skala ekuitas).
2. Setelah `≥ TrailingStartMoney`, aktif trailing dengan `BaseStepMoney`.
3. **Thrust multiplier:** jika thrust BUILDING/MATURE **searah** basket, `effective_step = BaseStep × ThrustHoldMult` (mis. 2.0–3.0).
4. Jika `reversal_score ≥ ReversalTighten` atau HTF invalidasi, `effective_step = BaseStep` atau close cycle.
5. Tutup kolektif semua posisi magic + simbol; reset state trailing.

### 3.6 CyclePolicy — matriks keputusan

**Input:** `SScoreboard` (guards OK, htf_bias, thesis_alive, thrust_state, reversal_score, net_basket, layers, margin_headroom, grid_step_hit, zone_proximity).

**Output:** `ENUM_CYCLE_ACTION` + `ENUM_REASON_CODE`.

| Aksi | Syarat inti (semua guard harus lolos) |
|------|----------------------------------------|
| `ADD_LAYER` | `grid_step_hit` **dan** (`thesis_alive` **atau** zone tap valid) **dan** `reversal_score < BlockLayerThreshold` |
| `HOLD` | default jika tidak ada trigger lain |
| `HEDGE_PARTIAL` | `reversal_score` menengah, exposure net besar, hedge enabled |
| `TRIM_FAR_LAYER` | hedge profit atau spike against + layer ≥ N |
| `CLOSE_CYCLE` | trailing floor atau TP tanpa trailing atau emergency micro-DD basket |
| `START_COUNTER` | `reversal_score` tinggi + HTF konfirmasi flip; cooldown setelah close |

**Tidak boleh:** `ADD_LAYER` tanpa reason code; `START_COUNTER` hanya karena `net < 0`.

### 3.7 Recovery & hedge

- Hedge default: **off** atau partial 50–70% fase 1; aktif setelah backtest membuktikan recovery.
- Eskalasi: pause layer thesis mati → hedge/trim → counter cycle → hard stop.

### 3.8 Logging & sensitivitas input

Setiap order: komentar `TG|G3|R_ZONE_TAP` (≤ 31 char rule broker).

Journal CSV opsional: `time, action, reason, net, thrust, reversal, htf_bias`.

**Preset wajib uji:** Conservative / Default / Aggressive — harus mengubah min salah satu: frekuensi siklus, avg layer, max DD.

---

## 4. Risk management

| Guard | Default |
|-------|---------|
| `MaxEquityDD_Percent` | 15% |
| `DailyLossLimitPercent` | 4% (pause siklus baru) |
| `MinMarginLevel` | 500% (XAU) |
| `MaxSpreadPoints` / ATR ratio | profil aset |
| `MaxMarginUsagePercent` | 20% |

---

## 5. Struktur file repo

```text
MQL5/
  ThrustGrid_EA/
    ThrustGrid_EA.mq5
    PRD.md
    Intensi.md
    README.md
    test_thrustgrid.py
  Include/ThrustGrid/
    TimeframeMap.mqh
    Types.mqh
    ZoneEngine.mqh      (fase bertahap)
    ThrustEngine.mqh
    CyclePolicy.mqh
    Scoreboard.mqh
```

---

## 6. Fase implementasi

| Fase | Deliverable | Verifikasi |
|------|-------------|------------|
| **0** | Dokumen + kerangka compile | `test_thrustgrid.py`, MetaEditor compile |
| **1** | TimeframeMap, Types, Thrust stub, Policy stub, OnTick guards | unit log TF map |
| **2** | ZoneEngine HTF + audit log | QA sample 20 zona |
| **3** | Grid execution + CyclePolicy wired | tester: reason codes muncul |
| **4** | Trailing thrust + recovery | A/B thrust on/off |
| **5** | XAU kalibrasi + preset sensitivitas | 3 preset beda metrik |

---

## 7. Referensi eksternal (bukan implementasi)

- PRD Hybrid V2 (`Hybrid ICT_SMC/...`) — aturan bisnis zona & basket.
- Diskusi impulse leg / ITM (sesi trading sebelumnya).
- MQL5: `CTrade`, `PositionCloseBy` — validasi via dokumentasi resmi saat implementasi.

---

*Versi PRD: 1.0 — 2026-12-21*
