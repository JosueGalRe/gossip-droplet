import AppKit
import DroppyKit
import SwiftUI

// MARK: - Shared pieces

enum BatterySymbol {
    static func name(level: Int, charging: Bool) -> String {
        if charging { return "battery.100percent.bolt" }
        switch level {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}

struct BatteryLabel: View {
    let battery: GossipDevice.Battery

    var body: some View {
        HStack(spacing: DroppySpacing.xs) {
            Image(systemName: BatterySymbol.name(level: battery.level, charging: battery.charging))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isLow ? Color.red : AdaptiveColors.notchSurfaceSecondaryText)
            Text("\(battery.level)%")
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
        }
    }

    private var isLow: Bool { battery.level <= LowBatteryLatch.threshold && !battery.charging }
}

struct AppIcon: View {
    let image: NSImage?
    let size: CGFloat
    /// A person's photo is a circle; an app icon keeps its squircle.
    var round = false

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high)
            } else {
                Image(systemName: "app.badge")
                    .font(.system(size: size * 0.7))
                    .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: round ? size / 2 : size * DroppyRadius.appIconCornerRatio, style: .continuous))
    }
}

/// The sender's photo with the app's icon as a badge, or just the app's icon when there is no photo.
struct SenderAvatar: View {
    @ObservedObject var droplet: GossipDroplet
    let notification: PhoneNotification
    let size: CGFloat

    var body: some View {
        if let avatar = droplet.avatar(for: notification) {
            AppIcon(image: avatar, size: size, round: true)
                .overlay(alignment: .bottomTrailing) {
                    AppIcon(image: droplet.icon(for: notification), size: size * 0.45)
                        .offset(x: 2, y: 2)
                }
        } else {
            AppIcon(image: droplet.icon(for: notification), size: size)
        }
    }
}

/// The ways to act on a notification in one row: copy its code, open its link, a suggested reply, then the app's own buttons.
struct QuickActions: View {
    @ObservedObject var droplet: GossipDroplet
    let notification: PhoneNotification
    var limit = 4

    var body: some View {
        HStack(spacing: DroppySpacing.xs) {
            if let code = notification.otpCode {
                Button { droplet.copyCode(code) } label: { Label("Copy \(code)", systemImage: "doc.on.doc") }
                    .buttonStyle(DroppyWashPillButtonStyle(height: DroppyWashSize.row, tone: .accent(AdaptiveColors.selectionBlueAuto)))
            }
            if let link = notification.link {
                Button { droplet.openLink(link) } label: { Label(link.siteName, systemImage: "link") }
                    .help(link.absoluteString)
            }
            if let app = MacCounterpart.app(package: notification.appPackage, name: notification.appName) {
                // The app's own icon, so it reads at a glance and keeps the row narrow.
                Button { droplet.openMacApp(app) } label: {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 16, height: 16)
                }
                .buttonStyle(DroppyWashCircleButtonStyle(diameter: DroppyWashSize.row))
                .help("Open \(app.deletingPathExtension().lastPathComponent) on this Mac")
                .accessibilityLabel("Open \(app.deletingPathExtension().lastPathComponent) on this Mac")
            }
            ForEach((notification.smartReplies ?? []).prefix(limit), id: \.self) { reply in
                Button(reply) { droplet.quickReply(reply, to: notification) }
                    .help("Send “\(reply)”")
            }
            ForEach((notification.actions ?? []).prefix(2), id: \.self) { action in
                Button(action.title) { droplet.perform(action, on: notification) }
            }
        }
        .buttonStyle(DroppyWashPillButtonStyle(height: DroppyWashSize.row))
        .lineLimit(1)
        .fixedSize()
    }

    static func hasAny(_ notification: PhoneNotification) -> Bool {
        notification.otpCode != nil || notification.link != nil || !(notification.smartReplies ?? []).isEmpty
            || !(notification.actions ?? []).isEmpty
            || MacCounterpart.app(package: notification.appPackage, name: notification.appName) != nil
    }
}

struct MediaArtwork: View {
    let image: NSImage?
    let size: CGFloat
    /// The phone app playing it: in the corner of the art, or in its place when there is none.
    var app: NSImage? = nil

    var body: some View {
        Group {
            if let art = image ?? app {
                Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.5, weight: .medium))
                    .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AdaptiveColors.notchSurfaceCardFill)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            if image != nil, let app {
                Image(nsImage: app).resizable()
                    .frame(width: size * 0.45, height: size * 0.45)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.1, style: .continuous))
                    .offset(x: 3, y: 3)
                    .accessibilityHidden(true)
            }
        }
    }
}

struct Message: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
    }
}

/// What every widget shows instead of its content when Gossip or the phone is missing.
struct ConnectionGate<Content: View>: View {
    @ObservedObject var droplet: GossipDroplet
    @ViewBuilder let content: () -> Content

    var body: some View {
        if !droplet.isConnected {
            Message(text: "Gossip isn't running on this Mac")
        } else if droplet.phone == nil {
            HStack(spacing: DroppySpacing.sm) {
                Message(text: "No phone paired")
                Button("Pair a phone") { droplet.openInGossip("pair") }
                    .buttonStyle(DroppyWashPillButtonStyle(height: DroppyWashSize.row, tone: .accent(AdaptiveColors.selectionBlueAuto)))
            }
        } else {
            content()
        }
    }
}

// MARK: - Phone widget

/// The one widget: phone and battery in the header with its page switch, and the page below.
struct PhoneWidget: View {
    @ObservedObject var droplet: GossipDroplet
    let context: ShelfWidgetContext
    @State private var dropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: DroppySpacing.sm) {
            header
            // The page gets what is really left under the header, measured: Droppy can pad the card itself while
            // reporting no insets (and a height of 0), so the room can't be worked out from the context. A page a few
            // points too tall loses its bottom edge instead of pushing the header up.
            GeometryReader { proxy in
                ConnectionGate(droplet: droplet) {
                    switch droplet.page {
                    case .home: HomePage(droplet: droplet, context: context)
                    case .notifications: NotificationsPage(droplet: droplet, context: context)
                    case .messages: MessagesPage(droplet: droplet, context: context)
                    case .clipboard: ClipboardPage(droplet: droplet, context: context)
                    }
                }
                .environment(\.pageBodyHeight, proxy.size.height)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                .clipped()
            }
        }
        .padding(context.contentInsets)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Files go to the phone and a web link opens there.
        .dropDestination(for: URL.self) { urls, _ in droplet.receiveDrop(urls) } isTargeted: { targeted in
            dropTargeted = targeted && droplet.isConnected && droplet.phone != nil
        }
        .overlay { if dropTargeted, let phone = droplet.phone { DropHint(phoneName: phone.name) } }
        .allowsHitTesting(!context.isShelfTransitioning)
        // The options disc is the shelf's wash only inside a widget's layout, which not every host hands this mount.
        .environment(\.dropletWidgetLayout, context.layout)
    }

    /// Beside the camera when Droppy wraps the widget around it (the camera island: beside a notch the bands are too
    /// narrow for the controls, so Droppy keeps the classic row under it), the classic row everywhere else.
    @ViewBuilder private var header: some View {
        if let wrap = context.notchWrap {
            ShelfWidgetNotchWrapRow(wrap) {
                // The connection goes before the name reaches the camera.
                ViewThatFits(in: .horizontal) {
                    identity(showsConnection: true)
                    identity(showsConnection: false)
                }
                .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
            } trailing: {
                controls
            }
        } else {
            HStack(spacing: DroppySpacing.xsm) {
                Group {
                    if context.isCompact {
                        // Narrow: the battery is the phone's status, in the title's place, and the switch takes the rest.
                        ViewThatFits(in: .horizontal) {
                            battery(showsLevel: true)
                            battery(showsLevel: false)
                        }
                    } else {
                        identity(showsConnection: true)
                    }
                }
                .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                Spacer(minLength: 0)
                controls
            }
            .frame(height: context.layout.metrics.headerHeight)
        }
    }

    private func identity(showsConnection: Bool) -> some View {
        HStack(spacing: DroppySpacing.xsm) {
            Image(systemName: "iphone")
                .font(.system(size: 12, weight: .medium))
            Text(droplet.phone?.name ?? "Phone")
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
            if showsConnection, let phone = droplet.phone {
                ConnectionLabel(phone: phone)
            }
        }
    }

    @ViewBuilder private func battery(showsLevel: Bool) -> some View {
        if let battery = droplet.phone?.battery {
            HStack(spacing: DroppySpacing.xsm) {
                BatteryRing(level: battery.level, charging: battery.charging, size: 14, lineWidth: 2.5)
                if showsLevel {
                    Text("\(battery.level)%")
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                }
            }
        } else {
            Image(systemName: "iphone").font(.system(size: 12, weight: .medium))
        }
    }

    /// The page switch, then everything that acts on the phone behind one options disc (not in a row of widgets).
    private var controls: some View {
        HStack(spacing: DroppySpacing.xsm) {
            if droplet.isConnected, droplet.phone != nil {
                PageSwitch(droplet: droplet)
                if !context.isCompact {
                    PhoneOptions(droplet: droplet)
                }
            }
        }
        .droppyWashControlSize(context.headerWashControlSize)
    }

    /// How far the controls reach from the card's edge beside the camera: four 24pt choices and the options disc.
    static let controlsWidth = CGFloat(GossipDroplet.Page.allCases.count) * DroppyWashChoiceButtonStyle.height
        + CGFloat(GossipDroplet.Page.allCases.count - 1) * DroppyWashChoiceButtonStyle.spacing
        + DroppySpacing.xsm + DroppyWashSize.header
}

/// How the phone is reached: a green dot on the local network, blue through the relay, grey when it is not.
private struct ConnectionLabel: View {
    let phone: GossipDevice

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(.system(size: 11)).foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
        }
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        !phone.online ? AdaptiveColors.notchSurfaceTertiaryText : phone.relayed == true ? .blue : .green
    }

    private var text: String {
        !phone.online ? "Offline" : phone.relayed == true ? "Relay" : "Local"
    }
}

/// Droppy's choice discs, Pomodoro's Focus / Break: the page showing is green.
private struct PageSwitch: View {
    @ObservedObject var droplet: GossipDroplet

    var body: some View {
        HStack(spacing: DroppyWashChoiceButtonStyle.spacing) {
            segment(.home, symbol: "house", label: "Phone")
            segment(.notifications, symbol: "bell", label: "Notifications")
            segment(.messages, symbol: "message", label: "Messages")
            segment(.clipboard, symbol: "doc.on.clipboard", label: "Clipboard")
        }
    }

    private func segment(_ page: GossipDroplet.Page, symbol: String, label: String) -> some View {
        Button { droplet.select(page) } label: { Image(systemName: symbol) }
            .buttonStyle(DroppyWashChoiceButtonStyle(isSelected: droplet.page == page, accent: .green, isIconOnly: true))
            .help(label)
            .accessibilityLabel(label)
    }
}

// MARK: - Notifications page

private struct NotificationsPage: View {
    @ObservedObject var droplet: GossipDroplet
    let context: ShelfWidgetContext
    @Environment(\.pageBodyHeight) private var pageBodyHeight

    var body: some View {
        if context.isCompact {
            compactBody
        } else if let focused = droplet.focusedNotification {
            FocusedNotification(droplet: droplet, notification: focused)
        } else if droplet.visibleNotifications.isEmpty, droplet.visibleHistory.isEmpty {
            Message(text: droplet.showsNotifications ? "No notifications" : "Phone notifications are off")
        } else {
            NotificationList(droplet: droplet)
        }
    }

    /// Narrow: the newest that fit, each a button to the full widget with that one open, and the way to the rest.
    @ViewBuilder private var compactBody: some View {
        let list = droplet.visibleNotifications
        let fit = GossipDroplet.listRows(list.count, fitting: pageBodyHeight)
        if list.isEmpty {
            Message(text: "No notifications")
        } else {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(list.prefix(fit.rows), id: \.key) { notification in
                    Button { droplet.open(notification) } label: {
                        CompactNotificationRow(droplet: droplet, notification: notification)
                    }
                    .buttonStyle(.plain)
                }
                if fit.seeAll {
                    SeeAllButton(count: list.count) { droplet.reveal(.notifications) }
                        .padding(.horizontal, DroppySpacing.xs)
                        .padding(.top, 2)
                }
            }
        }
    }
}

/// Every notification, grouped by app, scrolling inside the widget. Times refresh once a minute.
private struct NotificationList: View {
    @ObservedObject var droplet: GossipDroplet

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: DroppySpacing.sm) {
                    ForEach(droplet.liveNotifications, id: \.key) { notification in
                        LiveRow(droplet: droplet, notification: notification)
                    }
                    ForEach(droplet.notificationGroups) { group in
                        VStack(alignment: .leading, spacing: DroppySpacing.xs) {
                            HStack(spacing: DroppySpacing.xsm) {
                                AppIcon(image: droplet.icon(for: group.latest), size: 14)
                                Text(group.appName)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                                if group.notifications.count > 1 {
                                    Text("\(group.notifications.count)")
                                        .font(.system(size: 11))
                                        .monospacedDigit()
                                        .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                                }
                                Spacer(minLength: 0)
                                SummarizeButton(droplet: droplet, id: group.id, keys: group.notifications.map(\.key)) {
                                    group.notifications.map { "\($0.headline): \($0.body)" }
                                }
                            }
                            if let text = droplet.summary(for: group.id, keys: group.notifications.map(\.key))?.text {
                                SummaryText(text: text)
                            }
                            ForEach(group.notifications, id: \.key) { notification in
                                NotificationRow(droplet: droplet, notification: notification, now: timeline.date)
                            }
                        }
                    }
                    let history = droplet.visibleHistory
                    if !history.isEmpty {
                        VStack(alignment: .leading, spacing: DroppySpacing.xs) {
                            HStack(spacing: DroppySpacing.xsm) {
                                Image(systemName: "clock.arrow.circlepath")
                                    .font(.system(size: 11, weight: .medium))
                                Text("Earlier")
                                    .font(.system(size: 11, weight: .semibold))
                                Spacer(minLength: 0)
                                SummarizeButton(droplet: droplet, id: "earlier", keys: history.map(\.key)) {
                                    history.map { "\($0.appName), \($0.headline): \($0.body)" }
                                }
                                Button("Clear") { droplet.clearHistory() }
                                    .buttonStyle(DroppyWashPillButtonStyle(height: DroppyWashSize.row))
                                    .help("Forget the notifications that left the phone")
                            }
                            .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                            if let text = droplet.summary(for: "earlier", keys: history.map(\.key))?.text {
                                SummaryText(text: text)
                            }
                            ForEach(history) { past in
                                PastNotificationRow(droplet: droplet, past: past, now: timeline.date)
                            }
                        }
                    }
                }
            }
        }
    }
}

/// A notification gone from the phone in the last day, to read again; its code can still be copied.
private struct PastNotificationRow: View {
    @ObservedObject var droplet: GossipDroplet
    let past: PastNotification
    let now: Date

    var body: some View {
        HStack(alignment: .top, spacing: DroppySpacing.sm) {
            AppIcon(image: droplet.appIcons[past.appPackage], size: 22)
            VStack(alignment: .leading, spacing: 0) {
                Text(past.headline)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                Text(past.body)
                    .font(.system(size: 11))
                    .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if let code = OTPCode.find(in: "\(past.title) \(past.body)") {
                Button { droplet.copyCode(code) } label: { Image(systemName: "doc.on.doc") }
                    .buttonStyle(DroppyWashCircleButtonStyle(diameter: DroppyWashSize.row))
                    .help("Copy \(code)")
                    .accessibilityLabel("Copy \(code)")
            }
            Text(RelativeTime.short(Date(timeIntervalSince1970: past.date), now: now))
                .font(.system(size: 10))
                .monospacedDigit()
                .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                .frame(minWidth: 24, alignment: .trailing)
        }
        .padding(.horizontal, DroppySpacing.xs)
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}

/// Hides a notification on the phone for a while, in Droppy's menu; it comes back on its own.
struct SnoozeButton: View {
    @ObservedObject var droplet: GossipDroplet
    let notification: PhoneNotification

    var body: some View {
        DropletOptionsButton("Snooze", systemImage: "moon.zzz") {
            [(15, "For 15 minutes"), (60, "For 1 hour"), (240, "For 4 hours")].map { minutes, title in
                DropletLiquidMenuItem(title: title, systemImage: "clock") { droplet.snooze(notification, minutes: minutes) }
            }
        }
        .droppyWashControlSize(DroppyWashSize.row)
    }
}

/// One notification in the history: a click opens it on its own; reply and dismiss show under the pointer.
private struct NotificationRow: View {
    @ObservedObject var droplet: GossipDroplet
    let notification: PhoneNotification
    let now: Date
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: DroppySpacing.sm) {
            Group {
                if let avatar = droplet.avatar(for: notification) {
                    AppIcon(image: avatar, size: 22, round: true)
                } else {
                    Color.clear
                }
            }
            .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 0) {
                Text(notification.headline)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                Text(notification.body)
                    .font(.system(size: 11))
                    .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            // The time and the thumbnail at rest; the row's buttons under the pointer.
            if hovering {
                HStack(spacing: DroppySpacing.xs) {
                    if notification.hasReply {
                        Button { droplet.startReply(to: notification) } label: { Image(systemName: "arrowshape.turn.up.left") }
                            .help("Reply")
                            .accessibilityLabel("Reply to \(notification.headline)")
                    }
                    SnoozeButton(droplet: droplet, notification: notification)
                    Button { droplet.dismiss(notification) } label: { Image(systemName: "xmark") }
                        .help("Dismiss on phone")
                        .accessibilityLabel("Dismiss \(notification.headline)")
                }
                .buttonStyle(DroppyWashCircleButtonStyle(diameter: DroppyWashSize.row))
            } else {
                if let picture = droplet.picture(for: notification) {
                    Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: 26, height: 26)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                Text(RelativeTime.short(notification.date, now: now))
                    .font(.system(size: 10))
                    .monospacedDigit()
                    .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                    .frame(minWidth: 24, alignment: .trailing)
            }
        }
        .padding(.horizontal, DroppySpacing.xs)
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onTapGesture { droplet.open(notification) }
        .background(hovering ? AdaptiveColors.notchSurfaceCardFill : Color.clear,
                    in: RoundedRectangle(cornerRadius: DroppyRadius.small, style: .continuous))
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Open") { droplet.open(notification) }
        .accessibilityAction(named: "Dismiss on phone") { droplet.dismiss(notification) }
        .accessibilityAction(named: "Snooze for 1 hour") { droplet.snooze(notification, minutes: 60) }
    }
}

/// A notification in progress: a call, a timer, a delivery or a download, with its progress or time and its buttons.
struct LiveRow: View {
    @ObservedObject var droplet: GossipDroplet
    let notification: PhoneNotification

    var body: some View {
        VStack(alignment: .leading, spacing: DroppySpacing.xs) {
            HStack(spacing: DroppySpacing.sm) {
                SenderAvatar(droplet: droplet, notification: notification, size: 22)
                VStack(alignment: .leading, spacing: 0) {
                    Text(notification.headline)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                    if !notification.body.isEmpty {
                        Text(notification.body)
                            .font(.system(size: 11))
                            .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                LiveTime(live: notification.live)
            }
            if let live = notification.live, live.fraction != nil || live.indeterminate == true {
                LiveProgress(live: live).padding(.leading, 30)
            }
            if !(notification.actions ?? []).isEmpty {
                QuickActions(droplet: droplet, notification: notification).padding(.leading, 30)
            }
        }
        .padding(DroppySpacing.sm)
        .background(AdaptiveColors.notchSurfaceCardFill, in: RoundedRectangle(cornerRadius: DroppyRadius.medium, style: .continuous))
    }
}

/// A chronometer counting from (or down to) its base, or nothing.
struct LiveTime: View {
    let live: LiveInfo?

    var body: some View {
        if let base = live?.chronometerDate {
            Group {
                if live?.countDown == true, base > Date() {
                    Text(timerInterval: Date()...base, countsDown: true)
                } else {
                    Text(base, style: .timer)
                }
            }
            .font(.system(size: 12, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
            .frame(minWidth: 40, alignment: .trailing)
        }
    }
}

struct LiveProgress: View {
    let live: LiveInfo

    var body: some View {
        Group {
            if let fraction = live.fraction {
                ProgressView(value: fraction)
            } else {
                ProgressView()
            }
        }
        .progressViewStyle(.linear)
        .tint(.green)
        .controlSize(.small)
    }
}

// MARK: - Media

/// The playback position, advancing on its own while it plays; click or drag to seek.
struct SeekBar: View {
    @ObservedObject var droplet: GossipDroplet
    let durationMs: Int
    let interactive: Bool
    @State private var dragFraction: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let position = droplet.mediaPosition(at: timeline.date)
            let fraction = dragFraction ?? Double(position) / Double(max(1, durationMs))
            HStack(spacing: DroppySpacing.sm) {
                Text(Self.format(dragFraction.map { Int($0 * Double(durationMs)) } ?? position))
                DragTrack(fraction: fraction, interactive: interactive, dragFraction: $dragFraction) { droplet.seek(toFraction: $0) }
                Text(Self.format(durationMs))
            }
            .font(.system(size: 10, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
        }
        .accessibilityElement()
        .accessibilityLabel("Playback position")
    }

    static func format(_ ms: Int) -> String {
        let seconds = max(0, ms / 1000)
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

/// A thin track that fills to `fraction`; a click or a drag sets it, committed when the pointer lets go.
struct DragTrack: View {
    let fraction: Double
    let interactive: Bool
    @Binding var dragFraction: Double?
    let commit: (Double) -> Void

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(AdaptiveColors.notchSurfaceCardFill)
                Capsule().fill(AdaptiveColors.notchSurfacePrimaryText.opacity(0.85))
                    .frame(width: proxy.size.width * min(1, max(0, dragFraction ?? fraction)))
            }
            .frame(height: 4)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(interactive ? DragGesture(minimumDistance: 0)
                .onChanged { dragFraction = min(1, max(0, $0.location.x / proxy.size.width)) }
                .onEnded { value in
                    commit(min(1, max(0, value.location.x / proxy.size.width)))
                    dragFraction = nil
                } : nil)
        }
        .frame(height: 12)
    }
}

/// The phone's music volume: a speaker that shows the level and a short track to set it. Holds the level it set until
/// the phone reports its own (its steps round it).
struct VolumeBar: View {
    @ObservedObject var droplet: GossipDroplet
    let level: Int
    @State private var dragFraction: Double?
    @State private var setLevel: Int?

    var body: some View {
        let shown = dragFraction.map { Int(($0 * 100).rounded()) } ?? setLevel ?? level
        HStack(spacing: DroppySpacing.xs) {
            Image(systemName: shown == 0 ? "speaker.slash.fill" : "speaker.wave.3.fill", variableValue: Double(shown) / 100)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                .frame(width: 16)
            DragTrack(fraction: Double(setLevel ?? level) / 100, interactive: true, dragFraction: $dragFraction) { fraction in
                set(Int((fraction * 100).rounded()))
            }
            .frame(width: 48)
        }
        .onChange(of: level) { setLevel = nil }
        .accessibilityElement()
        .accessibilityLabel("Phone volume")
        .accessibilityValue("\(shown) percent")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: set(shown + 10)
            case .decrement: set(shown - 10)
            @unknown default: break
            }
        }
    }

    private func set(_ value: Int) {
        let clamped = min(100, max(0, value))
        setLevel = clamped
        droplet.setVolume(clamped)
    }
}

// MARK: - Menu bar

struct PhoneMenu: View {
    @ObservedObject var droplet: GossipDroplet

    var body: some View {
        VStack(alignment: .leading, spacing: DroppySpacing.sm) {
            if let phone = droplet.phone {
                HStack(spacing: DroppySpacing.md) {
                    Text(phone.name).font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: DroppySpacing.xl)
                    if let battery = phone.battery {
                        Text("\(battery.level)%\(battery.charging ? " ⚡︎" : "")")
                            .font(.system(size: 13))
                            .monospacedDigit()
                    }
                }
                Button(droplet.isRingingPhone ? "Stop ringing" : "Ring phone") { droplet.ringPhone() }
                Button("Mirror phone…") { droplet.openInGossip("mirror") }
                if let hotspot = phone.hotspot {
                    Button(hotspot.enabled ? "Turn off hotspot" : "Turn on hotspot") { droplet.toggleHotspot() }
                        .disabled(droplet.hotspotRequested != nil)
                }
                if let dnd = phone.dnd {
                    Button(dnd ? "Turn off Do Not Disturb" : "Turn on Do Not Disturb") { droplet.setPhoneDND(!dnd) }
                }
                Button("Messages") { droplet.reveal(.messages) }
            } else {
                Text(droplet.isConnected ? "No phone paired" : "Gossip isn't running")
                    .font(.system(size: 13))
            }
            Button("Pair a phone…") { droplet.openInGossip("pair") }
        }
        .buttonStyle(.plain)
        .foregroundStyle(AdaptiveColors.primaryTextAuto)
        .padding(.vertical, DroppySpacing.xs)
        .frame(minWidth: 200, alignment: .leading)
    }
}

/// Everything that acts on the phone itself, in Droppy's Liquid menu: ring it, its hotspot and Do Not Disturb, then its
/// screen or one of its apps on the Mac (the apps that notified last, then every app).
private struct PhoneOptions: View {
    @ObservedObject var droplet: GossipDroplet

    var body: some View {
        DropletOptionsButton("Phone options") { items }
    }

    private var items: [DropletLiquidMenuItem] {
        let ringing = droplet.isRingingPhone
        var items = [
            DropletLiquidMenuItem(title: ringing ? "Stop ringing" : "Ring phone",
                                  systemImage: ringing ? "bell.slash.fill" : "bell.and.waves.left.and.right.fill") {
                droplet.ringPhone()
            },
        ]
        if let hotspot = droplet.phone?.hotspot {
            items.append(DropletLiquidMenuItem(
                title: hotspot.ssid.map { "Hotspot (\($0))" } ?? "Hotspot", systemImage: "personalhotspot",
                isSelected: droplet.hotspotRequested ?? hotspot.enabled, isEnabled: droplet.hotspotRequested == nil
            ) { droplet.toggleHotspot() })
        }
        if let dnd = droplet.phone?.dnd {
            items.append(DropletLiquidMenuItem(title: "Do Not Disturb", systemImage: "moon.fill", isSelected: dnd) {
                droplet.setPhoneDND(!dnd)
            })
        }
        if let link = droplet.copiedLink {
            items.append(DropletLiquidMenuItem(title: "Open copied link on the phone", systemImage: "safari") {
                droplet.openOnPhone(link)
            })
        }
        if let lock = droplet.phone?.lockOnLeave {
            items.append(DropletLiquidMenuItem(title: "Lock this Mac when it leaves", systemImage: "lock.fill", isSelected: lock) {
                droplet.setLockOnLeave(!lock)
            })
        }
        items.append(DropletLiquidMenuItem(title: "Mirror the screen…", systemImage: "rectangle.on.rectangle",
                                           beginsGroup: true) { droplet.openInGossip("mirror") })
        items.append(DropletLiquidMenuItem(title: "Show files in Finder", systemImage: "folder") { droplet.showFilesInFinder() })
        let recent = droplet.recentApps
        for (index, app) in recent.enumerated() {
            items.append(item(app, beginsGroup: index == 0, groupTitle: index == 0 ? "Recent" : nil))
        }
        if let apps = droplet.phoneApps, !apps.isEmpty {
            let sorted = apps.sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
            items.append(DropletLiquidMenuItem(title: "All apps", systemImage: "square.grid.2x2.fill",
                                               beginsGroup: recent.isEmpty, children: sorted.map { item($0) }))
        }
        return items
    }

    private func item(_ app: PhoneApp, beginsGroup: Bool = false, groupTitle: String? = nil) -> DropletLiquidMenuItem {
        DropletLiquidMenuItem(id: app.package, title: app.label,
                              icon: droplet.menuIcon(app.package).map { .image($0) } ?? .symbol("app.fill"),
                              beginsGroup: beginsGroup, groupTitle: groupTitle) { droplet.openOnMac(app.package) }
    }
}

// MARK: - Settings

struct GossipSettings: View {
    @ObservedObject var droplet: GossipDroplet

    enum AppMode: String, CaseIterable, Hashable {
        case announce = "Announce", show = "Show only", hide = "Hidden"
    }

    var body: some View {
        DropletSettingsPane {
            DropletSettingsCard {
                DropletToggleRow(
                    title: "Phone notifications",
                    subtitle: "Shows the phone's notifications in the widget and the notch.",
                    isOn: Binding(get: { droplet.showsNotifications }, set: { droplet.setPreference($0, forKey: "show") })
                )
                DropletToggleRow(
                    title: "Announce new notifications",
                    subtitle: "Shows each new notification in the notch, with its photo, suggested replies and buttons.",
                    isOn: Binding(get: { droplet.announcesNotifications },
                                  set: { droplet.setPreference($0, forKey: "announce") })
                )
                DropletControlRow(title: pauseTitle) {
                    if droplet.announcementsPausedUntil != nil {
                        Button("Resume") { droplet.pauseAnnouncements(for: nil) }
                            .buttonStyle(.bordered)
                    } else {
                        HStack(spacing: DroppySpacing.xs) {
                            Button("1 hour") { droplet.pauseAnnouncements(for: 3600) }
                            Button("Until tomorrow") { droplet.pauseAnnouncements(for: untilTomorrow) }
                        }
                        .buttonStyle(.bordered)
                    }
                }
                DropletSliderRow(
                    title: "Announcement length",
                    value: "\(Int(droplet.hudDuration)) s",
                    binding: Binding(get: { droplet.hudDuration },
                                     set: { droplet.setPreference($0.rounded(), forKey: "hudDuration") }),
                    range: 3...15
                )
                DropletToggleRow(
                    title: "Clipboard alert",
                    subtitle: "Shows what you copied on the phone in the notch when it lands on the Mac.",
                    isOn: Binding(get: { droplet.alertsClipboard },
                                  set: { droplet.setPreference($0, forKey: "clipboardAlerts") })
                )
                DropletToggleRow(
                    title: "Low battery alert",
                    subtitle: "Shows a notch alert when the phone drops to \(LowBatteryLatch.threshold)% while not charging.",
                    isOn: Binding(get: { droplet.alertsLowBattery },
                                  set: { droplet.setPreference($0, forKey: "lowBattery") })
                )
                DropletToggleRow(
                    title: "Offer the phone to AI apps",
                    subtitle: "Lets AI apps connected to Droppy read notifications and codes, and reply or text when you allow it.",
                    isOn: Binding(get: { droplet.offersAITools }, set: { droplet.setPreference($0, forKey: "aiTools") })
                )
            }

            DropletSettingsSection {
                settingsSectionHeader("Apps")
            } content: {
                DropletSettingsCard {
                    // Only the apps that do not announce; the rest are switched on the apps page.
                    ForEach(droplet.appExceptions, id: \.self) { package in
                        SettingsAppRow(icon: droplet.appIcons[package], name: droplet.appName(package)) {
                            DropletLiquidMenuPicker(droplet.appName(package), selection: mode(for: package), options: [
                                SettingsPickerOption(id: AppMode.show, title: AppMode.show.rawValue, icon: "eye.fill"),
                                SettingsPickerOption(id: AppMode.hide, title: AppMode.hide.rawValue, icon: "eye.slash.fill"),
                            ])
                            .fixedSize()
                            Button { mode(for: package).wrappedValue = .announce } label: {
                                Image(systemName: "minus.circle.fill").font(.system(size: 14))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .help("Announce again")
                            .accessibilityLabel("Announce \(droplet.appName(package)) again")
                        }
                    }
                    DropletSettingsPageLink("Phone apps", subtitle: appsSummary, page: AppsPage.id) {
                        Image(systemName: "app.badge")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color.green.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                }
            }

            DropletSettingsCard {
                DropletControlRow(title: "Pair a new phone") {
                    Button("Pair…") { droplet.openInGossip("pair") }
                        .buttonStyle(.bordered)
                }
            }
        }
        .onAppear { droplet.appsVisible(true) }
        .onDisappear { droplet.appsVisible(false) }
    }

    private var appsSummary: String {
        let hidden = droplet.hiddenApps.count
        let quiet = droplet.appExceptions.count - hidden
        guard quiet + hidden > 0 else { return "Every app announces. Turn off the ones that should stay quiet." }
        return [quiet > 0 ? "\(quiet) quiet" : nil, hidden > 0 ? "\(hidden) hidden" : nil]
            .compactMap { $0 }.joined(separator: ", ") + "; the rest announce."
    }

    private var pauseTitle: String {
        guard let until = droplet.announcementsPausedUntil else { return "Pause announcements" }
        return "Announcements paused until \(until.formatted(date: .omitted, time: .shortened))"
    }

    private var untilTomorrow: TimeInterval {
        let calendar = Calendar.current
        let morning = calendar.nextDate(after: Date(), matching: DateComponents(hour: 8), matchingPolicy: .nextTime) ?? Date()
        return morning.timeIntervalSinceNow
    }

    private func mode(for package: String) -> Binding<AppMode> {
        Binding(
            get: { droplet.isHidden(package) ? .hide : droplet.isMuted(package) ? .show : .announce },
            set: { mode in
                droplet.setHidden(package, mode == .hide)
                droplet.setMuted(package, mode != .announce)
            }
        )
    }
}
