#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "${MELLOW_BUILT:-0}" != 1 ]]; then bash Build.command --check; fi
MELLOW_CORE_TESTS=1 xcrun swift test -c release --scratch-path .build/core-tests
out="$PWD/Checks/$(sw_vers -productVersion)-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$out"
say -v Samantha -o "$out/sample.aiff" "Please move the design meeting to three tomorrow afternoon." || say -o "$out/sample.aiff" "Please move the design meeting to three tomorrow afternoon."
# A fixed recording makes both systems comparable even when say has no Mandarin voice.
clip=cmn_hans_cn-1759__row_000709.wav
base=https://huggingface.co/csukuangfj/sherpa-onnx-cohere-transcribe-2.0-nano-int8/resolve/e8087fbfca7657daa7b26e19b91f4c4ce4f366ac/test_wavs
curl -fsSL --retry 3 --max-time 90 "$base/$clip" -o "$out/mandarin.wav"
echo "ca730da966181d835e944d0bff60492a44ef476acb65445f1e4fa4baa21b5399  $out/mandarin.wav" | shasum -a 256 -c -
echo "即將擷取畫面，驗證或下載 Nano（530 MB），並測試冷啟動和第二次轉錄。"
/usr/bin/time -l dist/Mellow.app/Contents/MacOS/Mellow --check "$out" 2>&1 | tee "$out/report.txt"
dist/Mellow.app/Contents/MacOS/Mellow --check-idle 2>&1 | tee -a "$out/report.txt"
if [[ "${1:-}" != --vm ]]; then open "$out"; fi
