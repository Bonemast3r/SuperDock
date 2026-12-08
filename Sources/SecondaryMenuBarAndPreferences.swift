import Cocoa
import ApplicationServices

// MARK: - Secondary Top Menu Bar Geometry Math

enum SecondaryMenuBarLayoutMath {
    static let defaultBarHeight: CGFloat = 28.0

    /// Returns the top-edge frame for the secondary menu bar on `screenFrame`, expanding if needed for a hardware notch.
    static func menuBarFrame(
        screenFrame: NSRect,
        height: CGFloat = defaultBarHeight,
        safeAreaTopInset: CGFloat = 0.0
    ) -> NSRect {
        let clampedH = min(max(max(height, safeAreaTopInset), 22.0), 44.0)
        return NSRect(
            x: screenFrame.minX,
            y: screenFrame.maxY - clampedH,
            width: screenFrame.width,
            height: clampedH
        )
    }

    /// Detects whether macOS is currently reserving top menu bar space on a screen (`frame.maxY - visibleFrame.maxY >= 20`).
    static func isNativeTopMenuBarVisible(screenFrame: NSRect, visibleFrame: NSRect) -> Bool {
        let topInset = screenFrame.maxY - visibleFrame.maxY
        return topInset >= 20.0
    }

    /// Returns the safe left and right content spans on a display (accounting for a centered camera notch if present).
    static func usableTopSpans(
        screenFrame: NSRect,
        safeAreaTopInset: CGFloat,
        auxiliaryLeftWidth: CGFloat,
        auxiliaryRightWidth: CGFloat
    ) -> (leftMaxX: CGFloat, rightMinX: CGFloat) {
        if safeAreaTopInset > 0, auxiliaryLeftWidth > 60, auxiliaryRightWidth > 60 {
            return (leftMaxX: auxiliaryLeftWidth, rightMinX: max(auxiliaryLeftWidth, screenFrame.width - auxiliaryRightWidth))
        }
        return (leftMaxX: screenFrame.width, rightMinX: 0)
    }
}

// MARK: - Always-Visible Dock Window Space Reservation Math (Issue #8 / #9)

enum DockWindowSpaceMath {
    /// Computes an idempotent AppKit-coordinate window frame when a large/maximized window intrudes
    /// underneath an Always Visible MultiScreenDock panel on `edge`.
    /// Uses screen-bound maximums (never subtracting `delta` repeatedly from the current size), so even if an app
    /// resists moving its origin, the window can never enter a shrinking loop.
    static func clampedWindowRect(
        windowAppKitRect: NSRect,
        screenFrame: NSRect,
        visibleFrame: NSRect? = nil,
        dockThickness: CGFloat,
        edge: DockScreenEdge,
        margin: CGFloat
    ) -> NSRect? {
        guard dockThickness > 0, windowAppKitRect.width >= 200, windowAppKitRect.height >= 200 else {
            return nil
        }
        // Only act on windows whose center belongs to this display
        let center = NSPoint(x: windowAppKitRect.midX, y: windowAppKitRect.midY)
        guard screenFrame.contains(center) else { return nil }

        let clearance = dockThickness + max(0, margin) + 4.0
        var adjusted = windowAppKitRect

        switch edge {
        case .bottom:
            let minAllowedY = screenFrame.minY + clearance
            guard windowAppKitRect.minY < minAllowedY - 1.0 else { return nil }
            let topLimit = min(screenFrame.maxY, visibleFrame?.maxY ?? screenFrame.maxY)
            let maxAllowedH = floor(topLimit - minAllowedY)
            guard maxAllowedH >= 200 else { return nil }
            adjusted.origin.y = round(minAllowedY)
            if adjusted.maxY > topLimit {
                adjusted.size.height = min(round(windowAppKitRect.height), maxAllowedH)
            }

        case .left:
            let minAllowedX = screenFrame.minX + clearance
            guard windowAppKitRect.minX < minAllowedX - 1.0 else { return nil }
            // Keep the window's right edge anchored so a left-half window never slides over a right-half window
            let originalRight = min(screenFrame.maxX, windowAppKitRect.maxX)
            let anchoredW = floor(originalRight - minAllowedX)
            guard anchoredW >= 240 else { return nil }
            adjusted.origin.x = round(minAllowedX)
            adjusted.size.width = anchoredW

        case .right:
            let maxAllowedRight = screenFrame.maxX - clearance
            guard windowAppKitRect.maxX > maxAllowedRight + 1.0 else { return nil }
            let maxAllowedW = floor(maxAllowedRight - screenFrame.minX)
            guard maxAllowedW >= 240 else { return nil }
            let shiftedX = round(maxAllowedRight - windowAppKitRect.width)
            if shiftedX >= screenFrame.minX {
                adjusted.origin.x = shiftedX
            } else {
                adjusted.origin.x = round(screenFrame.minX)
                adjusted.size.width = min(round(windowAppKitRect.width), maxAllowedW)
            }
        }

        if abs(adjusted.origin.x - windowAppKitRect.origin.x) < 1.0
            && abs(adjusted.origin.y - windowAppKitRect.origin.y) < 1.0
            && abs(adjusted.size.width - windowAppKitRect.size.width) < 1.0
            && abs(adjusted.size.height - windowAppKitRect.size.height) < 1.0 {
            return nil
        }

        return adjusted
    }

    /// Returns true ONLY when the post-write window rectangle actually cleared the Dock edge AND stayed safely
    /// within `screenFrame` (and below `visibleFrame.maxY` on `.bottom` so title bars never slide under the menu bar).
    static func didWindowSettleSafely(
        after: NSRect,
        target: NSRect,
        screenFrame: NSRect,
        edge: DockScreenEdge,
        visibleFrame: NSRect? = nil
    ) -> Bool {
        switch edge {
        case .left:
            return after.minX >= target.minX - 4.0 && after.maxX <= screenFrame.maxX + 4.0
        case .right:
            return after.maxX <= target.maxX + 4.0 && after.minX >= screenFrame.minX - 4.0
        case .bottom:
            let topLimit = (visibleFrame ?? screenFrame).maxY
            return after.minY >= target.minY - 4.0 && after.maxY <= topLimit + 4.0
        }
    }
}

// MARK: - Live AXUIElement Menu Tree Reader (Async, Bounded Timeout, Zero Force-Casts)

enum LiveAppMenuIntrospector {
    struct MenuNode {
        let title: String
        let isEnabled: Bool
        let isSeparator: Bool
        let isChecked: Bool
        let shortcutDisplay: String
        let axElement: AXUIElement?
        let hasSubmenu: Bool
    }

    static let axQueue = DispatchQueue(label: "io.github.fgomsan.MultiScreenDock.ax", qos: .userInitiated)
    private static let axTimeoutSeconds: Float = 0.25

    // Shared cache across all secondary menu bars so 4 extra monitors do 1 IPC read per PID, not 4.
    private static let cacheLock = NSLock()
    private static var cachedPID: pid_t = 0
    private static var cachedMenus: [(title: String, element: AXUIElement)] = []
    private static var cachedTimestamp: CFAbsoluteTime = 0

    static var isAccessibilityTrusted: Bool {
        guard !DockSettings.effectiveIsSandboxed && !DockSettings.effectiveIsAppStoreBuild else { return false }
        return AXIsProcessTrusted()
    }

    static func promptForAccessibilityTrust() {
        guard !DockSettings.effectiveIsSandboxed && !DockSettings.effectiveIsAppStoreBuild else { return }
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func asAXElement(_ ref: CFTypeRef?) -> AXUIElement? {
        guard let ref = ref, CFGetTypeID(ref) == AXUIElementGetTypeID() else { return nil }
        return unsafeBitCast(ref, to: AXUIElement.self)
    }

    static func applyTimeout(_ element: AXUIElement, seconds: Float = axTimeoutSeconds) {
        AXUIElementSetMessagingTimeout(element, seconds)
    }

    static func formatShortcut(cmdChar: String, modifiersMask: Int?) -> String {
        let clean = cmdChar.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return "" }
        // kAXMenuItemCmdModifiersAttribute bitmask: 0x01=Shift, 0x02=Option, 0x04=Control, 0x08=NoCommand
        let mask = modifiersMask ?? 0
        var prefix = ""
        if (mask & 0x04) != 0 { prefix += "⌃" }
        if (mask & 0x02) != 0 { prefix += "⌥" }
        if (mask & 0x01) != 0 { prefix += "⇧" }
        if (mask & 0x08) == 0 { prefix += "⌘" }
        return "\(prefix)\(clean)"
    }

    /// Returns cached top-level menus immediately if fresh (< 2.5s) for `pid`.
    static func cachedTopLevelMenus(for pid: pid_t) -> [(title: String, element: AXUIElement)]? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if cachedPID == pid && (CFAbsoluteTimeGetCurrent() - cachedTimestamp) < 2.5 {
            return cachedMenus
        }
        return nil
    }

    /// Asynchronously reads top-level menu bar items (File, Edit, View...) for `pid` on a dedicated serial queue
    /// with a strict 0.25 s IPC timeout so a hung app can never freeze MultiScreenDock's main thread.
    static func fetchTopLevelMenusAsync(
        for pid: pid_t,
        maxItems: Int = 14,
        completion: @escaping (pid_t, [(title: String, element: AXUIElement)]) -> Void
    ) {
        guard isAccessibilityTrusted else {
            DispatchQueue.main.async { completion(pid, []) }
            return
        }
        if let fresh = cachedTopLevelMenus(for: pid) {
            DispatchQueue.main.async { completion(pid, fresh) }
            return
        }
        axQueue.async {
            if let fresh = cachedTopLevelMenus(for: pid) {
                DispatchQueue.main.async { completion(pid, fresh) }
                return
            }
            let menus = readTopLevelMenusSyncOnAXQueue(for: pid, maxItems: maxItems)
            cacheLock.lock()
            cachedPID = pid
            cachedMenus = menus
            cachedTimestamp = CFAbsoluteTimeGetCurrent()
            cacheLock.unlock()
            DispatchQueue.main.async {
                completion(pid, menus)
            }
        }
    }

    private static func readTopLevelMenusSyncOnAXQueue(for pid: pid_t, maxItems: Int) -> [(title: String, element: AXUIElement)] {
        let appElem = AXUIElementCreateApplication(pid)
        applyTimeout(appElem)
        var menuBarRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElem, kAXMenuBarAttribute as CFString, &menuBarRef) == .success,
              let menuBarElem = asAXElement(menuBarRef) else {
            return []
        }
        applyTimeout(menuBarElem)
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuBarElem, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return []
        }

        var result: [(title: String, element: AXUIElement)] = []
        // Index 0 is the Apple menu () and Index 1 is the bold application menu; start at index 2 (File, Edit, View...)
        for (idx, child) in children.enumerated() where idx >= 2 {
            applyTimeout(child)
            var titleRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(child, kAXTitleAttribute as CFString, &titleRef) == .success,
               let title = titleRef as? String {
                let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty {
                    result.append((title: clean, element: child))
                    if result.count >= maxItems { break }
                }
            }
        }
        return result
    }

    /// Reads direct children of an AXMenuBarItem or AXMenuItem (1 level deep; nested submenus load lazily via NSMenuDelegate).
    static func readDirectMenuItems(under containerItem: AXUIElement, maxItems: Int = 50) -> [MenuNode] {
        applyTimeout(containerItem)
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(containerItem, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let menus = childrenRef as? [AXUIElement],
              let submenu = menus.first else {
            return []
        }
        applyTimeout(submenu)
        var itemsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(submenu, kAXChildrenAttribute as CFString, &itemsRef) == .success,
              let items = itemsRef as? [AXUIElement] else {
            return []
        }

        var nodes: [MenuNode] = []
        for item in items.prefix(maxItems) {
            applyTimeout(item)
            var titleRef: CFTypeRef?
            let hasTitle = AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &titleRef) == .success
            let title = (titleRef as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            var roleRef: CFTypeRef?
            let role = (AXUIElementCopyAttributeValue(item, kAXRoleAttribute as CFString, &roleRef) == .success)
                ? (roleRef as? String ?? "")
                : ""

            if !hasTitle || title.isEmpty || role == "AXSeparator" {
                nodes.append(MenuNode(
                    title: "",
                    isEnabled: false,
                    isSeparator: true,
                    isChecked: false,
                    shortcutDisplay: "",
                    axElement: nil,
                    hasSubmenu: false
                ))
                continue
            }

            var enabledRef: CFTypeRef?
            let isEnabled: Bool
            if AXUIElementCopyAttributeValue(item, kAXEnabledAttribute as CFString, &enabledRef) == .success,
               let b = enabledRef as? Bool {
                isEnabled = b
            } else {
                isEnabled = true
            }

            var markRef: CFTypeRef?
            let markStr = (AXUIElementCopyAttributeValue(item, kAXMenuItemMarkCharAttribute as CFString, &markRef) == .success)
                ? ((markRef as? String) ?? "")
                : ""
            let isChecked = !markStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

            var cmdCharRef: CFTypeRef?
            let cmdChar = (AXUIElementCopyAttributeValue(item, kAXMenuItemCmdCharAttribute as CFString, &cmdCharRef) == .success)
                ? ((cmdCharRef as? String) ?? "")
                : ""
            var modRef: CFTypeRef?
            let modMask: Int? = (AXUIElementCopyAttributeValue(item, kAXMenuItemCmdModifiersAttribute as CFString, &modRef) == .success)
                ? (modRef as? Int)
                : nil

            var subChildrenRef: CFTypeRef?
            let hasSubmenu: Bool
            if AXUIElementCopyAttributeValue(item, kAXChildrenAttribute as CFString, &subChildrenRef) == .success,
               let subChildren = subChildrenRef as? [AXUIElement],
               !subChildren.isEmpty {
                hasSubmenu = true
            } else {
                hasSubmenu = false
            }

            nodes.append(MenuNode(
                title: title,
                isEnabled: isEnabled,
                isSeparator: false,
                isChecked: isChecked,
                shortcutDisplay: formatShortcut(cmdChar: cmdChar, modifiersMask: modMask),
                axElement: item,
                hasSubmenu: hasSubmenu
            ))
        }
        return nodes
    }

    static func performPressAsync(on element: AXUIElement, targetPID: pid_t) {
        if targetPID > 0, let app = NSRunningApplication(processIdentifier: targetPID), !app.isTerminated {
            _ = app.activate(options: [])
        }
        axQueue.async {
            applyTimeout(element, seconds: 0.35)
            _ = AXUIElementPerformAction(element, kAXPressAction as CFString)
        }
    }
}

// MARK: - Always-Visible Dock Window Space Reserver (Issue #8 / #9)

final class DockWindowSpaceReserver {
    static let shared = DockWindowSpaceReserver()

    struct ScreenReservationSpec {
        let frame: NSRect
        let visibleFrame: NSRect
        let thickness: CGFloat
        let edge: DockScreenEdge
    }

    private let stateLock = NSLock()
    private var configGeneration: UInt64 = 0
    private var isJobInFlight: Bool = false

    // Accessed strictly on LiveAppMenuIntrospector.axQueue
    private var lastAdjustmentSignature: String = ""
    private var lastAdjustmentTime: CFAbsoluteTime = 0
    private var failedAttemptsByKey: [String: CFAbsoluteTime] = [:]
    private var lastSuccessByWinHash: [UInt: (preKey: String, at: CFAbsoluteTime)] = [:]

    private init() {}

    func invalidatePendingAdjustments() {
        stateLock.lock()
        configGeneration &+= 1
        stateLock.unlock()
    }

    private func currentGeneration() -> UInt64 {
        stateLock.lock()
        defer { stateLock.unlock() }
        return configGeneration
    }

    private static func windowKey(pid: pid_t, winHash: UInt, rect: NSRect, edge: DockScreenEdge) -> String {
        "\(pid)|\(winHash)|\(Int(round(rect.origin.x)))|\(Int(round(rect.origin.y)))|\(Int(round(rect.width)))|\(Int(round(rect.height)))|\(edge.rawValue)"
    }

    private static func isAnyMouseButtonDown() -> Bool {
        CGEventSource.buttonState(.combinedSessionState, button: .left)
            || CGEventSource.buttonState(.combinedSessionState, button: .right)
    }

    private static func readAXWindowRect(_ winElem: AXUIElement) -> (pos: CGPoint, size: CGSize)? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(winElem, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(winElem, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef, CFGetTypeID(posVal) == AXValueGetTypeID(),
              let sizeVal = sizeRef, CFGetTypeID(sizeVal) == AXValueGetTypeID() else {
            return nil
        }
        var cgPos = CGPoint.zero
        var cgSize = CGSize.zero
        guard AXValueGetValue(unsafeBitCast(posVal, to: AXValue.self), .cgPoint, &cgPos),
              AXValueGetValue(unsafeBitCast(sizeVal, to: AXValue.self), .cgSize, &cgSize) else {
            return nil
        }
        return (cgPos, cgSize)
    }

    private static func writeAXWindowFrame(
        winElem: AXUIElement,
        targetPos: CGPoint,
        targetSize: CGSize,
        needsShrink: Bool,
        needsMove: Bool,
        primaryHeight: CGFloat,
        clampedAppKit: NSRect,
        screenFrame: NSRect,
        visibleFrame: NSRect,
        edge: DockScreenEdge
    ) -> (settled: Bool, afterAppKit: NSRect?) {
        var qPos = targetPos
        var qSize = targetSize

        if needsShrink {
            guard let axSize = AXValueCreate(.cgSize, &qSize),
                  AXUIElementSetAttributeValue(winElem, kAXSizeAttribute as CFString, axSize) == .success else {
                // Do not move a full-width window off-screen if the app refused to shrink it first
                return (false, readAXWindowRect(winElem).map {
                    DockLayoutMath.quartzRectToAppKit(CGRect(origin: $0.pos, size: $0.size), primaryScreenHeight: primaryHeight)
                })
            }
        }
        if needsMove {
            if let axPos = AXValueCreate(.cgPoint, &qPos) {
                _ = AXUIElementSetAttributeValue(winElem, kAXPositionAttribute as CFString, axPos)
            }
        }
        if needsShrink && needsMove {
            if let axSize = AXValueCreate(.cgSize, &qSize) {
                _ = AXUIElementSetAttributeValue(winElem, kAXSizeAttribute as CFString, axSize)
            }
        }

        // Brief settle on background axQueue so async Chromium/WindowServer layout commits before verification
        Thread.sleep(forTimeInterval: 0.08)

        guard let after = readAXWindowRect(winElem) else {
            return (false, nil)
        }
        let afterAppKit = DockLayoutMath.quartzRectToAppKit(
            CGRect(origin: after.pos, size: after.size),
            primaryScreenHeight: primaryHeight
        )
        let ok = DockWindowSpaceMath.didWindowSettleSafely(
            after: afterAppKit,
            target: clampedAppKit,
            screenFrame: screenFrame,
            edge: edge,
            visibleFrame: visibleFrame
        )
        return (ok, afterAppKit)
    }

    private static func rollbackAXWindowFrame(winElem: AXUIElement, originalPos: CGPoint, originalSize: CGSize) {
        var pos = originalPos
        var size = originalSize
        if let axPos = AXValueCreate(.cgPoint, &pos) {
            _ = AXUIElementSetAttributeValue(winElem, kAXPositionAttribute as CFString, axPos)
        }
        if let axSize = AXValueCreate(.cgSize, &size) {
            _ = AXUIElementSetAttributeValue(winElem, kAXSizeAttribute as CFString, axSize)
        }
    }

    func adjustFrontmostWindowIfNeeded(
        screens: [NSScreen],
        eligibleSpecs: [ScreenReservationSpec],
        bottomMargin: CGFloat
    ) {
        guard !DockSettings.effectiveIsSandboxed,
              !DockSettings.effectiveIsAppStoreBuild,
              DockSettings.shared.visibilityMode == .alwaysVisible,
              DockSettings.shared.reserveDockSpaceForWindows,
              LiveAppMenuIntrospector.isAccessibilityTrusted,
              NSEvent.pressedMouseButtons == 0,
              !eligibleSpecs.isEmpty,
              let frontApp = NSWorkspace.shared.frontmostApplication,
              frontApp.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return
        }

        // Coalesce queued AX checks so a slow app never stacks redundant reservation closures
        stateLock.lock()
        if isJobInFlight {
            stateLock.unlock()
            return
        }
        isJobInFlight = true
        let capturedGeneration = configGeneration
        stateLock.unlock()

        let pid = frontApp.processIdentifier
        let primaryHeight = screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? screens.first?.frame.height
            ?? 1080.0
        let voiceOverEnabled = NSWorkspace.shared.isVoiceOverEnabled
        let screenSpecs = eligibleSpecs

        LiveAppMenuIntrospector.axQueue.async { [weak self] in
            guard let self = self else { return }
            defer {
                self.stateLock.lock()
                self.isJobInFlight = false
                self.stateLock.unlock()
            }

            guard self.currentGeneration() == capturedGeneration,
                  !Self.isAnyMouseButtonDown() else {
                return
            }

            let appElem = AXUIElementCreateApplication(pid)
            LiveAppMenuIntrospector.applyTimeout(appElem, seconds: 0.25)

            var winRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(appElem, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
                  let winElem = LiveAppMenuIntrospector.asAXElement(winRef) else {
                return
            }
            LiveAppMenuIntrospector.applyTimeout(winElem, seconds: 0.25)

            // Skip native macOS fullscreen spaces
            var fsRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(winElem, "AXFullScreen" as CFString, &fsRef) == .success,
               ((fsRef as? NSNumber)?.boolValue == true) {
                return
            }

            // Strictly require a readable AXStandardWindow subrole so sheets/dialogs/popovers are never touched
            var subroleRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(winElem, kAXSubroleAttribute as CFString, &subroleRef) == .success,
                  let subrole = subroleRef as? String,
                  subrole == (kAXStandardWindowSubrole as String) else {
                return
            }

            guard let current = Self.readAXWindowRect(winElem) else { return }
            let quartzRect = CGRect(origin: current.pos, size: current.size)
            let appKitRect = DockLayoutMath.quartzRectToAppKit(quartzRect, primaryScreenHeight: primaryHeight)

            let now = CFAbsoluteTimeGetCurrent()
            let winHash = CFHash(winElem)

            for spec in screenSpecs {
                let edge = spec.edge
                let preKey = Self.windowKey(pid: pid, winHash: winHash, rect: appKitRect, edge: edge)
                if let failedAt = self.failedAttemptsByKey[preKey], (now - failedAt) < 15.0 {
                    continue
                }

                // Detect async snapback: if the exact same window & pre-rect reappeared within 5 s of a prior write, back off cleanly
                if let prevSuccess = self.lastSuccessByWinHash[winHash],
                   prevSuccess.preKey == preKey,
                   (now - prevSuccess.at) < 5.0 {
                    self.recordBackoff(keys: [preKey], now: now)
                    return
                }

                guard let clamped = DockWindowSpaceMath.clampedWindowRect(
                    windowAppKitRect: appKitRect,
                    screenFrame: spec.frame,
                    visibleFrame: spec.visibleFrame,
                    dockThickness: spec.thickness,
                    edge: edge,
                    margin: bottomMargin
                ) else {
                    continue
                }

                let sig = Self.windowKey(pid: pid, winHash: winHash, rect: clamped, edge: edge)
                if sig == self.lastAdjustmentSignature && (now - self.lastAdjustmentTime) < 0.8 {
                    return
                }

                // Re-verify gesture & configuration state right before mutating window geometry
                guard self.currentGeneration() == capturedGeneration,
                      !Self.isAnyMouseButtonDown() else {
                    return
                }

                self.lastAdjustmentSignature = sig
                self.lastAdjustmentTime = now

                let newQuartzPos = CGPoint(
                    x: clamped.origin.x,
                    y: primaryHeight - clamped.maxY
                )
                let newQuartzSize = CGSize(width: clamped.width, height: clamped.height)
                let needsShrink = (clamped.width < appKitRect.width - 0.5) || (clamped.height < appKitRect.height - 0.5)
                let needsMove = abs(newQuartzPos.x - current.pos.x) >= 0.5 || abs(newQuartzPos.y - current.pos.y) >= 0.5

                // Phase 1: Standard Size -> Position -> Size WITHOUT touching AXEnhancedUserInterface
                var outcome = Self.writeAXWindowFrame(
                    winElem: winElem,
                    targetPos: newQuartzPos,
                    targetSize: newQuartzSize,
                    needsShrink: needsShrink,
                    needsMove: needsMove,
                    primaryHeight: primaryHeight,
                    clampedAppKit: clamped,
                    screenFrame: spec.frame,
                    visibleFrame: spec.visibleFrame,
                    edge: edge
                )

                #if !APP_STORE
                // Phase 2 (Direct/Homebrew fallback only): If a Chromium/Electron app rejected AXPosition because
                // AXEnhancedUserInterface is active (and VoiceOver is NOT enabled), temporarily disable it, retry once,
                // and reliably restore it before leaving. Re-verify cancellation & mouse drag before mutating again.
                if !outcome.settled && (needsMove || needsShrink) && !voiceOverEnabled
                    && self.currentGeneration() == capturedGeneration
                    && !Self.isAnyMouseButtonDown() {
                    let enhancedAttr = "AXEnhancedUserInterface" as CFString
                    var enhancedUIRef: CFTypeRef?
                    let hadEnhancedUI = (AXUIElementCopyAttributeValue(appElem, enhancedAttr, &enhancedUIRef) == .success)
                        && ((enhancedUIRef as? NSNumber)?.boolValue == true)
                    if hadEnhancedUI && AXUIElementSetAttributeValue(appElem, enhancedAttr, kCFBooleanFalse) == .success {
                        if self.currentGeneration() == capturedGeneration && !Self.isAnyMouseButtonDown() {
                            outcome = Self.writeAXWindowFrame(
                                winElem: winElem,
                                targetPos: newQuartzPos,
                                targetSize: newQuartzSize,
                                needsShrink: needsShrink,
                                needsMove: needsMove,
                                primaryHeight: primaryHeight,
                                clampedAppKit: clamped,
                                screenFrame: spec.frame,
                                visibleFrame: spec.visibleFrame,
                                edge: edge
                            )
                        }
                        LiveAppMenuIntrospector.applyTimeout(appElem, seconds: 0.5)
                        if AXUIElementSetAttributeValue(appElem, enhancedAttr, kCFBooleanTrue) != .success {
                            _ = AXUIElementSetAttributeValue(appElem, enhancedAttr, kCFBooleanTrue)
                        }
                        LiveAppMenuIntrospector.applyTimeout(appElem, seconds: 0.25)
                    }
                }
                #endif

                if outcome.settled {
                    if self.lastSuccessByWinHash.count > 32 {
                        self.lastSuccessByWinHash = self.lastSuccessByWinHash.filter { (now - $0.value.at) < 10.0 }
                    }
                    self.lastSuccessByWinHash[winHash] = (preKey: preKey, at: now)
                } else {
                    // Only roll back if the user has not begun dragging/changing settings and the window still reflects our write
                    if self.currentGeneration() == capturedGeneration,
                       !Self.isAnyMouseButtonDown(),
                       let liveNow = Self.readAXWindowRect(winElem) {
                        let liveAppKit = DockLayoutMath.quartzRectToAppKit(
                            CGRect(origin: liveNow.pos, size: liveNow.size),
                            primaryScreenHeight: primaryHeight
                        )
                        let changedFromOriginal = abs(liveNow.pos.x - current.pos.x) >= 1.0
                            || abs(liveNow.pos.y - current.pos.y) >= 1.0
                            || abs(liveNow.size.width - current.size.width) >= 1.0
                            || abs(liveNow.size.height - current.size.height) >= 1.0
                        let matchesOurWrite: Bool
                        if let afterAK = outcome.afterAppKit {
                            matchesOurWrite = abs(liveAppKit.origin.x - afterAK.origin.x) < 4.0
                                && abs(liveAppKit.origin.y - afterAK.origin.y) < 4.0
                                && abs(liveAppKit.width - afterAK.width) < 4.0
                                && abs(liveAppKit.height - afterAK.height) < 4.0
                        } else {
                            matchesOurWrite = false
                        }
                        if changedFromOriginal && matchesOurWrite {
                            Self.rollbackAXWindowFrame(winElem: winElem, originalPos: current.pos, originalSize: current.size)
                        }
                    }
                    var backoffKeys = [preKey]
                    if let afterAppKit = outcome.afterAppKit {
                        backoffKeys.append(Self.windowKey(pid: pid, winHash: winHash, rect: afterAppKit, edge: edge))
                    }
                    if let rolledBack = Self.readAXWindowRect(winElem) {
                        let rbAppKit = DockLayoutMath.quartzRectToAppKit(
                            CGRect(origin: rolledBack.pos, size: rolledBack.size),
                            primaryScreenHeight: primaryHeight
                        )
                        backoffKeys.append(Self.windowKey(pid: pid, winHash: winHash, rect: rbAppKit, edge: edge))
                    }
                    self.recordBackoff(keys: backoffKeys, now: now)
                }
                return
            }
        }
    }

    private func recordBackoff(keys: [String], now: CFAbsoluteTime) {
        if failedAttemptsByKey.count > 32 {
            failedAttemptsByKey = failedAttemptsByKey.filter { (now - $0.value) < 15.0 }
        }
        for k in keys {
            failedAttemptsByKey[k] = now
        }
    }
}

// MARK: - Secondary Top Menu Bar Panel (Non-Activating Frosted Glass Top Bar)

final class SecondaryMenuBarPanel: NSPanel, NSMenuDelegate {
    private let effectView = NSVisualEffectView()
    private let bottomBorder = NSView()
    private let msdButton = NSButton()
    private let activeAppButton = NSButton()
    private let menusContainer = NSView()
    private let rightContainer = NSView()
    private let displayNameLabel = NSTextField(labelWithString: "")
    private let prefsButton = NSButton()
    private let clockLabel = NSTextField(labelWithString: "")

    private var currentFrontmostPID: pid_t = 0
    private var topLevelAXMenus: [(title: String, element: AXUIElement)] = []
    private var overflowAXMenus: [(title: String, element: AXUIElement)] = []
    private var lazySubmenuSources: [ObjectIdentifier: AXUIElement] = [:]
    private var lastMenusMaxWidth: CGFloat = 0
    private var lastBarHeight: CGFloat = SecondaryMenuBarLayoutMath.defaultBarHeight

    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale.current
        f.dateFormat = DateFormatter.dateFormat(fromTemplate: "EEEdMMMjm", options: 0, locale: Locale.current) ?? "EEE d MMM  HH:mm"
        return f
    }()

    init(screen: NSScreen) {
        let rect = SecondaryMenuBarLayoutMath.menuBarFrame(
            screenFrame: screen.frame,
            safeAreaTopInset: screen.safeAreaInsets.top
        )
        super.init(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        // Stay below macOS native .mainMenuWindow so it never covers a system menu bar
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)))
        applyCollectionBehavior()

        let root = NSView(frame: NSRect(x: 0, y: 0, width: rect.width, height: rect.height))
        root.wantsLayer = true
        contentView = root

        effectView.frame = root.bounds
        effectView.autoresizingMask = [.width, .height]
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        root.addSubview(effectView)

        bottomBorder.frame = NSRect(x: 0, y: 0, width: rect.width, height: 1)
        bottomBorder.autoresizingMask = [.width, .maxYMargin]
        bottomBorder.wantsLayer = true
        effectView.addSubview(bottomBorder)

        // Left: MultiScreenDock button
        msdButton.bezelStyle = .recessed
        msdButton.isBordered = false
        msdButton.imagePosition = .imageOnly
        if let icon = NSImage(systemSymbolName: "dock.rectangle", accessibilityDescription: "MultiScreenDock") {
            icon.isTemplate = true
            msdButton.image = icon
        } else {
            msdButton.title = "Dock+"
        }
        msdButton.target = self
        msdButton.action = #selector(openMultiScreenDockMenu(_:))
        effectView.addSubview(msdButton)

        // Active Frontmost App button (icon + bold name)
        activeAppButton.bezelStyle = .recessed
        activeAppButton.isBordered = false
        activeAppButton.imagePosition = .imageLeading
        activeAppButton.font = NSFont.systemFont(ofSize: 13, weight: .bold)
        activeAppButton.target = self
        activeAppButton.action = #selector(openActiveAppMenu(_:))
        effectView.addSubview(activeAppButton)

        effectView.addSubview(menusContainer)
        effectView.addSubview(rightContainer)

        displayNameLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        displayNameLabel.textColor = .secondaryLabelColor
        rightContainer.addSubview(displayNameLabel)

        prefsButton.bezelStyle = .recessed
        prefsButton.isBordered = false
        prefsButton.imagePosition = .imageOnly
        if let gear = NSImage(systemSymbolName: "gearshape", accessibilityDescription: L10n.openPreferencesWindow) {
            gear.isTemplate = true
            prefsButton.image = gear
        } else {
            prefsButton.title = "⚙"
        }
        prefsButton.toolTip = L10n.openPreferencesWindow
        prefsButton.target = self
        prefsButton.action = #selector(openPreferences(_:))
        rightContainer.addSubview(prefsButton)

        clockLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
        clockLabel.textColor = .labelColor
        rightContainer.addSubview(clockLabel)

        updateContentAndGeometry(on: screen)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func applyCollectionBehavior() {
        var behavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        if DockSettings.shared.showOverFullScreen {
            behavior.insert(.fullScreenAuxiliary)
        }
        collectionBehavior = behavior
    }

    /// Lightweight clock-only update invoked by the minute timer without touching AX or rebuilding menu buttons.
    func updateClockOnly() {
        let newClock = Self.clockFormatter.string(from: Date())
        guard clockLabel.stringValue != newClock else { return }
        clockLabel.stringValue = newClock
        clockLabel.sizeToFit()
        let H = frame.height
        let clockW = ceil(clockLabel.frame.width)
        let dispW = ceil(displayNameLabel.frame.width)
        let rightW = min(frame.width, dispW + 14 + 26 + 10 + clockW + 14)
        rightContainer.frame = NSRect(x: max(0, frame.width - rightW), y: 0, width: rightW, height: H)
        var rx: CGFloat = 0
        displayNameLabel.frame = NSRect(x: rx, y: round((H - displayNameLabel.frame.height) / 2), width: dispW, height: displayNameLabel.frame.height)
        rx += dispW + 12
        prefsButton.frame = NSRect(x: rx, y: 2, width: 26, height: H - 4)
        rx += 26 + 8
        clockLabel.frame = NSRect(x: rx, y: round((H - clockLabel.frame.height) / 2), width: clockW, height: clockLabel.frame.height)
    }

    func updateContentAndGeometry(on screen: NSScreen) {
        applyCollectionBehavior()
        let palette = DockThemePalette.current
        appearance = palette.nsAppearance
        effectView.appearance = palette.nsAppearance
        effectView.material = palette.barMaterial
        bottomBorder.layer?.backgroundColor = palette.barBorderColor.cgColor

        let safeTop = screen.safeAreaInsets.top
        let targetFrame = SecondaryMenuBarLayoutMath.menuBarFrame(
            screenFrame: screen.frame,
            safeAreaTopInset: safeTop
        )
        if frame != targetFrame {
            setFrame(targetFrame, display: true)
        }

        let H = targetFrame.height
        lastBarHeight = H
        msdButton.frame = NSRect(x: 10, y: 2, width: 28, height: H - 4)

        let frontApp = NSWorkspace.shared.frontmostApplication
        let appName = frontApp?.localizedName ?? "Finder"
        activeAppButton.title = " \(appName)"
        if let icon = frontApp?.icon {
            let smallIcon = (icon.copy() as? NSImage) ?? icon
            smallIcon.size = NSSize(width: 16, height: 16)
            activeAppButton.image = smallIcon
        }
        activeAppButton.sizeToFit()
        let appBtnW = min(max(ceil(activeAppButton.frame.width) + 12, 70), 210)
        activeAppButton.frame = NSRect(x: 42, y: 2, width: appBtnW, height: H - 4)

        // Right container layout (clamped safely for narrow screens & hardware notch)
        let spans = SecondaryMenuBarLayoutMath.usableTopSpans(
            screenFrame: screen.frame,
            safeAreaTopInset: safeTop,
            auxiliaryLeftWidth: screen.auxiliaryTopLeftArea?.width ?? 0,
            auxiliaryRightWidth: screen.auxiliaryTopRightArea?.width ?? 0
        )

        clockLabel.stringValue = Self.clockFormatter.string(from: Date())
        clockLabel.sizeToFit()
        displayNameLabel.stringValue = screen.localizedName
        displayNameLabel.sizeToFit()

        let clockW = ceil(clockLabel.frame.width)
        let showDispName = (spans.rightMinX == 0 || (targetFrame.width - spans.rightMinX) > (clockW + 140)) && targetFrame.width >= 900
        displayNameLabel.isHidden = !showDispName
        let dispW = showDispName ? min(ceil(displayNameLabel.frame.width), 180) : 0
        let rightW = min(targetFrame.width, (showDispName ? (dispW + 12) : 0) + 26 + 8 + clockW + 14)
        let rightOriginX = max(0, targetFrame.width - rightW)
        rightContainer.frame = NSRect(x: rightOriginX, y: 0, width: rightW, height: H)

        var rx: CGFloat = 0
        if showDispName {
            displayNameLabel.frame = NSRect(x: rx, y: round((H - displayNameLabel.frame.height) / 2), width: dispW, height: displayNameLabel.frame.height)
            rx += dispW + 12
        }
        prefsButton.frame = NSRect(x: rx, y: 2, width: 26, height: H - 4)
        rx += 26 + 8
        clockLabel.frame = NSRect(x: rx, y: round((H - clockLabel.frame.height) / 2), width: clockW, height: clockLabel.frame.height)

        // Middle menus area (respects notch left safe area as well as right container)
        let menusStartX = activeAppButton.frame.maxX + 8
        let menusRightLimit = min(rightOriginX - 12, spans.leftMaxX - 8)
        let menusMaxW = max(0, menusRightLimit - menusStartX)
        lastMenusMaxWidth = menusMaxW
        menusContainer.frame = NSRect(x: menusStartX, y: 0, width: menusMaxW, height: H)

        let pid = frontApp?.processIdentifier ?? 0
        currentFrontmostPID = pid

        if pid > 0 && LiveAppMenuIntrospector.isAccessibilityTrusted {
            if let cached = LiveAppMenuIntrospector.cachedTopLevelMenus(for: pid) {
                renderMenuButtons(menus: cached, maxWidth: menusMaxW, barHeight: H)
            } else {
                // Render switcher immediately, then populate AX menus asynchronously without blocking main thread
                renderMenuButtons(menus: [], maxWidth: menusMaxW, barHeight: H)
                LiveAppMenuIntrospector.fetchTopLevelMenusAsync(for: pid) { [weak self] fetchedPID, menus in
                    guard let self = self, self.currentFrontmostPID == fetchedPID else { return }
                    self.renderMenuButtons(menus: menus, maxWidth: self.lastMenusMaxWidth, barHeight: self.lastBarHeight)
                }
            }
        } else {
            renderMenuButtons(menus: [], maxWidth: menusMaxW, barHeight: H)
        }
    }

    private func renderMenuButtons(menus: [(title: String, element: AXUIElement)], maxWidth: CGFloat, barHeight: CGFloat) {
        menusContainer.subviews.forEach { $0.removeFromSuperview() }
        topLevelAXMenus = menus
        overflowAXMenus.removeAll()
        guard maxWidth > 80 else { return }

        var cursorX: CGFloat = 0
        let overflowReserve: CGFloat = 34

        for (idx, entry) in menus.enumerated() {
            let btn = NSButton(title: entry.title, target: self, action: #selector(handleTopLevelAXMenuClick(_:)))
            btn.bezelStyle = .recessed
            btn.isBordered = false
            btn.font = NSFont.systemFont(ofSize: 13, weight: .regular)
            btn.tag = idx
            btn.sizeToFit()
            let bw = ceil(btn.frame.width) + 12
            let remaining = menus.count - idx
            let limit = (remaining > 1) ? (maxWidth - overflowReserve) : maxWidth
            if cursorX + bw > limit {
                overflowAXMenus = Array(menus[idx...])
                break
            }
            btn.frame = NSRect(x: cursorX, y: 2, width: bw, height: barHeight - 4)
            menusContainer.addSubview(btn)
            cursorX += bw + 2
        }

        if !overflowAXMenus.isEmpty && cursorX + 28 <= maxWidth {
            let moreBtn = NSButton(title: "»", target: self, action: #selector(handleOverflowMenusClick(_:)))
            moreBtn.bezelStyle = .recessed
            moreBtn.isBordered = false
            moreBtn.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
            moreBtn.frame = NSRect(x: cursorX, y: 2, width: 28, height: barHeight - 4)
            menusContainer.addSubview(moreBtn)
            cursorX += 32
        }

        // Quick Running Apps switcher pill if there's room
        let switchBtn = NSButton(title: "\(L10n.menuBarSwitchApp) ▾", target: self, action: #selector(openActiveAppMenu(_:)))
        switchBtn.bezelStyle = .recessed
        switchBtn.isBordered = false
        switchBtn.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        switchBtn.sizeToFit()
        let sw = ceil(switchBtn.frame.width) + 12
        if cursorX + sw <= maxWidth {
            switchBtn.frame = NSRect(x: cursorX + 4, y: 2, width: sw, height: barHeight - 4)
            menusContainer.addSubview(switchBtn)
        }
    }

    /// Correct downward menu anchor for a flipped `NSButton` (places menu cleanly below the bar, never into an upper display).
    private func popupAnchorBelow(_ sender: NSButton) -> NSPoint {
        NSPoint(x: sender.bounds.minX, y: sender.bounds.maxY + 4)
    }

    @objc private func openMultiScreenDockMenu(_ sender: NSButton) {
        guard let menu = AppDelegate.shared?.buildFreshSettingsMenu(includeShortcuts: false) else { return }
        menu.popUp(positioning: nil, at: popupAnchorBelow(sender), in: sender)
    }

    @objc private func openPreferences(_ sender: Any?) {
        PreferencesWindowController.shared.showWindow()
    }

    @objc private func openActiveAppMenu(_ sender: NSButton) {
        let menu = NSMenu(title: L10n.menuBarSwitchApp)
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated
        }
        for app in running {
            let title = app.localizedName ?? app.bundleIdentifier ?? "App"
            let item = NSMenuItem(title: title, action: #selector(activateRunningAppFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = app
            if let icon = app.icon {
                let copy = (icon.copy() as? NSImage) ?? icon
                copy.size = NSSize(width: 16, height: 16)
                item.image = copy
            }
            item.state = app.isActive ? .on : .off
            menu.addItem(item)
        }

        if !DockSettings.effectiveIsSandboxed && !DockSettings.effectiveIsAppStoreBuild && !LiveAppMenuIntrospector.isAccessibilityTrusted {
            menu.addItem(.separator())
            let enableAXItem = NSMenuItem(
                title: L10n.menuBarEnableLiveMenus,
                action: #selector(enableLiveAXMenusPrompt),
                keyEquivalent: ""
            )
            enableAXItem.target = self
            menu.addItem(enableAXItem)
        }

        menu.addItem(.separator())
        let prefsItem = NSMenuItem(title: L10n.openPreferencesWindow, action: #selector(openPreferences(_:)), keyEquivalent: ",")
        prefsItem.target = self
        menu.addItem(prefsItem)

        menu.popUp(positioning: nil, at: popupAnchorBelow(sender), in: sender)
    }

    @objc private func activateRunningAppFromMenu(_ sender: NSMenuItem) {
        guard let app = sender.representedObject as? NSRunningApplication else { return }
        app.activate(options: [.activateAllWindows])
    }

    @objc private func enableLiveAXMenusPrompt() {
        LiveAppMenuIntrospector.promptForAccessibilityTrust()
    }

    @objc private func handleTopLevelAXMenuClick(_ sender: NSButton) {
        let idx = sender.tag
        guard idx >= 0, idx < topLevelAXMenus.count else { return }
        let entry = topLevelAXMenus[idx]
        let expectedPID = currentFrontmostPID

        // Read direct children on AX serial queue with strict timeout so a hung app cannot freeze the main thread
        LiveAppMenuIntrospector.axQueue.async { [weak self] in
            let nodes = LiveAppMenuIntrospector.readDirectMenuItems(under: entry.element)
            DispatchQueue.main.async {
                guard let self = self, self.currentFrontmostPID == expectedPID else { return }
                if nodes.isEmpty {
                    LiveAppMenuIntrospector.performPressAsync(on: entry.element, targetPID: expectedPID)
                    return
                }
                self.lazySubmenuSources.removeAll()
                let popup = self.buildNSMenu(from: nodes, title: entry.title)
                popup.popUp(positioning: nil, at: self.popupAnchorBelow(sender), in: sender)
            }
        }
    }

    @objc private func handleOverflowMenusClick(_ sender: NSButton) {
        guard !overflowAXMenus.isEmpty else { return }
        lazySubmenuSources.removeAll()
        let menu = NSMenu(title: L10n.menuBarMoreItems)
        menu.autoenablesItems = false
        for entry in overflowAXMenus {
            let item = NSMenuItem(title: entry.title, action: nil, keyEquivalent: "")
            let sub = NSMenu(title: entry.title)
            sub.autoenablesItems = false
            sub.delegate = self
            lazySubmenuSources[ObjectIdentifier(sub)] = entry.element
            item.submenu = sub
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: popupAnchorBelow(sender), in: sender)
    }

    private func buildNSMenu(from nodes: [LiveAppMenuIntrospector.MenuNode], title: String) -> NSMenu {
        let menu = NSMenu(title: title)
        menu.autoenablesItems = false
        populate(menu: menu, with: nodes)
        return menu
    }

    private func populate(menu: NSMenu, with nodes: [LiveAppMenuIntrospector.MenuNode]) {
        menu.removeAllItems()
        for node in nodes {
            if node.isSeparator {
                menu.addItem(.separator())
                continue
            }
            let displayTitle = node.shortcutDisplay.isEmpty ? node.title : "\(node.title)   (\(node.shortcutDisplay))"
            let item = NSMenuItem(title: displayTitle, action: nil, keyEquivalent: "")
            item.state = node.isChecked ? .on : .off
            if node.hasSubmenu, let ax = node.axElement {
                // Lazy-load nested submenus of arbitrary depth when hovered/opened via NSMenuDelegate
                let sub = NSMenu(title: node.title)
                sub.autoenablesItems = false
                sub.delegate = self
                lazySubmenuSources[ObjectIdentifier(sub)] = ax
                item.submenu = sub
                item.isEnabled = node.isEnabled
            } else {
                item.isEnabled = node.isEnabled && (node.axElement != nil)
                if node.isEnabled, let ax = node.axElement {
                    item.target = self
                    item.action = #selector(triggerAXMenuItem(_:))
                    item.representedObject = ax
                }
            }
            menu.addItem(item)
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let sourceAX = lazySubmenuSources[ObjectIdentifier(menu)], menu.items.isEmpty else { return }
        let nodes = LiveAppMenuIntrospector.readDirectMenuItems(under: sourceAX)
        populate(menu: menu, with: nodes)
    }

    @objc private func triggerAXMenuItem(_ sender: NSMenuItem) {
        guard let elem = LiveAppMenuIntrospector.asAXElement(sender.representedObject as AnyObject?) else { return }
        LiveAppMenuIntrospector.performPressAsync(on: elem, targetPID: currentFrontmostPID)
    }
}

