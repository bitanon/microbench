#!/usr/bin/env bash
# Runs the public-API integration test on the VM, and on the web through
# node when node is installed: dart2js output expects the browser's `self`,
# so the web run prepends a one-line shim that node does not have.
set -e
cd "$(dirname "$0")/.."

(cd test_integration && dart pub get)

echo '== VM =='
(cd test_integration && dart run main.dart)

if ! command -v node >/dev/null 2>&1; then
  echo '== Web: SKIPPED (node is not installed) =='
  exit 0
fi
echo '== Web (dart2js on node) =='
mkdir -p test_integration/build/web
dart compile js -O2 test_integration/main.dart -o test_integration/build/web/main.js
printf 'globalThis.self = globalThis;\n' > test_integration/build/web/prelude.js
cat test_integration/build/web/prelude.js test_integration/build/web/main.js \
  > test_integration/build/web/main.node.js
node test_integration/build/web/main.node.js
