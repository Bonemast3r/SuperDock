import Cocoa
import CoreAudio
import IOKit
import Darwin

// MARK: - VESA MCCS VCP Codes

private enum VCPCode: UInt8 {
    case brightness = 0x10
    case inputSource = 0x60
    case audioVolume = 0x62
    case audioMute = 0x8D
}

// MARK: - Dynamic Apple Silicon IOAVService DDC/CI Bridge (Zero Private Header Linking)

private final class Arm64DDCBridge {
    private typealias IOAVServiceCreateWithServiceFn = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias IOAVServiceWriteI2CFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    private typealias IOAVServiceReadI2CFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    private let createWithService: IOAVServiceCreateWithServiceFn?
    private let writeI2C: IOAVServiceWriteI2CFn?
    private let readI2C: IOAVServiceReadI2CFn?

    private var cachedAVServices: [CFTypeRef] = []

    init() {
        if let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) {
            if let sym = dlsym(handle, "IOAVServiceCreateWithService") {
                createWithService = unsafeBitCast(sym, to: IOAVServiceCreateWithServiceFn.self)
            } else {
                createWithService = nil
            }
            if let sym = dlsym(handle, "IOAVServiceWriteI2C") {
                writeI2C = unsafeBitCast(sym, to: IOAVServiceWriteI2CFn.self)
            } else {
                writeI2C = nil
            }
            if let sym = dlsym(handle, "IOAVServiceReadI2C") {
                readI2C = unsafeBitCast(sym, to: IOAVServiceReadI2CFn.self)
            } else {
                readI2C = nil
            }
        } else {
            createWithService = nil
            writeI2C = nil
            readI2C = nil
        }
    }

    var isSupported: Bool {
        createWithService != nil && writeI2C != nil
    }

    func refreshExternalServices() -> Int {
        cachedAVServices.removeAll()
        guard let createFn = createWithService else { return 0 }

        var iterator: io_iterator_t = 0
        guard let matching = IOServiceMatching("DCPAVServiceProxy") else { return 0 }
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return 0
        }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != 0 {
            var isExternal = false
            if let locRef = IORegistryEntryCreateCFProperty(service, "Location" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String {
                isExternal = (locRef == "External")
            }
            if isExternal, let avRef = createFn(kCFAllocatorDefault, service)?.takeRetainedValue() {
                cachedAVServices.append(avRef)
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return cachedAVServices.count
    }

    /// Sends a standard VESA DDC/CI VCP Set command (`0x03`, code, highByte, lowByte) to all connected external displays.
    @discardableResult
    func writeVCP(_ code: VCPCode, value: UInt16) -> Bool {
        guard let writeFn = writeI2C else { return false }
        if cachedAVServices.isEmpty {
            _ = refreshExternalServices()
        }
        guard !cachedAVServices.isEmpty else { return false }

        // DDC/CI Set VCP payload (without 0x6E addr and 0x51 dataAddr, which IOAVServiceWriteI2C prepends)
        let hi = UInt8((value >> 8) & 0xFF)
        let lo = UInt8(value & 0xFF)
        var packet: [UInt8] = [0x84, 0x03, code.rawValue, hi, lo, 0x00]
        var checksum: UInt8 = 0x6E ^ 0x51
        for i in 0..<(packet.count - 1) {
            checksum ^= packet[i]
        }
        packet[packet.count - 1] = checksum

        var anyOK = false
        for avService in cachedAVServices {
            var buf = packet
            // Standard DDC/CI I2C address: chip 0x37 (7-bit for 0x6E), data address 0x51
            for attempt in 0..<2 {
                let res = writeFn(avService, 0x37, 0x51, &buf, UInt32(buf.count))
                if res == kIOReturnSuccess {
                    anyOK = true
                    break
                }
                if attempt == 0 {
                    usleep(12_000)
                }
            }
        }
        return anyOK
    }

    /// Reads a VCP feature value from the first responding external display.
    func readVCP(_ code: VCPCode) -> UInt16? {
        guard let writeFn = writeI2C, let readFn = readI2C else { return nil }
        if cachedAVServices.isEmpty {
            _ = refreshExternalServices()
        }
        guard !cachedAVServices.isEmpty else { return nil }

        var req: [UInt8] = [0x82, 0x01, code.rawValue, 0x00]
        req[3] = 0x6E ^ 0x51 ^ req[0] ^ req[1] ^ req[2]

        for avService in cachedAVServices {
            var wBuf = req
            guard writeFn(avService, 0x37, 0x51, &wBuf, UInt32(wBuf.count)) == kIOReturnSuccess else { continue }
            usleep(60_000)
            var resp = [UInt8](repeating: 0, count: 12)
            guard readFn(avService, 0x37, 0x51, &resp, UInt32(resp.count)) == kIOReturnSuccess else { continue }
            // Valid VCP Get Feature Reply: [0x51, 0x88, 0x02, result(0x00), vcpCode, type, maxHi, maxLo, curHi, curLo, chk]
            if resp[0] == 0x51 && resp[2] == 0x02 && resp[3] == 0x00 && resp[4] == code.rawValue {
                return (UInt16(resp[8]) << 8) | UInt16(resp[9])
            }
        }
        return nil
    }
}

// MARK: - CoreAudio Default Output Inspection (Prevents Interfering with MacBook/AirPods Audio)

private enum CoreAudioHelper {
    /// Returns true ONLY when macOS's current default audio output is an external monitor (HDMI/DisplayPort/Thunderbolt)
    /// or has a locked (non-settable) hardware volume control.
    static func isDefaultOutputExternalMonitor() -> Bool {
        var deviceID = AudioDeviceID(0)
        var propSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &propSize, &deviceID) == noErr,
              deviceID != 0 else {
            return false
        }

        var transport: UInt32 = 0
        var tSize = UInt32(MemoryLayout<UInt32>.size)
        var tAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectGetPropertyData(deviceID, &tAddr, 0, nil, &tSize, &transport) == noErr {
            if transport == kAudioDeviceTransportTypeHDMI
                || transport == kAudioDeviceTransportTypeDisplayPort
                || transport == kAudioDeviceTransportTypeThunderbolt {
                return true
            }
        }

        // Also check if macOS reports the device has no settable volume on master/channel 1 (typical for monitor audio)
        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: 1
        )
        var isSettable: DarwinBoolean = false
        if AudioObjectHasProperty(deviceID, &volAddr) {
            if AudioObjectIsPropertySettable(deviceID, &volAddr, &isSettable) == noErr && !isSettable.boolValue {
                return true
            }
        }
        return false
    }
}

// MARK: - Subtle Native macOS-Style HUD Overlay (Volume / Brightness)

private final class DDCHudOverlay {
    private var panel: NSPanel?
    private var iconView: NSImageView?
    private var barFill: CALayer?
    private var valueLabel: NSTextField?
    private var hideWorkItem: DispatchWorkItem?

    func show(symbol: String, percent: Int, on screen: NSScreen) {
        let w: CGFloat = 196
        let h: CGFloat = 52
        let x = round(screen.visibleFrame.midX - w / 2)
        let y = round(screen.visibleFrame.minY + 96)
        let rect = NSRect(x: x, y: y, width: w, height: h)

        if panel == nil {
            let p = NSPanel(
                contentRect: rect,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.ignoresMouseEvents = true
            p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

            let fx = NSVisualEffectView(frame: NSRect(origin: .zero, size: rect.size))
            fx.material = .hudWindow
            fx.blendingMode = .behindWindow
            fx.state = .active
            fx.wantsLayer = true
            fx.layer?.cornerRadius = 14
            fx.layer?.cornerCurve = .continuous
            fx.layer?.masksToBounds = true
            fx.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
            fx.layer?.borderWidth = 0.8

            let iv = NSImageView(frame: NSRect(x: 14, y: 15, width: 22, height: 22))
            iv.contentTintColor = .labelColor
            fx.addSubview(iv)

            let track = NSView(frame: NSRect(x: 46, y: 22, width: 102, height: 7))
            track.wantsLayer = true
            track.layer?.cornerRadius = 3.5
            track.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.16).cgColor
            fx.addSubview(track)

            let fill = CALayer()
            fill.frame = CGRect(x: 0, y: 0, width: 50, height: 7)
            fill.cornerRadius = 3.5
            fill.backgroundColor = NSColor.labelColor.withAlphaComponent(0.88).cgColor
            track.layer?.addSublayer(fill)

            let lbl = NSTextField(labelWithString: "50%")
            lbl.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
            lbl.textColor = .secondaryLabelColor
            lbl.alignment = .right
            lbl.frame = NSRect(x: 150, y: 18, width: 36, height: 16)
            fx.addSubview(lbl)

            p.contentView = fx
            panel = p
            iconView = iv
            barFill = fill
            valueLabel = lbl
        }

        panel?.setFrameOrigin(rect.origin)
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            img.isTemplate = true
            iconView?.image = img
        }
        let clamped = max(0, min(100, percent))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        barFill?.frame = CGRect(x: 0, y: 0, width: round(102.0 * CGFloat(clamped) / 100.0), height: 7)
        CATransaction.commit()
        valueLabel?.stringValue = "\(clamped)%"

        if panel?.isVisible != true {
            panel?.alphaValue = 1.0
            panel?.orderFrontRegardless()
        } else {
            panel?.alphaValue = 1.0
        }

        hideWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let p = self?.panel, p.isVisible else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.22
                p.animator().alphaValue = 0.0
            }, completionHandler: { [weak p] in
                p?.orderOut(nil)
            })
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.05, execute: work)
    }
}

// MARK: - External Display DDC Controller (Volume + Brightness + Safe Media Key Tap)

final class ExternalDisplayDDCController {
    static let shared = ExternalDisplayDDCController()

    private let bridge = Arm64DDCBridge()
    private let ddcQueue = DispatchQueue(label: "com.romainsamson.SuperDock.ddc", qos: .userInitiated)
    private let hud = DDCHudOverlay()

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var isStarted = false
    private var isMuted = false
    private var pendingVolumeWork: DispatchWorkItem?
    private var pendingBrightnessWork: DispatchWorkItem?
    private var inputPollTimer: Timer?
    private var lastManualSwitchTime: CFAbsoluteTime = 0
    private var isPollingInFlight = false

    private(set) var detectedExternalDDCDisplays: Int = 0

    private init() {}

    var hasExternalScreen: Bool {
        NSScreen.screens.contains { !DockSettings.shared.isPrimaryDisplay($0) }
    }

    func start() {
        guard !isStarted else {
            syncMediaKeyTap()
            return
        }
        isStarted = true
        refreshDisplays()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        syncMediaKeyTap()
        syncInputPolling()
    }

    func stop() {
        teardownMediaKeyTap()
        inputPollTimer?.invalidate()
        inputPollTimer = nil
        NotificationCenter.default.removeObserver(self)
        isStarted = false
    }

    func noteManualInputSwitch() {
        lastManualSwitchTime = CFAbsoluteTimeGetCurrent()
    }

    func syncInputPolling() {
        inputPollTimer?.invalidate()
        inputPollTimer = nil
        guard DockSettings.shared.autoDetectMonitorInput, hasExternalScreen else { return }
        inputPollTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
            self?.pollExternalInputSource()
        }
    }

    private func pollExternalInputSource() {
        guard !isPollingInFlight else { return }
        guard (CFAbsoluteTimeGetCurrent() - lastManualSwitchTime) > 3.5 else { return }
        isPollingInFlight = true
        ddcQueue.async { [weak self] in
            defer {
                DispatchQueue.main.async {
                    self?.isPollingInFlight = false
                }
            }
            guard let self = self, let val = self.bridge.readVCP(.inputSource) else { return }
            // Philips 346B1C USB-C reports 0x3112 (or 0x0031 / 0x0012 / 0x001B on other models)
            let isUSBC = (val == 0x3112 || val == 0x0031 || val == 0x0012 || val == 0x001B)
            let isOtherKnownInput = !isUSBC && (val != 0x0000)
            DispatchQueue.main.async {
                AppDelegate.shared?.handleDetectedExternalInputChange(isOtherInput: isOtherKnownInput)
            }
        }
    }

    @objc private func handleScreenParametersChanged() {
        refreshDisplays()
        syncMediaKeyTap()
        syncInputPolling()
    }

    func refreshDisplays() {
        ddcQueue.async { [weak self] in
            guard let self = self else { return }
            let count = self.bridge.refreshExternalServices()
            DispatchQueue.main.async {
                self.detectedExternalDDCDisplays = count
            }
        }
    }

    func setExternalVolume(_ percent: Int, showHUD: Bool = false) {
        let clamped = max(0, min(100, percent))
        let wasMuted = isMuted
        let willMute = (clamped == 0)
        isMuted = willMute
        DockSettings.shared.externalDisplayVolume = clamped

        if showHUD, let ext = firstExternalScreen() {
            let sym = clamped == 0 ? "speaker.slash.fill" : (clamped < 35 ? "speaker.wave.1.fill" : (clamped < 70 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"))
            hud.show(symbol: sym, percent: clamped, on: ext)
        }

        pendingVolumeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            // Many monitors (including Philips) drop a second DDC/CI packet sent < 45ms after the first.
            // Only send VCP 0x8D (mute) on actual mute transitions, with a 50ms pause before VCP 0x62 (volume).
            if willMute {
                _ = self.bridge.writeVCP(.audioMute, value: 1)
                usleep(50_000)
                _ = self.bridge.writeVCP(.audioVolume, value: 0)
            } else {
                if wasMuted {
                    _ = self.bridge.writeVCP(.audioMute, value: 2)
                    usleep(50_000)
                }
                _ = self.bridge.writeVCP(.audioVolume, value: UInt16(clamped))
            }
        }
        pendingVolumeWork = work
        ddcQueue.asyncAfter(deadline: .now() + 0.03, execute: work)
    }

    func toggleExternalMute(showHUD: Bool = true) {
        isMuted.toggle()
        let currentVol = DockSettings.shared.externalDisplayVolume
        let displayVal = isMuted ? 0 : currentVol
        if showHUD, let ext = firstExternalScreen() {
            hud.show(symbol: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", percent: displayVal, on: ext)
        }
        ddcQueue.async { [weak self] in
            guard let self = self else { return }
            _ = self.bridge.writeVCP(.audioMute, value: self.isMuted ? 1 : 2)
            if !self.isMuted {
                usleep(50_000)
                _ = self.bridge.writeVCP(.audioVolume, value: UInt16(max(0, min(100, currentVol))))
            }
        }
    }

    func setExternalBrightness(_ percent: Int, showHUD: Bool = false) {
        let clamped = max(0, min(100, percent))
        DockSettings.shared.externalDisplayBrightness = clamped

        if showHUD, let ext = firstExternalScreen() {
            let sym = clamped < 50 ? "sun.min.fill" : "sun.max.fill"
            hud.show(symbol: sym, percent: clamped, on: ext)
        }

        pendingBrightnessWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            _ = self?.bridge.writeVCP(.brightness, value: UInt16(clamped))
        }
        pendingBrightnessWork = work
        ddcQueue.asyncAfter(deadline: .now() + 0.02, execute: work)
    }

    /// Switches external monitor input source via VESA MCCS VCP 0x60 (0x0F = DisplayPort 1).
    func switchExternalInputToDisplayPort() {
        ddcQueue.async { [weak self] in
            guard let self = self else { return }
            _ = self.bridge.refreshExternalServices()
            _ = self.bridge.writeVCP(.inputSource, value: 0x000F)
        }
    }

    /// Switches external monitor input source back to USB-C via VESA MCCS VCP 0x60.
    /// Philips 346B1C reports `60(00 01 11 0F 21 2F 31)` and returns `0x3112` when USB-C is active.
    func switchExternalInputToUSBC() {
        ddcQueue.async { [weak self] in
            guard let self = self else { return }
            _ = self.bridge.refreshExternalServices()
            _ = self.bridge.writeVCP(.inputSource, value: 0x0031)
            usleep(80_000)
            _ = self.bridge.writeVCP(.inputSource, value: 0x0012)
        }
    }

    private func firstExternalScreen() -> NSScreen? {
        NSScreen.screens.first { !DockSettings.shared.isPrimaryDisplay($0) }
    }

    private func isCursorOnExternalScreen() -> Bool {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) else { return false }
        return !DockSettings.shared.isPrimaryDisplay(screen)
    }

    // MARK: - Safe Media Key Interception (Volume & Brightness)

    func syncMediaKeyTap() {
        let settings = DockSettings.shared
        let wantsTap = (settings.externalAudioKeysEnabled || settings.externalBrightnessKeysEnabled)
            && hasExternalScreen
            && SuperDockPermissions.hasAccessibility

        if wantsTap {
            if eventTap == nil {
                installMediaKeyTap()
            }
        } else {
            teardownMediaKeyTap()
        }
    }

    private func installMediaKeyTap() {
        // NX_SYSDEFINED = 14
        let mask = CGEventMask(1 << 14)
        let callback: CGEventTapCallBack = { _, type, cgEvent, refcon in
            guard let refcon = refcon else { return Unmanaged.passUnretained(cgEvent) }
            let controller = Unmanaged<ExternalDisplayDDCController>.fromOpaque(refcon).takeUnretainedValue()

            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = controller.eventTap {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
                return Unmanaged.passUnretained(cgEvent)
            }

            if controller.handleSystemDefinedEvent(cgEvent) {
                return nil // Consumed safely for external display
            }
            return Unmanaged.passUnretained(cgEvent)
        }

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: selfPtr
        ) else {
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        runLoopSource = source
    }

    private func teardownMediaKeyTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        eventTap = nil
    }

    /// Returns true ONLY when the media key was handled for the external display (and should be swallowed).
    private func handleSystemDefinedEvent(_ cgEvent: CGEvent) -> Bool {
        guard let nsEvent = NSEvent(cgEvent: cgEvent),
              nsEvent.type == .systemDefined,
              nsEvent.subtype.rawValue == 8 else {
            return false
        }

        let data1 = nsEvent.data1
        let keyCode = (data1 & 0xFFFF0000) >> 16
        let keyFlags = data1 & 0x0000FFFF
        let keyState = (keyFlags & 0xFF00) >> 8
        let isKeyDown = (keyState == 0x0A)
        let isKeyUp = (keyState == 0x0B)
        guard isKeyDown || isKeyUp else { return false }

        let settings = DockSettings.shared

        // Volume keys: NX_KEYTYPE_SOUND_UP (0), NX_KEYTYPE_SOUND_DOWN (1), NX_KEYTYPE_MUTE (7)
        if keyCode == 0 || keyCode == 1 || keyCode == 7 {
            guard settings.externalAudioKeysEnabled,
                  hasExternalScreen,
                  CoreAudioHelper.isDefaultOutputExternalMonitor() else {
                return false
            }
            if isKeyDown {
                let step = 6
                let current = settings.externalDisplayVolume
                if keyCode == 0 {
                    setExternalVolume(current + step, showHUD: true)
                } else if keyCode == 1 {
                    setExternalVolume(current - step, showHUD: true)
                } else if keyCode == 7 {
                    toggleExternalMute(showHUD: true)
                }
            }
            return true
        }

        // Brightness keys: NX_KEYTYPE_BRIGHTNESS_UP (2), NX_KEYTYPE_BRIGHTNESS_DOWN (3)
        if keyCode == 2 || keyCode == 3 {
            guard settings.externalBrightnessKeysEnabled,
                  hasExternalScreen,
                  isCursorOnExternalScreen() else {
                return false
            }
            if isKeyDown {
                let step = 6
                let current = settings.externalDisplayBrightness
                if keyCode == 2 {
                    setExternalBrightness(current + step, showHUD: true)
                } else {
                    setExternalBrightness(current - step, showHUD: true)
                }
            }
            return true
        }

        return false
    }
}
