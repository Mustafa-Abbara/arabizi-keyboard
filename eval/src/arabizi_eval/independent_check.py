"""An independent judge of Harfi's answers on fresh messages (grading criterion 5; docs/INDEPENDENT_CHECKS.md).

  uv run --project eval python -m arabizi_eval.independent_check sheet RUN_DIR ROWS.jsonl OUT_DIR [--n 100]
  uv run --project eval python -m arabizi_eval.independent_check score SHEET.csv KEY.json

`sheet` draws `n` messages at random (fixed seed) from a run on a held-out set and writes two files: `sheet.csv` for
the judge (the typed message and Harfi's answer only, no reference, no scores), and `key.json` (which message each
line is, and its automatic score), kept by whoever runs the check. `score` reads the filled-in sheet back and reports
the judge's verdicts and how far they agree with the automatic scoring (exact match against the reference), with
Cohen's kappa.

Verdicts: 1 = right as it stands; 2 = right, but a word is spelled another valid way; 3 = wrong (list the words).
Automatic "right" is exact match against the reference with its accepted variants.
"""

from __future__ import annotations

import argparse
import csv
import json
import random
import sys
from collections import Counter
from pathlib import Path

VERDICTS = {"1": "right as it stands", "2": "right, another valid spelling", "3": "wrong"}


def make_sheet(run_dir: Path, rows_file: Path, out: Path, n: int, seed: int = 2026) -> None:
    typed = {r["id"]: r["arabizi"] for r in map(json.loads, rows_file.open(encoding="utf-8"))}
    predictions = [json.loads(line) for line in (run_dir / "predictions.jsonl").open(encoding="utf-8")]
    sample = random.Random(seed).sample(predictions, n)
    out.mkdir(parents=True, exist_ok=False)
    with (out / "sheet.csv").open("w", encoding="utf-8-sig", newline="") as f:
        w = csv.writer(f)
        w.writerow(["n", "typed (Arabizi)", "Harfi's Arabic", "verdict (1, 2 or 3)", "wrong words (if 3)", "note"])
        for i, p in enumerate(sample, 1):
            w.writerow([i, typed[p["id"]], p["prediction"], "", "", ""])
    key = [{"n": i, "id": p["id"], "exact": bool(p["exact"])} for i, p in enumerate(sample, 1)]
    (out / "key.json").write_text(json.dumps({"run": run_dir.name, "seed": seed, "lines": key}, indent=1) + "\n",
                                  encoding="utf-8")


def kappa(pairs: list[tuple[bool, bool]]) -> float | None:
    """Cohen's kappa for two yes/no ratings of the same items."""
    n = len(pairs)
    if not n:
        return None
    observed = sum(a == b for a, b in pairs) / n
    pa, pb = sum(a for a, _ in pairs) / n, sum(b for _, b in pairs) / n
    expected = pa * pb + (1 - pa) * (1 - pb)
    return round((observed - expected) / (1 - expected), 3) if expected < 1 else None


def score(sheet: Path, key_file: Path) -> dict:
    key = {line["n"]: line for line in json.loads(key_file.read_text(encoding="utf-8"))["lines"]}
    rows = list(csv.reader(sheet.open(encoding="utf-8-sig")))[1:]
    verdicts = {int(r[0]): r[3].strip() for r in rows if r and r[0].strip().isdigit()}
    judged = {n: v for n, v in verdicts.items() if v in VERDICTS}
    counts = Counter(VERDICTS[v] for v in judged.values())
    # The judge's "right" (1 or 2) against the automatic exact match.
    pairs = [(v in ("1", "2"), key[n]["exact"]) for n, v in judged.items()]
    strict = [(v == "1", key[n]["exact"]) for n, v in judged.items()]
    return {"judged": len(judged), "not_judged": len(verdicts) - len(judged), "verdicts": dict(counts),
            "judge_right_share": round(sum(a for a, _ in pairs) / len(pairs), 3) if pairs else None,
            "automatic_exact_share": round(sum(b for _, b in pairs) / len(pairs), 3) if pairs else None,
            "agreement": round(sum(a == b for a, b in pairs) / len(pairs), 3) if pairs else None,
            "kappa_right_or_spelling_vs_exact": kappa(pairs), "kappa_right_as_is_vs_exact": kappa(strict),
            "judge_right_but_scored_wrong": sum(a and not b for a, b in pairs),
            "judge_wrong_but_scored_right": sum(b and not a for a, b in pairs)}


def main(argv: list[str] | None = None) -> int:
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(prog="independent_check", description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    s = sub.add_parser("sheet")
    s.add_argument("run", type=Path)
    s.add_argument("rows", type=Path)
    s.add_argument("out", type=Path)
    s.add_argument("--n", type=int, default=100)
    c = sub.add_parser("score")
    c.add_argument("sheet", type=Path)
    c.add_argument("key", type=Path)
    args = parser.parse_args(argv)
    if args.command == "sheet":
        make_sheet(args.run, args.rows, args.out, args.n)
        print(args.out)
    else:
        print(json.dumps(score(args.sheet, args.key), indent=1, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
