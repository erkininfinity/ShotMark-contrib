#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 -framework AppKit -framework Vision \
  Sources/LinkUploader.swift Sources/TextRecognizer.swift tools/FeatureTests.swift \
  -o build/FeatureTests
build/FeatureTests

# Exercise the editor offscreen, without launching the status item or taking a screenshot.
sources=()
for file in Sources/*.swift; do
  if [[ "$file" != Sources/main.swift ]]; then sources+=("$file"); fi
done
for suite in tools/*Tests.swift; do
  if [[ "$suite" == tools/FeatureTests.swift ]]; then continue; fi
  binary="build/$(basename "$suite" .swift)"
  swiftc -swift-version 5 -framework AppKit -framework ScreenCaptureKit -framework Carbon \
    -framework ServiceManagement -framework Vision "${sources[@]}" "$suite" -o "$binary"
  "$binary"
done
