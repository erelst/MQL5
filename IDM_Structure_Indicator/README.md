# IDM Structure (indikator visual)

Indikator **terpisah dari ThrustGrid**. Membaca struktur hanya pada **TF chart** tempat Anda attach.

## Cara pakai

1. Copy `IDM_Structure_Indicator/IDM_Structure.mq5` ke `MQL5/Indicators/` terminal.
2. Copy `Include/IdmVisual/` ke `MQL5/Include/`.
3. Compile di MetaEditor, attach ke chart (M5, M15, dll.).

## Logika (v1)

- **CHoCH terakhir** (break swing lawan) memulai siklus struktur.
- **IDM:** pivot menonjol (high di leg turun, low di leg naik) + aturan **naungan / inside** dengan pengecualian perantara yang break low/high.
- **Tidak ada** filter retrace 15%.
- **Struktur valid** pada event hanya setelah **IDM taken** (level tersapu).

## Legenda

| Warna | Arti |
|-------|------|
| Oranye putus-putus | IDM terdeteksi, belum taken |
| Hijau solid | IDM taken → struktur valid |
| Label CHoCH↑/↓ | bar inisiasi terakhir |

Uji visual: bandingkan dengan markup manual Anda. Jika pivot/naungan salah, catat TF + tanggal bar untuk kalibrasi v1.1.
