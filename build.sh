#!/bin/zsh
set -euo pipefail

project_dir="${0:A:h}"
app_dir="$project_dir/build/HoverFocus.app"
contents_dir="$app_dir/Contents"

mkdir -p "$contents_dir/MacOS"
cp "$project_dir/Info.plist" "$contents_dir/Info.plist"

swiftc \
  "$project_dir/Sources/main.swift" \
  -o "$contents_dir/MacOS/HoverFocus" \
  -framework Cocoa \
  -framework ApplicationServices \
  -framework Carbon \
  -F /System/Library/PrivateFrameworks \
  -framework SkyLight \
  -O

codesign --force --sign - "$app_dir"

echo "建置完成：$app_dir"
echo "執行：open '$app_dir'"
