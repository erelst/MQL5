# Product Requirements Document (PRD) — V2

> **Dokumen ini untuk:** tim dev dan power user yang perlu aturan bisnis lengkap. **Panduan trader:** gunakan [`HybridICTSMC_user_manual.md`](HybridICTSMC_user_manual.md).

## Expert Advisor (EA) MQL5: Otomasi Grid Trading & Dynamic Hedging Berbasis ICT/SMC (Timeframe M1 & M5)

\---

### 1\. Ringkasan Eksekutif & Tujuan Produk

* **Nama Produk:** Hybrid ICT/SMC Grid-Hedge Scalper EA (MQL5) — V2  
* **Platform Target:** MetaTrader 5 (Build 4000+) — Wajib Akun Tipe **Hedging** (`ACCOUNT_MARGIN_MODE_RETAIL_HEDGING`)  
* **Timeframe Operasional:** M1 (Eksekusi & Konfirmasi Reaksi Harga) & M5/M15 (Pemetaan Zona Institusional & Struktur Pasar)  
* **Instrumen Target:** Multi-aset pada broker ECN / Raw Spread mencakup pasangan mata uang utama (EURUSD, GBPUSD, USDJPY), komoditas likuid (XAUUSD), indeks saham AS (Nasdaq / US100 / USTech), dan aset kripto utama (BTCUSD) dengan kalibrasi otomatis spesifikasi kontrak (`SYMBOL_POINT`, `SYMBOL_DIGITS`, `SYMBOL_CONTRACT_SIZE`, dan margin per simbol).  
* **Tujuan Utama:** Mengotomatisasi strategi *grid trading* adaptif berbasis *pure price action* dan zona institusional **ICT / Smart Money Concepts (SMC)** pada pasar *ranging* atau *pullback* tanpa indikator osilator tertinggal (tanpa RSI maupun Bollinger Bands), memitigasi risiko *floating drawdown* ekstrem saat *breakout* melalui *dynamic hedging* dan proteksi ekuitas terpadu, serta memaksimalkan dan mengamankan keuntungan melalui fitur **Trailing Profit (Trailing TP) pada tingkat ekuitas gabungan**.

\---

### 2\. Arsitektur Sistem & Alur Kerja EA (`OnTick`)

EA berjalan berbasis *event* `OnTick()` dengan pemisahan modul logika yang modular dan efisien:

1. **Pre-Tick Validation:** Memeriksa sesi waktu trading, batas maksimal *spread*, koneksi broker, dan kecukupan *free margin*.  
2. **Risk & Equity Guard:** Mengevaluasi *floating PnL* total secara *real-time*. Jika menyentuh batas *Hard Equity Stop*, menutup seluruh posisi dan menghentikan siklus baru.  
3. **Institutional Zone & Market Structure Mapper (M5/M15):** Mendeteksi dan memvalidasi zona ICT/SMC serta pola Supply & Demand secara baku sebelum mengizinkan siklus baru.  
4. **Pure Price Action Trigger & Grid Engine (M1):** Mengeksekusi *initial entry* ketika harga masuk ke zona valid dan memunculkan konfirmasi *price action* (tanpa RSI/Bollinger Bands), lalu mengelola layer berikutnya dengan jarak dinamis berbasis ATR.  
5. **Dynamic Hedging Engine:** Mengaktifkan posisi lindung nilai (*counter-position*) apabila eksposur grid melampaui ambang batas layer atau jarak/drawdown tertentu, disertai mekanisme *loss-trimming* dan *unlocking*.  
6. **Basket Take Profit & Equity-Level Trailing Profit (Trailing TP):** Memantau akumulasi profit bersih ekuitas gabungan (`Profit + Swap + Commission` dari seluruh posisi Grid dan Hedge) serta menjalankan mekanisme *Trailing Profit (Trailing TP)* pada tingkat ekuitas gabungan (aktif secara default via `TrailingProfit_Enabled = true`) untuk mengunci profit dan menutup seluruh posisi secara kolektif (`OrderCloseBy`) saat ekuitas berbalik menyentuh batas penguncian (*trailing floor*) atau mencapai target.

\---

### 3\. Spesifikasi Fungsional Inti

#### 3.1. Modul Filter Pasar & Waktu (Market & Time Filter)

* **Tanpa Indikator Osilator (No RSI / No Bollinger Bands):** Seluruh pemicu *initial entry* murni berbasis *price action*, struktur pasar, dan reaksi pada zona institusional ICT/SMC.  
* **Session & Time Filter (Multi-Aset):** Konfigurasi jendela operasional spesifik per kelas aset—menghindari sesi *rollover* pada Forex/XAUUSD, memfokuskan likuiditas sesi New York serta menghindari jeda penutupan harian (*daily market break*) pada indeks Nasdaq (US100/USTech), dan mendukung operasional 24/7 dengan perlindungan pelebaran *spread* akhir pekan pada kripto (BTCUSD).  
* **Max Spread Protection (Adaptif):** Menolak eksekusi order baru (baik grid maupun hedge) apabila `Ask - Bid` melebihi batas poin spesifik aset (`MaxSpreadPoints`) atau rasio maksimal terhadap ATR (`MaxSpreadATR_Ratio`), menyesuaikan perbedaan skala digit antara Forex, XAUUSD, US100, dan BTCUSD.  
* **Trend & Volatility Filter (Kripto & Indeks):**  
  * **ADX (Average Directional Index) pada M5:** Membatasi pembukaan siklus grid baru yang melawan tren apabila kekuatan tren ekstrem terdeteksi (`ADX > MaxADX_Filter`).  
  * **ATR Volatility Regime & Spike Filter (M5):** Membandingkan `ATR(14)` saat ini terhadap rata-rata *baseline* `SMA(ATR, 50)` (`MaxATRRatio_Filter`, misal \> 2.2x) serta membatasi ukuran *single-candle displacement* (`MaxCandleATR_Multiple`) untuk menahan entri baru saat terjadi *flash crash*/*liquidation cascade* pada BTCUSD atau lonjakan volatilitas rilis data makro AS (CPI, NFP, FOMC, dan pembukaan pasar Wall Street) pada US100.  
  * **Market Structure Filter (M5):** Mengidentifikasi *Market Structure Shift (MSS)* / *Break of Structure (BOS)* untuk menentukan bias arah siklus.

#### 3.2. Aturan Baku Pemetaan Zona ICT / SMC & Supply-Demand

EA hanya menganggap zona valid apabila memenuhi kriteria struktural yang baku dan terukur dalam kode MQL5:

1. **Order Block (OB):** Candle berlawanan arah terakhir sebelum pergerakan impulsif kuat. Wajib diikuti oleh *imbalance* / *Fair Value Gap (FVG)* yang jelas dan memicu *BOS* atau *MSS*. Tidak valid (*invalidated*) jika tertembus *body candle* secara penuh.  
2. **Fair Value Gap (FVG):** Celah ketidakseimbangan harga 3-candle antara *high* candle pertama dan *low* candle ketiga (bullish), atau *low* candle pertama dan *high* candle ketiga (bearish). Harus bersih dari *wick* lawan arah yang menutup celah tersebut, memiliki ukuran minimum `MinFVGPoints`, dan belum terisi penuh (*unmitigated*).  
3. **Breaker Block (BB):** Order Block yang gagal menahan harga dan tertembus secara impulsif setelah menyapu likuiditas (*liquidity sweep*), sehingga berubah fungsi menjadi zona pembalikan. Wajib diawali *sweep* atas *swing high/low* sebelumnya, diikuti *displacement* impulsif yang menembus OB dan membentuk *MSS*.  
4. **Mitigation Block (MB):** Zona kegagalan kelanjutan tren tanpa *liquidity sweep* baru (*lower high* pada tren turun atau *higher low* pada tren naik) yang tertembus struktur pasarnya dengan *body close* tegas di luar batas zona.  
5. **Rejection Block (RB):** Area ekstrem pada ujung *swing high* atau *swing low* yang ditandai ekor panjang (*long wicks*) minimal 50%–60% dari total rentang candle, diukur dari batas *open/close* body hingga ujung *wick*.  
6. **Propulsion Block (PB):** Candle yang masuk dan bereaksi di dalam Order Block sebelumnya lalu menjadi pijakan peluncuran (*launch pad*) pergerakan impulsif lanjutan tanpa menembus lebih dari 50% (*mean threshold*) dari Order Block induknya.  
7. **Liquidity Void (LV) & Zona Likuiditas (BSL / SSL):** *Buy-Side Liquidity (BSL)* di atas *equal highs / swing highs*, *Sell-Side Liquidity (SSL)* di bawah *equal lows / swing lows*, serta *Liquidity Void* berupa rentang pergerakan satu arah yang sangat cepat tanpa konsolidasi. Valid sebagai pemicu entri balik arah setelah terjadi *Liquidity Sweep* (penembusan *wick* di atas/bawah level likuiditas namun *close* kembali di dalam rentang).  
8. **Zona Supply & Demand Pola Pergerakan Baku:**  
* **Rally-Base-Rally (RBR):** Pola kelanjutan tren naik (*Demand Zone* baru) dengan 1–4 candle *base* sempit yang diikuti impuls naik kuat (*imbalance*).  
* **Drop-Base-Drop (DBD):** Pola kelanjutan tren turun (*Supply Zone* baru) dengan 1–4 candle *base* sempit yang diikuti impuls turun kuat (*imbalance*).  
* **Rally-Base-Drop (RBD):** Pola pembalikan puncak (*Supply Zone* utama) yang menolak *swing high* sebelumnya dan diikuti *displacement* turun pemecah struktur (*MSS*).  
* **Drop-Base-Rally (DBR):** Pola pembalikan dasar (*Demand Zone* utama) yang menyapu *swing low* sebelumnya dan diikuti *displacement* naik pemecah struktur (*MSS*).
9. **Balanced Price Range (BPR):** Overlap seimbang antara dua FVG berlawanan arah pada leg yang sama (*balanced overlap*). Valid jika lebar overlap ≥ `MinFVGPoints`. Digunakan sebagai zona reaksi / konfluensi (prioritas tinggi pada scoring sinyal).
10. **Inversion Fair Value Gap (IFVG):** FVG lawan arah yang tertembus *body close* searah tren baru (kind=8).

##### 3.2.1. Implementasi Kode (Gate Baku & Modul Bersama)

* **Modul bersama:** `MQL5/Include/HybridSMC_PrdZones.mqh` **v2.04** (dipakai **Hybrid ICT/SMC Grid-Hedge EA** dan **StopReverse_ExpV2**). BPR memerlukan `leg_start_time` sama; OB/BB/RBD/DBR memakai `SMC_ImpulseBreaksStructure`.
* Setiap zona disimpan dengan flag **`prd_valid`**. Hanya zona dengan `prd_valid = true` dan **belum termitigasi** yang boleh memicu entry / skor sinyal.
* **Mitigasi:** OB, RBR/DBD/RBD/DBR, BB memakai invalidasi *body close* penuh melewati batas zona; tipe lain memakai aturan close vs batas zona (lihat `SMC_MitigateZonesOnBar`).
* **Parameter gate utama:** `MinFVGPoints`, `MaxBaseCandles`, `RequireImbalance`, `ImpulseAtrMult` (minimal body impuls × ATR), `MinRejectionWickPct` (RB), `PropulsionOBFillPct` (PB), `EnableBPR`.
* **Katalog `poi_kind`:** 1=OB, 2=FVG, 3=RBR, 4=DBD, 5=DBR, 6=RBD, 7=BB, 8=IFVG, 9=BPR, 10=MB, 11=RB, 12=PB, 13=LV, 14=BSL, 15=SSL.

#### 3.3. Pemicu Entri Awal (Pure Price Action Entry) & Mesin Grid

* **Pemicu Initial Entry (M1):** Harga memasuki zona ICT/SMC atau Supply/Demand M5 dengan **`prd_valid = true`** dan belum termitigasi, lalu muncul konfirmasi *price action* murni di M1 berupa *Candlestick Engulfing*, *Pin Bar / Rejection Wick*, atau *Micro Market Structure Shift (MSS)* searah zona.  
* **Mode Arah Grid:** Mendukung mode *Two-Way* (Buy & Sell independen sesuai zona masing-masing), *Buy Only*, atau *Sell Only*.  
* **Jarak Grid (Grid Step) & Kalibrasi Multi-Aset:**  
  * *Fixed Step:* Jarak tetap dalam poin yang diskalakan otomatis berdasarkan profil aset dan `SYMBOL_DIGITS` (50–100 poin Forex, 150–300 poin XAUUSD, 1.500–3.500 poin US100, dan 5.000–15.000 poin BTCUSD).  
  * *Dynamic ATR Step:* Jarak dinamis mengikuti volatilitas aktual `iATR(Symbol, PERIOD_M5, 14) * ATR_Multiplier * AssetStepMultiplier`.  
  * *Progressive Step Expansion:* Memperlebar jarak grid secara bertahap pada layer lanjutan menggunakan faktor `GridStepExpansion` (misal 1.15x–1.25x per layer untuk BTCUSD dan US100) guna meredam kepadatan eksposur saat tren impulsif satu arah.  
* **Lot Sizing & Progression:** Mendukung *Fixed Lot* maupun *Controlled Multiplier* (pengali terukur 1.1x–1.5x, menghindari martingal agresif 2.0x) dengan batas `MaxLotPerOrder` dan batas layer `MaxGridOrders`.

#### 3.4. Mesin Dynamic Hedging Otomatis

* **Pemicu Hedging (Hedge Trigger):** Aktif otomatis saat jumlah layer grid mencapai ambang batas (`HedgeTriggerLayer`, misal Layer ke-5) atau saat jarak harga / *floating loss* basket melewati batas yang ditetapkan (misal \-2% ekuitas atau 300 poin).  
* **Perhitungan Volume Hedge:** Mendukung *Full Lock (100%)* untuk membekukan kerugian sementara maupun *Partial / Dynamic Hedge (50%–80%)* untuk menahan laju *drawdown* sambil memberi ruang pemulihan bagi *basket grid*.  
* **Strategi Pelepasan Hedge (Hedge Unwinding / Recovery):**  
  * *Skenario Tren Berlanjut:* Profit dari posisi hedge dipakai untuk memangkas layer grid terjauh yang merugi (*loss-trimming / partial close*).  
  * *Skenario Reversal:* Posisi hedge diamankan dengan *Hedge Trailing Stop* atau ditutup serentak bersama seluruh *basket grid* saat target profit basket atau *trailing equity floor* tersentuh.

#### 3.5. Manajemen Profit & Penutupan Basket (Basket Exit & Equity Trailing TP)

* **Global Basket Take Profit:** Menghitung akumulasi `Profit + Swap + Commission` dari seluruh order Grid dan Hedge dengan `MagicNumber` yang sama, lalu menutup serentak menggunakan `OrderCloseBy` untuk efisiensi biaya spread.  
* **Trailing Profit (Trailing TP) pada Tingkat Ekuitas Gabungan:**  
  * **Tujuan & Aktivasi Default:** Fitur penguncian profit dinamis berbasis ekuitas gabungan (*combined basket equity*, mencakup seluruh posisi Grid dan Hedge beserta *swap* dan komisi) yang **aktif secara default** (`TrailingProfit_Enabled = true`) dan dapat dinonaktifkan atau dikonfigurasi sesuai kebutuhan trader.  
  * **Alur Kerja Real-Time pada Setiap Tick:**  
1. **Pemantauan Ekuitas Gabungan:** Menghitung `NetBasketProfit = Sum(Profit + Swap + Commission)` dan ekuitas siklus aktif secara *real-time* pada setiap `OnTick()`.  
2. **Pemicu Aktivasi (Activation Trigger):** Ketika `NetBasketProfit >= TrailingProfit_StartMoney` (atau melampaui target `BasketTP_Money`), mode *Trailing Profit* aktif dan mencatat puncak profit/ekuitas tertinggi (*High-Water Mark* / `PeakBasketEquity`).  
3. **Penguncian Dinamis (Dynamic Trailing Equity Floor):** Setiap kali `NetBasketProfit` mencetak rekor tertinggi baru, batas penguncian profit (`TrailingFloor = PeakBasketProfit - TrailingProfit_StepMoney`) ikut bergeser naik mengikuti kenaikan ekuitas sehingga keuntungan tetap terkunci.  
4. **Eksekusi Penutupan Kolektif (Auto Close All):** Jika pergerakan harga berbalik arah dan `NetBasketProfit` terkoreksi menyentuh atau turun di bawah `TrailingFloor`, EA segera mengeksekusi penutupan seluruh posisi aktif (Grid \+ Hedge) secara kolektif untuk mengamankan profit terkunci.  
* **Perilaku Konfigurasi (`TrailingProfit_Enabled`):**  
  * `true` (Default): EA menahan penutupan instan saat target awal tercapai agar profit dapat terus berkembang mengikuti momentum tren, lalu menutup seluruh basket saat menyentuh *trailing floor*.  
  * `false`: Fitur *Trailing Profit* dinonaktifkan; EA langsung menutup seluruh posisi secara kolektif begitu `NetBasketProfit >= BasketTP_Money` tercapai.

\---

### 4\. Batasan Risiko & Keamanan (Risk Management)

* **Hard Equity Stop Loss:** Menutup paksa seluruh posisi terbuka dan menonaktifkan siklus baru jika `AccountInfoDouble(ACCOUNT_EQUITY)` mengalami penurunan melebihi `MaxEquityDD_Percent` (misal 15%).  
* **Daily Loss Limit:** Menghentikan pembukaan siklus baru apabila akumulasi kerugian harian mencapai batas maksimal yang ditentukan.  
* **Margin Level & Leverage Guard (Kripto & Indeks):**  
  * *Validasi Margin Efektif per Simbol:* Menghitung kebutuhan margin aktual sebelum order dibuka via `OrderCalcMargin()` untuk menyesuaikan perbedaan leverage broker pada indeks US100/Nasdaq (1:20–1:100) dan kripto BTCUSD (1:10–1:50) dibandingkan Forex/XAUUSD (1:200–1:500).  
  * *Ambang Margin Level Adaptif:* Melarang pembukaan order baru jika `AccountInfoDouble(ACCOUNT_MARGIN_LEVEL)` berada di bawah batas aman kelas aset (`MinMarginLevel_Forex = 500%`, `MinMarginLevel_Index = 800%`, `MinMarginLevel_Crypto = 1000%`) atau jika total margin terpakai melampaui `MaxMarginUsagePercent` (misal 20% dari ekuitas).  
  * *Pembatasan Lot & Layer Berbasis Leverage:* Membatasi `MaxGridOrders` (maksimal 6–8 layer pada BTCUSD dan US100 dibanding 10–12 layer pada Forex) serta menurunkan `LotMultiplier` menjadi konservatif (1.1x–1.2x) pada instrumen ber-leverage rendah.  
* **Anti-Slippage & Requote Handling:** Menggunakan struktur `MqlTradeRequest` dengan `deviation` terukur dan mekanisme *retry* (maksimal 3 kali percobaan dengan jeda 100ms) saat terjadi *requote*, *off quotes*, atau *trade context busy*.

\---

### 5\. Spesifikasi Parameter Input EA (Input Specifications)

| Kategori | Nama Parameter | Tipe Data | Nilai Default | Deskripsi |
| :---- | :---- | :---- | :---- | :---- |
| **General & Filter** | `MagicNumber` | `ulong` | `20261217` | ID unik untuk mengisolasi order EA |
|  | `MaxSpreadPoints` | `int` | `20` | Batas maksimal spread (poin) untuk eksekusi |
|  | `TradeSessionStart` | `string` | `"01:00"` | Jam mulai siklus baru (waktu server) |
|  | `TradeSessionEnd` | `string` | `"22:00"` | Jam berhenti siklus baru (waktu server) |
|  | `MaxADX_Filter` | `double` | `30.0` | Batas maksimal ADX M5 untuk menahan grid melawan tren |
| **ICT/SMC Zones** | `ZoneTimeframe` | `ENUM_TIMEFRAMES` | `PERIOD_M5` | Timeframe pemetaan zona institusional |
|  | `MinFVGPoints` | `int` | `30` | Ukuran minimum celah Fair Value Gap (poin) |
|  | `MaxBaseCandles` | `int` | `4` | Maksimal jumlah candle konsolidasi pada Base RBR/DBD/RBD/DBR |
|  | `RequireImbalance` | `bool` | `true` | Mewajibkan FVG/imbalance untuk validasi OB & Supply/Demand |
|  | `MinRejectionWickPct` | `double` | `55.0` | Min ekor rejection (RB), persen rentang candle |
|  | `ImpulseAtrMult` | `double` | `0.60` | Min body impuls (× ATR) untuk OB, S&D, BB, PB |
|  | `EnableBPR` | `bool` | `true` | Deteksi Balanced Price Range (overlap FVG) |
|  | `PropulsionOBFillPct` | `double` | `50.0` | Max isian OB induk untuk Propulsion Block (%) |
| **Grid Settings** | `GridStepMode` | `enum` | `DYNAMIC_ATR` | Mode jarak grid (`FIXED` atau `DYNAMIC_ATR`) |
|  | `BaseGridStepPoints` | `int` | `80` | Jarak dasar antar layer (poin) |
|  | `ATR_Multiplier` | `double` | `1.5` | Pengali nilai ATR M5 untuk jarak grid dinamis |
|  | `InitialLot` | `double` | `0.01` | Ukuran lot order pertama |
|  | `LotMultiplier` | `double` | `1.3` | Pengali lot terukur untuk layer berikutnya |
|  | `MaxGridOrders` | `int` | `10` | Batas maksimal layer grid per arah |
| **Hedge Settings** | `EnableHedging` | `bool` | `true` | Mengaktifkan/menonaktifkan modul dynamic hedging |
|  | `HedgeTriggerLayer` | `int` | `5` | Layer ke-N yang memicu order hedge |
|  | `HedgeRatioPercent` | `double` | `80.0` | Persentase volume hedge terhadap *net exposure* |
|  | `HedgeTrailingPoints` | `int` | `50` | Jarak trailing stop untuk mengamankan profit hedge |
| **Risk & Exit** | `BasketTP_Money` | `double` | `5.0` | Target profit bersih basket dalam mata uang akun |
|  | `TrailingProfit_Enabled` | `bool` | `true` | Mengaktifkan/menonaktifkan Trailing Profit (Trailing TP) tingkat ekuitas gabungan |
|  | `TrailingProfit_StartMoney` | `double` | `5.0` | Ambang profit bersih ekuitas gabungan untuk mulai mengaktifkan Trailing Profit |
|  | `TrailingProfit_StepMoney` | `double` | `2.0` | Jarak penyusutan maksimal (trailing floor) dari puncak ekuitas sebelum tutup semua |
|  | `MaxEquityDD_Percent` | `double` | `15.0` | Batas maksimal drawdown ekuitas sebelum *cut loss* |
|  | `MinMarginLevel` | `double` | `500.0` | Batas minimum margin level (%) untuk membuka order |

#### 5.1. Parameter Tambahan & Profil Kalibrasi Multi-Aset (Kripto & Indeks)

| Kategori | Nama Parameter | Tipe Data | Nilai Default | Deskripsi |
| :---- | :---- | :---- | :---- | :---- |
| **Multi-Asset Scale** | `AssetStepMultiplier` | `double` | `1.0` | Pengali skala jarak grid & FVG sesuai kelas aset (1.0 Forex, 1.5 US100, 2.0 BTCUSD) |
|  | `GridStepExpansion` | `double` | `1.15` | Faktor pelebaran jarak grid bertahap pada layer tinggi (kripto/indeks) |
| **Volatility Guard** | `MaxATRRatio_Filter` | `double` | `2.2` | Rasio maksimum `ATR(14) / SMA(ATR,50)` untuk menahan siklus saat *volatility spike* |
|  | `MaxSpreadATR_Ratio` | `double` | `0.15` | Batas rasio spread terhadap ATR M5 agar adaptif di seluruh kelas aset |
| **Margin & Leverage** | `MaxMarginUsagePercent` | `double` | `20.0` | Batas maksimum persentase ekuitas yang digunakan sebagai margin aktif |
|  | `MinMarginLevel_Index` | `double` | `800.0` | Batas minimum margin level (%) khusus indeks (Nasdaq / US100 / USTech) |
|  | `MinMarginLevel_Crypto` | `double` | `1000.0` | Batas minimum margin level (%) khusus aset kripto (BTCUSD) |

#### 5.2. Preset Referensi Berdasarkan Kelas Instrumen (Broker ECN)

| Karakteristik / Parameter | Forex Major (EURUSD, GBPUSD) | Komoditas (XAUUSD) | Indeks AS (Nasdaq / US100) | Kripto (BTCUSD) |
| :---- | :---- | :---- | :---- | :---- |
| **Referensi Leverage Broker** | 1:200 – 1:500 | 1:200 – 1:500 | 1:20 – 1:100 | 1:10 – 1:50 |
| **Min Margin Level / Max Margin** | ≥ 500% / ≤ 25% | ≥ 600% / ≤ 20% | ≥ 800% / ≤ 20% | ≥ 1000% / ≤ 15% |
| **BaseGridStepPoints (Referensi)** | 50 – 100 poin | 150 – 300 poin | 1.500 – 3.500 poin | 5.000 – 15.000 poin |
| **ATR\_Multiplier & Expansion** | 1.5x / 1.05x | 1.8x / 1.10x | 2.0x / 1.15x | 2.2x / 1.20x |
| **LotMultiplier & MaxGridOrders** | 1.3x / 10 layer | 1.25x / 8 layer | 1.15x – 1.2x / 7 layer | 1.1x – 1.15x / 6 layer |
| **Filter Volatilitas & Sesi** | ADX M5 ≤ 30 | ADX M5 ≤ 30, ATR Ratio ≤ 2.2 | ADX M5 ≤ 28, ATR Ratio ≤ 2.0, NY Session Filter | ADX M5 ≤ 25, ATR Ratio ≤ 1.8, Weekend Spread Guard |

\---

### 6\. Persyaratan Teknis & Pengujian MQL5

* **Validasi Mode Akun (`OnInit`):** Wajib memverifikasi `AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING`. Jika akun bertipe *Netting*, EA menolak berjalan dan mencetak peringatan jelas.  
* **Efisiensi Komputasi M1/M5:** Handle indikator (`iATR`, `iADX`) dan cache zona ICT/SMC diperbarui secara efisien pada pembukaan bar baru (`NewBar`) dan dibersihkan pada `OnDeinit()` agar tidak membebani CPU.  
* **Stateless Recovery (Tahan Restart VPS):** EA merekonstruksi ulang jumlah layer, rata-rata harga (*breakeven*), zona aktif, status posisi hedge, serta melacak ulang puncak profit ekuitas berjalan dari `PositionsTotal()` dan `PositionGetTicket()` setiap tick.  
* **Chart Dashboard & Visualisasi Zona:** Menampilkan panel ringkas di sudut grafik (Status EA, Spread, Net Lot Buy/Sell, Status Hedge, Floating PnL, Status Trailing Profit & Floor aktif, Drawdown %) serta menggambar objek kotak zona ICT/SMC valid yang sedang aktif di chart.  
* **Rencana Pengujian (Backtest & Acceptance):**  
1. Uji *Strategy Tester* menggunakan mode **Every Tick Based on Real Ticks** minimal 2 tahun pada M1 dan M5, termasuk saat rilis berita volatil (NFP/FOMC).  
2. Simulasi putus koneksi dan restart terminal untuk memastikan tidak terjadi duplikasi order dan *Trailing Profit* tetap bekerja akurat.  
3. Verifikasi akurasi perhitungan `Profit + Swap + Commission` agar penutupan basket oleh *Basket TP* maupun *Trailing Equity Floor* selalu menghasilkan profit bersih sesuai parameter.