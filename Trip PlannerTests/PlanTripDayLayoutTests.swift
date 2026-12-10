import Foundation
import Testing
@testable import Trip_Planner

/// Plan Trip review grouping and Plan Day time filling.
///
/// The app target isolates its types to the main actor. These tests call
/// that code directly, so they run on the main actor too.
@MainActor
struct PlanTripDayLayoutTests {
    private func stop(
        _ title: String,
        day: Int?,
        category: String = "attraction",
        start: String? = nil,
        end: String? = nil
    ) -> PlanDayItem {
        PlanDayItem(
            kind: .activity,
            dayIndex: day,
            dayLabel: day.map { "Day \($0 + 1)" } ?? "",
            title: title,
            startTime: start.flatMap(clock),
            endTime: end.flatMap(clock),
            category: category
        )
    }
    
    private func clock(_ hhmm: String) -> Date? {
        let parts = hhmm.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return Calendar.current.date(
            bySettingHour: parts[0],
            minute: parts[1],
            second: 0,
            of: Calendar.current.startOfDay(for: Date())
        )
    }
    
    private func hhmm(_ date: Date?) -> String {
        guard let date else { return "nil" }
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    
    // MARK: - Review grouping
    
    @Test func lisbonDraftGroupsByDayNotCategory() {
        // The QA result for "3 days in Lisbon, we love viewpoints".
        let items: [PlanDayItem] = [
            stop("Prado Restaurant", day: 0, category: "restaurant", start: "12:30", end: "13:45"),
            stop("Time Out Market Lisboa", day: 1, category: "restaurant", start: "12:30", end: "13:45"),
            stop("A Cevicheria", day: 2, category: "restaurant", start: "13:00", end: "14:15"),
            stop("Miradouro de Santa Luzia", day: 0, category: "viewpoint", start: "10:00", end: "12:30"),
            stop("Miradouro da Senhora do Monte", day: 0, category: "viewpoint", start: "17:30", end: "20:00"),
            stop("Miradouro de São Pedro de Alcântara", day: 1, category: "viewpoint", start: "17:00", end: "19:30"),
            stop("Hotel Avenida Palace", day: 0, category: "hotel"),
            PlanDayItem(kind: .checklist, dayIndex: 0, title: "Lisbon Packing Essentials"),
            PlanDayItem(kind: .reminder, dayIndex: 0, title: "Purchase Lisboa Card"),
        ]
        let groups = AITripDayGrouping.sections(for: items, dayCount: 3)
        #expect(groups.map(\.section) == [.stay, .day(0), .day(1), .day(2), .beforeYouGo])
        
        let day1 = groups[1].indices.map { items[$0].title }
        #expect(day1 == ["Miradouro de Santa Luzia", "Prado Restaurant", "Miradouro da Senhora do Monte"])
        #expect(groups[2].indices.map { items[$0].title } == ["Time Out Market Lisboa", "Miradouro de São Pedro de Alcântara"])
        #expect(groups[3].indices.map { items[$0].title } == ["A Cevicheria"])
    }
    
    @Test func dayTitlesUseDatesWhenTheTripHasThem() {
        let unscheduled = AITripDraft(isDatesSet: false, unscheduledDaysCount: 3)
        #expect(AITripDayGrouping.title(for: .day(1), trip: unscheduled) == "Day 2")
        
        let dated = AITripDraft(isDatesSet: true, startDate: "2027-03-12", endDate: "2027-03-14", unscheduledDaysCount: 0)
        let title = AITripDayGrouping.title(for: .day(1), trip: dated)
        #expect(title.hasPrefix("Day 2 · "))
        #expect(title.contains("13"))
    }
    
    @Test func outOfRangeAndLabelOnlyDaysLandWhereTheBoardPutsThem() {
        let items = [
            stop("Too far", day: 7),
            PlanDayItem(kind: .activity, dayLabel: "Day 2", title: "Label only", category: "museum"),
            stop("No day", day: nil),
        ]
        #expect(AITripDayGrouping.section(for: items[0], dayCount: 3) == .day(2))
        #expect(AITripDayGrouping.section(for: items[1], dayCount: 3) == .day(1))
        #expect(AITripDayGrouping.section(for: items[2], dayCount: 3) == .day(0))
    }
    
    // MARK: - Plan Day time filling
    
    @Test func untimedFirstStopStartsTheDayNotAfterDinner() {
        // QA: "8:45 PM – 10:00 PM · Start your day with specialty coffee".
        var items = [
            stop("Specialty coffee", day: 0, category: "cafe"),
            stop("Senso-ji", day: 0, start: "10:30", end: "12:00"),
            stop("Lunch", day: 0, category: "restaurant", start: "12:30", end: "13:45"),
            stop("Dinner", day: 0, category: "restaurant", start: "19:00", end: "20:15"),
        ]
        PlanDayTiming.fillMissingActivityTimes(&items)
        #expect(hhmm(items[0].startTime) == "09:00")
        #expect(hhmm(items[0].endTime) == "10:15")
    }
    
    @Test func untimedStopFollowsThePreviousStop() {
        var items = [
            stop("Museum", day: 0, category: "museum", start: "10:00", end: "12:00"),
            stop("Park walk", day: 0, category: "park"),
            stop("Dinner", day: 0, category: "restaurant", start: "19:00", end: "20:30"),
        ]
        PlanDayTiming.fillMissingActivityTimes(&items)
        #expect(hhmm(items[1].startTime) == "12:30")
    }
}
