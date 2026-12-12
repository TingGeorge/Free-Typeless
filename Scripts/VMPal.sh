#!/bin/bash
# Run against two signed-in test Macs. Copy only this project's sources, not .build, models or local settings.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# != 2 ]]; then echo '用法：bash Scripts/VMPal.sh "macOS 26 VM 名稱" "macOS 27 VM 名稱"'; exit 2; fi
if command -v vmpal >/dev/null; then
  cli=(vmpal)
else
  cli=("/Applications/VMPal.app/Contents/Helpers/VMPalMachine.app/Contents/MacOS/VMPalMachine" --cli)
fi
out="$PWD/Checks/VMPal-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$out"
archive="$out/source.zip"
/usr/bin/zip -qr "$archive" Package.swift Sources Resources Scripts Tests Build.command Verify.command
verify_guest() (
  set -e
  vm="$1"
  expected="$2"
  version="$("${cli[@]}" exec "$vm" -- /usr/bin/sw_vers -productVersion | tr -d '\r' | tail -1)"
  if [[ "${version%%.*}" != "$expected" ]]; then
    echo "$vm 的系統版本是 $version，預期為 $expected。"
    exit 1
  fi
  work="$("${cli[@]}" exec "$vm" -- /usr/bin/mktemp -d /tmp/Mellow.XXXXXXXX | tr -d '\r' | tail -1)"
  [[ "$work" =~ ^/tmp/Mellow\.[[:alnum:]]+$ ]] || exit 1
  "${cli[@]}" cp "$archive" "$vm:$work/source.zip"
  result=0
  "${cli[@]}" exec "$vm" -- /bin/bash -c '
    set -euo pipefail
    cd "$1"
    mkdir Checks
    /usr/bin/ditto -x -k source.zip .
    bash Verify.command --vm 2>&1 | tee Checks/verify.log
  ' mellow "$work" || result=$?
  "${cli[@]}" cp "$vm:$work/Checks" "$out/$expected"
  echo "$vm 測試目錄保留在 $work"
  exit "$result"
)
failed=0
for major in 26 27; do
  set +e
  verify_guest "$1" "$major"
  result=$?
  set -e
  if [[ $result != 0 ]]; then echo "macOS $major 未通過或無法執行"; failed=1; fi
  shift
done
echo "報告目錄：$out"
exit "$failed"
