#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ ! -x dist/Mellow.app/Contents/MacOS/Mellow ]]; then ./Build.command --check; fi
xcrun swift test
out="$PWD/Checks/$(sw_vers -productVersion)-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$out"
say -v Samantha -o "$out/sample.aiff" "Please move the design meeting to three tomorrow afternoon." || say -o "$out/sample.aiff" "Please move the design meeting to three tomorrow afternoon."
echo "即將擷取畫面，驗證或下載 Nano（530 MB），並測試冷啟動和第二次轉錄。"
dist/Mellow.app/Contents/MacOS/Mellow --check "$out" 2>&1 | tee "$out/report.txt"
if [[ "${1:-}" != --vm ]]; then open "$out"; fi
