#!/bin/bash
set -eu
cd "$(dirname "$0")"
for model in DepthAnythingSmallF16 LaMa; do
    if [[ ! -d "model/$model.mlmodelc" ]]; then
        xcrun coremlcompiler compile "model/$model.mlpackage" model
    fi
done
cmake -S adapter -B build/adapter-cmake
cmake --build build/adapter-cmake --target MediaRemoteAdapter -j 6
p="Modern Art.app/Contents"
mkdir -p "$p"/{Resources,MacOS}
cp -R build/adapter-cmake/MediaRemoteAdapter.framework adapter/bin/mediaremote-adapter.pl adapter/LICENSE Glass/Glass.bin Scene.metal KidA.metal World.metal Disc.metal asphalt.jpg Wood_ash.jpg Ash-Credit.txt "$p/Resources/"
cp Info.plist "$p/"
cp -R model/DepthAnythingSmallF16.mlmodelc "$p/Resources/"
cp model/LICENSE "$p/Resources/DepthAnything-LICENSE"
cp model/DepthAnything-Credit.txt "$p/Resources/"
cp -R model/LaMa.mlmodelc "$p/Resources/"
cp model/LICENSE "$p/Resources/LaMa-LICENSE"
cp model/README.md "$p/Resources/LaMa.md"
swiftc -O Audio.swift PlaybackBar.swift Lyrics.swift BackCover.swift BackOrientation.swift DepthArt.swift Director.swift GlassReplay.swift Layers.swift main.swift -o "$p/MacOS/Modern Art"
codesign --force --deep --sign - "Modern Art.app"
