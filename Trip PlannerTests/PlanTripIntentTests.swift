import Foundation
import Testing
@testable import Trip_Planner

/// Plan Trip intent: older proxy payloads still decode, discovery stays ideas,
/// and clarifying questions round-trip into `clarificationAnswers`.
@MainActor
struct PlanTripIntentTests {
    private func decode(_ json: String) throws -> AIResponse {
        try JSONDecoder().decode(AIResponse.self, from: Data(json.utf8))
    }

    private func envelope(_ extra: String = "") -> String {
        let suffix = extra.isEmpty ? "" : ",\(extra)"
        return """
        {"intent":"full_itinerary","clarificationNeeded":false,"clarificationPrompt":"","items":[],"alternatives":[]\(suffix)}
        """
    }

    @Test func olderResponseDecodesWithoutTripIntent() throws {
        let response = try decode(envelope())
        #expect(response.tripIntent == nil)
        #expect(response.partialIntent == nil)
        #expect(response.mode == nil)
        #expect(response.clarificationQuestions.isEmpty)
        #expect(response.hasDisplayableResult == false)
        #expect(!response.presentsDiscoveryIdeas)
        #expect(!response.reportsAssumedDates)
    }

    @Test func tripIntentDefaultsWhenFieldsAreMissingOrMistyped() throws {
        let response = try decode(envelope(#"""
        "tripIntent":{"satisfied":"yes","datesAssumed":1,"days":"three","issues":"nope","holiday":null}
        """#))
        let intent = try #require(response.tripIntent)
        #expect(intent.satisfied == false)
        #expect(intent.datesAssumed == false)
        #expect(intent.days == nil)
        #expect(intent.issues.isEmpty)
        #expect(intent.holiday == nil)
        #expect(response.intent == "full_itinerary")
    }

    @Test func garbageTripIntentDoesNotFailTheResponse() throws {
        let response = try decode(envelope(#""tripIntent":"soon""#))
        #expect(response.tripIntent?.satisfied == false)
        #expect(response.intent == "full_itinerary")
    }

    @Test func clarifyQuestionsDecodeAndBlockAssumedDateCopy() throws {
        let response = try decode(envelope(#"""
        "mode":"clarify",
        "partialIntent":{"holiday":"the holidays","datesAssumed":true,"satisfied":false,"issues":[]},
        "questions":[{
          "id":"holiday",
          "prompt":"Which holidays?",
          "allowsCustom":"true",
          "options":[
            {"label":"Christmas to New Year's","value":"christmas_new_year"},
            "Thanksgiving",
            {"label":"Something else","value":"other"},
            12
          ]
        }]
        """#))
        #expect(response.mode?.isClarify == true)
        #expect(!response.presentsDiscoveryIdeas)
        #expect(!response.reportsAssumedDates)
        let question = try #require(response.clarificationQuestions.first)
        #expect(question.id == "holiday")
        #expect(question.prompt == "Which holidays?")
        #expect(question.allowsCustom)
        #expect(question.options.map(\.label) == ["Christmas to New Year's", "Thanksgiving", "Something else"])
        #expect(question.options[1].value == "Thanksgiving")
        #expect(!question.options[0].isCustomChoice)
        #expect(question.options[2].isCustomChoice)
        #expect(question.resolvedValue(selection: "christmas_new_year", custom: "  ") == "christmas_new_year")
        #expect(question.resolvedValue(selection: "christmas_new_year", custom: "Hanukkah") == "Hanukkah")
    }

    @Test func junkQuestionEntriesAreSkipped() throws {
        let response = try decode(envelope(#"""
        "questions":["nope",{"prompt":"Missing id","options":["A"]},{"id":"when","prompt":"When?","options":["This weekend"]}]
        """#))
        #expect(response.clarificationQuestions.map(\.id) == ["when"])
    }

    @Test func discoveryIntentShowsIdeasEvenWithATripShell() throws {
        let response = try decode(#"""
        {"intent":"destination_discovery","clarificationNeeded":false,"clarificationPrompt":"","items":[],"alternatives":[],
         "routing":{"requestedMode":"create_trip","resolvedMode":"create_trip","geoScope":"origin_radius","deliverable":"destinations","isRecommendation":true},
         "trip":{"name":"Nearby","destination":"Nearby","isDatesSet":false,"unscheduledDaysCount":3,"summary":"","confidence":0.4}}
        """#)
        #expect(response.presentsDiscoveryIdeas)
        #expect(response.trip != nil)
    }

    @Test func explicitItineraryIsNotIdeas() throws {
        let response = try decode(envelope(#"""
        "mode":"itinerary",
        "routing":{"requestedMode":"create_trip","resolvedMode":"create_trip","geoScope":"named_destination","deliverable":"full_itinerary","isRecommendation":false}
        """#))
        #expect(!response.presentsDiscoveryIdeas)
    }

    @Test func assumedDatesStayAvailableWhenTheProxyDidNotAsk() throws {
        let response = try decode(envelope(#"""
        "tripIntent":{"datesAssumed":true,"holiday":"Christmas","satisfied":true,"startDate":"2026-12-24","endDate":"2026-12-26","issues":[]}
        """#))
        #expect(response.reportsAssumedDates)
        #expect(response.assumedHolidayName == "Christmas")
        #expect(response.tripIntent?.satisfied == true)
        let note = AIReplyCopy.assumedHolidayDatesNote(start: "2026-12-24", end: "2026-12-26", holiday: "Christmas")
        #expect(note.contains("for Christmas"))
        #expect(note.contains("change the dates anytime"))
        #expect(note.contains("24"))
        #expect(note.contains("26"))
        #expect(!note.contains("2026-12-24"))
        let fallback = AIReplyCopy.assumedHolidayDatesNote(start: "soon", end: "later", holiday: " ")
        #expect(fallback == "I picked soon to later for the holidays; change the dates anytime.")
    }

    @Test func assumedDateNoteAppendsWhenTheSummaryIsEmpty() {
        let drafted = AIReplyCopy.createTrip(
            trip: AITripDraft(destination: "Rome"),
            itemCount: 2,
            assumedDatesNote: "I picked soon to later for the holidays; change the dates anytime."
        )
        #expect(drafted.contains("drafted a trip to Rome with 2 starter ideas."))
        #expect(drafted.hasSuffix("I picked soon to later for the holidays; change the dates anytime."))

        let summary = AIReplyCopy.createTrip(
            trip: AITripDraft(summary: "A week in Rome."),
            itemCount: 4
        )
        #expect(summary == "A week in Rome.")
    }

    @Test func planTripRequestOmitsEmptyHintsAndSendsAnswers() throws {
        let plan = AIRequest(
            mode: .createTrip,
            text: "Plan the holidays",
            rawText: "Plan the holidays",
            requireItinerary: true,
            clarificationAnswers: ["holiday": "christmas_new_year"]
        )
        let planJSON = try jsonObject(plan)
        #expect(planJSON["requireItinerary"] as? Bool == true)
        #expect(planJSON["mode"] as? String == "create_trip")
        #expect(planJSON["rawText"] as? String == "Plan the holidays")
        let answers = planJSON["clarificationAnswers"] as? [String: Any]
        #expect(answers?["holiday"] as? String == "christmas_new_year")
        #expect(planJSON["userLocation"] is NSNull)

        let day = AIRequest(mode: .planDay, text: "Add a museum")
        let dayJSON = try jsonObject(day)
        #expect(dayJSON["mode"] as? String == "plan_day")
        #expect(dayJSON["requireItinerary"] == nil)
        #expect(dayJSON["clarificationAnswers"] == nil)
        #expect(dayJSON["userLocation"] is NSNull)
        #expect(dayJSON["rawText"] is NSNull)
    }

    private func jsonObject(_ request: AIRequest) throws -> [String: Any] {
        let data = try JSONEncoder().encode(request)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
