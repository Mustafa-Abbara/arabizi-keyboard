# Spike: a personal adapter trained from the user's corrections (11 Nov 2026)

**Question.** Would a small LoRA adapter, trained on the user's own corrections on their computer and loaded on top of
the shipped v3 model, be worth building? Three things were measured: accuracy against learned habits (ADR 0033),
training time on a laptop, and whether llama.cpp loads such an adapter on the shipped file.

**Answer: not now.** The adapter loads and runs, but in this test it did not make conversions measurably better, and
training on the processor takes about half an hour per run. [Recommendation] Park it; see "What would change this".

## Method

- Machine: the Windows laptop (i7-10870H, 16 GB, RTX 3070 Laptop 8 GB). Scratch code and files in `build/spike-lora/`
  (not committed).
- Weights: the shipped `arabizi-llama3.2-1b-v3-Q4_K_M.gguf`, turned back into float weights (20 s), since that file is
  all a user's computer has. Prompt as saved by the training run, two BOS tokens.
- Data: **dev sets only** (frozen dev 104 rows, others dev 200 rows); the test sets were not read. Each set was
  shuffled (seed 2026) and split in halves: **A** (152 rows) stands for the user's history, **B** (152 rows, about
  1,450 words) for what they type next.
- Simulated corrections: the words v3 gets wrong in A, in sentences whose words line up one to one with the typed
  ones: **54** (typed word, right Arabic word) pairs.
- Adapters (rank 8, alpha 16, all linear layers, 3 epochs, lr 1e-4, batch 8), each mixed with three times as many rows
  from `train-hand.jsonl` so the model does not forget:
  - **words**: the 54 corrections as one-word examples (what Harfi stores today);
  - **sentences**: A's 152 full sentences (an upper bound: Harfi does not store sentences).
- Habits baseline: the typed word replaced by its corrected spelling after one fix (ADR 0033 asks for three fixes on
  two days; no word reached two fixes here).
- One run per system; no confidence intervals.

## Results

Word accuracy on B (PyTorch, float weights, greedy):

| System | Word accuracy | Sentences better / worse than v3 |
|---|---|---|
| v3 | 0.810 | n/a |
| v3 + habits after one fix | 0.806 | 1 / 6 |
| v3 + words adapter | 0.814 | 21 / 15 |
| v3 + sentences adapter | 0.808 | 24 / 29 |
| v3 + words adapter + habits after one fix | 0.809 | 21 / 20 |

- The differences are within noise: 0.4 points is about 6 words. Each adapter changes about 40 of the 152 sentences
  and breaks about as many as it fixes.
- Only **9 of the 54** corrected words are typed again in B, so there is little for any personal learning to gain in
  this data. Applying a habit after a single fix did harm (1 sentence better, 6 worse), which supports ADR 0033's
  stricter rule.

Training time (words adapter: 216 examples, 81 steps):

| Where | Time |
|---|---|
| RTX 3070, base in bf16 | 78 s (0.96 s per step) |
| Processor only, float32 | 22 s per step measured over 4 steps, so about **30 minutes** for the run |

With the base in float32 the 8 GB card filled up and training crawled; bf16 is needed there.

llama.cpp (the shipped commit, `llama-server`, processor only, first 80 rows of B):

| | Word accuracy | Same answer as PyTorch | p50 / p95 |
|---|---|---|---|
| Shipped model | 0.822 | 67 of 80 | 899 / 1,755 ms |
| Shipped model + words adapter (`--lora`, 11 MB GGUF) | 0.813 | 64 of 80 | 943 / 1,902 ms |

- The adapter converts with llama.cpp's `convert_lora_to_gguf.py` and loads on the quantized file. It makes
  conversion about 5% slower.
- These are also the first speed numbers for the model on Windows (the server, not Harfi's engine).

## What it would cost to ship

- A trainer without Python: this spike needed PyTorch (2.5 GB download). llama.cpp can load an adapter but has no
  LoRA trainer.
- About 30 minutes of full processor load per run on a laptop without a graphics card.
- Float weights (5 GB as float32, 2.5 GB as 16-bit) while training.

## Limits of this test

- A and B mix several writers (the others set is friends and family; 52 rows of each half are one writer), so it is a
  weak stand-in for one person's typing over weeks.
- 54 corrections, one seed, one set of training settings; nothing was tuned.

## What would change this

- Real correction records from one person over several weeks, with later typing held out: the test this spike could
  only imitate.
- Evidence that people re-type the words they correct much more often than 9 in 54.
