# IDM Structure (Pine Script)

Indikator visual IDM untuk **TradingView**, TF = chart yang dipakai.

## Pakai

1. Buka TradingView → Pine Editor.
2. Copy isi `IDM_Structure.pine`, paste, klik **Add to chart**.
3. Uji pada chart M5/M15 (atau TF lain).

## Aturan

Lihat [`Intensi.md`](Intensi.md). Ringkas:

- Inisiasi dari **CHoCH terakhir**.
- IDM = pivot menonjol (low di uptrend / high di downtrend), aturan naungan/inside dengan pengecualian perantara.
- IDM **taken** saat harga menyapu level; extreme valid setelah taken + BOS.
- **Tanpa** filter retrace 15%.

## Warna

- Oranye putus-putus: IDM belum taken.
- Hijau solid: IDM taken.
- Biru: label extreme valid.
- Ungu: label CHoCH.
