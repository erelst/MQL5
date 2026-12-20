# Panduan Pengguna Hybrid ICT/SMC Grid-Hedge (User Manual)

**Hybrid ICT/SMC Grid-Hedge EA** (`HybridICTSMC_GridHedge.mq5`) membantu Anda menangkap reaksi harga di zona institusional ICT/SMC, menambah layer grid secara terukur saat harga bergerak melawan sementara, melindung nilai dengan hedge dinamis, lalu mengunci profit basket dalam satu gerakan penutupan. Semua itu tanpa Anda harus menghitung ulang statistik akun setiap kali terminal dimatikan.

Dokumen ini menjelaskan cara pasang EA di MetaTrader 5, arti setiap baris dasbor, alur siklus trading, file statistik yang tersimpan, serta cara menyesuaikan parameter tanpa menebak-nebak.

---

## Untuk siapa EA ini?

EA ini cocok jika Anda:

- Sudah memahami konsep **grid** dan **hedging** (bukan martingale sembarangan tanpa batas).
- Ingin entri awal didasarkan **zona ICT/SMC dan price action M1**, bukan indikator osilator seperti RSI.
- Butuh **satu kartu statistik** di chart: equity, winrate per posisi, winrate per siklus basket, jumlah grid/hedge, peningkatan saldo, dan drawdown yang **tetap ada** setelah restart MT5 atau re-attach EA.

EA ini **bukan** janji profit tetap. Pasar trending kuat satu arah tetap bisa membebani margin. Gunakan akun demo dulu dan sesuaikan ukuran lot dengan ekuitas Anda.

---

## 1. Persiapan, instalasi, dan syarat akun

### 1.1 File yang Anda perlukan

| File | Peran |
|------|--------|
| `Hybrid ICT_SMC/HybridICTSMC_GridHedge.mq5` | Expert Advisor utama |
| `MQL5/Include/HybridSMC_PrdZones.mqh` | Mesin zona ICT/SMC baku (wajib ada saat compile) |

### 1.2 Cara memasang

1. Salin folder **`Hybrid ICT_SMC`** ke `MQL5/Experts/` terminal Anda.
2. Salin **`HybridSMC_PrdZones.mqh`** ke `MQL5/Include/` (jika belum ada).
3. Buka **MetaEditor**, compile `HybridICTSMC_GridHedge.mq5` (harus **0 error**).
4. Di MT5: aktifkan **Algo Trading**, attach EA ke **chart simbol target** (disarankan **M1**; pemetaan zona memakai **M5** sesuai input).
5. Isi **`InpMagicNumber`** unik jika Anda menjalankan beberapa instance EA di akun yang sama.

### 1.3 Syarat akun Hedging

EA dirancang untuk akun **Hedging** (`ACCOUNT_MARGIN_MODE_RETAIL_HEDGING`). Grid dan hedge membuka posisi buy dan sell terpisah pada simbol yang sama. Pada akun **Netting**, perilaku bisa tidak sesuai desain. Saat attach, periksa tab **Experts**: jika ada peringatan hedging, pertimbangkan akun demo hedging untuk uji coba.

### 1.4 Satu chart, satu simbol

Statistik dan basket dihitung untuk **simbol chart** tempat EA dipasang dan **Magic Number** yang Anda set. Order manual atau EA lain tidak ikut masuk basket kecuali magic dan simbolnya sama.

---

## 2. Dasbor di chart: apa yang Anda lihat

Setelah EA aktif, panel **HYBRID ICT/SMC GRID-HEDGE V2** muncul di kiri atas chart. Baris-baris ini diperbarui setiap detik (timer) dan saat tick:

| Baris dasbor | Arti untuk Anda |
|--------------|------------------|
| **Account** | Nama akun dan **Login ID** dari server broker |
| **Equity / Balance** | Ekuitas dan saldo real-time (mata uang akun) |
| **Trades / Winrate** | Jumlah **posisi tertutup penuh** (W/L/BE) dan winrate per posisi |
| **Basket Winrate** | Jumlah **siklus basket** selesai dan winrate per siklus (semua posisi EA di simbol tertutup) |
| **Grid / Hedge** | Total order grid seumur hidup EA + layer grid aktif; total hedge + hedge aktif |
| **Balance Gain** | Kenaikan saldo net dari **baseline** saat pertama kali file stat dibuat, plus **max run-up** saldo (puncak pemulihan dari trough) |
| **Drawdown** | Max drawdown ekuitas, max drawdown saldo, dan DD ekuitas **saat ini** |
| **Basket PnL / Trail** | Floating PnL basket (profit+swap+komisi), status trailing ON/OFF, dan **trailing floor** |
| **Status** | `ACTIVE` atau `PAUSED` (misalnya setelah hard equity stop) |
| **File persistensi** | Path penuh file statistik (hanya live/demo; lihat bagian 7) |

**Mengapa dua winrate?** Winrate **trade** menjawab: "posisi individual saya menang berapa persen?" Winrate **basket** menjawab: "siklus grid+hedge saya sebagai paket menutup di atas atau di bawah nol?" Satu basket close bisa menutup banyak posisi sekaligus, jadi angka keduanya sengaja dipisah.

---

## 3. Alur kerja: dari zona SMC sampai basket tutup

Gambaran singkat satu siklus:

```
[Tidak ada posisi EA di simbol]
        ↓
Harga di zona M5 valid (prd_valid) + konfirmasi PA M1
        ↓
Initial entry (tag HGS|I0) → siklus basket dimulai
        ↓
Harga bergerak melawan? → layer grid (HGS|G1, G2, …)
        ↓
Layer / floating loss berat? → hedge (HGS|H)
        ↓
Net basket profit ≥ target / trailing aktif?
        ↓
Tutup semua posisi EA di simbol → statistik basket & trade terupdate
```

### 3.1 Zona institusional (M5, gate baku)

EA memetakan zona lewat modul **`HybridSMC_PrdZones.mqh`**. Hanya zona dengan flag **`prd_valid = true`** dan **belum termitigasi** yang boleh memicu **initial entry**.

Jenis zona yang didukung (katalog kode):

| Kode | Jenis | Intuisi singkat |
|------|--------|------------------|
| OB | Order Block | Candle lawan arah sebelum impuls; OB kuat biasanya ada imbalance/FVG jika `RequireImbalance = true` |
| FVG | Fair Value Gap | Gap 3-candle, minimal `MinFVGPoints` |
| RBR / DBD / DBR / RBD | Supply–Demand pola | Base sempit + impuls; reversal (DBR/RBD) butuh konteks sweep/MSS sesuai aturan PRD |
| BB | Breaker Block | OB gagal setelah **liquidity sweep** + displacement |
| BPR | Balanced Price Range | Overlap dua FVG berlawanan (opsi `EnableBPR`) |
| MB, RB, PB, LV, BSL/SSL, IFVG | Lanjutan PRD | Gate terukur di kode; tidak semua broker/chart akan memunculkan semua tipe setiap hari |

**Parameter yang mengatur ketegasan filter zona:**

- `InpMinFVGPoints` — celah terlalu kecil diabaikan.
- `InpMaxBaseCandles` — base RBR/DBD tidak boleh "membengkak".
- `InpRequireImbalance` — OB dan S&D tanpa FVG di belakang impuls bisa ditolak.
- `InpImpulseAtrMult` — body impuls minimal relatif ATR.
- `InpMinRejectionWickPct` — ketajaman rejection wick (RB).
- `InpPropulsionOBFillPct` — batas isian OB untuk Propulsion.
- `InpEnableBPR` — aktif/nonaktif deteksi BPR.

Semakin ketat parameternya, **semakin sedikit** entri awal, tetapi biasanya **lebih selektif**.

### 3.2 Initial entry (M1, price action)

Ketika **tidak ada posisi EA** di simbol, spread (poin + rasio ATR), sesi, dan filter pasar (ADX counter-trend, volatilitas ATR, margin) lolos:

1. Harga (mid bid/ask) berada di dalam zona M5 **`prd_valid`** searah rencana (bull zone untuk buy, bear untuk sell).
2. Muncul konfirmasi di **M1**, salah satu: engulfing kuat, pola hammer/shooting star, atau logika bearish/bullish engulfing sesuai kode EA.
3. EA membuka pasar dengan komentar **`HGS|I0`** (initial). Lot mengikuti `InpInitialLot` dan layer 1.

**Mode arah grid** (`InpGridDirMode`):

- **Two-Way** — buy dan sell bisa dari zona masing-masing (tidak bersamaan jika sudah ada basket aktif).
- **Buy Only / Sell Only** — hanya satu arah yang diizinkan.

### 3.3 Mesin grid

Setelah ada posisi awal, EA menambah layer bila harga berjalan **cukup jauh** dari open terakhir pada arah yang sama:

- **Jarak:** `InpGridStepMode` FIXED (`InpBaseGridStepPoints`) atau DYNAMIC ATR (`InpATR_Multiplier`, `InpAssetStepMultiplier`), dengan perlebaran bertahap `InpGridStepExpansion` per layer.
- **Lot:** `InpInitialLot` × `InpLotMultiplier`^(layer−1), dibatasi `InpMaxLotPerOrder`.
- **Batas layer:** `InpMaxGridOrders` per arah.
- **Tag order:** `HGS|G1`, `HGS|G2`, … (hanya tag **G** yang masuk hitungan **grid** di statistik).

Grid **bukan** jaminan harga akan balik. Fungsinya memberi ruang recovery dengan jarak dan lot yang Anda konfigurasi sebelumnya.

### 3.4 Dynamic hedging

Jika `InpEnableHedging = true`, hedge bisa muncul ketika:

- Jumlah layer grid aktif ≥ `InpHedgeTriggerLayer`, **atau**
- Kerugian floating relatif saldo ≥ `InpHedgeEquityLossPct` (persen).

Volume hedge kira-kira **`InpHedgeRatioPercent`** dari **net exposure** (selisih volume buy vs sell). Komentar order: **`HGS|H`**. Hedge dihitung terpisah dari grid di dasbor.

`InpHedgeTrailingPoints` tercantum di input untuk pengembangan trailing hedge, fitur unwind/trim lanjutan mengikuti versi EA Anda.

### 3.5 Keluar basket: TP dan trailing profit

EA menjumlah **Profit + Swap + Commission** seluruh posisi magic yang sama di simbol chart = **floating basket net**.

| Pengaturan | Perilaku |
|------------|----------|
| `InpBasketTP_Money` | Target profit nominal basket |
| `InpTrailingProfit_Enabled = false` | Saat net ≥ basket TP, EA menutup semua posisi |
| `InpTrailingProfit_Enabled = true` (default) | Setelah net ≥ `InpTrailingProfit_StartMoney`, trailing aktif: rekor profit basket naik, **floor** = puncak − `InpTrailingProfit_StepMoney`. Jika net menyentuh floor, **tutup semua** |

Di dasbor, baris **Basket PnL / Trail** menunjukkan floating, ON/OFF trailing, dan nilai floor.

### 3.6 Proteksi risiko

- **`InpMaxEquityDD_Percent`** — jika drawdown ekuitas dari saldo melebihi ambang, EA menutup basket dan bisa menandai status **PAUSED**.
- **`InpMinMarginLevel`** — entry baru ditolak jika margin level di bawah ambang.
- **`InpMaxSpreadPoints`** — spread terlalu lebar, entry/layer baru ditahan.
- **`InpTradeSessionStart` / `InpTradeSessionEnd`** — jam server; di luar jendela, initial entry tidak dibuka.
- **`InpMaxADX_Filter`** — ADX M5 terlalu tinggi, entry baru ditahan (kurangi grid melawan tren kuat).
- **`InpDailyLossLimitMoney`** — isi `0` untuk nonaktif; jika diisi, batasi kerugian harian sesuai implementasi versi Anda.

Selalu uji nilai ini di demo sebelum menaikkan lot di akun riil.

---

## 4. Statistik yang tersimpan dan cara membacanya

### 4.1 Definisi resmi

| Istilah | Definisi |
|---------|-----------|
| **Trade** | Satu **posisi** ditutup penuh. Net = profit + swap + commission + fee |
| **Win / Loss / BE trade** | Net > 0 / < 0 / ≈ 0 |
| **Winrate trade** | Menang / total trade |
| **Basket (siklus)** | Dimulai saat posisi EA pertama dibuka di simbol, berakhir saat **semua** posisi EA di simbol tertutup |
| **Winrate basket** | Basket dengan net siklus > 0 / total basket |
| **Grid (counter)** | Hanya entry dengan tag **`HGS|G*`** (bukan `I0`, bukan `H`) |
| **Hedge (counter)** | Entry dengan tag **`HGS|H`** |
| **Baseline balance** | Saldo saat file statistik **pertama kali** dibuat untuk kombinasi login + magic + server |
| **Balance gain (net)** | Saldo sekarang − baseline |
| **Max balance run-up** | Kenaikan saldo terbesar dari trough ke puncak sejak baseline (disimpan di file) |
| **Max equity DD** | Penurunan ekuitas terdalam dari puncak ekuitas tercatat |

### 4.2 Komentar order (untuk audit di tab Trade)

Semua order EA diawali **`HGS|`**:

| Tag | Makna |
|-----|--------|
| `HGS|I0` | Initial entry |
| `HGS|G1` … `HGS|Gn` | Layer grid ke-n |
| `HGS|H` | Hedge |

Berguna saat Anda membandingkan angka dasbor dengan history MT5.

---

## 5. Referensi parameter input

Nama di MT5 memakai prefix **`Inp`** (contoh: `InpMagicNumber`).

### General & filter

| Parameter | Default | Gunakan untuk |
|-----------|---------|----------------|
| `InpMagicNumber` | 20261217 | ID unik order EA |
| `InpSlippage` | 30 | Deviasi maksimum (points) |
| `InpMaxSpreadPoints` | 50 | Batas spread (poin); XAU ECN ~30–50; plus `InpMaxSpreadATR_Ratio` |
| `InpTradeSessionStart` / `End` | 01:00 / 22:00 | Jam server untuk buka siklus baru |
| `InpMaxADX_Filter` | 30.0 | Batas ADX M5 |

### ICT/SMC zones

| Parameter | Default | Gunakan untuk |
|-----------|---------|----------------|
| `InpZoneTimeframe` | M5 | Timeframe pemetaan zona |
| `InpMinFVGPoints` | 30 | Ukuran minimal FVG/BPR |
| `InpMaxBaseCandles` | 4 | Lebar base S&D |
| `InpRequireImbalance` | true | Wajibkan FVG di belakang OB/S&D |
| `InpATRPeriod` | 14 | ATR untuk SMC dan grid dinamis |
| `InpSMCHistoryBars` | 1500 | Lookback struktur |
| `InpSMCIdmAtrMult` | 1.00 | Filter IDM (struktur internal ExpV2) |
| `InpSMCIdmRequirePivot` / `NoInsideBar` | true | Ketegasan IDM |
| `InpSMCEngineMode` | Incremental | Full vs incremental rebuild cache |
| `InpBodyRatioMult` | 1.0 | Engulfing M1 |
| `InpMinRejectionWickPct` | 55.0 | Rejection block |
| `InpImpulseAtrMult` | 0.60 | Impuls minimal |
| `InpEnableBPR` | true | Deteksi BPR |
| `InpPropulsionOBFillPct` | 50.0 | Propulsion block |

### Grid

| Parameter | Default | Gunakan untuk |
|-----------|---------|----------------|
| `InpGridDirMode` | Two-Way | Arah yang diizinkan |
| `InpGridStepMode` | Dynamic ATR | Jarak antar layer |
| `InpBaseGridStepPoints` | 80 | Step fixed (points) |
| `InpATR_Multiplier` | 1.5 | Pengali ATR untuk step |
| `InpAssetStepMultiplier` | 1.0 | Skala per aset |
| `InpGridStepExpansion` | 1.15 | Perlebaran jarak per layer |
| `InpInitialLot` | 0.01 | Lot layer pertama |
| `InpLotMultiplier` | 1.3 | Pengali lot per layer |
| `InpMaxGridOrders` | 10 | Maks layer per arah |
| `InpMaxLotPerOrder` | 5.0 | Plafon lot per order |

### Hedge

| Parameter | Default | Gunakan untuk |
|-----------|---------|----------------|
| `InpEnableHedging` | true | On/off modul hedge |
| `InpHedgeTriggerLayer` | 5 | Layer grid pemicu hedge |
| `InpHedgeRatioPercent` | 80.0 | % net exposure di-hedge |
| `InpHedgeTrailingPoints` | 50 | Trailing hedge (points) |
| `InpHedgeEquityLossPct` | 2.0 | Pemicu hedge dari DD ekuitas |

### Risk & exit

| Parameter | Default | Gunakan untuk |
|-----------|---------|----------------|
| `InpBasketTP_Money` | 5.0 | Target profit basket |
| `InpTrailingProfit_Enabled` | true | Trailing profit basket |
| `InpTrailingProfit_StartMoney` | 5.0 | Aktivasi trailing |
| `InpTrailingProfit_StepMoney` | 2.0 | Jarak floor dari puncak |
| `InpMaxEquityDD_Percent` | 15.0 | Hard stop ekuitas |
| `InpMinMarginLevel` | 500.0 | Batas margin level entry |
| `InpMaxATRRatio_Filter` | 2.2 | Filter volatilitas (PRD) |
| `InpMaxSpreadATR_Ratio` | 0.15 | Spread vs ATR |
| `InpMaxMarginUsagePercent` | 20.0 | Plafon penggunaan margin |
| `InpMinMarginLevel_Index` / `Crypto` | 800 / 1000 | Margin indeks/kripto |
| `InpDailyLossLimitMoney` | 0 | Batas rugi harian (0=off) |

---

## 6. Senario praktis: mengatur EA tanpa tebak-tebakan

### Senario A: "Saya ingin sedikit entri, tapi rapi"

- Naikkan `InpMinFVGPoints` sedikit untuk simbol Anda.
- Biarkan `InpRequireImbalance = true`.
- Pertimbangkan `InpGridDirMode` **Buy Only** atau **Sell Only** jika Anda punya bias sesi.

### Senario B: "Grid terlalu cepat menumpuk"

- Naikkan `InpBaseGridStepPoints` atau `InpATR_Multiplier`.
- Naikkan `InpGridStepExpansion` (misalnya 1.2) agar layer belakang lebih renggang.
- Turunkan `InpMaxGridOrders` atau `InpLotMultiplier`.

### Senario C: "Drawdown basket mengganggu tidur"

- Turunkan `InpMaxGridOrders` dan **turunkan** `InpHedgeTriggerLayer` (misalnya dari 5 ke 3) agar hedge aktif lebih awal.
- Set `InpTrailingProfit_StepMoney` lebih kecil agar profit lebih cepat dikunci (dengan trade-off potensi upside).
- Pastikan `InpMaxEquityDD_Percent` realistis untuk ukuran akun Anda.

### Senario D: "Saya ganti akun demo ke live"

Statistik **terpisah per login + server + magic**. Akun baru = file baru = baseline saldo baru. Ini normal, bukan bug.

---

## 7. File persistensi statistik

### Lokasi dan nama

- **Nama file:** `HICTSMC_<login>_<magic>_<server>.bin`
- **Folder:** `<TERMINAL_DATA_PATH>\MQL5\Files\`
- Path lengkap ditampilkan di baris **File persistensi** pada dasbor (live/demo).

Saat **OnInit**, EA juga mencetak path ke tab **Experts** agar Anda bisa menyalinnya.

### Kapan statistik bertahan

| Kejadian | Statistik |
|----------|-----------|
| Re-attach EA di chart yang sama | Tetap |
| Restart terminal MT5 | Tetap |
| Ganti timeframe chart (EA tetap simbol sama) | Tetap |
| Strategy Tester | **Tidak** menulis/ membaca file live; dasbor: `STRATEGY TESTER: persistensi OFF` |
| Rename atau hapus file `.bin` manual | Reset ke nol; file baru dibuat |
| Magic atau akun berbeda | File terpisah |

### Replay transaksi

Jika terminal mati saat ada deal baru, EA bisa **menyusul** deal setelah ticket terakhir yang tersimpan, **hanya** jika file statistik lama berhasil dimuat. File baru tidak mengimpor history lama secara otomatis.

---

## 8. Strategy Tester dan validasi

1. Mode akun: **Hedging**.
2. Model tick: **Every tick based on real ticks** (disarankan PRD).
3. Timeframe chart: **M1**, symbol sesuai target.
4. Ingat: angka **Trades / Basket / Grid** di tester **tidak** menimpa statistik live.

Untuk pemeriksaan struktur kode tanpa MetaEditor di mesin dev:

```bash
python3 test_hybrid_ict_smc.py
```

(jalankan dari folder `Hybrid ICT_SMC`).

---

## 9. FAQ singkat

**Mengapa tidak ada initial entry padahal saya lihat OB di chart manual?**  
OB di chart mata bisa belum lolos gate PRD (`prd_valid`), sudah termitigasi, spread/sesi/ADX memblokir, atau konfirmasi M1 belum muncul.

**Mengapa grid counter naik tapi posisi aktif sedikit?**  
Counter menghitung **seumur hidup** file statistik; baris "aktif" hanya layer terbuka sekarang.

**Bisahkah saya trading manual di simbol yang sama?**  
Bisa, tetapi order tanpa magic EA tidak masuk basket EA. Hindari campur magic yang sama.

**Apakah BPR dan BB selalu terlihat di chart?**  
EA tidak menggambar semua zona di chart secara visual (fokus logika entry). Untuk visualisasi penuh, pertimbangkan indikator SMC terpisah di repo Anda.

**Di mana log error?**  
Tab **Experts** dan **Journal** di MT5. Cari prefix `[HICTSMC]`.

---

## 10. Peringatan risiko

Trading ber-margin dan strategi grid–hedge dapat menghasilkan **kerugian melebihi deposit** jika leverage, lot, dan layer tidak dikendalikan. Parameter default di manual ini adalah **titik mulai uji demo**, bukan rekomendasi ukuran posisi untuk akun Anda.

Uji di demo, pantau **margin level** saat layer dan hedge aktif, dan jangan menaikkan `InpLotMultiplier` atau `InpMaxGridOrders` hanya karena satu backtest menguntungkan.

---

## Lampiran: dokumen terkait

| Dokumen | Isi |
|---------|-----|
| `README_HybridICTSMC.md` | Ringkasan teknis cepat |
| `PRD Rancangan Expert Advisor MQL5 Grid Hedging (V2).md` | Spesifikasi produk lengkap |
| `HybridSMC_PrdZones.mqh` | Detail gate zona SMC |

*Versi manual ini sesuai EA Hybrid ICT/SMC Grid-Hedge V2 dengan mesin zona PRD (`prd_valid`, BPR, BB sweep).*
