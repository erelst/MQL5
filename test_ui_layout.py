#!/usr/bin/env python3
"""Static layout harness for MultiRuleAutoTrader dashboard form.

Parses CreateDashboardUI() out of the .mq5, walks the real if/else tree, and
enumerates every reachable form state (tab x grid/reversal x direction x every
mode toggle). For each state it recomputes the rectangles MQL5 would create and
asserts:

  1. no control overlaps the tab button strip (the bug fixed in 3ecbadb),
  2. no two controls overlap each other,
  3. every form control stays inside CARD_FORM_DECK (per-tab height),
  4. labels (width estimated from font size) do not run over a control that
     starts to their right on the same row.

Run: python3 test_ui_layout.py
"""
import itertools
import os
import re
import sys

SRC_CANDIDATES = [
    os.path.join(os.path.dirname(os.path.abspath(__file__)),
                 "MultiRuleAutoTrader", "MultiRuleAutoTrader.mq5"),
]

ROOT_X, ROOT_Y = 20, 20
WIN_W, WIN_H = 1040, 623  # tab TRADE tertinggi (deck 260)
UPPER_Y = ROOT_Y + 44
FORM_X0 = ROOT_X + 14
FORM_W = 540
FORM_Y0, FORM_H = UPPER_Y, 232
TAB_Y = UPPER_Y + 22
TAB_H = 20


def form_deck_h_for_state(state):
    """Cerminkan ComputeFormDeckLayout: deck_h = (row_i_y - upper_y) + 32."""
    tab = state.get("g_form_tab", 0)
    if isinstance(tab, str) and str(tab).isdigit():
        tab = int(tab)
    elif isinstance(tab, str):
        tab = 0
    grid = bool(state.get("form_grid_sig", False))
    if tab == 1:
        return 140
    if tab == 2:
        return 190 if grid else 228
    return 260


def load_source(path=None):
    if path:
        return open(path, encoding="utf-8", errors="replace").read()
    for c in SRC_CANDIDATES:
        if os.path.exists(c):
            return open(c, encoding="utf-8", errors="replace").read()
    raise SystemExit("MultiRuleAutoTrader.mq5 not found")


def extract_ui_block(src):
    i = src.index("void CreateDashboardUI()\n{")
    j = src.index("void RenderTableHeaders(int root_x", i)
    return src[src.index("{", i) + 1:j]


def tokenize(block):
    """Split into ('stmt', text) / ('{',) / ('}',) skipping comments/strings."""
    toks, cur, i, n = [], "", 0, len(block)
    while i < n:
        c = block[i]
        if c == '"':
            j = i + 1
            while j < n:
                if block[j] == "\\":
                    j += 2
                    continue
                if block[j] == '"':
                    break
                j += 1
            cur += block[i:j + 1]
            i = j + 1
            continue
        if block[i:i + 2] == "//":
            j = block.find("\n", i)
            i = n if j < 0 else j + 1
            continue
        if c in ";{}":
            if cur.strip():
                toks.append(("stmt", cur.strip()))
            toks.append((c, c))
            cur = ""
            i += 1
            continue
        cur += c
        i += 1
    if cur.strip():
        toks.append(("stmt", cur.strip()))
    return toks


COND_RE = re.compile(r"^(?:else\s+)?if\s*\((.*)\)\s*$", re.S)


def cond_text(st):
    m = COND_RE.match(st)
    if not m:
        return None
    return m.group(1).strip()


def parse_seq(toks, i, conds, out):
    n = len(toks)
    while i < n:
        kind, text = toks[i]
        if kind == "}":
            return i + 1
        if kind == "{":
            i += 1
            continue
        if text.startswith("else"):
            # stray else without visible if chain: skip its body
            i += 1
            if i < n and toks[i][0] == "{":
                i = parse_seq(toks, i + 1, conds, out)
            else:
                i += 1
            continue
        c = cond_text(text)
        if c is not None:
            i = parse_ifchain(toks, i, conds, out)
            continue
        out.append((list(conds), text))
        i += 1
    return i


def parse_ifchain(toks, i, conds, out):
    n = len(toks)
    prior = []          # conditions of all earlier branches in this chain
    while True:
        kind, text = toks[i]
        if text.startswith("else"):
            # else / else-if: every earlier branch must have failed, and an
            # else-if keeps its own condition on top of that
            parts = ["not (%s)" % p for p in prior]
            own = cond_text(text)
            if own is not None:
                parts.append(own)
                prior.append("(%s)" % own)
            cond = " and ".join(parts) if parts else "True"
        else:
            cond = cond_text(text)
            prior.append(cond)
        i += 1
        frame = conds + ([cond] if cond != "True" else [])
        if i < n and toks[i][0] == "{":
            i = parse_seq(toks, i + 1, frame, out)
        else:
            out.append((frame, toks[i][1]))
            i += 1
        if i < n and toks[i][0] == "stmt" and toks[i][1].startswith("else"):
            continue
        return i


DECL_RE = re.compile(r"^(?:int|double|bool|long)\s+(\w+)\s*=\s*(.*);?$", re.S)
CREATE_RE = re.compile(r"^Create(Button|Edit|Label|Rect)\s*\((.*)\)$", re.S)


def split_args(s):
    args, cur, depth, instr = [], "", 0, False
    i = 0
    while i < len(s):
        c = s[i]
        if instr:
            cur += c
            if c == "\\":
                cur += s[i + 1]
                i += 2
                continue
            if c == '"':
                instr = False
            i += 1
            continue
        if c == '"':
            instr = True
            cur += c
            i += 1
            continue
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
        if c == "," and depth == 0:
            args.append(cur.strip())
            cur = ""
            i += 1
            continue
        cur += c
        i += 1
    if cur.strip():
        args.append(cur.strip())
    return args


# enum-ish identifiers whose integer values never matter, only equality
IDENTITY_VARS = [
    "TRADE_DIR_BOTH", "TRADE_DIR_BUY", "TRADE_DIR_SELL", "TRADE_DIR_DETECTED",
    "SL_MODE_ATR_PCT", "SL_MODE_RANGE", "SL_MODE_TARGET",
    "TP_MODE_RR", "TP_MODE_TARGET",
    "START_GUARD_TIMER", "START_GUARD_WIB",
    "PARTIAL_FIXED_LOT", "PARTIAL_REWARD_PCT", "PARTIAL_FIXED_MONEY",
    "LOT_RISK_PCT", "LOT_RISK_MONEY", "LOT_FIXED",
    "SIGNAL_MODE_COMBO", "SIGNAL_MODE_ANY",
    "PERIOD_M5", "PERIOD_H1",
]

STATES = {
    "g_form_tab": [0, 1, 2],
    "form_grid_sig": [True, False],
    "g_editing_rule_idx": [-1, 0],
    "g_form_direction": ["TRADE_DIR_BOTH", "TRADE_DIR_BUY", "TRADE_DIR_SELL",
                         "TRADE_DIR_DETECTED"],
    "g_form_delay_close": [True, False],
    "g_form_sg_mode": ["START_GUARD_TIMER", "START_GUARD_WIB"],
    "g_form_sl_mode": ["SL_MODE_ATR_PCT", "SL_MODE_RANGE", "SL_MODE_TARGET"],
    "g_form_tp_mode": ["TP_MODE_RR", "TP_MODE_TARGET"],
    "g_form_tf": ["PERIOD_M5", "PERIOD_H1"],
    "g_form_lot_mode": ["LOT_FIXED", "LOT_RISK_PCT", "LOT_RISK_MONEY"],
    "g_form_partial_mode": ["PARTIAL_FIXED_LOT", "PARTIAL_REWARD_PCT"],
    "g_form_sig_mode": ["SIGNAL_MODE_COMBO", "SIGNAL_MODE_ANY"],
}


def build_base_ns():
    ns = {
        "root_x": ROOT_X, "root_y": ROOT_Y, "win_w": WIN_W, "win_h": WIN_H,
        "upper_y": UPPER_Y, "form_w": FORM_W,
        "prev_w": WIN_W - FORM_W - 36, "prev_x": ROOT_X + FORM_W + 22,
        "tab_y": TAB_Y, "table_y": UPPER_Y + 325,
    }
    for k, v in enumerate(IDENTITY_VARS):
        ns[v] = 1000 + k
    return ns


def collect_geometry(out):
    """First pass: evaluate every `int x = expr;` declaration in order."""
    ns = build_base_ns()
    for conds, text in out:
        if text.startswith("int "):
            m = DECL_RE.match(text)
            if m:
                try:
                    ns[m.group(1)] = int(eval(m.group(2), {"__builtins__": {}}, ns))
                except Exception:
                    pass
    return ns


def safe_eval(expr, ns):
    try:
        return eval(expr, {"__builtins__": {}}, ns)
    except Exception:
        return None


def parse_creates(out):
    items = []
    for conds, text in out:
        m = CREATE_RE.match(text)
        if not m:
            continue
        kind = m.group(1)
        args = split_args(m.group(2))
        items.append((conds, kind, args))
    return items


def rect_of(kind, args, ns):
    """Return (x, y, w, h) for a control, or None when not geometry-bearing."""
    try:
        if kind in ("Button", "Edit", "Rect"):
            x = safe_eval(args[1], ns)
            y = safe_eval(args[2], ns)
            w = safe_eval(args[3], ns)
            h = safe_eval(args[4], ns)
            if None in (x, y, w, h):
                return None
            return (int(x), int(y), int(w), int(h))
        if kind == "Label":
            x = safe_eval(args[1], ns)
            y = safe_eval(args[2], ns)
            if x is None or y is None:
                return None
            txt = eval(args[3], {"__builtins__": {}}, ns) if args[3].startswith('"') else ""
            # last numeric args are font size and bold flag
            size = 8
            for a in args[4:]:
                v = safe_eval(a, ns)
                if isinstance(v, int) and 6 <= v <= 12:
                    size = v
            w = int(len(str(txt)) * (4.4 + 0.5 * (size - 7)))
            return (int(x), int(y), w, size + 5)
    except Exception:
        return None
    return None


OUTSIDE_DECK = {
    "WIN_BG", "WIN_TOP", "WIN_TITLE", "WIN_TAG", "LBL_NOTIF_TOP", "BTN_TOGGLE_MASTER",
    "BTN_PUSH_OPEN", "BTN_PUSH_SL", "BTN_PUSH_TP", "BTN_PUSH_PART",
    "CARD_TABLE", "TH_BG", "CARD_SIM_BOX", "SIM_BOX_TOP", "SIM_BOX_TITLE",
    "SIM_BOX_TAG",
}

IDENT_RE = re.compile(r"[A-Za-z_]\w*")


def conds_true(conds, state):
    for c in conds:
        try:
            if not eval(c, {"__builtins__": {}}, dict(state)):
                return False
        except Exception:
            # conditions referencing something unexpected: treat as false
            return False
    return True


def overlaps(a, b):
    ax, ay, aw, ah = a
    bx, by, bw, bh = b
    return ax < bx + bw and bx < ax + aw and ay < by + bh and by < ay + ah


def analyse(src, verbose=False):
    block = extract_ui_block(src)
    toks = tokenize(block)
    out = []
    parse_seq(toks, 0, [], out)
    ns = collect_geometry(out)
    creates = parse_creates(out)

    state_keys = [k for k in STATES]
    var_names = set(IDENT_RE.findall(block)) | set(ns)

    # per-create: which state vars affect its condition, and which affect its rect
    cond_cache = {}
    rect_cache = {}
    meta = []
    for idx, (conds, kind, args) in enumerate(creates):
        cvars = tuple(sorted({t for c in conds for t in IDENT_RE.findall(c)
                              if t in STATES}))
        rvars = tuple(sorted({t for a in args[1:6] for t in IDENT_RE.findall(a)
                              if t in ns or t in STATES}))
        meta.append((conds, kind, args, cvars, rvars))

    problems = []
    states_checked = 0
    # coverage guard: every geometry-bearing create must resolve statically,
    # otherwise the sweep silently skips controls (this once hid the Row A bug)
    for conds, kind, args in creates:
        if kind in ("Button", "Edit", "Rect"):
            name = args[0].strip('"')
            if name in OUTSIDE_DECK:
                continue
            if rect_of(kind, args, ns) is None:
                problems.append(("unresolved", {}, name, args[1:5]))
    ranges = [STATES[k] for k in state_keys]
    for combo in itertools.product(*ranges):
        state = {k: (bool(v) if k in ("form_grid_sig", "g_form_delay_close") else v)
                 for k, v in zip(state_keys, combo)}
        full = dict(ns)
        full.update(state)
        deck_h = form_deck_h_for_state(state)
        full["form_deck_h"] = deck_h
        tab = state.get("g_form_tab", 0)
        grid = bool(state.get("form_grid_sig", False))
        if tab == 1:
            row_i_off = 108
        elif tab == 2:
            row_i_off = 158 if grid else 196
        else:
            row_i_off = 228
        full["row_i_y"] = full.get("upper_y", UPPER_Y) + row_i_off
        full["table_y"] = full.get("upper_y", UPPER_Y) + deck_h + 5
        full["win_h"] = full["table_y"] + 270 + 26
        live = []
        for i, (conds, kind, args, cvars, rvars) in enumerate(meta):
            ckey = (i, tuple(str(state[v]) for v in cvars))
            ok = cond_cache.get(ckey)
            if ok is None:
                ok = conds_true(conds, full)
                cond_cache[ckey] = ok
            if not ok:
                continue
            rkey = (i, deck_h, row_i_off, tuple(str(full.get(v, ns.get(v))) for v in rvars))
            r = rect_cache.get(rkey)
            if r is None:
                r = rect_of(kind, args, full) or False
                rect_cache[rkey] = r
            if not r:
                continue
            live.append((args[0].strip('"'), kind, r))
        form_controls = [(n, k, r) for n, k, r in live
                         if n not in OUTSIDE_DECK]
        solids = [(n, k, r) for n, k, r in form_controls
                  if k in ("Button", "Edit")]
        for n, k, r in solids:
            if n.startswith("BTN_TAB_"):
                continue
            if r[1] < TAB_Y + TAB_H and r[1] + r[3] > TAB_Y:
                problems.append(("tab-strip", state, n, r))
        for (n1, _, r1), (n2, _, r2) in itertools.combinations(solids, 2):
            if n1 == n2:
                continue
            if overlaps(r1, r2):
                problems.append(("overlap", state, "%s vs %s" % (n1, n2), r1, r2))
        for n, k, r in form_controls:
            if r[0] < FORM_X0 or r[0] + r[2] > FORM_X0 + FORM_W:
                problems.append(("card-x", state, n, r))
            deck_h = form_deck_h_for_state(state)
            if r[1] < FORM_Y0 or r[1] + r[3] > FORM_Y0 + deck_h:
                problems.append(("card-y", state, n, r))
        for n, k, r in form_controls:
            if k != "Label":
                continue
            for n2, k2, r2 in solids:
                if r2[0] <= r[0]:
                    continue
                same_row = r[1] < r2[1] + r2[3] and r2[1] < r[1] + r[3]
                if same_row and r[0] + r[2] > r2[0] + 4:
                    problems.append(("label-run", state, "%s -> %s" % (n, n2), r, r2))
        states_checked += 1
    if verbose:
        print("states checked:", states_checked)
    return problems, states_checked



def preview_bottom(src):
    """Lowest y (relative to upper_y) used by preview labels in SIM_L*."""
    i = src.index("void UpdatePreviewTerminalBox()\n{")
    j = src.index("\nvoid UpdateDashboardUI()", i)
    body = src[i:j]
    line_y = 32                      # line_y = upper_y + 32
    best = 0
    for m in re.finditer(r'CreateLabel\("SIM_L\w*", prev_x \+ 10, line_y(?:\s*\+\s*(\d+))?', body):
        off = int(m.group(1)) if m.group(1) else 0
        best = max(best, line_y + off + 12)
    # second form: line_y + N already captured; literal "line_y + N" only
    return best


CARD_H_RE = re.compile(r'CreateRect\("CARD_FORM_DECK",[^,]+,[^,]+,[^,]+,\s*(\d+)')


def form_card_height(src):
    """Tinggi kartu form dibaca dari sumber, bukan konstanta harness, supaya
    perbandingan antar-versi (mis. 320px vs 232px) tidak menimbulkan false positive."""
    m = CARD_H_RE.search(src)
    return int(m.group(1)) if m else FORM_H


def check_preview_fits_card(src):
    bottom = preview_bottom(src)
    card = max(form_card_height(src), 260)  # tab TRADE tertinggi
    problems = []
    if bottom > card:
        problems.append(("preview-overflow", {}, "SIM_L* bottom=%d card=%d" % (bottom, card)))
    return problems


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else None
    src = load_source(path)
    problems, n = analyse(src, verbose=True)
    extra = check_preview_fits_card(src)
    if extra:
        problems.extend(extra)
    if not problems:
        print("OK: %d form states, 0 layout overlaps" % n)
        return 0
    seen = set()
    for p in problems:
        key = (p[0], p[2])
        if key in seen:
            continue
        seen.add(key)
        print("FAIL", p)
    print("%d problem groups (%d raw)" % (len(seen), len(problems)))
    return 1


if __name__ == "__main__":
    sys.exit(main())
