#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
math=( Sources/{Geometry,Calibration,Hybrid}.swift )
control=( "${math[@]}" Sources/{HeadTurn,Control}.swift )
input=( "${control[@]}" Sources/{Pointer,WindowSwitcher}.swift )
flow=( "${input[@]}" Sources/{Tracker,Camera,Desk}.swift )
check_suite() {
    local test="$1"
    shift
    xcrun swiftc -swift-version 5 -parse-as-library "$@" "Tests/$test.swift" -o "build/$test"
    "build/$test"
}
check_suite Checks "${input[@]}"
check_suite HybridChecks "${control[@]}"
check_suite MappingChecks "${math[@]}"
check_suite WindowChecks Sources/WindowSwitcher.swift
check_suite Workflow "${flow[@]}"
check_suite GestureChecks "${flow[@]}"
if [[ -n "${1:-}" ]]; then
    xcrun coremlcompiler compile Model/Mesh.mlpackage build >/dev/null
    xcrun swiftc -swift-version 5 -parse-as-library -O Sources/{Geometry,Hybrid,Tracker}.swift Tests/FrameCheck.swift -o build/frames
    EXPECT_FACE=1 build/frames build/Mesh.mlmodelc "$1"
fi
