# ThrustGrid EA — PRD Fragments (3.2 & 3.6)

Greenfield EA ThrustGrid. Dokumen ini hanya dua fragmen PRD. Referensi aturan bisnis zona: PRD hybrid V2 (ide saja, bukan implementasi Hybrid EA). Sumber intensi: `Intensi.md`.

---

## 3.2 Zone Engine HTF

### Tugas
Membangun dan memelihara peta zona ICT/SMC **valid** di timeframe HTF dari chart EA dilampirkan, lalu mengekspos status zona (`valid` / `mitigated` / `invalid`) + alasan audit ke scoreboard. Zona hanya dipakai sebagai konfluensi dan gate kredibilitas (bukan satu-satunya pintu entry). Engine **tidak** memakai pipeline Hybrid EA.

### Peta HTF (wajib)
| Chart LTF | HTF struktur & zona |
|-----------|---------------------|
| M1 | M15 |
| M5 | H1 |
| M15 | H4 |
| H1 | D1 |
| … | naik satu tingkat standar (×15 menit) |

- Zona di-scan **hanya** di HTF. LTF dipakai untuk konfirmasi reaksi, step grid, thrust per bar, eksekusi.
- Zona dihitung ulang saat bar HTF baru (`NewBar` HTF), cache dibersihkan di `OnDeinit`, dan direkonstruksi setelah restart dari data history (stateless recovery).

### Tata bahasa zona (deterministik, OHLC)
Setiap zona disimpan dengan: `kind`, `dir`, batas atas/bawah, `formed_time`, `impulse_leg_id`, `anchor_swing_id`, `sweep_flag`, `bos_or_mss_ref`, `status`, `reason_code`. HTF map hanya dua jenis primer:

| Jenis | Definisi baku | Syarat wajib | Invalidasi (mitigasi) |
|-------|---------------|--------------|-----------------------|
| **OB** (Order Block) | Candle berlawanan arah terakhir sebelum impuls / displacement searah | (1) Candle lawan terakhir di leg; (2) body impuls ≥ `ImpulseAtrMult × ATR(HTF)`; (3) menembus struktur (BOS/MSS) atau membentuk FVG searah; (4) belum termitigasi | Body candle **close penuh** melewati batas distal zona |
| **FVG** (Fair Value Gap) | Celah 3-candle: `low[c1] > high[c3]` (bullish) atau `high[c1] < low[c3]` (bearish) | (1) Lebar gap ≥ `MinFVGPoints` (dipakai poin, diskalakan per kelas aset); (2) bersih (wick lawan tidak menutup gap); (3) terkait displacement searah; (4) unmitigated | Gap terisi penuh (harga menembus batas lawan gap); mitigasi parsial dicatat sebagai `fill_pct` |

Jenis lanjutan (BB, MB, RB, PB, BPR, IFVG, likuiditas BSL/SSL, Supply-Demand RBD/DBR) hanya aktif bila lolos syarat yang sama ketatnya dan harus menunjuk `anchor_swing_id` + `sweep_flag`/`bos_or_mss_ref`. Tidak ada zona "fleksibel" tanpa trace.

### Acceptance criteria (kredibilitas trader)
Zona / sinyal zona **ditolak** (tidak boleh `valid`) bila gagal salah satu:
1. **Trace ke swing**: `anchor_swing_id` menunjuk swing HTF yang dapat ditunjukkan di chart (bukan high/low acak).
2. **Trace ke sweep / BOS**: ada `sweep_flag` (wick menembus swing lalu close kembali) atau `bos_or_mss_ref` sebagai bukti disposisi.
3. **Displacement terukur**: body impuls ≥ `ImpulseAtrMult × ATR(HTF)` dan **bukan** candle doji / range sempit.
4. **FVG bersih & cukup**: lebar ≥ `MinFVGPoints`; bila `RequireImbalance=true`, OB wajib disertai FVG/imbalance.
5. **Belum termitigasi** sesuai aturan invalidasi (§tabel). Zona mitigated tidak boleh memicu entry.
6. **Audit log**: setiap zona valid menulis baris log berisi `kind, dir, tf, batas, formed_time, anchor_swing_id, sweep_flag, bos_or_mss_ref, displacement_atr_mult, fill_pct, reason_code`. Setiap penolakan juga tercatat dengan `reject_reason`.
7. **Sensitivitas parameter**: perubahan `MinFVGPoints`, `ImpulseAtrMult`, `RequireImbalance` harus mengubah jumlah zona valid dan metrik backtest (bukan kurva identik).
8. **Uji sampel manual**: ≥ 20 sampel chart XAUUSD M1 (HTF M15) dan M5 (HTF H1) diaudit trader; ≥ 90% zona bertanda `valid` harus diakui trader sebagai zona kredibel (OB/FVG nyata, bukan artefak). Sampel yang gagal menjadi regression test tetap.

### Task breakdown
- [ ] Implementasi scanner OB/FVG di HTF sesuai peta.
- [ ] Pemeriksaan satu fungsi gate validasi (semua syarat AC di atas) -> hanya `valid` yang lolos.
- [ ] Pencatatan audit log + `reject_reason` untuk semua kandidat.
- [ ] Unit test: kasus valid, FVG kotor, FVG kecil, displacement lemah, zona termitigasi.
- [ ] Audit sampel trader 20 chart & determinasi kriteria.

---

## 3.6 CyclePolicy — Decision Matrix

### Tugas
Menerjemahkan snapshot **scoreboard** (HTF bias, status zona, thrust state, basket health, guard state) menjadi **satu aksi deterministik** per evaluasi, dengan prioritas tetap. Tidak ada cabang "fleksibel". Setiap aksi menulis log `reason_code` + skor. Posisi berlawanan = thesis baru, bukan averaging tanpa struktur.

### Urutan prioritas (wajib dievaluasi dari atas)
1. **Guard** (hard equity, margin, daily loss, spread, max layer, max lot, max margin)
2. **HTF invalidasi** (zona thesis mitigated / bias HTF berbalik + BOS HTF lawan)
3. **Thrust** (state thrust + skor konfirmasi LTF)
4. **Aksi** (tabel di bawah)

### Input scoreboard (semua deterministik)
| Field | Sumber | Nilai |
|-------|--------|-------|
| `htf_bias` | struktur HTF | BULL / BEAR / NEUTRAL |
| `zone_status` | §3.2 | VALID / MITIGATED / INVALID |
| `thesis_alive` | `htf_bias` searah siklus **dan** `zone_status=VALID` **dan** thrust ≠ REVERSING | true / false |
| `thrust_state` | state machine LTF | BUILDING / MATURE / EXHAUSTING / REVERSING |
| `thrust_score` | skor dorongan (displacement, durasi, ATR) | 0–100 |
| `basket_state` | health siklus (floating, layer count, avg price, repair) | OK / UNDER_WATER / STRESS |
| `grid_step_hit` | jarak step grid dan struktur tap zona / sweep+reclaim | true / false |
| `guard_state` | hasil evaluasi guard | OK / TRIGGERED(reason) |

### Decision matrix (deterministik)
| Prioritas | Kondisi (semua harus benar kecuali disebut lain) | Aksi | reason_code |
|-----------|--------------------------------------------------|------|-------------|
| 1 | `guard_state = TRIGGERED(reason)` | aksi guard sesuai reason (pause entry / close cycle / hard stop / cooldown) | `GUARD_<REASON>` |
| 2 | Reversal terkonfirmasi: `htf_bias` lawan **dan** `thrust_state=REVERSING` **dan** `thrust_score ≥ ReversalScoreMin` | **candidate:** close cycle atau hedge penuh sesuai ruang; escalation | `REVERSAL_CONFIRMED` |
| 3 | Thesis mati: `zone_status=INVALID` atau `thesis_alive=false` (HTF lawan / BOS lawan) | **pause** layer searah thesis (bukan karena rugi semata); lihat eskalasi | `THESIS_DEAD_PAUSE` |
| 4 | `basket_state=STRESS` dan thesis hidup dan `guard_state=OK` dan cap belum terlampaui | boleh `ADD_LAYER` hanya bila `grid_step_hit=true` **dan** struktur mendukung (tap zona HTF valid atau sweep+reclaim searah recovery); lot sesuai progresi 1.35–1.45× dan cap | `ADD_LAYER_THESIS_ALIVE` |
| 5 | `basket_state=UNDER_WATER` dan thesis hidup | tambah layer hanya bila `grid_step_hit=true` dan struktur mendukung; jika tidak -> `HOLD` | `ADD_LAYER_STRUCT_SUPPORT` / `HOLD_NO_STRUCT` |
| 6 | `thrust_state` BUILDING/MATURE searah basket, basket profit | hold profit, trailing basket memperlebar floor; jangan potong terlalu awal | `HOLD_PROFIT_TRAIL` |
| 7 | `thrust_state=EXHAUSTING` atau `thrust_score` turun | perketat / trim layer terjauh bila ruang | `TRIM_EXHAUSTING` |
| 8 | Tidak ada kondisi di atas | tidak ada aksi | `NO_OP` |

Catatan: **bukan aturan** "basket rugi = dilarang tambah layer". Rugi diperbolehkan `ADD_LAYER` selama thesis hidup, step + struktur mendukung, dan cap belum terlampaui. **Layer wajib ditahan** bila reversal HTF+thrust terkonfirmasi, guard aktif, atau thesis zona invalid.

### Recovery escalation (saat gagal / rugi) — urutan
| Tahap | Pemicu | Aksi | Batasan |
|-------|--------|------|---------|
| E1 Pause | `THESIS_DEAD_PAUSE` | hentikan penambahan layer searah thesis lama | tidak menutup posisi otomatis |
| E2 Hedge parsial / trim | ruang tersedia **dan** reversal sedang berkembang (skor reversal naik) | hedge parsial atau trim layer terjauh | hanya bila `guard_state=OK` |
| E3 Counter-cycle | skor reversal ≥ ambang entry awal dan HTF sama ketat (bias HTF lawan + zona valid lawan + thrust) | buka siklus counter sebagai **thesis baru** (magic/cycle baru), bukan averaging | wajib `reason_code=COUNTER_THESIS_NEW`, log skor |
| E4 Close + cooldown / hard stop | perilaku gagal, guard aktif, thesis invalid total, atau cap triggers | close cycle + cooldown atau hard stop sesuai guard (~12–15% DD ekuitas; daily pause ~3–5%) | deterministik; cooldown time dan state tersimpan |

Progresi lot: 1.35–1.45× per layer; max layer 7–8 per sisi per siklus (kalibrasi XAU dulu); hard cap lot & max margin.

### Acceptance criteria CyclePolicy
1. Evaluasi selalu memilih **tepat satu** aksi dari prioritas tertinggi yang terpenuhi (no ambiguity, no fallback "fleksibel").
2. Setiap evaluasi menulis baris log: timestamp, scoreboard snapshot (semua field), `htf_bias`, `thesis_alive`, `thrust_state`, `thrust_score`, `basket_state`, `guard_state`, aksi terpilih, `reason_code`, skor yang dipakai.
3. `ADD_LAYER` pada floating rugi **diterima** bila `thesis_alive=true`, `grid_step_hit=true`, struktur mendukung, cap OK; **ditolak** bila salah satu gagal (uji unit untuk tiap pasangan).
4. Guard selalu menang: dengan guard TRIGGERED tidak boleh ada aksi entry/add apa pun.
5. Reversal terkonfirmasi selalu mengalahkan `ADD_LAYER`.
6. Eskalasi E1–E4 hanya terjadi pada kondisi yang didefinisikan; tidak ada flip/hedge/counter otomatis karena warna ekuitas merah saja.
7. Uji sensitivitas: perubahan ambang skor reversal, `ReversalScoreMin`, lot progression, dan cap mengubah distribusi aksi dan metrik backtest.
8. Uji backtest: tidak ada siklus yang melewati cap layer/lot/margin/DD tanpa tercatat reason guard.

### Task breakdown
- [ ] Definisi enum `CycleAction`, `ReasonCode`, `GuardReason`, `ThrustState` dipakai bersama scoreboard.
- [ ] Implementasi `EvaluateCyclePolicy(scoreboard)` sesuai tabel prioritas (deterministik).
- [ ] Implementasi logika eskalasi E1–E4 + state cooldown.
- [ ] Unit test prioritas: guard > reversal > thesis_dead > add_layer > hold/trim > no_op.
- [ ] Unit test `ADD_LAYER` rugi (thesis hidup vs thesis mati, step hit/not, cap).
- [ ] Verifikasi audit log reason codes di backtest.

---

*Terakhir diselaraskan: 2026-12-21 (WIB).*
