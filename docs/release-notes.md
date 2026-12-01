Harfi turns Lebanese Arabizi into Arabic as you type, entirely on your own computer.

**New in 0.5.4** (Mac and Windows)

- **No message is sent before you could read it:** every Enter pressed within 0.3 s of a conversion appearing is held back, so a double tap, or an Enter pressed while a slow conversion runs, no longer sends the Arabic unread. The next Enter sends as before.
- **Typed text cannot take over the model:** chat-template words such as `<|eot_id|>` are read as plain text, and an answer with a number you did not type, or with invisible formatting characters, is never inserted: Harfi repairs it or converts with its rules. A conversion is always one line, since a line break can send in a chat app.
- **English words typed with accents** (`régime`) come back as you typed them instead of sending the message to the rules.
- The keyboard ignores an engine answer meant for another request and converts that message with its rules (a safeguard).

The model is unchanged (v5): if you have it, it is not downloaded again.

**New in 0.5.3** (Mac)

- **The conversion engine no longer stops a minute after it starts:** in 0.5.x the Mac's engine crashed about a minute after each start. Harfi carried on with its rules and started it again, so typing never stopped, but some sentences came out from the less accurate rules and the model was loaded again each time. It now keeps running until 30 minutes without use, as intended.

Nothing changes on Windows but the version number. The model is unchanged (v5): if you have it, it is not downloaded again.

**New in 0.5.2** (Windows)

- **The installer window can always be closed:** closing it, Esc or the Close button now work at every step. While it is installing, it asks first; once the keyboard is on, only the model download is left, and the next install resumes it. It also no longer waits forever if the install ends without saying so.
- **Old models are removed:** once the current model is in place, the files of earlier models (about 800 MB each) are deleted.

Nothing changes on the Mac but the version number. The model is unchanged (v5): if you have it, it is not downloaded again.

**New in 0.5.1**

- **Fixing a space in the ↑ list:** when Harfi writes two words where you meant one (ع سطح for عالسطح, رح شوف for حشوف) or one where you meant two (وانا for و انا), the ↑ list now offers the fix as its last spelling. Choosing it replaces both words, or puts the space back. On real messages, about 1 in 4 of these mistakes could be fixed from the list before, and about half can be now.

The model is unchanged (v5): if you have it, it is not downloaded again.

**New in 0.5.0**

- **A new model (v5) that follows Harfi's spelling:** it writes ا for أ and إ (انا، اذا), ends verb plurals in و (قالو، يعملو), and writes `leh` as ليه and `lesh` as ليش, the same spelling the rules and the ↑ list already use. It is as accurate as v4 on real messages.

The installer downloads the new model (808 MB) once, from the `model-v5` release, and resumes if the connection drops. The details: [docs/EVAL.md](https://github.com/Mustafa-Abbara/arabizi-keyboard/blob/main/docs/EVAL.md#llama-v5-against-v4-19-nov-2026).

**New in 0.4.5** (Mac)

- **No more doubled sentences in browsers:** in Brave, Chrome, Claude and other apps built on Chromium, switching to another app in the middle of a sentence left it there once in Latin, but typing on afterwards wrote it a second time. Harfi now ends the sentence itself as you leave, once. To convert it after coming back, select it and press ⌥Enter. In TextEdit, Notes and other Mac apps the sentence stays underlined across a switch, as before.

**New in 0.4.4** (Windows)

- **Fix a typo while typing:** ← → and a click move inside the sentence you are typing instead of leaving it in Latin; fix a letter and Enter still converts the whole sentence.
- **Switching apps keeps your sentence:** the sentence you were typing stays, and its preview comes back when you return to the app.
- **Long sentences wrap in the preview:** the box above your text grows onto more lines instead of stretching off the screen.
- **No extra icon in the taskbar:** the Harfi icon that 0.4.2 put beside the language letter (ع) is gone; it added nothing there.

**New in 0.4.3** (Mac)

- **The Mac catches up with Windows:** in the ↑ list, pointing at a spelling shows it in your text and the preview, and the model's own guesses join the list a moment after it opens, without moving the spelling you have highlighted. On the 8 GB MacBook Air the guesses take about 0.2 s.
- **Fixing a typo while typing (Mac):** ← → and a click move inside the sentence you are typing, with the cursor line showing, instead of leaving it in Latin; Enter still converts the whole sentence.
- **Steadier boxes (Mac):** the ↑ list stays on one side of the text and keeps its size while you move between words, and the preview and the list go away when you switch to another app.

**New in 0.4.2** (Windows)

- **Pointing at a spelling shows it:** in the ↑ list, the word in your text and in the preview now changes to the spelling under the mouse, as it already did with the arrow keys.
- **Harfi's icon in the taskbar:** while Harfi is your keyboard, its icon shows next to the language at the bottom right. Click it to open the Harfi window. The keyboard list shows the icon too.
- **"Show me how to use it" opens in front:** the Harfi window no longer opens behind the installer, as a flashing button in the taskbar.

**New in 0.4.1**

- **Better fixes in the ↑ list:** when a word comes out wrong, the right one is more often first in the list (55% of the time, up from 50%), because the list's ranking has been retrained on the v4 model's mistakes.
- **On Windows, the model's own guesses join the list:** the list still opens at once; a moment later the model's best guesses for that word re-rank it, without moving the spelling you have highlighted. The right word is then in the list 85% of the time instead of 78%, and you need "Spell it" less often. On the Mac this is built in but stays off until its speed is measured.

The model is unchanged (v4): if you have it, it is not downloaded again. The details: [docs/RANKER_V4.md](https://github.com/Mustafa-Abbara/arabizi-keyboard/blob/main/docs/RANKER_V4.md).

**New in 0.4.0**

- **A more accurate model (v4):** on the project's test messages it gets more words right (86.4% against 83.6%, and 84.8% against 82.6% on messages by other people) and more whole messages right with nothing to fix. It is better at word forms it has rarely seen, at short words whose meaning depends on the sentence, at ط ص ض ظ typed as t s d z, and at leaving English and French words as you typed them.
- **"idek" is converted:** it was kept in Latin as an abbreviation, but in Lebanese it is also إيديك ("your hands").

The installer downloads the new model (808 MB) once, from the `model-v4` release, and resumes if the connection drops. The details: [docs/MODEL_V4.md](https://github.com/Mustafa-Abbara/arabizi-keyboard/blob/main/docs/MODEL_V4.md).

**New in 0.3.2**

- **On the Mac, clicking Allow is all it takes:** the installer now waits for your answer to macOS's prompt and opens Keyboard settings only if Harfi is still off. In 0.3.1 it opened them every time.

**New in 0.3.1**

- **Installing is quicker:** you can type with Harfi within a minute, while its model downloads in the background. Until the model arrives Harfi uses its rules, which are less accurate, and its window shows how far the download has got.
- **No more digging in Settings:** on the Mac, macOS asks you to allow Harfi once (click Allow); on Windows, the installer adds Harfi to your keyboards under Arabic (Lebanon) by itself.
- **One file on Windows:** download `Harfi-Setup.exe` and double-click it. The zip is still there for anyone who prefers it.
- **Updating says so:** running the Mac installer again ends with "Harfi is updated", and on Windows the model parts already downloaded are kept.
- **Fixes:** two apps saving a fix at the same moment now keep both; on the Mac the engine frees its memory after 30 idle minutes as intended, and the preview leaves room for the list of spellings.

The model is unchanged in 0.3.2 (v3): if you have it, it is not downloaded again.

**Mac** (Apple silicon Mac, macOS 14 or later, no admin password):

```bash
curl -fsSL https://raw.githubusercontent.com/Mustafa-Abbara/arabizi-keyboard/main/scripts/install_harfi.sh | bash
```

macOS asks you to allow Harfi once: click Allow, then switch to it with Ctrl+Space. The full guide is [docs/INSTALL.md](https://github.com/Mustafa-Abbara/arabizi-keyboard/blob/main/docs/INSTALL.md).

The installer then downloads the conversion model (808 MB) from the `model-v4` release while you type, and resumes if the connection drops. Built with Llama: the model is a fine-tune of Llama 3.2 1B Instruct, under the Llama 3.2 Community License.

**Windows** (64-bit Windows 10 or 11, preview): download `Harfi-Setup.exe` below and double-click it (Windows may say it does not know the publisher: More info → Run anyway; if it asks for administrator rights, allow it once). It adds Harfi to your keyboards: switch with Win+Space. The full guide is [Apps/HarfiWindows/README.md](https://github.com/Mustafa-Abbara/arabizi-keyboard/blob/main/Apps/HarfiWindows/README.md).
