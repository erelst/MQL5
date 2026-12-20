# Indikator SMC + POI Pro (`SMC_POI_Indicator.mq5` v2.00)

Lihat struktur institusional **External + Internal (IDM-coupled)** di chart Anda: BOS/CHoCH, IDM, dan 8 jenis POI, plus HUD yang memberi tahu zona mana yang aktif atau disentuh harga. Tema chart pro (TradingView Dark Slate, Obsidian, Light) dan logika inti selaras dengan [`StopReverse_ExpV2.mq5`](../StopReverse/StopReverse_ExpV2.mq5). Untuk gate zona PRD baku (`prd_valid`, BPR), gunakan EA **ExpV2** atau **Hybrid Grid-Hedge** yang memakai `HybridSMC_PrdZones.mqh`.

**Untuk siapa:** trader SMC yang ingin audit visual sebelum entry manual atau membandingkan dengan sinyal EA.

---

## Cara Memasang (Install)
1. Salin file `SMC_POI_Indicator.mq5` ke folder `MQL5\Indicators\` di MetaTrader 5 Anda.
2. Buka di **MetaEditor** lalu tekan **F7 (Compile)** hingga `0 errors, 0 warnings`.
3. Seret (*drag & drop*) indikator ke chart simbol & timeframe apa pun (mis. `XAUUSD M5`, `BTCUSD M1`, `EURUSD H1`).
4. Chart otomatis dirapikan ke gaya **TradingView Dark Slate (`#131722`)** dengan ruang kanan `18%` (*Chart Shift*), dan otomatis kembali ke tampilan asli saat indikator dilepas (*Remove*, dapat diatur lewat `InpRestoreChartOnRemove`).

---

## Arsitektur Dual-Layer (Kenapa Selalu Terlihat di Layar)

1. **Layer 1 — External / Major SMC + POI (100% Parity `StopReverse_ExpV2`):**
   - Memindai hingga `InpSMCHistoryBars` (default `1500` bar) menggunakan aturan penuh `StopReverse_ExpV2.mq5` (`IDM 1.0x ATR + Pivot + NoInsideBar`, *Body-Close* `BOS`/`CHoCH`, *Wick Sweep*, **`55%` Fibo Disc/Prem** lewat `InpSMCFibPct`, `61.8% OTE`, dan 8 jenis POI).
   - Digambar dengan garis tebal/solid (`BOS`, `CHoCH`, `HH/HL/LH/LL`) dan kotak POI besar berlabel `[DISC OK]`, `[PREM OK]`, `[61.8%*]`, `[WAIT EQ]`, `[CT]`, serta `*TOUCH*`.
2. **Layer 2 — Internal Sub-Structure (`InpShowInternalSMC = true`, IDM-Coupled Parity `ExpV2`):**
   - Menggunakan aturan **External -> Inducement -> Internal** yang **100% identik** dengan `StopReverse_ExpV2.mq5` (memakai parameter IDM yang sama persis dengan External tanpa pivot acak):
     - **Aktif hanya setelah External IDM tersapu** (`eLL` / `eHH` valid).
     - **Inisialisasi pertama selalu reversal dari tren External** (mis. External Downtrend -> Internal mulai sebagai Uptrend untuk mengawal fase pullback), lalu mencari **Internal IDM (`iIDM`)** guna memvalidkan `iHH`/`iHL` (atau `iLL`/`iLH`).
     - Menampilkan garis & titik **`iIDM` aktif / `iIDM x`**, **`iBOS`**, **`iCHoCH`**, **`iHH/iHL/iLH/iLL`**, serta zona **Internal POI** (`iOB`, `iFVG`, `iRBR/iDBD/iDBR/iRBD`, `iBB`, `iIFVG`) lengkap dengan status **`REV`** vs **`ALIGN!`** di HUD Card.

---

## Preset Tema Chart Profesional (`InpChartTheme`)
- **`THEME_TV_DARK` *(Default)*:** Latar `#131722`, candle Emerald Teal (`#26A69A`) & Coral Red (`#EF5350`), grid mati, volume tersembunyi, *Chart Shift* `18%`.
- **`THEME_OBSIDIAN`:** Latar `#0B0E14` gelap pekat modern dengan candle Mint & Rose.
- **`THEME_LIGHT_PRO`:** Latar `#F8FAFC` terang bersih dengan palet kotak POI pastel yang kontras.
- **`THEME_NONE`:** Membiarkan tema chart asli Anda tidak berubah.

---

## Legenda 8 Jenis Zona POI & HUD Card
| Kategori | Arti Singkatan | Isi Kotak (Dark Theme) | Teks Aksen |
|---|---|---|---|
| **OB** | Order Block | Deep Cyan / Deep Wine | Sky Blue / Soft Rose |
| **FVG** | Fair Value Gap | Deep Emerald / Deep Amber | Emerald / Amber |
| **RBR / DBD / DBR / RBD** | Supply & Demand (Continuation & Reversal) | Forest Mint / Terracotta | Mint Green / Orange |
| **BB / IFVG** | Breaker Block & Inversion FVG | Deep Indigo / Deep Plum | Lavender / Pink |

- **Zona Tembus / Termitigasi (`InpShowMitigatedPOI = true`):** Kotak berhenti tepat di bar *Body-Close* penembus atau `CHoCH`, bergaris titik redup tanpa isi berlabel `[BROKEN]` atau `[CHoCH]`.
- **HUD Card (`OBJ_RECTANGLE_LABEL`):** Kartu status berlatar gelap solid dengan border halus (tidak tembus candle), menampilkan tren **EXT & INT**, level `BOS`/`CHoCH`/`IDM`/`iBOS`/`iCHoCH`/`EQ50`, jumlah POI aktif, serta **TOUCHING / NEAREST POI** (lengkap dengan jarak harga agar POI di luar layar langsung diketahui).

---

## Buffer Data Window (`Ctrl+D`) & `iCustom()`
5 buffer `DRAW_NONE` (berbasis Layer 1 External `ExpV2`):
- Buffer `0`: `SMC Ext Trend` (`+1` Bullish, `-1` Bearish, `0` Netral)
- Buffer `1`: `Ext Event` (`+1` Bull BOS, `+2` Bull CHoCH, `-1` Bear BOS, `-2` Bear CHoCH)
- Buffer `2`: `Ext Active IDM Level`
- Buffer `3`: `Ext BOS Target`
- Buffer `4`: `Ext CHoCH Target`
