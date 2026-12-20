# Panduan Pengguna Stop-Reverse Auto Trader (User Manual)

**Stop-Reverse Base** (`StopReverse_base.mq5`) mengotomasi pola klasik: buka posisi reversal, pasang **Stop Order kebalikan** di area SL, bagi risiko **2/3 + 1/3 runner**, dan naikkan skala Martingale hanya saat siklus loss, dengan filter tick realtime dan preview tangga risiko di dasbor. State siklus tersimpan per akun (`SRAT_Rules_<NomorAkun>.bin`).

Panduan ini membantu Anda memasang EA, membaca dasbor, dan mengatur aturan tanpa salah paham tentang gelombang `W0/W1` atau pemicu Stop Order.

---

## Untuk siapa EA ini?

- Trader yang sudah paham **stop-reverse + Martingale terkendali** (bukan martingale tanpa batas `Max Loss`).
- Yang ingin **satu chart** mengelola banyak simbol/rule dengan notifikasi MT5 Mobile.
- Akun **Hedging** (wajib untuk split 2/3 dan 1/3).

Strategi ini bisa membebani margin saat gelombang loss. Selalu set `MAX LOSS` dan uji di demo.

---

## Dalam panduan ini

| Bagian | Topik |
|--------|--------|
| §1 | Dasbor, Magic `883301`, persistensi |
| §2 | Start Guard, delay, price bound |
| §3 | Sinyal + Tick Flow + Safety |
| §4+ | Stop-reverse, Martingale, runner, BE |

**Versi lain:** [`DifferenceBetweenVersion.md`](DifferenceBetweenVersion.md).

---

## 1. Persiapan Akun, Pemasangan di Satu Chart, dan Mengenal Dasbor

Stop-Reverse Auto Trader dirancang agar Anda cukup memasangnya pada **satu chart saja** dengan opsi *Allow Algo Trading* aktif, lalu mengendalikan banyak simbol dan timeframe sekaligus dari satu dasbor. EA memakai identitas **Magic Number** khusus (bawaan `883301`) sehingga hanya mengelola posisi dan pending order miliknya sendiri tanpa menyentuh transaksi manual maupun transaksi EA lain.

> **Syarat Penting Akun:** EA ini membutuhkan akun MetaTrader 5 bertipe **Hedging**. Ketika membuka posisi dan memasang dua pending Stop Order kebalikan dengan target berbeda (2/3 dan 1/3) di harga yang sama — maupun saat menjalankan Continuation Mode — akun Hedging diperlukan agar setiap entri tercatat sebagai posisi terpisah. Jika dipasang di akun *Netting*, dasbor akan menampilkan peringatan merah di bagian bawah form.

Tampilan dasbor terbagi ke dalam tiga area utama yang saling terhubung secara langsung:

* **Baris Atas (Header & Kendali Cepat):** Menampilkan saklar utama `ALL ACTIVE` / `ALL PAUSED` di pojok kanan atas untuk menjeda atau menyalakan seluruh EA seketika (hanya menjeda sementara tanpa mereset siklus Martingale yang sedang berjalan), serta **tiga tombol centang Push Notifikasi MT5 Mobile** (`[x] OPEN`, `[x] SL (MAX)`, dan `[x] TP (MONEY)`) yang ketiganya aktif secara bawaan dan bisa dinyalakan atau dimatikan secara terpisah kapan saja.
* **Area Kiri (Form Aturan) & Area Kanan (Live Preview & Tangga Martingale):** Setiap perubahan nilai yang Anda ketik atau tombol yang Anda klik di form kiri akan langsung memperbarui ringkasan simulasi di kotak kanan — lengkap dengan perkiraan jarak SL/TP, ukuran lot dasar, simulasi tangga Martingale dari gelombang pertama hingga batas *Max Loss* (beserta pecahan 2/3 & 1/3 dan **estimasi *Net Recovery*** tiap gelombang yang otomatis berubah merah bila kombinasi `MART x` dan `RR` tidak cukup menutup kerugian sebelumnya), status filter tick terakhir, pengaman spread, dan status notifikasi.
* **Area Bawah (Tabel Daftar Aturan):** Menampilkan semua aturan aktif maupun terjeda beserta status gelombang, hitungan kekalahan beruntun (`W0 L:0/4`, `W2 L:2/4`), atau hitung mundur jeda pasca-Max-Loss (`CD 04:32`), tombol `ACTIVE`/`PAUSED`, `EDIT`, hapus (`X`), serta navigasi halaman `< PREV` dan `NEXT >`. Kapan pun Anda menekan tombol status rule secara manual dari `PAUSED` kembali ke `ACTIVE`, EA otomatis membatalkan pending Stop Order milik rule tersebut (jika ada), menghapus jeda *cooldown*, dan **mereset penuh siklus Martingale kembali ke awal (`W0 L:0/MaxLoss`, risiko 1×)**. Setiap aturan memiliki ID unik permanen (`rule_id`) sehingga dua aturan berbeda timeframe pada simbol yang sama (misalnya XAUUSD M1 dan M15) berjalan terisolasi tanpa saling memblokir, dan menyunting pengaturan di tengah siklus tidak merusak siklus Martingale yang sedang berjalan. Seluruh konfigurasi aturan, pilihan notifikasi, maupun **status siklus Martingale aktif beserta akumulasi kerugiannya** otomatis tersimpan ke file biner versi 2 per nomor akun (`SRAT_Rules_<NomorAkun>.bin`, tetap kompatibel membaca versi 1) dan langsung direkonstruksi ulang dari posisi serta pending order broker saat terminal dimuat ulang.

---

## 2. Menyusun Aturan, Timeframe, Start Guard, dan Mode Delay

Saat menyusun aturan baru di form kiri, Anda menentukan:

1. **Simbol & Arah:** Ketik simbol pada kolom `SYMBOL` (EA otomatis mencocokkannya dengan *Market Watch*) dan pilih arah transaksi (`BUY & SELL`, `BUY ONLY`, atau `SELL ONLY`).
2. **Timeframe (`TF`):** Diisi dalam satuan menit (`1` untuk M1, `5` untuk M5, `15` untuk M15, `30` untuk M30, `60` untuk H1, `240` untuk H4, `1440` untuk D1). **Seluruh perhitungan volatilitas ATR dan pengaman posisi selalu mengikuti timeframe aturan apa adanya** — termasuk aturan **M1** yang benar-benar memakai **ATR M1**, bukan M5.
3. **Batas Siklus (`MAX CYCLES`):** Isi `0` atau `UNL` untuk berjalan terus tanpa batas, atau isi angka (misal `1`) agar aturan otomatis berubah menjadi `PAUSED` setelah membuka sejumlah siklus awal tersebut.
4. **Start Guard (`START`):** Setiap aturan baru, hasil suntingan, atau aturan yang dinyalakan ulang ditahan terlebih dahulu sebelum boleh mengeksekusi sinyal:
   * Mode **`TIMER`** (bawaan `01:00`): menghitung mundur menit dan detik tetap; isi `00:00` jika ingin langsung aktif tanpa jeda.
   * Mode **`JAM WIB`**: memakai jadwal jam Waktu Indonesia Barat (`HH:MM:SS` UTC+7). Jika jam tersebut sudah terlewati pada hari berjalan, aturan langsung siap memantau pasar.
5. **Mode Delay (`DELAY`):**
   * **`% TF PROGRESS`** (bawaan `30%`): membaca lilin berjalan (*live candle*) begitu umur lilin mencapai persentase tersebut dari durasi timeframe aturan (isi `0` untuk evaluasi instan sejak awal lilin).
   * **`TF CLOSE`**: hanya mengevaluasi lilin yang baru saja tertutup penuh (*Bar 1*) agar sinyal benar-benar terkonfirmasi pada penutupan lilin.
6. **Price Bound (`BUY BOUND` & `SELL BOUND`):** Bisa diisi `ALL` (bebas di harga mana saja), operator perbandingan (`< 1.0850`, `>= 2650`), atau rentang harga inklusif (`2640-2660`). Apabila harga sempat masuk ke area *Price Bound* lalu keluar, berlaku masa toleransi selama **1,5× durasi timeframe aturan** sebelum hak entri dicabut hingga harga masuk kembali.

---

## 3. Tiga Sinyal Reversal & Filter Orderflow Tick Real-Time

Ketika seluruh gerbang waktu dan area harga terpenuhi, EA memeriksa sinyal pembalikan arah yang Anda centang pada baris `SIGNALS`:

* **Strong Engulfing (`ENG`):** Mendeteksi lilin pembalikan dengan badan yang lebih besar dari lilin sebelumnya, menyapu batas ekstrem lawan, dan menembus struktur lilin sebelumnya.
* **Strong Hammer / Shooting Star (`HMR/SS`):** Mendeteksi lilin penolakan tajam dengan ekor penolakan minimal 55% dari rentang total lilin, ekor berlawanan maksimal 15%, batas badan berlawanan maksimal 25%, serta sapuan harga ekstrem lilin sebelumnya.
* **Stochastic + Heikin Ashi (`STOCH+HA`):** Memadukan kondisi jenuh Stochastic (14,1,3 di bawah 20 untuk beli atau di atas 80 untuk jual) yang mulai berbelok arah bersama pelemahan ukuran atau perubahan warna lilin Heikin Ashi. Khusus pada timeframe **M5 ke atas**, sinyal ini tetap mewajibkan konfirmasi jenuh jual (*oversold*) atau jenuh beli (*overbought*) pada timeframe **M1** dalam tiga lilin terakhir.

Pada mode **`ANY (OR)`**, cukup satu sinyal terpilih yang valid untuk memicu entri. Pada mode **`COMBO (AND)`**, sinyal `ENG` maupun `HMR/SS` wajib terkonfirmasi serentak oleh `STOCH+HA`.

### Filter Orderflow & Tick Real-Time (`TICK FLOW`)

Sebagai syarat tambahan yang bekerja sebagai **satu kesatuan** saat hendak membuka posisi (dan dapat dimatikan atau dinyalakan langsung lewat tombol `ON`/`OFF` pada baris `TICK FLOW` di UI), EA memastikan ketiga hal berikut terjadi bersamaan dalam jendela waktu real-time (`WIN(s)`, bawaan `10` detik):

1. **Ketidakseimbangan Bid & Ask Real-Time (`IMB`, bawaan `1.30×`):** EA terlebih dahulu membaca volume antrean Bid vs Ask dari *Depth of Market* (DOM) jika broker menyediakannya. Apabila broker tidak menyediakan data volume DOM (umum pada sebagian instrumen CFD/Forex), EA otomatis beralih membaca rasio tekanan *buy-tick* vs *sell-tick* secara real-time dalam jendela waktu tersebut searah dengan rencana entri.
2. **Lonjakan Tick Volume (`VOLx`, bawaan `1.50×`):** Total aktivitas tick volume pada jendela waktu terbaru wajib melonjak minimal sebesar kelipatan yang ditentukan dibanding rata-rata lima jendela waktu sebelumnya.
3. **Peningkatan Tick Speed (`SPDx`, bawaan `1.50×`):** Kecepatan kedatangan tick per detik pada separuh jendela terbaru wajib meningkat minimal sebesar kelipatan yang ditentukan dibanding kecepatan dasar sebelumnya.

Apabila tombol `TICK FLOW` diubah ke `OFF`, seluruh gerbang filter tick ini dilewati dan entri murni mengikuti sinyal serta batas harga. Khusus ketika **`TF CLOSE` dan `TICK FLOW` dipakai bersamaan**, EA tidak langsung menghanguskan sinyal valid dari lilin yang baru tutup (`Bar 1`) pada detik ke-0 pembukaan lilin baru — melainkan memberi jendela konfirmasi singkat sepanjang `WIN(s)` detik pertama lilin baru (maksimal separuh durasi timeframe) agar lonjakan tick yang muncul beberapa detik setelah penutupan lilin tetap dapat tertangkap.

### Pengaman Anti-Pingpong & Spread (`SAFETY`)

Untuk mencegah EA membuka siklus baru pada pasar *sideways* yang terlalu sempit atau saat spread melebar tajam (misalnya pada jam *rollover* atau sesi sepi di M1), tersedia baris **`SAFETY`** di form UI yang hanya menyaring pembukaan siklus baru (tidak pernah memblokir pemasangan Stop Order pelindung pada siklus yang sudah berjalan):

* **`MIN SL/SPD` (bawaan `3.0`, isi `0` untuk mematikan):** Menolak entri awal jika jarak Stop Loss lebih sempit dari kelipatan spread saat itu.
* **`MAX SPD(p)` (bawaan `0` / nonaktif):** Batas maksimum spread dalam satuan pip (*Smart Pip Engine*) yang diizinkan saat membuka entri awal.
* **`MAXLOSS CD(m)` (bawaan `5` menit, isi `0` untuk mematikan):** Masa jeda otomatis setelah aturan terkena batas `MAX LOSS`, agar EA tidak langsung masuk kembali di zona *choppy* yang sama. Sisa waktu jeda tampil langsung di kolom `CYCLE/LOSS` (`CD MM:SS`) dan otomatis dibersihkan apabila Anda mengaktifkan ulang atau menyunting aturan secara manual.

---

## 4. Mekanisme Stop Order Kebalikan, Martingale 3×, dan Pembagian Entri

Inilah inti otomatisasi dari Stop-Reverse Auto Trader:

1. **Entri Awal (Gelombang 0 — Risiko 1×):**
   * Saat sinyal valid (misalnya **SELL**), EA membuka posisi SELL di harga pasar dengan **Stop Loss bawaan `100% ATR` (TF Rule)** dan **Take Profit bawaan `1:1`**.
   * Begitu posisi awal terbuka, EA langsung memasang **Pending Stop Order kebalikannya** (**BUY STOP**) tepat di area **SL posisi awal**, dengan **SL milik Stop Order tersebut diletakkan di titik entri posisi pertama**.
2. **Ukuran Risiko Martingale & Pembagian 2 Entri:**
   * Total risiko Pending Stop Order kebalikan adalah **3× risiko posisi terakhir** (dapat diubah melalui kolom `MART x`, bawaan `3.0`).
   * Stop Order ini otomatis dibagi menjadi **2 entri terpisah** pada harga pemicu yang sama (jumlah pecahan dapat diubah di kolom `SPLIT`, bawaan `2`):
     * **Entri Utama (porsi 2/3):** Target TP mengikuti rasio **RR** aturan (misalnya `1:1`). Karena 2/3 dari 3× sama dengan `2×` risiko dasar pada RR `1:1`, bila Entri Utama menyentuh TP maka kerugian gelombang sebelumnya langsung tertutup dan menghasilkan laba bersih.
     * **Entri Sisa / *Runner* (porsi 1/3):** Jika tombol **`RUNNER 1/3`** disetel ke **`2x RR`** (bawaan), target TP-nya dipasang pada **2× rasio RR** (misalnya `1:2`). Jika tombol diklik ke **`NO TP`**, Entri Sisa dibuka tanpa batas Take Profit (`TP = 0`).
     * *(Apabila nilai `SPLIT` diubah menjadi `1`, seluruh risiko dipasang dalam satu Stop Order tunggal tanpa runner; apabila diisi `> 2`, porsi utama 2/3 dibagi merata ke entri-entri utama dengan TP = RR dan entri terakhir menjadi runner 1/3.)*
3. **Jika Stop Order Tereksekusi (Posisi Sebelumnya Kena SL):**
   * Posisi baru hasil Stop Order aktif menggantikan arah sebelumnya. Apabila terjadi *slippage* merugikan saat Stop Order terisi sehingga harga buka aktual bergeser menjauh dari SL, EA otomatis **menyesuaikan ulang (melebarkan) TP berbasis harga buka aktual** agar rasio RR bersih tetap terjaga untuk menutup kerugian sebelumnya (jika *slippage* menguntungkan, TP awal tetap dipertahankan).
   * EA lalu kembali memasang Pending Stop Order kebalikannya di area SL posisi baru tersebut (dengan SL di titik entri barunya) menggunakan risiko **3× dari posisi terakhir** (`1× → 3× → 9× → 27×`).
   * Pola berantai ini berhenti memasang Stop Order baru begitu gelombang yang aktif sudah berada di ambang batas **`MAX LOSS`** (bawaan **`4` kali kekalahan beruntun**). Artinya pada `MAX LOSS = 4`, urutan maksimalnya adalah Entri Awal (1×) + 3 tingkat Stop Order (3×, 9×, 27×).
4. **Jika Posisi Profit (TP Tercapai) & Perlakuan Entri Sisa (*Runner*):**
   * Begitu Entri Awal atau Entri Utama (2/3) menyentuh TP, EA **langsung menghapus seluruh Pending Stop Order** yang masih menggantung untuk siklus tersebut.
   * **Risiko langsung direset kembali ke awal (1×)** dan penghitung kekalahan beruntun kembali ke nol.
   * Jika masih ada **Entri Sisa (1/3)** yang berjalan, EA **wajib segera menggeser SL Entri Sisa ke titik Break-Even (`Harga Buka ± Spread`)** sehingga posisi tersisa tersebut menjadi bebas risiko.
   * Khusus jika Entri Sisa menggunakan mode **`NO TP`**, begitu keuntungan berjalannya mencapai **2,5× jarak TP Entri Pertama**, EA otomatis menaikkan SL Entri Sisa ke **harga TP Entri Pertama** untuk mengunci profit secara pasti.
5. **Jika Mencapai Batas Kekalahan Beruntun (`MAX LOSS`):**
   * Apabila kekalahan beruntun menyentuh batas `MAX LOSS` (bawaan 4× berturut-turut), EA membersihkan seluruh Pending Stop Order terkait, mengirim **Notifikasi SL** berisi total akumulasi kerugian dalam satuan mata uang akun, dan **mereset risiko kembali ke 1×** untuk peluang sinyal berikutnya.

---

## 5. Penentuan SL, TP, Risiko, Normalisasi Lot, dan Proteksi "No Money"

* **Mode Stop Loss (`SL MODE`):** Tersedia **`SL: ATR%`** (bawaan `100%` dari ATR timeframe aturan), **`SL: RANGE`** (jarak pips universal melalui *Smart Pip Engine* untuk Forex, Gold `$0.10`, Silver, Indeks, dan Kripto), serta **`SL: TARGET`** (harga statis khusus untuk BUY/SELL dengan *Safe Broker Fallback* otomatis jika harga pasar sudah melewati target).
* **Mode Take Profit (`TP MODE`):** Tersedia **`TP: RR`** (bawaan `1:1` dengan kompensasi spread bersih) dan **`TP: TARGET`** (harga target statis; bila kosong/terlewati pada Stop Order kebalikan, EA otomatis jatuh ke fallback RR agar Entri Utama tetap terlindungi target).
* **Mode Risiko (`RISK`):** Mendukung **`% RISK`** (persentase dari saldo akun terhadap jarak SL), **`Money`** (nominal tetap dalam mata uang akun seperti USD/USC/EUR), serta **`FIXED LOT`** (ukuran lot tetap).
* **Normalisasi & Mesin Anti "No Money":**
  * Seluruh perhitungan lot dibulatkan konservatif ke bawah mengikuti kelipatan `lot_step` dan batas minimum/maksimum broker agar risiko tidak melampaui batas.
  * **Proteksi Pembagian Lot Mini & Margin Ketat (*Auto-Merge*):** Jika total lot Stop Order lebih kecil dari `2 × min_lot` (atau sisa margin akun tidak sanggup menampung dua order sebesar `min_lot`), EA otomatis menggabungkan pecahan menjadi satu order Utama penuh agar tidak melanggar batas risiko maupun gagal terpasang.
  * Sebelum mengirim order majemuk (2/3 & 1/3), EA menskalakan seluruh pecahan lot secara proporsional terhadap *free margin* dan batas total volume simbol (`SYMBOL_VOLUME_LIMIT`).
  * Setiap order — baik Market Order awal maupun Pending Stop Order Martingale — melewati pemeriksaan `OrderCheck` dengan pencarian biner untuk menemukan lot terbesar yang benar-benar sanggup ditanggung margin. Bila pada detik eksekusi broker masih menolak dengan `NO_MONEY` atau `LIMIT_VOLUME`, EA otomatis menurunkan lot secara adaptif hingga 12 kali percobaan sampai order berhasil terpasang.

---

## 6. Continuation Mode Khusus SL di Zona Profit (`CONT`)

Pengaturan tombol `CONT` mengendalikan izin pembukaan siklus baru saat sudah ada posisi terbuka pada simbol yang sama:

* **`CONT: OFF` (Bawaan — Berurutan):** EA tidak membuka sinyal baru selama masih ada posisi terbuka maupun Pending Stop Order aktif pada simbol tersebut.
* **`CONT: ON (SL > PROFIT)`:** EA mengizinkan pembukaan entri lanjutan **hanya apabila seluruh posisi aktif milik EA di simbol tersebut searah dengan sinyal baru DAN Stop Loss-nya sudah benar-benar berada di zona profit** (untuk BUY: `SL > Harga Buka`; untuk SELL: `SL < Harga Buka`, misalnya setelah Entri Sisa di-BE ke `Open ± Spread` atau ke harga TP1). Selama masih ada posisi tanpa SL atau dengan SL di area rugi, entri lanjutan tetap diblokir meskipun transaksi sedang dalam keadaan *floating profit*.

---

## 7. Pengaman 3 Pilar untuk Posisi yang Sudah BE (`BE GUARD`)

Karena EA ini tidak menggunakan *Auto Trail* (*TP Extension*), pengawalan posisi yang sudah berstatus Break-Even mengambil **mekanisme pengaman** yang diadaptasi agar **bekerja penuh baik pada posisi bertarget TP maupun posisi `NO TP`**:

* **Guardrail Satu Arah & Jeda Manual 15 Detik:** SL yang sudah berada di area BE/profit tidak pernah dimundurkan. Jika Anda secara manual menarik SL kembali ke area rugi, EA memberi jeda tenang selama 15 detik agar tidak langsung bertabrakan dengan penyesuaian Anda.
* **Pilar 1 — Guaranteed Floor (Penguncian Lantai SL — Aktif untuk TP maupun No TP):** Mengunci lantai SL bertahap saat harga menembus level target acuan ditambah bantalan volatilitas. Pada Entri Sisa **`NO TP`**, setelah SL terkunci ke harga TP1 saat mencapai `2,5× TP1`, jika tren terus melaju lebih jauh (`3,5× TP1`, `4,5× TP1`, dst.) lantai SL ikut naik mengunci kelipatan TP1 berikutnya. Pada Entri Sisa bertarget `2× RR`, lantai SL mulai dikunci menuju level TP1 begitu harga menembus bersih level TP1.
* **Pilar 2 — Decaying Target (Khusus Posisi Bertarget TP):** Apabila posisi memiliki TP (`NO TP = OFF`) dan gagal mencapai TP setelah sejumlah lilin (bawaan `4` lilin sejak BE), garis TP diturunkan/dinaikkan mendekati harga pasar sebesar 33% sisa jarak di setiap pembukaan lilin baru tanpa melewati lantai SL/BE. Pada posisi **`NO TP`**, pilar ini otomatis dilewati.
* **Pilar 3 — Rejection Kill-Switch (Aktif Penuh Walau No TP):** Memantau penutupan lilin sebelumnya (*Bar 1*) pada timeframe aturan. Jika terbentuk ekor penolakan tajam yang berlawanan arah dengan posisi (ekor minimal 50% *True Range* dan minimal 2× ukuran badan atau lilin ditutup berbalik arah) sementara harga pasar masih berada di zona profit di atas BE, EA segera menutup posisi di harga pasar guna mengamankan keuntungan sebelum harga berbalik menyentuh titik BE.

---

## 8. Push Notifikasi ke MT5 Mobile

Pastikan fitur *Push Notifications* dan *MetaQuotes ID* Anda sudah aktif di pengaturan MetaTrader 5 (*Tools → Options → Notifications*). Di bagian atas dasbor EA tersedia tiga tombol centang yang berdiri sendiri (bawaannya semua dicentang):

1. **`[x] OPEN`:** Mengirim notifikasi ke ponsel setiap kali posisi dibuka (baik Entri Awal maupun tereksekusinya Stop Order Martingale Primary/Runner), lengkap dengan simbol, arah, nomor gelombang, lot, harga buka, SL, dan TP/No TP.
2. **`[x] SL (MAX)`:** **Tidak** mengirim pesan setiap kali satu posisi di tengah siklus terkena SL. Notifikasi SL **hanya dikirim ketika kekalahan beruntun mencapai batas `MAX LOSS`** (bawaan 4× berturut-turut), disertai **total kerugian akumulasi dalam satuan mata uang akun ("Money")** dan konfirmasi bahwa risiko telah direset ke awal.
3. **`[x] TP (MONEY)`:** Mengirim notifikasi saat posisi menyentuh Take Profit, wajib menyertakan **besaran profit bersih dalam satuan mata uang akun ("Money")** (termasuk perhitungan swap dan komisi), serta informasi pembersihan Stop Order dan status BE pada Entri Sisa jika ada.

---

## 9. FAQ singkat

**Mengapa Stop Order tidak terpasang setelah SL?**  
Spread, margin, atau filter Safety/Tick Flow bisa menolak. Cek tab Experts.

**Apakah posisi manual ikut Martingale?**  
Tidak. Hanya magic `883301` dan komentar rule EA.

---

## 10. Peringatan risiko

Martingale hingga `MAX LOSS` meningkatkan ukuran posisi saat rugi beruntun. Runner tanpa TP tetap bisa mengembalikan seluruh siklus ke rugi. Uji di akun demo hedging sebelum live.
