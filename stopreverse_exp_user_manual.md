# Panduan Pengguna Stop-Reverse Exp Trader (User Manual)

Dokumen ini menjelaskan cara kerja **Stop-Reverse Exp Trader** (`StopReverseExp.mq5`), varian eksperimen yang dikembangkan dari `StopReverseAutoTrader.mq5` dengan tujuh penyempurnaan utama: **Sinyal ke-4 Breakout Pola N (`N-BRK`)**, **Re-Entry Arah Sama Pasca-Profit**, **Jeda Sesi Setelah 3× Loss Siklus**, **Notifikasi Push Hardcode Drawdown `>= 20%` (Saran Penarikan 90%)**, **Trailing TP dari Multirule (BE Entri 2/3 & 1/3 + Hapus Pending Stop Order)**, serta **Laporan Statistik Bulanan Real-Time ke File `.txt`**.

---

## 1. Identitas Terpisah, Persiapan Akun, dan Dasbor Interaktif

Stop-Reverse Exp Trader berdiri sepenuhnya terpisah dari versi awal sehingga aman apabila dijalankan pada akun yang sama:

* **Magic Number:** `883401` (tag komentar broker `SX|R<id>|W<wave>|<role>`).
* **Penyimpanan State:** `SREX_Rules_<NomorAkun>.bin` (skema versi 8 yang tetap kompatibel membaca versi 3–7; menyimpan konfigurasi lengkap termasuk pilihan 4 sinyal, parameter detail BE Guard, penguncian bertahap Runner, Anti-Pingpong, Re-Entry, status siklus berjalan beserta nama sinyal pemicunya, mode re-entry, hitungan loss siklus, jeda sesi, patokan balance DD `20%`, serta rekor *Max Equity Drawdown* bulanan).
* **Pengaturan Bawaan Eksperimen:** Mode risiko bawaan menggunakan **`% RISK` senilai `0.50%` dari Balance** (untuk *compounding* otomatis sekaligus menjaga *Deposit Load* tetap aman di bawah batas margin saat `W2`), batas **`MAX LOSS` = `3` kali berturut-turut** (`1× → 3× → 9×`), **`RUNNER 1/3: NO TP` aktif (`ON`)** dengan **penguncian profit bertahap (`1,5× TP1 → +0,5× TP1`, lalu `2,5× TP1 → 1,0× TP1`)**, **`CONT: ON (SL > PROFIT)` aktif**, serta paket **Anti-Pingpong** (`ANTI-CHOP: ON`, `STOP BUF%: 15%`, `W1+ TPx: 0.80`). Seluruh notifikasi Push (`OPEN`, `TP`, dan `SL` saat mencapai Max Loss) selalu menyertakan **Simbol, Timeframe, serta jenis sinyal** pemicunya (`ENG`, `HAMMER`/`SHOOTING`, `STOCH`, `N-BRK`, `COMBO[...+STOCH+HA]`, `COMBO[N-BRK+HA]`, atau `RE-ENTRY(WIN)`).
* **Syarat Akun:** Wajib menggunakan akun MetaTrader 5 bertipe **Hedging** agar pembagian 2 entri (2/3 & 1/3) dan Stop Order kebalikan dapat berjalan terpisah.

Pada dasbor interaktif, **seluruh pengaturan strategi kini tersinkronisasi 1- banding-1 antara parameter `Inputs` EA dan UI Interaktif** — termasuk saklar master `ALL ACTIVE`/`ALL PAUSED` (menjeda sementara tanpa mereset siklus), tiga tombol Push Notifikasi UI (`[x] OPEN`, `[x] SL (MAX)`, `[x] TP (MONEY)` yang *default*-nya mengikuti `InpNotifOpen`/`InpNotifSL`/`InpNotifTP`), form pengaturan lengkap (termasuk **`BUY BOUND`** / **`SELL BOUND`** dengan *default* input `InpDefaultBuyBound` / `InpDefaultSellBound`, baris **`TICK FLOW`** dengan **`BST`**, baris baru **`BE/RUN`** untuk **`DCY`** *Decaying Target*, **`KILLSW:ON/OFF`**, **`LK1`/`LK2`** *Stepped Runner Lock*, dan **`RNx`** rasio RR Runner `1/3`, baris **`TRAIL TP`** dengan **`CYC LIM`** batas kekalahan siklus, baris **`PINGPONG`** dengan **`ADX`** & **`RAT`**, serta baris baru **`RE-ENTRY`** untuk **`RE: ON/OFF`**, **`SMART: ON/OFF`**, **`EMA EXT`**, dan **`RN CLR`**), serta kotak *Live Preview* (yang menampilkan **DD berjalan terhadap balance siklus profit terakhir**, statistik siklus bulan ini, serta nama file laporan bulanan). Klik manual tombol status baris dari `PAUSED` → `ACTIVE` membersihkan pending Stop Order milik rule tersebut serta mereset siklus, status re-entry, cooldown, dan jeda sesi kembali ke awal.

---

## 2. Pengertian "Siklus" dan Mode Re-Entry Arah Sama Pasca-Profit

Di dalam EA ini, **1 Siklus** adalah rangkaian transaksi mulai dari Entri Awal (Gelombang 0) hingga berakhir pada salah satu dari dua hasil:

* **Siklus Profit:** Entri Awal (W0) atau Entri Utama (2/3) pada gelombang mana pun (`W1..W3`) menutup profit di TP (atau penutupan profit oleh *Rejection Kill-Switch*). Risiko kembali ke `1×`, hitungan loss siklus direset ke `0`, dan balance saat itu dicatat sebagai patokan *Last Profit Cycle Balance*.
* **Siklus Loss:** Rangkaian kalah berturut-turut hingga menyentuh batas **`MAX LOSS`** (bawaan `3` entri/gelombang: `1× → 3× → 9×`). Risiko direset kembali ke `1×` dan hitungan **`Loss Siklus`** bertambah satu.

### Cara Kerja 4 Sinyal (`ANY` vs `COMBO + HA`) & Re-Entry Arah Sama Pasca-Profit

* **4 Pilihan Sinyal:** Hanya digunakan untuk membuka posisi pada **siklus pertama** (termasuk setelah reset manual `PAUSED` → `ACTIVE`), setelah siklus berakhir impas/BE, atau **setelah siklus terakhir berakhir rugi (Max Loss)**:
  * **Mode `ANY (OR)` (4 Sinyal Mandiri Tanpa Syarat HA):**
    1. **`ENG`:** Strong Engulfing Reversal.
    2. **`HMR/SS`:** Strong Hammer (BUY) / Shooting Star (SELL).
    3. **`STOCH`:** Stochastic murni (`%K < 20` berbelok naik untuk BUY / `%K > 80` berbelok turun untuk SELL; pada `M5` ke atas tetap wajib konfirmasi M1 Oversold/Overbought di 3 lilin terakhir).
    4. **`N-BRK` (Breakout Pola N):** Mendeteksi pola 3 kaki berbentuk **N naik (`↗ ↘ ↗`)** untuk BUY (impuls bullish `L0–H1`, diikuti **1–3 lilin koreksi bearish** dengan *Higher Low* mutlak `> L0` dan retracement `20%–80%`, lalu breakout bullish menutup di atas `H1`) serta **N terbalik (`↘ ↗ ↘`)** untuk SELL (cerminannya dengan *Lower High* mutlak `< H0` dan breakout bearish di bawah `L1`), dengan anchor SL seragam langsung dari harga entri (`Entry ± ATR%` / `RANGE` / `TARGET`).
  * **Mode `COMBO (AND)` (3 Paket Konfirmasi):**
    1. **`ENG + STOCH + HA`**: Strong Engulfing **AND** Stochastic (`%K < 20`/`> 80` berbelok, M5+ wajib konfirmasi M1 OB/OS) **AND** **HA Reversal** (ukuran total lilin HA lebih kecil dari lilin HA sebelumnya **ATAU** warna hijau untuk BUY / merah untuk SELL).
    2. **`HMR/SS + STOCH + HA`**: Strong Hammer / Shooting Star **AND** Stochastic (M5+ wajib konfirmasi M1 OB/OS) **AND** **HA Reversal** (`cur_ha_size < prev_ha_size` **ATAU** hijau/merah).
    3. **`N-BRK + HA`**: Breakout Pola N **AND** warna **HA searah** momentum breakout (**hijau** untuk BUY dan **merah** untuk SELL), tanpa syarat Stochastic.
    *(Sinyal `STOCH+HA` berdiri sendiri tidak dimasukkan ke dalam mode `COMBO`.)*
* **Siklus Lanjutan Pasca-Profit (`RE:BUY` / `RE:SELL` di tabel) & Baris `RE-ENTRY` di UI (`RE: ON/OFF`, `SMART: ON/OFF`, `EMA EXT`, `RN CLR`):** Jika `RE: ON` aktif (bawaan `InpEnableProfitReentry = true`), begitu siklus terakhir berakhir **profit**, siklus berikutnya **tidak lagi menunggu 4 sinyal di atas**, melainkan langsung menyiapkan entri baru (Gelombang 0, risiko 1×) dengan **arah yang sama** seperti posisi kemenangan terakhir. Jika Anda mengubahnya ke `RE: OFF`, maka setelah siklus profit EA kembali menunggu konfirmasi 4 sinyal normal. Jarak SL mengikuti mode aturan yang sama langsung dari harga entri (`Entry ± 100% ATR` TF Rule, `RANGE` pips, atau `TARGET`).
  * **Pengaman Cerdas *Re-Entry* (`SMART: ON/OFF`):** Agar tidak membuka entri di ujung tren yang sudah kelelahan atau datar, `RE-ENTRY(WIN)` otomatis memeriksa apakah harga masih searah `EMA(20)`, tenaga tren `ADX(14) >= ADX` (bawaan `20`), serta jarak dari `EMA(20)` belum *overextended* (`<= EMA EXT × ATR`, bawaan `2.0`). Bila tren melemah atau berbalik arah melawan `EMA(20)`, mode *Re-Entry* otomatis dinonaktifkan dan EA kembali menunggu konfirmasi 4 sinyal normal. Jika masih ada `1/3 Runner` dari siklus sebelumnya, `RE-ENTRY(WIN)` juga mensyaratkan harga sudah bergerak minimal `RN CLR × ATR` (bawaan `0.50`) melewati harga buka Runner agar risiko tidak bertumpuk di titik yang sama.
* **Pengecualian Entri Sisa (1/3) & Kepatuhan Syarat Lain:** Jika masih ada **Entri Sisa (1/3 / *Runner*)** dari siklus sebelumnya yang sedang berjalan, posisi 1/3 tersebut **tidak menjadi penghambat** pembukaan siklus lanjutan — yang dianggap sebagai penghambat siklus aktif hanya posisi utama (**Entri 2/3** atau W0). Meskipun demikian, siklus lanjutan tetap **wajib memenuhi syarat Continuation** (SL posisi terbuka yang tersisa harus sudah berada di zona profit & searah) serta seluruh gerbang lainnya: *Start Guard*, *Delay Mode*, *Price Bound*, filter **`TICK FLOW`** (jika ON), *Safety Guards* (`MIN SL/SPD`, `MAX SPD`), dan filter **`ANTI-CHOP`**.

### Paket Anti-Pingpong & Mengapa News Tetap Dipertahankan (`PINGPONG`)

Dorongan *news* yang besar dalam satu arah (*directional expansion*) justru menjadi salah satu sumber profit terbesar bagi sistem *Stop-Reverse* + `1/3 Runner No TP` — karena itu **EA ini sengaja tidak memblokir jam berita (*no news blackout*)**. Yang disaring hanyalah pergerakan bolak-balik palsu di dalam kotak sempit (*ping-pong*) melalui tiga kontrol pada baris **`PINGPONG`** di UI:

1. **`CHOP: ON / OFF` dengan `ADX` & `RAT` (`ADX(14) + Rasio ATR`):** Hanya menyaring pembukaan siklus baru (`W0` / `RE-ENTRY`) — tidak pernah memblokir Stop Order `W1`/`W2` yang sedang berjalan. Pembukaan siklus baru ditahan apabila **keduanya** terpenuhi: `ADX(14) < ADX` (bawaan `20`) **DAN** `ATR(14) < RAT × ATR(50)` (bawaan `0.85`).
2. **`STOP BUF%` (bawaan `15%` ATR, `0 = Off`):** Menambahkan jarak buffer di luar `SL` saat memasang Pending Stop Order `W1`/`W2` (`BUY STOP` dipasang di `SL + buffer`, `SELL STOP` di `SL - buffer`). Tujuannya agar sapuan ekor tipis (*liquidity sweep*) tidak langsung memicu `W1`, sementara pembalikan arah yang nyata (termasuk ledakan *news* satu arah) tetap tertangkap penuh.
3. **`W1+ TPx` (Quick-Exit TP, bawaan `0.80` × RR):** Khusus pada gelombang Martingale `W1` dan `W2`, target TP Entri Utama (2/3) dipasang **20% lebih dekat (`0.80 × RR`)** agar posisi pemulihan cepat keluar dari kotak ping-pong sebelum harga berbalik arah (`W1` tetap mencetak laba bersih `+0.60R` dan `W2` mencetak `+0.80R`, sambil membiarkan `1/3 Runner` tetap berjalan bebas menuju tren besar). Entri awal `W0` tetap memakai `1.0 × RR`.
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
  3. **SL Entri Sisa (1/3 / *Runner*) yang masih terbuka ikut dinaikkan ke titik Break-Even (`Harga Buka ± Spread`)** agar seluruh gelombang menjadi 100% bebas risiko begitu Stop Order pelindung dihapus (aturan `2,5× TP1 → SL ke harga TP1` untuk Entri 1/3 No TP tetap berjalan normal).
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
- **Tick Flow Logic (`InpTickFlowLogic` / tombol `TF: BST ALL` | `TF: BST ANY` | `TF: CLM ALL` | `TF: CLM ANY` di Tab `3. FILTERS`):**
  - `TF: BST ALL` (`TICK_FLOW_ALL`): Ketiga syarat **Burst/Spike** (*Bid/Ask Imbalance*, *Tick Volume Spike*, dan *Tick Speed*) harus terpenuhi **bersamaan** (`AND`).
  - `TF: BST ANY` (`TICK_FLOW_ANY`): Cukup **salah satu** syarat **Burst/Spike** terpenuhi (`OR`), selama jumlah tick minimum dalam window (`BST`) tercapai.
  - `TF: CLM ALL` (`TICK_FLOW_CALM_ALL`): Mode kebalikan (*Calm Before the Storm*) — ketiga syarat **Tenang** (`Imb <`, `Vol <`, `Spd <`) terpenuhi **bersamaan** (`AND`).
  - `TF: CLM ANY` (`TICK_FLOW_CALM_ANY`): Cukup **salah satu** syarat **Tenang** (`Imb <`, `Vol <`, atau `Spd <`) terpenuhi (`OR`).
  - *Catatan Eksperimen (`CALM` vs `Anti-Chop`):* Jika menguji mode `TF: CLM ALL` di market yang sangat sepi, filter **Anti-Chop (`CHOP: ON`)** dapat ikut memblokir entri karena kondisi `ADX < 20` dan `ATR(14) < 0.85 × ATR(50)`. Coba bandingkan hasil backtest dengan **`CHOP: ON`** maupun **`CHOP: OFF`** di Tab `4. PINGPONG & RE`.
- **Post-Max-Loss Cooldown Berbasis Bar (`InpMaxLossCooldownBars` / `MAXLOSS CD(b)`):** Menggantikan jeda menit tetap dengan jeda dalam satuan jumlah bar TF Rule (default `3` bar, `0 = Off`) setelah siklus menyentuh Max Loss.

## Glosarium Kode Order & Journal (`SX|R<n>|W<n>|<Role>`)
- **`SX`**: Identifier EA **StopReverseExp** (membedakan order dari EA lain atau manual).
- **`R1`, `R2`, `R3`, dst.**: Nomor **Rule** yang selalu disinkronkan dengan nomor urut baris di tabel UI (`1 [R1]`, `2 [R2]`, dst. dengan warna berbeda tiap baris). Posisi lama dari urutan sebelumnya tetap dikenali otomatis oleh EA melalui tiket posisi (`wave_pos_tickets[]`).
- **`W0`, `W1`, `W2`, dst.**: Nomor **Wave** dalam satu siklus:
  - `W0` = Entri awal siklus (dari sinyal atau *Profit Re-Entry*).
  - `W1`, `W2`, dst. = Entri *Stop Reverse* (Martingale pembalik arah setelah wave sebelumnya kena SL).
- **`P1` / `PRIMARY`**: Bagian entri utama (`2/3` risk jika Split = 2, atau `100%` jika Split = 1) dengan target TP sesuai RR (atau `MartPrimaryRR` pada `W1+`).
  - `P1[CONT]` = Entri utama dari **Continuation** (saat posisi aktif sudah *Breakeven*).
  - `P1[RE]` = Entri utama dari **Profit Re-Entry** (siklus lanjutan searah setelah siklus sebelumnya profit di TP).
- **`P2` / `RUN` / `RUNNER`**: Bagian entri sisa (`1/3` risk saat Split = 2) dengan target `2x RR` atau `No TP`.
- **`CONT`**: Entri **Continuation** searah saat posisi aktif sudah *Breakeven* (SL di area profit).
- **`RE`**: Entri **Profit Re-Entry** (siklus lanjutan searah setelah siklus sebelumnya berakhir profit di TP).
