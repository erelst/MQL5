#!/usr/bin/env python3
MQ5 = '/home/erel/MQL5/MultiRuleAutoTrader/MultiRuleAutoTrader.mq5'
MANUAL = '/home/erel/MQL5/multirule_user_manual.md'
README = '/home/erel/MQL5/MultiRuleAutoTrader/README.md'

with open(MQ5, encoding='utf-8') as f:
    s = f.read()

if 'DYN: avg pips' not in s:
    anchor = '      else if(g_form_direction == TRADE_DIR_SELL)\n      {\n         CreateLabel("LBL_SL_TGT_S", root_x + 185, row_c_y + 3, "SELL SL TARGET:", CLR_BEAR_NEON, 7, true);\n         CreateEdit("INP_SL_TGT_S", root_x + 285, row_c_y, 110, 20, g_form_sl_target_sell, CLR_CANVAS_BG, CLR_TEXT_PURE);\n         CreateLabel("LBL_SL_HINT", root_x + 405, row_c_y + 3, "*fallback safe SL jika terlewati", CLR_TEXT_MED, 7, false);\n      }\n   }\n   \n   // Row D: Take Profit Mode'
    ins = anchor.replace('   }\n   \n   // Row D:', '   }\n   else if(g_form_sl_mode == SL_MODE_DYNAMIC)\n   {\n      CreateLabel("LBL_SL_VAL", root_x + 185, row_c_y + 3, "%ATR/PIP:", CLR_TEXT_MED, 7, true);\n      CreateEdit("INP_SL_VAL", root_x + 235, row_c_y, 45, 20, FormatFloatClean(g_form_sl_val, 1), CLR_CANVAS_BG, CLR_GOLD_NEON);\n      CreateLabel("LBL_SL_HINT", root_x + 288, row_c_y + 3, "DYN: avg pips ATR%+RANGE(+TARGET jika diisi)", CLR_TEXT_MED, 7, false);\n      if(g_form_direction == TRADE_DIR_BOTH || g_form_direction == TRADE_DIR_DETECTED)\n      {\n         CreateEdit("INP_SL_TGT_B", root_x + 430, row_c_y, 70, 20, g_form_sl_target_buy, CLR_CANVAS_BG, CLR_TEXT_PURE);\n         CreateEdit("INP_SL_TGT_S", root_x + 505, row_c_y, 70, 20, g_form_sl_target_sell, CLR_CANVAS_BG, CLR_TEXT_PURE);\n      }\n      else if(g_form_direction == TRADE_DIR_BUY)\n         CreateEdit("INP_SL_TGT_B", root_x + 340, row_c_y, 80, 20, g_form_sl_target_buy, CLR_CANVAS_BG, CLR_TEXT_PURE);\n      else if(g_form_direction == TRADE_DIR_SELL)\n         CreateEdit("INP_SL_TGT_S", root_x + 340, row_c_y, 80, 20, g_form_sl_target_sell, CLR_CANVAS_BG, CLR_TEXT_PURE);\n   }\n   \n   // Row D:')
    if anchor in s:
        s = s.replace(anchor, ins, 1)
        print('sl_dyn_ui')

if 'sl_part = "DYN"' not in s:
    s = s.replace('else if(g_rules[i].sl_mode == SL_MODE_TARGET)\n         sl_part = "TGT";', 'else if(g_rules[i].sl_mode == SL_MODE_TARGET)\n         sl_part = "TGT";\n      else if(g_rules[i].sl_mode == SL_MODE_DYNAMIC)\n         sl_part = "DYN";', 1)
    print('table_dyn')

if 'SL: [DYNAMIC]' not in s:
    old = '   else if(prev_sl_mode == SL_MODE_TARGET)\n   {\n      sl_clr = CLR_BULL_NEON;'
    new = '   else if(prev_sl_mode == SL_MODE_DYNAMIC)\n   {\n      sl_clr = CLR_GOLD_NEON;\n      sl_desc = StringFormat("SL: [DYNAMIC] avg pips (ATR %%.0f + RANGE + optional TARGET)", prev_sl_val > 0 ? prev_sl_val : 50.0);\n   }\n   else if(prev_sl_mode == SL_MODE_TARGET)\n   {\n      sl_clr = CLR_BULL_NEON;'
    if old in s:
        s = s.replace(old, new, 1)
        print('preview_dyn')

if 'prev_cont_mode' not in s:
    s = s.replace('bool     prev_cont           = false;', 'int      prev_cont_mode      = 0;\n   bool     prev_cont           = false;\n   bool     prev_trail_be        = true;\n   bool     prev_trail_sltp      = true;\n   bool     prev_reject_ks       = false;', 1)
    s = s.replace('prev_cont           = g_rules[idx].continuation_mode;', 'prev_cont           = g_rules[idx].continuation_mode;\n      prev_cont_mode      = g_rules[idx].continuation_mode ? (g_rules[idx].continuation_no_be ? 2 : 1) : 0;\n      prev_trail_be       = g_rules[idx].enable_trail_be;\n      prev_trail_sltp     = g_rules[idx].enable_trail_sltp;\n      prev_reject_ks      = g_rules[idx].enable_standalone_reject_ks;', 1)
    print('prev_vars')

old_cont = 'string cont_info = prev_cont ? "CONT: ON (Wajib All BE)" : "CONT: OFF (Post-Loss SL Lock)";'
if old_cont in s:
    s = s.replace(old_cont, 'string cont_info = (prev_cont_mode == 2) ? "CONT: NoBE" : ((prev_cont_mode == 1) ? "CONT: ON (Wajib All BE)" : "CONT: OFF (Post-Loss SL Lock)");', 1)
    print('cont_preview')

if 'TRAIL: BE' not in s and 'l7 = StringFormat("[4] TRAIL: BE' not in s:
    s = s.replace('string l7 = "[4] AUTO TRAIL ENGINE: AKTIF (ON)";\n      string l8 = "";', 'string l7 = "[4] AUTO TRAIL ENGINE: AKTIF (ON)";\n      if(prev_trail_be || prev_trail_sltp || prev_reject_ks)\n         l7 = StringFormat("[4] TRAIL: BE %s | SLTP %s | REJ-KS %s", prev_trail_be ? "ON" : "OFF", prev_trail_sltp ? "ON" : "OFF", prev_reject_ks ? "ON" : "OFF");\n      string l8 = "";', 1)
    print('trail_preview')

with open(MQ5, 'w', encoding='utf-8') as f:
    f.write(s)

with open(MANUAL, encoding='utf-8') as f:
    m = f.read()
m = m.replace('**4. CYCLE**', '**3 tab** (CYCLE digabung ke TRADE)')
m = m.replace('format **versi 15**', 'format **versi 16**')
m = m.replace('| §4 | `CONT: OFF` vs `CONT: ON` |', '| §4 | CONT OFF / ON / **NoBE** |')
if 'CONT: NoBE' not in m:
    m = m.replace('- **CONT: ON** — Entri searah diperbolehkan jika tidak ada posisi arah lawan, dan **setiap** posisi EA di simbol itu sudah Break-Even', '- **CONT: ON** — Entri searah + **semua** posisi EA di simbol sudah BE\n- **CONT: NoBE** — Entri lanjutan tanpa gate BE global (bawaan **Detected**)', 1)
if 'SL: DYN' not in m and 'SL: ATR%' in m:
    m = m.replace('Mode **SL: ATR%** | **RANGE** | **TARGET**', 'Mode **SL: ATR%** | **RANGE** | **TARGET** | **DYN** (rata-rata pips)', 1)
if 'P+O' not in m:
    m = m.replace('Seluruh kejadian penting', 'Notifikasi push per jenis (P+O/P-SL/P-TP/P-PT, persist v16) plus pop-up Alert. Seluruh kejadian penting', 1)
m = m.replace('**CONT ON**', '**CONT NoBE**', 1)
m = m.replace('TP pada harga pending manual awal** (hanya sebagai penanda visual', 'TP penanda = harga pending awal**; **TP manual di pending = TP Target** posisi EA', 1)
with open(MANUAL, 'w', encoding='utf-8') as f:
    f.write(m)
print('manual')

with open(README, encoding='utf-8') as f:
    r = f.read()
if 'InpPushNotify' not in r:
    r += '\n\n## v16 (2025-12)\n- State v16, push toggles, TRAIL BE/SLTP/REJ, CONT NoBE, SL DYN, Detected TP Target.\n'
with open(README, 'w', encoding='utf-8') as f:
    f.write(r)
print('done')
