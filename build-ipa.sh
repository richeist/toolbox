#!/bin/bash
set -e
cd "$(dirname "$0")"

xcodebuild -project MyApp.xcodeproj -scheme MyApp -configuration Release -sdk iphoneos -derivedDataPath build CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO

rm -rf Payload MyApp.ipa
mkdir Payload
cp -R build/Build/Products/Release-iphoneos/MyApp.app Payload/
zip -r MyApp.ipa Payload
rm -rf Payload

echo "完成：MyApp.ipa"
echo "把 MyApp.ipa 传到 iPhone，导入 LiveContainer（不签名新 App 保持关闭）。"
