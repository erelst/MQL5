# Intensi — ThrustGrid EA (greenfield)

Dokumen ini merangkum **semua diskusi dan intensi** untuk EA baru. Bukan spesifikasi implementasi teknis penuh (lihat `PRD.md`). EA Hybrid lama **tidak** menjadi baseline kepercayaan; hanya referensi gagal dan sumber ide aturan zona.

---

## 1. Tujuan utama

- **Hasil akhir profit** terlepas dari harga naik atau turun. Metode bebas asal konsisten dengan risiko terkendali.
- **Intensitas entri tinggi**, kurva ekuitas yang **cenderung naik terus**, profit per siklus **modest** (tidak tamak).
- EA harus **mendeteksi dorongan (thrust/impulse leg)** dan **penyebabnya** secara terstruktur, agar:
  - profit tidak **terpotong terlalu awal** saat dorongan masih sehat;
  - EA **mendeteksi dorongan berbalik** dari posisi aktif dan tidak membiarkan kerugian memperdalam tanpa tindakan.
- **Grid + martingale terkontrol** sebagai mesin utama akumulasi; SMC/ICT sebagai konfluensi dan filter kredibilitas, bukan satu-satunya pintu.

---

## 2. Batasan proyek

| Yang dilakukan | Yang tidak dilakukan |
|----------------|----------------------|
| EA baru di folder `ThrustGrid_EA/` | Refactor, patch, atau “V3” dari `HybridICTSMC_GridHedge.mq5` |
| Referensi konsep PRD hybrid, StopReverse, Engulfing (ide saja) | Menyentuh kode EA lain sebagai bagian proyek ini |
| Uji sensitivitas input (preset harus mengubah perilaku) | Mengulang pola backtest “turun mulus apa pun input” |

**Hybrid gagal (observasi Anda):** backtest turun mulus; mengubah input hampir tidak mengubah hasil → **tidak terpercaya** sebagai fondasi.

**Dugaan Anda penyebab gagal:** deteksi struktur/zona (OB dll.) **kurang baku** dan **tidak sesuai** jika dibandingkan chart oleh trader, walau EA menandai valid.

---

## 3. Timeframe — aturan HTF struktur

Struktur pasar dan pemetaan zona ICT/SMC **selalu** di HTF yang ditetapkan dari chart tempat EA dilampirkan:

| Chart / eksekusi (LTF) | Struktur HTF |
|------------------------|--------------|
| M1 | M15 |
| M5 | H1 |
| M15 | H4 |
| H1 | D1 |
| … | naik satu tingkat standar (×15 menit) |

- **HTF:** bias, zona, BOS/MSS makro, validitas OB/FVG/BB.
- **LTF (chart):** konfirmasi reaksi, grid step, thrust state per bar, eksekusi order.

---

## 3.1 IDM (inducement) di HTF

Aturan diskusi (bukan implementasi Hybrid):

- **Uptrend / leg naik:** dari **Low valid** ke **calon High**; pullback IDM minimal **15%** retrace leg (dari low valid ke high kandidat).
- **Downtrend / leg turun:** dari **High valid** ke **calon Low**; retrace IDM minimal **15%** dari low kandidat ke high valid.
- IDM harus **pivot** (opsional konfig) dan **intact** sampai disapu; setelah **tersapu** baru gate OB/zona lanjutan dianggap selaras struktur.
- Parameter default: `InpIdmMinRetracePercent = 15`.

---

## 4. Dorongan (thrust) dan penyebab

**Dorongan** = leg pergerakan satu arah yang dapat diukur (extreme, durasi/bar ITM, displacement vs ATR), bukan satu candle acak.

**Penyebab** (katalog, deterministik OHLC) antara lain:

- Displacement + FVG / imbalance setelah impuls
- Liquidity sweep + reclaim
- BOS / MSS pada leg
- Reaksi pada zona HTF `valid` + konfirmasi LTF
- **Penyebab negatif:** spike ATR / candle ekstrem **melawan** exposure basket

**Hold profit:** trailing basket memperlebar “floor” saat dorongan BUILDING/MATURE **searah** basket.

**Cut / perketat:** saat REVERSING atau invalidasi struktur HTF.

---

## 5. Grid, martingale, dan layer saat rugi

- **Bukan aturan:** “basket rugi = dilarang tambah layer”.
- **Aturan:** setiap layer (atau pause/hedge/tutup) **berlandaskan alasan** pada **scoreboard** yang sama untuk seluruh EA.

**Layer saat floating rugi boleh** jika:

- Thesis siklus masih hidup (bias HTF + thrust belum REVERSING kuat);
- Step grid tercapai **dan** struktur mendukung (mis. tap zona HTF, sweep+reclaim searah recovery);
- Cap risiko (layer, lot, margin) belum terlampaui.

**Layer ditahan / eskalasi** jika:

- Reversal terkonfirmasi HTF + thrust;
- Guard margin, spread, hard equity, daily loss;
- Thesis zona invalid (body close mitigasi penuh sesuai tipe zona).

**Hindari pedang bermata dua:** tidak ada cabang “fleksibel” tanpa syarat. Keputusan **deterministik** dari scoreboard + **prioritas** guard → HTF invalidasi → thrust → aksi. Setiap aksi **log reason enum** + skor.

---

## 6. Recovery saat gagal / rugi

EA harus **tahu langkah berikutnya**, bukan martingale buta atau flip karena merah saja.

**Eskalasi yang disepakati (konsep):**

1. **Pause** layer searah thesis mati (bukan karena rugi semata).
2. **Hedge parsial** atau trim layer terjauh jika ada ruang dan alasan reversal sedang berkembang.
3. **Siklus counter / posisi berlawanan** hanya dengan **alasan kuat** (skor reversal + HTF sama ketatnya entry awal).
4. **Close cycle + cooldown** atau hard stop sesuai guard.

Posisi berlawanan = **thesis baru**, bukan averaging tanpa struktur.

---

## 7. SMC / PRD hybrid sebagai referensi

- PRD hybrid V2: **referensi aturan bisnis** zona dan basket, bukan implementasi Hybrid EA.
- `HybridSMC_PrdZones.mqh`: boleh jadi **referensi gate** konsep, tetapi zona untuk ThrustGrid harus:
  - di-scan di **HTF** menurut tabel §3;
  - lulus **acceptance kredibilitas trader** (audit log: swing, sweep, BOS);
  - tidak menyalin pipeline Hybrid yang Anda tidak percaya.

---

## 8. Rekomendasi desain (disepakati dalam diskusi)

| Aspek | Rekomendasi |
|-------|-------------|
| Progresi lot | 1.35×–1.45× per layer, hard cap lot & max layer |
| Max layer | 7–8 per sisi per siklus (kalibrasi XAU dulu) |
| Simbol fase 1 | XAUUSD, akun **hedging** MT5, chart M1 + struktur M15 |
| Exit | TP basket modest + trailing sadar dorongan |
| Validasi | 3 preset input harus mengubah metrik backtest terukur |
| Hard stop | ~12–15% DD ekuitas; daily loss pause ~3–5% |

---

## 9. KPI penerimaan (sebelum live)

- Slope ekuitas positif di ≥3 rentang backtest berbeda (bukan satu bulan keberuntungan).
- Distribusi basket: median profit kecil positif; ekor rugi terbatas oleh guard.
- Log audit: setiap layer dan close punya **reason code**; zona OB bisa dilacak ke swing/sweep/BOS.
- Sensitivitas input terbukti (bukan kurva identik untuk semua preset).

---

## 10. Glosarium singkat

| Istilah | Arti dalam proyek ini |
|---------|------------------------|
| Siklus / basket | Sekumpulan posisi EA satu magic sampai flat di simbol |
| Dorongan | Impulse leg + state machine BUILDING → MATURE → EXHAUSTING → REVERSING |
| Scoreboard | Snapshot HTF bias, thrust, basket health, regime — input tunggal ke CyclePolicy |
| Thesis hidup | Bias HTF + thrust belum invalid untuk arah siklus |

---

*Terakhir diselaraskan dengan diskusi: 2026-12-21 (WIB).*
