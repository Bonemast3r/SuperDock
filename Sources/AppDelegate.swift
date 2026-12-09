import Cocoa

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static weak var shared: AppDelegate?

    private var statusItem: NSStatusItem!
    private let statusMenu = NSMenu()
    private var kvmStatusItem: NSStatusItem?
    private var kvmSwitchedToDP: Bool = false
    var isSwitchedToOtherInput: Bool { kvmSwitchedToDP }

    private static let showPreferencesNotification = NSNotification.Name("com.romainsamson.SuperDock.showPreferences")
    private static let reloadSettingsNotification = NSNotification.Name("com.romainsamson.SuperDock.reloadSettings")

    func applicationDidFinishLaunching(_ notification: Notification) {
        let bid = Bundle.main.bundleIdentifier ?? DockSettings.bundleIdentifier
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let alreadyRunning = NSRunningApplication.runningApplications(withBundleIdentifier: bid)
            .contains { $0.processIdentifier != ownPID && !$0.isTerminated }
        if alreadyRunning {
            DistributedNotificationCenter.default().postNotificationName(
                Self.showPreferencesNotification,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
            NSApp.terminate(nil)
            return
        }

        Self.shared = self
        NSApp.setActivationPolicy(.accessory)
        installMinimalMainMenu()

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(openPreferencesWindow(_:)),
            name: Self.showPreferencesNotification,
            object: nil
        )
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleExternalSettingsReload(_:)),
            name: Self.reloadSettingsNotification,
            object: nil
        )

        if Bundle.main.bundleURL.pathExtension == "app" {
            DockSettings.shared.migrateLegacyLaunchAgentIfNeeded()
        }

        setupStatusItem()
        syncKVMStatusItem()
        MultiScreenController.shared.start()
        CursorPortalController.shared.start()
        WindowSnapperController.shared.start()
        ExternalDisplayDDCController.shared.start()
        WindowPreviewController.shared.start()

        // On a single-screen MacBook (where the camera notch often hides extra menu bar items),
        // open Preferences on manual launch so the user sees immediate feedback without stealing focus at login.
        if NSScreen.screens.count <= 1 && !DockSettings.shared.launchAtLogin {
            PreferencesWindowController.shared.showWindow()
        }

        scheduleGentleSupportPromptIfNeeded()
    }

    func applicationWillTerminate(_ notification: Notification) {
        CursorPortalController.shared.stop()
        WindowSnapperController.shared.stop()
        ExternalDisplayDDCController.shared.stop()
        WindowPreviewController.shared.stop()
        WindowPreviewController.shared.hideImmediately()
    }

    private func installMinimalMainMenu() {
        let mainMenu = NSMenu(title: "MainMenu")
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "SuperDock")
        let prefsItem = NSMenuItem(title: L10n.openPreferencesWindow, action: #selector(openPreferencesWindow(_:)), keyEquivalent: ",")
        prefsItem.target = self
        appMenu.addItem(prefsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: L10n.quitApp, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        PreferencesWindowController.shared.showWindow()
        return true
    }

    func buildFreshSettingsMenu(includeShortcuts: Bool = true) -> NSMenu {
        let m = NSMenu(title: "SuperDock")
        populateSettingsMenu(m, includeShortcuts: includeShortcuts)
        return m
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            if let img = NSImage(systemSymbolName: "dock.rectangle", accessibilityDescription: "SuperDock") {
                img.isTemplate = true
                button.image = img
                button.imagePosition = .imageLeading
            } else {
                button.title = "SuperDock"
            }
            button.toolTip = "SuperDock — Clic gauche : Préférences • Clic droit : Menu rapide"
            button.target = self
            button.action = #selector(onStatusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusMenu.delegate = self
        statusItem.menu = nil
    }

    @objc private func onStatusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || (event?.modifierFlags.contains(.control) == true) {
            populateSettingsMenu(statusMenu, includeShortcuts: true)
            statusItem.menu = statusMenu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            PreferencesWindowController.shared.showWindow()
        }
    }

    // MARK: - Optional 1-Click KVM Switch Menu Bar Button (DisplayPort ⇄ USB-C)

    func syncKVMStatusItem() {
        if DockSettings.shared.showKVMStatusBarButton {
            if kvmStatusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                item.autosaveName = "SuperDockKVMStatusItem"
                if let btn = item.button {
                    btn.target = self
                    btn.action = #selector(onKVMStatusItemClicked(_:))
                    btn.sendAction(on: [.leftMouseUp, .rightMouseUp])
                }
                kvmStatusItem = item
            }
            updateKVMStatusItemAppearance()
        } else if let existing = kvmStatusItem {
            NSStatusBar.system.removeStatusItem(existing)
            kvmStatusItem = nil
        }
    }

    func setKVMSwitchedToDP(_ switched: Bool) {
        kvmSwitchedToDP = switched
        updateKVMStatusItemAppearance()
        CursorPortalController.shared.syncCursorLock()
    }

    func handleDetectedExternalInputChange(isOtherInput: Bool) {
        if isOtherInput && !kvmSwitchedToDP {
            WindowManagerEngine.gatherAllWindowsToPrimary(switchInputToDisplayPort: false)
            setKVMSwitchedToDP(true)
        } else if !isOtherInput && kvmSwitchedToDP {
            WindowManagerEngine.restoreGatheredWindowsToExternal(switchInputToUSBC: false)
            setKVMSwitchedToDP(false)
        }
    }

    private func updateKVMStatusItemAppearance() {
        guard let btn = kvmStatusItem?.button else { return }
        let symbol = kvmSwitchedToDP ? "laptopcomputer" : "display"
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "Bascule écran KVM") {
            img.isTemplate = true
            btn.image = img
        }
        btn.title = ""
        btn.toolTip = kvmSwitchedToDP
            ? "Écran sur DisplayPort (PC) — Clic : revenir sur MacBook (USB-C) • Clic droit : choix direct"
            : "Écran sur MacBook (USB-C) — Clic : basculer vers DisplayPort (PC) • Clic droit : choix direct"
    }

    @objc private func onKVMStatusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || (event?.modifierFlags.contains(.control) == true) {
            let menu = NSMenu(title: "KVM")
            let dpItem = NSMenuItem(title: "Basculer vers DisplayPort (PC)", action: #selector(onGatherToMacBookMenu), keyEquivalent: "")
            dpItem.target = self
            let usbcItem = NSMenuItem(title: "Revenir sur MacBook (USB-C)", action: #selector(onRestoreExternalMenu), keyEquivalent: "")
            usbcItem.target = self
            menu.addItem(dpItem)
            menu.addItem(usbcItem)
            kvmStatusItem?.menu = menu
            kvmStatusItem?.button?.performClick(nil)
            kvmStatusItem?.menu = nil
            return
        }

        if kvmSwitchedToDP {
            onRestoreExternalMenu()
        } else {
            onGatherToMacBookMenu()
        }
    }

    // MARK: - Compact Right-Click Menu (100% SuperDock)

    func menuNeedsUpdate(_ menu: NSMenu) {
        populateSettingsMenu(menu, includeShortcuts: true)
    }

    func populateSettingsMenu(_ menu: NSMenu, includeShortcuts: Bool = true) {
        menu.removeAllItems()
        let settings = DockSettings.shared
        let counts = MultiScreenController.shared.statusCounts()

        let header = NSMenuItem(title: "SuperDock — \(counts.enabled) écran(s) actif(s)", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        let prefsItem = NSMenuItem(
            title: "Ouvrir SuperDock…",
            action: #selector(openPreferencesWindow(_:)),
            keyEquivalent: includeShortcuts ? "," : ""
        )
        prefsItem.target = self
        if let gear = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: nil) {
            gear.isTemplate = true
            prefsItem.image = gear
        }
        menu.addItem(prefsItem)

        let teleportItem = NSMenuItem(
            title: "Téléporter le curseur (\(settings.cursorTeleportHotkey.displayString))",
            action: #selector(onTeleportCursorMenu),
            keyEquivalent: ""
        )
        teleportItem.target = self
        if let cur = NSImage(systemSymbolName: "cursorarrow.motionlines", accessibilityDescription: nil) {
            cur.isTemplate = true
            teleportItem.image = cur
        }
        menu.addItem(teleportItem)

        let moveWinItem = NSMenuItem(
            title: "Envoyer la fenêtre sur l'autre écran (\(settings.moveWindowHotkey.displayString))",
            action: #selector(onMoveWindowMenu),
            keyEquivalent: ""
        )
        moveWinItem.target = self
        if let mv = NSImage(systemSymbolName: "rectangle.portrait.and.arrow.right", accessibilityDescription: nil) {
            mv.isTemplate = true
            moveWinItem.image = mv
        }
        menu.addItem(moveWinItem)

        let gatherItem = NSMenuItem(
            title: "Tout ramener sur le MacBook (\(settings.gatherWindowsHotkey.displayString))",
            action: #selector(onGatherToMacBookMenu),
            keyEquivalent: ""
        )
        gatherItem.target = self
        if let laptop = NSImage(systemSymbolName: "laptopcomputer.and.arrow.down", accessibilityDescription: nil) {
            laptop.isTemplate = true
            gatherItem.image = laptop
        }
        menu.addItem(gatherItem)

        let restoreExtTitle = WindowManagerEngine.hasSavedExternalWindows
            ? "Revenir sur Mac (USB-C) & renvoyer fenêtres (\(settings.returnToExternalHotkey.displayString))"
            : "Revenir sur Mac (USB-C) (\(settings.returnToExternalHotkey.displayString))"
        let restoreExtItem = NSMenuItem(
            title: restoreExtTitle,
            action: #selector(onRestoreExternalMenu),
            keyEquivalent: ""
        )
        restoreExtItem.target = self
        if let disp = NSImage(systemSymbolName: "display", accessibilityDescription: nil) {
            disp.isTemplate = true
            restoreExtItem.image = disp
        }
        menu.addItem(restoreExtItem)

        let snapParent = NSMenuItem(title: "Disposition des fenêtres", action: nil, keyEquivalent: "")
        if let gridImg = NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: nil) {
            gridImg.isTemplate = true
            snapParent.image = gridImg
        }
        let snapMenu = NSMenu(title: "Disposition des fenêtres")
        let menuGroups: [[WindowSnapAction]] = [
            [.leftHalf, .rightHalf, .maximize, .center],
            [.firstThird, .centerThird, .lastThird, .firstTwoThirds, .lastTwoThirds],
            [.topHalf, .bottomHalf, .topLeft, .topRight, .bottomLeft, .bottomRight],
            [.almostMaximize, .restore]
        ]
        for (gIdx, group) in menuGroups.enumerated() {
            if gIdx > 0 { snapMenu.addItem(.separator()) }
            for action in group {
                let hk = settings.windowSnapHotkey(for: action)?.displayString ?? ""
                let title = hk.isEmpty ? action.titleFR : "\(action.titleFR)  (\(hk))"
                let mi = NSMenuItem(title: title, action: #selector(onWindowSnapMenu(_:)), keyEquivalent: "")
                mi.target = self
                mi.representedObject = action.rawValue
                if let img = NSImage(systemSymbolName: action.sfSymbol, accessibilityDescription: nil) {
                    img.isTemplate = true
                    mi.image = img
                }
                snapMenu.addItem(mi)
            }
        }
        snapParent.submenu = snapMenu
        menu.addItem(snapParent)

        menu.addItem(.separator())

        let reloadItem = NSMenuItem(title: "Synchroniser les icônes", action: #selector(reloadNow), keyEquivalent: includeShortcuts ? "r" : "")
        reloadItem.target = self
        if let syncImg = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil) {
            syncImg.isTemplate = true
            reloadItem.image = syncImg
        }
        menu.addItem(reloadItem)

        let coffeeItem = NSMenuItem(title: "Offrir un café ☕", action: #selector(onOpenBuyMeACoffee), keyEquivalent: "")
        coffeeItem.target = self
        if let cupImg = NSImage(systemSymbolName: "cup.and.saucer.fill", accessibilityDescription: nil) {
            cupImg.isTemplate = true
            coffeeItem.image = cupImg
        }
        menu.addItem(coffeeItem)

        let quitItem = NSMenuItem(title: "Quitter SuperDock", action: #selector(quitApp), keyEquivalent: includeShortcuts ? "q" : "")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    // MARK: - Menu Actions

    @objc private func openPreferencesWindow(_ sender: Any? = nil) {
        PreferencesWindowController.shared.showWindow()
    }

    @objc private func handleExternalSettingsReload(_ sender: Any? = nil) {
        UserDefaults.standard.synchronize()
        syncKVMStatusItem()
        CursorPortalController.shared.reloadHotkeys()
        CursorPortalController.shared.syncEdgePortalMonitor()
        WindowSnapperController.shared.reloadHotkeys()
        WindowSnapperController.shared.syncLinkedResizeMonitor()
        ExternalDisplayDDCController.shared.syncMediaKeyTap()
        MultiScreenController.shared.refreshAll(forceLayout: true)
        PreferencesWindowController.shared.refreshIfVisible()
    }

    @objc private func onWindowSnapMenu(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let action = WindowSnapAction(rawValue: raw) {
            WindowSnapperController.shared.perform(action)
        }
    }

    @objc private func onTeleportCursorMenu() {
        CursorPortalController.shared.teleportCursorToNextScreen()
    }

    @objc private func onMoveWindowMenu() {
        WindowManagerEngine.moveFrontmostWindowToNextScreen()
    }

    @objc private func onGatherToMacBookMenu() {
        ExternalDisplayDDCController.shared.noteManualInputSwitch()
        WindowManagerEngine.gatherAllWindowsToPrimary(switchInputToDisplayPort: DockSettings.shared.gatherAlsoSwitchesToDP)
        setKVMSwitchedToDP(true)
    }

    @objc private func onRestoreExternalMenu() {
        ExternalDisplayDDCController.shared.noteManualInputSwitch()
        WindowManagerEngine.restoreGatheredWindowsToExternal(switchInputToUSBC: true)
        setKVMSwitchedToDP(false)
    }

    @objc private func toggleSecondaryMenuBar() {
        DockSettings.shared.showSecondaryMenuBar.toggle()
    }

    @objc private func toggleReserveDockSpace() {
        let newValue = !DockSettings.shared.reserveDockSpaceForWindows
        DockSettings.shared.reserveDockSpaceForWindows = newValue
        if newValue && !LiveAppMenuIntrospector.isAccessibilityTrusted {
            LiveAppMenuIntrospector.promptForAccessibilityTrust()
        }
    }

    @objc private func selectModeAutoHide() {
        DockSettings.shared.visibilityMode = .autoHide
    }

    @objc private func selectModeSmartAutoHide() {
        DockSettings.shared.visibilityMode = .smartAutoHide
    }

    @objc private func selectModeAlwaysVisible() {
        DockSettings.shared.visibilityMode = .alwaysVisible
    }

    @objc private func toggleHintPill() {
        DockSettings.shared.showHiddenHintPill.toggle()
    }

    @objc private func selectResponsiveness(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let val = AutoHideResponsiveness(rawValue: raw) {
            DockSettings.shared.responsiveness = val
        }
    }

    @objc private func toggleSkipPrimary() {
        DockSettings.shared.skipPrimaryDisplay.toggle()
    }

    @objc private func toggleNativeDockAutohide() {
        let next = !DockSettings.shared.isNativeDockAutohideEnabled
        DockSettings.shared.setNativeDockAutohide(next)
    }

    @objc private func toggleAvoidOverlap() {
        DockSettings.shared.avoidNativeDockOverlap.toggle()
    }

    @objc private func toggleFullScreen() {
        DockSettings.shared.showOverFullScreen.toggle()
    }

    @objc private func toggleHoverMagnification() {
        DockSettings.shared.hoverMagnification.toggle()
    }

    @objc private func toggleShowUnpinned() {
        DockSettings.shared.showRunningUnpinned.toggle()
    }

    @objc private func selectIconSize(_ sender: NSMenuItem) {
        if let val = sender.representedObject as? CGFloat {
            DockSettings.shared.iconSize = val
        }
    }

    @objc private func selectFolderStackStyle(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let pref = FolderStackStylePreference(rawValue: raw) {
            DockSettings.shared.folderStackStyle = pref
        }
    }

    @objc private func selectAppearanceMode(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let mode = DockAppearanceMode(rawValue: raw) {
            DockSettings.shared.appearanceMode = mode
        }
    }

    @objc private func selectDockPosition(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let pos = DockPositionPreference(rawValue: raw) {
            DockSettings.shared.dockPosition = pos
        }
    }

    private final class PerScreenEdgeSelection: NSObject {
        let screen: NSScreen
        let edge: DockScreenEdge?

        init(screen: NSScreen, edge: DockScreenEdge?) {
            self.screen = screen
            self.edge = edge
        }
    }

    @objc private func selectPerScreenDockPosition(_ sender: NSMenuItem) {
        if let sel = sender.representedObject as? PerScreenEdgeSelection {
            DockSettings.shared.setDockPositionOverride(sel.edge, for: sel.screen)
        }
    }

    @objc private func toggleScreenEnabled(_ sender: NSMenuItem) {
        if let screen = sender.representedObject as? NSScreen {
            DockSettings.shared.toggleScreen(screen)
        }
    }

    @objc private func reloadNow() {
        DockModelReader.shared.reloadPlistCache(clearIcons: true)
        MultiScreenController.shared.refreshAll(forceLayout: true)
    }

    @objc private func authorizeNativeDockSync() {
        if DockModelReader.shared.promptToAuthorizeNativeDockPlist() {
            MultiScreenController.shared.refreshAll(forceLayout: true)
        }
    }

    @objc private func toggleLaunchAtLogin() {
        DockSettings.shared.launchAtLogin.toggle()
    }

    @objc private func selectAppLanguage(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let lang = AppLanguage(rawValue: raw) {
            DockSettings.shared.appLanguage = lang
            statusItem?.button?.toolTip = L10n.tooltipStatus
        }
    }

    @objc private func openBuyMeACoffee() {
        NSWorkspace.shared.open(L10n.buyMeACoffeeURL)
    }

    @objc private func openFeedbackPage() {
        UpdateChecker.shared.openFeedbackIssuePage()
    }

    @objc private func checkUpdatesNow() {
        UpdateChecker.shared.checkNow(userInitiated: true)
    }

    @objc private func showAvailableUpdate() {
        UpdateChecker.shared.presentAvailableUpdateOrCheck()
    }

    @objc private func toggleAutoCheckUpdates() {
        DockSettings.shared.autoCheckUpdates.toggle()
        if DockSettings.shared.autoCheckUpdates {
            UpdateChecker.shared.startAutomaticChecksIfEnabled()
        }
    }

    @objc private func onOpenBuyMeACoffee() {
        DockSettings.shared.supportPromptDismissed = true
        NSWorkspace.shared.open(L10n.buyMeACoffeeURL)
    }

    /// Shows a gentle, non-intrusive Buy Me a Coffee prompt at most 2 times (after 3 days, then 14 days),
    /// and never again once dismissed or clicked.
    private func scheduleGentleSupportPromptIfNeeded() {
        let s = DockSettings.shared
        let now = Date().timeIntervalSince1970
        if s.firstLaunchTimestamp == 0 {
            s.firstLaunchTimestamp = now
            return
        }
        guard !s.supportPromptDismissed, s.supportPromptCount < 2 else { return }

        let age = now - s.firstLaunchTimestamp
        let sinceLast = now - s.lastSupportPromptTimestamp
        let shouldShow = (s.supportPromptCount == 0 && age >= 3 * 86_400)
            || (s.supportPromptCount == 1 && age >= 14 * 86_400 && sinceLast >= 7 * 86_400)
        guard shouldShow else { return }

        DispatchQueue.main.asyncAfter(deadline: .now() + 8.0) { [weak self] in
            self?.presentGentleSupportPrompt()
        }
    }

    private func presentGentleSupportPrompt() {
        let s = DockSettings.shared
        guard !s.supportPromptDismissed, s.supportPromptCount < 2 else { return }

        s.supportPromptCount += 1
        s.lastSupportPromptTimestamp = Date().timeIntervalSince1970

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Tu apprécies SuperDock ? ☕"
        alert.informativeText = "SuperDock est gratuit et open-source. Si l'application te fait gagner du temps au quotidien, tu peux soutenir son développement avec un café — sans aucune obligation !"
        alert.addButton(withTitle: "Offrir un café ☕")
        alert.addButton(withTitle: "Plus tard")
        alert.addButton(withTitle: "Ne plus demander")

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            s.supportPromptDismissed = true
            NSWorkspace.shared.open(L10n.buyMeACoffeeURL)
        } else if response == .alertThirdButtonReturn {
            s.supportPromptDismissed = true
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
