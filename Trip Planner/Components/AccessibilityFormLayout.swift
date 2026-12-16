import SwiftUI
import UIKit

/// Label on the leading edge, value on the trailing edge.
/// Accessibility Dynamic Type stacks them so the label keeps a full row
/// and the value is not squeezed into a mid-word wrap.
struct AccessibleLabelValueRow<Value: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var title: String
    var systemImage: String? = nil
    var iconColor: Color? = nil
    /// `nil` uses `Spacer()`. Date rows pass `AppSpacing.xs` to match the previous row.
    var spacerMinLength: CGFloat? = nil
    var keepsValueOnOneLine: Bool = false
    @ViewBuilder var value: () -> Value

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                accessibilityTitle
                value()
                    .modifier(OneLineValue(enabled: keepsValueOnOneLine))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        } else {
            HStack {
                standardTitle
                if let spacerMinLength {
                    Spacer(minLength: spacerMinLength)
                } else {
                    Spacer()
                }
                value()
            }
        }
    }

    @ViewBuilder
    private var standardTitle: some View {
        if let systemImage {
            if let iconColor {
                Label(title, appIcon: systemImage, color: iconColor)
            } else {
                Label(title, appIcon: systemImage)
            }
        } else {
            Text(title)
        }
    }

    private var accessibilityTitle: some View {
        HStack(alignment: .center, spacing: AppSpacing.xs) {
            if let systemImage {
                AppIcon(
                    systemName: systemImage,
                    size: AppLucide.fieldSize,
                    color: iconColor ?? AppColor.textStrong
                )
            }
            Text(title)
                .lineLimit(nil)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Trip name field. Single line at default sizes; wraps instead of truncating
/// when Dynamic Type is an accessibility size.
struct TripNameFieldRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Binding var name: String
    var showsIcon: Bool = true
    var iconColor: Color = .primary

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            HStack(alignment: .top, spacing: AppSpacing.xs) {
                if showsIcon {
                    AppIcon(lucide: "type", size: AppLucide.chromeSize, color: iconColor)
                }
                TextField("Trip name", text: $name, axis: .vertical)
                    .lineLimit(1...8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                clearButton
            }
            .fixedSize(horizontal: false, vertical: true)
        } else if showsIcon {
            Label {
                HStack {
                    TextField("Trip name", text: $name)
                    clearButton
                }
            } icon: {
                AppIcon(lucide: "type", size: AppLucide.chromeSize, color: iconColor)
            }
        } else {
            HStack {
                TextField("Trip name", text: $name)
                clearButton
            }
        }
    }

    @ViewBuilder
    private var clearButton: some View {
        if !name.isEmpty {
            Button {
                name = ""
            } label: {
                AppIcon(lucide: "circle-x", size: AppLucide.fieldSize, color: AppColor.textWeak)
            }
            .buttonStyle(.plain)
        }
    }
}

/// "Add cover photo" menu row. The leading icon and title stay in separate
/// layout slots at accessibility sizes so they cannot draw on top of each other.
struct AddCoverPhotoRowLabel: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var showsLeadingIcon: Bool = false
    var iconColor: Color = .primary

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            HStack(alignment: .center, spacing: AppSpacing.sm) {
                if showsLeadingIcon {
                    AppIcon(systemName: "image-plus", size: AppLucide.fieldSize, color: iconColor)
                }
                Text("Add cover photo")
                    .lineLimit(nil)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                AppIcon(lucide: "chevrons-up-down", size: AppLucide.fieldSize, color: AppColor.textWeak)
                    .layoutPriority(1)
            }
            .fixedSize(horizontal: false, vertical: true)
        } else if showsLeadingIcon {
            HStack {
                Label("Add cover photo", appIcon: "image-plus", color: iconColor)
                Spacer()
                AppIcon(lucide: "chevrons-up-down", size: AppLucide.fieldSize, color: AppColor.textWeak)
            }
        } else {
            HStack {
                Text("Add cover photo")
                Spacer()
                AppIcon(lucide: "chevrons-up-down", size: AppLucide.fieldSize, color: AppColor.textWeak)
            }
        }
    }
}

private struct OneLineValue: ViewModifier {
    var enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        } else {
            content
        }
    }
}

private struct AccessibilityNavigationTitleModifier: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let title: String

    func body(content: Content) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            content
                .navigationTitle("")
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Text(title)
                            .font(titleFont)
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
        } else {
            content.navigationTitle(title)
        }
    }

    private var titleFont: Font {
        Font(UIFontMetrics(forTextStyle: .headline).scaledFont(for: AppFont.uiFont(size: 17, weight: .semibold)))
    }
}

extension View {
    /// Inline title that wraps to two lines at accessibility Dynamic Type sizes.
    /// Default sizes keep the system navigation title.
    func appAccessibilityNavigationTitle(_ title: String) -> some View {
        modifier(AccessibilityNavigationTitleModifier(title: title))
    }
}
