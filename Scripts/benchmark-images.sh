#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p Reports
report="Reports/images-$(date +%Y%m%d-%H%M%S).txt"
# Compile separately; report codec execution, not Swift compiler runtime.
bin=$(mktemp -d)
trap 'rm -rf "$bin"' EXIT
swiftc -O Scripts/image-benchmark.swift -o "$bin/image-benchmark"
{ date; uname -a; "$bin/image-benchmark" "$@"; } 2>&1 | tee "$report"
echo "Report: $report"
