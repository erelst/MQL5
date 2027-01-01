# MultiRule Auto Trader — daftar fitur

Ringkasan fitur EA (`MultiRuleAutoTrader.mq5`). Detail operasional: [`multirule_user_manual.md`](../multirule_user_manual.md).

- Banyak aturan independen dari satu chart: simbol, TF, arah, lot, RR, bound, sinyal, trail, dan kuota order berbeda per rule.
- Tabel rule dengan sort kolom, ACTIVE/PAUSED, EDIT/DEL; state form persist setelah Add/Update; tombol DEFAULT reset form.
- ALL ACTIVE / ALL PAUSED global; persist per akun (`EAT_MultiRules_<login>.bin`, format **v19**: v18 + `detected_bound_anchor`; baca mundur v16+).
- Magic Number khusus EA; posisi manual/EA lain tidak dikelola (kecuali alur Detected untuk pending manual).
- Auto-adopt posisi EA setelah reload terminal; resolver tiket order ↔ posisi (hedging/market execution).

**Arah & entri**

- Arah BUY ONLY, SELL ONLY, BOTH, atau DETECTED (parent scanner pending manual).
- Sequential vs continuation: OFF, CONT ON, CONT NoBE (NoBE default Detected; reversal umum OFF/ON saja).
- Entry delay: % progress lilin TF (default 30%, 0% = awal lilin) atau TF CLOSE.
- Multi-TP: beberapa tier lot/TP per sinyal; kuota MAX orders per rule.
- Start Guard: timer atau jam WIB sebelum rule boleh entri.

**Sinyal reversal (tab SIGNAL)**

- Mode ANY (OR), COMBO (konfirmasi ganda + STOCH+HA), atau GRID (bab terpisah).
- ENG (engulfing), HMR/SS (hammer/shooting star proporsional + SL ATR), STOCH+HA (termasuk lookback M1 untuk TF ≥ M5).
- BDx2: 2× keluar bound searah lalu masuk lagi; ANY = close biasa, COMBO = BDx2+HA; ikut DELAY MODE; default ON pada Detected.
- Toggle sinyal per rule; **SL-REV ON/OFF** per rule (rantai stop kebalikan, bab §7.5 manual).

**Price bound**

- BUY/SELL bound: operator (`<`, `>`, `<=`, `>=`) atau rentang min–max (urutan bolak-balik valid).
- Grace 1,5× TF setelah keluar bound jika harga pernah masuk bound; reset saat kembali masuk.
- Post-loss lock arah (kunci SL siklus setelah rugi per arah).

**Lot & risiko**

- Lot FIXED, % risk balance, atau nominal **RISK MODE** (money); normalisasi step/min/max broker.
- Form **RISK MODE** / lot tidak direset ke default input hanya karena Add rule (nilai terakhir persist).
- ENTRY MULT (tier lot); clamp margin (max affordable, termasuk estimasi pasca-SL untuk SL-REV) dan retry saat margin kurang.

**SL / TP**

- SL: %/pips, ATR %, range, target harga, atau DYNAMIC (per rule).
- TP: RR, pips, target harga, atau No TP; spread-aware pada perhitungan TP.
- Swap SL/TP di UI; komentar broker entri ≤ 31 karakter dengan kode sinyal/tier.

**SL reverse stop (ExpV2-style)**

- Setelah entri market EA: simpan jarak **|entry−SL|** dan **|entry−TP|** (jika ada) dari siklus itu; pasang **satu** STOP lawan di **harga SL** posisi.
- Lot reverse = **lot kaki terakhir × `InpSlReverseRiskMult`** (default 1,5), berlipat tiap kaki (0,04 → 0,06 → 0,09 → …). **Khusus:** lot awal = min simbol (0,01) → reverse pertama **0,02**.
- SL/TP pada pending/fill reverse memakai jarak tersimpan (`sl_rev_sl_dist` / `sl_rev_tp_dist`); diperbarui jika user **geser SL** posisi entri EA atau hasil REV → pending REV pindah + jarak rantai = open↔SL terakhir.
- **Akhir siklus** (hapus pending `R# REV`): **TP** broker; net ≥ **1R**; posisi siklus **flat**; **SL** kena di BE/profit (net ≥ 0); SL digeser ke **BE/profit** (manual/trail) menghentikan chain (bukan geser `REV`). **Reattach:** `REV` tanpa posisi siklus dibersihkan (`SlReversePurgeAllOrphans`).
- Clamp margin dengan estimasi **free margin pasca-SL** agar pending tidak gagal not enough money.
- User hapus pending REV → chain dihentikan (`sl_rev_user_halt`). Tidak untuk GRID; child **Detected** ikut parent.

**Trailing & exit (tab EXIT)**

- Trail EWMA True Range: RelVol, BE proximity atau BE profit (snapshot TR saat open), TP extend, post-extend triple defense (floor, decaying TP, rejection kill-switch standalone).
- Split toggle trail: BE, SLTP, REJ KS; legacy trail flag disinkronkan.
- Partial close: money, % reward, atau fixed lot; proporsional multi-TP; gate minimal 1R floating.
- Delay close % TF untuk evaluasi trail.

**Mode GRID**

- Basket grid + martingale dalam price bound; max layer, step ATR, expand, basket TP/trail, cut/block thrust, emergency SL basket, counter-layer opsional.
- Form tab disesuaikan (bukan SL/TP reversal per tiket).

**Detected Mode**

- Parent DETECTED scan pending manual (magic 0) → child rule dengan bound dari **open+SL** adopt (`detected_anchor_price`); gate bound pakai `detected_bound_anchor` (fallback anchor).
- **TP pending awal** (manual) → `detected_trade_tp_target` + prefix komentar **`DET/`** jika TP>0 (`user_tp` sebelum delete; multi-parent aman).
- **TP penanda** (order EA): awal = anchor; **geser TP penanda** (bukan entri/SL penanda) → bound + komentar via `DetectedOnMarkerOrderUpdate` (terpisah dari handoff).
- Komentar penanda ≤31 char: bound + TF + `Ndx`; `DET/` hanya dari TP target awal, bukan drag TP penanda.
- **Pre-close anti-gap:** `SymbolInfoSessionTrade` per simbol; ≤ lead menit sebelum tutup → hapus penanda + **child idle**; tanpa jadwal sesi (crypto) dilewati.
- Tabel rule: child menampilkan **harga TP** di kolom SL:TP, bukan badge `TGT`.
- Default parent: CONT NoBE, BDx2 default ON, RR 1.2, trail off, partial off, delay TF close; sinkron config + SL-REV ke child.
- Purge/deferred cleanup child; penanda tidak digeser sembarangan saat re-attach dalam bound/grace.

**Notifikasi**

- Push per jenis di header: OPEN, SL, TP, PARTIAL (persist); Alert + Experts log.
- Preview form kanan: simulasi sinyal/trail; layout deck seragam tab TRADE/SIGNAL/EXIT (tinggi 228).

**Lain-lain**

- TF CLOSE gate bersama detektor sinyal; rule baru skip satu lilin pertama setelah aktif.
- Bound repeat instant re-entry (BDx2 combo path) dengan gate OnTick.
- OnTrade: SL/TP hit; SL-REV on deal; hapus REV user; `ORDER_UPDATE` penanda; `TRADE_TRANSACTION_POSITION` ikut SL→REV.
- UI form ber-tab (TRADE / SIGNAL / EXIT); arah Detected vs non-Detected dengan default form dinamis (CONT, BDx2 migrasi).
