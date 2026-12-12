#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "${MELLOW_BUILT:-0}" != 1 ]]; then bash Build.command --check; fi
xcrun swift test -c release
out="$PWD/Checks/$(sw_vers -productVersion)-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$out"
say -v Samantha -o "$out/sample.aiff" "Please move the design meeting to three tomorrow afternoon." || say -o "$out/sample.aiff" "Please move the design meeting to three tomorrow afternoon."
say -v Mei-Jia -o "$out/mandarin.aiff" "明天的會議改到下午三點，請大家準時參加。" || say -v Tingting -o "$out/mandarin.aiff" "明天的会议改到下午三点，请大家准时参加。"
echo "即將擷取畫面，驗證或下載 Nano（530 MB），並測試冷啟動和第二次轉錄。"
dist/Mellow.app/Contents/MacOS/Mellow --check "$out" 2>&1 | tee "$out/report.txt"
if [[ "${1:-}" != --vm ]]; then open "$out"; fi
