# Casper design

Look and flow come from the web prototype. Priorities come from the Wispr Flow teardown.

## Decisions

- **Blue and black everywhere**, light and dark mode alike. Josh asked for this in place of the prototype's ice blue, ink and pink.
- **Polish and paste happen automatically on release.** Josh asked for no review step; Shift still opens it on demand.
- **Native Swift, macOS 27, no dependencies.** SpeechAnalyzer transcribes, Foundation Models polishes.
- **Two recognisers run at once.** DictationTranscriber updates the screen about every 0.25s. SpeechTranscriber
  is better but only updates every 4s, so it writes the final text. Its fast mode manages 1s.
- **The model runs only when it helps.** Natural tone with no leftover filler skips it. Otherwise finished
  sentences are polished at each pause, while you are still talking.
- **Release to paste, measured with `--rehearse`:** 0.15 to 0.25s in Natural, about 1.1s when the model is needed,
  1 to 2s in the rewording tones.
- **The model is never trusted.** It sometimes answers a dictated question instead of tidying it.
  `PolishGuard` rejects such output and falls back to rule-based cleanup.
- **Insert by paste, then restore the clipboard.** Terminals and Claude Code treat a paste as one block.
- **Return is pressed for you only in agents** (Josh asked for this): the Claude and OpenAI desktop apps, and terminals whose
  tab title shows a running agent. A bare shell never gets it, since Return would run your words. "Press enter" works anywhere. In terminals, prompts are kept on one line and backticks are removed.
- **Esc is swallowed while Casper is active**, because in Claude Code it would interrupt the agent.
- **Reads the app's name, window title and project folder**, never the text on screen. File, type and function names from
  the folder stay in memory, and Desktop, Documents, Downloads and Library are skipped. Settings can turn this off.
- **Talk to edit works only on the last paste**, within 90 seconds, in the same app, if you haven't typed or clicked since.
  It backspaces and pastes again, because undo doesn't work in terminals. Sent prompts can't be edited.
- **Recent dictations live in memory only** and vanish on quit.

## Guesses to confirm

1. Nothing shows when idle except the menu bar ghost.
2. The pill sits at the bottom centre and can be dragged. The teardown suggested following the cursor.
3. After inserting, struck-through words show for 2.6 seconds.

## Known limits

- English (US) only.
- Very long dictations may exceed the on-device model and get basic cleanup.
- Fn on third-party keyboards often never reaches macOS.
