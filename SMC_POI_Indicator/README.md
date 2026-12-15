# Indikator SMC + POI (`SMC_POI_Indicator.mq5`)

Indikator visual Smart Money Concept (SMC) & Point of Interest (POI) untuk MetaTrader 5 yang memiliki **keselarasan logika 100% (*parity*)** dengan Expert Advisor [`StopReverse_ExpV2.mq5`](../StopReverse/StopReverse_ExpV2.mq5). Begitu dilampirkan (*attach*) ke chart pada timeframe mana pun, seluruh titik struktur dan zona POI langsung tergambar di chart utama.

---

## Cara Memasang (Install)
1. Salin file `SMC_POI_Indicator.mq5` ke folder `MQL5\Indicators\` pada instalasi MetaTrader 5 Anda.
2. Buka di **MetaEditor** lalu tekan **F7 (Compile)** hingga muncul `0 errors, 0 warnings`.
3. Seret (*drag & drop*) indikator ke chart simbol & timeframe yang diinginkan (mis. `BTCUSD M1`, `XAUUSD M15`, `EURUSD H1`).

---

## Legenda Visual di Chart

### 1. Titik & Garis Struktur SMC
- **`HH` / `HL` / `LH` / `LL`** *(Titik bulat + label)*: Titik ayunan struktur utama (*Higher High*, *Higher Low*, *Lower High*, *Lower Low*).
- **`HH?` / `LL?`** *(Titik bulat tebal)*: Calon ekstrem *leg* struktur yang sedang berjalan.
- **`BOS`** *(Garis solid horizontal + label)*: *Break of Structure* (penembusan searah tren via *Body Close*, dan **wajib** sudah menyapu `IDM` terlebih dahulu).
- **`CHoCH`** *(Garis putus tebal + label)*: *Change of Character* (pembalikan tren via *Body Close*; membatalkan zona POI tren sebelumnya yang belum terpakai dengan label `[CHoCH]`).
- **`IDM (Active)` / `IDM x`** *(Garis titik emas/kuning)*: Level *Inducement* terdekat pada *leg* berjalan. Jika tersapu *wick/equal high-low*, berubah menjadi riwayat **`IDM x`** dan status BOS menjadi **`Ready`**.
- **Wick Sweep (`x` abu-abu)**: Pergeseran target `BOS` atau `CHoCH` akibat sapuan sumbu (*wick*) tanpa *body-close break*.
- **Proyeksi Kanan (`BOS Target`, `CHoCH Target`, `50% EQ`, `61.8% OTE`)**:
  - `50% EQ`: Garis tengah `leg_high..leg_low`. Untuk Buy sah berada di bawah `50%` (**Discount**), sedangkan Sell di atas `50%` (**Premium**).
  - `61.8% OTE`: Area diskon/premium dalam (*deep retracement* yang mendapat prioritas/bonus skor pada `StopReverse_ExpV2`).

### 2. 8 Jenis Zona POI (`OBJ_RECTANGLE` di belakang candle)
| Kategori | Arti Singkatan | Warna Default (Bull / Bear) |
|---|---|---|
| **OB** | Order Block | Biru Tua / Merah Bata |
| **FVG** | Fair Value Gap | Teal / Cokelat Amber |
| **RBR / DBD** | Continuation S&D (*Rally-Base-Rally* / *Drop-Base-Drop*) | Hijau / Oranye |
| **DBR / RBD** | Reversal S&D (*Drop-Base-Rally* / *Rally-Base-Drop*) | Hijau / Oranye |
| **BB** | Breaker Block | Ungu / Pink Tua |
| **IFVG** | Inversion Fair Value Gap | Ungu / Pink Tua |

- **Status pada Label Zona Aktif (memanjang ke kanan):**
  - `[DISC OK]` / `[PREM OK]`: Searah tren & berada di area sah 50% Fibo.
  - `[61.8%*]`: Searah tren & sudah masuk area dalam `61.8% OTE`.
  - `[WAIT EQ]`: Searah tren namun posisi zona belum melewati batas `50% EQ`.
  - `[CT]`: Zona berlawanan arah tren utama saat ini.
  - `*TOUCH*`: High/Low candle berjalan atau bar tertutup sebelumnya menyentuh zona POI ini.
- **Zona Tembus / Termitigasi (Default ON):**
  - Kotak berhenti tepat di bar *Body-Close* penembus atau bar `CHoCH`, tampil redup bergaris titik tanpa isi dengan label `[BROKEN]` atau `[CHoCH]` (maksimal `InpMaxMitigatedShow = 15` zona terakhir).

---

## Ringkasan Input Penting
- **Group 1 — SMC Structure Engine:** `InpATRPeriod` (14), `InpSMCHistoryBars` (1500), `InpSMCIdmAtrMult` (0.50), `InpSMCIdmRequirePivot` (false), `InpSMCIdmNoInsideBar` (false) — sama persis dengan `StopReverse_ExpV2.mq5`.
- **Group 2 — Structure Points Visualization:** Saklar masing-masing titik (`Swings`, `BOS`, `CHoCH`, `IDM`, `Wick Sweeps`, `Active Targets`, `50% EQ`, `61.8% OTE`) dan batas riwayat `InpMaxHistoryStruct`.
- **Group 3 — POI Zones Visualization:** Filter per jenis (`OB`, `FVG`, `S&D`, `BB`, `IFVG`), `InpShowMitigatedPOI` (`true`), `InpMaxMitigatedShow` (`15`), `InpMaxActivePOIs` (`32`), `InpFillPOIBoxes` (`true`), `InpRightProjectBars` (`14`).
- **Group 4 — Warna & HUD:** Penyesuaian warna semua elemen, saklar `InpShowHUD` (`true`), posisi pojok `InpHUDCorner`, dan ukuran font `InpFontSize`.

---

## Buffer Data Window (`Ctrl+D`) & `iCustom()`
Indikator menyediakan 5 buffer `DRAW_NONE`:
- Buffer `0`: `SMC Trend` (`+1` Bullish, `-1` Bearish, `0` Netral)
- Buffer `1`: `Struct Event` (`+1` Bull BOS, `+2` Bull CHoCH, `-1` Bear BOS, `-2` Bear CHoCH)
- Buffer `2`: `Active IDM Level`
- Buffer `3`: `BOS Target`
- Buffer `4`: `CHoCH Target`
