import SwiftUI

struct MenuRowButtonStyle: ButtonStyle {
    var isPresented = false
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                Color.primary.opacity(configuration.isPressed || isPresented ? 0.10 : isHovered ? 0.06 : 0),
                in: RoundedRectangle(cornerRadius: 7)
            )
            .onHover { isHovered = $0 }
    }
}
