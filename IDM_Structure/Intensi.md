# Intensi — Indikator IDM Structure (Pine Script, TradingView)

Indikator visual **full struktur** di TF chart.

## 1. Inisiasi tren

- **CHoCH terakhir** hanya untuk **arah awal** (`swLen` pivot + **break body**).
- Setelah itu struktur dikelola penuh (calon vs valid).

## 2. Calon vs valid

**Calon (bisa berpindah)**

- **BOS?** (biru, dashed, teks di tengah, garis putus di teks): uptrend = high tertinggi (`candHigh`); downtrend = low terendah (`candLow`). Wick sweep **tanpa** break body → level pindah ke ekstrem wick.
- **CHoCH?** (ungu dashed): uptrend = `protLow`; downtrend = `protHigh`. Wick sweep tanpa break body → level pindah.
- **IDM** (oranye dashed): pivot 1-kiri-1-kanan + lolos `f_sheltered`. Belum taken bisa diganti pivot baru.

**Valid (tetap, solid putih)**

- **BOS** / **CHoCH** hanya jika **seluruh body** menembus level (`min(O,C)` / `max(O,C)`).
- Garis solid dari candle extreme calon → candle konfirmasi, **berakhir di candle kanan** (bukan ray).
- Teks di tengah; **garis tidak menembus teks** (celah `lblGap` bar, sisi kanan lanjut ke ujung).
- Uptrend: High valid = IDM taken + body break **BOS?**. Downtrend: Low valid = IDM taken + body break **BOS?**.

## 3. IDM

- Uptrend: pivot **low** menonjol (pivot 1-1).
- Downtrend: pivot **high** menonjol.
- **Taken**: `low <= level` (uptrend) / `high >= level` (downtrend).
- **Inside/naungan** (`f_sheltered`): candle IDM tidak boleh terkurung candle lain sejak anchor, kecuali perantara break low (downtrend) / high (uptrend).
- **Tanpa** filter retrace 15%.

## 4. Visual

| Elemen | Style |
|--------|--------|
| Valid BOS/CHoCH | Solid putih, celah + label tengah |
| BOS? / CHoCH? | Dashed + label tengah |
| IDM / IDM✓ | Dashed oranye / hijau + label tengah |
| CHoCH event | Label ungu di candle + garis valid segmented |

*Pine v3 — diskusi 2026-12-22.*
