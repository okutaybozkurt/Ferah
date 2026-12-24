import AppKit
import FerahCore
import SwiftUI

struct SettingsScreen: View {
    let model: AppModel

    var body: some View {
        @Bindable var alerts = model.alerts
        @Bindable var model = model
        Page {
            Text("Settings").font(.title2.weight(.semibold))
        } content: {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    SwitchRow(title: "Notify me when space runs low", isOn: $alerts.settings.isEnabled)
                    Group {
                        LimitRow(title: "When free space is below", value: $alerts.settings.freeBelowGB, range: 5...400, step: 5)
                        LimitRow(title: "And at least this much can be cleaned", value: $alerts.settings.cleanableAtLeastGB, range: 1...100, step: 1)
                    }
                    .disabled(!alerts.settings.isEnabled)
                    Text("You'll be notified at most once a week. Nothing is ever deleted automatically.")
                        .font(.callout).foregroundStyle(.secondary)
                    if alerts.isDenied, alerts.settings.isEnabled {
                        Notice(text: "Notifications are turned off for Ferah, so it can't alert you.", symbol: "bell.slash")
                        Button("Open Notification Settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                        }
                    } else if alerts.settings.isEnabled {
                        Button("Send a Test Notification") {
                            Task { await alerts.send(
                                free: model.disk?.free ?? 0, cleanable: model.cleanable, suggested: model.suggestion.bytes
                            ) }
                        }
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    SwitchRow(title: "Show in menu bar", isOn: $model.showsMenuBarIcon)
                    Text("When this is off, open Ferah from the Dock. It keeps running after you close the window and tells you when space runs low.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    SwitchRow(
                        title: "Open at login",
                        isOn: Binding { model.login.isEnabled } set: { model.login.set($0) }
                    )
                    if model.login.needsApproval {
                        Notice(text: "Allow Ferah in System Settings > General > Login Items.", symbol: "person.badge.key")
                    }
                    if model.login.failed {
                        Notice(text: "Couldn't change this setting. Is Ferah in your Applications folder?", symbol: "exclamationmark.triangle")
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?")")
                        Spacer()
                        Link("See the latest version", destination: URL(string: "https://github.com/okutaybozkurt/Ferah/releases/latest")!)
                    }
                    Text("Ferah never goes online, so it can't tell you about new versions. The link opens in your browser.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        } footer: {
            HStack {
                Button("Quit Ferah") { NSApp.terminate(nil) }
                Spacer()
                Button("Done") { model.showList() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .onAppear { model.login.refresh() }
    }
}

private struct SwitchRow: View {
    let title: LocalizedStringKey
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) { Text(title).frame(maxWidth: .infinity, alignment: .leading) }.toggleStyle(.switch)
    }
}

private struct LimitRow: View {
    let title: LocalizedStringKey
    @Binding var value: Int
    let range: ClosedRange<Int>
    let step: Int

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Stepper(value: $value, in: range, step: step) { Text(verbatim: "\(value) GB").monospacedDigit() }
        }
    }
}
