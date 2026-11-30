"""Every wrong word, sorted by cause and by consequence (grading criterion 11; docs/EVAL.md, "Error analysis").

  uv run --project eval python -m arabizi_eval.error_analysis RUN_DIR [RUN_DIR ...] [--out DIR]

For the messages whose words line up one to one with the reference, each wrong word is put in one class, using the
project's records rather than judgment alone:

- **fallback**: the model's answer was not used (a timeout or a failed check): a pipeline fault, not the model's word.
- **reference disagrees with training**: the reference's word is (almost) never written in the training sentences
  (at most once), the model's word is written there often (10 times or more), and the two differ by at most one
  letter once spelling choices are folded away. A data fault until a person says otherwise: the reference follows a
  spelling the training data does not, so one of them is inconsistent with the spelling guide.
- **spelling variant**: the model's word and the reference are the same word written another way (ة/ه at the end,
  ى/ي, hamza forms, a doubled letter, ال joined or apart). Spelling only: the meaning is the same.
- **model mistake**: anything else. Its consequence is graded by how far the words are apart: one letter (often a
  different word: لا "no" against ل "to") or a different word.

These classes are suggestions from the records. A person then labels each row (`label` column, one of LABELS):
in Arabic one letter is often a different word (a pronoun suffix, a person prefix, ل "to" against لا "no"), so
neither the counts nor the distance can decide cause or consequence alone. `--labelled errors.csv` then counts the
person's labels. The table goes to `errors.csv`, and `summary.json` counts each suggested class.
"""

from __future__ import annotations

import argparse
import csv
import json
import re
import sys
from collections import Counter
from datetime import datetime
from functools import cache
from pathlib import Path

from arabizi_eval import metrics as M
from arabizi_eval import pairs as P
from arabizi_eval import run

CLASSES = ("fallback", "rare reference spelling", "spelling variant", "model: one letter", "model: different word")
# The labels a person gives each wrong word (the `label` column), from which the final counts are made.
LABELS = ("model: meaning changed", "model: spelling only", "reference wrong", "both acceptable", "pipeline",
          "not a real error (words shifted)")


def _latin(token: str) -> str:
    return re.sub(r"[^a-z0-9']", "", token.lower())


def _arabic(token: str) -> str:
    return "".join(c for c in token if "ء" <= c <= "ي")


def spelling_key(word: str) -> str:
    """The word with the spelling choices that do not change it folded away."""
    w = _arabic(word)
    w = re.sub("[أإآ]", "ا", w).replace("ى", "ي").replace("ؤ", "و").replace("ئ", "ي")
    w = re.sub("ة$", "ه", w)
    w = re.sub(r"(.)\1+", r"\1", w)  # a doubled letter (shadda written out)
    return w


@cache
def training_words() -> Counter:
    """How often each Arabic word is written in the training sentences."""
    seen: Counter = Counter()
    for name in ("train-hand.jsonl", "train-ai_checked.jsonl"):
        for line in (P.ROOT / "data" / "pairs" / name).open(encoding="utf-8"):
            seen.update(w for w in (_arabic(x) for x in json.loads(line)["arabic"].split()) if w)
    return seen


def letters_apart(a: str, b: str) -> int:
    """Edit distance between two words (letters added, dropped or changed)."""
    row = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        prev, row[0] = row[0], i
        for j, cb in enumerate(b, 1):
            prev, row[j] = row[j], min(row[j] + 1, row[j - 1] + 1, prev + (ca != cb))
    return row[-1]


@cache
def held_out() -> dict[str, dict]:
    rows = {}
    for path in [P.ROOT / "data" / "pairs" / "dev.jsonl", P.ROOT / "data" / "pairs" / "others" / "dev.jsonl"]:
        for line in path.open(encoding="utf-8"):
            r = json.loads(line)
            rows[r["id"]] = r
    return rows


def classify(predicted: str, reference: list[str], outcome: str) -> tuple[str, str]:
    """(class, consequence) of one wrong word."""
    if outcome != "model":
        return "fallback", "rules' word"
    if spelling_key(predicted) in {spelling_key(r) for r in reference}:
        return "spelling variant", "spelling only"
    seen = training_words()
    near = min(letters_apart(spelling_key(predicted), spelling_key(r)) for r in reference)
    if seen[_arabic(predicted)] >= 10 and all(seen[_arabic(r)] <= 1 for r in reference) and near <= 1:
        return "rare reference spelling", "check the reference"
    # One letter is often a different word in Arabic (a pronoun, a person, ل against لا): a person decides.
    return ("model: one letter", "check the meaning") if near <= 1 else ("model: different word", "meaning changed")


def analyse(run_dirs: list[Path]) -> list[dict]:
    rows = held_out()
    errors = []
    for d in run_dirs:
        for line in (d / "predictions.jsonl").open(encoding="utf-8"):
            p = json.loads(line)
            row = rows.get(p["id"])
            if row is None:
                continue
            typed = p["arabizi"].split()
            predicted = M.tokens(p["prediction"])
            reference = M.references(row["arabic"], row.get("accepted", {}), lenient=False)[0]
            if len(predicted) != len(reference):
                continue
            outcome = (p.get("trace") or {}).get("outcome", "model")
            for i, (hyp, ref) in enumerate(zip(predicted, reference, strict=True)):
                if M.norm(hyp, False) in ref:
                    continue
                cls, consequence = classify(hyp, sorted(ref), outcome)
                seen = training_words()
                errors.append({"id": p["id"], "typed": typed[i] if len(typed) == len(predicted) else "",
                               "predicted": hyp, "reference": " / ".join(sorted(ref)), "class": cls,
                               "consequence": consequence, "training_count_predicted": seen[_arabic(hyp)],
                               "training_count_reference": max(seen[_arabic(r)] for r in ref), "label": ""})
    return errors


def main(argv: list[str] | None = None) -> int:
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(prog="error_analysis", description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("runs", type=Path, nargs="*")
    parser.add_argument("--out", type=Path)
    parser.add_argument("--labelled", type=Path, help="count the labels of a filled-in errors.csv")
    args = parser.parse_args(argv)
    if args.labelled:
        rows = list(csv.DictReader(args.labelled.open(encoding="utf-8-sig")))
        labels = Counter(r["label"].strip() or "(not labelled)" for r in rows)
        print(json.dumps({"wrong_words": len(rows), "by_label": dict(labels.most_common()),
                          "unknown_labels": sorted(set(labels) - set(LABELS) - {"(not labelled)"})},
                         indent=1, ensure_ascii=False))
        return 0
    errors = analyse(args.runs)
    out = args.out or run.RESULTS_DIR / f"{datetime.now().strftime('%Y%m%d-%H%M%S')}-error-analysis"
    out.mkdir(parents=True, exist_ok=False)
    with (out / "errors.csv").open("w", encoding="utf-8-sig", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=list(errors[0]) if errors else ["id"])
        writer.writeheader()
        for e in errors:
            writer.writerow(e)
    counts = Counter(e["class"] for e in errors)
    summary = {"runs": [d.name for d in args.runs], "wrong_words": len(errors),
               "by_class": {c: counts.get(c, 0) for c in CLASSES},
               "by_consequence": dict(Counter(e["consequence"] for e in errors))}
    (out / "summary.json").write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps(summary, indent=1, ensure_ascii=False))
    print(out)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
