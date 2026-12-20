// AuditOptionsView.swift
// The options sheet for audit recording: quality choices, camera, retention and where files go.

import AppKit
import SwiftUI

/// A label on the left and a pill on the right that opens a menu of choices.
struct OptionMenu<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(value: Value, label: String)]
    var enabled = true
    @Environment(\.accent) private var accent

    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(Neon.rounded(13, .regular)).foregroundColor(Neon.text)
            Spacer(minLength: 8)
            Menu {
                ForEach(options.indices, id: \.self) { index in
                    Button(options[index].label) { selection = options[index].value }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(options.first { $0.value == selection }?.label ?? "")
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold))
                }
                .font(Neon.rounded(12, .semibold))
                .foregroundColor(accent)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(accent.opacity(0.10)))
                .overlay(Capsule().strokeBorder(accent.opacity(0.45), lineWidth: 1))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(!enabled)
        }
        .opacity(enabled ? 1 : 0.4)
    }
}

struct AuditOptions: View {
    @ObservedObject var vm: SettingsViewModel
    @Environment(\.accent) private var accent
    @Environment(\.muted) private var muted

    private var cameraOptions: [(value: String, label: String)] {
        [("", "Automatic (best built-in)")] + vm.cameras.map { ($0.id, $0.name) }
    }

    private var folderLabel: String { (vm.auditFolder.path as NSString).abbreviatingWithTildeInPath }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("AUDIT RECORDING")
                .font(Neon.rounded(10, .semibold)).tracking(3).foregroundColor(muted)

            // Video
            OptionRow(title: "Video", isOn: $vm.auditVideo)
            OptionMenu(title: "Quality", selection: $vm.auditVideoQuality,
                       options: VideoQuality.allCases.map { ($0, $0.title) }, enabled: vm.auditVideo)
            note(vm.videoNote, enabled: vm.auditVideo)

            Divider().overlay(accent.opacity(0.16))


            // Photos
            OptionRow(title: "Photo on each unlock attempt", isOn: $vm.auditSnapshots)
            OptionMenu(title: "Quality", selection: $vm.auditSnapshotQuality,
                       options: SnapshotQuality.allCases.map { ($0, $0.title) }, enabled: vm.auditSnapshots)
            note(vm.photoNote, enabled: vm.auditSnapshots)

            Divider().overlay(accent.opacity(0.16))

            OptionMenu(title: "Camera", selection: Binding(get: { vm.auditCameraID ?? "" },
                                                          set: { vm.auditCameraID = $0.isEmpty ? nil : $0 }),
                       options: cameraOptions)
            OptionMenu(title: "Keep recordings", selection: $vm.auditKeep,
                       options: KeepFor.allCases.map { ($0, $0.title) })

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Saved in").font(Neon.rounded(13, .regular)).foregroundColor(Neon.text)
                    Text(folderLabel)
                        .font(Neon.rounded(11, .regular)).foregroundColor(muted)
                        .lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 6)
                Button("Show") { vm.showRecordings() }.buttonStyle(PillButtonStyle())
                Button("Change…") { vm.chooseFolder() }.buttonStyle(PillButtonStyle())
            }
        }
        .padding(18)
        .frame(width: 372)
        .background(Color(nsColor: Neon.nsBg))
        .onAppear { vm.loadCameras() }
    }

    private func note(_ text: String, enabled: Bool) -> some View {
        Text(text)
            .font(Neon.rounded(11, .regular))
            .foregroundColor(muted)
            .opacity(enabled ? 1 : 0.4)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The same label-and-switch row used in the main window.
struct OptionRow: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            Text(title).font(Neon.rounded(13, .regular)).foregroundColor(Neon.text)
            Spacer()
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(AccentSwitchStyle())
        }
    }
}
