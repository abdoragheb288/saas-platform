#!/usr/bin/env bash
# Fresh-checkout setup + verification. Run from the repo root.
set -euo pipefail
npm install
node tests/run.mjs 2>&1 | grep -E "test groups passed|SHOULD HAVE|Error" # expect: 17 test groups passed
cd app
# regenerate web icons/favicon (not stored in git) without touching our files
tmp=$(mktemp -d) && flutter create --platforms=web --project-name platform_app "$tmp" >/dev/null
mkdir -p web/icons && cp -n "$tmp"/web/icons/* web/icons/ && cp -n "$tmp"/web/favicon.png web/ && rm -rf "$tmp"
flutter pub get && flutter analyze && flutter test
