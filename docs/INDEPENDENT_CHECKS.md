# Independent checks

Two checks that only someone who did not build Harfi can make: rerunning the main result from scratch, which shows
the instructions work for a stranger, and judging Harfi's answers on fresh messages without seeing the reference,
which checks the automatic scoring against a person's reading. Each takes
one to two hours. Results go in `docs/EVAL.md` under the reviewer's name.

## 1. Rerun the main result from a fresh clone (about 2 hours, mostly downloads)

You need a laptop with Windows or a Mac (Apple silicon), `git`, [uv](https://docs.astral.sh/uv/), Swift 6, and a
connection for an 808 MB download. You do not need to read Arabic.

1. Follow [REVIEWER.md](../REVIEWER.md), "Reproduce the main result", steps 1 to 5, exactly as written, in a new
   folder. On Windows use a short folder such as `C:\src`. Do not ask the developer for help unless you are stuck;
   if you are, write down where.
2. Run the failure case: "One message at a time, with its trace" in the same page (the 300 ms deadline).
3. Fill in this table and send it back (a photo or text is fine):

| What | Expected | What you got |
|---|---|---|
| Your machine (model, processor, memory, system) | | |
| Step 1: rules on dev, word accuracy | 0.770 | |
| Step 2: model download, SHA-256 matched? | yes | |
| Step 4: the model on dev, word accuracy | 0.886 (lower if your computer is slow; see Tolerance) | |
| Step 5: `evalrun ops`, model answer kept | about 99–100% | |
| Failure case: outcome | `fallbackTimeout`, and the rules' text | |
| Anything in the instructions that was missing, wrong or unclear | | |
| Time taken, start to finish | | |

## 2. Judge 100 answers on fresh messages (about 1 hour)

You need to read Lebanese Arabic. The developer gives you `sheet.csv`: 100 real chat messages chosen at random, each
with what was typed and Harfi's Arabic. There is no reference answer: judge each one as a reader would.

For each line, write in the **verdict** column:

- **1**: right as it stands. You would send it.
- **2**: right, but a word is spelled another valid way (for example ة or ه at the end, a long vowel written or not).
  The meaning is the same.
- **3**: wrong. Write the wrong words in the next column. A wrong word changes what is said, or is not a word.

Judge the Arabic only against what was typed: English words kept in Latin letters are right if they were typed in
Latin. Do not look anything up and do not ask the developer about a line; if unsure, add a note.

**Afterwards** (the developer): `uv run --project eval python -m arabizi_eval.independent_check score sheet.csv
key.json` compares the verdicts with the automatic scoring of the same 100 messages (exact match against the
reference): how often the judge and the scoring agree, Cohen's kappa, and the lines where they differ, which are
either reference faults or the judge's disagreement with the spelling guide. The sheet and its key are kept in
`eval/results/private/` (not committed: the messages are real chats).
