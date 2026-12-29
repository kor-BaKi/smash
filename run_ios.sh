#!/bin/bash
# 사용법: ./run_ios.sh <기기 번호>   (기기 번호는 flutter devices로 확인)
if [ -z "$1" ]; then
    echo "사용법: ./run_ios.sh <기기 번호>"
    echo "기기 번호는 flutter devices로 확인하세요."
    exit 1
fi

cd "$(dirname "$0")/frontend/app"

flutter pub get

PACKAGE_SWIFT="ios/Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage/Package.swift"

if [ -f "$PACKAGE_SWIFT" ]; then
    sed -i '' 's/.iOS("13.0")/.iOS("15.0")/g' "$PACKAGE_SWIFT"
    echo "Fixed Package.swift iOS version to 15.0"
fi

flutter run -d "$1"
