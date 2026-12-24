import FerahCore
import SwiftUI

extension EnvironmentValues {
    /// Panoda disk halkası solda sürekli durduğu için ekranlar kendi disk özetini göstermez.
    @Entry var isDashboard = false
}

struct DashboardView: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            DiskSidebar(model: model)
                .frame(width: 290)
                .zIndex(1)
            Divider()
            ScreenContent(model: model)
                .environment(\.isDashboard, true)
                .background(.background)
        }
        .ignoresSafeArea()
        .frame(minWidth: 760, maxWidth: .infinity, minHeight: 560, maxHeight: .infinity)
        .keepsFresh(model)
    }
}
