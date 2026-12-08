import Cocoa
import Carbon.HIToolbox
import ApplicationServices

// MARK: - Window Snap Actions (Mini-Rectangle)

enum WindowSnapAction: String, CaseIterable, Codable, Identifiable {
    case leftHalf
    case rightHalf
    case maximize
    case center
    case topHalf
    case bottomHalf
    case firstThird
    case centerThird
    case lastThird
    case firstTwoThirds
    case lastTwoThirds
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight
    case almostMaximize
    case restore

    var id: String { rawValue }

    var isEssential: Bool {
        switch self {
        case .leftHalf, .rightHalf, .maximize, .center:
            return true
        default:
            return false
        }
    }

    var titleFR: String {
        switch self {
        case .leftHalf:       return "Moitié gauche"
        case .rightHalf:      return "Moitié droite"
        case .maximize:       return "Maximiser (hors Dock)"
        case .center:         return "Centrer"
        case .topHalf:        return "Moitié haute"
        case .bottomHalf:     return "Moitié basse"
        case .firstThird:     return "Tiers gauche (1/3)"
        case .centerThird:    return "Tiers central (1/3)"
        case .lastThird:      return "Tiers droit (1/3)"
        case .firstTwoThirds: return "Deux tiers gauche (2/3)"
        case .lastTwoThirds:  return "Deux tiers droit (2/3)"
        case .topLeft:        return "Quart haut-gauche"
        case .topRight:       return "Quart haut-droite"
        case .bottomLeft:     return "Quart bas-gauche"
        case .bottomRight:    return "Quart bas-droite"
        case .almostMaximize: return "Presque maximiser (90 %)"
        case .restore:        return "Restaurer la taille"
        }
    }

    var sfSymbol: String {
        switch self {
        case .leftHalf:       return "rectangle.lefthalf.filled"
        case .rightHalf:      return "rectangle.righthalf.filled"
        case .maximize:       return "rectangle.inset.filled"
        case .center:         return "rectangle.center.inset.filled"
        case .topHalf:        return "rectangle.tophalf.filled"
        case .bottomHalf:     return "rectangle.bottomhalf.filled"
        case .firstThird:     return "rectangle.leadingthird.inset.filled"
        case .centerThird:    return "rectangle.center.inset.filled"
        case .lastThird:      return "rectangle.trailingthird.inset.filled"
        case .firstTwoThirds: return "sidebar.left"
        case .lastTwoThirds:  return "sidebar.right"
        case .topLeft:        return "square.grid.2x2"
        case .topRight:       return "square.grid.2x2"
        case .bottomLeft:     return "square.grid.2x2"
        case .bottomRight:    return "square.grid.2x2"
        case .almostMaximize: return "arrow.up.left.and.arrow.down.right"
        case .restore:        return "arrow.uturn.backward.square"
        }
    }

    var defaultHotkey: HotkeyCombo? {
        let ctrlCmd = UInt32(controlKey | cmdKey)
        let ctrlOpt = UInt32(controlKey | optionKey)
        let ctrlCmdOpt = UInt32(controlKey | cmdKey | optionKey)
        switch self {
        case .leftHalf:       return HotkeyCombo(keyCode: UInt32(kVK_LeftArrow), carbonModifiers: ctrlCmd)
        case .rightHalf:      return HotkeyCombo(keyCode: UInt32(kVK_RightArrow), carbonModifiers: ctrlCmd)
        case .maximize:       return HotkeyCombo(keyCode: UInt32(kVK_UpArrow), carbonModifiers: ctrlCmd)
        case .center:         return HotkeyCombo(keyCode: UInt32(kVK_DownArrow), carbonModifiers: ctrlCmd)
        case .topHalf:        return HotkeyCombo(keyCode: UInt32(kVK_UpArrow), carbonModifiers: ctrlCmdOpt)
        case .bottomHalf:     return HotkeyCombo(keyCode: UInt32(kVK_DownArrow), carbonModifiers: ctrlCmdOpt)
        case .firstThird:     return HotkeyCombo(keyCode: UInt32(kVK_ANSI_D), carbonModifiers: ctrlOpt)
        case .centerThird:    return HotkeyCombo(keyCode: UInt32(kVK_ANSI_F), carbonModifiers: ctrlOpt)
        case .lastThird:      return HotkeyCombo(keyCode: UInt32(kVK_ANSI_G), carbonModifiers: ctrlOpt)
        case .firstTwoThirds: return HotkeyCombo(keyCode: UInt32(kVK_ANSI_E), carbonModifiers: ctrlOpt)
        case .lastTwoThirds:  return HotkeyCombo(keyCode: UInt32(kVK_ANSI_T), carbonModifiers: ctrlOpt)
        case .topLeft:        return HotkeyCombo(keyCode: UInt32(kVK_ANSI_U), carbonModifiers: ctrlOpt)
        case .topRight:       return HotkeyCombo(keyCode: UInt32(kVK_ANSI_I), carbonModifiers: ctrlOpt)
        case .bottomLeft:     return HotkeyCombo(keyCode: UInt32(kVK_ANSI_J), carbonModifiers: ctrlOpt)
        case .bottomRight:    return HotkeyCombo(keyCode: UInt32(kVK_ANSI_K), carbonModifiers: ctrlOpt)
        case .almostMaximize: return HotkeyCombo(keyCode: UInt32(kVK_Return), carbonModifiers: ctrlCmd)
        case .restore:        return HotkeyCombo(keyCode: UInt32(kVK_Delete), carbonModifiers: ctrlCmd)
        }
    }

    var carbonHotkeyID: UInt32 {
        UInt32(100 + (WindowSnapAction.allCases.firstIndex(of: self) ?? 0))
    }

    static func from(carbonHotkeyID id: UInt32) -> WindowSnapAction? {
        let idx = Int(id) - 100
        guard idx >= 0 && idx < allCases.count else { return nil }
        return allCases[idx]
    }
}

// MARK: - Brief Target Frame Visual Overlay

private final class SnapPreviewOverlay {
    private var panel: NSPanel?

    func showLive(appKitRect: NSRect) {
        let p = ensurePanel(initialRect: appKitRect)
        if p.isVisible {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.10
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                p.animator().setFrame(appKitRect, display: true)
            }
        } else {
            p.setFrame(appKitRect, display: false)
            p.alphaValue = 1.0
            p.orderFrontRegardless()
        }
    }

    func hideLive() {
        guard let p = panel, p.isVisible else { return }
        p.orderOut(nil)
    }

    func flash(appKitRect: NSRect) {
        let p = ensurePanel(initialRect: appKitRect)
        p.setFrame(appKitRect, display: false)
        p.alphaValue = 1.0
        p.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.22
            p.animator().alphaValue = 0.0
        }, completionHandler: { [weak p] in
            p?.orderOut(nil)
        })
    }

    private func ensurePanel(initialRect: NSRect) -> NSPanel {
        if let existing = panel {
            return existing
        }
        let p = NSPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.floatingWindow)))
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        let v = NSView(frame: NSRect(origin: .zero, size: initialRect.size))
        v.autoresizingMask = [.width, .height]
        v.wantsLayer = true
        v.layer?.cornerRadius = 12
        v.layer?.cornerCurve = .continuous
        v.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.14).cgColor
        v.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.75).cgColor
        v.layer?.borderWidth = 2.0
        p.contentView = v
        panel = p
        return p
    }
}

// MARK: - Window Snapper Controller (Mini-Rectangle Engine)

final class WindowSnapperController {
    static let shared = WindowSnapperController()

    private static let hotkeySignature: OSType = 0x5344534E // 'SDSN'
    private var eventHandlerRef: EventHandlerRef?
    private var registeredHotKeys: [EventHotKeyRef] = []
    private var isStarted = false

    // Undo / restore history & repeated-press cycling state
    private var savedFramesByWinKey: [String: CGRect] = [:]
    private var lastCycleState: (winKey: String, baseAction: WindowSnapAction, step: Int, at: CFAbsoluteTime)?
    private let overlay = SnapPreviewOverlay()

    // Linked Split-View Resize state
    private struct LinkedResizeSession {
        let primaryElem: AXUIElement
        let primaryInitialFrame: CGRect
        let neighborElem: AXUIElement
        let neighborAppElem: AXUIElement
        let neighborInitialFrame: CGRect
        let sharedIsRightOfPrimary: Bool
        let initialGap: CGFloat
        var didStartResizing: Bool = false
    }
    private var mouseMonitor: Any?
    private var keyTap: CFMachPort?
    private var keyTapSource: CFRunLoopSource?
    private var throwAnchorPoint: CGPoint?
    private var pendingThrowAction: WindowSnapAction?
    private var throwTargetScreen: NSScreen?
    private var throwTargetWindow: (winElem: AXUIElement, appElem: AXUIElement, pid: pid_t)?
    private var throwCancelledByKey: Bool = false
    private let throwDot = ThrowOriginDotOverlay()
    private var linkedSession: LinkedResizeSession?
    private var lastDragSyncTime: CFAbsoluteTime = 0
    private var lastHoverProbeTime: CFAbsoluteTime = 0
    private var isNeighborResizeInFlight: Bool = false
    private let splitHandle = SplitHandleOverlay()

    private init() {}

    func start() {
        guard !isStarted else {
            reloadHotkeys()
            syncLinkedResizeMonitor()
            syncKeyAndThrowTap()
            return
        }
        isStarted = true
        installCarbonHandler()
        reloadHotkeys()
        syncLinkedResizeMonitor()
        syncKeyAndThrowTap()
    }

    func stop() {
        unregisterAllHotkeys()
        stopLinkedResizeMonitor()
        teardownKeyAndThrowTap()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
        isStarted = false
    }

    func syncLinkedResizeMonitor() {
        if DockSettings.shared.windowSnapLinkedResize {
            if mouseMonitor == nil {
                mouseMonitor = NSEvent.addGlobalMonitorForEvents(
                    matching: [.mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp]
                ) { [weak self] event in
                    self?.handleGlobalMouseEvent(event)
                }
            }
        } else {
            stopLinkedResizeMonitor()
        }
    }

    private func stopLinkedResizeMonitor() {
        if let monitor = mouseMonitor {
            NSEvent.removeMonitor(monitor)
            mouseMonitor = nil
        }
        linkedSession = nil
        splitHandle.hide()
    }

    func reloadHotkeys() {
        unregisterAllHotkeys()
        syncKeyAndThrowTap()
        let settings = DockSettings.shared
        guard settings.windowSnapEnabled else { return }

        for action in WindowSnapAction.allCases {
            guard let combo = settings.windowSnapHotkey(for: action) else { continue }
            let hkID = EventHotKeyID(signature: Self.hotkeySignature, id: action.carbonHotkeyID)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(
                combo.keyCode,
                combo.carbonModifiers,
                hkID,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if status == noErr, let ref = ref {
                registeredHotKeys.append(ref)
            }
        }
    }

    // MARK: - Reliable CGEventTap for Keyboard Snap + ⌃⌘ Mouse Throw (Rectangle Pro style)

    private func syncKeyAndThrowTap() {
        if DockSettings.shared.windowSnapEnabled && SuperDockPermissions.hasAccessibility {
            if keyTap == nil {
                installKeyAndThrowTap()
            }
        } else {
            teardownKeyAndThrowTap()
        }
    }

    private func installKeyAndThrowTap() {
        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.flagsChanged.rawValue)
            | (CGEventMask(1) << CGEventType.mouseMoved.rawValue)

        let callback: CGEventTapCallBack = { _, type, cgEvent, refcon in
            guard let refcon = refcon else { return Unmanaged.passUnretained(cgEvent) }
            let ctrl = Unmanaged<WindowSnapperController>.fromOpaque(refcon).takeUnretainedValue()

            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let t = ctrl.keyTap { CGEvent.tapEnable(tap: t, enable: true) }
                return Unmanaged.passUnretained(cgEvent)
            }

            if ctrl.handleTapEvent(type: type, cgEvent: cgEvent) {
                return nil
            }
            return Unmanaged.passUnretained(cgEvent)
        }

        let ptr = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: ptr
        ) else { return }

        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        keyTap = tap
        keyTapSource = src
    }

    private func teardownKeyAndThrowTap() {
        if let tap = keyTap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let src = keyTapSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
            keyTapSource = nil
        }
        keyTap = nil
        resetThrowState()
    }

    private func resetThrowState() {
        throwAnchorPoint = nil
        pendingThrowAction = nil
        throwTargetScreen = nil
        throwTargetWindow = nil
        throwCancelledByKey = false
        DispatchQueue.main.async { [weak self] in
            self?.throwDot.hide()
            self?.overlay.hideLive()
        }
    }

    /// Resolves the window directly under the mouse cursor (Rectangle Pro behavior), falling back to frontmost app.
    private func resolveWindowUnderCursorOrFrontmost(atAppKitPoint pt: CGPoint) -> (winElem: AXUIElement, appElem: AXUIElement, pid: pid_t)? {
        let cgPt = WindowManagerEngine.appKitToCGPoint(pt)
        let sysWide = AXUIElementCreateSystemWide()
        var elemRef: AXUIElement?
        if AXUIElementCopyElementAtPosition(sysWide, Float(cgPt.x), Float(cgPt.y), &elemRef) == .success,
           let elem = elemRef {
            var pid: pid_t = 0
            if AXUIElementGetPid(elem, &pid) == .success,
               pid != ProcessInfo.processInfo.processIdentifier {
                var winRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(elem, kAXWindowAttribute as CFString, &winRef) == .success,
                   let w = winRef {
                    return (w as! AXUIElement, AXUIElementCreateApplication(pid), pid)
                }
                let appElem = AXUIElementCreateApplication(pid)
                var fwRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(appElem, kAXFocusedWindowAttribute as CFString, &fwRef) == .success,
                   let fw = fwRef {
                    return (fw as! AXUIElement, appElem, pid)
                }
            }
        }
        if let frontApp = NSWorkspace.shared.frontmostApplication,
           frontApp.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            let pid = frontApp.processIdentifier
            let appElem = AXUIElementCreateApplication(pid)
            var fwRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(appElem, kAXFocusedWindowAttribute as CFString, &fwRef) == .success,
               let fw = fwRef {
                return (fw as! AXUIElement, appElem, pid)
            }
        }
        return nil
    }

    private func actionForThrowVector(dx: CGFloat, dy: CGFloat) -> WindowSnapAction? {
        let dist = hypot(dx, dy)
        guard dist >= 26.0 else { return nil } // Return near center dot to cancel cleanly
        // Angle in degrees: 0 = Right, 90 = Up, 180/-180 = Left, -90 = Down
        let deg = atan2(dy, dx) * 180.0 / .pi
        if deg >= -25 && deg <= 25 { return .rightHalf }
        if deg > 25 && deg < 65 { return .topRight }
        if deg >= 65 && deg <= 115 { return .maximize }
        if deg > 115 && deg < 155 { return .topLeft }
        if deg >= 155 || deg <= -155 { return .leftHalf }
        if deg > -155 && deg < -115 { return .bottomLeft }
        if deg >= -115 && deg <= -65 { return .center }
        return .bottomRight
    }

    private func handleTapEvent(type: CGEventType, cgEvent: CGEvent) -> Bool {
        let settings = DockSettings.shared
        guard settings.windowSnapEnabled else { return false }

        let flags = cgEvent.flags
        let isCtrlCmdOnly = flags.contains(.maskControl)
            && flags.contains(.maskCommand)
            && !flags.contains(.maskAlternate)
            && !flags.contains(.maskShift)

        if type == .flagsChanged {
            if isCtrlCmdOnly {
                if throwAnchorPoint == nil {
                    let pt = NSEvent.mouseLocation
                    throwAnchorPoint = pt
                    pendingThrowAction = nil
                    throwCancelledByKey = false
                    throwTargetScreen = NSScreen.screens.first(where: { $0.frame.contains(pt) }) ?? NSScreen.main
                    throwTargetWindow = resolveWindowUnderCursorOrFrontmost(atAppKitPoint: pt)
                    DispatchQueue.main.async { [weak self] in
                        self?.throwDot.show(atAppKitPoint: pt)
                    }
                }
            } else if throwAnchorPoint != nil {
                // Released ⌃⌘ -> commit the previewed snap cleanly!
                let committedAction = throwCancelledByKey ? nil : pendingThrowAction
                let committedTarget = throwTargetWindow
                let committedScreen = throwTargetScreen
                resetThrowState()
                if let action = committedAction {
                    DispatchQueue.main.async { [weak self] in
                        self?.perform(action, explicitTarget: committedTarget, preferredScreen: committedScreen, showFlash: false)
                    }
                }
            }
            return false
        }

        if type == .mouseMoved {
            guard isCtrlCmdOnly, let anchor = throwAnchorPoint, !throwCancelledByKey else {
                if !isCtrlCmdOnly && throwAnchorPoint != nil {
                    resetThrowState()
                }
                return false
            }
            let current = NSEvent.mouseLocation
            let dx = current.x - anchor.x
            let dy = current.y - anchor.y
            let action = actionForThrowVector(dx: dx, dy: dy)
            if action != pendingThrowAction {
                pendingThrowAction = action
                if let act = action, let screen = throwTargetScreen {
                    let usable = settings.windowSnapRespectDock
                        ? WindowManagerEngine.effectiveVisibleFrameAppKit(for: screen)
                        : screen.visibleFrame
                    let gap = CGFloat(max(0, min(24, settings.windowSnapGap)))
                    let curFrame = throwTargetWindow.flatMap { readAXFrame(of: $0.winElem) } ?? CGRect(x: 0, y: 0, width: 1000, height: 700)
                    let previewRect = computeTargetAppKitRect(for: act, in: usable, currentCG: curFrame, gap: gap)
                    DispatchQueue.main.async { [weak self] in
                        self?.overlay.showLive(appKitRect: previewRect)
                    }
                } else {
                    DispatchQueue.main.async { [weak self] in
                        self?.overlay.hideLive()
                    }
                }
            }
            return false
        }

        if type == .keyDown {
            throwCancelledByKey = true
            pendingThrowAction = nil
            DispatchQueue.main.async { [weak self] in
                self?.throwDot.hide()
                self?.overlay.hideLive()
            }

            let keyCode = UInt32(cgEvent.getIntegerValueField(.keyboardEventKeycode))
            var carbonMods: UInt32 = 0
            if flags.contains(.maskCommand) { carbonMods |= UInt32(cmdKey) }
            if flags.contains(.maskAlternate) { carbonMods |= UInt32(optionKey) }
            if flags.contains(.maskControl) { carbonMods |= UInt32(controlKey) }
            if flags.contains(.maskShift) { carbonMods |= UInt32(shiftKey) }
            guard carbonMods != 0 else { return false }

            for action in WindowSnapAction.allCases {
                if let combo = settings.windowSnapHotkey(for: action),
                   combo.keyCode == keyCode && combo.carbonModifiers == carbonMods {
                    DispatchQueue.main.async { [weak self] in
                        self?.perform(action)
                    }
                    return true
                }
            }
        }
        return false
    }

    private func unregisterAllHotkeys() {
        for ref in registeredHotKeys {
            UnregisterEventHotKey(ref)
        }
        registeredHotKeys.removeAll()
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
            guard err == noErr,
                  hkID.signature == WindowSnapperController.hotkeySignature,
                  let action = WindowSnapAction.from(carbonHotkeyID: hkID.id) else {
                return OSStatus(eventNotHandledErr)
            }
            DispatchQueue.main.async {
                WindowSnapperController.shared.perform(action)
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

    // MARK: - Perform Window Snap

    func perform(
        _ requestedAction: WindowSnapAction,
        explicitTarget: (winElem: AXUIElement, appElem: AXUIElement, pid: pid_t)? = nil,
        preferredScreen: NSScreen? = nil,
        showFlash: Bool = true
    ) {
        guard SuperDockPermissions.hasAccessibility else {
            SuperDockPermissions.requestAccessibility()
            return
        }

        let pid: pid_t
        let appElem: AXUIElement
        let winElem: AXUIElement

        if let explicit = explicitTarget {
            pid = explicit.pid
            appElem = explicit.appElem
            winElem = explicit.winElem
        } else {
            guard let frontApp = NSWorkspace.shared.frontmostApplication,
                  frontApp.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
                return
            }
            pid = frontApp.processIdentifier
            appElem = AXUIElementCreateApplication(pid)
            var focusedRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(appElem, kAXFocusedWindowAttribute as CFString, &focusedRef) == .success,
                  let fw = focusedRef else {
                return
            }
            winElem = fw as! AXUIElement
        }

        // If the window is in native macOS Fullscreen Space, gracefully exit Fullscreen first
        // and then snap it to the requested side once macOS finishes the space transition.
        var fsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(winElem, "AXFullScreen" as CFString, &fsRef) == .success,
           (fsRef as? NSNumber)?.boolValue == true {
            _ = AXUIElementSetAttributeValue(winElem, "AXFullScreen" as CFString, kCFBooleanFalse)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.70) { [weak self] in
                self?.perform(requestedAction, explicitTarget: explicitTarget, preferredScreen: preferredScreen, showFlash: showFlash)
            }
            return
        }

        // Only snap standard windows (never sheets/popovers)
        var subroleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(winElem, kAXSubroleAttribute as CFString, &subroleRef) == .success,
           let subrole = subroleRef as? String,
           !subrole.isEmpty && subrole != (kAXStandardWindowSubrole as String) {
            return
        }

        guard let currentCG = readAXFrame(of: winElem) else { return }
        guard let screen = preferredScreen ?? WindowManagerEngine.screenContaining(cgRect: currentCG) ?? NSScreen.main else { return }

        let winKey = "\(pid)-\(CFHash(winElem))"
        let settings = DockSettings.shared

        // Handle Restore action
        if requestedAction == .restore {
            if let savedCG = savedFramesByWinKey[winKey] {
                applyAXFrameWithElectronFallback(savedCG, to: winElem, appElem: appElem)
                if showFlash && settings.windowSnapShowOverlay {
                    overlay.flash(appKitRect: WindowManagerEngine.cgRectToAppKit(savedCG))
                }
            }
            return
        }

        // Save original frame the first time this window is snapped
        if savedFramesByWinKey[winKey] == nil {
            savedFramesByWinKey[winKey] = currentCG
        }

        // Optional Rectangle-style repeated-press cycling: 1/2 -> 2/3 -> 1/3
        let effectiveAction = resolveCycledAction(requestedAction, winKey: winKey, enabled: settings.windowSnapCycleSizes)

        let usableAppKit: NSRect
        if settings.windowSnapRespectDock {
            usableAppKit = WindowManagerEngine.effectiveVisibleFrameAppKit(for: screen)
        } else {
            usableAppKit = screen.visibleFrame
        }

        let gap = CGFloat(max(0, min(24, settings.windowSnapGap)))
        let targetAppKit = computeTargetAppKitRect(for: effectiveAction, in: usableAppKit, currentCG: currentCG, gap: gap)
        let targetCG = WindowManagerEngine.appKitRectToCG(targetAppKit)

        applyAXFrameWithElectronFallback(targetCG, to: winElem, appElem: appElem)
        _ = AXUIElementPerformAction(winElem, kAXRaiseAction as CFString)
        if explicitTarget != nil, let app = NSRunningApplication(processIdentifier: pid) {
            app.activate()
        }

        if showFlash && settings.windowSnapShowOverlay {
            overlay.flash(appKitRect: targetAppKit)
        }
    }

    private func resolveCycledAction(_ action: WindowSnapAction, winKey: String, enabled: Bool) -> WindowSnapAction {
        guard enabled && (action == .leftHalf || action == .rightHalf) else {
            lastCycleState = nil
            return action
        }
        let now = CFAbsoluteTimeGetCurrent()
        let nextStep: Int
        if let prev = lastCycleState,
           prev.winKey == winKey,
           prev.baseAction == action,
           (now - prev.at) < 2.2 {
            nextStep = (prev.step + 1) % 3
        } else {
            nextStep = 0
        }
        lastCycleState = (winKey, action, nextStep, now)

        if action == .leftHalf {
            switch nextStep {
            case 1: return .firstTwoThirds
            case 2: return .firstThird
            default: return .leftHalf
            }
        } else {
            switch nextStep {
            case 1: return .lastTwoThirds
            case 2: return .lastThird
            default: return .rightHalf
            }
        }
    }

    private func computeTargetAppKitRect(
        for action: WindowSnapAction,
        in usable: NSRect,
        currentCG: CGRect,
        gap: CGFloat
    ) -> NSRect {
        let area = usable.insetBy(dx: gap, dy: gap)
        let halfGap = gap / 2.0

        let x = area.minX
        let y = area.minY
        let w = area.width
        let h = area.height

        let halfW = floor((w - gap) / 2.0)
        let halfH = floor((h - gap) / 2.0)
        let thirdW = floor((w - gap * 2.0) / 3.0)
        let twoThirdsW = floor(w - thirdW - gap)

        switch action {
        case .maximize:
            return NSRect(x: round(x), y: round(y), width: round(w), height: round(h))
        case .almostMaximize:
            let aw = round(w * 0.90)
            let ah = round(h * 0.90)
            return NSRect(x: round(area.midX - aw / 2), y: round(area.midY - ah / 2), width: aw, height: ah)
        case .center:
            let cw = min(round(currentCG.width), round(w))
            let ch = min(round(currentCG.height), round(h))
            return NSRect(x: round(area.midX - cw / 2), y: round(area.midY - ch / 2), width: cw, height: ch)
        case .leftHalf:
            return NSRect(x: round(x), y: round(y), width: halfW, height: round(h))
        case .rightHalf:
            return NSRect(x: round(x + halfW + gap), y: round(y), width: round(w - halfW - gap), height: round(h))
        case .topHalf:
            return NSRect(x: round(x), y: round(y + halfH + gap), width: round(w), height: round(h - halfH - gap))
        case .bottomHalf:
            return NSRect(x: round(x), y: round(y), width: round(w), height: halfH)
        case .firstThird:
            return NSRect(x: round(x), y: round(y), width: thirdW, height: round(h))
        case .centerThird:
            return NSRect(x: round(x + thirdW + gap), y: round(y), width: thirdW, height: round(h))
        case .lastThird:
            return NSRect(x: round(x + (thirdW + gap) * 2), y: round(y), width: round(w - (thirdW + gap) * 2), height: round(h))
        case .firstTwoThirds:
            return NSRect(x: round(x), y: round(y), width: twoThirdsW, height: round(h))
        case .lastTwoThirds:
            return NSRect(x: round(x + thirdW + gap), y: round(y), width: round(w - thirdW - gap), height: round(h))
        case .topLeft:
            return NSRect(x: round(x), y: round(y + halfH + gap), width: halfW, height: round(h - halfH - gap))
        case .topRight:
            return NSRect(x: round(x + halfW + gap), y: round(y + halfH + gap), width: round(w - halfW - gap), height: round(h - halfH - gap))
        case .bottomLeft:
            return NSRect(x: round(x), y: round(y), width: halfW, height: halfH)
        case .bottomRight:
            return NSRect(x: round(x + halfW + gap), y: round(y), width: round(w - halfW - gap), height: halfH)
        case .restore:
            let _ = halfGap
            return area
        }
    }

    private func readAXFrame(of winElem: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(winElem, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(winElem, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let p = posRef, let s = sizeRef else {
            return nil
        }
        var pt = CGPoint.zero
        var sz = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &pt),
              AXValueGetValue(s as! AXValue, .cgSize, &sz) else {
            return nil
        }
        return CGRect(origin: pt, size: sz)
    }

    private func applyAXFrameWithElectronFallback(_ targetCG: CGRect, to winElem: AXUIElement, appElem: AXUIElement) {
        let enhancedAttr = "AXEnhancedUserInterface" as CFString
        var enhancedRef: CFTypeRef?
        let hadEnhanced = !NSWorkspace.shared.isVoiceOverEnabled
            && (AXUIElementCopyAttributeValue(appElem, enhancedAttr, &enhancedRef) == .success)
            && ((enhancedRef as? NSNumber)?.boolValue == true)

        if hadEnhanced {
            _ = AXUIElementSetAttributeValue(appElem, enhancedAttr, kCFBooleanFalse)
        }
        defer {
            if hadEnhanced {
                _ = AXUIElementSetAttributeValue(appElem, enhancedAttr, kCFBooleanTrue)
            }
        }

        var pt = targetCG.origin
        var sz = targetCG.size
        if let sizeVal = AXValueCreate(.cgSize, &sz) {
            _ = AXUIElementSetAttributeValue(winElem, kAXSizeAttribute as CFString, sizeVal)
        }
        if let posVal = AXValueCreate(.cgPoint, &pt) {
            _ = AXUIElementSetAttributeValue(winElem, kAXPositionAttribute as CFString, posVal)
        }
        if let sizeVal = AXValueCreate(.cgSize, &sz) {
            _ = AXUIElementSetAttributeValue(winElem, kAXSizeAttribute as CFString, sizeVal)
        }
    }

    // MARK: - Linked Split-View Resize (Adjacent Glued Windows)

    private func handleGlobalMouseEvent(_ event: NSEvent) {
        guard DockSettings.shared.windowSnapLinkedResize, SuperDockPermissions.hasAccessibility else {
            return
        }
        switch event.type {
        case .mouseMoved:
            updateHoverSeamIndicator()
        case .leftMouseDown:
            beginLinkedResizeIfOnSharedEdge()
        case .leftMouseDragged:
            updateLinkedResizeIfNeeded(force: false)
        case .leftMouseUp:
            if linkedSession != nil {
                updateLinkedResizeIfNeeded(force: true)
                linkedSession = nil
                splitHandle.hide()
            }
        default:
            break
        }
    }

    /// Lightweight hover check (throttled to ~20 Hz): shows the subtle native Split-View pill
    /// ONLY when the cursor is inside the middle 60% linked-resize zone of a shared edge.
    private func updateHoverSeamIndicator() {
        guard linkedSession == nil else { return }
        let now = CFAbsoluteTimeGetCurrent()
        guard (now - lastHoverProbeTime) >= 0.05 else { return }
        lastHoverProbeTime = now

        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              frontApp.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            splitHandle.hide()
            return
        }
        let pid = frontApp.processIdentifier
        let appElem = AXUIElementCreateApplication(pid)
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElem, kAXFocusedWindowAttribute as CFString, &focusedRef) == .success,
              let fw = focusedRef,
              let pFrame = readAXFrame(of: fw as! AXUIElement),
              pFrame.width >= 200, pFrame.height >= 200 else {
            splitHandle.hide()
            return
        }

        let mouseAppKit = NSEvent.mouseLocation
        let mouseCG = WindowManagerEngine.appKitToCGPoint(mouseAppKit)

        let yMargin = pFrame.height * 0.20
        guard mouseCG.y >= pFrame.minY + yMargin && mouseCG.y <= pFrame.maxY - yMargin else {
            splitHandle.hide()
            return
        }

        let edgeTol: CGFloat = 14.0
        let onRightEdge = abs(mouseCG.x - pFrame.maxX) <= edgeTol
        let onLeftEdge = abs(mouseCG.x - pFrame.minX) <= edgeTol
        guard onRightEdge || onLeftEdge else {
            splitHandle.hide()
            return
        }

        let sharedIsRight = onRightEdge
        let sharedX = sharedIsRight ? pFrame.maxX : pFrame.minX

        guard let rawList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            splitHandle.hide()
            return
        }

        for dict in rawList {
            guard let layer = dict[kCGWindowLayer as String] as? Int, layer == 0,
                  let nPID = dict[kCGWindowOwnerPID as String] as? pid_t,
                  nPID != ProcessInfo.processInfo.processIdentifier,
                  let bDict = dict[kCGWindowBounds as String] as? [String: Any],
                  let nFrame = CGRect(dictionaryRepresentation: bDict as CFDictionary),
                  nFrame.width >= 200, nFrame.height >= 200 else { continue }
            if abs(nFrame.minX - pFrame.minX) < 4 && abs(nFrame.maxX - pFrame.maxX) < 4 && nPID == pid {
                continue
            }
            let overlapH = max(0, min(pFrame.maxY, nFrame.maxY) - max(pFrame.minY, nFrame.minY))
            guard overlapH >= min(pFrame.height, nFrame.height) * 0.40 else { continue }
            let gap = sharedIsRight ? (nFrame.minX - sharedX) : (sharedX - nFrame.maxX)
            if gap >= -6.0 && gap <= 36.0 {
                let seamX = sharedIsRight ? (sharedX + max(0, gap) / 2.0) : (sharedX - max(0, gap) / 2.0)
                let seamAppKitX = seamX
                splitHandle.show(atAppKitPoint: CGPoint(x: seamAppKitX, y: mouseAppKit.y), isDragging: false)
                return
            }
        }
        splitHandle.hide()
    }

    private func beginLinkedResizeIfOnSharedEdge() {
        linkedSession = nil
        splitHandle.hide()

        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              frontApp.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return
        }
        let pid = frontApp.processIdentifier
        let appElem = AXUIElementCreateApplication(pid)
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElem, kAXFocusedWindowAttribute as CFString, &focusedRef) == .success,
              let fw = focusedRef else {
            return
        }
        let primaryWin = fw as! AXUIElement
        guard let pFrame = readAXFrame(of: primaryWin), pFrame.width >= 200, pFrame.height >= 200 else {
            return
        }

        // Convert current mouse location from AppKit to CG coordinates
        let mouseCG = WindowManagerEngine.appKitToCGPoint(NSEvent.mouseLocation)

        // Only engage linked resize in the middle 60% vertical band of the shared edge
        // (grabbing top 20% or bottom 20% resizes only the single window!)
        let yMargin = pFrame.height * 0.20
        guard mouseCG.y >= pFrame.minY + yMargin && mouseCG.y <= pFrame.maxY - yMargin else {
            return
        }

        let edgeTol: CGFloat = 14.0
        let onRightEdge = abs(mouseCG.x - pFrame.maxX) <= edgeTol
        let onLeftEdge = abs(mouseCG.x - pFrame.minX) <= edgeTol
        guard onRightEdge || onLeftEdge else { return }

        let sharedIsRight = onRightEdge
        let sharedX = sharedIsRight ? pFrame.maxX : pFrame.minX

        // Find the closest visible adjacent window on the opposite side of `sharedX`
        guard let rawList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return
        }

        var bestNeighbor: (pid: pid_t, wid: CGWindowID, frame: CGRect, gap: CGFloat)?
        for dict in rawList {
            guard let layer = dict[kCGWindowLayer as String] as? Int, layer == 0 else { continue }
            guard let nPID = dict[kCGWindowOwnerPID as String] as? pid_t,
                  nPID != ProcessInfo.processInfo.processIdentifier else { continue }
            guard let wid = dict[kCGWindowNumber as String] as? CGWindowID else { continue }
            guard let bDict = dict[kCGWindowBounds as String] as? [String: Any],
                  let nFrame = CGRect(dictionaryRepresentation: bDict as CFDictionary),
                  nFrame.width >= 200, nFrame.height >= 200 else { continue }

            // Skip exact same frame as primary
            if abs(nFrame.minX - pFrame.minX) < 4 && abs(nFrame.maxX - pFrame.maxX) < 4 && nPID == pid {
                continue
            }

            // Require at least 40% vertical overlap so we only couple side-by-side windows
            let overlapTop = max(pFrame.minY, nFrame.minY)
            let overlapBot = min(pFrame.maxY, nFrame.maxY)
            let overlapH = max(0, overlapBot - overlapTop)
            guard overlapH >= min(pFrame.height, nFrame.height) * 0.40 else { continue }

            let gap: CGFloat
            if sharedIsRight {
                gap = nFrame.minX - sharedX
            } else {
                gap = sharedX - nFrame.maxX
            }
            // Accept glued windows with gap between -6 pt (slight overlap) and +36 pt
            guard gap >= -6.0 && gap <= 36.0 else { continue }

            if bestNeighbor == nil || abs(gap) < abs(bestNeighbor!.gap) {
                bestNeighbor = (nPID, wid, nFrame, max(0, gap))
            }
        }

        guard let match = bestNeighbor else { return }
        let neighborAppElem = AXUIElementCreateApplication(match.pid)
        let neighborCandidates = WindowManagerEngine.axWindows(for: match.pid)
        guard let axNeighbor = neighborCandidates.first(where: { $0.windowID == match.wid })
            ?? neighborCandidates.first(where: { abs($0.frameCG.minX - match.frame.minX) < 8 && abs($0.frameCG.minY - match.frame.minY) < 8 }) else {
            return
        }

        linkedSession = LinkedResizeSession(
            primaryElem: primaryWin,
            primaryInitialFrame: pFrame,
            neighborElem: axNeighbor.element,
            neighborAppElem: neighborAppElem,
            neighborInitialFrame: axNeighbor.frameCG,
            sharedIsRightOfPrimary: sharedIsRight,
            initialGap: match.gap,
            didStartResizing: false
        )
    }

    private func updateLinkedResizeIfNeeded(force: Bool) {
        guard let session = linkedSession else { return }

        // Move the subtle handle instantaneously with the cursor (0 ms lag)
        let mouseAppKit = NSEvent.mouseLocation
        if session.didStartResizing {
            splitHandle.show(atAppKitPoint: mouseAppKit, isDragging: true)
        }

        let now = CFAbsoluteTimeGetCurrent()
        if !force && (isNeighborResizeInFlight || (now - lastDragSyncTime) < (1.0 / 60.0)) {
            return
        }
        lastDragSyncTime = now
        isNeighborResizeInFlight = true

        let primaryElem = session.primaryElem
        let primaryInitialFrame = session.primaryInitialFrame
        let neighborElem = session.neighborElem
        let neighborAppElem = session.neighborAppElem
        let neighborInitialFrame = session.neighborInitialFrame
        let sharedIsRight = session.sharedIsRightOfPrimary
        let initialGap = session.initialGap
        let alreadyResizing = session.didStartResizing

        LiveAppMenuIntrospector.axQueue.async { [weak self] in
            guard let self = self else { return }
            defer {
                DispatchQueue.main.async {
                    self.isNeighborResizeInFlight = false
                }
            }
            guard let livePrimary = self.readAXFrame(of: primaryElem) else { return }

            let edgeDelta = sharedIsRight
                ? (livePrimary.maxX - primaryInitialFrame.maxX)
                : (livePrimary.minX - primaryInitialFrame.minX)

            if !alreadyResizing {
                guard abs(edgeDelta) >= 2.0 else { return }
                DispatchQueue.main.async {
                    self.linkedSession?.didStartResizing = true
                    self.splitHandle.show(atAppKitPoint: NSEvent.mouseLocation, isDragging: true)
                }
            }

            let newNeighborCG: CGRect
            if sharedIsRight {
                let rightAnchor = neighborInitialFrame.maxX
                let newX = livePrimary.maxX + initialGap
                let newW = max(240.0, rightAnchor - newX)
                newNeighborCG = CGRect(
                    x: round(newX),
                    y: round(neighborInitialFrame.origin.y),
                    width: round(newW),
                    height: round(neighborInitialFrame.height)
                )
            } else {
                let leftAnchor = neighborInitialFrame.minX
                let newRight = livePrimary.minX - initialGap
                let newW = max(240.0, newRight - leftAnchor)
                newNeighborCG = CGRect(
                    x: round(leftAnchor),
                    y: round(neighborInitialFrame.origin.y),
                    width: round(newW),
                    height: round(neighborInitialFrame.height)
                )
            }

            self.applyAXFrameWithElectronFallback(newNeighborCG, to: neighborElem, appElem: neighborAppElem)
        }
    }
}

// MARK: - Native Minimal macOS Split-View Handle (Neutral Frosted Glass, Zero Lag)

private final class SplitHandleOverlay {
    private var panel: NSPanel?
    private var pillLayer: CALayer?
    private var gripLayer: CALayer?

    func show(atAppKitPoint pt: CGPoint, isDragging: Bool) {
        let w: CGFloat = 12
        let h: CGFloat = 44
        let rect = NSRect(x: round(pt.x - w / 2), y: round(pt.y - h / 2), width: w, height: h)

        if let p = panel {
            p.setFrameOrigin(rect.origin)
            updateStyle(isDragging: isDragging)
            if !p.isVisible {
                p.alphaValue = 1.0
                p.orderFrontRegardless()
            }
            return
        }

        let p = NSPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.floatingWindow)) + 1)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        let root = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        root.wantsLayer = true

        let pillW: CGFloat = 6
        let pillH: CGFloat = 38
        let pill = CALayer()
        pill.frame = CGRect(x: (w - pillW) / 2, y: (h - pillH) / 2, width: pillW, height: pillH)
        pill.cornerRadius = pillW / 2
        pill.borderWidth = 0.75

        let grip = CALayer()
        grip.frame = CGRect(x: (pillW - 2) / 2, y: (pillH - 16) / 2, width: 2, height: 16)
        grip.cornerRadius = 1
        pill.addSublayer(grip)

        root.layer?.addSublayer(pill)
        p.contentView = root
        panel = p
        pillLayer = pill
        gripLayer = grip

        updateStyle(isDragging: isDragging)
        p.alphaValue = 1.0
        p.orderFrontRegardless()
    }

    private func updateStyle(isDragging: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if isDragging {
            pillLayer?.backgroundColor = NSColor(calibratedWhite: 0.16, alpha: 0.86).cgColor
            pillLayer?.borderColor = NSColor.white.withAlphaComponent(0.55).cgColor
            gripLayer?.backgroundColor = NSColor.white.withAlphaComponent(0.95).cgColor
        } else {
            pillLayer?.backgroundColor = NSColor(calibratedWhite: 0.22, alpha: 0.58).cgColor
            pillLayer?.borderColor = NSColor.white.withAlphaComponent(0.35).cgColor
            gripLayer?.backgroundColor = NSColor.white.withAlphaComponent(0.75).cgColor
        }
        CATransaction.commit()
    }

    func hide() {
        guard let p = panel, p.isVisible else { return }
        p.orderOut(nil)
    }
}

// MARK: - Subtle Anchor Dot Overlay when holding ⌃⌘ (Window Throw)

private final class ThrowOriginDotOverlay {
    private var panel: NSPanel?

    func show(atAppKitPoint pt: CGPoint) {
        let size: CGFloat = 22
        let rect = NSRect(x: round(pt.x - size / 2), y: round(pt.y - size / 2), width: size, height: size)

        if let p = panel {
            p.setFrameOrigin(rect.origin)
            if !p.isVisible {
                p.alphaValue = 1.0
                p.orderFrontRegardless()
            }
            return
        }

        let p = NSPanel(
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

        let root = NSView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        root.wantsLayer = true

        // Outer translucent ring
        let ring = CALayer()
        ring.frame = CGRect(x: 2, y: 2, width: size - 4, height: size - 4)
        ring.cornerRadius = (size - 4) / 2
        ring.backgroundColor = NSColor(calibratedWhite: 0.14, alpha: 0.45).cgColor
        ring.borderColor = NSColor.white.withAlphaComponent(0.75).cgColor
        ring.borderWidth = 1.25

        // Crisp center dot
        let dotSize: CGFloat = 6
        let dot = CALayer()
        dot.frame = CGRect(x: (ring.frame.width - dotSize) / 2, y: (ring.frame.height - dotSize) / 2, width: dotSize, height: dotSize)
        dot.cornerRadius = dotSize / 2
        dot.backgroundColor = NSColor.white.withAlphaComponent(0.95).cgColor
        ring.addSublayer(dot)

        root.layer?.addSublayer(ring)
        p.contentView = root
        p.alphaValue = 1.0
        p.orderFrontRegardless()
        panel = p
    }

    func hide() {
        guard let p = panel, p.isVisible else { return }
        p.orderOut(nil)
    }
}
