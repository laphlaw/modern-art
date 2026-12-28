#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p build
run_suite() {
    local suite="$1"
    shift
    swiftc "$@" "Tests/$suite.swift" -o "build/$suite"
    "build/$suite"
}
run_suite ReplayTests Sources/Playback/Audio.swift Sources/Rendering/{Director,GlassReplay}.swift
run_suite CoverTests Sources/Playback/Lyrics.swift Sources/Artwork/BackCover.swift Sources/Rendering/GlassReplay.swift
run_suite LyricsTests Sources/Playback/Lyrics.swift
run_suite LensTests Sources/Rendering/ShaderSource.swift
