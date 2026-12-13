import Foundation

/// Plan Trip presentation: stay on the trip review, never the Places tab.
enum PlanTripFlow {
    /// A trip the Plan Trip sheet can review. Discovery ideas still produce a
    /// trip draft (from the proxy shell, or synthesized from the picks / prompt)
    /// instead of `AIPlacesReviewView`.
    static func tripDraft(from response: AIResponse, prompt: String) -> AITripDraft? {
        if let trip = response.trip {
            let destination = trip.destination.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = trip.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !destination.isEmpty || !name.isEmpty {
                return trip
            }
        }
        return synthesizedTrip(
            from: response.items,
            prompt: prompt,
            intent: response.tripIntent ?? response.partialIntent
        )
    }

    static func synthesizedTrip(
        from items: [PlanDayItem],
        prompt: String,
        intent: AITripIntent? = nil
    ) -> AITripDraft? {
        let destination = destinationLabel(from: items, prompt: prompt)
        guard !destination.isEmpty else { return nil }
        let days = min(
            max(intent?.days ?? AIDayMapping.inferredDayCount(from: prompt) ?? 3, 1),
            30
        )
        var draft = AITripDraft(
            name: destination,
            destination: destination,
            isDatesSet: false,
            unscheduledDaysCount: days,
            summary: "I’ve drafted a trip to \(destination).",
            confidence: 0.4
        )
        if let range = AIDayMapping.extractTripDateRange(from: prompt) {
            draft.isDatesSet = true
            draft.startDate = range.start
            draft.endDate = range.end
            draft.unscheduledDaysCount = 0
        } else if let start = intent?.startDate, let end = intent?.endDate,
                  !start.isEmpty, !end.isEmpty {
            draft.isDatesSet = true
            draft.startDate = start
            draft.endDate = end
            draft.unscheduledDaysCount = 0
        }
        return draft
    }

    /// Chip selections plus optional custom text typed in the main send bar.
    static func clarificationAnswers(
        questions: [AIClarificationQuestion],
        selections: [String: String],
        sourcePrompt: String,
        composerText: String
    ) -> [String: String]? {
        guard !questions.isEmpty else { return nil }
        let source = sourcePrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        let typedCustom = (visible.isEmpty || visible == source) ? "" : visible
        var answers: [String: String] = [:]
        for question in questions {
            let selection = selections[question.id]
            let custom: String? = {
                guard question.acceptsFreeText, !typedCustom.isEmpty else { return nil }
                if questions.count == 1 { return typedCustom }
                let picked = selection?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return picked.isEmpty ? typedCustom : nil
            }()
            guard let value = question.resolvedValue(selection: selection, custom: custom) else {
                return nil
            }
            answers[question.id] = value
        }
        return answers
    }

    /// Venue items from a discovery payload become trip stops, not Places library rows.
    static func venuesAsTripStops(_ items: [PlanDayItem]) -> [PlanDayItem] {
        items.map { item in
            var copy = item
            if copy.kind == .place { copy.kind = .activity }
            copy.include = true
            if copy.sourceSnippet.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                copy.sourceSnippet = copy.title
            }
            return copy
        }
    }

    private static func destinationLabel(from items: [PlanDayItem], prompt: String) -> String {
        let fromLocation = items
            .map { $0.location.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        if let fromLocation { return fromLocation }
        let fromTitle = items
            .map { $0.title.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        if let fromTitle { return fromTitle }
        return cityGuess(from: prompt)
    }

    private static func cityGuess(from prompt: String) -> String {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if let extracted = AIPlaceFinderAnchor.extractDestination(from: trimmed) {
            return extracted
        }
        return ""
    }
}
