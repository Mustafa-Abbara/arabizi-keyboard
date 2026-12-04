# Evaluation

How every system (rules B0, base models B1, the fine-tuned model, the Swift engine) is scored. The final results table is added in P7. Code: `eval/src/arabizi_eval/` (`metrics.py`, `bootstrap.py`, `run.py`, `systems.py`); tests: `eval/tests/`.

## Running

```bash
uv run --project eval evalrun run --system identity --split dev            # run a system and score it
uv run --project eval evalrun score preds.jsonl --name qwen0.5b --split dev  # score predictions made elsewhere (Kaggle)
uv run --project eval evalrun compare eval/results/RUN_A eval/results/RUN_B # is A better than B?
```

- **Dev for everything, test once.** `--split test` refuses to run without `--final`. Prompts, hyperparameters and checkpoints are chosen on dev only; the test set is run once per final candidate (roadmap §4).
- Each run writes `eval/results/<date-time>-<system>-<split>/`: `predictions.jsonl` (per sentence: input, reference, output, every score) and `metrics.json` (corpus metrics, git SHA, SHA-256 of the data files, system description such as model and quantisation). Runs on dev/test are committed as evidence.
- **Private rows** ([ADR 0014](decisions/0014-private-own-chat-data.md)): **since [ADR 0028](decisions/0028-all-data-public.md) there are none**: every row and every run is public, including the 38 earlier runs that were kept in `eval/results/private/` (now in `eval/results/`; superseded B1 runs in `eval/results/superseded/`). Tables below keep their public/private split as a record of what was run. Before ADR 0028: runs that include them are saved under `eval/results/private/` (not committed); `--subset public` scores only public rows (publishable), `--subset private` only private ones. Docs quote only aggregate numbers from private runs.
- **Others set versions:** `others-v1.1` (ADR 0024) only adds spaces between Arabic prefixes and English words in 65 references; numbers on v1.0 and v1.1 are not comparable (ADR 0024 has both).
- **Swift engine runs** (`engine-<id>`, 10 s deadline) include the token repair (ADR 0023); `engine-<id>-norepair` measures without it; **`engine-<id>-kb` uses the keyboard's own deadline per message** (ADR 0025), so it measures the real keyboard. `describe` records outcomes, fallback reasons and repairs (counts only).
- **The others set** ([ADR 0021](decisions/0021-real-rows-others-set.md)): `--others` scores the separate held-out set of real messages by other people (`data/pairs/others/`) instead of `testset-v1.0`, with the same `--split`/`--final` rules; results are named `…-others`.
- External predictions (`score`): JSONL with `id`, `prediction`, optional `latency_ms`; every row of the split needs a prediction.
- Sanity systems: `reference` returns the answer and must score 1.0 everywhere; `identity` returns the input and scores near 0 (first check, 200 training rows: word accuracy 0.05, from Latin words that should stay Latin).

## Systems

| System | What it is | Files |
|---|---|---|
| `reference`, `identity` | Sanity checks (1.0 and near 0) | `systems.py` |
| **`b0`** | Rule baseline (P3): clitics joined to the next word (`w el bet` → والبيت, never a double article), words kept in Latin when the training Arabic keeps them, the word dictionary, then letter rules; numbers, links and emoji untouched. Also the logic the Swift fallback will copy in P5. | `b0.py`, `data/rules/arabizi_to_arabic.json` (hand-written), `data/rules/arabizi_lexicon.json` (generated) |

**B0 versions:** B0 v1 is the dictionary used until 17 Oct 2026 (every earlier B0 number); **B0 v2** was rebuilt with the real rows (ADR 0026): others dev 0.725 (v1 0.591), frozen dev 0.628 (v1 0.543).

**Rebuilding the B0 dictionary** (train split only; the variants file is generated, so build it first):

```bash
uv run --project eval pairs variants && uv run --project eval pairs lexicon
```

| **`ft-<model id>`** | A fine-tuned model (P4): zero-shot, with the exact prompt saved by its training run (`prompt` in `config/models.json`), sent as text to `llama-server`'s `/completion` so no chat template is re-rendered. | `b1.py` (`FineTuned`), `config/models.json`, `train/runs/` |
| **`ft-<model id>-protect`** | The same, with standalone numbers replaced by `⟦0⟧`, `⟦1⟧`… before the model and restored after, as the P5 engine's `ProtectedSpans` does; a broken placeholder sends the sentence to B0. | `b1.py` (`ProtectedFineTuned`) |

| **`engine-<model id>`**, `engine-rules` | The Swift engine through `arabizi-cli` (P5): protected spans, saved prompt, model with deadline, output checks, rules on fallback; outcomes and fallback reasons recorded. Dev: `engine-arabizi-llama3.2-1b-v1` 0.770, numbers 100%, 98 model answers and 6 fallbacks ([ADR 0019](decisions/0019-engine-and-cli.md)). | `engine.py`, `Packages/ArabiziEngine` |

**Word suggestions v2 (↑ list, [ADR 0036](decisions/0036-candidate-list-v2.md)).** The reference is `candidates.py`. Its generated files are rebuilt from public rows only:

```bash
uv run --project eval pairs spelling-odds      # data/rules/spelling_odds.json: letter odds from the train split
uv run --project eval --with llama-cpp-python python -m arabizi_eval.model_guesses \
    eval/results/<run>/predictions.jsonl --set dev --out eval/results/candidates/guesses-v4.jsonl
uv run --project eval pairs train-ranker       # data/rules/candidate_ranker.json and its Swift fixture (ADR 0039)
uv run --project eval pairs candidates-report  # right word first / top 3 / top 7, today's list against v2
```

`model_guesses` needs the model file and llama-cpp-python, which is not an eval dependency. Guesses for private sheets stay outside the repo; `candidates-report --guesses FILE` scores them as counts only.

Known limits of the letter rules (tested in `test_b0.py`): a medial `a` can be a long vowel (`8ali` → غلي, not غالي) and final `-e` can be ي or ة (`2alle` → قلة, not قلي). Words in the dictionary avoid both.

## Results so far (dev)

| System | Dev rows | Word acc. | Lenient | CER | Punct. | Keep-Latin F1 (P / R) | Numbers | Run |
|---|---|---|---|---|---|---|---|---|
| B0 rules v1 | 15 public | 0.549 [0.47, 0.62] | 0.556 | 0.159 | 1.00 | 0.50 (1.00 / 0.33) | 1.00 | `eval/results/20261013-155728-b0-dev` |
| B0 rules v1 | 105 (15 public + 90 private) | 0.547 | 0.556 | 0.187 | 0.94 | 0.18 (1.00 / 0.10) | 1.00 | private run, 14 Oct 2026 |

### B1: base models without fine-tuning (dev, 105 rows: 15 public + 90 private; 14 Oct 2026)

`b1-<model>-zero` / `b1-<model>-5shot` (`eval/src/arabizi_eval/b1.py`, combined from two versions). llama.cpp 0.6.0 build b11429 (`llama-server`, Metal on the M2 GPU), Q4_K_M, greedy decoding (temperature 0, seed 0), Qwen3 thinking off, the **P4 instruction** (so base and fine-tuned models get the same input), prompt v1. **5-shot** = 5 fixed public training pairs chosen to show English kept in Latin, numbers and %, ؟ and ، and joined clitics (`ai-0004`, `ai-0022`, `ai-0056`, `ai-0116`, `ai-0050`); never dev or test rows [Recommendation; the roadmap said "from dev"]. Peak memory = the server's RSS; latency per sentence after an untimed warm-up.

| System | Word acc. | 95% CI | CER | Keep-Latin F1 | Numbers | Halluc. | Peak RSS | p50 / p95 ms |
|---|---|---|---|---|---|---|---|---|
| **B0 rules** | **0.547** | [0.51, 0.59] | 0.187 | 0.18 | 1.00 | 0.00 | — | < 1 |
| Llama 3.2 1B, 5-shot | 0.169 | [0.15, 0.19] | 0.531 | 0.18 | 0.71 | 0.47 | 1,002 MB | 530 / 1,091 |
| Qwen3-1.7B, 5-shot | 0.144 | [0.12, 0.17] | 0.578 | 0.16 | 0.71 | 0.32 | 1,438 MB | 300 / 591 |
| Qwen2.5-1.5B, 5-shot | 0.125 | [0.09, 0.16] | 0.890 | 0.21 | 1.00 | 0.12 | 1,275 MB | 308 / 625 |
| Qwen3-1.7B, zero | 0.088 | [0.06, 0.11] | 0.758 | 0.12 | 1.00 | 0.06 | 1,424 MB | 295 / 739 |
| Qwen3-0.6B, 5-shot | 0.070 | [0.05, 0.09] | 0.764 | 0.18 | 0.50 | 0.26 | 751 MB | 167 / 301 |
| Qwen3-0.6B, zero | 0.068 | [0.05, 0.09] | 0.979 | 0.14 | 0.86 | 0.25 | 745 MB | 173 / 759 |
| Qwen2.5-0.5B, 5-shot | 0.052 | [0.03, 0.08] | 1.038 | 0.11 | 0.57 | 0.14 | 641 MB | 161 / 304 |
| Qwen2.5-0.5B, zero | 0.029 | [0.02, 0.04] | 1.440 | 0.04 | 0.86 | 0.69 | 637 MB | 169 / 1,257 |
| Gemma 3 1B, 5-shot | 0.072 | [0.05, 0.10] | 1.004 | 0.08 | 0.36 | 0.19 | 990 MB | 633 / 1,964 |
| Llama 3.2 1B, zero | 0.034 | [0.02, 0.05] | 1.243 | 0.05 | 0.50 | 0.64 | 990 MB | 986 / 3,486 |
| Qwen2.5-1.5B, zero | 0.022 | [0.01, 0.03] | 2.511 | 0.02 | 0.43 | 0.48 | 1,265 MB | 460 / 1,695 |
| Gemma 3 1B, zero | 0.016 | [0.01, 0.02] | 2.568 | 0.02 | 0.36 | 0.78 | 946 MB | 2,706 / 4,630 |

- **No base model comes close to B0** (best 0.169, Llama 3.2 1B with 5 examples, vs 0.547). They do not know Lebanese Arabizi: digits stay unconverted, words are invented, and without examples they often explain or answer instead of converting (CER above 1 means outputs much longer than the reference). This is the gap fine-tuning (P4) must close.
- With 5 examples, Llama 3.2 1B (0.169), Qwen3-1.7B (0.144) and Qwen2.5-1.5B (0.125) are the best; their intervals overlap. Llama invents text most often (47% of sentences flagged). Examples help every model; without them Gemma and Llama mostly answer or explain instead of converting.
- **Memory:** all fit the 1.5 GB budget, but Qwen3-1.7B (1,438 MB) leaves almost no margin. **Latency:** with the prompt cache, the 5-shot runs are within budget (p95 ≤ 625 ms); runs without examples have long run-away outputs and higher p95.
- An earlier run on the same day with a longer instruction and different examples scored higher (best 0.169) but is superseded: base and fine-tuned models must get the same instruction to be compared.
- Gemma 3 1B and Llama 3.2 1B were run after their licences were accepted (14 Oct 2026).
- The choice of base models for fine-tuning is in [ADR 0004](decisions/0004-base-model-choice.md).

**Running B1.** Default (official runs, the 8 GB Air on AC power, other apps closed): the system checks the pinned file, starts its own `llama-server`, and records load time and peak memory.

```bash
uv run --project eval evalrun run --system b1-qwen2.5-0.5b-zero --split dev
```

Smoke runs on another machine (e.g. Windows) can use a server started by hand; memory is then not measured:

```bash
llama-server -m models/qwen2.5-0.5b-instruct-q4_k_m.gguf -c 2048 -np 1 --jinja --port 8081
ARABIZI_LLAMA_URL=http://127.0.0.1:8081 uv run --project eval evalrun run --system b1-qwen2.5-0.5b-zero --split dev --limit 5
```

Real typing (private chats) uses far more English than the sheet and AI rows: B0 keeps only 10% of the Latin words that should stay Latin.

### P4: fine-tuned models (dev, `testset-v1.0`: 104 rows = 48 public + 56 private; 16 Oct 2026)

Same harness, llama.cpp b11429, greedy decoding; the fine-tuned model is zero-shot with its training prompt (`ft-<id>`). B0 and the best B1 were re-run on the frozen dev set so all three see the same sentences. All dev rows (private: aggregate numbers only, runs not committed):

| System | Word acc. | 95% CI | CER | Keep-Latin F1 | Numbers | Halluc. | Peak RSS | p50 / p95 ms |
|---|---|---|---|---|---|---|---|---|
| **Llama 3.2 1B fine-tuned** (`ft-arabizi-llama3.2-1b-v1`) | **0.768** | [0.73, 0.80] | 0.097 | 0.86 | 0.93 | 0.06 | 956 MB | 421 / 853 |
| Qwen3-1.7B fine-tuned (`ft-arabizi-qwen3-1.7b-v1`) | 0.723 | [0.68, 0.76] | 0.111 | 0.85 | 1.00 | 0.05 | 1,333 MB | 576 / 1,481 |
| B0 rules | 0.543 | [0.51, 0.58] | 0.189 | 0.17 | 1.00 | 0.00 | — | < 1 |
| Llama 3.2 1B, 5-shot (best B1) | 0.166 | [0.14, 0.19] | 0.529 | 0.17 | 0.71 | 0.48 | 971 MB | 583 / 1,110 |

Public dev rows only (48; reproducible from the repo: `eval/results/20261016-112328-b0-dev-public`, `…-112354-ft-arabizi-llama3.2-1b-v1-dev-public`, `…-112431-b1-llama3.2-1b-5shot-dev-public`):

| System | Word acc. | 95% CI | CER | Keep-Latin F1 | Numbers | Halluc. |
|---|---|---|---|---|---|---|
| **Llama 3.2 1B fine-tuned** | **0.733** | [0.68, 0.78] | 0.124 | 0.70 | 0.88 | 0.10 |
| Qwen3-1.7B fine-tuned (`eval/results/20261016-124744-ft-arabizi-qwen3-1.7b-v1-dev-public`) | 0.680 | [0.62, 0.74] | 0.129 | 0.79 | 1.00 | 0.06 |
| B0 rules | 0.555 | [0.50, 0.61] | 0.179 | 0.27 | 1.00 | 0.00 |
| Llama 3.2 1B, 5-shot | 0.143 | [0.11, 0.17] | 0.531 | 0.10 | 0.50 | 0.50 |

**Paired bootstrap** (word accuracy, 10,000 resamples): fine-tuned − B0 = **+0.225 [+0.179, +0.270]** on all dev rows and **+0.178 [+0.113, +0.245]** on the public rows; fine-tuned − best B1 = **+0.602 [+0.560, +0.643]**; Llama − Qwen (both fine-tuned) = **+0.045 [+0.017, +0.075]** (public rows +0.053 [+0.006, +0.103]); Qwen − B0 = +0.180 [+0.130, +0.229]. Both intervals are above 0, on dev; the P4 gate is decided on the frozen test set, once, for the final model (ADR 0005).

- **What fine-tuning fixed:** Lebanese spelling and joined clitics (CER halves against B0), and English kept in Latin (keep-Latin F1 0.17 → 0.86: the rules miss most English in real chats).
- **What still needs the engine:** standalone numbers come out unchanged only 93% of the time (the P4 gate asks ≥ 99% on test) and 6% of answers are flagged as hallucinations. Both are what P5's protected spans (numbers become `⟦0⟧`) and output checks are for; the raw model is measured here, the engine (`arabizi-cli`) will be measured in P5.
- **Speed and memory** fit the budgets on the 8 GB Air: p50 421 ms (≤ 600), p95 853 ms (≤ 1,200), 956 MB (≤ 1.5 GB), load 1.5 s.
- **Prompt detail found while wiring this up:** the Llama run trained with **two BOS tokens** (the chat template's `<|begin_of_text|>` text plus the one the tokenizer adds). Sending the saved prompt as text lets `llama-server` do the same, and reproduces the run's own samples exactly; with a single BOS the output degrades (`سبيقة` became `سبquina`). See MODELS.md.
- **Numbers to 100%:** the raw Llama lost 1 of the 14 standalone numbers in dev (`w baddak 2 recom letters` → `و بدك قيم ال letters`: it read the number 2 as the letter ق, which Arabizi also uses). Protecting numbers (`ft-arabizi-llama3.2-1b-v1-protect`) keeps **all 14** and scores **0.774 [0.74, 0.81]** (public 0.745 [0.70, 0.80]): +0.006 [0.000, +0.014] over the raw model, no placeholder broken (0 fallbacks), although training never showed placeholders. The alternative, falling back to B0 whenever a number is lost, also reaches 100% but loses 0.3 points. The gain is small because numbers are rare (13 of 104 sentences). P5's engine protects numbers this way (ADR 0016).
- **Why Qwen scored lower** (measured symptoms; the cause is not proven): both tokenizers split Arabic and Arabizi almost identically (≈ 2.0 tokens per Arabic word, 2.2 per Arabizi word), so the validation losses are comparable and Qwen's is really lower (0.163 vs 0.170 per character). Yet on dev Qwen gets 187 words wrong against Llama's 156; Llama is better on 29 sentences, Qwen on 11 (64 ties). The difference is in unfamiliar words: Llama writes what the letters sound like (`بسعت` for `بصوت`), Qwen tends to put in a real but different Arabic word (`عضوية` for `عيد زواجن`, `القلامة` for `القلم`, `جرة` for `جرافة`). Lower validation loss with worse held-out accuracy points to Qwen fitting the training sentences' style more closely and transferring less to new real typing; Qwen3's mostly-MSA pretraining may also pull it towards standard words. One run per model, so run-to-run variation is not measured.
- **Llama or Qwen:** Llama is more accurate (interval above 0), faster and lighter; Qwen keeps every number (1.00 vs 0.93) but its p95 (1,481 ms) is over the 1.2 s budget and it uses 1,333 MB. [ADR 0005](decisions/0005-final-model.md) (accepted) ships Llama; the frozen test set is run once for it.

### P4 final: the frozen test set, run once (16 Oct 2026)

`testset-v1.0` test split, **243 rows** (113 public + 130 private), each system run **once** (`evalrun run --split test --final`); the public numbers re-score those same outputs (`evalrun score --subset public`), so no model saw the test set twice. Model chosen beforehand on dev ([ADR 0005](decisions/0005-final-model.md)).

| System (all 243 rows) | Word acc. | 95% CI | CER | Keep-Latin F1 | Numbers | Halluc. | Peak RSS | p50 / p95 ms |
|---|---|---|---|---|---|---|---|---|
| **Llama 3.2 1B fine-tuned, numbers protected** (`-protect`, as the engine runs it) | **0.783** | [0.76, 0.81] | 0.091 | 0.81 | 24/24 | 0.070 | 830 MB | **487 / 1,013** |
| Llama 3.2 1B fine-tuned, raw | 0.783 | [0.76, 0.81] | 0.090 | 0.81 | 24/24 | 0.070 | 988 MB | 755 / 2,618 * |
| B0 rules | 0.594 | [0.57, 0.62] | 0.167 | 0.33 | 24/24 | 0.000 | — | < 1 |
| Llama 3.2 1B, 5-shot (best B1) | 0.147 | [0.13, 0.16] | 0.527 | 0.22 | 16/24 | 0.374 | — | 629 / 1,170 |

Public rows only (113; `eval/results/20261016-1312*-test-public`): fine-tuned raw 0.757 [0.72, 0.80], protected 0.756 [0.72, 0.79], B0 0.572 [0.54, 0.61], best B1 0.151 [0.13, 0.18].

**Paired bootstrap** (word accuracy): fine-tuned − B0 = **+0.189 [+0.159, +0.219]** (public **+0.185 [+0.142, +0.229]**); fine-tuned − best B1 = **+0.636 [+0.607, +0.665]** (public +0.606 [+0.563, +0.649]); protected − B0 = +0.188 [+0.158, +0.219]; protected − raw = −0.000 [−0.004, +0.003] (the raw model kept all 24 test numbers here; protection fell back to B0 on 2 sentences whose placeholder the model broke).

\* The raw run hit a temporary slowdown of the Mac in the middle (25-sentence block medians rose from about 0.5–0.9 s to 1.3–1.8 s for sentences 100–175, then fell back), so its latency is not representative; the protected run of the same model just after was steady (blocks about 0.42–0.44 s after warm-up), as was the raw model on dev (421 / 853 ms).

**P4 gate** (roadmap):

- [x] The fine-tuned model beats B0 **and** the best B1 on test word accuracy with the 95% CI of the difference above 0: +0.189 [+0.159, +0.219] and +0.636 [+0.607, +0.665].
- [x] Number preservation ≥ 99%: 24/24 (100%) raw and protected (dev: raw 13/14, protected 14/14). Keep-Latin F1 0.81 and hallucination rate 7.0% reported.
- [x] The quantized model meets the budgets on the 8 GB Air: 830–988 MB (≤ 1.5 GB); p50 487 ms (≤ 600), p95 1,013 ms (≤ 1,200) in the protected run; dev raw 421 / 853 ms.
- [x] Re-running training in a fresh Kaggle session at the same data SHA gives dev accuracy within 2 points: the sweep's `base` run (17 Oct 2026, fresh session, same data and package versions, seed 2026) produced a GGUF **bit-for-bit identical** to the shipped model (same SHA-256 `807121d8…60eb13`), so its dev score is the shipped one exactly (0 points apart). TRAINING.md, "Sweep results".

Not done from P4 step 4–5 (optional in the solo plan, roadmap §5): the data ablations (with/without AI rows, with/without variants), Q4_K_M vs unquantized, and the local AladdinBench check on other people's typing.

### v2: trained with the real rows, test sets run once (17 Oct 2026)

Full tables and the decision: [ADR 0022](decisions/0022-model-v2-real-rows.md) (proposed). Numbers protected, as the engine runs it:

| System | Frozen test (243) | Others test (299, ADR 0021) |
|---|---|---|
| **`arabizi-llama3.2-1b-v2`** | **0.820** [0.80, 0.84] | **0.800** [0.78, 0.82] |
| shipped `v1` | 0.783 [0.76, 0.81] | 0.656 [0.64, 0.67] |
| B0 rules | 0.594 [0.57, 0.62] | 0.607 [0.59, 0.62] |

`v2` − `v1` (paired): **+0.037 [+0.015, +0.059]** on frozen test and **+0.144 [+0.125, +0.163]** on others test. Raw `v2`: 0.826 frozen, 0.802 others. Public frozen-test rows: `v2` 0.803 raw, 0.794 protected. Others-set runs are public and committed (`eval/results/20261017-*-others`).

### v3: second friends-and-family batch, test sets run once (29 Oct 2026)

Decision and training: [ADR 0030](decisions/0030-model-v3.md). Each system was run once per test set; the v2 rows are the recorded 17 Oct runs, the others-test v2 row rescored on the current set (`others-v1.1`).

| System | Frozen test (243) | Others test (299) |
|---|---|---|
| **v3, keyboard engine** (`engine-arabizi-llama3.2-1b-v3-kb`) | **0.836** [0.815, 0.857] | **0.826** [0.811, 0.840] |
| v3, model only (`ft-arabizi-llama3.2-1b-v3`) | 0.836 [0.816, 0.857] | 0.827 [0.813, 0.842] |
| v2, protected spans (`v2-protect`) | 0.820 [0.80, 0.84] | 0.792 |
| v2, model only | 0.826 [0.805, 0.848] | 0.802 (`others-v1.0`) |

Paired word accuracy, v3 engine − v2: **+0.034 [+0.021, +0.047]** on others test (against v2 protected spans, same set); **+0.016 [−0.001, +0.033]** on frozen test against v2 protected spans and **+0.009 [−0.007, +0.026]** against v2 model only: no clear difference. Keep-Latin F1 on others test 0.84 against 0.68 (v2 protected spans), hallucination rate 1.7% against 13.4%; on frozen test 0.93 and 0% against 0.84 and 4.9%. Dev (v3 − v2, keyboard engine): +0.009 frozen dev, +0.017 others dev; v3 never fell back to the rules on others dev (v2: 7 of 200).

### v4: synthetic rows aimed at v3's weak spots, test sets run once (16 Nov 2026)

Decision: [ADR 0038](decisions/0038-model-v4.md); the full account (data steps, cleaning, every comparison): [MODEL_V4.md](MODEL_V4.md). Each test set was run once for v4; the v3 rows are the recorded 29 Oct runs. Keyboard engine (`engine-arabizi-llama3.2-1b-v4-kb`), on this Windows laptop's processor.

| Set | v3 | **v4** | v4 − v3, paired [95% CI] |
|---|---|---|---|
| Frozen test (243) | 0.836 [0.815, 0.857] | **0.864** [0.845, 0.883] | **+0.028** [+0.013, +0.044] |
| Others test (299) | 0.826 [0.811, 0.840] | **0.848** [0.833, 0.863] | **+0.022** [+0.009, +0.036] |
| Frozen dev (104) | 0.824 | 0.854 | +0.029 [+0.003, +0.056] |
| Others dev (200) | 0.826 | 0.841 | +0.015 [−0.001, +0.030] |
| senzi + WhatsApp (1,642 private real messages, new writers; aggregates only) | 0.892 | 0.912 | +0.020 [+0.014, +0.025] |
| Held-out synthetic test (5,342, `data/synthetic/synthetic_test.jsonl`) | 0.802 | 0.918 | +0.115 [+0.111, +0.119] |

Sentences fully right: frozen test 41% → 44%, others test 16% → 22%. Character error rate 0.053 → 0.042 and 0.070 → 0.058; keep-Latin F1 0.931 → 0.936 and 0.841 → 0.867; numbers kept 100%; hallucination 0% and 1.7% → 2.0% (others test). The interim model after step 1 (`v4-interim`, not shipped) and the per-kind results are in MODEL_V4.md. The synthetic test is scored with `scripts/score_synthetic_test.py`.

## Final report (P7, 1 Nov 2026)

**Superseded on 16 Nov 2026 by v4 (section above).** The report below is kept as it was written for v3.

The shipped system is **v3 through the keyboard engine** (`engine-arabizi-llama3.2-1b-v3-kb`): **0.836** [0.815, 0.857] on the frozen test set and **0.826** [0.811, 0.840] on the others test set, each run once (29 Oct 2026, table above). Against the rules (B0: 0.594 / 0.607) that is about +0.24 and +0.22; against the best model without fine-tuning (5-shot Llama 3.2 1B, 0.147 on frozen test) +0.69.

**Speed and memory on the 8 GB M2 Air** (same test runs, the keyboard's own deadline per message): p50 604 ms / p95 945 ms on frozen test, p50 922 ms / p95 1,423 ms on others test (longer messages; the deadline grows with length, ADR 0025). Peak memory was measured for v1 (830 MB with protected spans, P4); v3 has the same size and quantisation (Q4_K_M, 808 MB) and was not measured again.

**Errors by cause.** Wrong words of both v3 test runs, in sentences with as many words as their reference (220 words): grouped automatically, and a random sample of 50 (seed 2026) read and grouped by hand.

| Cause | All 220, automatic | 50, read by hand | Examples (typed → shown, expected) |
|---|---|---|---|
| Rare or unseen word read wrongly | 118 (54%) | 14 | `flfoul` → فلوفول (فليفلة), `aarbyye` → قريبة (عربية), `sha5sen` → شخسان (شخصين) |
| Spelling convention, one letter or ending off (hamza, alif, ة/ه, long vowel, article) | 42 (19%) | 18 | `ymkn` → ممكن (يمكن), `alef` → إلف (ألف), `sobo7` → صبح (الصبح) |
| Word moved one place: not a model error, an artefact of comparing by position | (in "other") | 9 | `heik` paired with أكل, `ma3` with هيك |
| Different word or form | 37 (17%) | 2 | `talli3` → تلعب (طلع), `sawene` → سويني (ثواني) |
| Small ambiguous word (`la`, `w`, `men`, `l`) | 12 (5%) | 4 | `la` → ل (لا), `men` → من (مين) |
| English word or name converted, or Arabizi left in Latin | 11 (5%) | 3 | `tea` converted, `pampam` left in Latin |

The largest group is words the model never saw in training: 53% of the automatic count and the second group by hand. More training rows with those words (v4) is the main lever; one-letter spelling differences are the next, and the ⌥Tab / ↑ suggestions offer most of them (50% / 42% of wrong words on dev).

**Not done:** the per-app results (the app matrix, `docs/spikes/ime_app_matrix.md`); the P4 data ablations (with and without the AI-drafted rows and the rule variants) and Q4_K_M against the unquantised model; a peak-memory measurement of v3. *Update 22 Nov 2026: the data steps are measured in "Data ablations" below, and the Air's peak memory for v4 in "Speed on the Mac".*

## Speed on Windows (11 Nov 2026)

The first measurement of the engine on Windows: the development laptop (Intel i7-10870H, 8 cores, 16 GB), where the
model runs on the processor only (llama.cpp with AVX2, one thread per core). The Swift engine through `arabizi-cli`
with the keyboard's own deadline per message, on the two **dev** sets (the test sets were not run), one run each.

| System | Frozen dev (104): word acc. | p50 / p95 ms | Others dev (200): word acc. | p50 / p95 ms | Rule fallbacks (deadline) |
|---|---|---|---|---|---|
| Whole prompt decoded for every conversion, as until now (`engine-arabizi-llama3.2-1b-v3-kb-nopin`) | 0.827 | 817 / 1,432 | 0.824 | 1,393 / 2,165 | 0 + 4 |
| **Instruction decoded once and kept** (`engine-arabizi-llama3.2-1b-v3-kb`) | 0.826 | 659 / 1,287 | 0.824 | 1,021 / 1,707 | 0 + 0 |

- **What changed:** every prompt starts with the same instruction (about 45 tokens). `LlamaModel.pin` keeps it decoded
  between conversions, so a conversion decodes only its own text: 160 to 460 ms less per message here. The instruction
  is always decoded on its own and the text after it, so an answer still depends only on its text.
- **Accuracy:** splitting the prompt in two decode calls changes the arithmetic a little, and a few greedy answers with
  it: 0.827 → 0.826 on frozen dev (one word), 0.824 → 0.824 on others dev. No real difference.
- **Fallbacks:** a message that misses its deadline is converted by the rules. An earlier pass over the same 304
  messages on the same laptop, before the change, missed 23 deadlines (p50 1,427 ms, p95 2,456 ms), against 4 in the
  run above: the speed of this laptop varies between runs, and the slower it is the more messages fall back.
- **Budgets:** the Mac budgets (p50 ≤ 600 ms, p95 ≤ 1.2 s) are still not met on this laptop's processor; long
  messages are the slow ones. **Not measured:** the Mac after this change (the same code runs there), the graphics
  card on Windows, peak memory.
- `arabizi-cli --no-pin` (system `…-kb-nopin`) decodes the whole prompt every time, to repeat the comparison.
- **While typing** ([ADR 0037](decisions/0037-incremental-conversion.md)): a text that continues the last one reuses it and checks the last answer in one decode call. Typing 200 dev messages one word at a time (`scripts/typing_simulation.py`): a whole message p50 843 → 360 ms and p95 1,686 → 1,049 ms, word accuracy 0.817 → 0.818; 28 of the 200 answers differ by a word or two from the same text converted on its own. The runs above send unrelated messages and are not affected.

## Speed on the Mac (11 Nov 2026)

The same two changes measured on the 8 GB M2 MacBook Air (Metal), with the Swift engine through `arabizi-cli`, the
keyboard's own deadline per message, the two **dev** sets (the test sets were not run), one run each, nothing else
running.

| System | Frozen dev (104): word acc. | p50 / p95 ms | Others dev (200): word acc. | p50 / p95 ms | Rule fallbacks (deadline) |
|---|---|---|---|---|---|
| Whole prompt decoded for every conversion (`engine-arabizi-llama3.2-1b-v3-kb-nopin`) | 0.824 | 713 / 1,272 | 0.826 | 801 / 1,511 | 0 + 0 |
| **Instruction decoded once and kept** (`engine-arabizi-llama3.2-1b-v3-kb`) | 0.824 | **387 / 753** | 0.826 | **671 / 1,154** | 0 + 0 |

- **Accuracy:** unchanged on both sets (every answer came from the model).
- **Speed:** 130 to 330 ms less per message at the median. The Mac budgets (p50 ≤ 600 ms, p95 ≤ 1.2 s) are met on frozen
  dev; on others dev (longer messages) p95 1,154 ms is within budget and p50 671 ms is just above it.
- **While typing** ([ADR 0037](decisions/0037-incremental-conversion.md), `scripts/typing_simulation.py`, the same 200
  dev messages one word at a time): a whole message p50 612 → **207 ms** and p95 1,173 → **667 ms** (every step
  p50 379 → 170 ms); word accuracy 0.8206 → 0.8180; **9 of the 200** answers differ from the same text converted on its
  own (28 words where the lengths match), against 28 of 200 on the Windows processor.

**Model v4** (16 Nov 2026, [ADR 0038](decisions/0038-model-v4.md)): the same setup with v4, one run each, nothing else
running.

| System | Frozen dev (104): word acc. | p50 / p95 ms | Others dev (200): word acc. | p50 / p95 ms | Rule fallbacks (deadline + check) |
|---|---|---|---|---|---|
| v3 (`engine-arabizi-llama3.2-1b-v3-kb`, 11 Nov) | 0.824 | 387 / 753 | 0.826 | 671 / 1,154 | 0 + 0 |
| **v4** (`engine-arabizi-llama3.2-1b-v4-kb`) | **0.849** | 442 / 847 | **0.844** | 735 / 1,274 | 0 + 2 |

- **Accuracy:** within 0.005 of v4 on the Windows processor (0.854 / 0.841); the two output checks that sent a message
  to the rules are one new Latin word and one placeholder.
- **Speed:** 55 to 120 ms slower than v3. Frozen dev is within the Mac budgets (p50 ≤ 600 ms, p95 ≤ 1.2 s); on others
  dev p50 735 ms is above budget, as with v3, and p95 1,274 ms is now 74 ms over.
- **Memory:** the engine service's physical footprint 380 MB while converting, 901 MB at its peak (`vmmap --summary`);
  its resident size peaks at 1.7 GB, which also counts the 808 MB model file mapped into memory.

**Model v5** (22 Nov 2026, ADR 0040): the same setup with v5 on AC power, one run each, nothing else running; with a
v4 control run on frozen dev the same hour.

| System | Frozen dev (104): word acc. | p50 / p95 ms | Others dev (200): word acc. | p50 / p95 ms | Rule fallbacks (deadline + check) |
|---|---|---|---|---|---|
| v4 control (`engine-arabizi-llama3.2-1b-v4-kb`, 22 Nov) | 0.759 | 200 / 406 | – | – | 0 + 1 |
| **v5** (`engine-arabizi-llama3.2-1b-v5-kb`) | **0.870** | **186 / 340** | **0.857** | **328 / 550** | 0 + 2 |

- **Accuracy:** the same as v5 on the Windows processor (0.870 / 0.857). The v4 control scores 0.759 because the dev
  references are now in spelling v2.0, which v4 does not write.
- **Speed:** v5 is as fast as v4 measured the same hour, and well inside the Mac budgets on both sets. The v4 run of
  16 Nov above was slower under that day's conditions (442 / 847 ms); a first v5 run on battery gave 415 / 727 and
  290 / 1,296 ms and was not kept.
- **Memory:** the engine service's physical footprint 374 MB while converting, 900 MB at its peak (`vmmap --summary`;
  v4: 380 / 901); its resident size peaks at 1.29 GB, which also counts the 808 MB model file mapped into memory.

## Speed of the ↑ list's model guesses (16 Nov 2026)

The model's 5 guesses for a wrong word (ADR 0036 #5, ADR 0039 #5), asked the way the keyboards ask: the Swift engine
through `arabizi-cli`, each **dev-others** message converted with the keyboard's deadline, then each word the model
wrote wrong asked about right after it (`scripts/word_guess_latency.py`; a long deadline, so the true time is
measured). The keyboards give the guesses **600 ms**; past that the engine answers with none and the instant list
stays. Counts and times only.

| Machine | Model | Words | p50 / p90 / p95 / max ms | Over 400 ms | Over 600 ms (late: list kept) |
|---|---|---|---|---|---|
| Windows laptop, i7-10870H, processor only | v4 | 302 | 317 / 445 / 484 / 635 | 18.5% | 0.7% |
| **8 GB M2 MacBook Air (Metal)** | v4 | 300 | **212 / 300 / 310 / 370** | 0.0% | 0.0% |

- **Windows:** slower than the 124-word run in docs/RANKER_V4.md (p50 255, p95 383 ms): more words, and this laptop's
  speed varies between runs (see "Speed on Windows" above). ADR 0036's 400 ms target is met at p50 but not at p95 here.
  A late answer only means the list is not re-ranked; the keyboard never waits for it. The guesses are **on** in the
  Windows keyboard.
- **Mac** (16 Nov 2026): faster than the Windows processor, with every answer inside the deadline; the guesses are
  **on** in the Mac keyboard too, as on Windows (`Settings.modelGuesses`; `defaults write
  lb.aub.arabizi.inputmethod.ArabiziIME modelGuesses -bool false` turns them off to compare).

### A guess request and the next conversion (16 Nov 2026)

The engine runs one model request at a time, so a conversion that arrives while guesses are being made waits. Measured with the installed 0.4.1 engine on the Windows laptop, over its pipe as the keyboard talks to it: 28 dev-others messages never converted before, half of them sent 30 ms after a guess request about the previous message. Times only.

| Conversion | p50 | p95 |
|---|---|---|
| on its own | 806 ms | 933 ms |
| with a guess request running | 1,283 ms | 1,780 ms |

That is +477 ms at the median. The first build asked for a doubtful word's guesses right after every conversion, even when ↑ was never pressed, so typing the next message quickly paid this cost. The keyboards now ask only while a list is open (ADR 0036, update).

## Qwen v2 against v4 (19 Nov 2026)

Qwen3-0.6B v2 (`engine-arabizi-qwen3-0.6b-v2-kb`, Q4, [ADR 0040](decisions/0040-spelling-v2.md)): v1's recipe, 2 epochs, on spelling v2.0 data plus round 6; validation loss 0.2030 after epoch 1, 0.1781 after epoch 2 (`train/runs/20261118-210352-qwen3-0.6b-lora-v2.json`). The references follow spelling v2.0, so every model's saved answers were converted with `arabizi_eval.spelling_v2` before scoring (an older model is not marked wrong for writing أ or a plural وا). Word accuracy; the interval is a paired bootstrap of v2 − v4 over sentences. Each frozen test set was run once for v2.

| Set | Sentences | v4 (Llama 1B) | Qwen v1 | **Qwen v2** | v2 − v4 | Qwen v2 Q8 | Q8 − v4 |
|---|---|---|---|---|---|---|---|
| Frozen test | 243 | 0.876 | – | **0.880** | +0.004 [−0.009, +0.017] | 0.880 | +0.004 [−0.009, +0.018] |
| Others test | 299 | 0.857 | – | **0.840** | −0.017 [−0.028, −0.005] | 0.841 | −0.016 [−0.027, −0.005] |
| Comparison set | 300 | 0.907 | 0.901 | **0.897** | −0.010 [−0.020, +0.002] | 0.902 | −0.005 [−0.015, +0.006] |
| Real chats (not committed) | 1,642 | 0.923 | 0.911 | **0.917** | −0.005 [−0.010, −0.000] | 0.918 | −0.005 [−0.010, +0.002] |
| Synthetic test (v4's) | 3,528 | 0.901 | 0.901 | **0.906** | +0.004 [+0.000, +0.009] | 0.908 | +0.007 [+0.002, +0.011] |
| Dev | 104 | 0.859 | 0.855 | 0.846 | −0.013 [−0.037, +0.010] | 0.845 | −0.015 [−0.042, +0.012] |
| Others dev | 200 | 0.852 | 0.830 | 0.842 | −0.010 [−0.027, +0.005] | 0.852 | −0.000 [−0.016, +0.015] |

- Round 6 closed about half of Qwen's gap to v4 on others dev and the real chats; v2 is level with v4 on the frozen and synthetic tests and still behind on text by other people (others test, −0.017).
- Half of the real chats was used to find Qwen's weak spots for round 6, so that row flatters v2 a little. Round 6 was the last training round, so these test scores stay clean.
- Q8 (`arabizi-qwen3-0.6b-v2-q8`, 639 MB against Q4's 397 MB and v4's 808 MB) is at most a fraction of a point above Q4 and does not close the gap on the others test (−0.016). Recommendation: keep v4 as the default model; Qwen v2 Q4 is the smaller, faster option (about 20–25% faster on dev).
- `build/comparison/report.md` scores the older tools' saved answers as they are, in the old spelling (v4 0.802 there); the converted figures above are the fair ones.

## Llama v5 against v4 (19 Nov 2026)

Llama 3.2 1B v5 (`engine-arabizi-llama3.2-1b-v5-kb`, Q4, 808 MB like v4): v4's recipe with 2 epochs instead of 3, on the data Qwen v2 trained on (spelling v2.0 plus round 6, 144,986 examples). Trained in two parts: 147 minutes on Kaggle up to step 3,660 of 8,608, then the rest on Colab from that checkpoint (`train/finetune_llama_v5.ipynb`, `train/finetune_llama_v5_colab.ipynb`; a stopped and resumed run ends with the same weights as an uninterrupted one). Validation loss 0.1896 after epoch 1, 0.1660 after epoch 2 (`train/runs/20261119-082220-llama3.2-1b-lora-v5.json`). Scored as above: every model's answers converted to spelling v2.0, paired bootstrap of v5 − v4; each frozen test set run once.

| Set | Sentences | v4 | Qwen v2 | **Llama v5** | v5 − v4 |
|---|---|---|---|---|---|
| Frozen test | 243 | 0.876 | 0.880 | **0.877** | +0.001 [−0.012, +0.014] |
| Others test | 299 | 0.857 | 0.840 | **0.854** | −0.003 [−0.013, +0.006] |
| Comparison set | 300 | 0.907 | 0.897 | **0.907** | −0.000 [−0.009, +0.009] |
| Real chats (not committed) | 1,642 | 0.923 | 0.917 | **0.925** | +0.002 [−0.001, +0.006] |
| Synthetic test (v4's) | 3,528 | 0.901 | 0.906 | **0.915** | +0.014 [+0.010, +0.018] |
| Dev | 104 | 0.859 | 0.846 | **0.870** | +0.010 [−0.010, +0.031] |
| Others dev | 200 | 0.852 | 0.842 | **0.857** | +0.004 [−0.010, +0.018] |

- v5 is level with v4 on every set of real messages (all differences within noise) and better on the synthetic test, whose rows come from the same kind of AI-written pairs as round 6, so that gain says less about real typing. Qwen v2's gap on the others test (−0.017) does not appear in v5 (−0.003).
- v5 writes spelling v2.0 itself (ا for أ/إ, plural و, ليه/ليش); v4 is only level here because its answers were converted for scoring, and in the keyboard it still writes the old spelling.
- Same architecture and file size as v4, so the same speed; the latency measured here moves with the laptop's load (dev median 555 ms against v4's 442 ms on 16 Nov, the others test 1,084 ms against 1,150 ms).
- Recommendation: ship v5 in place of v4.

## Data ablations: what each data step added (22 Nov 2026)

Each shipped model added one data step to the one before, with the same base model (Llama 3.2 1B) and recipe. So the steps can be measured from the test answers already saved, with no new test runs. Every model's saved answers on the two test sets were **rescored against today's references, with every answer converted to spelling v2.0** (ADR 0040). The older scores in this file were measured against earlier versions of the references, so they differ slightly from these. Word accuracy; the interval is a paired bootstrap of each model against the one before it.

| Model | Data step added | Training examples | Frozen test (243) | Others test (299) |
|---|---|---|---|---|
| Rules (B0) | (no model) | – | 0.606 | 0.614 |
| v1 ([ADR 0005](decisions/0005-final-model.md)) | hand-written and AI-drafted pairs, with rule-made spelling variants | 8,385 | 0.792 | 0.676 |
| v2 ([ADR 0022](decisions/0022-model-v2-real-rows.md)) | + 4,994 real messages by friends and family | 22,712 | 0.839 | 0.798 |
| v3 ([ADR 0030](decisions/0030-model-v3.md)) | + 9,358 more real messages (second batch) | 44,445 | 0.847 | 0.832 |
| v4 ([ADR 0038](decisions/0038-model-v4.md)) | + 39,340 checked synthetic rows aimed at v3's errors | 122,492 | 0.876 | 0.857 |
| v5 ([ADR 0040](decisions/0040-spelling-v2.md)) | spelling v2.0 everywhere + 11,393 round 6 rows, 2 epochs | 144,986 | 0.877 | 0.854 |

| Step | Frozen test | Others test |
|---|---|---|
| Rules → v1 (fine-tuning at all) | **+0.186** [+0.155, +0.215] | **+0.062** [+0.042, +0.084] |
| v1 → v2 (real messages, first batch) | **+0.047** [+0.027, +0.067] | **+0.122** [+0.103, +0.140] |
| v2 → v3 (real messages, second batch) | +0.009 [−0.008, +0.025] | **+0.034** [+0.021, +0.046] |
| v3 → v4 (synthetic rows aimed at v3's errors) | **+0.028** [+0.012, +0.044] | **+0.025** [+0.012, +0.038] |
| v4 → v5 (spelling v2.0, round 6) | +0.001 [−0.012, +0.014] | −0.003 [−0.013, +0.007] |

- **Fine-tuning itself is the largest step** on the frozen test, written mostly by one person, like the first data.
- **Real messages by other people are the largest step on the others test** (+0.122): the first model had seen almost none.
- **Synthetic rows aimed at measured errors** gave about +0.025 to +0.028 on both sets.
- **v5's step adds no accuracy on these sets.** Its gain is the spelling: v5 writes spelling v2.0 itself, which v4 does not (v4 is only level here because its answers were converted).
- **How to read these steps:**
  - v1 and v2 were scored as the model alone (`ft-…`), v3 to v5 through the keyboard engine; for v3 the two differ by 0.001.
  - These are cumulative steps, not leave-one-out ablations, so a step's gain depends on what came before it.
  - The others test was written by the group that also wrote most of the friends-and-family rows (ADR 0021), so part of that step's gain is shared writing habits.

## Acceptance, and when the person should review (30 Nov 2026)

**The acceptance test.** A conversion is accepted as it stands when every word is right (exact match): the person can
send it without changing anything. Anything less needs the person's fix before sending. That review is always
possible, because converting never sends: the person reads the Arabic and presses Enter again.

**What a wrong word costs.** Most wrong words are spelling (a word written another valid way). Some change the
meaning: `la` read as لا ("no") instead of ل ("to") turns a sentence negative, and a misread name or verb says
something else. Amounts and times are placeholders the model cannot change, and an invented number fails the output
check (THREAT_MODEL.md, "Security tests").

**The question.** Can Harfi tell the person when a message is safe to send unread, or at least which words to check?
The signal: an unsure word (an Arabic word never written in training, ADR 0034), or a word the model was less than
*t* sure of (its per-word confidence), or a fallback. `python -m arabizi_eval.acceptance` measures it.

**Chosen on dev only.** Both dev sets with v5 (304 messages; word level on the 260 whose words line up one to one
with the reference, 2,380 words, 266 wrong). The plan's costs, recorded there as an assumption
(`docs/archive/ROADMAP_v1_agentic.md`): 1 for a wrong word the person is not pointed at, 0.3 for pointing at a right
word.

| Rule | Wrong words flagged | Flagged words that are wrong | Cost per 100 words |
|---|---|---|---|
| Unsure words only (today's keyboard) | 0.568 | 0.434 | 7.32 |
| Unsure words, or confidence < 0.5 (**chosen**) | 0.620 | 0.429 | 7.02 |
| Unsure words, or confidence < 0.8 | 0.782 | 0.338 | 7.57 |
| Confidence < 0.9 only | 0.808 | 0.335 | 7.51 |

The choice depends on the assumed weight: if pointing at a right word cost 0.2 or less, a confidence-only rule with a
high threshold (0.9 to 0.95) would win; at 0.3 to 0.5 the chosen rule (0.4 to 0.5) wins. The costs near the minimum
are close (7.0 to 7.6), so the weight matters more than the exact threshold. At the message level, only 27% of dev
messages carry no flag at all, and 70% of those are fully right: dev messages are long and only 37% are exact.

**Applied once to fresh messages.** The 1,642 real chats by new writers (not in the repository; aggregates only), v5,
10 s deadline: word accuracy 0.925, 70.3% of messages exactly right, 3 fallbacks. Word level on the 1,569 messages
that line up (8,321 words, 495 wrong):

| Rule | Wrong words flagged | Flagged words that are wrong | Cost per 100 words | Messages with no flag that are fully right |
|---|---|---|---|---|
| Unsure words only (today's keyboard) | 0.384 | 0.369 | 4.84 | 78.4% (72% of messages) |
| Unsure words, or confidence < 0.5 (chosen on dev) | **0.444** | 0.381 | **4.60** | **81.0%** (69% of messages) |

**What this means.**

- **Sending unread is not supported.** One message in five with no flag still has a wrong word, so the person must
  read before the second Enter. Harfi is built that way: converting never sends (and an Enter too soon after a
  conversion to have read it does not send either, THREAT_MODEL.md).
- **The flags are a reading aid.** The chosen rule points at 44% of the wrong words on fresh text, with fewer than two
  needless flags for every wrong word found. It is better than today's unsure-word rule (+6 points of wrong words
  found, lower cost), so the keyboard's "Not sure about…" tip should also use the confidence below 0.5. That is a
  product change, not made here.
- **Dev flattered the signal.** It found 62% of wrong words on dev but 44% on the real chats, which are shorter
  messages by other writers. This is why the threshold was chosen on dev and applied to the
  real chats only once.
- **What the rest needs.** The ↑ list already starts on the least sure word and fixes most wrong words with one pick
  (README); the words no flag finds are mostly the model being confidently wrong about a rare word, which only more
  data from new writers fixes ([report](REPORT.pdf), section 11).
## Harfi against other tools (17–19 Nov 2026, rescored 1 Dec 2026)

300 messages drawn at random (seed 20261117) from every set Harfi is measured on: 50 frozen test, 50 others test, 100
real chats by new writers (60 SenZi, 25 and 15 from two WhatsApp writers) and 100 held-out synthetic, mixed in one
order (`eval/comparison/make_set.py`). Every tool got the same messages; all are scored with today's metrics and
references (`eval/comparison/score.py`). The messages and the tools' answers stay out of the repository, since 100 are
private real chats; the full report, scores only, is `eval/results/20261201-comparison/report.md`.

Every answer is scored after it is written in spelling v2.0 (ADR 0040: ا for أ/إ, plural و), as the README scores
v4: the references follow v2.0, while ChatGPT's prompt and Yamli use the older spelling, and no tool should lose a word
for following the convention it was given. "As written" scores the answers unchanged.

| Tool (300 messages) | Word accuracy [95%] | As written | Whole message right |
|---|---|---|---|
| **Harfi, model v5** | **0.907** [0.892, 0.922] | 0.907 | **58%** |
| Harfi's rules alone (its fallback) | 0.759 [0.739, 0.780] | 0.667 | 23% |
| Letter rules only, no word dictionary | 0.480 [0.458, 0.502] | 0.480 | 2% |
| ChatGPT, free tier | 0.711 [0.688, 0.735] | 0.633 | 22% |

| Tool (the first 30 messages only) | Word accuracy [95%] | As written |
|---|---|---|
| **Harfi, model v5** | **0.877** [0.821, 0.934] | 0.877 |
| ChatGPT, free tier | 0.735 [0.656, 0.809] | 0.610 |
| Yamli | 0.514 [0.428, 0.601] | 0.432 |

- **How each tool was run.** ChatGPT: the free tier on 17 Nov 2026, the 300 messages in one paste after the prompt
  in `eval/comparison/prompt.txt` (rules, the digit letters, Lebanese spellings and 8 examples), one line back per
  message; the model version was not recorded. Yamli: typed by hand by a person on 17 Nov 2026 (its terms allow no
  automated use), instructed to take its first answer and not pick among suggestions; only the first 30 messages, so
  it is compared on those 30. Harfi: the engine with the keyboard's deadline, on the Windows laptop.
- **Letter rules only** is the first baseline we built: the same rules with the word dictionary and the list of words
  kept in Latin removed, so every word goes letter by letter (`score.py letters`). It shows how much the dictionary,
  and then the model, add: 0.48, 0.76, 0.91.
- **Harfi is ahead under any scoring**: by 0.20 to 0.27 over ChatGPT and by 0.36 to 0.45 over Yamli, whether the
  answers are converted, scored as written, or scored ignoring hamza and final letters (the report's lenient column).
- The report also lists the other models tried (Qwen, Gemma) and v4 (0.906 converted, 0.802 as written).
- **What it does not show.** One run of each tool, on one day; ChatGPT answers vary between runs and models, and a
  paid model or a better prompt may do better. Yamli on 30 messages has a wide interval. The comparison measures the
  converted text only, not the time or the app switches each way costs (`docs/USER_EVIDENCE.md`).
- These are the figures first reported on 19 Nov (ChatGPT 0.714, rules 0.759, Yamli 0.514), now reproducible from the
  repository; ChatGPT's moves to 0.711 with today's references and converter.

## Error analysis: every wrong word, by cause and consequence (30 Nov 2026)

`python -m arabizi_eval.error_analysis` lists every wrong word of v5 on both dev sets (10 s deadline; the 260
messages whose words line up with the reference, 266 wrong words of 2,380) with a suggested class from the records:

| Suggested class | Wrong words | How it is suggested |
|---|---|---|
| Model: a different word | 113 | More than one letter from every accepted reference |
| Model: one letter off | 141 | One letter from the reference, once spelling choices are folded away |
| Spelling variant | 5 | The same word once ة/ه, ى/ي, hamza forms and doubled letters are folded |
| Rare reference spelling | 7 | The reference's word is (almost) never in the training sentences, the model's is common |
| Fallback (pipeline) | 0 | The model's answer was not used |

Reading the suggestions shows why a person must label them. Most "rare reference spelling" rows are model
mistakes that change the meaning: تحطو for تحطوه drops "it", بموت for بيموت says "I die" for "he dies". In
Arabic one letter is often a pronoun, a person or a different word (ل "to" against لا "no"). One is a real reference
fault: `profilo` typed, `profile` in the reference, which corrected the writer's English. The labelled sheet is
`eval/results/20261130-205252-error-analysis/errors.csv` (`label` column: model: meaning changed, model: spelling
only, reference wrong, both acceptable, pipeline); `--labelled` counts it.

**The labels** (drafted by Claude with a reason for each, then checked by Moustafa; 266 wrong words):

| Label | Wrong words | Share |
|---|---|---|
| Model: meaning changed (a different word, person, tense or pronoun, or not a word) | 141 | 53% |
| Model: spelling only (the same word misspelled, or an English word not kept in Latin) | 54 | 20% |
| Both acceptable (two valid spellings; the reference allowed only one) | 50 | 19% |
| Reference wrong (the reference corrected what the writer typed) | 16 | 6% |
| Not a real error (words compared out of line after the model joined two words) | 5 | 2% |

So 73% of what dev scored as wrong words are the model's mistakes, and a quarter were scoring artifacts. The records
separate the causes: 66 were data faults (the reference), 195 the model's, none the pipeline's.

**Fixed and rerun.** The 16 references now follow the typing and the 50 second spellings are accepted variants
(`testset-v1.3`, `others-v1.4`, dev only; DATA.md, freeze log). v5's answers are identical before and after (304 of
304); only the scoring changed:

| Dev set | Word accuracy before | after | Exactly right messages before | after | Wrong words before | after |
|---|---|---|---|---|---|---|
| Frozen dev (104) | 0.870 | 0.886 | 51.9% | 57.7% | 87 | 76 |
| Others dev (200) | 0.859 | 0.884 | 29.0% | 39.5% | 310 | 255 |

**What remains, by consequence.** Of the 2,380 words of the messages that line up, 141 (5.9%) are wrong in a way
that changes the meaning and 54 (2.3%) are misspelled with the meaning intact. The meaning-changing ones are the
target: reading them (not counted), many are rare words, names and verb forms (person, tense, an object pronoun), which the ↑ list and more data from new writers address ([report](REPORT.pdf), section 11). Scores on earlier dev
versions are not comparable with these; the test sets are unchanged.

## Independent check: the main result rerun (1 Dec 2026)

Mohammad, who did not build Harfi, followed `REVIEWER.md` steps 1 to 5 and the failure case from a fresh clone
(`docs/INDEPENDENT_CHECKS.md`, check 1), on his own laptop: HP 17-cn3xxx, Intel i7-1355U, 64 GB, Windows 11 Pro,
Swift 6.4.3, CMake 4.4.4, Visual Studio 2026 C++ tools.

| What | Expected (then) | What he got |
|---|---|---|
| Step 1: rules on dev | 0.762 | 0.770; the commit before `testset-v1.3` gives exactly 0.762 |
| Step 2: model download, SHA-256 | matched | matched, all 8 parts (808 MB, 38 min on a slow connection) |
| Step 4: the model on dev | 0.870 | 0.886 [0.857, 0.914], p50 526 ms |
| Step 5: model answer kept | about 99% | 100%: 0 timeouts, 0 rule fallbacks |
| Failure case (300 ms deadline) | `fallbackTimeout`, the rules' text | `fallbackTimeout` at 303 ms; the rules' text word for word |
| Time taken | | about 1 h 10 min, mostly downloads |

Both differences come from the page, not his machine: `REVIEWER.md` still gave the scores against the dev references
before `testset-v1.3`. Rescoring the committed runs against today's references gives the same 0.770 [0.735, 0.807]
and 0.886 [0.857, 0.914], so the expected values are corrected. His report has no entry for anything missing or unclear in the steps.
Check 2, his judgement of 100 fresh answers, is the next section.

## Independent check: a person judges 100 answers (1 Dec 2026)

Mohammad, who reads Lebanese Arabic and did not build Harfi, judged 100 of v5's answers to fresh real chats, drawn at
random (seed 2026) from the run used for the acceptance test, without seeing the references (`docs/INDEPENDENT_CHECKS.md`,
check 2). Each answer: 1 right as it stands, 2 right in another valid spelling, 3 wrong. The sheet and its key stay
in `eval/results/private/` (real chats); the comparison is `python -m arabizi_eval.independent_check score`.

He judged 89 right as they stand and 11 wrong (none in "another valid spelling"). His first sheet had marked seven
lines 2 while naming a wrong word in them; his corrected sheet makes six of them wrong, each with the word it should
have been, and one right. Against exact match with the reference:

| Judged right | Exact match with the reference | Agreement | Cohen's kappa | Judged right, scored wrong | Judged wrong, scored right |
|---|---|---|---|---|---|
| 89 | 70 | 0.81 | 0.45 | 19 | **0** |

- **The automatic scoring never calls a wrong answer right.** Every message he judged wrong was also scored wrong, in
  his corrected sheet as in his first. All the disagreement runs one way: 19 answers that a reader would send are
  marked wrong by exact match, because the reference allows one spelling of a word that has several, or differs in a letter that does not
  change the meaning. Exact match therefore understates how often the answer is usable; the word accuracy and
  exact-match figures in this file are lower bounds, not overstatements.
- **Kappa is low for that reason, not because the two disagree at random:** kappa penalises a one-sided difference in
  how often each says "right" (89 against 70). The useful reading is the zero in the last column.
- **Limits.** One judge and 100 messages; 89% of whole messages right is a sample estimate (about ±6 points).


## Accuracy differs by writer group more than the intervals say (30 Nov 2026)

The intervals in this file resample sentences as if each were independent. Sentences by one writer are not: they
share habits. The held-out sets do not record who wrote each sentence (the frozen sets are one writer, the others sets
are labelled only "friends-and-family"), so an interval over writers cannot be computed. The real chats record three
writer groups, and v5 (10 s deadline) differs between them by more than the pooled interval:

| Writer group (real chats) | Messages | Word accuracy [95%] | Exactly right |
|---|---|---|---|
| SenZi (public Lebanese comments, many writers) | 1,378 | 0.930 [0.924, 0.937] | 72.0% |
| WhatsApp writer 2 | 228 | 0.896 [0.876, 0.914] | 61.0% |
| WhatsApp writer 1 | 36 | 0.926 [0.884, 0.961] | 63.9% |
| All, sentence bootstrap | 1,642 | 0.925 [0.919, 0.932] | 70.3% |

The groups span 0.034 (0.896 to 0.930), about six times the pooled interval's half-width, so the pooled interval
(0.919 to 0.932) understates how much one writer can differ from the average. Three groups cannot give a range for new
writers in general: a new writer may well fall outside 0.896–0.930. Recording a writer id on each held-out sentence
would allow a proper interval over writers; with three groups, a bootstrap over them would mean little.
## The deadline as the limiting condition (30 Nov 2026)

The keyboard gives the model 1.5 s (+120 ms per word over 8, at most 3 s), then answers with the rules. On a
laptop's processor that limit binds. `python -m arabizi_eval.deadline_sweep --others` converts every others-dev
message (200, the longest set) at 0.5, 0.75, 1, 1.5 and 2 times that deadline and with no limit, the deadlines one
after another for each message in a rotating order, so a change in the computer's speed falls on all of them alike.
v5, the Windows laptop (Intel i7-10870H, processor only), **on a day it ran slower than usual** (other programs busy):
at 1× it timed out on 27 messages, against 5 on 25 Nov.

| Deadline | Word accuracy | Against no limit [95%] | Timeouts | Seconds waited on timed-out attempts, per 100 messages |
|---|---|---|---|---|
| 0.5× | 0.754 | −0.105 [−0.123, −0.087] | 181 | 92.7 |
| 0.75× | 0.775 | −0.084 [−0.102, −0.066] | 141 | 108.9 |
| **1× (today's keyboard)** | **0.843** | **−0.017 [−0.027, −0.007]** | **27** | **28.0** |
| 1.5× | 0.859 | 0 | 0 | 0 |
| 2× | 0.859 | 0 | 0 | 0 |
| No limit (10 s) | 0.859 | – | 0 | 0 |

**What the failed attempts cost.** The 27 messages that time out at 1× (median 13 words) wait 2.08 s on average and
then get the rules' answer; at 1.5× the same messages finish with the model's answer in 2.11 s on average. The
deadline is not saving the person time on them: it gives up just before the answer, and the rules' answer is worse
(0.63 word accuracy against 0.86 for the model's, OBSERVABILITY.md). Counted in, the failed attempts cost 28 s of
waiting per 100 messages and 0.017 of accuracy.

**Where this changes the recommendation.** On a processor-only machine the keyboard should give the model 1.5 times
the deadline (2.25 s, +180 ms per word over 8, at most 4.5 s): no timeouts here, full accuracy, and the person waits
about as long on the slow messages. On the 8 GB Mac (Metal), v5 answers others dev in 328 ms at the median with no
timeouts, so its deadline does not bind and stays as it is. The deadline still matters as a bound: it is what keeps a
stuck model from holding the keyboard. This is a product change (`config/engine.json`, per platform), not made here.

Latency between deadlines is not compared: the order of runs favours some deadlines (1.5× always follows a complete
run of the same text), so only the timeouts, the accuracy and the paired times of the timed-out messages are read
from this sweep. Run: `eval/results/20261130-211633-deadline-sweep-arabizi-llama3.2-1b-v5-dev-others`.
## What each guard adds (30 Nov 2026)

The model is one step of a guarded workflow ([report](REPORT.pdf), section 3). To justify each deterministic guard, each was switched
off in turn (`arabizi-cli --ablate checks|spans|english`, `--no-repair`; systems `engine-<id>-nochecks` and so on),
v5, 10 s deadline, both dev sets, against the full pipeline and the rules alone:

| Configuration | Frozen dev | Others dev | Against full, others dev [95%] | Others-dev messages with invented text |
|---|---|---|---|---|
| Full pipeline | 0.870 | 0.859 | – | 2 |
| Without token repair | 0.870 | 0.852 | −0.007 [−0.015, −0.001] | 2 (8 messages fall back to the rules) |
| Without output checks (and so without repair) | 0.870 | 0.860 | +0.001 [−0.000, +0.002] | **10** |
| Without protected spans | 0.870 | 0.860 | +0.000 [−0.001, +0.002] | 2 |
| Without the English guard | 0.870 | 0.859 | 0.000 | 2 |
| The model alone, every guard off | 0.870 | 0.861 | +0.001 [−0.000, +0.003] | 10 |
| The rules alone (the simpler design) | 0.762 | 0.748 | – | 0 |

**Word accuracy hides what the checks do.** Without them, 8 more others-dev messages (4%) reach the person with
visibly broken text, each one word, so the score barely moves: half-Arabic half-Latin words (كatar, حبيbi, وray), a
typed word swapped for another (`angle` for `angel`, `program` for `programe`), typed French turned to nonsense
(`je l aime` → `je la cœur`), an accent added (`chèvre`). With the checks each was caught and repaired; repair is what
keeps that from costing accuracy (without it those messages fall back to the rules, −0.007).

**The dev sets barely test the other guards**, so they were also run on 32 stress messages (the 22 security tests
and 10 plain-English chat lines; `eval/results/20261130-guard-stress-fixtures`), on `main`'s engine, before the
security fixes of the same day (THREAT_MODEL.md, "Security tests"), so they measure the guards `main` has:

| Configuration | Pass | What failed |
|---|---|---|
| Full pipeline | 31 of 32 | One English line had its comma turned Arabic (the guard did not see it as English) |
| Without the English guard | 29 of 32 | Three plain-English lines changed (commas turned Arabic) |
| Without output checks, or protected spans | 31 of 32 | The same one line |
| Every guard off | 29 of 32 | The three English lines |

**What this means for the boundary.**

- **The model makes the decision that rules cannot**: the rules alone score 0.11 lower on both sets.
- **Output checks plus repair are justified by what the person sees**, not by the score: 4% of others-dev messages
  would show broken words without them. They are cheap (under 3 ms, OBSERVABILITY.md).
- **Protected spans showed no measured gain with v5**: the model kept every typed number and link in these runs. They
  stay because the requirement is exactness by construction: with spans the model cannot change an amount, without
  them it merely did not here. That is a guarantee, not a measured improvement, and is reported as such.
- **The English guard** keeps plain English untouched (9 of 10 lines, 7 of 10 without it) and saves the model call.

Runs: the fourteen `eval/results/20261130-2*-engine-arabizi-llama3.2-1b-v5*-dev*` and `…-engine-rules-dev*` folders.

## Reproducing a baseline from a fresh clone (11 Nov 2026)

`git clone` of `main` at `0b8ca02`, then `uv run --project eval evalrun run --system b0 --split dev`, against the committed run of 29 Oct (`20261029-153707-b0-dev`): the same data (`data_sha256` 08b3a640…), and every accuracy metric identical (word accuracy 0.756, lenient 0.762). Latency p50 0.019 → 0.021 ms (+10%), p95 0.047 → 0.051 ms (+9%), within the 20% the P3 gate allows. Run: `eval/results/20261111-221425-b0-dev`.

## The reproducibility drill (22 Nov 2026, Windows)

A fresh clone of `main` at `47edc95` in a new folder, following only the README's "Reproduce the results" and `Apps/HarfiWindows/README.md`, on the Windows PC (Python 3.10, Swift 6, Visual Studio's build tools):

| Step | Result |
|---|---|
| The rules on dev (`evalrun run --system b0 --split dev`) | Word accuracy **0.762**, as the README says. Run: `eval/results/20261122-080633-b0-dev` |
| llama.cpp at the pinned commit, then `arabizi-cli` | Built, once the repository was in a short folder and Git had `core.longpaths` (below) |
| The model (`fetch_models.py --shipped --accept-licence llama`) | 808 MB from the `model-v5` release, each part checked, the joined file's SHA-256 matching `config/models.json` |
| v5 on dev through the keyboard engine (`engine-arabizi-llama3.2-1b-v5-kb`) | Word accuracy **0.870** [0.840, 0.899], as the README says: 102 of 104 sentences from the model, 1 past the keyboard's deadline, 1 stopped by the output check. Run: `eval/results/20261122-080618-engine-arabizi-llama3.2-1b-v5-kb-dev` |

What the drill found, all fixed in the docs or the code the same day:

- **A long folder breaks the build.** In a deep folder, Git stops with "Filename too long" in llama.cpp, and Visual Studio's build tools cannot compile CMake's test program (paths over 260 characters). The READMEs now say to clone into a short folder and set `core.longpaths`.
- **The engine needed `llama.dll` on PATH.** `arabizi-cli` could not start without a manual PATH step; the harness now adds the pinned llama.cpp build's folder by itself (`eval/src/arabizi_eval/engine.py`).
- **The model download.** `fetch_models.py` fetched the base models only; `--shipped` now gets Harfi's own model as the installers do. Two problems showed up on the way and are handled: some of GitHub's servers send a certificate chain that Python cannot complete on Windows ("unable to get issuer certificate", now and then), so on Windows the script then downloads that part with Windows' own `curl.exe`, which checks the certificate the Windows way; and a dropped connection (one happened in part 7) now waits and resumes instead of using up its tries at once.

Still to do: the same drill on a Mac, from a fresh user account (#21).

## Metrics

Before comparing, diacritics, tatweel and extra spaces are removed ([SPELLING.md](SPELLING.md) §10). Words are whitespace-separated with surrounding punctuation stripped.

| Metric | Definition | Why |
|---|---|---|
| **Word accuracy** (strict) | Matched words ÷ max(reference words, output words), summed over all sentences. Matching = longest common subsequence, where an output word matches a reference position if it equals the primary spelling or an accepted variant (row `accepted` + `data/rules/accepted_variants.json`; multi-word variants such as عنجد/عن جد add a whole alternative reference, and the best one counts). Dividing by the longer side means extra invented words lower the score. Example: `شو عم بتعمل هلق` for `شو عم تعمل هلق` = 3/4. | The main number |
| Word accuracy, lenient | Same, but أ/إ/آ = ا, final ى = ي, final ة = ه, and Latin case ignored | Shows how many errors are only spelling conventions |
| 95% CI | Paired bootstrap over sentences, 10,000 resamples, recomputing the ratio of sums on each resample | Is a difference real? |
| Exact match | Share of sentences with every word right (punctuation not included) | Whole-message quality |
| Punctuation match | Share of sentences whose ? , ; ! . marks (Latin or Arabic) appear in the same order as in the reference, outside numbers and links | The ؟ ، ؛ rules of SPELLING.md §7 |
| CER | Character edits ÷ reference characters (best reference, punctuation stripped), summed over sentences | Partial credit for nearly-right words |
| Keep-Latin precision / recall / F1 | Over words with Latin letters: output Latin words that are in the reference ÷ all output Latin words (precision); reference Latin words found in the output ÷ all reference Latin words (recall); case-insensitive | English must stay English, and Arabizi must not stay Latin |
| Number preservation | Standalone numbers of the input (`100$`, `2pm`, `10:30`) found unchanged in the output ÷ all such numbers | Target 100% |
| MSA-rewrite rate | Share of sentences with at least one word from `data/rules/msa_words.json` (ماذا، الآن، لكن…) that is **not** in the reference | Catches standard Arabic instead of Lebanese |
| Hallucination rate | Share of sentences where the output has fewer than 0.5× or more than 2× the input's words, or contains Latin words not in the input | Catches invented text |
| Latency p50 / p95 | Per-sentence conversion time when the system reports it | Budgets: p50 ≤ 600 ms, p95 ≤ 1.2 s on the 8 GB Air |

Memory (peak RSS) is measured by the model runner, not by the scorer, and is recorded in the system description.

## Choices made here

All are recommendations (13 Oct 2026), open to change in a PR that re-scores existing runs:

- Word accuracy divides by the **longer** of reference and output, so insertions count against a system.
- Punctuation is scored **separately** (punctuation match), not inside word accuracy or CER.
- The MSA word list is a starting list of 31 common words; extend it when the error analysis finds others.
