# Trade Manager & Reversal Radar (MQL5)

TradeManagerReversalRadar adalah solusi Expert Advisor terpadu untuk MetaTrader 5 yang menggabungkan manajemen transaksi multi-simbol secara menyeluruh dengan radar pemindai pembalikan arah pasar (*multi-signal reversal radar*) berbasis tick real-time. Dirancang dengan filosofi kehati-hatian *Risk First, Target Second*, perangkat ini memberikan kendali penuh kepada trader untuk mengelola risiko posisi aktif secara massal, mengamankan profit mengambang secara adaptif, serta memantau peluang reversal berkualitas tinggi di seluruh pasar forex, komoditas, maupun indeks tanpa membebani kinerja terminal.

---

## 1. Arsitektur Multi-Symbol Order Manager

Order Manager pada tab utama bertindak sebagai pusat komando portofolio yang membaca seluruh posisi terbuka dan pending order di akun trading Anda. Setiap posisi dipetakan secara terperinci mencakup simbol instrumen, jenis transaksi, volume lot, harga pembukaan, level Stop Loss, level Take Profit, serta status pengamanan risiko terkini.

### Universal Manual Adoption (Auto-Adopt Universal)

Sistem mengusung arsitektur adopsi universal di mana seluruh posisi manual yang dibuka oleh trader akan langsung dikenali dan dimasukkan ke dalam daftar pemantauan trailing secara otomatis. Adopsi ini bersifat inklusif tanpa syarat diskriminatif: posisi yang dipasang dengan Take Profit maupun posisi tanpa Take Profit (dibiarkan terbuka bebas), posisi yang dieksekusi sebelum EA dipasang ke chart maupun setelah EA berjalan, serta transaksi yang dimasukkan dari aplikasi mobile MetaTrader dengan komentar bawaan broker tetap diadopsi dengan sempurna.

Satu-satunya pengecualian yang diberlakukan secara ketat adalah posisi yang memiliki Magic Number milik `MultiRuleAutoTrader` (882201) atau membawa label komentar `AT TRAIL`. Pengecualian protektif ini memastikan bahwa transaksi otomatis yang sedang dikawal oleh rule algoritmik independen tidak akan mengalami benturan modifikasi ganda (*cross-EA race condition*) dengan TradeManager.

### Dual Engine Break-Even: Proximity (`BE: PROX`) vs Profit Multiplier (`BE: PROF`)

Untuk memberikan fleksibilitas taktis dalam mengunci titik impas, sistem menyediakan dua mode evaluasi Break-Even yang dapat diganti secara instan melalui tombol saklar dinamis di panel Action Deck:

Dalam mode Proximity (`BE: PROX`), evaluasi didasarkan pada sisa jarak harga menuju target Take Profit. Begitu harga bergerak maju hingga sisa jarak menuju TP berada di bawah ambang batas yang ditentukan (misalnya tersisa 30% atau 20% dari jarak target awal), Stop Loss akan langsung dimajukan ke level impas. Mode ini ideal untuk transaksi yang memiliki target Take Profit terukur.

Dalam mode Profit Multiplier (`BE: PROF`), evaluasi beralih mengukur perolehan laba berjalan terhadap volatilitas pasar riil menggunakan kelipatan EWMA True Range (misalnya keuntungan berjalan telah melampaui 1.5x TR atau 2.0x TR). Mode ini memberikan perlindungan optimal bagi posisi yang tidak memasang Take Profit sejak awal, di mana ambang target impas ditentukan secara obyektif berdasarkan dinamika volatilitas instrumen yang bersangkutan.

Untuk menjaga stabilitas evaluasi trailing pada transaksi tanpa TP, sistem mengambil snapshot volatilitas instrumen (`initial_ewma_tr`) saat posisi pertama kali diadopsi. Dengan demikian, fluktuasi volatilitas sesaat di tengah pergerakan tren tidak akan mengaburkan tolok ukur penguncian keuntungan awal.

Kotak input nilai pada Action Deck dirancang adaptif secara otomatis: saat mode `BE: PROX` aktif, label input berubah menjadi `BE%:` dengan nilai persentase jarak, sedangkan saat mode `BE: PROF` aktif, label input berubah menjadi `xTR:` dengan nilai pengali volatilitas.

### Desain Antarmuka Adaptif Split Row 50:50 pada Offset Mode

Pada panel sebelah kiri (*Box A*), trader dapat menentukan bagaimana Stop Loss diletakkan saat pemicu tercapai. Tersedia empat pilihan offset: Auto Spread (harga open disesuaikan spread terkini), Exact Open (tepat pada harga open), Custom Lock (open ditambah sejumlah poin pengunci), dan Fixed SL Price (harga nominal kustom).

Ketika mode `FIXED SL PRICE` dipilih, tombol mode secara dinamis menyusut menjadi 50% lebar kolom sebelah kiri, sementara kotak input harga `INP_BE_PRICE` langsung ditampilkan berdampingan di 50% kolom sebelah kanan. Penataan proporsional ini menjaga estetika antarmuka tetap rapi, menghindari penumpukan kontrol visual, serta menghemat ruang vertikal chart trading Anda.

### Kolom Terpadu Posisi `AUTO-BE (TRIG / TGT)` & Status Trailing

Tabel posisi menyajikan informasi status pengamanan risiko secara terpadu melalui kolom `AUTO-BE (TRIG / TGT)`. Kolom ini menampilkan tingkat harga pemicu aktivasi beserta target pergeseran Stop Loss dalam satu tampilan ringkas, seperti `1.08500 / 1.08200` untuk mode harga tetap, `1.08500 / Sprd` untuk mode spread broker, `1.08500 / Open` untuk mode harga impas tepat, atau `1.08500 / +10pt` untuk penguncian poin ekstra.

Sementara itu, kolom `AUTO TRAIL` memberikan informasi transparan terkait mesin pengawal posisi. Posisi bawaan AutoTrader diberi penanda khusus `[AT TRAIL]`, posisi manual yang sedang dikawal mode Proximity berstatus `[ON (PROX)]`, posisi dalam mode Profit Multiplier berstatus `[ON (PROF)]`, dan transaksi yang telah berhasil menembus perpanjangan target pertama ditandai dengan badge siklus lanjutan seperti `[C1 (PROX)]`.

---

## 2. Mekanisme Pengamanan Bertingkat Halfway Stepping Stone & Post-Extend Triple Defense

Filosofi utama dari sistem trailing terpadu ini berakar pada prinsip bahwa Stop Loss tidak boleh dipindahkan ke suatu level harga yang belum pernah dilalui oleh pergerakan pasar.

Ketika target Take Profit awal berhasil diperpanjang (*TP Extension*) akibat adanya dorongan momentum yang kuat dan lonjakan volatilitas pasar, harga saat itu baru berada di zona mendekati target lama dan belum pernah menembus target tersebut. Apabila Stop Loss dipaksakan langsung mengunci di level target lama, maka Stop Loss justru akan berada di atas atau mendahului harga pasar riil, yang berisiko memicu penutupan prematur seketika atau penolakan order oleh broker.

Untuk memecahkan tantangan tersebut, sistem menerapkan mekanisme *Halfway Stepping Stone* (Batu Loncatan 50%). Pada siklus perpanjangan target pertama, Stop Loss dinaikkan ke titik tengah (50%) di antara harga pembukaan posisi dan target Take Profit sebelumnya. Langkah taktis ini mengamankan setengah dari potensi keuntungan yang telah dicapai sekaligus memberikan ruang bernapas sebesar 30% dari volatilitas pasar agar tren dapat terus berkembang secara alami.

Untuk menjawab kekhawatiran klasik di mana Take Profit di-extend namun harga mendadak berbalik arah hingga hanya menyentuh Break-Even padahal target awal sebenarnya sudah tercapai, sistem menyematkan tiga lapis pertahanan pasca-ekstensi:

1. **Guaranteed Floor (Penguncian Responsif Level Target Lama):** Begitu harga pasar menyentuh level Take Profit lama, Stop Loss langsung dinaikkan ke Sub-Floor berjarak sedikit spread agar tidak tersenggol. Saat harga menembus batas penetrasi aman, Stop Loss dikunci penuh 100% tepat di level Take Profit lama. Hal ini memastikan keuntungan minimal setara target awal terkunci permanen dan mustahil turun ke Break-Even.
2. **Decaying Target (Target Menjemput Bola):** Jika harga terhenti atau bergerak mendatar selama batas toleransi lilin (`InpExtendDecayBars`, default 4 candle) tanpa menyentuh Take Profit baru, target secara bertahap meluruh turun mendekati harga pasar aktif dengan batas bawah mutlak setinggi target lama ditambah spread broker. Posisi dipanen di keuntungan ekstra tanpa menunggu reversal.
3. **Rejection Kill-Switch (Eksekusi Tutup Instan Ekor Penolakan):** Jika pada lilin yang baru ditutup (Bar 1) terbentuk ekor penolakan (*rejection wick*) dominan berukuran minimal 0.5x True Range dan dua kali lipat badan lilin melawan posisi, EA seketika melakukan penutupan order di harga pasar (*market close*) untuk mengamankan keuntungan di puncak sebelum penurunan menyentuh Stop Loss.

---

## 3. Guardrail Re-Attach Mutlak & Perlindungan Intervensi Trader

Dalam operasional sehari-hari, seorang trader kerap mengganti timeframe chart, memuat ulang template, atau merestart terminal MetaTrader. Untuk mencegah timbulnya notifikasi berulang yang mengganggu atau pergeseran parameter yang tidak diinginkan, sistem dilengkapi dengan guardrail re-attach berprinsip "Sudah Ya Sudah".

Apabila sebuah posisi yang diadopsi atau dipantau telah memiliki Stop Loss di area impas atau profit, sistem secara permanen menandai status Break-Even telah terpenuhi (`be_applied = true`). Re-attach EA ke chart atau pergantian timeframe dijamin tidak akan mengirimkan ulang alert yang sama.

Di sisi lain, sistem tetap memberikan kedaulatan penuh kepada trader manusia. Jika trader secara sadar menggeser Stop Loss manual kembali ke area risiko atau zona rugi, sistem membaca aksi tersebut sebagai intervensi manual yang sah. Status `be_applied` otomatis dinonaktifkan kembali dan sistem memberlakukan jeda penguncian selama 15 detik sebelum evaluasi otomatis diperkenankan bekerja lagi. Dengan demikian, EA tidak akan membatalkan keputusan trader secara agresif.

---

## 4. Multi-Signal Reversal Radar (Tab 2)

Tab kedua berfungsi sebagai pemindai pasar otomatis yang memantau peluang pembalikan arah harga secara real-time tick-by-tick di berbagai instrumen dan timeframe. Tiga sinyal teknikal utama disematkan dengan logika yang identik dengan mesin AutoTrader:

1. **Strong Engulfing Reversal (`[ENG]`):** Mendeteksi pola pembalikan lilin di mana badan candle berjalan menelan penuh badan candle sebelumnya dengan rasio yang valid serta penembusan titik ekstrem acuan.
2. **Strong Hammer & Strong Shooting Star (`[HMR/SS]`):** Mendeteksi aksi penolakan harga ekstrem berbasis proporsi rentang total lilin (`High - Low`), mensyaratkan ekor penolakan minimal 55% rentang total, ekor penyeimbang maksimal 15%, pembatasan badan maksimal 25% hanya apabila warna badan berlawanan arah pembalikan (bebas membesar jika searah), serta sapuan likuiditas menembus harga terendah atau tertinggi lilin sebelumnya.
3. **Stochastic (14,1,3) + Heikin Ashi (`[STOCH+HA]`):** Mengidentifikasi titik jenuh pasar melalui pembalikan garis `%K` dari area ekstrem (oversold di bawah 20 untuk Buy, overbought di atas 80 untuk Sell, dengan perluasan perbandingan hingga 2 lilin sebelumnya khusus di timeframe M1) yang dikonfirmasi oleh perubahan momentum lilin Heikin Ashi. Pada timeframe M5 ke atas, sistem secara paralel mewajibkan Stochastic M1 menyentuh area ekstrem pada lilin evaluasi hingga 2 lilin M1 sebelumnya guna menjaga akurasi sinkronisasi antar-timeframe.

Radar mendukung dua mode eksekusi: mode `ANY (OR)` yang memicu sinyal jika salah satu indikator terpenuhi, serta mode `COMBO (AND)` yang mensyaratkan konvergensi beberapa sinyal sekaligus dengan aturan saling bebas (*mutual exclusion*) antara pola lilin Engulfing dan Hammer.

Setiap baris pantauan dilengkapi tombol status mandiri `[ACTIVE]` (hijau neon) dan `[PAUSED]` (merah), memungkinkan trader menghentikan sementara pemantauan simbol tertentu tanpa perlu menghapus konfigurasinya dari daftar.

Rekomendasi Stop Loss untuk sinyal Sell secara otomatis memperhitungkan selisih spread broker (`High + 50% ATR + Spread`), menjamin keakuratan perhitungan risiko riil saat transaksi dieksekusi.

---

## 5. Penyimpanan State Persisten Biner Versi 9

Seluruh konfigurasi kerja, daftar simbol pemantauan radar, mode sinyal, batas rentang harga, status aktif baris, form input Auto Trail, hingga daftar posisi yang sedang dikawal disimpan secara otomatis ke dalam file penyimpanan biner `TMRR_State_<login>.bin` versi 9.

Arsitektur penyimpanan ini menjamin bahwa seluruh penyesuaian parameter, termasuk pemilihan mode `BE: PROX` atau `BE: PROF` serta nilai profit multiplier, tidak akan hilang saat terminal MetaTrader ditutup atau saat koneksi internet terputus. Sistem juga dilengkapi dengan logika kompatibilitas mundur penuh yang mampu membaca dan memigrasikan data dari format biner versi sebelumnya (v2 hingga v8) secara transparan.

---

## 6. Panduan Instalasi & Pengoperasian

1. Salin file `TradeManagerReversalRadar.mq5` ke dalam folder data MetaTrader 5 Anda di direktori `MQL5/Experts/TradeManagerReversalRadar/`.
2. Buka MetaEditor melalui terminal atau tekan tombol shortcut `F4`, kemudian lakukan kompilasi pada file tersebut (`F7`) hingga menghasilkan output tanpa error.
3. Pasang EA ke salah satu chart aktif di terminal MetaTrader 5 Anda. Pastikan tombol **Algo Trading** pada toolbar utama terminal dalam keadaan aktif dan opsi **Allow Algo Trading** pada jendela pengaturan EA telah dicentang.
4. Untuk menerima notifikasi instan langsung ke smartphone Anda, masukkan **MetaQuotes ID** pada menu **Tools -> Options -> Notifications** di MetaTrader 5 PC, lalu klik tombol **TEST ALERT** pada panel radar untuk memverifikasi sambungan notifikasi.
