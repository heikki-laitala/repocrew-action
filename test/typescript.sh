#!/usr/bin/env bash
# Exercise the installed binary with a real compiler and no paid calls.
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
mkdir project
cd project
git init -q
git config user.name RepoCrew
git config user.email test@example.com
echo '{"name":"example","version":"1.0.0","scripts":{"test":"node --test test.js","build":"tsc"},"devDependencies":{"typescript":"5.9.3"}}' >package.json
echo '{"compilerOptions":{"strict":true,"outDir":"dist"}}' >tsconfig.json
echo 'export const count: number = 1' >index.ts
echo 'require("node:assert").equal(1+1, 2)' >test.js
npm install --package-lock-only --ignore-scripts --no-audit
git add .
git commit -qm fixture
export GITHUB_OUTPUT="$tmp/outputs" GITHUB_STEP_SUMMARY="$tmp/summary"
repocrew detect . | docker build --iidfile "$tmp/image" -f - .
WORKER_IMAGE=$(cat "$tmp/image")
WORKER_CHECK=$(sed -n 's/^check=//p' "$GITHUB_OUTPUT")
export WORKER_IMAGE WORKER_CHECK
repocrew preflight
echo "export const count: number = 'oops'" >index.ts
git commit -qam broken
if DEBUG_CHECKS=true repocrew verify-tree; then exit 1; fi
grep -q 'TS2322 at' "$tmp/summary"
