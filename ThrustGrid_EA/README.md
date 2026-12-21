# ThrustGrid EA (greenfield)

EA grid + martingale terkontrol dengan **mesin dorongan**, **zona HTF kredibel**, dan **CyclePolicy** tunggal (tanpa menyalin Hybrid EA).

| Dokumen | Isi |
|---------|-----|
| [`Intensi.md`](Intensi.md) | Diskusi & intensi produk |
| [`PRD.md`](PRD.md) | Spesifikasi teknis v1.0 |

## Compile

1. Salin `ThrustGrid_EA/` ke `MQL5/Experts/` terminal (atau compile dari repo).
2. Pastikan `MQL5/Include/ThrustGrid/*.mqh` ada.
3. Akun **hedging**, simbol uji awal **XAUUSD**, chart **M1**.

## Tes statis (tanpa MetaEditor)

```bash
python3 ThrustGrid_EA/test_thrustgrid.py
```

## Status

Fase 2: ZoneEngine HTF (OB/FVG + gate BOS/sweep + audit). Fase 3 awal: grid ATR + layer (`InpEnableTrade` default off). Berikutnya: trailing basket & recovery E1–E4.
