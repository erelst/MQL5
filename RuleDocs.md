# RuleDocs — gaya komunikasi USER ↔ AI dan dokumentasi

Dokumen ini berlaku untuk **percakapan Anda dengan asisten AI** (penjelasan, konfirmasi, rencana, `(no edit)` / tanya saja) **dan** untuk menambah atau menyunting **`multirule_user_manual.md`**, **`MultiRuleAutoTrader/README.md`**, serta teks UI. Ikuti gaya di bawah agar jawaban chat dan doc konsisten.

## Tujuan

Jawaban di chat: **langsung ke inti**, paragraf singkat mengalir, tanpa daftar panjang kalau satu kalimat user sudah merangkum. Manual dan README **untuk pengguna**, bukan spesifikasi engineer. Satu topik bisa dibaca atau didengar sekali jalan.

## Prinsip singkat

1. **Paragraf dulu.** Utamakan 1–3 kalimat yang mengalir. Tabel dan bullet hanya jika benar-benar memperjelas (misalnya matriks bound limit/stop).
2. **Satu kalimat inti.** Jika user bisa merangkum fitur dalam satu kalimat, doc mengikuti rangkuman itu dan menambah detail minimal di belakang.
3. **Nama singkat di UI.** Pakai label pendek di tombol/kolom/log (contoh **BDx2**). Penjelasan mekanisme di manual, bukan di label panjang.
4. **Pisahkan “apa” dan “kenapa API”.** Jangan isi manual dengan signature `CTrade`, versi file persist kecuali § yang memang tentang backup state. Di chat, API hanya saat debug atau user minta rinci.
5. **Bahasa Indonesia** untuk manual pengguna; istilah teknis MT5 (TF, lot, pending) boleh tetap seperti di terminal.
6. **Jangan membesar-besarkan.** Hindari ulang penjelasan yang sama di §2, §3, dan README. Satu paragraf otoritatif, sisanya merujuk.

## Khusus percakapan (chat)

### Pertanyaan vs pernyataan / perintah

Di dalam diri sendiri, bedakan **pertanyaan** (alur kode hari ini) dari **pernyataan/perintah** (aksi atau akibat perubahan). Di chat, **ikut bentuk pesan user**: jangan memaksa dua blok judul terpisah kalau user merangkai banyak topik dalam satu alur.

| Jenis isi | Cara jawab |
|--------|------------|
| **Pertanyaan** | Pahami kode, jelaskan alur sesuai arah pertanyaan. Tanpa poin-poin sebagai jawaban utama. |
| **Pernyataan atau perintah** | Jelaskan apa yang akan dilakukan atau apa yang belum ada, plus sebab-akibatnya. Tanpa poin-poin sebagai jawaban utama. |

**Ikatan antar-topik:** jika user dalam satu pesan menggabungkan tanya + perintah (satu alur cerita), jawabanmu juga **mengalir dan tersambung**: tiap topik boleh paragraf sendiri, tapi kalimat berikutnya merujuk topik sebelumnya (misalnya penjelasan partial mengarah ke rencana BE pasca-partial). **Terpisah tapi tetap terhubung** — bukan daftar jawaban yang tidak saling melihat.

Jika user sengaja memecah banyak bullet atau nomor, jawab dengan urutan yang sama, tetap paragraf mengalir per butir (bukan sub-bullet).

| Situasi | Cara jawab |
|--------|------------|
| User minta konfirmasi (*“Begitu kan?” / “Benar?”*) | **Ya/tidak** di kalimat pertama, lalu 1–2 kalimat penjelas jika perlu. |
| User bilang jawaban terlalu panjang | Rangkum seperti **Contoh F**; jangan mengulang bullet lama. |
| User minta `(no edit)` | Hanya jelaskan perilaku atau spec; **jangan** ubah kode/repo kecuali diminta lain. |
| User minta implement | Ringkas apa yang berubah **setelah** selesai; detail teknis minimal. |
| User pakai istilah sendiri (BDx2, handoff, delay untuk entri) | **Ikuti istilah user** di jawaban, selaraskan manual bila sama makna. |

Contoh A dan F lahir dari chat ini: AI yang panjang → user minta singkat → jawaban satu inti.

## Contoh gaya yang disukai (dari pemilik produk)

Gunakan sebagai **template nada dan panjang** di chat **dan** di manual, bukan salin mentah tanpa konteks.

### Contoh A — salah vs benar (delay BDx2, sebelum diselaraskan)

**Terlalu panjang (hindari sebagai jawaban utama di chat):**

> Penghitungan memang menggantung delay TF CLOSE; counter hanya maju saat mode close; entri melewati gate delay; mode % TF tidak memajukan counter dengan cara yang sama…

**Sesuai gaya (status / jawaban utama):**

> Saat ini entri **BDx2 tidak mengikuti Delay mode** (baik TF CLOSE maupun % TF): begitu syarat ≥2 kali terpenuhi dan harga masuk bound lagi, EA bisa buka posisi segera. Yang Anda maksud (masuk bound → baru entri setelah delay) belum berlaku sampai diubah di kode.

### Contoh B — perilaku yang diinginkan (BDx2 + delay, setelah diselaraskan)

> Untuk **BDx2**, hitungan siklus 2× selalu memakai **close** lilin (ANY: close biasa; COMBO: close Heikin Ashi). **TF Delay** hanya mengatur **kapan entri** boleh jalan setelah syarat terpenuhi: TF CLOSE = setelah close, % TF = setelah progres % (0% = paling awal di lilin itu).

### Contoh C — konfirmasi satu baris dari user

Jika user menulis:

> *TF Delay ini hanya untuk penentuan entrinya, bound siklus tetap memakai close. Benar?*

Jawaban chat dan manual mengikuti **struktur itu**: kalimat 1 = entri + delay, kalimat 2 = siklus + close. Detail “setengah kali” boleh satu paragraf terpisah di §3, bukan sub-bullet di jawaban konfirmasi.

### Contoh D — penamaan COMBO

> Di **COMBO**, entri dicatat sebagai **BDx2+HA**: penghitungan bound memakai close Heikin Ashi saja, **bukan** paket Stochastic + HA seperti ENG/HMR.

### Contoh E — rencana perubahan (satu paragraf)

> Rencananya: handoff diperketat dengan jarak dekat gabungan ATR, true range lilin tutup, dan spread; penanda tetap 2×ATR; yang berubah hanya kapan penanda digeser, bukan alur bound Detected.

### Contoh F — singkat saat user minta ringkas

User: *“tinggal bilang BDx2 instan tidak ikut delay”*

Jawaban chat: satu kalimat seperti contoh A/B, tanpa daftar lima penyebab.

## Istilah chat (hedge, counter — rencana GRID / ThrustGrid)

Gunakan definisi ini di chat dan manual MultiRule. **Rujukan resmi:** [`ThrustGrid_EA/PRD.md`](ThrustGrid_EA/PRD.md), [`ThrustGrid_EA/Intensi.md`](ThrustGrid_EA/Intensi.md) — **`Intensi.md` tidak diubah** saat fitur GRID ditambahkan ke MultiRule; manual §3.1 menjelaskan adaptasi (bound = zona).

| Istilah | Arti untuk user |
|--------|------------------|
| **Hedge OFF** | EA **tidak** membuka posisi lawan hanya untuk menahan rugi mengambang. Keluar/recovery lewat layer searah leg awal (jika masih diizinkan), **tutup basket**, atau **counter** (thesis baru, gate ketat). |
| **Hedge ON** | EA **boleh** membuka posisi **berlawanan sekaligus** dengan basket (biasanya **parsial**, mis. 50–70% net) sebagai rem saat dorongan mulai melawan. Bukan tutup semua dulu; eksposur bersih dikurangi sambil basket asli masih bisa hidup. |
| **Counter** | Siklus/thesis **baru** berlawanan dengan alasan kuat (dorongan REVERSING, dll.), **bukan** karena basket baru saja merah. |
| **Cut basket** | Tutup **kolektif** semua layer satu siklus GRID tanpa menunggu SL per tiket. |

### Contoh I — tanya dan perintah dalam satu alur user

User dalam satu pesan: *“Partial saya ON tapi tidak jalan, cek bugnya; kalau sudah partial tanpa TP harus BE otomatis.”*

Jawaban chat (satu alur, dua paragraf terhubung): paragraf pertama jelaskan **kenapa** partial bisa diam di kode sekarang (gate Money 2×, risiko snapshot, tracking); paragraf kedua lanjut **apa yang diubah** untuk BE setelah partial tanpa TP dan dampaknya ke trail — bukan blok “Pertanyaan” lalu “Perintah” yang terputus.

### Contoh G — konfirmasi hedge

User: *“hedge on itu buka posisi berbeda bersamaan?”*

Jawaban: **Ya**, satu kalimat inti (hedge ON = posisi lawan sekaligus sebagai rem), lalu beda OFF vs ON hanya jika user minta rinci.

### Contoh H — mode GRID vs ANY/COMBO

> **GRID** (mode sinyal ketiga): bab terpisah **§8** di [`multirule_user_manual.md`](multirule_user_manual.md); rujukan perilaku [`ThrustGrid_EA/PRD.md`](ThrustGrid_EA/PRD.md) + [`Intensi.md`](ThrustGrid_EA/Intensi.md). §3–§7 tetap reversal saja.

## Checklist saat menambah fitur baru

| Langkah | Tindakan |
|--------|----------|
| 1 | Di chat, konfirmasi perilaku dengan user ala contoh B/D bila perlu. |
| 2 | Tulis **satu paragraf** user-facing ke `multirule_user_manual.md`. |
| 3 | Satu kalimat di `MultiRuleAutoTrader/README.md` jika terlihat di dasbor. |
| 4 | Perbarui smoke di `test_autotrader.py` jika ada string/UI/persist wajib. |
| 5 | Hindari paragraf ganda antara README dan manual. |

## Yang tidak ditulis di manual pengguna

- Nama commit, hash build, catatan “belum compile di PC user”.
- Nama fungsi MQL5 tanpa terjemahan perilaku di chart.
- Daftar edge case engineer kecuali pengguna perlu tahu (misalnya penanda bisa terisi di simbol sangat cepat).

Di chat, commit hash boleh disebut singkat setelah implement; jangan jadikan commit narasi utama saat user hanya bertanya `(no edit)`.

## File terkait

| File | Peran |
|------|--------|
| `multirule_user_manual.md` | Sumber utama perilaku untuk user |
| `MultiRuleAutoTrader/README.md` | Ringkasan fitur + tautan manual |
| `RuleDocs.md` | Panduan gaya chat + doc (file ini) |
| `RANCANGAN_*.md` | Rancangan historis; selaraskan dengan kode jika bertentangan |

## Prompt singkat untuk maintainer / agent

**Di chat dengan user:**

> Ikuti **RuleDocs.md**: bedakan tanya vs perintah secara internal; jawaban mengikuti alur user, terpisah per topik tapi saling terhubung; hindari bullet sebagai jawaban utama. `(no edit)` = tidak sentuh kode.

**Saat update docs:**

> Tulis seperti contoh B/D di **RuleDocs.md**; singkat seperti konfirmasi user (“delay untuk entri”, “siklus pakai close”). API/fungsi hanya bila user minta debug.

---

*Disusun dari percakapan USER ↔ AI dan preferensi penulisan (BDx2, delay, COMBO BDx2+HA, Detected handoff). Desember 2025.*
