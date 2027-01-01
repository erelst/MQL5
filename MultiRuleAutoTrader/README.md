# MultiRule Auto Trader (EA 2) - Multi-Rule Realtime Reversal Engine

Dari **satu chart**, jalankan banyak aturan reversal: beda simbol, beda timeframe, beda lot dan RR, dengan entri yang **valid hanya saat syarat realtime terpenuhi** (bukan sinyal yang sudah basi). Termasuk Multi-TP, Partial Close, filter harga, Start Guard, dan trailing EWMA yang mengunci profit tanpa Anda refresh terminal.

**Panduan lengkap:** [`../multirule_user_manual.md`](../multirule_user_manual.md). **Daftar fitur:** [`MultiRuleFeature.md`](MultiRuleFeature.md). Ringkasan fitur teknis di bawah.

---

## Fitur Utama

### 1. Multi-Rule Auto Trader List (Kombinasi Bebas Tanpa Batas)
Berbeda dengan EA konvensional yang hanya memiliki satu pasang pengaturan, MultiRule Auto Trader memungkinkan Anda menambahkan **banyak aturan (*rules*) independen** langsung di chart:
- **Aturan Berbeda per Simbol**: Pasang strategi di EURUSD, GBPUSD, XAUUSD, dsb. dalam satu EA.
- **Kombinasi Skenario pada Simbol yang Sama**:
  - *Skenario A*: Buy EURUSD dengan lot kecil (0.01) saat harga murah `< 1.0820` (RR 1:2.0).
  - *Skenario B*: Sell EURUSD dengan lot besar (0.05) saat harga jenuh `> 1.0950` (RR 1:3.0).
- **Tabel Daftar Aturan**: Menampilkan simbol, arah, kombinasi sinyal `[ENG] [HMR/SS] [ST+HA] [OR/AND]`, lot/risk %, rasio RR, timeframe, Max Orders, filter harga, status trailing EWMA, status aktif (`ACTIVE` / `PAUSED`), serta tombol **`EDIT`** dan **`DEL`**.
- **Mode Edit Cepat & Persistent Form**: Mengklik `EDIT` memuat nilai rule ke form atas. Setelah menekan Add/Update, form **tidak ter-reset** sehingga memudahkan input beruntun. Tombol **`DEFAULT`** disediakan untuk mengembalikan form ke setelan awal.

---

### 2. Multi-Sinyal Reversal & Combo Mode (OR vs AND)

Tersedia 3 kelompok sinyal pembalikan arah yang dapat dipilih secara fleksibel:
1. **`[ENG]` Strong Engulfing Reversal**: Lilin pembalik menembus dan menutupi lilin sebelumnya dengan body yang lebih dominan.
2. **`[HMR/SS]` Strong Hammer & Shooting Star Reversal**: Menggunakan tolok ukur proporsi terhadap rentang total lilin (`High - Low`) agar kebal terhadap jebakan Doji maupun badan pantulan yang membesar. Pola Hammer (BUY) mensyaratkan ekor bawah minimal 55% rentang total, ekor atas maksimal 15%, badan lilin maksimal 25% apabila tertutup bearish (bebas membesar apabila bullish), serta menembus Low lilin sebelumnya, dengan SL di Low $- (50\% \text{ ATR})$. Secara simetris, Shooting Star (SELL) mensyaratkan ekor atas minimal 55% rentang total, ekor bawah maksimal 15%, badan maksimal 25% apabila tertutup bullish, serta menembus High lilin sebelumnya, dengan SL di High $+ (50\% \text{ ATR}) + \text{Spread}$.
3. **`[ST+HA]` Stochastic + Heikin Ashi Momentum Reversal**: Pada sinyal BUY, garis `%K` berada di bawah 20 dan berbelok naik (`cur_k > prev_k`, atau khusus di TF M1 diperluas memakai operator `||` terhadap 2 lilin sebelumnya `cur_k > prev_k || cur_k > prev2_k`) yang didukung lilin Heikin Ashi mengecil atau berwarna hijau. Pada sinyal SELL, `%K` berada di atas 80 dan berbelok turun (`cur_k < prev_k`, atau khusus M1 `cur_k < prev_k || cur_k < prev2_k`) dengan Heikin Ashi mengecil atau berwarna merah. Khusus sinyal di TF M5 ke atas, Stochastic M1 wajib menyentuh area oversold/overbought dalam rentang lilin berjalan hingga 2 lilin M1 sebelumnya.

**Mode Sinyal:**
- **ANY (OR) - Default:** Cukup salah satu dari sinyal yang dicentang valid untuk memicu eksekusi order.
- **COMBO (Konfirmasi Ganda Wajib & STOCH+HA):** Sinyal candlestick wajib terverifikasi ganda oleh momentum jenuh Stochastic + Heikin Ashi. Pilihan otomatis disederhanakan menjadi 2 paket:
  1. `[x] ENG & STOCH+HA`
  2. `[x] HAMMER & STOCH+HA` (Buy) / `[x] SHOOTING & STOCH+HA` (Sell) / `[x] HMR/SS & STOCH+HA` (Both)
  - **Mendukung Keduanya Aktif:** Jika kedua paket dicentang, EA siap menerima paket mana saja yang lebih dulu terpicu valid (mirip fleksibilitas mode ANY, namun dengan proteksi ketat konfirmasi ganda STOCH+HA pada setiap sinyal). Pada arah `BOTH`, paket kedua otomatis mengecek `HAMMER` saat mengevaluasi Buy dan `SHOOTING` saat mengevaluasi Sell.

---

### 3. Flexible Price Bounds & Grace Period (Toleransi 1.5x TF)

**BDx2:** 2× keluar bound searah lalu masuk lagi; entri ikut `DELAY MODE` (TF CLOSE atau % TF, 0% = awal lilin); ANY = close biasa, COMBO = close Heikin Ashi (`BDx2+HA`), tanpa STOCH.

**GRID:** mode sinyal ketiga (ANY → COMBO → GRID). Panduan pengguna: [`multirule_user_manual.md`](../multirule_user_manual.md) **§8** (terpisah dari reversal §3–§7). Rujukan perilaku: [`ThrustGrid_EA/PRD.md`](../ThrustGrid_EA/PRD.md), [`ThrustGrid_EA/Intensi.md`](../ThrustGrid_EA/Intensi.md); mesin GRID (thrust stub + basket exit + layer) **seluruhnya di** `MultiRuleAutoTrader.mq5` — compile EA **tanpa** salin `Include/ThrustGrid/`.

**Detected re-attach:** penanda child dihitung ulang dengan ATR terbaru hanya digeser bila jaraknya lebih jauh dari bound; child ikut parent terbaru; dilewati selama masih di dalam bound atau toleransi 1,5× TF. **EDIT** juga tidak mereset state bound/hitungan BDx2 selama harga masih di dalam bound atau toleransi 1,5× TF. Komentar penanda `DET/` jika TP target dari pending; child SL:TP di tabel = harga target.

**SL-REV (rantai stop kebalikan):** toggle per rule di tab SIGNAL; lot ×1,5; akhir siklus (TP, ≥1R, flat, SL BE/profit, orphan reattach) hapus `REV`. Detail **§7.5** di user manual.


- **Filter Harga Fleksibel (`<`, `>`, `<=`, `>=`, Rentang `Min-Max`)**:
  - Mendukung operator pembanding langsung (cth: `< 1.0850`, `<= 1.0820`, `>= 1.0910`, `> 1.0900`).
  - Mendukung format rentang harga bolak-balik (cth: `4040-4078` sama dengan `4078-4040`).
- **Grace Period (1.5x Timeframe):**
  - Jika harga sempat keluar dari area bound, order **masih diperbolehkan** selama durasi $1.5\times$ TF belum habis.
  - Syarat mutlak: Harga **harus sudah pernah masuk** ke dalam area bound terlebih dahulu agar timer toleransi ini aktif.
  - Jika harga kembali masuk ke dalam area, timer toleransi di-reset ke awal.

---

### 4. Entry Delay: Persentase Umur Lilin (`% TF Progress`) vs `TF Close`

- **Mode `% TF Progress` (Default 30%):** Lilin harus sudah berjalan minimal $N\%$ dari total durasinya untuk memfilter noise di awal candle baru. Jika sinyal terdeteksi saat umur lilin sudah melewati batas ini, sinyal langsung dieksekusi seketika.
- **Mode `TF Close`:** Sinyal divalidasi pada lilin yang baru saja tertutup (bar index 1).

---

### 5. Arsitektur Trailing EWMA True Range (BE, TP Extend, SL Lock)

Menggantikan ATR lambat dengan rasio volatilitas *Relative Volatility* ($\text{RelVol} = \text{CurrTR} / \text{EWMA\_TR}$):

#### Matriks Solusi Perbaikan Logika Trail BE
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
| **9. Keterlambatan Lock saat Spike di TF Besar (H1/H4)** | Ditambahkan *Massive Gain Fast-Lock Override* (`gain >= 2x req_gain`) membypass syarat candle close | Kunci BE instan pada lonjakan masif $\ge 3\times$ TR |
| **10. Duplikasi Notifikasi & Re-Attach / TF Switch ("Sudah Ya Sudah")** | Guardrail status live broker: jika SL posisi sudah di level BE atau profit (`SL >= Open` Buy, `SL <= Open` Sell), evaluasi BE otomatis di-bypass permanen | `RegisterPositionTracking` & `ProcessAutoTrailSLTP` |
| **11. Pergeseran Manual SL ke Zona Rugi & Jeda 15 Detik** | Jika trader menarik manual SL kembali ke area rugi/non-profit, `be_applied` di-reset menjadi `false` dengan cooldown 15 detik agar EA tidak melawan tangan trader | `ProcessAutoTrailSLTP` (`manual_disarm_time`) |

1. **Dua Tipe Trail BE (Pengamanan Modal Mandiri):**
   * **`TRAIL_BE_PROXIMITY` (`BE: PROX` - Default):** Mengunci SL ke Break-Even (`Open ± Spread`) saat sisa jarak menuju target TP $\le \text{BE\%}$ (default 20%) dan posisi sudah menempuh $\ge (100 - \text{BE})\%$ profit dari target awal.
     * *Smart Fallback:* Jika posisi dibuka tanpa TP (`TP = 0` / manual set nanti), sistem secara otomatis mengalihkan acuan target ke jarak SL awal atau $1.5\times$ snapshot EWMA TR, sehingga posisi tetap terlindungi tanpa macet.
   * **`TRAIL_BE_PROFIT` (`BE: PROF`):** Mengunci SL ke Break-Even saat profit berjalan $\ge \text{Multiplier} \times \text{Snapshot EWMA TR}$.
     * *Entry EWMA TR Snapshot (`initial_ewma_tr`):* Nilai volatilitas dibekukan saat posisi dibuka untuk mengeliminasi fenomena *moving goalpost* (ambang batas kabur menjauh akibat lonjakan lilin berita).
     * *Filter Unbroken Profit Leg (`MathMax(snapshot, curr_tr)` & `leg_bars >= 2`):* Mencegah BE terpicu terlalu dekat atau prematur jika entri dilakukan di pasar sepi yang kemudian meledak menjadi tren besar. Ambang jarak profit pemicu BE otomatis membesar mengikuti lilin dorongan terbesar (`curr_tr`) dan hanya boleh mengunci SL setelah minimal 1 lilin utuh ditutup di zona profit (`leg_bars >= 2`).
     * *Massive Gain Fast-Lock Override:* Jika harga melonjak masif $\ge 2\times$ target profit ($\ge 3.0\times$ TR), level BE langsung dikunci seketika tanpa harus menunggu candle tertutup (`leg_bars >= 2`), mencegah hilangnya keuntungan besar saat spike cepat di timeframe tinggi (H1/H4).
     * *Overshoot Protection:* Target profit dibatasi maksimal $\le 75\%$ dari target TP pada strategi scalping/TP pendek agar level BE tidak terlampaui sebelum TP tersentuh.
     * *Pengaturan Dinamis di UI:* Mode dapat di-toggle langsung via tombol `BE: PROX` / `BE: PROF` di Row F panel UI, dengan input dinamis (`BE%:` untuk persentase atau `xTR:` untuk pengali volatilitas).
2. **Trail TP Extension (Perpanjangan Target Selektif):** Wajib memenuhi syarat progres target ($\le \text{EXT DIST\%}$) **DAN** terjadi lonjakan volatilitas nyata ($\text{RelVol} \ge \text{RELVOL THR}$).
3. **Arsitektur Trailing Bertingkat & Batu Loncatan 50% (Halfway Stepping Stone):**
   Sebelum terjadi perpanjangan target, Stop Loss bekerja murni menjaga modal di titik Break Even impas (`Open ± Spread`). Apabila pergerakan harga tidak disertai lonjakan volatilitas yang memenuhi syarat ekstensi, posisi tetap terlindungi penuh di titik impas tanpa risiko kerugian modal.

   Begitu pemicu perpanjangan target terpenuhi saat sisa jarak menuju Take Profit mencapai batas toleransi 20% (harga telah menempuh sekitar 80% dari target awal), sistem tidak memindahkan Stop Loss secara serampangan ke target Take Profit lama karena level tersebut secara faktual belum dilewati oleh harga pasar berjalan. Sebagai gantinya, sistem menerapkan mekanisme Batu Loncatan 50% dengan memindahkan Stop Loss ke titik tengah antara harga pembukaan posisi terhadap target Take Profit awal. Penyesuaian ini secara instan mengunci setengah dari total proyeksi keuntungan target pertama, sekaligus menyisakan ruang gerak aman selebar 30% dari harga aktif agar fluktuasi ekor candle tidak memicu penutupan posisi sebelum waktunya.

4. **Post-Extend Triple Defense (Guaranteed Floor, Decaying Target, & Rejection Kill-Switch):**
   Untuk mengeliminasi kekhawatiran klasik di mana Take Profit di-extend tetapi harga mendadak berbalik arah hingga menyentuh Break-Even padahal target awal sebenarnya sudah tercapai, sistem menyematkan tiga lapis pertahanan aktif pasca-ekstensi:

   * **Guaranteed Floor (Penguncian Responsif Level Target Lama):** Begitu harga pasar menyentuh level Take Profit lama, Stop Loss langsung dinaikkan ke Sub-Floor berjarak sedikit spread agar tidak tersenggol. Saat harga menembus batas penetrasi aman, Stop Loss dikunci penuh 100% tepat di level Take Profit lama. Hal ini memastikan keuntungan minimal setara target awal terkunci permanen dan mustahil turun ke Break-Even.
   * **Decaying Target (Target Menjemput Bola):** Jika harga terhenti atau bergerak mendatar selama batas toleransi lilin (`InpExtendDecayBars`, default 4 candle) tanpa menyentuh Take Profit baru, target secara bertahap meluruh turun mendekati harga pasar aktif dengan batas bawah mutlak setinggi target lama ditambah spread. Posisi dipanen di keuntungan ekstra tanpa menunggu reversal.
   * **Rejection Kill-Switch (Eksekusi Tutup Instan Ekor Penolakan):** Jika pada lilin yang baru ditutup (Bar 1) terbentuk ekor penolakan (*rejection wick*) dominan berukuran minimal 0.5x True Range dan dua kali lipat badan lilin melawan posisi, EA seketika melakukan *market close* untuk mengamankan keuntungan di puncak sebelum penurunan menyentuh Stop Loss.

5. **Terminologi Kunci Trailing:**
   * **Unbroken Profit Leg (Continuous Impulse Leg):** Rangkaian candle berturut-turut tanpa putus (maksimal 4 bar ke belakang) yang ditutup di zona profit terhadap harga open. Digunakan khusus oleh mesin **TP Extend** untuk mengukur besaran impuls volatilitas riil (`curr_tr`).
   * **Reset-on-Breach Lookback (Streak Reset):** Begitu harga mengalami retracement hingga candle ditutup di area impas (breakeven) atau rugi, rantai candle profit langsung terputus dan True Range di-reset ulang dari candle aktif (shift 0).
6. **Multi TP Independen:** Setiap tiket posisi hasil pembagian Multi TP dipantau trailing-nya secara independen, difokuskan dari tingkat TP terdekat.
7. **Toleransi Modifikasi Manual:** Jika SL atau TP digeser manual di chart:
   - *SL Manual ke Arah Profit:* EA menerapkan proteksi satu arah (tidak akan memundurkan SL jika posisi SL manual sudah lebih baik/profit dari titik BE).
   - *SL Manual Ditarik ke Zona Rugi (Disarm & 15s Grace Period):* Jika trader sengaja menarik SL kembali ke area risiko/rugi (misal untuk memberikan ruang nafas saat volatilitas mendadak), engine mendeteksi transisi tersebut, me-reset `be_applied = false`, dan mengaktifkan masa jeda 15 detik (`manual_disarm_time`). Selama 15 detik ini EA tidak akan memodifikasi SL trader, dan setelah jeda berlalu engine siap mengunci kembali ke BE jika kondisi profit/proximity terpenuhi lagi.
   - *TP Manual:* Jarak proximity dan pemicu extend otomatis mengikuti level TP baru hasil modifikasi pengguna secara live.
8. **Resolusi Tiket Posisi & Auto-Adopt Posisi EA:**
   - *Resolusi Tiket MT5:* Mengatasi perbedaan nomor Order Ticket vs Position Ticket di MT5 (Hedging/Market Execution) menggunakan resolver bertingkat (`order_ticket` -> `DEAL_POSITION_ID` -> active position scan) agar tiket posisi selalu valid dikawal.
   - *Auto-Adopt Posisi Berjalan:* Jika EA ter-reload atau MT5 restart, sistem secara otomatis mengadopsi kembali posisi aktif yang ber-Magic Number EA (`InpMagicNumber`) agar pengawalan Trail BE dan TP Extend tidak terputus. Order manual (`Magic == 0`) maupun order dari EA lain 100% diabaikan dan tidak disentuh.

---

### 6. Mode Continuation vs Sequential Entry (Independensi Simbol)

- **Mode Sequential (`CONT: OFF` - Default):** Rule tidak akan membuka posisi baru jika masih ada posisi aktif pada simbol tersebut.
- **Mode Continuation (`CONT: ON`):** Memperbolehkan penambahan posisi baru searah (*scaling-in*) meskipun ada posisi terbuka yang sedang berjalan.
  - **Interaksi Antar-Rule pada Simbol Sama:** Jika Rule A telah membuka posisi BUY, Rule B pada simbol yang sama **bisa membuka order** selama sinyalnya juga BUY dan `continuation_mode` Rule B bernilai `ON`. Namun jika Rule B mendeteksi SELL, order diblokir otomatis untuk mencegah hedging berlawanan arah.
  - **Independensi Mutlak Lintas Simbol:** Pengecekan posisi aktif dihitung strictly **per-simbol**. Posisi terbuka di `BTCUSD` tidak pernah memblokir rule di `ETHUSD` atau pasangan simbol lainnya, baik mode continuation di rule tersebut bernilai ON maupun OFF.

---

### 7. Tata Letak Form UI, Box Preview Terkategori, & Notifikasi Terperinci

1. **Ergonomi UI Form (Row C: Stop Loss & Row D: Take Profit):**
   - Mengikuti kaidah manajemen risiko profesional (*Risk First, Target Second*): batasi proteksi risiko Stop Loss terlebih dahulu di baris atas, baru tentukan proyeksi target Take Profit di baris bawahnya.
   - **Row C (Atas):** Kontrol `SL MODE` (`SL: ATR%`, `SL: RANGE`, `SL: TARGET`), field input dinamis, dan label petunjuk engine.
   - **Row D (Bawah):** Kontrol `TP MODE` (`TP: RR` atau `TP: TARGET`), field input RR/Target, pilihan Timeframe (`TF`), tombol fallback `[M1: ON]`, serta batas maksimal order (`MAX:`).

2. **Refaktor Visual Preview Terminal Box (4 Blok Terstruktur & Teks Bold):**
   - Ukuran fisik box tetap proporsional dan presisi tanpa membebani canvas chart (~464px x 290px).
   - Seluruh label teks ditingkatkan menjadi **Bold (8pt)** dengan palet warna neon kontras tinggi (Cyan, Gold, Bull-Green, Bear-Red).
   - Disusun ke dalam 4 blok informasi yang terpisah secara tegas:
     - `[1] TARGET & EKSEKUSI`: Simbol, TF, Arah transaksi, Rule ID, Lot mode, Multi-TP, Entry Multiplier, dan Mode Sinyal.
     - `[2] PROTEKSI SL & TP`: Stop Loss ditampilkan di atas Take Profit (konsisten dengan baris form).
     - `[3] SINYAL & FILTER`: Daftar sinyal aktif yang terpilih beserta status filter.
     - `[4] AUTO TRAIL ENGINE`: Status aktif mesin, detail pemicu BE (Proximity / Profit), ambang TP Extend, dan penguncian SL Lock.

3. **Notifikasi Push Cerdas & Label Tier Posisi (Anti-Spam Multi-TP):**
   - **Alasan Spesifik Pemicu (`Reason: ...`):** Setiap alert dan push notification smartphone kini memuat penyebab teknis tindakan eksekusi:
     - *Trail BE (Proximity):* `Reason: Proximity (Sisa TP 18% <= 20%)` atau `Reason: TP=0 Fallback`
     - *Trail BE (Profit):* `Reason: Profit Filter (Gain 24.5p >= 22.0p | Leg: 2)` atau `Reason: Fast-Lock Surge`
     - *Trail TP Extend:* `Reason: Vol Spike (RelVol 1.85x >= 1.25x) | Sisa TP 15% <= 20%`
     - *Trail SL Lock:* `Reason: In Zone (Cycle 1) -> SL Dikunci ke Prev TP (1.08900)`
   - **Identifikasi Tier Order (`Tier X/Y`):** Untuk transaksi Multi-TP (misal 2 atau 3 split target), notifikasi menyertakan label urutan target seperti `(BUY Tier 1/2)` dan `(BUY Tier 2/2)`, sehingga trader langsung mengetahui posisi mana yang tergeser tanpa membingungkan.

4. **Order Comment Broker Adaptif (Maks 31 Karakter) & Notifikasi Entri Terperinci:**
   - **Komentar Broker MT5:** Menggantikan format lama yang statis dan redundan (`MultiRule Buy #1 (RR 1:2.0)`) dengan format ringkas adaptif:
     - `R1 ENG SL:ATR(30p) TP:2.0(60p)` (Standard RR)
     - `R1 ENG T1/2 SL:30p TP:1.0(30p)` (Multi-TP Tier 1)
     - `R1 ENG T2/2 SL:30p TP:2.0(60p)` (Multi-TP Tier 2)
     - `R2 HMR SL:15p TP:TGT(45p)` (TP Target Mode)
     - `R3 STOCH SL:ATR(25p) NoTP` (Tanpa TP / Manual)
     - Diproteksi sistem bertingkat 4 level pemadatan otomatis agar **tidak pernah melebihi 31 karakter** batas broker.
   - **Notifikasi Entri Multi-Channel (Push Notif, Pop-up MT5, Tab Experts):**
     - Menampilkan rincian lengkap proteksi Stop Loss dan Take Profit beserta jarak pips dan nomor tiket posisi. Apabila volume lot dipotong karena keterbatasan margin bebas akun (*Max Affordable Margin*), baris entri otomatis menyertakan label pembeda `[Max Margin | Req: X.XX]`:
       ```text
       [BUY] EURUSD M5 | R1 [ENG] (BUY Tier 1/2)
       Entry: 1.05200 | Lot: 0.05 [Max Margin | Req: 0.15] | Ticket: #12345678
       SL: ATR [1.04900 / 30.0 pips]
       TP: RR 2.0 [1.05800 / 60.0 pips]
       Signal bar: 2026.11.30 09:00
       ```

---

## Parameter Input Dasar

| Parameter | Default | Keterangan |
|---|---|---|
| `InpTradeDirection` | `Buy and Sell` | Default arah order saat menambah rule baru |
| `InpRiskRewardRatio` | `2.0` | Default rasio Risk to Reward (1:RR) |
| `InpMaxOrders` | `1` | Maksimal siklus entri (1 = 1x open lalu paused, 0 = Unlimited) |
| `InpEntryMultiplier` | `1` | Jumlah posisi yang dibuka serentak per sinyal |
| `InpMultiTP` | `1` | Jumlah tingkat Take Profit bertingkat (1 = single TP) |
| `InpDelayTFPct` | `30` | Delay progres umur lilin (% TF Progress, 0..99) |
| `InpDelayIsTfClose` | `false` | Mode delay: `false` = % TF Progress, `true` = TF Close |
| `InpDefaultSigEng` | `true` | Default aktifkan Strong Engulfing Reversal |
| `InpDefaultSigHmrSS` | `true` | Default aktifkan Strong Hammer / Shooting Star |
| `InpDefaultSigStochHA` | `true` | Default aktifkan Stochastic + Heikin Ashi |
| `InpDefaultSigMode` | `SIGNAL_MODE_ANY` | Default mode sinyal: `ANY`, `COMBO`, atau `GRID` |
| `InpGridMaxLayers` | `8` | Max layer per siklus basket (rule GRID) |
| `InpGridLotMult` | `1.40` | Pengali lot tiap layer |
| `InpGridStepAtrMult` | `1.00` | Jarak grid = ATR(14) × mult |
| `InpGridBasketTpMoney` | `15` | Target tutup basket (mata uang akun) |
| `InpGridCutReversal` | `55` | Skor reversal: tutup basket kolektif |
| `InpGridBlockLayer` | `45` | Skor reversal: blok layer baru |
| `InpEnableTrail` | `true` | Default aktifkan Trailing Engine EWMA TR |
| `InpTrailBEMode` | `TRAIL_BE_PROXIMITY` | Mode Trail BE: Proximity TP atau Running Profit |
| `InpTrailBERemDistPct` | `0.20` | Ambang sisa jarak TP untuk memicu BE (0.20 = 20%) |
| `InpTrailExtRemDistPct` | `0.20` | Ambang sisa jarak TP untuk memicu TP Extension (0.20 = 20%) |
| `InpRelVolThreshold` | `1.25` | Ambang batas lonjakan volatilitas untuk TP Extend ($\ge 1.25\times$) |
| `InpMaxDistATR` | `1.10` | Jarak kedekatan ke TP untuk pemicu trailing (satuan EWMA TR) |
| `InpExtendFactor` | `0.70` | Faktor pengali perpanjangan TP |
| `InpMaxExtendATR` | `1.80` | Batas maksimal ekstensi TP (satuan ATR) |
| `InpLotMode` | `LOT_RISK_PCT` | Mode lot: `LOT_FIXED` atau `LOT_RISK_PCT` |
| `InpFixedLot` | `0.01` | Ukuran lot jika mode Fixed Lot |
| `InpRiskPercent` | `1.0` | Risiko % saldo jika mode Risk Percentage |
| `InpTimeframe` | `PERIOD_M5` | Default timeframe deteksi sinyal pembalikan |
| `InpATRPeriod` | `14` | Periode ATR untuk kalkulasi buffer SL |
| `InpEnablePushAlerts` | `true` | Kirim notifikasi push ke aplikasi MT5 mobile di HP |
| `InpEnableSoundAlerts` | `true` | Bunyikan suara / pop-up alert di terminal MT5 |
| `InpMagicNumber` | `882201` | ID unik transaksi EA |
| `InpSlippage` | `10` | Toleransi slippage (Points) |

---

## Preview Visual Dashboard
Buka file `MultiRuleAutoTrader_preview.html` di browser Anda untuk melihat simulasi visual cyberpunk neon hitam pekat dengan form berukuran longgar (540px), pemilih sinyal dinamis, dan pemantauan trailing EWMA TR.


## Changelog ringkas

### v19 (2025-12)
- Persist **`detected_bound_anchor`** (gate bound terpisah dari anchor adopt/handoff).
- **Drag TP penanda** → `DetectedApplyBoundsFromMarkerTp` + refresh komentar (`ORDER_UPDATE`).
- **Drag SL posisi** (entri EA / fill REV) → `SlReverseOnPositionUpdate` pindahkan pending REV + jarak rantai terakhir.
- Fix adopt multi-parent: `user_tp` sebelum delete; `DET/` tidak dari TP penanda EA.

### v19.1 / SL-REV cleanup (2025-12)
- **Selesai chain:** TP, net ≥1R, flat, SL di BE/profit, geser SL ke BE/profit → hapus semua `REV`.
- **Orphan:** setelah reattach, `REV` tanpa posisi `R#` dibersihkan.
- Geser SL di zona risiko tetap memindahkan pending `REV` (§7.5 manual).

### v20 (2026-01)
- **DET pre-close:** lead menit sebelum tutup sesi simbol → hapus penanda + child Detected idle (§9.8 manual).

### v18 (2025-12)
- Persist form **BDx2** (`sig_bound`), **SL-REV** per rule, **detected_trade_tp_target**.
- SL-REV: jarak SL/TP entri disimpan; lot berlipat 1,5; 0,01→0,02; bersihkan pending saat TP atau net ≥1R; margin pasca-SL; halt jika user hapus pending REV.
- Komentar penanda **`DET/`** bila ada TP target; list child TP = harga.
- Form **RISK MODE**, lot tidak reset setelah Add rule.

### v17
- SL-REV toggle UI tab SIGNAL, child Detected ikut parent.

### v16 (2025-12)
- State v16, push toggles, TRAIL BE/SLTP/REJ, CONT NoBE, SL DYN, Detected TP Target.

### Input SL-REV (EA properties)
| Input | Default | Keterangan |
|-------|---------|------------|
| `InpSlReverseStopOn` | `true` | Default ON rule baru |
| `InpSlReverseRiskMult` | `1.5` | Pengali lot tiap kaki reverse |
