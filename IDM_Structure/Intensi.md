# Intensi — Indikator IDM Structure (Pine Script, TradingView)

Indikator visual **full struktur** (bukan hanya IDM) di TF chart.

## 1. Inisiasi tren
- **CHoCH terakhir** dipakai hanya untuk menentukan arah tren awal.
- CHoCH = close menembus swing lawan (`swLen` pivot). Setelah tren terbentuk, struktur dikelola penuh (valid high/low, BOS, CHoCH).

## 2. Konsep calon vs valid
- **Calon** dapat **berpindah** setiap saat sebelum diambil:
  - *Calon High* (uptrend) = high tertinggi sejak anchor; ikut naik saat high baru.
  - *Calon Low* (downtrend) = low terendah sejak anchor; ikut turun saat low baru.
  - *Calon IDM* = pivot menonjol (low di uptrend, high di downtrend) yang lolos aturan naungan; bisa diganti pivot yang lebih baru selama **belum taken**.
- **Valid** tidak berpindah lagi dan digambar permanen:
  - Garis **solid** dari candle extreme (calon high/low) sampai candle BOS (bukan ray).
  - Teks **BOS** di tengah garis.
  - High valid (uptrend) = IDM taken + close > calon High.
  - Low valid (downtrend) = IDM taken + close < calon Low.

## 3. Aturan IDM
- Uptrend: pivot **low** menonjol (lebih rendah dari kiri & kanan).
- Downtrend: pivot **high** menonjol (lebih tinggi dari kiri & kanan).
- **Taken**: harga setara/melebihi level IDM (`low <= level` uptrend, `high >= level` downtrend).
- **Inside/naungan**: IDM tidak boleh terkurung candle lain sejak anchor, kecuali ada perantara yang break low (downtrend) / high (uptrend).
- **Tanpa filter 15%.**

## 4. Warna
| Elemen | Style |
|--------|-------|
| Garis valid / BOS | Solid putih + teks **BOS** di tengah |
| Calon High/Low | Dashed biru |
| Calon IDM (belum taken) | Dashed oranye |
| IDM taken | Dashed hijau |
| CHoCH | Label ungu |

## 5. Batas v1 (v2 ini)
- Hanya TF chart.
- Tidak ada sinyal entry/exit.
- Deteksi CHoCH memakai pivot swing `swLen` (default 2).

*Selaras diskusi: 2026-12-22.*
