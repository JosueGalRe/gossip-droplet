import DroppyKit
import Foundation
import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

/// A short summary of a long list of notifications by Apple Intelligence's on-device model; nothing leaves the Mac.
/// Only on a Mac that has the model (macOS 26 or later, Apple Intelligence on); elsewhere the button never shows.
enum NotificationSummary {
    /// A list this long or longer offers a summary.
    static let minimumCount = 4

    /// What was summarized and what came back; `text` is nil while the model runs.
    struct State: Equatable {
        let keys: [String]
        var text: String?
    }

    @MainActor static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) { return SystemLanguageModel.default.isAvailable }
        #endif
        return false
    }

    /// One line per notification, newest first, cut so the prompt stays well inside the model's small context.
    static func prompt(_ lines: [String]) -> String {
        lines.prefix(40).map { "- " + String($0.prefix(200)) }.joined(separator: "\n")
    }

    static func summarize(_ lines: [String]) async -> String? {
        #if canImport(FoundationModels)
        guard #available(macOS 26, *) else { return nil }
        let session = LanguageModelSession(instructions: """
            You summarize phone notifications for the person who received them. Write one or two short sentences \
            that say what happened and what needs their attention, in the language most of the notifications are \
            written in. No preamble, no list, no quotes.
            """)
        // A refusal or a list too long for the model's context leaves the list as it was.
        let text = try? await session.respond(to: prompt(lines)).content.trimmingCharacters(in: .whitespacesAndNewlines)
        return text?.isEmpty == false ? text : nil
        #else
        return nil
        #endif
    }
}

/// The sparkles button in a long list's header; a spinner while the model runs, nothing once the summary shows.
struct SummarizeButton: View {
    @ObservedObject var droplet: GossipDroplet
    let id: String
    let keys: [String]
    let lines: () -> [String]

    var body: some View {
        if keys.count >= NotificationSummary.minimumCount, NotificationSummary.isAvailable {
            let state = droplet.summary(for: id, keys: keys)
            if state == nil {
                Button { droplet.summarize(id: id, keys: keys, lines: lines()) } label: { Image(systemName: "sparkles") }
                    .buttonStyle(DroppyWashCircleButtonStyle(diameter: DroppyWashSize.row))
                    .help("Summarize with Apple Intelligence")
                    .accessibilityLabel("Summarize with Apple Intelligence")
                    .transition(DroppyTransition.element)
            } else if state?.text == nil {
                ProgressView().controlSize(.mini)
                    .frame(width: DroppyWashSize.row, height: DroppyWashSize.row)
                    .transition(DroppyTransition.element)
            }
        }
    }
}

/// The summary under a list's header, until the list changes.
struct SummaryText: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DroppySpacing.xsm) {
            Image(systemName: "sparkles").font(.system(size: 10, weight: .medium))
            Text(text)
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
        .padding(.horizontal, DroppySpacing.xs)
        .accessibilityElement(children: .combine)
        .transition(DroppyTransition.element)
    }
}
