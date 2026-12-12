# Needle — System Architecture

## 1. Overview & Repository Structure

Needle is a native macOS 14+ (`arm64-apple-macosx14.0`) SwiftUI + AppKit desktop companion application built with zero external dependencies. It renders music playback, time-synced lyrics, real-time audio-reactive lighting, procedural/live wallpapers, and notch utility surfaces across coordinated `NSWindow` / `NSPanel` layers.

```text
/Users/tharunhrithicksr/Documents/Needle
├── Package.swift                 # SwiftPM manifest (macOS 14+, 14 linked system frameworks)
├── Resources/
│   └── Info.plist                # Bundle metadata (com.needleapp.needle, v1.4.0 build 140) & 7 TCC strings
├── Scripts/
│   └── build-app.sh              # swiftc -O release build -> .app -> icon -> codesign -> .dmg -> web/download/
├── Tools/
│   ├── MakeIcon.swift            # Procedural 1024px vinyl icon generator
│   └── make-code.swift           # Offline FNV-1a license key generator
├── Sources/Needle/               # 33 Swift source files
│   ├── main.swift                # Entrypoint (--run-tests CLI runner or NSApplication loop)
│   ├── AppDelegate.swift         # Service lifecycle, SMAppService login item, NSStatusItem menu, updates/permissions
│   ├── Model.swift               # Track, LyricLine, Settings (101 keys + resetToDefaults), AppModel, NSImage palette
│   ├── MusicManager.swift        # MusicProvider protocol (SpotifyProvider, AppleMusicProvider, BrowserMediaProvider)
│   ├── MusicMonitor.swift        # PlaybackClock (12 fps), MusicAccessModel, polling, like sync & volume control
│   ├── Lyrics.swift              # LRCLIB /api/get + /api/search, SHA256 disk cache, LRC/word-tag parser
│   ├── LyricStyles.swift         # LyricTheme, LyricCustomization, all 14 lyric renderers (Lines..Wave)
│   ├── AudioCaptureManager.swift # Permission-gated ScreenCaptureKit SCStream system-audio tap
│   ├── BeatDetector.swift        # Accelerate/vDSP 2048-pt FFT, RMS, bass/mid/treble, beatPulse, 24 waveformBars
│   ├── BeatGlow.swift            # Multi-display BeatGlowController, BeatGlowPanel, Rim/Edges/Corners/Sides/IslandRim
│   ├── Island.swift              # Multi-display IslandController, IslandPanel, NotchMetrics, swipe pages, Moments HUD
│   ├── CoverDrag.swift           # CoverDragController (floating artwork during notch-to-desktop drag)
│   ├── Desktop.swift             # Multi-display DesktopController, ScreenKeepAwake (IOPMAssertion), 5 styles, backdrops
│   ├── LockScreen.swift          # LockScreenController, 7 ClockFaces, LockOverlayView stage, LockArtOverlay
│   ├── LiveWallpapers.swift      # LiveWallpaperView (14 GPU Canvas scenes, beatSync, intensity, Reduce Motion)
│   ├── PaintedWallpapers.swift   # PaintedWallpaperStore (96 paintings + catalog.json packs, categories, favorites, PNG cache)
│   ├── EqualizerEngine.swift     # Non-destructive 5-band EQ profile state (60Hz–12kHz)
│   ├── Hardware.swift            # CoreAudio output/volume, per-display DisplayServices brightness, Bluetooth/power monitors
│   ├── VolumeBrightnessHUD.swift # Edge-positioned non-blocking Volume & Brightness HUD panels
│   ├── CalendarService.swift     # EventKit 5-day calendar store observer
│   ├── Weather.swift             # MET Norway + Open-Meteo 6h forecast, IP/one-shot CoreLocation/city search, °C/°F
│   ├── CameraMirror.swift        # AVCaptureSession mirrored preview for Big Island
│   ├── FaceUnlock.swift          # Vision face crop + VNFeaturePrintObservation Keychain matcher (experimental beta)
│   ├── Michael.swift             # CGEventTap global WPM counter + AVAudioEngine KeySounds (Office/Retro/Off)
│   ├── Diary.swift               # Local JSON play history, durationListened, search/filters/top stats, JSON/CSV export
│   ├── License.swift             # 48h trial + Keychain FNV-1a offline license validator
│   ├── PermissionsManager.swift  # Unified 8-domain TCC inspector/requester (non-prompting at init)
│   ├── UpdateManager.swift       # Version/build check, release notes, download & relaunch flow
│   ├── SetupWindow.swift         # 7-step interactive onboarding, live PermissionsManager rows, notch tour
│   ├── WelcomeWindow.swift       # Notch-growing welcome sheet (Reduce Motion aware)
│   ├── MainWindow.swift          # Companion launcher -> SettingsWindowController(tab:)
│   ├── SettingsWindow.swift      # Searchable 18-section Settings shell (Dark/Light/System adaptive palette)
│   └── NeedleTests.swift         # 74 self-contained unit tests (TC-001..TC-074)
└── web/                          # Marketing site & Needle.dmg (v1.4.0, 3.0 MB) distribution artifact
```

---

## 2. Module Boundaries & Data Flow

### Core Reactive Spine
- **`Settings.shared` (`Model.swift`)**: Source of truth for all **101** `@Published` user preferences backed by `UserDefaults` (supports isolated `UserDefaults(suiteName:)` injection for tests and `resetToDefaults()`).
- **`AppModel.shared` (`Model.swift`)**: Central main-thread `ObservableObject` holding transient runtime state (`track`, `isLiked`, `lyricLines`, `weather`, `devices`, `availableOutputs`, `selectedOutputName`, `volume`, `brightness`, `islandNote`, `islandTasks`, timer state, derived `tint` / `secondaryTint`, and tour flags).

### Playback & Lyrics Pipeline
```text
[Spotify / Apple Music / Browsers (Safari, Chrome, Arc)]
   │  DistributedNotificationCenter + 1.0s background polling (scriptQueue)
   │  (BrowserMediaProvider checks runningApplications first; 90s denial cooldown)
   ▼
[MusicManager / MusicMonitor]
   │  Populates MusicProviderSnapshot -> Track (source, sourceName, isExplicit)
   │  Updates PlaybackClock (CACurrentMediaTime anchor) + 12 fps tickTimer
   ▼
[AppModel.shared.track] ──(on track change)──► [LyricsService.shared.load] ──► LyricsCache / LRCLIB (/get -> /search)
   │                                                                                 │
   ├──► [NSImage.vibrantAccentColor] -> AppModel.tint / secondaryTint                ▼
   ├──► [Diary.shared.record / recordProgress] -> diary.json               [AppModel.lyricLines + hasWordLevelTiming]
   └──► Notifications: .needleTrackChanged, .needlePlaybackChanged
```

### Audio Reactive Pipeline
```text
[System Audio Output]
   ▼ (ScreenCaptureKit SCStream, capturesAudio=true, excludesCurrentProcessAudio=true)
[AudioCaptureManager]  ──(CMSampleBuffer in RAM, discarded immediately)──►
[BeatDetector] (Accelerate / vDSP 2048-pt FFT + adaptive spectral flux)
   ├──► amplitude / bass / mid / treble / beatPulse (0..1) ──► [BeatGlowView / IslandRimOverlayView]
   └──► waveformBars (24 log bands) + needleAudioSpectrumUpdate ──► [LyricStyles: Waveform / LiveWallpapers]
```

---

## 3. Window Layering & Multi-Surface Z-Order

| Z-Order (Low → High) | Window Level Expression | Controller | Interaction & Purpose |
|---|---|---|---|
| 1 (Lowest Needle layer) | `desktopWindow + 1` | `DesktopController.wallpaper` | Click-through (`ignoresMouseEvents = true`); per-display or `showOnAllDisplays`; renders `LiveWallpaperView` or `PaintedWallpaperView` only when enabled. |
| 2 | `desktopWindow + 2` | `BeatGlowController` (`BeatGlowPanel`) | Click-through multi-display volumetric glow (`Rim`, `Edges`, `Corners`, `Sides`). |
| 3 | `desktopIconWindow + 1` | `DesktopController.widget` & `lyricWindow` | Hover-draggable Turntable/Sleeve/Aura/Lyrics widget; click-through overlay lyrics (`5` background modes). |
| 4 | `.normal` | `SetupWindowController`, `SettingsWindowController` | Searchable 18-section Settings (`760x560` min) & 7-step Onboarding. |
| 5 | `floatingWindow` | `Michael`, `FaceUnlock`, `VolumeBrightnessHUDController` | Movable floating utility panels / auto-dismissing edge Volume & Brightness HUDs. |
| 6 | `mainMenuWindow + 2` | `WelcomeWindowController` | Drops down from notch. |
| 7 | `screenSaverWindow - 3` | `CoverDragController` | Click-through floating album art following cursor during drag-to-desktop. |
| 8 | `screenSaverWindow - 1` (or `.floating`/`.normal` when `islandOnTop == 1`) | `IslandController` (`IslandPanel`) | Interactive notch HUD (`constrainFrameRect` bypassed for top bezel), multi-display aware, `IslandRimOverlayView` when style 4 is active. |
| 9 (Highest) | `screenSaverWindow + 1` | `LockScreenController` (`BeatGlowPanel`) | Interactive in preview mode; click-through (`LockArtOverlay`) on `screenIsLocked`. |

---

## 4. macOS Permissions & TCC Matrix (`PermissionsManager` + `Info.plist`)

| Permission / TCC Domain | Info.plist Key | Trigger Site | Failure / Fallback Behavior |
|---|---|---|---|
| **Automation (AppleEvents)** | `NSAppleEventsUsageDescription` | `MusicMonitor.authorize(_:)` / polling Spotify, Apple Music, or running browsers | Error `-1743` / `-10004` sets denied state with 90s cooldown; Privacy tab links to `Privacy_Automation`. |
| **Camera** | `NSCameraUsageDescription` | `CameraMirrorController.requestAccess()`, `FaceUnlock.show()` | Sets `CameraAuthState.denied`; Big Island shows "No Camera"; Face Unlock shows Privacy message. |
| **Calendars** | `NSCalendarsFullAccessUsageDescription`, `NSCalendarsUsageDescription` | `CalendarService.requestAccess()` | Big Island Calendar page shows CTA until `.fullAccess`/`.authorized`. |
| **Accessibility** | *(Runtime TCC prompt)* | `Michael.installTap()` (`CGEvent.tapCreate(..., .listenOnly)`) | Logs error and skips global tap; inline test fields still work locally. |
| **Input Monitoring** | *(Runtime TCC prompt)* | `PermissionsManager.request(.inputMonitoring)` (`CGPreflightListenEventAccess`) | Same as Accessibility for global keystrokes. |
| **Screen & System Audio Recording** | `NSScreenCaptureUsageDescription` | `AudioCaptureManager.requestPermissionAndStart()` | Silent `CGPreflightScreenCaptureAccess()` on launch; falls back to non-live idle state when denied. |
| **Bluetooth** | `NSBluetoothAlwaysUsageDescription` | `Hardware.swift` (`IOBluetoothDevice` / `SPBluetoothDataType`) | Leaves missing battery fields `nil` without fabrication. |
| **Location** | `NSLocationWhenInUseUsageDescription` | `WeatherService.useCoreLocation()` (only when user picks CoreLocation mode) | Defaults to IP geolocation (`ipapi.co`/`ipwho.is`) or manual city search. |
| **Notifications** | *(Runtime TCC prompt, `.app` bundle only)* | `PermissionsManager.request(.notifications)` | Gracefully reports `.unavailable` when run unbundled. |

---

## 5. Technical Restrictions & Platform Boundaries

1. **Lock Screen `loginwindow` Boundary (Class D):** Locking macOS transfers WindowServer focus to the privileged `loginwindow` session. User-session `NSWindow`s cannot render over or receive input on `loginwindow`, so `LockOverlayView` is an interactive in-app preview stage.
2. **Face Unlock vs. Secure Enclave (Class D):** `FaceUnlock.swift` uses `Vision` (`VNDetectFaceRectanglesRequest` + `VNGenerateImageFeaturePrintRequest` stored in Keychain via `NSKeyedArchiver`) with zero image persistence. It dismisses Needle's in-app Lock overlay only and does not replace macOS Secure Enclave / `loginwindow` / FileVault authentication.
3. **Brightness `DisplayServices` SPI & External DDC (Class B):** `Hardware.swift` dynamically loads `DisplayServices.framework` for built-in Apple displays and returns `nil` on external monitors that do not expose `DisplayServices` (avoiding fabricated values; third-party monitors require DDC/CI over I2C).
4. **Browser Media Sessions (Class B/C):** Private `MediaRemote.framework` is entitlement-restricted on modern macOS. `BrowserMediaProvider` checks `NSWorkspace.shared.runningApplications` before sending AppleEvents so closed browsers never launch, and handles Automation / JS-from-Apple-Events restrictions with cooldowns.
5. **System Audio Capture & Non-Destructive EQ (Class C/D):** `AudioCaptureManager` uses `ScreenCaptureKit` (`SCStream`, RAM-only buffers) for `BeatDetector`. `EqualizerEngine.modifiesSystemAudio` is `false` because system-wide EQ for Spotify/Apple Music requires a root-installed CoreAudio HAL `AudioServerPlugIn` virtual audio driver.

---

## 6. Build, Signing & DMG Packaging Pipeline

Defined in `Scripts/build-app.sh` and `Package.swift`:
1. **Compile:** `swiftc -O -module-cache-path /tmp/swift-module-cache -target arm64-apple-macosx14.0 Sources/Needle/*.swift` linking all 14 frameworks (`AppKit`, `SwiftUI`, `AVFoundation`, `CoreAudio`, `CoreLocation`, `EventKit`, `IOBluetooth`, `QuartzCore`, `ScreenCaptureKit`, `Accelerate`, `Vision`, `IOKit`, `UserNotifications`, `ServiceManagement`).
2. **Bundle Assembly:** Copies binary to `build/Needle.app/Contents/MacOS/Needle`, `Resources/Info.plist` (`1.4.0` / `140`) to `Contents/Info.plist`, writes `APPL????` `PkgInfo`, and generates `Needle.icns` via `Tools/MakeIcon.swift`.
3. **Signing:** Ad-hoc `codesign --force --deep --sign - "$APP"` + verification (`valid on disk`, `satisfies its Designated Requirement`). *(Production Developer ID distribution would additionally use `--options runtime`, entitlements, and `xcrun notarytool` notarization.)*
4. **DMG & Web Distribution:** `hdiutil create -volname "Needle" -srcfolder "$BUILD/dmg" -ov -format UDZO -quiet "$DMG"` produces `build/Needle.dmg` (`3,174,327` bytes / `3.0 MB`), copied to `web/download/Needle.dmg` and referenced in `web/download.html`.
