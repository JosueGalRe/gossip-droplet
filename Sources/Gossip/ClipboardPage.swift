import DroppyKit
import SwiftUI

/// What was copied on the phone, pinned first and then newest, from Gossip's clipboard history on this Mac. A click
/// puts it back on the clipboard.
struct ClipboardPage: View {
    @ObservedObject var droplet: GossipDroplet
    let context: ShelfWidgetContext
    @Environment(\.pageBodyHeight) private var pageBodyHeight

    var body: some View {
        let entries = droplet.clipboardHistory
        if entries.isEmpty {
            Message(text: droplet.clipboardHistoryEnabled ? "Nothing copied on the phone yet" : "Clipboard history is off in Gossip")
        } else if context.isCompact {
            // Narrow: the newest that fit, and the way to the rest.
            let fit = GossipDroplet.listRows(entries.count, fitting: pageBodyHeight)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(entries.prefix(fit.rows)) { ClipboardRow(droplet: droplet, entry: $0, now: Date()) }
                if fit.seeAll {
                    SeeAllButton(count: entries.count) { droplet.reveal(.clipboard) }
                        .padding(.horizontal, DroppySpacing.xs)
                        .padding(.top, 2)
                }
            }
        } else {
            TimelineView(.periodic(from: .now, by: 60)) { timeline in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(entries) { ClipboardRow(droplet: droplet, entry: $0, now: timeline.date) }
                    }
                }
            }
        }
    }
}

/// The copy on one line and when it was made; the copy glyph under the pointer.
private struct ClipboardRow: View {
    @ObservedObject var droplet: GossipDroplet
    let entry: ClipboardEntry
    let now: Date
    @State private var hovering = false

    var body: some View {
        Button { droplet.copy(entry) } label: {
            HStack(spacing: DroppySpacing.sm) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(entry.preview)
                        .font(.system(size: 12))
                        .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                    HStack(spacing: 4) {
                        if entry.pinned { Image(systemName: "pin.fill").font(.system(size: 9)) }
                        Text(RelativeTime.short(Date(timeIntervalSince1970: entry.date), now: now)).monospacedDigit()
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if hovering {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                }
            }
            .padding(.horizontal, DroppySpacing.xs)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
            .background(hovering ? AdaptiveColors.notchSurfaceCardFill : Color.clear,
                        in: RoundedRectangle(cornerRadius: DroppyRadius.small, style: .continuous))
            .onHover { hovering = $0 }
        }
        .buttonStyle(.plain)
        .help("Copy")
        .accessibilityLabel("Copy \(entry.preview)")
    }
}
