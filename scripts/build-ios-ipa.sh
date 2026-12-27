#!/usr/bin/env bash
set -euo pipefail

if [ "$(uname -s)" != "Darwin" ]; then
  echo "只能在 macOS + Xcode 下编译 iOS IPA，当前系统：$(uname -s)" >&2
  exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

python3 ios-native/scripts/generate_tokens.py design/tokens.json ios-native/TrackFerry/DesignTokens.swift
python3 ios-native/scripts/generate_icon.py

cd ios-native
xcodebuild \
  -project TrackFerry.xcodeproj \
  -scheme TrackFerry \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  PROVISIONING_PROFILE_SPECIFIER="" \
  build

mkdir -p ../dist build/Payload
cp -R build/DerivedData/Build/Products/Release-iphoneos/TrackFerry.app build/Payload/
ditto -c -k --keepParent build/Payload ../dist/TrackFerry-ios-unsigned.ipa
echo "已生成：$ROOT/dist/TrackFerry-ios-unsigned.ipa"
