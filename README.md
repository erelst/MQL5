# MQL5 Cyberpunk Neon Expert Advisors & Trade Manager

Koleksi EA dan indikator MQL5 untuk trader yang ingin **aturan jelas di chart**, eksekusi reversal atau SMC, trailing otomatis, dan state yang **tetap ada setelah restart** terminal. UI bernuansa cyberpunk neon adalah lapisan di atas mesin yang sama: multi-rule, filter tick realtime, EWMA trail, dan file biner per akun.

**Mulai dari sini (panduan pengguna):**

| Produk | User manual |
|--------|-------------|
| MultiRule Auto Trader | [`multirule_user_manual.md`](multirule_user_manual.md) · fitur: [`MultiRuleFeature.md`](MultiRuleAutoTrader/MultiRuleFeature.md) |
| Trade Manager & Radar | [`TradeManagerReversalRadar/README.md`](TradeManagerReversalRadar/README.md) |
| Stop-Reverse Base | [`StopReverse/StopReverse_base_user_manual.md`](StopReverse/StopReverse_base_user_manual.md) |
| Stop-Reverse v1 | [`StopReverse/StopReverse_v1_user_manual.md`](StopReverse/StopReverse_v1_user_manual.md) |
| Stop-Reverse ExpV2 | [`StopReverse/StopReverse_ExpV2_user_manual.md`](StopReverse/StopReverse_ExpV2_user_manual.md) |
| Hybrid ICT/SMC Grid-Hedge | [`Hybrid ICT_SMC/HybridICTSMC_user_manual.md`](Hybrid%20ICT_SMC/HybridICTSMC_user_manual.md) |
 | **ThrustGrid EA (greenfield)** | [`ThrustGrid_EA/README.md`](ThrustGrid_EA/README.md) — [`Intensi.md`](ThrustGrid_EA/Intensi.md), [`PRD.md`](ThrustGrid_EA/PRD.md) |
| SMC + POI Indicator | [`SMC_POI_Indicator/README.md`](SMC_POI_Indicator/README.md) |

Spesifikasi teknis: `RANCANGAN_*.md`, `PRD`, dan `DifferenceBetweenVersion.md`.

---

## 1. MultiRule Auto Trader (`MultiRuleAutoTrader.mq5`)

EA otomatis multi-aturan (*Multi-Rule List*) untuk eksekusi posisi berdasarkan pola breakout dan filter tingkat lanjut.

### Fitur Utama:
- **Multi-Rule Management**: Menambah, mengedit, menghapus, dan mengaktifkan/mempaus (*active/paused*) banyak rule sekaligus.
- **Paging Dinamis**: Tombol navigasi `PREV` / `NEXT` otomatis muncul saat rule melebihi kapasitas tampilan per halaman (5 rule).
- **Direction Filter**: Mendukung `BUY & SELL`, `BUY ONLY`, dan `SELL ONLY` dengan pembersihan label sisi harga yang tidak relevan secara otomatis.
- **Flexible Price Bounds**: Filter harga kustom menggunakan operator (`<`, `>`, `<=`, `>=`), rentang `Min-Max` cth: `4040-4078`, atau `ALL`/`BEBAS`. Urutan rentang **bebas dibolak-balik**: `4078-4040` sama artinya dengan `4040-4078`. Batasnya inklusif (kedua ujung ikut lolos).
- **Max Orders & Auto-Pause**: Batasan jumlah open order per rule (cth: `1x PAUSE`), di mana rule otomatis berpindah status menjadi `PAUSED` dan memperbarui tampilan secara real-time setelah target tercapai.
- **Entry Multiplier (`MULT`)**: Memungkinkan pembukaan beberapa posisi sekaligus per sinyal (cth: `3x` open order serentak).
- **Entry Delay & Confirmation**: 
  - **Mode Detik (`Seconds`)**: Syarat harus bertahan terus-menerus tanpa terputus selama $N$ detik (default: 5 detik, 0 = instan). Jika terputus sekejap, timer direset dari awal. Kolom `SEC:` hanya muncul di mode ini.
  - **Mode Close Candle (`TF Close`)**: Sinyal divalidasi pada candle yang **baru saja tertutup** (bar index 1). Mode ini sengaja melewati pemeriksaan candle berjalan, karena candle yang belum tutup bisa berubah bentuk sampai detik terakhir. **Close yang dipakai mengikuti TF sinyalnya**: sinyal M1 divalidasi dengan close M1, sinyal M5 dengan close M5. Kolom `SEC:` disembunyikan di mode ini.
- **Ergonomi UI & Box Preview Terkategori**: Tata letak form mengikuti prinsip *Risk First, Target Second* (Row C: Stop Loss di atas Row D: Take Profit) dengan terminal preview 4 kategori bold kontras tinggi.
- **Auto Trail SL & TP Engine (EWMA True Range)**: Menggeser Stop Loss ke Break-Even (disesuaikan dengan spread), pemicu Proximity vs Profit, TP Extension berbasis Relative Volatility, penguncian bertingkat Batu Loncatan 50% (Halfway Stepping Stone) dan SL Lock penuh ke target sebelumnya, guardrail BE permanen pada re-attach ("sudah ya sudah"), serta penanganan pergeseran manual SL ke zona rugi dengan jeda 15 detik.
- **Notifikasi Cerdas & Order Comment Adaptif**: Push notification mobile menyertakan alasan teknis spesifik (`Reason: ...`), identifikasi tier order (`(BUY Tier X/Y)`), serta komentar order broker yang ringkas adaptif (`<= 31 char`, cth: `R1 ENG SL:ATR(30p) TP:2.0(60p)`) bebas redundansi.
- **Persistent State Storage**: Menyimpan seluruh konfigurasi rule ke file biner per akun secara aman.

---

## 2. Trade Manager & Reversal Radar (`TradeManagerReversalRadar.mq5`)

Dashboard manajemen posisi terbuka dan pemantau multi-symbol real-time.

### Fitur Utama:
- **Order Manager Tab**: Pilih posisi/order secara selektif atau massal (`SELECT ALL`, `CLEAR`), atur SL/TP massal, Auto Break-Even (BE), dan Auto Trail EWMA TR dengan sistem Batu Loncatan 50%, proteksi anti-spam re-attach, dan jeda pergeseran SL manual.
- **Reversal Radar Tab**: Pantau berbagai simbol dan timeframe secara simultan dengan deteksi *Strong Engulfing*, *Strong Hammer & Shooting Star*, serta *Stochastic + Heikin Ashi* real-time.
- **Mode Sinyal Fleksibel**: Mendukung `ANY (OR)` dan `COMBO (AND)` dengan toleransi filter delay (`% TF Progress` vs `TF Close`).
- **Pagination Dinamis**: Navigasi halaman otomatis untuk daftar posisi dan watchlist radar.
- **Persistensi State Tangguh**: Menyimpan watchlist radar, filter, dan konfigurasi Auto-BE secara permanen dalam format biner.

---

## 3. Seri Stop-Reverse EA (`StopReverse/`)

- **`StopReverse_base.mq5`**: Versi dasar Stop-Reverse (Martingale, Split Primary/Runner, `BST ALL`).
- **`StopReverse_v1.mq5`**: Penyatuan Exp/ExpP (Multi-Rule, `TRAIL TP` RelVol 80%, Smart Re-Entry V1, per-signal pause).
- **`StopReverse_ExpV2.mq5`**: Versi terbaru — Multi-Rule independen di simbol sama, Dual-Layer SMC+POI (`IDM 1.0x ATR + Pivot + NoInsideBar`, `55%` Fibo Disc/Prem, & Anti-Chop Guards), sinyal High-Impact News (MQL5 Calendar), `BST ALL` default dengan **3-Sensor Otomatis** (`Trade Delta`, `Δ(Ask+Bid)` MQL5 Book, Auto-DOM Bursa), Dynamic Post-Fill Stop SL/TP, BE Netral terpisah, & Realtime Trail TP (gate 80%).
- Panduan perbedaan lengkap: [`StopReverse/DifferenceBetweenVersion.md`](StopReverse/DifferenceBetweenVersion.md).

---

## 4. Indikator SMC + POI Pro (`SMC_POI_Indicator/`)

- **`SMC_POI_Indicator.mq5`**: Indikator MT5 Dual-Layer External + Internal (IDM-Coupled parity 1:1 dengan `StopReverse_ExpV2.mq5`), lengkap dengan **Auto Pro Chart Theme** (`THEME_TV_DARK` / `OBSIDIAN` / `LIGHT_PRO`), HUD Card status real-time, 5 buffer `DRAW_NONE`, dan visualisasi 8 kategori POI (fresh & termitigasi).

---

## 5. Hybrid ICT/SMC Grid-Hedge (`Hybrid ICT_SMC/`)

- **`HybridICTSMC_GridHedge.mq5`**: Grid + hedge dinamis dengan entry zona **SMC PRD baku** (`HybridSMC_PrdZones.mqh`), basket TP, trailing profit ekuitas, dan **dasbor statistik persisten** (trade/basket winrate, grid, gain, drawdown) per akun.
- **`HybridICTSMC_user_manual.md`**: Panduan pengguna utama.

---

## Struktur Repository

```
README.md                          (file ini)
DUAL_TIMEFRAME.md                  (dokumen lintas-EA: ATR base TF & duel M5/M1)
RANCANGAN_MULTIRULE_V3.md          (arsitektur & spesifikasi teknis lengkap MultiRuleAutoTrader v3)
RANCANGAN_RADAR_V2.md              (arsitektur & spesifikasi teknis lengkap TradeManagerReversalRadar v2)
test_autotrader.py                 (unit test suite validasi logika entry, trailing, dan UI)
test_ui_layout.py                  (harness statis tata letak form UI MultiRuleAutoTrader)
test_stopreverse_expv2.py          (unit test suite validasi StopReverse_ExpV2.mq5)
test_smc_poi_indicator.py          (unit test suite parity SMC_POI_Indicator.mq5 vs ExpV2)
.gitignore
MultiRuleAutoTrader/
   MultiRuleAutoTrader.mq5
   README.md
   MultiRuleAutoTrader_preview.html
TradeManagerReversalRadar/
   TradeManagerReversalRadar.mq5
   README.md
   dashboard_preview.html
StopReverse/
   StopReverse_base.mq5 & manual
   StopReverse_v1.mq5 & manual
   StopReverse_ExpV2.mq5 & manual
   DifferenceBetweenVersion.md
   futures.md
SMC_POI_Indicator/
   SMC_POI_Indicator.mq5
   README.md
Hybrid ICT_SMC/
   HybridICTSMC_GridHedge.mq5
   HybridICTSMC_user_manual.md
   README_HybridICTSMC.md
   PRD Rancangan Expert Advisor MQL5 Grid Hedging (V2).md
Include/
   HybridSMC_PrdZones.mqh
```

Satu file `.mq5` hanya ada di folder proyeknya masing-masing.

---

## Panduan Instalasi & Penggunaan
1. Letakkan file `.mq5` ke dalam folder `MQL5\Experts\` di MetaTrader 5 Anda.
2. Compile melalui MetaEditor (F7).
3. Lampirkan pada chart dengan mengaktifkan *Allow Algo Trading*.
4. Nikmati antarmuka dashboard cyberpunk neon interaktif langsung pada chart.
