# Panduan Pengguna Stop-Reverse Exp Trader (User Manual)

Dokumen ini menjelaskan cara kerja **Stop-Reverse Exp Trader** (`StopReverseExp.mq5`), varian eksperimen yang dikembangkan dari `StopReverseAutoTrader.mq5` dengan delapan penyempurnaan utama: **5 Sinyal Masuk (`SMC+POI` dengan Detail Sub-Sinyal `BOS`/`CHoCH`/`OB`/`FVG`/`RBR`/`DBD`, Break High/Low Terdekat `HL-BRK`, `ENG`, `HMR/SS`, dan `STOCH`) dengan Pemisahan Penuh Mode `ANY (OHLC)` vs `COMBO (OHLC + HA)`**, **Filter Fibonacci Khusus Reversal `>= 61.8%` (Terpisah dari Fibonacci `50%` SMC)**, **Tag Jenis & Detail Sinyal pada Komentar Order (`SX|R<id>|W<wave>|<role>|<SIG>`)**, **Re-Entry Arah Sama Pasca-Profit**, **Jeda Sesi Setelah 3× Loss Siklus**, **Notifikasi Push Hardcode Drawdown `>= 20%` (Saran Penarikan 90%)**, **Trailing TP dari Multirule (BE Entri 2/3 & 1/3 + Hapus Pending Stop Order)**, serta **Laporan Statistik Bulanan Real-Time ke File `.txt`**.

---

## 1. Identitas Terpisah, Persiapan Akun, dan Dasbor Interaktif

Stop-Reverse Exp Trader berdiri sepenuhnya terpisah dari versi awal sehingga aman apabila dijalankan pada akun yang sama:

* **Magic Number:** `883401` (tag komentar broker 5 segmen `SX|R<id>|W<wave>|<role>|<SIG>`, contoh: `SX|R1|W0|P1|SMC[DBD]`, `SX|R1|W0|P1[CONT]|SMC[DBD]+HA`, `SX|R1|W0|P1|ENG+S+HA`, atau `SX|R1|W1|RN|HLBRK+HA`; seluruh variasi maksimal 31 karakter agar terbaca utuh tanpa terpotong MetaTrader 5).
* **Penyimpanan State:** `SREX_Rules_<NomorAkun>.bin` (skema versi 9 yang tetap kompatibel membaca versi 3–8; menyimpan konfigurasi lengkap termasuk pilihan terpisah 5 sinyal `ANY` dan 4 paket `COMBO`, parameter detail BE Guard, penguncian bertahap Runner, Anti-Pingpong, Re-Entry, status siklus berjalan beserta nama & detail sinyal pemicunya, mode re-entry, hitungan loss siklus, jeda sesi, patokan balance DD `20%`, serta rekor *Max Equity Drawdown* bulanan). Pada mode **Strategy Tester / Optimization**, baca/tulis file `.bin` otomatis dinonaktifkan agar setiap sesi backtest dimulai bersih dari deposit awal tanpa terbawa sisa balance pengujian sebelumnya.
* **Pengaturan Bawaan Eksperimen:** Mode risiko bawaan dapat disetel ke **`% RISK`**, **`MONEY`**, maupun **`FIXED LOT`** sesuai profil modal; batas **`MAX LOSS` = `3` kali berturut-turut** (`1× → 3× → 9×`), **`RUNNER 1/3`** dengan pilihan **`2× RR`** atau **`NO TP` + penguncian profit bertahap (`1,5× TP1 → +0,5× TP1`, lalu `2,5× TP1 → 1,0× TP1`)**, **`CONT: ON (SL > PROFIT)` aktif**, serta paket **Anti-Pingpong** (`CHOP: ON`, `STOP BUF%: 15%`, `W1+ TPx: 0.80`). Seluruh notifikasi Push (`OPEN`, `TP`, dan `SL` saat mencapai Max Loss) selalu menyertakan **Simbol, Timeframe, serta jenis dan detail sinyal** pemicunya (`SMC[BOS]`, `SMC[CHOCH]`, `SMC[OB]`, `SMC[FVG]`, `SMC[RBR]`, `SMC[DBD]`, `HL-BRK`, `ENG`, `HAMMER`/`SHOOTING`, `STOCH`, `COMBO[SMC[DBD]+HA]`, `COMBO[HL-BRK+HA]`, `COMBO[ENG+STOCH+HA]`, `COMBO[HAMMER+STOCH+HA]`, `COMBO[SHOOTING+STOCH+HA]`, atau `RE-ENTRY(WIN)`).
* **Syarat Akun:** Wajib menggunakan akun MetaTrader 5 bertipe **Hedging** agar pembagian 2 entri (`2/3` & `1/3`) dan Stop Order kebalikan dapat berjalan terpisah.

Pada dasbor interaktif, **seluruh pengaturan strategi kini tersinkronisasi 1-banding-1 antara parameter `Inputs` EA dan UI Interaktif** — termasuk saklar master `ALL ACTIVE`/`ALL PAUSED` (menjeda sementara tanpa mereset siklus), tiga tombol Push Notifikasi UI (`[x] OPEN`, `[x] SL (MAX)`, `[x] TP (MONEY)` yang *default*-nya mengikuti `InpNotifOpen`/`InpNotifSL`/`InpNotifTP`), form pengaturan lengkap dalam 4 tab (Tab `1. TRADE & SIG` dengan tombol sinyal `ANY` dan `COMBO` yang terpisah penuh, Tab `2. MART & BE` dengan baris **`BE/RUN`** untuk **`DCY`** *Decaying Target*, **`KILLSW:ON/OFF`**, **`LK1`/`LK2`** *Stepped Runner Lock*, **`RNx`** rasio RR Runner `1/3`, serta baris **`TRAIL TP`** dengan **`CYC LIM`** batas kekalahan siklus, Tab `3. FILTERS` untuk **`DELAY`**, **`START`**, dan **`TICK FLOW`** lengkap dengan **`BST`** & logika `BST/CLM ALL/ANY`, serta Tab `4. PINGPONG & RE` untuk **`SAFETY`**, **`PINGPONG`** dengan **`ADX`** & **`RAT`**, **`RE-ENTRY`** dengan **`RE: ON/OFF`**, **`SMART: ON/OFF`**, **`EMA EXT`**, **`RN CLR`**, serta **`BUY BOUND`** / **`SELL BOUND`** dengan *default* input `InpDefaultBuyBound` / `InpDefaultSellBound`), serta kotak *Live Preview* (yang menampilkan **DD berjalan terhadap balance siklus profit terakhir**, statistik siklus bulan ini, serta nama file laporan bulanan). Klik manual tombol status baris dari `PAUSED` → `ACTIVE` membersihkan pending Stop Order milik rule tersebut serta mereset siklus, status re-entry, cooldown, dan jeda sesi kembali ke awal.

---

## 2. Pengertian "Siklus" dan Mode Re-Entry Arah Sama Pasca-Profit

Di dalam EA ini, **1 Siklus** adalah rangkaian transaksi mulai dari Entri Awal (Gelombang 0) hingga berakhir pada salah satu dari dua hasil:

* **Siklus Profit:** Entri Awal (`W0`) atau Entri Utama (`2/3`) pada gelombang mana pun (`W1..W3`) menutup profit di TP (atau penutupan profit oleh *Rejection Kill-Switch*). Risiko kembali ke `1×`, hitungan loss siklus direset ke `0`, dan balance saat itu dicatat sebagai patokan *Last Profit Cycle Balance*.
* **Siklus Loss:** Rangkaian kalah berturut-turut hingga menyentuh batas **`MAX LOSS`** (bawaan `3` entri/gelombang: `1× → 3× → 9×`). Risiko direset kembali ke `1×` dan hitungan **`Loss Siklus`** bertambah satu.

### Cara Kerja 5 Sinyal (`ANY` vs `COMBO + HA`), Urutan Prioritas, Peran OHLC vs HA, & Pemisahan Filter Fibonacci

* **Peran Candle Biasa (`OHLC`) vs Heikin Ashi (`HA`):** Seluruh pendeteksian pola utama (**struktur & POI `SMC+POI`, Break High/Low Terdekat `HL-BRK`, Engulfing, Hammer/Shooting Star, dan Stochastic**) pada mode **`ANY`** maupun **`COMBO`** **selalu membaca data candle biasa (`OHLC` standar)** dari timeframe rule (`CopyRates` dan `iStochastic`). **Heikin Ashi (`HA`) tidak pernah menggantikan deteksi pola candle biasa** — `HA` hanya bekerja sebagai **lapisan konfirmasi akhir** khusus pada mode **`COMBO (AND + HA)`**.
* **Urutan Prioritas Jika Beberapa Sinyal Terpicu Bersamaan:** Apabila beberapa opsi sinyal diaktifkan sekaligus dan terpenuhi bersamaan pada candle evaluasi yang sama, EA selalu mengevaluasinya berdasarkan urutan prioritas berikut (berlaku baik di mode **`ANY`** maupun **`COMBO`**):
  1. **`SMC+POI`** (`SMC[<DETAIL>]` di `ANY` / `COMBO[SMC[<DETAIL>]+HA]` di `COMBO` — diprioritaskan paling atas agar candle konfirmasi seperti Engulfing/Hammer yang muncul di dalam zona POI tetap tercatat sebagai entri SMC beserta detailnya).
  2. **`HL-BRK`** (`HL-BRK` di `ANY` / `COMBO[HL-BRK+HA]` di `COMBO`).
  3. **`ENG`** (`ENG` di `ANY` / `COMBO[ENG+STOCH+HA]` di `COMBO`).
  4. **`HMR/SS`** (`HAMMER`/`SHOOTING` di `ANY` / `COMBO[HAMMER+STOCH+HA]` atau `COMBO[SHOOTING+STOCH+HA]` di `COMBO`).
  5. **`STOCH`** (`STOCH` — khusus mode `ANY`).
* **Pemisahan Saklar Sinyal `ANY` vs `COMBO` di `Inputs` & UI:** Agar menonaktifkan salah satu sinyal di mode `COMBO` tidak lagi membingungkan atau tertukar dengan pengaturan `ANY`, seluruh saklar sinyal pada grup `SIGNALS & ATR SETTINGS` dipisahkan secara eksplisit:
  * **`InpDefaultSigMode`:** Menentukan mode sinyal utama (`SIGNAL_MODE_ANY` atau `SIGNAL_MODE_COMBO`).
  * **Saklar Mode `ANY (OR)` (hanya berlaku saat mode `ANY`):** `InpAnySigEng` (`ENG`), `InpAnySigHmrSS` (`HMR/SS`), `InpAnySigStoch` (`STOCH`), `InpAnySigHLBreak` (`HL-BRK`), dan `InpAnySigSMC` (`SMC+POI`).
  * **Saklar Mode `COMBO (AND + HA)` (hanya berlaku saat mode `COMBO`):** `InpComboSigEng` (`ENG+S+HA`), `InpComboSigHmrSS` (`HMR+S+HA`), `InpComboSigHLBreak` (`HL-BRK+HA`), dan `InpComboSigSMC` (`SMC+HA`). Di UI Tab `1. TRADE & SIG`, tombol yang tampil otomatis mengikuti mode aktif sehingga perubahan di mode `COMBO` tidak mengubah setelan `ANY`, begitu pula sebaliknya.
* **Pemisahan 2 Jenis Filter Fibonacci (Peruntukan Masing-Masing agar Tidak Tertukar):** Di dalam EA ini terdapat **dua filter Fibonacci yang berdiri terpisah** dengan fungsi dan sasaran sinyal yang berbeda:
  1. **Filter Fibonacci Reversal `>= 61.8%` (`InpUseRevFibo = true`, `InpRevFiboPct = 61.8`, `InpRevFiboMode`, `InpRevFiboBars = 25`) — KHUSUS untuk Sinyal Reversal Non-SMC Tanpa POI:**
     * **Diperuntukkan HANYA untuk:** `ENG`, `HMR/SS`, dan `STOCH` pada mode **`ANY`**, serta `ENG+S+HA` dan `HMR+S+HA` pada mode **`COMBO`**. Tujuannya agar sinyal reversal hanya terbuka ketika harga sudah terkoreksi cukup dalam (minimal `61.8%`, tidak di area tengah yang tanggung) **tanpa mengandalkan area POI sama sekali**.
     * **TIDAK berlaku untuk:** `HL-BRK` / `HL-BRK+HA` (breakout tanpa Fibo), `SMC+POI` / `SMC+HA` (punya aturan Fibo `50%` + POI sendiri), Breakout BOS/CHoCH SMC (tanpa Fibo), maupun `RE-ENTRY(WIN)`.
     * **Pilihan Acuan Tarik `0%–100%` (`InpRevFiboMode`):**
       * **`REV_FIBO_HH_LL` (Bawaan, `InpRevFiboBars = 25` bar):** Menarik batas `0%–100%` murni dari titik harga tertinggi (`Highest High`) dan terendah (`Lowest Low`) dalam `N` bar terakhir — **bukan zona BOS/CHoCH SMC** dan tidak bergantung pada arah tren. **BUY Reversal** lolos jika `Low` candle evaluasi sudah turun minimal `61.8%` dari `Highest High` (`Low <= HH - 0.618 × Range`, berada di area `38.2%` terbawah); **SELL Reversal** lolos jika `High` candle evaluasi sudah naik minimal `61.8%` dari `Lowest Low` (`High >= LL + 0.618 × Range`, berada di area `38.2%` teratas). Mode ini aktif dua arah sehingga langsung menangkap pembalikan tajam (*V-reversal*) maupun pantulan di ujung rentang.
       * **`REV_FIBO_SWING` (Opsional):** Menarik batas `0%–100%` dari pasangan **Swing High & Swing Low fractal terakhir** (`2` bar kiri-kanan) dalam `InpRevFiboBars` bar terakhir. Hanya mengizinkan retracement searah kaki impuls terakhir (impuls naik `SL → SH` hanya membuka peluang **BUY** saat `Low <= SH - 0.618 × Range`; impuls turun `SH → SL` hanya membuka peluang **SELL** saat `High >= SL + 0.618 × Range`).
     * **Alasan Cek Ekstrem (`Low`/`High`) bukan `Close`:** Candle Hammer atau Engulfing yang memantul kuat dari area `61.8%` sering kali sudah menutup kembali di luar garis `61.8%`; pengecekan `Low` (BUY) dan `High` (SELL) memastikan sinyal reversal yang benar-benar menyentuh area `>= 61.8%` tetap tertangkap.
  2. **Filter Fibonacci `50%` Discount/Premium — KHUSUS untuk Jalur Retracement POI pada Sinyal `SMC+POI`:**
     * Ditarik otomatis dari kaki struktur tren SMC aktif (`leg_low` sampai `leg_high` hasil BOS/CHoCH) dan **hanya** diterapkan pada jalur **Retracement ke zona POI *fresh*** (BUY di area *Discount* `<= 50%`, SELL di area *Premium* `>= 50%`). Jalur Breakout BOS/CHoCH di dalam `SMC+POI` tetap tidak memakai filter Fibonacci.
* **5 Pilihan Sinyal Masuk (Diurutkan Sesuai Prioritas):** Hanya digunakan untuk membuka posisi pada **siklus pertama** (termasuk setelah reset manual `PAUSED` → `ACTIVE`), setelah siklus berakhir impas/BE, atau **setelah siklus terakhir berakhir rugi (Max Loss)**:
  * **Mode `ANY (OR)` (5 Sinyal Mandiri Berbasis `OHLC` Tanpa Syarat `HA`):**
    1. **`SMC+POI` (Prioritas #1 — Detail Otomatis `SMC[BOS]`, `SMC[CHOCH]`, `SMC[OB]`, `SMC[FVG]`, `SMC[RBR]`, `SMC[DBD]` — OHLC):** Mengambil mesin pendeteksi struktur pasar dan area POI SMC secara utuh beserta pencatatan sub-jenis pemicunya pada komentar order, notifikasi Push, dan alert (sementara eksekusi order, SL/TP, Stop-Reverse Martingale, Split `2/3 & 1/3`, BE Guard, Trail TP, Tick Flow, Anti-Chop, dan Profit Re-Entry tetap sepenuhnya memakai mesin `StopReverseExp`):
       * **Unlimited Historical Lookback + Cache Replay:** Memindai mundur tanpa batas hingga menemukan BOS/CHoCH valid pertama, lalu me-replay struktur tren dan mitigasi zona secara kronologis hingga tepat sebelum candle evaluasi (di-cache 1× per bar baru agar ringan di live maupun Strategy Tester).
       * **Validasi Inducement (`IDM`):** Terbentuk dari minimal **2 candle pullback** dari titik ekstrem **dan** jarak harga minimal **`InpSMCIdmAtrMult × ATR(14)`** (bawaan `0.50` × ATR TF Rule). IDM dianggap sah terambil meskipun hanya sentuhan horizontal sama persis (*Equal High/Low*) atau sapuan ekor (*wick sweep*).
       * **Validasi `BOS` & `CHoCH`:** `BOS` baru aktif setelah `IDM` pada gelombang tren tersebut terambil. Baik `BOS` maupun `CHoCH` **wajib Body Break**; jika hanya tersapu ekor (*wick sweep*), level target otomatis bergeser ke ujung wick baru. Begitu `CHoCH` terkonfirmasi, seluruh zona POI dari tren sebelumnya langsung dihapus.
       * **4 Zona POI & Mitigasi Individual:** Memetakan **Order Block (`OB`)**, **Fair Value Gap (`FVG`)**, **Rally-Base-Rally (`RBR`, 1–3 candle base)**, dan **Drop-Base-Drop (`DBD`, 1–3 candle base)**. Setiap zona dilacak terpisah (*single-touch*): sekali tersentuh harga langsung hangus (`is_mitigated = true`), sementara zona berlapis lain di atas atau di bawahnya tetap berstatus *fresh*. Jika beberapa zona POI *fresh* bertumpuk pada candle sentuhan yang sama, pencatatan detailnya memprioritaskan `RBR`/`DBD` → `OB` → `FVG`.
       * **2 Jalur Pemicu di Dalam 1 Sinyal `SMC+POI`:**
         * **Jalur Breakout `BOS` & `CHoCH` (Tanpa Filter Fibo `50%`):** Terpicu langsung ketika candle evaluasi melakukan **Body Break** menembus level target `CHoCH` (`SMC[CHOCH]`) atau `BOS` pasca-IDM (`SMC[BOS]`) searah, dengan anchor SL seragam dari harga entri (`entry_p`).
         * **Jalur Retracement Area POI *Fresh* (Wajib Filter Fibo `50%` & Konfirmasi Sinyal — Tidak Langsung Open):** EA **tidak** langsung membuka entri hanya karena harga menyentuh area POI. Posisi baru terbuka jika searah tren aktif (`BULLISH` BUY / `BEARISH` SELL), zona POI masih *fresh* dan lolos filter **50% Fibonacci** (*Discount* untuk BUY / *Premium* untuk SELL), harga menyentuh zona POI pada candle evaluasi, **DAN** muncul salah satu konfirmasi bawaan EA (**Strong Engulfing** `OR` **Strong Hammer/Shooting Star** `OR` **Stochastic** dengan lookback OB/OS terbaru + cek M1 proporsional), menghasilkan detail `SMC[OB]`, `SMC[FVG]`, `SMC[RBR]`, atau `SMC[DBD]`. Anchor SL memakai low/high candle konfirmasi.
       * **Sinkronisasi Delay Mode EA:** Evaluasi candle pemicu terakhir (Breakout BOS/CHoCH, sentuhan POI + konfirmasi, serta `HA` pada mode `COMBO`) mengikuti **`shift` milik Delay Mode rule** — `shift = 1` pada mode **`TF CLOSE`**, atau `shift = 0` sebagai *snapshot* di atas cache historis bar tertutup pada mode **`% TF PROGRESS`** agar mitigasi bar historis tidak rusak sebelum candle 0 close.
    2. **`HL-BRK` (Prioritas #2 — Break High / Low Terdekat — OHLC, Tanpa Syarat SMC & Tanpa Fibo `61.8%`):** Pengganti Pola N yang jauh lebih responsif dan tidak terikat syarat validasi struktur SMC (tanpa IDM, tanpa arah tren BOS/CHoCH, dan tanpa Filter Fibo `61.8%`). Sistem memindai mundur hingga `InpHLBreakLookback` (bawaan `50` bar) untuk mencari **Swing High terdekat** (untuk BUY) atau **Swing Low terdekat** (untuk SELL) yang terkonfirmasi `InpHLBreakSwingBars` (bawaan `2` bar kiri-kanan) dan masih utuh (belum ditembus body close bar-bar sebelumnya). Sinyal terpicu pada *fresh body breakout* (`Close > Open` dan `Close > NearestHigh` untuk BUY; `Close < Open` dan `Close < NearestLow` untuk SELL), dengan anchor SL seragam langsung dari harga entri (`Entry ± ATR%` / `RANGE` / `TARGET`).
    3. **`ENG` (Prioritas #3 — Strong Engulfing Reversal — OHLC + Fibo Reversal `>= 61.8%`):** Candle lawan diikuti candle pembalikan yang menutup/menembus ekstrem bar sebelumnya dengan tubuh lebih kuat (`> InpBodyRatioMult ×` tubuh bar sebelumnya), wajib lolos Filter Fibonacci Reversal `>= 61.8%`.
    4. **`HMR/SS` (Prioritas #4 — Strong Hammer / Shooting Star — OHLC + Fibo Reversal `>= 61.8%`):** Ekor penolakan minimal `55%` total range, ekor lawan maksimal `15%`, menyapu low/high bar sebelumnya, wajib lolos Filter Fibonacci Reversal `>= 61.8%`.
    5. **`STOCH` (Prioritas #5 — Stochastic Murni — OHLC + Fibo Reversal `>= 61.8%`):** `%K < 20` berbelok naik untuk BUY / `%K > 80` berbelok turun untuk SELL pada bar sinyal; pada `M5` ke atas wajib disertai konfirmasi M1 Oversold/Overbought dalam jendela bar M1 proporsional terhadap TF rule (minimal 2 candle TF rule, misal 12 bar M1 pada `M5`), wajib lolos Filter Fibonacci Reversal `>= 61.8%`.
  * **Mode `COMBO (AND + HA)` (4 Paket Konfirmasi — Pola Tetap `OHLC` + Filter `HA`, Diurutkan Sesuai Prioritas):**
    1. **`SMC + POI + HA` (Prioritas #1 — Detail `COMBO[SMC[BOS]+HA]`, `COMBO[SMC[CHOCH]+HA]`, `COMBO[SMC[OB]+HA]`, `COMBO[SMC[FVG]+HA]`, `COMBO[SMC[RBR]+HA]`, `COMBO[SMC[DBD]+HA]`):** Sinyal `SMC+POI` (`OHLC`, baik jalur Breakout BOS/CHoCH maupun jalur Retracement POI) **AND** **HA Reversal** (`cur_ha_size < prev_ha_size` **ATAU** hijau/merah), tanpa syarat Stochastic tambahan di luar konfirmasi jalur POI.
    2. **`HL-BRK + HA` (Prioritas #2):** Break High / Low Terdekat (`OHLC`, tanpa Filter Fibo `61.8%` dan tanpa Stochastic) **AND** **HANYA warna HA searah** momentum breakout (**hijau** untuk BUY dan **merah** untuk SELL — *disengaja tanpa syarat ukuran HA lebih kecil*).
    3. **`ENG + STOCH + HA` (`ENG+S+HA`, Prioritas #3):** Strong Engulfing (`OHLC`) **AND** Filter Fibo Reversal `>= 61.8%` **AND** Stochastic (`%K` **pernah berada di `< 20` / `> 80` dalam `1..InpStochRecentBars` bar terakhir**, bawaan `3` bar, **DAN** pada bar Engulfing saat ini `%K` sedang **berbelok searah**, disertai cek M1 OB/OS proporsional pada `M5+`) **AND** **HA Reversal** (ukuran total lilin HA lebih kecil dari lilin HA sebelumnya **ATAU** warna hijau untuk BUY / merah untuk SELL).
    4. **`HMR/SS + STOCH + HA` (`HMR+S+HA` / `SS+S+HA`, Prioritas #4):** Strong Hammer / Shooting Star (`OHLC`) **AND** Filter Fibo Reversal `>= 61.8%` **AND** Stochastic (`%K` pernah di `< 20` / `> 80` dalam `1..InpStochRecentBars` bar terakhir + berbelok searah, M5+ cek M1 proporsional) **AND** **HA Reversal** (`cur_ha_size < prev_ha_size` **ATAU** hijau/merah).
    *(Sinyal `STOCH+HA` berdiri sendiri sengaja tidak dimasukkan ke dalam mode `COMBO`.)*
* **Siklus Lanjutan Pasca-Profit (`RE:BUY` / `RE:SELL` di tabel) & Baris `RE-ENTRY` di UI (`RE: ON/OFF`, `SMART: ON/OFF`, `EMA EXT`, `RN CLR`):** Jika `RE: ON` aktif (bawaan `InpEnableProfitReentry = true`), begitu siklus terakhir berakhir **profit**, siklus berikutnya **tidak lagi menunggu 5 sinyal di atas**, melainkan langsung menyiapkan entri baru (Gelombang 0, risiko `1×`, komentar `P1[RE]|RE`) dengan **arah yang sama** seperti posisi kemenangan terakhir. Jika Anda mengubahnya ke `RE: OFF`, maka setelah siklus profit EA kembali menunggu konfirmasi 5 sinyal normal. Jarak SL mengikuti mode aturan yang sama langsung dari harga entri (`Entry ± 100% ATR` TF Rule, `RANGE` pips, atau `TARGET`).
  * **Pengaman Cerdas *Re-Entry* (`SMART: ON/OFF`):** Agar tidak membuka entri di ujung tren yang sudah kelelahan atau datar, `RE-ENTRY(WIN)` otomatis memeriksa apakah harga masih searah `EMA(20)`, tenaga tren `ADX(14) >= ADX` (bawaan `20`), serta jarak dari `EMA(20)` belum *overextended* (`<= EMA EXT × ATR`, bawaan `2.0`). Bila tren melemah atau berbalik arah melawan `EMA(20)`, mode *Re-Entry* otomatis dinonaktifkan dan EA kembali menunggu konfirmasi 5 sinyal normal. Jika masih ada `1/3 Runner` dari siklus sebelumnya, `RE-ENTRY(WIN)` juga mensyaratkan harga sudah bergerak minimal `RN CLR × ATR` (bawaan `0.50`) melewati harga buka Runner agar risiko tidak bertumpuk di titik yang sama.
* **Pengecualian Entri Sisa (`1/3`) & Kepatuhan Syarat Lain:** Jika masih ada **Entri Sisa (`1/3` / *Runner*)** dari siklus sebelumnya yang sedang berjalan, posisi `1/3` tersebut **tidak menjadi penghambat** pembukaan siklus lanjutan — yang dianggap sebagai penghambat siklus aktif hanya posisi utama (**Entri `2/3`** atau `W0`). Meskipun demikian, seluruh sinyal (termasuk `SMC+POI`, `HL-BRK`, maupun `RE-ENTRY`) tetap **wajib memenuhi syarat Continuation** (SL posisi terbuka yang tersisa harus sudah berada di zona profit & searah) serta seluruh gerbang lainnya: *Start Guard*, *Delay Mode*, *Price Bound*, filter **`TICK FLOW`** (`BST ALL`, `BST ANY`, `CLM ALL`, `CLM ANY` jika ON), *Safety Guards* (`MIN SL/SPD`, `MAX SPD`), dan filter **`ANTI-CHOP`**.

### Paket Anti-Pingpong & Mengapa News Tetap Dipertahankan (`PINGPONG`)

Dorongan *news* yang besar dalam satu arah (*directional expansion*) justru menjadi salah satu sumber profit terbesar bagi sistem *Stop-Reverse* + `1/3 Runner No TP` — karena itu **EA ini sengaja tidak memblokir jam berita (*no news blackout*)**. Yang disaring hanyalah pergerakan bolak-balik palsu di dalam kotak sempit (*ping-pong*) melalui kontrol pada baris **`PINGPONG`** di UI:

1. **`CHOP: ON / OFF` dengan `ADX` & `RAT` (`ADX(14) + Rasio ATR`):** Hanya menyaring pembukaan siklus baru (`W0` / `RE-ENTRY`) — tidak pernah memblokir Stop Order `W1`/`W2` yang sedang berjalan. Pembukaan siklus baru ditahan apabila **keduanya** terpenuhi: `ADX(14) < ADX` (bawaan `20`) **DAN** `ATR(14) < RAT × ATR(50)` (bawaan `0.85`).
2. **`STOP BUF%` (bawaan `15%` ATR, `0 = Off`):** Menambahkan jarak buffer di luar `SL` saat memasang Pending Stop Order `W1`/`W2` (`BUY STOP` dipasang di `SL + buffer`, `SELL STOP` di `SL - buffer`). Tujuannya agar sapuan ekor tipis (*liquidity sweep*) tidak langsung memicu `W1`, sementara pembalikan arah yang nyata (termasuk ledakan *news* satu arah) tetap tertangkap penuh.
3. **`W1+ TPx` (Quick-Exit TP, bawaan `0.80` × RR):** Khusus pada gelombang Martingale `W1` dan `W2`, target TP Entri Utama (`2/3`) dipasang **20% lebih dekat (`0.80 × RR`)** agar posisi pemulihan cepat keluar dari kotak ping-pong sebelum harga berbalik arah (`W1` tetap mencetak laba bersih `+0.60R` dan `W2` mencetak `+0.80R`, sambil membiarkan `1/3 Runner` tetap berjalan bebas menuju tren besar). Entri awal `W0` tetap memakai `1.0 × RR`.
4. **Pending Stop Order Standar (`StopOrd Mode`):** Mode *Instant Market* dan *Dynamic SL on Fill* telah dihapus; seluruh pembalikan gelombang `W1`/`W2` menggunakan Pending `BUY STOP` / `SELL STOP` di `SL ± STOP BUF%` dengan SL langsung dipasang di titik entri gelombang sebelumnya.

---

## 3. Jeda Sesi Market Setelah 3× Loss Siklus Berturut-Turut

Berbeda dengan `MAX LOSS` (yang menghitung kekalahan per entri di dalam 1 siklus), EA ini melacak **kekalahan siklus penuh secara berturut-turut** yang batasnya dapat diatur baik lewat `Inputs` (`InpCycleLossLimit`, bawaan `3`) maupun langsung di UI pada kolom **`CYC LIM`** (baris `TRAIL TP`). Setiap kali ada satu siklus yang profit, hitungan ini langsung kembali ke nol.

Apabila terjadi **3× Loss Siklus berturut-turut**, EA otomatis berhenti membuka siklus baru dan baru melanjutkan pada waktu berikutnya sesuai timeframe aturan (menggunakan acuan jam UTC/WIB agar akurat di broker mana pun, dan jam sesi dapat disesuaikan pada Input EA):

* **Timeframe di bawah H1 (`M1, M5, M15, M30`) → Lanjut di Pembukaan Sesi Berikutnya:**
  * Loss siklus ke-3 terjadi pada **Sesi Asia** (`00:00–07:59 UTC` / `07:00–14:59 WIB`) → berhenti, lanjut di **London Open** (`08:00 UTC` / `15:00 WIB`, tampil `WAIT LDN`).
  * Loss siklus ke-3 terjadi pada **Sesi London** (`08:00–12:59 UTC` / `15:00–19:59 WIB`) → berhenti, lanjut di **New York Open** (`13:00 UTC` / `20:00 WIB`, tampil `WAIT NY`).
  * Loss siklus ke-3 terjadi pada **Sesi New York** (`13:00–23:59 UTC` / `20:00–06:59 WIB`) → berhenti, lanjut di **Asia Open keesokan harinya** (`00:00 UTC` / `07:00 WIB`, tampil `WAIT ASIA`).
* **Timeframe H1 ke atas (`H1, H4, D1`) → Berhenti Hingga Keesokan Harinya:**
  * Lanjut pada pembukaan hari berikutnya (`00:00 UTC` / `07:00 WIB`, tampil `WAIT NEXTDAY`).

---

## 4. Notifikasi Push Hardcode Drawdown `>= 20%` & Saran Penarikan 90%

Sebagai pengaman modal tingkat akun, EA memantau *Equity* secara real-time terhadap **Balance siklus profit terakhir** (`g_last_profit_cycle_balance`). Fitur ini bersifat **wajib dan *hardcode*** — tetap mengirim *Push Notification* ke MT5 Mobile meskipun seluruh tombol notifikasi di UI dimatikan, dan bahkan saat saklar master sedang di-`ALL PAUSED`.

Begitu **Drawdown mencapai `>= 20%`** dari Balance siklus profit terakhir, EA segera mengirimkan pesan berisi:

* Persentase drawdown saat ini terhadap Balance siklus profit terakhir.
* Nilai *Equity* dan *Balance* berjalan.
* **Saran penarikan (*Withdrawal*) sebesar 90% dari Balance saat ini**, lengkap dengan mata uang akun (`USC`, `USD`, `EUR`, `IDR`, dll.) dan pemisah titik ribuan (contoh: `1.250.000,00 USC` atau `900.000,00 IDR`).

Notifikasi dikirim satu kali per periode patokan (anti-spam) dan baru siap aktif kembali setelah ada siklus profit baru yang memperbarui patokan Balance.

---

## 5. Adaptasi Trailing TP dari Multirule, BE Entri 2/3 & 1/3, dan Hapus Stop Order

Pada baris **`TRAIL TP`** di UI, Anda dapat menyalakan atau mematikan mekanisme perpanjangan target (*TP Extension*) dari Multirule serta mengatur `EXT%` (bawaan `20%`) dan `RELVOL` (bawaan `1.25×`). **Trail SL tidak digunakan** karena sistem BE bawaan sudah mencukupi.

* **Pemicu Trail TP:** Ketika posisi memiliki TP (`> 0`), sisa jarak ke TP `<= EXT%`, lonjakan volatilitas pada rangkaian lilin profit mencapai `RelVol >= threshold` (berbasis EWMA TR pada TF Rule), dan lilin berjalan tidak sedang membentuk jarum penolakan besar (`> 50%`), garis TP otomatis diperpanjang searah profit.
* **Perlakuan Saat Trail TP Entri 2/3 (Primary / W0) Terpicu (Bebas Risiko Penuh):**
  1. **SL Entri 2/3 wajib langsung digeser ke titik Break-Even (`Harga Buka ± Spread`).**
  2. **Seluruh Pending Stop Order kebalikan yang masih menggantung langsung dihapus (`OrderDelete`).**
  3. **SL Entri Sisa (`1/3` / *Runner*) yang masih terbuka ikut dinaikkan ke titik Break-Even (`Harga Buka ± Spread`)** agar seluruh gelombang menjadi 100% bebas risiko begitu Stop Order pelindung dihapus (aturan `2,5× TP1 → SL ke harga TP1` untuk Entri `1/3` No TP tetap berjalan normal).
  4. Apabila harga batal mencapai TP ekstensi dan berbalik menyentuh BE, siklus berakhir secara netral/impas (risiko tetap kembali ke `1×`, tidak menambah hitungan *loss*, dan siklus berikutnya kembali menunggu sinyal normal).
* **Perlakuan Saat Trail TP Terpicu Sendiri pada Entri 1/3 (mode `2× RR`):** Hanya memperpanjang garis TP-nya tanpa mengubah aturan BE.
* **Sinergi dengan 3 Guard (`BE GUARD`) & Baris `BE/RUN` (`DCY`, `KILLSW`, `LK1`, `LK2`, `RNx`):** Begitu posisi berada di BE (baik karena Trail TP maupun pasca-TP1), seluruh 3 pengaman (**Guaranteed Floor**, **Decaying Target** selama `DCY` bar untuk posisi ber-TP, dan **Rejection Kill-Switch** jika `KILLSW:ON`) langsung aktif mengawal posisi. Pada baris **`BE/RUN`** di UI (dan di `Inputs` EA), Anda juga dapat menyetel langsung tahap penguncian profit bertahap untuk Runner `1/3` No TP (**`LK1`**: default `1.5× → 0.5× TP1` dan **`LK2`**: default `2.5× → 1.0× TP1`) serta rasio RR bawaan Runner saat `No TP = OFF` (**`RNx`**, default `2.0`).

---

## 6. Laporan Statistik Real-Time Bulanan ke File `.txt`

EA secara otomatis membuat dan memperbarui file laporan berformat teks biasa di folder standar MetaTrader 5:
`MQL5/Files/SREX_Report_YYYY-MM.txt` (contoh: `SREX_Report_2026-12.txt`).

File dipisahkan **hanya berdasarkan tahun dan bulan** sehingga otomatis membuat laporan baru setiap pergantian bulan. Laporan diperbarui secara **real-time** setiap kali ada posisi tertutup, siklus berakhir, atau saat *Max Equity Drawdown* mencetak rekor baru, dan memuat metrik lengkap ala laporan backtest:

* **Identitas Simbol & Timeframe:** Mencantumkan konteks chart (`Symbol (TF)`), daftar lengkap **`[0] CONFIGURED RULES (SYMBOL & TIMEFRAME)`** untuk setiap aturan aktif/terjeda, serta rincian performa **`[4] PER-SYMBOL & TIMEFRAME BREAKDOWN`** (misal `XAUUSD (M5)`).
* **Ringkasan Performa:** *Starting Balance* bulan berjalan, *Current Balance & Equity*, **Net Profit**, *Gross Profit*, *Gross Loss*, total *Swap/Commission*, **Return %**, **Profit Factor**, *Expected Payoff*, *Recovery Factor*, **Max Equity Drawdown** (Money, `%`, dan waktu kejadian), serta *Max Balance Drawdown*.
* **Statistik Trade:** **Total Trades** (Win/Loss/BE), **Winrate Trade (%)**, pemisahan *Long vs Short Trades*, *Average Win/Loss*, rasio *Actual RR*, *Largest Win/Loss*, serta *Max Consecutive Wins & Losses*.
* **Statistik Siklus:** **Total Siklus** (Profit vs Loss/MaxLoss), **Winrate Siklus (%)**, distribusi kemenangan per gelombang (`W0`, `W1`, `W2`, `W3+`), rekor beruntun siklus profit/loss, jumlah pemicu Jeda Sesi (3× Loss Siklus), jumlah Alert DD `>= 20%`, serta ringkasan performa per simbol & timeframe.

## Pembaruan Terbaru: Mode Tick Flow (`BST/CLM` `ALL/ANY`) & Cooldown Berbasis Bar

* **Tick Flow Logic (`InpTickFlowLogic` / tombol `TF: BST ALL` | `TF: BST ANY` | `TF: CLM ALL` | `TF: CLM ANY` di Tab `3. FILTERS`):**
  * `TF: BST ALL` (`TICK_FLOW_ALL`): Ketiga syarat **Burst/Spike** (*Bid/Ask Imbalance*, *Tick Volume Spike*, dan *Tick Speed*) harus terpenuhi **bersamaan** (`AND`).
  * `TF: BST ANY` (`TICK_FLOW_ANY`): Cukup **salah satu** syarat **Burst/Spike** terpenuhi (`OR`), selama jumlah tick minimum dalam window (`BST`) tercapai.
  * `TF: CLM ALL` (`TICK_FLOW_CALM_ALL`): Mode kebalikan (*Calm Before the Storm*) — ketiga syarat **Tenang** (`Imb <`, `Vol <`, `Spd <`) terpenuhi **bersamaan** (`AND`).
  * `TF: CLM ANY` (`TICK_FLOW_CALM_ANY`): Cukup **salah satu** syarat **Tenang** (`Imb <`, `Vol <`, atau `Spd <`) terpenuhi (`OR`).
  * *Catatan Eksperimen (`CALM` vs `Anti-Chop`):* Jika menguji mode `TF: CLM ALL` di market yang sangat sepi, filter **Anti-Chop (`CHOP: ON`)** dapat ikut memblokir entri karena kondisi `ADX < 20` dan `ATR(14) < 0.85 × ATR(50)`. Coba bandingkan hasil backtest dengan **`CHOP: ON`** maupun **`CHOP: OFF`** di Tab `4. PINGPONG & RE`.
* **Post-Max-Loss Cooldown Berbasis Bar (`InpMaxLossCooldownBars` / `MAXLOSS CD(b)`):** Menggantikan jeda menit tetap dengan jeda dalam satuan jumlah bar TF Rule (default `3` bar, `0 = Off`) setelah siklus menyentuh Max Loss.

## Glosarium Kode Order & Journal (`SX|R<n>|W<n>|<Role>|<SIG>`)

* **`SX`**: Identifier EA **StopReverseExp** (membedakan order dari EA lain atau manual).
* **`R1`, `R2`, `R3`, dst.**: Nomor **Rule** yang selalu disinkronkan dengan nomor urut baris di tabel UI (`1 [R1]`, `2 [R2]`, dst. dengan warna berbeda tiap baris). Posisi lama dari urutan sebelumnya tetap dikenali otomatis oleh EA melalui tiket posisi (`wave_pos_tickets[]`).
* **`W0`, `W1`, `W2`, dst.**: Nomor **Wave** dalam satu siklus:
  * `W0` = Entri awal siklus (dari sinyal atau *Profit Re-Entry*).
  * `W1`, `W2`, dst. = Entri *Stop Reverse* (Martingale pembalik arah setelah wave sebelumnya kena SL).
* **`P1` / `PRIMARY`**: Bagian entri utama (`2/3` risk jika Split = 2, atau `100%` jika Split = 1) dengan target TP sesuai RR (atau `MartPrimaryRR` pada `W1+`).
  * `P1[CONT]` = Entri utama dari **Continuation** (saat posisi aktif sudah *Breakeven*).
  * `P1[RE]` = Entri utama dari **Profit Re-Entry** (siklus lanjutan searah setelah siklus sebelumnya profit di TP).
* **`RN` / `P2` / `RUN` / `RUNNER`**: Bagian entri sisa (`1/3` risk saat Split = 2) dengan target `2x RR` atau `No TP`.
* **`CONT`**: Entri **Continuation** searah saat posisi aktif sudah *Breakeven* (SL di area profit).
* **`RE`**: Entri **Profit Re-Entry** (siklus lanjutan searah setelah siklus sebelumnya berakhir profit di TP).
* **`<SIG>` (Kode Jenis & Detail Sinyal Pembuka Siklus — diwariskan ke gelombang `W1`/`W2`):**
  * **Mode `ANY` (OHLC Biasa):** `SMC[BOS]` (Breakout BOS), `SMC[CHOCH]` (Breakout CHoCH), `SMC[OB]` (Retracement Order Block), `SMC[FVG]` (Retracement Fair Value Gap), `SMC[RBR]` (Retracement Rally-Base-Rally), `SMC[DBD]` (Retracement Drop-Base-Drop), `HLBRK` (Break High/Low Terdekat), `ENG` (Engulfing), `HMR` (Hammer), `SS` (Shooting Star), `STCH` (Stochastic).
  * **Mode `COMBO` (OHLC Biasa + Konfirmasi HA):** `SMC[BOS]+HA`, `SMC[CHCH]+HA` (di notifikasi tampil `COMBO[SMC[CHOCH]+HA]`), `SMC[OB]+HA`, `SMC[FVG]+HA`, `SMC[RBR]+HA`, `SMC[DBD]+HA`, `HLBRK+HA` (Break High/Low Terdekat + HA warna searah), `ENG+S+HA` (Engulfing + Stoch + HA), `HMR+S+HA` (Hammer + Stoch + HA), `SS+S+HA` (Shooting Star + Stoch + HA).
  * **Profit Re-Entry:** `RE`.
