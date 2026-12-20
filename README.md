# Drift

A local live-wallpaper utility for macOS 14+ on Apple Silicon. Drift plays an MP4/MOV, muted and looping, on the main display. The video sits above the system wallpaper and below the Finder desktop icons. Drift never changes the system wallpaper: Remove or Quit simply reveals it again.

It uses Apple frameworks only (SwiftUI, AppKit, AVFoundation, ServiceManagement). Videos stay local. Drift checks the public GitHub releases API daily unless disabled in About (⌘I). It has no accounts, analytics or external dependencies. Diagnostics are saved locally and shared only if you choose to attach them to an issue.

## Drift 1.0 — Collections

Press ⌘L to open Library. Create a folder, pick an accent and drop in one or more MP4 or MOV files. Drag a library clip onto another folder to reuse it without duplicating storage. Use the ••• menu to choose a cover, save edits or remove membership. Deleting a folder keeps the videos in All videos. Play folder replaces the queue and defaults to five minutes if rotation was off.

- **Share pack** saves a .driftpack with all folder members, their saved edits, available thumbnails, cover selection and optional creator information. The pack includes original filenames, complete video files, embedded metadata, audio and footage outside trim points. Share only media you may redistribute.
- **Share wallpaper** saves one .driftwall. **Share settings only** saves a .driftrecipe without media. Save edits in the clip menu before exporting unapplied changes.
- Save the file, then choose Email file or Share. For large packs, upload it yourself and paste an HTTPS sharing link to compose a link email. Drift does not host your media.
- Double-click a pack in Finder or choose Import. Review it before accepting. Import creates copies under ~/Library/Application Support/Drift/Imports. Forgetting a clip removes its reference only. Use Show in Finder before forgetting if you want to manage disk space.
- Packs support up to 500 clips and a 16 MiB header. Import a single pack at a time. Both sender and recipient need Drift 1.0 or newer.

## Studio

Drop a video onto Drift or press ⌘O to choose one. Press Return to apply, ⌘P to pause or resume, and ⌘F to favorite a draft. Click the waves in the menu bar for quick controls. Menu bar actions affect the live wallpaper and preserve pending editor changes.

Choose Eco (24 FPS and up to 1920 pixels on the long edge), Balanced (60 FPS with battery adaptations) or Performance (native resolution and up to 120 FPS on supported displays). Desktop → Playback details exposes individual overrides. Pause on battery overrides playback presets.

Publish the GitHub release with tag `v1.0.0` and attach `Drift-v1.0.0-macOS-arm64.zip`. Future version tags should follow the same pattern or use a stable tag like `v1.0.0`. Update links open in your browser. Drift never installs updates automatically.

Open **Library** (⌘L) to select saved clips or queue a playlist. The library stores local file references. Recent shows applied clips. Select a missing entry to relink it, review the preview and apply to save the new path.

- **Playback** adjusts framing, speed, brightness, trim points and loop crossfade.
- **Color** offers grading controls and presets.
- **Layers** adds a clock, foreground masking, pointer-responsive sparks and a visualizer for the clip's own soundtrack.
- **Desktop** controls ambient colors, mirrored displays, battery saver and JSON recipe sharing.

Optional [Vidwall Hub](https://wangchujiang.com/vidwall-hub/) integration hands the original video to a separate app that can change system wallpaper settings. Drift itself does not install that helper. Advanced effects and multi-display playback need hardware testing.

See [FUTURE_ADDONS.txt](FUTURE_ADDONS.txt) for planned work. BUILD.md is the original design brief.

## Build, test, run

```bash
Scripts/build.sh          # → build/Drift.app (release, arm64, ad-hoc signed, bundle ID local.drift.Drift)
swift test                # 64 tests (settings, persistence, validation, login-item logic)
open build/Drift.app      # manual launches open the editor
```

* To sign with a real identity instead of ad-hoc, run `DRIFT_SIGN_IDENTITY="Apple Development: …" Scripts/build.sh`. You don't need this for any core feature.
* "Open at Login" is most reliable when Drift is installed: `cp -R build/Drift.app /Applications/`.
* You can also open a video with Drift (`open -a Drift movie.mov`, or Finder › Open With). This loads it into the editor for preview only. The desktop changes only when you click **Apply**.

## Layout

| Path | Responsibility |
| --- | --- |
| `Sources/DriftCore/WallpaperSettings.swift` | Speed / brightness / Fit-Fill model with clamping and tolerant decoding |
| `Sources/DriftCore/VideoValidator.swift` | Async MP4/MOV validation (type, readability, playable, decodable video track, duration) |
| `Sources/DriftCore/ConfigurationStore.swift` | Persistence (UserDefaults + bookmarks that follow moved files; missing/Trash detection) |
| `Sources/DriftCore/EditorSession.swift` | Draft vs. applied state (preview edits stay separate until Apply) |
| `Sources/DriftCore/LoginItemController.swift` | Open-at-Login status, messages and fallback (service injected; tests use a fake) |
| `Sources/Drift/Playback/` | `LoopingPlayer` (AVQueuePlayer + AVPlayerLooper), `VideoSurfaceView` (AVPlayerLayer + dim layer, shared by preview and desktop) |
| `Sources/Drift/Wallpaper/` | Borderless, non-activating, click-through desktop window and its lifecycle (displays, Spaces, sleep/wake, lock, occlusion) |
| `Sources/Drift/Settings/` | SwiftUI settings window, model and window controller (preview stops when hidden) |
| `Sources/Drift/MenuBar/` | Menu bar item: Settings, Pause/Resume, Remove Wallpaper, Quit |
| `Sources/Drift/AppCoordinator.swift` | Connects playback/window with persistence; the UI's only entry point |

Efficiency notes:
* Basic playback uses AVPlayerLayer. Core Image effects, audio analysis and Vision masks add processing costs.
* Brightness is a black `CALayer` overlay, composited by the window server.
* The wallpaper pauses during system or display sleep, fast user switching, and when fully covered (occlusion).
* It does not prevent display sleep.
* The settings preview pauses when covered and releases its player when the window is closed or minimized.

## Manual checklist

Run these against `build/Drift.app` with a real video. They change your desktop while they run, which is why the automated tests don't do them.

1. **Apply**: drop a video (or use Choose Video…), adjust speed, brightness and Fit/Fill, then click Apply. The desktop should match the preview.
2. **Separate edits**: change a slider without clicking Apply. The desktop must not change, and the status reads "Unapplied changes". Revert brings it back.
3. **Finder clicks**: click, double-click, drag-select and right-click desktop icons and empty desktop space. All of it should reach Finder. Desktop icons stay on top of the video.
4. **Spaces**: switch between desktop Spaces and open Mission Control. The wallpaper should appear on every Space of the main display. Full-screen apps should not show it.
5. **Loop boundary**: watch a clip whose last frame differs from its first. Check for a black flash or stall at the loop point, including at 0.25× and 2×.
6. **Pause**: use the menu bar Pause/Resume. The video freezes and resumes, and the state survives a relaunch.
7. **Sleep / wake / lock**: sleep the Mac, wake it and unlock. Playback should resume, and the window should still cover the display, including the menu bar area.
8. **Displays**: connect or disconnect a monitor and change resolution, or change the main display in System Settings › Displays. The wallpaper should follow the main display.
9. **Relaunch**: quit and reopen Drift. The same video and settings should return with the editor visible. Move or rename the video file and relaunch: it should still be found.
10. **Missing media**: delete or trash the video, or eject its drive, while Drift is running and also before a relaunch. The system wallpaper should reappear, Settings should open with an actionable error, and nothing should crash.
11. **Failure keeps the old wallpaper**: while one video is applied, drop a renamed non-video (`fake.mp4`). You should see an error, and the current wallpaper stays.
12. **Cleanup**: use Remove Wallpaper, and separately Quit. Both should reveal the original system wallpaper untouched (check System Settings › Wallpaper is unchanged). After Remove, relaunching opens Settings with nothing applied.
13. **Open at Login**: toggle it on and check System Settings › General › Login Items. If macOS refuses (ad-hoc signature, app not in /Applications), the explanation and the "Open Login Items Settings…" button should appear. Toggle it off afterwards.
