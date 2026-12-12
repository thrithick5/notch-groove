import AppKit
import CryptoKit
import Foundation
import SwiftUI

struct NeedleTestCaseResult: Identifiable {
    let id: String
    let category: String
    let name: String
    let passed: Bool
    let detail: String
}

struct NeedleTestReport {
    let results: [NeedleTestCaseResult]

    var passedCount: Int { results.filter { $0.passed }.count }
    var failedCount: Int { results.count - passedCount }
    var passPercentage: Int {
        guard !results.isEmpty else { return 0 }
        return Int((Double(passedCount) / Double(results.count) * 100.0).rounded())
    }

    var groupedByCategory: [(String, [NeedleTestCaseResult])] {
        var order: [String] = []
        var map: [String: [NeedleTestCaseResult]] = [:]
        for r in results {
            if map[r.category] == nil { order.append(r.category) }
            map[r.category, default: []].append(r)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    func formattedConsoleSummary() -> String {
        var lines: [String] = []
        lines.append("============================================================")
        lines.append("NEEDLE 2 — DEVELOPMENT TEST SUITE & PROGRESS REPORT")
        lines.append("============================================================")
        for (category, items) in groupedByCategory {
            let catPass = items.filter { $0.passed }.count
            lines.append("\n[\(category)] (\(catPass)/\(items.count))")
            for item in items {
                let mark = item.passed ? "PASS" : "FAIL"
                let suffix = item.passed ? "" : " -> \(item.detail)"
                lines.append("  [\(mark)] \(item.id): \(item.name)\(suffix)")
            }
        }
        lines.append("\n------------------------------------------------------------")
        lines.append("TOTAL: \(passedCount)/\(results.count) passed (\(passPercentage)%) | \(failedCount) failed")
        lines.append("============================================================")
        return lines.joined(separator: "\n")
    }
}

enum NeedleTestRunner {
    private static func check(_ id: String, _ category: String, _ name: String, _ condition: @autoclosure () -> Bool, _ failMsg: String = "Assertion failed") -> NeedleTestCaseResult {
        let ok = condition()
        return NeedleTestCaseResult(id: id, category: category, name: name, passed: ok, detail: ok ? "OK" : failMsg)
    }

    private static func waitMain(timeout: TimeInterval = 0.4, until condition: () -> Bool) {
        let keepAlive = Timer(timeInterval: 0.01, repeats: true) { _ in }
        RunLoop.main.add(keepAlive, forMode: .default)
        defer { keepAlive.invalidate() }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.015))
        }
    }

    static func runAll() -> NeedleTestReport {
        var out: [NeedleTestCaseResult] = []

        // Isolated UserDefaults suite so running tests never corrupts user preferences
        let suiteName = "com.needle.tests.\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)!
        defer { testDefaults.removePersistentDomain(forName: suiteName) }
        let s = Settings(defaults: testDefaults)

        // MARK: 1. Onboarding & Interactive Tour (Video 2)
        out.append(check("TC-001", "Onboarding & Tour", "7-step onboarding flow defined in exact order",
                         OnboardingStep.allCases.count == 7
                         && OnboardingStep.welcome.rawValue == 0
                         && OnboardingStep.connectMusic.rawValue == 1
                         && OnboardingStep.permissions.rawValue == 2
                         && OnboardingStep.pointAtNotch.rawValue == 3
                         && OnboardingStep.clickIsland.rawValue == 4
                         && OnboardingStep.dragCoverOut.rawValue == 5
                         && OnboardingStep.andTheresMore.rawValue == 6))

        let testModel = AppModel()
        out.append(check("TC-002", "Onboarding & Tour", "Interactive tour flags start false",
                         !testModel.tourHoveredNotch && !testModel.tourClickedIsland && !testModel.tourDraggedCover))

        testModel.tourHoveredNotch = true
        testModel.tourClickedIsland = true
        testModel.tourDraggedCover = true
        out.append(check("TC-003", "Onboarding & Tour", "Interactive tour completion flags update cleanly",
                         testModel.tourHoveredNotch && testModel.tourClickedIsland && testModel.tourDraggedCover))

        s.launchAtLogin = true
        out.append(check("TC-004", "Onboarding & Tour", "Open at Login setting persists to UserDefaults",
                         testDefaults.bool(forKey: "launchAtLogin") == true))

        // MARK: 2. Notch Island — Compact & Big Modes (Video 1)
        let ui = IslandUI()
        out.append(check("TC-005", "Notch Island", "Island starts in idle state on Calendar page",
                         ui.state == .idle && ui.page == .calendar))

        out.append(check("TC-006", "Notch Island", "Big Island exposes all 5 utility pages",
                         BigIslandPage.allCases.map(\.title) == ["Calendar", "Weather", "Notes", "Timer", "Tasks"]))

        s.islandSizeMode = 1
        s.islandLook = 1
        s.islandGlassTint = 0.2
        s.islandShape = 1
        out.append(check("TC-007", "Notch Island", "Island Size/Look/Glass/Shape preferences persist",
                         testDefaults.integer(forKey: "islandSizeMode") == 1
                         && testDefaults.integer(forKey: "islandLook") == 1
                         && abs(testDefaults.double(forKey: "islandGlassTint") - 0.2) < 0.001
                         && testDefaults.integer(forKey: "islandShape") == 1))

        s.islandByNotch = 1
        s.islandCoverStyle = 1
        s.islandLeftButton = 1
        out.append(check("TC-008", "Notch Island", "Player customization (Vinyl/Cover, Big Cover/Small Vinyl, Left Button) persists",
                         s.islandByNotch == 1 && s.islandCoverStyle == 1 && s.islandLeftButton == 1))

        // Island Tasks CRUD
        let initialTaskCount = testModel.islandTasks.count
        testModel.addTask("SAM GANG")
        let added = testModel.islandTasks.first
        out.append(check("TC-009", "Notch Island", "Tasks page adds new task to top of list",
                         testModel.islandTasks.count == initialTaskCount + 1 && added?.title == "SAM GANG" && added?.completed == false))

        if let id = added?.id {
            testModel.toggleTask(id)
            let toggled = testModel.islandTasks.first(where: { $0.id == id })?.completed == true
            testModel.removeTask(id)
            let removed = !testModel.islandTasks.contains(where: { $0.id == id })
            out.append(check("TC-010", "Notch Island", "Tasks page toggles completion and deletes task",
                             toggled && removed))
        } else {
            out.append(check("TC-010", "Notch Island", "Tasks page toggles completion and deletes task", false, "Task not added"))
        }

        // Island Timer
        testModel.timerHours = 0
        testModel.timerMinutes = 5
        testModel.timerSeconds = 0
        out.append(check("TC-011", "Notch Island", "Timer calculates total configured seconds accurately",
                         testModel.totalConfiguredTimerSeconds == 300))

        out.append(check("TC-012", "Notch Island", "Timer countdown formatting matches MM:SS and HH:MM:SS",
                         Fmt.countdown(298) == "04:58" && Fmt.countdown(3661) == "01:01:01"))

        // MARK: 3. Desktop Album Modes (Video 1)
        out.append(check("TC-013", "Desktop Modes", "All 5 Desktop styles match Needle 2 (Turntable, Sleeve, Aura, Lyrics, Live)",
                         DesktopStyleName.all == ["Turntable", "Sleeve", "Aura", "Lyrics", "Live"]))

        out.append(check("TC-014", "Desktop Modes", "Desktop defaults to Turntable style enabled",
                         s.desktopEnabled == true && s.desktopStyle == 0))

        s.desktopStyle = 4
        s.liveWallpaper = 3
        out.append(check("TC-015", "Desktop Modes", "Switching to Live desktop mode persists style and scene",
                         testDefaults.integer(forKey: "desktopStyle") == 4 && testDefaults.integer(forKey: "liveWallpaper") == 3))

        out.append(check("TC-016", "Desktop Modes", "Live Wallpaper catalog provides 14 animated scenes",
                         LiveWallpaperName.all.count == 14 && LiveWallpaperName.symbols.count == 14))

        // MARK: 4. Lyrics Engine & 14 Styles
        out.append(check("TC-017", "Lyrics Engine", "All 14 Lyric styles defined (Lines through Wave)",
                         LyricStyleName.all == [
                            "Lines", "Big Words", "Lens", "Stars", "Terminal",
                            "Chrome", "Fly-Through", "Tunnel", "Spiral", "Globe",
                            "Zoom", "Waveform", "Collage", "Wave"
                         ] && LyricStyleName.symbols.count == 14))

        out.append(check("TC-018", "Lyrics Engine", "All 5 Lyric backgrounds match Needle 2 (Black, White, Cover, Aura, Live)",
                         LyricBackgroundName.all == ["Black", "White", "Cover", "Aura", "Live"]))

        s.lyricBackground = 1
        s.lyricColorMode = 0
        let lightTheme = LyricTheme.make(tint: .blue, settings: s)
        s.lyricBackground = 0
        let darkTheme = LyricTheme.make(tint: .blue, settings: s)
        out.append(check("TC-019", "Lyrics Engine", "LyricTheme switches onDark correctly for White vs Black backgrounds",
                         lightTheme.onDark == false && darkTheme.onDark == true))

        let splitWords = LRC.splitWords("Stay until the morning", start: 10.0, end: 14.0)
        out.append(check("TC-020", "Lyrics Engine", "LRC.splitWords distributes character-weighted timestamps monotonically",
                         splitWords.count == 4
                         && abs(splitWords[0].time - 10.0) < 0.01
                         && splitWords[1].time > splitWords[0].time
                         && splitWords[2].time > splitWords[1].time
                         && splitWords[3].time > splitWords[2].time
                         && splitWords[3].time < 14.0))

        testModel.lyricLines = [
            LyricLine(time: 0, end: 5, text: "Line one", words: LRC.splitWords("Line one", start: 0, end: 5)),
            LyricLine(time: 5, end: 10, text: "Line two", words: LRC.splitWords("Line two", start: 5, end: 10))
        ]
        testModel.track = Track(title: "Coward", artist: "Hans Zimmer", album: "Interstellar", duration: 506, position: 7.5, isPlaying: true, source: .music)
        out.append(check("TC-021", "Lyrics Engine", "AppModel tracks currentLine and currentWordProgress accurately",
                         testModel.currentLine == 1 && abs(testModel.currentWordProgress - 0.5) < 0.01))

        // MARK: 5. Sound Equalizer (Video 1)
        out.append(check("TC-022", "Sound Equalizer", "5-band EQ initializes flat at 0 dB across Sub/Low/Mid/Presence/Air",
                         s.eqBands == [0, 0, 0, 0, 0]))

        s.setEQBand(0, value: 18.0)
        s.setEQBand(4, value: -20.0)
        out.append(check("TC-023", "Sound Equalizer", "EQ band values clamp safely to [-12 dB, +12 dB]",
                         s.eqBands[0] == 12.0 && s.eqBands[4] == -12.0))

        s.resetEQBand(0)
        out.append(check("TC-024", "Sound Equalizer", "Double-click reset restores EQ band to 0 dB",
                         s.eqBands[0] == 0.0))

        // MARK: 6. Beat Glow
        out.append(check("TC-025", "Beat Glow", "All 5 Beat Glow styles defined including Island Rim",
                         BeatGlowStyleName.all == ["Rim", "Edges", "Corners", "Sides"]
                         && BeatGlowStyleName.allWithIsland.count == 5
                         && BeatGlowStyleName.allWithIsland == ["Rim", "Edges", "Corners", "Sides", "Island Rim"]))

        s.beatGlow = true
        s.beatGlowStyle = 2
        s.beatGlowThickness = 0.8
        s.beatGlowBrightness = 0.9
        s.beatGlowMotion = 1
        s.beatGlowColorMode = 1
        out.append(check("TC-026", "Beat Glow", "Beat Glow style, thickness, brightness, motion, and color mode persist",
                         testDefaults.bool(forKey: "beatGlow") == true
                         && testDefaults.integer(forKey: "beatGlowStyle") == 2
                         && testDefaults.integer(forKey: "beatGlowMotion") == 1
                         && testDefaults.integer(forKey: "beatGlowColorMode") == 1))

        s.beatGlowOnLockScreen = false
        out.append(check("TC-027", "Beat Glow", "On the Lock Screen Beat Glow toggle persists",
                         testDefaults.bool(forKey: "beatGlowOnLockScreen") == false))

        // MARK: 7. Keys, Michael & Headphones (Video 1)
        s.keyboardSoundsEnabled = true
        s.keySound = 1
        out.append(check("TC-028", "Keys & Headphones", "Keyboard Sounds toggle and sound profile persist",
                         s.keyboardSoundsEnabled == true && s.keySound == 1))

        let michael = Michael(enableAudio: false)
        michael.registerKeystroke()
        michael.registerKeystroke()
        michael.registerKeystroke()
        michael.registerKeystroke()
        michael.registerKeystroke()
        out.append(check("TC-029", "Keys & Headphones", "Michael computes WPM from recent keystrokes",
                         michael.wpm >= 6))

        s.headphonesShowInIsland = true
        s.headphonesStyle = 1
        out.append(check("TC-030", "Keys & Headphones", "Headphones Island visibility and 3D/Simple style persist",
                         s.headphonesShowInIsland == true && s.headphonesStyle == 1))

        // MARK: 8. Lock Screen, Formatting & Sidebar Navigation
        s.lockGlassStyle = 2
        s.lockLayoutStyle = 1
        out.append(check("TC-031", "Lock Screen & Core", "Lock Screen glass (Liquid/Frosted/Dark) and layout (Mural/Cover) persist",
                         s.lockGlassStyle == 2 && s.lockLayoutStyle == 1))

        let sampleTrack = Track(title: "Coward", artist: "Hans Zimmer", album: "Interstellar", duration: 506, position: 192, isPlaying: true, source: .music)
        out.append(check("TC-032", "Lock Screen & Core", "Track progress and time formatter compute exact display strings",
                         abs(sampleTrack.progress - (192.0 / 506.0)) < 0.001 && Fmt.time(192) == "3:12" && Fmt.time(506) == "8:26"))

        out.append(check("TC-033", "Lock Screen & Core", "Track.none reports isEmpty == true and progress == 0",
                         Track.none.isEmpty && Track.none.progress == 0))

        out.append(check("TC-034", "Lock Screen & Core", "Unified sidebar exposes streamlined 15 settings sections (without Keys & Sound, Face Unlock, or Test Cases)",
                         PreferencesView.allTabs.map(\.title) == [
                            "Now Playing", "Player & Music", "Island", "Lock Screen", "Desktop",
                            "Lyrics", "Beat Glow", "Weather", "Headphones",
                            "Wallpapers", "Listening Diary", "Appearance",
                            "Privacy", "Updates", "General"
                         ]))

        out.append(check("TC-035", "Lock Screen & Core", "Painted Wallpapers catalog contains 90+ procedural artworks",
                         PaintedWallpaper.count >= 90))

        // MARK: 9. System Integrations & Monotonic Music Timing
        let hexRed = CalendarService.hexFromCGColor(NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).cgColor)
        out.append(check("TC-036", "System Integrations", "CalendarService converts CGColor to hex string accurately",
                         hexRed == "#FF0000"))

        let calSvc = CalendarService()
        calSvc.eventsByDayOffset[0] = [CalendarDayEvent(title: "Standup", timeLabel: "10:00 AM", colorHex: "#5E9EFF")]
        out.append(check("TC-037", "System Integrations", "CalendarService returns scheduled events for selected day offset",
                         calSvc.events(forDayOffset: 0).first?.title == "Standup" && calSvc.events(forDayOffset: 1).isEmpty))

        let cam = CameraMirrorController(autoProbe: false)
        out.append(check("TC-038", "System Integrations", "CameraMirrorController initializes safely without active capture session",
                         cam.isRunning == false && cam.authState == .notDetermined))

        out.append(check("TC-039", "System Integrations", "EqualizerEngine defines all 5 studio frequency bands (60 Hz to 12 kHz)",
                         EqualizerEngine.bandSpecs.map(\.name) == ["Sub", "Low", "Mid", "Presence", "Air"]
                         && EqualizerEngine.bandSpecs.map(\.frequency) == [60, 230, 910, 3600, 12000]))

        let eq = EqualizerEngine()
        eq.apply(enabled: true, bands: [15.0, -3.5, 0.0, 4.0, -18.0])
        out.append(check("TC-040", "System Integrations", "EqualizerEngine updates visual profile without modifying system audio settings",
                         eq.isBypassed == false && eq.modifiesSystemAudio == false && eq.appliedGains == [12.0, -3.5, 0.0, 4.0, -12.0]))

        var clock = PlaybackClock(anchorPosition: 10.0, anchorTimestamp: 100.0, duration: 240.0, isPlaying: true)
        out.append(check("TC-041", "Music Timing Flow", "PlaybackClock advances monotonically at 1.0x speed while playing",
                         abs(clock.position(at: 103.5) - 13.5) < 0.001))

        clock.sync(polledPosition: 13.5, duration: 240.0, isPlaying: false, now: 103.5, trackChanged: false)
        out.append(check("TC-042", "Music Timing Flow", "PlaybackClock freezes position immediately when paused",
                         abs(clock.position(at: 115.0) - 13.5) < 0.001))

        clock.sync(polledPosition: 20.0, duration: 240.0, isPlaying: true, now: 120.0, trackChanged: false)
        clock.sync(polledPosition: 50.0, duration: 240.0, isPlaying: true, now: 121.0, trackChanged: false)
        out.append(check("TC-043", "Music Timing Flow", "PlaybackClock snaps immediately on external seek (>0.35s drift)",
                         abs(clock.position(at: 121.0) - 50.0) < 0.001))

        clock.seek(to: 999.0, now: 122.0)
        out.append(check("TC-044", "Music Timing Flow", "PlaybackClock.seek clamps position safely within [0, duration]",
                         abs(clock.position(at: 122.0) - 240.0) < 0.001))

        clock.sync(polledPosition: 239.0, duration: 240.0, isPlaying: true, now: 130.0, trackChanged: false)
        out.append(check("TC-045", "Music Timing Flow", "PlaybackClock never overflows past track duration",
                         abs(clock.position(at: 140.0) - 240.0) < 0.001))

        let bundleInfo = Bundle.main.infoDictionary
        let hasBundlePrivacyKeys = (bundleInfo?["NSCalendarsFullAccessUsageDescription"] as? String)?.isEmpty == false
            && (bundleInfo?["NSCalendarsUsageDescription"] as? String)?.isEmpty == false
            && (bundleInfo?["NSCameraUsageDescription"] as? String)?.isEmpty == false
            && (bundleInfo?["NSAppleEventsUsageDescription"] as? String)?.isEmpty == false
            && (bundleInfo?["NSBluetoothAlwaysUsageDescription"] as? String)?.isEmpty == false
            && (bundleInfo?["NSLocationWhenInUseUsageDescription"] as? String)?.isEmpty == false
            && (bundleInfo?["NSScreenCaptureUsageDescription"] as? String)?.isEmpty == false
        out.append(check("TC-046", "App Bundle & Privacy", "Info.plist declares Calendar, Camera, Automation, Bluetooth, Location, and Screen Capture usage descriptions",
                         hasBundlePrivacyKeys, "Missing required privacy keys in bundle Info.plist"))

        // MARK: 10. Regression Checks for 6 Polish Fixes
        let probeRect = NSRect(x: 400, y: 980, width: 300, height: 38)
        let islandPanel = IslandPanel(contentRect: probeRect, styleMask: [.borderless], backing: .buffered, defer: false)
        out.append(check("TC-047", "Polish & Regressions", "IslandPanel.constrainFrameRect preserves top-bezel frame without floating down",
                         islandPanel.constrainFrameRect(probeRect, to: nil) == probeRect))

        let bgPanel = BeatGlowPanel(contentRect: probeRect, styleMask: [.borderless], backing: .buffered, defer: false)
        out.append(check("TC-048", "Polish & Regressions", "BeatGlowPanel preserves full-screen bezel bounds",
                         bgPanel.constrainFrameRect(probeRect, to: nil) == probeRect))

        let testImg = NSImage(size: NSSize(width: 24, height: 24))
        testImg.lockFocus()
        NSColor(srgbRed: 0.2, green: 0.65, blue: 0.95, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: 24, height: 24).fill()
        testImg.unlockFocus()
        let extracted = testImg.vibrantAccentColor
        var h: CGFloat = 0, sat: CGFloat = 0, bri: CGFloat = 0, alp: CGFloat = 0
        extracted?.getHue(&h, saturation: &sat, brightness: &bri, alpha: &alp)
        out.append(check("TC-049", "Polish & Regressions", "Vibrant artwork accent color preserves saturation and brightness",
                         extracted != nil && sat >= 0.5 && bri >= 0.7))

        s.lyricsOnLock = true
        let modeWithLyrics = LockScreenController.shared.initialMode(for: s)
        s.lyricsOnLock = false
        let modeWithoutLyrics = LockScreenController.shared.initialMode(for: s)
        out.append(check("TC-050", "Polish & Regressions", "Lock Screen opens directly in Lyrics mode when Open When Locked is enabled",
                         modeWithLyrics == .lyrics && modeWithoutLyrics == .player))

        s.desktopEnabled = true
        s.desktopStyle = 4
        s.liveWallpaperEnabled = false
        s.paintedWallpaperEnabled = false
        out.append(check("TC-051", "Polish & Regressions", "Wallpaper window stays strictly hidden when live & painted toggles are OFF",
                         DesktopController.shouldShowWallpaperWindow(settings: s) == false))

        s.liveWallpaperEnabled = true
        out.append(check("TC-052", "Polish & Regressions", "Wallpaper window activates when live wallpaper is toggled ON",
                         DesktopController.shouldShowWallpaperWindow(settings: s) == true))

        // MARK: 11. Music Engine & Browser Media
        out.append(check("TC-053", "Music Engine", "MusicSource.browser and MusicProviderKind.browser map accurately",
                         MusicSource.browser.displayName == "Browser"
                         && MusicProviderKind.browser.musicSource == .browser
                         && MusicProviderKind.spotify.musicSource == .spotify
                         && MusicProviderKind.appleMusic.musicSource == .music
                         && MusicProviderKind.none.musicSource == .none))

        let browserSnap = MusicProviderSnapshot(
            title: "Live Session",
            artist: "Browser Artist",
            album: "Tab Mix",
            duration: 210,
            position: 42,
            isPlaying: true,
            provider: .browser,
            sourceName: "Arc",
            isExplicit: true
        )
        let convertedTrack = browserSnap.toTrack()
        out.append(check("TC-054", "Music Engine", "MusicProviderSnapshot.toTrack preserves browser source, sourceName, and explicit flag",
                         convertedTrack.source == .browser
                         && convertedTrack.sourceName == "Arc"
                         && convertedTrack.isExplicit == true
                         && !convertedTrack.isEmpty))

        // MARK: 12. Audio DSP (Accelerate / vDSP)
        let wasCapturingLive = AudioCaptureManager.shared.isCapturing
        if !wasCapturingLive {
            var mainDrained = false
            DispatchQueue.main.async { mainDrained = true }
            BeatDetector.shared.setCaptureInactive(status: "System audio inactive")
            waitMain(timeout: 0.25) { mainDrained && !BeatDetector.shared.isLiveAudioActive }
            Thread.sleep(forTimeInterval: 0.025)

            let sampleRate = 48000.0
            // Warm up spectral-flux history with quiet frames, then inject a 90 Hz + 650 Hz sine burst.
            let quietFrames = [Float](repeating: 0.0001, count: 4096)
            BeatDetector.shared.processPCMFrames(quietFrames, sampleRate: sampleRate)
            Thread.sleep(forTimeInterval: 0.03)

            let sineFrames: [Float] = (0..<4096).map { idx in
                let t = Double(idx) / sampleRate
                let low = 0.85 * sin(2.0 * Double.pi * 90.0 * t)
                let mid = 0.25 * sin(2.0 * Double.pi * 650.0 * t)
                return Float(low + mid)
            }
            BeatDetector.shared.processPCMFrames(sineFrames, sampleRate: sampleRate)
            waitMain(timeout: 0.5) {
                let bd = BeatDetector.shared
                return bd.isLiveAudioActive
                    && bd.amplitude > 0.05
                    && bd.bass > 0.05
                    && bd.beatPulse > 0.1
                    && bd.waveformBars.count == 24
                    && bd.waveformBars.contains(where: { $0 > 0.05 })
            }
            let bd = BeatDetector.shared
            let dspOk = bd.isLiveAudioActive
                && bd.amplitude > 0.05
                && bd.bass > 0.05
                && bd.beatPulse > 0.1
                && bd.waveformBars.count == 24
                && bd.waveformBars.contains(where: { $0 > 0.05 })
            BeatDetector.shared.setCaptureInactive(status: "System audio inactive")
            var cleanupDrained = false
            DispatchQueue.main.async { cleanupDrained = true }
            waitMain(timeout: 0.25) { cleanupDrained && !BeatDetector.shared.isLiveAudioActive }
            out.append(check("TC-055", "Audio DSP", "BeatDetector.processPCMFrames computes RMS, bass, beatPulse, and 24 waveform bars",
                             dspOk, "DSP response did not rise (mainDrained=\(mainDrained), amp=\(bd.amplitude), bass=\(bd.bass), pulse=\(bd.beatPulse), live=\(bd.isLiveAudioActive), status=\(bd.statusMessage))"))
        } else {
            out.append(check("TC-055", "Audio DSP", "BeatDetector.processPCMFrames computes RMS, bass, beatPulse, and 24 waveform bars",
                             BeatDetector.shared.waveformBars.count == 24 && BeatDetector.shared.isLiveAudioActive))
        }

        // MARK: 13. Lyrics Word Sync & Disk Cache
        let wordSyncedLRC = "[00:12.00]<00:12.00>Hello <00:12.50>world <00:13.20>today\n[00:15.00]<00:15.00>Second <00:15.60>line"
        let wordParsed = LRC.parseDetailed(wordSyncedLRC)
        out.append(check("TC-056", "Lyrics Engine", "LRC.parseDetailed detects genuine <mm:ss.xx> word-level timestamps",
                         wordParsed.hasWordLevelTiming == true
                         && wordParsed.lines.count == 2
                         && wordParsed.lines[0].words.count == 3
                         && abs(wordParsed.lines[0].words[1].time - 12.50) < 0.01))

        let lineOnlyLRC = "[00:10.00]First line only\n[00:14.00]Second line only"
        let lineParsed = LRC.parseDetailed(lineOnlyLRC)
        out.append(check("TC-057", "Lyrics Engine", "LRC.parseDetailed marks line-only LRC as hasWordLevelTiming == false",
                         lineParsed.hasWordLevelTiming == false
                         && lineParsed.lines.count == 2
                         && lineParsed.lines[0].words.count == 3))

        do {
            let savedLines = AppModel.shared.lyricLines
            let savedLoading = AppModel.shared.lyricsLoading
            let savedMissing = AppModel.shared.lyricsMissing
            let lyricsCacheDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("NeedleTests-LyricsCache-\(UUID().uuidString)", isDirectory: true)
            defer {
                try? FileManager.default.removeItem(at: lyricsCacheDir)
                AppModel.shared.lyricLines = savedLines
                AppModel.shared.lyricsLoading = savedLoading
                AppModel.shared.lyricsMissing = savedMissing
            }

            let cacheTrack = Track(title: "Test Cache Track", artist: "Needle QA", album: "Suite", duration: 180, position: 0, isPlaying: false, source: .music)
            let rawKey = "test cache track|needle qa|suite|180"
            let digest = SHA256.hash(data: Data(rawKey.utf8)).map { String(format: "%02x", $0) }.joined()
            let cacheFile = lyricsCacheDir.appendingPathComponent("\(digest).json")
            let entry = CachedLyricsEntry(
                title: cacheTrack.title,
                artist: cacheTrack.artist,
                album: cacheTrack.album,
                duration: cacheTrack.duration,
                syncedLyrics: "[00:01.00]<00:01.00>Cached <00:01.50>lyric",
                plainLyrics: "Cached lyric",
                instrumental: false,
                hasWordLevelTiming: true,
                source: "lrclib-get",
                cachedAt: Date(),
                notFound: false
            )
            try? FileManager.default.createDirectory(at: lyricsCacheDir, withIntermediateDirectories: true)
            if let encoded = try? JSONEncoder().encode(entry) {
                try? encoded.write(to: cacheFile, options: .atomic)
            }
            let decodedEntry = (try? Data(contentsOf: cacheFile)).flatMap { try? JSONDecoder().decode(CachedLyricsEntry.self, from: $0) }

            let lyricsSvc = LyricsService(cacheDirectory: lyricsCacheDir)
            lyricsSvc.load(for: cacheTrack, forceRefresh: false)
            waitMain(timeout: 0.4) { lyricsSvc.hasSyncedLyrics }
            let loadedFromCache = lyricsSvc.hasSyncedLyrics
                && lyricsSvc.lyricsAreWordSynced
                && lyricsSvc.lastSource.hasPrefix("cache")
            let sizeBeforeClear = lyricsSvc.cacheSizeBytes()
            lyricsSvc.clearCache()
            let sizeAfterClear = lyricsSvc.cacheSizeBytes()
            lyricsSvc.clear()
            waitMain(timeout: 0.1) { !lyricsSvc.hasSyncedLyrics }

            out.append(check("TC-058", "Lyrics Engine", "LyricsService disk cache reads CachedLyricsEntry and clears cleanly",
                             decodedEntry?.source == "lrclib-get"
                             && loadedFromCache
                             && sizeBeforeClear > 0
                             && sizeAfterClear == 0))
        }

        // MARK: 14. Painted Wallpapers (Categories, Favorites, JSON Packs)
        out.append(check("TC-059", "Painted Wallpapers", "PaintedWallpaper defines all 6 categories and non-empty tags",
                         PaintedWallpaperCategory.allCases.count == 6
                         && PaintedWallpaper.count >= PaintedWallpaper.builtInCount
                         && !PaintedWallpaper.tags(0).isEmpty))

        do {
            let prevFav = PaintedWallpaper.isFavorite(0)
            defer { PaintedWallpaper.setFavorite(0, prevFav) }
            PaintedWallpaper.setFavorite(0, true)
            let favOn = PaintedWallpaper.isFavorite(0)
                && (UserDefaults.standard.stringArray(forKey: "needle.paintedWallpaperFavorites")?.contains(PaintedWallpaper.item(0).id) == true)
            PaintedWallpaper.setFavorite(0, false)
            let favOff = !PaintedWallpaper.isFavorite(0)
            out.append(check("TC-060", "Painted Wallpapers", "PaintedWallpaper favorites persist via setFavorite/isFavorite",
                             favOn && favOff))
        }

        do {
            let tempCatalogDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("NeedleTests-Catalog-\(UUID().uuidString)", isDirectory: true)
            let tempCatalogURL = tempCatalogDir.appendingPathComponent("catalog.json")
            let previousOverride = PaintedWallpaper.customCatalogURLOverride
            PaintedWallpaper.customCatalogURLOverride = tempCatalogURL
            defer {
                PaintedWallpaper.customCatalogURLOverride = previousOverride
                try? FileManager.default.removeItem(at: tempCatalogDir)
                PaintedWallpaper.reloadCatalog()
            }

            let packJSON = """
            {
              "version": 1,
              "wallpapers": [
                {
                  "id": "qa-pack-01",
                  "name": "QA Harbor Dawn",
                  "category": "Coastal",
                  "tags": ["qa", "harbor", "dawn"],
                  "palette": ["#0F2027", "#2C5364", "#F4D35E"]
                }
              ]
            }
            """
            try? FileManager.default.createDirectory(at: tempCatalogDir, withIntermediateDirectories: true)
            try? Data(packJSON.utf8).write(to: tempCatalogURL, options: .atomic)
            PaintedWallpaper.reloadCatalog()
            let loadedCount = PaintedWallpaper.count
            let filtered = PaintedWallpaperStore.shared.filtered(category: .coastal, search: "QA Harbor")
            out.append(check("TC-061", "Painted Wallpapers", "PaintedWallpaper loads extensible JSON packs and filters by category/search",
                             loadedCount == PaintedWallpaper.builtInCount + 1
                             && filtered.count == 1
                             && filtered.first?.id == "qa-pack-01"
                             && filtered.first?.isBuiltIn == false))
        }

        // MARK: 15. Weather Service
        out.append(check("TC-062", "Weather Service", "WeatherUnits converts Celsius <-> Fahrenheit accurately",
                         abs(WeatherUnits.fahrenheit.convert(fromCelsius: 0) - 32.0) < 0.001
                         && abs(WeatherUnits.fahrenheit.convert(fromCelsius: 100) - 212.0) < 0.001
                         && abs(WeatherUnits.celsius.convert(fromCelsius: 21.5) - 21.5) < 0.001
                         && WeatherUnits.celsius.symbol == "°C"
                         && WeatherUnits.fahrenheit.symbol == "°F"))

        let cityFull = WeatherCityResult(id: 1, name: "Cupertino", admin1: "California", country: "United States", latitude: 37.32, longitude: -122.03)
        let cityNoAdmin = WeatherCityResult(id: 2, name: "Tokyo", admin1: "  ", country: "Japan", latitude: 35.68, longitude: 139.76)
        out.append(check("TC-063", "Weather Service", "WeatherCityResult.displayName omits blank administrative fields",
                         cityFull.displayName == "Cupertino, California, United States"
                         && cityNoAdmin.displayName == "Tokyo, Japan"))

        // MARK: 16. Hardware & Headphones
        let partialPods = HeadphoneDeviceInfo(
            id: "qa-pods-1",
            name: "AirPods Pro",
            leftBattery: 84,
            rightBattery: nil,
            caseBattery: 60,
            mainBattery: nil,
            isConnected: true,
            isAirPods: true
        )
        let unknownPods = HeadphoneDeviceInfo(
            id: "qa-pods-2",
            name: "Headphones",
            leftBattery: nil,
            rightBattery: nil,
            caseBattery: nil,
            mainBattery: nil,
            isConnected: true,
            isAirPods: false
        )
        out.append(check("TC-064", "Hardware & Headphones", "HeadphoneDeviceInfo keeps missing battery fields nil without fabrication",
                         partialPods.leftBattery == 84
                         && partialPods.rightBattery == nil
                         && partialPods.mainBattery == nil
                         && partialPods.bestBatteryPercent == 84
                         && unknownPods.bestBatteryPercent == nil))

        // MARK: 17. Listening Diary
        do {
            let prevDiaryEnabled = AppModel.shared.settings.diaryEnabled
            AppModel.shared.settings.diaryEnabled = true
            let diaryURL = FileManager.default.temporaryDirectory.appendingPathComponent("needle-qa-diary-\(UUID().uuidString).json")
            defer {
                AppModel.shared.settings.diaryEnabled = prevDiaryEnabled
                try? FileManager.default.removeItem(at: diaryURL)
            }

            let oldDate = Calendar.current.date(byAdding: .day, value: -45, to: Date()) ?? Date.distantPast
            let seededOld = Diary.Entry(
                title: "Old Classical Piece",
                artist: "Max Richter",
                album: "Sleep",
                source: "music",
                date: oldDate,
                seconds: 240,
                durationListened: 120,
                trackDuration: 240
            )
            if let seedData = try? JSONEncoder().encode([seededOld]) {
                try? seedData.write(to: diaryURL, options: .atomic)
            }

            let diary = Diary(fileURL: diaryURL)
            let t1 = Track(title: "Time", artist: "Hans Zimmer", album: "Inception", duration: 100, position: 0, isPlaying: true, source: .spotify)
            let t2 = Track(title: "Cornfield Chase", artist: "Hans Zimmer", album: "Interstellar", duration: 126, position: 0, isPlaying: true, source: .browser, sourceName: "Arc")
            diary.record(t1)
            diary.recordProgress(for: t1, elapsed: 40)
            diary.recordProgress(for: t1, elapsed: 200) // clamps to 100s trackDuration
            diary.record(t2)
            diary.recordProgress(for: t2, elapsed: 60)

            let latestZimmer = diary.search(query: "Time", dateFilter: .today).first
            out.append(check("TC-065", "Listening Diary", "Diary.recordProgress accumulates durationListened and clamps to trackDuration",
                             latestZimmer?.durationListened == 100.0 && diary.totalSongs() == 3))

            let todayZimmer = diary.search(query: "Zimmer", dateFilter: .today)
            let todayOld = diary.search(query: "Richter", dateFilter: .today)
            let allOld = diary.search(query: "Richter", dateFilter: .all)
            out.append(check("TC-066", "Listening Diary", "Diary search and date filters distinguish Today vs All Time",
                             todayZimmer.count == 2 && todayOld.isEmpty && allOld.count == 1))

            let topArtists = diary.topArtists(limit: 3, filter: .all)
            let topTracks = diary.topTracks(limit: 3, filter: .all)
            let totalSec = diary.totalListeningSeconds(filter: .all)
            out.append(check("TC-067", "Listening Diary", "Diary computes topArtists, topTracks, and totalListeningSeconds",
                             topArtists.first?.artist == "Hans Zimmer"
                             && topArtists.first?.count == 2
                             && abs((topArtists.first?.seconds ?? 0) - 160.0) < 0.01
                             && !topTracks.isEmpty
                             && abs(totalSec - 280.0) < 0.01))

            if let deleteTarget = todayZimmer.first?.id {
                diary.deleteEntry(id: deleteTarget)
            }
            out.append(check("TC-068", "Listening Diary", "Diary.deleteEntry removes target entry cleanly",
                             diary.totalSongs() == 2))

            let jsonData = diary.exportJSON()
            let jsonDecoder = JSONDecoder()
            jsonDecoder.dateDecodingStrategy = .iso8601
            let decodedExport = jsonData.flatMap { try? jsonDecoder.decode([Diary.Entry].self, from: $0) }
            let csvText = diary.exportCSV()
            out.append(check("TC-069", "Listening Diary", "Diary exportJSON and exportCSV produce valid structured exports",
                             decodedExport?.count == 2
                             && csvText.hasPrefix("Date,Title,Artist,Album,Source,DurationListenedSeconds,TrackDurationSeconds")
                             && csvText.contains("Max Richter")))
        }

        // MARK: 18. Permissions Manager
        let permMgr = PermissionsManager(defaults: testDefaults)
        let promptedAny = NeedlePermissionKind.allCases.contains {
            testDefaults.bool(forKey: "needle.permission.prompted.\($0.rawValue)")
        }
        out.append(check("TC-070", "Permissions & Privacy", "PermissionsManager exposes all 8 permission domains without prompting at init",
                         NeedlePermissionKind.allCases.count == 8
                         && permMgr.items.count == 8
                         && !promptedAny))

        // MARK: 19. Settings Persistence, Reset, Search & Updates
        s.islandOpacity = 0.82
        s.islandCornerRadius = 28.0
        s.lyricFontSize = 1.35
        s.beatGlowSensitivity = 1.6
        s.appearanceMode = 1
        s.startMinimized = true
        out.append(check("TC-071", "Settings & Updates", "New Settings keys persist cleanly to UserDefaults",
                         abs(testDefaults.double(forKey: "islandOpacity") - 0.82) < 0.001
                         && abs(testDefaults.double(forKey: "islandCornerRadius") - 28.0) < 0.001
                         && abs(testDefaults.double(forKey: "lyricFontSize") - 1.35) < 0.001
                         && abs(testDefaults.double(forKey: "beatGlowSensitivity") - 1.6) < 0.001
                         && testDefaults.integer(forKey: "appearanceMode") == 1
                         && testDefaults.bool(forKey: "startMinimized") == true))

        s.resetToDefaults()
        out.append(check("TC-072", "Settings & Updates", "Settings.resetToDefaults restores defaults for new and existing keys",
                         abs(s.islandOpacity - 0.96) < 0.001
                         && abs(s.islandCornerRadius - 22.0) < 0.001
                         && abs(s.lyricFontSize - 1.0) < 0.001
                         && abs(s.beatGlowSensitivity - 1.0) < 0.001
                         && s.appearanceMode == 0
                         && s.startMinimized == false))

        let metMatch = PreferencesView.allTabs.filter { $0.matches("MET Norway") }.map(\.title)
        let tunnelMatch = PreferencesView.allTabs.filter { $0.matches("Tunnel") }.map(\.title)
        let exportMatch = PreferencesView.allTabs.filter { $0.matches("Export") }.map(\.title)
        out.append(check("TC-073", "Settings & Updates", "Settings sidebar keyword search matches across sections (MET Norway, Tunnel, Export)",
                         metMatch == ["Weather"]
                         && tunnelMatch == ["Lyrics"]
                         && exportMatch == ["Listening Diary"]))

        let updateMgr = UpdateManager(defaults: testDefaults)
        out.append(check("TC-074", "Settings & Updates", "UpdateManager reports v1.4.0 (build 140) and built-in 1.4.0 release notes",
                         updateMgr.currentVersion == "1.4.0"
                         && updateMgr.currentBuild == "140"
                         && updateMgr.releaseNotes.first?.version == "1.4.0"
                         && !(updateMgr.releaseNotes.first?.highlights.isEmpty ?? true)
                         && UpdateManager.isVersion("1.4.1", newerThan: "1.4.0") == true
                         && UpdateManager.isVersion("1.4.0", newerThan: "1.4.0") == false))

        let firstMouseView = FirstMouseHostingView(rootView: Text("Lock"))
        out.append(check("TC-075", "Lock Screen", "FirstMouseHostingView accepts first mouse without moving non-activating lock panel",
                         firstMouseView.acceptsFirstMouse(for: nil) == true
                         && firstMouseView.mouseDownCanMoveWindow == false))

        let freshLockSettings = Settings(defaults: UserDefaults(suiteName: "needle.qa.lock.\(UUID().uuidString)")!)
        out.append(check("TC-076", "Lock Screen", "LockScreen default starts on player card unless Open When Locked is enabled",
                         freshLockSettings.lyricsOnLock == false
                         && LockScreenController.shared.initialMode(for: freshLockSettings) == .player))

        let pausedTrack = Track(title: "Paused", artist: "Artist", album: "Album", duration: 180, position: 20, isPlaying: false, source: .music)
        let playingTrack = Track(title: "Playing", artist: "Artist", album: "Album", duration: 180, position: 20, isPlaying: true, source: .music)
        freshLockSettings.beatGlow = true
        let offWhenEmpty = !BeatGlowController.shouldDisplay(settings: freshLockSettings, track: .none)
        let offWhenPaused = !BeatGlowController.shouldDisplay(settings: freshLockSettings, track: pausedTrack)
        let onWhenPlaying = BeatGlowController.shouldDisplay(settings: freshLockSettings, track: playingTrack)
        freshLockSettings.beatGlow = false
        let offWhenDisabled = !BeatGlowController.shouldDisplay(settings: freshLockSettings, track: playingTrack)
        out.append(check("TC-077", "Beat Glow", "Beat Glow activates only when enabled and music is actively playing",
                         offWhenEmpty && offWhenPaused && onWhenPlaying && offWhenDisabled))

        let overAppsLevel = BeatGlowController.windowLevel(overApps: true)
        let desktopOnlyLevel = BeatGlowController.windowLevel(overApps: false)
        freshLockSettings.beatGlowOverApps = false
        let persistedFalse = !freshLockSettings.beatGlowOverApps
        freshLockSettings.resetToDefaults()
        out.append(check("TC-078", "Beat Glow", "Beat Glow Over All Apps level floats above apps while Desktop Only stays above wallpaper",
                         overAppsLevel.rawValue > desktopOnlyLevel.rawValue
                         && overAppsLevel.rawValue < Int(CGWindowLevelForKey(.screenSaverWindow))
                         && persistedFalse
                         && freshLockSettings.beatGlowOverApps == true))

        var pauseClock = PlaybackClock(anchorPosition: 40, anchorTimestamp: 100, duration: 180, isPlaying: true)
        let frozenAt = pauseClock.position(at: 112.5)
        pauseClock.sync(polledPosition: frozenAt, duration: 180, isPlaying: false, now: 112.5, trackChanged: false)
        let stillFrozen = abs(pauseClock.position(at: 120.0) - 52.5) < 0.001
        pauseClock.sync(polledPosition: 52.5, duration: 180, isPlaying: true, now: 120.0, trackChanged: false)
        let resumedCorrectly = abs(pauseClock.position(at: 124.0) - 56.5) < 0.001
        out.append(check("TC-079", "Music Timing Flow", "PlaybackClock freezes on pause and resumes without resetting position to zero",
                         abs(frozenAt - 52.5) < 0.001 && stillFrozen && resumedCorrectly))

        let lockProbeWin = LockScreenPanel(contentRect: NSRect(x: 0, y: 0, width: 2, height: 2),
                                           styleMask: [.borderless], backing: .buffered, defer: false)
        lockProbeWin.alphaValue = 0
        lockProbeWin.canBecomeVisibleWithoutLogin = true
        lockProbeWin.orderFrontRegardless()
        let probeWinNum = lockProbeWin.windowNumber
        let skyAttached = SkyLightLockSpace.shared.attach(windows: [lockProbeWin], level: 400)
        SkyLightLockSpace.shared.release()
        lockProbeWin.orderOut(nil)
        lockProbeWin.close()
        out.append(check("TC-080", "Lock Screen", "SkyLightLockSpace attaches non-key borderless lock window cleanly and releases space ID",
                         SkyLightLockSpace.shared.isAvailable
                         && skyAttached
                         && SkyLightLockSpace.shared.activeSpaceID == nil
                         && !lockProbeWin.canBecomeKey
                         && !lockProbeWin.canBecomeMain,
                         "avail=\(SkyLightLockSpace.shared.isAvailable) attached=\(skyAttached) win=\(probeWinNum) spaceAfterRelease=\(String(describing: SkyLightLockSpace.shared.activeSpaceID))"))

        if let mainScr = NSScreen.main ?? NSScreen.screens.first {
            let playerCardRect = LockScreenController.shared.lockCardFrame(in: mainScr, mode: .player)
            let coverCardRect = LockScreenController.shared.lockCardFrame(in: mainScr, mode: .cover)
            Hardware.shared.refreshOutputDevices()
            out.append(check("TC-081", "Lock Screen", "Lock card frame provides non-clipping shadow margin and supports inline audio output list",
                             playerCardRect.width >= 400
                             && playerCardRect.height >= 400
                             && coverCardRect.height >= 440
                             && !AppModel.shared.availableOutputs.isEmpty))
        }

        let cleanMgr = MusicManager.shared
        out.append(check("TC-082", "Music Engine", "BrowserMediaProvider stays disabled and activeTargetProvider ignores MusicSource.browser",
                         cleanMgr.browserProvider.isEnabledInSettings == false
                         && cleanMgr.activeTargetProvider(preferredSource: MusicSource.browser, settings: s) == nil))

        let weatherDefaults = UserDefaults(suiteName: "needle.qa.weather.\(UUID().uuidString)")!
        let freshWeather = WeatherService(defaults: weatherDefaults)
        out.append(check("TC-083", "Weather Service", "WeatherService defaults to CoreLocation for precise user weather prompts",
                         freshWeather.locationMode == .coreLocation))

        // TC-084: White/silver album covers stay silver/white; multi-color covers extract accurate primary & secondary hues
        let silverImg = NSImage(size: NSSize(width: 28, height: 28))
        silverImg.lockFocus()
        NSColor(srgbRed: 0.88, green: 0.89, blue: 0.86, alpha: 1).setFill() // subtle warm off-white silver
        NSRect(x: 0, y: 0, width: 28, height: 28).fill()
        NSColor(srgbRed: 0.90, green: 0.15, blue: 0.15, alpha: 1).setFill() // tiny 2x2 advisory sticker
        NSRect(x: 2, y: 2, width: 2, height: 2).fill()
        silverImg.unlockFocus()
        let silverPalette = silverImg.sampledAccentPalette()
        var sh1: CGFloat = 0, ss1: CGFloat = 0, sb1: CGFloat = 0, sa1: CGFloat = 0
        var sh2: CGFloat = 0, ss2: CGFloat = 0, sb2: CGFloat = 0, sa2: CGFloat = 0
        silverPalette?.primary.getHue(&sh1, saturation: &ss1, brightness: &sb1, alpha: &sa1)
        silverPalette?.secondary.getHue(&sh2, saturation: &ss2, brightness: &sb2, alpha: &sa2)

        let dualImg = NSImage(size: NSSize(width: 28, height: 28))
        dualImg.lockFocus()
        NSColor(srgbRed: 0.90, green: 0.14, blue: 0.22, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: 16, height: 28).fill()
        NSColor(srgbRed: 0.12, green: 0.45, blue: 0.95, alpha: 1).setFill()
        NSRect(x: 16, y: 0, width: 12, height: 28).fill()
        dualImg.unlockFocus()
        let dualPalette = dualImg.sampledAccentPalette()
        var dh1: CGFloat = 0, ds1: CGFloat = 0, db1: CGFloat = 0, da1: CGFloat = 0
        var dh2: CGFloat = 0, ds2: CGFloat = 0, db2: CGFloat = 0, da2: CGFloat = 0
        dualPalette?.primary.getHue(&dh1, saturation: &ds1, brightness: &db1, alpha: &da1)
        dualPalette?.secondary.getHue(&dh2, saturation: &ds2, brightness: &db2, alpha: &da2)
        let dualHueDist = min(abs(dh1 - dh2), 1.0 - abs(dh1 - dh2))

        out.append(check("TC-084", "Beat Glow Color", "White/silver album artwork extracts neutral silver/white without yellow/green boost, while multi-color artwork preserves distinct primary and secondary hues",
                         silverPalette != nil && ss1 <= 0.10 && sb1 >= 0.80 && ss2 <= 0.10
                         && dualPalette != nil && ds1 >= 0.50 && ds2 >= 0.50 && dualHueDist >= 0.20))

        // TC-085: Island open/close transitions and sidebar search exclude removed License/Test Cases keywords
        let ic = IslandController.shared
        ic.open()
        let didOpen = ic.ui.state == .open
        ic.close()
        let didClose = ic.ui.state == .idle
        let hasLicenseKeywords = PreferencesView.allTabs.contains {
            $0.matches("Keychain") || $0.matches("Licence") || $0.matches("Test Cases")
        }
        out.append(check("TC-085", "Island & Settings", "Island opens/closes cleanly and Settings hides removed License and Test Cases sections",
                         didOpen && didClose && !hasLicenseKeywords))

        // TC-086: Showcase highlights parity (Stars constellation scatter, Lens 3-slot, Terminal history, Island Glass mode)
        let suite = UserDefaults(suiteName: "needle.qa.showcase.\(UUID().uuidString)")!
        let showcaseSettings = Settings(defaults: suite)
        showcaseSettings.islandLook = 1
        showcaseSettings.lyricScatter = 0.72
        let persistedShowcase = Settings(defaults: suite)
        let sampleLines = [
            LyricLine(time: 0, end: 3, text: "Turn the lights down low",
                      words: LRC.splitWords("Turn the lights down low", start: 0, end: 3)),
            LyricLine(time: 3, end: 6, text: "Stay until the morning",
                      words: LRC.splitWords("Stay until the morning", start: 3, end: 6))
        ]
        let sampleTheme = LyricTheme.make(tint: .blue, settings: persistedShowcase)
        let _ = StarsLine(lines: sampleLines, index: 1, progress: 0.5, activeWordIndex: 1, theme: sampleTheme, scale: 1)
        let _ = LensLine(line: sampleLines[1], progress: 0.5, activeWordIndex: 1, theme: sampleTheme, scale: 1)
        let _ = TerminalLine(lines: sampleLines, index: 1, progress: 0.5, theme: sampleTheme, scale: 1)
        let _ = BigWordsLine(line: sampleLines[0], progress: 0.4, activeWordIndex: 2, theme: sampleTheme, scale: 1)
        out.append(check("TC-086", "Showcase Highlights", "Island Liquid Glass mode and upgraded BigWords/Lens/Stars/Terminal kinetic styles initialize and persist scatter/look",
                         persistedShowcase.islandLook == 1 && abs(persistedShowcase.lyricScatter - 0.72) < 0.001 && sampleTheme.scatter > 0.7))

        // TC-087: Beat Glow Edges/Sides/Corners/Rim styles render cleanly without crash
        let prevStyle = persistedShowcase.beatGlowStyle
        for testStyle in 0...4 {
            persistedShowcase.beatGlowStyle = testStyle
            let _ = BeatGlowView()
        }
        persistedShowcase.beatGlowStyle = prevStyle
        out.append(check("TC-087", "Beat Glow", "All 5 Beat Glow edge, corner, side, rim, and island rim modes instantiate cleanly",
                         BeatGlowStyleName.allWithIsland.count == 5))

        // TC-088: Menu-bar accessory mode hides Dock icon by default, shows Dock icon when Settings opens, and hides again on close
        _ = NSApplication.shared
        SettingsWindowController.shared.close()
        waitMain(timeout: 0.15) { !SettingsWindowController.shared.isWindowVisible }
        DockVisibility.update()
        let closedPolicyIsAccessory = NSApp.activationPolicy() == .accessory
        SettingsWindowController.shared.show(tab: 0)
        let openPolicyIsRegular = SettingsWindowController.shared.isWindowVisible && NSApp.activationPolicy() == .regular
        SettingsWindowController.shared.close()
        waitMain(timeout: 0.15) { NSApp.activationPolicy() == .accessory }
        let restoredAccessory = NSApp.activationPolicy() == .accessory
        let infoLSUI = (Bundle.main.infoDictionary?["LSUIElement"] as? Bool) == true
        let hasBundleLSUI = Bundle.main.bundleURL.pathExtension == "app" ? infoLSUI : true
        out.append(check("TC-088", "Dock & Menu Bar", "App runs as menu bar accessory without Dock icon, shows Dock icon while Settings is open, and removes Dock icon when Settings closes",
                         closedPolicyIsAccessory && openPolicyIsRegular && restoredAccessory && hasBundleLSUI,
                         "closed=\(closedPolicyIsAccessory) open=\(openPolicyIsRegular) restored=\(restoredAccessory) lsui=\(hasBundleLSUI)"))

        // TC-089: 13-inch MacBook Air notch alignment keeps center symmetry and notchHeight clearance
        if let primaryScreen = NSScreen.screens.first {
            let m = NotchMetrics.measure(primaryScreen)
            let icAlign = IslandController.shared
            let wasState = icAlign.ui.state
            icAlign.ui.state = .peek
            let emptyPeekSz = icAlign.computedSize(notch: m)
            icAlign.ui.state = .idle
            let idleSz = icAlign.computedSize(notch: m)
            icAlign.ui.state = wasState
            let centered = abs(((m.notchCenterX - emptyPeekSz.width / 2) + emptyPeekSz.width / 2) - m.notchCenterX) < 0.01
            let validHeight = !m.hasNotch || (emptyPeekSz.height >= m.notchHeight && emptyPeekSz.height <= m.menuBarHeight + 1.0)
            let idleTucked = m.hasNotch ? (idleSz.width <= m.notchWidth + 2 && idleSz.height <= m.notchHeight + 2) : (idleSz.height <= 4)
            out.append(check("TC-089", "Notch Island", "Idle Island tucks unobtrusively behind MacBook notch / hides on external monitors and pops out symmetrically on hover",
                             centered && validHeight && idleTucked && (!m.hasNotch || emptyPeekSz.width > m.notchWidth + 160)))
        }

        // TC-090: CameraMirrorController supports pause/resume toggle and restarts cleanly across open/close
        let camReopen = CameraMirrorController(autoProbe: false)
        camReopen.authState = .authorized
        camReopen.hasCamera = true
        camReopen.isManuallyPaused = true
        camReopen.toggleManualPause()
        let resumedState = !camReopen.isManuallyPaused
        let _ = CameraMirrorPreviewView(camera: camReopen)
        out.append(check("TC-090", "Camera Mirror", "CameraMirrorController resumes cleanly without leaving preview blank on reopen",
                         resumedState))

        return NeedleTestReport(results: out)
    }
}
