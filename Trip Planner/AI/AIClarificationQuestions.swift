import SwiftUI

/// Inline clarifying questions for Plan Trip. Chips are plain liquid glass:
/// no glow and no card stroke. A free-text field appears when the proxy allows one.
struct AIClarificationQuestionsView: View {
    let questions: [AIClarificationQuestion]
    @Binding var selections: [String: String]
    @Binding var customText: [String: String]
    var onCommit: ([String: String]) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var customFocus: String?

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            ForEach(questions) { question in
                questionBlock(question)
            }
            if showsContinue {
                continueButton
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var showsContinue: Bool {
        questions.count > 1 || questions.contains(where: \.acceptsFreeText)
    }

    private var resolvedAnswers: [String: String]? {
        var answers: [String: String] = [:]
        for question in questions {
            guard let value = question.resolvedValue(
                selection: selections[question.id],
                custom: customText[question.id]
            ) else { return nil }
            answers[question.id] = value
        }
        return answers
    }

    @ViewBuilder
    private func questionBlock(_ question: AIClarificationQuestion) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            if !question.prompt.isEmpty {
                Text(question.prompt)
                    .font(.app(15, weight: .semibold))
                    .foregroundStyle(AppColor.textStrong)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !question.options.isEmpty {
                AIChipFlowLayout(spacing: AppSpacing.xs, lineSpacing: AppSpacing.xs) {
                    ForEach(Array(question.options.enumerated()), id: \.offset) { _, option in
                        optionChip(option, question: question)
                    }
                }
            }

            if question.acceptsFreeText {
                customField(question)
            }
        }
    }

    private func optionChip(_ option: AIClarificationOption, question: AIClarificationQuestion) -> some View {
        let selected = isSelected(option, question: question)
        return Button {
            Haptics.bump()
            if option.isCustomChoice {
                selections[question.id] = nil
                customFocus = question.id
                return
            }
            customText[question.id] = ""
            selections[question.id] = option.value.isEmpty ? option.label : option.value
            commitIfReady(feedback: false)
        } label: {
            Text(option.label)
                .font(.app(15, weight: .medium))
                .foregroundStyle(selected ? selectedForeground : AppColor.textStrong)
                .padding(.horizontal, AppSpacing.md)
                .padding(.vertical, AppSpacing.xs)
                .background {
                    if selected {
                        Capsule(style: .continuous)
                            .fill(AppColor.textStrong)
                    }
                }
                .modifier(PlainGlassBackground(shape: Capsule(style: .continuous), enabled: !selected))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func customField(_ question: AIClarificationQuestion) -> some View {
        TextField("Type your own", text: customBinding(question.id))
            .font(.appBody)
            .foregroundStyle(AppColor.textStrong)
            .focused($customFocus, equals: question.id)
            .submitLabel(.continue)
            .onSubmit { commitIfReady(feedback: true) }
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.sm)
            .modifier(PlainGlassBackground(
                shape: RoundedRectangle(cornerRadius: 22, style: .continuous),
                enabled: true
            ))
            .accessibilityLabel(question.prompt.isEmpty ? "Your own answer" : question.prompt)
    }

    private var continueButton: some View {
        let ready = resolvedAnswers != nil
        return Button {
            commitIfReady(feedback: true)
        } label: {
            Text("Continue")
                .font(.app(15, weight: .semibold))
                .foregroundStyle(AppColor.textStrong)
                .frame(maxWidth: .infinity)
                .padding(.vertical, AppSpacing.sm)
                .modifier(PlainGlassBackground(shape: Capsule(style: .continuous), enabled: true))
        }
        .buttonStyle(.plain)
        .disabled(!ready)
        .opacity(ready ? 1 : 0.45)
        .accessibilityHint(ready ? "Sends your answers" : "Choose an answer first")
    }

    private var selectedForeground: Color {
        colorScheme == .dark ? Color(hex: 0x171717) : Color.white
    }

    private func isSelected(_ option: AIClarificationOption, question: AIClarificationQuestion) -> Bool {
        let custom = customText[question.id]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard custom.isEmpty else { return false }
        let picked = selections[question.id]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !picked.isEmpty else { return false }
        let value = option.value.isEmpty ? option.label : option.value
        return picked == value
    }

    private func customBinding(_ id: String) -> Binding<String> {
        Binding(
            get: { customText[id] ?? "" },
            set: { newValue in
                customText[id] = newValue
                let typed = !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if typed, selections[id] != nil {
                    selections[id] = nil
                }
            }
        )
    }

    private func commitIfReady(feedback: Bool) {
        guard let answers = resolvedAnswers else { return }
        if feedback { Haptics.bump() }
        onCommit(answers)
    }
}

/// Plain glass, no stroke and no shadow. Matches the prompt field's glass on iOS 26.
struct PlainGlassBackground<S: InsettableShape>: ViewModifier {
    var shape: S
    var enabled: Bool

    func body(content: Content) -> some View {
        if !enabled {
            content
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(.ultraThinMaterial, in: shape)
        }
    }
}

struct AIChipFlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let proposed = proposal.width ?? .greatestFiniteMagnitude
        let rows = rows(maxWidth: proposed, subviews: subviews)
        let height = rows.reduce(CGFloat(0)) { partial, row in
            partial + (row.map(\.size.height).max() ?? 0)
        } + lineSpacing * CGFloat(max(rows.count - 1, 0))
        let width = proposed.isFinite ? proposed : (rows.first?.reduce(CGFloat(0)) { $0 + $1.size.width } ?? 0)
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = rows(maxWidth: bounds.width, subviews: subviews)
        var y = bounds.minY
        for row in rows {
            var x = bounds.minX
            let rowHeight = row.map(\.size.height).max() ?? 0
            for item in row {
                subviews[item.index].place(
                    at: CGPoint(x: x, y: y + (rowHeight - item.size.height) / 2),
                    proposal: ProposedViewSize(width: item.size.width, height: item.size.height)
                )
                x += item.size.width + spacing
            }
            y += rowHeight + lineSpacing
        }
    }

    private struct Item {
        var index: Int
        var size: CGSize
    }

    private func rows(maxWidth: CGFloat, subviews: Subviews) -> [[Item]] {
        var rows: [[Item]] = [[]]
        var rowWidth: CGFloat = 0
        let limit = maxWidth.isFinite ? maxWidth : .greatestFiniteMagnitude
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            let nextWidth = rowWidth == 0 ? size.width : rowWidth + spacing + size.width
            if nextWidth > limit, rowWidth > 0 {
                rows.append([])
                rowWidth = 0
            }
            rows[rows.count - 1].append(Item(index: index, size: size))
            rowWidth = rowWidth == 0 ? size.width : rowWidth + spacing + size.width
        }
        return rows.filter { !$0.isEmpty }
    }
}
