import SwiftUI
import UIKit
import WidgetKit

private func dynamicStatusLine(for snapshot: WidgetTripSnapshot, now: Date) -> String {
    let calendar = Calendar.current
    switch snapshot.selection {
    case .unscheduled:
        return "Unscheduled"
    case .past:
        return "Ended"
    case .upcoming:
        guard let dayDate = snapshot.dayDate else { return "" }
        let days = max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: dayDate)).day ?? 0)
        if days == 0 { return "Today" }
        if days == 1 { return "Tomorrow" }
        return "in \(days) days"
    case .inProgress:
        let order = snapshot.resolvedDayNumber
        if let dayDate = snapshot.dayDate {
            if calendar.isDateInToday(dayDate) { return "Today" }
            if calendar.isDateInTomorrow(dayDate) { return "Tomorrow" }
        }
        return "Day \(order)"
    }
}

private func dynamicRichStatus(for snapshot: WidgetTripSnapshot, now: Date) -> String {
    let countdown = dynamicStatusLine(for: snapshot, now: now)
    let dayPart = "Day \(snapshot.resolvedDayNumber)"
    switch snapshot.selection {
    case .upcoming:
        return [dayPart, snapshot.dayLabel, countdown]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    case .inProgress:
        return [countdown == "Today" || countdown == "Tomorrow" ? countdown : nil, dayPart, snapshot.dayLabel]
            .compactMap { $0 }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    case .unscheduled:
        return [dayPart, countdown].filter { !$0.isEmpty }.joined(separator: " · ")
    case .past:
        return [snapshot.dayLabel, countdown].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

private func visibleItems(for snapshot: WidgetTripSnapshot, now: Date) -> [WidgetTripItem] {
    guard let dayDate = snapshot.dayDate else { return snapshot.items }
    let calendar = Calendar.current
    if !calendar.isDate(calendar.startOfDay(for: now), inSameDayAs: calendar.startOfDay(for: dayDate)) {
        return snapshot.items
    }
    let minutesNow = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
    let filtered = snapshot.items.filter { item in
        guard let mins = item.startMinutes else { return true }
        return mins >= minutesNow
    }
    return filtered.isEmpty ? snapshot.items : filtered
}

private func columnDayLabel(dayNumber: Int?, dayLabel: String) -> String {
    let trimmed = dayLabel.trimmingCharacters(in: .whitespacesAndNewlines)
    if let dayNumber, !trimmed.isEmpty {
        if trimmed.localizedCaseInsensitiveContains("day") { return trimmed }
        return "Day \(dayNumber) · \(trimmed)"
    }
    if !trimmed.isEmpty { return trimmed }
    if let dayNumber { return "Day \(dayNumber)" }
    return ""
}

/// Shared type / spacing so small, medium, and large feel like one widget.
private enum WidgetFamilyLayout {
    static let rowCorner: CGFloat = 10
    static let rowTimeSize: CGFloat = 11
    static let dayLabelSize: CGFloat = 11
    static let moreSize: CGFloat = 11
    
    static func tripNameSize(for family: WidgetFamily) -> CGFloat {
        switch family {
        // 13pt keeps two-line wrap readable without crowding the 11pt date span.
        case .systemSmall: return 13
        case .systemLarge: return 20
        default: return 16
        }
    }
    
    static func rowTitleSize(for family: WidgetFamily) -> CGFloat {
        switch family {
        case .systemSmall: return 12
        default: return 13
        }
    }
    
    static func rowHeight(for family: WidgetFamily) -> CGFloat {
        switch family {
        // Text-only small rows: 22pt pairs with 12pt titles.
        case .systemSmall: return 22
        case .systemMedium: return 28
        default: return 30
        }
    }
    
    static func rowSpacing(for family: WidgetFamily) -> CGFloat {
        switch family {
        case .systemSmall: return 3
        default: return 4
        }
    }
    
    static func maxRows(for family: WidgetFamily) -> Int {
        switch family {
        // Small ≈155–158pt with ~16pt margins → ~123–126pt usable.
        // Two-line 13pt title + 11pt date ≈48pt; outer gap 4pt; 3×22pt rows + 2×3pt gaps ≈72pt.
        // Total ≈124pt → 3 rows fit; ViewThatFits still falls back to 2 / 1.
        case .systemSmall: return 3
        case .systemMedium: return 2
        default: return 3
        }
    }
}

struct TripStacksWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TripStacksWidgetEntry
    
    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                switch family {
                case .systemSmall:
                    SmallTripWidget(snapshot: snapshot, now: entry.date)
                case .systemLarge:
                    LargeTripWidget(snapshot: snapshot, coverData: entry.coverData, now: entry.date)
                default:
                    MediumTripWidget(snapshot: snapshot, now: entry.date)
                }
            } else {
                EmptyTripWidget(compact: family == .systemSmall)
            }
        }
        .foregroundStyle(AppColor.textStrong)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct EmptyTripWidget: View {
    var compact: Bool
    
    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 10) {
            Text("TripStacks")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppColor.accent)
            Text("Open TripStacks to see your trip")
                .font(.system(size: compact ? 15 : 17, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            RoundedRectangle(cornerRadius: WidgetFamilyLayout.rowCorner, style: .continuous)
                .fill(AppColor.boardFill)
                .frame(height: 28)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Header (shared)

private struct WidgetTripHeader: View {
    let snapshot: WidgetTripSnapshot
    let now: Date
    var nameSize: CGFloat
    /// When true, countdown sits on the trailing edge and the date subtitle is omitted
    /// (medium columns already show the date).
    var trailingCountdown: Bool
    /// Small widget wraps the trip name; medium/large stay single-line.
    var nameLineLimit: Int = 1
    /// When set, replaces the rich day/status subtitle (small widget uses trip date span).
    var subtitleOverride: String? = nil
    
    var body: some View {
        let countdown = dynamicStatusLine(for: snapshot, now: now)
        let subtitle = subtitleOverride ?? dynamicRichStatus(for: snapshot, now: now)
        
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(snapshot.tripName)
                    .font(.system(size: nameSize, weight: .semibold))
                    .lineLimit(nameLineLimit)
                    .lineSpacing(nameLineLimit > 1 ? 1 : 0)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: nameLineLimit > 1)
                Spacer(minLength: 0)
                if trailingCountdown, !countdown.isEmpty {
                    Text(countdown)
                        .font(.system(size: WidgetFamilyLayout.dayLabelSize, weight: .medium))
                        .foregroundStyle(AppColor.textWeak)
                        .lineLimit(1)
                }
            }
            if !trailingCountdown, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: WidgetFamilyLayout.dayLabelSize, weight: .medium))
                    .foregroundStyle(AppColor.textWeak)
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - Families

private struct SmallTripWidget: View {
    let snapshot: WidgetTripSnapshot
    let now: Date
    
    var body: some View {
        let deepLink: WidgetDeepLink = {
            if snapshot.items.isEmpty {
                return .planDay(trip: snapshot.tripID, day: snapshot.dayID)
            }
            return snapshot.dayID.map { WidgetDeepLink.day(trip: snapshot.tripID, day: $0) }
                ?? .trip(snapshot.tripID)
        }()
        let items = visibleItems(for: snapshot, now: now)
        let family = WidgetFamily.systemSmall
        let rowHeight = WidgetFamilyLayout.rowHeight(for: family)
        let spacing = WidgetFamilyLayout.rowSpacing(for: family)
        let rowTitleSize = WidgetFamilyLayout.rowTitleSize(for: family)
        let maxRows = WidgetFamilyLayout.maxRows(for: family)
        
        VStack(alignment: .leading, spacing: 4) {
            WidgetTripHeader(
                snapshot: snapshot,
                now: now,
                nameSize: WidgetFamilyLayout.tripNameSize(for: family),
                trailingCountdown: false,
                nameLineLimit: 2,
                subtitleOverride: snapshot.dateSpanText ?? ""
            )
            .layoutPriority(1)
            
            if items.isEmpty {
                WidgetEmptyDayLabel(text: snapshot.emptyDayPrompt, titleSize: rowTitleSize)
            } else {
                ViewThatFits(in: .vertical) {
                    WidgetActivityList(
                        items: Array(items.prefix(maxRows)),
                        tripID: snapshot.tripID,
                        dayID: snapshot.dayID,
                        rowHeight: rowHeight,
                        spacing: spacing,
                        titleSize: rowTitleSize,
                        usesLinks: false,
                        showsAccentBar: false,
                        showsIcon: false,
                        showsTime: false
                    )
                    WidgetActivityList(
                        items: Array(items.prefix(2)),
                        tripID: snapshot.tripID,
                        dayID: snapshot.dayID,
                        rowHeight: rowHeight,
                        spacing: spacing,
                        titleSize: rowTitleSize,
                        usesLinks: false,
                        showsAccentBar: false,
                        showsIcon: false,
                        showsTime: false
                    )
                    WidgetActivityList(
                        items: Array(items.prefix(1)),
                        tripID: snapshot.tripID,
                        dayID: snapshot.dayID,
                        rowHeight: rowHeight,
                        spacing: spacing,
                        titleSize: rowTitleSize,
                        usesLinks: false,
                        showsAccentBar: false,
                        showsIcon: false,
                        showsTime: false
                    )
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(deepLink.url)
    }
}

private struct MediumTripWidget: View {
    let snapshot: WidgetTripSnapshot
    let now: Date
    
    var body: some View {
        let currentItems = visibleItems(for: snapshot, now: now)
        let next = snapshot.nextDay
        let family = WidgetFamily.systemMedium
        let rowHeight = WidgetFamilyLayout.rowHeight(for: family)
        
        VStack(alignment: .leading, spacing: 8) {
            Link(destination: WidgetDeepLink.trip(snapshot.tripID).url) {
                WidgetTripHeader(
                    snapshot: snapshot,
                    now: now,
                    nameSize: WidgetFamilyLayout.tripNameSize(for: family),
                    trailingCountdown: true
                )
            }
            .layoutPriority(1)
            
            if let next {
                HStack(alignment: .top, spacing: 8) {
                    WidgetDayColumn(
                        tripID: snapshot.tripID,
                        dayID: snapshot.dayID,
                        label: columnDayLabel(dayNumber: snapshot.dayNumber, dayLabel: snapshot.dayLabel),
                        items: currentItems,
                        totalCount: currentItems.count,
                        emptyPrompt: snapshot.emptyDayPrompt,
                        rowHeight: rowHeight
                    )
                    Rectangle()
                        .fill(AppColor.boardChrome)
                        .frame(width: 1)
                        .padding(.vertical, 2)
                    WidgetDayColumn(
                        tripID: snapshot.tripID,
                        dayID: next.id,
                        label: next.label,
                        items: next.resolvedItems,
                        totalCount: max(next.itemCount, next.resolvedItems.count),
                        emptyPrompt: "Nothing planned",
                        rowHeight: rowHeight
                    )
                }
            } else {
                WidgetDayColumn(
                    tripID: snapshot.tripID,
                    dayID: snapshot.dayID,
                    label: columnDayLabel(dayNumber: snapshot.dayNumber, dayLabel: snapshot.dayLabel),
                    items: currentItems,
                    totalCount: currentItems.count,
                    emptyPrompt: snapshot.emptyDayPrompt,
                    rowHeight: rowHeight
                )
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(WidgetDeepLink.trip(snapshot.tripID).url)
    }
}

private struct LargeTripWidget: View {
    let snapshot: WidgetTripSnapshot
    let coverData: Data?
    let now: Date
    
    var body: some View {
        let items = visibleItems(for: snapshot, now: now)
        let next = snapshot.nextDay
        let family = WidgetFamily.systemLarge
        let rowHeight = WidgetFamilyLayout.rowHeight(for: family)
        let spacing = WidgetFamilyLayout.rowSpacing(for: family)
        let maxRows = WidgetFamilyLayout.maxRows(for: family)
        
        VStack(alignment: .leading, spacing: 8) {
            hero
                .layoutPriority(1)
            
            if items.isEmpty {
                WidgetEmptyDayLabel(text: snapshot.emptyDayPrompt)
            } else {
                ViewThatFits(in: .vertical) {
                    WidgetActivityList(
                        items: Array(items.prefix(maxRows)),
                        tripID: snapshot.tripID,
                        dayID: snapshot.dayID,
                        rowHeight: rowHeight,
                        spacing: spacing
                    )
                    WidgetActivityList(
                        items: Array(items.prefix(2)),
                        tripID: snapshot.tripID,
                        dayID: snapshot.dayID,
                        rowHeight: rowHeight,
                        spacing: spacing
                    )
                }
                WidgetMoreLabel(shown: min(items.count, maxRows), total: items.count)
            }
            
            if let next {
                VStack(alignment: .leading, spacing: 4) {
                    Text(next.label)
                        .font(.system(size: WidgetFamilyLayout.dayLabelSize, weight: .semibold))
                        .foregroundStyle(AppColor.textWeak)
                        .lineLimit(1)
                    if next.resolvedItems.isEmpty {
                        WidgetEmptyDayLabel(text: "Nothing planned")
                    } else {
                        ViewThatFits(in: .vertical) {
                            WidgetActivityList(
                                items: Array(next.resolvedItems.prefix(3)),
                                tripID: snapshot.tripID,
                                dayID: next.id,
                                rowHeight: WidgetFamilyLayout.rowHeight(for: .systemMedium),
                                spacing: spacing
                            )
                            WidgetActivityList(
                                items: Array(next.resolvedItems.prefix(2)),
                                tripID: snapshot.tripID,
                                dayID: next.id,
                                rowHeight: WidgetFamilyLayout.rowHeight(for: .systemMedium),
                                spacing: spacing
                            )
                        }
                        WidgetMoreLabel(
                            shown: min(next.resolvedItems.count, 3),
                            total: max(next.itemCount, next.resolvedItems.count)
                        )
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(
            (snapshot.dayID.map { WidgetDeepLink.day(trip: snapshot.tripID, day: $0) }
             ?? .trip(snapshot.tripID)).url
        )
    }
    
    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let coverData, let image = UIImage(data: coverData) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    LinearGradient(
                        colors: [Color(hex: snapshot.tintHex).opacity(0.55), AppColor.page],
                        startPoint: .topTrailing,
                        endPoint: .bottomLeading
                    )
                }
            }
            .overlay {
                LinearGradient(
                    colors: [.clear, AppColor.page.opacity(0.88)],
                    startPoint: .center,
                    endPoint: .bottom
                )
            }
            
            WidgetTripHeader(
                snapshot: snapshot,
                now: now,
                nameSize: WidgetFamilyLayout.tripNameSize(for: .systemLarge),
                trailingCountdown: false
            )
            .padding(14)
        }
        .frame(maxWidth: .infinity, minHeight: 108, maxHeight: 108)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - Shared rows

private struct WidgetDayColumn: View {
    let tripID: UUID
    let dayID: UUID?
    let label: String
    let items: [WidgetTripItem]
    let totalCount: Int
    let emptyPrompt: String
    var rowHeight: CGFloat
    var maxRows: Int = 2
    
    var body: some View {
        let shown = Array(items.prefix(maxRows))
        let dayURL = (dayID.map { WidgetDeepLink.day(trip: tripID, day: $0) } ?? .trip(tripID)).url
        VStack(alignment: .leading, spacing: 4) {
            if !label.isEmpty {
                Link(destination: dayURL) {
                    Text(label)
                        .font(.system(size: WidgetFamilyLayout.dayLabelSize, weight: .semibold))
                        .foregroundStyle(AppColor.textWeak)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if shown.isEmpty {
                Link(destination: dayURL) {
                    WidgetEmptyDayLabel(text: emptyPrompt)
                }
            } else {
                WidgetActivityList(
                    items: shown,
                    tripID: tripID,
                    dayID: dayID,
                    rowHeight: rowHeight,
                    spacing: WidgetFamilyLayout.rowSpacing(for: .systemMedium)
                )
                WidgetMoreLabel(shown: shown.count, total: max(totalCount, items.count))
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

private struct WidgetActivityList: View {
    let items: [WidgetTripItem]
    let tripID: UUID
    let dayID: UUID?
    var rowHeight: CGFloat
    var spacing: CGFloat
    var titleSize: CGFloat = 13
    var usesLinks: Bool = true
    var showsAccentBar: Bool = true
    var showsIcon: Bool = true
    var showsTime: Bool = true
    
    var body: some View {
        VStack(spacing: spacing) {
            ForEach(items) { item in
                if usesLinks {
                    Link(destination: WidgetDeepLink.item(trip: tripID, item: item.id, day: dayID).url) {
                        WidgetActivityRow(
                            item: item,
                            titleSize: titleSize,
                            showsAccentBar: showsAccentBar,
                            showsIcon: showsIcon,
                            showsTime: showsTime
                        )
                        .frame(maxWidth: .infinity, minHeight: rowHeight, maxHeight: rowHeight)
                    }
                } else {
                    WidgetActivityRow(
                        item: item,
                        titleSize: titleSize,
                        showsAccentBar: showsAccentBar,
                        showsIcon: showsIcon,
                        showsTime: showsTime
                    )
                    .frame(maxWidth: .infinity, minHeight: rowHeight, maxHeight: rowHeight)
                }
            }
        }
    }
}

private struct WidgetActivityRow: View {
    let item: WidgetTripItem
    var titleSize: CGFloat = 13
    var showsAccentBar: Bool = true
    var showsIcon: Bool = true
    var showsTime: Bool = true
    
    var body: some View {
        HStack(spacing: 8) {
            if showsAccentBar {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(accentColor)
                    .frame(width: 3, height: 16)
            }
            if showsIcon {
                WidgetCategoryIcon(item: item, size: 16)
            }
            Text(item.title)
                .font(.system(size: titleSize, weight: .semibold))
                .foregroundStyle(AppColor.textStrong)
                .lineLimit(1)
            Spacer(minLength: 0)
            if showsTime, let time = item.startTime, !time.isEmpty {
                Text(time)
                    .font(.system(size: WidgetFamilyLayout.rowTimeSize, weight: .medium))
                    .foregroundStyle(AppColor.textWeak)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(
            AppColor.boardFill,
            in: RoundedRectangle(cornerRadius: WidgetFamilyLayout.rowCorner, style: .continuous)
        )
    }
    
    private var accentColor: Color {
        item.accentHex.map(Color.init(hex:)) ?? AppColor.accent
    }
}

private struct WidgetCategoryIcon: View {
    let item: WidgetTripItem
    var size: CGFloat
    
    var body: some View {
        if let data = item.iconPNG, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
        } else {
            let background = item.accentHex.map(Color.init(hex:)) ?? AppColor.accent
            let foreground = item.accentForegroundHex.map(Color.init(hex:)) ?? AppColor.page
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(background)
                Image(systemName: fallbackSystemImage)
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(foreground)
            }
            .frame(width: size, height: size)
        }
    }
    
    private var fallbackSystemImage: String {
        let raw = item.resolvedIcon
        if raw.contains(".") { return raw }
        switch raw.lowercased() {
        case "utensils", "fork.knife": return "fork.knife"
        case "camera": return "camera"
        case "plane", "airplane": return "airplane"
        case "bed-double", "bed.double", "bed.double.fill": return "bed.double.fill"
        case "footprints": return "figure.walk"
        case "leaf": return "leaf.fill"
        case "list-checks": return "checklist"
        case "pin": return "mappin"
        case "coffee": return "cup.and.saucer.fill"
        default: return item.kind.systemImage
        }
    }
}

private struct WidgetMoreLabel: View {
    let shown: Int
    let total: Int
    
    @ViewBuilder
    var body: some View {
        if total > shown {
            Text("+\(total - shown) more")
                .font(.system(size: WidgetFamilyLayout.moreSize, weight: .medium))
                .foregroundStyle(AppColor.textWeak)
                .lineLimit(1)
        }
    }
}

private struct WidgetEmptyDayLabel: View {
    let text: String
    var titleSize: CGFloat = 13
    
    var body: some View {
        Text(text)
            .font(.system(size: titleSize, weight: .medium))
            .foregroundStyle(AppColor.textWeak)
            .lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
