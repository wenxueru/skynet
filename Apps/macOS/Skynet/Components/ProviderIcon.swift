import SkynetCore
import SwiftUI

struct ProviderIcon: View {
    let providerID: ProviderID
    let isRunning: Bool

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            icon
            .resizable()
            .renderingMode(assetName == nil ? .template : .original)
            .scaledToFit()
            .frame(width: 18, height: 18)
            .foregroundStyle(.secondary)

            if isRunning {
                Circle()
                    .fill(.orange)
                    .stroke(.background, lineWidth: 1)
                    .frame(width: 6, height: 6)
                    .offset(x: 1, y: 1)
            }
        }
        .frame(width: 20, height: 20)
        .accessibilityHidden(true)
    }

    private var assetName: String? {
        switch providerID {
        case .codex: "ProviderCodex"
        case .claudeCode: "ProviderClaude"
        case .antigravity: "ProviderAntigravity"
        default: nil
        }
    }

    private var icon: Image {
        if let assetName { return Image(assetName) }
        return Image(systemName: "terminal")
    }
}
