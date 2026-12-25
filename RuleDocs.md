# RuleDocs — aturan penulisan dokumentasi

Dokumen ini menjadi referensi saat menambah atau menyunting **`multirule_user_manual.md`**, **`MultiRuleAutoTrader/README.md`**, dan teks UI yang menjelaskan perilaku EA. Ikuti gaya di bawah agar konsisten dengan preferensi pemilik produk.

## Tujuan

Manual dan README **untuk pengguna**, bukan spesifikasi engineer. Satu topik bisa dibaca sekali jalan tanpa melompat antar bullet panjang.

## Prinsip singkat

1. **Paragraf dulu.** Utamakan 1–3 kalimat yang mengalir. Tabel dan bullet hanya jika benar-benar memperjelas (misalnya matriks bound limit/stop).
2. **Satu kalimat inti.** Jika user bisa merangkum fitur dalam satu kalimat, doc mengikuti rangkuman itu dan menambah detail minimal di belakang.
3. **Nama singkat di UI.** Pakai label pendek di tombol/kolom/log (contoh **BDx2**). Penjelasan mekanisme di manual, bukan di label panjang.
4. **Pisahkan “apa” dan “kenapa API”.** Jangan isi manual dengan signature `CTrade`, versi file persist kecuali § yang memang tentang backup state.
5. **Bahasa Indonesia** untuk manual pengguna; istilah teknis MT5 (TF, lot, pending) boleh tetap seperti di terminal.
6. **Jangan membesar-besarkan.** Hindari ulang penjelasan yang sama di §2, §3, dan README. Satu paragraf otoritatif, sisanya merujuk.

## Contoh gaya yang disukai (dari pemilik produk)

Gunakan sebagai **template nada dan panjang**, bukan salin mentah tanpa konteks.

### Contoh A — salah vs benar (delay BDx2, sebelum diselaraskan)

**Terlalu panjang (hindari sebagai jawaban utama):**

> Penghitungan memang menggantung delay TF CLOSE; counter hanya maju saat mode close; entri melewati gate delay; mode % TF tidak memajukan counter dengan cara yang sama…

**Sesuai gaya (status / jawaban utama):**

> Saat ini entri **BDx2 tidak mengikuti Delay mode** (baik TF CLOSE maupun % TF): begitu syarat ≥2 kali terpenuhi dan harga masuk bound lagi, EA bisa buka posisi segera. Yang Anda maksud (masuk bound → baru entri setelah delay) belum berlaku sampai diubah di kode.

### Contoh B — perilaku yang diinginkan (BDx2 + delay, setelah diselaraskan)

> Untuk **BDx2**, hitungan siklus 2× selalu memakai **close** lilin (ANY: close biasa; COMBO: close Heikin Ashi). **TF Delay** hanya mengatur **kapan entri** boleh jalan setelah syarat terpenuhi: TF CLOSE = setelah close, % TF = setelah progres % (0% = paling awal di lilin itu).

### Contoh C — konfirmasi satu baris dari user

Jika user menulis:

> *TF Delay ini hanya untuk penentuan entrinya, bound siklus tetap memakai close. Benar?*

Manual mengikuti **struktur itu**: kalimat 1 = entri + delay, kalimat 2 = siklus + close. Detail “setengah kali” boleh satu paragraf terpisah di §3, bukan dibuat sub-bullet di paragraf yang sama.

### Contoh D — penamaan COMBO

> Di **COMBO**, entri dicatat sebagai **BDx2+HA**: penghitungan bound memakai close Heikin Ashi saja, **bukan** paket Stochastic + HA seperti ENG/HMR.

### Contoh E — rencana perubahan (satu paragraf)

> Rencananya: handoff diperketat dengan jarak dekat gabungan ATR, true range lilin tutup, dan spread; penanda tetap 2×ATR; yang berubah hanya kapan penanda digeser, bukan alur bound Detected.

### Contoh F — singkat saat user minta ringkas

User: *“tinggal bilang BDx2 instan tidak ikut delay”*

Doc: satu kalimat seperti contoh A/B, tanpa daftar lima penyebab.

## Checklist saat menambah fitur baru

| Langkah | Tindakan |
|--------|----------|
| 1 | Tulis **satu paragraf** user-facing ala contoh B/D. |
| 2 | Tambahkan ke § yang tepat di `multirule_user_manual.md`. |
| 3 | Satu kalimat di `MultiRuleAutoTrader/README.md` jika terlihat di dasbor. |
| 4 | Perbarui smoke di `test_autotrader.py` jika ada string/UI/persist wajib. |
| 5 | Hindari paragraf ganda antara README dan manual. |

## Yang tidak ditulis di manual pengguna

- Nama commit, hash build, catatan “belum compile di PC user”.
- Nama fungsi MQL5 tanpa terjemahan perilaku di chart.
- Daftar edge case engineer kecuali pengguna perlu tahu (misalnya penanda bisa terisi di simbol sangat cepat).

## File terkait

| File | Peran |
|------|--------|
| `multirule_user_manual.md` | Sumber utama perilaku untuk user |
| `MultiRuleAutoTrader/README.md` | Ringkasan fitur + tautan manual |
| `RuleDocs.md` | Panduan gaya (file ini) |
| `RANCANGAN_*.md` | Rancangan historis; selaraskan dengan kode jika bertentangan |

## Prompt singkat untuk maintainer / agent

Saat user meminta update docs:

> Tulis seperti **RuleDocs.md**: paragraf singkat mengalir, satu inti per topik; untuk BDx2 gunakan pola contoh B dan D. Jangan penjelasan API kecuali diminta. Singkat seperti konfirmasi user (“delay untuk entri”, “siklus pakai close”).

---

*Disusun dari preferensi penulisan dan contoh kalimat user (BDx2, delay, COMBO BDx2+HA, Detected handoff). Desember 2025.*
