# Trivia Night

A trivia game for macOS that reads cards aloud, plays music during the countdown, and speaks the answer.

Run `./build.sh` once to create **Trivia Night.app** (needs macOS 14 or later and Apple's Command Line Tools: `xcode-select --install`). Then open the app, pick a deck and press Return. It works without internet.

## Decks

Plain text files (`.txt`, `.tsv` or `.csv`), one card per line, front and back separated by a semicolon or a tab:

    What is the capital of Australia?;Canberra

- Drag a file onto the start screen, or click **Add Deck…**.
- Anki "Notes in Plain Text" exports work. The first two fields are used as question and answer.
- Lines starting with `#` are ignored.
- If a question itself contains a semicolon, use tabs in that file or put the question in "double quotes".

## Changing the app

`./build.sh` rebuilds it (needs Apple's Command Line Tools). `./test.sh <empty folder>` runs the checks silently.
