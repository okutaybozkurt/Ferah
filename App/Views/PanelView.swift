import AppKit
import FerahCore
import SwiftUI

struct PanelView: View {
    let model: AppModel

    var body: some View {
        ScreenContent(model: model)
            .frame(width: 400, height: 600)
            .keepsFresh(model)
    }
}

extension View {
    /// Ekran öne her geldiğinde sayılar yenilenir.
    func keepsFresh(_ model: AppModel) -> some View {
        task { await model.panelOpened() }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
                Task { await model.panelOpened() }
            }
    }
}

/// Menü çubuğu paneli ile panonun ortak içeriği.
struct ScreenContent: View {
    let model: AppModel

    var body: some View {
        Group {
            switch model.screen {
            case .list: ListScreen(model: model)
            case .confirm: ConfirmScreen(model: model)
            case .cleaning(let done, let total, let name):
                BusyScreen(title: String(localized: "Cleaning \(name)"), detail: total > 1 ? "\(done + 1) / \(total)" : nil)
            case .measuring:
                BusyScreen(title: String(localized: "Measuring the space you gained"), detail: String(localized: "This takes a few seconds"))
            case .result(let result): ResultScreen(model: model, result: result)
            case .settings: SettingsScreen(model: model)
            case .history: HistoryScreen(model: model)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct BusyScreen: View {
    let title: String
    let detail: String?

    var body: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.large)
            Text(title).font(.headline)
            if let detail { Text(detail).foregroundStyle(.secondary).monospacedDigit() }
        }
        .multilineTextAlignment(.center)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Alt ekranların ortak iskeleti: başlık, kayan içerik, altta sabit düğmeler.
struct Page<Header: View, Content: View, Footer: View>: View {
    @ViewBuilder let header: Header
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer

    var body: some View {
        VStack(spacing: 0) {
            header
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            Divider()
            ScrollView {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            Divider()
            footer.padding(.horizontal, 16).padding(.vertical, 12)
        }
    }
}

struct Notice: View {
    let text: LocalizedStringKey
    let symbol: String
    var tint: Color = .orange

    var body: some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(tint)
        }
        .font(.callout)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.12), in: .rect(cornerRadius: 8))
    }
}
