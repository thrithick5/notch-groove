# Needle — Complete Feature Inventory

> **Release Baseline:** `/Users/tharunhrithicksr/Documents/Needle` (`CFBundleShortVersionString` `1.4.0`, build `140`, macOS 14.0+, Apple Silicon `arm64`).  
> **Classification & Status Legend:**
> - **Class A** — Fully supported via public macOS APIs
> - **Class B** — Supported with platform or architectural limitations
> - **Class C** — Requires explicit user permission (TCC) or manual user setup
> - **Class D** — Not supported for third-party macOS apps (OS security / `loginwindow` / kernel boundaries)
> - **Status:** `TESTED` (automated unit-test coverage in `NeedleTests.swift`) | `IMPLEMENTED` (complete, requires manual GUI/hardware/live-TCC verification) | `BLOCKED` (macOS Class D platform boundary)

---

## Module A — Onboarding, Interactive Tour & Licensing

| Feature | Source File(s) | Class | Status | Notes |
|---|---|---|---|---|
| 7-step Onboarding & Interactive Notch Tour | `SetupWindow.swift`, `Model.swift` | A | TESTED | `OnboardingStep`: `welcome`, `connectMusic`, `permissions`, `pointAtNotch`, `clickIsland`, `dragCoverOut`, `andTheresMore` (`TC-001`–`TC-003`). |
| Connect Spotify / Apple Music / Browser access rows | `SetupWindow.swift`, `MusicMonitor.swift`, `MusicManager.swift` | C | IMPLEMENTED | `PlayerAccessRow` probes installation & Automation permission (`granted`, `denied`, `missing`, `unknown`) and adapts to Light/Dark appearance. |
| Live Permissions Step (`PermissionsManager`) | `SetupWindow.swift`, `PermissionsManager.swift` | C | TESTED | Displays live inspection states across all 8 TCC domains without auto-prompting at launch (`TC-070`). |
| Open at Login toggle (`SMAppService.mainApp`) | `AppDelegate.swift`, `SetupWindow.swift` | A | TESTED | Migrated to `ServiceManagement.SMAppService.mainApp` with graceful fallback outside `.app` bundles (`TC-004`). |
| Notch-growing Welcome Sheet | `WelcomeWindow.swift` | A | IMPLEMENTED | `WelcomeWindowController` animates out of the notch and respects `Settings.shared.effectiveReduceMotion`. |
| 48-hour Local Trial & Offline Checksum License | `License.swift`, `Tools/make-code.swift` | A | IMPLEMENTED | 16-char Base32 code validated with FNV-1a checksum; stored in Keychain (`com.needleapp.needle`). |

---

## Module B — Music Monitoring & Player Integrations

| Feature | Source File(s) | Class | Status | Notes |
|---|---|---|---|---|
| `MusicProvider` Protocol & `MusicManager` Abstraction | `MusicManager.swift`, `MusicMonitor.swift` | A | TESTED | Independent `SpotifyProvider`, `AppleMusicProvider`, `BrowserMediaProvider`, and `MusicPlayerExtraState` (`TC-053`, `TC-054`). |
| Spotify AppleScript polling + `DistributedNotificationCenter` | `MusicManager.swift`, `MusicMonitor.swift` | C | IMPLEMENTED | Reads `player state`, track, artist, album, duration, position, artwork URL, player volume, and transport/seek. |
| Apple Music AppleScript polling + `DistributedNotificationCenter` | `MusicManager.swift`, `MusicMonitor.swift` | C | IMPLEMENTED | Reads native `raw data of artwork 1` with iTunes Search fallback, `favorited`/`loved` sync, `sound volume`, and transport/seek. |
| Browser Media Playback Detection (Safari / Chrome / Arc) | `MusicManager.swift`, `MusicMonitor.swift`, `Model.swift` | B/C | TESTED | Maps `MusicProviderKind.browser` -> `MusicSource.browser` (`TC-053`, `TC-054`). Pre-checks running browsers so closed browsers never launch; enforces 90s per-bundle Automation cooldown. |
| Monotonic `PlaybackClock` interpolation (12 fps) | `MusicMonitor.swift` | A | TESTED | Absorbs micro-drift (`<= 0.35s`), snaps on seek (`> 0.35s`), freezes on pause, clamps `[0, duration]` (`TC-041`–`TC-045`). |
| Track Love / Like Sync, Explicit `E` Badge & Player Volume | `MusicManager.swift`, `MusicMonitor.swift`, `Island.swift`, `LockScreen.swift`, `SettingsWindow.swift` | B/C | TESTED | `isExplicit` and `sourceName` propagate through `MusicProviderSnapshot.toTrack()` (`TC-054`); UI wires `toggleLike()`, `E` badge, and volume slider. |
| System-wide `MediaRemote.framework` (all apps) | — | D | BLOCKED | Private framework restricted by entitlements on modern macOS; Needle uses public/sanctioned per-app AppleScript providers. |

---

## Module C — Notch Island

| Feature | Source File(s) | Class | Status | Notes |
|---|---|---|---|---|
| Hardware Notch Geometry Detection (`NotchMetrics`) | `Island.swift` | A | TESTED | Uses `NSScreen.safeAreaInsets.top` + `auxiliaryTopLeftArea`/`auxiliaryTopRightArea`; `IslandPanel.constrainFrameRect` preserves top-bezel bounds (`TC-047`). |
| Three Island States (`idle`, `peek`, `open`) | `Island.swift` | A | TESTED | `TC-005`, `TC-007`, `TC-008`, `TC-071`. Supports `hoverPeek`, `islandOpacity`, `islandCornerRadius`, `islandWidthScale`, `islandHeightScale`, `islandPositionOffset`, `islandAnimationIntensity`. |
| Compact Open & Big Open Modes + Swipe Navigation | `Island.swift` | A | TESTED | `TC-006`. Big Island supports horizontal swipe/scroll-wheel switching across enabled utility pages (`Calendar`, `Weather`, `Notes`, `Timer`, `Tasks`). |
| Big Island Utility Page Toggles & Idle Weather | `Island.swift`, `Model.swift` | A | IMPLEMENTED | Filters tabs by `islandShowsCalendar`, `islandShowsWeather`, `islandShowsNotes`, `islandShowsTimer`, `islandShowsTasks`; displays `islandWeatherWhenNothingPlays` when idle/peek. |
| Island Shape (`Classic` / `Floating`) & `On Top` Window Level | `Island.swift`, `Model.swift` | A | TESTED | `islandOnTop` switches level (`screenSaverWindow - 1` vs `.floating`/`.normal`) and `islandDisplay` / `showOnAllDisplays` manage multi-display panels. |
| Island Moments HUD (Volume/Brightness, Focus, Charging) & AirPods Banner | `Island.swift`, `VolumeBrightnessHUD.swift`, `Hardware.swift` | B | IMPLEMENTED | Edge Volume/Brightness HUD panels (`VolumeBrightnessHUDController`), Focus/Charging pills in Island, and transient `needleHeadphoneConnected` AirPods banner. |
| Island Devices (`HeadphoneDeviceInfo`) & Inline Sliders | `Island.swift`, `Hardware.swift` | B | TESTED | Displays Left/Right/Case/Main battery or `"Unavailable"` when `nil` without fabrication (`TC-064`). |
| Island Rim Beat Glow | `BeatGlow.swift`, `Island.swift` | A | TESTED | `IslandRimOverlayView` renders when `beatGlow && beatGlowStyle == 4` (`TC-025`). |
| Draggable Cover Out to Desktop & Camera Mirror | `Island.swift`, `CoverDrag.swift`, `CameraMirror.swift` | A/C | TESTED | Tour flags (`TC-003`) and safe non-prompting camera initialization (`TC-038`). |

---

## Module D — Desktop Modes & Lock Screen

| Feature | Source File(s) | Class | Status | Notes |
|---|---|---|---|---|
| 5 Desktop Styles (`Turntable`, `Sleeve`, `Aura`, `Lyrics`, `Live`) | `Desktop.swift` | A | TESTED | `TC-013`–`TC-015`. Multi-display `widgets`/`lyricWindows`/`wallpapers`, hover-draggable `desktopPositionX`/`Y`, `desktopSize`. |
| Desktop Overlay Lyrics (`Black`, `White`, `Cover`, `Aura`, `Live`) | `Desktop.swift`, `LyricStyles.swift` | A | IMPLEMENTED | Renders all 5 `lyricBackground` modes, `lyricBackgroundOpacity`, `lyricDisplay`, and full `LyricTheme` typography/motion settings. |
| Keep Screen On (`IOPMAssertionCreateWithName`) | `Desktop.swift`, `LockScreen.swift` | A | IMPLEMENTED | `ScreenKeepAwake` holds `kIOPMAssertionTypePreventUserIdleDisplaySleep` strictly while `lyricKeepScreenOn` is enabled and a lyrics/lock-lyrics stage is visible. |
| In-App Lock Screen Preview Stage (`player` / `cover` / `lyrics`) & 7 `ClockFace`s | `LockScreen.swift`, `SettingsWindow.swift` | A | TESTED | `TC-031`, `TC-050`. Wires `lockLeftButton` (Heart/Output), `lockLayoutStyle` (Mural/Cover), `bigCover`, and all 7 `ClockFace` pickers + `clockGlass`. |
| Real macOS Lock Screen (`loginwindow`) Overlay | `LockScreen.swift` | D | BLOCKED | macOS isolates `loginwindow` in a secure WindowServer context; third-party `NSWindow`s cannot render or receive input above `loginwindow` while locked. |

---

## Module E — Lyrics Engine & 14 Styles

| Feature | Source File(s) | Class | Status | Notes |
|---|---|---|---|---|
| LRCLIB API (`/api/get` + `/api/search` 404 fallback) | `Lyrics.swift` | A | IMPLEMENTED | Scores search candidates by sync status, duration proximity, and artist/title match; handles offline/network errors gracefully. |
| Local Lyrics Disk Cache (`CachedLyricsEntry`) | `Lyrics.swift` | A | TESTED | SHA256 JSON cache in `Application Support/Needle/LyricsCache/`, with `cacheSizeBytes()` and `clearCache()` (`TC-058`). |
| LRC Line & Word-Level (`<mm:ss.xx>`) Parser | `Lyrics.swift` | A | TESTED | `LRC.parseDetailed` distinguishes genuine `<mm:ss.xx>` word tags (`hasWordLevelTiming`) from character-weighted `LRC.splitWords` (`TC-020`, `TC-056`, `TC-057`). |
| All 14 Lyric Styles (`Lines`..`Wave`) & 5 Backgrounds | `LyricStyles.swift` | A | TESTED | `Lines`, `Big Words`, `Lens`, `Stars`, `Terminal`, `Chrome`, `Fly-Through`, `Tunnel`, `Spiral`, `Globe`, `Zoom`, `Waveform`, `Collage`, `Wave` (`TC-017`–`TC-019`). |

---

## Module F — Beat Glow & Audio DSP

| Feature | Source File(s) | Class | Status | Notes |
|---|---|---|---|---|
| System Audio Capture via `ScreenCaptureKit` | `AudioCaptureManager.swift` | C | IMPLEMENTED | `SCShareableContent` + `SCStream` (`capturesAudio = true`, `excludesCurrentProcessAudio = true`); silent `CGPreflightScreenCaptureAccess()` on launch; RAM-only. |
| Real-Time `Accelerate`/`vDSP` FFT & Beat Detector | `BeatDetector.swift` | A | TESTED | 2048-pt FFT, RMS, Bass/Mid/Treble, spectral-flux `beatPulse`, 24 `waveformBars`, and `needleAudioSpectrumUpdate` broadcast (`TC-055`). |
| 5 Beat Glow Styles (`Rim`, `Edges`, `Corners`, `Sides`, `Island Rim`) | `BeatGlow.swift`, `Island.swift` | A | TESTED | Multi-display `BeatGlowPanel` (`TC-025`–`TC-027`, `TC-048`), `beatGlowSensitivity`, `beatGlowSpeed`, and Reduce Motion support. |

---

## Module G & H — Live Wallpapers & Painted Wallpapers

| Feature | Source File(s) | Class | Status | Notes |
|---|---|---|---|---|
| 14 Live Wallpaper Scenes & GPU Canvas | `LiveWallpapers.swift`, `Desktop.swift` | A | TESTED | `Neon Sea`..`Ink Bloom` (`TC-016`), `intensity`, `beatSync`, `tint`, Reduce Motion drift, and strict visibility guard (`TC-051`, `TC-052`). |
| 96+ Painted Wallpapers, Categories, Tags & Favorites | `PaintedWallpapers.swift` | A | TESTED | 6 categories (`Landscapes`..`Minimal`), tags, `UserDefaults` favorites (`TC-035`, `TC-059`, `TC-060`), Retina PNG export/cache, and `catalog.json` pack loader (`TC-061`). |

---

## Module I, J, K, L, M, N — Equalizer, Keys, Hardware, Weather, Diary, Face Unlock & App Shell

| Feature | Source File(s) | Class | Status | Notes |
|---|---|---|---|---|
| 5-Band EQ Profile UI (`Sub`..`Air`, `-12..+12 dB`) | `EqualizerEngine.swift`, `SettingsWindow.swift` | A | TESTED | Clamping, double-click reset, `60–12000 Hz` specs, non-destructive (`modifiesSystemAudio == false`) (`TC-022`–`TC-024`, `TC-039`, `TC-040`). |
| System-Wide Audio EQ Processing (Spotify / Apple Music) | — | D | BLOCKED | No public macOS API intercepts other apps' audio streams without a root CoreAudio `AudioServerPlugIn` HAL driver. |
| Global Keystroke Tap (`Michael`) & Sound Profiles | `Michael.swift` | C | TESTED | Activates when `michaelEnabled || keyboardSoundsEnabled`, checks `AXIsProcessTrusted`/`CGPreflightListenEventAccess`, computes WPM, `Office`/`Retro`/`Off` + `keyVolume` (`TC-028`, `TC-029`). |
| Bluetooth / AirPods Battery (`HeadphoneDeviceInfo`) | `Hardware.swift` | B | TESTED | Parses `SPBluetoothDataType -json` & listens for `IOBluetoothDevice`/CoreAudio changes; keeps missing fields `nil` (`TC-064`). |
| Display Brightness (`DisplayServices` SPI) | `Hardware.swift` | B | IMPLEMENTED | Per-display `readBrightness(for:)` returns `nil` on unsupported external monitors; never fabricates values. |
| Weather (`MET Norway` + `Open-Meteo` fallback) | `Weather.swift` | A/C | TESTED | IP geolocation default, optional one-shot `CoreLocation`, manual city search (`WeatherCityResult`), `°C`/`°F` conversion (`TC-062`, `TC-063`). |
| EventKit Calendar, Island Notes, Tasks CRUD & Timer | `CalendarService.swift`, `Model.swift`, `Island.swift` | A/C | TESTED | `TC-009`–`TC-012`, `TC-036`, `TC-037`. |
| Listening Diary (`diary.json`) Analytics & Export | `Diary.swift`, `SettingsWindow.swift` | A | TESTED | `durationListened`, search, date filters (`today`/`week`/`month`/`all`), `topArtists`/`topTracks`, delete/prune, JSON & CSV export (`TC-065`–`TC-069`). |
| Vision FeaturePrint Face Unlock (Beta) | `FaceUnlock.swift` | C | IMPLEMENTED | `VNDetectFaceRectanglesRequest` + `VNGenerateImageFeaturePrintRequest` stored via `NSKeyedArchiver` in Keychain; zero image persistence. |
| True macOS `loginwindow` / Secure Enclave Face Unlock | — | D | BLOCKED | Third-party apps cannot unlock `loginwindow`, bypass FileVault, or access Secure Enclave face templates. |
| Searchable 18-Section Settings (`Dark`/`Light`/`System`) | `SettingsWindow.swift` | A | TESTED | Sidebar keyword search (`"MET Norway"`, `"Tunnel"`, `"Export"`), appearance adaptive palette, `resetToDefaults()` (`TC-034`, `TC-071`–`TC-073`). |
| `PermissionsManager` & `Info.plist` TCC Strings | `PermissionsManager.swift`, `Resources/Info.plist` | C | TESTED | All 8 TCC domains inspected without launch prompts (`TC-070`); 7 `Info.plist` usage keys verified (`TC-046`). |
| `UpdateManager` & Release Packaging (`1.4.0` / `140`) | `UpdateManager.swift`, `Package.swift`, `Scripts/build-app.sh` | A | TESTED | Version `1.4.0` (`140`), built-in release notes, semver check (`TC-074`), DMG build & `web/download.html` sync. |
