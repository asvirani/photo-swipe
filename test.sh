#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/photoswipe.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
swiftc -swift-version 5 -parse-as-library Sources/{Domain,Session,Library,Playback}.swift Tests/SessionTests.swift -o "$tmp/Checks"
"$tmp/Checks"
