import Foundation

enum AIMode: String, Codable, Hashable {
    case planDay = "plan_day"
    case placeFinder = "place_finder"
    case createTrip = "create_trip"
}

struct AITripSummary: Hashable, Codable {
    var name: String
    var destination: String
    var startDate: String?
    var endDate: String?
    var isDatesSet: Bool

    init(
        name: String,
        destination: String,
        startDate: String? = nil,
        endDate: String? = nil,
        isDatesSet: Bool = false
    ) {
        self.name = name
        self.destination = destination
        self.startDate = startDate
        self.endDate = endDate
        self.isDatesSet = isDatesSet
    }
}

struct AIPlaceSummary: Hashable, Codable {
    var name: String
    var location: String
    var category: String
    var note: String

    init(name: String, location: String, category: String = "", note: String = "") {
        self.name = name
        self.location = location
        self.category = category
        self.note = note
    }
}

struct AITripDraft: Hashable, Codable, Identifiable {
    var id: String { "\(name)|\(destination)|\(startDate ?? "")|\(endDate ?? "")" }
    var name: String
    var destination: String
    var isDatesSet: Bool
    var startDate: String?
    var endDate: String?
    var unscheduledDaysCount: Int
    var summary: String
    var confidence: Double

    init(
        name: String = "",
        destination: String = "",
        isDatesSet: Bool = false,
        startDate: String? = nil,
        endDate: String? = nil,
        unscheduledDaysCount: Int = 3,
        summary: String = "",
        confidence: Double = 0.5
    ) {
        self.name = name
        self.destination = destination
        self.isDatesSet = isDatesSet
        self.startDate = startDate
        self.endDate = endDate
        self.unscheduledDaysCount = unscheduledDaysCount
        self.summary = summary
        self.confidence = confidence
    }
}

extension AITripDraft {
    /// Calendar-date math for YYYY-MM-DD strings (never local startOfDay on UTC midnight).
    fileprivate static var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    /// Roll past-year AI dates forward to the next upcoming occurrence.
    mutating func normalizeUpcomingDates(reference: Date = Date()) {
        guard isDatesSet else { return }
        guard var start = Self.parseDraftISODate(startDate),
              var end = Self.parseDraftISODate(endDate) else { return }

        let calendar = Self.utcCalendar
        start = calendar.startOfDay(for: start)
        end = calendar.startOfDay(for: end)
        let today = calendar.startOfDay(for: reference)

        while end < start {
            end = calendar.date(byAdding: .year, value: 1, to: end) ?? end
        }
        var guardCount = 0
        while end < today, guardCount < 10 {
            start = calendar.date(byAdding: .year, value: 1, to: start) ?? start
            end = calendar.date(byAdding: .year, value: 1, to: end) ?? end
            guardCount += 1
        }

        startDate = Self.formatDraftISODate(start)
        endDate = Self.formatDraftISODate(end)
        unscheduledDaysCount = 0
    }

    /// Inclusive range: a 5-day trip starting Monday ends Friday.
    mutating func applyStartAnchor(_ start: Date, dayCount: Int, calendar: Calendar = .current) {
        let days = min(max(dayCount, 1), 30)
        let startDay = calendar.startOfDay(for: start)
        let endDay = calendar.date(byAdding: .day, value: days - 1, to: startDay) ?? startDay
        isDatesSet = true
        startDate = Self.formatCivilDate(startDay, calendar: calendar)
        endDate = Self.formatCivilDate(endDay, calendar: calendar)
        unscheduledDaysCount = 0
    }

    mutating func applyStartDateKeepingEnd(_ start: Date, calendar: Calendar = .current) {
        let startDay = calendar.startOfDay(for: start)
        let endDay = parseEndDate(calendar: calendar).map { calendar.startOfDay(for: $0) } ?? startDay
        isDatesSet = true
        startDate = Self.formatCivilDate(startDay, calendar: calendar)
        endDate = Self.formatCivilDate(max(startDay, endDay), calendar: calendar)
        unscheduledDaysCount = 0
    }

    mutating func applyEndDate(_ end: Date, calendar: Calendar = .current) {
        let endDay = calendar.startOfDay(for: end)
        let startDay = parseStartDate(calendar: calendar).map { calendar.startOfDay(for: $0) } ?? endDay
        let resolvedStart = min(startDay, endDay)
        isDatesSet = true
        startDate = Self.formatCivilDate(resolvedStart, calendar: calendar)
        endDate = Self.formatCivilDate(max(resolvedStart, endDay), calendar: calendar)
        unscheduledDaysCount = 0
    }

    mutating func clearCalendarDates(keepingDayCount dayCount: Int) {
        isDatesSet = false
        startDate = nil
        endDate = nil
        unscheduledDaysCount = min(max(dayCount, 1), 30)
    }

    func parseStartDate(calendar: Calendar = .current) -> Date? {
        Self.parseCivilDate(startDate, calendar: calendar)
    }

    func parseEndDate(calendar: Calendar = .current) -> Date? {
        Self.parseCivilDate(endDate, calendar: calendar)
    }

    private static func parseCivilDate(_ raw: String?, calendar: Calendar) -> Date? {
        guard let raw, raw.count >= 10 else { return nil }
        let parts = String(raw.prefix(10)).split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]) else { return nil }
        return calendar.date(from: DateComponents(year: year, month: month, day: day))
    }

    private static func formatCivilDate(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let year = parts.year ?? 0
        let month = parts.month ?? 0
        let day = parts.day ?? 0
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    private static func parseDraftISODate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyy-MM-dd"
        return df.date(from: raw)
    }

    private static func formatDraftISODate(_ date: Date) -> String {
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }
}

/// Where the user physically is, so "near me" / "within 5 hours of me" has an anchor.
struct AIUserLocation: Codable, Hashable {
    var label: String
    var latitude: Double
    var longitude: Double

    init(label: String, latitude: Double, longitude: Double) {
        self.label = label
        self.latitude = latitude
        self.longitude = longitude
    }
}

struct AIRequest: Codable {
    var mode: AIMode
    var text: String
    /// The user's untouched prompt. `text` carries appended count/itinerary
    /// boilerplate, which would otherwise skew the proxy's intent classifier.
    var rawText: String?
    var scopeHint: String
    var tripContext: PlanDayTripContext?
    var preferences: PlanDayUserPreferences?
    var existingItems: [PlanDayItem]
    var existingPlaces: [AIPlaceSummary]
    var existingTrips: [AITripSummary]
    var facts: PlanDayFacts
    /// Only sent when the prompt actually measures distance from the user.
    var userLocation: AIUserLocation?
    /// Hint for Plan Trip. The proxy classifies the ask itself: discovery comes
    /// back as ideas, and an underspecified holiday can come back as questions.
    /// Omitted unless true, so other modes stay identical on the wire.
    var requireItinerary: Bool?
    /// Answers from a clarifying-question turn, keyed by question id.
    /// Omitted on the first request and when empty.
    var clarificationAnswers: [String: String]?

    init(
        mode: AIMode,
        text: String,
        rawText: String? = nil,
        scopeHint: String = "",
        tripContext: PlanDayTripContext? = nil,
        preferences: PlanDayUserPreferences? = nil,
        existingItems: [PlanDayItem] = [],
        existingPlaces: [AIPlaceSummary] = [],
        existingTrips: [AITripSummary] = [],
        facts: PlanDayFacts = PlanDayFacts(),
        userLocation: AIUserLocation? = nil,
        requireItinerary: Bool? = nil,
        clarificationAnswers: [String: String]? = nil
    ) {
        self.requireItinerary = requireItinerary
        self.clarificationAnswers = clarificationAnswers
        self.mode = mode
        self.text = text
        self.rawText = rawText
        self.scopeHint = scopeHint
        self.tripContext = tripContext
        self.preferences = preferences
        self.existingItems = existingItems
        self.existingPlaces = existingPlaces
        self.existingTrips = existingTrips
        self.facts = facts
        self.userLocation = userLocation
    }

    private enum CodingKeys: String, CodingKey {
        case mode, text, rawText, scopeHint, tripContext, preferences
        case existingItems, existingPlaces, existingTrips, facts, userLocation
        case requireItinerary, clarificationAnswers
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mode = try c.decode(AIMode.self, forKey: .mode)
        text = try c.decode(String.self, forKey: .text)
        rawText = try c.decodeIfPresent(String.self, forKey: .rawText)
        scopeHint = try c.decodeIfPresent(String.self, forKey: .scopeHint) ?? ""
        tripContext = try c.decodeIfPresent(PlanDayTripContext.self, forKey: .tripContext)
        preferences = try c.decodeIfPresent(PlanDayUserPreferences.self, forKey: .preferences)
        existingItems = try c.decodeIfPresent([PlanDayItem].self, forKey: .existingItems) ?? []
        existingPlaces = try c.decodeIfPresent([AIPlaceSummary].self, forKey: .existingPlaces) ?? []
        existingTrips = try c.decodeIfPresent([AITripSummary].self, forKey: .existingTrips) ?? []
        facts = try c.decodeIfPresent(PlanDayFacts.self, forKey: .facts) ?? PlanDayFacts()
        userLocation = try c.decodeIfPresent(AIUserLocation.self, forKey: .userLocation)
        requireItinerary = try c.decodeIfPresent(Bool.self, forKey: .requireItinerary)
        clarificationAnswers = try c.decodeIfPresent([String: String].self, forKey: .clarificationAnswers)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(mode, forKey: .mode)
        try c.encode(text, forKey: .text)
        try c.encodeNullable(rawText, forKey: .rawText)
        try c.encode(scopeHint, forKey: .scopeHint)
        try c.encodeNullable(tripContext, forKey: .tripContext)
        try c.encodeNullable(preferences, forKey: .preferences)
        try c.encode(existingItems, forKey: .existingItems)
        try c.encode(existingPlaces, forKey: .existingPlaces)
        try c.encode(existingTrips, forKey: .existingTrips)
        try c.encode(facts, forKey: .facts)
        try c.encodeNullable(userLocation, forKey: .userLocation)
        if let requireItinerary {
            try c.encode(requireItinerary, forKey: .requireItinerary)
        }
        if let clarificationAnswers, !clarificationAnswers.isEmpty {
            try c.encode(clarificationAnswers, forKey: .clarificationAnswers)
        }
    }
}

private extension KeyedEncodingContainer {
    /// Writes null for a missing optional, matching the synthesized request body.
    mutating func encodeNullable<T: Encodable>(_ value: T?, forKey key: Key) throws {
        if let value {
            try encode(value, forKey: key)
        } else {
            try encodeNil(forKey: key)
        }
    }
}

/// How the proxy read the ask. Lets the app show picks instead of an itinerary
/// when the user asked a discovery question from the Plan Trip sheet.
struct AIRouting: Codable, Hashable {
    var requestedMode: String
    var resolvedMode: String
    var geoScope: String
    var deliverable: String
    var isRecommendation: Bool
    var radiusMiles: Double?
    var driveHours: Double?

    init(
        requestedMode: String = "",
        resolvedMode: String = "",
        geoScope: String = "",
        deliverable: String = "",
        isRecommendation: Bool = false,
        radiusMiles: Double? = nil,
        driveHours: Double? = nil
    ) {
        self.requestedMode = requestedMode
        self.resolvedMode = resolvedMode
        self.geoScope = geoScope
        self.deliverable = deliverable
        self.isRecommendation = isRecommendation
        self.radiusMiles = radiusMiles
        self.driveHours = driveHours
    }
}

/// What the proxy understood from the ask (length, dates, pace) and whether the plan met it.
/// Missing keys, nulls, and unexpected types become defaults so an older proxy
/// response — or a partial `partialIntent` — cannot fail the rest of the payload.
struct AITripIntent: Codable, Hashable {
    var days: Int?
    var startDate: String?
    var endDate: String?
    /// True when the user named a holiday but no dates, so the proxy picked a window.
    var datesAssumed: Bool
    var holiday: String?
    var pace: String?
    /// True when every requested day has stops; the app can skip its own refill.
    var satisfied: Bool
    var issues: [String]

    private enum CodingKeys: String, CodingKey {
        case days, startDate, endDate, datesAssumed, holiday, pace, satisfied, issues
    }

    init(
        days: Int? = nil,
        startDate: String? = nil,
        endDate: String? = nil,
        datesAssumed: Bool = false,
        holiday: String? = nil,
        pace: String? = nil,
        satisfied: Bool = false,
        issues: [String] = []
    ) {
        self.days = days
        self.startDate = startDate
        self.endDate = endDate
        self.datesAssumed = datesAssumed
        self.holiday = holiday
        self.pace = pace
        self.satisfied = satisfied
        self.issues = issues
    }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else {
            self.init()
            return
        }
        self.init(
            days: Self.lossy(Int.self, from: c, forKey: .days),
            startDate: Self.lossy(String.self, from: c, forKey: .startDate),
            endDate: Self.lossy(String.self, from: c, forKey: .endDate),
            datesAssumed: Self.lossy(Bool.self, from: c, forKey: .datesAssumed) ?? false,
            holiday: Self.lossy(String.self, from: c, forKey: .holiday),
            pace: Self.lossy(String.self, from: c, forKey: .pace),
            satisfied: Self.lossy(Bool.self, from: c, forKey: .satisfied) ?? false,
            issues: Self.lossy([String].self, from: c, forKey: .issues) ?? []
        )
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(days, forKey: .days)
        try c.encodeIfPresent(startDate, forKey: .startDate)
        try c.encodeIfPresent(endDate, forKey: .endDate)
        try c.encode(datesAssumed, forKey: .datesAssumed)
        try c.encodeIfPresent(holiday, forKey: .holiday)
        try c.encodeIfPresent(pace, forKey: .pace)
        try c.encode(satisfied, forKey: .satisfied)
        try c.encode(issues, forKey: .issues)
    }

    private static func lossy<T: Decodable>(
        _ type: T.Type,
        from container: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) -> T? {
        guard container.contains(key) else { return nil }
        if (try? container.decodeNil(forKey: key)) == true { return nil }
        return try? container.decode(T.self, forKey: key)
    }
}

/// Proxy answer shape. Unknown or non-string values decode as empty so an
/// older response without `mode` still loads.
struct AIProxyMode: Codable, Hashable {
    var rawValue: String

    init(rawValue: String) {
        self.rawValue = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    init(from decoder: Decoder) throws {
        // Every path delegates to init(rawValue:) so the struct is initialized
        // exactly once (mixing `rawValue = ...` with `self.init(...)` does not compile).
        var text = ""
        if let c = try? decoder.singleValueContainer(),
           (try? c.decodeNil()) != true,
           let decoded = try? c.decode(String.self) {
            text = decoded
        }
        self.init(rawValue: text)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(rawValue)
    }

    var isClarify: Bool {
        rawValue == "clarify" || rawValue == "clarification" || rawValue == "clarification_needed"
    }

    var isDiscovery: Bool {
        switch rawValue {
        case "discover", "discovery", "ideas", "idea", "recommendations", "recommendation",
             "places", "destination_discovery", "place_discovery", "options_list":
            return true
        default:
            return false
        }
    }

    var isItinerary: Bool {
        switch rawValue {
        case "itinerary", "trip", "create_trip", "full_itinerary", "plan":
            return true
        default:
            return false
        }
    }
}

struct AIClarificationOption: Codable, Hashable, Identifiable {
    var label: String
    var value: String

    var id: String { "\(label)\u{1}\(value)" }

    private enum CodingKeys: String, CodingKey {
        case label, value, text
    }

    init(label: String, value: String) {
        self.label = label
        self.value = value
    }

    /// "Something else" opens the free-text field instead of sending that label.
    var isCustomChoice: Bool {
        let labelKey = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let valueKey = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let sentinels: Set<String> = [
            "something else", "something different", "other", "custom",
            "type your own", "i'll type it", "ill type it"
        ]
        return valueKey.isEmpty || sentinels.contains(labelKey) || sentinels.contains(valueKey)
    }

    init(from decoder: Decoder) throws {
        // Keyed first. A failed keyed lookup does not consume the decoder, so a
        // string option can still decode. The reverse order drops object options.
        if let c = try? decoder.container(keyedBy: CodingKeys.self) {
            let label = Self.lossyString(c, .label) ?? Self.lossyString(c, .text) ?? ""
            let value = Self.lossyString(c, .value) ?? label
            let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
            self.init(
                label: trimmedLabel.isEmpty ? trimmedValue : trimmedLabel,
                value: trimmedValue.isEmpty ? trimmedLabel : trimmedValue
            )
            return
        }
        if let text = try? decoder.singleValueContainer().decode(String.self) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            self.init(label: trimmed, value: trimmed)
            return
        }
        self.init(label: "", value: "")
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(label, forKey: .label)
        try c.encode(value, forKey: .value)
    }

    private static func lossyString(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys
    ) -> String? {
        guard container.contains(key) else { return nil }
        if (try? container.decodeNil(forKey: key)) == true { return nil }
        return try? container.decode(String.self, forKey: key)
    }
}

struct AIClarificationQuestion: Codable, Hashable, Identifiable {
    var id: String
    var prompt: String
    var options: [AIClarificationOption]
    var allowsCustom: Bool

    private enum CodingKeys: String, CodingKey {
        case id, prompt, question, options, allowsCustom
    }

    init(id: String, prompt: String, options: [AIClarificationOption], allowsCustom: Bool) {
        self.id = id
        self.prompt = prompt
        self.options = options
        self.allowsCustom = allowsCustom
    }

    var isAskable: Bool {
        let trimmedID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else { return false }
        let usableOptions = options.contains { !$0.label.isEmpty || !$0.value.isEmpty }
        return usableOptions || allowsCustom
    }

    /// A typed answer is allowed when the proxy says so, or when an option is the
    /// "something else" chip that would otherwise have nowhere to go.
    var acceptsFreeText: Bool {
        allowsCustom || options.contains(where: \.isCustomChoice)
    }

    /// Custom text wins over a tapped chip. Empty means the question is still open.
    func resolvedValue(selection: String?, custom: String?) -> String? {
        let typed = custom?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !typed.isEmpty { return typed }
        let picked = selection?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return picked.isEmpty ? nil : picked
    }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else {
            self.init(id: "", prompt: "", options: [], allowsCustom: false)
            return
        }
        let id = (Self.lossyString(c, .id) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let prompt = (Self.lossyString(c, .prompt) ?? Self.lossyString(c, .question) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.init(
            id: id,
            prompt: prompt,
            options: Self.lossyOptions(c),
            allowsCustom: Self.lossyBool(c, .allowsCustom) ?? false
        )
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(prompt, forKey: .prompt)
        try c.encode(options, forKey: .options)
        try c.encode(allowsCustom, forKey: .allowsCustom)
    }

    private static func lossyString(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys
    ) -> String? {
        guard container.contains(key) else { return nil }
        if (try? container.decodeNil(forKey: key)) == true { return nil }
        return try? container.decode(String.self, forKey: key)
    }

    private static func lossyBool(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys
    ) -> Bool? {
        guard container.contains(key) else { return nil }
        if (try? container.decodeNil(forKey: key)) == true { return nil }
        if let value = try? container.decode(Bool.self, forKey: key) { return value }
        if let number = try? container.decode(Int.self, forKey: key) { return number != 0 }
        if let text = try? container.decode(String.self, forKey: key) {
            switch text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "true", "yes", "1": return true
            case "false", "no", "0": return false
            default: return nil
            }
        }
        return nil
    }

    private static func lossyOptions(_ container: KeyedDecodingContainer<CodingKeys>) -> [AIClarificationOption] {
        guard container.contains(.options) else { return [] }
        if (try? container.decodeNil(forKey: .options)) == true { return [] }
        if let options = try? container.decode([AIClarificationOption].self, forKey: .options) {
            return options.filter { !$0.label.isEmpty || !$0.value.isEmpty }
        }
        if let labels = try? container.decode([String].self, forKey: .options) {
            return labels
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { AIClarificationOption(label: $0, value: $0) }
        }
        return []
    }
}

/// `questions` may be an array, one object, or something older clients ignore.
struct AIClarificationQuestionBox: Codable, Hashable {
    var questions: [AIClarificationQuestion]

    init(questions: [AIClarificationQuestion]) {
        self.questions = questions.filter(\.isAskable)
    }

    init(from decoder: Decoder) throws {
        if var array = try? decoder.unkeyedContainer() {
            var parsed: [AIClarificationQuestion] = []
            while !array.isAtEnd {
                guard let nested = try? array.superDecoder() else { break }
                if let question = try? AIClarificationQuestion(from: nested) {
                    parsed.append(question)
                }
            }
            self.init(questions: parsed)
            return
        }
        if let one = try? AIClarificationQuestion(from: decoder) {
            self.init(questions: [one])
            return
        }
        self.init(questions: [])
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        for question in questions {
            try c.encode(question)
        }
    }
}

struct AIResponse: Codable {
    var intent: String
    var clarificationNeeded: Bool
    var clarificationPrompt: String
    var items: [PlanDayItem]
    var trip: AITripDraft?
    var alternatives: [AITripDraft]
    var routing: AIRouting?
    var tripIntent: AITripIntent?
    /// Classified answer shape (`clarify`, `discover`, …). Absent on older proxies.
    var mode: AIProxyMode?
    /// Structured follow-up questions. Absent on older proxies.
    var questions: AIClarificationQuestionBox?
    /// Whatever the proxy had already understood when it asked a question.
    var partialIntent: AITripIntent?

    init(
        intent: String = "",
        clarificationNeeded: Bool = false,
        clarificationPrompt: String = "",
        items: [PlanDayItem] = [],
        trip: AITripDraft? = nil,
        alternatives: [AITripDraft] = [],
        routing: AIRouting? = nil,
        tripIntent: AITripIntent? = nil,
        mode: AIProxyMode? = nil,
        questions: AIClarificationQuestionBox? = nil,
        partialIntent: AITripIntent? = nil
    ) {
        self.tripIntent = tripIntent
        self.mode = mode
        self.questions = questions
        self.partialIntent = partialIntent
        self.intent = intent
        self.clarificationNeeded = clarificationNeeded
        self.clarificationPrompt = clarificationPrompt
        self.items = items
        self.trip = trip
        self.alternatives = alternatives
        self.routing = routing
    }

    var clarificationQuestions: [AIClarificationQuestion] {
        questions?.questions.filter(\.isAskable) ?? []
    }

    /// A payload the sheet can show. Older responses still qualify via items, trip, or the legacy prompt.
    var hasDisplayableResult: Bool {
        !items.isEmpty
            || clarificationNeeded
            || trip != nil
            || !clarificationQuestions.isEmpty
            || mode?.isClarify == true
            || presentsDiscoveryIdeas
    }

    /// Destination and place ideas. Intent wins over the `requireItinerary` hint,
    /// including when the proxy still attaches a trip shell for older clients.
    var presentsDiscoveryIdeas: Bool {
        if !clarificationQuestions.isEmpty || mode?.isClarify == true { return false }
        if routing?.isRecommendation == true { return true }
        if mode?.isDiscovery == true { return true }
        if Self.isDiscoveryDeliverable(routing?.deliverable) { return true }
        if Self.isDiscoveryIntent(intent) { return true }
        return false
    }

    /// The proxy picked dates itself. Questions replace this; the sheet only
    /// mentions it when a trip is actually shown.
    var reportsAssumedDates: Bool {
        guard clarificationQuestions.isEmpty, mode?.isClarify != true else { return false }
        return (tripIntent ?? partialIntent)?.datesAssumed == true
    }

    var assumedHolidayName: String? {
        let name = (tripIntent ?? partialIntent)?.holiday?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? nil : name
    }

    private static func isDiscoveryDeliverable(_ raw: String?) -> Bool {
        switch raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "destinations", "stays", "restaurants", "activities", "mixed_places":
            return true
        default:
            return false
        }
    }

    private static func isDiscoveryIntent(_ raw: String) -> Bool {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "destination_discovery", "place_discovery", "stay_recommendations",
             "restaurant_recommendations", "activity_recommendations", "options_list":
            return true
        default:
            return false
        }
    }
}

enum TripStacksAIError: LocalizedError {
    case invalidResponse
    case http(status: Int, body: String)

    /// Short code from the API `{ "error": "..." }` payload when present.
    var serverErrorCode: String? {
        guard case let .http(_, body) = self else { return nil }
        return Self.parseServerError(from: body)
    }

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Invalid response from server."
        case .http(let status, let body):
            if let code = Self.parseServerError(from: body) {
                return code
            }
            if body.isEmpty {
                return "Server error (\(status))."
            }
            // Never surface raw upstream payloads (can be huge / escaped JSON).
            return "Server error (\(status))."
        }
    }

    private static func parseServerError(from body: String) -> String? {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = trimmed.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = obj["error"] as? String
        else { return nil }
        let code = error.trimmingCharacters(in: .whitespacesAndNewlines)
        return code.isEmpty ? nil : code
    }
}

enum AIDayMapping {
    /// Maps AI dayIndex / dayLabel onto concrete day UUIDs.
    static func assignDayIDs(
        to items: [PlanDayItem],
        dayOptions: [DayOption],
        defaultDayID: UUID?
    ) -> [PlanDayItem] {
        let nonIdeas = dayOptions.filter { !$0.isParkedIdeas }
        let fallback = defaultDayID ?? nonIdeas.first?.id ?? dayOptions.first?.id

        return items.map { item in
            var updated = item
            if updated.dayID != nil { return updated }

            if let index = updated.dayIndex, index >= 0, index < nonIdeas.count {
                updated.dayID = nonIdeas[index].id
                return updated
            }

            let label = updated.dayLabel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !label.isEmpty,
               let match = nonIdeas.first(where: {
                   $0.title.lowercased().contains(label) || label.contains($0.title.lowercased())
               }) {
                updated.dayID = match.id
                return updated
            }

            updated.dayID = fallback
            return updated
        }
    }

    static func inferredDayCount(from text: String) -> Int? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }

        let patterns = [
            #"\b(\d{1,2})\s*-?\s*days?\b"#,
            #"\b(\d{1,2})\s+day\s+trip\b"#,
            #"\bplan\s+a\s+(\d{1,2})\s+day\b"#,
            #"\bfor\s+(\d{1,2})\s+days?\b"#,
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
               let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
               match.numberOfRanges > 1,
               let range = Range(match.range(at: 1), in: raw),
               let value = Int(raw[range]),
               (1...30).contains(value) {
                return value
            }
        }
        if raw.range(of: #"\bweekend\b"#, options: .regularExpression) != nil { return 3 }
        if raw.range(of: #"\bweek\b"#, options: .regularExpression) != nil,
           raw.range(of: #"\bweekend\b"#, options: .regularExpression) == nil {
            return 7
        }
        return nil
    }

    static func resolvedDayCount(for trip: AITripDraft, promptText: String) -> Int {
        if trip.isDatesSet,
           let start = Self.parseISODate(trip.startDate),
           let end = Self.parseISODate(trip.endDate),
           end >= start {
            let days = (AITripDraft.utcCalendar.dateComponents([.day], from: start, to: end).day ?? 0) + 1
            return min(max(days, 1), 30)
        }
        if let extracted = extractTripDateRange(from: promptText) {
            return resolvedDayCount(
                for: AITripDraft(isDatesSet: true, startDate: extracted.start, endDate: extracted.end),
                promptText: promptText
            )
        }
        let inferred = inferredDayCount(from: promptText) ?? 0
        return min(max(max(trip.unscheduledDaysCount, inferred), 1), 30)
    }

    /// Item floor that can finish inside one Gemini response (long trips still get 8–12, not 22).
    static func completableItemCount(dayCount: Int) -> Int {
        let days = min(max(dayCount, 1), 30)
        return max(8, min(days + 4, 12))
    }

    /// Spread day-scoped activities across 0…dayCount-1 when the model collapsed onto day 0.
    static func spreadCreateTripItems(_ items: [PlanDayItem], dayCount: Int) -> [PlanDayItem] {
        let n = min(max(dayCount, 1), 30)
        guard n >= 2, !items.isEmpty else { return items }

        var updated = items.map { item -> PlanDayItem in
            var copy = item
            if copy.dayIndex == nil {
                copy.dayIndex = dayIndex(fromLabel: copy.dayLabel)
            }
            if let index = copy.dayIndex {
                copy.dayIndex = min(max(index, 0), n - 1)
                if copy.dayLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    copy.dayLabel = "Day \((copy.dayIndex ?? 0) + 1)"
                }
            }
            return copy
        }

        func isHotel(_ item: PlanDayItem) -> Bool {
            item.kind == .activity && item.category.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "hotel"
        }
        func isDayScoped(_ item: PlanDayItem) -> Bool {
            item.kind == .activity && !isHotel(item)
        }

        let dayScoped = updated.filter(isDayScoped)
        guard !dayScoped.isEmpty else { return updated }

        let covered = Set(dayScoped.compactMap { item -> Int? in
            guard let index = item.dayIndex, (0..<n).contains(index) else { return nil }
            return index
        })
        let allOnFirst = dayScoped.allSatisfy { ($0.dayIndex ?? 0) == 0 }
        let minCoverage = min(n, max(2, Int(ceil(Double(n) * 0.6))))
        guard allOnFirst || covered.count < minCoverage else { return updated }

        var slot = 0
        for idx in updated.indices {
            let item = updated[idx]
            if item.kind == .checklist || item.kind == .reminder || isHotel(item) {
                updated[idx].dayIndex = 0
                updated[idx].dayLabel = "Day 1"
                continue
            }
            guard isDayScoped(item) else {
                if updated[idx].dayIndex == nil {
                    updated[idx].dayIndex = 0
                    updated[idx].dayLabel = "Day 1"
                }
                continue
            }
            let dayIndex = slot % n
            updated[idx].dayIndex = dayIndex
            updated[idx].dayLabel = "Day \(dayIndex + 1)"
            slot += 1
        }
        return updated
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

    private static func parseISODate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyy-MM-dd"
        return df.date(from: raw)
    }

    private static func formatISODate(_ date: Date) -> String {
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }

    /// Deterministic date-range extraction (ISO or month/day phrases like "December 23 – January 1").
    static func extractTripDateRange(from text: String, reference: Date = Date()) -> (start: String, end: String)? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        let today = calendar.startOfDay(for: reference)

        func rollUpcoming(start: Date, end: Date) -> (Date, Date) {
            var s = calendar.startOfDay(for: start)
            var e = calendar.startOfDay(for: end)
            while e < s {
                e = calendar.date(byAdding: .year, value: 1, to: e) ?? e
            }
            var guardCount = 0
            while e < today, guardCount < 10 {
                s = calendar.date(byAdding: .year, value: 1, to: s) ?? s
                e = calendar.date(byAdding: .year, value: 1, to: e) ?? e
                guardCount += 1
            }
            return (s, e)
        }

        if let regex = try? NSRegularExpression(
            pattern: #"\b(\d{4}-\d{2}-\d{2})\s*(?:to|through|thru|until|-|–|—)\s*(\d{4}-\d{2}-\d{2})\b"#,
            options: .caseInsensitive
        ),
           let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
           let r1 = Range(match.range(at: 1), in: raw),
           let r2 = Range(match.range(at: 2), in: raw),
           let start = parseISODate(String(raw[r1])),
           let end = parseISODate(String(raw[r2])) {
            let rolled = rollUpcoming(start: start, end: end)
            return (formatISODate(rolled.0), formatISODate(rolled.1))
        }

        let months = "january|jan|february|feb|march|mar|april|apr|may|june|jun|july|jul|august|aug|september|sep|sept|october|oct|november|nov|december|dec"
        let pattern =
            #"\b("# + months + #")\s+(\d{1,2})(?:st|nd|rd|th)?(?:,?\s*(\d{4}))?"# +
            #"\s*(?:to|through|thru|until|-|–|—)\s*"# +
            #"("# + months + #")\s+(\d{1,2})(?:st|nd|rd|th)?(?:,?\s*(\d{4}))?\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              match.numberOfRanges >= 6,
              let m1 = Range(match.range(at: 1), in: raw),
              let d1 = Range(match.range(at: 2), in: raw),
              let m2 = Range(match.range(at: 4), in: raw),
              let d2 = Range(match.range(at: 5), in: raw),
              let startDay = Int(raw[d1]),
              let endDay = Int(raw[d2]),
              let startMonth = monthIndex(String(raw[m1])),
              let endMonth = monthIndex(String(raw[m2])) else { return nil }

        let y1Range = Range(match.range(at: 3), in: raw)
        let y2Range = Range(match.range(at: 6), in: raw)
        let y1 = y1Range.flatMap { Int(raw[$0]) }
        let y2 = y2Range.flatMap { Int(raw[$0]) }
        let refYear = calendar.component(.year, from: today)

        var startYear = y1 ?? refYear
        var endYear = y2 ?? startYear
        if y2 == nil, endMonth < startMonth {
            endYear = startYear + 1
        }

        var startComps = DateComponents(year: startYear, month: startMonth, day: startDay)
        var endComps = DateComponents(year: endYear, month: endMonth, day: endDay)
        if y1 == nil, y2 == nil {
            startComps.year = refYear
            endComps.year = endMonth < startMonth ? refYear + 1 : refYear
        }
        guard let start = calendar.date(from: startComps),
              let end = calendar.date(from: endComps) else { return nil }
        let rolled = rollUpcoming(start: start, end: end)
        return (formatISODate(rolled.0), formatISODate(rolled.1))
    }

    private static func monthIndex(_ name: String) -> Int? {
        let key = name.lowercased()
        let map: [String: Int] = [
            "january": 1, "jan": 1, "february": 2, "feb": 2, "march": 3, "mar": 3,
            "april": 4, "apr": 4, "may": 5, "june": 6, "jun": 6, "july": 7, "jul": 7,
            "august": 8, "aug": 8, "september": 9, "sep": 9, "sept": 9,
            "october": 10, "oct": 10, "november": 11, "nov": 11, "december": 12, "dec": 12,
        ]
        return map[key]
    }

    /// Count of venue activities MapKit failed to resolve.
    static func unresolvedVenueCount(_ items: [PlanDayItem]) -> Int {
        items.filter(\.isLocationUnresolved).count
    }

    static func needsLocationRefill(_ items: [PlanDayItem]) -> Bool {
        let venues = items.filter {
            $0.kind == .activity || $0.kind == .place
        }
        guard venues.count >= 2 else { return unresolvedVenueCount(items) >= 1 && venues.count == 1 }
        let unresolved = unresolvedVenueCount(items)
        return unresolved >= max(2, Int(ceil(Double(venues.count) * 0.4)))
    }

    /// Pull an explicit stay from prompts like "staying at The Plaza".
    static func extractNamedStay(from text: String) -> String? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let patterns = [
            #"\b(?:staying|stay(?:ing)?|booked|book(?:ed)?|checking\s+in)\s+(?:at|in)\s+((?:the\s+)?[A-Za-z0-9][^.\n,]{2,80})"#,
            #"\b(?:hotel|resort|inn|lodge|suites?)\s*[:\-–]\s+((?:the\s+)?[A-Za-z0-9][^.\n,]{2,80})"#,
            #"\bat\s+((?:the\s+)?[A-Za-z][^.\n,]{2,60}\b(?:Hotel|Resort|Inn|Lodge|Suites?|House|Palace|Ritz|Hyatt|Marriott|Hilton|Fairmont|Four Seasons))\b"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                  let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
                  match.numberOfRanges > 1,
                  let range = Range(match.range(at: 1), in: raw) else { continue }
            let name = String(raw[range])
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'”’")))
            if name.count >= 3 { return name }
        }
        return nil
    }

    /// Force the user's named hotel into seed items (replace invented stays).
    static func applyNamedStay(
        _ items: [PlanDayItem],
        fromPrompt text: String,
        destination: String,
        clearCoordinatesWhenRenaming: Bool = true
    ) -> [PlanDayItem] {
        guard let stayName = extractNamedStay(from: text) else { return items }
        let dest = destination.trimmingCharacters(in: .whitespacesAndNewlines)
        let location = dest.isEmpty ? stayName : "\(stayName), \(dest)"

        func isHotel(_ item: PlanDayItem) -> Bool {
            item.kind == .activity &&
            item.category.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "hotel"
        }

        let hotels = items.filter(isHotel)
        if !hotels.isEmpty {
            return items.map { item in
                guard isHotel(item) else { return item }
                var copy = item
                let alreadyNamed =
                    copy.title.localizedCaseInsensitiveContains(stayName) ||
                    copy.location.localizedCaseInsensitiveContains(stayName)
                copy.title = stayName
                copy.location = location
                copy.category = "hotel"
                if copy.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    copy.notes = "Your stay"
                }
                if clearCoordinatesWhenRenaming, !alreadyNamed {
                    copy.latitude = nil
                    copy.longitude = nil
                    copy.photoData = nil
                }
                return copy
            }
        }

        let hotel = PlanDayItem(
            kind: .activity,
            dayIndex: 0,
            dayLabel: "Day 1",
            title: stayName,
            location: location,
            notes: "Your stay",
            confidence: 0.95,
            sourceSnippet: stayName,
            category: "hotel"
        )
        return [hotel] + items
    }
}

extension PlaceType {
    static func fromAICategory(_ raw: String) -> PlaceType {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return PlaceType(rawValue: key) ?? .other
    }
}

extension PlanDayItem {
    /// Treat API `kind: "place"` as an activity-shaped item carrying `category`.
    static func normalizingPlaceKind(_ item: PlanDayItem) -> PlanDayItem {
        var copy = item
        if copy.kind == .activity, copy.category.isEmpty == false {
            return copy
        }
        return copy
    }
}
