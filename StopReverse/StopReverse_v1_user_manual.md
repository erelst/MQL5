# Panduan Pengguna Stop-Reverse v1 Trader (User Manual)

**Stop-Reverse v1** (`StopReverse_v1.mq5`) adalah versi penyatuan Exp + ExpP: stop-reverse dengan Martingale, **SMC + 8 POI**, beberapa sinyal non-SMC (HL-BRK, STOCH, ENG, HMR/SS), batas loss per jenis sinyal, re-entry pasca profit, trailing TP, dan laporan bulanan. Default timeframe aturan: **M1**.

Panduan di bawah tetap detail seperti rilis v1. Untuk fitur terbaru (Dual-Layer penuh, News, BST terintegrasi), gunakan **[`StopReverse_ExpV2_user_manual.md`](StopReverse_ExpV2_user_manual.md)**.

---

## Untuk siapa v1?

- Trader yang sudah nyaman dengan dasbor Stop-Reverse dan ingin **SMC lama + multi-sinyal** tanpa kompleksitas ExpV2.
- Akun **Hedging**, Magic `883402`, state `SREXP_Rules_*.bin`.

Versi v1 tidak menerima update gate zona PRD (`HybridSMC_PrdZones.mqh`) seperti ExpV2 / Hybrid Grid-Hedge.

---

## Ringkasan fitur utama

Pembatasan loss per jenis sinyal + jeda sesi, mesin SMC FULL/INCREMENTAL (OB, FVG, RBR, DBD, DBR, RBD, BB, IFVG), filter EMA 200, pending stop di level SL (hardcoded spread), re-entry, notifikasi DD 20%, trailing TP, laporan `.txt` bulanan.

---

## 1. Identitas Terpisah (`StopReverse_v1`), Persiapan Akun, dan Dasbor Interaktif

Stop-Reverse v1 Trader berdiri sepenuhnya terpisah dari versi dasar (`StopReverse_base.mq5`) sehingga aman apabila dijalankan pada akun yang sama:

* **Magic Number:** `883402` (tag komentar broker 5 segmen `SXP|R<id>|W<wave>|<role>|<SIG>`, contoh: `SXP|R1|W0|P1|SMC[DBD]`, `SXP|R1|W0|P1[CONT]|SMC[DBR]+HA`, `SXP|R1|W0|P1|ENG+S+HA`, atau `SXP|R1|W1|RN|HLBRK+HA`; seluruh variasi maksimal 31 karakter agar terbaca utuh tanpa terpotong MetaTrader 5).
* **Penyimpanan State:** `SREXP_Rules_<NomorAkun>.bin` (skema versi 10 yang tetap kompatibel membaca versi 3–9; menyimpan konfigurasi lengkap termasuk pilihan terpisah 5 sinyal `ANY` dan 4 paket `COMBO`, penghitung loss dan status jeda sesi masing-masing jenis sinyal, status kunci siklus menunggu Stop Order, detail BE Guard, penguncian bertahap Runner, Anti-Pingpong, Re-Entry, status siklus berjalan beserta nama & detail sinyal pemicunya, mode re-entry, hitungan loss siklus, jeda sesi, patokan balance DD `20%`, serta rekor *Max Equity Drawdown* bulanan). Pada mode **Strategy Tester / Optimization**, baca/tulis file `.bin` otomatis dinonaktifkan agar setiap sesi backtest dimulai bersih dari deposit awal tanpa terbawa sisa balance pengujian sebelumnya.
* **Pengaturan Bawaan Eksperimen (`Default M1`):** Timeframe default menggunakan **`1 Menit` (`PERIOD_M1`)**; batas **`MAX LOSS` = `3` kali berturut-turut** (`1× → 3× → 9×`), **`RUNNER 1/3`** dengan pilihan **`2× RR`** atau **`NO TP` + penguncian profit bertahap (`1,5× TP1 → +0,5× TP1`, lalu `2,5× TP1 → 1,0× TP1`)**, **`CONT: ON (SL > PROFIT)` aktif**, serta paket **Anti-Pingpong** (`CHOP: ON`, `W1+ TPx: 0.80`) dengan penempatan **Pending Stop Order Tepat di Level SL (`Exact SL Stop: HC` di Tab 4, `0%` buffer)** serta **`MIN SL/SPD` default `2.0`**. Seluruh notifikasi Push (`OPEN`, `TP (MONEY)` yang mencakup `[TP HIT]`, `[PROFIT SL]` dari penguncian Runner/BE Floor, dan `[PROFIT EXIT]` dari *Rejection Kill-Switch*, serta `SL (MAX)` saat mencapai Max Loss) melacak transaksi langsung dari deal pembukaan posisi sehingga tetap terkirim akurat meskipun server broker mengisi `DEAL_MAGIC = 0` pada deal penutupan, dan selalu menyertakan **Simbol, Timeframe, serta jenis dan detail sinyal** pemicunya (`SMC[BOS]`, `SMC[CHOCH]`, `SMC[OB]`, `SMC[FVG]`, `SMC[RBR]`, `SMC[DBD]`, `SMC[DBR]`, `SMC[RBD]`, `SMC[BB]`, `SMC[IFVG]`, `HL-BRK`, `ENG`, `HAMMER`/`SHOOTING`, `STOCH`, `COMBO[SMC[DBD]+HA]`, `COMBO[HL-BRK+HA]`, `COMBO[ENG+STOCH+HA]`, `COMBO[HAMMER+STOCH+HA]`, `COMBO[SHOOTING+STOCH+HA]`, atau `RE-ENTRY(WIN)`).
* **Syarat Akun:** Wajib menggunakan akun MetaTrader 5 bertipe **Hedging** agar pembagian 2 entri (`2/3` & `1/3`) dan Stop Order kebalikan dapat berjalan terpisah.

Pada dasbor interaktif, **seluruh pengaturan strategi kini tersinkronisasi 1-banding-1 antara parameter `Inputs` EA dan UI Interaktif** — termasuk saklar master `ALL ACTIVE`/`ALL PAUSED` (menjeda sementara tanpa mereset siklus), tiga tombol Push Notifikasi UI (`[x] OPEN`, `[x] SL (MAX)`, `[x] TP (MONEY)` yang *default*-nya mengikuti `InpNotifOpen`/`InpNotifSL`/`InpNotifTP`), form pengaturan lengkap dalam 4 tab (Tab `1. TRADE & SIG` dengan tombol sinyal `ANY` dan `COMBO` yang terpisah penuh, Tab `2. MART & BE` dengan baris **`BE/RUN`** untuk **`DCY`** *Decaying Target*, **`KILLSW:ON/OFF`**, **`LK1`/`LK2`** *Stepped Runner Lock*, **`RNx`** rasio RR Runner `1/3`, serta baris **`TRAIL TP`** dengan **`CYC LIM`** batas kekalahan siklus, Tab `3. FILTERS` untuk **`DELAY`**, **`START`**, dan **`TICK FLOW`** lengkap dengan **`BST`** & logika `BST/CLM ALL/ANY`, serta Tab `4. PINGPONG & RE` untuk **`SAFETY`**, **`PINGPONG`** dengan **`ADX`** & **`RAT`**, **`RE-ENTRY`** dengan **`RE: ON/OFF`**, **`SMART: ON/OFF`**, **`EMA EXT`**, **`RN CLR`**, serta **`BUY BOUND`** / **`SELL BOUND`** dengan *default* input `InpDefaultBuyBound` / `InpDefaultSellBound`), serta kotak *Live Preview* (yang menampilkan **DD berjalan terhadap balance siklus profit terakhir**, statistik siklus bulan ini, serta nama file laporan bulanan). Klik manual tombol status baris dari `PAUSED` → `ACTIVE` membersihkan pending Stop Order milik rule tersebut serta mereset siklus, penghitung loss seluruh sinyal, status re-entry, cooldown, dan jeda sesi kembali ke awal.

---

## 2. Pengertian "Siklus", 5 Sinyal (`OHLC` vs `HA`), & Tiga Lapisan Proteksi Loss

Di dalam EA ini, **1 Siklus** adalah rangkaian transaksi mulai dari Entri Awal (Gelombang 0) hingga berakhir pada salah satu dari dua hasil:

* **Siklus Profit:** Entri Awal (`W0`) atau Entri Utama (`2/3`) pada gelombang mana pun (`W1..W3`) menutup profit di TP (atau penutupan profit oleh *Rejection Kill-Switch*). Risiko kembali ke `1×`, hitungan loss siklus direset ke `0`, dan balance saat itu dicatat sebagai patokan *Last Profit Cycle Balance*.
* **Siklus Loss:** Rangkaian kalah berturut-turut hingga menyentuh batas **`MAX LOSS`** (bawaan `3` entri/gelombang: `1× → 3× → 9×`). Risiko direset kembali ke `1×` dan hitungan **`Loss Siklus`** bertambah satu.

### Tiga Lapisan Proteksi Loss yang Berjalan Bersamaan

Untuk mencegah kerugian beruntun baik pada satu gelombang Martingale, satu jenis sinyal tertentu, maupun keseluruhan rule, EA menerapkan **tiga lapisan pembatas loss** secara bersamaan:

1. **Lapisan 1 — `MAX LOSS` per Siklus (`3×` Entri Loss Berturut-Turut dalam 1 Siklus):** Membatasi rangkaian pemulihan Martingale dalam satu siklus (`W0 → W1 → W2`, bawaan `3` entri). Begitu gelombang terakhir menyentuh SL, siklus ditutup rugi, risiko direset ke `1×`, dan jeda bar (`MAXLOSS CD(b)`) aktif.
2. **Lapisan 2 — `Loss Siklus` Global per Rule (`CYC LIM`, bawaan `3×` Loss Siklus Berturut-Turut):** Melacak seluruh siklus yang berakhir rugi berturut-turut pada rule tersebut tanpa memandang sinyal pembukanya. Jika mencapai batas `CYC LIM` (`3`), seluruh rule dijeda hingga pembukaan sesi market berikutnya (`WAIT LDN`/`NY`/`ASIA` untuk TF `< H1`, atau `WAIT NEXTDAY` untuk TF `>= H1`), dan kembali ke `0` setiap ada 1 siklus profit.
3. **Lapisan 3 — Pembatasan `3×` Loss Berturut-Turut per Jenis Sinyal (`max_loss`) + Jeda Sesi Terbatas pada Sinyal Terkait:**
   * Setiap kelompok jenis sinyal memiliki penghitung kekalahan berturut-turut dan jadwal jeda sesi sendiri di dalam tiap rule, dengan batas maksimal yang otomatis mengambil nilai **`max_loss`** rule tersebut (bawaan `3`).
   * **Kelompok jenis sinyal yang dilacak terpisah:** **`SMC+POI`** (mencakup seluruh sub-tipe `SMC[...]` di `ANY` maupun `SMC[...]+HA` di `COMBO`), **`HL-BRK`** (`HL-BRK` / `HL-BRK+HA`), **`ENG`** (`ENG` / `ENG+S+HA`), **`HMR/SS`** (`HAMMER`/`SHOOTING` / `HMR+S+HA`/`SS+S+HA`), dan **`STOCH`**.
   * **Isolasi penuh antar-sinyal:** Jika Sinyal A (misalnya `ENG`) mengalami loss, hanya penghitung milik `ENG` yang bertambah `+1`. Apabila di sela-sela waktu Sinyal B (misalnya `SMC[DBD]` atau `HL-BRK`) membuka posisi—baik berakhir profit maupun loss—penghitung milik `ENG` **tidak ter-reset dan tidak tercampur**. Penghitung suatu sinyal baru kembali ke `0` ketika **sinyal itu sendiri** menghasilkan siklus profit atau masa jeda sesinya sudah berakhir.
   * **Pembatasan terbatas pada jenis sinyal terkait:** Begitu suatu jenis sinyal mencapai batas `max_loss` (`3×` loss berturut-turut), **hanya jenis sinyal tersebut saja** yang diblokir sementara hingga pembukaan sesi market berikutnya (mengikuti aturan sesi TF rule), sedangkan jenis sinyal lainnya pada rule yang sama tetap aktif dan bebas membuka entri.

### Cara Kerja 5 Sinyal (`ANY` vs `COMBO + HA`), Urutan Prioritas, Peran OHLC vs HA, & Filter `EMA 200` Non-SMC

* **Peran Candle Biasa (`OHLC`) vs Heikin Ashi (`HA`):** Seluruh pendeteksian pola utama (**struktur & 8 zona POI `SMC+POI`, Break High/Low Terdekat `HL-BRK`, Engulfing, Hammer/Shooting Star, dan Stochastic**) pada mode **`ANY`** maupun **`COMBO`** **selalu membaca data candle biasa (`OHLC` standar)** dari timeframe rule (`CopyRates` dan `iStochastic`). **Heikin Ashi (`HA`) tidak pernah menggantikan deteksi pola candle biasa** — `HA` hanya bekerja sebagai **lapisan konfirmasi akhir** khusus pada mode **`COMBO (AND + HA)`**.
* **Urutan Prioritas Jika Beberapa Sinyal Terpicu Bersamaan & Jaminan Bebas Saling-Blokir:** Seluruh sinyal aktif dievaluasi secara independen dan sinyal mana pun yang muncul paling cepat dengan seluruh syarat terpenuhi langsung membuka entri (sinyal non-Stochastic tidak pernah ditahan oleh kesiapan Stochastic, dan pengecekan `min_sl_spread_mult` dilakukan per kandidat sehingga satu kandidat dengan SL terlalu sempit tidak memblokir kandidat valid lain pada candle yang sama). Apabila beberapa sinyal terpenuhi tepat pada candle evaluasi yang sama, EA memakai urutan prioritas berikut:
  1. **`SMC+POI`** (`SMC[<DETAIL>]` di `ANY` / `COMBO[SMC[<DETAIL>]+HA]` di `COMBO` — diprioritaskan paling atas agar candle konfirmasi seperti Engulfing/Hammer yang muncul di dalam zona POI tetap tercatat sebagai entri SMC beserta detailnya).
  2. **`HL-BRK`** (`HL-BRK` di `ANY` / `COMBO[HL-BRK+HA]` di `COMBO`).
  3. **`STOCH`** (`STOCH` — khusus mode `ANY`, ditempatkan sebelum `ENG`).
  4. **`ENG`** (`ENG` di `ANY` / `COMBO[ENG+STOCH+HA]` di `COMBO` — Prioritas #3 di `COMBO`, #4 di `ANY`).
  5. **`HMR/SS`** (`HAMMER`/`SHOOTING` di `ANY` / `COMBO[HAMMER+STOCH+HA]` atau `COMBO[SHOOTING+STOCH+HA]` di `COMBO` — Prioritas #4 di `COMBO`, #5 di `ANY`).
* **Pemisahan Saklar Sinyal `ANY` vs `COMBO` di `Inputs` & UI:** Seluruh saklar sinyal pada grup `SIGNALS & ATR SETTINGS` dipisahkan secara eksplisit:
  * **`InpDefaultSigMode`:** Menentukan mode sinyal utama (`SIGNAL_MODE_ANY` atau `SIGNAL_MODE_COMBO`).
  * **Saklar Mode `ANY (OR)` (hanya berlaku saat mode `ANY`):** `InpAnySigEng` (`ENG`), `InpAnySigHmrSS` (`HMR/SS`), `InpAnySigStoch` (`STOCH`), `InpAnySigHLBreak` (`HL-BRK`), dan `InpAnySigSMC` (`SMC+POI`).
  * **Saklar Mode `COMBO (AND + HA)` (hanya berlaku saat mode `COMBO`):** `InpComboSigEng` (`ENG+S+HA`), `InpComboSigHmrSS` (`HMR+S+HA`), `InpComboSigHLBreak` (`HL-BRK+HA`), dan `InpComboSigSMC` (`SMC+HA`).
* **Pemisahan Penuh Sinyal SMC vs Non-SMC (`EMA 200` Terpadu untuk Non-SMC):**
  * **Pada Sinyal `SMC+POI`:** Jalur Retracement POI tetap menggunakan filter **`50.0%` Fibonacci** dari kaki struktur SMC (*Discount* `<= 50%` BUY / *Premium* `>= 50%` SELL) **dan wajib** menyentuh zona POI *fresh* serta muncul konfirmasi candle, sedangkan jalur Breakout `BOS`/`CHoCH` berjalan tanpa filter Fibonacci.
  * **Pada Seluruh Sinyal Non-SMC (`HL-BRK`, `STOCH`, `ENG`, `HMR/SS` di mode `ANY` maupun `COMBO`):** Seluruh ketergantungan pada struktur maupun Fibonacci SMC telah dilepas sepenuhnya. Keempat sinyal non-SMC kini memakai satu filter tren **`EMA`** terpadu (`InpNonSMCEmaPeriod`, bawaan **`EMA 200`**) yang diatur melalui **`InpNonSMCEmaMode`**:
    * **`NONSMC_EMA_COUNTER_TREND` (Default — *Counter Trend*):** BUY hanya diizinkan saat `Close < EMA 200` dan SELL saat `Close > EMA 200`.
    * **`NONSMC_EMA_WITH_TREND` (Searah Tren Makro):** BUY hanya diizinkan saat `Close > EMA 200` dan SELL saat `Close < EMA 200`.
    * **`NONSMC_EMA_OFF`:** Bebas tanpa filter `EMA 200`.
  * **Tidak berlaku untuk:** `RE-ENTRY(WIN)` (yang memiliki penjaga `EMA(20)` + `ADX` tersendiri).
* **5 Pilihan Sinyal Masuk (Diurutkan Sesuai Prioritas):** Hanya digunakan untuk membuka posisi pada **siklus pertama** (termasuk setelah reset manual `PAUSED` → `ACTIVE`), setelah siklus berakhir impas/BE, atau **setelah siklus terakhir berakhir rugi (Max Loss)**:
  * **Mode `ANY (OR)` (5 Sinyal Mandiri Berbasis `OHLC` Tanpa Syarat `HA`):**
    1. **`SMC+POI` (Prioritas #1 — Pilihan Mesin `FULL` / `INCREMENTAL` & 8 Zona POI S&D — OHLC):** Mengambil mesin pendeteksi struktur pasar dan area POI SMC secara utuh beserta pencatatan sub-jenis pemicunya pada komentar order, notifikasi Push, dan alert (sementara eksekusi order, SL/TP, Stop-Reverse Martingale, Split `2/3 & 1/3`, BE Guard, Trail TP, Tick Flow, Anti-Chop, dan Profit Re-Entry tetap sepenuhnya memakai mesin `StopReverseExpP`):
       * **Opsi Mode Mesin SMC (`InpSMCEngineMode`, Default `SMC_ENGINE_FULL`):**
         * **`SMC_ENGINE_FULL` (Default — Full Scan per Bar Baru):** Memindai ulang struktur dari riwayat (`InpSMCHistoryBars`, bawaan `1500` bar) setiap pergantian candle baru (dan di-*cache* per tick selama candle berjalan agar tidak berat), sehingga seluruh kaki struktur dan zona POI selalu dibangun ulang secara utuh tanpa potensi pergeseran estafet.
         * **`SMC_ENGINE_INCREMENTAL` (`O(1)` per Bar):** Melakukan *seed* historis 1× di awal lalu memperbarui struktur secara inkremental per candle baru.
       * **Validasi Inducement (`IDM`) — Opsi Saklar Terpisah & Pencarian Terdekat (Mundur + Dinamis ke Depan):**
         * Parameter kontrol di `Inputs` (dapat diuji/dioptimasi terpisah dan otomatis me-refresh cache inkremental SMC):
           * **`InpSMCIdmAtrMult` (bawaan `0.50`):** Jarak minimal pullback `IDM` dalam kelipatan `ATR(14)` TF Rule dari calon `High`/`Low` (isi **`0.0`** untuk menonaktifkan filter jarak ATR sepenuhnya).
           * **`InpSMCIdmRequirePivot` (bawaan `false` / MATI):** Jika diaktifkan (`true`), candle `IDM` wajib membentuk **pivot pullback menonjol** (`Low` lebih rendah dari candle kiri & kanannya pada tren naik; `High` lebih tinggi dari candle kiri & kanannya pada tren turun).
           * **`InpSMCIdmNoInsideBar` (bawaan `false` / MATI):** Jika diaktifkan (`true`), candle *inside bar* (terkurung di dalam rentang `High–Low` candle sebelumnya) ditolak sebagai kandidat `IDM`—dan jika `InpSMCIdmRequirePivot` juga aktif, pembanding kiri-kanan ikut melewati *inside bar*.
         * Syarat dasar & pencarian mundur/ke depan: Pullback minimal **2 candle** dan belum tersapu; apabila kandidat terdekat gagal memenuhi syarat aktif (jarak ATR, *inside bar*, atau pivot), sistem otomatis **memindai mundur ke belakang** sampai menemukan `IDM` valid terdekat yang masih utuh. Selama `IDM` tersebut belum tersapu, apabila di depan terbentuk pullback baru yang memenuhi seluruh syarat aktif dan lebih dekat ke calon `High`/`Low`, `IDM` baru tersebut otomatis menjadi `IDM` valid aktif.
         * Syarat terambil: Sah apabila harga menyentuh level harga yang sama persis (*Equal High/Low*) atau menyapunya dengan ekor (*wick sweep*), tanpa perlu menunggu body close.
       * **Validasi `BOS` & `CHoCH`:** `BOS` baru aktif setelah `IDM` pada gelombang tren tersebut terambil. Baik `BOS` maupun `CHoCH` **wajib Body Break**; jika hanya tersapu ekor (*wick sweep*), level target otomatis bergeser ke ujung wick baru. Begitu `CHoCH` terkonfirmasi, seluruh zona POI dari tren sebelumnya langsung dihapus.
       * **8 Zona POI Supply & Demand & Mitigasi Individual:** Memetakan **Order Block (`OB`)**, **Fair Value Gap (`FVG`)**, **Rally-Base-Rally (`RBR`, 1–3 candle base continuation)**, **Drop-Base-Drop (`DBD`, 1–3 candle base continuation)**, **Drop-Base-Rally (`DBR`, 1–3 candle base pivot demand reversal)**, **Rally-Base-Drop (`RBD`, 1–3 candle base pivot supply reversal)**, **Breaker Block (`BB`, bekas OB gagal yang ditembus body break lalu berbalik fungsi menjadi Supply/Demand)**, dan **Inversion Fair Value Gap (`IFVG`, bekas FVG lawan yang tertembus body break lalu berbalik fungsi menjadi Supply/Demand)**. Setiap zona dilacak terpisah (*single-touch*): sekali tersentuh harga langsung hangus (`is_mitigated = true`), sementara zona berlapis lain tetap berstatus *fresh*. Jika beberapa zona *fresh* bertumpuk pada candle sentuhan yang sama, pencatatan detailnya memprioritaskan `DBR`/`RBD` → `RBR`/`DBD` → `BB`/`IFVG` → `OB` → `FVG`.
       * **2 Jalur Pemicu di Dalam 1 Sinyal `SMC+POI`:**
         * **Jalur Breakout `BOS` & `CHoCH` (Tanpa Filter Fibo `50%`):** Terpicu langsung ketika candle evaluasi melakukan **Body Break** menembus level target `CHoCH` (`SMC[CHOCH]`) atau `BOS` pasca-IDM (`SMC[BOS]`) searah, dengan anchor SL seragam dari harga entri (`entry_p`).
         * **Jalur Retracement Area POI *Fresh* (Wajib Filter Fibo `50%` & Konfirmasi Sinyal — Tidak Langsung Open):** Posisi baru terbuka jika searah tren aktif (`BULLISH` BUY / `BEARISH` SELL), zona POI masih *fresh* dan lolos filter **50% Fibonacci** (*Discount* untuk BUY / *Premium* untuk SELL), harga menyentuh zona POI pada candle evaluasi, **DAN** muncul salah satu konfirmasi bawaan EA (**Strong Engulfing** `OR` **Strong Hammer/Shooting Star** `OR` **Stochastic** dengan lookback OB/OS terbaru + cek M1 proporsional). Anchor SL memakai low/high candle konfirmasi.
       * **Sinkronisasi Delay Mode EA:** Evaluasi candle pemicu terakhir mengikuti **`shift` milik Delay Mode rule** (`shift = 1` pada `TF CLOSE`, atau `shift = 0` sebagai *snapshot* pada `% TF PROGRESS`).
    2. **`HL-BRK` (Prioritas #2 — Break High / Low Terdekat + Filter `EMA 200` & *Compression* — OHLC, Tanpa SMC/IDM/POI/Fibo):** Mengikuti filter tren `EMA 200` terpadu (`InpNonSMCEmaMode`: *Counter Trend* default / Searah Tren / `OFF`) tanpa menyentuh struktur SMC. Sebelum breakout, bila filter *Compression / Squeeze* aktif (`InpHLBreakUseComp = true`), rata-rata rentang (`High - Low`) dari `InpHLBreakCompBars` candle terakhir sebelum bar evaluasi (bawaan `4` bar) wajib rapat (`<= InpHLBreakCompAtrMult × ATR(14)`, bawaan `0.70 × ATR` TF Rule). Selanjutnya sistem memindai mundur hingga `InpHLBreakLookback` (bawaan `50` bar) untuk mencari **Swing High terdekat** (untuk BUY) atau **Swing Low terdekat** (untuk SELL) yang terkonfirmasi **`InpHLBreakSwingBars`** (bawaan **`4` bar kiri-kanan**) dan masih 100% utuh terhadap *wick* (belum pernah tersapu `High > SwingHigh` untuk BUY maupun `Low < SwingLow` untuk SELL pada candle-candle perantara). Evaluasi candle pemicu tetap mengikuti **`shift` milik Delay Mode rule** (`Close > Open` & `Close > NearestHigh` untuk BUY; `Close < Open` & `Close < NearestLow` untuk SELL), tanpa pembatasan rasio ekor/body tambahan, dengan anchor SL seragam dari harga entri.
    3. **`STOCH` (Prioritas #3 — Stochastic Murni — OHLC + Filter `EMA 200`):** `%K < 20` berbelok naik untuk BUY / `%K > 80` berbelok turun untuk SELL pada bar sinyal (untuk `M5+` wajib konfirmasi M1 OB/OS proporsional), wajib lolos Filter `EMA 200` (`InpNonSMCEmaMode`).
    4. **`ENG` (Prioritas #4 — Strong Engulfing Reversal — OHLC + Filter `EMA 200`):** Candle lawan diikuti candle pembalikan yang menutup/menembus ekstrem bar sebelumnya dengan tubuh lebih kuat (`> InpBodyRatioMult ×` tubuh bar sebelumnya), wajib lolos Filter `EMA 200` (`InpNonSMCEmaMode`).
    5. **`HMR/SS` (Prioritas #5 — Strong Hammer / Shooting Star — OHLC + Filter `EMA 200`):** Ekor penolakan minimal `55%` total range, ekor lawan maksimal `15%`, menyapu low/high bar sebelumnya, wajib lolos Filter `EMA 200` (`InpNonSMCEmaMode`).
  * **Mode `COMBO (AND + HA)` (4 Paket Konfirmasi — Pola Tetap `OHLC` + Filter `HA`, Diurutkan Sesuai Prioritas):**
    1. **`SMC + POI + HA` (Prioritas #1 — Detail `COMBO[SMC[...]+HA]`):** Sinyal `SMC+POI` (`OHLC`) **AND** **HA Reversal** (`cur_ha_size < prev_ha_size` **ATAU** hijau/merah).
    2. **`HL-BRK + HA` (Prioritas #2):** Break High / Low Terdekat dengan filter `EMA 200` terpadu (`InpNonSMCEmaMode`) + *Compression* (`OHLC`, `InpHLBreakSwingBars = 4`, swing utuh terhadap *wick*, tanpa SMC dan tanpa Stochastic) **AND** **HANYA warna HA searah** momentum breakout (**hijau** untuk BUY dan **merah** untuk SELL — *disengaja tanpa syarat ukuran HA lebih kecil*).
    3. **`ENG + STOCH + HA` (`ENG+S+HA`, Prioritas #3):** Strong Engulfing (`OHLC`) **AND** Filter `EMA 200` (`InpNonSMCEmaMode`) **AND** Stochastic (`%K` pernah di `< 20` / `> 80` dalam `1..InpStochRecentBars` bar terakhir + berbelok searah, M5+ cek M1 proporsional) **AND** **HA Reversal** (`cur_ha_size < prev_ha_size` **ATAU** hijau/merah).
    4. **`HMR/SS + STOCH + HA` (`HMR+S+HA` / `SS+S+HA`, Prioritas #4):** Strong Hammer / Shooting Star (`OHLC`) **AND** Filter `EMA 200` (`InpNonSMCEmaMode`) **AND** Stochastic (`%K` pernah di `< 20` / `> 80` dalam `1..InpStochRecentBars` bar terakhir + berbelok searah, M5+ cek M1 proporsional) **AND** **HA Reversal** (`cur_ha_size < prev_ha_size` **ATAU** hijau/merah).
* **Siklus Lanjutan Pasca-Profit (`RE:BUY` / `RE:SELL`) & Pengaman Cerdas (`SMART: ON/OFF`):** Jika `RE: ON` aktif, setelah siklus berakhir profit, siklus berikutnya langsung menyiapkan `W0` searah kemenangan terakhir (`P1[RE]|RE`) selama lolos `EMA(20)`, `ADX(14) >= ADX`, jarak `<= EMA EXT × ATR`, dan jarak `>= RN CLR × ATR` dari `1/3 Runner` yang masih terbuka.

### Penempatan Pending Stop Order Terkalkulasi Spread (*Hardcode*) & Kunci Siklus Menunggu Stop Order

Untuk memastikan setiap kali posisi terkena Stop Loss maka Pending Stop Order pembaliknya langsung tereksekusi dengan akurat, mekanisme Stop Order pada `StopReverse_v1` diatur secara **hardcode** sebagai berikut:

1. **Sinkronisasi Penuh dengan Harga Eksekusi `Bid` / `Ask` dan Spread:**
   * Pada MetaTrader 5, posisi **`BUY`** ditutup SL oleh harga **`Bid`** (dan order **`SELL_STOP`** juga dipicu oleh **`Bid`**), sedangkan posisi **`SELL`** ditutup SL oleh harga **`Ask`** (dan order **`BUY_STOP`** juga dipicu oleh **`Ask`**).
   * Opsi buffer ATR manual telah dihapus dan digantikan penempatan tepat di level SL (`Exact SL Stop: HC` di Tab `4. PINGPONG & RE`, `0%` buffer): harga pemicu (*trigger*) Pending Stop Order dipasang **tepat di level harga SL gelombang sebelumnya (`wave_sl_price`)** (hanya disesuaikan bila jaraknya lebih kecil dari `SYMBOL_TRADE_STOPS_LEVEL` broker), sedangkan SL milik Stop Order dipasang pada harga buka gelombang sebelumnya (`wave_open_price`, yang sudah mencakup selisih spread antara `Ask` pembukaan `BUY` dan `Bid` pembukaan `SELL`), dan TP dihitung lengkap dengan spread aktual. Dengan demikian, pada tick yang sama ketika harga menyentuh SL gelombang berjalan, Pending Stop Order kebalikannya langsung terpicu tanpa tertinggal oleh selisih spread.
2. **Kunci Siklus Menunggu Stop Order (`wave_loss_counted`):**
   * Begitu gelombang berjalan (`W0` atau `W1`) tertutup di SL sementara Pending Stop Order gelombang berikutnya (`W1` atau `W2`) masih aktif menggantung, EA mencatat kerugian gelombang tersebut **tepat satu kali** dan menahan siklus dalam status menunggu pemicu Stop Order (`cycle_active = true`), sehingga Pending Stop Order tidak pernah terhapus secara prematur sebelum harga menyentuhnya.

### Paket Anti-Pingpong & Mengapa News Tetap Dipertahankan (`PINGPONG`)

Dorongan *news* yang besar dalam satu arah (*directional expansion*) menjadi salah satu sumber profit utama bagi sistem *Stop-Reverse* + `1/3 Runner No TP` — karena itu **EA ini sengaja tidak memblokir jam berita (*no news blackout*)**, dan hanya menyaring pasar datar sempit melalui **`CHOP: ON / OFF`** (`ADX(14) < ADX` dan `ATR(14) < RAT × ATR(50)` untuk entri awal `W0`/`RE-ENTRY`) serta target cepat **`W1+ TPx`** (`0.80 × RR`) pada gelombang pemulihan `W1`/`W2`.

---

## 3. Jeda Sesi Market Setelah 3× Loss Berturut-Turut (Rule & Per Sinyal)

Aturan jadwal pembukaan sesi berikut berlaku baik untuk **Jeda Sesi Global Rule** (saat `CYC LIM` tercapai) maupun **Jeda Sesi Khusus per Jenis Sinyal** (saat satu jenis sinyal mencapai `max_loss` kekalahan berturut-turut):

* **Timeframe di bawah H1 (`M1, M5, M15, M30`) → Lanjut di Pembukaan Sesi Berikutnya (UTC/WIB):**
  * Loss ke-3 pada **Sesi Asia** (`00:00–07:59 UTC` / `07:00–14:59 WIB`) → lanjut **London Open** (`08:00 UTC` / `15:00 WIB`, tampil `WAIT LDN`).
  * Loss ke-3 pada **Sesi London** (`08:00–12:59 UTC` / `15:00–19:59 WIB`) → lanjut **New York Open** (`13:00 UTC` / `20:00 WIB`, tampil `WAIT NY`).
  * Loss ke-3 pada **Sesi New York** (`13:00–23:59 UTC` / `20:00–06:59 WIB`) → lanjut **Asia Open keesokan harinya** (`00:00 UTC` / `07:00 WIB`, tampil `WAIT ASIA`).
* **Timeframe H1 ke atas (`H1, H4, D1`) → Berhenti Hingga Keesokan Harinya:**
  * Lanjut pada pembukaan hari berikutnya (`00:00 UTC` / `07:00 WIB`, tampil `WAIT NEXTDAY`).

---

## 4. Notifikasi Push Hardcode Drawdown `>= 20%` & Saran Penarikan 90%

EA memantau *Equity* secara real-time terhadap **Balance siklus profit terakhir** (`g_last_profit_cycle_balance`). Fitur ini bersifat **wajib dan *hardcode*** — tetap mengirim *Push Notification* ke MT5 Mobile meskipun seluruh tombol notifikasi di UI dimatikan atau saat saklar master sedang di-`ALL PAUSED`. Begitu **Drawdown mencapai `>= 20%`**, EA mengirim pesan berisi persentase drawdown, *Equity*, *Balance*, dan **saran penarikan (*Withdrawal*) sebesar 90% dari Balance saat ini** dalam mata uang akun dengan pemisah titik ribuan (contoh: `1.250.000,00 USC` atau `900.000,00 IDR`).

---

## 5. Adaptasi Trailing TP dari Multirule, BE Entri 2/3 & 1/3, dan Hapus Stop Order

* **Pemicu Trail TP (`TRAIL TP`, `EXT%`, `RELVOL`):** Ketika posisi memiliki TP (`> 0`), sisa jarak ke TP `<= EXT%`, lonjakan volatilitas `RelVol >= threshold` (EWMA TR pada TF Rule), dan lilin berjalan tidak membentuk jarum penolakan besar (`> 50%`), garis TP diperpanjang searah profit.
* **Saat Trail TP Entri 2/3 (`Primary` / `W0`) Terpicu:** SL Entri `2/3` digeser ke BE (`Harga Buka ± Spread`), seluruh Pending Stop Order kebalikan yang masih menggantung langsung dihapus (`OrderDelete`), dan SL Entri Sisa `1/3 Runner` ikut dinaikkan ke BE (`Harga Buka ± Spread`).
* **Sinergi 3 Guard (`BE GUARD`) & Baris `BE/RUN` (`DCY`, `KILLSW`, `LK1`, `LK2`, `RNx`):** Begitu posisi berada di BE, **Guaranteed Floor**, **Decaying Target** (`DCY` bar), dan **Rejection Kill-Switch** (`KILLSW`) langsung aktif mengawal posisi, bersama penguncian bertahap Runner `1/3` No TP (`LK1` default `1.5× → 0.5× TP1`, `LK2` default `2.5× → 1.0× TP1`) dan rasio RR Runner (`RNx` default `2.0`).

---

## 6. Laporan Statistik Real-Time Bulanan ke File `.txt`

EA secara otomatis membuat dan memperbarui laporan teks di `MQL5/Files/SREXP_Report_YYYY-MM.txt` (dipisah hanya berdasarkan tahun dan bulan) secara **real-time** setiap posisi tertutup, siklus berakhir, atau rekor *Max Equity Drawdown* baru, memuat identitas rule, ringkasan performa (*Net Profit*, *Return %*, *Profit Factor*, *Expected Payoff*, *Recovery Factor*, *Max Equity/Balance DD*), statistik trade (*Winrate*, *Long/Short*, *Actual RR*, *Streaks*), statistik siklus (*Winrate Siklus*, distribusi `W0..W3+`, jumlah Jeda Sesi & Alert DD 20%), serta rincian per simbol & timeframe.

## Pembaruan Terbaru: Mode Tick Flow (`BST/CLM` `ALL/ANY`) & Cooldown Berbasis Bar

* **Tick Flow Logic (`InpTickFlowLogic` / tombol `TF: BST ALL` | `TF: BST ANY` | `TF: CLM ALL` | `TF: CLM ANY` di Tab `3. FILTERS`):** Mendukung konfirmasi lonjakan (*Burst*) maupun ketenangan (*Calm*) dengan logika `ALL (AND)` atau `ANY (OR)` terhadap *Bid/Ask Imbalance*, *Tick Volume Spike*, dan *Tick Speed*.
* **Post-Max-Loss Cooldown Berbasis Bar (`InpMaxLossCooldownBars` / `MAXLOSS CD(b)`):** Jeda dalam satuan jumlah bar TF Rule (default `3` bar, `0 = Off`) setelah siklus menyentuh Max Loss.
* **Continuation Langsung Aktif Saat Semua Posisi Sudah BE (`CONT: ON (SL > PROFIT)`):** Begitu seluruh posisi terbuka milik suatu rule sudah memiliki SL di zona profit (`SL > Open` untuk BUY / `SL < Open` untuk SELL — baik lewat **Trail TP**, penguncian **Runner**, maupun geser SL manual), Pending Stop Order gelombang lama otomatis dibersihkan dan jalur entri **Continuation (`P1[CONT]`)** langsung terbuka tanpa menunggu posisi BE lama tutup. Saat sinyal Continuation baru terpicu, gelombang BE lama dilepas bersih agar tetap dikawal mandiri oleh `g_be_list[]` (3 Guard BE & Trail TP), sementara siklus Continuation baru dimulai segar dari **`W0` (risiko `1×`)**.
* **Stabilitas Backtest & Diagnostik Filter di Journal (`Strategy Tester`):** Seluruh state (`g_rules[]`, `g_be_list[]`, `g_smc_cache[]`) dibersihkan penuh saat inisialisasi/deinisialisasi, *catch-up* inkremental SMC mencakup jeda/posisi panjang hingga `600` bar tanpa mengulang *seed scan*, candle `TF CLOSE` yang melewati *confirm window* `Tick Flow` tetap dievaluasi minimal sekali, serta tersedia peringatan otomatis jika data tick terlalu tipis dan ringkasan statistik penolakan filter (`Anti-Chop`, `EMA(200 COUNTER_TREND/WITH_TREND/OFF)`, `RawHits`, `ComboHA_Fail`, `Spread` dengan default `MIN SL/SPD = 2.0`, `Tick Flow`, serta rincian `Entries` per jenis sinyal: `SMC`, `HL-BRK`, `STOCH`, `ENG`, `HMR/SS`, `RE-ENTRY`, dan jumlah entri `Cont`) di akhir backtest pada tab **Journal** (`[STOP-REVERSE V1 TESTER DIAGNOSTICS]`).

## Glosarium Kode Order & Journal (`SXP|R<n>|W<n>|<Role>|<SIG>`)

* **`SXP`**: Identifier EA **Stop-Reverse v1** (mempertahankan tag kompatibilitas `SXP` dan Magic Number `883402` agar terpisah dari `StopReverse_base`).
* **`R1`, `R2`, `R3`, dst.**: Nomor **Rule** yang selalu disinkronkan dengan nomor urut baris di tabel UI.
* **`W0`, `W1`, `W2`, dst.**: Nomor **Wave** dalam satu siklus (`W0` = entri awal, `W1+` = gelombang *Stop Reverse* Martingale).
* **`P1` / `P1[CONT]` / `P1[RE]`**: Entri utama (`2/3` risk jika Split >= 2, atau `100%` jika Split = 1) dari sinyal normal, **Continuation**, atau **Profit Re-Entry**.
* **`RN`**: Bagian entri sisa *Runner* (`1/3` risk saat Split >= 2) dengan target `2x RR` atau `No TP`.
* **`<SIG>` (Kode Jenis & Detail Sinyal Pembuka Siklus — diwariskan ke gelombang `W1`/`W2`):**
  * **Mode `ANY` (OHLC Biasa):** `SMC[BOS]` (Breakout BOS), `SMC[CHOCH]` (Breakout CHoCH), `SMC[OB]` (Order Block), `SMC[FVG]` (Fair Value Gap), `SMC[RBR]` (Rally-Base-Rally), `SMC[DBD]` (Drop-Base-Drop), `SMC[DBR]` (Drop-Base-Rally), `SMC[RBD]` (Rally-Base-Drop), `SMC[BB]` (Breaker Block), `SMC[IFVG]` (Inversion FVG), `HLBRK` (Break High/Low Terdekat), `ENG` (Engulfing), `HMR` (Hammer), `SS` (Shooting Star), `STCH` (Stochastic).
  * **Mode `COMBO` (OHLC Biasa + Konfirmasi HA):** `SMC[BOS]+HA`, `SMC[CH]+HA` (di notifikasi tampil `COMBO[SMC[CHOCH]+HA]`), `SMC[OB]+HA`, `SMC[FVG]+HA`, `SMC[RBR]+HA`, `SMC[DBD]+HA`, `SMC[DBR]+HA`, `SMC[RBD]+HA`, `SMC[BB]+HA`, `SMC[IFV]+HA` (di notifikasi tampil `COMBO[SMC[IFVG]+HA]`), `HLBRK+HA` (Break High/Low Terdekat + HA warna searah), `ENG+S+HA` (Engulfing + Stoch + HA), `HMR+S+HA` (Hammer + Stoch + HA), `SS+S+HA` (Shooting Star + Stoch + HA).
  * **Profit Re-Entry:** `RE`.

---

## FAQ singkat

**Haruskah saya pakai v1 atau ExpV2?**  
Gunakan **ExpV2** untuk News, BST terintegrasi, Dual-Layer SMC, dan gate zona PRD. v1 tetap valid jika Anda sudah terikat workflow v1.

**Laporan bulanan di mana?**  
`MQL5/Files/SREXP_Report_YYYY-MM.txt`, diperbarui saat posisi/siklus berubah.

---

## Peringatan risiko

Martingale dan runner tanpa TP dapat menekan margin saat tren searah berkepanjangan. `MAX LOSS` dan jeda sesi membantu disiplin, bukan menjamin profit.
