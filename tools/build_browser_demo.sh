#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
moon check cmd/browser_demo --target js --deny-warn --frozen -j 1
moon build cmd/browser_demo --target js --release --deny-warn --frozen -j 1
cp _build/js/release/build/cmd/browser_demo/browser_demo.js web/engine.mjs
# Keep the standalone package graph separate from the JSONPath build.
moon build cmd/iregexp_demo --target js --target-dir _build/iregexp-web --release --deny-warn --frozen -j 1
cp _build/iregexp-web/js/release/build/cmd/iregexp_demo/iregexp_demo.js web/iregexp-engine.mjs
python3 tools/browser_examples.py
node tools/test_browser_demo.mjs
node tools/test_browser_examples.mjs
node tools/test_browser_recipes.mjs
node tools/test_browser_launch.mjs
node tools/test_browser_worker_lifecycle.mjs
node --check web/app.mjs
node --check web/worker.mjs
node --check web/iregexp-worker.mjs
node tools/test_browser_iregexp.mjs
