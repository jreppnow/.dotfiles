#!/bin/sh
# Runs all tests, or the one file given as argument.
cd "$(dirname "$0")/.." || exit 1
exec nvim --headless --clean -u tests/minimal_init.lua \
  -c "PlenaryBustedDirectory ${1:-tests/} { minimal_init = 'tests/minimal_init.lua', timeout = 60000 }"
