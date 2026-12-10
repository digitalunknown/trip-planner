import Foundation

/// A section of the Plan Trip review, in the order the trip board will show it.
enum AITripReviewSection: Hashable, Identifiable {
    /// Hotels and other stays.
    case stay
    /// One trip day, 0-based.
    case day(Int)
    /// Packing lists and reminders.
    case beforeYouGo
    
    var id: String {
        switch self {
        case .stay: return "stay"
        case .day(let index): return "day-\(index)"
        case .beforeYouGo: return "before-you-go"
        }
    }
}

/// One review section and the indices of the draft items in it.
struct AITripReviewGroup: Identifiable, Hashable {
    let section: AITripReviewSection
    let indices: [Int]
    var id: String { section.id }
}

/// Groups a Plan Trip draft by day, so the review reads like the itinerary
/// it is ("Day 1", "Day 2", …) instead of a list of picks by category.
///
/// Day placement mirrors `MyTripsView.applySeedItems`, so each stop sits
/// under the day it will land on when the trip is created. Stays, packing
/// lists and reminders get their own sections (they land on Day 1).
enum AITripDayGrouping {
    static func section(for item: PlanDayItem, dayCount: Int) -> AITripReviewSection {
        switch item.kind {
        case .checklist, .reminder:
            return .beforeYouGo
        case .activity, .place:
            if PlaceType.fromAICategory(item.category) == .hotel { return .stay }
            return .day(dayIndex(for: item, dayCount: dayCount))
        case .flight:
            return .day(dayIndex(for: item, dayCount: dayCount))
        }
    }
    
    /// Sections in board order, each with the indices of its items. Within a
    /// day, timed stops run morning to night; untimed ones keep their order.
    static func sections(
        for items: [PlanDayItem],
        dayCount: Int
    ) -> [AITripReviewGroup] {
        var buckets: [AITripReviewSection: [Int]] = [:]
        for index in items.indices {
            buckets[section(for: items[index], dayCount: dayCount), default: []].append(index)
        }
        let days = buckets.keys
            .compactMap { section -> Int? in
                if case .day(let index) = section { return index }
                return nil
            }
            .sorted()
        let order: [AITripReviewSection] = [.stay] + days.map { .day($0) } + [.beforeYouGo]
        return order.compactMap { section in
            guard let indices = buckets[section], !indices.isEmpty else { return nil }
            guard case .day = section else { return AITripReviewGroup(section: section, indices: indices) }
            let sorted = indices.enumerated().sorted { lhs, rhs in
                switch (items[lhs.element].startTime, items[rhs.element].startTime) {
                case let (l?, r?) where l != r: return l < r
                case (.some, .none): return true
                case (.none, .some): return false
                default: return lhs.offset < rhs.offset
                }
            }
            return AITripReviewGroup(section: section, indices: sorted.map(\.element))
        }
    }
    
    /// "Day 2", or "Day 2 · Sat, Mar 14" when the trip has dates.
    static func title(for section: AITripReviewSection, trip: AITripDraft) -> String {
        switch section {
        case .stay:
            return "Where you'll stay"
        case .beforeYouGo:
            return "Before you go"
        case .day(let index):
            let base = "Day \(index + 1)"
            guard trip.isDatesSet,
                  let start = parseISODate(trip.startDate),
                  let date = utcCalendar.date(byAdding: .day, value: index, to: start) else {
                return base
            }
            return "\(base) · \(dayFormatter.string(from: date))"
        }
    }
    
    private static func dayIndex(for item: PlanDayItem, dayCount: Int) -> Int {
        let days = max(1, dayCount)
        if let index = item.dayIndex, index >= 0, index < days { return index }
        if let index = item.dayIndex, index >= days { return days - 1 }
        if let fromLabel = dayIndex(fromLabel: item.dayLabel), fromLabel < days { return fromLabel }
        return 0
    }
    
    private static func dayIndex(fromLabel label: String) -> Int? {
        let raw = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let regex = try? NSRegularExpression(pattern: #"day\s*(\d+)"#, options: .caseInsensitive),
              let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: raw),
              let value = Int(raw[range]),
              value >= 1 else { return nil }
        return value - 1
    }
    
    private static var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }
    
    private static func parseISODate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyy-MM-dd"
        return df.date(from: String(raw.prefix(10)))
    }
    
    private static let dayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.setLocalizedDateFormatFromTemplate("EEE MMM d")
        return df
    }()
}
