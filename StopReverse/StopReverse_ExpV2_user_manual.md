# User Manual — Stop-Reverse ExpV2 (`StopReverse_ExpV2.mq5`)

**Stop-Reverse ExpV2** menggabungkan stop-reverse multi-rule, **Dual-Layer SMC+POI** (gate zona baku lewat modul `HybridSMC_PrdZones.mqh`), kalender berita High Impact, orderflow BST, dan trailing TP realtime. Beberapa rule di simbol yang sama bisa jalan paralel tanpa saling memblokir, asalkan parameternya tidak identik.

Panduan ini fokus pada cara **menggunakan** ExpV2 di MT5. Spesifikasi teknis panjang ada di bawah; untuk perbandingan versi lihat [`DifferenceBetweenVersion.md`](DifferenceBetweenVersion.md).

---

## Untuk siapa ExpV2?

- Trader hedging yang ingin **SMC/POI + News** sebagai strategi utama (bukan sekadar filter RSI).
- Yang menjalankan **beberapa rule XAUUSD** (TF/risk berbeda) dalam satu EA.
- Yang mau laporan bulanan dan state siklus Martingale yang survive restart terminal.

Martingale dan hedge salah set tetap berisiko. Uji demo dan baca `MAX LOSS` sebelum live.

---

## Spesifikasi cepat

> **Versi:** 2.00 (`ExpV2`)  
> **File EA:** `StopReverse/StopReverse_ExpV2.mq5`  
> **Magic Number Default:** `883403` *(Terisolasi penuh dari `StopReverse_base.mq5` dan `StopReverse_v1.mq5`)*  
> **Prefix UI / State / Report:** `SREV2_` / `SREV2_Rules_<Account>.bin` (Schema v12) / `SREV2_Report_YYYY-MM.txt`  
> **Prasyarat Akun:** **Hedging Account** *(wajib untuk Multi-Rule di simbol sama, Split Order, dan Stop-Reverse independen)*.

---

## 1. Ringkasan Konsep & Arsitektur ExpV2

`StopReverse_ExpV2` adalah penyempurnaan menyeluruh dari `StopReverse_v1` dengan fokus pada **isolasi penuh antar-rule**, **akurasi eksekusi Stop-Reverse**, **Dual-Layer SMC+POI (IDM-Coupled + Body-Close + Filter Anti-Chop)**, **penambahan sinyal News High Impact**, **Orderflow `BST ALL` dengan Bid+Ask Imbalance standar MQL5 Book**, **Smart Re-Entry pasca-TP paritas V1**, serta **Trailing TP Dinamis Realtime berbasis Tick Burst (`>= 80%` TP1)**.

### Pilar Utama ExpV2:
1. **Abaikan Posisi Manual & EA Lain 100%:** Baik saat `Continuation` **ON** maupun **OFF**, transaksi manual atau EA lain di simbol sama maupun berbeda **tidak pernah memblokir** rule EA ini.
2. **Multi-Rule Independen di Simbol Sama:** Anda bebas menambahkan beberapa rule dengan simbol yang sama (misal 2 atau 3 rule `XAUUSD` dengan TF/strategi/risk berbeda). Setiap rule berjalan 100% mandiri tanpa saling memblokir, asalkan terdapat **minimal 1 perbedaan parameter**.
3. **Strategi Utuh + Shared Confirmation Engine:** Sinyal standalone non-SMC (ENG, HMR/SS, STOCH, HL-BRK) dihapus dari pilihan sinyal utama. `ExpV2` fokus pada **2 Strategi Utama**:
   - **SMC + POI** (dengan perbaikan *Body-Close Invalidation* agar zona POI tidak terhapus sebelum candle konfirmasi muncul), dan
   - **NEWS (High Impact Only)** via **MQL5 Economic Calendar** (dilengkapi auto-cache untuk Strategy Tester).
   - Pola candle **Engulfing**, **Hammer/Shooting Star**, dan **Stochastic** (plus **Heikin Ashi** di mode COMBO) kini menjadi **Shared Confirmation Layer** untuk SMC, News, dan seluruh strategi masa depan (lihat `futures.md`).
4. **Quality Scoring Sebelum Tie-Breaker:** Jika beberapa sinyal atau POI muncul bersamaan, EA menilai **skor kelengkapan syarat** terlebih dahulu sebelum mengurutkan prioritas tie-breaker.
5. **Martingale Siklus (Opsi A) + SL/TP Dinamis Pasca-Eksekusi:** Siklus baru selalu mulai dari **1x (`W0`)** setelah TP, BE Netral, Max Loss reset, atau Continuation runner yang sudah profit. Stop Order kebalikan dipasang tepat di harga SL (**0 buffer**, Bid-to-Bid / Ask-to-Ask) dengan `SL = 0, TP = 0` saat pending, lalu SL & TP langsung diset mengikuti volatilitas terbaru segera setelah tereksekusi. Dilengkapi **Failsafe Market Reverse** tanpa syarat, serta **Opsi A (`start_step = consecutive_losses`)**: bila terjadi kondisi langka di mana Stop Order & Failsafe gagal terbuka sebelum menyentuh `Max Loss`, entri awal berikutnya tetap melanjutkan step Martingale yang tersimpan (`W1+`) agar progresi siklus konsisten.

---

## 2. Isolasi Multi-Rule & Validasi Rule Identik

- Setiap rule diberi `rule_id` unik yang **bersifat tetap (immutable)** — tidak akan bergeser atau tertukar meskipun rule lain dihapus saat posisi sedang berjalan.
- Seluruh pemeriksaan posisi (`CountRuleOpenPositions`, `CountRulePrimaryOpenPositions`, `CountRulePendingStopOrders`, `AreRuleOpenPositionsSLInProfit`, `OnTradeTransaction`, `AdoptOpenEAPositions`) memverifikasi secara ketat `Magic == InpMagicNumber` **DAN** `rule_id` milik rule terkait (memeriksa komentar live maupun deal pembuka via `HistorySelectByPosition`).
- **Rule 1 (`XAUUSD`) vs Rule 2 (`XAUUSD`):** Jika Rule 1 sedang floating loss atau berada di tengah gelombang Martingale, Rule 2 **tetap bebas membuka posisi baru** tanpa terpengaruh status Rule 1.
- **Validasi Duplikasi (`AreRulesIdentical`):** Saat menekan `+ ADD EXP RULE` atau `UPDATE RULE`, EA mengecek apakah ada rule lain yang 100% identik di seluruh parameter. Jika identik, EA menampilkan `[DUPLICATE RULE]` dan menolak; jika ada **minimal 1 perbedaan parameter apapun**, rule langsung diterima.

---

## 3. Pengaturan Risk Sizing (3 Kolom Terpisah) & Format Jurnal

Untuk mencegah kesalahan skala saat mengganti mode risiko di tab **Inputs** MT5, `ExpV2` memisahkan nilai risiko menjadi **3 input independen**:

| Input | Default | Dipakai Saat `InpLotMode` = |
| :--- | :--- | :--- |
| `InpRiskMoney` | `50.0` | `LOT_RISK_MONEY` (Nominal mata uang akun, misal USD/USC) |
| `InpRiskPct` | `0.50` | `LOT_RISK_PCT` (% Balance per SL) |
| `InpFixedLot` | `0.01` | `LOT_FIXED` (Ukuran lot tetap) |

- Di UI Panel, menekan tombol mode Risk otomatis memuat nilai default yang sesuai dari ketiga input tersebut.
- **Format Jurnal & Notifikasi:** Seluruh log pembukaan posisi dan Stop Order EA kini selalu menampilkan mata uang, persentase (jika mode %), pengali Martingale (jika `W1+`), sekaligus ukuran Lot — misalnya:
  - `Risk: 50.00 USD | Lot: 1.25`
  - `Risk: 0.50% (25.00 USD) | Lot: 0.62`
  - `Fixed Lot: 0.01 (Est.Risk: 3.20 USD)`
  - *(Catatan: baris internal mesin Strategy Tester MT5 seperti `market sell 100 BTCUSD.sc` adalah format bawaan MetaTrader 5 yang menampilkan ukuran lot).*

---

## 4. Mode Stop Loss (`ENUM_SL_MODE`) & Current True Range

| Mode SL | Keterangan |
| :--- | :--- |
| **`SL_MODE_ATR_PCT`** *(Default)* | Persentase dari `ATR(14)` strictly pada Rule TF (default `100%`). |
| **`SL_MODE_CURR_TR`** *(Baru)* | Persentase dari **`Max(True Range Bar 0, True Range Bar 1)`** pada Rule TF (default `100%`). Sangat responsif terhadap lonjakan volatilitas candle aktif/News, sekaligus aman dari True Range nyaris 0 di detik awal candle baru. |
| **`SL_MODE_RANGE`** | Jarak SL tetap dalam Smart Pips. |
| **`SL_MODE_TARGET`** | Level harga SL spesifik (dengan safe fallback otomatis bila melanggar `STOPS_LEVEL`). |
| **`SL_MODE_M5_ATR`** *(Baru)* | Persentase dari **`ATR(14)` tetap pada timeframe `M5`** (default `100%`), ideal bila entry di `M1` tetapi ingin napas SL lebih lebar seukuran struktur `M5`. |
| **`SL_MODE_2BAR_RANGE`** *(Baru)* | Persentase dari **`(High[0] - Low[0]) + (High[1] - Low[1])`** (range candle berjalan + 1 candle sebelumnya pada Rule TF, default `100%`). |

---

## 5. Mekanisme Siklus, Martingale, Stop Order Dinamis & BE Netral

### 5.1 Definisi 1 Siklus & Max Loss (Default 3)
- **1 Siklus** dimulai dari **Entri Awal (`W0`, risiko 1x)** dan berakhir saat:
  1. **Profit (TP / Profit Lock Floor)** -> Dihitung **Win Siklus**, risiko reset ke 1x, membuka jalur Profit Re-Entry (jika aktif).
  2. **Max Loss (`InpMaxLoss = 3`)** -> Entri Awal (`W0`) loss -> Stop Order 1 (`W1`, 3x) loss -> Stop Order 2 (`W2`, 9x) loss = **3x loss beruntun** -> Dihitung **1x Loss Siklus**, risiko reset kembali ke 1x, masuk Cooldown / Session Pause (jika mencapai 3x Loss Siklus berturut-turut).
- **Progresi Martingale (Opsi A):** Saat siklus bersih (`consecutive_losses == 0`, misal setelah TP, BE Netral, Max Loss reset, atau detach Continuation saat runner sudah mengunci profit), `ExecuteInitialEntry` membuka **`W0` (1x)** dan eskalasi pengali `InpMartingaleMult` berjalan otomatis pada Stop Order kebalikan (`W1 = mult^1`, `W2 = mult^2`, dst.) maupun **Failsafe Market Reverse**. Jika terjadi kondisi broker ekstrem di mana pending & failsafe gagal terisi saat `0 < consecutive_losses < Max Loss`, nilai `consecutive_losses` dipertahankan sehingga entri awal berikutnya memakai `start_step = consecutive_losses` (`mult ^ start_step`).

### 5.2 Eksekusi Bersamaan SL & Stop Order + SL/TP Dinamis Pasca-Fill
- **Sinkronisasi Spread 0 Buffer:**
  - Posisi **BUY** terkena SL oleh **`Bid`** -> Pending **`SELL_STOP`** dipasang tepat di harga SL BUY (juga dipicu oleh **`Bid`**).
  - Posisi **SELL** terkena SL oleh **`Ask`** -> Pending **`BUY_STOP`** dipasang tepat di harga SL SELL (juga dipicu oleh **`Ask`**).
- **SL & TP Dinamis Pasca-Eksekusi:** Pending Stop Order dikirim dengan **`SL = 0.0` dan `TP = 0.0`**. Estimasi jarak SL terbaru hanya dipakai untuk menghitung ukuran Lot Martingale saat pending dipasang. Segera setelah Stop Order tereksekusi (`DEAL_ENTRY_IN`), EA langsung menghitung dan memasang **SL terbaru** (ATR / Current TR / Range / Target terkini) dan **TP terbaru** (`PositionModify`), lalu langsung memasang Stop Order gelombang berikutnya jika belum menyentuh `Max Loss`.
- **Failsafe Market Reverse Tanpa Syarat:** Jika posisi kena SL tetapi Pending Stop Order gagal terpicu atau terlewat karena gap/slippage/reject broker sementara jumlah loss masih `< Max Loss`, EA otomatis menjalankan `[FAILSAFE REVERSE]` membuka Market Order kebalikan **tanpa syarat apapun** (tidak diblokir Jam Sepi, Burst, Anti-Chop, atau Spread) agar siklus 100% konsisten hingga TP atau Max Loss.

### 5.3 Kategori BE Netral (Terpisah dari SL & TP)
- Posisi yang ditutup oleh SL saat masih berada di **BE Murni (`Open ± Spread`)** (belum dinaikkan oleh BE Guard Floor / Runner Lock):
  - **TIDAK dihitung sebagai SL / Loss** (tidak menambah counter loss, tidak memicu Martingale/Cooldown/Session Pause).
  - **TIDAK dihitung sebagai TP / Win** (tidak memicu Profit Re-Entry).
  - Menghapus Pending Stop, mereset siklus bersih ke risiko 1x, dan dicatat di baris tersendiri (`BE Neutral`) pada laporan bulanan `.txt`.
- Posisi yang ditutup oleh SL yang sudah dikunci jauh di zona profit oleh **BE Guard Floor** atau **Runner Lock Stage 1/2** (`locked_profit_floor == true` dan `net > 0`) tetap dihitung sebagai **Profit / Win (`[PROFIT SL]`)**.

---

## 6. Sinyal Aktif, Perbaikan SMC POI, Ranking Skor & News High Impact

### 6.1 Shared Confirmation Layer
Detektor **Engulfing**, **Hammer / Shooting Star**, dan **Stochastic** dipakai sebagai modul konfirmasi bersama (`EvaluateSharedConfirmations`). Di mode **COMBO**, ditambah konfirmasi **Heikin Ashi** (ukuran lebih kecil dari bar sebelumnya ATAU warna searah).

### 6.2 Arsitektur SMC + POI Dual-Layer (IDM-Coupled) & Pengaman Kualitas
- **Body-Close Invalidation:** Zona Demand (BUY) baru hangus jika **body close menembus di bawah batas bawah zona (`Close < Bottom`)**, dan zona Supply (SELL) baru hangus jika **`Close > Top`** (berlaku untuk External maupun Internal POI).
- **Dual-Layer IDM-Coupled (`InpSMCDualLayer = false` Default) & Kalibrasi IDM/Fibonacci:**
  1. **Syarat IDM Ketat (`InpSMCIdmAtrMult = 1.00`, `InpSMCIdmRequirePivot = true`, `InpSMCIdmNoInsideBar = true`):** Calon IDM wajib berjarak minimal `1.0x ATR`, menonjol kiri & kanan, serta bukan inside bar agar IDM berada di luar zona Supply/Demand calon High/Low yang sama.
  2. **External -> Inducement -> Valid Extreme:** Saat pasar tren turun (Bearish), titik terendah berjalan **belum valid** sampai External menyapu **External Inducement (`ext_idm`)**.
  3. **Dual-Layer sebagai Bonus Konfirmasi (`+15` Skor, Bukan Entry Mandiri):** Jika `InpSMCDualLayer = true` diaktifkan, Internal Structure (yang mulai sebagai reversal setelah `ext_idm` terambil, lalu mencari `iIDM` dan `iCHoCH`) **tidak** membuka entry mandiri di tengah leg, melainkan memberi **bonus `+15` skor** pada External POI yang sudah valid ketika `int_trend == ext_trend`.
  4. **Fibonacci Retracement (`InpSMCFibPct = 55.0`):** BUY hanya pada zona retracement minimal `55%` ke bawah dari puncak (`Discount`), SELL minimal `55%` ke atas dari dasar (`Premium`), dapat disesuaikan lewat parameter.
- **4 Pengaman Anti-Chop SMC:**
  - `InpSMCReqIdmForPoi` *(Default `true`)*: POI Retracement External hanya boleh di-entry sesudah External IDM tersapu (mencegah *early entry* sebelum likuiditas diambil).
  - `InpSMCBreakoutNeedConf` *(Default `true`)*: Breakout `BOS`/`CHoCH`/`iCHoCH` wajib memiliki minimal 1 **Shared Confirmation** *atau* **Strong Displacement** (`body >= 1.0x ATR` dengan sumbu ekstrem `<= 35%`).
  - `InpSMCOppPoiClearMult` *(Default `1.0x SL`)*: Menolak entry bila harga sudah menempel atau jarak ke zona POI berlawanan arah masih `< 1.0x SL`.
  - **Sanity Filter Ukuran Zona:** Mengabaikan mikro-zona `< 1.5x spread` atau zona terlalu lebar `> 2.5x ATR`.

### 6.3 Sinyal NEWS High Impact (MQL5 Economic Calendar + Auto-Cache Tester)
- Memanfaatkan API Kalender Ekonomi bawaan MQL5 (`CalendarValueHistory`, `CalendarEventById`, `CalendarCountryById`) khusus filter **`CALENDAR_IMPORTANCE_HIGH`** yang relevan dengan mata uang simbol (untuk Gold/Index/Crypto otomatis memantau `USD`).
- **Jendela Waktu Default:** `5 menit sebelum` (`InpNewsPreMinutes`) hingga `30 menit sesudah` (`InpNewsPostMinutes`) waktu rilis berita.
- Di dalam jendela waktu News, pembukaan posisi tetap wajib terintegrasi penuh dengan **Shared Confirmation Layer** (+ HA jika COMBO), **Tick Flow/Burst**, **Spread Safety**, **Quiet Hours**, dan seluruh mekanisme EA lainnya.
- **Cara Backtest Sinyal News di Strategy Tester:** Karena MT5 memblokir pemanggilan langsung fungsi Kalender di Strategy Tester (`Error 4014`), pasang `StopReverse_ExpV2` **1 kali saja** pada chart Live/Demo (dengan `InpNewsAutoCache = true`). EA otomatis menyimpan riwayat 3 tahun berita High Impact (ditarik bertahap per 90 hari) ke folder bersama (`FILE_COMMON\SREV2_NewsCache.bin`), yang kemudian otomatis dimuat saat Anda menjalankan backtest di Strategy Tester!

### 6.4 Quality Scoring Sebelum Tie-Breaker
Jika beberapa kandidat (berbagai POI SMC, BOS/CHoCH, dan NEWS) aktif bersamaan pada bar yang sama:
1. Setiap kandidat diberi **Skor Kelengkapan Syarat**:
   - Base: POI Retracement (`+35`), NEWS High Impact (`+35`), Breakout BOS/CHoCH (`+25`).
   - Jumlah konfirmasi candle bersamaan (`+15` per konfirmasi ENG / HMR-SS / STOCH).
   - Tumpukan confluence antar-POI aktif di harga sama (`+10` per POI tambahan, maks +30).
   - Posisi zona di Deep Discount/Premium `61.8%` Fibo (`+10`).
   - Skor ekstra: Deep Discount/Premium `61.8%` (`+10`), External IDM taken (`+10`), **Sinergi Dual-Layer External + Internal Aligned (`+15`)**, strong impulse (`+10`), COMBO HA valid (`+10`), jarak SL sehat `>= 3x spread` (`+5`).
2. Kandidat dengan **skor tertinggi dipilih pertama kali**. Jika skor sama, barulah dipakai tie-breaker (`NEWS > DBR/RBD > RBR/DBD > iPOI > BB/IFVG > iCHoCH > OB > FVG > CHOCH > BOS`).

### 6.5 Eksekusi Sinyal Independen (`InpIndependentSignals`) & Kategorisasi Inputs
- **Kategorisasi Inputs:** Seluruh parameter dikelompokkan rapi ke dalam 8 kategori berurutan (`1. CORE & RULE DEFAULTS` s.d. `8. PUSH NOTIFICATIONS & ALERTS`).
- **`InpIndependentSignals` (Default: `false`):**
  - Jika `false`, 1 Rule menjalankan 1 siklus aktif pada satu waktu (sinyal lain menunggu siklus selesai).
  - Jika `true` dan kedua sinyal (`SMC+POI` & `NEWS`) sama-sama aktif, EA otomatis memisahkan keduanya menjadi rule independen (`Rule #1` khusus `SMC+POI`, `Rule #2` khusus `NEWS`) sehingga masing-masing dapat membuka entri, Stop-Reverse, BE Guard, dan Re-Entry tanpa saling memblokir.

---

## 7. Tick Flow Orderflow: Default `BST ALL` & Metode Imbalance Standar MQL5 Book

| Mode (`InpTickFlowLogic`) | Logika Evaluasi (Entri Awal & Re-Entry) |
| :--- | :--- |
| **`TICK_FLOW_ALL` (`BST ALL`)** *(Default)* | **Bid/Ask Imbalance AND Volume Spike AND Tick Speed.** |
| **`TICK_FLOW_BURST2` (`BST2`)** | Volume Spike **AND** Tick Speed (**TANPA** syarat Bid/Ask Imbalance). |
| **`TICK_FLOW_ANY` (`BST ANY`)** | Salah satu dari Imbalance / Volume / Speed. |
| **`TICK_FLOW_CALM_ALL` (`CLM ALL`)** | Ketiganya di bawah threshold (fase tenang). |
| **`TICK_FLOW_CALM_ANY` (`CLM ANY`)** | Salah satu di bawah threshold. |

### Deteksi Otomatis 3-Sensor Gabungan (*Working-Sensor Fusion*)
EA otomatis hanya mengaktifkan sensor Imbalance yang benar-benar bekerja pada akun/simbol tersebut (yang kosong/dummy diabaikan otomatis tanpa perlu saklar manual):
1. **Sensor 1 — `Trade Delta` (`TICK_FLAG_BUY` / `TICK_FLAG_SELL`):** Aktif otomatis bila ditemukan minimal `>= 3` tick trade ber-volume di jendela burst (bursa saham/futures/crypto); otomatis diabaikan di Forex/Gold/CFD OTC.
2. **Sensor 2 — `Quote Bid+Ask` (`Δ(ask + bid) / Point`, Standar MQL5 Book):** Aktif otomatis di **akun Biasa (Standard), ECN, Raw, Zero-Spread, & Backtest**. Mengakumulasi bobot perpindahan `(ask + bid)` dalam point sehingga tahan *spread jitter* ECN & akurat di spread `0`.
3. **Sensor 3 — `DOM Pressure` (`MarketBookGet`):** **Aktif otomatis** hanya pada aset bursa terpusat asli (`SYMBOL_CHART_MODE_LAST` atau `SYMBOL_CALC_MODE_EXCH_*`/`FUTURES`) dengan kedalaman book `> 2` baris non-dummy; otomatis mati di Forex/Gold/ECN OTC dan Strategy Tester agar live & backtest konsisten.
- Sensor yang aktif masing-masing dihitung rasionya secara terpisah (bebas campur satuan lot vs point) lalu digabung via rata-rata geometrik, sementara **Volume Spike** (real volume / tick count) dan **Tick Speed** berjalan otomatis di semua akun.

---

## 8. Unlimited Profit Re-Entry Setelah TP (Paritas V1)

Saat siklus sebelumnya selesai **Profit (TP)** dan `InpEnableProfitReentry = true`:
- **Tanpa batasan maksimal** jumlah re-entry beruntun (tetap mengikuti aturan **Continuation** bila masih ada runner 1/3 yang belum BE).
- **Syarat & Filter Lengkap (Paritas V1):**
  1. **Smart Re-Entry Guard (`InpReentryUseTrend` / UI Tab 4 `SMART: ON/OFF`):**
     - Harga searah **EMA20** (`Bid > EMA20` untuk BUY, `Ask < EMA20` untuk SELL).
     - **`ADX >= InpMinADX`** pada Rule TF.
     - Tidak overextended: jarak harga ke EMA20 `<= InpReentryMaxExtATR × ATR(14)` (default `2.5x`).
     - **Runner Clearance:** Jika masih ada sisa runner 1/3 yang sudah BE, jarak harga ke harga open runner wajib `>= InpReentryRunnerClr × ATR(14)` (default `0.5x`).
     - **Rem Struktural Akhir Tren SMC:** Khusus saat sinyal SMC aktif, `RE-ENTRY(WIN)` otomatis dimatikan kembali ke mode sinyal jika **tren External sudah berbalik** (`ExtTrendFlip`) atau harga baru saja menyentuh **Opposing External POI** yang masih fresh (`HitOppExtPOI`).
     - Jika arah EMA20 / ADX / MaxExt / Rem SMC tidak terpenuhi, EA otomatis mencetak `[SMART RE-ENTRY OFF]` dan kembali ke mode Sinyal normal.
  2. **Anti-Chop Regime Filter (`Gate 4`):** Ikut memblokir Re-Entry bila `ADX < MinADX` **AND** `ATR(14) < MinRatio × ATR(50)`.
  3. **Delay Bar & Tick Flow Rule:** Mengikuti pengaturan `Delay % TF` / `TF Close` (maks 1x per bar) dan mode **Tick Flow** rule (default `BST ALL`), lalu masuk ke jalur sinyal `RE-ENTRY(WIN)` dengan tetap mematuhi **Quiet Hours**, **Spread Safety**, dan **Price Bounds**.

---

## 9. Larangan Penuh Jam Sepi (Quiet Hours: Non-Crypto vs Crypto)

EA mendeteksi simbol **Crypto** (BTC, ETH, SOL, XRP, dll.) secara otomatis dan memisahkannya dari **Non-Crypto** (Forex, Gold, Index):
- **Non-Crypto:** Default **ON**, jam **`21:00 – 00:00 UTC`** (`04:00 – 07:00 WIB` — periode rollover harian dengan spread melebar dan likuiditas sepi).
- **Crypto:** Default **OFF** (karena pasar Crypto berjalan 24/7), namun dapat diaktifkan kapan saja lewat `InpEnableCryptoQuietHours = true` dengan jam `InpCryptoQuietStartUTC` / `InpCryptoQuietEndUTC`.
- **Cakupan Blokir:** Hanya melarang penuh pembukaan **entri awal baru & Re-Entry**. Siklus yang sudah aktif tetap menjalankan Stop Order kebalikan & BE Guard secara normal tanpa syarat.

---

## 10. Dual Trailing TP: RelVol Extension + Realtime Tick-Burst Trail TP

Di `ExpV2`, kedua mekanisme Trailing TP berjalan **berdampingan** dan masing-masing dapat diaktifkan/dinonaktifkan di Inputs (`InpEnableTrailTP = true`, `InpEnableRTTrailTP = true`) maupun UI Tab 2 (`TRAIL TP` & `RT`):
1. **Multirule RelVol Trailing TP (`[TRAIL TP]` — `STEP B2`):** Memperpanjang TP ketika harga mendekati sisa jarak `EXT%` (default 20%) disertai `RelVol >= 1.25x`.
2. **Realtime Tick-Burst Trailing TP (`[RT TRAIL TP]` — `STEP B3`):**
   - Pada saat entri awal dibuka, EA merekam 3 nilai metrik burst awal (`Imb`, `Vol`, `Spd`) — atau memakai threshold default rule (`1.30 / 1.50 / 1.50`) jika entri dibuka tanpa burst.
   - `STEP B3` **hanya aktif setelah `STEP B2` terpicu minimal 1 kali** (`b2_trail_triggered`), sekaligus menjaga progres minimal `>= 100% - TrailExtRemPct` (default `80%` jarak `TP1`) agar `TP1` tidak terpotong prematur di noise awal.
   - Setelah `STEP B2` aktif dan profit melewati zona `80%`, setiap kenaikan harga minimal `Max(1 pip, spread)` yang disertai 3 metrik burst `>=` burst awal menggeser TP searah tick realtime.
   - **Pengaman Profit (`ApplyTrailTPExtension`):**
     - Baik `[TRAIL TP]` maupun `[RT TRAIL TP]` **dilarang memperpanjang TP jika SL gagal pindah minimal ke `BE ± Spread`** (mencegah TP didorong menjauh saat SL masih minus), lalu menempatkan SL di **`BE ± Spread`** serta menyinkronkan `trail_cycle` & `prev_tp_level` agar **Guaranteed Floor** mengunci profit penuh saat target sebelumnya ditembus.
     - **Kalibrasi Dynamic SL/TP Pasca-Fill (`ApplyDynamicPostFillSLTP`) & Simetri Spread:** Pada `W1+` Stop Order yang baru tereksekusi, `dyn_sl` memakai jarak ATR/TR terbaru namun dibatasi agar tidak melampaui budget risiko lot terpasang, menegakkan lantai minimal `min_sl_spread_mult × Spread`, simetris memperhitungkan spread untuk `BUY` maupun `SELL`, divalidasi terhadap `Bid`/`Ask` ± `STOPS_LEVEL`/`FREEZE_LEVEL` (anti-error `10016` tanpa menghapus TP yang sudah terpasang), dan otomatis di-retry di `SyncActiveCycles()` bila TP/SL masih kosong.

---

## 11. Kode Komentar Order (`SV2|R...`)

Format komentar 5 segmen di `ExpV2`:  
`SV2|R<rule_id>|W<wave>|<role>|<SIG>`

| Segmen | Arti | Contoh |
| :--- | :--- | :--- |
| `SV2` | Identitas EA `StopReverse_ExpV2` | `SV2` |
| `R<id>` | `rule_id` **immutable** pemilik posisi (tidak berubah walau rule lain dihapus) | `R1`, `R2` |
| `W<n>` | Gelombang siklus (`W0` = entri awal 1x, `W1` = Stop Order 1, `W2` = Stop Order 2) | `W0`, `W1`, `W2` |
| `<role>` | Peran posisi: `P1` (Primary awal), `P1[RE]` (Re-Entry), `P1[CONT]` (Continuation), `RN` (Runner 1/3) | `P1`, `P1[RE]`, `RN` |
| `<SIG>` | Sumber sinyal pemicu | `SMC[OB]+HA`, `SMC[BOS]+HA`, `NEWS+HA`, `RE` |

---

## 12. Pengaman Tambahan & Laporan Bulanan Realtime
- **3-Pillar BE Safeguards:** Guaranteed Floor, Decaying Target, dan Bar-1 Rejection Kill-Switch tetap aktif untuk posisi yang sudah BE (termasuk runner No-TP).
- **Push Alert DD >= 20% (`[x] DD 20%` / `InpNotifDD`):** Jika Equity turun `>= 20%` dari Balance siklus profit terakhir, EA mengirim Push Notification & Alert berisi saran penarikan **90% Balance** lengkap dengan mata uang dan pemisah ribuan titik. Kini tersedia tombol **`[x] DD 20%`** tepat di samping **`[x] TP (MONEY)`** pada bilah atas dasbor (dan parameter `InpNotifDD` di Grup 8 Inputs, default `true`) agar notifikasi drawdown dapat dimatikan atau dinyalakan kapan saja.
- **Keandalan 4 Push Notifikasi (`OPEN`, `SL (MAX)`, `TP (MONEY)`, `DD 20%`):** Mematikan salah satu tombol di bilah atas otomatis menonaktifkan Push Mobile maupun Terminal Alert Popup khusus kategori tersebut (log jurnal tetap tercatat untuk audit), pesan otomatis dipotong aman pada batas 255 karakter `SendNotification()` MQL5, notifikasi profit di-deduplikasi agar tidak pernah terkirim ganda (`[TP HIT]` + `[PROFIT SL]`) maupun salah kirim saat `[BE NEUTRAL]`, dan `[MAX LOSS]` selalu menjumlahkan total kerugian seluruh gelombang (`W0 + W1 + W2`) secara akurat termasuk `DEAL_FEE`.
- **Laporan Bulanan `.txt` (`MQL5\Files\SREV2_Report_YYYY-MM.txt`):** Diperbarui realtime dengan Net Profit, Return %, Max Equity DD, Profit Factor, Winrate Trade, Winrate Siklus, **BE Neutral Cycles**, dan rincian per Simbol & Timeframe.

---

## 13. Pengaman Profit Tambahan pada BE Guard (Built-in)

Pillar 1 dan Pillar 3 pada BE Guard (`STEP C`) dilengkapi 2 pengaman profit bawaan (aktif otomatis saat posisi sudah BE):
1. **Profit-Peak Floor (Pillar 1)**:
   - Setelah profit mencapai `>= TP1` (atau `trail_cycle >= 1`), SL dikunci minimal di **60% dari puncak profit (`peak_gain`)** yang sudah tercapai.
2. **Intrabar Peak-Drawback Kill-Switch (Pillar 3)**:
   - Jika profit pernah mencapai `>= 0.8x TP1` lalu berbalik turun sebesar **45% dari puncak (`cur_gain <= 55% peak_gain`)** saat masih di atas `BE ± spread`, posisi langsung ditutup (`[INTRABAR KILL]`) tanpa menunggu candle Bar 0 tutup.

---

## 14. Experimental: Disable Trail BE / SL / TP & Independent Signals

- **`InpIndependentSignals`** (di kategori `=== 2. SIGNALS ===`): default **`true`**, sehingga setiap jenis sinyal yang aktif membuka siklusnya sendiri secara independen.
- Kategori **`=== 9. EXPERIMENTAL: DISABLE TRAIL BE / SL / TP ===`** menyediakan 3 toggle terpisah (semua default `false`):
  1. **`InpExpDisableAllTrailBE`**: Mematikan seluruh mekanisme Trail BE (Runner BE, pergeseran SL ke BE saat Trail TP B2/B3, dan 3-Pillar BE Guard).
  2. **`InpExpDisableAllTrailSL`**: Mematikan seluruh mekanisme Trail SL (Stepped Runner Lock `1.5x/2.5x TP1` dan Pillar 1 Guaranteed/Peak Floor).
  3. **`InpExpDisableAllTrailTP`**: Mematikan seluruh mekanisme Trail TP (RelVol Trail TP `STEP B2`, Realtime Tick-Burst Trail TP `STEP B3`, dan Pillar 2 Decaying Target TP).

---

## 15. FAQ singkat

**Mengapa rule kedua di XAUUSD tidak trade padahal rule pertama idle?**  
Periksa apakah parameter rule 100% identik (`[DUPLICATE RULE]` ditolak). Jika berbeda, rule kedua harusnya bebas. Posisi manual tidak menghalangi.

**Zona POI ada di indikator tapi ExpV2 tidak entry?**  
Hanya zona dengan **`prd_valid`** (gate PRD di `HybridSMC_PrdZones.mqh`) yang dipakai. Mitigasi body-close juga menonaktifkan zona.

**File state hilang setelah restart tester?**  
Normal. Live memakai `SREV2_Rules_<Account>.bin`; Strategy Tester tidak menulis file live.

---

## 16. Peringatan risiko

Stop-reverse dengan Martingale dapat memperbesar exposure dengan cepat. `MAX LOSS` membatasi siklus, bukan menghilangkan risiko margin call. Parameter default untuk uji demo, bukan ukuran posisi akun riil Anda.
