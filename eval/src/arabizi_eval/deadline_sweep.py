"""The deadline as the limiting condition (grading criterion 8; docs/EVAL.md, "The deadline").

  uv run --project eval python -m arabizi_eval.deadline_sweep [--others] [--model ID] [--factors 0.5,0.75,1,1.5,2,0]

Runs the engine on a dev set with the keyboard's own deadline (config/engine.json: 1.5 s up to 8 words, +120 ms per
further word, at most 3 s) multiplied by each factor; 0 means no limit (10 s). Every message is converted once per
factor, the factors back to back for that message in a rotating order, so each sees the same state of the computer
(its speed drifts). For each factor: word accuracy (with a paired interval against no limit), the timeout rate,
latency, and the time spent on attempts that ended in a timeout, which the person waited through and then got the
rules' answer anyway.
"""

from __future__ import annotations

import argparse
import json
import sys
import time
from datetime import datetime
from pathlib import Path

from arabizi_eval import bootstrap, metrics, run
from arabizi_eval import pairs as P
from arabizi_eval.engine import EngineSystem

NO_LIMIT_MS = 10_000


def keyboard_deadline_ms(text: str, config: dict) -> int:
    words = len(text.split())
    extra = config["deadline_per_word_ms"] * max(0, words - config["deadline_free_words"])
    return min(config["max_deadline_ms"], config["deadline_ms"] + extra)


def slim(factor: float, record: dict, output: dict) -> dict:
    """What the analysis reads from one conversion (every score and the whole trace would make the file too large)."""
    trace = output["trace"] or {}
    return {"factor": factor or "no limit", "id": record["id"], "arabizi": record["arabizi"],
            "prediction": record["prediction"], "words_correct": record["words_correct"],
            "words_total": record["words_total"], "exact": record["exact"], "deadline_ms": output["deadline_ms"],
            "trace": {k: trace.get(k) for k in ("outcome", "reason", "totalMs", "generatedTokens", "stop")}}


def sweep(model_id: str, others: bool, factors: list[float], results_dir: Path | None = None) -> Path:
    config = json.loads((P.ROOT / "config" / "engine.json").read_text(encoding="utf-8"))
    rows, data_sha = run.split_rows("dev", others=others)
    system = EngineSystem(model_id)
    system.start()
    outputs: dict[float, dict[str, dict]] = {f: {} for f in factors}
    try:
        for text in ("kifak", "shu 3am ta3mel", "yalla bye"):  # warm up: the first conversions after loading are slow
            system.deadline_ms = NO_LIMIT_MS
            system.convert({"arabizi": text})
        for n, row in enumerate(rows):
            order = factors[n % len(factors):] + factors[:n % len(factors)]
            for factor in order:
                limit = keyboard_deadline_ms(row["arabizi"], config)
                system.deadline_ms = NO_LIMIT_MS if factor == 0 else max(1, round(limit * factor))
                started = time.perf_counter()
                prediction = system.convert(row)
                outputs[factor][row["id"]] = {"prediction": prediction,
                                              "latency_ms": (time.perf_counter() - started) * 1000,
                                              "deadline_ms": system.deadline_ms, "trace": system.last_trace}
            if (n + 1) % 25 == 0:
                print(f"  {n + 1}/{len(rows)}", flush=True)
    finally:
        system.close()

    reference = 0 if 0 in factors else factors[-1]
    scored = {f: run.score_outputs(rows, outputs[f]) for f in factors}
    base_records = {r["id"]: r for r in scored[reference][0]}
    summary = {"model": model_id, "set": "others dev" if others else "frozen dev", "messages": len(rows),
               "data_sha256": data_sha, "git_sha": run.git_sha(),
               "created": datetime.now().isoformat(timespec="seconds"), "factors": []}
    for f in factors:
        records, agg = scored[f]
        traces = [outputs[f][r["id"]]["trace"] or {} for r in records]
        timeouts = [t for t in traces if t.get("outcome") == "fallbackTimeout"]
        ids = [r["id"] for r in records]
        diff, low, high = bootstrap.paired_difference_ci(
            ([r["words_correct"] for r in records], [r["words_total"] for r in records]),
            ([base_records[i]["words_correct"] for i in ids], [base_records[i]["words_total"] for i in ids]))
        lat = [outputs[f][i]["latency_ms"] for i in ids]
        summary["factors"].append({
            "factor": f or "no limit",
            "word_accuracy": round(agg["word_accuracy"], 4),
            "vs_no_limit": [round(diff, 4), round(low, 4), round(high, 4)],
            "timeouts": len(timeouts),
            "timeout_rate": round(len(timeouts) / len(records), 4),
            "latency_ms_p50": round(metrics._percentile(lat, 0.5)),
            "latency_ms_p95": round(metrics._percentile(lat, 0.95)),
            # Waited through, then given the rules' answer: the cost of a failed attempt, per 100 messages.
            "seconds_lost_to_timeouts_per_100_messages":
                round(sum(t["totalMs"] for t in timeouts) / len(records) / 10, 2),
            "mean_seconds_per_message": round(sum(lat) / len(lat) / 1000, 3),
        })
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    out = (results_dir or run.RESULTS_DIR) / f"{stamp}-deadline-sweep-{model_id}-dev{'-others' if others else ''}"
    out.mkdir(parents=True)
    with (out / "predictions.jsonl").open("w", encoding="utf-8", newline="\n") as fh:
        for f in factors:
            for r in scored[f][0]:
                fh.write(json.dumps(slim(f, r, outputs[f][r["id"]]), ensure_ascii=False) + "\n")
    (out / "summary.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8", newline="\n")
    return out


def main(argv: list[str] | None = None) -> int:
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(prog="deadline_sweep", description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--model", default="arabizi-llama3.2-1b-v5")
    parser.add_argument("--others", action="store_true")
    parser.add_argument("--factors", default="0.5,0.75,1,1.5,2,0")
    args = parser.parse_args(argv)
    out = sweep(args.model, args.others, [float(x) for x in args.factors.split(",")])
    print(json.dumps(json.loads((out / "summary.json").read_text(encoding="utf-8"))["factors"], indent=1))
    print(out)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
