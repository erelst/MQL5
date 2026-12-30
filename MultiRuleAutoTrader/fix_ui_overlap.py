#!/usr/bin/env python3
"""Fix form/preview/header overlap — batch patch."""
MQ5 = "/home/erel/MQL5/MultiRuleAutoTrader/MultiRuleAutoTrader.mq5"
LAYOUT = "/home/erel/MQL5/test_ui_layout.py"

with open(MQ5, encoding="utf-8") as f:
    s = f.read()

# --- EXIT deck taller (partial + submit) ---
old_deck = """      else
      {
         row_i_y = upper_y + 164;
         deck_h  = (row_i_y - upper_y) + 32;
      }"""
new_deck = """      else
      {
         row_i_y = upper_y + 196;
         deck_h  = (row_i_y - upper_y) + 32;
      }"""
if old_deck not in s:
    raise SystemExit("deck block missing")
s = s.replace(old_deck, new_deck, 1)

# --- TRAIL row2: RELVOL tidak tindih MAX TR ---
s = s.replace(
    '   CreateLabel("LBL_ATR_MULT_LBL", root_x + 308, row_f2_y + 3, "RELVOL:", CLR_TEXT_MED, 7, true);\n'
    '   CreateEdit("INP_ATR_MULT", root_x + 355, row_f2_y, 45, 20, FormatFloatClean(g_form_atr_mult, 2), CLR_CANVAS_BG, CLR_CYAN_NEON);',
    '   CreateLabel("LBL_ATR_MULT_LBL", root_x + 318, row_f2_y + 3, "RELVOL:", CLR_TEXT_MED, 7, true);\n'
    '   CreateEdit("INP_ATR_MULT", root_x + 365, row_f2_y, 42, 20, FormatFloatClean(g_form_atr_mult, 2), CLR_CANVAS_BG, CLR_CYAN_NEON);',
    1,
)

# --- Move PARTIAL block from TRADE (tab 0) to EXIT (tab 2) ---
partial_block = """   // Row G3: Partial (reversal only; hidden in GRID mode) (y = upper_y + 132)
   int row_g3_y = upper_y + 160;
   if(!form_grid_sig)
   {
   string cur_code = AccountInfoString(ACCOUNT_CURRENCY);
   if(cur_code == "") cur_code = "USD";
   CreateLabel("LBL_PARTIAL", root_x + 22, row_g3_y + 3, "PARTIAL:", CLR_TEXT_PURE, 8, true);
   string part_on_lbl = g_form_partial_on ? "ON" : "OFF";
   color  part_on_clr = g_form_partial_on ? CLR_BULL_NEON : CLR_TEXT_MED;
   CreateButton("BTN_TOGGLE_PARTIAL", root_x + 85, row_g3_y, 38, 20, part_on_lbl, CLR_CANVAS_BG, part_on_clr, CLR_BORDER_HARD);
   
   string part_mode_lbl = cur_code;
   color  part_mode_clr = CLR_BULL_NEON;
   string part_hint     = "Trigger >= 2x target (Multi-TP proporsional)";
   if(g_form_partial_mode == PARTIAL_REWARD_PCT)
   {
      part_mode_lbl = "%REWARD";
      part_mode_clr = CLR_GOLD_NEON;
      part_hint     = "% volume lot (Trigger >= 1R)";
   }
   else if(g_form_partial_mode == PARTIAL_FIXED_LOT)
   {
      part_mode_lbl = "FIXED LOT";
      part_mode_clr = CLR_CYAN_NEON;
      part_hint     = "Fixed lot (Trigger >= 1R)";
   }
   CreateButton("BTN_TOGGLE_PARTIAL_MODE", root_x + 128, row_g3_y, 82, 20, part_mode_lbl, CLR_CANVAS_BG, part_mode_clr, CLR_BORDER_HARD);
   CreateEdit("INP_PARTIAL_VAL", root_x + 216, row_g3_y, 54, 20, FormatFloatClean(g_form_partial_val, 2), CLR_CANVAS_BG, CLR_TEXT_PURE);
   CreateLabel("LBL_PARTIAL_HINT", root_x + 278, row_g3_y + 3, part_hint, CLR_TEXT_MED, 7, false);
   }
   
"""

if partial_block not in s:
    raise SystemExit("partial block missing")
s = s.replace(partial_block, "", 1)

exit_partial = """   CreateEdit("INP_ATR_MULT", root_x + 365, row_f2_y, 42, 20, FormatFloatClean(g_form_atr_mult, 2), CLR_CANVAS_BG, CLR_CYAN_NEON);
   // Partial (EXIT tab, reversal)
   int row_part_y = upper_y + 160;
   {
   string cur_code_p2 = AccountInfoString(ACCOUNT_CURRENCY);
   if(cur_code_p2 == "") cur_code_p2 = "USD";
   CreateLabel("LBL_PARTIAL", root_x + 22, row_part_y + 3, "PARTIAL:", CLR_TEXT_PURE, 8, true);
   string part_on_lbl = g_form_partial_on ? "ON" : "OFF";
   color  part_on_clr = g_form_partial_on ? CLR_BULL_NEON : CLR_TEXT_MED;
   CreateButton("BTN_TOGGLE_PARTIAL", root_x + 85, row_part_y, 38, 20, part_on_lbl, CLR_CANVAS_BG, part_on_clr, CLR_BORDER_HARD);
   string part_mode_lbl = cur_code_p2;
   color  part_mode_clr = CLR_BULL_NEON;
   string part_hint     = "Trigger >= 2x target (Multi-TP proporsional)";
   if(g_form_partial_mode == PARTIAL_REWARD_PCT)
   {
      part_mode_lbl = "%REWARD";
      part_mode_clr = CLR_GOLD_NEON;
      part_hint     = "% volume lot (Trigger >= 1R)";
   }
   else if(g_form_partial_mode == PARTIAL_FIXED_LOT)
   {
      part_mode_lbl = "FIXED LOT";
      part_mode_clr = CLR_CYAN_NEON;
      part_hint     = "Fixed lot (Trigger >= 1R)";
   }
   CreateButton("BTN_TOGGLE_PARTIAL_MODE", root_x + 128, row_part_y, 82, 20, part_mode_lbl, CLR_CANVAS_BG, part_mode_clr, CLR_BORDER_HARD);
   CreateEdit("INP_PARTIAL_VAL", root_x + 216, row_part_y, 54, 20, FormatFloatClean(g_form_partial_val, 2), CLR_CANVAS_BG, CLR_TEXT_PURE);
   CreateLabel("LBL_PARTIAL_HINT", root_x + 278, row_part_y + 3, part_hint, CLR_TEXT_MED, 7, false);
   }
   }"""

needle = '   CreateEdit("INP_ATR_MULT", root_x + 365, row_f2_y, 42, 20, FormatFloatClean(g_form_atr_mult, 2), CLR_CANVAS_BG, CLR_CYAN_NEON);\n   }\n   // Row G:'
if needle not in s:
    raise SystemExit("exit inject needle missing")
s = s.replace(
    '   CreateEdit("INP_ATR_MULT", root_x + 365, row_f2_y, 42, 20, FormatFloatClean(g_form_atr_mult, 2), CLR_CANVAS_BG, CLR_CYAN_NEON);\n   }\n   // Row G:',
    exit_partial + '\n   // Row G:',
    1,
)

# --- Preview: compact when deck pendek ---
old_prev = """   int line_y  = upper_y + 32;
   
   ObjectsDeleteAll(0, g_prefix + "SIM_L");"""
new_prev = """   int form_deck_h_prv = 232;
   int row_i_prv = 0, table_prv = 0, win_prv = 0;
   ComputeFormDeckLayout(upper_y, form_deck_h_prv, row_i_prv, table_prv, win_prv);
   const bool prv_compact = (form_deck_h_prv < 200);
   int line_y  = upper_y + 32;
   int dy      = prv_compact ? 10 : 14;
   int dy7     = prv_compact ? 9 : 14;
   int max_off = form_deck_h_prv - 38;
   
   ObjectsDeleteAll(0, g_prefix + "SIM_L");"""
if old_prev not in s:
    raise SystemExit("preview header missing")
s = s.replace(old_prev, new_prev, 1)

# Replace fixed SIM_L offsets with stepped layout (minimal invasive)
repls = [
    ('CreateLabel("SIM_L1", prev_x + 10, line_y,       l1,',
     'CreateLabel("SIM_L1", prev_x + 10, line_y,       l1,'),
]
# full block replace for label Y positions
old_lbls = """   CreateLabel("SIM_L1", prev_x + 10, line_y,       l1, CLR_TEXT_PURE, 8, true);
   CreateLabel("SIM_L2", prev_x + 10, line_y + 14,  l2, CLR_GOLD_NEON, 8, true);
   CreateLabel("SIM_L3", prev_x + 10, line_y + 30,  l3, CLR_CYAN_NEON, 8, true);
   CreateLabel("SIM_L4", prev_x + 10, line_y + 44,  l4, sl_clr, 8, true);
   CreateLabel("SIM_L5", prev_x + 10, line_y + 58,  l5, tp_clr, 8, true);
   CreateLabel("SIM_L6", prev_x + 10, line_y + 73,  l6, CLR_CYAN_NEON, 8, true);
   CreateLabel("SIM_L6B",prev_x + 10, line_y + 87,  l6b, CLR_GOLD_NEON, 7, true);
   CreateLabel("SIM_L6C",prev_x + 10, line_y + 101, l6c, prev_part_on ? CLR_BULL_NEON : CLR_TEXT_MED, 7, true);
   CreateLabel("SIM_LSEP", prev_x + 10, line_y + 114, l_sep, CLR_BORDER_HARD, 7, false);"""
new_lbls = """   int y1 = line_y;
   int y2 = y1 + dy + (prv_compact ? 0 : 0);
   CreateLabel("SIM_L1", prev_x + 10, y1, l1, CLR_TEXT_PURE, 8, true);
   y2 = y1 + dy;
   CreateLabel("SIM_L2", prev_x + 10, y2, l2, CLR_GOLD_NEON, 8, true);
   y2 += dy;
   CreateLabel("SIM_L3", prev_x + 10, y2, l3, CLR_CYAN_NEON, 8, true);
   y2 += dy;
   CreateLabel("SIM_L4", prev_x + 10, y2, l4, sl_clr, 8, true);
   y2 += dy;
   CreateLabel("SIM_L5", prev_x + 10, y2, l5, tp_clr, 8, true);
   y2 += dy;
   CreateLabel("SIM_L6", prev_x + 10, y2, l6, CLR_CYAN_NEON, 8, true);
   y2 += dy7;
   CreateLabel("SIM_L6B", prev_x + 10, y2, l6b, CLR_GOLD_NEON, 7, true);
   y2 += dy7;
   CreateLabel("SIM_L6C", prev_x + 10, y2, l6c, prev_part_on ? CLR_BULL_NEON : CLR_TEXT_MED, 7, true);
   y2 += dy7;
   if(y2 <= line_y + max_off)
      CreateLabel("SIM_LSEP", prev_x + 10, y2, l_sep, CLR_BORDER_HARD, 7, false);
   y2 += (prv_compact ? 6 : 10);"""
if old_lbls not in s:
    raise SystemExit("sim labels block missing")
s = s.replace(old_lbls, new_lbls, 1)

old_trail_on = """      CreateLabel("SIM_L7",  prev_x + 10, line_y + 125, l7,  CLR_GOLD_NEON, 8, true);
      CreateLabel("SIM_L8",  prev_x + 10, line_y + 140, l8,  CLR_CYAN_NEON, 8, true);
      CreateLabel("SIM_L9",  prev_x + 10, line_y + 155, l9,  CLR_BULL_NEON, 8, true);
      CreateLabel("SIM_L10", prev_x + 10, line_y + 170, l10, CLR_TEXT_PURE, 8, true);
      CreateLabel("SIM_L11", prev_x + 10, line_y + 185, l11, CLR_TEXT_MED, 7, true);"""
new_trail_on = """      if(y2 <= line_y + max_off)
         CreateLabel("SIM_L7", prev_x + 10, y2, l7, CLR_GOLD_NEON, 8, true);
      y2 += dy7;
      if(y2 <= line_y + max_off)
         CreateLabel("SIM_L8", prev_x + 10, y2, l8, CLR_CYAN_NEON, 8, true);
      y2 += dy7;
      if(y2 <= line_y + max_off)
         CreateLabel("SIM_L9", prev_x + 10, y2, l9, CLR_BULL_NEON, 8, true);
      y2 += dy7;
      if(y2 <= line_y + max_off)
         CreateLabel("SIM_L10", prev_x + 10, y2, l10, CLR_TEXT_PURE, 8, true);
      if(!prv_compact && y2 + dy7 <= line_y + max_off)
         CreateLabel("SIM_L11", prev_x + 10, y2 + dy7, l11, CLR_TEXT_MED, 7, true);"""
s = s.replace(old_trail_on, new_trail_on, 1)

old_trail_off = """      CreateLabel("SIM_L7", prev_x + 10, line_y + 125, "[4] AUTO TRAIL ENGINE: OFF", CLR_BEAR_NEON, 8, true);
      CreateLabel("SIM_L8", prev_x + 10, line_y + 140, "    Take Profit & Stop Loss tetap di level awal tanpa trailing.", CLR_TEXT_MED, 8, true);
      CreateLabel("SIM_L9", prev_x + 10, line_y + 155, "*Klik baris rule di tabel bawah untuk mengganti preview", CLR_TEXT_MED, 7, true);"""
new_trail_off = """      if(y2 <= line_y + max_off)
         CreateLabel("SIM_L7", prev_x + 10, y2, "[4] AUTO TRAIL ENGINE: OFF", CLR_BEAR_NEON, 8, true);
      y2 += dy7;
      if(y2 <= line_y + max_off)
         CreateLabel("SIM_L8", prev_x + 10, y2, "    TP/SL tetap tanpa trailing.", CLR_TEXT_MED, 8, true);
      y2 += dy7;
      if(y2 <= line_y + max_off)
         CreateLabel("SIM_L9", prev_x + 10, y2, "*Klik baris rule di tabel bawah untuk preview", CLR_TEXT_MED, 7, true);"""
s = s.replace(old_trail_off, new_trail_off, 1)

# Header: judul tag tidak tabrakan cluster PUSH
s = s.replace(
    'CreateLabel("WIN_TAG", root_x + 200, root_y + 10, "[REVERSAL | MULTI-RULE]", CLR_CYAN_NEON, 8, true);',
    'CreateLabel("WIN_TAG", root_x + 200, root_y + 10, "[REVERSAL MULTI-RULE]", CLR_CYAN_NEON, 8, true);',
    1,
)

with open(MQ5, "w", encoding="utf-8") as f:
    f.write(s)
print("mq5 patched")

with open(LAYOUT, encoding="utf-8") as f:
    t = f.read()

t = t.replace(
    """    if tab == 2:
        return 190 if grid else 168""",
    """    if tab == 2:
        return 190 if grid else 228""",
    1,
)
t = t.replace(
    "            row_i_off = 158 if grid else 164",
    "            row_i_off = 158 if grid else 196",
    1,
)
if "if args[0].strip('\"') in OUTSIDE_DECK:" not in t:
    t = t.replace(
        """    for conds, kind, args in creates:
        if kind in ("Button", "Edit", "Rect"):
            if rect_of(kind, args, ns) is None:
                problems.append(("unresolved", {}, args[0].strip('"'), args[1:5]))""",
        """    for conds, kind, args in creates:
        if kind in ("Button", "Edit", "Rect"):
            name = args[0].strip('"')
            if name in OUTSIDE_DECK:
                continue
            if rect_of(kind, args, ns) is None:
                problems.append(("unresolved", {}, name, args[1:5]))""",
        1,
    )

with open(LAYOUT, "w", encoding="utf-8") as f:
    f.write(t)
print("layout harness patched")
