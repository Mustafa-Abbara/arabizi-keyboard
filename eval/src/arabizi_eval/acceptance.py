"""The acceptance test and when a person should review (grading criterion 2; docs/EVAL.md, "Acceptance").

  uv run --project eval python -m arabizi_eval.acceptance collect ROWS.jsonl OUT_DIR [--model ID]
  uv run --project eval python -m arabizi_eval.acceptance calibrate RUN_DIR [RUN_DIR ...]
  uv run --project eval python -m arabizi_eval.acceptance apply --min-confidence X RUN_DIR [RUN_DIR ...]

**Acceptance.** A conversion is accepted as it stands when every word is right (exact match): the person can send it
without changing anything. Anything less needs the person's review before sending; that review is always possible,
because converting never sends.

**The review signal.** Harfi tells the person which messages to read closely. A message is *flagged* when the model
did not answer (a fallback), when it holds an unsure word (an Arabic word never written in training, ADR 0034), or
when the model's confidence in one of its words is below a threshold. The threshold is chosen on the dev sets only
(`calibrate`) and then applied once to fresh messages (`apply`), never tuned on them.

`collect` runs the engine over any rows file (id, arabizi, arabic, accepted) with traces and word confidences, for
sets that are not in the repository such as the real chats; nothing is written to the repository.
"""

from __future__ import annotations

import argparse
import json
import sys
from functools import cache
from pathlib import Path

from arabizi_eval import metrics as M
from arabizi_eval import pairs as P

THRESHOLDS = (0.0, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 0.95)


@cache
def known_words() -> frozenset[str]:
    lexicon = json.loads((P.ROOT / "data" / "rules" / "arabizi_lexicon.json").read_text(encoding="utf-8"))
    return frozenset(lexicon["arabic_words"])


def _core(word: str) -> str:
    return "".join(c for c in word if c.isalnum())


def unsure_words(text: str) -> list[str]:
    """Arabic words never written in the training sentences (the keyboard's UnsureWords)."""
    known = known_words()
    return [_core(w) for w in text.split()
            if any("؀" <= c <= "ۿ" for c in w) and _core(w) and _core(w) not in known]


def load(run_dirs: list[Path]) -> list[dict]:
    rows = []
    for d in run_dirs:
        for line in (d / "predictions.jsonl").open(encoding="utf-8"):
            r = json.loads(line)
            rows.append(r)
    return rows


def flagged(r: dict, min_confidence: float) -> bool:
    """Whether the message should be reviewed before sending."""
    if (r.get("trace") or {}).get("outcome") != "model":
        return True
    if unsure_words(r["prediction"]):
        return True
    confidence = r.get("word_confidence")
    return bool(confidence) and min(confidence) < min_confidence


def table(rows: list[dict], min_confidence: float) -> dict:
    accepted = [r for r in rows if not flagged(r, min_confidence)]
    review = [r for r in rows if flagged(r, min_confidence)]
    wrong_words = sum(r["words_total"] - r["words_correct"] for r in rows)
    caught = sum(r["words_total"] - r["words_correct"] for r in review)
    exact = sum(bool(r["exact"]) for r in rows)
    return {
        "min_confidence": min_confidence,
        "messages": len(rows),
        "exact_overall": round(exact / len(rows), 3) if rows else None,
        "not_flagged": len(accepted),
        "not_flagged_share": round(len(accepted) / len(rows), 3) if rows else None,
        # Of the messages Harfi does not flag, how many are fully right: what "send without reading" would get.
        "not_flagged_exact": round(sum(bool(r["exact"]) for r in accepted) / len(accepted), 3) if accepted else None,
        "flagged_exact": round(sum(bool(r["exact"]) for r in review) / len(review), 3) if review else None,
        # Of all wrong words, the share inside a flagged message: what the flag leads the person to.
        "wrong_words_in_flagged": round(caught / wrong_words, 3) if wrong_words else None,
        "wrong_words_unflagged": wrong_words - caught,
    }


# Costs from the project's plan for the Phase 2 resolver (docs/archive/ROADMAP_v1_agentic.md, recorded there as an
# assumption): a wrong word the person is not pointed at costs 1; pointing at a word that was right costs 0.3 (a
# glance and a key). `calibrate` also reports the choice for other weights, since this one is assumed.
COST_MISSED, COST_FLAG = 1.0, 0.3


@cache
def held_out_rows() -> dict[str, dict]:
    rows = {}
    files = [P.ROOT / "data" / "pairs" / f for f in ("test.jsonl", "dev.jsonl")]
    files += [P.ROOT / "data" / "pairs" / "others" / f for f in ("test.jsonl", "dev.jsonl")]
    for path in files:
        for line in path.open(encoding="utf-8"):
            r = json.loads(line)
            rows[r["id"]] = r
    return rows


def word_outcomes(r: dict, reference_rows: dict[str, dict]) -> list[tuple[bool, bool, float | None]] | None:
    """(right, unsure, confidence) for each word of a model answer whose words line up one to one with its
    reference and with its confidences; None when they do not (fallbacks, joins, splits)."""
    if (r.get("trace") or {}).get("outcome") != "model" or not r.get("word_confidence"):
        return None
    row = reference_rows.get(r["id"])
    if row is None:
        return None
    shown = r["prediction"].split(" ")
    predicted = M.tokens(r["prediction"])
    reference = M.references(row["arabic"], row.get("accepted", {}), lenient=False)[0]
    if not (len(shown) == len(predicted) == len(reference) == len(r["word_confidence"])):
        return None
    known = known_words()
    out = []
    for word, token, ref, conf in zip(shown, predicted, reference, r["word_confidence"], strict=True):
        core = _core(word)
        unsure = any("؀" <= c <= "ۿ" for c in word) and bool(core) and core not in known
        out.append((M.norm(token, False) in ref, unsure, conf))
    return out


def word_table(words: list[tuple[bool, bool, float | None]], min_confidence: float, use_unsure: bool = True,
               cost_flag: float = COST_FLAG) -> dict:
    flag = [(use_unsure and u) or (c is not None and c < min_confidence) for _, u, c in words]
    wrong = [not ok for ok, _, _ in words]
    missed = sum(w and not f for w, f in zip(wrong, flag, strict=True))
    needless = sum(f and not w for w, f in zip(wrong, flag, strict=True))
    caught = sum(w and f for w, f in zip(wrong, flag, strict=True))
    n_wrong, n_flag = sum(wrong), sum(flag)
    return {"min_confidence": min_confidence, "unsure_words_flagged": use_unsure, "words": len(words),
            "wrong_words": n_wrong, "flagged": n_flag,
            "wrong_words_flagged": round(caught / n_wrong, 3) if n_wrong else None,
            "flagged_that_are_wrong": round(caught / n_flag, 3) if n_flag else None,
            "cost_per_100_words": round(100 * (COST_MISSED * missed + cost_flag * needless) / len(words), 2)}


def collect_words(run_dirs: list[Path], reference_rows: dict[str, dict]) -> tuple[list, int, int]:
    rows = load(run_dirs)
    aligned = [w for r in rows if (w := word_outcomes(r, reference_rows)) is not None]
    return [x for w in aligned for x in w], len(aligned), len(rows)


def calibrate(run_dirs: list[Path]) -> dict:
    rows = load(run_dirs)
    words, aligned, total = collect_words(run_dirs, held_out_rows())
    options = [word_table(words, t, use_unsure) for use_unsure in (True, False) for t in THRESHOLDS]
    best = min(options, key=lambda o: o["cost_per_100_words"])
    sensitivity = {}
    for cost_flag in (0.1, 0.2, 0.3, 0.5):
        pick = min((word_table(words, t, u, cost_flag) for u in (True, False) for t in THRESHOLDS),
                   key=lambda o: o["cost_per_100_words"])
        sensitivity[str(cost_flag)] = {k: pick[k] for k in ("min_confidence", "unsure_words_flagged",
                                                            "wrong_words_flagged", "flagged_that_are_wrong")}
    return {"messages": [table(rows, t) for t in THRESHOLDS],
            "words": {"aligned_messages": aligned, "messages": total, "options": options, "chosen": best,
                      "chosen_for_other_flag_costs": sensitivity}}


def collect(rows_file: Path, out_dir: Path, model_id: str) -> Path:
    from arabizi_eval.engine import EngineSystem
    rows = [json.loads(line) for line in rows_file.open(encoding="utf-8") if line.strip()]
    system = EngineSystem(model_id)
    system.start()
    out_dir.mkdir(parents=True, exist_ok=False)
    try:
        with (out_dir / "predictions.jsonl").open("w", encoding="utf-8", newline="\n") as f:
            for n, row in enumerate(rows, 1):
                prediction = system.convert(row)
                score = M.score_sentence(row, prediction)
                record = {"id": row["id"], "prediction": prediction, **M.to_dict(score),
                          "trace": system.last_trace, "word_confidence": system.last_confidence}
                f.write(json.dumps(record, ensure_ascii=False) + "\n")
                if n % 100 == 0:
                    print(f"  {n}/{len(rows)}", flush=True)
    finally:
        system.close()
    return out_dir


def main(argv: list[str] | None = None) -> int:
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(prog="acceptance", description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    c = sub.add_parser("collect")
    c.add_argument("rows", type=Path)
    c.add_argument("out", type=Path)
    c.add_argument("--model", default="arabizi-llama3.2-1b-v5")
    k = sub.add_parser("calibrate")
    k.add_argument("runs", type=Path, nargs="+")
    a = sub.add_parser("apply")
    a.add_argument("--min-confidence", type=float, required=True)
    a.add_argument("--no-unsure", action="store_true", help="flag by confidence only")
    a.add_argument("--rows", type=Path, help="the rows file the runs were made from (references), if not in data/")
    a.add_argument("runs", type=Path, nargs="+")
    args = parser.parse_args(argv)
    if args.command == "collect":
        print(collect(args.rows, args.out, args.model))
    elif args.command == "calibrate":
        print(json.dumps(calibrate(args.runs), indent=1))
    else:
        refs = held_out_rows() if args.rows is None else {
            r["id"]: r for r in map(json.loads, args.rows.open(encoding="utf-8"))}
        words, aligned, total = collect_words(args.runs, refs)
        print(json.dumps({"messages": table(load(args.runs), args.min_confidence),
                          "words": {"aligned_messages": aligned, "messages": total,
                                    **word_table(words, args.min_confidence, not args.no_unsure)}}, indent=1))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
