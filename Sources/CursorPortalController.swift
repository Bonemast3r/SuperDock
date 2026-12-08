import Cocoa
import Carbon.HIToolbox

// MARK: - Configurable Hotkey Combo

struct HotkeyCombo: Equatable, Codable {
    var keyCode: UInt32
    var carbonModifiers: UInt32

    static let defaultCursorTeleport = HotkeyCombo(
        keyCode: UInt32(kVK_Space),
        carbonModifiers: UInt32(optionKey)
    )

    static let defaultMoveWindow = HotkeyCombo(
        keyCode: UInt32(kVK_Space),
        carbonModifiers: UInt32(optionKey | shiftKey)
    )

    static let defaultGatherWindows = HotkeyCombo(
        keyCode: UInt32(kVK_ANSI_D),
        carbonModifiers: UInt32(controlKey | optionKey | cmdKey)
    )

    static let defaultReturnToExternal = HotkeyCombo(
        keyCode: UInt32(kVK_ANSI_U),
        carbonModifiers: UInt32(controlKey | optionKey | cmdKey)
    )

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mods: UInt32 = 0
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        return mods
    }

    var displayString: String {
        var parts: [String] = []
        if (carbonModifiers & UInt32(controlKey)) != 0 { parts.append("⌃") }
        if (carbonModifiers & UInt32(optionKey)) != 0 { parts.append("⌥") }
        if (carbonModifiers & UInt32(shiftKey)) != 0 { parts.append("⇧") }
        if (carbonModifiers & UInt32(cmdKey)) != 0 { parts.append("⌘") }
        parts.append(Self.keyName(for: keyCode))
        return parts.joined(separator: " ")
    }

    private static func keyName(for keyCode: UInt32) -> String {
        switch Int(keyCode) {
        case kVK_Space: return "Espace"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Delete: return "⌫"
        case kVK_Escape: return "⎋"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        default:
            let map: [Int: String] = [
                kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D",
                kVK_ANSI_E: "E", kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H",
                kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
                kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P",
                kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
                kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
                kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
                kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
                kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7",
                kVK_ANSI_8: "8", kVK_ANSI_9: "9",
                kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=",
                kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]",
                kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'",
                kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".", kVK_ANSI_Slash: "/",
                kVK_ANSI_Grave: "`"
            ]
            return map[Int(keyCode)] ?? "Touche \(keyCode)"
        }
    }
}

// MARK: - Subtle Arrival Halo Overlay

private final class CursorHaloOverlay {
    private var panel: NSPanel?

    func show(atAppKitPoint pt: CGPoint) {
        let size: CGFloat = 68
        let rect = NSRect(x: pt.x - size / 2, y: pt.y - size / 2, width: size, height: size)

        let p: NSPanel
        if let existing = panel {
            p = existing
            p.setFrame(rect, display: false)
        } else {
            p = NSPanel(
                contentRect: rect,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            panel = p
        }

        let host = NSView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        host.wantsLayer = true

        let ring = CAShapeLayer()
        let insetRect = CGRect(x: 10, y: 10, width: size - 20, height: size - 20)
        ring.path = CGPath(ellipseIn: insetRect, transform: nil)
        ring.fillColor = NSColor.controlAccentColor.withAlphaComponent(0.14).cgColor
        ring.strokeColor = NSColor.controlAccentColor.withAlphaComponent(0.92).cgColor
        ring.lineWidth = 2.6
        ring.frame = host.bounds
        ring.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        ring.position = CGPoint(x: size / 2, y: size / 2)
        host.layer?.addSublayer(ring)

        p.contentView = host
        p.alphaValue = 1.0
        p.orderFrontRegardless()

        let scaleAnim = CABasicAnimation(keyPath: "transform.scale")
        scaleAnim.fromValue = 0.45
        scaleAnim.toValue = 1.25

        let opacityAnim = CABasicAnimation(keyPath: "opacity")
        opacityAnim.fromValue = 1.0
        opacityAnim.toValue = 0.0

        let group = CAAnimationGroup()
        group.animations = [scaleAnim, opacityAnim]
        group.duration = 0.34
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        group.fillMode = .forwards
        group.isRemovedOnCompletion = false

        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak p] in
            p?.orderOut(nil)
        }
        ring.add(group, forKey: "haloPulse")
        CATransaction.commit()
    }
}

// MARK: - Cursor Portal Controller

final class CursorPortalController {
    static let shared = CursorPortalController()

    private static let hotkeySignature: OSType = 0x53444B50 // 'SDKP'
    private static let teleportHotkeyID: UInt32 = 1
    private static let moveWindowHotkeyID: UInt32 = 2
    private static let gatherWindowsHotkeyID: UInt32 = 3
    private static let returnToExternalHotkeyID: UInt32 = 4

    private var eventHandlerRef: EventHandlerRef?
    private var teleportHotKeyRef: EventHotKeyRef?
    private var moveWindowHotKeyRef: EventHotKeyRef?
    private var gatherWindowsHotKeyRef: EventHotKeyRef?
    private var returnToExternalHotKeyRef: EventHotKeyRef?

    private var lastCursorPosByDisplayID: [CGDirectDisplayID: CGPoint] = [:]
    private let halo = CursorHaloOverlay()
    private var isStarted = false
    private var edgePortalMonitor: Any?
    private var localEdgePortalMonitor: Any?
    private var lastEdgePortalTime: CFAbsoluteTime = 0
    private var cursorLockTap: CFMachPort?
    private var cursorLockSource: CFRunLoopSource?

    private init() {}

    func start() {
        guard !isStarted else {
            reloadHotkeys()
            syncEdgePortalMonitor()
            return
        }
        isStarted = true
        installCarbonHandler()
        reloadHotkeys()
        syncEdgePortalMonitor()
    }

    func stop() {
        unregisterHotkeys()
        stopEdgePortalMonitor()
        teardownCursorLockTap()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
        isStarted = false
    }

    func syncCursorLock() {
        let shouldLock = (AppDelegate.shared?.isSwitchedToOtherInput == true)
            && DockSettings.shared.lockCursorWhenSwitched
            && NSScreen.screens.count > 1
            && SuperDockPermissions.hasAccessibility

        if shouldLock {
            if cursorLockTap == nil {
                installCursorLockTap()
            }
            clampCursorToPrimaryIfNeeded()
        } else {
            teardownCursorLockTap()
        }
    }

    private func clampCursorToPrimaryIfNeeded() {
        guard let primary = NSScreen.screens.first(where: { DockSettings.shared.isPrimaryDisplay($0) }) ?? NSScreen.screens.first else { return }
        let primaryCG = WindowManagerEngine.appKitRectToCG(primary.frame)
        let mouseCG = WindowManagerEngine.appKitToCGPoint(NSEvent.mouseLocation)
        if !primaryCG.contains(mouseCG) {
            let clamped = CGPoint(
                x: min(max(mouseCG.x, primaryCG.minX + 1), primaryCG.maxX - 2),
                y: min(max(mouseCG.y, primaryCG.minY + 2), primaryCG.maxY - 2)
            )
            warpCursor(toCGPoint: clamped, showHalo: false)
        }
    }

    private func installCursorLockTap() {
        let mask: CGEventMask = (1 << CGEventType.mouseMoved.rawValue)
            | (1 << CGEventType.leftMouseDragged.rawValue)
            | (1 << CGEventType.rightMouseDragged.rawValue)
            | (1 << CGEventType.otherMouseDragged.rawValue)

        let callback: CGEventTapCallBack = { _, type, cgEvent, refcon in
            guard let refcon = refcon else { return Unmanaged.passUnretained(cgEvent) }
            let controller = Unmanaged<CursorPortalController>.fromOpaque(refcon).takeUnretainedValue()

            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = controller.cursorLockTap {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
                return Unmanaged.passUnretained(cgEvent)
            }

            guard (AppDelegate.shared?.isSwitchedToOtherInput == true),
                  DockSettings.shared.lockCursorWhenSwitched,
                  let primary = NSScreen.screens.first(where: { DockSettings.shared.isPrimaryDisplay($0) }) ?? NSScreen.screens.first else {
                return Unmanaged.passUnretained(cgEvent)
            }

            let primaryCG = WindowManagerEngine.appKitRectToCG(primary.frame)
            let loc = cgEvent.location
            if loc.x < primaryCG.minX || loc.x >= primaryCG.maxX || loc.y < primaryCG.minY || loc.y >= primaryCG.maxY {
                let clamped = CGPoint(
                    x: min(max(loc.x, primaryCG.minX), primaryCG.maxX - 1),
                    y: min(max(loc.y, primaryCG.minY), primaryCG.maxY - 1)
                )
                cgEvent.location = clamped
                CGWarpMouseCursorPosition(clamped)
                CGAssociateMouseAndMouseCursorPosition(boolean_t(1))
            }
            return Unmanaged.passUnretained(cgEvent)
        }

        if let src = CGEventSource(stateID: .hidSystemState) {
            src.localEventsSuppressionInterval = 0.0
        }
        if let src = CGEventSource(stateID: .combinedSessionState) {
            src.localEventsSuppressionInterval = 0.0
        }

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: selfPtr
        ) else { return }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        cursorLockTap = tap
        cursorLockSource = source
    }

    private func teardownCursorLockTap() {
        if let tap = cursorLockTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = cursorLockSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            cursorLockSource = nil
        }
        cursorLockTap = nil
    }

    func syncEdgePortalMonitor() {
        if DockSettings.shared.edgePortalEnabled {
            if edgePortalMonitor == nil {
                edgePortalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
                    self?.checkBlockedEdgePortal()
                }
            }
            if localEdgePortalMonitor == nil {
                localEdgePortalMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
                    self?.checkBlockedEdgePortal()
                    return event
                }
            }
        } else {
            stopEdgePortalMonitor()
        }
    }

    private func stopEdgePortalMonitor() {
        if let m = edgePortalMonitor {
            NSEvent.removeMonitor(m)
            edgePortalMonitor = nil
        }
        if let lm = localEdgePortalMonitor {
            NSEvent.removeMonitor(lm)
            localEdgePortalMonitor = nil
        }
    }

    /// Edge crossing behavior between stacked displays:
    /// - When `edgePortalEnabled` is true:
    ///   - In the center overlap directly above the MacBook: 100% natural straight-down macOS crossing (no jump!).
    ///   - On the blocked bottom-left / bottom-right overhangs of the ultrawide: smoothly portals to top-left / top-right of MacBook.
    private func checkBlockedEdgePortal() {
        guard AppDelegate.shared?.isSwitchedToOtherInput != true else { return }
        let screens = NSScreen.screens
        guard screens.count > 1 else { return }

        let now = CFAbsoluteTimeGetCurrent()
        guard (now - lastEdgePortalTime) > 0.25 else { return }

        let mouse = NSEvent.mouseLocation
        guard let current = screens.first(where: { $0.frame.insetBy(dx: -2, dy: -2).contains(mouse) }) else { return }

        // Only act when reaching the very bottom edge of an upper display
        guard mouse.y <= current.frame.minY + 4.0 else { return }
        guard let below = screens.first(where: {
            $0 != current && abs($0.frame.maxY - current.frame.minY) <= 8.0
        }) else { return }

        // Let the middle zone (directly above `below`) cross 100% naturally in a straight line!
        // Only portal when the cursor hits the blocked left or right overhang.
        let targetX: CGFloat
        if mouse.x < below.frame.minX {
            targetX = below.frame.minX + 20.0
        } else if mouse.x > below.frame.maxX {
            targetX = below.frame.maxX - 20.0
        } else {
            return
        }

        lastEdgePortalTime = now
        let targetAppKit = CGPoint(x: round(targetX), y: below.frame.maxY - 22.0)
        warpCursor(toCGPoint: WindowManagerEngine.appKitToCGPoint(targetAppKit), showHalo: false)
    }

    func reloadHotkeys() {
        unregisterHotkeys()
        let settings = DockSettings.shared

        if settings.cursorTeleportEnabled {
            let combo = settings.cursorTeleportHotkey
            let hotKeyID = EventHotKeyID(signature: Self.hotkeySignature, id: Self.teleportHotkeyID)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(
                combo.keyCode,
                combo.carbonModifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if status == noErr {
                teleportHotKeyRef = ref
            }
        }

        if settings.moveWindowHotkeyEnabled {
            let combo = settings.moveWindowHotkey
            let hotKeyID = EventHotKeyID(signature: Self.hotkeySignature, id: Self.moveWindowHotkeyID)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(
                combo.keyCode,
                combo.carbonModifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if status == noErr {
                moveWindowHotKeyRef = ref
            }
        }

        do {
            let combo = settings.gatherWindowsHotkey
            let hotKeyID = EventHotKeyID(signature: Self.hotkeySignature, id: Self.gatherWindowsHotkeyID)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(
                combo.keyCode,
                combo.carbonModifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if status == noErr {
                gatherWindowsHotKeyRef = ref
            }
        }

        do {
            let combo = settings.returnToExternalHotkey
            let hotKeyID = EventHotKeyID(signature: Self.hotkeySignature, id: Self.returnToExternalHotkeyID)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(
                combo.keyCode,
                combo.carbonModifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if status == noErr {
                returnToExternalHotKeyRef = ref
            }
        }
    }

    private func unregisterHotkeys() {
        if let ref = teleportHotKeyRef {
            UnregisterEventHotKey(ref)
            teleportHotKeyRef = nil
        }
        if let ref = moveWindowHotKeyRef {
            UnregisterEventHotKey(ref)
            moveWindowHotKeyRef = nil
        }
        if let ref = gatherWindowsHotKeyRef {
            UnregisterEventHotKey(ref)
            gatherWindowsHotKeyRef = nil
        }
        if let ref = returnToExternalHotKeyRef {
            UnregisterEventHotKey(ref)
            returnToExternalHotKeyRef = nil
        }
    }

    private func installCarbonHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let callback: EventHandlerUPP = { _, event, _ in
            guard let event = event else { return OSStatus(eventNotHandledErr) }
            var hkID = EventHotKeyID()
            let err = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hkID
            )
            guard err == noErr, hkID.signature == CursorPortalController.hotkeySignature else {
                return OSStatus(eventNotHandledErr)
            }
            DispatchQueue.main.async {
                if hkID.id == CursorPortalController.teleportHotkeyID {
                    CursorPortalController.shared.teleportCursorToNextScreen()
                } else if hkID.id == CursorPortalController.moveWindowHotkeyID {
                    WindowManagerEngine.moveFrontmostWindowToNextScreen()
                } else if hkID.id == CursorPortalController.gatherWindowsHotkeyID {
                    ExternalDisplayDDCController.shared.noteManualInputSwitch()
                    WindowManagerEngine.gatherAllWindowsToPrimary(switchInputToDisplayPort: DockSettings.shared.gatherAlsoSwitchesToDP)
                    AppDelegate.shared?.setKVMSwitchedToDP(true)
                } else if hkID.id == CursorPortalController.returnToExternalHotkeyID {
                    ExternalDisplayDDCController.shared.noteManualInputSwitch()
                    WindowManagerEngine.restoreGatheredWindowsToExternal(switchInputToUSBC: true)
                    AppDelegate.shared?.setKVMSwitchedToDP(false)
                }
            }
            return noErr
        }
        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )
    }

    /// Teleports the mouse cursor to the next display, restoring its last known position on that display (or center).
    func teleportCursorToNextScreen() {
        let screens = NSScreen.screens
        guard screens.count > 1 else { return }

        let currentAppKit = NSEvent.mouseLocation
        let currentScreen = screens.first(where: { $0.frame.contains(currentAppKit) }) ?? screens[0]
        let currentID = WindowManagerEngine.screenDisplayID(currentScreen)

        // Remember current position on the screen we're leaving
        lastCursorPosByDisplayID[currentID] = currentAppKit

        guard let targetScreen = WindowManagerEngine.nextScreen(after: currentScreen) else { return }
        let targetID = WindowManagerEngine.screenDisplayID(targetScreen)

        let targetAppKit: CGPoint
        if let remembered = lastCursorPosByDisplayID[targetID], targetScreen.frame.contains(remembered) {
            targetAppKit = remembered
        } else {
            targetAppKit = CGPoint(x: targetScreen.visibleFrame.midX, y: targetScreen.visibleFrame.midY)
        }

        let targetCG = WindowManagerEngine.appKitToCGPoint(targetAppKit)
        warpCursor(toCGPoint: targetCG, showHalo: DockSettings.shared.cursorTeleportShowHalo)
    }

    func warpCursor(toCGPoint cgPoint: CGPoint, showHalo: Bool) {
        CGWarpMouseCursorPosition(cgPoint)
        CGAssociateMouseAndMouseCursorPosition(boolean_t(1))

        if showHalo && DockSettings.shared.cursorTeleportShowHalo {
            let akPt = WindowManagerEngine.appKitToCGPoint(cgPoint) // symmetric Y flip relative to primary screen height
            halo.show(atAppKitPoint: akPt)
        }
    }
}

// MARK: - Interactive Hotkey Recorder Button (for Preferences UI)

final class HotkeyRecorderButton: NSButton {
    var combo: HotkeyCombo {
        didSet { updateTitle() }
    }
    var onChange: ((HotkeyCombo) -> Void)?

    private var isRecording = false
    private var localMonitor: Any?

    init(frame: NSRect, initialCombo: HotkeyCombo) {
        self.combo = initialCombo
        super.init(frame: frame)
        self.bezelStyle = .rounded
        self.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        self.target = self
        self.action = #selector(toggleRecording)
        updateTitle()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        stopRecording()
    }

    private func updateTitle() {
        title = isRecording ? "Appuyez sur un raccourci… (Échap)" : combo.displayString
    }

    @objc private func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        isRecording = true
        updateTitle()
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, self.isRecording else { return event }
            if event.keyCode == UInt16(kVK_Escape) {
                self.stopRecording()
                return nil
            }
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard !flags.isEmpty else {
                NSSound.beep()
                return nil
            }
            let newCombo = HotkeyCombo(
                keyCode: UInt32(event.keyCode),
                carbonModifiers: HotkeyCombo.carbonModifiers(from: flags)
            )
            self.combo = newCombo
            self.stopRecording()
            self.onChange?(newCombo)
            return nil
        }
    }

    func stopRecording() {
        isRecording = false
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }
        updateTitle()
    }
}
