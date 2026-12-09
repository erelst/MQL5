# Panduan Pengguna MultiRule Auto Trader (User Manual)

Dokumen ini merupakan panduan menyeluruh yang menjelaskan cara kerja **MultiRule Auto Trader** (`MultiRuleAutoTrader.mq5`) dari awal hingga akhir. Seluruh penjelasan disusun secara runtut agar Anda memahami dengan jelas bagaimana Expert Advisor (EA) ini memantau pasar, memvalidasi syarat pembukaan posisi secara realtime, mengelola risiko dan margin, mengamankan profit melalui *Partial Close*, hingga mengawal posisi terbuka lewat mesin *Auto Trail* secara otomatis.

---

## 1. Gambaran Umum dan Prinsip Dasar Kerja EA

**MultiRule Auto Trader** adalah Expert Advisor MetaTrader 5 yang dirancang untuk mengeksekusi dan mengelola transaksi secara otomatis berdasarkan daftar aturan (*multi-rule*). Anda cukup memasang EA ini pada satu chart saja, lalu menambahkan satu atau banyak aturan untuk berbagai simbol dan timeframe yang berbeda dari satu dasbor interaktif. Setiap kali pasar mengirimkan perubahan harga (*tick*), EA akan menjalankan tiga tahapan secara berurutan: memastikan seluruh posisi aktif milik EA sudah terdaftar dalam pemantauan, menjalankan pengelolaan posisi berjalan (*Partial Close* dan *Auto Trail*), lalu memindai seluruh aturan yang berstatus aktif untuk mencari peluang pembukaan posisi baru.

Seluruh aktivitas pengelolaan posisi di dalam EA ini bekerja secara terisolasi menggunakan **Magic Number** khusus milik EA (bawaan `882201`). Artinya, EA hanya menghitung, mengamankan, melakukan *partial close*, dan melakukan *trailing* terhadap posisi yang memang dibuka oleh EA ini sendiri. Posisi yang Anda buka secara manual maupun posisi milik EA lain di akun yang sama tidak akan pernah disentuh atau ikut memengaruhi keputusan aturan di dalam MultiRule Auto Trader.

---

## 2. Mengenal Tampilan Dasbor Interaktif

Setelah EA dipasang pada chart dengan opsi *Allow Algo Trading* aktif, dasbor utama akan tampil dengan empat bagian yang saling terhubung secara langsung.

Bagian paling atas adalah **Bilah Judul dan Saklar Utama (Master Power)**. Di sudut kanan atas terdapat tombol `ALL ACTIVE` (hijau) atau `ALL PAUSED` (merah). Tombol ini berfungsi sebagai saklar darurat menyeluruh: ketika diubah menjadi `ALL PAUSED`, seluruh pemindaian aturan dan manajemen otomatis berhenti seketika tanpa menghapus daftar aturan yang sudah Anda buat.

Bagian kiri atas adalah **Form Konfigurasi Aturan**. Di sinilah Anda menentukan seluruh parameter saat menambah aturan baru (`+ ADD AUTO TRADER RULE`) maupun saat memperbarui aturan yang sudah ada (`UPDATE RULE`). Tombol `DEFAULT` di bagian bawah form berfungsi mengembalikan seluruh isian form ke pengaturan standar bawaan EA. Nilai yang sudah Anda ketik di form tidak akan hilang ketika Anda menekan tombol toggle lain di form, dan tetap tersimpan meskipun chart diganti timeframe atau terminal dimuat ulang.

Bagian kanan atas adalah **Kotak Preview dan Simulasi Langsung**. Setiap kali Anda mengetik parameter di form atau mengklik salah satu baris aturan di tabel bawah, kotak ini akan menampilkan ringkasan konfigurasi yang terbagi ke dalam empat kelompok jelas: identitas target dan eksekusi, proteksi Stop Loss dan Take Profit, sinyal beserta status *Start Guard*, mode *Continuation*, dan *Partial Close*, serta ringkasan kerja mesin *Auto Trail*. Apabila suatu aturan sedang berada dalam status penguncian pasca-rugi (*post-loss SL lock*), batas harga penguncinya juga langsung terlihat pada kotak ini.

Bagian bawah adalah **Tabel Daftar Aturan**. Tabel ini menampilkan maksimal lima aturan per halaman dan secara otomatis memunculkan tombol `< PREV` serta `NEXT >` apabila jumlah aturan melebihi lima. Setiap judul kolom tabel dapat diklik untuk mengurutkan tampilan secara menaik atau menurun tanpa mengubah urutan eksekusi aturan di mesin utama. Pada setiap baris tersedia tombol status `ACTIVE`/`PAUSED`, tombol `EDIT` untuk memuat ulang isi aturan ke form kiri, serta tombol `X` untuk menghapus aturan.

---

## 3. Pengaturan Dasar Aturan, Simbol, Timeframe, dan Kuota Order

Saat membuat aturan baru, Anda memasukkan nama simbol pada kolom `SYMBOL`. EA akan mencocokkan nama tersebut di daftar *Market Watch* secara otomatis, termasuk mengaktifkannya bila simbol tersedia di broker namun belum ditampilkan di *Market Watch*. Anda kemudian memilih arah transaksi yang diizinkan untuk aturan tersebut, yakni `BUY & SELL` (dua arah), `BUY ONLY` (hanya beli), atau `SELL ONLY` (hanya jual). Pilihan arah ini otomatis menyederhanakan kolom input lain yang relevan, seperti label sinyal dan kolom batas harga.

Pada kolom `TF`, Anda mengisi angka menit timeframe acuan aturan: `1` untuk M1, `5` untuk M5, `15` untuk M15, `30` untuk M30, `60` untuk H1, `240` untuk H4, dan `1440` untuk D1. Ada dua perilaku khusus terkait timeframe yang perlu Anda ketahui. Pertama, khusus untuk aturan dengan timeframe **M5**, muncul tombol tambahan `M1: ON` / `M1: OFF`. Ketika aktif (`M1: ON`, bawaan), EA akan memantau sinyal pada lilin M5 sekaligus menerima sinyal dini dari lilin M1; jika dimatikan (`M1: OFF`), EA murni hanya memeriksa lilin M5. Kedua, dalam perhitungan volatilitas ATR dan EWMA True Range, setiap aturan memakai timeframe miliknya sendiri, kecuali aturan **M1** yang secara khusus menggunakan lilin **M5** sebagai acuan volatilitas agar jarak Stop Loss dan trailing tetap sehat dan tidak terlalu sempit oleh gangguan mikro satu menit.

Kolom `MAX` mengatur batas jumlah siklus entri yang boleh dibuka oleh suatu aturan sebelum berhenti otomatis. Sebagai contoh, isi `1` berarti begitu aturan berhasil membuka satu siklus posisi, statusnya seketika berubah menjadi `PAUSED` dan tersimpan ke file penyimpanan. Jika diisi `0` atau `UNL`, aturan akan terus berjalan tanpa batas jumlah siklus. Setiap kali Anda menekan tombol untuk mengaktifkan kembali aturan dari `PAUSED` ke `ACTIVE`, atau menyimpan hasil `EDIT`, penghitung jumlah order otomatis di-reset kembali ke nol dan seluruh riwayat kondisi lama dibersihkan agar aturan memulai siklus baru secara bersih.

---

## 4. Mesin Sinyal Pembalikan Arah dan Mode Eksekusi (`ANY` vs `COMBO`)

MultiRule Auto Trader menyediakan tiga jenis detektor pembalikan arah (*reversal*) yang dapat Anda pilih sesuai gaya trading.

### A. Tiga Jenis Sinyal

1. **Strong Engulfing (`ENG`)** mendeteksi lilin pembalikan kuat yang menelan lilin sebelumnya. Untuk sinyal **BUY**, lilin sebelumnya harus bearish, sedangkan lilin evaluasi harus bullish, menembus atau menyentuh harga tertinggi lilin sebelumnya, mencakup harga terendah lilin sebelumnya, serta memiliki ukuran badan (*body*) lebih besar dari badan lilin sebelumnya dikalikan pengali rasio badan (bawaan `1.0`). Untuk sinyal **SELL**, berlaku kebalikannya secara simetris: lilin sebelumnya bullish, lilin evaluasi bearish, menembus harga terendah lilin sebelumnya, mencakup harga tertinggi lilin sebelumnya, dan memiliki badan lebih besar.
2. **Strong Hammer / Shooting Star (`HMR/SS`)** mendeteksi penolakan harga ekstrem menggunakan proporsi terhadap rentang total lilin (*High* dikurangi *Low*) agar tetap akurat baik pada lilin berbentuk Doji maupun pantulan berbadan besar. Untuk **Strong Hammer (BUY)**, ekor bawah harus menguasai minimal 55% dari rentang total lilin, ekor atas maksimal 15% dari rentang total lilin, jika badan lilin berlawanan arah (bearish) maka ukurannya maksimal 25% dari rentang total lilin (sedangkan badan searah/bullish dibebaskan), dan titik terendah lilin wajib lebih rendah daripada titik terendah lilin sebelumnya sebagai bukti sapuan likuiditas. Untuk **Strong Shooting Star (SELL)**, seluruh proporsi tersebut berlaku secara simetris pada ekor atas dan titik tertinggi lilin sebelumnya.
3. **Stochastic + Heikin Ashi (`STOCH+HA`)** menggabungkan momentum kejenuhan Stochastic (parameter bawaan 14, 1, 3 dengan batas overbought 80 dan oversold 20) bersama perubahan struktur lilin Heikin Ashi. Untuk sinyal **BUY**, garis `%K` harus berada di bawah 20 dan mulai berbelok naik, disertai lilin Heikin Ashi yang ukurannya mengecil dibanding lilin sebelumnya atau sudah berubah warna menjadi hijau. Untuk sinyal **SELL**, garis `%K` harus berada di atas 80 dan mulai berbelok turun, disertai lilin Heikin Ashi yang mengecil atau berubah warna menjadi merah. Khusus pada sinyal **M1**, syarat belokan `%K` membandingkan hingga dua lilin sebelumnya agar pantulan dini tidak mudah terlewat oleh riak harga mikro. Sementara pada sinyal **M5 ke atas**, berlaku syarat tambahan multi-timeframe di mana garis `%K` pada M1 juga wajib menyentuh zona oversold/overbought pada lilin saat ini atau hingga dua lilin sebelumnya.

### B. Mode `ANY (OR)` dan Mode `COMBO (AND)`

Pada mode **`ANY (OR)`** (bawaan), Anda dapat mencentang satu hingga tiga sinyal secara bebas; posisi akan dibuka apabila **salah satu** sinyal yang dicentang terpenuhi. Pada mode **`COMBO (AND)`**, sistem menerapkan konfirmasi ganda wajib bersama Stochastic + Heikin Ashi dalam dua paket pilihan, yakni paket **`ENG & STOCH+HA`** dan paket **`HAMMER/SHOOTING & STOCH+HA`**. Jika kedua paket dicentang aktif bersamaan, EA akan mengeksekusi paket mana saja yang lebih dulu memenuhi kedua syarat konfirmasinya secara serentak.

---

## 5. Pengaman Waktu Awal (Start Guard) dan Konfirmasi Lilin (Delay Mode)

EA memisahkan secara tegas antara **kapan sebuah aturan mulai diizinkan bekerja** (*Start Guard*) dan **bagaimana setiap lilin sinyal dikonfirmasi** (*Delay Mode*). Keduanya bekerja berdampingan tanpa saling bertabrakan.

### A. Start Guard (Pengaman Aturan Baru)

Setiap kali Anda menambahkan aturan baru, memperbarui aturan melalui `EDIT`, atau mengaktifkan kembali aturan dari `PAUSED` ke `ACTIVE`, EA memasang pengaman waktu awal agar tidak serta-merta menembak posisi pada detik yang sama saat Anda baru saja menekan tombol simpan. Anda dapat memilih satu dari dua mode melalui tombol `TIMER` / `JAM WIB` pada baris `START GUARD`:

1. **Mode `TIMER` (Bawaan — 1 Menit Tetap):**
   Pengaman ini tidak lagi menunggu penutupan lilin atau pembukaan lilin baru, melainkan menggunakan hitung mundur waktu tetap yang secara bawaan bernilai **`01` menit `00` detik**. Form terdiri dari kolom `MIN` dan `SEC` yang ternormalisasi secara dinamis. Kolom detik memiliki batas maksimal `59`; apabila Anda mengisi `60` pada kolom detik, EA secara otomatis menaikkan kolom menit sebesar 1 dan mengubah detik menjadi `00`. Penanganan yang sama berlaku untuk angka berlebih lainnya, misalnya mengisi `125` detik otomatis dikonversi menjadi tambahan `2` menit dan `05` detik, sedangkan angka negatif atau kosong dibersihkan menjadi `00`. Jika Anda sengaja mengisi `00` menit dan `00` detik, aturan langsung aktif tanpa hitung mundur.
2. **Mode `JAM WIB` (Jadwal Jam UTC+7):**
   Dengan beralih ke mode `JAM WIB`, aturan hanya diizinkan membuka posisi setelah jam, menit, dan detik yang Anda tentukan dalam **Waktu Indonesia Barat (WIB / UTC+7)**. Perhitungan waktu memakai acuan jam GMT sistem ditambah 7 jam sehingga tetap akurat walaupun jam server broker menggunakan zona waktu berbeda atau mengalami pergantian musim (*Daylight Saving Time*). Input `HH:MM:SS` juga dinormalisasi secara dinamis: detik `>= 60` naik ke menit, menit `>= 60` naik ke jam, dan jam `>= 24` otomatis berputar kembali (*wrap*) ke `00` (sebagai contoh, `23:59:60` otomatis menjadi `00:00:00`). Apabila jam WIB yang Anda masukkan sudah terlewati oleh waktu WIB hari ini, aturan langsung dianggap telah melewati batas waktunya dan seketika diizinkan memantau entri.

### B. Delay Mode (Konfirmasi Lilin Sinyal)

Setelah *Start Guard* terbuka, setiap sinyal lilin divalidasi menggunakan satu dari dua pilihan pada baris `DELAY MODE`:

1. **Mode `% TF PROGRESS` (Bawaan — 30%):**
   EA mengevaluasi lilin yang sedang berjalan (*live candle*) begitu usia lilin tersebut telah melewati persentase durasi timeframe yang ditentukan (bawaan 30%, misalnya 90 detik pada lilin M5). Mengisi `0` berarti validasi instan tanpa menunggu umur lilin. Jika *Start Guard* berakhir di tengah-tengah lilin yang usianya sudah memenuhi persentase tersebut dan sinyal terbentuk secara realtime, EA dapat langsung mengeksekusi posisi tanpa harus menunggu pergantian lilin baru.
2. **Mode `TF CLOSE`:**
   EA tetap mematuhi kaidah penutupan lilin secara ketat, yakni **hanya mengevaluasi lilin yang baru saja tertutup penuh** tepat pada saat lilin baru terbentuk. Kehadiran *Start Guard* sama sekali tidak melanggar aturan `TF CLOSE`: selama *Start Guard* masih mengunci, penutupan lilin yang terjadi di masa terkunci diabaikan dan penanda lilin terakhir terus diselaraskan dengan lilin berjalan. Begitu *Start Guard* terbuka, EA tidak menembak lilin lama yang sudah tertutup sebelum batas waktu, melainkan menunggu penutupan lilin berikutnya yang sah lalu mengeksekusi apabila sinyal terbentuk.

---

## 6. Filter Area Harga (Price Bound), Toleransi 1.5× Timeframe, dan Prinsip Realtime

### A. Filter Area Harga dan Toleransi 1.5× Timeframe

Kolom `BUY BOUND` dan `SELL BOUND` membatasi di area harga mana saja EA boleh membuka transaksi. Anda dapat mengisi `ALL` (atau `BEBAS`) jika tidak ingin membatasi harga, memakai operator perbandingan seperti `< 1.0850`, `<= 1.0850`, `> 2650`, atau `>= 2650`, maupun memakai rentang harga seperti `4040-4078`. Penulisan rentang bersifat inklusif dan bebas dibolak-balik, sehingga `4078-4040` memiliki arti yang sama persis dengan `4040-4078`.

Dalam kondisi normal, ketika Anda menetapkan batas harga selain `ALL`, berlaku **masa toleransi keluar area sebesar 1.5× durasi timeframe aturan** (misalnya 7,5 menit untuk aturan M5). Syarat mutlak agar toleransi ini aktif adalah harga harus pernah benar-benar masuk ke dalam area *Price Bound* terlebih dahulu. Saat harga keluar dari area tersebut, hitung mundur 1.5× timeframe mulai berjalan dan entri tetap diizinkan selama waktu toleransi belum habis. Jika harga masuk kembali sebelum waktu habis, timer di-reset; sebaliknya jika waktu habis, hak entri dicabut sampai harga kembali masuk ke dalam area secara nyata.

### B. Jaminan Syarat Pembukaan Entri Wajib Realtime

EA memastikan bahwa setiap posisi baru hanya dibuka berdasarkan syarat yang **benar-benar terpenuhi secara realtime pada saat aturan sudah berhak masuk**, bukan warisan dari syarat yang sempat terpenuhi beberapa waktu lalu. Selama sebuah aturan sedang berada dalam status terkunci — baik karena *Start Guard* belum selesai, karena *Continuation OFF* masih memiliki posisi terbuka, maupun karena *Continuation ON* masih menunggu posisi aktif mencapai Break-Even — EA secara terus-menerus mereset riwayat masuk/keluar *Price Bound* serta menyelaraskan penanda lilin `TF CLOSE` ke lilin terkini. Begitu pula setiap kali sebuah posisi berhasil dibuka, timer toleransi *Price Bound* langsung dibersihkan ke nol. Dengan mekanisme ini, ketika sebuah posisi lama selesai ditutup, entri berikutnya tidak akan pernah mewarisi sisa masa toleransi 1.5× TF ataupun sinyal lilin lama dari transaksi sebelumnya.

---

## 7. Kontrol Siklus Entri: `CONT: OFF` vs `CONT: ON`

Saklar `CONT: OFF` / `CONT: ON` mengatur bagaimana EA memperlakukan peluang sinyal baru ketika sudah ada posisi yang berjalan atau baru saja selesai ditutup pada simbol yang sama.

### A. Mode `CONT: OFF` (Berurutan / Sequential — Bawaan) dan Aturan Pasca-Rugi

Pada mode `CONT: OFF`, EA tidak akan membuka posisi baru selama masih ada posisi aktif milik EA pada simbol tersebut. Begitu seluruh posisi dalam satu siklus selesai ditutup, EA mengevaluasi hasil akhir siklus tersebut berdasarkan **total net profit** seluruh posisi dalam siklus (termasuk hasil *partial close*, *swap*, dan komisi broker apabila memakai Multi-TP atau *Entry Multiplier*).

Jika siklus terakhir berakhir **terkena Stop Loss atau rugi (total net profit negatif)**, EA secara otomatis mengaktifkan **penguncian titik entri pasca-rugi (*Post-Loss SL Lock*) khusus untuk jenis arah yang rugi tersebut**:

* Jika siklus **BUY** berakhir rugi, maka entri **BUY** berikutnya wajib memiliki titik entri (`Ask`) yang **lebih rendah dari harga Stop Loss posisi BUY terakhir**.
* Jika siklus **SELL** berakhir rugi, maka entri **SELL** berikutnya wajib memiliki titik entri (`Bid`) yang **lebih tinggi dari harga Stop Loss posisi SELL terakhir**.

Aturan pasca-rugi ini memiliki empat karakteristik tegas yang membedakannya dari *Price Bound* biasa:

1. **Terpisah dan Independen per Arah (BUY vs SELL):** Pada aturan dua arah (`BUY & SELL`), kerugian pada posisi BUY hanya mengunci entri BUY berikutnya. Jika di tengah perjalanan muncul sinyal SELL sedangkan sebelumnya belum ada SELL yang rugi, sinyal SELL tersebut tetap dianggap sebagai posisi pertama dari jenis SELL dan dibuka secara normal. Apabila posisi SELL tersebut nantinya juga berakhir rugi, maka SELL memiliki batas pengunciannya sendiri di atas SL SELL tersebut, sementara penguncian BUY sebelumnya tetap bertahan untuk entri BUY lanjutan.
2. **Bersifat Tetap Tanpa Toleransi 1.5× Timeframe:** Selama penguncian pasca-rugi aktif pada suatu arah, aturan toleransi keluar area **1.5× timeframe tidak berlaku**. Harga pada saat eksekusi wajib memenuhi batas harga SL terakhir secara mutlak **sekaligus** berada secara realtime di dalam area *Price Bound* yang ditetapkan.
3. **Berlaku Beruntun Jika Kembali Rugi:** Apabila posisi lanjutan tersebut ternyata kembali ditutup rugi, level acuan SL diperbarui ke level SL terbaru yang terkena rugi.
4. **Reset Hanya Jika Ditutup dengan Profit:** Seluruh penguncian pasca-rugi pada arah tersebut hanya akan dihapus — dan aturan kembali normal sepenuhnya termasuk toleransi 1.5× timeframe — apabila siklus arah tersebut berhasil **ditutup dengan total net profit positif (profit)**.

### B. Mode `CONT: ON` (Continuation) dengan Syarat Wajib Break-Even

Pada mode `CONT: ON`, EA diizinkan membuka entri lanjutan pada simbol yang sama meskipun masih ada posisi terbuka, dengan dua syarat ketat yang wajib terpenuhi bersamaan:

1. **Wajib Searah:** Entri lanjutan hanya boleh mengikuti arah posisi yang sedang terbuka (BUY hanya boleh menambah BUY, SELL hanya boleh menambah SELL). Sinyal berlawanan arah tetap diblokir untuk mencegah penguncian arah berlawanan (*hedging*).
2. **Wajib Semua Posisi Aktif Sudah Break-Even (Mutlak pada SL):** Entri lanjutan hanya boleh dibuka apabila **seluruh posisi aktif milik EA pada simbol yang sama** telah memiliki **Stop Loss minimal berada di titik Break-Even** (`SL >= harga buka` untuk posisi BUY, dan `SL <= harga buka` untuk posisi SELL). Tidak ada pengecualian atau kondisi alternatif lain: meskipun posisi sedang mengalami *floating profit*, apabila masih ada satu saja posisi yang belum memiliki Stop Loss atau Stop Loss-nya masih berada di zona rugi, pembukaan posisi lanjutan tetap diblokir.

---

## 8. Pengaturan Stop Loss, Take Profit, Multi-TP, dan Entry Multiplier

### A. Tiga Mode Stop Loss (Row C)

1. **`SL: ATR%` (Bawaan — 50% ATR):** Meletakkan Stop Loss di luar titik ekstrem struktur lilin sinyal (titik terendah untuk BUY, titik tertinggi untuk SELL) ditambah penyangga persentase ATR(14). Untuk posisi SELL, EA otomatis menambahkan lebar *spread* agar tidak tersapu prematur oleh harga Ask.
2. **`SL: RANGE` (Pips Universal):** Mengukur jarak Stop Loss langsung dari harga eksekusi pasar (*Ask* untuk BUY, *Bid* untuk SELL) menggunakan *Smart Pip Engine* yang mengenali ukuran 1 pip secara otomatis pada Forex 5/3-digit, Forex 4/2-digit, Emas/XAU (`$0.10`), Perak/XAG (`$0.01`), Indeks, dan Kripto, dengan penjagaan batas minimum *Stops Level* broker.
3. **`SL: TARGET` (Level Harga Statis):** Menggunakan harga Stop Loss spesifik yang Anda tentukan sendiri (tersedia kolom terpisah `BUY SL` dan `SELL SL` pada mode dua arah). Apabila saat sinyal muncul harga pasar ternyata sudah melewati target SL tersebut, EA tidak gagal membuka posisi, melainkan otomatis menerapkan *Safe Broker Fallback* ke jarak aman terdekat yang diizinkan broker.

### B. Dua Mode Take Profit (Row D)

1. **`TP: RR` (Bawaan — Rasio 1:2.0):** Menghitung target Take Profit berdasarkan kelipatan jarak Stop Loss dengan **kompensasi spread bersih**. Penambahan spread ini memastikan bahwa ketika harga pasar menyentuh Take Profit, keuntungan tunai yang masuk ke saldo akun benar-benar sesuai rasio Risk:Reward yang Anda tetapkan.
2. **`TP: TARGET` (Level Harga Statis):** Menggunakan harga target TP spesifik (`BUY TP` / `SELL TP`). Jika saat eksekusi harga sudah melewati target atau kolom dibiarkan kosong, EA tetap membuka posisi dengan **TP kosong (`0.0`)** agar Anda dapat menempatkan TP secara manual di kemudian hari, sementara sistem *Auto Trail* tetap aktif mengawal posisi tersebut.

### C. Entry Multiplier dan Multi-TP

`ENTRY MULT` menentukan berapa posisi yang dibuka serentak per sinyal, sedangkan `MULTI TP` (bawaan `2`) membagi eksekusi menjadi beberapa tingkatan target Take Profit. Pada mode `TP: RR`, tingkat target naik bertahap sesuai kelipatan rasio (misalnya pada RR 1:2 dan Multi-TP 2, TP1 berada di 1:2 dan TP2 di 1:4). Pada mode `TP: TARGET`, target harga yang Anda isi menjadi target akhir 100% dan tingkat sebelumnya dibagi rata secara proporsional. Apabila jumlah `ENTRY MULT` lebih kecil dari `MULTI TP`, total lot dipecah merata ke setiap tingkat TP dan dinormalisasi sesuai langkah volume broker.

---

## 9. Manajemen Lot dan Pengaman Margin Tertinggi yang Diizinkan

Pada baris `LOT MODE`, tersedia tiga metode perhitungan ukuran lot: **`FIXED LOT`** (lot tetap), **`% RISK`** (persentase dari saldo akun per jarak Stop Loss), dan **mata uang akun / `Risk Money`** (misalnya nominal tetap dalam USD atau USC per jarak Stop Loss). Seluruh hasil perhitungan dibulatkan ke bawah secara konservatif mengikuti kelipatan volume broker (`volume_step`) agar kerugian saat menyentuh Stop Loss tidak melampaui batas risiko yang Anda tetapkan.

Apabila ukuran lot yang dihasilkan ternyata **melebihi kapasitas yang diizinkan akun atau broker** — baik karena *free margin* tidak mencukupi (*No Money*), adanya batas maksimum volume per order, maupun batas maksimum eksposur volume per simbol di broker — EA **tidak membatalkan peluang entri tersebut**, melainkan menjalankan pengaman otomatis berlapis untuk membuka posisi dengan **risiko/margin tertinggi yang masih diizinkan**:

1. **Alokasi Proporsional Multi-Order:** Jika satu sinyal membuka beberapa posisi sekaligus (*Multi-TP* atau *Entry Multiplier*) dan total kebutuhan margin melebihi kapasitas akun, EA menskalakan lot seluruh tier secara proporsional agar setiap tingkatan tetap kebagian margin secara seimbang.
2. **Simulasi Broker dan Pencarian Biner (`OrderCheck`):** Sebelum mengirim order ke server, EA memeriksa sisa batas volume simbol serta menjalankan simulasi `OrderCheck` dengan pencarian biner terhadap kelipatan lot broker guna menemukan lot terbesar yang benar-benar sanggup diterima akun dengan bantalan pengaman tipis dari *free margin*.
3. **Retry Adaptif saat Eksekusi:** Apabila pada milidetik pengiriman order terjadi lonjakan spread sehingga server broker masih mengembalikan penolakan `NO_MONEY` atau `LIMIT_VOLUME`, EA secara otomatis melakukan penyesuaian turun secara adaptif (hingga 12 percobaan) untuk tetap mengeksekusi lot tertinggi yang diterima. Setiap order yang volumenya disesuaikan oleh keterbatasan margin akan diberi penanda jelas `[Max Margin | Req: X.XX]` pada pesan notifikasi.

---

## 10. Mekanisme Partial Close (Pengamanan Profit Sebagian)

Baris `PARTIAL` pada form memungkinkan EA mengamankan sebagian keuntungan secara otomatis saat posisi sudah bergerak menguntungkan. Anda dapat mengaktifkan atau mematikan fitur ini per aturan lewat tombol `ON` / `OFF`, lalu memilih satu dari tiga mode yang sejajar dengan sistem pengaturan risiko:

1. **Mode `Money` (Bawaan — Nilai `50` dalam Mata Uang Akun):**
   Mode ini dirancang agar Anda mengantongi nominal uang tertentu secara tunai sambil tetap membiarkan sisa posisi berjalan. *Partial Close* pada mode ini **baru terpicu ketika total *floating profit* posisi (atau total gabungan seluruh tier pada Multi-TP) mencapai minimal 2× dari nilai uang yang diisi**. Sebagai contoh, dengan nilai bawaan `50`, *Partial Close* akan dieksekusi begitu total *floating profit* mencapai minimal `100`. EA menghitung ukuran lot yang diperlukan untuk merealisasikan keuntungan sebesar `50` tersebut lalu otomatis menormalisasi dan membulatkannya ke kelipatan volume broker terdekat.
2. **Mode `%REWARD` (Persentase Volume Lot):**
   Nilai yang Anda isi menentukan persentase dari total volume lot yang akan ditutup sebagian (misalnya `50` berarti menutup 50% dari total lot terbuka). Pemicunya aktif ketika total *floating profit* mencapai minimal **1× total risiko awal (RR 1:1)**, dengan pengaman otomatis batas atas di 80% estimasi total profit TP apabila target TP sangat pendek sehingga tetap terpicu sebelum TP tersentuh.
3. **Mode `FIXED LOT` (Ukuran Lot Tetap):**
   Menutup sebagian posisi tepat sebesar angka lot yang diisi (dinormalisasi ke kelipatan volume broker), dengan syarat pemicu keuntungan sehat 1R yang sama seperti mode `%REWARD`.

### Penanganan Multi-TP Proporsional dan Batas Lot Minimum

Pada transaksi dengan **Multi-TP** atau lebih dari satu posisi dalam satu siklus, *Partial Close* menghitung *floating profit* secara gabungan lalu membagi volume penutupan secara **proporsional** ke seluruh posisi terbuka dalam siklus tersebut.

Untuk melindungi akun bermodal kecil atau transaksi dengan lot terkecil broker (`min_lot`, misalnya `0.01`), EA menerapkan tiga aturan keselamatan otomatis:

* Jika setiap posisi memiliki lot yang cukup besar (minimal `2 × min_lot`), penutupan dibagi proporsional dan masing-masing posisi tetap disisakan minimal `min_lot`.
* Jika transaksi memiliki beberapa tier Multi-TP namun pembagian proporsional per tier jatuh di bawah `min_lot` (contoh: TP1 `0.01` lot dan TP2 `0.01` lot dengan total profit `100` untuk target `50`), EA akan **menutup penuh tier terdekat lebih dulu (TP1 sebesar `0.01` lot untuk merealisasikan `50`) sambil tetap mempertahankan tier terjauh / runner (TP2 `0.01` lot) tetap terbuka**.
* Jika hanya tersisa satu posisi dengan ukuran persis `min_lot` (`0.01`), *Partial Close* dilewati secara aman agar EA tidak menutup habis 100% posisi.

*Partial Close* hanya dieksekusi **satu kali per siklus entri** dan secara otomatis memeriksa riwayat *deal* posisi apabila EA dimuat ulang (*re-attach*) sehingga tidak akan pernah terjadi *partial close* ganda. Fitur ini bekerja penuh baik ketika `TRAIL EWMA` aktif maupun nonaktif.

---

## 11. Mesin Auto Trail (EWMA True Range) dan Pertahanan Tiga Lapis

Ketika saklar `TRAIL EWMA` diaktifkan (`ON`), EA mengawal posisi terbuka menggunakan dinamika volatilitas *EWMA True Range* secara bertahap:

### A. Penguncian Break-Even (`Trail BE`)

EA menyediakan dua pilihan pemicu pemindahan Stop Loss ke titik Break-Even (`Open ± Spread`) yang dapat diubah melalui tombol `BE: PROX` / `BE: PROF`:

* **`BE: PROX` (Proximity — Bawaan `20%`):** Mengunci Stop Loss ke Break-Even ketika sisa jarak menuju Take Profit tinggal `<= 20%` dan harga sudah menempuh minimal `80%` perjalanan target. Jika order dibuka tanpa TP (`TP = 0`), sistem otomatis memakai jarak SL awal atau `1.5×` EWMA TR sebagai acuan target pengganti.
* **`BE: PROF` (Profit — Bawaan `1.5× TR`):** Mengunci Break-Even ketika keuntungan berjalan mencapai kelipatan `xTR` terhadap nilai terbesar antara *snapshot* EWMA TR saat entri dan EWMA TR berjalan (sehingga ambang tidak melompat liar oleh satu lilin tunggal). Pada gerak normal sistem menunggu minimal satu lilin profit tertutup, namun saat terjadi lonjakan impulsif kuat (`RelVol >= 1.3` atau profit `>= 1.35×` target) Break-Even langsung dikunci seketika selama memenuhi *Stops Level* broker, serta selalu dibatasi maksimal 75% jarak TP agar tidak melewati target pendek.

EA memiliki perlindungan satu arah (*"sudah ya sudah"*): jika Stop Loss sudah berada di titik Break-Even atau lebih menguntungkan (termasuk saat EA dimuat ulang), EA tidak akan mengirim modifikasi ulang maupun notifikasi berulang. Sebaliknya, jika Anda menarik Stop Loss secara manual kembali ke zona rugi, EA menghormati keputusan tersebut dengan memberi masa jeda **15 detik** tanpa gangguan sebelum kembali siaga mengawal posisi.

### B. Perpanjangan Target (`TP Extension`) dan Batu Loncatan 50%

Perpanjangan Take Profit hanya diizinkan pada posisi tunggal atau posisi dengan **target TP terjauh (*runner*)** pada Multi-TP, sehingga TP1 tetap terjaga untuk segera terealisasi tunai. Agar TP diperpanjang, posisi wajib lolos tiga gerbang sekaligus: jarak sudah masuk zona `EXT%` (bawaan sisa `<= 20%`), gelombang dorongan profit tanpa terputus (*Unbroken Profit Leg* hingga 4 lilin) memiliki *Relative Volatility* `>= RELVOL` (bawaan `1.25×`), serta lilin berjalan tidak sedang membentuk ekor penolakan besar (`> 50%` rentang). Begitu TP diperpanjang pada siklus pertama, Stop Loss seketika dinaikkan ke **Batu Loncatan 50%** (tengah-tengah antara harga buka dan TP lama) untuk langsung mengunci setengah keuntungan awal.

### C. Pertahanan Tiga Lapis Pasca-Ekstensi

Setelah Take Profit berhasil diperpanjang, EA mengaktifkan tiga pilar pertahanan otomatis agar keuntungan yang sudah melampaui target awal tidak habis oleh pembalikan mendadak:

1. **Guaranteed Floor (Lantai Keuntungan Pasti):** Saat harga menyentuh level TP lama, Stop Loss segera dinaikkan ke level *Sub-Floor* tepat di bawah TP lama; begitu harga menembus bersih melewati bantalan penetrasi, Stop Loss dikunci penuh **100% tepat di level TP lama**.
2. **Decaying Target (Target Menjemput Harga):** Apabila tren mulai mendatar dan harga tidak juga menyentuh TP baru setelah sejumlah lilin (bawaan `4` lilin), garis TP secara bertahap meluruh mendekati harga pasar sebesar sepertiga dari sisa jarak setiap pembukaan lilin baru, namun tidak akan pernah turun melewati lantai dasar TP lama.
3. **Rejection Kill-Switch:** Apabila lilin yang baru saja tertutup (*Bar 1*) membentuk ekor penolakan ekstrem yang melawan arah posisi (`>= 0.5×` True Range dan minimal `2×` ukuran badan lilin atau ditutup berlawanan arah) sementara posisi masih dalam kondisi profit, EA segera menutup posisi di harga pasar untuk mengamankan keuntungan di puncak tren.

---

## 12. Notifikasi, Komentar Order, Penyimpanan Permanen, dan Pemulihan Otomatis

Setiap pembukaan order, eksekusi *Partial Close*, penguncian *Break-Even*, perpanjangan TP, penguncian lantai SL, peluruhan TP, hingga *Kill-Switch* mengirimkan ringkasan terstruktur ke pop-up *Alert* terminal, notifikasi seluler (*Push Notification*), dan jurnal tab *Experts* (dapat diatur aktif/nonaktif lewat parameter Input EA). Pada sisi server broker, komentar order diformat secara ringkas dan adaptif agar tidak pernah melebihi batas 31 karakter MT5, menampilkan nomor aturan, kode sinyal, nomor tier Multi-TP, serta ringkasan SL dan TP.

Seluruh daftar aturan, status aktif/pause, dan isian terakhir pada form disimpan otomatis ke file biner khusus per nomor akun (`EAT_MultiRules_<NomorAkun>.bin`, format versi 11 dengan dukungan penuh membaca file versi lama). Ketika terminal MT5 di-restart, EA dikompilasi ulang, atau timeframe chart diubah, seluruh aturan kembali dimuat secara utuh. Bersamaan dengan itu, mekanisme **Auto-Adoption** secara otomatis mengambil alih kembali pengawalan *Partial Close* dan *Auto Trail* atas seluruh posisi terbuka milik EA yang masih berjalan di broker tanpa mengganggu transaksi manual maupun EA lain.
