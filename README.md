<p align="center"><img src="docs/screens/casper-listening.png" width="560" alt="Casper listening, with live text above the pill"></p>

# Casper

Voice dictation for the Mac. Hold **Fn**, talk, let go: tidy text lands in the app you're using.

It hears you, cleans up what you said and pastes it, all on your Mac with Apple's built-in models.
There is no account, no API key and no usage limit, and it works offline.

## What it does

- **Live text** next to your text cursor while you talk.
- **Automatic polish.** Drops ums and false starts, fixes punctuation, and shows what it changed.
- **Made for coding agents.** Presses Return for you in Claude Code and similar tools, types slash commands, and
  spells the file, type and function names in your project correctly.
- **Talk to edit.** Say "make that shorter" or "change Tuesday to Friday" right after a paste.
- **History and prompts.** Search everything you've dictated, and turn any of it into a reusable prompt with blanks.
- **Sounds** for start, hands-free, stop, pasted, cancel and error, so you don't have to watch the screen.

| History | Reusable prompts |
|---|---|
| ![History window](docs/screens/casper-history.png) | ![Prompt with blanks to fill in](docs/screens/casper-prompt.png) |

## Install

You need macOS 27, Xcode 27 and, for polishing, a Mac with Apple Intelligence turned on. Without it Casper still
works, with simpler rule-based cleanup.

```bash
make run
```

This builds, signs and opens `dist/Casper.app`. Then:

1. Allow **Microphone**, so Casper can hear you.
2. Allow **Accessibility**, so it can notice Fn and paste. If Fn still does nothing, Settings will ask for
   **Input Monitoring** too.
3. In System Settings, Keyboard, set "Press 🌐 key to" to **Do Nothing**, or macOS will react to Fn as well.
4. To have it always ready, turn on **Open Casper at login** in Casper's Settings.

The first launch may download Apple's speech model. The app runs from `dist/`, so don't delete that folder.
An Apple Development certificate keeps your permissions across rebuilds. Without one, macOS may ask again each time.

## Use it

| Key | What it does |
|---|---|
| Hold Fn | Talk. Let go to polish and paste |
| Fn Fn | Hands-free. Tap Fn once to finish |
| Fn, then Shift | Check and adjust the text before it goes in |
| Esc | Cancel. The app you're in doesn't see it |

| Say | What happens |
|---|---|
| "no wait" | Swaps what you just said for what comes next |
| "scratch that" | Drops the last sentence |
| "press enter" (at the end) | Sends the message, in any app |
| "slash compact" (at the start) | Types `/compact`. Works with other common Claude Code commands |
| "make that shorter", "more formal", "turn that into a list" | Rewrites the last paste |
| "delete the last sentence", "change Tuesday to Friday", "undo that", "use my exact words" | Edits the last paste |

**Automatic Return** happens in the Claude and OpenAI desktop apps, and in terminals whose tab title shows a running
agent. It never happens in a plain shell, where Return would run your words. You can turn it off in Settings.

**Talk to edit** works for 90 seconds after a paste, in the same app, if you haven't typed or clicked since.
Text that has already been sent can't be edited.

**History and prompts** are in the menu bar ghost. "Make a prompt" turns a dictation into a template such as
`Look at [file] and fix anything that could crash`. Casper asks for the blanks, then puts it in the app you came from.

**Settings** also has the tone, sound volume, and a list of words Casper should always get right.

## Privacy

- Casper has no network code. Speech and polish both run on this Mac.
- History is one file that only your user account can read: `~/Library/Application Support/Casper/history.json`.
  Backups such as Time Machine may include it. You can clear it or turn it off, and nothing is saved while a password
  field is active.
- Casper reads the front app's name, window title, project folder and cursor position. It never reads the text on screen.
- Dictated text passes through the clipboard for this Mac only, then your old clipboard is put back.
- Text you dictate into an online app goes wherever that app sends it.

## Develop

| Command | What it does |
|---|---|
| `make build` | Build and sign `dist/Casper.app` |
| `make run` | Build, then restart Casper |
| `make test` | Unit tests |
| `make clean` | Delete build output, including the app |

`dist/Casper.app/Contents/MacOS/Casper` also takes these flags:

| Flag | What it does |
|---|---|
| `--rehearse file.aiff` | Plays a recording through the whole flow at speaking speed and times it. Pastes nothing |
| `--check file.aiff` | Transcribes and polishes a recording |
| `--edit-check`, `--prompt-check` | Tries spoken edits and prompt making on the real model |
| `--paste-check` | Pastes, erases and presses Return in its own small window |
| `--snapshot dir` | Renders the interface to images |
| `--login [on\|off]` | Shows or changes opening at login |

```
Sources/CasperCore/   Pure logic, unit tested: key timing, text rules, spoken edits, project names,
                      history, pill placement, and the guard that rejects bad model output
Sources/Casper/       The app: hotkey, recorder, polisher, paste, pill, history and settings windows
Tests/                Unit tests for CasperCore
Resources/            Info.plist, icon and sounds
scripts/              Generate the icon and the sounds
docs/DESIGN.md        Why it works the way it does, and open guesses
```

## Limits

- English (US) only.
- Style edits like "make that shorter" take 1 to 3 seconds and sometimes decline.
- Very long dictations may get basic cleanup instead of the model.
- Fn on third-party keyboards often never reaches macOS.
- If another dictation app also uses Fn, you'll get your text twice. Settings warns you about Meta's Muse.
