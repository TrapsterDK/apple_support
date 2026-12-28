#!/bin/bash

set -euo pipefail

exec > "$1"

cd "${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}"

echo 'module "crosstool" [system] {'

find . -type f \( -name "*.h" -o -name "*.def" -o -path "*/c++/*" \) \
  | LANG=C sort -u | while read -r header; do
    echo "  textual header \"${header}\""
  done

echo "}"
