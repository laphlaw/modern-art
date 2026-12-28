# Modern Art

A native macOS music visualizer built with Swift, Metal and Core ML. Modern Art animates the cover of the current track or an image you drop into the window.

## Build and run

Install Xcode, CMake and Git LFS on macOS. Then run

```sh
git lfs install
git clone --recurse-submodules https://github.com/laphlaw/modern-art.git
cd modern-art
git lfs pull
bash build.sh
open "Modern Art.app"
```

## Playback

Open Modern Art.app, start playback and choose Enable beat sync. macOS may ask for system audio recording permission. The meter analyzes the system mix locally, including notifications. Audio is never written to disk. The artwork follows the active macOS Now Playing source, including browser videos. Drop an image to override it until the next track, or press R to restore it.

Use H or Space to hide controls, F for full screen and the number keys to switch modes.

1. Orbit
2. Kaleidoscope
3. Liquid — sustained midrange increases the melt
4. Living cover — foreground drift, warm light and highlight flicker
5. Slow glass — the 3D case rotates once every 20 seconds with a flat insert. Click the Bullet button or press P to enable or disable automatic shots. The default is off and Modern Art remembers the setting. G, V and B enable shots and fire immediately. Playback pause freezes motion.
6. Infinite zoom — continuous recursive zoom through two locally generated extensions
7. Director — enable beat sync for section estimates. Press D for a silent 42-second tour of all seven looks and D again to return. With no active player and sync off, the tour starts automatically.
8. Slow burn — press 8 to follow the current song from ignition to a charred disc. Seeking and pausing update the burn even when lyrics are off. Without position or duration, 8 restarts a 72-second preview loop. The jewel case rests on [Asphalt 02 from Poly Haven](https://polyhaven.com/a/asphalt_02) (CC0, bundled locally). The case and CD burn together. A narrow strip of reflective foil appears behind the melting lid. The hot plastic bubbles and buckles, leaving a warped, charred disc in the case ash at the end of the song. Pausing playback freezes the effect. Launch directly with `open "Modern Art.app" --args --burn`.
9. Kid A — press 9 to start a 33.6-second looping tour through a 3D interpretation of the mountains. Press C to cycle through front, ridge, valley, aerial and tour. Select it manually for any album. Beat sync drives the sky, ember plumes and terrain lighting. Pausing freezes the scene. Launch directly with `open "Modern Art.app" --args --kid-a`.
10. Living Worlds — press 0 or launch with `open "Modern Art.app" --args --world`. The current cover or a dropped image appears flat as Depth Anything estimates relief and LaMa extends the edges locally. Once ready, the camera eases into the textured mesh over 2.6 seconds of playback. Pausing freezes the transition. Camera movement and lighting follow a timer and ignore audio levels. Press 0 again to replay the transition. Depth maps are cached in memory. If fill fails the view uses the original bounds, and if depth fails the artwork stays flat.

Director uses playback position and duration for the intro and outro. It tracks relative energy, spectral balance and repeated attacks for the verse, buildup, chorus, solo and breakdown. The label shows an estimated BPM when bass hits repeat consistently. A sustained midrange lead can be a voice or another instrument. No stems or track-specific annotations are available. Without beat sync only timed bookends and the verse are available during real playback. Without a reported duration there is no scheduled outro. All modes freeze on a reported playback pause and resume from the same frame. A two-second metadata poll backs up live playback notifications.

The buildup separates a grid of 25,600 cover samples. The chorus spins them into a vortex, solo bends the RGB channels apart, and breakdown holds the shards apart. The outro eases the last active effect back into the unwarped cover.

The top bar shows DEPTH when Vision masks and the filled background are ready and AI ZOOM when both extension passes finish. If Vision finds no subject, brightness drives the depth approximation. Up to three groups move independently. Bright warm colors react to treble. This is frequency analysis, not semantic detection of instruments or candles. A track with no artwork uses the procedural sunset fallback. The idle preview simulates pulses.

## Living Worlds depth

[Apple’s Depth Anything Small FP16](https://huggingface.co/apple/coreml-depth-anything-small) runs on a local background queue when Living Worlds needs a new cover. Its relative depth map drives a 224 × 224 Metal mesh. The original model package is in `model/DepthAnythingSmallF16.mlpackage`. Recompile with `xcrun coremlcompiler compile model/DepthAnythingSmallF16.mlpackage model`. The model is licensed under Apache 2.0. The build includes the license and model credit.

## Spinning CD

Press **S** to spin the printed CD at one revolution every eight seconds. Playback pause holds the angle. Press **N** to cycle available scans on a multi-disc edition. Launch directly with `open "Modern Art.app" --args --disc`.

Click Rotate or press **T** to turn the spinning CD around its vertical axis. Click Bullet or press **P** for automatic shots. Both settings are saved separately from Slow Glass. **G** fires immediately, **V** fires from the front and **B** from behind. These shortcuts also enable automatic shots. The disc keeps spinning and turning through contact. Shards carry the disc’s motion into the break and retrace their paths during rewind.

This mode sends artist and album names to MusicBrainz for CD matching. It downloads the original Medium image from the Cover Art Archive and caches it locally. Additional discs download on demand. The matching edition can differ from the streaming release. A reflective disc with the front artwork appears while loading or when no disc scan is available.

## Back covers

Slow Glass (5) sends the album title and artist to MusicBrainz to find matching CD editions. It checks the [Cover Art Archive](https://musicbrainz.org/doc/Cover_Art_Archive/API) for an original-resolution back scan, saved in the local app cache for reuse across launches. The selected physical edition can differ from the streaming release. Dropped artwork bypasses lookup.

Modern Art applies embedded orientation and checks text direction locally with Apple Vision. If the result is ambiguous it keeps the original orientation. Click Rotate back or press O in Slow Glass to rotate the loaded back clockwise by 90 degrees. Manual corrections are remembered per scan.

The case shows the back scan when available. Otherwise it repeats the front artwork on the back. Automatic shots fire after 7–9 seconds at the current rotation. The case holds that angle through impact and rewind, with the visible artwork on the shards.


Run `swiftc Lyrics.swift BackCover.swift GlassReplay.swift CoverTests.swift -o build/cover-tests && build/cover-tests` to test lookup and rotation.

## Synced lyrics

Lyrics start enabled. Press L or click the upper-left lyrics button to toggle them. Modern Art remembers this choice. H or Space hides the controls while keeping captions visible. Beat sync and audio capture are optional.

Modern Art follows the active macOS Now Playing source, including browsers. With lyrics enabled, it sends the title and artist to [LRCLIB](https://lrclib.net/) when a track changes. It uses album and duration locally to compare versions. No audio or artwork goes to LRCLIB. Disabling lyrics cancels pending requests.

The player must report a title, artist and playback position. Captions follow pauses, seeks and track changes. A missing match, untimed lyrics or an instrumental leaves the overlay clear. Timing depends on the player and the recording matched by LRCLIB.

## Local development

Run `swiftc Lyrics.swift LyricsTests.swift -o build/lyricTests && build/lyricTests` after building to test lyric timing and matching with a simulated LRCLIB response.

Install Xcode, CMake and Git LFS. After cloning, run `git submodule update --init` and `git lfs pull`, then `bash build.sh`. The build compiles missing Core ML models. Rebuild the local Core ML model if needed with `xcrun coremlcompiler compile model/LaMa.mlpackage model`. Run `swiftc Audio.swift Director.swift GlassReplay.swift test.swift -o build/test && build/test` to test the meter.

The Now Playing helper is [ungive/mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) at 9e9dcbe4f05e322a35e818c256b3e960c3a74f28. It relies on a private macOS framework and may break after system updates. The [LaMa Core ML model](https://huggingface.co/grj-models/lama-coreml/tree/843e74d03f23115141a84db365289ae8f9034c2f) is stored under model. See the accompanying model card and licenses.

## Slow glass

Press 5 for Slow Glass. Press X to flip between the front and back, including while paused. Flipping during a shot resets the shot. G alternates the firing direction, V fires from the front, and B fires from behind the cover toward the lens. Automatic replays alternate directions as well. The intact jewel case has a square insert, ribbed spine and a reflective rim around a 3D shell. At impact the surface transfers to the fracture mesh. The standalone sequence opens with a 0.28-second approach (with refracting smoke rings on front shots and a widening smoke trail on rear shots) and a slowdown only after the entire bullet clears the pane, followed by an impact wave, a stationary view from the firing angle as the fragments drift, then an exact reversal of the animation timestamps including the bullet, smoke and 2,400 tiny chips. Every new cycle selects a fresh target, remaps the Blender fracture fan and varies the shard paths, including close passes by the camera. Director keeps the fast approach and shortens the shatter for breakdowns. The texture comes from the current cover. Metal approximates studio reflections, refraction and depth of field in real time.

The included script generates the editable scene at Glass/Impact.blend. The wireframe objects are convex collision proxies for the jagged child meshes. Blender uses Bullet physics for the launch. The app interpolates the exported poses and applies its own camera and material. To regenerate the scene and motion data from the project directory, run `blender -b --factory-startup --python-exit-code 1 -P Glass/bake.py` followed by `bash build.sh`. This replaces Glass/Impact.blend and Glass/Glass.bin. Save any manual scene edits separately.
