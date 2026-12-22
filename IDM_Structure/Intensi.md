# Intensi — Indikator IDM Structure (Pine Script, TradingView)

Dokumen ini **khusus** untuk indikator visual IDM di TradingView. Tidak untuk ThrustGrid EA (masih fase riset).

## 1. Tujuan

Menampilkan **struktur IDM** pada **TF chart yang di-attach** agar bisa divalidasi visual oleh trader sebelum logika dimasukkan ke EA.

## 2. Aturan baku

### 2.1 Timeframe
- **Hanya TF chart.** Tidak ada pemetaan HTF (M5→M15 dll.) di indikator ini.

### 2.2 Inisiasi struktur — CHoCH terakhir yang sudah diambil
- Cari ke belakang **tanpa batas** hingga menemukan **CHoCH yang sudah diambil** (break struktur lawan).
- CHoCH dari **downtrend → mulai uptrend**; CHoCH dari **uptrend → mulai downtrend**.
- Titik CHoCH = bar inisiasi; dari situ pendeteksian struktur dimulai.

### 2.3 Bentuk IDM
- **Uptrend:** IDM = **pivot low menonjol** — low candle lebih rendah dari candle kiri dan kanan.
- **Downtrend:** IDM = **pivot high menonjol** — high candle lebih tinggi dari candle kiri dan kanan.
- Level IDM = low pivot (uptrend) atau high pivot (downtrend).

### 2.4 IDM taken
- IDM diambil ketika harga **setara atau melebihi** candle IDM:
  - Uptrend: `low <= idm_level` (menyapu low IDM).
  - Downtrend: `high >= idm_level` (menyapu high IDM).
- Sebelum taken → **struktur belum valid**.

### 2.5 Extreme valid (High/Low valid)
- **Uptrend:** **calon High** menjadi **High valid** jika **IDM diambil** dan terjadi **BOS** (close menembus ke atas calon High).
- **Downtrend:** **calon Low** menjadi **Low valid** jika **IDM diambil** dan terjadi **BOS** (close menembus ke bawah calon Low).
- Setelah extreme valid, siklus IDM berikutnya dimulai.

### 2.6 IDM tidak boleh inside bar
- Candle IDM **tidak boleh terkurung** (dinaungi) candle sebelumnya pada rentang struktur.
- **Pengecualian:** ada candle **perantara** di antara candle penaung dan candle calon IDM yang **keluar dari naungan**:
  - Downtrend: low perantara keluar ke bawah.
  - Uptrend: high perantara keluar ke atas.
- Jika ada perantara yang keluar naungan → IDM sah.

### 2.7 Tidak ada filter 15%
- Aturan retrace minimal 15% **dihapus**. IDM sah hanya dari pivot + aturan naungan + siklus taken/BOS.

## 3. Siklus

1. CHoCH terakhir terdeteksi → arah struktur ditetapkan (uptrend/downtrend).
2. Cari pivot IDM yang lolos aturan menonjol + naungan.
3. Garis IDM digambar (oranye putus-putus = belum taken).
4. Harga menyapu level IDM → garis hijau solid (`taken`).
5. Close break extreme lawan (BOS) → extreme jadi **valid**, siklus berikutnya.

## 4. Output visual

| Elemen | Arti |
|--------|-------|
| Label `CHoCH↑`/`CHoCH↓` | Inisiasi struktur |
| Garis oranye putus-putus | IDM terdeteksi, belum taken |
| Garis hijau solid | IDM taken |
| Label `High valid` / `Low valid` | Extreme valid (IDM taken + BOS) |

## 5. Yang sengaja belum ada (v1)

- Pemetaan multi-TF (indikator murni TF chart).
- Sinyal entry/exit trading (hanya struktur).
- Backtest statistik.

## 6. Kriteria uji visual

- Bandingkan label CHoCH dan garis IDM dengan markup manual trader.
- Catat jika: pivot salah, inside/naungan salah, taken terlalu awal/akhir, atau CHoCH melompati struktur.

*Terakhir selaras dengan diskusi: 2026-12-22.*
