import SwiftUI

/// Matches the system bottom-sheet drag indicator (`presentationDragIndicator`).
struct ResizeHandle: View {
    var body: some View {
        Capsule(style: .continuous)
            .fill(AppColor.boardChrome)
            .frame(width: 36, height: 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .background(AppColor.page)
            .contentShape(Rectangle())
    }
}

/// Colored sheet grabber that replaces the system drag indicator.
struct SheetAccentDragIndicator: View {
    var color: Color
    
    var body: some View {
        Capsule(style: .continuous)
            .fill(color)
            .frame(width: 36, height: 5)
            .padding(.top, 6)
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension View {
    /// Hides the system grabber and draws one in `color` (typically `EventAccent.background`).
    func sheetAccentDragIndicator(_ color: Color) -> some View {
        self
            .presentationDragIndicator(.hidden)
            .overlay(alignment: .top) {
                SheetAccentDragIndicator(color: color)
            }
    }
}
