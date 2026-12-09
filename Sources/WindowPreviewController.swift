import Cocoa
import SwiftUI
import ScreenCaptureKit
import ApplicationServices

// MARK: - Private AX Bridge for exact CGWindowID matching

@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ windowID: UnsafeMutablePointer<CGWindowID>) -> AXError

#if !APP_STORE
@_silgen_name("CGSMainConnectionID")
private func _SuperDockCGSMainConnectionID() -> Int32

@_silgen_name("CGSCopySpacesForWindows")
private func _SuperDockCGSCopySpacesForWindows(_ cid: Int32, _ mask: Int32, _ wids: CFArray) -> CFArray?
#endif

// MARK: - Permissions Helper

enum SuperDockPermissions {
    static var lastScreenCaptureSucceeded: Bool = false

    static var hasAccessibility: Bool {
        AXIsProcessTrusted()
    }

    static var hasScreenRecording: Bool {
        lastScreenCaptureSucceeded || CGPreflightScreenCaptureAccess()
    }

    static func probeScreenRecordingAsync() async -> Bool {
        if #available(macOS 14.0, *) {
            if let _ = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) {
                lastScreenCaptureSucceeded = true
                return true
            }
        }
        return CGPreflightScreenCaptureAccess()
    }

    static func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func requestScreenRecording() {
        _ = CGRequestScreenCaptureAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Window Preview Model

struct AppWindowPreviewItem: Identifiable {
    let id: CGWindowID
    let pid: pid_t
    let appName: String
    let appIcon: NSImage
    let title: String
    let frameCG: CGRect
    let screenName: String?
    let isMinimized: Bool
    var thumbnail: NSImage?
}

/// Pure window attributes used to filter out macOS/Electron/Chromium hidden proxy and overlay windows.
struct WindowPreviewCandidate {
    let windowLayer: Int
    let frame: CGRect
    let cgAlpha: Double
    let isOnScreen: Bool
    let title: String
    let hasAXEntry: Bool
    let axMinimized: Bool
    /// `nil` when Space membership lookup is unavailable; otherwise the macOS Space IDs containing this window.
    let spaceIDs: [Int]?
}

enum WindowPreviewFilter {
    /// Returns true when a window represents a real user-facing or minimized window rather than a hidden proxy/overlay.
    static func shouldInclude(_ c: WindowPreviewCandidate, hasAccessibility: Bool) -> Bool {
        guard c.windowLayer == 0 else { return false }
        guard c.cgAlpha > 0.05 else { return false }

        if c.hasAXEntry {
            return c.frame.width >= 60 && c.frame.height >= 60
        }

        // Windows absent from Accessibility must clear full-window size bounds (drops 64x64 Dock proxies & menu/status strips).
        guard c.frame.width >= 100 && c.frame.height >= 100 else { return false }

        // Off-screen windows belonging to zero macOS Spaces are closed/ordered-out windows kept in memory by Electron/AppKit.
        if let spaceIDs = c.spaceIDs, !c.isOnScreen && spaceIDs.isEmpty {
            return false
        }

        let trimmedTitle = c.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !c.isOnScreen && trimmedTitle.isEmpty {
            // When Accessibility is active, real untitled windows on the current Space or minimized are in AX;
            // remaining off-screen untitled windows are cached panels/backing NSWindows.
            if hasAccessibility || c.spaceIDs == nil {
                return false
            }
        }
        return true
    }

    /// Only Accessibility-confirmed minimized windows carry the minimized badge so windows on other Spaces stay unbadged.
    static func resolvedIsMinimized(_ c: WindowPreviewCandidate) -> Bool {
        c.hasAXEntry ? c.axMinimized : false
    }
}

// MARK: - Window Manager Engine (Discovery, Focus, Close, Minimize, Move Screen)

enum WindowManagerEngine {

    private static var thumbnailCache: [CGWindowID: NSImage] = [:]
    private static var thumbnailOrder: [CGWindowID] = []
    private static let maxCachedThumbnails = 64
    private static let cacheLock = NSLock()
    private static var savedExternalFrames: [(pid: pid_t, windowID: CGWindowID, originalFrameCG: CGRect)] = []

    static var hasSavedExternalWindows: Bool {
        !savedExternalFrames.isEmpty
    }

    static func cachedThumbnail(for wid: CGWindowID) -> NSImage? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        guard let image = thumbnailCache[wid] else { return nil }
        if let idx = thumbnailOrder.firstIndex(of: wid) {
            thumbnailOrder.remove(at: idx)
            thumbnailOrder.append(wid)
        }
        return image
    }

    static func storeThumbnail(_ image: NSImage, for wid: CGWindowID) {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if let idx = thumbnailOrder.firstIndex(of: wid) {
            thumbnailOrder.remove(at: idx)
        }
        thumbnailOrder.append(wid)
        thumbnailCache[wid] = image
        while thumbnailOrder.count > maxCachedThumbnails {
            let evicted = thumbnailOrder.removeFirst()
            thumbnailCache.removeValue(forKey: evicted)
        }
    }

    static func clearThumbnailCacheForTesting() {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        thumbnailCache.removeAll()
        thumbnailOrder.removeAll()
    }

    static func resolveRunningApplication(for item: DockItem) -> NSRunningApplication? {
        let running = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }
        switch item.kind {
        case .finder:
            return running.first { $0.bundleIdentifier == "com.apple.finder" }
        case .application(let bundleID, let url):
            let candidates = running.map { (bundleID: $0.bundleIdentifier, bundleURL: $0.bundleURL) }
            if let idx = AppInstanceMatcher.preferredIndex(targetBundleID: bundleID, targetURL: url, candidates: candidates) {
                return running[idx]
            }
            if let bid = bundleID {
                return running.first { $0.bundleIdentifier == bid }
            }
            return nil
        default:
            return nil
        }
    }

    /// Converts an AppKit screen rect (origin bottom-left of primary screen) to CG/AX coordinates (origin top-left of primary screen).
    static func appKitToCGPoint(_ pt: CGPoint) -> CGPoint {
        guard let primaryHeight = primaryScreenHeight() else { return pt }
        return CGPoint(x: pt.x, y: primaryHeight - pt.y)
    }

    static func cgRectToAppKit(_ rect: CGRect) -> CGRect {
        guard let primaryHeight = primaryScreenHeight() else { return rect }
        return CGRect(
            x: rect.origin.x,
            y: primaryHeight - rect.origin.y - rect.height,
            width: rect.width,
            height: rect.height
        )
    }

    static func appKitRectToCG(_ rect: CGRect) -> CGRect {
        guard let primaryHeight = primaryScreenHeight() else { return rect }
        return CGRect(
            x: rect.origin.x,
            y: primaryHeight - rect.origin.y - rect.height,
            width: rect.width,
            height: rect.height
        )
    }

    private static func primaryScreenHeight() -> CGFloat? {
        let mainID = CGMainDisplayID()
        if let primary = NSScreen.screens.first(where: { screenDisplayID($0) == mainID }) {
            return primary.frame.height
        }
        return NSScreen.screens.first?.frame.height
    }

    static func screenDisplayID(_ screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    static func screenContaining(cgRect: CGRect) -> NSScreen? {
        let akRect = cgRectToAppKit(cgRect)
        let center = CGPoint(x: akRect.midX, y: akRect.midY)
        if let exact = NSScreen.screens.first(where: { $0.frame.contains(center) }) {
            return exact
        }
        return NSScreen.screens.max(by: { a, b in
            a.frame.intersection(akRect).area < b.frame.intersection(akRect).area
        })
    }

    static func nextScreen(after current: NSScreen) -> NSScreen? {
        let screens = NSScreen.screens
        guard screens.count > 1 else { return nil }
        let currentID = screenDisplayID(current)
        if let idx = screens.firstIndex(where: { screenDisplayID($0) == currentID }) {
            return screens[(idx + 1) % screens.count]
        }
        return screens.first
    }

    static func axWindows(for pid: pid_t) -> [(element: AXUIElement, windowID: CGWindowID, title: String, isMinimized: Bool, frameCG: CGRect)] {
        guard SuperDockPermissions.hasAccessibility else { return [] }
        let appElem = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElem, kAXWindowsAttribute as CFString, &value) == .success,
              let elements = value as? [AXUIElement] else {
            return []
        }

        var result: [(AXUIElement, CGWindowID, String, Bool, CGRect)] = []
        for elem in elements {
            var wid: CGWindowID = 0
            _ = _AXUIElementGetWindow(elem, &wid)

            var roleVal: CFTypeRef?
            _ = AXUIElementCopyAttributeValue(elem, kAXRoleAttribute as CFString, &roleVal)
            let role = roleVal as? String ?? ""
            if role != (kAXWindowRole as String) { continue }

            var subroleVal: CFTypeRef?
            _ = AXUIElementCopyAttributeValue(elem, kAXSubroleAttribute as CFString, &subroleVal)
            let subrole = subroleVal as? String ?? ""
            if !subrole.isEmpty && subrole != (kAXStandardWindowSubrole as String) && subrole != (kAXDialogSubrole as String) {
                continue
            }

            var titleVal: CFTypeRef?
            _ = AXUIElementCopyAttributeValue(elem, kAXTitleAttribute as CFString, &titleVal)
            let title = titleVal as? String ?? ""

            var minVal: CFTypeRef?
            _ = AXUIElementCopyAttributeValue(elem, kAXMinimizedAttribute as CFString, &minVal)
            let isMin = (minVal as? Bool) ?? false

            let frameCG = axFrame(of: elem) ?? .zero
            if frameCG.width < 60 || frameCG.height < 60 { continue }

            result.append((elem, wid, title, isMin, frameCG))
        }
        return result
    }

    private static func axFrame(of element: AXUIElement) -> CGRect? {
        var posVal: CFTypeRef?
        var sizeVal: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posVal) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeVal) == .success,
              let posCF = posVal, let sizeCF = sizeVal else {
            return nil
        }
        var pt = CGPoint.zero
        var sz = CGSize.zero
        guard AXValueGetValue(posCF as! AXValue, .cgPoint, &pt),
              AXValueGetValue(sizeCF as! AXValue, .cgSize, &sz) else {
            return nil
        }
        return CGRect(origin: pt, size: sz)
    }

    private static func setAXFrame(_ frameCG: CGRect, on element: AXUIElement, appElem: AXUIElement? = nil) {
        let enhancedAttr = "AXEnhancedUserInterface" as CFString
        var hadEnhanced = false
        if let appElem = appElem, !NSWorkspace.shared.isVoiceOverEnabled {
            var enhancedRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(appElem, enhancedAttr, &enhancedRef) == .success,
               (enhancedRef as? NSNumber)?.boolValue == true {
                hadEnhanced = true
                _ = AXUIElementSetAttributeValue(appElem, enhancedAttr, kCFBooleanFalse)
            }
        }
        defer {
            if hadEnhanced, let appElem = appElem {
                _ = AXUIElementSetAttributeValue(appElem, enhancedAttr, kCFBooleanTrue)
            }
        }

        var pt = frameCG.origin
        var sz = frameCG.size
        if let posVal = AXValueCreate(.cgPoint, &pt) {
            _ = AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, posVal)
        }
        if let sizeVal = AXValueCreate(.cgSize, &sz) {
            _ = AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, sizeVal)
        }
        // Re-apply position after resize so macOS doesn't clamp across display boundaries
        if let posVal = AXValueCreate(.cgPoint, &pt) {
            _ = AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, posVal)
        }
    }

    private static func findAXWindow(pid: pid_t, windowID: CGWindowID) -> AXUIElement? {
        let list = axWindows(for: pid)
        if let exact = list.first(where: { $0.windowID == windowID }) {
            return exact.element
        }
        return list.first?.element
    }

    static func activateWindow(pid: pid_t, windowID: CGWindowID, frameCG: CGRect) {
        if let axWin = findAXWindow(pid: pid, windowID: windowID) {
            _ = AXUIElementSetAttributeValue(axWin, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            _ = AXUIElementPerformAction(axWin, kAXRaiseAction as CFString)
        }
        if let app = NSRunningApplication(processIdentifier: pid) {
            app.unhide()
            app.activate()
        }
        if DockSettings.shared.cursorFollowsWindowAction {
            let centerCG = CGPoint(x: frameCG.midX, y: frameCG.midY)
            if frameCG.width > 0 && frameCG.height > 0 {
                CursorPortalController.shared.warpCursor(toCGPoint: centerCG, showHalo: true)
            }
        }
    }

    static func minimizeWindow(pid: pid_t, windowID: CGWindowID) {
        guard let axWin = findAXWindow(pid: pid, windowID: windowID) else { return }
        _ = AXUIElementSetAttributeValue(axWin, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
    }

    static func closeWindow(pid: pid_t, windowID: CGWindowID) {
        guard let axWin = findAXWindow(pid: pid, windowID: windowID) else { return }
        var closeBtn: CFTypeRef?
        if AXUIElementCopyAttributeValue(axWin, kAXCloseButtonAttribute as CFString, &closeBtn) == .success,
           let btn = closeBtn {
            _ = AXUIElementPerformAction(btn as! AXUIElement, kAXPressAction as CFString)
        }
    }

    static func closeAllWindows(pid: pid_t) {
        let windows = axWindows(for: pid)
        for entry in windows {
            var closeBtn: CFTypeRef?
            if AXUIElementCopyAttributeValue(entry.element, kAXCloseButtonAttribute as CFString, &closeBtn) == .success,
               let btn = closeBtn {
                _ = AXUIElementPerformAction(btn as! AXUIElement, kAXPressAction as CFString)
            }
        }
    }

    /// Moves a specific window to the next connected display, preserving relative placement and clamping nicely.
    @discardableResult
    static func moveWindowToNextScreen(pid: pid_t, windowID: CGWindowID) -> Bool {
        guard SuperDockPermissions.hasAccessibility, NSScreen.screens.count > 1 else { return false }
        guard let axWin = findAXWindow(pid: pid, windowID: windowID),
              let currentCG = axFrame(of: axWin) else {
            return false
        }
        return moveAXWindowToNextScreen(axWin, currentCG: currentCG, pid: pid)
    }

    /// Moves the currently focused frontmost window to the next connected display (used by global hotkey).
    @discardableResult
    static func moveFrontmostWindowToNextScreen() -> Bool {
        guard SuperDockPermissions.hasAccessibility, NSScreen.screens.count > 1 else { return false }
        guard let frontApp = NSWorkspace.shared.frontmostApplication else { return false }
        let pid = frontApp.processIdentifier
        let appElem = AXUIElementCreateApplication(pid)
        var focusedVal: CFTypeRef?
        var targetWin: AXUIElement?
        if AXUIElementCopyAttributeValue(appElem, kAXFocusedWindowAttribute as CFString, &focusedVal) == .success,
           let fw = focusedVal {
            targetWin = (fw as! AXUIElement)
        } else if let first = axWindows(for: pid).first {
            targetWin = first.element
        }
        guard let axWin = targetWin, let currentCG = axFrame(of: axWin) else { return false }
        return moveAXWindowToNextScreen(axWin, currentCG: currentCG, pid: pid)
    }

    /// Returns the usable visible frame on `screen` in AppKit coordinates, reserving space for SuperDock's fixed Dock.
    static func effectiveVisibleFrameAppKit(for screen: NSScreen) -> NSRect {
        var vf = screen.visibleFrame
        let settings = DockSettings.shared
        guard settings.visibilityMode == .alwaysVisible,
              settings.reserveDockSpaceForWindows,
              settings.isScreenEnabled(screen) else {
            return vf
        }
        let edge = settings.effectiveDockEdge(for: screen, among: NSScreen.screens)
        let measured = MultiScreenController.shared.actualDockThickness(on: screen) ?? max(44.0, settings.iconSize + 18.0)
        let clearance = measured + max(0, settings.bottomMargin) + 2.0
        switch edge {
        case .left:
            let minX = screen.frame.minX + clearance
            if vf.minX < minX {
                let delta = minX - vf.minX
                vf.origin.x = minX
                vf.size.width = max(240, vf.size.width - delta)
            }
        case .right:
            let maxX = screen.frame.maxX - clearance
            if vf.maxX > maxX {
                vf.size.width = max(240, maxX - vf.origin.x)
            }
        case .bottom:
            let minY = screen.frame.minY + clearance
            if vf.minY < minY {
                let delta = minY - vf.minY
                vf.origin.y = minY
                vf.size.height = max(200, vf.size.height - delta)
            }
        }
        return vf
    }

    /// Moves an app's focused/main window onto `targetScreen` if it is currently on another display.
    /// Retries briefly (up to ~1.3s) so newly launched, unhidden, or unminimized windows are caught on the very first click.
    static func bringApplicationToScreen(bundleID: String?, url: URL?, targetScreen: NSScreen, attempt: Int = 0) {
        guard SuperDockPermissions.hasAccessibility, NSScreen.screens.count > 1 else { return }
        let running: NSRunningApplication?
        if let url = url {
            running = DockModelReader.findRunningApplication(bundleID: bundleID, url: url)
        } else if let bid = bundleID {
            running = NSWorkspace.shared.runningApplications.first { !$0.isTerminated && $0.bundleIdentifier == bid }
        } else {
            running = nil
        }

        let maxAttempts = 6
        guard let app = running else {
            if attempt < maxAttempts {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                    bringApplicationToScreen(bundleID: bundleID, url: url, targetScreen: targetScreen, attempt: attempt + 1)
                }
            }
            return
        }

        let pid = app.processIdentifier
        let appElem = AXUIElementCreateApplication(pid)
        var targetWin: AXUIElement?
        var focusedVal: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElem, kAXFocusedWindowAttribute as CFString, &focusedVal) == .success,
           let fw = focusedVal {
            targetWin = (fw as! AXUIElement)
        } else if let first = axWindows(for: pid).first {
            targetWin = first.element
        }

        guard let axWin = targetWin, let currentCG = axFrame(of: axWin), currentCG.width >= 60, currentCG.height >= 60 else {
            if attempt < maxAttempts {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                    bringApplicationToScreen(bundleID: bundleID, url: url, targetScreen: targetScreen, attempt: attempt + 1)
                }
            }
            return
        }

        let currentScreen = screenContaining(cgRect: currentCG)
        if let cur = currentScreen, screenDisplayID(cur) == screenDisplayID(targetScreen) {
            return
        }
        _ = moveAXWindow(axWin, currentCG: currentCG, pid: pid, toTargetScreen: targetScreen, sourceScreen: currentScreen, warpCursor: DockSettings.shared.cursorFollowsWindowAction)
    }

    private static func moveAXWindowToNextScreen(_ axWin: AXUIElement, currentCG: CGRect, pid: pid_t) -> Bool {
        guard let sourceScreen = screenContaining(cgRect: currentCG),
              let targetScreen = nextScreen(after: sourceScreen) else {
            return false
        }
        return moveAXWindow(axWin, currentCG: currentCG, pid: pid, toTargetScreen: targetScreen, sourceScreen: sourceScreen, warpCursor: DockSettings.shared.cursorFollowsWindowAction)
    }

    private static func moveAXWindow(
        _ axWin: AXUIElement,
        currentCG: CGRect,
        pid: pid_t,
        toTargetScreen targetScreen: NSScreen,
        sourceScreen: NSScreen?,
        warpCursor: Bool
    ) -> Bool {
        // Unminimize first if needed
        _ = AXUIElementSetAttributeValue(axWin, kAXMinimizedAttribute as CFString, kCFBooleanFalse)

        let srcVisibleCG = appKitRectToCG(sourceScreen?.visibleFrame ?? targetScreen.visibleFrame)
        let dstVisibleCG = appKitRectToCG(effectiveVisibleFrameAppKit(for: targetScreen))

        // Preserve relative offset, clamp dimensions inside destination visible area (clearing fixed Dock)
        let relX = srcVisibleCG.width > 0 ? max(0.0, min(0.85, (currentCG.origin.x - srcVisibleCG.origin.x) / srcVisibleCG.width)) : 0.08
        let relY = srcVisibleCG.height > 0 ? max(0.0, min(0.85, (currentCG.origin.y - srcVisibleCG.origin.y) / srcVisibleCG.height)) : 0.08

        let newW = min(currentCG.width, dstVisibleCG.width - 16)
        let newH = min(currentCG.height, dstVisibleCG.height - 16)

        var newX = dstVisibleCG.origin.x + relX * max(1, dstVisibleCG.width - newW)
        var newY = dstVisibleCG.origin.y + relY * max(1, dstVisibleCG.height - newH)

        newX = max(dstVisibleCG.minX + 6, min(newX, dstVisibleCG.maxX - newW - 6))
        newY = max(dstVisibleCG.minY + 6, min(newY, dstVisibleCG.maxY - newH - 6))

        let newFrameCG = CGRect(x: round(newX), y: round(newY), width: round(newW), height: round(newH))
        let appElem = AXUIElementCreateApplication(pid)
        setAXFrame(newFrameCG, on: axWin, appElem: appElem)
        _ = AXUIElementPerformAction(axWin, kAXRaiseAction as CFString)

        if let app = NSRunningApplication(processIdentifier: pid) {
            app.activate()
        }

        if warpCursor {
            let centerCG = CGPoint(x: newFrameCG.midX, y: newFrameCG.midY)
            CursorPortalController.shared.warpCursor(toCGPoint: centerCG, showHalo: true)
        }
        return true
    }

    /// Gathers ALL standard windows from external monitors onto the primary MacBook display
    /// (memorizing their original external frames so they can be restored in 1 click),
    /// warps the cursor to the MacBook, and optionally switches the Philips monitor input to DisplayPort via DDC/CI.
    @discardableResult
    static func gatherAllWindowsToPrimary(switchInputToDisplayPort: Bool) -> Int {
        guard SuperDockPermissions.hasAccessibility else {
            SuperDockPermissions.requestAccessibility()
            return 0
        }
        let screens = NSScreen.screens
        guard let primary = screens.first(where: { DockSettings.shared.isPrimaryDisplay($0) }) ?? screens.first else {
            return 0
        }
        let primaryID = screenDisplayID(primary)
        let dstVisibleCG = appKitRectToCG(effectiveVisibleFrameAppKit(for: primary))

        var gathered: [(pid: pid_t, windowID: CGWindowID, originalFrameCG: CGRect)] = []
        let regularApps = NSWorkspace.shared.runningApplications.filter {
            !$0.isTerminated && $0.activationPolicy == .regular && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
        }

        for app in regularApps {
            let pid = app.processIdentifier
            let appElem = AXUIElementCreateApplication(pid)
            let wins = axWindows(for: pid)
            for entry in wins {
                guard let winScreen = screenContaining(cgRect: entry.frameCG),
                      screenDisplayID(winScreen) != primaryID else { continue }

                gathered.append((pid: pid, windowID: entry.windowID, originalFrameCG: entry.frameCG))

                let srcVisibleCG = appKitRectToCG(winScreen.visibleFrame)
                let relX = srcVisibleCG.width > 0 ? max(0.0, min(0.85, (entry.frameCG.origin.x - srcVisibleCG.origin.x) / srcVisibleCG.width)) : 0.05
                let relY = srcVisibleCG.height > 0 ? max(0.0, min(0.85, (entry.frameCG.origin.y - srcVisibleCG.origin.y) / srcVisibleCG.height)) : 0.05

                let newW = min(entry.frameCG.width, dstVisibleCG.width - 12)
                let newH = min(entry.frameCG.height, dstVisibleCG.height - 12)
                var newX = dstVisibleCG.origin.x + relX * max(1, dstVisibleCG.width - newW)
                var newY = dstVisibleCG.origin.y + relY * max(1, dstVisibleCG.height - newH)
                newX = max(dstVisibleCG.minX + 6, min(newX, dstVisibleCG.maxX - newW - 6))
                newY = max(dstVisibleCG.minY + 6, min(newY, dstVisibleCG.maxY - newH - 6))

                let targetCG = CGRect(x: round(newX), y: round(newY), width: round(newW), height: round(newH))
                setAXFrame(targetCG, on: entry.element, appElem: appElem)
            }
        }

        if !gathered.isEmpty {
            savedExternalFrames = gathered
        }

        // Bring cursor safely onto the MacBook display
        let macCenterAppKit = CGPoint(x: primary.visibleFrame.midX, y: primary.visibleFrame.midY)
        CursorPortalController.shared.warpCursor(toCGPoint: appKitToCGPoint(macCenterAppKit), showHalo: true)

        if switchInputToDisplayPort {
            ExternalDisplayDDCController.shared.switchExternalInputToDisplayPort()
        }
        return gathered.count
    }

    /// Switches the external monitor back to USB-C (if requested) and restores previously gathered windows
    /// back to their original external monitor positions.
    @discardableResult
    static func restoreGatheredWindowsToExternal(switchInputToUSBC: Bool = false) -> Int {
        if switchInputToUSBC {
            ExternalDisplayDDCController.shared.switchExternalInputToUSBC()
        }
        guard SuperDockPermissions.hasAccessibility, !savedExternalFrames.isEmpty else { return 0 }

        let framesToRestore = savedExternalFrames
        savedExternalFrames.removeAll()

        let applyRestore: () -> Int = {
            var restored = 0
            for saved in framesToRestore {
                let appElem = AXUIElementCreateApplication(saved.pid)
                let wins = axWindows(for: saved.pid)
                if let match = wins.first(where: { $0.windowID == saved.windowID }) ?? wins.first {
                    setAXFrame(saved.originalFrameCG, on: match.element, appElem: appElem)
                    restored += 1
                }
            }
            return restored
        }

        if switchInputToUSBC {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                _ = applyRestore()
            }
            return framesToRestore.count
        } else {
            return applyRestore()
        }
    }

    private static func cgWindowInfoByID(for pid: pid_t) -> (orderedIDs: [CGWindowID], dicts: [CGWindowID: [String: Any]]) {
        guard let rawList = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return ([], [:])
        }
        var orderedIDs: [CGWindowID] = []
        var dicts: [CGWindowID: [String: Any]] = [:]
        for dict in rawList {
            guard let ownerPID = dict[kCGWindowOwnerPID as String] as? pid_t, ownerPID == pid,
                  let wid = dict[kCGWindowNumber as String] as? CGWindowID else { continue }
            orderedIDs.append(wid)
            dicts[wid] = dict
        }
        return (orderedIDs, dicts)
    }

    private static func spaceIDs(for windowID: CGWindowID) -> [Int]? {
        #if !APP_STORE
        let cid = _SuperDockCGSMainConnectionID()
        let arr = [NSNumber(value: windowID)] as CFArray
        // Mask 0x7 queries current + other + user/fullscreen Spaces so ordered-out backing windows return [].
        guard let raw = _SuperDockCGSCopySpacesForWindows(cid, 0x7, arr) as? [NSNumber] else {
            return nil
        }
        return raw.map { $0.intValue }
        #else
        return nil
        #endif
    }

    private static func previewCandidate(
        windowID: CGWindowID,
        layer: Int,
        frame: CGRect,
        rawTitle: String,
        scIsOnScreen: Bool?,
        cgDict: [String: Any]?,
        axMeta: (title: String, isMinimized: Bool, frameCG: CGRect)?
    ) -> WindowPreviewCandidate {
        let alpha = (cgDict?[kCGWindowAlpha as String] as? Double) ?? 1.0
        let cgOnScreen = (cgDict?[kCGWindowIsOnscreen as String] as? Bool) ?? false
        let isOnScreen = scIsOnScreen ?? cgOnScreen
        let spaces = (axMeta == nil && !isOnScreen) ? spaceIDs(for: windowID) : nil
        return WindowPreviewCandidate(
            windowLayer: layer,
            frame: frame,
            cgAlpha: alpha,
            isOnScreen: isOnScreen,
            title: rawTitle,
            hasAXEntry: axMeta != nil,
            axMinimized: axMeta?.isMinimized ?? false,
            spaceIDs: spaces
        )
    }

    /// Fetches window list and live thumbnails asynchronously via ScreenCaptureKit (with CGWindowList fallback).
    static func fetchWindowPreviews(for item: DockItem) async -> [AppWindowPreviewItem] {
        guard let app = resolveRunningApplication(for: item) else { return [] }
        let pid = app.processIdentifier
        let appName = app.localizedName ?? item.label
        let appIcon = item.icon

        let hasAX = SuperDockPermissions.hasAccessibility
        let axList = axWindows(for: pid)
        var axByID: [CGWindowID: (title: String, isMinimized: Bool, frameCG: CGRect)] = [:]
        for entry in axList where entry.windowID != 0 {
            axByID[entry.windowID] = (entry.title, entry.isMinimized, entry.frameCG)
        }

        let cgInfo = cgWindowInfoByID(for: pid)
        let multiScreen = NSScreen.screens.count > 1

        if #available(macOS 14.0, *) {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                SuperDockPermissions.lastScreenCaptureSucceeded = true
                let scWindows = content.windows.filter { win in
                    win.owningApplication?.processID == pid
                }

                var items: [AppWindowPreviewItem] = []
                for scWin in scWindows {
                    let wid = scWin.windowID
                    let axMeta = axByID[wid]
                    let cgDict = cgInfo.dicts[wid]
                    let rawTitle = (axMeta?.title.isEmpty == false ? axMeta?.title : (scWin.title ?? (cgDict?[kCGWindowName as String] as? String))) ?? ""
                    let candidate = previewCandidate(
                        windowID: wid,
                        layer: scWin.windowLayer,
                        frame: axMeta?.frameCG ?? scWin.frame,
                        rawTitle: rawTitle,
                        scIsOnScreen: scWin.isOnScreen,
                        cgDict: cgDict,
                        axMeta: axMeta
                    )
                    guard WindowPreviewFilter.shouldInclude(candidate, hasAccessibility: hasAX) else { continue }

                    let trimmedTitle = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    let finalTitle = trimmedTitle.isEmpty ? appName : trimmedTitle
                    let frameCG = candidate.frame
                    let screenName = multiScreen ? screenContaining(cgRect: frameCG)?.localizedName : nil
                    let isMin = WindowPreviewFilter.resolvedIsMinimized(candidate)

                    let thumb = await captureThumbnail(for: scWin) ?? cachedThumbnail(for: wid)

                    items.append(AppWindowPreviewItem(
                        id: wid,
                        pid: pid,
                        appName: appName,
                        appIcon: appIcon,
                        title: finalTitle,
                        frameCG: frameCG,
                        screenName: screenName,
                        isMinimized: isMin,
                        thumbnail: thumb
                    ))
                }
                return items
            } catch {
                // Fall through to CGWindowList metadata-only cards
            }
        }

        // Fallback: CGWindowList / AX metadata without live screenshot (when Screen Recording not yet granted)
        var fallbackItems: [AppWindowPreviewItem] = []
        for wid in cgInfo.orderedIDs {
            guard let dict = cgInfo.dicts[wid],
                  let layer = dict[kCGWindowLayer as String] as? Int,
                  let boundsDict = dict[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else { continue }
            let axMeta = axByID[wid]
            let rawTitle = (axMeta?.title.isEmpty == false ? axMeta?.title : (dict[kCGWindowName as String] as? String)) ?? ""
            let candidate = previewCandidate(
                windowID: wid,
                layer: layer,
                frame: axMeta?.frameCG ?? bounds,
                rawTitle: rawTitle,
                scIsOnScreen: nil,
                cgDict: dict,
                axMeta: axMeta
            )
            guard WindowPreviewFilter.shouldInclude(candidate, hasAccessibility: hasAX) else { continue }

            let trimmedTitle = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalTitle = trimmedTitle.isEmpty ? appName : trimmedTitle
            let screenName = multiScreen ? screenContaining(cgRect: candidate.frame)?.localizedName : nil
            fallbackItems.append(AppWindowPreviewItem(
                id: wid,
                pid: pid,
                appName: appName,
                appIcon: appIcon,
                title: finalTitle,
                frameCG: candidate.frame,
                screenName: screenName,
                isMinimized: WindowPreviewFilter.resolvedIsMinimized(candidate),
                thumbnail: nil
            ))
        }
        return fallbackItems
    }

    @available(macOS 14.0, *)
    private static func captureThumbnail(for scWin: SCWindow) async -> NSImage? {
        let filter = SCContentFilter(desktopIndependentWindow: scWin)
        let cfg = SCStreamConfiguration()
        let scale: CGFloat = 2.0
        let maxW: CGFloat = 260 * scale
        let maxH: CGFloat = 165 * scale
        let aspect = max(0.3, scWin.frame.width / max(1, scWin.frame.height))
        if aspect >= maxW / maxH {
            cfg.width = Int(maxW)
            cfg.height = max(1, Int(maxW / aspect))
        } else {
            cfg.height = Int(maxH)
            cfg.width = max(1, Int(maxH * aspect))
        }
        cfg.showsCursor = false
        cfg.scalesToFit = true
        cfg.captureResolution = .nominal
        guard let cgImg = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg) else {
            return nil
        }
        let img = NSImage(cgImage: cgImg, size: NSSize(width: CGFloat(cfg.width) / scale, height: CGFloat(cfg.height) / scale))
        storeThumbnail(img, for: scWin.windowID)
        return img
    }

    /// Pre-captures currently visible on-screen windows while active so switching Spaces/fullscreen preserves previews.
    @available(macOS 14.0, *)
    static func warmOnScreenThumbnails(targetPID: pid_t? = nil) async {
        guard DockSettings.shared.windowPreviewsEnabled,
              CGPreflightScreenCaptureAccess() || SuperDockPermissions.lastScreenCaptureSucceeded else {
            return
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else {
            return
        }
        SuperDockPermissions.lastScreenCaptureSucceeded = true

        var alphaByID: [CGWindowID: Double] = [:]
        if let rawList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for dict in rawList {
                if let wid = dict[kCGWindowNumber as String] as? CGWindowID,
                   let alpha = dict[kCGWindowAlpha as String] as? Double {
                    alphaByID[wid] = alpha
                }
            }
        }

        var captured = 0
        for scWin in content.windows {
            if Task.isCancelled || captured >= 12 { break }
            guard let ownerPID = scWin.owningApplication?.processID,
                  ownerPID != ownPID,
                  targetPID == nil || ownerPID == targetPID else { continue }
            guard scWin.windowLayer == 0,
                  scWin.isOnScreen,
                  scWin.frame.width >= 100, scWin.frame.height >= 100,
                  (alphaByID[scWin.windowID] ?? 1.0) > 0.05 else { continue }
            _ = await captureThumbnail(for: scWin)
            captured += 1
        }
    }
}

private extension CGRect {
    var area: CGFloat {
        isNull ? 0 : width * height
    }
}

// MARK: - SwiftUI Preview Cards (DockDoor-inspired Frosted Glass)

private struct WindowPreviewCardView: View {
    let item: AppWindowPreviewItem
    let hasMultipleScreens: Bool
    let onActivate: () -> Void
    let onMoveScreen: () -> Void
    let onMinimize: () -> Void
    let onClose: () -> Void

    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Top bar: App icon + Window title + Screen badge
            HStack(spacing: 6) {
                Image(nsImage: item.appIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 15, height: 15)

                Text(item.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                if let screenName = item.screenName, hasMultipleScreens {
                    Text(shortScreenName(screenName))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.08))
                        .clipShape(Capsule())
                }
            }

            // Thumbnail area with floating action buttons on hover
            ZStack(alignment: .topTrailing) {
                Group {
                    if let thumb = item.thumbnail {
                        ZStack(alignment: .bottomLeading) {
                            Image(nsImage: thumb)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxWidth: 220, maxHeight: 132)
                                .opacity(item.isMinimized ? 0.78 : 1.0)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            if item.isMinimized {
                                Text("Réduite")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.black.opacity(0.62))
                                    .clipShape(Capsule())
                                    .padding(6)
                            }
                        }
                    } else {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                            VStack(spacing: 6) {
                                Image(nsImage: item.appIcon)
                                    .resizable()
                                    .frame(width: 36, height: 36)
                                    .opacity(0.85)
                                Text(item.isMinimized ? "Réduite" : "Aperçu indisponible")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.secondary)
                            }
                        }
                        .frame(width: 210, height: 122)
                    }
                }
                .frame(width: 220, height: 132)
                .background(Color.black.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(isHovered ? Color.accentColor.opacity(0.75) : Color.primary.opacity(0.12), lineWidth: isHovered ? 1.5 : 0.75)
                )

                // Action pill on hover (or always subtle)
                HStack(spacing: 4) {
                    if hasMultipleScreens {
                        Button(action: onMoveScreen) {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 24, height: 22)
                                .background(Color.accentColor.opacity(0.92))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help("Envoyer sur l'autre écran")
                    }

                    Button(action: onMinimize) {
                        Image(systemName: "minus")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.primary)
                            .frame(width: 22, height: 22)
                            .background(.ultraThinMaterial)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("Réduire")

                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 22, height: 22)
                            .background(Color.red.opacity(0.85))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("Fermer la fenêtre")
                }
                .padding(6)
                .opacity(isHovered ? 1.0 : 0.0)
                .animation(.easeOut(duration: 0.12), value: isHovered)
            }
        }
        .padding(9)
        .frame(width: 238)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isHovered ? Color.primary.opacity(0.08) : Color.primary.opacity(0.03))
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onHover { hovering in
            isHovered = hovering
        }
        .onTapGesture {
            onActivate()
        }
    }

    private func shortScreenName(_ raw: String) -> String {
        if raw.localizedCaseInsensitiveContains("Retina") || raw.localizedCaseInsensitiveContains("Built-in") {
            return "MacBook"
        }
        if raw.count > 12 {
            return String(raw.prefix(11)) + "…"
        }
        return raw
    }
}

private struct WindowPreviewStripView: View {
    let items: [AppWindowPreviewItem]
    let edge: DockScreenEdge
    let hasMultipleScreens: Bool
    let onActivate: (AppWindowPreviewItem) -> Void
    let onMoveScreen: (AppWindowPreviewItem) -> Void
    let onMinimize: (AppWindowPreviewItem) -> Void
    let onClose: (AppWindowPreviewItem) -> Void
    let onCloseAll: () -> Void
    let onHoverChanged: (Bool) -> Void

    var body: some View {
        let isVerticalStack = (edge == .left || edge == .right) && items.count <= 3
        VStack(spacing: 8) {
            if items.count > 1 {
                HStack(spacing: 6) {
                    if let first = items.first {
                        Image(nsImage: first.appIcon)
                            .resizable()
                            .frame(width: 14, height: 14)
                        Text("\(first.appName) (\(items.count))")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button(action: onCloseAll) {
                        HStack(spacing: 4) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                            Text("Tout fermer")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundColor(.red.opacity(0.9))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.red.opacity(0.12))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Fermer toutes les fenêtres de cette application")
                }
                .padding(.horizontal, 4)
            }

            Group {
                if isVerticalStack {
                    VStack(spacing: 8) {
                        cards
                    }
                } else {
                    HStack(spacing: 8) {
                        cards
                    }
                }
            }
        }
        .padding(10)
        .onHover { inside in
            onHoverChanged(inside)
        }
    }

    @ViewBuilder
    private var cards: some View {
        ForEach(items) { item in
            WindowPreviewCardView(
                item: item,
                hasMultipleScreens: hasMultipleScreens,
                onActivate: { onActivate(item) },
                onMoveScreen: { onMoveScreen(item) },
                onMinimize: { onMinimize(item) },
                onClose: { onClose(item) }
            )
        }
    }
}

// MARK: - Window Preview Panel Controller

final class WindowPreviewController {
    static let shared = WindowPreviewController()

    private let panel: NSPanel
    private let effectView: NSVisualEffectView
    private var hostingView: NSHostingView<WindowPreviewStripView>?

    private var currentItemID: String?
    private var currentAnchorRect: NSRect = .zero
    private var currentScreen: NSScreen?
    private var currentEdge: DockScreenEdge = .bottom
    private var currentItems: [AppWindowPreviewItem] = []

    private var showWorkItem: DispatchWorkItem?
    private var hideWorkItem: DispatchWorkItem?
    private var fetchTask: Task<Void, Never>?
    private var warmWorkItem: DispatchWorkItem?
    private var warmTask: Task<Void, Never>?
    private var workspaceObservers: [NSObjectProtocol] = []

    private(set) var isPointerInsidePanel: Bool = false

    var isVisible: Bool {
        panel.isVisible
    }

    private init() {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 250, height: 180),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 3)
        panel.ignoresMouseEvents = false

        effectView = NSVisualEffectView(frame: panel.contentView!.bounds)
        effectView.autoresizingMask = [.width, .height]
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = 14
        effectView.layer?.cornerCurve = .continuous
        effectView.layer?.masksToBounds = true
        effectView.layer?.borderWidth = 0.8

        panel.contentView?.addSubview(effectView)
        applyAppearance()
    }

    func start() {
        stop()
        let nc = NSWorkspace.shared.notificationCenter
        let ownPID = ProcessInfo.processInfo.processIdentifier

        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let pid = app?.processIdentifier
                if let pid, pid != ownPID {
                    self?.scheduleCacheWarm(delay: 0.0, targetPID: pid)
                }
            }
        )
        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let pid = app?.processIdentifier
                self?.scheduleCacheWarm(delay: 0.25, targetPID: (pid == ownPID ? nil : pid))
            }
        )
        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.scheduleCacheWarm(delay: 0.35, targetPID: nil)
            }
        )

        scheduleCacheWarm(delay: 0.8, targetPID: nil)
    }

    func stop() {
        let nc = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers {
            nc.removeObserver(obs)
        }
        workspaceObservers.removeAll()
        warmWorkItem?.cancel()
        warmWorkItem = nil
        warmTask?.cancel()
        warmTask = nil
    }

    private func scheduleCacheWarm(delay: TimeInterval, targetPID: pid_t?) {
        guard DockSettings.shared.windowPreviewsEnabled else { return }
        if delay <= 0 {
            Task.detached(priority: .utility) {
                if #available(macOS 14.0, *) {
                    await WindowManagerEngine.warmOnScreenThumbnails(targetPID: targetPID)
                }
            }
            return
        }
        warmWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.warmTask?.cancel()
            self.warmTask = Task.detached(priority: .utility) {
                if #available(macOS 14.0, *) {
                    await WindowManagerEngine.warmOnScreenThumbnails(targetPID: targetPID)
                }
            }
        }
        warmWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func applyAppearance() {
        let palette = DockThemePalette.current
        panel.appearance = palette.nsAppearance
        effectView.appearance = palette.nsAppearance
        effectView.material = palette.barMaterial
        effectView.layer?.borderColor = palette.barBorderColor.cgColor

        var behavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        if DockSettings.shared.showOverFullScreen {
            behavior.insert(.fullScreenAuxiliary)
        }
        panel.collectionBehavior = behavior
    }

    /// Called by DockBarPanel whenever the pointer hovers a tile.
    /// Returns true if WindowPreviewController takes ownership (meaning HoverBubbleController should stay hidden).
    @discardableResult
    func handleTileHover(
        item: DockItem,
        anchorRect: NSRect,
        screen: NSScreen?,
        edge: DockScreenEdge
    ) -> Bool {
        guard DockSettings.shared.windowPreviewsEnabled else {
            hideImmediately()
            return false
        }
        guard item.isRunning else {
            scheduleHide(delay: 0.14)
            return false
        }
        switch item.kind {
        case .finder, .application:
            break
        default:
            scheduleHide(delay: 0.14)
            return false
        }

        hideWorkItem?.cancel()
        hideWorkItem = nil

        currentAnchorRect = anchorRect
        currentScreen = screen
        currentEdge = edge

        if currentItemID == item.id && panel.isVisible && !currentItems.isEmpty {
            positionPanel(anchorRect: anchorRect, screen: screen, edge: edge)
            HoverBubbleController.shared.hide()
            return true
        }

        if currentItemID == item.id && showWorkItem != nil {
            return panel.isVisible
        }

        currentItemID = item.id
        showWorkItem?.cancel()
        fetchTask?.cancel()

        let delay: TimeInterval = panel.isVisible ? 0.08 : 0.22
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.currentItemID == item.id else { return }
            self.fetchAndPresent(for: item)
        }
        showWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        return panel.isVisible
    }

    func handleBarHoverExit() {
        scheduleHide(delay: 0.22)
    }

    func scheduleHide(delay: TimeInterval = 0.20) {
        showWorkItem?.cancel()
        showWorkItem = nil
        hideWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            if !self.isPointerInsidePanel {
                self.hideImmediately()
            }
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func hideImmediately() {
        showWorkItem?.cancel()
        showWorkItem = nil
        hideWorkItem?.cancel()
        hideWorkItem = nil
        fetchTask?.cancel()
        fetchTask = nil
        currentItemID = nil
        currentItems = []
        isPointerInsidePanel = false
        if panel.isVisible {
            panel.orderOut(nil)
        }
    }

    private func fetchAndPresent(for item: DockItem) {
        fetchTask?.cancel()
        fetchTask = Task { @MainActor [weak self] in
            let previews = await WindowManagerEngine.fetchWindowPreviews(for: item)
            guard !Task.isCancelled, let self = self, self.currentItemID == item.id else { return }
            if previews.isEmpty {
                self.hideImmediately()
                return
            }
            self.currentItems = Array(previews.prefix(5))
            self.renderAndShow()
        }
    }

    private func renderAndShow() {
        applyAppearance()
        HoverBubbleController.shared.hide()

        let strip = WindowPreviewStripView(
            items: currentItems,
            edge: currentEdge,
            hasMultipleScreens: NSScreen.screens.count > 1,
            onActivate: { [weak self] win in
                self?.hideImmediately()
                WindowManagerEngine.activateWindow(pid: win.pid, windowID: win.id, frameCG: win.frameCG)
            },
            onMoveScreen: { [weak self] win in
                WindowManagerEngine.moveWindowToNextScreen(pid: win.pid, windowID: win.id)
                self?.hideImmediately()
            },
            onMinimize: { [weak self] win in
                WindowManagerEngine.minimizeWindow(pid: win.pid, windowID: win.id)
                self?.currentItems.removeAll { $0.id == win.id }
                if self?.currentItems.isEmpty == true {
                    self?.hideImmediately()
                } else {
                    self?.renderAndShow()
                }
            },
            onClose: { [weak self] win in
                WindowManagerEngine.closeWindow(pid: win.pid, windowID: win.id)
                self?.currentItems.removeAll { $0.id == win.id }
                if self?.currentItems.isEmpty == true {
                    self?.hideImmediately()
                } else {
                    self?.renderAndShow()
                }
            },
            onCloseAll: { [weak self] in
                guard let pid = self?.currentItems.first?.pid else { return }
                WindowManagerEngine.closeAllWindows(pid: pid)
                self?.hideImmediately()
            },
            onHoverChanged: { [weak self] inside in
                guard let self = self else { return }
                self.isPointerInsidePanel = inside
                if inside {
                    self.hideWorkItem?.cancel()
                    self.hideWorkItem = nil
                } else {
                    self.scheduleHide(delay: 0.18)
                }
            }
        )

        if let existing = hostingView {
            existing.rootView = strip
        } else {
            let hv = NSHostingView(rootView: strip)
            hv.autoresizingMask = [.width, .height]
            effectView.addSubview(hv)
            hostingView = hv
        }

        let fitting = hostingView?.fittingSize ?? NSSize(width: 260, height: 185)
        panel.setContentSize(fitting)
        hostingView?.frame = effectView.bounds
        positionPanel(anchorRect: currentAnchorRect, screen: currentScreen, edge: currentEdge)

        if !panel.isVisible {
            panel.alphaValue = 0.0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                panel.animator().alphaValue = 1.0
            }
        }
    }

    private func positionPanel(anchorRect: NSRect, screen: NSScreen?, edge: DockScreenEdge) {
        let size = panel.frame.size
        var originX: CGFloat
        var originY: CGFloat

        switch edge {
        case .bottom:
            originX = round(anchorRect.midX - size.width / 2)
            originY = round(anchorRect.maxY + 10)
        case .left:
            originX = round(anchorRect.maxX + 10)
            originY = round(anchorRect.midY - size.height / 2)
        case .right:
            originX = round(anchorRect.minX - size.width - 10)
            originY = round(anchorRect.midY - size.height / 2)
        }

        if let sf = screen?.visibleFrame ?? screen?.frame {
            originX = max(sf.minX + 10, min(originX, sf.maxX - size.width - 10))
            originY = max(sf.minY + 10, min(originY, sf.maxY - size.height - 10))
        }

        panel.setFrameOrigin(NSPoint(x: originX, y: originY))
    }
}
