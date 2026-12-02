# Rancang Bangun & Spesifikasi Arsitektur MultiRuleAutoTrader (Versi 3)

Dokumen ini merekam seluruh diskusi, penjelasan kebutuhan pengguna, analisis teknis, serta kesepakatan final mengenai pengembangan fitur dan perbaikan antarmuka Expert Advisor `MultiRuleAutoTrader.mq5`.

---

## 1. Perbaikan Tata Letak Visual UI & Form Dashboard MQL5

### Masalah pada Desain Lama
- Kolom dan area input terlalu sempit, menyebabkan pemotongan teks secara ekstrem (contoh: `Inst`, `Entri M`, `Er Multi`).
- Singkatan yang terlalu pendek membingungkan pengguna dan menyebabkan tumpang tindih (*overlap*) antarkomponen di chart MT5.
- Kotak preview/simulasi terlalu padat dengan informasi yang kurang relevan untuk eksekusi cepat.

### Solusi Desain Baru
- **Pelebaran Form Kiri:** Lebar kolom dan koordinat piksel objek input diperlebar secara signifikan agar label tertulis lengkap tanpa singkatan (seperti `ENTRY MULTIPLIER`, `MULTI TP`, `% TF DELAY`).
- **Pembersihan Tabel Bawah:** Kolom `SIGNALS` yang panjang dan berpotensi memicu teks berdempetan atau tumpang tindih dihapus dari tabel list rules bawah, dan dipusatkan ke **Preview Terminal Box** kanan atas (menampilkan status sinyal aktif serta mode `ANY (OR)` vs `COMBO (AND)`). Ruang tabel bawah menjadi jauh lebih lapang untuk kolom `SYMBOL`, `DIRECTION`, `LOT/RISK`, `RR`, `TF`, `MAX`, `MULT`, `DELAY`, `PRICE BOUNDS`, `AUTO TRAIL`, `STATUS`, dan `ACTIONS`.
- **Perampingan & Penyelarasan Form Trailing:** Istilah usang `BE TP%` dihapus sepenuhnya. Digantikan dengan parameter aktif **`MAX DIST TR`** (jarak kedekatan ke TP dalam satuan EWMA TR, default `1.10`) dan **`RELVOL THR`** (ambang lonjakan volatilitas, default `1.60`). Parameter ini dapat diatur langsung secara mandiri untuk setiap rule di form dashboard tanpa hardcode.
- **Perampingan Preview Kanan:** Area preview/simulasi diperkecil dan difokuskan pada ringkasan esensial:
  - Identitas simbol, timeframe, arah trading, dan ringkasan sinyal aktif.
  - Distribusi lot pada tiap tingkatan Multi TP aktif.
  - Status saklar Trailing serta simulasi matematis dinamis berbasis setting rule aktif.

---

## 2. Mekanisme Grace Period Price Bound (Toleransi 1.5x Timeframe)

### Konsep Dasar
Memberikan toleransi waktu (*grace period*) bagi harga yang sempat keluar dari area Price Bound yang ditentukan (bukan `ALL`), agar tidak kehilangan momentum pembalikan arah di sekitar batas area.

### Aturan & Logika Kerja
1. **Syarat Masuk Terlebih Dahulu:**
   - Mekanisme ini **hanya aktif jika harga sudah pernah masuk** ke dalam zona Price Bound secara sah.
   - Jika harga sejak awal berada di luar area bound dan belum pernah menyentuh rentang harga, toleransi tidak aktif dan order tidak boleh dibuka.
2. **Durasi Toleransi (1.5x TF):**
   - Begitu harga keluar dari zona bound, timer toleransi mulai berjalan dengan durasi $1.5 \times \text{Durasi Timeframe Rule}$.
   - *Contoh:* Pada Rule M5, durasi toleransi adalah $1.5 \times 300\text{ detik} = 450\text{ detik}$ (7,5 menit).
   - Mengikuti basis TF rule yang ditentukan: meskipun sinyal M1 aktif pada rule M5, basis perhitungan durasi toleransi tetap menggunakan M5.
3. **Izin Entri Selama Toleransi:**
   - Selama durasi $1.5\times$ TF ini belum habis, pembukaan posisi **tetap diperbolehkan** meskipun harga secara realtime berada di luar rentang bound.
4. **Reset Timer:**
   - Jika harga sempat masuk kembali ke dalam area bound sebelum durasi habis, timer toleransi di-reset ke nol. Ketika harga keluar lagi di waktu berikutnya, timer $1.5\times$ TF dihitung ulang dari awal.
   - Jika durasi habis dan harga belum kembali masuk, hak entri dicabut sampai harga benar-benar masuk kembali ke dalam bound.
5. **Perilaku Saat Terminal Dimuat Ulang (Restart / Ganti TF):**
   - Timer grace period **tidak disimpan** ke file state biner (`.bin`) untuk menghindari eksekusi order basi/rusak jika terminal ditutup lama.
   - Saat re-attach, jika harga berada di luar bound, statusnya langsung dianggap di luar (tidak berhak entri). Harga wajib masuk kembali ke dalam area secara realtime untuk memulai siklus baru.

---

## 3. Penambahan Sinyal Candlestick: Strong Hammer & Strong Shooting Star

### Logika Deteksi
Kedua pola ini mengidentifikasi penolakan harga ekstrem (*price rejection*) dengan ketentuan proporsi ekor terhadap body.

1. **Strong Hammer (Eksklusif Sinyal BUY):**
   - Ekor/Shadow bawah panjang: $\text{Lower Shadow} \ge 3 \times \text{Body}$.
   - Ekor sebaliknya (atas) kecil: $\text{Upper Shadow} \le 0.8 \times \text{Body}$ (maksimal 80% dari ukuran body lilin).
   - Sapu likuiditas (*liquidity sweep*): Low candle berjalan wajib lebih rendah daripada low candle sebelumnya (`cur_low < prev_low`). Bebas warna body (bisa candle bullish maupun bearish).
2. **Strong Shooting Star (Eksklusif Sinyal SELL):**
   - Ekor/Shadow atas panjang: $\text{Upper Shadow} \ge 3 \times \text{Body}$.
   - Ekor sebaliknya (bawah) kecil: $\text{Lower Shadow} \le 0.8 \times \text{Body}$.
   - Sapu likuiditas (*liquidity sweep*): High candle berjalan wajib lebih tinggi daripada high candle sebelumnya (`cur_high > prev_high`). Bebas warna body.

### Penempatan Stop Loss & Kompensasi Spread
- **Sinyal BUY (Hammer):**
  $$\text{SL} = \text{Low Candle} - (50\% \text{ ATR})$$
  *(Ditutup di harga Bid secara natural, tidak memerlukan tambahan spread).*
- **Sinyal SELL (Shooting Star):**
  $$\text{SL} = \text{High Candle} + (50\% \text{ ATR}) + \text{Spread}$$
  *(Ditutup di harga Ask. Penambahan spread wajib dilakukan agar posisi Sell tidak terpicu stopout prematur oleh selisih spread broker saat harga Bid baru menyentuh High).*

---

## 4. Penambahan Sinyal Indikator: Stochastic + Heikin Ashi Momentum Reversal

Diadaptasi dari logika indikator pembalikan tren dengan penyempurnaan pembacaan serial data MQL5:

### Parameter Baku
- Stochastic: $\%K = 14$, Smoothing $K = 1$, Smoothing $D = 3$.
- Level Ekstrem: Overbought = 80, Oversold = 20.

### Syarat Pembalikan
- **Kondisi BUY:**
  1. Nilai $\%K < 20$ (zona oversold).
  2. $\%K > \%K[1]$ (momentum Stochastic mulai memantul ke atas).
  3. Konfirmasi lilin Heikin Ashi: Ukuran lilin mengecil ($\text{haSize} < \text{haSize}[1]$) **ATAU** warna Heikin Ashi berubah menjadi hijau ($\text{haClose} > \text{haOpen}$).
  4. **Syarat Tambahan Multi-Timeframe (Khusus Sinyal TF M5 ke Atas):** Nilai Stochastic pada TF M1 **juga wajib berada di zona oversold** ($\%K_{\text{M1}} < 20$). Pada M1 tidak perlu syarat perubahan arah $\%K$ atau ukuran lilin Heikin Ashi; cukup konfirmasi level ekstrem oversold. Jika sinyal datang dari M1 itu sendiri, maka berlaku seluruh syarat 1-3 lengkap.
- **Kondisi SELL:**
  1. Nilai $\%K > 80$ (zona overbought).
  2. $\%K < \%K[1]$ (momentum Stochastic mulai memantul ke bawah).
  3. Konfirmasi lilin Heikin Ashi: Ukuran lilin mengecil ($\text{haSize} < \text{haSize}[1]$) **ATAU** warna Heikin Ashi berubah menjadi merah ($\text{haClose} < \text{haOpen}$).
  4. **Syarat Tambahan Multi-Timeframe (Khusus Sinyal TF M5 ke Atas):** Nilai Stochastic pada TF M1 **juga wajib berada di zona overbought** ($\%K_{\text{M1}} > 80$). Pada M1 tidak perlu syarat perubahan arah $\%K$ atau ukuran lilin Heikin Ashi; cukup konfirmasi level ekstrem overbought. Jika sinyal datang dari M1 itu sendiri, maka berlaku seluruh syarat 1-3 lengkap.

---

## 5. Mode Sinyal: ANY (OR) vs COMBO (AND) & UI Adaptif

### Pilihan Sinyal pada Form
Tersedia 3 kelompok sinyal:
1. `[ENG]` : *Strong Engulfing Reversal*
2. `[HMR/SS]` : *Strong Hammer* (Buy) / *Strong Shooting Star* (Sell)
3. `[ST+HA]` : *Stochastic + Heikin Ashi Reversal*

### Saklar Signal Mode
- **Mode ANY (OR) - Default:**
  - Default: Semua opsi sinyal tercentang aktif.
  - Eksekusi terjadi jika **salah satu** dari sinyal yang dicentang valid.
- **Mode COMBO (Konfirmasi Ganda Wajib & STOCH+HA):**
  - Mengeliminasi ambiguitas candle fisik yang mustahil merangkap (Engulfing sekaligus Pinbar) dengan menyederhanakan pilihan menjadi 2 paket konfirmasi ganda:
    1. **Paket 1: `[x] ENG & STOCH+HA`** (Pola Engulfing terverifikasi filter momentum jenuh Stochastic + Heikin Ashi).
    2. **Paket 2: `[x] HAMMER & STOCH+HA`** / **`[x] SHOOTING & STOCH+HA`** (Pola Rejection ekor panjang terverifikasi filter momentum jenuh Stochastic + Heikin Ashi).
  - **Dukungan Keduanya Aktif (Filosofi "Sama tapi Berbeda"):** Pengguna dapat mencentang **kedua paket aktif sekaligus**. EA akan mengeksekusi paket mana saja yang lebih dulu terbentuk valid (baik Lilin = `ENG & STOCH+HA` maupun Lilin = `HAMMER/SS & STOCH+HA`). Semua order yang keluar di mode COMBO dijamin 100% selalu terverifikasi filter Stochastic + Heikin Ashi tanpa pengecualian.

### Tampilan Dinamis Berdasarkan Arah (Direction)
- `BUY ONLY`:
  - Mode ANY: `[x] ENG`, `[x] HAMMER`, `[x] STOCH+HA`.
  - Mode COMBO: `[x] ENG & STOCH+HA` dan `[x] HAMMER & STOCH+HA`. Opsi Shooting Star disembunyikan.
- `SELL ONLY`:
  - Mode ANY: `[x] ENG`, `[x] SHOOTING`, `[x] STOCH+HA`.
  - Mode COMBO: `[x] ENG & STOCH+HA` dan `[x] SHOOTING & STOCH+HA`. Opsi Hammer disembunyikan.
- `BUY & SELL` (BOTH):
  - Mode ANY: `[x] ENG`, `[x] HMR/SS`, `[x] STOCH+HA`.
  - Mode COMBO: Menampilkan label terpadu **`[x] HMR/SS & STOCH+HA`** bersanding dengan `[x] ENG & STOCH+HA`.
  - **Perilaku Eksekusi Mode BOTH pada Paket COMBO Kedua:**
    - Saat EA mengevaluasi lilin untuk sinyal **BUY**, tombol ini otomatis bertindak memvalidasi konfirmasi ganda **`HAMMER & STOCH+HA`**.
    - Saat EA mengevaluasi lilin untuk sinyal **SELL**, tombol ini otomatis bertindak memvalidasi konfirmasi ganda **`SHOOTING & STOCH+HA`**.
    - Pendekatan ini menjaga ukuran tombol tetap proporsional dan tidak terpotong di Form Deck tanpa mengorbankan fungsionalitas dua arah.

### Tampilan pada Tabel Daftar Rule
Kolom sinyal pada tabel menampilkan daftar tag ringkas dan rapi:
`[ENG]` `[HMR/SS]` `[ST+HA]` disertai penanda mode `[OR]` atau `[AND]`.

---

## 6. Penggantian Delay Detik Menjadi `% TF Delay`

### Alasan Penggantian
Satuan detik (`InpDelaySeconds = 5`) kaku pada multi-timeframe dan rawan memicu false signal pada lilin Heikin Ashi yang baru terbentuk beberapa detik.

### Konsep: Minimum Candle Progress Gate
- Mengukur usia perjalanan candle berjalan:
  $$\text{Progress} = \frac{\text{Waktu Berjalan Candle}}{\text{Total Durasi Timeframe}} \times 100\%$$
- Parameter input berupa persentase (contoh default: `30%`).
- **Cara Kerja:**
  - Sinyal diabaikan selama usia candle masih di bawah ambang batas (misal $< 30\%$).
  - Begitu usia candle $\ge 30\%$, sinyal valid diizinkan untuk dieksekusi.
  - Jika sinyal muncul saat candle sudah mendekati akhir (misal sisa 30 detik pada M5, di mana progres sudah 90%), sinyal **langsung dieksekusi seketika** tanpa tertahan.
  - Pada Rule M5 yang memvalidasi sinyal M1, basis perhitungan persennya dihitung dari durasi lilin M1 (60 detik).
- Mode `TF Close` (validasi pada candle bar index 1 yang sudah tertutup) tetap dipertahankan sebagai opsi alternatif.

---

## 7. Arsitektur Trailing TP Baru: EWMA True Range

Menggantikan indikator ATR klasik yang lambat dengan model *Relative Volatility* berbasis *Exponential Weighted Moving Average of True Range* (EWMA TR) pada candle berjalan (`shift 0`).

### Rumus Matematis
1. **True Range Bar Berjalan (`CurrTR`):**
   $$\text{TR} = \max\Big(\text{High} - \text{Low},\; |\text{High} - \text{Close}[1]|,\; |\text{Low} - \text{Close}[1]|\Big)$$
2. **Baseline Volatilitas (`EWMA_TR`):**
   Dihitung dari 30 bar sebelumnya dengan koefisien peluruhan $\lambda = 0.90$:
   $$\text{EWMA}_t = \lambda \cdot \text{EWMA}_{t-1} + (1 - \lambda) \cdot \text{TR}_t$$
3. **Relative Volatility (`RelVol`):**
   $$\text{RelVol} = \frac{\text{CurrTR}}{\text{EWMA\_TR}}$$

### Pemisahan Perilaku: Trail BE vs Trail TP vs Trail SL

```
                                  [ POSISI TERBUKA ]
                                          |
                      +-------------------+-------------------+
                      |                                       |
           [ KEDEKATAN JARAK ]                        [ KEDEKATAN JARAK ]
       (Sisa Jarak <= 1.10x EWMA TR)              (Sisa Jarak <= 1.10x EWMA TR)
                      |                                       |
                      v                                       +-------------------+
               [ TRAIL BE ]                                                       |
        (Amankan Modal ke Impas)                                          [ LONJAKAN VOLATILITAS ]
       *Berjalan Tanpa Menghiraukan                                       (RelVol >= 1.60x EWMA)
         Kondisi Volatilitas Pasar                                                |
                                                                                  v
                                                                          [ TRAIL TP EXTEND ]
                                                                      (Target Diperpanjang Proporsional)
                                                                                  |
                                                                                  v
                                                                           [ TRAIL SL LOCK ]
                                                                       (Kunci Profit ke Level TP Lama)
```

### Matriks Solusi Perbaikan Masalah & Logika Trail BE
| Masalah / Keterbatasan Awal | Solusi yang Diterapkan di v10 | Lokasi & Implementasi |
|---|---|---|
| **1. Ketiadaan Kontrol di UI Panel** | Ditambahkan tombol interaktif `BTN_TOGGLE_BE_MODE` (`BE: PROX` Cyan / `BE: PROF` Gold) | Row F UI Form Dashboard & HTML Preview |
| **2. Scope Global (F7) bukan Per-Rule** | Konfigurasi BE Mode & Multiplier dipindahkan ke level per-rule | Struct `AutoTraderRule` & `SPositionTracking` |
| **3. Input `BE%` Mati di Mode Profit** | Label & field input otomatis berganti dinamis: `BE%:` (persentase) atau `xTR:` (pengali) | Row F edit box `INP_TRAIL_BE_DIST` |
| **4. Multiplier 1.5x Hardcoded** | Angka pengali kini fleksibel per-rule via field `xTR:` (default `1.5x`, bebas diubah) | `g_form_be_profit_mult` & `InpTrailBEProfitMult` |
| **5. Moving Goalpost Lonjakan Volatilitas** | Nilai EWMA TR dibekukan saat posisi dibuka (*entry snapshot*), target stabil | `initial_ewma_tr` di `RegisterPositionTracking` |
| **6. Overshoot TP pada Target Pendek** | Pemicu BE dibatasi otomatis maksimal $\le 75\%$ dari target TP | Cap otomatis `req_gain <= base_target_dist * 0.75` |
| **7. Guardrail TP=0 & Proximity Tanpa TP** | Pemindahan filter `cur_tp <= 0` dari kepala loop trailing ke tahap TP Extend, ditambah Smart Fallback otomatis ke `initial_sl_dist` atau $1.5\times$ snapshot TR | Trail BE kini 100% aktif mengawal posisi tanpa TP |
| **8. Persistensi State Antar-Reload** | Format biner dinaikkan ke v10 dengan kompatibilitas mundur penuh dari v9 ke bawah | `SaveStateToFile()` & `LoadStateFromFile()` v10 |
| **9. Keterlambatan Lock saat Spike di TF Besar (H1/H4) & Candle Impulsif** | Menggunakan `MathMax(snap_tr, ewma_tr)` plus *Impulsive Surge Override* (`rel_vol >= 1.3` atau `gain >= 1.35x req_gain`) dengan penjaga *StopLevel* | Kunci BE instan pada lonjakan impulsif tanpa *moving goalpost* |

1. **Trail BE (Pengamanan Modal Mandiri):**
   - **Murni berbasis jarak target TP atau volatilitas modal.** Tidak membutuhkan lonjakan volatilitas.
   - Pilihan pendekatan (Dapat diatur langsung per-rule via UI Dashboard Row F tombol `BE: PROX` / `BE: PROF`):
     - *Opsi 1 (`TRAIL_BE_PROXIMITY` - Default & Rekomendasi):* Aktif saat sisa jarak menuju TP $\le \text{BE\%}$ dari target TP awal (`rem_dist <= base_target_dist * be_pct`) dan posisi sudah profit $\ge (100 - \text{BE})\%$. Memiliki *Smart Fallback* jika order dibuka tanpa TP (`TP = 0`), di mana target dialihkan ke jarak SL awal atau $1.5\times$ snapshot EWMA TR.
     - *Opsi 2 (`TRAIL_BE_PROFIT`):* Aktif saat running profit mencapai $\text{Multiplier} \times \max(\text{Snapshot EWMA TR}, \text{Current EWMA TR})$ dari harga Open. Penggunaan `ewma_tr` terhalus menggantikan `curr_tr` menjaga keseimbangan antara ketahanan terhadap transisi sesi sepi ke ramai dengan kestabilan target bebas *moving goalpost* saat muncul candle impulsif tunggal. Pada pergerakan normal, sistem tetap menunggu `leg_bars >= 2` (minimal satu lilin tertutup di area profit) guna meredam noise awal, sementara pada lonjakan impulsif (`rel_vol >= 1.3` atau profit $\ge 1.35\times$ target) penguncian BE langsung dieksekusi seketika selama harga telah melewati `spread + StopLevel` broker, serta tetap dibatasi maksimal $\le 75\%$ jarak TP (*Overshoot Protection*).
   - Menggeser SL ke Break-Even (`Open ± Spread`) untuk mengunci posisi bebas risiko tanpa risiko terpicu prematur di awal pergerakan posisi.
2. **Trail TP Extension (Perpanjangan Target Selektif):**
   - Wajib memenuhi **dua syarat sekaligus**:
     1. Jarak ke TP sudah dalam zona progres target ($\le \text{EXT DIST\%}$).
     2. Terjadi ledakan momentum nyata ($\text{RelVol} \ge \text{RELVOL THR}$).
   - TP diperpanjang secara proporsional terhadap kelebihan volatilitas:
     $$\text{Extend} = (\text{RelVol} - \text{RELVOL THR}) \times \text{ATR} \times 0.70$$
     *(Dibatasi maksimal ekstensi $1.80\times \text{ATR}$).*
3. **Terminologi Kunci Trailing Engine:**
   - **Unbroken Profit Leg (Continuous Impulse Leg):** Rangkaian lilin searah tanpa terputus (maksimal 4 candle ke belakang) yang ditutup di zona profit terhadap entry price. Khusus digunakan mesin TP Extend untuk mengukur impuls momentum (`curr_tr`).
   - **Reset-on-Breach Lookback (Streak Reset):** Begitu harga mengalami koreksi dan lilin ditutup di area BE/loss, rantai impuls terputus dan perhitungan True Range di-reset ulang dari candle berjalan.
4. **Trail SL Bertingkat:**
   - Hanya terpicu jika Trail TP berhasil di-extend terlebih dahulu.
   - Begitu TP diperpanjang, SL otomatis digeser mengunci level TP sebelumnya saat harga mendekati TP baru.

### Perilaku Saat Modifikasi Manual SL / TP oleh Pengguna
Sistem trailing didesain sepenuhnya toleran dan adaptif terhadap intervensi manual pengguna di chart:
- **Modifikasi SL Manual (One-Way Protection):**
  - Mesin trailing membaca nilai SL live posisi (`m_position.StopLoss()`) pada setiap tick.
  - EA menerapkan aturan proteksi satu arah: SL hanya akan dimodifikasi jika level Break-Even yang dihitung lebih menguntungkan dibanding SL saat ini (`be_sl > cur_sl` untuk BUY, atau `be_sl < cur_sl` untuk SELL).
  - Jika pengguna telah menggeser SL secara manual lebih jauh ke arah profit (melebihi titik BE), EA **tidak akan menurunkan/memundurkan SL** kembali ke titik BE, melainkan langsung menandai `be_applied = true` dan mengizinkan tahapan trailing berikutnya berjalan.
- **Modifikasi TP Manual (Dynamic Proximity Adaptation):**
  - Sisa jarak menuju target dihitung secara live terhadap level TP terbaru dari server broker: `dist_to_tp = MathAbs(cur_tp - price) / ewma_tr`.
  - Jika pengguna menggeser TP lebih jauh atau lebih dekat, ambang kedekatan trailing dan trigger Break-Even secara otomatis menyesuaikan diri terhadap TP baru tersebut.
  - Perpanjangan TP lanjutan (*TP Extend*) saat lonjakan volatilitas (`RelVol >= 1.60x`) tetap berfungsi normal dan bertolak dari level TP hasil modifikasi manual tersebut.

### Interaksi dengan Multi TP Independen & Proteksi TP Runner
- Pada pembagian `Multi TP >= 2`:
  - **TP1 (target terdekat) DILARANG di-extend** agar profit pertama dapat terealisasi secara pasti dan cepat.
  - **Hanya target TP paling ekstrem (runner)** yang memenuhi syarat perpanjangan saat terjadi lonjakan volatilitas (`RelVol >= 1.60x`). Untuk BUY adalah tiket dengan TP tertinggi; untuk SELL adalah tiket dengan TP terendah.
- Trail BE tetap bekerja mengamankan modal (menggeser SL ke BE) ketika sisa jarak menuju target mencapai threshold $\le 20\%$.

---

## 4. Persistensi Form Input Saat Interaksi Dashboard

### Masalah Form Reset Saat Toggle
Saat pengguna sedang mengisi atau mengubah kolom di form deck (misalnya simbol, lot, RR, TF, batas harga, trailing distance, multiplier, atau limit order), lalu mengklik tombol toggle (seperti tombol sinyal **ENG / HMR / STOCH**, tombol mode **ANY / COMBO**, tombol **DELAY % / TF CLOSE**, tombol **MAX ORD**, atau navigasi **PREV / NEXT** tabel rules), fungsi UI memanggil `CreateDashboardUI()`. Karena objek-objek input teks di MT5 dihancurkan dan dibuat ulang saat rebuild UI, isi kolom yang sudah diketik pengguna terhapus dan kembali ke nilai default.

### Solusi Sinkronisasi Terpusat (`CaptureFormInputs`)
- Membuat helper sinkronisasi `CaptureFormInputs()` yang dipanggil sebelum rebuild UI pada setiap event klik tombol form.
- Menyimpan teks simbol, nilai RR, lot, TF, Max Orders, Multiplier, Multi TP, % TF Delay, Trailing Distance, RelVol, dan Price Bounds ke variabel status memori (`g_form_*`).
- Menerapkan mekanisme yang sama pada `TradeManagerReversalRadar` (`CaptureRadarFormInputs()`) sehingga form input radar tidak pernah hilang saat beralih mode sinyal atau toggle % delay.

---

## 5. Instant Auto-Pause pada Max Orders, Toggle M1 (M5), dan Kontrol UI Sisa Jarak BE

### A. Instant Auto-Pause Seketika Saat Batas Max Order Tercapai
- **Penyebab Masalah Sebelumnya:** Penonaktifan rule (`active = false`) sebelumnya hanya diperiksa di awal loop tick, sehingga jika rule membuka order ke-$N$ (misalnya 2 dari limit 2), status rule tertunda menjadi `PAUSED` sampai seluruh posisi tersebut tertutup.
- **Penyempurnaan:** Begitu order ke-$N$ dieksekusi di blok BUY maupun SELL dan `orders_opened_count >= max_orders`, rule **seketika langsung dinonaktifkan (`active = false`)**, status disimpan ke file bin, dan tombol pada tabel bawah seketika berubah menjadi **`[PAUSED]` (merah)**.
- **Transparansi Tampilan Counter:** Kolom `MAX` di tabel bawah menampilkan progres riil `orders_opened_count / max_orders` (contoh: `2/2x` dengan teks merah saat limit tercapai, atau `UNL` untuk unlimited).
- **Aktivasi Ulang Bersih (Reliable Reactivation Lifecycle):**
  - **Akar Masalah (Bug Lama):** Jika rule sudah mencapai batas order (`orders_opened_count >= max_orders`) lalu user melakukan `EDIT` untuk memperbarui parameter tanpa menaikkan angka `Max Orders`, rule tetap tertahan dalam status `PAUSED` dan counter tidak ter-reset, sehingga EA terlihat mati suri dan menuntut re-attach EA.
  - **Standar Solusi:**
    1. **Saat Submit Form Edit (`BTN_SUBMIT_RULE`):** Menyimpan perubahan rule langsung mengeset `active = true` dan mereset `orders_opened_count = 0` secara mutlak, sehingga rule siap menyongsong siklus sinyal baru.
    2. **Saat Toggle Manual Status (`BTN_TOGGLE_RULE`):** Menekan tombol untuk mengaktifkan kembali rule (`active = true`) otomatis mereset `orders_opened_count = 0` tanpa syarat, menjamin rule tidak langsung dibekukan ulang di tick pertama.

### B. Toggle M1 Khusus Timeframe M5
- **Tampilan Dinamis:** Tombol toggle **`[M1: ON]` / `[M1: OFF]`** tampil di Row C Form Deck bersanding dengan input Timeframe **hanya jika Timeframe yang dipilih adalah M5**. Jika Timeframe selain M5 (M1, M15, M30, H1), tombol ini otomatis disembunyikan.
- **Logika:** Default adalah **ON**. Jika `ON`, rule M5 akan mendeteksi sinyal utama lilin M5 dan menerima early signal lilin M1. Jika `OFF`, rule M5 murni hanya mengecek lilin M5. Pilihan ini tersimpan persisten per rule (`allow_m1_fallback`) pada format binary v5.
- **Tabel Bawah:** Rule yang aktif fallback M1 menampilkan indikator `[M5+M1]`.

### C. Kontrol UI Parameter Sisa Jarak Trail BE (`BE DIST%`)
- **Form Deck (Row E):** Ditambahkan input **`BE DIST%:`** (default `30%`, rentang 1-100%) bersanding dengan `MAX DIST TR` (1.1) dan `RELVOL THR` (1.6).
- **Preview Terminal Box:** Menampilkan kalkulasi: `Auto Trail BE: Sisa Target <= 30% -> Kunci BE`.
- **Tabel Bawah (Kolom `AUTO TRAIL`):** Menampilkan ringkasan konfigurasi rule: `BE:30%|D:1.1|RV:1.6`.
- **Format State Persistence (v5):** Format file binary `EAT_MultiRules_<login>.bin` ditingkatkan ke versi 5 untuk menyimpan `trail_be_rem_dist_pct` dan `allow_m1_fallback` dengan backward compatibility penuh terhadap file versi 4.

### D. Normalisasi Volume Multi-TP & Diagnostic Trade Logging
- **Akar Masalah (Bug Invalid Volume):** Pada Multi-TP (misal Multi TP = 2), pembagian lot (`pool / mtp`) menghasilkan pecahan desimal yang melanggar `SYMBOL_VOLUME_STEP` broker (contoh: 0.51 lot dibagi 2 menjadi 0.255 lot pada BTCUSD dengan step 0.01), sehingga server broker menolak order dengan pesan `[Invalid volume]`.
- **Standar Solusi:**
  1. **Fungsi Terpusat `NormalizeLotSize(sym, raw_lot)`:** Menyelaraskan seluruh kalkulasi lot (Fixed, Risk %, Risk Money, dan pembagian pecahan Multi-TP) dengan `SYMBOL_VOLUME_STEP`, `SYMBOL_VOLUME_MIN`, serta pembulatan presisi desimal dinamis (`lot_digits`).
  2. **Audit Eksekusi Multi-TP:** Setiap pecahan lot pada `plan_lot[p]` dan `cur_lot` dipastikan melewati normalisasi sebelum dikirim ke `m_trade.Buy()` / `m_trade.Sell()`.
  3. **Trade Error Diagnostics:** Menambahkan log penolakan eksekusi broker (`PrintFormat("[BUY/SELL FAILED]...")`) yang merinci kode error `ResultRetcode()` dan deskripsinya ke tab Experts agar masalah server/broker selalu terlihat transparan.

---

## 6. Mode Continuation Entry & Mode Lot Berbasis Mata Uang Akun (Risk Money)

### A. Mode Continuation Entry (Default: OFF / Sequential)
- **Logika:**
  - Jika `continuation_mode = false` (Sequential): Rule menunggu seluruh posisi yang sedang terbuka pada simbol tersebut tertutup sebelum dapat membuka siklus order baru.
  - Jika `continuation_mode = true` (Continuation): Rule diperbolehkan membuka entri baru meskipun ada posisi terbuka yang sedang berjalan, **dengan syarat arah sinyal searah** dengan posisi berjalan (Buy hanya boleh tambah Buy, Sell hanya boleh tambah Sell). Jika ada posisi berlawanan, entri diblokir.
- **Independensi Lintas Rule dan Lintas Simbol:**
  - **Interaksi Antar-Rule pada Simbol yang Sama:**
    - Jika Rule A telah membuka posisi BUY, lalu Rule B (pada simbol yang sama) mendeteksi sinyal BUY: Rule B **bisa membuka order** asalkan `continuation_mode` pada Rule B aktif (`true`).
    - Jika Rule B mendeteksi sinyal SELL saat posisi BUY masih terbuka: Rule B **tetap diblokir** (meskipun continuation aktif) demi mencegah hedging/locking arah berlawanan di simbol yang sama.
    - Jika `continuation_mode` pada Rule B nonaktif (`false` / sequential): Rule B tidak akan mengeksekusi order baru sampai seluruh posisi di simbol tersebut bersih.
  - **Independensi Penuh Lintas Simbol:**
    - Pengecekan posisi (`CountOpenPositions(sym)`) berjalan strictly **per-simbol**.
    - Keberadaan posisi terbuka di satu simbol (misal `BTCUSD` oleh Rule 1) **sama sekali tidak mempengaruhi** rule di simbol lain (misal `ETHUSD` atau `EURUSD` oleh Rule 2). Rule di simbol lain tetap bebas membuka order terlepas dari apakah `continuation_mode` miliknya bernilai ON maupun OFF.
- **UI:** Tombol `CONT: ON` (neon gold) / `CONT: OFF` (abu-abu) di Form Deck Row D serta badge status `[CONT]` / `[SEQ]` di tabel rule list.

### B. Mode Lot Berbasis Mata Uang Akun (`LOT_RISK_MONEY`)
- Menghitung ukuran lot secara dinamis berdasarkan nominal mata uang akun (contoh: 30 USD, 30 EUR, atau 50 USC).
- Menggunakan nilai tick per simbol (`SYMBOL_TRADE_TICK_VALUE` / `SYMBOL_TRADE_TICK_SIZE`) terhadap jarak stop loss point.
- **Prinsip Granularitas Diskrit & Konservatif:**
  - Di pasar riil, risiko nominal tidak pernah bisa persis sampai sen terakhir karena volume trading terikat batasan diskrit broker (`SYMBOL_VOLUME_STEP` dan `SYMBOL_VOLUME_MIN`).
  - Kalkulasi lot menggunakan pembulatan ke bawah (`MathFloor`) ke kelipatan step terdekat untuk menjamin kerugian aktual saat terkena SL **tidak akan melampaui** nominal risiko yang ditetapkan (contoh: target risiko 50 USC menghasilkan lot diskrit dengan risiko riil ~49 USC, bukan dinaikkan ke atas yang bisa membengkak menjadi 51+ USC).
  - Normalisasi ini juga diaplikasikan secara rekursif saat lot dipecah ke beberapa tingkatan Multi-TP.
- Tombol lot mode di UI berputar: `FIXED LOT` -> `% RISK` -> `[CURRENCY]` (contoh: `USD` / `USC`).

### C. Pembaruan Nilai Default Sistem
- Timeframe acuan default: **M5** (`5`).
- Sisa jarak target untuk Trail BE: **20%** (`InpTrailBERemDistPct = 0.20` / `20%`).
- Multi TP: **2** (`InpMultiTP = 2`).
- Format binary state naik ke **v6** untuk AutoTrader dan **v7** untuk Radar.

---

## 7. Sistem Resolusi Tiket Posisi MT5 & Auto-Adoption Posisi Berjalan

### A. Resolusi Tiket Posisi MT5 (`ResolvePositionTicket`)
- **Akar Masalah:**
  - Fungsi eksekusi standar `m_trade.Buy()` / `m_trade.Sell()` mengembalikan `m_trade.ResultOrder()` (tiket order) dan `m_trade.ResultDeal()` (tiket deal).
  - Pada akun retail MT5 tipe Hedging maupun broker dengan eksekusi pasar dinamis, nomor tiket posisi terbuka (`PositionSelectByTicket`) kerap berbeda dari nomor order awal.
  - Jika EA hanya mendaftarkan `deal_tkt = m_trade.ResultOrder()`, maka saat `ProcessAutoTrailSLTP()` mengecek `m_position.SelectByTicket(tkt)`, pemanggilan tersebut gagal (`false`) dan menandai tracking nonaktif (`active = false`), sehingga posisi kehilangan pengawalan Auto Trail sejak tick pertama.
- **Standar Solusi:**
  - Dibuat fungsi resolver bertingkat `ResolvePositionTicket(order_ticket, deal_ticket, sym)`:
    1. Cek langsung `PositionSelectByTicket(order_ticket)`. Jika langsung valid, gunakan `order_ticket`.
    2. Cek histori deal eksekusi via `HistoryDealSelect(deal_ticket)` lalu ambil `DEAL_POSITION_ID` dan validasi via `PositionSelectByTicket(pos_id)`.
    3. Fallback: Cari posisi terbuka paling baru pada simbol tersebut yang memiliki `m_position.Magic() == InpMagicNumber`.

### B. Auto-Adoption Posisi Berjalan (`AdoptOpenEAPositions`)
- **Penyebab Insiden (EA Reload / Reset RAM):**
  - Array pelacakan `g_tracking_list[]` berada di memori RAM. Jika EA ter-reload (recompile, ganti timeframe chart, restart terminal MT5, atau submit edit form), list tracking di RAM menjadi kosong sementara order di broker masih berjalan.
  - Akibatnya, posisi yang sudah berjalan tidak lagi dikawal oleh Trail BE maupun TP Extend, sehingga bisa langsung menyentuh TP tanpa pernah di-extend.
- **Standar Solusi:**
  - Diterapkan fungsi `AdoptOpenEAPositions()` yang dipanggil di setiap `OnInit()` dan awal loop `OnTick()`.
  - **Prinsip Keamanan & Isolasi:**
    - **Hanya Posisi Milik EA:** Filter strictly `m_position.Magic() == InpMagicNumber`.
    - **Order Manual Tidak Disentuh:** Order manual (`Magic == 0`) maupun order dari EA lain sama sekali tidak diadopsi atau diganggu.
    - Menghubungkan kembali posisi berjalan dengan konfigurasi rule aktif yang sesuai pada simbol tersebut (timeframe, trail dist, relvol threshold, dan BE distance ratio).
    - Jika rule spesifik telah dihapus atau dipause namun ordernya masih terbuka di broker, posisi tetap dikawal menggunakan default safety trail parameter.
  - Memperbaiki bug typo perbandingan magic number di loop Multi-TP check: `m_position.Magic() == InpMagicNumber` (sebelumnya `m_position.Magic() == m_position.Magic()`).

---

## 8. Pembersihan State Price Bound & Kompensasi Spread pada Perhitungan Net RR

### A. Reset Runtime Price Bound & Sinyal Saat Aktivasi Ulang Rule (BTN_TOGGLE_RULE)
- **Akar Masalah:**
  - Fitur *Price Bound Grace Period* memberi waktu toleransi 1.5x Timeframe sejak harga terakhir kali meninggalkan zona bound (`bull_bound_exit_time`).
  - Ketika sebuah rule selesai membuka order hingga limit tercapai (misal `max_orders = 1`), rule otomatis berstatus `PAUSED`. Namun variabel runtime di RAM: `bull_bound_entered_time`, `bear_bound_entered_time`, `bull_bound_exit_time`, dan `bear_bound_exit_time` masih menyimpan timestamp dari order sebelumnya.
  - Saat pengguna mengaktifkan kembali rule tersebut via tombol `[PAUSED] -> [ACTIVE]` di dashboard, kode lama hanya me-reset `orders_opened_count = 0` tanpa membersihkan variabel bound.
  - Akibatnya, pada tick pertama setelah aktif, EA menganggap harga masih berada dalam Grace Period dari sentuhan bound lama, sehingga order baru langsung terbuka meskipun harga riil saat itu belum menyentuh batas harga (Price Bound).
- **Standar Solusi:**
  - Pada penanganan event klik `BTN_TOGGLE_RULE_`, saat status berubah menjadi aktif (`g_rules[i].active == true`), seluruh variabel runtime bound di-clear bersih ke `0`:
    ```mql5
    g_rules[i].bull_bound_entered_time = 0;
    g_rules[i].bear_bound_entered_time = 0;
    g_rules[i].bull_bound_exit_time    = 0;
    g_rules[i].bear_bound_exit_time    = 0;
    for(int k = 0; k < 2; k++)
    {
       g_rules[i].last_bull_bar[k] = 0;
       g_rules[i].last_bear_bar[k] = 0;
       g_rules[i].bull_last_checked_bar[k] = 0;
       g_rules[i].bear_last_checked_bar[k] = 0;
    }
    ```
  - Ini menjamin rule yang baru diaktifkan kembali wajib menunggu harga benar-benar memasuki zona price bound yang ditentukan dan lilin sinyal baru terkonfirmasi.

### B. Kompensasi Spread pada Target TP untuk Keakuratan Rasio Net RR Moneter
- **Akar Masalah (Erosi Spread saat Likuidasi Posisi):**
  - Pada transaksi **SELL**:
    - Order dibuka di harga **Bid**.
    - Penutupan order (baik terkena SL maupun TP) dieksekusi di harga **Ask** ($\text{Ask} = \text{Bid} + \text{Spread}$).
    - Stop loss diletakkan di `sl_price = High + 50% ATR + Spread`, sehingga $\text{sl\_dist} = \text{sl\_price} - \text{Bid}$. Kerugian aktual saat kena SL adalah penuh sebesar $\text{sl\_dist}$ (contoh: 52 USC).
    - Namun jika TP diletakkan di $\text{Bid} - (\text{sl\_dist} \times \text{RR})$, order hanya akan terlikuidasi saat harga Ask menyentuh level tersebut. Pada saat itu, harga Bid broker berada di level $\text{tp\_price} - \text{Spread}$, sehingga profit moneter bersih yang diterima terpotong sebesar 1x spread ($\text{sl\_dist} \times \text{RR} - \text{Spread}$). Misalnya pada RR 1:2, kerugian SL 52 USC hanya menghasilkan profit TP 97 USC bukan 104 USC.
  - Pada transaksi **BUY**:
    - Order dibuka di harga **Ask** dan ditutup di harga **Bid**.
    - Keuntungan saat menyentuh target kotor $\text{Ask} + (\text{sl\_dist} \times \text{RR})$ mengalami pemotongan serupa saat ditutup di harga Bid.
- **Standar Solusi (Spread-Compensated TP):**
  - Formula penentuan level Take Profit diperluas dengan memasukkan kompensasi spread live broker:
    - **BUY TP:**
      $$\text{tp\_price} = \text{Ask} + (\text{sl\_dist} \times \text{RR}) + \mathbf{\text{Spread}}$$
      (Termasuk pada setiap tingkatan Multi-TP: $\text{Ask} + (\text{sl\_dist} \times \text{RR} \times t) + \mathbf{\text{Spread}}$).
    - **SELL TP:**
      $$\text{tp\_price} = \text{Bid} - (\text{sl\_dist} \times \text{RR}) - \mathbf{\text{Spread}}$$
      (Termasuk pada setiap tingkatan Multi-TP: $\text{Bid} - (\text{sl\_dist} \times \text{RR} \times t) - \mathbf{\text{Spread}}$).
  - Dengan kompensasi ini, begitu harga Bid/Ask pasar menyentuh TP dan order ditutup, profit moneter bersih yang masuk ke saldo akun tepat bernilai $1 : \text{RR}$ secara presisi (contoh: Risk 52 USC menghasilkan Reward 104 USC pada RR 1:2).

---

## 9. Sistem Pengurutan Kolom Tabel List & Penyempurnaan Kolom Header (Price & TP)

### A. Fitur Interaktif Sortir Kolom Tabel Rules List
- **Mekanisme Kerja:**
  - Header tabel pada daftar aturan diubah dari label teks biasa menjadi tombol interaktif klik (`BTN_TH_NO`, `BTN_TH_SYM`, `BTN_TH_DIR`, `BTN_TH_LOT`, `BTN_TH_RR`, `BTN_TH_TF`, `BTN_TH_MAX`, `BTN_TH_MULT`, `BTN_TH_TP`, `BTN_TH_DELAY`, `BTN_TH_PRICE`, `BTN_TH_TRAIL`, `BTN_TH_STATUS`).
  - **Status Default:** Default pengurutan adalah berdasarkan kolom **NO** (urutan indeks alami pembuatan aturan `#1, #2, #3, ...`).
  - **Perilaku Toggle:**
    - Mengklik kolom baru akan mengurutkan data secara **Ascending (▲)**.
    - Mengklik kolom yang sama akan membalik urutan menjadi **Descending (▼)**.
    - Mengklik kolom **NO** mengembalikan urutan ke nomor indeks default.
  - **Prinsip Keamanan Eksekusi (Index Mapping Indirection):**
    - Pengurutan murni dilakukan di lapisan presentasi UI (`GetSortedRuleIndices()`) menggunakan pemetaan indeks *virtual* (`int sorted_indices[]`).
    - Array data asli di disk dan memori (`g_rules[]`) **tidak pernah diubah urutannya**, sehingga siklus loop scanning tick dan eksekusi order pada engine trading tetap 100% stabil, deterministik, dan terisolasi.

### B. Penyempurnaan Kolom Header: Singkatan PRICE & Pemulihan Kolom TP
- **Kolom Price Bound:**
  - Header pada tabel list diubah dan disingkat menjadi cukup **`PRICE`** (`s_price = "PRICE"`).
  - Teks di Form Deck (`PRICE BOUNDS:`), preview terminal box, dan log sistem tetap mempertahankan penamaan lengkap *Price Bound* / *Price Bounds*.
- **Kolom Multi TP:**
  - Menampilkan kembali kolom terpisah untuk **Multi TP** di tabel list dengan teks header cukup **`TP`** bersanding di sebelah `MULT`.
  - Menampilkan informasi tingkat tier TP per rule (misal `1x`, `2x`).
  - Preview Terminal Box tetap menampilkan rincian simulasi Multi TP secara utuh tanpa ada perubahan.

---

## 10. Penyempurnaan Validasi Dual-Check Trail BE & Penyeragaman Default 20%

### A. Validasi Dual-Check Proximity Sisa Jarak & Gain Riil
- **Akar Masalah:**
  - Sebelumnya, syarat pemicu BE hanya mengecek `rem_dist <= max_rem_allowed` dan `bid > (open_p + spread)`.
  - Jika harga sempat berbalik atau fluktuasi tanpa menempuh mayoritas target, posisi bisa secara keliru terpicu BE di awal perjalanan target.
- **Standar Solusi:**
  - Tetap berbasis sisa jarak ke target TP, namun kini dilengkapi dengan **Dual-Check Validasi**:
    1. **Sisa Jarak Proximity:** `rem_dist <= base_target_dist * be_pct` (sisa $\le 20\%$).
    2. **Keuntungan Tempuh Nyata:** `cur_gain >= base_target_dist * (1.0 - be_pct)` (harga sudah berjalan maju $\ge 80\%$ dari jarak entry ke target TP awal).
  - Berlaku simetris untuk BUY (`bid - open_p >= min_profit_req`) dan SELL (`open_p - ask >= min_profit_req`).
  - Diterapkan pada `MultiRuleAutoTrader.mq5` dan `TradeManagerReversalRadar.mq5`.

### B. Penyeragaman Seluruh Nilai Default & Hint UI ke 20%
- Semua sisa angka `30%` / `0.30` di komentar struct, fallback reset form, dan label hint UI di kedua EA telah diganti seragam menjadi **20%** (`0.20`).

---

## 11. Arsitektur Streamlined TP Extension & Sinergi Multi-Gate

### A. Latar Belakang & Akar Masalah Blind Spot ATR Tunggal
1. **Mekanisme Awal TP Extension (Masa Lalu):**
   - Sebelumnya, perpanjangan TP murni mengandalkan rasio jarak lilin ATR:
     $$\text{dist\_to\_tp} = \frac{|\text{cur\_tp} - \text{Price}|}{\text{EWMA TR}} \le 1.10\times\text{TR}$$
   - **Blind Spot pada Scalping:** Pada target TP pendek (misal $1.0\times\text{ATR}$), syarat jarak ini langsung terpenuhi sejak detik pertama order dibuka, memicu perpanjangan TP dan menggeser SL ke BE prematur saat harga baru berjalan beberapa pip.
2. **Kelahiran Gate 1 (`EXT DIST%`):**
   - Untuk memproteksi scalping, ditambahkan pagar persentase target: harga wajib menempuh keuntungan nyata $\ge 80\%$ dan sisa jarak $\le 20\%$.
3. **Konflik Gate 2A (Radius ATR Lama) vs Gate 1:**
   - Ketika Gate 1 dipasang bersamaan dengan Gate 2A lama (`dist_to_tp <= 1.1x ATR`), terjadi **tabrakan dua tolok ukur jarak**:
     - User menyetel `EXT DIST% = 20%`. Ekspektasi trader: di sisa 20% itulah TP dievaluasi.
     - Namun Gate 2A lama diam-diam mencegat: jika 1.1x ATR bernilai lebih kecil dari 20% TP, TP dilarang extend sampai harga sisa 10% atau 7%.
     - **Inilah penyebab kenapa BE jalan di 20%, tapi TP Extend macet.**
   - **Solusi Bersih:** Menghapus Gate 2A sepenuhnya. Urusan jarak diserahkan 100% secara mandiri dan jujur kepada **Gate 1 (`EXT DIST%`)**.

---

### B. Corong Seleksi Berlapis (*Fail-Safe Multi-Gate Funnel*)

Sistem evaluasi TP Extension bekerja sebagai corong seleksi berlapis tanpa redundansi:

```
[ ORDER BERJALAN ]
       │
       ▼
┌──────────────────────────────────────────────────────────┐
│ GATE 1: Pagar Jarak Persentase Target (Jarak Statis)     │
│ Syarat: Sisa Jarak <= EXT DIST% (20%) & Gain >= 80%      │
└──────────────────────────┬───────────────────────────────┘
                           │ Lolos (Harga di bibir target, sinkron 1:1 dg BE)
                           ▼
┌──────────────────────────────────────────────────────────┐
│ GATE 2B: Momentum Gelombang (Unbroken Profit Leg vs EWMA)│
│ Syarat: Max TR (Rantai Profit 1-4 Bar) / EWMA TR >= 1.25 │
└──────────────────────────┬───────────────────────────────┘
                           │ Lolos (Dorongan terbukti segar & bertenaga)
                           ▼
┌──────────────────────────────────────────────────────────┐
│ GATE 2C: Satpam Penolakan (Anti-Rejection Live Gate)     │
│ Syarat: Bar 0 TIDAK membentuk sumbu bantingan > 50%      │
└──────────────────────────┬───────────────────────────────┘
                           │ Lolos (Bukan lilin pembalikan)
                           ▼
┌──────────────────────────────────────────────────────────┐
│ GATE RUNNER: Proteksi Multi-TP                           │
│ Syarat: Hanya order TP terjauh (TP2+) yang boleh extend  │
└──────────────────────────┬───────────────────────────────┘
                           │ Lolos (TP1 tetap secured 100%)
                           ▼
                   [ EXTEND TP DISET ]
```

---

### C. Rincian Peran & Logika Masing-Masing Gate

#### 1. Gate 1: Pagar Jarak Persentase Target (`progress_ok`)
* **Rumus:** $\text{sisa\_jarak} \le \text{base\_tp\_dist} \times \text{ext\_pct}$ DAN $\text{keuntungan} \ge \text{base\_tp\_dist} \times (1.0 - \text{ext\_pct})$.
* **Peran:** Menjadi **penguasa tunggal urusan jarak**. Menutup celah prematur scalping (karena sebelum 80% perjalanan ditempuh, pintu terkunci rapat). Menjamin perlakuan jarak sinkron 1:1 dengan `BE DIST%`.

#### 2. Gate 2B: Momentum Gelombang Dorongan (`volatility_ok`)
* **Mekanisme Unbroken Profit Leg (Maksimal 4 Bar):**
  * Memeriksa lilin live (bar 0) dan lilin-lilin sebelumnya (shift 1..4) yang konsisten *close* di area profit.
  * Jika ada satu lilin yang *close* di area rugi/impas, pencarian **langsung putus (*reset*)**.
  * **Kelebihan:** Mengabaikan masa *floating minus* lama, sekaligus membatasi usia dorongan maksimal 4 bar agar tidak menangkap "momentum basi" yang sudah terjadi 1 jam lalu.
* **Perbandingan terhadap EWMA TR:**
  * $\text{RelVol} = \frac{\text{Max TR}}{\text{EWMA TR}} \ge 1.25\times$.
  * Ambang batas $1.25\times$ (125% dari denyut rata-rata pasar berjalan) sangat realistis untuk momentum tren sehat, tanpa harus menunggu anomali news ekstrim ($1.60\times$).

#### 3. Gate 2C: Satpam Penolakan Live (`rejection_ok`)
* **Rumus:** 
  * Untuk BUY: $\text{bid} < \text{Open Bar 0}$ DAN $(\text{High Bar 0} - \text{bid}) > 0.5\times\text{TrueRange}$.
  * Untuk SELL: $\text{ask} > \text{Open Bar 0}$ DAN $(\text{ask} - \text{Low Bar 0}) > 0.5\times\text{TrueRange}$.
* **Peran Penyelamat:** Jika lilin live sedang membentuk jarum pembalikan (*pinbar/rejection wick* $> 50\%$) tepat di bibir target, TP dilarang di-extend. Trade dibiarkan menyentuh TP asli tunai, menyelamatkan trader dari jebakan kena BE akibat pembalikan tajam.

#### 4. Gate Runner: Pengunci Profit Multi-TP (`is_eligible_tp_runner`)
* Pada rule dengan `MULTI TP > 1`: Order posisi TP1 (target terdekat) **dilarang keras extend**. Hanya order runner (target terjauh) yang boleh diperpanjang, memastikan profit pertama pasti terkunci ke saldo riil.

---

### D. Matriks Perilaku Sistem di Berbagai Kondisi Pasar

| Kondisi Pasar di Bibir TP | Gate 1 (Jarak) | Gate 2B (Momentum) | Gate 2C (Anti-Reject) | Runner Gate | Tindakan Sistem | Hasil Finansial |
|---|---|---|---|---|---|---|
| **Merayap Pelan / Sideways** | ✅ Lolos | ❌ Gagal ($<1.25$) | ✅ Lolos | ✅ Lolos | **DITAHAN (No Extend)** | Kena TP Asli (Profit 100% Cash) |
| **Ditolak Keras (Pinbar Reversal)** | ✅ Lolos | ✅ Lolos | ❌ **BLOKIR** | ✅ Lolos | **DITAHAN (No Extend)** | Kena TP Asli (Selamat dari BE) |
| **TP 1 pada Multi-TP** | ✅ Lolos | ✅ Lolos | ✅ Lolos | ❌ **BLOKIR** | **DITAHAN (No Extend)** | Profit TP 1 Diamankan Tunai |
| **Rally Kuat / Trend Continuation** | ✅ Lolos | ✅ Lolos ($\ge 1.25$) | ✅ Lolos | ✅ Lolos | **EXTEND TP (Runner)** | Panen Profit Lebih Besar ($>2R-3R$) |
| **Scalping Baru Open** | ❌ **BLOKIR** | - | - | - | **DIBLOKIR** | Kebal dari Pemicu Prematur |

---

### E. Real-Time Diagnostic Logging di Tab Experts

Ketika harga berada di dalam zona sisa $\le 20\%$ target, EA secara otomatis mencetak informasi diagnostik (di-throttle setiap 3 detik) ke terminal MT5:
```text
[TRAIL PROXIMITY] EURUSD #1024 in Zone (sisa 18.5%): RelVol=1.32 (need >=1.25) | DistTR=0.74 | LegBars=3 | Reject=NO | Runner=YES
```
Trader memiliki visibilitas total dan dapat melihat angka pasti tanpa meraba-raba di kegelapan.

---

### F. Pembaruan UI, Format Storage Binary (v7), dan Test Suite
1. **MultiRuleAutoTrader UI:**
   - **Form Deck Row E:**
     - `BE%:` (kotak edit `INP_TRAIL_BE_DIST`, default `20`).
     - `EXT%:` (kotak edit `INP_TRAIL_EXT_DIST`, default `20`).
     - `MAX TR:` (kotak edit `INP_TRAIL_DIST`, default `1.1`).
     - `RELVOL:` (kotak edit `INP_ATR_MULT`, default `1.6`).
   - **Preview Terminal Box:** Merinci target: `Trail TP Extend: Sisa <= 20% & <= 1.1TR & RelVol >= 1.60x`.
   - **Tabel Rules List:** Kolom `TRAIL` menampilkan status ringkas: `BE:20%|EX:20%|D:1.1`.
2. **TradeManager UI:**
   - **Card Trail (Order Manager):** Menampilkan baris mandiri `EXT DIST %:` (kotak edit `INP_TRAIL_EXT`, default `20%`) dengan hint label `Sisa target extend TP (20%)`.
3. **Format Binary Persistence (v7):**
   - Format file storage `.bin` AutoTrader ditingkatkan ke versi **v7** untuk menyimpan `trail_ext_rem_dist_pct` per rule dan `g_form_ext_dist_pct` pada form state.
   - Mendukung backward compatibility penuh membaca file format versi v6, v5, dan v4 lama.
4. **Unit Test Suite:**
   - Menambahkan fungsi uji `check_tp_extension_dual_layer_and_ext_dist()` di `test_autotrader.py`.
   - Memvalidasi seluruh deklarasi variabel, parsing UI, serialisasi storage, dan simulasi matematis proteksi scalping vs swing (12/12 test lolos 100%).

---

## 11. Arsitektur Multi-Mode Stop Loss & Smart Pip Engine (Versi 8)

### A. Latar Belakang & Motivasi
Sebelumnya, Stop Loss pada sinyal pembalikan arah selalu menggunakan penyangga tetap 50% ATR lilin sinyal. Untuk memenuhi kebutuhan strategi yang lebih luas tanpa mengorbankan kesederhanaan operasional, arsitektur diperluas ke dalam **3 Mode Stop Loss Mandiri**:
1. **ATR% (`SL_MODE_ATR_PCT`)**: Penyangga persentase ATR dinamis (default: 50%).
2. **RANGE (`SL_MODE_RANGE`)**: Penyangga jarak tetap dalam satuan pips universal.
3. **TARGET (`SL_MODE_TARGET`)**: Penentuan level harga Stop Loss statis/absolut (Support/Resistance).

---

### B. Smart Pip Engine (`GetSmartPipSize`)
Untuk mode `RANGE`, trader memasukkan angka dalam satuan pips yang ramah manusia (misal: `15.0`). Di latar belakang, fungsi `GetSmartPipSize()` menerjemahkan satuan pips ke ukuran poin riil broker secara otomatis untuk berbagai kelas instrumen:
* **Forex 5-Digit & 3-Digit (EURUSD, USDJPY, dll.):** $1\text{ pip} = 10 \times \text{Point}$ (contoh: 0.00010 atau 0.010).
* **Forex 4-Digit & 2-Digit:** $1\text{ pip} = 1 \times \text{Point}$.
* **Gold / Logam Mulia (XAUUSD):** $1\text{ pip} = \$0.10$ standar (10 poin pada kuotasi 2-digit).
* **Crypto (BTCUSD, ETHUSD):** Minimum $1.0\text{ point}$.
* **Indeks Ekuitas (US30, NAS100, SPX500, GER40):** Minimum $1.0\text{ point}$.

---

### C. Logika Eksekusi & Zero-Config Broker-Safe Fallback (`ComputeStopLossPrice`)

Fungsi inti `ComputeStopLossPrice()` menangani perhitungan harga Stop Loss presisi untuk sinyal BUY dan SELL:

#### 1. Mode `SL_MODE_ATR_PCT`
* **BUY:** $\text{SL} = \text{Anchor Price} - \text{ATR} \times \left(\frac{\text{SL\%}}{100}\right)$
* **SELL:** $\text{SL} = \text{Anchor Price} + \text{ATR} \times \left(\frac{\text{SL\%}}{100}\right) + \text{Spread}$

#### 2. Mode `SL_MODE_RANGE`
* Jarak harga dihitung: $\text{dist} = \max(\text{Pips} \times \text{PipSize}, \text{MinSafeDist})$.
* **BUY:** $\text{SL} = \text{Ask} - \text{dist}$
* **SELL:** $\text{SL} = \text{Bid} + \text{dist} + \text{Spread}$

#### 3. Mode `SL_MODE_TARGET` (Dual Target & Automatic Safe Fallback)
* **Opsi A (Dual Target):** Ketika arah trading rule adalah `BOTH`, form UI menyediakan dua input terpisah: `BUY SL` dan `SELL SL`. Sinyal Buy membaca target Buy SL, dan sinyal Sell membaca target Sell SL.
* **Zero-Bloat Safe Broker Fallback:** Tidak memerlukan input fallback manual tambahan dari pengguna (*YAGNI principle*). Jika saat sinyal dieksekusi harga pasar sudah menembus target (misal: harga Buy SL $\ge \text{Ask}$, atau Sell SL $\le \text{Bid}$):
  $$\text{MinDist} = (\text{StopsLevel} + 1) \times \text{Point} + \text{Spread}$$
  * Untuk BUY: $\text{SL} = \text{Ask} - \text{MinDist}$
  * Untuk SELL: $\text{SL} = \text{Bid} + \text{MinDist}$
  Posisi tetap dapat dibuka secara sah tanpa ditolak oleh server broker (*invalid stops*), dan modal trader tetap terlindungi.

---

### D. Tata Letak Form UI, Tabel Rules, dan Preview Box

1. **Form Dashboard MQL5 (Row D):**
   * Tombol Toggle Mode: `[ SL: ATR% ]` (Cyan), `[ SL: RANGE ]` (Gold), `[ SL: TARGET ]` (Green).
   * Bidang Input Adaptif:
     * Mode `ATR%`: Input `% ATR` (default `50.0%`).
     * Mode `RANGE`: Input `PIPS` (default `15.0 pips`).
     * Mode `TARGET` (Direction `BOTH`): Dua input `BUY SL` & `SELL SL`.
     * Mode `TARGET` (Direction tunggal `BUY` / `SELL`): Satu input target harga yang relevan.
2. **Preview Terminal Box:**
   * Baris 2 menampilkan ringkasan mode Stop Loss aktif:
     `Rasio RR: 1:2.00 | SL: 50% ATR | Mode Lot: FIXED (0.01)`
     `Rasio RR: 1:2.00 | SL: 15.0 Pips | Mode Lot: FIXED (0.01)`
     `Rasio RR: 1:2.00 | SL Tgt: B:1.0820|S:1.0880 | Mode Lot: FIXED (0.01)`
3. **Tabel Rules List Bawah:**
   * Kolom `PRICE BOUNDS` diberi prefix indikator SL jika non-default (contoh: `SL:15p B:ALL | S:ALL`, `SL:Tgt B:ALL | S:ALL`).
4. **HTML Preview Simulator (`MultiRuleAutoTrader_preview.html`):**
   * Disinkronkan 1:1 dengan interaktivitas JavaScript penuh, tombol toggle mode, input adaptif, dan simulasi preview deck.

---

### E. Format Serialisasi Biner (State Version 8)
* Versi state file penyimpanan biner (`.bin`) dinaikkan menjadi **versi 8**:
  * Menyimpan `sl_mode` (int), `sl_value` (double), `sl_target_buy` (string), dan `sl_target_sell` (string) untuk setiap rule.
  * Menyimpan status form add/edit untuk `sl_mode`, `sl_value`, `sl_target_buy`, dan `sl_target_sell`.
  * Menjaga kompatibilitas mundur penuh (*backward compatibility*) dengan file versi v7, v6, v5, dan v4 lama.

---

### F. Unit Testing
* Seluruh 14 fungsi uji pada `test_autotrader.py` berhasil diverifikasi dan lulus 100%, mencakup detektor candlestick, filter waktu, penanganan spread kompensasi, dual-layer trailing TP, presisi 2 desimal RR/RelVol, serta perhitungan matematis Smart Pip Engine & ketiga mode Stop Loss.

---

## 12. Arsitektur Dual-Mode Take Profit: TP RR & TP Target (Versi 9)

### A. Latar Belakang & Konsep Dasar
Take Profit kini distandarkan ke dalam **2 Mode Mandiri**:
1. **`TP_MODE_RR` (Default):** Berbasis rasio Risk:Reward dinamis dengan kompensasi spread bersih (*Net Spread Compensated*) sehingga profit tunai yang diraup tepat sesuai target 1:RR.
2. **`TP_MODE_TARGET`:** Berbasis level harga target statis (area resistance untuk Buy, support untuk Sell).

---

### B. Mekanisme Safe Fallback Khusus TP Target (Fallback ke 0.0 / Tanpa TP)
Berbeda dengan SL yang harus selalu memiliki batas aman broker untuk mencegah kerugian tak terbatas, pada TP Target:
* **Jika harga pasar saat eksekusi sinyal telah menembus target, target kosong, atau jaraknya kurang dari batas minimal broker (`StopsLevel`):**
  * Take Profit otomatis **dikosongkan (TP = 0.0)**.
  * Order tetap dieksekusi dengan Stop Loss terproteksi penuh.
  * Trader dapat menetapkan target TP secara manual di chart di kemudian waktu.
* **Kompatibilitas Trailing Penuh:**
  * Mesin pelacak trailing (`ProcessAutoTrailSLTP` dan `AdoptOpenEAPositions`) memantau order realtime.
  * Begitu trader mengisi TP secara manual di MT5 (`PositionGetDouble(POSITION_TP) > 0`), sistem secara otomatis menghitung `initial_tp_dist = |cur_tp - open_p|`.
  * Seluruh mekanisme Trailing (Kunci BE $\le 20\%$ sisa target dan TP Extension) langsung aktif dan berjalan normal tanpa memerlukan restart EA.

---

### C. Multi-TP Scaling pada TP Target
* **Ketika TP Target Valid (> 0):** Level target yang diinput menjadi target akhir (100%). Pada `MULTI TP > 1`, tingkatan TP dipecah secara proporsional ($t / \text{mtp}$):
  $$\text{Tier } t = \text{Entry} + (\text{TP}_{\text{target}} - \text{Entry}) \times \frac{t}{\text{mtp}}$$
  Tingkatan terakhir ($t = \text{mtp}$) persis di level target yang ditentukan.
* **Ketika TP Target Fallback (0.0):** Seluruh order pada tingkatan Multi-TP dibuka tanpa TP (0.0) untuk diset manual.

---

### D. Tata Letak Form UI (Row C) & Jendela Box Preview
1. **Form Dashboard MQL5 (Row C):**
   * Tombol Toggle Mode: **`[ TP: RR ]`** (Cyan) $\leftrightarrow$ **`[ TP: TARGET ]`** (Green).
   * Input Adaptif:
     * Mode `RR`: Menampilkan kotak `INP_RR` (default `2.00`), `TF`, dan `MAX ORD`.
     * Mode `TARGET` (Arah `BOTH`): Menampilkan dua input **`B TP:`** dan **`S TP:`**, `TF`, dan `MAX ORD`.
     * Mode `TARGET` (Arah tunggal `BUY` / `SELL`): Menampilkan input **`BUY TP:`** / **`SELL TP:`**, `TF`, dan `MAX ORD`.
2. **Jendela Box Preview (Simetris & Transparan):**
   * **Baris 2 (Take Profit):**
     * Mode RR: `Take Profit: [RR] Rasio 1:2.00 (Net Spread Compensated)` (Cyan Neon).
     * Mode TARGET: `Take Profit: [TARGET] Buy TP: 1.09500 | Sell TP: 1.07500` atau `Tanpa TP (Set Manual)` (Green Neon).
   * **Baris 3 (Stop Loss):**
     * Menampilkan tipe `[ATR%]`, `[RANGE]`, atau `[TARGET]` beserta nilai atau level harga aktif.
3. **Tabel Rules Bawah (Refinement Visual Bersih):**
   * **Penggabungan Kolom `MULT/TP`:** Kolom `MULT` dan `TP` digabung menjadi satu kolom ringkas **`MULT/TP`** dengan isi terpisah jelas (contoh: `1x/1x`, `1x/2x`).
   * **Pembersihan Kolom `PRICE`:** Kolom `PRICE` dibersihkan 100% dari semua prefix/tag SL dan TP (`SL:Tgt`, `SL:15p`, `SL:50%`, `TP:Tgt`), murni hanya menampilkan batas harga entry (Price Bounds) seperti `B:ALL`, `B:<88348.99`, atau rentang `B:4040-4078`.
   * **Kolom `SL/TP` Terpadu:**
     * Menggantikan kolom `RR` tunggal untuk menampilkan perbandingan metode Stop Loss dan Take Profit sekaligus dalam format ringkas `[SL]:[TP]` (contoh: `1:2`, `15p:2`, `TGT:2`, `1:TGT`, `15p:TGT`, `TGT:TGT`).
     * SL menampilkan `1` (ATR standar 50%), spesifik pips (contoh: `15p`), persentase kustom (contoh: `30%`), atau `TGT` (Target statis).
     * TP menampilkan rasio angka RR (contoh: `2`, `1.5`) atau `TGT` (Target statis).
     * Pewarnaan adaptif: Hijau neon jika TP Target aktif (`1:TGT`, `TGT:TGT`), Gold neon jika SL Target (`TGT:2`), dan Cyan neon jika standar RR (`1:2`, `15p:2`).
   * **Pelebaran Spasi:** Ruang ekstra dialokasikan untuk memperlebar kolom `SYMBOL` (94 px) dan `PRICE` (165 px) sehingga tampilan sangat lega, rapi, dan tidak ada teks bertumpuk.

---

### E. Format Serialisasi Biner (State Version 10) & Unit Testing
* Format file penyimpanan biner (`.bin`) dinaikkan menjadi **versi 10**:
  * Menyimpan `be_mode` dan `trail_be_profit_mult` per rule dan form state.
  * Menjaga kompatibilitas mundur (*backward compatibility*) membaca format v9, v8, v7, v6, v5, dan v4 lama.
* Seluruh 17 fungsi uji pada `test_autotrader.py` berhasil diverifikasi dan lulus 100%.

---

## XI. REFAKTOR ERGONOMI UI, PREVIEW BOX TERKATEGORI, & NOTIFIKASI DETAIL

### A. Penataan Ulang Form Input (Row C: Stop Loss & Row D: Take Profit)
Berdasarkan kaidah psikologi trading dan manajemen risiko profesional (*Risk First, Target Second*), prioritas utama seorang trader adalah membatasi potensi risiko kerugian sebelum mengejar target profit. Oleh karena itu, posisi baris form input ditata ulang:
1. **Row C (Atas - Proteksi Risiko Stop Loss):**
   * Tombol Toggle: `[ SL: ATR% ]` / `[ SL: RANGE ]` / `[ SL: TARGET ]`
   * Input Nilai: `% ATR:` / `PIPS:` / `BUY SL:` & `SELL SL:`
   * Label Petunjuk: Menjelaskan mekanisme buffer volatilitas dinamis atau Smart Pip Engine universal.
2. **Row D (Bawah - Target Take Profit & Pengaturan Eksekusi):**
   * Tombol Toggle: `[ TP: RR ]` / `[ TP: TARGET ]`
   * Input Nilai: Rasio `RR:` / `B TP:` & `S TP:`
   * Kontrol Eksekusi: Pilihan Timeframe `TF:`, tombol fallback `[M1: ON]`, dan kuota `MAX:` order.

### B. Refaktor Visual Box Preview (4 Kategori Terstruktur & Teks Bold)
Ukuran fisik `CARD_SIM_BOX` tetap dipertahankan ramping dan presisi (~464px x 290px) tanpa memperbesar dimensi box, namun keterbacaan teks ditingkatkan drastis:
1. **Tipografi Bold Penuh:** Seluruh teks pada terminal preview kini menggunakan atribut `bold = true` (8pt/7pt) dengan kontras warna neon tema visual MT5 (Cyan, Gold, Bull-Green, Bear-Red).
2. **Kategorisasi 4 Blok Visual:**
   * **`[1] TARGET & EKSEKUSI`:** Simbol, Timeframe (+M1 fallback), Arah transaksi, Tag Rule aktif, Ukuran Lot, Multi-TP, dan Mode Sinyal (`ANY` vs `COMBO`).
   * **`[2] PROTEKSI SL & TP`:** Menampilkan baris `Stop Loss` di atas `Take Profit` (konsisten dengan urutan baris form input).
   * **`[3] SINYAL & FILTER`:** Daftar sinyal aktif yang terpilih beserta status toleransi filter.
   * **`[4] AUTO TRAIL ENGINE`:** Status aktif mesin, detail mode BE (`BE: PROX` vs `BE: PROF`), persentase perpanjangan TP Extend, dan proteksi kunci SL Lock ke Prev TP.

### C. Notifikasi Push Ringkas Berisi Alasan & Tag Tier Multi-TP
Untuk meningkatkan *signal-to-noise ratio* dan mencegah kebingungan saat order Multi-TP digeser bersamaan:
1. **Alasan Spesifik Pemicu (`Reason: ...`):**
   * *Trail BE (Proximity):* `Reason: Proximity (Sisa TP 18% <= 20%)` atau `Reason: TP=0 Fallback (Gain >= 80% SL Initial)`
   * *Trail BE (Profit):* `Reason: Profit Filter (Gain 24.5p >= 22.0p | Leg: 2)`
   * *Trail BE (Fast-Lock):* `Reason: Fast-Lock Surge (Gain 45.0p >= 2x Target)`
   * *Trail TP Extend:* `Reason: Vol Spike (RelVol 1.85x >= 1.25x) | Sisa TP 15% <= 20%`
   * *Trail SL Lock:* `Reason: In Zone (Cycle 1) -> SL Dikunci ke Prev TP (1.08900)`
2. **Tag Tier Posisi (`Tier X/Y`):**
   * Helper `GetPositionTierTag()` secara otomatis mendeteksi urutan target posisi Multi-TP dan menyematkan tag seperti `(BUY Tier 1/2)` dan `(BUY Tier 2/2)`.
   * Pada order tunggal (tanpa Multi-TP), tag tier otomatis dihilangkan menjadi `(BUY)` biasa tanpa menambah noise.
3. **Sinkronisasi Penuh:**
   * Diterapkan serentak ke `MultiRuleAutoTrader.mq5`, `TradeManagerReversalRadar.mq5`, dan `MultiRuleAutoTrader_preview.html`.

---

## XII. GUARDRAIL MUTLAK BREAK-EVEN & PENANGANAN SL MANUAL (RE-ATTACH PROTECTION & DYNAMIC RE-ARMING)

### A. Latar Belakang Masalah
1. **Masalah Duplikasi Notifikasi saat Re-Attach / Timeframe Switch:**
   * Ketika trader mengganti timeframe chart, mengkompilasi ulang kode, atau me-restart terminal MetaTrader 5, fungsi `OnInit()` memanggil `RegisterPositionTracking()` untuk mengadopsi posisi aktif di broker.
   * Jika posisi tersebut sebelumnya telah berhasil dikunci ke level Break-Even (BE), inisialisasi state lokal yang mereset flag `be_applied = false` menyebabkan mesin trailing mengevaluasi kembali syarat BE pada tick berikutnya.
   * Akibatnya, broker menerima permintaan modifikasi SL yang redundan, memicu bunyi alert dan notifikasi push berulang ("spam BE") meskipun harga SL tidak berubah sama sekali.
2. **Masalah Perebutan Kontrol SL Manual Trader vs Otomatisasi EA:**
   * Di sisi lain, jika flag `be_applied` dikunci mati secara permanen tanpa mekanisme re-arm, trader yang secara sengaja menarik SL kembali ke area rugi/non-profit (misal untuk memberikan ruang nafas posisi saat terjadi flash spike berita) akan kehilangan perlindungan otomatis trailing BE saat harga kembali bergerak menguntungkan.
   * Sebaliknya, jika EA langsung mencoba mengunci kembali SL ke BE dalam milidetik yang sama, terjadi pertarungan (*fighting the trader's hand*) di mana EA terus menolak keputusan manual trader.

### B. Guardrail Re-Attach Mutlak ("Sudah Ya Sudah")
1. **Inspeksi Level SL Live Broker pada Tahap Adopsi:**
   * Saat `RegisterPositionTracking()` dijalankan, EA langsung memeriksa posisi SL riil di broker:
     ```mql5
     bool is_already_be = false;
     if(ptype == POSITION_TYPE_BUY  && cur_pos_sl >= (open_p - eps)) is_already_be = true;
     if(ptype == POSITION_TYPE_SELL && cur_pos_sl > 0 && cur_pos_sl <= (open_p + eps)) is_already_be = true;
     ```
   * Jika SL posisi memang sudah berada di titik impas atau zona profit (`is_already_be = true`), slot tracking diinisialisasi langsung dengan `be_applied = true`.
2. **Bypass Evaluasi Realtime:**
   * Pada setiap siklus `ProcessAutoTrailSLTP()`, jika `cur_sl` posisi broker sudah berada di level BE atau profit, sistem mempertahankan status `be_applied = true` dan langsung melewati evaluasi pemicu BE.
   * Prinsip: **"Sudah ya sudah"**. Tidak ada pengiriman order modifikasi duplikat ke server broker dan tidak ada alert berulang yang mengganggu.

### C. Deteksi Pergeseran SL Manual ke Zona Rugi & Jeda 15 Detik (Grace Period)
1. **Deteksi Transisi ke Non-Profit:**
   * Jika sebuah posisi yang sebelumnya tercatat `be_applied == true` mengalami perubahan di mana `cur_sl` berpindah kembali ke zona rugi (`cur_sl < open_p - eps` untuk Buy, atau `cur_sl > open_p + eps` untuk Sell):
     ```mql5
     if(is_at_or_above_be)
     {
        g_tracking_list[i].be_applied = true;
     }
     else
     {
        if(g_tracking_list[i].be_applied)
        {
           g_tracking_list[i].manual_disarm_time = TimeCurrent();
           g_tracking_list[i].be_applied = false;
        }
     }
     ```
2. **Grace Period 15 Detik Tanpa Gangguan:**
   * Saat terdeteksi ditarik manual ke zona rugi, timestamp `manual_disarm_time` dicatat dan `be_applied` di-reset menjadi `false`.
   * Selama kurun waktu 15 detik berikutnya (`TimeCurrent() - manual_disarm_time < 15`), mesin trailing dilarang menyentuh atau memodifikasi SL posisi tersebut.
   * Hal ini menghormati keputusan manual trader sepenuhnya dan memberikan waktu bagi trader untuk menyesuaikan level risiko tanpa dilawan oleh EA.
3. **Re-Arming Otomatis:**
   * Begitu masa jeda 15 detik terlewati, status proteksi kembali aktif. Jika market berbalik menguntungkan dan kembali memenuhi ambang batas proximity ($\le 20\%$) atau gain profit ($\ge 1.5\times\text{TR}$), engine akan dengan aman mengunci kembali posisi tersebut ke Break-Even lengkap dengan notifikasi alasan spesifik.

### D. Sinkronisasi Lintas-EA & Validasi Unit Test
1. **Konsistensi Kode:**
   * Struktur data `SPositionTracking` pada kedua EA (`MultiRuleAutoTrader.mq5` dan `TradeManagerReversalRadar.mq5`) kini memiliki field `manual_disarm_time`.
   * Logika adopsi `RegisterPositionTracking()` dan evaluasi `ProcessAutoTrailSLTP()` identik dan konsisten 100%.
2. **Cakupan Pengujian (`test_autotrader.py`):**
   * Ditambahkan unit test `test_immutable_be_guardrail_and_reattach_protection()` yang menguji:
     - Adopsi posisi dengan SL di zona BE/profit mengaktifkan flag `be_applied = true` secara permanen.
     - Posisi re-attach tidak pernah memicu duplicate BE trigger.
     - Penarikan manual SL ke titik rugi mendisarm `be_applied` kembali ke `false` dan mencatat timestamp `manual_disarm_time`.
     - Masa jeda 15 detik memblokir re-lock prematur.
   * Total 19 unit tests pada test suite terverifikasi **19/19 PASS (100%)**.

---

## XIII. REFAKTOR ORDER COMMENT BROKER (ADAPTIF <= 31 CHAR) & NOTIFIKASI ENTRI TERPERINCI

### A. Masalah pada Format Komentar Lama
1. **Redundansi Format Statis:**
   * Sebelumnya order dikirim dengan komentar `StringFormat("MultiRule Buy #%d (RR 1:%.1f)", m + 1, g_rules[r].risk_reward_ratio)`.
   * Kata `MultiRule Buy` (14 karakter) membuang kuota karakter terbatas padahal tipe order dan Magic Number sudah tercatat di sistem broker.
   * Nilai `(RR 1:%.1f)` dicetak secara kaku bahkan ketika rule menggunakan `TP_MODE_TARGET` atau `TP = 0` (Tanpa TP), sehingga membingungkan trader.
2. **Keterbatasan Fisik Server Broker MT5:**
   * Di MetaTrader 5, protokol trade request membatasi field `comment` maksimal **31 karakter**. Format yang terlalu panjang akan dipotong paksa oleh server broker di tengah jalan.

### B. Solusi Komentar Broker Adaptif (`FormatEntryBrokerComment`)
1. **Hierarki Informasi Terpadu:**
   * Menampilkan Rule ID (`R1`, `R2`), singkatan sinyal (`ENG`, `HMR`, `SS`, `STOCH`, `CB:ENG`, `CB:HMR`, `CB:SS`), Tier Multi-TP (`T1/2`, `T2/2`), mode SL dan pips, serta mode TP dan pips.
2. **Contoh Format Output Komentar:**
   * Mode Standard RR: `R1 ENG SL:ATR(30p) TP:2.0(60p)` (30 karakter)
   * Multi-TP Tier 1/2: `R1 ENG T1/2 SL:30p TP:1.0(30p)` (30 karakter)
   * Multi-TP Tier 2/2: `R1 ENG T2/2 SL:30p TP:2.0(60p)` (30 karakter)
   * Mode TP Target: `R1 HMR SL:15p TP:TGT(45p)` (25 karakter)
   * Mode Tanpa TP: `R1 STOCH SL:ATR(25p) NoTP` (25 karakter)
3. **Mekanisme 4-Level Fallback Otomatis:**
   * Jika panjang string melebihi 31 karakter, fungsi melakukan kondensasi bertingkat:
     - Level 1: `R1 ENG T1/2 SL:ATR(30p) TP:2.0(60p)` (jika <= 31)
     - Level 2: `R1 ENG T1/2 SL:30p TP:2.0(60p)` (persingkat SL)
     - Level 3: `R1 ENG T1/2 SL:30p TP:60p` (persingkat TP)
     - Level 4: `R1 ENG T1/2 30p/60p` (potong paksa <= 31 char)
   * Menjamin komentar broker **100% tidak pernah melebihi 31 karakter**.

### C. Notifikasi Entri Terperinci Multi-Channel (`FormatEntryNotificationMsg`)
Format alert pop-up MT5, push notification smartphone, dan jurnal tab Experts disatukan dengan layout vertikal yang sangat bersih dan mudah dibaca:
```text
[BUY] EURUSD M5 | R1 [ENG] (BUY Tier 1/2)
Entry: 1.05200 | Lot: 0.05 | Ticket: #12345678
SL: ATR [1.04900 / 30.0 pips]
TP: RR 2.0 [1.05800 / 60.0 pips]
Signal bar: 2026.11.30 09:00
```
Jika order dibuka tanpa TP:
```text
TP: Tanpa TP (Manual / Trailing BE Active)
```
Jika order dibuka dengan mode Target Statis:
```text
TP: TARGET [1.05800 / 60.0 pips]
```

### D. Validasi Unit Testing (`test_autotrader.py`)
* Fungsi uji `check_order_comment_and_entry_notification_format()` memverifikasi:
  - Seluruh teks komentar statis lama telah tereliminasi.
  - Simulasi kombinasi SL/TP mode dan tier selalu menghasilkan panjang $\le 31$ karakter.
  - Pemetaan singkatan sinyal berjalan akurat untuk single maupun combo signal.
* Total unit test meningkat menjadi **19/19 PASS (100%)**.

---

## XIV. MEKANISME TRAILING STEPPED LOCK & BATU LONCATAN 50% (HALFWAY STEPPING STONE)

### A. Latar Belakang & Anomali Logika Trailing Konvensional
Pada perancangan awal sistem trailing TP Extension, terdapat sebuah paradoks logika yang perlu disempurnakan. Ketika volume pasar meledak dan rasio Relative Volatility melampaui ambang batas saat sisa jarak menuju Take Profit mencapai toleransi 20% (harga berjalan berada di kisaran 80% dari jarak target), sistem otomatis memperpanjang target Take Profit ke level yang lebih jauh. Namun pada detik perpanjangan tersebut terjadi, level Take Profit lama pada kenyataannya belum pernah ditembus atau bahkan belum disentuh sama sekali oleh harga pasar aktif. 

Apabila Stop Loss dipaksakan langsung berpindah ke level Take Profit lama seketika saat perpanjangan terjadi, order modifikasi tersebut pasti ditolak oleh server broker karena mencoba meletakkan Stop Loss di atas harga pasar aktif untuk posisi Buy atau di bawah harga pasar aktif untuk posisi Sell. Sebaliknya, jika Stop Loss dibiarkan tetap pasif di titik Break Even impas (Open + Spread), posisi menjadi sangat rentan. Kenaikan harga yang telah menempuh 80% keuntungan bisa hangus seketika dan kembali ke titik impas apabila pasar mendadak berbalik arah (*flash reversal*) tepat setelah target diperpanjang.

### B. Konsep Batu Loncatan 50% (Halfway Stepping Stone) saat Ekstensi Target
Untuk mengatasi celah tersebut, sistem menerapkan konsep Batu Loncatan 50% (*Halfway Stepping Stone*). Prinsip dasarnya adalah Stop Loss hanya boleh dipindahkan ke area harga yang secara nyata sudah pasti dilewati oleh lilin pasar. Pada saat pemicu TP Extension berhasil mengeksekusi perpanjangan target, Stop Loss tidak dipindahkan ke target lama, melainkan dinaikkan ke level profit 50% di antara titik acuan awal terhadap target lama tersebut. 

Pada siklus perpanjangan pertama, titik acuan adalah harga pembukaan posisi. Dengan memindahkan Stop Loss ke titik 50% jarak target awal, posisi trading secara instan mengunci setengah dari total proyeksi keuntungan target pertamanya. Karena harga pasar saat perpanjangan berada di area 80%, terdapat bantalan jarak pengaman sekitar 30% antara harga aktif dengan level Stop Loss baru. Ruang nafas sebesar 30% ini sangat ideal untuk memberi keleluasaan bagi volatilitas dan ekor lilin (*wick*) tanpa memicu penutupan dini yang prematur, sekaligus memastikan posisi tidak lagi berstatus sekadar impas melainkan sudah mengantongi profit nyata.

### C. Penguncian Penuh ke Target Sebelumnya (Full Stepped Lock)
Pemberlakuan penguncian Stop Loss tepat di level Take Profit lama baru diizinkan secara sah pada fase berikutnya, yakni ketika harga pasar telah resmi menembus level Take Profit lama tersebut dan mulai bergerak mendekati target baru berikutnya hingga menyentuh ambang toleransi sisa jarak 20%. 

Pada momentum ini, harga pasar sudah berada jauh di atas Take Profit lama (untuk Buy) atau jauh di bawahnya (untuk Sell). Sistem secara aman menggeser Stop Loss naik mengunci penuh di harga Take Profit lama tersebut. Dengan demikian, 100% keuntungan dari siklus target sebelumnya telah diamankan seutuhnya ke dalam Stop Loss, sementara sisa posisi dibiarkan terus melaju mengejar potensi keuntungan dari target baru.

### D. Mekanisme Berulang pada Tren Kuat (Recursive Multi-Cycle Extension)
Pendekatan ini dirancang secara rekursif sehingga dapat diterapkan berulang kali tanpa batasan siklus (*multi-cycle trailing*). Apabila kekuatan tren pasar berlanjut dan memicu perpanjangan target berikutnya, Stop Loss kembali menggunakan formula batu loncatan 50% di antara target sebelumnya terhadap target baru yang sedang aktif, mengunci akumulasi profit bertingkat. Begitu harga kembali menembus target tersebut dan mendekati target di atasnya, Stop Loss kembali melangkah naik mengunci level target tersebut secara penuh. 

Dengan perpaduan tangga pengaman ini, Break Even murni tetap bertugas melindungi modal di awal transaksi jika tidak terjadi lonjakan volatilitas, sementara saat tren besar meledak, Stop Loss secara matematis dan sistematis mengawal profit langkah demi langkah tanpa pernah mendahului harga pasar yang belum terbentuk.

---

## XV. POST-EXTEND TRIPLE DEFENSE: GUARANTEED FLOOR, DECAYING TARGET, & REJECTION KILL-SWITCH

### A. Dilema Psikologis dan Masalah Pembalikan Arah Pasca-Ekstensi
Dalam pengujian dan evaluasi riil di pasar bergejolak, ditemukan sebuah fenomena yang menimbulkan kekhawatiran psikologis bagi trader. Pada momentum tertentu, Take Profit berhasil di-extend berulang kali karena dorongan volatilitas awal yang masif. Namun setelah perpanjangan terjadi, dorongan tren tiba-tiba kehabisan tenaga di dekat area pembalikan institusional, lalu harga berbalik arah secara tajam menembus ke bawah hingga akhirnya hanya tersentuh di titik Break-Even. 

Kondisi tersebut sangat disayangkan karena apabila Take Profit dibiarkan statis pada target awal, transaksi tersebut sudah pasti berakhir dengan kemenangan penuh. Membiarkan posisi yang telah melampaui target awal jatuh kembali ke Break-Even adalah inefisiensi pengelolaan risiko yang harus dihentikan. Oleh sebab itu, dirancang arsitektur pertahanan tiga dimensi pasca-ekstensi yang mengawal posisi secara komprehensif dari sisi struktur harga, batas waktu, dan aksi penolakan pasar.

### B. Pilar 1: Guaranteed Floor (Penguncian Responsif Level Target Lama)
Pilar pertama bertugas mengunci lantai keuntungan dasar agar posisi yang telah diperpanjang mustahil kembali ke titik impas atau merugi. Pada implementasi terdahulu, Stop Loss baru dipindahkan ke level Take Profit lama jika harga sudah berada sangat dekat dengan Take Profit baru pada siklus lanjutan. Keterlambatan ini menciptakan celah bahaya di mana harga dapat melintasi Take Profit lama sejauh belasan pips, lalu berbalik arah di tengah jalan dan menyapu Stop Loss yang masih tertinggal di batu loncatan 50%.

Melalui mekanisme Guaranteed Floor yang responsif, sistem membagi penguncian lantai menjadi dua tahap perlindungan yang aman dari batas StopLevel broker. Tahap pertama adalah Sub-Floor Lock: begitu harga pasar resmi menyentuh level Take Profit lama, Stop Loss seketika dinaikkan mendekati level target lama dengan menyisakan sedikit bantalan spread (misalnya target lama dikurangi dua kali spread atau seperempat True Range) agar fluktuasi sesaat tidak mematikan posisi. Tahap kedua adalah Full 100% Floor Lock: begitu harga menembus bersih melampaui batas penetrasi aman, Stop Loss dikunci penuh tepat di harga Take Profit lama. Dengan hadirnya jaring pengaman ini, hasil transaksi dijamin minimal setara dengan perolehan Take Profit awal atau bahkan lebih besar.

### C. Pilar 2: Decaying Target (Target Menjemput Bola Saat Momentum Stagnan)
Pilar kedua mengatasi kematian tren secara perlahan ketika pasar mulai bergerak mendatar dan kehilangan daya dorong. Garis Take Profit baru hasil perpanjangan yang diletakkan di kejauhan sering kali tidak pernah tersentuh apabila likuiditas pasar mengering, sehingga keuntungan mengambang perlahan terkikis habis oleh konsolidasi.

Untuk mengatasinya, sistem menyematkan fitur Decaying Target dengan hitung mundur jumlah lilin (dapat diatur melalui parameter `InpExtendDecayBars`, default 4 lilin). Apabila setelah 4 lilin pasca-ekstensi harga pasar belum juga menyentuh Take Profit baru dan pergerakan mulai melambat, garis Take Profit secara otomatis meluruh turun mendekati harga pasar aktif dengan pemotongan sepertiga dari sisa jarak setiap pembukaan lilin baru. Peluruhan ini dipagari oleh batas bawah mutlak (decay floor) setinggi level Take Profit lama ditambah spread broker, memastikan target baru tidak akan pernah turun di bawah target awal. Hasilnya, transaksi dapat tertutup dengan memanen keuntungan ekstra di atas target awal tanpa harus menunggu harga berbalik arah. Apabila di tengah hitung mundur muncul ledakan volume baru yang sehat, penghitung lilin otomatis di-reset ke nol dan target didorong lebih jauh.

### D. Pilar 3: Rejection Kill-Switch (Eksekusi Tutup Instan Saat Muncul Ekor Penolakan)
Pilar ketiga dirancang sebagai pemutus darurat terhadap pembalikan arah tajam (*flash reversal*) yang sering kali terjadi akibat aksi sapuan likuiditas institusional di area resisten atau support kunci. Reversal tajam pasca-ekstensi hampir selalu meninggalkan jejak berupa lilin dengan ekor penolakan (*rejection wick*) yang sangat panjang berlawanan dengan arah transaksi.

Rejection Kill-Switch memantau lilin yang baru saja selesai ditutup (Bar index 1) untuk mengeliminasi gangguan sinyal palsu di tengah lilin berjalan. Untuk posisi Buy, jika Bar 1 membentuk ekor atas dominan dengan panjang minimal 0.5x True Range dan berukuran dua kali lipat ukuran badan lilin (atau terjadi lilin bearish ekstrem yang menelan pergerakan), sistem langsung mendeteksi adanya kegagalan momentum. Selama posisi masih berada dalam kondisi profit di atas harga pembukaan, EA seketika mengeksekusi penutupan order di harga pasar (*market close*). Demikian pula sebaliknya untuk posisi Sell yang terancam oleh ekor bawah penolakan yang panjang. Melalui eksekusi darurat ini, posisi langsung diamankan di puncak tren dengan profit maksimal sebelum harga jatuh menyentuh level Stop Loss di bawahnya.

---

## XVI. KALIBRASI SL MODE RANGE BERBASIS HARGA ENTRI & NORMALISASI INDEKS BUFFER STOCHASTIC + HEIKIN ASHI

### A. Kalibrasi Ulang Stop Loss Mode RANGE ke Harga Entri Langsung
Pada implementasi awal fungsi `ComputeStopLossPrice`, terdapat ketidaksesuaian persepsi antara nilai pips yang diinput oleh pengguna pada mode `SL_MODE_RANGE` dengan jarak risiko riil yang dikirimkan ke server broker. Sebelumnya, jarak pips pada mode RANGE diukur dari titik ekstrem struktur lilin (`anchor_price` seperti Low atau High candle sinyal), bukan dari harga eksekusi pasar (`entry_price`). Akibatnya, ketika trader menyetel Stop Loss sebesar 25 pips pada instrumen bervolatilitas tinggi seperti XAUUSD, sistem menambahkan jarak dari harga entri ke titik Low lilin sinyal (misalnya 70 pips) ke dalam buffer 25 pips tersebut, sehingga menghasilkan jarak Stop Loss akhir sebesar 95 pips atau 950 points.

Melalui kalibrasi ini, peran masing-masing mode Stop Loss dipisahkan secara tegas dan logis. Mode `SL_MODE_ATR_PCT` tetap menggunakan `anchor_price` karena memang dirancang sebagai penyangga berbasis struktur lilin. Sebaliknya, mode `SL_MODE_RANGE` kini dihitung secara langsung dari `entry_price` (Ask untuk posisi Buy, dan Bid untuk posisi Sell) dengan menyematkan pengaman batas jarak minimum broker (*StopLevel*). Dengan demikian, apabila trader menetapkan Stop Loss sebesar 25 pips pada XAUUSD, posisi akan terpasang tepat berjarak $2.50 (250 points atau 25 pips) dari harga pembukaan tanpa pembengkakan jarak yang tidak terduga.

### B. Normalisasi Indeks Buffer `CopyBuffer` dan Validasi Kesiapan Indikator Stochastic
Pada evaluasi sinyal Stochastic + Heikin Ashi di timeframe M1, ditemukan anomali pembacaan di mana order Sell tetap terbuka meskipun garis Stochastic pada chart tampak masih meluncur lurus ke atas, begitu pula sebaliknya pada kondisi oversold. Investigasi terhadap perilaku manajemen memori MetaTrader 5 menunjukkan bahwa pemanggilan `CopyBuffer` pada array dinamis yang baru dialokasikan ulang dapat mengabaikan atau mereset bendera urutan waktu (*timeseries flag*), sehingga indeks ke-0 justru terisi data lilin lama dan indeks ke-1 terisi data lilin terbaru. Pembalikan urutan ini membuat kondisi pembalikan arah (`cur_k < prev_k` untuk Sell dan `cur_k > prev_k` untuk Buy) terbaca terbalik 180 derajat oleh mesin detektor.

Untuk menutup celah tersebut secara permanen, mekanisme penyalinan data Stochastic di fungsi `CheckStochHA` pada `MultiRuleAutoTrader` dan `TradeManagerReversalRadar` diperbarui menggunakan dua lapisan perbaikan. Pertama, sistem kini menggunakan **cache handle indikator persisten** (`GetStochHandle` dan `ReleaseStochCache`) berbasis kombinasi simbol dan timeframe, sehingga handle `iStochastic` hanya dibuat satu kali dan tetap hidup di memori selama EA berjalan. Pembuatan dan penghapusan handle di setiap tick sebelumnya menyebabkan `BarsCalculated(stoch_handle)` selalu mengembalikan `-1` karena kalkulasi indikator di MetaTrader 5 berjalan secara asinkron di thread terpisah. Dengan mempertahankan handle di cache dan hanya melepaskannya di `OnDeinit`, thread indikator dapat menyelesaikan kalkulasi dan `CopyBuffer` berjalan deterministik. Kedua, sistem menyalin data secara eksplisit mulai dari bar ke-0 hingga mencakup `shift + 2` bar, kemudian menetapkan bendera `ArraySetAsSeries(k_val, true)` setelah proses penyalinan selesai. Dengan pola ini, `k_val[shift]` dijamin selalu merujuk pada lilin evaluasi yang tepat (Bar 1 pada mode TF Close, atau Bar 0 pada mode % TF Progress), sedangkan `k_val[shift + 1]` selalu merujuk pada lilin pembanding sebelumnya. Sementara itu, fleksibilitas operator logika `||` pada syarat lilin Heikin Ashi (pengecilan ukuran atau perubahan warna) tetap dipertahankan agar sensitivitas deteksi pembalikan dini tetap optimal.

Sebagai langkah antisipasi terhadap siklus hidup EA di lingkungan MetaTrader 5, arsitektur *handle caching* ini juga dirancang untuk menangani skenario tepi secara otomatis tanpa mengubah sedikit pun logika matematis awal sinyal. Apabila pengguna mengubah parameter input Stochastic saat EA sedang aktif, MetaTrader 5 secara otomatis memicu `OnDeinit` sebelum `OnInit`, sehingga `ReleaseStochCache` membersihkan seluruh handle lama dan memaksa pembuatan ulang handle dengan parameter terbaru. Pada saat `OnInit`, fungsi `PrewarmAllRuleStochHandles` langsung mengaktifkan simbol di MarketWatch melalui `SymbolSelect` dan memicu kalkulasi awal seluruh handle TF sinyal beserta handle M1 untuk aturan TF M5 ke atas. Apabila pada momen tertentu `BarsCalculated` masih bernilai `-1` (misalnya saat baru dipasang, pergantian timeframe, atau re-sinkronisasi koneksi broker), penjaga `IsStochReady` menahan mode `TF CLOSE` agar tidak menandai lilin sebagai sudah diperiksa sebelum data siap, sehingga tidak ada lilin sinyal yang terlewat. Dari sisi sumber daya, setiap pasangan unik simbol dan timeframe hanya menahan satu handle di memori, jauh lebih ringan daripada alokasi berulang di setiap tick.

### C. Kalibrasi Mode Profit BE (`BE PROF`), Perbaikan Pembacaan Input `xTR`, dan Sinkronisasi *Non-Destructive*
Pada audit lanjutan terhadap modul Break-Even mode Profit (`TRAIL_BE_PROFIT`), ditemukan penyebab mengapa penguncian BE sering tertahan meskipun pengguna telah menurunkan multiplier `BE xTR` menjadi `0.7` dan harga telah mencetak candle impulsif di area profit. Sebelumnya, fungsi evaluasi BE menghitung acuan volatilitas memakai `MathMax(snap_tr, curr_tr)`, di mana `curr_tr` merupakan True Range dari candle berjalan. Akibatnya, semakin panjang candle impulsif yang terbentuk, ambang profit yang disyaratkan ikut melambung mengejar ukuran candle tersebut (*moving goalpost*). Situasi ini diperberat oleh aturan awal `leg_bars == 1` yang mewajibkan profit mencapai `2.0 * req_gain`, sehingga pada candle impulsif pertama sistem secara tidak langsung menuntut keuntungan melebihi 140% hingga 300% dari panjang True Range candle itu sendiri.

Untuk mempertahankan intensi awal pencegahan BE prematur pada transisi sesi sepi ke sesi ramai tanpa mengorbankan responsivitas saat candle impulsif, perhitungan volatilitas acuan diperbarui menjadi `MathMax(snap_tr, ewma_tr)`. Karena `ewma_tr` bersifat rata-rata eksponensial yang halus, batas profit akan ikut beradaptasi secara wajar apabila pasar memasuki sesi ramai yang berkelanjutan, tetapi tidak melonjak liar oleh satu batang candle impulsif tunggal. Pada gerak pasar landai, penguncian tetap menunggu minimal satu lilin tertutup di zona profit (`leg_bars >= 2`), sedangkan apabila terjadi dorongan impulsif (`rel_vol >= 1.3` atau profit $\ge 1.35\times$ target BE) dan harga telah melampaui `spread + StopLevel` broker, posisi langsung dikunci ke titik impas pada lilin berjalan.

Selain pembenahan rumus, ditemukan pula celah antarmuka pada `BTN_SUBMIT_RULE` di `MultiRuleAutoTrader` yang sebelumnya hanya membaca kolom `INP_TRAIL_BE_DIST` ke variabel persentase Proximity tanpa memperbarui `trail_be_profit_mult` saat mode `BE: PROF` aktif. Kini parser input form secara eksplisit memisahkan rute penyimpanan sesuai mode BE yang dipilih. Sebagai pelengkap, perubahan konfigurasi rule atau perubahan input BE pada `TradeManagerReversalRadar` (termasuk melalui event `CHARTEVENT_OBJECT_ENDEDIT` maupun klik tombol `BE: PROX/PROF`) langsung disinkronkan ke posisi aktif melalui `SyncTrackingConfigForRule` dan `SyncSelectedTrackingBEConfig` secara *non-destructive*, memastikan nilai multiplier baru seketika berlaku bagi transaksi yang sedang berjalan tanpa mereset nilai `initial_ewma_tr` awal maupun status `trail_cycle` yang sudah ditempuh.

---

## XVII. PENYEMPURNAAN DETEKTOR HAMMER / SHOOTING STAR & RENTANG 2 LILIN M1 PADA STOCH+HA

### A. Proporsi Total Range & Filter Arah Body pada Hammer dan Shooting Star
Pada implementasi sebelumnya, fungsi `IsStrongHammer` dan `IsStrongShootingStar` mengukur kelayakan pola menggunakan rasio terhadap ukuran badan lilin (*body size*), yakni mewajibkan ekor penolakan minimal tiga kali ukuran badan lilin serta ekor lawan tidak melebihi 0.8 kali badan lilin. Dalam praktik pasar riil, pendekatan berbasis badan lilin ini kerap menjadi pedang bermata dua. Ketika terjadi penolakan kuat yang diikuti oleh pantulan harga seketika sehingga membentuk badan lilin searah pembalikan yang cukup besar, sinyal justru tertolak karena rasio ekor terhadap badan menjadi kurang dari tiga kali. Sebaliknya, pada lilin bertipe Doji dengan badan nyaris nol, batas toleransi ekor lawan menyusut mendekati nol dan secara keliru menggugurkan pinbar bersih yang valid.

Untuk mencapai akurasi deteksi setara standar algoritmik modern, seluruh tolok ukur proporsi lilin kini dialihkan dari basis `body_size` ke basis **rentang total lilin (`total_range = High - Low`)** yang dipadukan dengan filter arah badan lilin. Sebuah lilin kini dinilai valid apabila ekor penolakan utamanya menguasai minimal 55% dari rentang total lilin, sementara ekor penyeimbang di sisi berlawanan tidak melebihi 15% dari rentang total lilin. Pada aspek badan lilin, sistem membedakan perlakuan berdasarkan arah penutupannya: jika badan searah dengan arah pembalikan (bullish pada Hammer, atau bearish pada Shooting Star), badan lilin dibebaskan membesar karena hal tersebut menjadi konfirmasi lanjutan atas kekuatan pantulan, sedangkan jika badan berlawanan arah (bearish pada Hammer, atau bullish pada Shooting Star), ukurannya dibatasi maksimal 25% dari rentang total lilin guna memastikan tekanan lawan telah mereda. Syarat sapuan likuiditas terhadap titik ekstrem lilin sebelumnya (`cur_low < prev_low` pada Hammer dan `cur_high > prev_high` pada Shooting Star) tetap dipertahankan sebagai pengunci akhir.

### B. Perluasan Rentang Pembanding 2 Lilin M1 pada Stochastic + Heikin Ashi
Di timeframe M1 yang bergerak cepat dan rentan terhadap riak harga mikro, perbandingan belokan garis `%K` Stochastic yang hanya memeriksa satu lilin sebelumnya (`cur_k` terhadap `k[shift + 1]`) kerap membuat peluang pembalikan terlewat apabila garis sempat mendatar atau berosilasi sesaat selama satu menit. Oleh karena itu, khusus bagi sinyal `Stoch+HA` yang dievaluasi pada timeframe `M1`, logika belokan `%K` diperluas dengan operator logika `||` mencakup dua lilin sebelumnya, yakni memeriksa apakah `cur_k` telah bergerak lebih tinggi dari `k[shift + 1]` **atau** `k[shift + 2]` pada area oversold untuk sinyal Buy, serta lebih rendah dari `k[shift + 1]` **atau** `k[shift + 2]` pada area overbought untuk sinyal Sell. Untuk timeframe `M5` ke atas, evaluasi belokan pada timeframe utama tetap menjaga ketegasan perbandingan satu lilin sebelumnya.

Penyelarasan serupa juga diterapkan pada syarat konfirmasi multi-timeframe (MTF) M1 ketika sinyal utama `Stoch+HA` dipindai pada timeframe `M5` ke atas. Mengingat satu batang lilin `M5` atau `M15` merangkum beberapa lilin `M1`, garis `%K` pada `M1` sering kali baru saja menyentuh area oversold atau overbought satu hingga dua menit sebelum lilin timeframe besar ditutup. Agar sinyal valid tidak tertolak hanya karena `M1` mulai memantul keluar lebih awal, pengecekan MTF M1 kini menyatakan kondisi terpenuhi apabila `%K` pada `M1` menyentuh area ekstrem pada lilin saat ini (`shift`), satu lilin sebelumnya (`shift + 1`), atau dua lilin sebelumnya (`shift + 2`). Sebagai dukungan teknis, kapasitas penyalinan buffer `CopyBuffer`, validasi `BarsCalculated`, serta penjaga kesiapan `IsStochReady` disesuaikan untuk menampung minimal `shift + 3` bar secara konsisten.

---

## XVIII. ADAPTASI VOLUME TERBESAR PADA KETERBATASAN MARGIN (MAX AFFORDABLE MARGIN) & DIFERENSIASI NOTIFIKASI

### A. Mekanisme Proteksi Dua Lapis terhadap Penolakan Margin Broker
Dalam kondisi pasar dengan jarak Stop Loss yang sempit atau pengaturan target risiko yang agresif, kalkulasi volume lot berbasis Risk % maupun Risk Money dapat menghasilkan ukuran lot yang membutuhkan margin melebihi sisa *Free Margin* pada akun trading. Pada implementasi terdahulu, pengiriman order dengan volume yang melebihi kapasitas margin langsung ditolak mentah-mentah oleh server broker dengan kode kesalahan `10019` (`TRADE_RETCODE_NO_MONEY`), sehingga peluang transaksi terbuang sepenuhnya tanpa ada posisi yang terbuka.

Untuk memastikan peluang transaksi tetap dapat dieksekusi secara optimal sesuai kapasitas modal yang tersedia, sistem kini dilengkapi dengan mekanisme adaptasi margin dua lapis yang bekerja secara otomatis. Lapis pertama berupa pra-pemeriksaan aktif melalui fungsi `GetMaxAffordableLot` yang memanggil `OrderCalcMargin` untuk menguji kebutuhan margin terhadap volume yang diminta. Apabila kebutuhan margin melampaui 95% dari sisa margin bebas akun (diberikan bantalan pengaman 5% guna meredam lonjakan mikro pada spread atau pergeseran harga), volume lot secara proporsional dipotong ke angka terbesar yang sanggup didukung akun hingga batas terkecil `SYMBOL_VOLUME_MIN`. Sebagai jaring pengaman lapis kedua, apabila order tetap menerima penolakan `TRADE_RETCODE_NO_MONEY` dari broker akibat dinamika likuiditas seketika, sistem secara cerdas melakukan penyesuaian mundur bertahap (*fallback step-down retry*) hingga lima kali percobaan untuk menemukan volume terbesar yang diterima oleh broker.

### B. Diferensiasi Keterangan pada Notifikasi Entri
Agar pengguna selalu memiliki transparansi penuh atas penyesuaian volume akibat keterbatasan margin, format pesan notifikasi entri multi-channel (`FormatEntryNotificationMsg`) kini membedakan transaksi normal dengan transaksi yang volumenya dipotong oleh batas margin. Ketika sebuah order dieksekusi dengan volume yang lebih kecil dari ukuran lot kalkulasi risiko awal, baris informasi entri secara tegas menyematkan label pembeda berupa `[Max Margin | Req: X.XX]`, yang menampilkan volume riil yang berhasil dieksekusi berdampingan dengan volume awal yang diminta. Format ini juga secara otomatis menyesuaikan jumlah angka di belakang koma hingga tiga digit desimal apabila instrumen yang diperdagangkan memiliki langkah volume mikro, sehingga seluruh kanal notifikasi (suara terminal, push notification seluler, dan catatan log) menyajikan data yang akurat dan transparan.







