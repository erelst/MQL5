# Perbandingan Antar Versi — Stop-Reverse (`Base` vs `V1` vs `ExpV2`)

Dokumen ini disusun bergaya panduan pengguna (*user manual*) untuk menjelaskan secara rinci seluruh perbedaan arsitektur, fitur, perbaikan bug, perubahan default, serta alasan teknis di balik evolusi ketiga versi EA di folder `StopReverse/`:

1. **`StopReverse_base.mq5`** — Versi Dasar (*Original Stop-Reverse*).
2. **`StopReverse_v1.mq5`** — Versi V1 (*Penyatuan Exp + ExpP*).
3. **`StopReverse_ExpV2.mq5`** — Versi Eksperimental V2 (*Pelurusan Arsitektur, Multi-Rule Independen, SMC Fix, News Calendar, Dynamic Stop SL/TP, Burst 2 & Realtime Trail TP*).

---

## 1. Matriks Perbandingan Cepat

| Aspek / Fitur | `StopReverse_base.mq5` | `StopReverse_v1.mq5` | `StopReverse_ExpV2.mq5` |
| :--- | :--- | :--- | :--- |
| **Magic Number / Prefix** | Isolated Base | `883402` / `SREXP_` / `SXP\|R` | `883403` / `SREV2_` / `SV2\|R` |
| **State File / Report** | State Base (tanpa report txt) | `SREXP_Rules_*.bin` (v10) & `SREXP_Report_*.txt` | `SREV2_Rules_*.bin` (v12) & `SREV2_Report_*.txt` |
| **Abaikan Manual & EA Lain** | Filter Magic dasar | Filter Magic, namun masih ada celah komentar kosong & fallback simbol | **100% Strict:** Verifikasi Magic + `rule_id` (live & opening deal), tanpa fallback simbol |
| **Multi-Rule di Simbol Sama** | Belum dirancang independen penuh | `rule_id` di-renumber (`ri+1`) saat hapus rule -> rawan bentrok kepemilikan | **100% Independen:** `rule_id` immutable, bebas multi-rule di simbol sama (wajib minimal 1 perbedaan parameter) |
| **Sinyal Utama Aktif** | ENG, HMR/SS, STOCH | ENG, HMR/SS, STOCH, HL-BRK (+ EMA200 Counter Trend), SMC+POI | **Hanya Strategi Utuh:** **SMC+POI** & **NEWS High Impact** (MQL5 Calendar + Tester Cache) |
| **Pola Candle (ENG/HMR/STOCH)** | Sinyal utama | Sinyal utama + konfirmasi SMC | **Shared Confirmation Layer** (dipakai bersama oleh SMC, NEWS & strategi masa depan di `futures.md`) |
| **Mitigasi Zona POI SMC** | *(Tidak ada SMC)* | *Single-touch mitigation* (bug: zona terhapus saat candle pullback pertama masuk!) | ***Body-Close Invalidation*** (zona tetap hidup sampai body close menembus keluar batas zona) |
| **Prioritas Sinyal Bersamaan** | Urutan tetap | Hardcoded first-match (`CHoCH -> BOS -> POI`, `SMC -> HL-BRK -> ...`) | **Quality Scoring dulu** (skor kelengkapan syarat & confluence), baru tie-breaker jika seri |
| **Mode SL (`ENUM_SL_MODE`)** | ATR%, Range, Target | ATR%, Range, Target | ATR% *(Default)*, **Current True Range `Max(TR0, TR1)`** *(Baru)*, Range, Target |
| **Input Risk Sizing** | 1 kolom `InpLotValue` | 1 kolom `InpLotValue` (ganti mode di Inputs berisiko salah skala!) | **3 kolom terpisah:** `InpRiskMoney` (`50`), `InpRiskPct` (`0.50`), `InpFixedLot` (`0.01`) |
| **Format Jurnal EA** | Hanya menampilkan `Lot` | Hanya menampilkan `Lot` | Menampilkan lengkap **Mata Uang, % Risk (bila mode %), Pengali Martx, dan Lot** |
| **Martingale** | Pada Stop Order & sisa streak | `start_step = consecutive_losses` + Stop Order | **Opsi A:** `W0 = 1x` saat siklus bersih, Stop Order & Failsafe Reverse melanjutkan `W1/W2`, `consecutive_losses` tetap dilanjutkan jika failsafe gagal isi (`< Max Loss`) |
| **SL & TP Stop Order** | Dipasang statis saat pending | Dipasang statis saat pending (`wave_open_price`) | Pending dikirim **`SL=0, TP=0`**; **SL & TP terbaru (dinamis)** dipasang segera setelah tereksekusi! |
| **Failsafe Reverse Saat SL Kena** | Tidak ada (tunggu pending saja) | Tidak ada (bisa reset/gantung bila pending batal) | **Unconditional Failsafe Market Reverse** bila SL kena tapi pending gagal/terlewat (`< Max Loss`) |
| **Jam Sepi (Quiet Hours)** | Tidak ada | Tidak ada | **Larangan Penuh Entri Baru & Re-Entry** — dipisah **Non-Crypto** (ON `21:00–00:00 UTC`) vs **Crypto** (OFF default, dapat diatur) |
| **Kategori BE Exit** | Tidak dipisah | Rawan terhitung Loss (bila minus komisi) atau Win | **Kategori BE Netral Terpisah** (tidak dihitung SL maupun TP; Profit Floor tinggi tetap Win) |
| **Tick Flow Default** | `BST ALL` (Imb + Vol + Spd) | `BST ALL` (pilihan: ALL, ANY, CLM ALL, CLM ANY) | **`BST2` (Default: Vol + Spd tanpa Imbalance)** + ALL, ANY, CLM ALL, CLM ANY |
| **Profit Re-Entry Setelah TP** | Tidak ada | Smart Re-Entry Guard (EMA20, ADX, MaxExt, RunnerClr, Anti-Chop, Delay, Full Burst) | **Unlimited (Paritas V1):** Smart Re-Entry Guard (`SMART: ON/OFF`), Anti-Chop, Delay Bar & Tick Flow Rule (`RE-ENTRY(WIN)`) |
| **Trailing TP** | Tidak ada | RelVol Trailing TP (`[TRAIL TP]`) | **Dual Trailing TP:** RelVol (`[TRAIL TP]`) **+** **Realtime Tick-Burst Trail TP (`[RT TRAIL TP]`)** |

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
  2. **SL & TP Stop Order Dinamis:** Pending Stop Order dipasang tepat di harga SL (**0 buffer**, Bid-to-Bid / Ask-to-Ask) dengan `SL = 0, TP = 0`. Begitu tereksekusi, EA langsung menghitung SL & TP terbaru (mengikuti ATR / Current TR / Range / Target saat itu) lalu langsung memasang Stop Order gelombang berikutnya.
  3. **Failsafe Tanpa Syarat:** Jika posisi kena SL tetapi pending stop gagal terisi (karena slippage/gap/broker reject) padahal masih `< Max Loss`, EA otomatis mengeksekusi Market Order kebalikan tanpa syarat apapun agar siklus benar-benar berlanjut sampai TP atau Max Loss (`3x` loss beruntun = 1x Loss Siklus -> reset risiko ke 1x).

### 2.3 Pemisahan Kategori BE Netral vs Loss & Profit
- **Di V1:** Posisi yang terkena SL di area BE (`Open ± Spread`) bisa salah diklasifikasikan sebagai **Loss** (jika net minus kecil karena komisi/slippage) atau **Win** (memicu Re-Entry secara tidak sengaja).
- **Di ExpV2:** `SBETracking` membedakan secara tegas antara `be_applied` (BE murni `Open ± Spread`) dan `locked_profit_floor` (SL sudah dikunci jauh di profit oleh BE Guard Floor / Runner Lock Stage 1-2).
  - Kena SL saat **BE murni** -> **`[BE NEUTRAL]`** (tidak dihitung SL/Loss, tidak dihitung TP/Win, siklus reset 1x, dicatat terpisah di `BE Neutral` pada laporan `.txt`).
  - Kena SL saat **`locked_profit_floor == true`** -> tetap dihitung **`[PROFIT SL]` (Win)**.

### 2.4 Perbaikan Bug Kritis SMC POI & Sistem Scoring Kualitas
- **Temuan Bug di V1:** Pada `StepSMCStructureBar`, setiap bar tertutup yang menyentuh kotak POI langsung menandai zona sebagai `is_mitigated = true` dan menghapusnya. Akibatnya, saat harga retrace ke Demand dengan candle merah (bar 1), zona langsung dihapus sebelum candle hijau konfirmasi (bar 2) sempat terbentuk — membuat BOS dan CHoCH mendominasi hampir seluruh entri SMC!
- **Perbaikan di ExpV2:**
  - Zona POI menggunakan **Body-Close Invalidation** (baru hangus jika body close menembus keluar zona), bukan single-touch.
  - BOS/CHoCH tidak lagi melakukan *early return* yang menyingkirkan POI.
  - Seluruh kandidat (POI Retracement, BOS/CHoCH, dan NEWS High Impact) diberi **Quality Score** terlebih dahulu (konfirmasi candle bertumpuk, confluence antar-POI, Deep Fibo 61.8%, IDM, HA, kesehatan SL/Spread); skor tertinggi yang menjadi entri, dan tie-breaker hanya dipakai bila skor seri.

### 2.5 Penyederhanaan Sinyal ke Strategi Utuh + News Calendar + Burst 2
- **Di V1:** Memiliki sinyal pola tunggal (ENG, HMR/SS, STOCH, HL-BRK + EMA200 Counter Trend) dan default Tick Flow `BST ALL` (mewajibkan Bid/Ask Imbalance).
- **Di ExpV2:**
  - Sinyal pola tunggal dihapus dari sinyal mandiri dan dipindahkan menjadi **Shared Confirmation Layer** untuk SMC, NEWS, dan strategi masa depan (`futures.md`).
  - Ditambahkan sinyal **NEWS High Impact Only** (MQL5 Economic Calendar + auto-cache `FILE_COMMON\SREV2_NewsCache.bin` untuk Strategy Tester).
  - Ditambahkan mode **`TICK_FLOW_BURST2` (`BST2`: Volume + Speed tanpa Bid/Ask Imbalance)** sebagai **default** untuk entri awal.

### 2.6 Profit Re-Entry Tanpa Batas dengan Paritas Filter V1
- **Di V1:** Re-Entry pasca-TP dijaga oleh **Smart Re-Entry Guard** (EMA20 alignment, `ADX >= MinADX`, `MaxExt ATR`, `Runner Clearance`), **Anti-Chop**, **Delay Bar**, dan **Tick Flow Rule**.
- **Di ExpV2 (Final):** Setelah uji coba penyederhanaan tanpa filter, mekanisme Re-Entry **dikembalikan persis ke kondisi V1** (`RE-ENTRY(WIN)` dengan Smart Re-Entry Guard `SMART: ON/OFF`, Anti-Chop, Delay Bar, serta mengikuti Tick Flow default rule seperti `Burst 2`), sambil tetap mewarisi proteksi baru `ExpV2` (Jam Sepi Non-Crypto/Crypto, Spread Safety, dan pemisahan BE Netral).

### 2.7 Penambahan SL Current True Range, Quiet Hours & Realtime Tick-Burst Trail TP
- **Current True Range (`SL_MODE_CURR_TR`):** Opsi baru SL berbasis `Max(TR Bar 0, TR Bar 1)` × `%`, sementara default tetap `SL_MODE_ATR_PCT`.
- **Quiet Hours (Jam Sepi):** Larangan penuh entri baru & Re-Entry saat jam sepi, dipisahkan otomatis antara **Non-Crypto** (default ON `21:00–00:00 UTC`) dan **Crypto** (default OFF karena pasar 24/7, jam dapat dikonfigurasi).
- **Realtime Tick-Burst Trail TP (`[RT TRAIL TP]`):** Mekanisme tambahan di samping Trail TP lama (`RelVol`). Selama 3 metrik burst realtime `>=` burst entri awal, TP digeser mengikuti kenaikan/penurunan harga tick realtime (throttle `>= Max(1 pip, spread)`), dan saat pertama kali terpicu pada Primary otomatis menggeser SL ke BE & menghapus pending stop.

### 2.8 Pemisahan Input Risk & Transparansi Jurnal
- **Di V1:** Hanya ada 1 input `InpLotValue` sehingga mengganti `InpLotMode` dari Money ke `%` di tab Inputs tanpa mengubah angkanya berisiko mengubah `$50` menjadi `50%`.
- **Di ExpV2:** Dipisahkan menjadi 3 kolom (`InpRiskMoney`, `InpRiskPct`, `InpFixedLot`) dan seluruh log EA diperkaya dengan keterangan mata uang, persentase, pengali Martingale, dan Lot.
