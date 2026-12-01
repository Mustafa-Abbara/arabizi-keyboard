# ruff: noqa  (kept exactly as it built the set on 17 Nov 2026; only its paths were changed when it moved here)
"""The cross-tool comparison set: 300 messages covering every source and type of data Harfi is measured on.

Writes to build/comparison/ (ignored by git: the key holds private real chats):
  comparison_key.jsonl      the answer key (id, arabizi, reference, source, type, slices): for scoring only
  Harfi_comparison_set.xlsx the messages for the tools (no answers), a sheet per tool to paste outputs into
  batches/batch-NN.txt      the messages in batches of 50, with the prompt, to paste into a chat AI

  uv run --project eval --with openpyxl python eval/comparison/make_set.py <real_test.jsonl>
"""
import json
import random
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HERE = ROOT / "build" / "comparison"
HERE.mkdir(parents=True, exist_ok=True)
REAL = Path(sys.argv[1])
SEED = 20261117

PROMPT = (
    "Convert each Lebanese Arabizi message below into Arabic script, exactly as a Lebanese person would write it "
    "in Arabic letters. Rules: do not translate and do not change the dialect into Modern Standard Arabic; keep "
    "English and French words, names, numbers, links and emoji exactly as typed; keep the punctuation. Answer with "
    "one line per message, numbered the same way, and nothing else."
)


def rows(path):
    return [json.loads(l) for l in Path(path).read_text("utf-8").splitlines() if l.strip()]


rng = random.Random(SEED)


def pick(items, n):
    items = sorted(items, key=lambda r: r["id"])
    return rng.sample(items, min(n, len(items)))


sources = []
sources += [dict(r, source="frozen test", type="hand-written") for r in pick(rows(ROOT / "data/pairs/test.jsonl"), 50)]
sources += [dict(r, source="others test", type="other writers") for r in pick(rows(ROOT / "data/pairs/others/test.jsonl"), 50)]
real = rows(REAL)
for group, n in (("senzi", 60), ("whatsapp writer 2", 25), ("whatsapp writer 1", 15)):
    sources += [dict(r, source="real chats", type=group) for r in pick([r for r in real if r.get("group") == group], n)]
syn = rows(ROOT / "data/synthetic/synthetic_test.jsonl")
for kind, n in (("inflect", 15), ("low", 15), ("new", 15), ("context", 15), ("common", 10), ("traps", 10),
                ("heavy", 10), ("latin", 10)):
    sources += [dict(r, source="synthetic test", type=kind) for r in pick([r for r in syn if r.get("kind") == kind], n)]

ARABIZI_DIGIT = re.compile(r"[a-z][2379]|[2379][a-z]", re.I)
EMOJI = re.compile("[\U0001F300-\U0001FAFF☀-➿]")


def slices(r):
    text, ref = r["arabizi"], r["arabic"]
    out = []
    if ARABIZI_DIGIT.search(text): out.append("digits as letters")
    if re.search(r"(?<![a-z0-9])\d+(?![a-z0-9])", text, re.I): out.append("real numbers")
    if re.search(r"[A-Za-z]{2,}", ref): out.append("English/French kept")
    if EMOJI.search(text): out.append("emoji")
    if len(text.split()) > 15: out.append("long (16+ words)")
    if len(text.split()) <= 3: out.append("short (1-3 words)")
    return out


rng.shuffle(sources)  # mixed, so no tool sees all of one kind together
key = []
for i, r in enumerate(sources, 1):
    key.append({"n": i, "id": f"C{i:03d}", "source_id": r["id"], "arabizi": r["arabizi"], "reference": r["arabic"], "accepted": r.get("accepted", {}),
                "source": r["source"], "type": r["type"], "slices": slices(r)})
(HERE / "comparison_key.jsonl").write_text("".join(json.dumps(k, ensure_ascii=False) + "\n" for k in key), "utf-8")

batches = HERE / "batches"
batches.mkdir(exist_ok=True)
for b in range(0, len(key), 50):
    part = key[b:b + 50]
    lines = [PROMPT, ""] + [f"{k['n']}. {k['arabizi']}" for k in part]
    (batches / f"batch-{b // 50 + 1:02d}.txt").write_text("\n".join(lines) + "\n", "utf-8")

# ---- the workbook for the tools
from openpyxl import Workbook
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side

F = "Arial"
H = PatternFill("solid", fgColor="1F3A5F")
INPUT = PatternFill("solid", fgColor="FFF6CC")
thin = Side(style="thin", color="C9CED6")
B = Border(left=thin, right=thin, top=thin, bottom=thin)
wrap = Alignment(wrap_text=True, vertical="top")
TOOLS = ["ChatGPT free", "Yamli", "Google Input Tools", "Type3arabi", "Gemini", "Claude", "Other 1", "Other 2"]

wb = Workbook()
ws = wb.active
ws.title = "How to use"
text = [
    ("Harfi comparison set: 300 messages", Font(name=F, size=16, bold=True, color="1F3A5F")),
    ("", None),
    ("1. Give the same 300 messages to each tool. Each tool has its own sheet: paste the tool's Arabic for each message in the yellow column, on the same row.", None),
    ("2. Chat AIs (ChatGPT, Gemini, Claude): paste one batch file at a time (batches/batch-01.txt to batch-06.txt). Each holds the prompt and 50 numbered messages, so every chat AI gets the same instructions. Copy the numbered answers back into the tool's sheet.", None),
    ("3. Keyboards and websites (Yamli, Google Input Tools, Type3arabi): type each message as written and copy what the tool produces. Take the tool's first answer; don't pick from its suggestions.", None),
    ("4. Fill in the tool's version, the date and the settings used at the top of its sheet. Leave a cell empty if the tool gave nothing.", None),
    ("5. Don't change the messages, even if they contain typos: they are real typing.", None),
    ("6. Send the file back. The answers are scored against a separate key the tools never see.", None),
    ("", None),
    ("What the 300 messages cover:", Font(name=F, bold=True)),
]
for i, (t, f) in enumerate(text, 1):
    c = ws.cell(i, 1, t)
    c.font = f or Font(name=F, size=11)
    c.alignment = Alignment(wrap_text=True, vertical="top")
ws.column_dimensions["A"].width = 120
from collections import Counter

mix = Counter((k["source"], k["type"]) for k in key)
r = len(text) + 1
for (s, t), n in sorted(mix.items()):
    ws.cell(r, 1, f"{s} · {t}: {n}").font = Font(name=F, size=10)
    r += 1

for tool in TOOLS:
    t = wb.create_sheet(tool)
    t.cell(1, 1, "Tool version / date / settings:").font = Font(name=F, bold=True)
    t.cell(1, 2).fill = INPUT
    t.merge_cells(start_row=1, start_column=2, end_row=1, end_column=3)
    heads = ["ID", "Arabizi (give this to the tool)", "Tool's Arabic (paste here)", "Notes"]
    for j, h in enumerate(heads, 1):
        c = t.cell(3, j, h)
        c.font = Font(name=F, bold=True, color="FFFFFF"); c.fill = H; c.border = B
    for i, k in enumerate(key, 4):
        for j, v in enumerate([k["id"], k["arabizi"], None, None], 1):
            c = t.cell(i, j, v); c.font = Font(name=F, size=11); c.alignment = wrap; c.border = B
            if j >= 3: c.fill = INPUT
        t.cell(i, 3).alignment = Alignment(wrap_text=True, vertical="top", horizontal="right", readingOrder=2)
    for col, w in zip("ABCD", (7, 60, 60, 25)):
        t.column_dimensions[col].width = w
    t.freeze_panes = "C4"
wb.save(HERE / "Harfi_comparison_set.xlsx")
print(len(key), "messages;", dict(Counter(k["source"] for k in key)))
print("slices:", dict(Counter(s for k in key for s in k["slices"])))
