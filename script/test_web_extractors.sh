#!/usr/bin/env bash
# Runs the Grok and Jimeng page extractors against their fixtures without
# Xcode: only Node 18 or later is needed. script/test.sh runs the same cases
# in a real WebKit page and stays the full test.
#
# The first run downloads jsdom, at one fixed version, into a cache outside
# the repository. Nothing is installed into the project or system-wide.
#
#   script/test_web_extractors.sh
set -euo pipefail

readonly REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly JSDOM_VERSION="24.1.3"
readonly CACHE="${AUV_EXTRACTOR_TEST_CACHE:-${TMPDIR:-/tmp}/auv-extractor-tests-jsdom-$JSDOM_VERSION}"

command -v node >/dev/null || { echo "Node is not installed (18 or later is needed)." >&2; exit 1; }
node -e 'process.exit(Number(process.versions.node.split(".")[0]) >= 18 ? 0 : 1)' \
    || { echo "Node $(node --version) is too old; 18 or later is needed." >&2; exit 1; }

if [[ ! -f "$CACHE/node_modules/jsdom/package.json" ]]; then
    echo "Downloading jsdom $JSDOM_VERSION (first run only)..."
    mkdir -p "$CACHE"
    npm install --prefix "$CACHE" --no-save --no-audit --no-fund --ignore-scripts --silent \
        "jsdom@$JSDOM_VERSION"
fi

exec node "$REPO_ROOT/script/test_web_extractors.mjs" "$REPO_ROOT" "$CACHE"
