# Futures Roadmap — Strategi Trading Penuh (Non-Duplikat SMC) untuk `StopReverse_ExpV2+`

Dokumen ini menyimpan arsitektur **Shared Confirmation Layer** dan daftar lengkap **10 Strategi Trading Utuh** yang dirancang untuk diimplementasikan ke dalam seri `StopReverse_ExpV2` ke depan.

Seluruh strategi di bawah memenuhi 3 kriteria utama:
1. **Konsep Trading Utuh (Bukan Pola/Indikator Tunggal):** Setiap strategi memiliki konteks struktural/statistik/mikrostruktur pasar yang jelas.
2. **Non-Duplikat dengan SMC:** Bukan sekadar penamaan ulang Order Block, FVG, BOS, atau CHoCH.
3. **100% Objektif & Implementable di MQL5:** Dapat diprogram secara deterministik memakai OHLCV, `CopyTicksRange`, `MarketBookGet`, waktu sesi, atau multi-simbol MT5, serta langsung terintegrasi dengan **Shared Confirmation Layer**, **Quality Scoring**, **Burst**, dan **Stop-Reverse Engine**.

---

## Arsitektur Dasar: Shared Confirmation Layer (Sudah Aktif di ExpV2)

Mulai `StopReverse_ExpV2`, pola candle tunggal tidak lagi berdiri sendiri sebagai sinyal, melainkan berfungsi sebagai **lapisan konfirmasi standar** bagi setiap strategi utuh:
- **Engulfing Reversal (`ENG`)**
- **Hammer / Shooting Star (`HMR/SS`)**
- **Stochastic Momentum (`STOCH` + konfirmasi M1 proporsional untuk M5+)**
- **Heikin Ashi (`HA` — khusus mode COMBO)**

Setiap strategi baru di bawah cukup menghasilkan **Konteks Zona / Kejadian / Bias Arah + Skor Kualitas Dasar**, lalu divalidasi oleh Shared Confirmation Layer dan ikut berkompetisi dalam **Quality Scoring Engine (`EvaluateBestSignalCandidate`)**.

---

## Daftar 10 Strategi Trading Utuh untuk Implementasi Mendatang

### 1. Auction Market Theory (AMT) / Market Profile — Value Area & Initial Balance
- **Konsep Inti:** Memetakan distribusi volume-harga per sesi (Asia / London / New York) untuk membentuk **Value Area High (VAH)**, **Value Area Low (VAL)**, **Point of Control (POC)**, dan **Initial Balance (IB — rentang 1 jam pertama sesi)**.
- **Dua Jalur Entry:**
  - *Failed Auction (Mean Reversion):* Harga menembus keluar VAH/VAL lalu gagal bertahan dan masuk kembali ke Value Area + konfirmasi candle.
  - *Initiative Drive (Breakout):* Harga menembus keluar IB dengan ekspansi volume/tick tinggi + konfirmasi candle searah.
- **Implementasi MQL5:** Menghitung histogram volume-per-price-bin dari bar M1/M5 sesi berjalan untuk menentukan POC & batas 70% Value Area (VAH/VAL) secara ringan dan deterministik.

### 2. Wyckoff Accumulation & Distribution (Spring & UTAD)
- **Konsep Inti:** Mendeteksi fase **Trading Range (akumulasi/distribusi)** berdurasi multi-bar dengan volatilitas terkompresi, lalu menunggu manuver pembersihan likuiditas palsu di batas range:
  - **Spring (BUY):** Harga menembus ke bawah support Trading Range, menyapu stop-loss, lalu cepat menutup kembali di dalam range disertai lonjakan volume/tick.
  - **UTAD — Upthrust After Distribution (SELL):** Harga menembus ke atas resistance range lalu cepat gagal dan menutup kembali di dalam range.
- **Implementasi MQL5:** Deteksi kotak range horizontal (misal 15–40 bar dengan rentang terukur), validasi *pierce + reclaim close*, opsional *Secondary Test*, lalu validasi Shared Confirmation. *(Evolusi jauh lebih matang dibanding HL-BRK polos).*

### 3. Session VWAP + Opening Range Breakout & Retest (ORB)
- **Konsep Inti:** Menggabungkan **Session VWAP (Volume-Weighted Average Price)** + **Standard Deviation Bands ($\pm 1\sigma, \pm 2\sigma$)** dengan **Opening Range** 15–30 menit pertama pembukaan sesi London atau New York.
- **Jalur Entry:**
  - *ORB + VWAP Trend Alignment:* Breakout keluar Opening Range searah posisi harga terhadap VWAP, diikuti retest ke garis OR atau VWAP + konfirmasi candle.
  - *VWAP Pullback Institutional:* Saat tren sesi kuat, pullback menyentuh VWAP / $\pm 1\sigma$ + konfirmasi pantulan.
- **Implementasi MQL5:** Akumulasi `TypicalPrice * TickVolume` sejak jam reset sesi harian/sesi utama (00:00 UTC / London Open / NY Open) tanpa indikator eksternal.

### 4. Volatility Squeeze & Expansion (Bollinger-Keltner TTM Squeeze + NR7)
- **Konsep Inti:** Menangkap transisi rezim pasar dari **kompresi volatilitas ekstrem** menuju **ekspansi directional pertama**.
- **Kriteria:**
  - **Squeeze ON:** Bollinger Bands (20, 2.0) masuk sepenuhnya ke dalam Keltner Channel (20, 1.5x ATR) selama minimal `N` bar, diperkuat pola **NR7** (*Narrowest Range of 7 bars*) atau **IDNR4**.
  - **Squeeze Release:** Bar pertama saat Bollinger Bands mulai keluar dari Keltner Channel disertai momentum searah + konfirmasi candle & Burst.
- **Implementasi MQL5:** Perhitungan BB + Keltner murni dari `CopyRates` + ATR rule TF. *(Menyempurnakan konsep kompresi yang dulu ada di HL-BRK menjadi strategi penuh).*

### 5. Orderflow Absorption & Cumulative Volume Delta (CVD) Divergence
- **Konsep Inti:** Strategi mikrostruktur murni memanfaatkan data tick realtime dan Order Book MT5 — fokus pada ketidakcocokan antara *effort* (volume agresor) dan *result* (pergerakan harga).
- **Dua Pola Inti:**
  - **Absorption:** Volume tick agresor (jual atau beli) melonjak sangat tinggi di level ekstrem, tetapi body/range candle sangat kecil atau terbentuk sumbu penolakan panjang (likuiditas institusi menyerap seluruh order agresor).
  - **CVD Divergence:** Harga mencetak High lebih tinggi (atau Low lebih rendah), namun *Cumulative Volume Delta* dari `CopyTicksRange` gagal mencetak puncak baru.
- **Implementasi MQL5:** Memperluas modul `MeasureRealtimeOrderflow` yang sudah ada di `ExpV2` (yang kini memakai `TICK_FLAG_BUY/SELL` untuk instrumen bursa, opsi `InpTickUseDOM`, dan delta kuota MQL5 Book `(Ask+Bid)` per point untuk Forex/ECN OTC) guna mencatat CVD per bar & mendeteksi divergensi/absorpsi + Shared Confirmation.

### 6. Multi-Session Macro Liquidity Raid (PDH/PDL, PWH/PWL & Asian Range Judas Swing)
- **Konsep Inti:** Berbeda dari struktur internal/IDM milik SMC, strategi ini menargetkan khusus **level likuiditas makro berbasis waktu**:
  - **PDH / PDL** (*Previous Day High / Low*)
  - **PWH / PWL** (*Previous Week High / Low*)
  - **Asian Session High / Low** (00:00–07:00 UTC)
- **Jalur Entry:** Pada jendela *Killzone* London Open atau NY Open, terjadi *Judas Swing* (sapuan wick menembus PDH/PDL atau Asian High/Low) lalu candle gagal bertahan (*reclaim close* kembali ke dalam range) + Shared Confirmation.
- **Implementasi MQL5:** Pembacaan `iHigh`/`iLow` D1, W1, dan blok jam Asia UTC secara langsung (O(1)).

### 7. Statistical Mean Reversion (Regime-Gated Z-Score Extremes)
- **Konsep Inti:** Strategi kuantitatif *mean-reversion* yang **hanya aktif pada rezim ranging / non-trending** (kebalikan dari strategi breakout/trend-following):
  - Menghitung **Z-Score** deviasi harga terhadap mean bergerak (EMA/VWAP): $Z = \frac{\text{Price} - \mu}{\sigma}$.
  - Saat rezim terdeteksi *mean-reverting* (ADX rendah / Efficiency Ratio rendah) dan harga mencapai ekstrem statistik ($|Z| \ge 2.2\sigma \text{ s/d } 2.5\sigma$), masuk kembali menuju mean saat muncul konfirmasi penolakan candle.
- **Implementasi MQL5:** Rolling mean, standard deviation, dan Kaufman Efficiency Ratio (ER) murni dari array `CopyRates`.

### 8. Institutional Trend Pullback (Donchian Channel Breakout + EMA Ribbon Dynamic Value Zone)
- **Konsep Inti:** Evolusi modern dari strategi *Turtle / Donchian Trend Following*:
  - Konfirmasi tren sehat dengan keselarasan **EMA Ribbon** (misal EMA 20 > EMA 50 > EMA 100 untuk Bullish, atau sebaliknya) + breakout kanal Donchian N-bar.
  - Entry pada **pullback terukur ke Dynamic Value Zone** (area antara EMA 20 dan EMA 50) + konfirmasi pantulan dari Shared Confirmation Layer.
- **Implementasi MQL5:** Handle EMA multi-periode + perhitungan Highest High / Lowest Low N-bar.

### 9. Harmonic Patterns & Fibonacci PRZ Confluence (Gartley / Bat / Butterfly — XABCD)
- **Konsep Inti:** Strategi geometri harga berbasis rasio Fibonacci presisi pada 5 titik swing berurutan (**X–A–B–C–D**):
  - Contoh **Gartley:** $AB \approx 0.618\,XA$, $BC \in [0.382, 0.886]\,AB$, $AD \approx 0.786\,XA$.
  - Contoh **Bat:** $AB \in [0.382, 0.50]\,XA$, $AD \approx 0.886\,XA$.
  - Membentuk **Potential Reversal Zone (PRZ)** sempit di titik D; entry saat harga memasuki PRZ + Shared Confirmation.
- **Implementasi MQL5:** Detektor pivot ZigZag non-repainting (berbasis bar tertutup + toleransi rasio $\pm 3\%\text{–}5\%$).

### 10. Inter-Market / SMT Divergence (Korelasi Antar-Aset Multi-Simbol)
- **Konsep Inti:** Memanfaatkan keunggulan multi-simbol MetaTrader 5 untuk mendeteksi divergensi institusional antara dua instrumen berkorelasi erat:
  - Contoh pasangan korelasi positif: `EURUSD` ↔ `GBPUSD`, `XAUUSD` ↔ `XAGUSD`, `BTCUSD` ↔ `ETHUSD`, `US30` ↔ `NAS100`.
  - Contoh korelasi negatif: `EURUSD` ↔ `USDCHF` / `DXY`.
- **Jalur Entry:** Ketika Aset A membuat *Lower Low* baru pada swing penting, tetapi Aset B (korelasinya) **gagal** membuat *Lower Low* (membuat *Higher Low*) -> indikasi kuat akumulasi institusional -> eksekusi BUY pada aset yang lebih kuat saat Shared Confirmation muncul.
- **Implementasi MQL5:** Input pasangan pembanding per rule (atau peta korelasi otomatis) + sinkronisasi timestamp bar swing antar dua simbol via `CopyRates(peer_sym, tf, ...)`.

---

## Prioritas Rekomendasi Implementasi Berikutnya
Jika ingin mengembangkan bertahap (`ExpV3`, `ExpV4`, dst.) dengan rasio dampak tertinggi dan pelengkap terbaik untuk **SMC + NEWS**:
1. **Tahap 1 (Pelengkap Sesi & Likuiditas Makro):** `#6 Multi-Session Macro Liquidity Raid (PDH/PDL + Asian Judas Swing)` & `#3 Session VWAP + ORB`.
2. **Tahap 2 (Pelengkap Kompresi & Mikrostruktur):** `#4 Volatility Squeeze & Expansion` & `#5 Orderflow Absorption / CVD Divergence`.
3. **Tahap 3 (Strategi Lanjutan Multi-Rezim & Multi-Simbol):** `#1 Auction Market Theory`, `#2 Wyckoff Spring/UTAD`, dan `#10 Inter-Market SMT Divergence`.
