import DroppyKit
import SwiftUI

/// What was copied on the phone, pinned first and then newest, from Gossip's clipboard history on this Mac. A click
/// puts it back on the clipboard.
struct ClipboardPage: View {
    @ObservedObject var droplet: GossipDroplet
    let context: ShelfWidgetContext
    @Environment(\.pageBodyHeight) private var pageBodyHeight
    @State private var query = ""

    var body: some View {
        let entries = droplet.clipboardHistory.filter { query.isEmpty || $0.text.localizedCaseInsensitiveContains(query) }
        if droplet.privatePreviews {
            Label("Clipboard previews hidden", systemImage: "eye.slash")
                .font(.system(size: 12))
        } else if droplet.clipboardHistory.isEmpty {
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
            VStack(spacing: DroppySpacing.xs) {
                PhoneSearch(droplet: droplet, text: $query, prompt: "Search clipboard")
                if entries.isEmpty { Message(text: "No matching copies") }
                TimelineView(.periodic(from: .now, by: 60)) { timeline in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(entries) { entry in
                                ClipboardRow(droplet: droplet, entry: entry, now: timeline.date)
                                    .frame(height: max(30, (pageBodyHeight - DroppyWashSize.row - DroppySpacing.xs) / 3))
                            }
                        }
                    }
                }
            }
            .onDisappear { query = "" }
        }
    }
}

/// Keep the copy action separate from the pin and delete menu.
private struct ClipboardRow: View {
    @ObservedObject var droplet: GossipDroplet
    let entry: ClipboardEntry
    let now: Date

    var body: some View {
        HStack(spacing: DroppySpacing.xs) {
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
                }
                .padding(.horizontal, DroppySpacing.xs)
                .contentShape(Rectangle())
                .hoverHighlight()
            }
            .buttonStyle(.plain)
            .help("Copy")
            .accessibilityLabel("Copy \(entry.preview)")
            if droplet.bridgeVersion >= 2 {
                DropletOptionsButton("Clipboard options") {
                    [
                        DropletLiquidMenuItem(title: entry.pinned ? "Unpin" : "Pin", systemImage: entry.pinned ? "pin.slash" : "pin") {
                            droplet.pin(entry)
                        },
                        DropletLiquidMenuItem(title: "Delete", systemImage: "trash", isDestructive: true) {
                            Task { await droplet.remove(entry) }
                        }
                    ]
                }
                .droppyWashControlSize(DroppyWashSize.row)
            }
        }
    }
}
