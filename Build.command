#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin || "$(uname -m)" != arm64 ]]; then
    echo "請在 Apple Silicon Mac 原生終端機執行。"; exit 1
fi
if ! xcrun --find swift >/dev/null 2>&1; then
    echo "請先安裝 Apple Command Line Tools（Swift 6.2 或更新），再重新執行。"
    xcode-select --install || true
    exit 1
fi
xcrun swift --version
echo "建置 Mellow，第一次需要從 GitHub 取得 FluidAudio。"
xcrun swift build -c release --product Mellow
bin="$(xcrun swift build -c release --show-bin-path)"
temp="$(mktemp -d "$PWD/.build/assembly.XXXXXX")"
app="$temp/Mellow.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$temp/Mellow.iconset"
cp "$bin/Mellow" "$app/Contents/MacOS/"
xcrun strip -x "$app/Contents/MacOS/Mellow"
cp Resources/Info.plist "$app/Contents/"
xcrun swift Scripts/Icon.swift "$temp/Mellow.iconset"
iconutil -c icns -o "$app/Contents/Resources/Mellow.icns" "$temp/Mellow.iconset"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
mkdir -p dist
if [[ -e dist/Mellow.app ]]; then
    mv dist/Mellow.app "$temp/Previous.app"
fi
mv "$app" dist/Mellow.app
echo "已完成 $PWD/dist/Mellow.app"
if [[ "${1:-}" != --check ]]; then open -R dist/Mellow.app; fi
