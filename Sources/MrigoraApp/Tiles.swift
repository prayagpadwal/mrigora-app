import SwiftUI

extension View {
    /// For a tile that stands for a folder or a list (a shelf, a download
    /// source, a clean-up card): one click selects it, a double-click opens
    /// it, like a folder in Finder. Only real buttons with a label act on one click.
    func opensOnDoubleClick(isSelected: Bool, cornerRadius: CGFloat = 14,
                            select: @escaping () -> Void, open: @escaping () -> Void) -> some View {
        overlay {
            RoundedRectangle(cornerRadius: cornerRadius)
                .strokeBorder(Color.accentColor, lineWidth: isSelected ? 2.5 : 0)
        }
        .contentShape(.rect(cornerRadius: cornerRadius))
        .onClicks(single: select, double: open)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Open", open)
    }
}
