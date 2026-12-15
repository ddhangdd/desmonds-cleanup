#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build
swiftc -swift-version 5 -target "$(uname -m)-apple-macosx15.0" Sources/{Model,Locations,Conditions,ReversePathsFetch,Scanner,Inventory,NativeMessagingHosts,LaunchItems,Coverage}.swift Tests/ScannerTests.swift Tests/Additional.swift -o .build/ScannerTests
.build/ScannerTests "$@"
