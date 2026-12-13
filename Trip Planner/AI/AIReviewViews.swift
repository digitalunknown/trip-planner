import MapKit
import SwiftUI
import UIKit

// MARK: - Result sections

enum AIResultSection: String, CaseIterable, Identifiable {
    case accommodations
    case restaurants
    case activities
    case flights
    case checklists
    case reminders
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .accommodations: return "Accommodations"
        case .restaurants: return "Restaurants"
        case .activities: return "Activities"
        case .flights: return "Flights"
        case .checklists: return "To-do lists"
        case .reminders: return "Reminders"
        case .other: return "Other"
        }
    }

    static func section(for item: PlanDayItem) -> AIResultSection {
        switch item.kind {
        case .flight: return .flights
        case .checklist: return .checklists
        case .reminder: return .reminders
        case .activity, .place:
            switch PlaceType.fromAICategory(item.category) {
            case .hotel: return .accommodations
            case .restaurant, .cafe, .bar: return .restaurants
            case .unspecified where item.kind == .place: return .other
            default: return .activities
            }
        }
    }

    static func grouped(_ items: [PlanDayItem]) -> [(section: AIResultSection, items: [PlanDayItem])] {
        allCases.map { section in
            (section, items.filter { Self.section(for: $0) == section })
        }
        .filter { !$0.1.isEmpty }
    }
}

extension PlanDayItem {
    var canSaveToPlaces: Bool {
        switch kind {
        case .activity, .place:
            return !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        default:
            return false
        }
    }

    /// Venue item that MapKit failed to resolve (no coords after refine).
    var isLocationUnresolved: Bool {
        switch kind {
        case .activity, .place:
            guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
            return latitude == nil || longitude == nil
        default:
            return false
        }
    }

    var aiResultSubtitle: String {
        let time = PlanDayTiming.timeText(start: startTime, end: endTime)
        let notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !time.isEmpty, !notes.isEmpty { return "\(time) · \(notes)" }
        if !time.isEmpty { return time }
        if !notes.isEmpty { return notes }
        if kind == .checklist {
            let checklist = checklistItemsText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !checklist.isEmpty { return checklist }
        }
        if kind == .flight {
            let from = flightFromCode.trimmingCharacters(in: .whitespacesAndNewlines)
            let to = flightToCode.trimmingCharacters(in: .whitespacesAndNewlines)
            let number = flightNumber.trimmingCharacters(in: .whitespacesAndNewlines)
            let route = [from.isEmpty ? nil : from, to.isEmpty ? nil : to]
                .compactMap { $0 }
                .joined(separator: " → ")
            let parts = [route.isEmpty ? nil : route, number.isEmpty ? nil : number].compactMap { $0 }
            if !parts.isEmpty { return parts.joined(separator: "  ") }
        }
        return location.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var canOpenInMaps: Bool {
        switch kind {
        case .activity, .place:
            return !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        default:
            return false
        }
    }
}

// MARK: - Shared reply + selection chrome

enum AIReplyCopy {
    static func planDay(intent: String, itemCount: Int, destination: String?) -> String {
        let place = destination?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let inPlace = place.isEmpty ? "" : " in \(place)"
        let n = max(itemCount, 1)
        switch intent {
        case "day_plan":
            return "Here’s a full day plan\(inPlace) with \(n) ideas."
        case "multi_day_plan":
            return "Here’s a multi-day plan\(inPlace) with \(n) suggestions."
        case "options_list":
            return "Here are \(n) options\(inPlace)."
        case "checklist":
            return "I put together a checklist for you."
        case "reminder":
            return "Here \(n == 1 ? "is a reminder" : "are \(n) reminders") you can add."
        case "flight":
            return "Here’s travel I found for your trip."
        default:
            return "Here are \(n) suggestions\(inPlace)."
        }
    }

    static func places(itemCount: Int, destinationHint: String?, items: [PlanDayItem] = []) -> String {
        let place = destinationHint?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let n = max(itemCount, 0)
        let mix = placesCategoryBlurb(for: items)
        let saveHint = n <= 1
            ? "Tap Save to Places to keep it, or Save All to add it to your library."
            : "Tap Save to Places on any you’d like to keep, or Save All to add them to your library."
        let countPhrase: String = {
            if n == 0 { return "a few places" }
            if n == 1 { return "1 highlight" }
            return "\(n) highlights"
        }()

        if place.isEmpty {
            let emptyMix = mix.isEmpty ? " that felt worth saving" : mix
            return "I put together \(countPhrase)\(emptyMix). \(saveHint)"
        }
        if n <= 1 {
            return "I found \(countPhrase) around \(place)\(mix). \(saveHint)"
        }
        return "I put together \(countPhrase) around \(place)\(mix). They’re a mix of local favorites and easy-to-revisit spots. \(saveHint)"
    }

    private static func placesCategoryBlurb(for items: [PlanDayItem]) -> String {
        let types = items.map { PlaceType.fromAICategory($0.category) }
            .map { $0 == .unspecified ? PlaceType.other : $0 }
        let unique = PlaceType.allCases.filter { type in
            type != .unspecified && types.contains(type)
        }
        guard !unique.isEmpty else { return "" }

        let labels = unique.prefix(3).map { type -> String in
            switch type {
            case .restaurant: return "restaurants"
            case .cafe: return "cafés"
            case .bar: return "bars"
            case .hotel: return "stays"
            case .attraction: return "attractions"
            case .museum: return "museums"
            case .park: return "parks"
            case .viewpoint: return "viewpoints"
            default: return type.title.lowercased()
            }
        }

        switch labels.count {
        case 1: return " — mostly \(labels[0])"
        case 2: return " — a mix of \(labels[0]) and \(labels[1])"
        default: return " — spanning \(labels[0]), \(labels[1]), and \(labels[2])"
        }
    }

    static func createTrip(trip: AITripDraft, itemCount: Int, assumedDatesNote: String? = nil) -> String {
        let summary = trip.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let base: String
        if !summary.isEmpty {
            base = summary
        } else {
            let destination = trip.destination.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = trip.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = destination.isEmpty ? (name.isEmpty ? "your trip" : name) : destination
            let n = itemCount
            if n == 0 {
                base = "I’ve drafted a trip to \(label)."
            } else {
                base = "I’ve drafted a trip to \(label) with \(n) starter ideas."
            }
        }
        guard let note = assumedDatesNote?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty else {
            return base
        }
        return "\(base) \(note)"
    }

    /// Drops Places-library coaching ("tap to save" / "Save All") so Plan Trip
    /// copy stays a trip overview.
    static func tripOverviewOnly(_ text: String) -> String {
        let parts = text
            .split(separator: ".", omittingEmptySubsequences: false)
            .map(String.init)
        let kept = parts.filter { part in
            let lower = part.lowercased()
            return !lower.contains("save to places")
                && !lower.contains("save all")
                && !lower.contains("tap to save")
                && !lower.contains("tap save")
        }
        let joined = kept.joined(separator: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if joined.hasSuffix("..") {
            return String(joined.dropLast())
        }
        return joined
    }

    /// Shown only when the proxy still reports that it assumed a holiday window.
    static func assumedHolidayDatesNote(start: String, end: String, holiday: String?) -> String {
        let range = assumedDateRange(start: start, end: end)
        let name = holiday?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let label = name.isEmpty ? "the holidays" : name
        return "I picked \(range) for \(label); change the dates anytime."
    }

    private static func assumedDateRange(start: String, end: String) -> String {
        guard let startDate = assumedISODate(start), let endDate = assumedISODate(end) else {
            return "\(start) to \(end)"
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        let sameDay = calendar.isDate(startDate, inSameDayAs: endDate)
        let sameYear = calendar.component(.year, from: startDate) == calendar.component(.year, from: endDate)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale.current
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.setLocalizedDateFormatFromTemplate(sameYear ? "MMMd" : "MMMdy")
        if sameDay {
            return formatter.string(from: startDate)
        }
        return "\(formatter.string(from: startDate)) to \(formatter.string(from: endDate))"
    }

    private static func assumedISODate(_ raw: String) -> Date? {
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyy-MM-dd"
        return df.date(from: String(raw.prefix(10)))
    }
}

struct AIResultReplyText: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.app(15, weight: .medium))
            .foregroundStyle(AppColor.textStrong)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
    }
}

/// Legacy alias used by older call sites.
typealias AIResultReplyCard = AIResultReplyText

enum AIResultPrimaryAction {
    case savePlace(isOn: Binding<Bool>)
    case include(isOn: Binding<Bool>)
}

struct AIResultActionCapsule: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var fill: Color { colorScheme == .dark ? Color(hex: 0x49494C) : Color(hex: 0xD1D1D6) }
    private var foreground: Color { AppColor.textStrong }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                AppIcon(systemName: systemImage, size: 24, color: foreground)
                Text(title)
                    .font(.app(15, weight: .semibold))
            }
            .foregroundStyle(foreground)
            .padding(.leading, 10)
            .padding(.trailing, 15)
            .padding(.vertical, 10)
            .background(Capsule(style: .continuous).fill(fill))
        }
        .buttonStyle(.plain)
    }
}

struct AIResultMapIconButton: View {
    let isLoading: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var fill: Color { colorScheme == .dark ? Color(hex: 0x49494C) : Color(hex: 0xD1D1D6) }
    private var foreground: Color { AppColor.textStrong }

    var body: some View {
        Button(action: action) {
            ZStack {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    AppIcon(systemName: "map", size: 24, color: foreground)
                }
            }
            .frame(width: 40, height: 40)
            .background(Capsule(style: .continuous).fill(fill))
        }
        .buttonStyle(.plain)
        .disabled(isLoading)
        .accessibilityLabel("Preview in Apple Maps")
    }
}

struct AIResultToolbarPill: View {
    let title: String
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.app(17, weight: .semibold))
                .foregroundStyle(AppColor.textStrong)
                .padding(.horizontal, 15)
                .padding(.vertical, 10)
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .tint(.primary)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.45)
    }
}

/// Shared Figma card: title → description → image → action row.
struct AIResultItemCard<Accessory: View>: View {
    let title: String
    let subtitle: String
    let photoData: Data?
    let primaryAction: AIResultPrimaryAction
    var showsMapButton: Bool = true
    var isMapLoading: Bool = false
    /// Reserves the image slot and shows a spinner while the cover loads.
    var showsPhotoPlaceholder: Bool = false
    /// MapKit could not verify this venue — show a visible warning.
    var showsUnverifiedLocation: Bool = false
    var onMapTap: (() -> Void)? = nil
    @ViewBuilder var accessory: () -> Accessory

    init(
        title: String,
        subtitle: String,
        photoData: Data?,
        primaryAction: AIResultPrimaryAction,
        showsMapButton: Bool = true,
        isMapLoading: Bool = false,
        showsPhotoPlaceholder: Bool = false,
        showsUnverifiedLocation: Bool = false,
        onMapTap: (() -> Void)? = nil,
        @ViewBuilder accessory: @escaping () -> Accessory
    ) {
        self.title = title
        self.subtitle = subtitle
        self.photoData = photoData
        self.primaryAction = primaryAction
        self.showsMapButton = showsMapButton
        self.isMapLoading = isMapLoading
        self.showsPhotoPlaceholder = showsPhotoPlaceholder
        self.showsUnverifiedLocation = showsUnverifiedLocation
        self.onMapTap = onMapTap
        self.accessory = accessory
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title.isEmpty ? "Untitled" : title)
                    .font(.app(17, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)

                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.app(15, weight: .medium))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if showsUnverifiedLocation {
                    Text("Unverified location")
                        .font(.app(13, weight: .medium))
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            accessory()

            if let photoData, let image = UIImage(data: photoData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: 184)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            } else if showsPhotoPlaceholder {
                ZStack {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                    ProgressView()
                        .controlSize(.regular)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 184)
                .accessibilityLabel("Loading photo")
            }

            HStack(alignment: .center, spacing: 10) {
                primaryActionButton
                Spacer(minLength: 0)
                if showsMapButton, let onMapTap {
                    AIResultMapIconButton(isLoading: isMapLoading, action: onMapTap)
                }
            }
        }
    }

    @ViewBuilder
    private var primaryActionButton: some View {
        switch primaryAction {
        case .savePlace(let isOn):
            AIResultActionCapsule(
                title: isOn.wrappedValue ? "Saved to Places" : "Save to Places",
                systemImage: isOn.wrappedValue ? "map-pin-check" : "map-pin-plus"
            ) {
                // One-way save — not a checkbox like trip Include.
                guard !isOn.wrappedValue else { return }
                isOn.wrappedValue = true
            }
        case .include(let isOn):
            AIResultActionCapsule(
                title: isOn.wrappedValue ? "Included" : "Include",
                systemImage: isOn.wrappedValue ? "circle-check-big" : "circle"
            ) {
                isOn.wrappedValue.toggle()
            }
        }
    }
}

extension AIResultItemCard where Accessory == EmptyView {
    init(
        title: String,
        subtitle: String,
        photoData: Data?,
        primaryAction: AIResultPrimaryAction,
        showsMapButton: Bool = true,
        isMapLoading: Bool = false,
        showsPhotoPlaceholder: Bool = false,
        showsUnverifiedLocation: Bool = false,
        onMapTap: (() -> Void)? = nil
    ) {
        self.init(
            title: title,
            subtitle: subtitle,
            photoData: photoData,
            primaryAction: primaryAction,
            showsMapButton: showsMapButton,
            isMapLoading: isMapLoading,
            showsPhotoPlaceholder: showsPhotoPlaceholder,
            showsUnverifiedLocation: showsUnverifiedLocation,
            onMapTap: onMapTap,
            accessory: { EmptyView() }
        )
    }
}

struct AITripSummaryCard: View {
    let name: String
    let destination: String
    let datesText: String
    var isDatesSet: Bool = false
    var openedUndated: Bool = false
    var startDate: Date = Date()
    var endDate: Date = Date()
    var onStartDateChange: ((Date) -> Void)? = nil
    var onEndDateChange: ((Date) -> Void)? = nil
    var onClearDates: (() -> Void)? = nil
    var onAnchorStart: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            lockedRow(label: "Name", value: name)
            divider
            lockedRow(label: "Destination", value: destination)
            divider
            datesBlock
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppDetailSurface.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var divider: some View {
        Rectangle()
            .fill(AppColor.divider)
            .frame(height: 1)
    }

    private func lockedRow(label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 15) {
            Text(label)
                .font(.app(15, weight: .medium))
                .foregroundStyle(AppColor.textStrong)
            Text(value.isEmpty ? "—" : value)
                .font(.app(15, weight: .medium))
                .foregroundStyle(AppColor.textWeak)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label), \(value.isEmpty ? "blank" : value)")
        .accessibilityAddTraits(.isStaticText)
    }

    @ViewBuilder
    private var datesBlock: some View {
        if isDatesSet {
            datePickerRow(label: "Start date", date: startDate, range: Date.distantPast...Date.distantFuture) { onStartDateChange?($0) }
            divider
            datePickerRow(label: "End date", date: endDate, range: startDate...Date.distantFuture) { onEndDateChange?($0) }
            if openedUndated, onClearDates != nil {
                Button("Keep undated") {
                    onClearDates?()
                }
                .font(.app(15, weight: .medium))
                .foregroundStyle(AppColor.accent)
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityHint("Creates the trip with a duration and no calendar dates")
            }
        } else {
            HStack(alignment: .top, spacing: 15) {
                Text("Dates")
                    .font(.app(15, weight: .medium))
                    .foregroundStyle(AppColor.textStrong)
                VStack(alignment: .trailing, spacing: 8) {
                    Text(datesText.isEmpty ? "—" : datesText)
                        .font(.app(15, weight: .medium))
                        .foregroundStyle(AppColor.textWeak)
                        .multilineTextAlignment(.trailing)
                    if let onAnchorStart {
                        Button("Set start date") {
                            onAnchorStart()
                        }
                        .font(.app(15, weight: .semibold))
                        .foregroundStyle(AppColor.accent)
                        .buttonStyle(.plain)
                        .accessibilityHint("Picks a start date and fills the rest of the days")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private func datePickerRow(
        label: String,
        date: Date,
        range: ClosedRange<Date>,
        onChange: @escaping (Date) -> Void
    ) -> some View {
        HStack(spacing: 15) {
            Text(label)
                .font(.app(15, weight: .medium))
                .foregroundStyle(AppColor.textStrong)
            Spacer(minLength: AppSpacing.xs)
            DatePicker(
                "",
                selection: Binding(
                    get: { date },
                    set: onChange
                ),
                in: range,
                displayedComponents: .date
            )
            .appCompactDateValue()
            .accessibilityLabel(label)
        }
    }
}

/// Shared list chrome for AI result sheets.
struct AIResultsListChrome: ViewModifier {
    func body(content: Content) -> some View {
        content
            .listStyle(.insetGrouped)
            .listSectionSpacing(AppSpacing.sectionGap)
            .listRowSpacing(12)
            .scrollContentBackground(.hidden)
            .background(AppDetailSurface.page)
    }
}

extension View {
    func aiResultsListChrome() -> some View {
        modifier(AIResultsListChrome())
    }

    func aiResultItemRowBackground(isIncluded: Bool = true) -> some View {
        modifier(AIResultItemRowBackground(isIncluded: isIncluded))
    }

    func aiResultReplyRowBackground() -> some View {
        modifier(AIResultReplyRowBackground())
    }
}

private struct AIResultItemRowBackground: ViewModifier {
    var isIncluded: Bool = true
    @Environment(\.colorScheme) private var colorScheme

    private var cardFill: Color {
        if colorScheme == .dark {
            return isIncluded ? AppDetailSurface.card : AppDetailSurface.page
        }
        return isIncluded ? Color(hex: 0xE8E8ED) : Color(hex: 0xF2F2F4).opacity(0.72)
    }

    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 20))
            .listRowBackground(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(cardFill)
                    .padding(.vertical, 4)
                    .animation(.easeOut(duration: 0.18), value: isIncluded)
            )
            .listRowSeparator(.hidden)
    }
}

private struct AIResultReplyRowBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

// MARK: - Apple Maps helpers

enum AIResultMaps {
    @MainActor
    static func openListing(
        for item: PlanDayItem,
        selectedMapItem: Binding<MKMapItem?>
    ) async {
        await openListing(
            title: item.title,
            location: item.location,
            latitude: item.latitude,
            longitude: item.longitude,
            selectedMapItem: selectedMapItem
        )
    }

    /// Resolves a place and presents the in-app Apple Maps preview sheet (never leaves the app).
    @MainActor
    static func openListing(
        title: String,
        location: String,
        latitude: Double? = nil,
        longitude: Double? = nil,
        selectedMapItem: Binding<MKMapItem?>
    ) async {
        let queryBits = [title, location]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !queryBits.isEmpty || (latitude != nil && longitude != nil) else { return }

        if let mapItem = await ApplePlaceLookup.mapItem(
            name: title,
            location: location,
            latitude: latitude,
            longitude: longitude,
            destinationHint: location
        ) {
            selectedMapItem.wrappedValue = mapItem
            return
        }

        if let fallback = fallbackMapItem(
            title: title,
            location: location,
            latitude: latitude,
            longitude: longitude
        ) {
            selectedMapItem.wrappedValue = fallback
        }
    }

    private static func fallbackMapItem(
        title: String,
        location: String,
        latitude: Double?,
        longitude: Double?
    ) -> MKMapItem? {
        guard let latitude, let longitude else { return nil }
        let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        let mapItem = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let place = location.trimmingCharacters(in: .whitespacesAndNewlines)
        mapItem.name = name.isEmpty ? (place.isEmpty ? "Place" : place) : name
        return mapItem
    }

    @MainActor
    static func loadCoverIfNeeded(into items: Binding<[PlanDayItem]>, id: UUID) async {
        guard let idx = items.wrappedValue.firstIndex(where: { $0.id == id }) else { return }
        guard items.wrappedValue[idx].photoData == nil else { return }
        guard items.wrappedValue[idx].canSaveToPlaces else { return }

        let current = items.wrappedValue[idx]
        let mapItem = await ApplePlaceLookup.mapItem(
            name: current.title,
            location: current.location,
            latitude: current.latitude,
            longitude: current.longitude,
            destinationHint: current.location
        )

        // Keep list pins / later covers aligned with the Maps preview place.
        if let mapItem,
           let latestIdx = items.wrappedValue.firstIndex(where: { $0.id == id }) {
            if let coordinate = mapItemCoordinate(mapItem) {
                items.wrappedValue[latestIdx].latitude = coordinate.latitude
                items.wrappedValue[latestIdx].longitude = coordinate.longitude
            }
            if let refined = refinedLocation(from: mapItem, fallbackTitle: current.title) {
                items.wrappedValue[latestIdx].location = refined
            }
        }

        let data: Data?
        if let mapItem {
            data = await PlaceAppleImagery.coverJPEG(for: mapItem)
        } else {
            data = await PlaceAppleImagery.coverJPEG(
                name: current.title,
                location: current.location,
                latitude: current.latitude,
                longitude: current.longitude
            )
        }

        guard let data,
              let latestIdx = items.wrappedValue.firstIndex(where: { $0.id == id }),
              items.wrappedValue[latestIdx].photoData == nil else { return }
        items.wrappedValue[latestIdx].photoData = PlaceImageResolver.compressedCoverData(data)
    }

    private static func refinedLocation(from mapItem: MKMapItem, fallbackTitle: String) -> String? {
        let address = mapItemAddressString(mapItem)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = (mapItem.name ?? fallbackTitle).trimmingCharacters(in: .whitespacesAndNewlines)
        if !address.isEmpty {
            if !name.isEmpty, !address.localizedCaseInsensitiveContains(name) {
                return "\(name), \(address)"
            }
            return address
        }
        return name.isEmpty ? nil : name
    }
}

struct AIAppleMapsDetailSheetModifier: ViewModifier {
    @Binding var item: MKMapItem?

    func body(content: Content) -> some View {
        content.applePlaceCardSheet(item: $item)
    }
}

// MARK: - Places review

struct AIPlacesReviewView: View {
    @Binding var items: [PlanDayItem]
    var replyText: String = ""
    var onSavePlaces: ([PlanDayItem]) -> Void
    var onDone: () -> Void

    @Environment(ExpertTipsStore.self) private var expertTips
    @State private var selectedAppleMapItem: MKMapItem?
    @State private var loadingMapsID: UUID?

    private var unsavedCount: Int {
        items.filter { !$0.include }.count
    }

    private var resolvedReply: String {
        let trimmed = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return AIReplyCopy.places(itemCount: items.count, destinationHint: nil, items: items)
    }

    private var confirmTitle: String {
        unsavedCount == 0 ? "Done" : "Save All"
    }

    /// Place-type sections in Places-page order; unspecified maps to Other.
    private var placeTypeSections: [PlaceType] {
        let present = Set(items.map(resolvedPlaceType(for:)))
        return PlaceType.allCases.filter { present.contains($0) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                AIResultReplyText(text: resolvedReply)

                ForEach(placeTypeSections) { type in
                    VStack(alignment: .leading, spacing: 12) {
                        AppSectionHeader(sectionTitle(for: type))
                        ForEach(itemIndices(for: type), id: \.self) { index in
                            placeCard(at: index)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, AppSpacing.pageBottom)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(AppDetailSurface.page)
        .navigationTitle("Places")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                AIResultToolbarPill(title: confirmTitle, isEnabled: !items.isEmpty) {
                    saveAllAndFinish()
                }
            }
        }
        .modifier(AIAppleMapsDetailSheetModifier(item: $selectedAppleMapItem))
    }

    private func saveAllAndFinish() {
        let unsaved = items.filter { !$0.include }
        if !unsaved.isEmpty {
            for idx in items.indices where !items[idx].include {
                items[idx].include = true
            }
            onSavePlaces(unsaved)
        }
        onDone()
    }

    @ViewBuilder
    private func placeCard(at index: Int) -> some View {
        let itemID = items[index].id
        let matchedTips = expertTips.tips(
            title: items[index].title,
            location: items[index].location,
            latitude: items[index].latitude,
            longitude: items[index].longitude
        )
        let isSaved = items.first(where: { $0.id == itemID })?.include ?? items[index].include
        AIRecommendationCard(
            title: items[index].title,
            subtitle: items[index].aiResultSubtitle,
            photoData: items[index].photoData,
            showsPhotoPlaceholder: true,
            showsUnverifiedLocation: items[index].isLocationUnresolved,
            isHighlighted: isSaved,
            actionLucide: isSaved ? "map-pin-check" : "map-pin-plus",
            actionTitle: isSaved ? "Saved to Places" : "Save to Places",
            showsDetails: items[index].canOpenInMaps,
            isDetailsLoading: loadingMapsID == itemID,
            onAction: {
                guard let idx = items.firstIndex(where: { $0.id == itemID }),
                      !items[idx].include else { return }
                items[idx].include = true
                onSavePlaces([items[idx]])
                Haptics.bump()
            },
            onViewDetails: {
                Task {
                    loadingMapsID = itemID
                    defer { loadingMapsID = nil }
                    guard let latest = items.first(where: { $0.id == itemID }) else { return }
                    await AIResultMaps.openListing(
                        for: latest,
                        selectedMapItem: $selectedAppleMapItem
                    )
                }
            }
        ) {
            if let tip = matchedTips.first {
                ExpertTipInlineCallout(tip: tip)
            }
        }
        .task(id: itemID) {
            await expertTips.refresh()
            await AIResultMaps.loadCoverIfNeeded(into: $items, id: itemID)
        }
    }

    private func resolvedPlaceType(for item: PlanDayItem) -> PlaceType {
        let type = PlaceType.fromAICategory(item.category)
        return type == .unspecified ? .other : type
    }

    private func sectionTitle(for type: PlaceType) -> String {
        type == .unspecified ? PlaceType.other.title : type.title
    }

    private func itemIndices(for type: PlaceType) -> [Int] {
        items.indices.filter { resolvedPlaceType(for: items[$0]) == type }
    }
}

// MARK: - Create trip review

struct AICreateTripReviewView: View {
    @State private var trip: AITripDraft
    @State private var items: [PlanDayItem]
    var replyText: String = ""

    var onConfirm: (AITripDraft, [PlanDayItem], [PlanDayItem]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedAppleMapItem: MKMapItem?
    @State private var loadingMapsID: UUID?
    @State private var startPickerDate: Date
    @State private var endPickerDate: Date
    private let openedUndated: Bool

    init(
        trip: AITripDraft,
        alternatives: [AITripDraft] = [],
        seedItems: [PlanDayItem],
        replyText: String = "",
        onConfirm: @escaping (AITripDraft, [PlanDayItem], [PlanDayItem]) -> Void
    ) {
        self._trip = State(initialValue: trip)
        self._items = State(initialValue: seedItems.compactMap { item in
            guard !item.looksLikePromptLeak else { return nil }
            var copy = item
            copy.include = true
            return copy
        })
        self.replyText = replyText
        self.onConfirm = onConfirm
        self.openedUndated = !trip.isDatesSet
        let days = AIDayMapping.resolvedDayCount(for: trip, promptText: "")
        let start = trip.parseStartDate() ?? Calendar.current.startOfDay(for: Date())
        let end = trip.parseEndDate()
            ?? Calendar.current.date(byAdding: .day, value: max(days - 1, 0), to: start)
            ?? start
        self._startPickerDate = State(initialValue: start)
        self._endPickerDate = State(initialValue: max(start, end))
    }

    private var canCreateTrip: Bool {
        !trip.destination.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !trip.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var includedCount: Int {
        items.filter(\.include).count
    }

    private var createButtonTitle: String {
        if items.isEmpty || includedCount == items.count { return "Create trip" }
        return "Create trip (\(includedCount))"
    }

    private var resolvedReply: String {
        let trimmed = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        let raw = trimmed.isEmpty ? AIReplyCopy.createTrip(trip: trip, itemCount: items.count) : trimmed
        return AIReplyCopy.tripOverviewOnly(raw)
    }

    private var datesSummary: String {
        if trip.isDatesSet {
            return dateRangeText
        }
        let days = max(1, trip.unscheduledDaysCount)
        return "\(days) day\(days == 1 ? "" : "s"), unscheduled"
    }

    private var dayCount: Int {
        AIDayMapping.resolvedDayCount(for: trip, promptText: "")
    }

    /// Day-by-day sections (stay, Day 1…N, before you go), like the trip board.
    private var daySections: [AITripReviewGroup] {
        AITripDayGrouping.sections(for: items, dayCount: dayCount)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                AIResultReplyText(text: resolvedReply)

                AITripSummaryCard(
                    name: trip.name,
                    destination: trip.destination,
                    datesText: datesSummary,
                    isDatesSet: trip.isDatesSet,
                    openedUndated: openedUndated,
                    startDate: startPickerDate,
                    endDate: endPickerDate,
                    onStartDateChange: { date in
                        startPickerDate = date
                        var updated = trip
                        if trip.isDatesSet {
                            updated.applyStartDateKeepingEnd(date)
                        } else {
                            let days = AIDayMapping.resolvedDayCount(for: trip, promptText: "")
                            updated.applyStartAnchor(date, dayCount: max(days, 1))
                        }
                        endPickerDate = updated.parseEndDate() ?? date
                        trip = updated
                    },
                    onEndDateChange: { date in
                        endPickerDate = date
                        var updated = trip
                        updated.applyEndDate(date)
                        startPickerDate = updated.parseStartDate() ?? startPickerDate
                        trip = updated
                    },
                    onClearDates: { clearAnchoredDates() },
                    onAnchorStart: {
                        var updated = trip
                        let days = AIDayMapping.resolvedDayCount(for: trip, promptText: "")
                        updated.applyStartAnchor(startPickerDate, dayCount: max(days, 1))
                        if let end = updated.parseEndDate() {
                            endPickerDate = end
                        }
                        trip = updated
                    }
                )

                ForEach(daySections) { group in
                    VStack(alignment: .leading, spacing: 12) {
                        AppSectionHeader(AITripDayGrouping.title(for: group.section, trip: trip))
                        ForEach(group.indices, id: \.self) { index in
                            tripItemCard(for: $items[index])
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, AppSpacing.pageBottom)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(AppDetailSurface.page)
        .navigationTitle("Plan Trip")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .enableSwipeBack()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                LiquidGlassIconButton(systemName: "chevron.left", accessibilityLabelText: "Back") {
                    dismiss()
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                AIResultToolbarPill(title: createButtonTitle, isEnabled: canCreateTrip) {
                    finish()
                }
            }
        }
        .modifier(AIAppleMapsDetailSheetModifier(item: $selectedAppleMapItem))
    }

    @ViewBuilder
    private func tripItemCard(for item: Binding<PlanDayItem>) -> some View {
        let itemID = item.wrappedValue.id
        let checklistLines = item.wrappedValue.kind == .checklist
            ? item.wrappedValue.checklistPreviewLines
            : []
        AIRecommendationCard(
            title: item.wrappedValue.title,
            subtitle: checklistLines.isEmpty ? itemSubtitle(for: item.wrappedValue) : "",
            photoData: item.wrappedValue.canSaveToPlaces ? item.wrappedValue.photoData : nil,
            showsPhotoPlaceholder: item.wrappedValue.canSaveToPlaces,
            showsUnverifiedLocation: item.wrappedValue.isLocationUnresolved,
            isHighlighted: item.wrappedValue.include,
            actionLucide: item.wrappedValue.include ? "circle-check-big" : "circle",
            actionTitle: "Include in Trip",
            showsDetails: item.wrappedValue.canOpenInMaps && item.wrappedValue.kind != .checklist,
            isDetailsLoading: loadingMapsID == itemID,
            onAction: {
                item.wrappedValue.include.toggle()
                Haptics.bump()
            },
            onViewDetails: {
                Task {
                    loadingMapsID = itemID
                    defer { loadingMapsID = nil }
                    await AIResultMaps.openListing(
                        for: item.wrappedValue,
                        selectedMapItem: $selectedAppleMapItem
                    )
                }
            }
        ) {
            if !checklistLines.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(checklistLines.enumerated()), id: \.offset) { _, line in
                        HStack(alignment: .top, spacing: 8) {
                            AppIcon(lucide: "circle", size: 16, color: AppColor.textWeak)
                            Text(line)
                                .font(.app(15, weight: .medium))
                                .foregroundStyle(AppColor.textStrong)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(checklistLines.joined(separator: ", "))
            }
        }
        .task(id: itemID) {
            await AIResultMaps.loadCoverIfNeeded(into: $items, id: itemID)
        }
    }

    private func itemSubtitle(for item: PlanDayItem) -> String {
        if item.kind == .checklist { return "" }
        let base = item.aiResultSubtitle
            .replacingOccurrences(of: #"\s*·\s*Unverified location"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let day = item.dayLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if day.isEmpty || day == base { return base }
        if base.isEmpty { return day }
        return base
    }

    private func clearAnchoredDates() {
        let days = AIDayMapping.resolvedDayCount(for: trip, promptText: "")
        var updated = trip
        updated.clearCalendarDates(keepingDayCount: days)
        trip = updated
    }

    private func finish() {
        let tripItems = items.filter(\.include).map { item in
            var copy = item
            copy.include = true
            return copy
        }
        onConfirm(trip, tripItems, [])
    }

    private var dateRangeText: String {
        let start = trip.startDate ?? "—"
        let end = trip.endDate ?? "—"
        return "\(start) → \(end)"
    }
}

private struct AIRecommendationCard<Accessory: View>: View {
    let title: String
    let subtitle: String
    let photoData: Data?
    var showsPhotoPlaceholder: Bool = false
    var showsUnverifiedLocation: Bool = false
    var isHighlighted: Bool
    var actionLucide: String
    var actionTitle: String
    var showsDetails: Bool = false
    var isDetailsLoading: Bool = false
    var onAction: () -> Void
    var onViewDetails: (() -> Void)? = nil
    @ViewBuilder var accessory: () -> Accessory

    init(
        title: String,
        subtitle: String,
        photoData: Data?,
        showsPhotoPlaceholder: Bool = false,
        showsUnverifiedLocation: Bool = false,
        isHighlighted: Bool,
        actionLucide: String,
        actionTitle: String,
        showsDetails: Bool = false,
        isDetailsLoading: Bool = false,
        onAction: @escaping () -> Void,
        onViewDetails: (() -> Void)? = nil,
        @ViewBuilder accessory: @escaping () -> Accessory
    ) {
        self.title = title
        self.subtitle = subtitle
        self.photoData = photoData
        self.showsPhotoPlaceholder = showsPhotoPlaceholder
        self.showsUnverifiedLocation = showsUnverifiedLocation
        self.isHighlighted = isHighlighted
        self.actionLucide = actionLucide
        self.actionTitle = actionTitle
        self.showsDetails = showsDetails
        self.isDetailsLoading = isDetailsLoading
        self.onAction = onAction
        self.onViewDetails = onViewDetails
        self.accessory = accessory
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title.isEmpty ? "Untitled" : title)
                    .font(.app(17, weight: .semibold))
                    .foregroundStyle(AppColor.textStrong)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.app(15, weight: .medium))
                        .foregroundStyle(AppColor.textStrong)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if showsUnverifiedLocation {
                    Text("Unverified location")
                        .font(.app(13, weight: .medium))
                        .foregroundStyle(AppColor.accent)
                }
            }

            cover

            accessory()

            Button(action: onAction) {
                HStack(spacing: 5) {
                    AppIcon(
                        lucide: actionLucide,
                        size: 24,
                        color: isHighlighted ? AppColor.textStrong : AppColor.textWeak
                    )
                    Text(actionTitle)
                        .font(.app(15, weight: .semibold))
                        .foregroundStyle(isHighlighted ? AppColor.textStrong : AppColor.textWeak)
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(isHighlighted ? "On" : "Off")

            if showsDetails {
                Rectangle()
                    .fill(AppColor.textStrong.opacity(0.16))
                    .frame(height: 1)

                Button {
                    onViewDetails?()
                } label: {
                    HStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("View More Details")
                                .font(.app(15, weight: .medium))
                                .foregroundStyle(AppColor.textStrong)
                            Text("Photos, hours, ratings & more")
                                .font(.app(13, weight: .medium))
                                .foregroundStyle(AppColor.textWeak)
                        }
                        Spacer(minLength: 8)
                        if isDetailsLoading {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            AppIcon(lucide: "chevron-right", size: 24, color: AppColor.textWeak)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(isDetailsLoading)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isHighlighted ? AppDetailSurface.boardCard : AppDetailSurface.card,
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
        .animation(.easeOut(duration: 0.18), value: isHighlighted)
    }

    @ViewBuilder
    private var cover: some View {
        if let photoData, let image = UIImage(data: photoData) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity)
                .frame(height: 184)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        } else if showsPhotoPlaceholder {
            ZStack {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(AppDetailSurface.card)
                ProgressView()
            }
            .frame(maxWidth: .infinity)
            .frame(height: 184)
            .accessibilityLabel("Loading photo")
        }
    }
}

extension AIRecommendationCard where Accessory == EmptyView {
    init(
        title: String,
        subtitle: String,
        photoData: Data?,
        showsPhotoPlaceholder: Bool = false,
        showsUnverifiedLocation: Bool = false,
        isHighlighted: Bool,
        actionLucide: String,
        actionTitle: String,
        showsDetails: Bool = false,
        isDetailsLoading: Bool = false,
        onAction: @escaping () -> Void,
        onViewDetails: (() -> Void)? = nil
    ) {
        self.init(
            title: title,
            subtitle: subtitle,
            photoData: photoData,
            showsPhotoPlaceholder: showsPhotoPlaceholder,
            showsUnverifiedLocation: showsUnverifiedLocation,
            isHighlighted: isHighlighted,
            actionLucide: actionLucide,
            actionTitle: actionTitle,
            showsDetails: showsDetails,
            isDetailsLoading: isDetailsLoading,
            onAction: onAction,
            onViewDetails: onViewDetails,
            accessory: { EmptyView() }
        )
    }
}
