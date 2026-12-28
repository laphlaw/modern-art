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
5. Jewel Case — choose Rotate for adjustable rotation, or hold the Front or Back in view. Click the Bullet button or press P to enable or disable automatic shots. The default is off and Modern Art remembers the setting. G, V and B enable shots and fire immediately. Playback pause freezes motion.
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

## Artwork status

Press **A** to show or hide the **Front cover**, **Back cover**, and **CD art** indicators. Each shows its status above its source. A green check means the image was loaded from the player or a local file, downloaded from a provider, or reused from cache. A retry shows the reason and time remaining. Not found means the providers had no matching scan.

Every playback mode looks up the back cover and CD art when the album changes. If Now Playing supplies no usable front cover, Modern Art also checks the Cover Art Archive and TheAudioDB for one. Dropping a custom image suspends album lookups until playback takes over again.

### Artwork sources

For the playing album, **U** imports a local back in Jewel Case or a local disc in Spinning CD. **Shift-U** removes the active override. Imported copies live in `~/Library/Application Support/Modern Art/Artwork`. The original file stays untouched.

Artwork lookups check local overrides and cached scans first. If MusicBrainz or the Cover Art Archive is busy or lacks a match, Modern Art sends the artist and album to [TheAudioDB](https://www.theaudiodb.com/free_music_api) and checks its dedicated back or CD field. The app only requests secondary discs from the matching archive edition. The debug line preserves the provider name on cache hits.

For personal, noncommercial use, press **K** and enter a [Discogs personal access token](https://www.discogs.com/settings/developers) to enable an additional fallback for this session. Apply a blank field to disconnect. Discogs receives the artist and album only when earlier sources cannot supply the image. The app estimates the image type from the proportions and circular edge of secondary images, so a match can be wrong. Click the Discogs credit to see the release. Discogs images are excluded from the persistent artwork cache.

This application uses Discogs’ API but is not affiliated with, sponsored or endorsed by Discogs. ‘Discogs’ is a trademark of Zink Media, LLC.

## Spinning CD

Press **S** to open Spinning CD. **Spin** (**I**) toggles the disc’s eight-second spin around its center. **Rotate** (**T**) toggles the turn around its vertical axis. Use either motion, both, or neither. The **Spin** and **Rotate** sliders each range from 0.25× to 4× in 0.25× steps. At 1× a spin takes 8 seconds and a rotation takes 20 seconds. Each speed is saved independently of Jewel Case. Changes during a shot apply after it finishes. Pausing playback freezes both. Press **N** to cycle available scans on a multi-disc edition. Launch directly with `open "Modern Art.app" --args --disc`.

Click Bullet or press **P** for automatic shots. Shots approach from random angles around the full circle. At least three shots in every ten CD launches pass through the center hole without shattering the disc. Jewel Case shots always hit. Center-hole shots stay at full speed for the entire flight. Smoke follows the bullet in both directions and fades after it passes. Press **M** to alternate center-hole shots, starting from behind toward the camera. **Shift-B** fires through the hole toward you and **Shift-V** fires from the foreground through the hole. These shortcuts enable automatic shots. All three settings are saved separately from Jewel Case. **G** fires immediately, **V** fires from the front and **B** from behind. These shortcuts also enable automatic shots. Enabled motions continue through contact. Shards carry the disc’s motion into the break and retrace their paths during rewind.

Modern Art sends artist and album names to MusicBrainz for CD matching. It downloads the original Medium image from the Cover Art Archive and caches it locally. Additional discs from the same edition download in the background. Press N to switch discs or retry an uncached scan. The matching edition can differ from the streaming release. A reflective disc with the front artwork appears while loading or when no disc scan is available.

## Back covers

Modern Art sends the album title and artist to MusicBrainz to find matching CD editions. It checks the [Cover Art Archive](https://musicbrainz.org/doc/Cover_Art_Archive/API) for an original-resolution back scan, saved in the local app cache for reuse across launches. The selected physical edition can differ from the streaming release. Dropped artwork bypasses lookup.

Modern Art applies embedded orientation and checks text direction locally with Apple Vision. If the result is ambiguous it keeps the original orientation. Click Rotate back or press O in Jewel Case to rotate the loaded back clockwise by 90 degrees. Manual corrections are remembered per scan.

The case repeats the front artwork on the back until a scan is ready. In Rotate, a scan that arrives while the back is visible appears on the next pass. Selecting Back shows the scan as soon as it is ready. Automatic shots fire after 7–9 seconds. In Rotate, the bullet aims ahead while the case keeps turning. The shards inherit the motion and artwork of the side facing the camera at impact. Rewind retraces the turn.


Run `bash test.sh` to test artwork lookup and rotation.

## Synced lyrics

Lyrics start enabled. Press L or click the upper-left lyrics button to toggle them. Modern Art remembers this choice. H or Space hides the controls while keeping captions visible. Beat sync and audio capture are optional.

Modern Art follows the active macOS Now Playing source, including browsers. With lyrics enabled, it sends the title and artist to [LRCLIB](https://lrclib.net/) when a track changes. It uses album and duration locally to compare versions. No audio or artwork goes to LRCLIB. Disabling lyrics cancels pending requests.

The player must report a title, artist and playback position. Captions follow pauses, seeks and track changes. A missing match, untimed lyrics or an instrumental leaves the overlay clear. Timing depends on the player and the recording matched by LRCLIB.

## Local development

Install Xcode, CMake and Git LFS. After cloning, run `git submodule update --init` and `git lfs pull`.

- `bash build.sh` builds and signs `Modern Art.app` and compiles any missing Core ML models.
- `bash test.sh` checks audio, replay timing, artwork, lyrics and camera perspective. The camera test renders offscreen and skips when Metal is unavailable.
- `open "Modern Art.app" --args --glass` launches Jewel Case. Use `--disc` for Spinning CD.

### Project layout

| Directory | Contents |
| --- | --- |
| `Sources/App` | App startup, window layout, shortcuts, playback events and artwork coordination |
| `Sources/Views` | Lyrics, artwork indicators and playback controls |
| `Sources/Rendering` | Canvas, frame rendering, Metal setup, visualization modes and replay timing |
| `Sources/Artwork` | Artwork providers, orientation, depth maps and layer generation |
| `Sources/Playback` | Audio analysis and lyrics lookup |
| `Shaders` | Metal effects compiled together in the order defined by `ShaderSource.swift` |
| `Resources` | Info.plist, textures and credits |
| `Tests` | Standalone Swift test suites |
| `Glass`, `model`, `adapter` | Blender fracture data, Core ML packages and the Now Playing submodule |
| `build`, `Previews` | Local build products and preview exports ignored by Git |

The build collects Swift files one directory below `Sources`. Add new shader files to `ShaderSource.swift` and new test suites to `test.sh`. Keep the IDs in `Visualization.swift` aligned with Metal when adding modes. To rebuild LaMa manually, run `xcrun coremlcompiler compile model/LaMa.mlpackage model`.

The Now Playing helper is [ungive/mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) at 9e9dcbe4f05e322a35e818c256b3e960c3a74f28. It relies on a private macOS framework and may break after system updates. The [LaMa Core ML model](https://huggingface.co/grj-models/lama-coreml/tree/843e74d03f23115141a84db365289ae8f9034c2f) is stored under model. See the accompanying model card and licenses.

## Jewel Case

Press 5 for Jewel Case. Use **Rotate**, **Front**, or **Back** beside Bullet. In Rotate, drag **Speed** from 0.25× to 4×. The default 1× turns once every 20 seconds. The app remembers the view and speed. Press **X** to flip sides, including while paused. In Rotate the case keeps turning after a flip. In Front or Back the new side stays fixed. Flipping during a shot resets the shot. G alternates the firing direction, V fires from the front, and B fires from behind the cover toward the lens. Automatic replays alternate directions as well. The intact jewel case has a square insert, ribbed spine and a reflective rim around a 3D shell. At impact the surface transfers to the fracture mesh. The standalone sequence opens with a 0.28-second approach (with refracting smoke rings on front shots and a widening smoke trail on rear shots) and a slowdown only after the entire bullet clears the pane, followed by an impact wave, a stationary view from the firing angle as the fragments drift, then an exact reversal of the animation timestamps including the bullet, smoke and 2,400 tiny chips. Every new cycle selects a fresh target, remaps the Blender fracture fan and varies the shard paths, including close passes by the camera. Director keeps the fast approach and shortens the shatter for breakdowns. The texture comes from the current cover. Metal approximates studio reflections, refraction and depth of field in real time.

The included script generates the editable scene at Glass/Impact.blend. The wireframe objects are convex collision proxies for the jagged child meshes. Blender uses Bullet physics for the launch. The app interpolates the exported poses and applies its own camera and material. To regenerate the scene and motion data from the project directory, run `blender -b --factory-startup --python-exit-code 1 -P Glass/bake.py` followed by `bash build.sh`. This replaces Glass/Impact.blend and Glass/Glass.bin. Save any manual scene edits separately.
