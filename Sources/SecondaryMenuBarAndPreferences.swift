import Cocoa
import ApplicationServices

// MARK: - Secondary Top Menu Bar Geometry Math

enum SecondaryMenuBarLayoutMath {
    static let defaultBarHeight: CGFloat = 28.0

    /// Returns the top-edge frame for the secondary menu bar on `screenFrame`.
    static func menuBarFrame(screenFrame: NSRect, height: CGFloat = defaultBarHeight) -> NSRect {
        let clampedH = min(max(height, 22.0), 44.0)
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
}

// MARK: - Live AXUIElement Menu Tree Reader (for non-sandboxed Direct/Homebrew builds)

enum LiveAppMenuIntrospector {
    struct MenuNode {
        let title: String
        let isEnabled: Bool
        let isSeparator: Bool
        let shortcutDisplay: String
        let axElement: AXUIElement?
        let children: [MenuNode]
    }

    static var isAccessibilityTrusted: Bool {
        guard !DockSettings.effectiveIsSandboxed else { return false }
        return AXIsProcessTrusted()
    }

    static func promptForAccessibilityTrust() {
        guard !DockSettings.effectiveIsSandboxed else { return }
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// Reads top-level menu bar items (e.g., File, Edit, View, Window, Help) for `pid`.
    static func readTopLevelMenus(for pid: pid_t, maxItems: Int = 9) -> [(title: String, element: AXUIElement)] {
        guard isAccessibilityTrusted else { return [] }
        let appElem = AXUIElementCreateApplication(pid)
        var menuBarRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElem, kAXMenuBarAttribute as CFString, &menuBarRef) == .success,
              let menuBar = menuBarRef else {
            return []
        }
        let menuBarElem = menuBar as! AXUIElement
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuBarElem, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return []
        }

        var result: [(title: String, element: AXUIElement)] = []
        // Index 0 is the Apple menu () and Index 1 is the bold application menu; start at index 2 (File, Edit, View...)
        for (idx, child) in children.enumerated() where idx >= 2 {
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

    /// Reads direct children of a top-level menu bar item when clicked.
    static func readMenuItems(under menuBarItem: AXUIElement, maxDepth: Int = 2) -> [MenuNode] {
        guard maxDepth > 0 else { return [] }
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuBarItem, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let menus = childrenRef as? [AXUIElement],
              let submenu = menus.first else {
            return []
        }
        var itemsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(submenu, kAXChildrenAttribute as CFString, &itemsRef) == .success,
              let items = itemsRef as? [AXUIElement] else {
            return []
        }

        var nodes: [MenuNode] = []
        for item in items.prefix(35) {
            var titleRef: CFTypeRef?
            let hasTitle = AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &titleRef) == .success
            let title = (titleRef as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !hasTitle || title.isEmpty {
                nodes.append(MenuNode(title: "", isEnabled: false, isSeparator: true, shortcutDisplay: "", axElement: nil, children: []))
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

            var cmdCharRef: CFTypeRef?
            let cmdChar = (AXUIElementCopyAttributeValue(item, kAXMenuItemCmdCharAttribute as CFString, &cmdCharRef) == .success)
                ? ((cmdCharRef as? String) ?? "")
                : ""

            let subNodes = (maxDepth > 1) ? readMenuItems(under: item, maxDepth: maxDepth - 1) : []
            nodes.append(MenuNode(
                title: title,
                isEnabled: isEnabled,
                isSeparator: false,
                shortcutDisplay: cmdChar.isEmpty ? "" : "⌘\(cmdChar)",
                axElement: item,
                children: subNodes
            ))
        }
        return nodes
    }

    static func performPress(on element: AXUIElement) {
        AXUIElementPerformAction(element, kAXPressAction as CFString)
    }
}

// MARK: - Secondary Top Menu Bar Panel (Non-Activating Frosted Glass Top Bar)

final class SecondaryMenuBarPanel: NSPanel {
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
    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE d MMM  HH:mm"
        return f
    }()

    init(screen: NSScreen) {
        let rect = SecondaryMenuBarLayoutMath.menuBarFrame(screenFrame: screen.frame)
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
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)))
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

        // Middle container for live app menus or quick switcher pills
        effectView.addSubview(menusContainer)

        // Right container: Display badge, Preferences gear, Clock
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

    func updateContentAndGeometry(on screen: NSScreen) {
        applyCollectionBehavior()
        let palette = DockThemePalette.current
        appearance = palette.nsAppearance
        effectView.appearance = palette.nsAppearance
        effectView.material = palette.barMaterial
        bottomBorder.layer?.backgroundColor = palette.barBorderColor.cgColor

        let targetFrame = SecondaryMenuBarLayoutMath.menuBarFrame(screenFrame: screen.frame)
        if frame != targetFrame {
            setFrame(targetFrame, display: true)
        }

        let H = targetFrame.height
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

        // Right container layout
        clockLabel.stringValue = Self.clockFormatter.string(from: Date())
        clockLabel.sizeToFit()
        displayNameLabel.stringValue = screen.localizedName
        displayNameLabel.sizeToFit()

        let clockW = ceil(clockLabel.frame.width)
        let dispW = ceil(displayNameLabel.frame.width)
        let rightW = dispW + 14 + 26 + 10 + clockW + 14
        rightContainer.frame = NSRect(x: targetFrame.width - rightW, y: 0, width: rightW, height: H)

        var rx: CGFloat = 0
        displayNameLabel.frame = NSRect(x: rx, y: round((H - displayNameLabel.frame.height) / 2), width: dispW, height: displayNameLabel.frame.height)
        rx += dispW + 12
        prefsButton.frame = NSRect(x: rx, y: 2, width: 26, height: H - 4)
        rx += 26 + 8
        clockLabel.frame = NSRect(x: rx, y: round((H - clockLabel.frame.height) / 2), width: clockW, height: clockLabel.frame.height)

        // Middle menus area
        let menusStartX = activeAppButton.frame.maxX + 8
        let menusMaxW = max(0, rightContainer.frame.minX - menusStartX - 12)
        menusContainer.frame = NSRect(x: menusStartX, y: 0, width: menusMaxW, height: H)
        rebuildMenuButtons(for: frontApp, maxWidth: menusMaxW, barHeight: H)
    }

    private func rebuildMenuButtons(for frontApp: NSRunningApplication?, maxWidth: CGFloat, barHeight: CGFloat) {
        menusContainer.subviews.forEach { $0.removeFromSuperview() }
        topLevelAXMenus.removeAll()
        guard maxWidth > 80 else { return }

        var cursorX: CGFloat = 0
        if let pid = frontApp?.processIdentifier, LiveAppMenuIntrospector.isAccessibilityTrusted {
            currentFrontmostPID = pid
            let menus = LiveAppMenuIntrospector.readTopLevelMenus(for: pid)
            topLevelAXMenus = menus
            for (idx, entry) in menus.enumerated() {
                let btn = NSButton(title: entry.title, target: self, action: #selector(handleTopLevelAXMenuClick(_:)))
                btn.bezelStyle = .recessed
                btn.isBordered = false
                btn.font = NSFont.systemFont(ofSize: 13, weight: .regular)
                btn.tag = idx
                btn.sizeToFit()
                let bw = ceil(btn.frame.width) + 12
                if cursorX + bw > maxWidth { break }
                btn.frame = NSRect(x: cursorX, y: 2, width: bw, height: barHeight - 4)
                menusContainer.addSubview(btn)
                cursorX += bw + 2
            }
        }

        // Always provide a quick Running Apps switcher pill if there's room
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

    @objc private func openMultiScreenDockMenu(_ sender: NSButton) {
        guard let menu = AppDelegate.shared?.buildFreshSettingsMenu(includeShortcuts: false) else { return }
        let pt = NSPoint(x: sender.bounds.minX, y: sender.bounds.minY - 4)
        menu.popUp(positioning: nil, at: pt, in: sender)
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

        if !DockSettings.effectiveIsSandboxed && !LiveAppMenuIntrospector.isAccessibilityTrusted {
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

        let pt = NSPoint(x: sender.bounds.minX, y: sender.bounds.minY - 4)
        menu.popUp(positioning: nil, at: pt, in: sender)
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
        let nodes = LiveAppMenuIntrospector.readMenuItems(under: entry.element, maxDepth: 2)
        if nodes.isEmpty {
            LiveAppMenuIntrospector.performPress(on: entry.element)
            return
        }
        let popup = buildNSMenu(from: nodes, title: entry.title)
        let pt = NSPoint(x: sender.bounds.minX, y: sender.bounds.minY - 4)
        popup.popUp(positioning: nil, at: pt, in: sender)
    }

    private func buildNSMenu(from nodes: [LiveAppMenuIntrospector.MenuNode], title: String) -> NSMenu {
        let menu = NSMenu(title: title)
        menu.autoenablesItems = false
        for node in nodes {
            if node.isSeparator {
                menu.addItem(.separator())
                continue
            }
            let displayTitle = node.shortcutDisplay.isEmpty ? node.title : "\(node.title)   (\(node.shortcutDisplay))"
            let item = NSMenuItem(title: displayTitle, action: nil, keyEquivalent: "")
            if !node.children.isEmpty {
                item.submenu = buildNSMenu(from: node.children, title: node.title)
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
        return menu
    }

    @objc private func triggerAXMenuItem(_ sender: NSMenuItem) {
        guard let obj = sender.representedObject else { return }
        let elem = obj as! AXUIElement
        LiveAppMenuIntrospector.performPress(on: elem)
    }
}

// MARK: - Persistent Floating Preferences Window (⌘,)

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class PreferencesWindowController: NSObject, NSWindowDelegate {
    static let shared = PreferencesWindowController()

    private var window: NSWindow?
    private var rootContent: FlippedView!

    private var visHeaderLabel: NSTextField!
    private var respRowLabel: NSTextField!
    private var visibilityPopup: NSPopUpButton!
    private var responsivenessPopup: NSPopUpButton!
    private var hintPillCheckbox: NSButton!
    private var secondaryMenuBarCheckbox: NSButton!

    private var layoutHeaderLabel: NSTextField!
    private var posRowLabel: NSTextField!
    private var sizeRowLabel: NSTextField!
    private var appRowLabel: NSTextField!
    private var stackRowLabel: NSTextField!
    private var positionPopup: NSPopUpButton!
    private var iconSizeSlider: NSSlider!
    private var iconSizeValueLabel: NSTextField!
    private var appearancePopup: NSPopUpButton!
    private var stackStylePopup: NSPopUpButton!
    private var hoverMagCheckbox: NSButton!
    private var unpinnedCheckbox: NSButton!
    private var fullScreenCheckbox: NSButton!

    private var displaysCardView: FlippedView!
    private var displaysHeaderLabel: NSTextField!
    private var displaysContainerView: FlippedView!
    private var nativeCardView: FlippedView!
    private var nativeHeaderLabel: NSTextField!
    private var langRowLabel: NSTextField!
    private var syncNowButton: NSButton!
    private var quitAppButton: NSButton!

    private var skipPrimaryCheckbox: NSButton!
    private var avoidOverlapCheckbox: NSButton!
    private var nativeAutohideCheckbox: NSButton!
    private var launchAtLoginCheckbox: NSButton!
    private var languagePopup: NSPopUpButton!

    private override init() {
        super.init()
    }

    var isWindowVisible: Bool {
        window?.isVisible ?? false
    }

    func showWindow() {
        if window == nil {
            buildWindow()
        }
        reloadControlStates()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func refreshIfVisible() {
        guard isWindowVisible else { return }
        reloadControlStates()
    }

    private func makeCardContainer(frame: NSRect, title: String) -> (card: FlippedView, header: NSTextField) {
        let card = FlippedView(frame: frame)
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.cornerCurve = .continuous
        card.layer?.borderWidth = 1
        card.layer?.borderColor = NSColor.separatorColor.cgColor
        card.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor

        let header = NSTextField(labelWithString: title)
        header.font = NSFont.systemFont(ofSize: 13.5, weight: .bold)
        header.textColor = .labelColor
        header.frame = NSRect(x: 16, y: 12, width: frame.width - 32, height: 18)
        card.addSubview(header)
        return (card, header)
    }

    @discardableResult
    private func addLabeledPopupRow(to card: FlippedView, y: CGFloat, labelText: String, popup: NSPopUpButton) -> NSTextField {
        let lbl = NSTextField(labelWithString: labelText)
        lbl.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        lbl.textColor = .labelColor
        lbl.frame = NSRect(x: 16, y: y + 4, width: 195, height: 18)
        card.addSubview(lbl)

        popup.frame = NSRect(x: 215, y: y, width: card.frame.width - 231, height: 26)
        card.addSubview(popup)
        return lbl
    }

    private func buildWindow() {
        let winW: CGFloat = 560
        let winH: CGFloat = 710
        let rect = NSRect(x: 0, y: 0, width: winW, height: winH)
        let win = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = L10n.preferencesWindowTitle
        win.isReleasedWhenClosed = false

        rootContent = FlippedView(frame: rect)
        let cardW = winW - 36
        var cursorY: CGFloat = 16

        // 1. Visibility & Extra Bars Card (height: 152)
        let visH: CGFloat = 152
        let (visCard, visHeader) = makeCardContainer(
            frame: NSRect(x: 18, y: cursorY, width: cardW, height: visH),
            title: L10n.prefSectionVisibility
        )
        visHeaderLabel = visHeader
        visibilityPopup = NSPopUpButton(frame: NSRect(x: 16, y: 36, width: cardW - 32, height: 26), pullsDown: false)
        visibilityPopup.target = self
        visibilityPopup.action = #selector(onVisibilityModeChanged(_:))
        visCard.addSubview(visibilityPopup)

        responsivenessPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        responsivenessPopup.target = self
        responsivenessPopup.action = #selector(onResponsivenessChanged(_:))
        respRowLabel = addLabeledPopupRow(to: visCard, y: 68, labelText: L10n.responsivenessMenu, popup: responsivenessPopup)

        hintPillCheckbox = NSButton(checkboxWithTitle: L10n.showHintPill, target: self, action: #selector(onHintPillToggled(_:)))
        hintPillCheckbox.frame = NSRect(x: 16, y: 98, width: cardW - 32, height: 20)
        visCard.addSubview(hintPillCheckbox)

        secondaryMenuBarCheckbox = NSButton(checkboxWithTitle: L10n.showSecondaryMenuBar, target: self, action: #selector(onSecondaryMenuBarToggled(_:)))
        secondaryMenuBarCheckbox.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        secondaryMenuBarCheckbox.frame = NSRect(x: 16, y: 122, width: cardW - 32, height: 20)
        visCard.addSubview(secondaryMenuBarCheckbox)

        rootContent.addSubview(visCard)
        cursorY += visH + 12

        // 2. Position, Size & Appearance Card (height: 232)
        let layoutH: CGFloat = 232
        let (layoutCard, layoutHeader) = makeCardContainer(
            frame: NSRect(x: 18, y: cursorY, width: cardW, height: layoutH),
            title: L10n.prefSectionLayoutAndTheme
        )
        layoutHeaderLabel = layoutHeader
        positionPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        positionPopup.target = self
        positionPopup.action = #selector(onPositionChanged(_:))
        posRowLabel = addLabeledPopupRow(to: layoutCard, y: 36, labelText: L10n.positionMenu, popup: positionPopup)

        let sizeLbl = NSTextField(labelWithString: L10n.iconSizeMenu)
        sizeLbl.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        sizeLbl.frame = NSRect(x: 16, y: 72, width: 195, height: 18)
        layoutCard.addSubview(sizeLbl)
        sizeRowLabel = sizeLbl

        iconSizeSlider = NSSlider(value: 36, minValue: 20, maxValue: 64, target: self, action: #selector(onIconSizeSliderChanged(_:)))
        iconSizeSlider.isContinuous = true
        iconSizeSlider.frame = NSRect(x: 215, y: 70, width: cardW - 290, height: 22)
        layoutCard.addSubview(iconSizeSlider)

        iconSizeValueLabel = NSTextField(labelWithString: "36 pt")
        iconSizeValueLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .semibold)
        iconSizeValueLabel.alignment = .right
        iconSizeValueLabel.frame = NSRect(x: cardW - 70, y: 72, width: 54, height: 18)
        layoutCard.addSubview(iconSizeValueLabel)

        appearancePopup = NSPopUpButton(frame: .zero, pullsDown: false)
        appearancePopup.target = self
        appearancePopup.action = #selector(onAppearanceChanged(_:))
        appRowLabel = addLabeledPopupRow(to: layoutCard, y: 98, labelText: L10n.appearanceMenu, popup: appearancePopup)

        stackStylePopup = NSPopUpButton(frame: .zero, pullsDown: false)
        stackStylePopup.target = self
        stackStylePopup.action = #selector(onStackStyleChanged(_:))
        stackRowLabel = addLabeledPopupRow(to: layoutCard, y: 128, labelText: L10n.stackStyleMenu, popup: stackStylePopup)

        hoverMagCheckbox = NSButton(checkboxWithTitle: L10n.hoverMagnification, target: self, action: #selector(onHoverMagToggled(_:)))
        hoverMagCheckbox.frame = NSRect(x: 16, y: 158, width: cardW - 32, height: 20)
        layoutCard.addSubview(hoverMagCheckbox)

        unpinnedCheckbox = NSButton(checkboxWithTitle: L10n.showUnpinnedApps, target: self, action: #selector(onUnpinnedToggled(_:)))
        unpinnedCheckbox.frame = NSRect(x: 16, y: 181, width: cardW - 32, height: 20)
        layoutCard.addSubview(unpinnedCheckbox)

        fullScreenCheckbox = NSButton(checkboxWithTitle: L10n.keepOverFullScreen, target: self, action: #selector(onFullScreenToggled(_:)))
        fullScreenCheckbox.frame = NSRect(x: 16, y: 204, width: cardW - 32, height: 20)
        layoutCard.addSubview(fullScreenCheckbox)

        rootContent.addSubview(layoutCard)
        cursorY += layoutH + 12

        // 3. Connected Displays Card (dynamic height adjusted in reloadControlStates)
        let dispH: CGFloat = 76
        let (dispCard, dispHeader) = makeCardContainer(
            frame: NSRect(x: 18, y: cursorY, width: cardW, height: dispH),
            title: L10n.prefSectionDisplays
        )
        displaysCardView = dispCard
        displaysHeaderLabel = dispHeader
        displaysContainerView = FlippedView(frame: NSRect(x: 16, y: 36, width: cardW - 32, height: 28))
        dispCard.addSubview(displaysContainerView)
        rootContent.addSubview(dispCard)
        cursorY += dispH + 12

        // 4. Native macOS Dock & System Integration Card (height: 194)
        let nativeH: CGFloat = 194
        let (natCard, natHeader) = makeCardContainer(
            frame: NSRect(x: 18, y: cursorY, width: cardW, height: nativeH),
            title: L10n.prefSectionNativeIntegration
        )
        nativeCardView = natCard
        nativeHeaderLabel = natHeader

        skipPrimaryCheckbox = NSButton(checkboxWithTitle: L10n.skipPrimaryDisplay, target: self, action: #selector(onSkipPrimaryToggled(_:)))
        skipPrimaryCheckbox.frame = NSRect(x: 16, y: 36, width: cardW - 32, height: 20)
        natCard.addSubview(skipPrimaryCheckbox)

        avoidOverlapCheckbox = NSButton(checkboxWithTitle: L10n.avoidOverlap, target: self, action: #selector(onAvoidOverlapToggled(_:)))
        avoidOverlapCheckbox.frame = NSRect(x: 16, y: 59, width: cardW - 32, height: 20)
        natCard.addSubview(avoidOverlapCheckbox)

        nativeAutohideCheckbox = NSButton(checkboxWithTitle: L10n.hideNativeDock, target: self, action: #selector(onNativeAutohideToggled(_:)))
        nativeAutohideCheckbox.frame = NSRect(x: 16, y: 82, width: cardW - 32, height: 20)
        natCard.addSubview(nativeAutohideCheckbox)

        launchAtLoginCheckbox = NSButton(checkboxWithTitle: L10n.launchAtLogin, target: self, action: #selector(onLaunchAtLoginToggled(_:)))
        launchAtLoginCheckbox.frame = NSRect(x: 16, y: 105, width: cardW - 32, height: 20)
        natCard.addSubview(launchAtLoginCheckbox)

        languagePopup = NSPopUpButton(frame: .zero, pullsDown: false)
        languagePopup.target = self
        languagePopup.action = #selector(onLanguageChanged(_:))
        langRowLabel = addLabeledPopupRow(to: natCard, y: 129, labelText: L10n.languageMenu, popup: languagePopup)

        let syncBtn = NSButton(title: L10n.syncNow, target: self, action: #selector(onSyncNowClicked))
        syncBtn.bezelStyle = .rounded
        syncBtn.frame = NSRect(x: 14, y: 158, width: 230, height: 28)
        natCard.addSubview(syncBtn)
        syncNowButton = syncBtn

        let quitBtn = NSButton(title: L10n.quitApp, target: self, action: #selector(onQuitClicked))
        quitBtn.bezelStyle = .rounded
        quitBtn.frame = NSRect(x: 252, y: 158, width: 210, height: 28)
        natCard.addSubview(quitBtn)
        quitAppButton = quitBtn

        rootContent.addSubview(natCard)

        win.contentView = rootContent
        win.center()
        win.delegate = self
        self.window = win
    }

    func reloadControlStates() {
        guard let win = window else { return }
        let s = DockSettings.shared
        win.title = L10n.preferencesWindowTitle

        // Refresh localized section headers and row labels
        visHeaderLabel.stringValue = L10n.prefSectionVisibility
        respRowLabel.stringValue = L10n.responsivenessMenu
        layoutHeaderLabel.stringValue = L10n.prefSectionLayoutAndTheme
        posRowLabel.stringValue = L10n.positionMenu
        sizeRowLabel.stringValue = L10n.iconSizeMenu
        appRowLabel.stringValue = L10n.appearanceMenu
        stackRowLabel.stringValue = L10n.stackStyleMenu
        displaysHeaderLabel.stringValue = L10n.prefSectionDisplays
        nativeHeaderLabel.stringValue = L10n.prefSectionNativeIntegration
        langRowLabel.stringValue = L10n.languageMenu
        syncNowButton.title = L10n.syncNow
        quitAppButton.title = L10n.quitApp

        // Visibility Mode
        visibilityPopup.removeAllItems()
        let visItems: [(String, DockVisibilityMode)] = [
            (L10n.modeAutoHide, .autoHide),
            (L10n.modeSmartAutoHide, .smartAutoHide),
            (L10n.modeAlwaysVisible, .alwaysVisible)
        ]
        for (idx, item) in visItems.enumerated() {
            visibilityPopup.addItem(withTitle: item.0)
            visibilityPopup.item(at: idx)?.representedObject = item.1.rawValue
            if s.visibilityMode == item.1 {
                visibilityPopup.selectItem(at: idx)
            }
        }

        // Responsiveness
        responsivenessPopup.removeAllItems()
        let respItems: [(String, AutoHideResponsiveness)] = [
            (L10n.respFast, .fast),
            (L10n.respBalanced, .balanced),
            (L10n.respRelaxed, .relaxed)
        ]
        for (idx, item) in respItems.enumerated() {
            responsivenessPopup.addItem(withTitle: item.0)
            responsivenessPopup.item(at: idx)?.representedObject = item.1.rawValue
            if s.responsiveness == item.1 {
                responsivenessPopup.selectItem(at: idx)
            }
        }

        hintPillCheckbox.title = L10n.showHintPill
        hintPillCheckbox.state = s.showHiddenHintPill ? .on : .off

        secondaryMenuBarCheckbox.title = L10n.showSecondaryMenuBar
        secondaryMenuBarCheckbox.state = s.showSecondaryMenuBar ? .on : .off

        // Position
        positionPopup.removeAllItems()
        let posItems: [(String, DockPositionPreference)] = [
            (L10n.positionSystemAuto, .system),
            (L10n.positionBottom, .bottom),
            (L10n.positionLeft, .left),
            (L10n.positionRight, .right)
        ]
        for (idx, item) in posItems.enumerated() {
            positionPopup.addItem(withTitle: item.0)
            positionPopup.item(at: idx)?.representedObject = item.1.rawValue
            if s.dockPosition == item.1 {
                positionPopup.selectItem(at: idx)
            }
        }

        iconSizeSlider.doubleValue = Double(s.iconSize)
        iconSizeValueLabel.stringValue = "\(Int(round(s.iconSize))) pt"

        // Appearance
        appearancePopup.removeAllItems()
        let appItems: [(String, DockAppearanceMode)] = [
            (L10n.appearanceSystemAuto, .system),
            (L10n.appearanceLight, .light),
            (L10n.appearanceDark, .dark)
        ]
        for (idx, item) in appItems.enumerated() {
            appearancePopup.addItem(withTitle: item.0)
            appearancePopup.item(at: idx)?.representedObject = item.1.rawValue
            if s.appearanceMode == item.1 {
                appearancePopup.selectItem(at: idx)
            }
        }

        // Folder Stack Style
        stackStylePopup.removeAllItems()
        let stackItems: [(String, FolderStackStylePreference)] = [
            (L10n.stackStyleDockDefault, .dockDefault),
            (L10n.stackStyleFan, .fan),
            (L10n.stackStyleGrid, .grid),
            (L10n.stackStyleList, .list)
        ]
        for (idx, item) in stackItems.enumerated() {
            stackStylePopup.addItem(withTitle: item.0)
            stackStylePopup.item(at: idx)?.representedObject = item.1.rawValue
            if s.folderStackStyle == item.1 {
                stackStylePopup.selectItem(at: idx)
            }
        }

        hoverMagCheckbox.title = L10n.hoverMagnification
        hoverMagCheckbox.state = s.hoverMagnification ? .on : .off

        unpinnedCheckbox.title = L10n.showUnpinnedApps
        unpinnedCheckbox.state = s.showRunningUnpinned ? .on : .off

        fullScreenCheckbox.title = L10n.keepOverFullScreen
        fullScreenCheckbox.state = s.showOverFullScreen ? .on : .off

        // Displays list (deterministic top-down frame layout)
        displaysContainerView.subviews.forEach { $0.removeFromSuperview() }
        let screens = NSScreen.screens
        let rowHeight: CGFloat = 24
        for (idx, screen) in screens.enumerated() {
            let w = Int(screen.frame.width)
            let h = Int(screen.frame.height)
            let pTag = s.isPrimaryDisplay(screen) ? " (\(L10n.primaryBadge))" : ""
            let cb = NSButton(
                checkboxWithTitle: "\(idx + 1). \(screen.localizedName) — \(w)×\(h)\(pTag)",
                target: self,
                action: #selector(onScreenCheckboxToggled(_:))
            )
            cb.tag = idx
            cb.state = s.isScreenEnabled(screen) ? .on : .off
            cb.frame = NSRect(
                x: 0,
                y: CGFloat(idx) * rowHeight,
                width: displaysContainerView.frame.width,
                height: 20
            )
            displaysContainerView.addSubview(cb)
        }
        let rowsTotalH = max(24, CGFloat(screens.count) * rowHeight)
        displaysContainerView.frame.size.height = rowsTotalH
        let newDispCardH = 36 + rowsTotalH + 10
        displaysCardView.frame.size.height = newDispCardH
        nativeCardView.frame.origin.y = displaysCardView.frame.maxY + 12

        let totalNeededH = nativeCardView.frame.maxY + 16
        if abs(win.contentRect(forFrameRect: win.frame).height - totalNeededH) > 1 {
            var winFrame = win.frame
            let oldTop = winFrame.maxY
            winFrame.size.height = win.frameRect(forContentRect: NSRect(x: 0, y: 0, width: 560, height: totalNeededH)).height
            winFrame.origin.y = oldTop - winFrame.size.height
            win.setFrame(winFrame, display: true)
            rootContent.frame.size.height = totalNeededH
        }

        // Native Dock & System
        skipPrimaryCheckbox.title = L10n.skipPrimaryDisplay
        skipPrimaryCheckbox.state = s.skipPrimaryDisplay ? .on : .off

        avoidOverlapCheckbox.title = L10n.avoidOverlap
        avoidOverlapCheckbox.state = s.avoidNativeDockOverlap ? .on : .off

        nativeAutohideCheckbox.title = L10n.hideNativeDock
        nativeAutohideCheckbox.state = s.isNativeDockAutohideEnabled ? .on : .off

        launchAtLoginCheckbox.title = L10n.launchAtLogin
        launchAtLoginCheckbox.state = s.launchAtLogin ? .on : .off

        // Language
        languagePopup.removeAllItems()
        let autoTitle = L10n.languageSystemAuto(L10n.systemDetectedLanguage.nativeDisplayName)
        languagePopup.addItem(withTitle: autoTitle)
        languagePopup.item(at: 0)?.representedObject = AppLanguage.system.rawValue
        if s.appLanguage == .system {
            languagePopup.selectItem(at: 0)
        }
        for lang in AppLanguage.allCases where lang != .system {
            languagePopup.addItem(withTitle: lang.nativeDisplayName)
            let idx = languagePopup.numberOfItems - 1
            languagePopup.item(at: idx)?.representedObject = lang.rawValue
            if s.appLanguage == lang {
                languagePopup.selectItem(at: idx)
            }
        }
    }

    // MARK: - Control Actions

    @objc private func onVisibilityModeChanged(_ sender: NSPopUpButton) {
        if let raw = sender.selectedItem?.representedObject as? String,
           let mode = DockVisibilityMode(rawValue: raw) {
            DockSettings.shared.visibilityMode = mode
        }
    }

    @objc private func onResponsivenessChanged(_ sender: NSPopUpButton) {
        if let raw = sender.selectedItem?.representedObject as? String,
           let val = AutoHideResponsiveness(rawValue: raw) {
            DockSettings.shared.responsiveness = val
        }
    }

    @objc private func onHintPillToggled(_ sender: NSButton) {
        DockSettings.shared.showHiddenHintPill = (sender.state == .on)
    }

    @objc private func onSecondaryMenuBarToggled(_ sender: NSButton) {
        DockSettings.shared.showSecondaryMenuBar = (sender.state == .on)
    }

    @objc private func onPositionChanged(_ sender: NSPopUpButton) {
        if let raw = sender.selectedItem?.representedObject as? String,
           let pos = DockPositionPreference(rawValue: raw) {
            DockSettings.shared.dockPosition = pos
        }
    }

    @objc private func onIconSizeSliderChanged(_ sender: NSSlider) {
        let rounded = round(sender.doubleValue)
        iconSizeValueLabel.stringValue = "\(Int(rounded)) pt"
        DockSettings.shared.iconSize = CGFloat(rounded)
    }

    @objc private func onAppearanceChanged(_ sender: NSPopUpButton) {
        if let raw = sender.selectedItem?.representedObject as? String,
           let mode = DockAppearanceMode(rawValue: raw) {
            DockSettings.shared.appearanceMode = mode
        }
    }

    @objc private func onStackStyleChanged(_ sender: NSPopUpButton) {
        if let raw = sender.selectedItem?.representedObject as? String,
           let pref = FolderStackStylePreference(rawValue: raw) {
            DockSettings.shared.folderStackStyle = pref
        }
    }

    @objc private func onHoverMagToggled(_ sender: NSButton) {
        DockSettings.shared.hoverMagnification = (sender.state == .on)
    }

    @objc private func onUnpinnedToggled(_ sender: NSButton) {
        DockSettings.shared.showRunningUnpinned = (sender.state == .on)
    }

    @objc private func onFullScreenToggled(_ sender: NSButton) {
        DockSettings.shared.showOverFullScreen = (sender.state == .on)
    }

    @objc private func onScreenCheckboxToggled(_ sender: NSButton) {
        let screens = NSScreen.screens
        guard sender.tag >= 0, sender.tag < screens.count else { return }
        DockSettings.shared.toggleScreen(screens[sender.tag])
        reloadControlStates()
    }

    @objc private func onSkipPrimaryToggled(_ sender: NSButton) {
        DockSettings.shared.skipPrimaryDisplay = (sender.state == .on)
        reloadControlStates()
    }

    @objc private func onAvoidOverlapToggled(_ sender: NSButton) {
        DockSettings.shared.avoidNativeDockOverlap = (sender.state == .on)
    }

    @objc private func onNativeAutohideToggled(_ sender: NSButton) {
        DockSettings.shared.setNativeDockAutohide(sender.state == .on)
    }

    @objc private func onLaunchAtLoginToggled(_ sender: NSButton) {
        DockSettings.shared.launchAtLogin = (sender.state == .on)
        reloadControlStates()
    }

    @objc private func onLanguageChanged(_ sender: NSPopUpButton) {
        if let raw = sender.selectedItem?.representedObject as? String,
           let lang = AppLanguage(rawValue: raw) {
            DockSettings.shared.appLanguage = lang
            reloadControlStates()
        }
    }

    @objc private func onSyncNowClicked() {
        DockModelReader.shared.reloadPlistCache(clearIcons: true)
        MultiScreenController.shared.refreshAll(forceLayout: true)
    }

    @objc private func onQuitClicked() {
        NSApp.terminate(nil)
    }
}
