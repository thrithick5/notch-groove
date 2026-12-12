import AppKit
import Combine
import CoreAudio
import CoreGraphics
import IOBluetooth
import IOKit.ps

extension Notification.Name {
    static let needleHeadphoneConnected = Notification.Name("needleHeadphoneConnected")
}

struct HeadphoneDeviceInfo: Identifiable, Equatable {
    let id: String
    var name: String
    var leftBattery: Int?
    var rightBattery: Int?
    var caseBattery: Int?
    var mainBattery: Int?
    var isConnected: Bool
    var isAirPods: Bool

    var bestBatteryPercent: Int? {
        if let mainBattery { return mainBattery }
        switch (leftBattery, rightBattery) {
        case let (l?, r?): return min(l, r)
        case let (l?, nil): return l
        case let (nil, r?): return r
        case (nil, nil): return caseBattery
        }
    }
}

/// The Mac-side hardware surface: volume, multi-display brightness, power/charging,
/// best-effort Focus state, and Bluetooth audio devices.
final class Hardware: NSObject, ObservableObject {
    static let shared = Hardware()

    @Published var headphoneDevices: [HeadphoneDeviceInfo] = []
    @Published var lastConnectedHeadphone: HeadphoneDeviceInfo?
    @Published var isCharging: Bool = false
    @Published var macBatteryPercent: Int? = nil
    @Published var focusActive: Bool? = nil

    private var timer: Timer?
    private var bluetoothTimer: Timer?
    private var lastBTScan = Date.distantPast
    private var hasCompletedInitialBTScan = false
    private var knownConnectedHeadphoneIDs = Set<String>()

    private var lastObservedVolume: Double?
    private var lastObservedBrightness: Double?

    private var btConnectNotification: IOBluetoothUserNotification?
    private var devicesListenerBlock: AudioObjectPropertyListenerBlock?
    private var defaultOutputListenerBlock: AudioObjectPropertyListenerBlock?
    private var volumeListenerBlock: AudioObjectPropertyListenerBlock?
    private var observedVolumeDeviceID: AudioDeviceID = 0
    private var powerRunLoopSource: CFRunLoopSource?
    private var pendingDeviceRefreshWork: DispatchWorkItem?
    private var started = false

    func start() {
        guard !started else { return }
        started = true

        refreshPowerState()
        refreshFocusState()
        poll(notifyHUD: false)
        refreshOutputDevices()

        timer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
            self?.poll(notifyHUD: true)
        }
        timer?.tolerance = 0.6
        if let t = timer { RunLoop.main.add(t, forMode: .common) }

        installAudioListeners()
        installBluetoothListener()
        installPowerListener()

        scanDevices(force: true)
        bluetoothTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.scanDevices()
            self?.refreshOutputDevices()
            self?.refreshFocusState()
        }
        if let t = bluetoothTimer { RunLoop.main.add(t, forMode: .common) }
    }

    deinit {
        btConnectNotification?.unregister()
        if let src = powerRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
        }
        removeVolumeListener()
    }

    // MARK: - Listeners

    private func installAudioListeners() {
        let sys = AudioObjectID(kAudioObjectSystemObject)
        let queue = DispatchQueue.main

        var devicesAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let devBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.handleAudioTopologyChanged()
        }
        if AudioObjectAddPropertyListenerBlock(sys, &devicesAddr, queue, devBlock) == noErr {
            devicesListenerBlock = devBlock
        }

        var defaultAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let defBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.handleDefaultOutputChanged()
        }
        if AudioObjectAddPropertyListenerBlock(sys, &defaultAddr, queue, defBlock) == noErr {
            defaultOutputListenerBlock = defBlock
        }

        attachVolumeListener(to: defaultOutput())
    }

    private func handleAudioTopologyChanged() {
        refreshOutputDevices()
        pendingDeviceRefreshWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.scanDevices(force: true)
        }
        pendingDeviceRefreshWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private func handleDefaultOutputChanged() {
        refreshOutputDevices()
        let newDefault = defaultOutput()
        attachVolumeListener(to: newDefault)
        poll(notifyHUD: false)
    }

    private func attachVolumeListener(to deviceID: AudioDeviceID) {
        removeVolumeListener()
        guard deviceID != 0 else { return }
        observedVolumeDeviceID = deviceID
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if !AudioObjectHasProperty(deviceID, &addr) {
            addr.mElement = 1
        }
        guard AudioObjectHasProperty(deviceID, &addr) else { return }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.poll(notifyHUD: true)
        }
        if AudioObjectAddPropertyListenerBlock(deviceID, &addr, DispatchQueue.main, block) == noErr {
            volumeListenerBlock = block
        }
    }

    private func removeVolumeListener() {
        guard observedVolumeDeviceID != 0, let block = volumeListenerBlock else { return }
        var addrMain = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectRemovePropertyListenerBlock(observedVolumeDeviceID, &addrMain, DispatchQueue.main, block)
        var addrCh1 = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: 1
        )
        AudioObjectRemovePropertyListenerBlock(observedVolumeDeviceID, &addrCh1, DispatchQueue.main, block)
        volumeListenerBlock = nil
        observedVolumeDeviceID = 0
    }

    private func installBluetoothListener() {
        btConnectNotification = IOBluetoothDevice.register(
            forConnectNotifications: self,
            selector: #selector(bluetoothDeviceConnected(_:device:))
        )
    }

    @objc private func bluetoothDeviceConnected(_ notification: IOBluetoothUserNotification?, device: IOBluetoothDevice?) {
        guard let device else { return }
        let devName = (device.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let isAudio = Self.isLikelyAudioBluetoothDevice(device)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.refreshOutputDevices()
            self?.scanDevices(force: true, connectedHintName: isAudio ? devName : nil)
        }
    }

    private static func isLikelyAudioBluetoothDevice(_ device: IOBluetoothDevice) -> Bool {
        if device.deviceClassMajor == BluetoothDeviceClassMajor(kBluetoothDeviceClassMajorAudio) {
            return true
        }
        if device.isHandsFreeAudioGateway {
            return true
        }
        let lower = (device.name ?? "").lowercased()
        let keywords = ["airpods", "beats", "headphone", "headset", "earbud", "buds", "pods", "sony", "bose", "sennheiser", "jabra", "audio", "speaker"]
        return keywords.contains { lower.contains($0) }
    }

    private func installPowerListener() {
        let context = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        let callback: IOPowerSourceCallbackType = { ctx in
            guard let ctx else { return }
            let hw = Unmanaged<Hardware>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async {
                hw.refreshPowerState()
            }
        }
        if let src = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            powerRunLoopSource = src
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        }
    }

    // MARK: - CoreAudio Output Devices

    func refreshOutputDevices() {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr,
              size > 0 else { return }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return }

        let currentDefault = defaultOutput()
        var names: [String] = []
        var activeName = AppModel.shared.selectedOutputName

        for id in ids where hasOutputStreams(id) {
            if let name = deviceName(id), !name.isEmpty {
                names.append(name)
                if id == currentDefault { activeName = name }
            }
        }
        if !names.isEmpty {
            DispatchQueue.main.async {
                AppModel.shared.availableOutputs = names
                AppModel.shared.selectedOutputName = activeName
            }
        }
    }

    func selectOutputDevice(named targetName: String) {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr,
              size > 0 else { return }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return }

        for id in ids where hasOutputStreams(id) && deviceName(id) == targetName {
            var dev = id
            var setAddr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain)
            let devSize = UInt32(MemoryLayout<AudioDeviceID>.size)
            AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &setAddr, 0, nil, devSize, &dev)
            DispatchQueue.main.async {
                AppModel.shared.selectedOutputName = targetName
                self.poll(notifyHUD: false)
            }
            break
        }
    }

    private func hasOutputStreams(_ deviceID: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &addr, 0, nil, &size) == noErr else { return false }
        return size > 0
    }

    private func deviceName(_ deviceID: AudioDeviceID) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var name: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        let status = withUnsafeMutablePointer(to: &name) { ptr in
            AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, ptr)
        }
        return status == noErr ? (name as String) : nil
    }

    // MARK: - Polling (Volume, Brightness, Power, Focus)

    private func poll(notifyHUD: Bool) {
        let model = AppModel.shared
        let v = readVolume()
        let prevVol = lastObservedVolume
        lastObservedVolume = v
        if abs(model.volume - v) > 0.005 {
            model.volume = v
        }
        if notifyHUD, let prevVol, abs(v - prevVol) > 0.008 {
            if Settings.shared.edgeVolumeBrightnessHUD {
                VolumeBrightnessHUDController.shared.showVolume(v)
            }
        }

        let mainID = CGMainDisplayID()
        if let b = readBrightness(for: mainID) {
            let prevBri = lastObservedBrightness
            lastObservedBrightness = b
            if abs(model.brightness - b) > 0.005 {
                model.brightness = b
            }
            if notifyHUD, let prevBri, abs(b - prevBri) > 0.008 {
                if Settings.shared.edgeVolumeBrightnessHUD {
                    VolumeBrightnessHUDController.shared.showBrightness(b, displayID: mainID)
                }
            }
        }
    }

    func refreshPowerState() {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return
        }

        var foundBatteryPercent: Int?
        var foundCharging = false

        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            let type = desc[kIOPSTypeKey as String] as? String
            if type == (kIOPSInternalBatteryType as String) || desc[kIOPSCurrentCapacityKey as String] != nil {
                if let current = desc[kIOPSCurrentCapacityKey as String] as? Int,
                   let maxCap = desc[kIOPSMaxCapacityKey as String] as? Int,
                   maxCap > 0 {
                    let pct = Int((Double(current) / Double(maxCap) * 100.0).rounded())
                    foundBatteryPercent = min(max(pct, 0), 100)
                }
                if let charging = desc[kIOPSIsChargingKey as String] as? Bool {
                    foundCharging = charging
                } else if let state = desc[kIOPSPowerSourceStateKey as String] as? String {
                    let isCharged = (desc[kIOPSIsChargedKey as String] as? Bool) ?? false
                    foundCharging = (state == (kIOPSACPowerValue as String)) && !isCharged
                }
                break
            }
        }

        let update = { [weak self] in
            guard let self else { return }
            if self.macBatteryPercent != foundBatteryPercent {
                self.macBatteryPercent = foundBatteryPercent
            }
            if self.isCharging != foundCharging {
                self.isCharging = foundCharging
            }
        }
        if Thread.isMainThread {
            update()
        } else {
            DispatchQueue.main.async(execute: update)
        }
    }

    func refreshFocusState() {
        // Best-effort via public CoreFoundation preference lookup without private entitlement hacks.
        // On modern macOS versions where this legacy key is absent, focusActive stays nil.
        var detected: Bool? = nil
        if let val = CFPreferencesCopyAppValue("doNotDisturb" as CFString, "com.apple.notificationcenterui" as CFString) {
            if let boolVal = val as? Bool {
                detected = boolVal
            } else if let numVal = val as? NSNumber {
                detected = numVal.boolValue
            }
        }
        let update = { [weak self] in
            if self?.focusActive != detected {
                self?.focusActive = detected
            }
        }
        if Thread.isMainThread {
            update()
        } else {
            DispatchQueue.main.async(execute: update)
        }
    }

    // MARK: - Volume (CoreAudio)

    private func defaultOutput() -> AudioDeviceID {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var dev = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev)
        return dev
    }

    private func volumeAddress() -> AudioObjectPropertyAddress? {
        let dev = defaultOutput()
        guard dev != 0 else { return nil }
        var scalar = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        if AudioObjectHasProperty(dev, &scalar) { return scalar }
        // Some output devices only expose the first channel.
        var channel = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: 1)
        if AudioObjectHasProperty(dev, &channel) { return channel }
        return nil
    }

    func readVolume() -> Double {
        let dev = defaultOutput()
        guard dev != 0, var addr = volumeAddress() else { return 0.5 }
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &value) == noErr else { return 0.5 }
        return Double(min(max(value, 0), 1))
    }

    func setVolume(_ v: Double) {
        let dev = defaultOutput()
        guard dev != 0, var addr = volumeAddress() else { return }
        var value = Float32(min(max(v, 0), 1))
        let clamped = Double(value)
        lastObservedVolume = clamped
        let size = UInt32(MemoryLayout<Float32>.size)
        AudioObjectSetPropertyData(dev, &addr, 0, nil, size, &value)
        if Thread.isMainThread {
            AppModel.shared.volume = clamped
        } else {
            DispatchQueue.main.async { AppModel.shared.volume = clamped }
        }
    }

    // MARK: - Brightness (DisplayServices)

    private typealias GetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private lazy var brightnessGet: GetBrightnessFn? = {
        guard let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW),
              let sym = dlsym(h, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(sym, to: GetBrightnessFn.self)
    }()

    private lazy var brightnessSet: SetBrightnessFn? = {
        guard let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW),
              let sym = dlsym(h, "DisplayServicesSetBrightness") else { return nil }
        return unsafeBitCast(sym, to: SetBrightnessFn.self)
    }()

    func readBrightness(for displayID: CGDirectDisplayID) -> Double? {
        guard let get = brightnessGet else { return nil }
        var value: Float = 0
        guard get(displayID, &value) == 0 else { return nil }
        return Double(min(max(value, 0), 1))
    }

    @discardableResult
    func setBrightness(_ v: Double, for displayID: CGDirectDisplayID) -> Bool {
        guard let set = brightnessSet else { return false }
        let clamped = min(max(v, 0.02), 1.0)
        if displayID == CGMainDisplayID() {
            lastObservedBrightness = clamped
        }
        let status = set(displayID, Float(clamped))
        guard status == 0 else { return false }
        if displayID == CGMainDisplayID() {
            if Thread.isMainThread {
                AppModel.shared.brightness = clamped
            } else {
                DispatchQueue.main.async { AppModel.shared.brightness = clamped }
            }
        }
        return true
    }

    func readBrightness() -> Double {
        readBrightness(for: CGMainDisplayID()) ?? -1
    }

    func setBrightness(_ v: Double) {
        _ = setBrightness(v, for: CGMainDisplayID())
    }

    func availableDisplays() -> [DisplayBrightnessTarget] {
        let mainID = CGMainDisplayID()
        let screens = NSScreen.screens
        var results: [DisplayBrightnessTarget] = []
        for (idx, screen) in screens.enumerated() {
            guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { continue }
            let displayID = CGDirectDisplayID(num.uint32Value)
            let isMain = displayID == mainID
            let name = screen.localizedName.isEmpty ? (isMain ? "Built-in Display" : "Display \(idx + 1)") : screen.localizedName
            let supports = readBrightness(for: displayID) != nil
            results.append(DisplayBrightnessTarget(id: displayID, name: name, isMain: isMain, supportsBrightness: supports))
        }
        if results.isEmpty {
            let supports = readBrightness(for: mainID) != nil
            results.append(DisplayBrightnessTarget(id: mainID, name: "Main Display", isMain: true, supportsBrightness: supports))
        }
        return results
    }

    // MARK: - AirPods / Bluetooth Headphones

    func scanDevices(force: Bool = false, connectedHintName: String? = nil) {
        if !force {
            guard Date().timeIntervalSince(lastBTScan) > 20 else { return }
        }
        lastBTScan = Date()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
            p.arguments = ["SPBluetoothDataType", "-json"]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            do { try p.run() } catch { return }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()

            let parsed = Self.parseBluetoothJSON(data)
            self?.applyScannedHeadphones(parsed, connectedHintName: connectedHintName)
        }
    }

    private func applyScannedHeadphones(_ parsed: [HeadphoneDeviceInfo], connectedHintName: String?) {
        let legacy: [AudioDeviceBattery] = parsed.compactMap { dev in
            guard dev.isConnected, let pct = dev.bestBatteryPercent else { return nil }
            return AudioDeviceBattery(name: dev.name, percent: pct)
        }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let connectedNow = parsed.filter { $0.isConnected }
            let currentIDs = Set(connectedNow.map(\.id))

            var newlyConnected: HeadphoneDeviceInfo?
            if self.hasCompletedInitialBTScan {
                newlyConnected = connectedNow.first(where: { !self.knownConnectedHeadphoneIDs.contains($0.id) })
                if newlyConnected == nil, let hint = connectedHintName, !hint.isEmpty {
                    newlyConnected = connectedNow.first(where: { $0.name.localizedCaseInsensitiveContains(hint) })
                }
            }

            self.knownConnectedHeadphoneIDs = currentIDs
            self.hasCompletedInitialBTScan = true
            self.headphoneDevices = parsed
            AppModel.shared.devices = legacy

            if let newlyConnected {
                self.lastConnectedHeadphone = newlyConnected
                NotificationCenter.default.post(name: .needleHeadphoneConnected, object: newlyConnected)
            } else if self.lastConnectedHeadphone == nil, let firstConnected = connectedNow.first {
                self.lastConnectedHeadphone = firstConnected
            }
        }
    }

    /// Parses `system_profiler SPBluetoothDataType -json` output into structured `HeadphoneDeviceInfo` entries.
    /// Leaves battery percentages `nil` whenever macOS does not expose them (never fabricates values).
    static func parseBluetoothJSON(_ data: Data) -> [HeadphoneDeviceInfo] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }

        var results: [HeadphoneDeviceInfo] = []
        var seenKeys = Set<String>()

        func appendDevice(rawName: String, props: [String: Any], sectionConnectedHint: Bool?) {
            let cleanName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanName.isEmpty, !cleanName.hasPrefix("device_") else { return }

            let minorType = (props["device_minorType"] as? String ?? "").lowercased()
            let excludedMinorTypes = ["keyboard", "mouse", "trackpad", "gamepad", "joystick", "printer", "phone", "computer", "tablet"]
            if excludedMinorTypes.contains(where: { minorType.contains($0) }) {
                return
            }

            let left = parseBatteryValue(props["device_batteryLevelLeft"])
            let right = parseBatteryValue(props["device_batteryLevelRight"])
            let caseBat = parseBatteryValue(props["device_batteryLevelCase"])
            let mainBat = parseBatteryValue(props["device_batteryLevelMain"])
            let hasAnyHeadphoneBattery = left != nil || right != nil || caseBat != nil

            let services = (props["device_services"] as? String ?? "").lowercased()
            let lowerName = cleanName.lowercased()
            let audioMinorTypes = ["headphone", "headset", "speaker", "audio", "earbud"]
            let audioKeywords = ["airpods", "beats", "headphone", "headset", "earbud", "buds", "pods", "sony", "bose", "sennheiser", "jabra", "audio", "speaker"]

            let looksLikeAudio = audioMinorTypes.contains(where: { minorType.contains($0) })
                || services.contains("a2dp")
                || services.contains("avrcp")
                || services.contains("handsfree")
                || services.contains("headset")
                || services.contains("audio")
                || audioKeywords.contains(where: { lowerName.contains($0) })
                || hasAnyHeadphoneBattery
                || mainBat != nil

            guard looksLikeAudio else { return }

            let isConnected = parseConnectionFlag(props, sectionHint: sectionConnectedHint)
            let address = (props["device_address"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let id = address.isEmpty ? cleanName.lowercased() : address.lowercased()

            let vendor = (props["device_vendorID"] as? String ?? "").lowercased()
            let isAirPods = lowerName.contains("airpods")
                || (vendor.contains("0x004c") && hasAnyHeadphoneBattery)
                || (hasAnyHeadphoneBattery && lowerName.contains("pods"))

            let info = HeadphoneDeviceInfo(
                id: id,
                name: cleanName,
                leftBattery: left,
                rightBattery: right,
                caseBattery: caseBat,
                mainBattery: mainBat,
                isConnected: isConnected,
                isAirPods: isAirPods
            )

            if seenKeys.insert(id).inserted {
                results.append(info)
            } else if let idx = results.firstIndex(where: { $0.id == id }) {
                // Merge richer info if same address appears twice
                var existing = results[idx]
                existing.isConnected = existing.isConnected || info.isConnected
                existing.leftBattery = existing.leftBattery ?? info.leftBattery
                existing.rightBattery = existing.rightBattery ?? info.rightBattery
                existing.caseBattery = existing.caseBattery ?? info.caseBattery
                existing.mainBattery = existing.mainBattery ?? info.mainBattery
                existing.isAirPods = existing.isAirPods || info.isAirPods
                results[idx] = existing
            }
        }

        func walk(_ node: Any, sectionConnectedHint: Bool?) {
            if let dict = node as? [String: Any] {
                for (key, value) in dict {
                    if key == "device_connected" {
                        walk(value, sectionConnectedHint: true)
                    } else if key == "device_not_connected" {
                        walk(value, sectionConnectedHint: false)
                    } else if let props = value as? [String: Any] {
                        let looksLikeDeviceDict = props.keys.contains(where: { $0.hasPrefix("device_") })
                        if looksLikeDeviceDict && !key.hasPrefix("device_") && key != "SPBluetoothDataType" {
                            appendDevice(rawName: key, props: props, sectionConnectedHint: sectionConnectedHint)
                        } else {
                            walk(props, sectionConnectedHint: sectionConnectedHint)
                        }
                    } else if let arr = value as? [Any] {
                        arr.forEach { walk($0, sectionConnectedHint: sectionConnectedHint) }
                    }
                }
            } else if let arr = node as? [Any] {
                arr.forEach { walk($0, sectionConnectedHint: sectionConnectedHint) }
            }
        }

        walk(root, sectionConnectedHint: nil)
        return results.sorted {
            if $0.isConnected != $1.isConnected { return $0.isConnected && !$1.isConnected }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private static func parseBatteryValue(_ raw: Any?) -> Int? {
        if let n = raw as? Int {
            return (0...100).contains(n) ? n : nil
        }
        if let d = raw as? Double {
            let n = Int(d.rounded())
            return (0...100).contains(n) ? n : nil
        }
        if let s = raw as? String {
            let cleaned = s.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            if let n = Int(cleaned), (0...100).contains(n) {
                return n
            }
        }
        return nil
    }

    private static func parseConnectionFlag(_ props: [String: Any], sectionHint: Bool?) -> Bool {
        for key in ["device_isconnected", "device_connected"] {
            if let b = props[key] as? Bool {
                return b
            }
            if let n = props[key] as? Int {
                return n != 0
            }
            if let s = props[key] as? String {
                let lower = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if lower == "attrib_yes" || lower == "yes" || lower == "true" || lower == "1" || lower == "connected" {
                    return true
                }
                if lower == "attrib_no" || lower == "no" || lower == "false" || lower == "0" || lower == "disconnected" {
                    return false
                }
            }
        }
        return sectionHint ?? false
    }
}
