#!/bin/bash
# shelf.py safety (review A6-A10): a broken newest backup, unknown flags on
# used, a bare name on reshelfed --star, a file at the clone path, and a Yard
# Sale repo on used. Temp home, fake git and gh, no network.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
out="${TEST_BUILD_DIR:-$(mktemp -d -t reshelf-tests)}/ShelfScriptSafety"
mkdir -p "$out"
python3 -I "$here/test_safety.py" "$here/../../extras/reshelf-skill/scripts/shelf.py" "$out"
