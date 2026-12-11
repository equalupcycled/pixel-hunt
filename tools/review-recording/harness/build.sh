#!/bin/bash
# extracts the VISION block from the driver and compiles it with run_main.swift on Linux
set -e
cd "$(dirname "$0")"
SRC=${1:-/workspace/pixelhunt-review/repo-next/tools/review-recording/ReviewRecordingUITests.swift}
mkdir -p .build
{ echo "import Foundation"; sed -n '/MARK: VISION BEGIN/,/MARK: VISION END/p' "$SRC"; } > .build/vision_only.swift
cp run_main.swift .build/main.swift
/workspace/tools-swift/swift-6.1.2-RELEASE-ubuntu24.04/usr/bin/swiftc -O -o .build/vrun .build/vision_only.swift .build/main.swift 2>&1 | head -40 || true
