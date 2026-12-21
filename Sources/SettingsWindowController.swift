// SettingsWindowController.swift
// The one window: lock button, permissions, shortcut, launch on startup and the accent colour.

import AppKit
import SwiftUI

// MARK: – Settings Window Controller

/// Keeps the window from being dragged smaller than its content needs. The hosting view resets the
/// window's own minimum size whenever it lays out, so the limit is enforced here instead.
final class WindowMinimum: NSObject, NSWindowDelegate {
    var minSize = NSSize(width: 380, height: 560)

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        NSSize(width: max(frameSize.width, minSize.width), height: max(frameSize.height, minSize.height))
    }
}

final class SettingsWindowController: NSWindowController {

    let viewModel: SettingsViewModel
    let minimum = WindowMinimum()

    convenience init() {
        let vm = SettingsViewModel()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 540),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Guardian"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = Neon.nsBg
        window.minSize = NSSize(width: 380, height: 480)
        window.isReleasedWhenClosed = false
        window.center()

        let contentView = SettingsView(vm: vm)
        let hosting = NSHostingView(rootView: contentView)
        hosting.sizingOptions = []          // the window, not the SwiftUI content, decides its size
        window.contentView = hosting

        self.init(window: window, viewModel: vm)
    }

    init(window: NSWindow, viewModel: SettingsViewModel) {
        self.viewModel = viewModel
        super.init(window: window)
        window.delegate = minimum
    }

    required init?(coder: NSCoder) { fatalError() }
}

// MARK: – Main Settings View

private struct SettingsView: View {
    @ObservedObject var vm: SettingsViewModel
    @State private var showPicker = ProcessInfo.processInfo.environment["GUARDIAN_PREVIEW"] == "picker"
    @State private var showAudit = ProcessInfo.processInfo.environment["GUARDIAN_PREVIEW"] == "audit"

    private var style: AccentStyle { AccentStyle(hue: vm.accentHue, saturation: vm.accentSaturation, brightness: vm.accentBrightness) }
    private var accent: Color { style.color }
    private var accent2: Color { style.companion }

    private var needsSetup: Bool { !vm.axGranted || !vm.imGranted }

    /// Locked looks the same colour family, just brighter, so the whole UI follows the accent.
    private var tint: Color { accent }

    /// The height the content really needs at the current width, measured from a hidden copy of the layout.
    /// The window never goes below this, so nothing can be squeezed, clipped or cut with an ellipsis.
    @State private var measuredHeight: CGFloat = 0

    private var stateWord: String {
        if vm.isLocked { return "Locked" }
        return needsSetup ? "Setup needed" : "Unlocked"
    }

    private var stateDetail: String {
        if vm.isLocked { return "Press any key, then use Touch ID." }
        if !vm.axGranted && !vm.imGranted { return "Allow Accessibility and Input Monitoring to enable locking." }
        if !vm.axGranted { return "Allow Guardian in Accessibility to enable locking." }
        if !vm.imGranted { return "Allow Guardian in Input Monitoring to enable locking." }
        return "Click the lock, or use the shortcut."
    }

    var body: some View {
        ZStack {
            style.surface.ignoresSafeArea()
            RadialGradient(colors: [tint.opacity(0.14), .clear],
                           center: UnitPoint(x: 0.5, y: 0.34), startRadius: 0, endRadius: 340)
                .ignoresSafeArea()
            column(measuring: false)

            Button { showPicker.toggle() } label: { AccentDot(color: accent) }
                .buttonStyle(.plain)
                .help("Accent colour")
                .popover(isPresented: $showPicker, arrowEdge: .bottom) {
                    AccentPicker(hue: $vm.accentHue, saturation: $vm.accentSaturation, brightness: $vm.accentBrightness) {
                        vm.accentHue = AppSettings.defaultAccentHue
                        vm.accentSaturation = AppSettings.defaultAccentSaturation
                        vm.accentBrightness = AppSettings.defaultAccentBrightness
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.top, 32)
                .padding(.trailing, 20)
        }
        .environment(\.accent, accent)
        .environment(\.onAccent, style.onAccent)
        .environment(\.muted, style.muted)
        .animation(.easeInOut(duration: 0.25), value: vm.accentHue)
        .animation(.easeInOut(duration: 0.25), value: style)
        .frame(minWidth: 380)
        .background(
            column(measuring: true)
                .fixedSize(horizontal: false, vertical: true)
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .background(GeometryReader { proxy in
                    Color.clear.preference(key: ContentHeightKey.self, value: proxy.size.height)
                })
        )
        .onPreferenceChange(ContentHeightKey.self) { measuredHeight = $0 }
        .background(WindowFit(minHeight: measuredHeight > 0 ? measuredHeight : 560))
        .onAppear {
            vm.refresh(); vm.startMonitoring()
            if ProcessInfo.processInfo.environment["GUARDIAN_PREVIEW"] == "record" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { vm.beginRecording() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { vm.cancelRecording() }
            }
        }
        .onDisappear { vm.stopMonitoring() }
    }

    // MARK: Pieces

    private func column(measuring: Bool) -> some View {
        VStack(spacing: 0) {
            Text("GUARDIAN")
                .font(Neon.rounded(11, .semibold))
                .tracking(5)
                .foregroundColor(accent.opacity(0.9))
                .padding(.top, 38)

            Spacer(minLength: 8)

            Button { vm.toggleLock() } label: {
                LockMark(locked: vm.isLocked, tint: tint, tint2: accent2)
            }
            .buttonStyle(.plain)
            .disabled(needsSetup && !vm.isLocked)

            Text(stateWord)
                .font(.system(size: 30, weight: .light, design: .rounded))
                .foregroundColor(Neon.text)
                .padding(.top, 16)
            Text(stateDetail)
                .font(Neon.rounded(12, .regular))
                .foregroundColor(style.muted)
                .multilineTextAlignment(.center)
                .padding(.top, 4)

            Spacer(minLength: 8)

            VStack(spacing: 12) {
                if needsSetup { permissions }
                shortcut
                Divider().overlay(accent.opacity(0.16))
                OptionRow(title: "Launch on startup", isOn: $vm.launchAtLogin)
                Divider().overlay(accent.opacity(0.16))
                OptionRow(title: "Start minimized", isOn: $vm.startMinimized)
                Divider().overlay(accent.opacity(0.16))
                auditRow(measuring: measuring)
                if vm.loginNeedsApproval {
                    HStack(spacing: 8) {
                        Text("Approve Guardian in System Settings → General → Login Items.")
                            .font(Neon.rounded(11, .regular)).foregroundColor(style.muted)
                        Spacer(minLength: 4)
                        Button("Open") { vm.openLoginItems() }
                            .buttonStyle(PillButtonStyle())
                    }
                }
            }
            .padding(.horizontal, 28)

            footer
                .padding(.horizontal, 28)
                .padding(.top, 18)
                .padding(.bottom, 16)
        }
    }


    private var permissions: some View {
        VStack(spacing: 10) {
            PermissionRow(title: "Accessibility", granted: vm.axGranted) {
                Access.promptAccessibility()
                Access.openAccessibilityPane()
            }
            Divider().overlay(accent.opacity(0.16))
            PermissionRow(title: "Input Monitoring", granted: vm.imGranted) { vm.grantInputMonitoring() }
            Divider().overlay(accent.opacity(0.16))
        }
    }

    private func auditRow(measuring: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("Audit recording").font(Neon.rounded(13, .regular)).foregroundColor(Neon.text)
                Spacer(minLength: 6)
                if vm.auditEnabled {
                    Button("Options") { showAudit.toggle() }
                        .buttonStyle(PillButtonStyle())
                        .popover(isPresented: measuring ? .constant(false) : $showAudit, arrowEdge: .bottom) {
                            AuditOptions(vm: vm)
                                .environment(\.accent, accent)
                                .environment(\.onAccent, style.onAccent)
                                .environment(\.muted, style.muted)
                        }
                }
                Toggle("Audit recording", isOn: $vm.auditEnabled)
                    .labelsHidden()
                    .toggleStyle(AccentSwitchStyle())
            }
            Text(vm.auditEnabled ? vm.auditSummary : "Camera video and photos, saved on this Mac while locked")
                .font(Neon.rounded(11, .regular)).foregroundColor(style.muted)
                .fixedSize(horizontal: false, vertical: true)
            if vm.needsCamera && !vm.cameraGranted {
                PermissionRow(title: "Camera", granted: false) { vm.grantCamera() }
            }
        }
    }

    private var shortcut: some View {
        VStack(alignment: .leading, spacing: 6) {
            ShortcutRow(
                title: "Shortcut",
                current: vm.shortcutLabel,
                isRecording: vm.isRecording,
                staged: vm.stagedLabel,
                canSave: vm.stagedShortcut != nil,
                onStart: { vm.beginRecording() },
                onRecorded: { vm.record(Shortcut(keyCode: $0, modifiers: $1)) },
                onSave: { vm.saveShortcut() },
                onCancel: { vm.cancelRecording() }
            )
            if let message = vm.shortcutMessage {
                Text(message)
                    .font(Neon.rounded(11, .regular))
                    .foregroundColor(vm.shortcutMessageIsError ? Neon.red : style.muted)
            }
        }
    }

    private var allPermissionsGranted: Bool { !needsSetup && !(vm.needsCamera && !vm.cameraGranted) }

    private var footer: some View {
        HStack(alignment: .center) {
            HStack(spacing: 6) {
                Image(systemName: allPermissionsGranted ? "checkmark.circle" : "exclamationmark.circle")
                    .font(.system(size: 11))
                    .foregroundColor(accent)
                Text(allPermissionsGranted ? "Permission granted" : "Permission missing")
                    .font(Neon.rounded(11, .regular))
                    .foregroundColor(style.muted)
            }
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }
                .buttonStyle(.plain)
                .font(Neon.rounded(11, .medium))
                .foregroundColor(style.muted)
        }
    }
}

// MARK: – Window fitting

/// Keeps the window's minimum height equal to what the content needs, and grows the window
/// (keeping its top edge) if it is currently shorter, so the footer is never squeezed.
private struct ContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct WindowFit: NSViewRepresentable {
    var minHeight: CGFloat

    final class Coordinator {
        /// The height we last gave the window.
        var lastSet: CGFloat?
        /// The height the user dragged the window to. Nil means the window simply follows what the content needs.
        var userHeight: CGFloat?
        var animating = false
        /// Counts the animations we start, so an older one finishing cannot clear the flag of a newer one.
        var animation = 0
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { AttachNotifyingView() }

    /// Tells us when the view reaches its window. A static screen is only laid out once, before the window
    /// exists, so without this the minimum size would never be applied to it.
    final class AttachNotifyingView: NSView {
        var onAttach: (() -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { DispatchQueue.main.async { [weak self] in self?.onAttach?() } }
        }
    }

    func updateNSView(_ view: NSView, context: Context) {
        let coordinator = context.coordinator
        let apply: () -> Void = { [weak view] in
            guard let view, let window = view.window else { return }
            // The real layout starts below the title bar, so that strip counts towards the height it needs.
            let titleBar = max(0, window.frame.height - window.contentLayoutRect.height)
            let needed = minHeight + titleBar
            (window.delegate as? WindowMinimum)?.minSize = NSSize(width: 380, height: needed)
            // macOS reports a live resize while our own resize animation runs, so only a real drag is skipped.
            guard coordinator.animating || !window.inLiveResize else { return }

            let current = window.contentRect(forFrameRect: window.frame).height
            let firstTime = coordinator.lastSet == nil
            // Moved by the user since we last placed it? Then their height is the one to keep.
            if !coordinator.animating, let last = coordinator.lastSet, abs(current - last) >= 2 {
                coordinator.userHeight = current
            }
            // Each state gets exactly the height its content needs, unless the user chose a taller window.
            let target = max(needed, coordinator.userHeight ?? needed)
            coordinator.lastSet = target
            guard abs(target - current) >= 0.5 else { return }

            var frame = window.frame
            let delta = target - current
            frame.size.height += delta
            frame.origin.y -= delta
            guard !firstTime else { window.setFrame(frame, display: true); return }

            coordinator.animating = true
            coordinator.animation += 1
            let id = coordinator.animation
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.3
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                window.animator().setFrame(frame, display: true)
            }, completionHandler: {
                if coordinator.animation == id { coordinator.animating = false }
            })
        }
        (view as? AttachNotifyingView)?.onAttach = apply
        DispatchQueue.main.async(execute: apply)
    }
}

// MARK: – Rows

private struct PermissionRow: View {
    let title: String
    let granted: Bool
    let action: () -> Void
    @Environment(\.accent) private var accent
    @Environment(\.muted) private var muted

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 15))
                .foregroundColor(granted ? accent : Neon.red)
            Text(title).font(Neon.rounded(13, .regular)).foregroundColor(Neon.text)
            Spacer()
            if granted {
                Text("Granted").font(Neon.rounded(12, .regular)).foregroundColor(muted)
            } else {
                Button("Grant", action: action)
                    .buttonStyle(PillButtonStyle(prominent: true))
            }
        }
    }
}

private struct ShortcutRow: View {
    let title: String
    let current: String
    let isRecording: Bool
    let staged: String?
    let canSave: Bool
    let onStart: () -> Void
    let onRecorded: (UInt32, UInt32) -> Void
    let onSave: () -> Void
    let onCancel: () -> Void
    @Environment(\.accent) private var accent
    @Environment(\.muted) private var muted
    @State private var needsModifier = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(title).font(Neon.rounded(13, .regular)).foregroundColor(Neon.text)
                Spacer()
                if !isRecording {
                    KeyCaps(text: current)
                        .transition(.opacity)
                    Button("Change", action: onStart)
                        .buttonStyle(PillButtonStyle())
                        .transition(.opacity)
                }
            }
            .frame(height: 34)

            if isRecording {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        recorderBox
                        Button("Save", action: onSave)
                            .buttonStyle(PillButtonStyle(prominent: true))
                            .disabled(!canSave)
                        Button("Cancel", action: onCancel)
                            .buttonStyle(PillButtonStyle(tint: muted))
                    }
                    Text("Press the combination, then Save. Esc cancels.")
                        .font(Neon.rounded(11, .regular)).foregroundColor(muted)
                }
                .padding(.top, 10)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.easeInOut(duration: 0.3), value: isRecording)
    }

    /// The recorder is drawn here; an invisible view on top catches the key press.
    private var recorderBox: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(accent.opacity(0.12))
            RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(accent.opacity(0.55), lineWidth: 1)
            if needsModifier {
                Text("Use ⌘ ⌥ ⌃ or ⇧ too")
                    .font(Neon.rounded(13, .semibold)).foregroundColor(accent)
            } else if let staged {
                KeyCaps(text: staged)
            } else {
                Text("Press keys…")
                    .font(Neon.rounded(13, .semibold)).foregroundColor(accent)
            }
            KeyCatcher(onKeyRecorded: { code, mods in
                needsModifier = false
                onRecorded(code, mods)
            }, onInvalid: { needsModifier = true }, onCancel: onCancel)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 34)
    }
}

// MARK: – Key capture

/// An invisible view that takes keyboard focus while a shortcut is being recorded.
private struct KeyCatcher: NSViewRepresentable {
    var onKeyRecorded: (UInt32, UInt32) -> Void
    var onInvalid: () -> Void
    var onCancel: () -> Void

    func makeNSView(context: Context) -> KeyCatcherView { KeyCatcherView() }

    func updateNSView(_ view: KeyCatcherView, context: Context) {
        view.onKeyRecorded = onKeyRecorded
        view.onInvalid = onInvalid
        view.onCancel = onCancel
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
    }
}

final class KeyCatcherView: NSView {
    var onKeyRecorded: ((UInt32, UInt32) -> Void)?
    var onInvalid: (() -> Void)?
    var onCancel: (() -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) { handle(event) }

    /// ⌘ combinations arrive here first; take them while recording.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return false }
        handle(event)
        return true
    }

    private func handle(_ event: NSEvent) {
        if event.keyCode == 53 {            // Escape cancels
            onCancel?()
            return
        }
        let shortcut = Shortcut(keyCode: UInt32(event.keyCode), modifiers: Self.carbonMods(event.modifierFlags))
        guard shortcut.isUsable else {
            onInvalid?()
            return
        }
        onKeyRecorded?(shortcut.keyCode, shortcut.modifiers)
    }

    private static func carbonMods(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var mods: UInt32 = 0
        if flags.contains(.command) { mods |= Shortcut.Modifier.command }
        if flags.contains(.option)  { mods |= Shortcut.Modifier.option }
        if flags.contains(.control) { mods |= Shortcut.Modifier.control }
        if flags.contains(.shift)   { mods |= Shortcut.Modifier.shift }
        return mods
    }
}
