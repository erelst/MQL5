# Perbandingan Antar Versi — Stop-Reverse (`Base` vs `V1` vs `ExpV2`)

Dokumen ini disusun bergaya panduan pengguna (*user manual*) untuk menjelaskan secara rinci seluruh perbedaan arsitektur, fitur, perbaikan bug, perubahan default, serta alasan teknis di balik evolusi ketiga versi EA di folder `StopReverse/`:

1. **`StopReverse_base.mq5`** — Versi Dasar (*Original Stop-Reverse*).
2. **`StopReverse_v1.mq5`** — Versi V1 (*Penyatuan Exp + ExpP*).
3. **`StopReverse_ExpV2.mq5`** — Versi Eksperimental V2 (*Pelurusan Arsitektur, Multi-Rule Independen, Dual-Layer SMC IDM-Coupled + Guards, News Calendar, Dynamic Stop SL/TP, `BST ALL` + MQL5 Book Bid/Ask Imbalance & Realtime Trail TP 80%*).

---

## 1. Matriks Perbandingan Cepat

| Aspek / Fitur | `StopReverse_base.mq5` | `StopReverse_v1.mq5` | `StopReverse_ExpV2.mq5` |
| :--- | :--- | :--- | :--- |
| **Magic Number / Prefix** | Isolated Base | `883402` / `SREXP_` / `SXP\|R` | `883403` / `SREV2_` / `SV2\|R` |
| **State File / Report** | State Base (tanpa report txt) | `SREXP_Rules_*.bin` (v10) & `SREXP_Report_*.txt` | `SREV2_Rules_*.bin` (v13, kompatibel v12) & `SREV2_Report_*.txt` |
| **Abaikan Manual & EA Lain** | Filter Magic dasar | Filter Magic, namun masih ada celah komentar kosong & fallback simbol | **100% Strict:** Verifikasi Magic + `rule_id` (live & opening deal), tanpa fallback simbol |
| **Multi-Rule di Simbol Sama** | Belum dirancang independen penuh | `rule_id` di-renumber (`ri+1`) saat hapus rule -> rawan bentrok kepemilikan | **100% Independen:** `rule_id` immutable, bebas multi-rule di simbol sama (wajib minimal 1 perbedaan parameter) |
| **Sinyal Utama Aktif** | ENG, HMR/SS, STOCH | ENG, HMR/SS, STOCH, HL-BRK (+ EMA200 Counter Trend), SMC+POI | **Hanya Strategi Utuh:** **SMC+POI** & **NEWS High Impact** (MQL5 Calendar + Tester Cache) |
| **Pola Candle (ENG/HMR/STOCH)** | Sinyal utama | Sinyal utama + konfirmasi SMC | **Shared Confirmation Layer** (dipakai bersama oleh SMC, NEWS & strategi masa depan di `futures.md`) |
| **Mesin SMC & Kualitas Entry** | External single-layer, *single-touch* POI, & `BOS`/`CHoCH` early return | **Dual-Layer IDM-Coupled (Ext IDM -> Internal Reversal -> iIDM)**, *Body-Close* POI, **wajib IDM & Conf breakout**, **Opposing POI Clearance** |
| **Prioritas Sinyal Bersamaan** | Urutan tetap | Hardcoded first-match (`CHoCH -> BOS -> POI`, `SMC -> HL-BRK -> ...`) | **Quality Scoring dulu** (skor kelengkapan syarat & confluence), baru tie-breaker jika seri |
| **Mode SL (`ENUM_SL_MODE`)** | ATR%, Range, Target | ATR%, Range, Target | ATR% *(Default)*, **Current TR**, **M5 ATR**, **2-Bar Range (Bar0+Bar1)**, Range, Target |
| **Input Risk Sizing** | 1 kolom `InpLotValue` | 1 kolom `InpLotValue` (ganti mode di Inputs berisiko salah skala!) | **3 kolom terpisah:** `InpRiskMoney` (`50`), `InpRiskPct` (`0.50`), `InpFixedLot` (`0.01`) |
| **Format Jurnal EA** | Hanya menampilkan `Lot` | Hanya menampilkan `Lot` | Menampilkan lengkap **Mata Uang, % Risk (bila mode %), Pengali Martx, dan Lot** |
| **Martingale** | Pada Stop Order & sisa streak | `start_step = consecutive_losses` + Stop Order | **Opsi A:** `W0 = 1x` saat siklus bersih, Stop Order & Failsafe Reverse melanjutkan `W1/W2`, `consecutive_losses` tetap dilanjutkan jika failsafe gagal isi (`< Max Loss`) |
| **SL & TP Stop Order** | Dipasang statis saat pending | Dipasang statis saat pending (`wave_open_price`) | Pending dikirim **`SL=0, TP=0`**; **SL & TP terbaru (dinamis)** dipasang segera setelah tereksekusi! |
| **Failsafe Reverse Saat SL Kena** | Tidak ada (tunggu pending saja) | Tidak ada (bisa reset/gantung bila pending batal) | **Unconditional Failsafe Market Reverse** bila SL kena tapi pending gagal/terlewat (`< Max Loss`) |
| **Jam Sepi (Quiet Hours)** | Tidak ada | Tidak ada | **Larangan Penuh Entri Baru & Re-Entry** — dipisah **Non-Crypto** (ON `21:00–00:00 UTC`) vs **Crypto** (OFF default, dapat diatur) |
| **Kategori BE Exit** | Tidak dipisah | Rawan terhitung Loss (bila minus komisi) atau Win | **Kategori BE Netral Terpisah** (tidak dihitung SL maupun TP; Profit Floor tinggi tetap Win) |
| **Tick Flow Default** | `BST ALL` (Imb + Vol + Spd) | `BST ALL` (pilihan: ALL, ANY, CLM ALL, CLM ANY) | **`BST ALL` (Default: 3-Sensor Auto-Fusion)** *(Trade + MQL5 `Δ(Ask+Bid)` + Auto-DOM Bursa)* + `BST2`/ANY/CALM |
| **Profit Re-Entry Setelah TP** | Tidak ada | Smart Re-Entry Guard (EMA20, ADX, MaxExt, RunnerClr, Anti-Chop, Delay, Full Burst) | **Unlimited (Paritas V1):** Smart Re-Entry Guard (`SMART: ON/OFF`), Anti-Chop, Delay Bar & Tick Flow Rule (`RE-ENTRY(WIN)`) |
| **Trailing TP** | Tidak ada | RelVol Trailing TP (`[TRAIL TP]`, ambang 80% TP1) | **Dual Trailing TP:** RelVol (`[TRAIL TP]` B2) **+** **Realtime Tick-Burst Trail TP (`[RT TRAIL TP]` B3, aktif setelah B2 terpicu)** |
| **Push Notifikasi & DD 20%** | 3 toggle (`OPEN`, `SL`, `TP`) | 3 toggle + DD >= 20% hardcoded (tak bisa dimatikan) | **4 toggle di bilah atas** (`OPEN`, `SL (MAX)`, `TP (MONEY)`, **`DD 20%`**) + deduplikasi notif profit/open, akurasi total loss `MAX LOSS`, & batas aman 255 karakter MQL5 |

---

## 2. Bedah Perbedaan Detail & Alasan Teknis (`V1` -> `ExpV2`)

### 2.1 Independensi Total: Manual, EA Lain, dan Multi-Rule di Simbol Sama
- **Di V1:** Ketika sebuah rule dihapus, `SyncRuleIdsAndSave()` mengurutkan ulang `rule_id = 1, 2, 3...`. Jika terdapat dua rule pada simbol sama (`XAUUSD`), penghapusan Rule #1 membuat Rule #2 berubah menjadi `R1` dan berisiko mengambil alih posisi/pending rule lama. Selain itu, masih ada fallback pencocokan berdasarkan simbol saja saat komentar kosong.
- **Di ExpV2:** `rule_id` bersifat **immutable** (tidak pernah diubah sepanjang umur rule). Seluruh pengecekan posisi memakai `PositionBelongsToRule()` yang memverifikasi Magic + `rule_id` (termasuk membaca deal pembuka jika broker menimpa komentar). Hasilnya:
  - Posisi manual & EA lain 100% diabaikan (baik `Continuation` ON maupun OFF).
  - Rule #1 dan Rule #2 di simbol sama (dengan minimal 1 perbedaan parameter) berjalan independen tanpa saling memblokir.

### 2.2 Pelurusan Siklus Stop-Reverse, Martingale & Dynamic Stop SL/TP
- **Di V1:** Pending Stop Order dipasang dengan SL & TP statis sejak awal (berbasis `wave_open_price`). Bila terjadi celah di mana pending stop batal/tidak terisi, `consecutive_losses` sempat tersisa ke entri sinyal baru.
- **Di ExpV2:**
  1. **Martingale Siklus (Opsi A) + Failsafe Reverse:** Pada siklus normal yang bersih (`consecutive_losses == 0`, misal pasca-Win, `[BE NEUTRAL]`, `[MAX LOSS]` reset, atau detach Continuation saat runner mengunci profit), `ExecuteInitialEntry` membuka **`W0` (1x)** dan Stop Order kebalikan (serta Failsafe Market Reverse) mengeksekusi gelombang `W1`, `W2`... Jika terjadi kondisi broker ekstrem di mana pending & failsafe gagal terisi saat `0 < consecutive_losses < Max Loss`, counter dipertahankan agar entri awal berikutnya tetap memakai `start_step = consecutive_losses` (`mult ^ start_step`).
  2. **SL & TP Stop Order Dinamis (Terkalibrasi & Simetris Spread):** Pending Stop Order dipasang tepat di harga SL (**0 buffer**, Bid-to-Bid / Ask-to-Ask) dengan `SL = 0, TP = 0`. Begitu tereksekusi, [`ApplyDynamicPostFillSLTP()`](StopReverse_ExpV2.mq5) langsung menghitung SL & TP terbaru (mengikuti ATR / Current TR / Range / Target saat itu, simetris memperhitungkan spread untuk BUY & SELL, menegakkan minimal `min_sl_spread_mult × Spread`, dan dibatasi budget risiko lot agar tidak meledak), lalu divalidasi `STOPS_LEVEL`/`FREEZE_LEVEL` sebelum dipasang.
  3. **Failsafe Tanpa Syarat:** Jika posisi kena SL tetapi pending stop gagal terisi (karena slippage/gap/broker reject) padahal masih `< Max Loss`, EA otomatis mengeksekusi Market Order kebalikan tanpa syarat apapun agar siklus benar-benar berlanjut sampai TP atau Max Loss (`3x` loss beruntun = 1x Loss Siklus -> reset risiko ke 1x).

### 2.3 Pemisahan Kategori BE Netral vs Loss & Profit
- **Di V1:** Posisi yang terkena SL di area BE (`Open ± Spread`) bisa salah diklasifikasikan sebagai **Loss** (jika net minus kecil karena komisi/slippage) atau **Win** (memicu Re-Entry secara tidak sengaja).
- **Di ExpV2:** `SBETracking` membedakan secara tegas antara `be_applied` (BE murni `Open ± Spread`) dan `locked_profit_floor` (SL dikunci profit oleh BE Guard Floor / Runner Lock Stage 1-2). `ApplyTrailTPExtension()` menyelaraskan `[TRAIL TP]` & `[RT TRAIL TP]` agar **dilarang memperpanjang TP bila SL gagal pindah ke minimal `BE ± Spread`**, sekaligus tetap membiarkan `TP1` tercapai penuh tanpa *Auto-BE* prematur di tengah jalan.
  - Kena SL saat **BE murni** -> **`[BE NEUTRAL]`** (tidak dihitung SL/Loss, tidak dihitung TP/Win, siklus reset 1x, dicatat terpisah di `BE Neutral` pada laporan `.txt`).
  - Kena SL saat **`locked_profit_floor == true`** -> tetap dihitung **`[PROFIT SL]` (Win)**.

### 2.4 Upgrade Mesin SMC Dual-Layer (IDM-Coupled) & Sistem Scoring Kualitas
- **Temuan Bug di V1 & Masalah Awal ExpV2:** Di V1, *single-touch* langsung menghapus zona saat candle pullback pertama masuk. Saat diperbaiki menjadi *Body-Close Invalidation* di awal ExpV2, zona menjadi terlalu banyak hidup tanpa saringan `IDM Taken`, `BOS`/`CHoCH` bisa terbuka tanpa konfirmasi candle, dan belum ada Layer Internal untuk menangkap pullback valid di leg besar.
- **Perbaikan Final di ExpV2:**
  - **Kalibrasi IDM & Fibo `55%`:** Default `InpSMCIdmAtrMult = 1.00`, `InpSMCIdmRequirePivot = true`, `InpSMCIdmNoInsideBar = true` (agar IDM terpisah dari zona POI asal), serta parameter `InpSMCFibPct = 55.0` berlaku seragam di External & Internal.
  - **Dual-Layer SMC sebagai Bonus Konfirmasi (`InpSMCDualLayer = false` Default):** Struktur Internal (aktif setelah External IDM terambil -> reversal -> `iIDM`) tidak membuka posisi mandiri di tengah leg, melainkan hanya menambah **bonus `+15` skor** pada External POI saat `int_trend == ext_trend`.
  - **Pengaman Anti-Chop SMC:** Retracement POI External mewajibkan `ext_idm_taken` (`InpSMCReqIdmForPoi = true`), breakout `BOS`/`CHoCH`/`iCHoCH` wajib memiliki Shared Confirmation atau Strong Displacement (`InpSMCBreakoutNeedConf = true`), plus **Opposing POI Clearance** (`InpSMCOppPoiClearMult = 1.0x SL`) dan sanity check ukuran zona (`1.5x spread .. 2.5x ATR`).
  - **Quality Scoring:** Seluruh kandidat (POI External, `iPOI` / `iCHoCH` Internal, Breakout, dan NEWS) diberi skor kualitas terlebih dahulu sebelum tie-breaker.

### 2.5 Penyederhanaan Sinyal ke Strategi Utuh + News Calendar + Burst 2 + Independen
- **Kategorisasi Inputs & `InpIndependentSignals = false`:** Inputs dirapikan menjadi 8 grup berurutan, dan ditambahkan opsi `InpIndependentSignals` agar jika `true`, sinyal `SMC+POI` dan `NEWS` berjalan sebagai rule independen (tidak saling memblokir saat salah satu sedang memiliki posisi aktif).
- **Aturan Baru `STEP B3` (`RT Trail TP`):** `STEP B3` hanya aktif setelah `STEP B2` (RelVol Trail TP) terpicu minimal 1 kali (`b2_trail_triggered`).
- **Di V1:** Memiliki sinyal pola tunggal (ENG, HMR/SS, STOCH, HL-BRK + EMA200 Counter Trend) dan default Tick Flow `BST ALL` (mewajibkan Bid/Ask Imbalance).
- **Di ExpV2:**
  - Sinyal pola tunggal dihapus dari sinyal mandiri dan dipindahkan menjadi **Shared Confirmation Layer** untuk SMC, NEWS, dan strategi masa depan (`futures.md`).
  - Ditambahkan sinyal **NEWS High Impact Only** (MQL5 Economic Calendar + auto-cache `FILE_COMMON\SREV2_NewsCache.bin` untuk Strategy Tester).
  - Tetap menyediakan opsi `TICK_FLOW_BURST2` (`BST2`), namun **default dikembalikan ke `TICK_FLOW_ALL` (`BST ALL`: Imbalance + Volume + Speed)** karena terbukti memberi kurva lebih selektif dan mulus.
  - **3-Sensor Otomatis tanpa campur skala:** Memisahkan `Trade Delta`, `Quote Bid+Ask (Δ(Ask+Bid)/Point MQL5 Book)`, dan **Auto-DOM (`MarketBookGet` otomatis hanya untuk simbol bursa `Last/Exch` multi-level)**. Sensor yang kosong/dummy otomatis diabaikan, dan yang aktif digabung via rata-rata geometrik — bekerja optimal di Akun Biasa, ECN, Raw, Zero-Spread, Bursa, & Tester.

### 2.6 Profit Re-Entry Tanpa Batas dengan Paritas Filter V1
- **Di V1:** Re-Entry pasca-TP dijaga oleh **Smart Re-Entry Guard** (EMA20 alignment, `ADX >= MinADX`, `MaxExt ATR`, `Runner Clearance`), **Anti-Chop**, **Delay Bar**, dan **Tick Flow Rule**.
- **Di ExpV2 (Final):** Mekanisme Re-Entry **dikembalikan persis ke kondisi V1** (`RE-ENTRY(WIN)` dengan Smart Re-Entry Guard `SMART: ON/OFF` + rem struktural baru saat External berbalik / menyentuh Opposing POI, Anti-Chop, Delay Bar, serta Tick Flow default **`BST ALL`**), sambil mewarisi proteksi baru `ExpV2` (Jam Sepi Non-Crypto/Crypto, Spread Safety, dan pemisahan BE Netral).

### 2.7 Penambahan SL Current True Range, Quiet Hours & Realtime Tick-Burst Trail TP
- **Current True Range (`SL_MODE_CURR_TR`), `M5 ATR` (`SL_MODE_M5_ATR`), & `2-Bar Range` (`SL_MODE_2BAR_RANGE`):** Tiga opsi SL berbasis volatilitas/candle terbaru (`Max(TR0, TR1)`, `ATR(PERIOD_M5)`, dan `Range(Bar0)+Range(Bar1)`) × `%`, sementara default tetap `SL_MODE_ATR_PCT`.
- **Quiet Hours (Jam Sepi):** Larangan penuh entri baru & Re-Entry saat jam sepi, dipisahkan otomatis antara **Non-Crypto** (default ON `21:00–00:00 UTC`) dan **Crypto** (default OFF karena pasar 24/7, jam dapat dikonfigurasi).
- **Realtime Tick-Burst Trail TP (`[RT TRAIL TP]`):** Mekanisme tambahan di samping Trail TP lama (`RelVol`) dengan **ambang progres selaras V1 (`>= 100% - TrailExtRemPct`, default `80%` jarak `TP1`)**. Setelah profit mencapai zona tersebut dan 3 metrik burst realtime `>=` burst entri awal, TP digeser mengikuti pergerakan harga tick realtime (throttle `>= Max(1 pip, spread)`), dan saat pertama kali terpicu pada Primary otomatis menggeser SL ke BE & menghapus pending stop.
- **Rem Struktural Re-Entry:** Selain **Smart Re-Entry Guard V1** (`EMA20`, `ADX`, `MaxExt`, `RunnerClr`, `Anti-Chop`), `ExpV2` kini otomatis menghentikan `RE-ENTRY(WIN)` bila tren External berbalik atau harga menyentuh **Opposing External POI** yang masih fresh.

### 2.8 Pemisahan Input Risk & Transparansi Jurnal
- **Di V1:** Hanya ada 1 input `InpLotValue` sehingga mengganti `InpLotMode` dari Money ke `%` di tab Inputs tanpa mengubah angkanya berisiko mengubah `$50` menjadi `50%`.
- **Di ExpV2:** Dipisahkan menjadi 3 kolom (`InpRiskMoney`, `InpRiskPct`, `InpFixedLot`) dan seluruh log EA diperkaya dengan keterangan mata uang, persentase, pengali Martingale, dan Lot.
| **BE Guard (Pillar 1 & 3)** | Standar (prev_tp floor & Bar-1 close kill) | **Built-in**: Pillar 1 **Profit-Peak Floor** (kunci 60% peak gain) + Pillar 3 **Intrabar 45% Peak-Drawback Kill-Switch** (`[INTRABAR KILL]`) |
| **Experimental: Disable Trail BE/SL/TP** | Tidak ada | **3 Opsi Terpisah**: `InpExpDisableAllTrailBE`, `InpExpDisableAllTrailSL`, `InpExpDisableAllTrailTP` (default `false`); `InpIndependentSignals` default `true` |
