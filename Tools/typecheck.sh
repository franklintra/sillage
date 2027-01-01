#!/bin/bash
# Checks the types of the app and the widgets in seconds, on a Mac, without a build. Usage: Tools/typecheck.sh
set -euo pipefail
cd "$(dirname "$0")/.."
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path) out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
flags=(-sdk "$sdk" -target arm64-apple-ios26.0-simulator -swift-version 6 -j 2)
xcrun swiftc "${flags[@]}" -emit-module -module-name SillageKit -emit-module-path "$out/SillageKit.swiftmodule" -parse-as-library $(find SillageKit/Sources/SillageKit -name "*.swift")
for debug in "" "-D DEBUG"; do xcrun swiftc "${flags[@]}" $debug -typecheck -parse-as-library -I "$out" $(find App Shared -name "*.swift"); done
xcrun swiftc "${flags[@]}" -typecheck -parse-as-library -I "$out" $(find Widgets Shared -name "*.swift")
platform=$(xcrun --sdk iphonesimulator --show-sdk-platform-path)/Developer
xcrun swiftc "${flags[@]}" -typecheck -parse-as-library -F "$platform/Library/Frameworks" -I "$platform/usr/lib" UITests/*.swift
echo "types are right"
