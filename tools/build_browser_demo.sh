#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
moon check cmd/browser_demo --target js --deny-warn --frozen -j 1
moon build cmd/browser_demo --target js --release --deny-warn --frozen -j 1
cp _build/js/release/build/cmd/browser_demo/browser_demo.js web/engine.mjs
python3 tools/browser_examples.py
node tools/test_browser_demo.mjs
node tools/test_browser_examples.mjs
node tools/test_browser_launch.mjs
node tools/test_browser_worker_lifecycle.mjs
node --check web/app.mjs
node --check web/worker.mjs
