#!/bin/zsh
# Checks the deck parser, then plays a short silent game. Usage: ./test.sh <empty output folder>
set -e -o pipefail
bin="${0:A:h}/Trivia Night.app/Contents/MacOS/TriviaNight"
"$bin" --test-parser
TRIVIA_TEST_DIR="${1:?give an output folder}" "$bin" | tee "$1/log.txt"
grep -q "done$" "$1/log.txt" && ! grep -q FAIL "$1/log.txt" || { echo "FAIL: the scripted game did not finish"; exit 1; }
echo "All checks passed"
