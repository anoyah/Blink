#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p Reports
stamp=$(date +%Y%m%d-%H%M%S)
report="Reports/core-$stamp.txt"
{ date; uname -a; swift --version; /usr/bin/time -l swift test --package-path CorePackage -c release --filter PerformancePolicyTests; } 2>&1 | tee "$report"
echo "Core report: $report (not GUI launch, renderer FPS or actual JPEG decode benchmark)"
