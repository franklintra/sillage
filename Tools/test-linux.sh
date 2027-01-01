#!/bin/bash
# Tests the kit on Linux (Debian), with Swift in /opt/swift: unit tests, then the files read by other programs.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! [ -x /opt/swift/usr/bin/swift ]; then
  mkdir -p /opt/swift
  (apt-get update && apt-get install -y libncurses6 libxml2-dev libcurl4-openssl-dev libedit2 libsqlite3-0 tzdata) >/dev/null 2>&1 &
  curl -fsSL https://download.swift.org/swift-6.2-release/debian12/swift-6.2-RELEASE/swift-6.2-RELEASE-debian12.tar.gz | tar xz -C /opt/swift --strip-components=1
  wait
fi
export PATH=/opt/swift/usr/bin:$PATH
swift test --package-path SillageKit 2>&1 | grep -E "✘|error:|Test run"
swift run --package-path SillageKit sillage-samples build/samples >/dev/null 2>&1
Tools/check-files.py build/samples | grep -E "FAIL|all files"
Tools/check-reports.py build/samples/reports | grep -E "FAIL|all reports"
