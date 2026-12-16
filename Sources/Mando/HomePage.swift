import DroppyKit
import SwiftUI

/// Reserve whole rows before drawing anything. A call and pending offers win, then the latest
/// message, a transfer, the live item and music. Extra notifications fill any spare space.
struct HomeRows {
    let files: Int
    let live: Bool
    let notifications: Int
    let media: Bool
    let expandedPlayer: Bool

    init(height: CGFloat, offers: Int, transfers: Int, call: Bool, activity: Bool, latest: Int, playing: Bool) {
        var free = max(0, Int((height + 4) / 40))
        func take(_ count: Int) -> Int {
            let used = min(free, count)
            free -= used
            return used
        }
        let calling = call && take(1) > 0
        let pending = take(min(offers, 2))
        let first = take(min(1, latest))
        files = pending + take(min(2 - pending, transfers))
        live = calling || (activity && take(1) > 0)
        media = playing && take(1) > 0
        notifications = first + take(latest - first)
        expandedPlayer = media && free > 0
    }
}

struct HomePage: View {
    @ObservedObject var droplet: MandoDroplet
    let context: ShelfWidgetContext
    @Environment(\.pageBodyHeight) private var pageBodyHeight

    var body: some View {
        let latest = droplet.previews.filter { $0.live == nil }
        let live = droplet.liveNotifications.first
        let rows = HomeRows(height: pageBodyHeight, offers: droplet.fileOffers.count, transfers: droplet.transfers.count,
                            call: live?.live?.isCall == true, activity: live != nil, latest: latest.count,
                            playing: droplet.showsHomeMedia(paired: context.isPaired))
        VStack(alignment: .leading, spacing: DroppySpacing.xs) {
            if rows.live, let live, live.live?.isCall == true { liveTile(live) }
            if rows.files > 0 { FileRows(droplet: droplet, limit: rows.files) }
            if rows.live, let live, live.live?.isCall != true { liveTile(live) }
            ForEach(latest.prefix(rows.notifications), id: \.key) { notification in
                Button { droplet.open(notification) } label: {
                    CompactNotificationRow(droplet: droplet, notification: notification)
                }
                .buttonStyle(.plain)
                .frame(height: 36)
            }
            if rows.media {
                MediaTile(droplet: droplet, compact: context.isCompact, expanded: rows.expandedPlayer && !context.isCompact)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .transition(DroppyTransition.element)
            } else if rows.files == 0, !rows.live, latest.isEmpty {
                Message(text: "Nothing new on the phone")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(DroppyAnimation.notchOpen, value: rows.media)
    }

    private func liveTile(_ notification: PhoneNotification) -> some View {
        // padding 0: HomeRows budgets 36pt rows, so the tile keeps its own height and horizontal inset.
        ShelfWidgetRecessedCard(padding: 0) {
            HStack(spacing: DroppySpacing.sm) {
                Button { droplet.open(notification) } label: {
                    HStack(spacing: DroppySpacing.sm) {
                        SenderAvatar(droplet: droplet, notification: notification, size: 18)
                        Text(notification.headline)
                        Spacer(minLength: 0)
                        if !notification.body.isEmpty {
                            Text(notification.body).layoutPriority(1)
                        }
                        LiveTime(live: notification.live).fixedSize()
                    }
                    .lineLimit(1)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if notification.live?.isCall == true, let end = notification.actions?.first(where: \.endsCall) {
                    Button { droplet.perform(end, on: notification) } label: { Image(systemName: "phone.down.fill") }
                        .buttonStyle(DroppyWashCircleButtonStyle(diameter: DroppyWashSize.row, tone: .accent(.red)))
                        .help(end.title)
                        .accessibilityLabel(end.title)
                }
            }
            .frame(height: 36)
            .overlay(alignment: .bottom) {
                if let live = notification.live, live.fraction != nil || live.indeterminate == true {
                    LiveProgress(live: live).frame(height: 6)
                }
            }
            .padding(.horizontal, DroppySpacing.sm)
        }
    }
}

struct BatteryRing: View {
    let level: Int
    let charging: Bool
    let size: CGFloat
    var lineWidth: CGFloat = 5

    private var tint: Color {
        if charging { return .green }
        return level <= LowBatteryLatch.threshold ? .red : AdaptiveColors.notchSurfacePrimaryText
    }

    var body: some View {
        ZStack {
            Circle().stroke(AdaptiveColors.notchSurfaceCardFill, lineWidth: lineWidth)
            Circle().trim(from: 0, to: CGFloat(max(0, min(100, level))) / 100)
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }
}

private struct MediaTile: View {
    @ObservedObject var droplet: MandoDroplet
    let compact: Bool
    let expanded: Bool

    var body: some View {
        if let media = droplet.currentMedia {
            let song = media.playing
            // padding 0: HomeRows budgets this tile at 36pt (64pt expanded).
            ShelfWidgetRecessedCard(padding: 0) {
                VStack(spacing: 2) {
                    HStack(spacing: DroppySpacing.xs) {
                        MediaArtwork(image: droplet.artwork(for: media.deviceID), size: 26, app: droplet.appIcons[song.packageName])
                        VStack(alignment: .leading, spacing: 0) {
                            Text(song.title).font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                            Text(song.artist).font(.system(size: 11))
                                .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                        if !compact {
                            Button { droplet.media("previous") } label: { Image(systemName: "backward.fill") }
                                .accessibilityLabel("Previous")
                        }
                        Button { droplet.media(song.isPlaying ? "pause" : "play") } label: {
                            Image(systemName: song.isPlaying ? "pause.fill" : "play.fill")
                        }
                        .accessibilityLabel(song.isPlaying ? "Pause" : "Play")
                        if !compact {
                            Button { droplet.media("next") } label: { Image(systemName: "forward.fill") }
                                .accessibilityLabel("Next")
                        }
                    }
                    if expanded {
                        HStack(spacing: DroppySpacing.xs) {
                            if song.volume == nil {
                                Button { droplet.volume(up: false) } label: { Image(systemName: "speaker.fill") }
                                    .accessibilityLabel("Volume down")
                            }
                            if song.durationMs > 0 {
                                SeekBar(droplet: droplet, durationMs: song.durationMs, interactive: true)
                            } else { Spacer(minLength: 0) }
                            if let volume = song.volume {
                                VolumeBar(droplet: droplet, level: volume)
                            } else {
                                Button { droplet.volume(up: true) } label: { Image(systemName: "speaker.wave.2.fill") }
                                    .accessibilityLabel("Volume up")
                            }
                        }
                        .frame(height: DroppyWashSize.row)
                    }
                }
                .buttonStyle(DroppyWashCircleButtonStyle(diameter: DroppyWashSize.row))
                .padding(.horizontal, DroppySpacing.sm)
                .frame(height: expanded ? 64 : 36)
            }
        }
    }
}

struct CompactNotificationRow: View {
    @ObservedObject var droplet: MandoDroplet
    let notification: PhoneNotification

    var body: some View {
        HStack(spacing: DroppySpacing.sm) {
            SenderAvatar(droplet: droplet, notification: notification, size: 22)
            VStack(alignment: .leading, spacing: 0) {
                Text(notification.headline).font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                Text(notification.body).font(.system(size: 11))
                    .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Text(RelativeTime.short(notification.date))
                .font(.system(size: 10))
                .monospacedDigit()
                .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
        }
        .padding(.horizontal, DroppySpacing.xs)
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .hoverHighlight()
    }
}

struct SeeAllButton: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 2) {
                Text(count > 0 ? "See all \(count)" : "See all")
                Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold))
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }
}

extension View {
    func hoverHighlight() -> some View { modifier(HoverHighlight()) }
}

private struct HoverHighlight: ViewModifier {
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .background(hovering ? AdaptiveColors.notchSurfaceCardFill : Color.clear,
                        in: RoundedRectangle(cornerRadius: DroppyRadius.small, style: .continuous))
            .onHover { hovering = $0 }
    }
}
