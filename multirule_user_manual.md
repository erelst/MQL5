# Panduan Pengguna MultiRule Auto Trader (User Manual)

**MultiRule Auto Trader** (`MultiRuleAutoTrader.mq5`) memungkinkan Anda menjalankan banyak skenario dari **satu chart**: reversal (ANY/COMBO), **basket grid + martingale** (mode **GRID**), simbol dan timeframe berbeda, tanpa mengganti EA. Setiap aturan punya Start Guard, filter harga realtime, dan opsional **Detected Mode** untuk pending manual. Daftar aturan tersimpan per akun (`EAT_MultiRules_<NomorAkun>.bin`) dan hidup kembali setelah restart terminal.

Panduan ini menjelaskan dasbor, alur entri reversal, siklus `CONT`, mesin trail, mode **GRID** (bab terpisah), serta **Detected Mode** supaya Anda mengatur EA tanpa menebak-nebak.

---

## Untuk siapa EA ini?

- Trader yang butuh **beberapa rule independen** pada akun yang sama (misalnya EURUSD M5 + XAUUSD M15).
- Yang ingin sinyal reversal **dicek saat itu juga** (bukan kondisi lama yang ditabung).
- Yang sudah nyaman dengan engulfing, hammer/shooting star, dan Stochastic + Heikin Ashi.
- Yang ingin **pending manual** (dari chart/HP) otomatis diikat ke aturan reversal EA lewat Detected Mode.

EA ini **bukan** janji profit. Lot besar, Multi-TP, dan trail salah atur tetap bisa menekan margin. Uji di demo dan mulai dari lot kecil.

---

## Dalam panduan ini

| Bagian | Topik |
|--------|--------|
| §1 | Dasbor, Magic `882201`, persistensi state |
| §2 | Simbol, TF, Start Guard, delay lilin |
| §3 | Price bound, sinyal reversal ANY / COMBO, BDx2 |
| §4 | CONT OFF / ON / **NoBE** |
| §5–6 | SL/TP reversal, partial close |
| §7 | EWMA trail (tab EXIT) |
| §7.5 | **SL-REV** — rantai stop kebalikan (tab SIGNAL) |
| §8 | **Mode GRID** (basket grid + martingale; ThrustGrid adapt) |
| §9 | **Detected Mode** (parent, child, pending manual) |
| §10 | FAQ singkat |
| §11 | Peringatan risiko |

**Referensi teknis:** [`MultiRuleAutoTrader/README.md`](MultiRuleAutoTrader/README.md), [`MultiRuleAutoTrader/MultiRuleFeature.md`](MultiRuleAutoTrader/MultiRuleFeature.md), [`RANCANGAN_MULTIRULE_V3.md`](RANCANGAN_MULTIRULE_V3.md). **Adaptasi grid:** [`ThrustGrid_EA/PRD.md`](ThrustGrid_EA/PRD.md), [`ThrustGrid_EA/Intensi.md`](ThrustGrid_EA/Intensi.md) (sumber perilaku basket; zona HTF diganti price bound di MultiRule). **Gaya penulisan:** [`RuleDocs.md`](RuleDocs.md).

---

## 1. Bagaimana EA Bekerja di Satu Chart dan Mengenal Dasbornya

MultiRule Auto Trader dirancang agar Anda cukup memasangnya pada satu chart saja dengan opsi *Allow Algo Trading* aktif, lalu mengendalikan banyak simbol dan timeframe sekaligus dari satu tempat. Begitu terpasang, EA bekerja menggunakan identitas **Magic Number** khusus (bawaan `882201`). Identitas ini menjadi batas tegas agar EA hanya menghitung, membuka, menutup sebagian, dan menggeser Stop Loss maupun Take Profit pada posisi yang memang dibuka oleh EA ini sendiri. Transaksi manual Anda maupun transaksi milik EA lain di akun yang sama dibiarkan berjalan tanpa pernah disentuh atau ikut memengaruhi perhitungan aturan biasa — **kecuali** alur khusus Detected Mode (§9).

Form aturan disusun **ber-tab** seperti ExpV2: **1. TRADE**, **2. SIGNAL**, **3. EXIT**, **3 tab** (CYCLE digabung ke TRADE). Untuk reversal (ANY/COMBO), isi tab mengikuti pola §3–§7. Untuk **GRID**, seluruh alur ada di **§8**; tab form berganti isi agar SL/TP reversal tidak tercampur dengan target basket.

Tampilan dasbor di chart dibagi ke dalam area kendali yang saling terhubung secara langsung. Di pojok kanan atas terdapat saklar utama bertuliskan `ALL ACTIVE` atau `ALL PAUSED`; menekan tombol ini akan menghentikan atau menyalakan kembali seluruh aktivitas EA seketika tanpa menghapus aturan yang ada. Di sisi kiri atas terdapat form tempat Anda menyusun aturan baru atau menyunting aturan lama. Setiap isian yang Anda ketik di form akan langsung terbaca pada kotak preview Form ber-tab: **1. TRADE** (symbol, arah, lot/cycle, SL/TP, bound), **2. SIGNAL**, **3. EXIT**; tinggi kartu form dan panel preview menyesuaikan isi tab (tanpa ruang kosong). di sisi kanan atas yang merangkum target eksekusi, proteksi Stop Loss dan Take Profit, sinyal, *Start Guard*, *Partial Close*, serta simulasi *Auto Trail*. Semua isian form yang sedang Anda ketik juga tidak akan hilang ketika Anda mengklik tombol pengalih mode di form, mengganti timeframe chart, maupun membuka ulang terminal.

Di bagian bawah dasbor terpampang tabel daftar seluruh aturan Anda, lengkap dengan navigasi halaman `< PREV` dan `NEXT >` yang muncul otomatis apabila jumlah aturan lebih dari lima. Anda dapat mengklik judul kolom mana saja untuk mengurutkan tampilan tabel tanpa mengganggu urutan asli eksekusi mesin, menekan tombol status `ACTIVE`/`PAUSED` untuk menyalakan atau menjeda suatu aturan, menekan `EDIT` untuk memuat isi aturan ke form kiri, atau menekan `X` untuk menghapusnya. Aturan **anak Detected Mode** ditandai garis **`└`** dan tidak memiliki tombol `EDIT`. Seluruh daftar aturan dan kondisi form tersebut otomatis disimpan ke dalam file biner khusus per nomor akun (`EAT_MultiRules_<NomorAkun>.bin`, format **versi 19**; aturan lama tetap terbaca v16+, field baru seperti **GRID**, **SL-REV**, BDx2, TP target Detected, **`detected_bound_anchor`** diisi default aman), sehingga saat terminal dimuat ulang EA langsung melanjutkan pemantauan dan mengadopsi kembali posisi aktif miliknya secara otomatis.

---

## 2. Menyusun Aturan, Simbol, Timeframe, dan Alur Pengaman Awal (Start Guard)

Saat membuat aturan baru, langkah pertama adalah mengisi nama simbol pada kolom `SYMBOL`. EA akan mencarinya di *Market Watch* dan otomatis menampilkannya jika tersedia di broker. Anda menentukan arah transaksi: `BUY & SELL`, `BUY ONLY`, `SELL ONLY`, atau **`DETECTED`** (memindai pending manual). Memilih **DETECTED** mengisi simbol default **`ALL`** (bisa diubah ke simbol tertentu). Dengan `ALL`, EA memindai pending manual di **seluruh simbol akun**, termasuk yang tidak ada di *Market Watch* PC.

Selanjutnya Anda memilih timeframe acuan pada kolom `TF` menggunakan satuan menit (`1` untuk M1, `5` untuk M5, `15` untuk M15, `30` untuk M30, `60` untuk H1, `240` untuk H4, dan `1440` untuk D1). Khusus ketika Anda memilih timeframe **M5**, muncul tombol tambahan `M1: ON` / `M1: OFF`. Selama dalam posisi `ON` (bawaan), aturan M5 tidak hanya membaca sinyal pada lilin M5, tetapi juga menerima sinyal dini dari lilin M1 agar peluang pembalikan cepat tidak tertinggal; jika diubah ke `OFF`, EA murni hanya membaca lilin M5. Untuk perhitungan volatilitas ATR dan *EWMA True Range*, setiap aturan mengacu pada timeframe miliknya sendiri, kecuali aturan **M1** yang memakai lilin **M5** agar ukuran Stop Loss dan trailing tidak terlalu sempit oleh fluktuasi mikro satu menit.

Di sebelah pengaturan timeframe terdapat batas kuota siklus `MAX`. Jika diisi `1`, maka begitu aturan berhasil membuka satu siklus posisi, statusnya seketika berubah menjadi `PAUSED` agar tidak masuk lagi secara berulang. Jika diisi `0` atau `UNL`, aturan akan terus aktif tanpa batas siklus. Kapan pun Anda menyalakan ulang aturan dari `PAUSED` ke `ACTIVE` atau menyimpan perubahan lewat `EDIT`, penghitung order otomatis kembali ke nol dan seluruh riwayat kondisi lama dibersihkan agar aturan memulai siklus baru secara segar — **kecuali** saat harga masih berada di dalam price bound atau masih dalam toleransi 1,5× TF. Pada kondisi itu EA membiarkan mekanisme yang sedang berjalan, dan baru mereset setelah harga keluar dan melewati batas toleransi.

Begitu aturan baru disimpan, diubah lewat `EDIT`, atau diaktifkan kembali, EA tidak langsung mengizinkan pembukaan posisi pada detik yang sama, melainkan menahannya terlebih dahulu melalui mekanisme **Start Guard**. Berbeda dari pengaman lama yang memaksa menunggu penutupan atau pembukaan lilin baru, *Start Guard* bekerja dengan dua pilihan mode pada baris `START GUARD` di form:

* Dalam mode bawaan **`TIMER`**, aturan menunggu hitung mundur tetap selama **`01` menit `00` detik** sebelum diizinkan memantau entri. Form menyediakan kolom menit (`MIN`) dan detik (`SEC`) yang ternormalisasi secara dinamis; kolom detik dibatasi maksimal `59`, sehingga apabila Anda mengisi `60` pada detik maka menit otomatis bertambah satu dan detik menjadi `00` (begitu pula nilai berlebih lainnya seperti `125` detik menjadi tambahan `2` menit `05` detik, sedangkan angka negatif atau kosong menjadi `00`). Mengisi `00:00` membuat aturan langsung siap tanpa hitung mundur.
* Dengan mengalihkan tombol ke mode **`JAM WIB`**, EA beralih memakai jadwal jam **Waktu Indonesia Barat (UTC+7)** berformat `HH:MM:SS` yang dihitung dari jam GMT sistem ditambah 7 jam agar selalu akurat di broker mana pun. Kolom ini juga ternormalisasi otomatis, di mana kelebihan detik naik ke menit, kelebihan menit naik ke jam, dan jam `>= 24` berputar kembali ke `00` (misalnya `23:59:60` menjadi `00:00:00`). Jika jam yang Anda isi sudah terlewati oleh waktu WIB hari ini, aturan langsung dianggap sudah siap dan diizinkan membuka entri.

Setelah *Start Guard*, sinyal (termasuk **BDx2**) memakai **`DELAY MODE`**: **`% TF PROGRESS`** (bawaan `30%`, **`0%`** = evaluasi paling awal di lilin berjalan) atau **`TF CLOSE`** (hanya lilin yang sudah tutup). *Start Guard* tidak mengganti aturan delay; setelah guard selesai, gate delay tetap berlaku.

---

## 3. Memastikan Syarat Realtime, Price Bound, dan Pola Sinyal Reversal

Syarat entri harus **realtime** di detik evaluasi, bukan kondisi lama yang ditabung. Saat aturan terkunci (*Start Guard*, `CONT`, posisi terbuka, dll.), catatan bound dan penanda `TF CLOSE` direset agar tidak menembak salah begitu gerbang terbuka.

`BUY BOUND` / `SELL BOUND`: `ALL`, operator (`< 1.0850`, `>= 2650`), atau rentang `4040-4078`. Di luar kunci pasca-rugi, keluar bound lalu kembali masuk masih boleh selama **grace 1,5× TF** (tidak disimpan setelah restart). **BDx2** tidak memakai grace ini.

**Sinyal di form:** `ENG`, `HMR/SS`, `STOCH+HA`. **ANY** = salah satu yang aktif cukup. **COMBO** = hanya **ENG** atau **HMR/SS** yang wajib berpasangan **STOCH+HA** (`ENG & STOCH+HA`, `HMR/SS & STOCH+HA`). Mode **GRID** tidak memakai paket sinyal lilin ini; lihat **§8**.

**BDx2:** pola masuk/keluar bound dihitung dari **close** (ANY = lilin biasa, COMBO = **BDx2+HA** = close Heikin Ashi saja, tanpa Stochastic). Setengah kali / satu kali penuh sampai **≥ 2×** keluar bound searah setup → masuk bound lagi = sinyal BDx2 (tanpa ENG/HMR/STOCH). Bound wajib terdefinisi (bukan `ALL`). **Waktu open BDx2 mengikuti DELAY MODE** yang sama: **TF CLOSE** = tunggu lilin tutup, **% TF** = tunggu progres % (pakai **0%** jika ingin secepat mungkin di awal lilin). Penghitungan “kali” memakai close pada momen yang sama (lilin tutup atau titik % TF). Parent **Detected** biasanya **BDx2 ON** secara default; toggle di tab **2. SIGNAL**.

Di tab **2. SIGNAL** juga ada **SL-REV ON/OFF** per rule (rantai stop kebalikan setelah entri EA). Detail perilaku **§7.5**. Mode **GRID** tidak memakai SL-REV.

## 4. Aturan Siklus Entri: `CONT: OFF`, `CONT: ON`, dan `CONT: NoBE`

Cara EA menyikapi posisi yang sedang aktif atau baru saja selesai ditutup pada simbol yang sama ditentukan oleh tombol **CONT** (siklus **OFF → ON → NoBE**).

Pada mode bawaan **`CONT: OFF`** (berurutan), EA menahan diri untuk tidak membuka entri baru selama masih ada posisi milik EA yang terbuka pada simbol tersebut. Begitu seluruh posisi dalam satu siklus selesai ditutup — termasuk bila siklus terdiri dari beberapa tier Multi-TP atau *Entry Multiplier* — EA menjumlahkan **total net profit** seluruh posisi di dalam siklus tersebut (termasuk hasil *partial close*, *swap*, dan komisi). Apabila total hasil siklus berakhir **terkena Stop Loss atau rugi (net profit negatif)**, EA langsung mengunci aturan lanjutan khusus untuk arah yang merugi tersebut: entri **BUY** berikutnya hanya boleh dibuka pada harga `Ask` yang **lebih rendah dari Stop Loss posisi BUY terakhir**, sedangkan entri **SELL** berikutnya hanya boleh dibuka pada harga `Bid` yang **lebih tinggi dari Stop Loss posisi SELL terakhir**.

Penguncian pasca-rugi ini berjalan **terpisah untuk masing-masing arah**. Jika pada aturan dua arah (`BUY & SELL`) posisi BUY sebelumnya rugi, hanya entri BUY yang terkunci harus lebih rendah dari SL BUY terakhir. Apabila di tengah jalan muncul sinyal SELL sementara belum ada riwayat SELL yang rugi, sinyal SELL tersebut diperlakukan sebagai posisi pertama SELL dan boleh dibuka secara normal. Jika posisi SELL itu nantinya juga berakhir rugi, barulah arah SELL memiliki batas pengunciannya sendiri di atas SL SELL tersebut, sementara kunci BUY sebelumnya tetap berlaku untuk sinyal BUY lanjutan. Selama suatu arah berada dalam penguncian pasca-rugi, sifatnya **tetap tanpa toleransi**: aturan toleransi keluar area **1,5× timeframe dinonaktifkan**, namun harga tetap **wajib mematuhi *Price Bound* secara realtime** sekaligus memenuhi batas SL terakhir. Apabila entri lanjutan itu kembali rugi, patokan SL diperbarui ke SL terbaru; penguncian hanya dicabut dan dikembalikan ke syarat awal apabila siklus arah tersebut berhasil **ditutup dengan total net profit positif (profit)**.

Sebaliknya, ketika Anda mengaktifkan **`CONT: ON`**, EA diizinkan membuka entri lanjutan meskipun masih ada posisi terbuka di simbol yang sama, dengan syarat harus **searah** dengan posisi berjalan dan **seluruh posisi aktif milik EA pada simbol tersebut Stop Loss-nya wajib sudah berada di titik Break-Even** (`SL >= harga buka` untuk BUY, atau `SL <= harga buka` untuk SELL). Aturan ini berlaku mutlak pada posisi Stop Loss tanpa pengecualian: selama masih ada satu saja posisi aktif yang belum memiliki Stop Loss atau Stop Loss-nya masih berada di zona rugi, entri lanjutan tetap diblokir meskipun transaksi sedang dalam keadaan profit.

Mode **`CONT: NoBE`** mengizinkan entri lanjutan **tanpa** menunggu seluruh posisi EA di simbol mencapai Break-Even (gerbang arah lawan, bound, Start Guard, dan kuota tetap berlaku). Bawaan **NoBE** untuk rule **Detected**; reversal umum biasanya **OFF** atau **ON** sesuai kebutuhan.

---

## 5. Penentuan Stop Loss, Take Profit, Multi-Order, dan Batas Margin Tertinggi

Saat sinyal valid dan seluruh gerbang lolos, EA terlebih dahulu menentukan harga Stop Loss. Tombol **SL** bergilir **ATR% → RANGE → TARGET → DYN**. Mode **`SL: DYN`** memakai rata-rata jarak pips dari ATR%, RANGE, dan TARGET (hanya jika field target diisi). Pada mode **`SL: ATR%`** (bawaan `50%`), SL diletakkan di luar titik ekstrem lilin sinyal ditambah penyangga persentase ATR(14) serta kompensasi spread untuk posisi SELL. Pada mode **`SL: RANGE`**, jarak pips yang Anda isi diukur langsung dari harga eksekusi (*Ask*/*Bid*) menggunakan *Smart Pip Engine* yang otomatis menyesuaikan ukuran pip untuk Forex, Gold (`$0.10`), Silver, Indeks, maupun Kripto. Pada mode **`SL: TARGET`**, EA memakai harga level statis yang Anda tentukan (`BUY SL` / `SELL SL`), dan apabila harga pasar sudah melewati target tersebut saat sinyal muncul, EA otomatis melakukan *Safe Broker Fallback* ke jarak aman terdekat yang diizinkan broker.

Target Take Profit kemudian dihitung mengikuti pilihan Anda. Pada mode **`TP: RR`** (bawaan `1:2.0`), jarak TP dihitung dari kelipatan jarak SL ditambah kompensasi spread agar profit bersih yang diterima saat menyentuh TP benar-benar sesuai rasio Risk:Reward. Pada mode **`TP: TARGET`**, EA memakai harga target statis yang diisi, atau mengosongkan TP (`0.0`) untuk diisi manual jika harga pasar sudah melewati target. Apabila Anda mengaktifkan **`ENTRY MULT`** lebih dari 1 dan **`MULTI TP`** (bawaan `2`), EA membagi posisi menjadi beberapa tingkatan target secara bertahap — baik menaikkan rasio RR di tiap tier pada mode RR maupun membagi jarak ke target akhir secara proporsional pada mode Target — sambil menormalisasi pecahan lot agar selalu sah terhadap langkah volume broker.

Di form, label mode lot adalah **`RISK MODE`** (FIXED / % / nominal uang). Sebelum mengirim order, ukuran lot dihitung dari mode **`FIXED LOT`**, **`% RISK`** (persentase saldo terhadap jarak SL), atau **nominal mata uang akun (`Risk Money`)** dengan pembulatan konservatif ke bawah agar risiko tidak melebihi batas. Jika hasil perhitungan lot tersebut ternyata **melebihi kapasitas yang diizinkan akun atau broker** — baik karena kekurangan *free margin* (`NO_MONEY`) maupun batas maksimal volume simbol (`SYMBOL_VOLUME_LIMIT`) — EA tidak membuang peluang entri tersebut. Untuk order majemuk (*Multi-TP* / *Entry Multiplier*), EA menskalakan lot seluruh tier secara proporsional terlebih dahulu agar alokasi margin merata, lalu menjalankan pemeriksaan `OrderCheck` dengan pencarian biner terhadap kelipatan lot broker untuk menemukan **ukuran lot tertinggi yang benar-benar diizinkan** oleh margin dan batas volume broker. Jika pada detik eksekusi masih terjadi perubahan spread yang memicu penolakan `NO_MONEY` atau `LIMIT_VOLUME`, EA kembali menurunkan lot secara adaptif hingga 12 percobaan sampai posisi berhasil dibuka, lalu menandai pesan notifikasinya dengan label `[Max Margin | Req: X.XX]`.

---

## 6. Pengamanan Profit Sebagian via Partial Close

Ketika posisi sudah terbuka dan bergerak ke arah profit, fitur **`PARTIAL`** bertugas merealisasikan sebagian keuntungan secara tunai satu kali per siklus entri. Fitur ini dapat dinyalakan atau dimatikan per aturan dan menyediakan tiga pilihan mode:

* Pada mode bawaan **`Money`** (nilai bawaan `50` dalam mata uang akun), EA menunggu hingga **total *floating profit* gabungan pada siklus tersebut mencapai minimal 2× dari nilai uang yang diisi** (misalnya minimal `100` apabila target diisi `50`). Begitu tercapai, EA menghitung porsi lot yang setara dengan keuntungan sebesar nilai target tersebut lalu menormalisasi atau membulatkannya ke kelipatan volume broker terdekat sebelum mengeksekusi penutupan sebagian.
* Pada mode **`%REWARD`**, angka yang Anda isi merupakan persentase dari total volume lot yang ingin ditutup sebagian, sedangkan pada mode **`FIXED LOT`**, angka yang Anda isi adalah ukuran lot tetap yang akan ditutup. Pada kedua mode ini, *Partial Close* terpicu ketika total *floating profit* telah mencapai minimal **1× total risiko awal (RR 1:1)**, dengan pengaman otomatis batas atas di 80% estimasi total profit TP apabila target TP dibuat sangat pendek.

Apabila posisi dibuka menggunakan **Multi-TP** (beberapa posisi dalam satu siklus), EA menghitung total *floating profit* bersama-sama dan membagi volume penutupan secara **proporsional** ke seluruh posisi terbuka. Jika ukuran lot di tiap tier mencukupi (minimal dua kali `min_lot` broker), masing-masing tier dikurangi secara proporsional sambil menyisakan minimal `min_lot`. Namun jika seluruh tier berada di ukuran `min_lot` (misalnya TP1 `0.01` lot dan TP2 `0.01` lot), EA secara cerdas **menutup tier terdekat terlebih dahulu (TP1) untuk merealisasikan target profit sebagian sambil tetap membiarkan tier terjauh atau *runner* (TP2) terus berjalan**. Apabila hanya tersisa satu posisi dengan ukuran `min_lot`, *Partial Close* dilewati secara aman agar tidak menutup habis 100% posisi. Riwayat *deal* juga diperiksa ketika EA dimuat ulang sehingga *Partial Close* tidak pernah terjadi dua kali pada siklus yang sama.

---

## 7. Pengawalan Lanjutan oleh Mesin Auto Trail (EWMA True Range)

Di tab **EXIT**, **BE: ON/OFF** (kunci open ± spread), **SLTP: ON/OFF** (extend + triple defense), dan **REJ: ON/OFF** (rejection kill-switch mandiri, minimal 1R, dapat jalan meski SLTP OFF) mengatur mesin secara terpisah. Setelah **partial** pada posisi **tanpa TP**, SL otomatis ke BE ± spread (terpisah dari saklar BE). Saat **BE** dan/atau **SLTP** aktif, setiap posisi terbuka ikut dikawal oleh mesin trailing berbasis volatilitas *EWMA True Range* secara independen di setiap tier. Pada tahap awal, Stop Loss diamankan ke titik Break-Even (`Open ± Spread`) baik melalui mode **`BE: PROX`** (ketika sisa jarak ke TP tinggal `<= 20%` dan keuntungan sudah menempuh minimal `80%` target, dengan fallback otomatis ke jarak SL awal atau `1,5×` EWMA TR bila `TP = 0`) maupun melalui mode **`BE: PROF`** (ketika keuntungan berjalan mencapai kelipatan `xTR` terhadap *snapshot* EWMA TR awal dan EWMA TR berjalan, dengan penguncian langsung pada lonjakan lilin impulsif serta batas maksimal 75% jarak TP). Proteksi Break-Even ini bersifat satu arah sehingga tidak akan memundurkan Stop Loss yang sudah Anda geser manual ke zona profit maupun mengirim ulang alert saat EA dimuat ulang; namun jika Anda sengaja menarik Stop Loss kembali ke area rugi, EA memberi masa jeda tenang selama **15 detik** sebelum kembali memantau.

Selanjutnya, khusus pada posisi tunggal atau posisi dengan **target TP terjauh (*runner*)** dalam Multi-TP — agar TP1 selalu aman terealisasi tunai — EA memantau peluang **perpanjangan target (`TP Extension`)**. Perpanjangan hanya dilakukan jika tiga syarat terpenuhi serentak: sisa jarak ke TP sudah berada di zona `EXT%` (bawaan `<= 20%`), rangkaian lilin profit tanpa terputus hingga 4 lilin ke belakang (*Unbroken Profit Leg*) mencetak *Relative Volatility* minimal sebesar `RELVOL` (bawaan `1,25×`), dan lilin berjalan tidak sedang membentuk jarum penolakan besar (`> 50%` rentang lilin). Saat perpanjangan terjadi pada siklus pertama, Stop Loss seketika dinaikkan ke **Batu Loncatan 50%** di tengah jarak antara harga buka dan target TP sebelumnya.

Begitu target TP diperpanjang, aktiflah pertahanan tiga lapis pasca-ekstensi. Pertama, **Guaranteed Floor** segera menaikkan Stop Loss ke *Sub-Floor* begitu harga menyentuh TP lama, lalu menguncinya **100% tepat di level TP lama** setelah harga menembus bersih melewati bantalan penetrasi. Kedua, **Decaying Target** menjaga tren yang mulai melambat agar tidak berbalik tanpa hasil: apabila setelah sejumlah lilin (bawaan `4` lilin) target baru belum tersentuh, garis TP perlahan meluruh mendekati harga pasar sebesar sepertiga sisa jarak di setiap pembukaan lilin baru tanpa pernah turun melewati lantai TP lama. Ketiga, **Rejection Kill-Switch** memantau penutupan lilin (*Bar 1*): apabila terbentuk ekor penolakan tajam yang berlawanan dengan arah transaksi sementara posisi masih berada dalam kondisi profit, EA segera menutup posisi di harga pasar guna mengunci keuntungan sebelum pembalikan lebih jauh terjadi.

Notifikasi push per jenis (tombol header PUSH: [x] OPEN / SL / TP / PARTIAL (persist v16+)) plus pop-up Alert. Seluruh kejadian penting — mulai dari pembukaan order lengkap dengan komentar broker adaptif `<= 31` karakter, eksekusi *Partial Close*, penguncian Break-Even, perpanjangan TP, penguncian lantai SL, peluruhan target, hingga *Kill-Switch* — dikirimkan melalui pop-up *Alert* terminal, notifikasi *Push* ke ponsel, dan catatan di tab *Experts* MetaTrader 5.

---

## 7.5 Rantai SL-REV (stop kebalikan, ExpV2-style)

Fitur ini **hanya** reversal **ANY/COMBO**, bukan **GRID**. Nyalakan per rule di tab **2. SIGNAL** (`SL-REV: ON`). Bawaan global input EA (`InpSlReverseStopOn`) menentukan nilai awal rule baru; child **Detected** mengikuti parent.

Setelah EA membuka posisi **market** dari sinyal (lot agregat tier di siklus itu), EA menyimpan jarak harga **entri → SL** dan **entri → TP** (jika TP posisi terisi saat buka). Lalu EA memasang **satu** pending **BUY STOP** atau **SELL STOP** lawan arah pada **harga SL** posisi tersebut. Komentar pending memuat pola `R<n> REV G<cycle>`.

| Aspek | Perilaku |
|--------|----------|
| **Lot** | Setiap kaki reverse = **lot kaki sebelumnya × 1,5** (`InpSlReverseRiskMult`), dibulatkan step broker (contoh 0,04 → 0,06 → 0,09 → …). **Khusus:** lot entri EA = **min simbol** (mis. 0,01) → reverse pertama **0,02** (bukan 0,015). |
| **SL/TP reverse** | Jarak **sama** dengan entri EA pertama, diukur dari harga trigger/open kaki reverse (bukan hitung ulang mode SL rule). |
| **Margin** | Sebelum kirim pending, EA memperkirakan **free margin pasca-SL** posisi siklus lalu **menurunkan lot** jika perlu agar pending tidak ditolak *not enough money*. |
| **Satu pending** | Hanya satu STOP reverse aktif per rule; pending lama diganti saat kaki baru terpasang. |

**Rantai:** STOP terisi → posisi reverse + SL/TP → STOP berikutnya di **SL** posisi itu, arah bergantian, lot terus ×1,5 dari lot kaki yang baru terisi.

**Akhir siklus** — EA membatalkan pending `REV` yang masih menggantung (dua jalan **terpisah**):

1. **Take Profit:** broker melaporkan penutupan dengan alasan **TP** pada deal siklus (profit boleh **di bawah 1R**, misalnya RR < 1).
2. **Net ≥ 1R:** total profit+swap+komisi semua deal siklus tersebut (setelah posisi tutup, misalnya trail, manual, SL) mencapai minimal **1× risiko uang** entri EA pertama.

**Hentikan rantai manual:** jika Anda **menghapus** pending `R# REV` dari chart/terminal saat chain masih aktif, EA tidak memasang STOP reverse lagi untuk siklus itu (posisi terbuka tetap dikelola seperti biasa). Hapusan internal EA saat TP/1R **bukan** dianggap aksi manual.

**Geser SL posisi:** ubah SL pada posisi entri EA atau hasil fill REV dalam siklus chain → pending `REV` **pindah** ke SL baru; jarak rantai berikutnya = jarak **open↔SL terakhir** pada posisi itu.

**Akhiri chain (hapus `REV`):** TP broker, net siklus ≥ **1R**, posisi siklus **flat**, SL kena di **BE/profit** (net ≥ 0), atau SL posisi digeser ke **BE/profit** (manual/trail EA). Geser SL ke BE/profit **menghentikan** reverse (bukan memindahkan `REV`). Setelah reattach EA: `REV` tanpa posisi siklus dibersihkan otomatis.

Log contoh di **Experts:** `[SL-REV STOP] Rule #… lot=… (ref … x1.50)`.

---

## 8. Mode GRID: basket grid + martingale dalam price bound

Bab ini **terpisah** dari reversal §3–§7. Satu aturan hanya memakai **satu** mode sinyal: **ANY**, **COMBO**, atau **GRID**.

Putaran tombol **MODE:** **ANY → COMBO → GRID** ada di tab **2. SIGNAL**. Perilaku layer, martingale, dorongan (thrust), dan tutup basket mengadaptasi **ThrustGrid** — baca [`ThrustGrid_EA/PRD.md`](ThrustGrid_EA/PRD.md) dan [`ThrustGrid_EA/Intensi.md`](ThrustGrid_EA/Intensi.md) untuk intensi bisnis (profit modest per siklus, tidak tamak saat impuls searah, jangan menambah layer saat impuls kuat melawan, tutup kolektif saat pemicu kuat). Dokumen ThrustGrid **tidak diubah**; MultiRule mengganti **zona HTF** dengan **price bound** Anda (+ grace 1,5× TF dan **DELAY MODE** hanya untuk **layer pertama**). Stub dorongan + tutup basket ada **di dalam** `MultiRuleAutoTrader.mq5` (bukan file `Include` terpisah); folder `Include/ThrustGrid/` hanya untuk EA ThrustGrid standalone.

Di form GRID, label arah **BUY** / **SELL** (bukan “Only”) = **leg pembuka** basket; recovery berlawanan mengikuti gate thrust/counter, bukan flip instan karena rugi. **MAX LAYER** menggantikan kuota **MAX** reversal di tab **1. TRADE**. Tab **3. EXIT** berisi target **basket TP**, trailing basket, skor **cut** / **block** thrust, dan SL darurat basket (bukan RR per tiket). Tab **1. TRADE** / **3 tab** (CYCLE digabung ke TRADE) menyembunyikan **PARTIAL**, **ENTRY MULT**, dan **MULTI TP** reversal.

Siklus kerja: layer pertama setelah bound/delay lolos; layer berikut jika jarak **step** (ATR × pengali, melebar per **EXP**) terpenuhi dan thrust belum memblokir layer baru. Lot naik per **MULT** martingale hingga batas **MAX LAYER**. Setelah basket flat (profit, cut, atau guard), EA menunggu pemicu baru dalam bound. **Hedge ON** (posisi lawan sebagai rem parsial) belum default di UI; definisi di [`RuleDocs.md`](RuleDocs.md).

**Detected + GRID:** parent **DETECTED** dengan mode **GRID** mendapat default grid ketat (**max layer 6** saat tombol **DETECTED**); child mewarisi parameter grid dari parent, bound dari pending seperti **§9**.

---

## 9. Detected Mode: mendeteksi pending manual Anda

**Detected Mode** menghubungkan pending order **manual** Anda (magic `0`) dengan aturan reversal EA. Anda tidak perlu mengetik *Price Bound* sendiri untuk setiap pending: EA membaca harga dan tipe order, lalu membuat **aturan anak (child rule)** yang mengeksekusi sinyal sesuai template aturan **induk (parent)**.

### 9.1 Menyalakan aturan induk

1. Pilih **`DETECTED`** di baris arah — form mengisi default induk reversal: **MAX UNL**, **TP RR 1.2**, **CONT NoBE**, **Multi-TP 1**, **TRAIL OFF**, **DELAY TF CLOSE**, **PARTIAL OFF**, **Start Guard timer 00:00**. Jika mode sinyal parent **GRID**, default grid (layer, mult, basket) diterapkan dengan **max layer 6** pada parent. Simbol default **`ALL`** (cakupan scan semua simbol akun); bisa diubah ke simbol tunggal (mis. `XAUUSD`).
2. Di baris **BOUNDS**, siklus jenis pending yang di-adopt: **Limit & Stop** (default), **Limit Only**, atau **Stop Only** (berlaku buy dan sell).
   Token internal `DET:LS`/`DET:LIM`/`DET:STP` hanya milik **Detected**. Saat Anda kembali ke arah **BUY & SELL / BUY ONLY / SELL ONLY**, kedua *Price Bound* yang masih membawa token itu otomatis direset ke **`ALL`** agar rule tetap bisa membuka posisi.
3. Tekan **`+ ADD AUTO TRADER RULE`**. Parent ditandai **`*`** dan tipe **`DET PARENT`**, arah kolom **`DETECTED`**.

Volume atau risiko pada pending manual **tidak dipakai**. Begitu child masuk sistem (sinyal EA membuka posisi, atau penanda terisi), lot, SL, TP, trail, dan partial mengikuti **parent**.

Kuota entri **child** (kolom `MAX` pada baris `└`) **mengikuti parent** saat child pertama dibuat: parent **`MAX = N`** → child mulai **Nx**; parent **UNL** → child mulai **1x**. Level = simbol + tipe pending + **harga persis sama** + **SL/rentang sama** (keduanya tanpa SL, atau SL identik untuk bound rentang).

**Menambah kuota tanpa rule baru:** pasang lagi pending manual di **titik yang sama** (sesuai level di atas) → EA **`max_orders` child +1**, komentar penanda diperbarui (`2x`, `3x`, …), **tanpa** baris child ganda.

Komentar penanda (maks. **31** karakter) memuat **bound + TF + kuota**, mis. `DET >4070 M5 2x` atau `DET 4040-4078 M5+M1 3dx`. Jika Anda mengisi **TP** pada pending manual, EA menyimpan **TP Target** untuk posisi sinyal child; komentar penanda memakai prefix **`DET/`** (garis miring setelah DET, bukan spasi) sebagai penanda ada target, mis. `DET/>4070 M5 2x`. Tanpa TP target eksplisit tetap **`DET `** + bound seperti biasa. Di **tabel rule**, baris child menampilkan **harga TP** di kolom SL:TP (bukan label `TGT`). Setelah kuota habis atau menang perlombaan multi-parent, child/penanda grup dibersihkan. Level baru (harga atau tipe beda) → child baru **1×**.

### 9.2 Dari pending manual ke child rule

Setiap ±30 detik EA mencetak ringkasan di tab **Experts** (`Detected parent … pool=N` dan baris per pending dengan alasan `ADOPT`, `ea_magic`, `sym`, `bounds`, dll.). Jika `pool=0`, pending Anda belum masuk daftar terminal. Jika ada pending tapi bukan `ADOPT`, ikuti label alasannya.

Pending dari **HP** hanya bisa di-adopt jika **terlihat di tab Trade terminal PC** (akun login sama, sinkron server selesai). EA memindai pool order akun, bukan notifikasi HP.

Log `pool=N` = pending limit/stop (`OrdersTotal`). Posisi market terbuka masuk `pos` (`PositionsTotal`), **tidak** memicu adopt. Detected hanya pending manual.

Parent yang **ACTIVE** memindai semua pending manual yang memenuhi syarat:

| Yang dipindai | Yang diabaikan |
|---------------|----------------|
| `BUY LIMIT`, `SELL LIMIT`, `BUY STOP`, `SELL STOP` | Market order, stop-limit, pending EA lain (magic bukan `0`) |
| Simbol sesuai parent (`ALL` = semua simbol dapat di-adopt, bukan label instrumen MT5) atau simbol spesifik | — |

Untuk setiap pending (termasuk yang sudah ada saat EA dimuat ulang):

1. EA **menghapus** pending manual Anda setelah siap menggantinya.
2. Membuat **child rule** di bawah parent di tabel, dengan tanda **`└`** di kolom nomor.
3. Child mendapat arah otomatis: limit/stop beli → **BUY ONLY**, limit/stop jual → **SELL ONLY**.
4. Child mewarisi TF, sinyal, lot, SL, TP, trail, dan pengaturan lain dari **parent**.

### 9.3 Price Bound dari pending dan SL

| Pending user | Tanpa SL pada pending | Dengan SL pada pending |
|--------------|----------------------|-------------------------|
| Buy limit | `BUY BOUND`: harga **<** level pending | Rentang **min–max** antara harga pending dan SL |
| Sell limit | `SELL BOUND`: harga **>** level pending | Rentang **min–max** |
| Buy stop | `BUY BOUND`: harga **>** level pending | Rentang **min–max** |
| Sell stop | `SELL BOUND`: harga **<** level pending | Rentang **min–max** |

Lebar rentang (jarak pending–SL) **dipertahankan** saat bound digeser ke penanda berikutnya (§9.5). Anchor logis child tetap di harga pending saat adopt; bila bound berupa rentang, **jarak pemasangan penanda** (2×ATR) dihitung dari **ujung terjauh** rentang: sell limit dan buy stop dari **harga tertinggi** band, buy limit dan sell stop dari **harga terendah**, supaya penanda tidak terlalu dekat ke pasar.

Grace **1,5× timeframe** dan penguncian pasca-rugi (§4) tetap berlaku pada child seperti aturan biasa.

### 9.4 Penanda pending EA (marker)

**Dua TP:** **TP pending awal** = target sinyal (`detected_trade_tp_target`, `DET/`). **TP penanda** = pada order penanda EA (awal = harga pending); menggesernya mengubah **price bound** + komentar, bukan TP target sinyal.

Setelah adopt, EA membuka **pending penanda** sejenis dengan order Anda, **menjauh dari pasar** sejauh **2 × ATR(14)** penuh pada timeframe aturan dari titik acuan berikut: tanpa SL, acuan = harga pending; dengan SL (bound rentang), acuan = ujung terjauh rentang (sell limit / buy stop → tertinggi; buy limit / sell stop → terendah), lalu penanda ditempatkan **di atas** (sell limit, buy stop) atau **di bawah** (buy limit, sell stop) acuan itu. Handoff memakai aturan yang sama setelah anchor bergeser.

Penanda memakai magic EA (`882201`), lot minimal simbol, SL **50% ATR**, **TP penanda awal = harga pending** (bukan TP target sinyal). **Geser hanya TP penanda** (bukan entri/SL penanda) memperbarui **price bound** + komentar (`detected_bound_anchor`, persist v19). **Field TP pada pending manual** = TP Target sinyal + `DET/`. Komentar: §9 (`DET` vs `DET/`). Child **Detected** ikut toggle **SL-REV** parent jika Anda memakai rantai stop kebalikan (**§7.5**). Jika penanda terisi sebelum handoff, posisi itu tetap dikelola EA (trail, partial, dan seterusnya).

### 9.5 Handoff (belum ada sinyal)

Handoff adalah langkah EA memindahkan “tangga” level saat harga mendekati penanda tetapi child **belum** buka posisi dari sinyal: jarak dekat dihitung dari **yang terbesar** di antara 0,5×ATR, true range lilin terakhir yang sudah tutup pada timeframe aturan, dan kelipatan spread simbol; jika harga sudah hampir menempel (spread + beberapa poin), handoff langsung dijalankan. EA menghapus penanda lama, memindahkan anchor dan **Price Bound** ke harga penanda itu, lalu memasang penanda baru lagi sejauh **2×ATR** (dengan lantai jarak minimum agar tidak terlalu dekat), dan pola ini bisa berulang di semua simbol, termasuk kripto dan indeks.

### 9.6 Saat sinyal EA membuka posisi (perlombaan multi-parent)

**Multi-parent (race):** sinyal pertama yang buka posisi menang → semua penanda + child grup langsung dibersihkan. **Satu parent, kuota child > 1×:** tiap entri menghapus penanda dulu; child tetap sampai `orders` mencapai angka di komentar penanda (`2x`, dst.). **Menambah kuota** sebelum habis: pending lagi di level yang sama (§9.1).

### 9.7 Menghapus dan menonaktifkan

| Tindakan | Akibat |
|----------|--------|
| Hapus **parent** (`X`) | Semua child + penanda terkait dihapus |
| Hapus **child** | Penanda child dihapus, child hilang dari daftar |
| Hapus penanda manual (satu pun di grup) | Seluruh grup (penanda + child) dibersihkan selama belum ada posisi terbuka pada child tersebut |
| Beberapa **parent** (mis. dua `ALL`) + satu pending manual di suatu simbol | Satu siklus **shared**: pending dihapus sekali, lalu EA membuat **satu child + satu penanda per parent** yang match (aturan masing-masing parent: TF, sinyal, bound). Komentar penanda memuat **Price Bound** (mis. `>4070`) dan **TF** (`M5` atau `M5+M1` jika M1 fallback ON). Perlombaan saat harga masuk area bound: **sinyal mana yang pertama buka posisi menang** → semua penanda dan semua child group itu **langsung dihapus** (posisi pemenang tetap di market) |
| **PAUSED** parent | Tidak adopt pending baru |
| Posisi child habis (SL/TP/hapus) tanpa penanda | Child dihapus dari daftar |

### 9.8 Anti-gap sebelum tutup pasar

Sebelum pasar tutup (default **1 jam**), EA cek **jadwal trading per simbol** child Detected lewat data broker. Dalam window itu **pending penanda** (`DET…`) dibatalkan supaya tidak kena gap saat buka lagi. **Child rule** idle (tanpa posisi sinyal) **ikut dihapus** bersama penanda; parent Detected tidak direset. Posisi terbuka tidak disentuh. Simbol **24 jam** (crypto) yang tidak punya jadwal sesi **tidak** dihapus hanya karena akhir pekan. Akhir pekan, libur, dan tutup awal (natal/tahun baru) mengikuti **jadwal simbol** broker, bukan satu jam global chart. Setelah pasar buka, penanda **tidak** otomatis dipasang lagi kecuali Anda nanti minta fitur itu.

Input EA: **DETECTED PRE-CLOSE** — ON/OFF dan lead menit (default 60).

Child tidak bisa diedit lewat `EDIT`. Pemindai jalan tiap tick dan tiap **2 detik** agar simbol di luar chart tetap terdeteksi. Menyimpan parent **DETECTED** baru langsung memicu pemindaian; **re-attach chart tidak diperlukan** selama EA aktif dan **Algo Trading** ON.

**Re-attach dan EDIT parent:** saat EA dipasang ulang, penanda setiap child dihitung lagi dengan ATR terbaru, tetapi hanya digeser bila jarak barunya **lebih jauh** dari price bound; jarak yang sama atau lebih dekat dibiarkan. Child juga menyegarkan diri mengikuti parent terbaru (termasuk setelah parent di-EDIT) tanpa mengulang mekanisme yang sedang berjalan. Semua pembaruan itu dilewati selama harga masih **di dalam price bound** atau masih dalam **toleransi 1,5× TF**; EA menunggu keluar dan melewati batas tersebut sebelum menyesuaikan.

---

## 10. FAQ singkat

**Mengapa aturan tidak masuk padahal sinyal terlihat valid di chart?**  
Start Guard mungkin masih aktif, harga keluar dari *Price Bound* tanpa grace, mode `TF CLOSE` menunggu lilin tutup, atau syarat realtime tidak terpenuhi di detik eksekusi.

**Apakah EA menyentuh order manual?**  
Untuk aturan biasa: tidak, hanya magic `882201`. **Detected Mode** sengaja menghapus pending manual yang dipindai dan dapat membuka penanda/posisi dari penanda.

**Bagaimana pakai Detected Mode dengan pending di HP?**  
Parent arah **`DETECTED`** + simbol **`ALL`** (cakupan seluruh akun, bukan chart `ALL`) atau simbol spesifik. Pending manual (bukan magic EA) di perangkat mana pun akan di-adopt. EA menyembunyikan `ALL` dari indikator seperti Stochastic; pemindai pending tidak bergantung indikator itu.

**Mengapa child hilang sendiri?**  
Tidak ada penanda dan tidak ada posisi terbuka untuk rule child tersebut.

**Apa beda GRID dengan reversal ANY/COMBO?**  
Reversal menunggu sinyal lilin (ENG/HMR/STOCH/BDx2) dan biasanya SL/TP per posisi. **GRID** mengumpulkan banyak layer dalam bound dengan martingale dan menutup **satu basket**; rujukan bisnis [`Intensi.md`](ThrustGrid_EA/Intensi.md), implementasi zona diganti bound MultiRule.

**Kenapa pending `R# REV` masih ada setelah TP?**  
Perbarui EA ke build terbaru. Siklus harus berakhir lewat **TP** atau **net ≥ 1R**; keduanya membatalkan semua STOP reverse rule itu.

**Apakah TP selalu minimal 1:1?**  
Tidak. **TP** mengakhiri rantai SL-REV meski profit di bawah 1R. Syarat **≥ 1R** berlaku terpisah untuk penutupan non-TP (trail, manual, SL, dll.).

---

## 11. Peringatan risiko

Multi-rule dan Multi-TP dapat membuka **beberapa posisi sekaligus** pada simbol yang sama. **SL-REV** dapat memperbesar lot tiap kaki (×1,5) hingga margin habis jika harga bergerak berlawanan berulang. Detected Mode dapat **menghapus pending Anda** dan membuka penanda tambahan. Trail dan partial close tidak menghilangkan risiko gap atau spread melebar. Parameter default adalah titik awal uji demo, bukan rekomendasi ukuran posisi untuk akun Anda.
