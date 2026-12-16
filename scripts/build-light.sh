#!/bin/sh
# Builds the lightweight Markdown editor: the same editor as Sable Markdown Writer, without the writing desk,
# Fiction Projects, or story tools. Output: build/Sable Lightweight.app.
set -eu
cd "$(dirname "$0")/.."
SABLE_LIGHT=1 exec sh scripts/build-app.sh
