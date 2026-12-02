# Rancang Bangun & Arsitektur TradeManagerReversalRadar (Versi 2)

Dokumen ini merekam secara rinci arsitektur, spesifikasi teknis, rancangan UI/UX, serta logika deteksi sinyal pembalikan arah (*reversal*) untuk `TradeManagerReversalRadar.mq5` (sebelumnya `TradeManagerEngulfingRadar.mq5`).

---

## 1. Latar Belakang & Tujuan Pembaruan

Pada versi awal, `TradeManagerEngulfingRadar` hanya memiliki fungsi alert untuk pola *Engulfing Break*. Berdasarkan evaluasi dan standardisasi dengan `MultiRuleAutoTrader v3`, radar diperluas menjadi pemantau sinyal reversal terpadu (*multi-signal reversal radar*) dengan fitur-fitur baru:
1. **Penyelarasan Sinyal Reversal:** Menambahkan detektor pola *Strong Hammer* (Bullish), *Strong Shooting Star* (Bearish), serta kombinasi *Stochastic (14,1,3) + Heikin Ashi Reversal*.
2. **Kesesuaian Nomenklatur:** Menghilangkan kata *breakout* dan menyelaraskan penamaan menjadi **Reversal**.
3. **Fungsi Saklar Active / Pause per Baris Radar:** Memberikan fleksibilitas bagi trader untuk menonaktifkan atau mengaktifkan sementara alert simbol tertentu langsung dari tabel tanpa harus menghapus rule pemantauan.
4. **Kompensasi Spread Broker pada Stop Loss SELL:** Alert sinyal Sell wajib menambahkan selisih spread broker pada rekomendasi Stop Loss, menjaga keakuratan level risiko riil.
5. **Standarisasi Delay (% TF Progress Delay & TF Close):** Mengganti parameter delay detik statis dengan persentase progres lilin berjalan (% umur candle) atau konfirmasi candle tertutup penuh (*TF Close*).
6. **Dukungan Mode Eksekusi ANY (OR) vs COMBO (AND):** Memberikan opsi apakah alert terpicu jika salah satu sinyal valid (*ANY*) atau seluruh sinyal yang dipilih wajib konvergen bersamaan (*COMBO*).

---

## 2. Struktur Data & Penyimpanan Biner (State Persistence)

### 2.1 Struktur `SRadarSymbol` (State Version 3)
```mql5
struct SRadarSymbol
{
   string               symbol;                        // Pasangan mata uang / instrumen
   ENUM_TIMEFRAMES      timeframe;                     // Timeframe pemantauan (M1, M5, M15, dst)
   bool                 bull_enabled;                  // Saklar deteksi sinyal Bullish
   string               bull_price_filter;             // Filter batas harga Buy (ALL / < / > / rentang)
   bool                 bear_enabled;                  // Saklar deteksi sinyal Bearish
   string               bear_price_filter;             // Filter batas harga Sell (ALL / < / > / rentang)
   int                  atr_period;                    // Periode ATR untuk acuan buffer 50%
   datetime             last_bull_alert_bar;           // Timestamp bar alert bullish terakhir
   datetime             last_bear_alert_bar;           // Timestamp bar alert bearish terakhir
   bool                 delay_is_tf_close;             // Mode konfirmasi TF Close
   int                  delay_tf_pct;                  // % TF Progress Delay (0-99%)
   bool                 active;                        // Saklar status baris: true = ACTIVE, false = PAUSED
   bool                 sig_engulfing;                 // Sinyal Strong Engulfing Reversal
   bool                 sig_hammer_ss;                 // Sinyal Strong Hammer / Shooting Star
   bool                 sig_stoch_ha;                  // Sinyal Stochastic + Heikin Ashi
   ENUM_SIGNAL_MODE     signal_mode;                   // Mode: SIGNAL_MODE_ANY atau SIGNAL_MODE_COMBO
   datetime             bull_cond_start_time_main;     // Waktu awal terpenuhinya kondisi (TF utama)
   datetime             bull_cond_start_time_fallback; // Waktu awal terpenuhinya kondisi (M1 fallback)
   datetime             bear_cond_start_time_main;     // Waktu awal terpenuhinya kondisi (TF utama)
   datetime             bear_cond_start_time_fallback; // Waktu awal terpenuhinya kondisi (M1 fallback)
};
```

### 2.2 Serialisasi Biner (`.bin`)
- Format biner diperbarui ke Versi 3 (`MAGIC_V3`).
- Menyimpan konfigurasi lengkap termasuk status `active`, status ketiga sinyal (`sig_engulfing`, `sig_hammer_ss`, `sig_stoch_ha`), mode sinyal (`signal_mode`), serta parameter delay baru (`delay_tf_pct`, `delay_is_tf_close`).
- Memastikan pengaturan tidak hilang saat terminal MetaTrader 5 dimatikan atau saat timeframe chart diubah.

---

## 3. Logika Deteksi Sinyal Reversal

### 3.1 Strong Engulfing Reversal
- **Bullish:** Candle hijau yang menelan body lilin sebelumnya, di mana ukuran body lilin minimal $1.0\times$ body lilin sebelumnya dan range menembus level tertinggi candle acuan.
- **Bearish:** Candle merah yang menelan body lilin sebelumnya dengan penembusan level terendah candle acuan.
- **Rekomendasi SL:**
  - BUY: $\text{Low} - 50\% \text{ ATR}$.
  - SELL: $\text{High} + 50\% \text{ ATR} + \text{Spread}$.

### 3.2 Strong Hammer & Strong Shooting Star
Deteksi pola Hammer dan Shooting Star kini mengadopsi tolok ukur proporsi terhadap rentang total lilin (`total_range = High - Low`) yang dipadukan dengan filter arah badan lilin, menggantikan rasio lama berbasis ukuran badan lilin yang rentan gagal pada lilin pantulan kuat maupun Doji. Pada **Strong Hammer (BUY)**, ekor bawah wajib mendominasi minimal 55% dari rentang total lilin dengan ekor atas maksimal 15% dari rentang total, dan apabila badan lilin tertutup bearish (melawan arah Buy), ukurannya dibatasi maksimal 25% dari rentang total, sementara badan bullish dibebaskan membesar sebagai konfirmasi pantulan. Syarat sapuan likuiditas (`cur_low < prev_low`) tetap wajib terpenuhi dengan rekomendasi Stop Loss di $\text{Low} - 50\% \text{ ATR}$.

Secara simetris pada **Strong Shooting Star (SELL)**, ekor atas wajib mendominasi minimal 55% dari rentang total lilin dengan ekor bawah maksimal 15% dari rentang total, dan apabila badan lilin tertutup bullish (melawan arah Sell), ukurannya dibatasi maksimal 25% dari rentang total, sedangkan badan bearish dibebaskan membesar. Lilin wajib menembus titik tertinggi lilin sebelumnya (`cur_high > prev_high`) dengan rekomendasi Stop Loss di $\text{High} + 50\% \text{ ATR} + \text{Spread}$.

### 3.3 Stochastic (14,1,3) + Heikin Ashi Reversal
Deteksi momentum jenuh menggunakan indikator Stochastic (`K=14, Slowing=1, D=3`, level Overbought 80 dan Oversold 20) yang dipadukan dengan perhitungan Heikin Ashi terhalus. Untuk sinyal **BUY**, garis `%K` harus berada di bawah 20 dan berbelok naik (`cur_k > prev_k` untuk timeframe M5 ke atas, atau diperluas menjadi `cur_k > prev_k || cur_k > prev2_k` khusus ketika sinyal berasal dari timeframe M1), serta didukung oleh lilin Heikin Ashi yang ukurannya mengecil atau berwarna hijau. Sebaliknya untuk sinyal **SELL**, garis `%K` harus berada di atas 80 dan berbelok turun (`cur_k < prev_k` untuk M5 ke atas, atau `cur_k < prev_k || cur_k < prev2_k` khusus pada M1), disertai lilin Heikin Ashi yang mengecil atau berwarna merah.

Apabila sinyal utama dievaluasi pada timeframe `M5` ke atas, sistem menerapkan filter konfirmasi multi-timeframe (MTF) yang mewajibkan Stochastic pada `M1` menyentuh area oversold (`< 20` untuk Buy) atau overbought (`> 80` untuk Sell) pada lilin evaluasi (`shift`), satu lilin sebelumnya (`shift + 1`), atau dua lilin sebelumnya (`shift + 2`). Perluasan rentang tiga bar pada filter MTF M1 ini memastikan peluang pembalikan pada timeframe lebih besar tetap tertangkap meskipun Stochastic M1 telah mulai memantul keluar satu hingga dua menit sebelum lilin utama ditutup. Rekomendasi Stop Loss ditempatkan pada $\text{Ask} - 2.0 \times \text{ATR}$ untuk Buy dan $\text{Bid} + 2.0 \times \text{ATR} + \text{Spread}$ untuk Sell.

Untuk memastikan keandalan eksekusi di terminal MetaTrader 5 tanpa mengubah logika inti sinyal, modul deteksi Stochastic pada Radar menggunakan cache handle persisten (`GetStochHandle`, `PrewarmAllRadarStochHandles`, dan `ReleaseStochCache` di `OnDeinit`) baik pada timeframe utama maupun pengecekan MTF M1, serta memastikan `cur_price` otomatis terisi dari harga penutupan lilin sinyal atau harga pasar aktif ketika hanya `STOCH+HA` yang diaktifkan sehingga filter harga dan kalkulasi rekomendasi SL tetap akurat.

---

## 4. Evaluasi Mode Sinyal: ANY (OR) vs COMBO (AND)

1. **Mode ANY (OR):**
   - Alert dikirimkan jika salah satu sinyal yang dipilih terbukti valid pada lilin yang sedang dipantau.
   - Ideal bagi trader yang ingin memantau peluang reversal sebanyak mungkin.
2. **Mode COMBO (AND):**
   - Alert hanya dikirimkan jika seluruh sinyal aktif terpenuhi secara serempak.
   - Karena lilin tidak bisa sekaligus menjadi pola Engulfing dan Hammer/Shooting Star, form dashboard memberlakukan eksklusi mutual (*mutual exclusion*) antara Engulfing dan Hammer/Shooting Star.
   - Skenario COMBO yang sah: `Engulfing + Stoch+HA` atau `Hammer/Shooting Star + Stoch+HA`.

---

## 5. Fitur Saklar Active / Pause & Interaksi UI Dashboard

- **Tombol Status di Tabel List Radar:**
  - Setiap baris pemantauan memiliki tombol status:
    - **`[ACTIVE]`** (Warna Neon Hijau): Radar aktif memeriksa harga dan mengirim alert.
    - **`[PAUSE]`** (Warna Scarlet Red): Radar menghentikan evaluasi untuk instrumen tersebut tanpa menghapus parameternya.
  - Klik langsung mengubah status secara instan tanpa me-reload seluruh form.
- **Form Add/Edit Radar:**
  - Tombol pilihan sinyal: `[x] ENGULFING`, `[x] HMR/SS`, `[x] STOCH+HA`.
  - Tombol pilihan mode: `MODE: ANY (OR)` / `MODE: COMBO (AND)`.
  - Mode Delay: `% TF PROGRESS` (dengan input nilai persentase 0-99%) atau `TF CLOSE`.
  - Filter Price Bounds: Tetap mendukung operator `<, >, <=, >=`, rentang `Min-Max`, atau `ALL`.
  - **Persistensi Form Input (`CaptureRadarFormInputs`):** Menangkap seluruh input teks simbol, TF, batas harga, dan delay sebelum tombol toggle diklik, sehingga teks yang sedang diketik tidak terhapus saat berpindah mode sinyal atau delay.

---

## 6. Auto Trail Engine SL & TP (EWMA True Range) di Order Manager

### 6.1 Arsitektur Universal Auto-Adopt & Pencegahan Konflik

Sistem pengawalan transaksi di TradeManager mengadopsi seluruh posisi manual secara universal. Evaluasi berjalan secara periodik pada fungsi OnTick dan OnTimer, mencakup transaksi dengan Take Profit maupun tanpa Take Profit, transaksi yang dibuka sebelum maupun sesudah EA dipasang, serta pesanan yang dieksekusi dari aplikasi mobile MetaTrader tanpa terhalang komentar bawaan broker.

Untuk menjaga integritas operasional, posisi yang memiliki Magic Number milik MultiRuleAutoTrader (882201) atau membawa label komentar AT TRAIL dikecualikan secara otomatis. Langkah isolasi ini mencegah perebutan hak modifikasi ganda antara TradeManager dan AutoTrader, sehingga setiap EA mengawal portofolio tugasnya masing-masing secara tertib.

### 6.2 Dual Mode Evaluasi Break-Even: Proximity vs Profit Multiplier

Penguncian titik impas dirancang adaptif melalui dua pendekatan evaluasi:

Mode Proximity (`BE: PROX`) mengevaluasi sisa jarak harga menuju Take Profit. Saat sisa jarak berada di bawah ambang batas yang ditentukan (misalnya sisa 30% atau 20% dari jarak target pembukaan), Stop Loss segera dimajukan ke level impas. Mode ini sangat tepat digunakan pada transaksi yang memiliki target TP pasti.

Mode Profit Multiplier (`BE: PROF`) mengevaluasi pencapaian keuntungan berjalan terhadap volatilitas pasar riil menggunakan kelipatan EWMA True Range (`mult * max(initial_ewma_tr, ewma_tr)`). Penggunaan acuan EWMA terhalus menjaga stabilitas target tanpa *moving goalpost* saat muncul satu lilin impulsif panjang sekaligus tetap adaptif ketika volatilitas sesi bergeser dari sepi ke ramai. Pada pergerakan normal, penguncian menunggu minimal satu lilin tertutup di zona profit (`leg_bars >= 2`), namun saat terjadi dorongan impulsif nyata (`rel_vol >= 1.3` atau profit melampaui `1.35x` target) dan harga lolos dari `spread + StopLevel` broker, BE langsung terkunci pada lilin berjalan. Perubahan nilai `xTR:` maupun pergantian mode `BE: PROX/PROF` di Action Deck langsung tersinkronisasi secara *non-destructive* ke posisi terpilih tanpa menghapus riwayat *snapshot* maupun siklus ekstensi yang sedang berjalan.

Pada antarmuka pengguna, tombol saklar mode di Action Deck secara dinamis mengubah input threshold yang relevan, berpindah antara persentase sisa jarak (`BE%:`) dan kelipatan volatilitas (`xTR:`).

### 6.3 Mekanisme Pengamanan Bertingkat Halfway Stepping Stone & Post-Extend Triple Defense

Filosofi trailing bertingkat ini berpegang pada prinsip kehati-hatian bahwa Stop Loss dilarang diposisikan pada tingkat harga yang belum pernah dilewati oleh pasar.

Saat perpanjangan Take Profit pertama kali terpicu oleh momentum kuat dan lonjakan volatilitas, harga pasar baru berada di dekat target Take Profit lama dan belum menembusnya. Jika Stop Loss dipaksa mengunci di level TP lama saat itu juga, Stop Loss akan mendahului harga pasar riil dan berisiko memicu penutupan paksa yang tidak perlu. Sebagai gantinya, sistem menerapkan mekanisme Halfway Stepping Stone di mana Stop Loss dinaikkan ke titik tengah (50%) di antara harga pembukaan posisi dan target TP lama. Posisi berhasil mengamankan separuh keuntungan yang telah dicapai sekaligus memberikan ruang bernapas sebesar 30% dari volatilitas agar tren dapat terus melaju.

Untuk menjawab kekhawatiran harga berbalik arah setelah TP diperpanjang hingga hanya menyentuh Break-Even, TradeManager menyematkan sistem pertahanan tiga pilar pasca-ekstensi yang identik dengan AutoTrader:

1. **Guaranteed Floor (Penguncian Responsif Level Target Lama):** Begitu harga pasar menyentuh garis Take Profit lama, Stop Loss segera dinaikkan ke level Sub-Floor dengan menyisakan sedikit jarak spread. Begitu harga menembus batas penetrasi aman, Stop Loss dikunci penuh 100% tepat di level Take Profit lama, menjamin keuntungan minimal setara target awal telah terkunci permanen.
2. **Decaying Target (Target Menjemput Bola):** Jika harga tertahan selama batas toleransi lilin (`InpExtendDecayBars`, default 4 lilin) tanpa mampu menyentuh target baru, garis Take Profit secara dinamis meluruh turun menjemput harga pasar aktif dengan batas bawah mutlak setinggi target lama ditambah spread broker.
3. **Rejection Kill-Switch (Eksekusi Tutup Instan Ekor Penolakan):** Jika pada lilin yang baru ditutup (Bar 1) terdeteksi ekor penolakan dominan yang melawan posisi (panjang ekor minimal 0.5x True Range dan dua kali lipat ukuran badan lilin), sistem langsung mengeksekusi penutupan order di harga pasar untuk mengamankan keuntungan di puncak sebelum penurunan menyentuh Stop Loss.

### 6.4 Desain Antarmuka Split Row 50:50 & Kolom Terpadu AUTO-BE (TRIG / TGT)

Untuk mengoptimalkan pemanfaatan ruang layar pada chart trading, antarmuka Action Deck mengadopsi tata letak responsif. Pada baris pemilihan offset mode, jika pengguna memilih mode FIXED SL PRICE, tombol mode secara otomatis menyusut menjadi 50% lebar kolom kiri, dan kotak input harga `INP_BE_PRICE` langsung muncul di 50% kolom kanan.

Pada tabel posisi terbuka, kolom `AUTO-BE (TRIG / TGT)` menyajikan informasi gabungan level harga pemicu dan target Stop Loss dalam format ringkas (misalnya `1.08500 / 1.08200`, `1.08500 / Sprd`, `1.08500 / Open`, atau `1.08500 / +10pt`). Kolom status Auto Trail secara transparan membedakan posisi bawaan AutoTrader (`[AT TRAIL]`), posisi dalam pengawalan mode proximity (`[ON (PROX)]`), mode profit multiplier (`[ON (PROF)]`), serta posisi yang telah mengalami siklus perpanjangan target lanjutan (`[C1 (PROX)]`).

---

## 7. Persistensi State Biner Format Versi 9

Seluruh parameter operasional disimpan secara otomatis ke dalam file biner `TMRR_State_<login>.bin` versi 9. Format baru ini menyimpan konfigurasi lengkap mencakup mode Break-Even aktif (`g_form_trail_be_mode`), nilai pengali profit multiplier (`g_form_trail_be_profit_mult`), seluruh input form Auto Trail, status watchlist radar, hingga riwayat posisi yang sedang dikawal.

Sistem dilengkapi dengan parser toleran yang mendukung migrasi mundur dari format versi sebelumnya (v2 hingga v8). Apabila trader memperbarui EA atau memuat file state terdahulu, parameter lama akan terbaca dengan aman dan otomatis ditingkatkan ke struktur versi 9 tanpa menghilangkan konfigurasi yang telah ada sebelumnya.
