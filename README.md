# Casper

Voice dictation for this Mac. Hold **Fn**, talk, let go: tidy text lands in whatever app you're in.
Speech and polish both run on the Mac with Apple's built-in models. No account, API key or network.

| Key | What it does |
|---|---|
| Hold Fn | Talk. Release to polish and insert |
| Fn Fn | Hands-free. Tap Fn once to finish |
| Fn, then Shift | Open the review card before inserting |
| Esc | Cancel (the focused app never sees it) |

End with "press enter" to send. Start with "slash compact" (or another Claude Code command) to type it.
You can also say "no wait" to correct yourself and "scratch that" to drop the last sentence.

## Build

    make run     # build, sign, launch dist/Casper.app
    make test    # unit tests

`dist/Casper.app/Contents/MacOS/Casper --check file.aiff` runs audio through the real pipeline.
`--rehearse file.aiff` plays it at speaking speed through the whole flow and times it.
`--snapshot dir` renders the interface to images.

## Layout

- `Sources/CasperCore`: key timing, text rules, the guard that rejects bad model output, app detection. Tested.
- `Sources/Casper`: the app. Hotkey, Recorder, Polisher, Inserter, overlay and settings.
- `docs/DESIGN.md`: decisions and open guesses.
