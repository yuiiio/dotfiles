#!/usr/bin/env bash
# box2md.sh — 罫線（┌─┬─┐ │ ├─┼─┤ └─┴─┘）の表を、テキストでも列がそろう Markdown 表に変換する
#
# 使い方:
#   ./box2md.sh [オプション] [ファイル ...]   （ファイルを省略すると標準入力）
#   pbpaste | ./box2md.sh > out.md
#
# オプション:
#   -a  曖昧幅の文字（× ○ ─ など）を全角（2 桁）として数える
#   -l  数値の列も右寄せにせず、すべて左寄せにする
#
# ・表以外の行と ``` で囲まれた部分はそのまま出力します。
# ・1 つのセルが複数行に折り返されている表は、1 行につなげます。
# ・全角文字は 2 桁、半角文字は 1 桁として列の幅をそろえます。

set -euo pipefail

PY_SCRIPT=$(cat <<'PY'
import sys, re, argparse, unicodedata

ap = argparse.ArgumentParser(prog="box2md.sh")
ap.add_argument("-a", action="store_true", help="曖昧幅の文字を全角として数える")
ap.add_argument("-l", action="store_true", help="数値の列も左寄せにする")
ap.add_argument("files", nargs="*")
args = ap.parse_args()

WIDE = {"W", "F", "A"} if args.a else {"W", "F"}

def width(s):
    n = 0
    for c in s:
        if unicodedata.combining(c):
            continue
        n += 2 if unicodedata.east_asian_width(c) in WIDE else 1
    return n

def narrow(c):
    return unicodedata.east_asian_width(c) not in {"W", "F"}

NO_SPACE_BEFORE = set("）」』】〕、。，．：；！？〜・／％")
NO_SPACE_AFTER = set("（「『【〔〜・／")

def join(a, b):
    """折り返された断片をつなぐ。半角どうし・半角と全角の境目には空白を入れる"""
    if not a:
        return b
    if not b:
        return a
    pa, nb = a[-1], b[0]
    if nb in NO_SPACE_BEFORE or pa in NO_SPACE_AFTER:
        return a + b
    if narrow(pa) or narrow(nb):
        return a + " " + b
    return a + b

BORDER = re.compile(r"^\s*[┌├└─┼┬┴┐┤┘]")
ROW = re.compile(r"^\s*│")
FENCE = re.compile(r"^\s*(```|~~~)")
NUMERIC = re.compile(r"^[+\-−]?[\d,]+(\.\d+)?%?(（[^）]*）)?$")

def cells(line):
    s = line.strip()
    if s.startswith("│"):
        s = s[1:]
    if s.endswith("│"):
        s = s[:-1]
    return [c.strip() for c in s.split("│")]

def merge(group):
    ncol = max(len(r) for r in group)
    out = []
    for i in range(ncol):
        v = ""
        for r in group:
            if i < len(r):
                v = join(v, r[i])
        out.append(v)
    return out

def convert(block):
    groups, cur, nsep = [], [], 0
    for line in block:
        if BORDER.match(line):
            if line.strip().startswith("├"):
                nsep += 1
            if cur:
                groups.append(cur)
                cur = []
        else:
            cur.append(cells(line))
    if cur:
        groups.append(cur)
    if not groups:
        return []

    if nsep <= 1 and len(groups) == 2:
        # 見出しの下にしか区切り線がない表 → 本体は 1 行ずつ別の行
        rows = [merge(groups[0])] + [r for r in groups[1]]
    else:
        rows = [merge(g) for g in groups]

    ncol = max(len(r) for r in rows)
    rows = [[c.replace("|", "\\|") for c in r] + [""] * (ncol - len(r)) for r in rows]

    header, body = rows[0], rows[1:]
    widths = [max(3, max(width(r[i]) for r in rows)) for i in range(ncol)]
    right = []
    for i in range(ncol):
        vals = [r[i] for r in body if r[i]]
        right.append(bool(vals) and not args.l and all(NUMERIC.match(v) for v in vals))

    def fmt(r):
        parts = []
        for i, c in enumerate(r):
            pad = " " * (widths[i] - width(c))
            parts.append(pad + c if right[i] else c + pad)
        return "| " + " | ".join(parts) + " |"

    sep = "| " + " | ".join(
        ("-" * (w - 1) + ":") if right[i] else "-" * w for i, w in enumerate(widths)
    ) + " |"
    return [fmt(header), sep] + [fmt(r) for r in body]

def read_all():
    if not args.files:
        sys.stdin.reconfigure(encoding="utf-8", errors="replace")
        return sys.stdin.read()
    text = []
    for f in args.files:
        if f == "-":
            sys.stdin.reconfigure(encoding="utf-8", errors="replace")
            text.append(sys.stdin.read())
        else:
            with open(f, encoding="utf-8", errors="replace") as fh:
                text.append(fh.read())
    return "".join(text)

lines = read_all().replace("\r\n", "\n").split("\n")
out, in_fence, need_blank, i = [], False, False, 0
while i < len(lines):
    line = lines[i]
    if FENCE.match(line):
        in_fence = not in_fence
    if not in_fence and (BORDER.match(line) or ROW.match(line)):
        block = []
        while i < len(lines) and (BORDER.match(lines[i]) or ROW.match(lines[i])):
            block.append(lines[i])
            i += 1
        if out and out[-1].strip():
            out.append("")
        out.extend(convert(block))
        need_blank = True
        continue
    if need_blank and line.strip():
        out.append("")
    need_blank = False
    out.append(line)
    i += 1

sys.stdout.reconfigure(encoding="utf-8")
sys.stdout.write("\n".join(out))
PY
)

exec python3 -c "$PY_SCRIPT" "$@"
