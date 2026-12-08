import Cocoa
import SwiftUI

// MARK: - SwiftUI Observable Bridge for DockSettings

final class SuperDockPrefsModel: ObservableObject {
    @Published var visibilityMode: DockVisibilityMode
    @Published var responsiveness: AutoHideResponsiveness
    @Published var iconSize: Double
    @Published var appearanceMode: DockAppearanceMode
    @Published var hoverMagnification: Bool
    @Published var showRunningUnpinned: Bool
    @Published var showSecondaryMenuBar: Bool
    @Published var reserveDockSpace: Bool
    @Published var showOverFullScreen: Bool

    @Published var windowPreviewsEnabled: Bool
    @Published var cursorTeleportEnabled: Bool
    @Published var cursorTeleportHotkey: HotkeyCombo
    @Published var moveWindowHotkeyEnabled: Bool
    @Published var moveWindowHotkey: HotkeyCombo
    @Published var cursorShowHalo: Bool
    @Published var cursorFollowsWindow: Bool
    @Published var openClickedAppOnDockScreen: Bool
    @Published var edgePortalEnabled: Bool

    @Published var windowSnapEnabled: Bool
    @Published var windowSnapGap: Double
    @Published var windowSnapRespectDock: Bool
    @Published var windowSnapCycleSizes: Bool
    @Published var windowSnapShowOverlay: Bool
    @Published var windowSnapLinkedResize: Bool

    @Published var externalAudioKeysEnabled: Bool
    @Published var externalBrightnessKeysEnabled: Bool
    @Published var externalDisplayVolume: Double
    @Published var externalDisplayBrightness: Double
    @Published var gatherAlsoSwitchesToDP: Bool
    @Published var showKVMStatusBarButton: Bool
    @Published var lockCursorWhenSwitched: Bool
    @Published var autoDetectMonitorInput: Bool
    @Published var gatherWindowsHotkey: HotkeyCombo
    @Published var returnToExternalHotkey: HotkeyCombo

    @Published var skipPrimaryDisplay: Bool
    @Published var hideNativeDock: Bool
    @Published var launchAtLogin: Bool

    @Published var hasScreenRecording: Bool = false
    @Published var hasAccessibility: Bool = false
    @Published var screens: [NSScreen] = NSScreen.screens
    @Published var refreshTick: Int = 0

    init() {
        let s = DockSettings.shared
        visibilityMode = s.visibilityMode
        responsiveness = s.responsiveness
        iconSize = Double(s.iconSize)
        appearanceMode = s.appearanceMode
        hoverMagnification = s.hoverMagnification
        showRunningUnpinned = s.showRunningUnpinned
        showSecondaryMenuBar = s.showSecondaryMenuBar
        reserveDockSpace = s.reserveDockSpaceForWindows
        showOverFullScreen = s.showOverFullScreen

        windowPreviewsEnabled = s.windowPreviewsEnabled
        cursorTeleportEnabled = s.cursorTeleportEnabled
        cursorTeleportHotkey = s.cursorTeleportHotkey
        moveWindowHotkeyEnabled = s.moveWindowHotkeyEnabled
        moveWindowHotkey = s.moveWindowHotkey
        cursorShowHalo = s.cursorTeleportShowHalo
        cursorFollowsWindow = s.cursorFollowsWindowAction
        openClickedAppOnDockScreen = s.openClickedAppOnDockScreen
        edgePortalEnabled = s.edgePortalEnabled

        windowSnapEnabled = s.windowSnapEnabled
        windowSnapGap = s.windowSnapGap
        windowSnapRespectDock = s.windowSnapRespectDock
        windowSnapCycleSizes = s.windowSnapCycleSizes
        windowSnapShowOverlay = s.windowSnapShowOverlay
        windowSnapLinkedResize = s.windowSnapLinkedResize

        externalAudioKeysEnabled = s.externalAudioKeysEnabled
        externalBrightnessKeysEnabled = s.externalBrightnessKeysEnabled
        externalDisplayVolume = Double(s.externalDisplayVolume)
        externalDisplayBrightness = Double(s.externalDisplayBrightness)
        gatherAlsoSwitchesToDP = s.gatherAlsoSwitchesToDP
        showKVMStatusBarButton = s.showKVMStatusBarButton
        lockCursorWhenSwitched = s.lockCursorWhenSwitched
        autoDetectMonitorInput = s.autoDetectMonitorInput
        gatherWindowsHotkey = s.gatherWindowsHotkey
        returnToExternalHotkey = s.returnToExternalHotkey

        skipPrimaryDisplay = s.skipPrimaryDisplay
        hideNativeDock = s.isNativeDockAutohideEnabled
        launchAtLogin = s.launchAtLogin
        refreshPermissionsAndScreens()
    }

    func reloadFromSettings() {
        let s = DockSettings.shared
        visibilityMode = s.visibilityMode
        responsiveness = s.responsiveness
        iconSize = Double(s.iconSize)
        appearanceMode = s.appearanceMode
        hoverMagnification = s.hoverMagnification
        showRunningUnpinned = s.showRunningUnpinned
        showSecondaryMenuBar = s.showSecondaryMenuBar
        reserveDockSpace = s.reserveDockSpaceForWindows
        showOverFullScreen = s.showOverFullScreen

        windowPreviewsEnabled = s.windowPreviewsEnabled
        cursorTeleportEnabled = s.cursorTeleportEnabled
        cursorTeleportHotkey = s.cursorTeleportHotkey
        moveWindowHotkeyEnabled = s.moveWindowHotkeyEnabled
        moveWindowHotkey = s.moveWindowHotkey
        cursorShowHalo = s.cursorTeleportShowHalo
        cursorFollowsWindow = s.cursorFollowsWindowAction
        openClickedAppOnDockScreen = s.openClickedAppOnDockScreen
        edgePortalEnabled = s.edgePortalEnabled

        windowSnapEnabled = s.windowSnapEnabled
        windowSnapGap = s.windowSnapGap
        windowSnapRespectDock = s.windowSnapRespectDock
        windowSnapCycleSizes = s.windowSnapCycleSizes
        windowSnapShowOverlay = s.windowSnapShowOverlay
        windowSnapLinkedResize = s.windowSnapLinkedResize

        externalAudioKeysEnabled = s.externalAudioKeysEnabled
        externalBrightnessKeysEnabled = s.externalBrightnessKeysEnabled
        externalDisplayVolume = Double(s.externalDisplayVolume)
        externalDisplayBrightness = Double(s.externalDisplayBrightness)
        gatherAlsoSwitchesToDP = s.gatherAlsoSwitchesToDP
        showKVMStatusBarButton = s.showKVMStatusBarButton
        lockCursorWhenSwitched = s.lockCursorWhenSwitched
        autoDetectMonitorInput = s.autoDetectMonitorInput
        gatherWindowsHotkey = s.gatherWindowsHotkey
        returnToExternalHotkey = s.returnToExternalHotkey

        skipPrimaryDisplay = s.skipPrimaryDisplay
        hideNativeDock = s.isNativeDockAutohideEnabled
        launchAtLogin = s.launchAtLogin
        refreshPermissionsAndScreens()
    }

    func refreshPermissionsAndScreens() {
        hasScreenRecording = SuperDockPermissions.hasScreenRecording
        hasAccessibility = SuperDockPermissions.hasAccessibility
        screens = NSScreen.screens
        refreshTick &+= 1
        Task { @MainActor [weak self] in
            let ok = await SuperDockPermissions.probeScreenRecordingAsync()
            self?.hasScreenRecording = ok
        }
    }
}

// MARK: - Reusable Bento Components & Micro-Interactions

private struct BentoCard<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.68))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
    }
}

private struct HotkeyRecorderRepresentable: NSViewRepresentable {
    @Binding var combo: HotkeyCombo
    var isEnabled: Bool
    var onCommit: (HotkeyCombo) -> Void

    func makeNSView(context: Context) -> HotkeyRecorderButton {
        let btn = HotkeyRecorderButton(frame: NSRect(x: 0, y: 0, width: 132, height: 24), initialCombo: combo)
        btn.controlSize = .small
        btn.onChange = { newCombo in
            combo = newCombo
            onCommit(newCombo)
        }
        return btn
    }

    func updateNSView(_ nsView: HotkeyRecorderButton, context: Context) {
        if nsView.combo != combo {
            nsView.combo = combo
        }
        nsView.isEnabled = isEnabled
    }
}

// MARK: - Interactive Miniature Screen Schema Card

private struct InteractiveScreenCard: View {
    let index: Int
    let screen: NSScreen
    let allScreens: [NSScreen]
    let onChanged: () -> Void

    @State private var isHovered = false

    private var isEnabled: Bool { DockSettings.shared.isScreenEnabled(screen) }
    private var isPrimary: Bool { DockSettings.shared.isPrimaryDisplay(screen) }
    private var activeEdge: DockScreenEdge { DockSettings.shared.effectiveDockEdge(for: screen, among: allScreens) }
    private var isUltrawide: Bool { screen.frame.width / max(1, screen.frame.height) > 1.9 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(isEnabled ? Color.green : Color.secondary.opacity(0.35))
                    .frame(width: 7, height: 7)
                Text(shortName)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                if isPrimary {
                    Text("Principal")
                        .font(.system(size: 9.5, weight: .medium))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.accentColor.opacity(0.15))
                        .foregroundColor(.accentColor)
                        .clipShape(Capsule())
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { isEnabled },
                    set: { newVal in
                        if isEnabled != newVal {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                                DockSettings.shared.toggleScreen(screen)
                                onChanged()
                            }
                        }
                    }
                ))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
            }

            // Miniature interactive monitor where clicking Left / Bottom / Right moves the Dock live
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: isEnabled
                                ? [Color.accentColor.opacity(0.18), Color.purple.opacity(0.12)]
                                : [Color.primary.opacity(0.05), Color.primary.opacity(0.03)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(isEnabled ? Color.accentColor.opacity(0.35) : Color.primary.opacity(0.12), lineWidth: 1.2)
                    )

                // Resolution label in center
                Text("\(Int(screen.frame.width))×\(Int(screen.frame.height))")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundColor(.secondary)

                if isEnabled {
                    // Animated Dock indicator pill inside the miniature screen
                    Group {
                        switch activeEdge {
                        case .left:
                            HStack {
                                dockMiniPill(vertical: true)
                                    .padding(.leading, 5)
                                Spacer()
                            }
                        case .right:
                            HStack {
                                Spacer()
                                dockMiniPill(vertical: true)
                                    .padding(.trailing, 5)
                            }
                        case .bottom:
                            VStack {
                                Spacer()
                                dockMiniPill(vertical: false)
                                    .padding(.bottom, 5)
                            }
                        }
                    }
                    .animation(.spring(response: 0.30, dampingFraction: 0.76), value: activeEdge)
                }
            }
            .frame(height: isUltrawide ? 68 : 74)

            // 3 tactile edge buttons directly under the screen mockup
            HStack(spacing: 6) {
                edgeButton("Gauche", edge: .left, symbol: "dock.arrow.down.rectangle")
                edgeButton("Bas", edge: .bottom, symbol: "dock.rectangle")
                edgeButton("Droite", edge: .right, symbol: "dock.arrow.up.rectangle")
            }
            .disabled(!isEnabled)
            .opacity(isEnabled ? 1.0 : 0.45)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(isHovered ? 0.88 : 0.68))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(isHovered ? Color.accentColor.opacity(0.35) : Color.primary.opacity(0.08), lineWidth: 1)
        )
        .onHover { isHovered = $0 }
    }

    private func dockMiniPill(vertical: Bool) -> some View {
        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
            .fill(Color.accentColor)
            .frame(width: vertical ? 7 : 54, height: vertical ? 44 : 7)
            .shadow(color: Color.accentColor.opacity(0.45), radius: 4)
    }

    private func edgeButton(_ title: String, edge: DockScreenEdge, symbol: String) -> some View {
        let selected = (activeEdge == edge)
        return Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.75)) {
                DockSettings.shared.setDockPositionOverride(edge, for: screen, among: allScreens)
                onChanged()
            }
        } label: {
            Text(title)
                .font(.system(size: 11, weight: selected ? .semibold : .regular))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4.5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(selected ? Color.accentColor : Color.primary.opacity(0.06))
                )
                .foregroundColor(selected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }

    private var shortName: String {
        if screen.localizedName.localizedCaseInsensitiveContains("Retina") || screen.localizedName.localizedCaseInsensitiveContains("Built-in") {
            return "MacBook"
        }
        return screen.localizedName
    }
}

// MARK: - Miniature Visual Layout Diagram for Mini-Rectangle Cards

private struct SnapLayoutMiniDiagram: View {
    let action: WindowSnapAction
    let isHovered: Bool

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let r = targetRect(w: w - 6, h: h - 6)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(Color.primary.opacity(0.12), lineWidth: 0.8)
                    )

                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(isHovered ? Color.accentColor : Color.accentColor.opacity(0.78))
                    .frame(width: r.width, height: r.height)
                    .offset(x: 3 + r.minX, y: 3 + r.minY)
                    .animation(.spring(response: 0.25, dampingFraction: 0.75), value: isHovered)
            }
        }
        .frame(width: 56, height: 36)
    }

    private func targetRect(w: CGFloat, h: CGFloat) -> CGRect {
        switch action {
        case .leftHalf:       return CGRect(x: 0, y: 0, width: w * 0.48, height: h)
        case .rightHalf:      return CGRect(x: w * 0.52, y: 0, width: w * 0.48, height: h)
        case .maximize:       return CGRect(x: 0, y: 0, width: w, height: h)
        case .almostMaximize: return CGRect(x: w * 0.08, y: h * 0.08, width: w * 0.84, height: h * 0.84)
        case .center:         return CGRect(x: w * 0.20, y: h * 0.16, width: w * 0.60, height: h * 0.68)
        case .topHalf:        return CGRect(x: 0, y: 0, width: w, height: h * 0.47)
        case .bottomHalf:     return CGRect(x: 0, y: h * 0.53, width: w, height: h * 0.47)
        case .firstThird:     return CGRect(x: 0, y: 0, width: w * 0.31, height: h)
        case .centerThird:    return CGRect(x: w * 0.345, y: 0, width: w * 0.31, height: h)
        case .lastThird:      return CGRect(x: w * 0.69, y: 0, width: w * 0.31, height: h)
        case .firstTwoThirds: return CGRect(x: 0, y: 0, width: w * 0.65, height: h)
        case .lastTwoThirds:  return CGRect(x: w * 0.35, y: 0, width: w * 0.65, height: h)
        case .topLeft:        return CGRect(x: 0, y: 0, width: w * 0.48, height: h * 0.47)
        case .topRight:       return CGRect(x: w * 0.52, y: 0, width: w * 0.48, height: h * 0.47)
        case .bottomLeft:     return CGRect(x: 0, y: h * 0.53, width: w * 0.48, height: h * 0.47)
        case .bottomRight:    return CGRect(x: w * 0.52, y: h * 0.53, width: w * 0.48, height: h * 0.47)
        case .restore:        return CGRect(x: w * 0.16, y: h * 0.16, width: w * 0.68, height: h * 0.68)
        }
    }
}

private struct SnapBentoTile: View {
    let action: WindowSnapAction
    let isEnabled: Bool
    let onChanged: () -> Void
    @State private var isHovered = false

    var body: some View {
        let binding = Binding<HotkeyCombo>(
            get: { DockSettings.shared.windowSnapHotkey(for: action) ?? action.defaultHotkey ?? .defaultMoveWindow },
            set: { newCombo in
                DockSettings.shared.setWindowSnapHotkey(newCombo, for: action)
                onChanged()
            }
        )
        VStack(spacing: 7) {
            SnapLayoutMiniDiagram(action: action, isHovered: isHovered)
            Text(shortLabel)
                .font(.system(size: 11.5, weight: .semibold))
                .lineLimit(1)
            HotkeyRecorderRepresentable(combo: binding, isEnabled: isEnabled) { newCombo in
                DockSettings.shared.setWindowSnapHotkey(newCombo, for: action)
                onChanged()
            }
            .frame(height: 22)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(isHovered ? 0.92 : 0.66))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isHovered ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08), lineWidth: 1)
        )
        .scaleEffect(isHovered ? 1.015 : 1.0)
        .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isHovered)
        .onHover { isHovered = $0 }
    }

    private var shortLabel: String {
        switch action {
        case .maximize: return "Maximiser"
        default: return action.titleFR
        }
    }
}

// MARK: - Interactive Drag-and-Drop Display Arrangement Card (CoreGraphics)

private struct DisplayNode: Identifiable {
    let id: CGDirectDisplayID
    let name: String
    let isMain: Bool
    let size: CGSize
    var cgOrigin: CGPoint // Top-left origin in CG display coordinates
}

private struct DisplayArrangementBentoCard: View {
    let screens: [NSScreen]
    @Binding var edgePortalEnabled: Bool
    let onApplied: () -> Void

    @State private var nodes: [DisplayNode] = []
    @State private var activeDragID: CGDirectDisplayID?
    @State private var dragStartOrigin: CGPoint = .zero
    @State private var hasUnsavedChanges: Bool = false
    @State private var statusMessage: String?

    private let canvasCoordSpace = "displayCanvas"

    var body: some View {
        BentoCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Label("Organiser les moniteurs (glisser-déposer)", systemImage: "rectangle.3.group")
                        .font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    if let msg = statusMessage {
                        Text(msg)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(.green)
                    }
                    if nodes.count == 2 {
                        Menu("Position rapide") {
                            Button("2e écran au-dessus (centré)") { snapSecondary(.above) }
                            Button("2e écran en dessous (centré)") { snapSecondary(.below) }
                            Button("2e écran à gauche") { snapSecondary(.left) }
                            Button("2e écran à droite") { snapSecondary(.right) }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                }

                // Interactive scaled canvas with named coordinate space (prevents drag jitter)
                GeometryReader { geo in
                    let layout = computeScaleAndOffset(in: geo.size)
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.04))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                            )

                        ForEach(nodes) { node in
                            let w = node.size.width * layout.scale
                            let h = node.size.height * layout.scale
                            let x = layout.offsetX + node.cgOrigin.x * layout.scale
                            let y = layout.offsetY + node.cgOrigin.y * layout.scale
                            let isDragging = (activeDragID == node.id)

                            ZStack {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(
                                        node.isMain
                                            ? Color.accentColor.opacity(0.28)
                                            : Color.purple.opacity(isDragging ? 0.38 : 0.22)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .stroke(
                                                isDragging ? Color.accentColor : (node.isMain ? Color.accentColor.opacity(0.75) : Color.primary.opacity(0.28)),
                                                lineWidth: isDragging ? 2 : 1.2
                                            )
                                    )

                                if node.isMain {
                                    VStack {
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(Color.white.opacity(0.85))
                                            .frame(height: 3.5)
                                            .padding(.horizontal, 4)
                                            .padding(.top, 3)
                                        Spacer()
                                    }
                                } else if edgePortalEnabled,
                                          let main = nodes.first(where: { $0.isMain }),
                                          abs((node.cgOrigin.y + node.size.height) - main.cgOrigin.y) <= 6 {
                                    // Visual glowing portal strips on the left/right bottom overhangs of the upper monitor
                                    VStack {
                                        Spacer()
                                        HStack(spacing: 0) {
                                            let leftOverhang = max(0, main.cgOrigin.x - node.cgOrigin.x) * layout.scale
                                            let rightOverhang = max(0, (node.cgOrigin.x + node.size.width) - (main.cgOrigin.x + main.size.width)) * layout.scale
                                            if leftOverhang > 4 {
                                                Capsule()
                                                    .fill(Color.cyan)
                                                    .frame(width: max(4, leftOverhang - 4), height: 3.5)
                                                    .shadow(color: .cyan.opacity(0.8), radius: 3)
                                            }
                                            Spacer(minLength: 0)
                                            if rightOverhang > 4 {
                                                Capsule()
                                                    .fill(Color.cyan)
                                                    .frame(width: max(4, rightOverhang - 4), height: 3.5)
                                                    .shadow(color: .cyan.opacity(0.8), radius: 3)
                                            }
                                        }
                                        .padding(.horizontal, 2)
                                        .padding(.bottom, 1)
                                    }
                                }

                                VStack(spacing: 1) {
                                    Text(node.name)
                                        .font(.system(size: 10, weight: .semibold))
                                        .lineLimit(1)
                                    Text("\(Int(node.size.width))×\(Int(node.size.height))")
                                        .font(.system(size: 8.5, design: .rounded))
                                        .foregroundColor(.secondary)
                                }
                                .padding(.horizontal, 4)
                            }
                            .frame(width: w, height: h)
                            .offset(x: x, y: y)
                            .gesture(
                                DragGesture(coordinateSpace: .named(canvasCoordSpace))
                                    .onChanged { value in
                                        guard nodes.count > 1 else { return }
                                        if activeDragID != node.id {
                                            activeDragID = node.id
                                            if node.isMain, let sec = nodes.first(where: { !$0.isMain }) {
                                                dragStartOrigin = sec.cgOrigin
                                            } else {
                                                dragStartOrigin = node.cgOrigin
                                            }
                                        }
                                        let dx = value.translation.width / max(0.001, layout.scale)
                                        let dy = value.translation.height / max(0.001, layout.scale)
                                        // Dragging the primary display shifts the secondary display in the opposite direction
                                        if let secIdx = nodes.firstIndex(where: { !$0.isMain }) {
                                            let sign: CGFloat = node.isMain ? -1.0 : 1.0
                                            let rawOrigin = CGPoint(
                                                x: dragStartOrigin.x + dx * sign,
                                                y: dragStartOrigin.y + dy * sign
                                            )
                                            nodes[secIdx].cgOrigin = magneticallyClampedOrigin(rawOrigin, for: nodes[secIdx], applyCenterDetent: true)
                                            hasUnsavedChanges = true
                                            statusMessage = nil
                                        }
                                    }
                                    .onEnded { _ in
                                        activeDragID = nil
                                    }
                            )
                        }
                    }
                    .coordinateSpace(name: canvasCoordSpace)
                }
                .frame(height: 245)
                .clipped()

                // Fine adjustment nudge controls (150 px step + live offset readout)
                if let sec = nodes.first(where: { !$0.isMain }) {
                    HStack(spacing: 6) {
                        Text("Décalage fin :")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                        Button { nudgeSecondary(dx: -150, dy: 0) } label: { Image(systemName: "arrow.left").frame(width: 18, height: 14) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Button { nudgeSecondary(dx: 150, dy: 0) } label: { Image(systemName: "arrow.right").frame(width: 18, height: 14) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Button { nudgeSecondary(dx: 0, dy: -150) } label: { Image(systemName: "arrow.up").frame(width: 18, height: 14) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Button { nudgeSecondary(dx: 0, dy: 150) } label: { Image(systemName: "arrow.down").frame(width: 18, height: 14) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Text("X: \(Int(sec.cgOrigin.x)) px  •  Y: \(Int(sec.cgOrigin.y)) px")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundColor(.secondary)
                            .padding(.leading, 6)
                        Spacer()
                    }
                }

                HStack {
                    Toggle(isOn: $edgePortalEnabled) {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.down.to.line.compact")
                                .foregroundColor(.cyan)
                            Text("Portail sur les coins bloqués uniquement (naturel au centre)")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .onChange(of: edgePortalEnabled) { _, val in
                        DockSettings.shared.edgePortalEnabled = val
                    }

                    Spacer()
                    if hasUnsavedChanges {
                        Button("Annuler") {
                            loadFromSystem()
                        }
                        .controlSize(.small)

                        Button("Appliquer") {
                            applyArrangementToMacOS()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
            }
        }
        .onAppear { loadFromSystem() }
        .onChange(of: screens.count) { _, _ in loadFromSystem() }
        .focusable()
        .onKeyPress(.leftArrow) { nudgeSecondary(dx: -150, dy: 0); return .handled }
        .onKeyPress(.rightArrow) { nudgeSecondary(dx: 150, dy: 0); return .handled }
        .onKeyPress(.upArrow) { nudgeSecondary(dx: 0, dy: -150); return .handled }
        .onKeyPress(.downArrow) { nudgeSecondary(dx: 0, dy: 150); return .handled }
    }

    private enum QuickSnap { case above, below, left, right }

    private func snapSecondary(_ pos: QuickSnap) {
        guard let main = nodes.first(where: { $0.isMain }),
              let secIdx = nodes.firstIndex(where: { !$0.isMain }) else { return }
        let sec = nodes[secIdx]
        var newOrigin = CGPoint.zero
        switch pos {
        case .above:
            newOrigin = CGPoint(x: round((main.size.width - sec.size.width) / 2), y: -sec.size.height)
        case .below:
            newOrigin = CGPoint(x: round((main.size.width - sec.size.width) / 2), y: main.size.height)
        case .left:
            newOrigin = CGPoint(x: -sec.size.width, y: round((main.size.height - sec.size.height) / 2))
        case .right:
            newOrigin = CGPoint(x: main.size.width, y: round((main.size.height - sec.size.height) / 2))
        }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
            nodes[secIdx].cgOrigin = newOrigin
        }
        hasUnsavedChanges = true
        statusMessage = nil
    }

    private func nudgeSecondary(dx: CGFloat, dy: CGFloat) {
        guard let main = nodes.first(where: { $0.isMain }),
              let secIdx = nodes.firstIndex(where: { !$0.isMain }) else { return }
        let n = nodes[secIdx]
        var next = n.cgOrigin

        let isAboveOrBelow = abs(n.cgOrigin.y + n.size.height) <= 10 || abs(n.cgOrigin.y - main.size.height) <= 10

        if dx != 0 {
            if isAboveOrBelow {
                let minX = -n.size.width + 160
                let maxX = main.size.width - 160
                next.x = round(max(minX, min(n.cgOrigin.x + dx, maxX)))
            } else {
                // Flip left <-> right side of MacBook
                next.x = dx < 0 ? -n.size.width : main.size.width
            }
        }
        if dy != 0 {
            if !isAboveOrBelow {
                let minY = -n.size.height + 160
                let maxY = main.size.height - 160
                next.y = round(max(minY, min(n.cgOrigin.y + dy, maxY)))
            } else {
                // Flip above <-> below MacBook
                next.y = dy < 0 ? -n.size.height : main.size.height
            }
        }

        withAnimation(.spring(response: 0.2, dampingFraction: 0.85)) {
            nodes[secIdx].cgOrigin = next
        }
        hasUnsavedChanges = true
        statusMessage = nil
    }

    /// Projects `rawOrigin` onto the exact closest touching edge of the primary display in real time
    /// (just like macOS System Settings > Displays), with an optional gentle center detent so displays NEVER detach.
    private func magneticallyClampedOrigin(_ rawOrigin: CGPoint, for n: DisplayNode, applyCenterDetent: Bool = true) -> CGPoint {
        guard let main = nodes.first(where: { $0.isMain }) else { return rawOrigin }

        let minX = -n.size.width + 160
        let maxX = main.size.width - 160
        let clampedX = max(minX, min(rawOrigin.x, maxX))
        let centerX = round((main.size.width - n.size.width) / 2)
        let snappedX = (applyCenterDetent && abs(clampedX - centerX) < 90) ? centerX : round(clampedX)

        let minY = -n.size.height + 160
        let maxY = main.size.height - 160
        let clampedY = max(minY, min(rawOrigin.y, maxY))
        let centerY = round((main.size.height - n.size.height) / 2)
        let snappedY = (applyCenterDetent && abs(clampedY - centerY) < 90) ? centerY : round(clampedY)

        let candidates: [CGPoint] = [
            CGPoint(x: snappedX, y: -n.size.height),       // Above
            CGPoint(x: snappedX, y: main.size.height),     // Below
            CGPoint(x: -n.size.width, y: snappedY),        // Left
            CGPoint(x: main.size.width, y: snappedY)       // Right
        ]

        return candidates.min(by: { a, b in
            hypot(a.x - rawOrigin.x, a.y - rawOrigin.y) < hypot(b.x - rawOrigin.x, b.y - rawOrigin.y)
        }) ?? candidates[0]
    }

    private func loadFromSystem() {
        let mainID = CGMainDisplayID()
        nodes = NSScreen.screens.map { s in
            let id = WindowManagerEngine.screenDisplayID(s)
            let bounds = CGDisplayBounds(id)
            let short = (s.localizedName.localizedCaseInsensitiveContains("Retina") || s.localizedName.localizedCaseInsensitiveContains("Built-in"))
                ? "MacBook"
                : s.localizedName
            return DisplayNode(
                id: id,
                name: short,
                isMain: id == mainID,
                size: bounds.size,
                cgOrigin: bounds.origin
            )
        }
        hasUnsavedChanges = false
    }

    private func computeScaleAndOffset(in size: CGSize) -> (scale: CGFloat, offsetX: CGFloat, offsetY: CGFloat) {
        // Keep the primary display anchored cleanly at the center of the canvas so dragging a secondary
        // display NEVER shifts the primary display around!
        guard let main = nodes.first(where: { $0.isMain }) ?? nodes.first else {
            return (0.02, size.width / 2, size.height / 2)
        }
        let maxW = nodes.map(\.size.width).max() ?? main.size.width
        let maxH = nodes.map(\.size.height).max() ?? main.size.height
        let worldW = main.size.width + maxW * 1.45
        let worldH = main.size.height + maxH * 1.55
        let pad: CGFloat = 14
        let scale = min((size.width - pad * 2) / max(1, worldW), (size.height - pad * 2) / max(1, worldH), 0.056)
        let offsetX = (size.width - main.size.width * scale) / 2
        let offsetY = (size.height - main.size.height * scale) / 2
        return (scale, offsetX, offsetY)
    }

    private func applyArrangementToMacOS() {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let cfg = config else { return }
        for node in nodes {
            CGConfigureDisplayOrigin(cfg, node.id, Int32(round(node.cgOrigin.x)), Int32(round(node.cgOrigin.y)))
        }
        let result = CGCompleteDisplayConfiguration(cfg, .permanently)
        if result == .success {
            hasUnsavedChanges = false
            statusMessage = "✓ Disposition appliquée"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                onApplied()
            }
        } else {
            CGCancelDisplayConfiguration(cfg)
            statusMessage = "Erreur macOS"
        }
    }
}

// MARK: - External Display DDC/CI Audio & Brightness Card

private struct ExternalDisplayDDCCard: View {
    @ObservedObject var model: SuperDockPrefsModel

    var body: some View {
        let hasExternal = ExternalDisplayDDCController.shared.hasExternalScreen
        BentoCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Son & Luminosité — Écran externe (DDC/CI)", systemImage: "speaker.wave.2.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    Text(hasExternal ? "Écran externe actif" : "Aucun écran externe")
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background((hasExternal ? Color.green : Color.secondary).opacity(0.15))
                        .foregroundColor(hasExternal ? .green : .secondary)
                        .clipShape(Capsule())
                }

                HStack(spacing: 16) {
                    // Volume slider + mute button
                    HStack(spacing: 8) {
                        Button {
                            ExternalDisplayDDCController.shared.toggleExternalMute(showHUD: true)
                        } label: {
                            Image(systemName: model.externalDisplayVolume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .foregroundColor(.accentColor)
                                .frame(width: 18)
                        }
                        .buttonStyle(.plain)
                        .help("Couper / réactiver le son de l'écran externe")

                        Slider(value: $model.externalDisplayVolume, in: 0...100, step: 2)
                            .onChange(of: model.externalDisplayVolume) { _, val in
                                ExternalDisplayDDCController.shared.setExternalVolume(Int(val), showHUD: false)
                            }

                        Text("\(Int(model.externalDisplayVolume))%")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.secondary)
                            .frame(width: 34, alignment: .trailing)
                    }

                    // Brightness slider
                    HStack(spacing: 8) {
                        Image(systemName: "sun.max.fill")
                            .foregroundColor(.orange)
                            .frame(width: 18)

                        Slider(value: $model.externalDisplayBrightness, in: 0...100, step: 2)
                            .onChange(of: model.externalDisplayBrightness) { _, val in
                                ExternalDisplayDDCController.shared.setExternalBrightness(Int(val), showHUD: false)
                            }

                        Text("\(Int(model.externalDisplayBrightness))%")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.secondary)
                            .frame(width: 34, alignment: .trailing)
                    }
                }
                .disabled(!hasExternal)
                .opacity(hasExternal ? 1.0 : 0.48)

                HStack(spacing: 18) {
                    Toggle("Touches volume (+ / −) quand sortie = écran externe", isOn: $model.externalAudioKeysEnabled)
                        .font(.system(size: 11.5))
                        .onChange(of: model.externalAudioKeysEnabled) { _, val in
                            DockSettings.shared.externalAudioKeysEnabled = val
                        }

                    Toggle("Touches luminosité quand souris sur écran externe", isOn: $model.externalBrightnessKeysEnabled)
                        .font(.system(size: 11.5))
                        .onChange(of: model.externalBrightnessKeysEnabled) { _, val in
                            DockSettings.shared.externalBrightnessKeysEnabled = val
                        }
                }

                Divider()

                // 1-click / 1-hotkey KVM switch: MacBook ⇄ DisplayPort / USB-C
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Button {
                            ExternalDisplayDDCController.shared.noteManualInputSwitch()
                            WindowManagerEngine.gatherAllWindowsToPrimary(switchInputToDisplayPort: model.gatherAlsoSwitchesToDP)
                            AppDelegate.shared?.setKVMSwitchedToDP(true)
                            model.refreshPermissionsAndScreens()
                        } label: {
                            Label("Tout ramener sur MacBook", systemImage: "laptopcomputer.and.arrow.down")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Spacer()

                        HotkeyRecorderRepresentable(combo: $model.gatherWindowsHotkey, isEnabled: true) { combo in
                            DockSettings.shared.gatherWindowsHotkey = combo
                        }
                        .frame(width: 118, height: 22)
                    }

                    HStack(spacing: 8) {
                        Button {
                            ExternalDisplayDDCController.shared.noteManualInputSwitch()
                            WindowManagerEngine.restoreGatheredWindowsToExternal(switchInputToUSBC: true)
                            AppDelegate.shared?.setKVMSwitchedToDP(false)
                            model.refreshPermissionsAndScreens()
                        } label: {
                            Label(
                                WindowManagerEngine.hasSavedExternalWindows
                                    ? "Revenir sur Mac (USB-C) & renvoyer"
                                    : "Revenir sur Mac (USB-C)",
                                systemImage: "display"
                            )
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Spacer()

                        HotkeyRecorderRepresentable(combo: $model.returnToExternalHotkey, isEnabled: true) { combo in
                            DockSettings.shared.returnToExternalHotkey = combo
                        }
                        .frame(width: 118, height: 22)
                    }
                }

                Toggle("Basculer aussi la source écran en DDC/CI (DisplayPort ⇄ USB-C)", isOn: $model.gatherAlsoSwitchesToDP)
                    .font(.system(size: 11.5))
                    .onChange(of: model.gatherAlsoSwitchesToDP) { _, val in
                        DockSettings.shared.gatherAlsoSwitchesToDP = val
                    }

                Toggle("Bouton interrupteur KVM dans la barre de menus (⌘-glisser pour placer)", isOn: $model.showKVMStatusBarButton)
                    .font(.system(size: 11.5))
                    .onChange(of: model.showKVMStatusBarButton) { _, val in
                        DockSettings.shared.showKVMStatusBarButton = val
                    }

                Toggle("Bloquer la souris sur le MacBook quand l'écran externe est sur PC", isOn: $model.lockCursorWhenSwitched)
                    .font(.system(size: 11.5))
                    .onChange(of: model.lockCursorWhenSwitched) { _, val in
                        DockSettings.shared.lockCursorWhenSwitched = val
                    }

                Toggle("Détecter automatiquement le changement de source écran (DDC/CI)", isOn: $model.autoDetectMonitorInput)
                    .font(.system(size: 11.5))
                    .onChange(of: model.autoDetectMonitorInput) { _, val in
                        DockSettings.shared.autoDetectMonitorInput = val
                    }
            }
        }
    }
}

// MARK: - Native Display Resolution Picker Card (CoreGraphics HiDPI Modes)

private struct DisplayResolutionOption: Identifiable, Hashable {
    let width: Int
    let height: Int
    let isHiDPI: Bool
    var id: String { "\(width)x\(height)_\(isHiDPI ? "hidpi" : "std")" }
    var label: String { "\(width) × \(height)\(isHiDPI ? " (HiDPI)" : "")" }
}

private struct DisplayResolutionsCard: View {
    let screens: [NSScreen]
    let onChanged: () -> Void
    @State private var selectedByDisplay: [CGDirectDisplayID: String] = [:]

    var body: some View {
        BentoCard {
            VStack(alignment: .leading, spacing: 10) {
                Label("Résolutions des écrans (mise à l'échelle macOS)", systemImage: "aspectratio")
                    .font(.system(size: 12.5, weight: .semibold))

                ForEach(Array(screens.enumerated()), id: \.offset) { _, screen in
                    let dispID = WindowManagerEngine.screenDisplayID(screen)
                    let options = availableModes(for: dispID)
                    let currentKey = selectedByDisplay[dispID] ?? currentModeID(for: dispID)
                    let name = (screen.localizedName.localizedCaseInsensitiveContains("Retina") || screen.localizedName.localizedCaseInsensitiveContains("Built-in"))
                        ? "MacBook"
                        : screen.localizedName

                    HStack {
                        Text(name)
                            .font(.system(size: 12, weight: .medium))
                            .frame(width: 120, alignment: .leading)
                        Spacer()
                        Picker("", selection: Binding(
                            get: { currentKey },
                            set: { newID in
                                selectedByDisplay[dispID] = newID
                                applyMode(id: newID, to: dispID)
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                                    onChanged()
                                }
                            }
                        )) {
                            ForEach(options) { opt in
                                Text(opt.label).tag(opt.id)
                            }
                        }
                        .frame(width: 210)
                    }
                }
            }
        }
    }

    private func currentModeID(for displayID: CGDirectDisplayID) -> String {
        guard let mode = CGDisplayCopyDisplayMode(displayID) else { return "" }
        let isHiDPI = mode.pixelWidth > mode.width
        return "\(mode.width)x\(mode.height)_\(isHiDPI ? "hidpi" : "std")"
    }

    private func availableModes(for displayID: CGDirectDisplayID) -> [DisplayResolutionOption] {
        let opts = [kCGDisplayShowDuplicateLowResolutionModes as String: kCFBooleanTrue!] as CFDictionary
        guard let all = CGDisplayCopyAllDisplayModes(displayID, opts) as? [CGDisplayMode] else { return [] }
        var seen = Set<String>()
        var result: [DisplayResolutionOption] = []
        for m in all where m.isUsableForDesktopGUI() && m.width >= 1024 {
            let isHiDPI = m.pixelWidth > m.width
            let item = DisplayResolutionOption(width: m.width, height: m.height, isHiDPI: isHiDPI)
            if !seen.contains(item.id) {
                seen.insert(item.id)
                result.append(item)
            }
        }
        return result.sorted { a, b in
            if a.width != b.width { return a.width > b.width }
            if a.height != b.height { return a.height > b.height }
            return a.isHiDPI && !b.isHiDPI
        }
    }

    private func applyMode(id: String, to displayID: CGDirectDisplayID) {
        let opts = [kCGDisplayShowDuplicateLowResolutionModes as String: kCFBooleanTrue!] as CFDictionary
        guard let all = CGDisplayCopyAllDisplayModes(displayID, opts) as? [CGDisplayMode] else { return }
        guard let match = all.first(where: { m in
            let isHiDPI = m.pixelWidth > m.width
            return "\(m.width)x\(m.height)_\(isHiDPI ? "hidpi" : "std")" == id
        }) else { return }

        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let cfg = config else { return }
        CGConfigureDisplayWithDisplayMode(cfg, displayID, match, nil)
        CGCompleteDisplayConfiguration(cfg, .permanently)
    }
}

// MARK: - Native Apple Dock Quick Control Card

private struct NativeAppleDockCard: View {
    @State private var autohide: Bool = false
    @State private var orientation: String = "bottom"
    @State private var tileSize: Double = 48
    @State private var showRecents: Bool = false
    @State private var feedback: String?

    var body: some View {
        BentoCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Dock natif d'Apple (macOS)", systemImage: "apple.logo")
                        .font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    if let fb = feedback {
                        Text(fb)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(.green)
                    }
                    Button("Appliquer au Dock Apple") {
                        applyToAppleDock()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                HStack(spacing: 16) {
                    Toggle("Masquer automatiquement", isOn: $autohide)
                        .font(.system(size: 12))
                    Toggle("Afficher apps récentes", isOn: $showRecents)
                        .font(.system(size: 12))
                }

                HStack(spacing: 14) {
                    Text("Position :")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    Picker("", selection: $orientation) {
                        Text("Gauche").tag("left")
                        Text("Bas").tag("bottom")
                        Text("Droite").tag("right")
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 190)

                    Spacer()

                    Text("Taille : \(Int(tileSize))")
                        .font(.system(size: 11.5, design: .rounded))
                        .foregroundColor(.secondary)
                    Slider(value: $tileSize, in: 24...80, step: 2)
                        .frame(width: 120)
                }
            }
        }
        .onAppear { loadFromAppleDock() }
    }

    private func loadFromAppleDock() {
        let d = UserDefaults(suiteName: "com.apple.dock")
        autohide = d?.bool(forKey: "autohide") ?? false
        orientation = d?.string(forKey: "orientation") ?? "bottom"
        let ts = d?.double(forKey: "tilesize") ?? 48
        tileSize = (ts >= 24 && ts <= 80) ? ts : 48
        showRecents = d?.bool(forKey: "show-recents") ?? false
    }

    private func applyToAppleDock() {
        guard let d = UserDefaults(suiteName: "com.apple.dock") else { return }
        d.set(autohide, forKey: "autohide")
        d.set(orientation, forKey: "orientation")
        d.set(Int(tileSize), forKey: "tilesize")
        d.set(showRecents, forKey: "show-recents")
        d.synchronize()

        let task = Process()
        task.launchPath = "/usr/bin/killall"
        task.arguments = ["Dock"]
        try? task.run()

        feedback = "✓ Dock Apple mis à jour"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            feedback = nil
        }
    }
}

// MARK: - Main Bento Preferences View

struct SuperDockPreferencesView: View {
    @ObservedObject var model: SuperDockPrefsModel
    @State private var selectedTab: Int = 0
    @State private var showAdvancedSnap: Bool = false
    @Namespace private var tabNamespace

    private let tabs: [(title: String, symbol: String)] = [
        ("Dock", "dock.rectangle"),
        ("Écrans", "display.2"),
        ("Fenêtres", "rectangle.split.2x1"),
        ("Portail", "sparkles"),
        ("Système", "gearshape")
    ]

    var body: some View {
        VStack(spacing: 0) {
            // Sleek macOS Bento Header + 5 Animated Pill Tabs (zero scrolling needed)
            HStack(spacing: 10) {
                if let appIcon = NSApp.applicationIconImage {
                    Image(nsImage: appIcon)
                        .resizable()
                        .frame(width: 34, height: 34)
                        .shadow(color: Color.black.opacity(0.22), radius: 4, y: 2)
                }
                Text("SuperDock")
                    .font(.system(size: 15, weight: .bold))

                Spacer()

                HStack(spacing: 3) {
                    ForEach(Array(tabs.enumerated()), id: \.offset) { idx, tab in
                        let isSelected = (selectedTab == idx)
                        Button {
                            withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) {
                                selectedTab = idx
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: tab.symbol)
                                    .font(.system(size: 11, weight: .semibold))
                                Text(tab.title)
                                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                            }
                            .padding(.horizontal, 9.5)
                            .padding(.vertical, 6)
                            .background {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.accentColor)
                                        .matchedGeometryEffect(id: "activeTab", in: tabNamespace)
                                }
                            }
                            .foregroundColor(isSelected ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(.ultraThinMaterial)

            Divider()

            ScrollView {
                Group {
                    switch selectedTab {
                    case 0: dockBentoTab
                    case 1: displaysBentoTab
                    case 2: windowsBentoTab
                    case 3: portalBentoTab
                    default: systemBentoTab
                    }
                }
                .padding(15)
            }
        }
        .frame(width: 670, height: 540)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            model.reloadFromSettings()
        }
    }

    // MARK: - Tab 2: Écrans (Organiseur + Portail de bord + Résolutions)

    private var displaysBentoTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            if model.screens.count > 1 {
                DisplayArrangementBentoCard(screens: model.screens, edgePortalEnabled: $model.edgePortalEnabled) {
                    model.refreshPermissionsAndScreens()
                }
            } else {
                BentoCard {
                    Label("Branche un deuxième écran pour organiser leur disposition ici.", systemImage: "display.2")
                        .font(.system(size: 12.5))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            ExternalDisplayDDCCard(model: model)

            DisplayResolutionsCard(screens: model.screens) {
                model.refreshPermissionsAndScreens()
            }
        }
    }

    // MARK: - Tab 1: Dock (Interactive Screen Schema + Bento Cards)

    private var dockBentoTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Section 1: Interactive Screen Mockups
            HStack {
                Label("Tes écrans — clique un bord pour placer le Dock", systemImage: "display.2")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(.secondary)
                Spacer()
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(Array(model.screens.enumerated()), id: \.offset) { idx, screen in
                    InteractiveScreenCard(index: idx, screen: screen, allScreens: model.screens) {
                        model.refreshPermissionsAndScreens()
                    }
                }
            }
            .id(model.refreshTick)

            // Section 2: 3 Visual Visibility Cards
            HStack(spacing: 10) {
                visibilityCard(
                    title: "Toujours fixe",
                    subtitle: "Visible en permanence",
                    symbol: "pin.fill",
                    mode: .alwaysVisible
                )
                visibilityCard(
                    title: "Intelligent",
                    subtitle: "Se cache si recouvert",
                    symbol: "sparkles",
                    mode: .smartAutoHide
                )
                visibilityCard(
                    title: "Masquage auto",
                    subtitle: "Apparaît au survol",
                    symbol: "eye.slash",
                    mode: .autoHide
                )
            }

            // Section 3: Live Icon Size + Appearance Bento Row
            HStack(spacing: 12) {
                BentoCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("Taille des icônes", systemImage: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 12.5, weight: .semibold))
                            Spacer()
                            Text("\(Int(model.iconSize)) pt")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundColor(.accentColor)
                        }

                        // Live miniature Dock dots that scale with the slider
                        HStack(spacing: 8) {
                            let previewSz = max(14, min(32, CGFloat(model.iconSize) * 0.45))
                            ForEach([Color.blue, Color.orange, Color.purple], id: \.self) { col in
                                RoundedRectangle(cornerRadius: previewSz * 0.28, style: .continuous)
                                    .fill(col.gradient)
                                    .frame(width: previewSz, height: previewSz)
                            }
                            Spacer()
                        }
                        .frame(height: 34)
                        .animation(.spring(response: 0.25, dampingFraction: 0.78), value: model.iconSize)

                        Slider(value: $model.iconSize, in: 28...72, step: 2)
                            .onChange(of: model.iconSize) { _, val in
                                DockSettings.shared.iconSize = CGFloat(val)
                            }
                    }
                }

                BentoCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Style & Comportement", systemImage: "paintbrush")
                            .font(.system(size: 12.5, weight: .semibold))

                        Picker("", selection: $model.appearanceMode) {
                            Text("Auto").tag(DockAppearanceMode.system)
                            Text("Clair").tag(DockAppearanceMode.light)
                            Text("Sombre").tag(DockAppearanceMode.dark)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: model.appearanceMode) { _, val in
                            DockSettings.shared.appearanceMode = val
                        }

                        Toggle("Agrandissement au survol", isOn: $model.hoverMagnification)
                            .font(.system(size: 12))
                            .onChange(of: model.hoverMagnification) { _, val in
                                DockSettings.shared.hoverMagnification = val
                            }

                        Toggle("Barre de menus sur 2e écran", isOn: $model.showSecondaryMenuBar)
                            .font(.system(size: 12))
                            .onChange(of: model.showSecondaryMenuBar) { _, val in
                                DockSettings.shared.showSecondaryMenuBar = val
                            }

                        Toggle("Bloquer les fenêtres au bord du Dock", isOn: $model.reserveDockSpace)
                            .font(.system(size: 12))
                            .onChange(of: model.reserveDockSpace) { _, val in
                                DockSettings.shared.reserveDockSpaceForWindows = val
                            }
                    }
                }
            }

            // Native Apple Dock settings belong right here in the Dock tab
            NativeAppleDockCard()
        }
    }

    private func visibilityCard(title: String, subtitle: String, symbol: String, mode: DockVisibilityMode) -> some View {
        let selected = (model.visibilityMode == mode)
        return Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.76)) {
                model.visibilityMode = mode
                DockSettings.shared.visibilityMode = mode
            }
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(selected ? .white : .accentColor)
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(selected ? .white : .primary)
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundColor(selected ? .white.opacity(0.85) : .secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(11)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? Color.accentColor : Color(nsColor: .controlBackgroundColor).opacity(0.68))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(selected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tab 2: Fenêtres (Visual Bento Grid + Linked Resize)

    private var windowsBentoTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Top 2 Hero Bento Cards: Linked Resize & Mini-Rectangle Master
            HStack(spacing: 12) {
                BentoCard {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "arrow.left.and.right.square.fill")
                                .font(.system(size: 16))
                                .foregroundColor(.accentColor)
                            Text("Redimensionnement couplé")
                                .font(.system(size: 13, weight: .semibold))
                            Spacer()
                            Toggle("", isOn: $model.windowSnapLinkedResize)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .labelsHidden()
                                .onChange(of: model.windowSnapLinkedResize) { _, val in
                                    DockSettings.shared.windowSnapLinkedResize = val
                                }
                        }
                        Text("Glisse le bord central entre 2 fenêtres collées pour les redimensionner ensemble. Haut/bas = 1 seule fenêtre.")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                BentoCard {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "keyboard")
                                .font(.system(size: 15))
                                .foregroundColor(.accentColor)
                            Text("Raccourcis Mini-Rectangle")
                                .font(.system(size: 13, weight: .semibold))
                            Spacer()
                            Toggle("", isOn: $model.windowSnapEnabled)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .labelsHidden()
                                .onChange(of: model.windowSnapEnabled) { _, val in
                                    DockSettings.shared.windowSnapEnabled = val
                                }
                        }
                        HStack(spacing: 8) {
                            Text("Marge : \(Int(model.windowSnapGap)) pt")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.secondary)
                                .frame(width: 72, alignment: .leading)
                            Slider(value: $model.windowSnapGap, in: 0...20, step: 2)
                                .disabled(!model.windowSnapEnabled)
                                .onChange(of: model.windowSnapGap) { _, val in
                                    DockSettings.shared.windowSnapGap = val
                                }
                        }
                    }
                }
            }

            // 4 Essential Visual Bento Tiles
            Label("Dispositions essentielles", systemImage: "square.grid.2x2")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(.secondary)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(WindowSnapAction.allCases.filter { $0.isEssential }) { action in
                    SnapBentoTile(action: action, isEnabled: model.windowSnapEnabled) {
                        model.refreshPermissionsAndScreens()
                    }
                }
            }
            .opacity(model.windowSnapEnabled ? 1.0 : 0.48)

            // Expandable Advanced Section
            BentoCard {
                DisclosureGroup(isExpanded: $showAdvancedSnap) {
                    VStack(alignment: .leading, spacing: 10) {
                        Divider().padding(.vertical, 4)
                        HStack(spacing: 16) {
                            Toggle("Alterner 1/2 → 2/3 → 1/3", isOn: $model.windowSnapCycleSizes)
                                .font(.system(size: 12))
                                .onChange(of: model.windowSnapCycleSizes) { _, val in
                                    DockSettings.shared.windowSnapCycleSizes = val
                                }
                            Toggle("Flash visuel", isOn: $model.windowSnapShowOverlay)
                                .font(.system(size: 12))
                                .onChange(of: model.windowSnapShowOverlay) { _, val in
                                    DockSettings.shared.windowSnapShowOverlay = val
                                }
                            Toggle("Respecter le Dock", isOn: $model.windowSnapRespectDock)
                                .font(.system(size: 12))
                                .onChange(of: model.windowSnapRespectDock) { _, val in
                                    DockSettings.shared.windowSnapRespectDock = val
                                }
                        }

                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                            ForEach(WindowSnapAction.allCases.filter { !$0.isEssential }) { action in
                                SnapBentoTile(action: action, isEnabled: model.windowSnapEnabled) {
                                    model.refreshPermissionsAndScreens()
                                }
                            }
                        }

                        HStack {
                            Spacer()
                            Button("Réinitialiser les raccourcis") {
                                DockSettings.shared.resetWindowSnapHotkeys()
                                model.refreshPermissionsAndScreens()
                            }
                            .controlSize(.small)
                        }
                    }
                    .padding(.top, 4)
                } label: {
                    HStack {
                        Image(systemName: "rectangle.split.3x1")
                            .foregroundColor(.accentColor)
                        Text("Dispositions avancées (Tiers, Quarts & Options)")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                }
            }
            .opacity(model.windowSnapEnabled ? 1.0 : 0.55)
        }
    }

    // MARK: - Tab 3: Portail (Aperçus, Téléportation & Permissions)

    private var portalBentoTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                BentoCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Aperçus au survol", systemImage: "macwindow.on.rectangle")
                            .font(.system(size: 13, weight: .semibold))

                        Toggle("Miniatures sur tous les écrans", isOn: $model.windowPreviewsEnabled)
                            .font(.system(size: 12))
                            .onChange(of: model.windowPreviewsEnabled) { _, val in
                                DockSettings.shared.windowPreviewsEnabled = val
                            }

                        Toggle("Ouvrir l'app sur l'écran du Dock cliqué", isOn: $model.openClickedAppOnDockScreen)
                            .font(.system(size: 12))
                            .onChange(of: model.openClickedAppOnDockScreen) { _, val in
                                DockSettings.shared.openClickedAppOnDockScreen = val
                            }
                    }
                }

                BentoCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("Portail curseur", systemImage: "cursorarrow.motionlines")
                                .font(.system(size: 13, weight: .semibold))
                            Spacer()
                            Button("Tester") {
                                CursorPortalController.shared.teleportCursorToNextScreen()
                            }
                            .controlSize(.small)
                        }

                        Toggle("Halo lumineux à l'arrivée", isOn: $model.cursorShowHalo)
                            .font(.system(size: 12))
                            .onChange(of: model.cursorShowHalo) { _, val in
                                DockSettings.shared.cursorTeleportShowHalo = val
                            }

                        Toggle("Suivre la fenêtre au clic / transfert", isOn: $model.cursorFollowsWindow)
                            .font(.system(size: 12))
                            .onChange(of: model.cursorFollowsWindow) { _, val in
                                DockSettings.shared.cursorFollowsWindowAction = val
                            }
                    }
                }
            }

            // Hotkeys Bento Card
            BentoCard {
                VStack(spacing: 10) {
                    HStack {
                        Toggle("Téléporter le curseur sur l'autre écran", isOn: $model.cursorTeleportEnabled)
                            .font(.system(size: 12.5, weight: .medium))
                            .onChange(of: model.cursorTeleportEnabled) { _, val in
                                DockSettings.shared.cursorTeleportEnabled = val
                            }
                        Spacer()
                        HotkeyRecorderRepresentable(combo: $model.cursorTeleportHotkey, isEnabled: model.cursorTeleportEnabled) { combo in
                            DockSettings.shared.cursorTeleportHotkey = combo
                        }
                        .frame(width: 150, height: 24)
                    }

                    Divider()

                    HStack {
                        Toggle("Envoyer la fenêtre active sur l'autre écran", isOn: $model.moveWindowHotkeyEnabled)
                            .font(.system(size: 12.5, weight: .medium))
                            .onChange(of: model.moveWindowHotkeyEnabled) { _, val in
                                DockSettings.shared.moveWindowHotkeyEnabled = val
                            }
                        Spacer()
                        HotkeyRecorderRepresentable(combo: $model.moveWindowHotkey, isEnabled: model.moveWindowHotkeyEnabled) { combo in
                            DockSettings.shared.moveWindowHotkey = combo
                        }
                        .frame(width: 150, height: 24)
                    }
                }
            }

            // Permissions Bento Bar
            BentoCard {
                HStack(spacing: 12) {
                    permissionPill(
                        title: "Enregistrement d'écran",
                        granted: model.hasScreenRecording,
                        action: { SuperDockPermissions.requestScreenRecording() }
                    )
                    Divider().frame(height: 24)
                    permissionPill(
                        title: "Accessibilité",
                        granted: model.hasAccessibility,
                        action: { SuperDockPermissions.requestAccessibility() }
                    )
                }
            }
        }
    }

    private func permissionPill(title: String, granted: Bool, action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundColor(granted ? .green : .orange)
            Text(title)
                .font(.system(size: 12, weight: .medium))
            Spacer()
            if !granted {
                Button("Autoriser…", action: action)
                    .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Tab 4: Système

    private var systemBentoTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            BentoCard {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Intégration macOS", systemImage: "macbook.and.visionpro")
                        .font(.system(size: 13, weight: .semibold))

                    Toggle("Masquer automatiquement le Dock natif d'Apple", isOn: $model.hideNativeDock)
                        .font(.system(size: 12.5))
                        .onChange(of: model.hideNativeDock) { _, val in
                            DockSettings.shared.setNativeDockAutohide(val)
                        }

                    Toggle("Garder le Dock natif d'Apple sur l'écran principal", isOn: $model.skipPrimaryDisplay)
                        .font(.system(size: 12.5))
                        .onChange(of: model.skipPrimaryDisplay) { _, val in
                            DockSettings.shared.skipPrimaryDisplay = val
                        }

                    Toggle("Afficher les apps ouvertes non épinglées", isOn: $model.showRunningUnpinned)
                        .font(.system(size: 12.5))
                        .onChange(of: model.showRunningUnpinned) { _, val in
                            DockSettings.shared.showRunningUnpinned = val
                        }

                    Toggle("Ouvrir SuperDock au démarrage du Mac", isOn: $model.launchAtLogin)
                        .font(.system(size: 12.5))
                        .onChange(of: model.launchAtLogin) { _, val in
                            DockSettings.shared.launchAtLogin = val
                        }
                }
            }

            BentoCard {
                HStack(spacing: 10) {
                    Button {
                        DockModelReader.shared.reloadPlistCache(clearIcons: true)
                        MultiScreenController.shared.refreshAll(forceLayout: true)
                    } label: {
                        Label("Synchroniser les icônes", systemImage: "arrow.clockwise")
                    }

                    Button {
                        DockSettings.shared.supportPromptDismissed = true
                        NSWorkspace.shared.open(L10n.buyMeACoffeeURL)
                    } label: {
                        Label("Offrir un café ☕", systemImage: "cup.and.saucer.fill")
                    }
                    .tint(.orange)

                    Spacer()

                    Button(role: .destructive) {
                        NSApp.terminate(nil)
                    } label: {
                        Label("Quitter SuperDock", systemImage: "power")
                    }
                }
            }
        }
    }
}

// MARK: - Preferences Window Controller (Clean SwiftUI Host)

final class PreferencesWindowController: NSObject, NSWindowDelegate {
    static let shared = PreferencesWindowController()

    private var window: NSWindow?
    private let model = SuperDockPrefsModel()

    private override init() {
        super.init()
    }

    var isWindowVisible: Bool {
        window?.isVisible ?? false
    }

    func showWindow() {
        if window == nil {
            let hosting = NSHostingController(rootView: SuperDockPreferencesView(model: model))
            let win = NSWindow(contentViewController: hosting)
            win.title = "Préférences SuperDock"
            win.styleMask = [.titled, .closable, .miniaturizable]
            win.isReleasedWhenClosed = false
            win.titlebarAppearsTransparent = true
            win.center()
            win.delegate = self
            window = win
        }
        model.reloadFromSettings()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func refreshIfVisible() {
        guard isWindowVisible else { return }
        model.reloadFromSettings()
    }
}
