# Who needs Harfi: the evidence

Who faces the problem Harfi solves, and how often it matters. Three kinds of evidence: published studies, the
messages the project collected, and (to be filled in by the team) a short survey and a timed run of today's workflow.

## Published evidence

| Source | What was measured | Finding |
|---|---|---|
| [Halawi, Messarra & Bou Nader (2021)](http://dx.doi.org/10.22453/LSJ-022.1.127-147), *Arabic and Latin keyboard choice in Lebanese students' discussions on WhatsApp*, Lebanese Science Journal 22(1), 127–147 | 227,059 WhatsApp messages by 1,112 students in 33 groups at 7 Lebanese universities | Arabic is "widely typed in Arabizi using a Latin keyboard". At AUB, LAU, USJ and LIU, 94–99.9% of messages were typed on the Latin keyboard only (AUB 99.89%, LAU 99.85%, USJ 98.88%, LIU 94.15%); 99.81% of students at high-tuition universities used only the Latin keyboard. Across all groups, 107,001 of 204,994 messages (52%) were Latin keyboard only. The Arabic keyboard is used more at the Lebanese University, where courses are taught in Arabic (Latin only: 40%) |
| Bou Tanios (2016), as cited by Halawi et al. (2021) | Reasons for writing Arabizi | Habit, the norms of online chat, and unfamiliarity with the Arabic keyboard |
| [Tobaili (2016)](https://aclanthology.org/P16-3008.pdf), *Arabizi Identification in Twitter Data*, ACL Student Research Workshop, pp. 51–57 | 60,364 public tweets from Lebanon | 47% Arabic script, 53% not; Arabizi was 9.3% of a 5,000-tweet sample of the non-Arabic ones, and "the total Arabizi usage is 4.9% for Lebanon" (Tables 4–5). The author notes this is lower than earlier findings in mobile messaging; Halawi et al. read it as users keeping Arabizi out of public, more formal posts |

**What this says about Harfi's users.** Lebanese students, especially at universities taught in English or French,
type their own language almost entirely in Latin letters, mostly out of habit and unfamiliarity with the Arabic
keyboard. Arabizi is the norm in private chat and much rarer in public or formal writing (4.9% of public tweets).
That gap is Harfi's problem: the same people who chat in Arabizi need Arabic script when the reader or the setting
calls for it, and they do not type it fluently.

## The project's own records

- 14,352 real messages by friends and family (two batches), 1,687 of the developer's own chats, and 1,642 real chat
  messages by writers never seen in training (`docs/DATA.md`, `docs/EVAL.md`): all typed in Arabizi, mixing English
  and French words in 6–7% of words.
- Messages average 6.4 words (own chats) to 12.1 words (others dev): whole messages, not single words, which is why a
  word-by-word tool gets joins and short words wrong (README, `la mohammad`).

## Survey (to fill in: Moustafa)

Ask 10–15 people who text in Arabizi; keep the answers anonymous (no names, no messages). Record the count for each
answer.

| Question | Answers |
|---|---|
| 1. When you text in Lebanese, which do you usually type? | Arabizi / Arabic letters / both |
| 2. How often do you need to send something in Arabic script (to older relatives, at work, an official message, a post)? | Daily / weekly / monthly / rarely / never |
| 3. When you need Arabic script, what do you do? | Arabic keyboard / a website such as Yamli / ChatGPT or similar / ask someone / avoid it / other |
| 4. How fast are you on the Arabic keyboard compared with Arabizi? | Much slower / slower / the same / faster |
| 5. Would you send a message converted for you if you could read it before sending? | Yes / only after checking / no |
| 6. Would you mind if what you type went to an online service to be converted? | Yes / no / depends |

**Results, 30 Nov 2026:** 15 people who text in Lebanese, reached by Moustafa over WhatsApp (his contacts: not a
random sample; not counting Moustafa or Mohammad), answering before seeing Harfi.

| Question | Answers |
|---|---|
| 1. Usually type | Arabizi 4, Arabic letters 3, both 8 |
| 2. Need Arabic script | daily 2, weekly 3, monthly 4, rarely 4, never 2 (9 at least monthly) |
| 3. When they need it | Arabic keyboard 9, a site such as Yamli 0, ChatGPT or similar 1, avoid it or send Arabizi anyway 5 |
| 4. Speed on the Arabic keyboard | much slower 2, slower 8, about the same 5, faster 0 |
| 5. Would use a converter they read before sending | yes 4, only after checking 6, no 5 |
| 6. Mind text going to an online service | yes 2, no 4, depends 9 |

What it says, including what goes against the project's assumptions:

- **Today's workflow is mostly the Arabic keyboard, not Yamli.** Nobody uses a transliteration site; 9 of 15 switch to
  the Arabic keyboard, and 10 of 15 are slower on it than in Arabizi; 5 of 15 avoid Arabic script or send Arabizi
  anyway. The timed comparison above (Yamli) measures a tool few people use; the common cost is a slower keyboard, or
  not writing Arabic at all.
- **The need is real but not everyone's.** 9 of 15 need Arabic script at least monthly. Of those 9, 3 would use a
  converter, 3 only after checking its output, and 3 would not.
- **Privacy matters.** 11 of 15 would mind, or it depends, if what they type went to an online service, which is why
  Harfi runs on the computer.
- **Limits.** 15 people from one person's contacts, self-reported; it shows who the users are and what they do now, not
  how many Lebanese people would use Harfi.

## Today's workflow, timed (to fill in: Moustafa)

Take 3 real messages of different lengths (one short, one medium, one long, with an English word and a number). For
each, time two ways, from the moment the Arabizi is typed until the Arabic is in the chat box ready to send:

1. **Today:** copy, open Yamli in a browser, paste, accept or fix each word, copy, go back, paste.
2. **Harfi:** press Enter, read, fix a word with ↑ if needed.

**Done 30 Nov 2026 by Moustafa**, on three messages from the public dev set (so the references are known), timed with a
stopwatch from "typed" to "ready to send", Yamli first for each message. The final texts were scored against the
`testset-v1.3` references (`metrics.score_sentence`).

| Message (words) | Today: seconds | Today: app switches | Today: words right | Harfi: seconds | Harfi: words right |
|---|---|---|---|---|---|
| `eh sa7, bas mnee7 n3rf` (5) | 14 | 2 | 4 of 5 | 4 | 5 of 5 |
| `el payslip tb3 hal shhr na2es 50$ w el mo7eseb 3emel 7alo msh sheyfne` (11) | 23 | 2 | 5 of 11 | 10 | 10 of 11 |
| `el shaleh bleyle 250$, eza mn2ssma 3a 6 bttl3 mne7a` (9) | 18 | 2 | 3 of 9 | 7 | 6 of 9 |
| **Total** | **55** | **6** | **12 of 25 (48%)** | **21** | **21 of 25 (84%)** |

Today's way took 2.6 times as long, switched apps twice per message, sent each message to Yamli's server, and got
half the words wrong: Yamli converts word by word, so it turned the English word into Arabic letters (`payslip` →
البيسلب), kept `hal shhr` as two words with the wrong meaning (هل شهر, "is month?" for "this month") and misread
the chalet (الشلح). Harfi kept the English word and the
amounts and got most words right; its misses were the rare word `shaleh` (chalet) and `bleyle` (per night).

**Limits.** Three messages, one person, who wrote these messages and built Harfi; Yamli was done first for each, so
the second pass (Harfi) had the advantage of knowing the message, and in neither way were the remaining wrong words
fixed, so the times are "to a draft ready to check", not to a finished message. A matched completion test (typing,
switching, converting, reading and fixing until the message is right, the order of the two ways alternated, failures
counted) is still to do, and should compare with the Arabic keyboard, which the survey shows is what people use. On
accuracy alone, the larger comparison has Yamli at 0.432 of words right on 30 messages against Harfi's 0.877 on the
same 30 (`docs/EVAL.md`, "Harfi against other tools").

Note that today's way sends each message to Yamli's server; Harfi's does not.
