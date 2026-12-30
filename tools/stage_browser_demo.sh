#!/usr/bin/env bash
# Stage only the public static files and required license notices.
set -euo pipefail
cd "$(dirname "$0")/.."
[ "$#" -eq 1 ] || { echo 'Usage: stage_browser_demo.sh NEW_OUTPUT_DIRECTORY' >&2; exit 2; }
output="$1"
core_dir="${MOONBIT_CORE_DIR:-${MOON_HOME:-$HOME/.moon}/lib/core}"
pages=(
  web/index.html web/style.css web/app.mjs web/recipes.mjs web/worker.mjs web/evaluate.mjs web/samples.mjs web/engine.mjs
  web/iregexp.html web/iregexp.css web/iregexp.mjs web/iregexp-worker.mjs web/iregexp-engine.mjs
)
for p in "${pages[@]}" LICENSE NOTICE third_party/unicode/LICENSE.txt third_party/jsonpath-cts/LICENSE third_party/jsonpath-cts/NOTICE "$core_dir/LICENSE" "$core_dir/NOTICE"; do
  test -f "$p" || { echo "Missing required file: $p" >&2; exit 1; }
done
mkdir "$output"
mkdir -p "$output/third_party/unicode" "$output/third_party/jsonpath-cts" "$output/third_party/moonbit-core"
cp LICENSE NOTICE "$output/"
cp third_party/unicode/LICENSE.txt "$output/third_party/unicode/"
cp third_party/jsonpath-cts/LICENSE third_party/jsonpath-cts/NOTICE "$output/third_party/jsonpath-cts/"
cp "$core_dir/LICENSE" "$core_dir/NOTICE" "$output/third_party/moonbit-core/"
printf '\nThe compiled browser example embeds MoonBit core library code. See third_party/moonbit-core/LICENSE and NOTICE.\n' >> "$output/NOTICE"
python3 tools/offline_demo.py "$output"
