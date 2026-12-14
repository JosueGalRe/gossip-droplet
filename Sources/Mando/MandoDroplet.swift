//
//  MandoDroplet.swift
//  Mando
//

import AppKit
import Combine
import DroppyKit
import SwiftUI

/// The class Droppy's loader instantiates, named in the bundle's
/// `NSPrincipalClass`. Keep it empty: it runs before the host is ready.
@objc(MandoPrincipal)
public final class MandoPrincipal: NSObject, DropletPrincipal {
    public override init() { super.init() }

    @MainActor public func makeDroplet() -> AnyObject { MandoDroplet() }
}

/// The phone paired with the Mando Mac app, on Droppy's surfaces: notifications (HUD and shelf), battery, what it is
/// playing, its SMS conversations, and buttons to ring it, mirror it or pair a new one.
@MainActor
public final class MandoDroplet: NSObject, ObservableObject, Droplet {
    /// Must equal `DroppyDropletID` in the bundle's Info.plist and `id` in
    /// droplet.json. The loader refuses the bundle if the three disagree.
    public nonisolated static let id: DropletID = "mando"
    /// The one widget, with a page per part of the phone, switched from its header like OpenChamber's.
    static let widgetID: ShelfWidgetID = "mando"
    static let notificationHUDID = "mando.notification"
    static let batteryHUDID = "mando.battery"
    private static let macAppIDs = ["io.github.josuegalre.mando", "dev.vmd1.gossip.Gossip"]

    /// Home first: the phone at a glance, what is going on and what is playing. Then the notification history, the
    /// SMS conversations and what was copied on the phone.
    enum Page: String, Codable, CaseIterable {
        case home, notifications, messages, clipboard
    }

    @Published private(set) var page: Page = .home

    /// One height for every page, the height of the shelf's other tall widgets (OpenChamber's), so switching pages
    /// never resizes the shelf and the phone never stretches its neighbours. A focused notification and an open
    /// conversation are the exceptions: they grow to show what they hold.
    nonisolated static let pageHeight: CGFloat = 176
    /// The list rows (33 tall, 2 apart) that fit in `height`.
    nonisolated static func rows(fitting height: CGFloat) -> Int { max(0, Int((height + 2) / 35)) }

    /// A narrow list's rows in `height`: all of them when they fit, else as many as leave room for See all (18).
    nonisolated static func listRows(_ count: Int, fitting height: CGFloat) -> (rows: Int, seeAll: Bool) {
        if count <= rows(fitting: height) { return (count, false) }
        return (max(1, rows(fitting: height - 18)), true)
    }
    static let conversationHeight: CGFloat = 280
    private var openedAloneAt: Date?
    private var isPaired = false
    private var heightNudge: CGFloat = 0

    var contentHeight: CGFloat {
        if page == .notifications, let focused = focusedNotification {
            if !appChats[focused].isEmpty { return Self.conversationHeight }
            return max(Self.pageHeight, FocusedNotification.height(for: focused, picture: picture(for: focused)))
        }
        return page == .messages && (openThreadID != nil || composingNew) ? Self.conversationHeight : Self.pageHeight
    }

    @Published private(set) var isConnected = false
    @Published private(set) var bridgeVersion = 1
    @Published private(set) var sharing = false
    var autoPrivacy: Bool { host?.preferences.value(forKey: "autoPrivacy", default: true) ?? true }
    var manualPrivacy: Bool { host?.preferences.value(forKey: "manualPrivacy", default: false) ?? false }
    enum Automation: String {
        case hideAway, quietNearby, connectionAlerts
    }
    private var connectionAlerts: [String: Task<Void, Never>] = [:]

    func enabled(_ rule: Automation) -> Bool {
        host?.preferences.value(forKey: rule.rawValue, default: false) ?? false
    }

    func setAutomation(_ rule: Automation, _ value: Bool) {
        let wasPrivate = privatePreviews
        setPreference(value, forKey: rule.rawValue)
        if rule == .connectionAlerts, !value { cancelConnectionAlerts() }
        if wasPrivate != privatePreviews { privacyChanged() }
        quietNearbyHUD()
    }

    private func quietNearbyHUD() {
        if let hudNotification, enabled(.quietNearby),
           devices.contains(where: { $0.id == hudNotification.deviceId && $0.near == true }) { closeHUD() }
    }

    private func cancelConnectionAlerts() {
        connectionAlerts.values.forEach { $0.cancel() }
        connectionAlerts = [:]
    }

    private func connectionChanges(from previous: [MandoDevice]) {
        guard enabled(.connectionAlerts) else { return }
        for old in previous where old.isPhone {
            guard let next = devices.first(where: { $0.id == old.id }) else {
                connectionAlerts.removeValue(forKey: old.id)?.cancel()
                continue
            }
            guard next.online != old.online else { continue }
            // A second edge inside the grace period is a network handoff, not a disconnect.
            if let pending = connectionAlerts.removeValue(forKey: old.id) {
                pending.cancel()
                continue
            }
            connectionAlerts[old.id] = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(8)) } catch { return }
                guard let self else { return }
                self.connectionAlerts[old.id] = nil
                self.postBanner("mando.connection.\(old.id)", title: next.online ? "Phone connected" : "Phone disconnected",
                                body: self.privatePreviews ? nil : next.name, symbol: next.online ? "iphone" : "iphone.slash")
            }
        }
    }

    var privatePreviews: Bool { manualPrivacy || (autoPrivacy && sharing) || (enabled(.hideAway) && phone?.near != true) }

    func setPrivacy(manual: Bool? = nil, automatic: Bool? = nil) {
        let wasPrivate = privatePreviews
        if let manual { setPreference(manual, forKey: "manualPrivacy") }
        if let automatic {
            if automatic, !autoPrivacy, bridgeVersion >= 2, !isSample { sharing = true }
            setPreference(automatic, forKey: "autoPrivacy")
            client?.send(["type": "privacy.observe", "enabled": automatic])
        }
        if wasPrivate != privatePreviews { privacyChanged() }
    }

    private func privacyChanged() {
        if privatePreviews {
            closeHUD()
            host?.notifications.withdrawAll()
            closePrivateDetail()
        }
        if let key = callHUDKey, let current = notifications.first(where: { $0.key == key }) { announceCall(current) }
        publishActivity()
    }

    func closePrivateDetail() {
        guard privatePreviews else { return }
        if focusedKey != nil { unfocus() }
        if openThreadID != nil { openThread(nil) }
        if composingNew { composeNew(false) }
    }
    @Published private(set) var devices: [MandoDevice] = []
    @Published private(set) var ringing: Set<String> = []
    /// Newest first.
    @Published private(set) var notifications: [PhoneNotification] = []
    /// Apple Intelligence summaries by list (an app's package, or "earlier"), each for the notifications it was made from.
    @Published private(set) var summaries: [String: NotificationSummary.State] = [:]
    private var summaryTasks: [String: Task<Void, Never>] = [:]
    @Published private(set) var nowPlaying: [String: NowPlaying] = [:]
    @Published private var droppyControlsPhone = false
    @Published private var drafts = Drafts()
    private var sendTimeouts: [String: Task<Void, Never>] = [:]
    var replyText: String {
        get { drafts[focusedNotification?.replyTarget] }
        set { drafts[focusedNotification?.replyTarget] = newValue }
    }
    var replyStatus: Drafts.Status { drafts.status(focusedNotification?.replyTarget) }
    func sending(_ notification: PhoneNotification) -> Bool { drafts.status(notification.replyTarget) == .sending }
    /// The notification shown on its own, in place of the list: all of it, its picture, its buttons, a reply field.
    @Published private(set) var focusedKey: String?
    private(set) var appChats = AppChats()
    private var pendingReplies: [String: String] = [:]
    private(set) var archivedChat: PhoneNotification?

    var focusedNotification: PhoneNotification? {
        archivedChat ?? focusedKey.flatMap { key in notifications.first { $0.key == key } }
    }

    @Published private(set) var threads: [MessageThread] = []
    @Published private(set) var openThreadID: String?
    @Published private(set) var conversation: [ChatMessage] = []
    @Published private(set) var messagesError: String?
    @Published private(set) var messagesLoading = false
    private var smsTarget: Drafts.Target? {
        if composingNew { return recipient.map { .sms(device: $0.phoneId, address: $0.number) } }
        return openThread.map { .sms(device: $0.phoneId, address: $0.address) }
    }
    var composeText: String {
        get { drafts[smsTarget] }
        set { drafts[smsTarget] = newValue }
    }
    var smsStatus: Drafts.Status { drafts.status(smsTarget) }
    /// A new text to someone, in place of the list: who it goes to (searched as typed), then the message.
    @Published private(set) var composingNew = false
    @Published var recipientQuery = ""
    @Published var recipient: PhoneContact?
    /// Contact searches waiting on Mando, by request id.
    private var contactRequests: [String: CheckedContinuation<[PhoneContact], Never>] = [:]
    /// The contacts in Thunderstorm's current results.
    var foundContacts: [PhoneContact] = []

    /// Notifications that left the phone in the last day, newest first; text only.
    @Published private(set) var history: [PastNotification] = []

    /// Pinned first, then newest.
    @Published private(set) var clipboardHistory: [ClipboardEntry] = []
    /// Files on their way to or from the phone, newest first.
    @Published private(set) var transfers: [FileTransfer] = []
    @Published private(set) var transferHistory: [FileTransfer] = []
    private var expireTransfers: Task<Void, Never>?
    private var bannerEvents: AnyCancellable?
    /// Files the phone offers that are not answered yet, oldest first.
    @Published private(set) var fileOffers: [FileOffer] = []
    @Published private(set) var clipboardHistoryEnabled = true

    private var host: DropletHost?
    private var client: BridgeClient?
    /// Decoded icons, avatars and pictures, by notification key and kind.
    private var images: [String: [String: NSImage]] = [:]
    private var artwork: [String: NSImage] = [:]
    /// The same artwork as sent, for Droppy's player.
    private var artworkData: [String: Data] = [:]
    /// When each device's now-playing state arrived, to advance its position while it plays.
    private var mediaReceivedAt: [String: Date] = [:]
    private var batteryLatches: [String: LowBatteryLatch] = [:]
    private var messagesViewers = 0
    private let activitySubject = CurrentValueSubject<LiveActivityState?, Never>(nil)
    private let lockScreenSubject = CurrentValueSubject<LockScreenStatusEntry?, Never>(nil)
    private let mediaPlayerSubject = CurrentValueSubject<DropletMediaPlayerState, Never>(.empty)
    private let isSample: Bool

    public override init() {
        isSample = false
        super.init()
    }

    private init(sample: Void) {
        isSample = true
        super.init()
    }

    public func activate(host: DropletHost) throws {
        self.host = host
        if !isSample { page = host.preferences.value(forKey: "page", default: Page.home) }
        let cutoff = Date().timeIntervalSince1970 - PastNotification.maxAge
        let saved = host.preferences.value(forKey: "history", as: [PastNotification].self) ?? []
        history = saved.filter { $0.date >= cutoff && OTPCode.find(in: "\($0.title) \($0.body)") == nil }
        if saved.count != history.count { host.preferences.setValue(history, forKey: "history") }
        registerShortcuts()
        guard !isSample else {
            bridgeVersion = 2
            sharing = ProcessInfo.processInfo.environment["MANDO_SAMPLE_PRIVATE"] != nil
            // So the harness's surfaces have something to draw.
            setMuted("com.zhiliaoapp.musically", true)
            setMuted("com.pizzahut.sv", true)
            setHidden("com.pizzahut.sv", true)
            publishActivity()
            publishLockScreen()
            if let first = notifications.first {
                announce(first)
                if !privatePreviews, ProcessInfo.processInfo.environment["MANDO_SAMPLE_HUD_OPEN"] != nil { toggleHUDExpanded() }
            }
            return
        }
        bannerEvents = host.notifications.events.sink { [weak self] event in
            Task { @MainActor [weak self] in self?.notificationEvent(event) }
        }
        let client = BridgeClient()
        client.onLine = { [weak self] line in self?.handle(line) }
        client.onConnectionChange = { [weak self] connected in self?.connectionChanged(connected) }
        self.client = client
        client.start()
    }

    public func deactivate() {
        cancelConnectionAlerts()
        expireTransfers?.cancel()
        expireTransfers = nil
        sendTimeouts.values.forEach { $0.cancel() }
        sendTimeouts = [:]
        drafts = Drafts()
        pendingReplies = [:]
        appChats = AppChats()
        summaryTasks.values.forEach { $0.cancel() }
        summaryTasks = [:]
        bannerEvents = nil
        client?.stop()
        client = nil
        answerContactSearches()
        if hudNotification != nil { host?.hud.dismiss(id: Self.notificationHUDID) }
        host?.notifications.withdrawAll()
        activitySubject.send(nil)
        lockScreenSubject.send(nil)
        droppyControlsPhone = false
        mediaPlayerSubject.send(.empty)
        host = nil
    }

    // MARK: Bridge

    private func connectionChanged(_ connected: Bool) {
        isConnected = connected
        if connected {
            client?.send(["type": "privacy.observe", "enabled": autoPrivacy])
            if messagesViewers > 0 { client?.send(["type": "messages.open"]) }
            if let openThreadID { client?.send(["type": "messages.thread", "threadId": openThreadID]) }
            return
        }
        appsRequested = false
        cancelConnectionAlerts()
        bridgeVersion = 1
        closeHUD()
        host?.hud.dismiss(id: Self.callHUDID)
        callHUDKey = nil
        hotspotRequested = nil
        // An unanswered offer is declined on its own; the rows go with the connection.
        for offer in fileOffers { host?.notifications.withdraw(id: Self.offerBannerPrefix + offer.transferId) }
        fileOffers = []
        transfers = transfers.filter { $0.isFinished }
        // Mando resends everything on the next connect.
        devices = []
        ringing = []
        notifications = []
        threads = []
        conversation = []
        phoneApps = nil
        phoneAppsError = nil
        nowPlaying = [:]
        images = [:]
        artwork = [:]
        artworkData = [:]
        focusedKey = nil
        archivedChat = nil
        clipboardHistory = []
        answerContactSearches()
        publishActivity()
        publishLockScreen()
        publishMediaPlayer()
    }

    private struct Kind: Decodable { let type: String }
    private struct State: Decodable {
        let devices: [MandoDevice]
        let ringing: [String]?
        let bridgeVersion: Int?
        let sharing: Bool?
    }
    private struct ClipboardCopy: Decodable {
        let deviceId: String
        let text: String?
        let image: String?
    }
    private struct ClipboardHistory: Decodable {
        let enabled: Bool
        let entries: [ClipboardEntry]
    }
    private struct BridgeError: Decodable { let message: String }
    private struct SendResult: Decodable {
        let requestId: String
        let deviceId: String
        let ok: Bool?
    }
    private struct HotspotResult: Decodable { let ok: Bool }
    private struct Removed: Decodable {
        let deviceId: String
        let id: String
    }
    private struct Media: Decodable {
        let deviceId: String
        let nowPlaying: NowPlaying?
    }
    private struct Threads: Decodable { let threads: [MessageThread] }
    private struct Apps: Decodable {
        let apps: [PhoneApp]
        let error: String?
    }
    private struct History: Decodable {
        let threadId: String
        let messages: [ChatMessage]
    }
    private struct MessagesStatus: Decodable {
        let loading: Bool
        let error: String?
    }
    private struct Contacts: Decodable {
        let requestId: String
        let contacts: [PhoneContact]
    }

    func handle(_ line: Data) {
        let decoder = JSONDecoder()
        guard let kind = try? decoder.decode(Kind.self, from: line) else { return }
        switch kind.type {
        case "state":
            guard let state = try? decoder.decode(State.self, from: line) else { return }
            let wasPrivate = privatePreviews
            let previous = devices
            devices = state.devices
            connectionChanges(from: previous)
            quietNearbyHUD()
            ringing = Set(state.ringing ?? [])
            bridgeVersion = state.bridgeVersion ?? 1
            sharing = state.sharing ?? false
            if privatePreviews != wasPrivate { privacyChanged() }
            // The phone's apps once per connection, for "Open on Mac" and the app menu; Mando has them cached.
            if !appsRequested, let phone {
                appsRequested = true
                client?.send(["type": "apps", "deviceId": phone.id])
            }
            checkBattery()
            publishLockScreen()
        case "notification.posted":
            guard var posted = try? decoder.decode(PhoneNotification.self, from: line) else { return }
            let previous = notifications.first { $0.key == posted.key }
            // A reply-only snapshot may use the phone owner's name as the notification title.
            if posted.chatTitle == nil, posted.chatId != nil, posted.messages?.last?.outgoing == true,
               let previous, previous.replyTarget == posted.replyTarget {
                posted.chatTitle = previous.chatTitle ?? previous.headline
            }
            if focusedKey == posted.key, focusedNotification?.replyTarget != posted.replyTarget { unfocus() }
            if showsNotifications, !isHidden(posted.appPackage) { appChats.receive(posted) }
            if archivedChat?.replyTarget == posted.replyTarget {
                archivedChat = nil
                focusedKey = posted.key
            }
            notifications.removeAll { $0.key == posted.key }
            notifications.append(posted)
            notifications.sort { $0.timestamp > $1.timestamp }
            // Back on the phone (a snooze ended): no longer past.
            if history.contains(where: { $0.key == posted.key }) { saveHistory(history.filter { $0.key != posted.key }) }
            images[posted.key] = nil
            rememberApp(package: posted.appPackage, name: posted.appName)
            publishActivity()
            guard posted.replay != true else { return }
            if let live = posted.live {
                // A call rings in the notch until answered or gone; other live updates only move the live activity.
                if live.isCall, previous == nil || previous?.live?.chronometerBaseMs != live.chronometerBaseMs { announceCall(posted) }
            } else if previous == nil || previous?.title != posted.title || previous?.body != posted.body {
                // An update that only adds suggestions or changes nothing visible is not news.
                announce(posted)
            } else if hudNotification?.key == posted.key {
                // Same text, new suggestions or buttons: refresh the card in place without announcing again.
                hudNotification = posted
                presentNotificationHUD()
            }
        case "notification.removed":
            guard let removed = try? decoder.decode(Removed.self, from: line) else { return }
            let key = "\(removed.deviceId)|\(removed.id)"
            if let gone = notifications.first(where: { $0.key == key }) { remember(gone) }
            notifications.removeAll { $0.key == key }
            images[key] = nil
            if focusedKey == key {
                if let chat = history.first(where: { $0.key == key })?.chat { archivedChat = chat }
                else { unfocus() }
            }
            // Gone from the phone (read or dismissed there): the card goes too, held or not.
            if hudNotification?.key == key { closeHUD() }
            if callHUDKey == key {
                callHUDKey = nil
                host?.hud.dismiss(id: Self.callHUDID)
            }
            publishActivity()
        case "media":
            guard let media = try? decoder.decode(Media.self, from: line) else { return }
            if let playing = media.nowPlaying {
                // Mando sends artwork only when it changed; keep the last one otherwise.
                if let base64 = playing.artworkBase64, let data = Data(base64Encoded: base64) {
                    artwork[media.deviceId] = NSImage(data: data)
                    artworkData[media.deviceId] = data
                }
                nowPlaying[media.deviceId] = playing
                mediaReceivedAt[media.deviceId] = Date()
            } else {
                nowPlaying[media.deviceId] = nil
                artwork[media.deviceId] = nil
                artworkData[media.deviceId] = nil
                mediaReceivedAt[media.deviceId] = nil
            }
            publishActivity()
            publishMediaPlayer()
        case "send.result":
            guard let result = try? decoder.decode(SendResult.self, from: line) else { return }
            finishSend(result.requestId, device: result.deviceId, ok: result.ok)
        case "clipboard.copied":
            host?.feedback.play(.success)
        case "messages.threads":
            if let list = try? decoder.decode(Threads.self, from: line) { threads = list.threads }
        case "apps":
            guard let list = try? decoder.decode(Apps.self, from: line) else { return }
            // Icons follow the list in batches; each one is decoded once.
            for app in list.apps where appIcons[app.package] == nil {
                if let base64 = app.icon, let data = Data(base64Encoded: base64) { appIcons[app.package] = NSImage(data: data) }
            }
            phoneAppsError = list.error
            if list.error == nil { phoneApps = list.apps }
        case "messages.history":
            guard let history = try? decoder.decode(History.self, from: line), history.threadId == openThreadID else { return }
            conversation = history.messages
        case "clipboard":
            guard alertsClipboard, let copy = try? decoder.decode(ClipboardCopy.self, from: line) else { return }
            let name = devices.first { $0.id == copy.deviceId }?.name ?? "phone"
            postBanner("mando.clipboard", title: "Copied from \(name)", body: privatePreviews ? nil : copy.text ?? (copy.image != nil ? "An image" : nil),
                       symbol: "doc.on.clipboard")
        case "clipboard.history":
            guard let history = try? decoder.decode(ClipboardHistory.self, from: line) else { return }
            clipboardHistory = history.entries
            clipboardHistoryEnabled = history.enabled
        case "error":
            guard let error = try? decoder.decode(BridgeError.self, from: line) else { return }
            host?.feedback.play(.failure)
            postBanner("mando.error", title: "Mando", body: privatePreviews ? "Action failed" : error.message, symbol: "exclamationmark.triangle")
        case "hotspot.result":
            guard let result = try? decoder.decode(HotspotResult.self, from: line) else { return }
            hotspotRequested = nil
            host?.feedback.play(result.ok ? .success : .failure)
        case "files.error":
            guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let deviceId = object["deviceId"] as? String, let reason = object["reason"] as? String else { return }
            let name = phoneName(deviceId)
            let message = switch reason {
            case "disabled": "Turn on Files on your Mac in Mando on \(name)."
            case "no_permission": "Allow Mando all files access on \(name)."
            case "timeout": "\(name) didn't answer. Check that Mando is up to date and running there."
            default: "Mando couldn't show \(name)'s files in Finder."
            }
            host?.feedback.play(.failure)
            postBanner("mando.files", title: "Files", body: message, symbol: "folder.badge.questionmark")
        case "file.offer":
            guard let offer = try? decoder.decode(FileOffer.self, from: line),
                  !fileOffers.contains(where: { $0.id == offer.id }) else { return }
            fileOffers.append(offer)
            let size = ByteCountFormatter.string(fromByteCount: offer.size, countStyle: .file)
            host?.notifications.post(DropletNotification(
                id: Self.offerBannerPrefix + offer.transferId, title: "\(phoneName(offer.deviceId)) wants to send a file",
                body: privatePreviews ? size : "\(offer.name), \(size)", systemImage: "arrow.down.doc",
                actions: [DropletNotificationAction(id: "accept", title: "Accept"),
                          DropletNotificationAction(id: "decline", title: "Decline")]))
        case "file.transfer":
            guard var transfer = try? decoder.decode(FileTransfer.self, from: line) else { return }
            transfer.updated = Date()
            if transfer.state != "offered" { fileOffers.removeAll { $0.id == transfer.id } }
            let now = Date()
            if transfer.isFinished {
                transferHistory = [transfer] + transferHistory.filter { $0.id != transfer.id }.prefix(19)
            }
            transfers = ([transfer] + transfers.filter { $0.id != transfer.id }).filter { Self.keepTransfer($0, now: now) }
            if transfer.isFinished {
                scheduleTransferExpiry()
                host?.notifications.withdraw(id: Self.offerBannerPrefix + transfer.transferId)
            }
            if transfer.state == "done" { host?.feedback.play(.success) }
        case "messages.status":
            guard let status = try? decoder.decode(MessagesStatus.self, from: line) else { return }
            messagesLoading = status.loading
            messagesError = status.error
        case "messages.contacts":
            guard let found = try? decoder.decode(Contacts.self, from: line) else { return }
            contactRequests.removeValue(forKey: found.requestId)?.resume(returning: found.contacts)
        default:
            break
        }
    }

    // MARK: Pages

    func focusSearch() { host?.shelf.requestKeyboardFocus() }

    func select(_ page: Page) {
        guard page != self.page else { return }
        if self.page == .messages { closePrivateDetail() }
        if focusedKey != nil { unfocus() }
        let height = contentHeight
        self.page = page
        host?.preferences.setValue(page, forKey: "page")
        // Away from or back to an open conversation.
        if contentHeight != height { host?.shelf.invalidateLayout(for: Self.widgetID) }
    }

    /// Opens the shelf on one page of the widget, alone, so it shows its full composition.
    func reveal(_ page: Page) {
        select(page)
        openAlone()
    }

    private func openAlone() {
        openedAloneAt = .now
        host?.shelf.open(revealing: Self.widgetID)
    }

    /// Droppy 17's nightly draws the Home row again a moment after a widget opens alone from it, at the lone widget's
    /// width, until a declared height changes.
    /// shortcut: a point of height, up or down, brings the lone widget back (Droppy misses some, so it tries again);
    /// delete it once Droppy keeps it.
    func pairedChanged(_ paired: Bool) {
        isPaired = paired
        guard paired, let openedAloneAt, Date.now.timeIntervalSince(openedAloneAt) < 1 else { return }
        self.openedAloneAt = nil
        Task {
            for _ in 0..<6 where isPaired {
                heightNudge = 1 - heightNudge
                host?.shelf.invalidateLayout(for: Self.widgetID)
                try? await Task.sleep(for: .milliseconds(120))
            }
        }
    }

    /// The full widget with this notification on its own (from the list, the narrow card, home or the notch).
    func open(_ notification: PhoneNotification) {
        select(.notifications)
        archivedChat = nil
        focusedKey = notification.key
        host?.shelf.invalidateLayout(for: Self.widgetID)
        openAlone()
        if focusedNotification?.hasReply == true { host?.shelf.requestKeyboardFocus() }
    }

    func openEarlier(_ chat: PhoneNotification) {
        if let live = notifications.first(where: { $0.replyTarget == chat.replyTarget }) {
            open(live)
        } else {
            archivedChat = chat
            focusedKey = chat.key
            host?.shelf.invalidateLayout(for: Self.widgetID)
            openAlone()
        }
    }

    /// Back to the list, at the page's usual height.
    func unfocus() {
        archivedChat = nil
        focusedKey = nil
        host?.shelf.invalidateLayout(for: Self.widgetID)
    }

    /// From the narrow card: the full widget, in this conversation.
    func open(_ thread: MessageThread) {
        reveal(.messages)
        openThread(thread)
    }


    // MARK: Phone

    var phone: MandoDevice? {
        devices.first { $0.isPhone && $0.online } ?? devices.first { $0.isPhone }
    }

    var isRingingPhone: Bool {
        guard let phone else { return false }
        return ringing.contains(phone.id)
    }

    func openLocation(_ id: String) {
        guard !privatePreviews, let phone, id == phone.id, let url = phone.location?.mapsURL else { return }
        openLink(url)
    }

    func clearLocation(_ id: String) {
        client?.send(["type": "location.clear", "deviceId": id])
    }

    func ringPhone() {
        guard let phone else { return }
        client?.send(["type": "ring", "deviceId": phone.id])
    }

    func openInMando(_ target: String) {
        client?.send(["type": "open", "target": target])
        host?.shelf.close()
    }

    static func macAppURL(lookup: (String) -> URL?) -> URL? {
        for id in macAppIDs {
            if let url = lookup(id) { return url }
        }
        return nil
    }

    func launchMacApp() {
        if let app = Self.macAppURL(lookup: NSWorkspace.shared.urlForApplication(withBundleIdentifier:)) {
            openMacApp(app)
        } else {
            postBanner("mando.missing", title: "Mando isn't installed", body: "Install Mando on this Mac first.", symbol: "iphone")
        }
    }

    // MARK: Notifications

    /// What the widget lists: every notification of an app the user shows, the live ones apart.
    var visibleNotifications: [PhoneNotification] {
        guard showsNotifications else { return [] }
        let hidden = hiddenApps
        return notifications.filter { !hidden.contains($0.appPackage) }
    }

    var previews: [PhoneNotification] {
        let visible = visibleNotifications
        let favorites = favoriteApps
        let priority = favoriteSenders
        let ordered = favorites.isEmpty && priority.isEmpty ? visible : visible.sorted {
            let a = priority.contains($0.senderKey) ? 2 : favorites.contains($0.appPackage) ? 1 : 0
            let b = priority.contains($1.senderKey) ? 2 : favorites.contains($1.appPackage) ? 1 : 0
            return a > b
        }
        return privatePreviews ? ordered.map(\.privatePreview) : ordered
    }

    var liveNotifications: [PhoneNotification] {
        previews.filter { $0.live != nil }.sorted { ($0.live?.isCall == true ? 0 : 1) < ($1.live?.isCall == true ? 0 : 1) }
    }

    /// Grouped by app, the app with the newest notification first.
    func notificationGroups(matching query: String = "") -> [NotificationGroup] {
        var order: [String] = []
        var byApp: [String: [PhoneNotification]] = [:]
        for notification in previews where notification.live == nil && notification.matches(query) {
            if byApp[notification.appPackage] == nil { order.append(notification.appPackage) }
            byApp[notification.appPackage, default: []].append(notification)
        }
        return order.map { package in
            let list = byApp[package] ?? []
            return NotificationGroup(appPackage: package, appName: list.first?.appName ?? package, notifications: list)
        }
    }

    func dismiss(_ notification: PhoneNotification) {
        client?.send(["type": "dismiss", "deviceId": notification.deviceId, "id": notification.id])
    }

    func startReply(to notification: PhoneNotification) {
        open(notification)
    }

    func sendReply() {
        if let target = focusedNotification?.replyTarget { sendDraft(target) }
    }

    private func sendDraft(_ target: Drafts.Target, confirmed: Bool = false) {
        let text = drafts[target].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, drafts.status(target) != .sending else { return }
        guard isConnected, devices.contains(where: { $0.id == target.device && $0.online }) else {
            postBanner("mando.send", title: "Phone offline", body: "Your draft is still here.", symbol: "iphone.slash")
            return
        }
        if drafts.status(target) == .unknown, !confirmed {
            Task { [weak self] in
                guard await DropletConfirmationDialog.confirm(title: "Send again?", message: "The phone didn't confirm. Check it first to avoid sending twice.",
                                                              confirmTitle: "Send again", symbol: "message"),
                      let self, self.drafts.status(target) == .unknown,
                      self.drafts[target].trimmingCharacters(in: .whitespacesAndNewlines) == text else { return }
                self.sendDraft(target, confirmed: true)
            }
            return
        }
        var command: [String: Any]
        let limit: Int
        switch target {
        case .reply(let chat):
            guard let current = notifications.first(where: { $0.replyTarget == target && $0.hasReply }) else {
                postBanner("mando.send", title: "Reply unavailable", body: "The phone no longer offers a reply.", symbol: "message")
                return
            }
            limit = 4000
            command = ["type": "reply", "deviceId": chat.device, "id": current.id, "postedAt": current.timestamp, "text": text]
        case .sms(let device, let address):
            limit = 1600
            command = ["type": "messages.send", "phoneId": device, "address": address, "body": text]
        }
        guard text.utf16.count <= limit else {
            postBanner("mando.send", title: "Message too long", body: "Use up to \(limit) characters.", symbol: "message")
            return
        }
        guard let request = drafts.begin(target) else { return }
        if case .reply = target { pendingReplies[request] = text }
        command["requestId"] = request
        client?.send(command)
        sendTimeouts[request] = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
            self?.finishSend(request, device: target.device, ok: nil)
        }
    }

    private func finishSend(_ request: String, device: String, ok: Bool?) {
        guard let target = drafts.complete(request, device: device, ok: ok) else { return }
        let reply = pendingReplies.removeValue(forKey: request)
        sendTimeouts.removeValue(forKey: request)?.cancel()
        guard ok == true else {
            host?.feedback.play(.failure)
            postBanner("mando.send", title: ok == nil ? "Send not confirmed" : "Message not sent",
                       body: ok == nil ? "Check your phone before sending again." : "Open the draft to retry.", symbol: "message")
            return
        }
        host?.feedback.play(.success)
        if case .reply(let chat) = target, let reply {
            appChats.append(AppMessage(timestamp: Int64(Date().timeIntervalSince1970 * 1000),
                                       sender: nil, text: reply, outgoing: true), to: chat)
        }
        if composingNew, smsTarget == target { composeNew(false) }
    }

    func revealNotifications() {
        closeHUD()
        if focusedKey != nil { unfocus() }
        reveal(.notifications)
    }

    /// Hides it on the phone for a while; Android shows it again afterwards, and it comes back here and in the notch.
    func snooze(_ notification: PhoneNotification, minutes: Int) {
        client?.send(["type": "snooze", "deviceId": notification.deviceId, "id": notification.id, "minutes": minutes])
        if focusedKey == notification.key { unfocus() }
        if hudNotification?.key == notification.key { closeHUD() }
    }

    /// The history the page lists: the apps the user shows.
    var visibleHistory: [PastNotification] {
        guard showsNotifications, !privatePreviews else { return [] }
        let hidden = hiddenApps
        return history.filter { !hidden.contains($0.appPackage) }
    }

    /// A notification read or dismissed on the phone (or here) stays readable for a day. Calls and progress don't.
    private func remember(_ notification: PhoneNotification) {
        guard notification.live == nil, notification.otpCode == nil, showsNotifications, !isHidden(notification.appPackage) else { return }
        let chat = appChats[notification].isEmpty ? nil : PhoneNotification(
            deviceId: notification.deviceId, id: notification.id, appPackage: notification.appPackage, appName: notification.appName,
            title: notification.title, body: notification.body, iconBase64: nil, hasReply: false, timestamp: notification.timestamp,
            replay: nil, chatId: notification.chatId, chatTitle: notification.chatTitle
        )
        saveHistory(PastNotification.adding(PastNotification(
            key: notification.key, appPackage: notification.appPackage, appName: notification.appName,
            title: notification.title, body: notification.body, date: notification.date.timeIntervalSince1970, chat: chat
        ), to: history))
    }

    func clearHistory() {
        if archivedChat != nil { unfocus() }
        appChats = AppChats()
        saveHistory([])
    }

    /// The summary of the list `id`, while it still holds exactly `keys`.
    func summary(for id: String, keys: [String]) -> NotificationSummary.State? {
        summaries[id].flatMap { $0.keys == keys ? $0 : nil }
    }

    func summarize(id: String, keys: [String], lines: [String]) {
        guard summary(for: id, keys: keys) == nil else { return }
        withAnimation(DroppyAnimation.notchOpen) { summaries[id] = NotificationSummary.State(keys: keys) }
        summaryTasks[id]?.cancel()
        summaryTasks[id] = Task { [weak self] in
            let text = await NotificationSummary.summarize(lines)
            guard let self, !Task.isCancelled, self.summaries[id]?.keys == keys else { return }
            self.summaryTasks[id] = nil
            withAnimation(DroppyAnimation.notchOpen) { self.summaries[id] = text.map { NotificationSummary.State(keys: keys, text: $0) } }
            if text == nil { self.host?.feedback.play(.failure) }
        }
    }

    private func saveHistory(_ list: [PastNotification]) {
        history = list
        host?.preferences.setValue(list, forKey: "history")
    }

    func icon(for notification: PhoneNotification) -> NSImage? { image(notification, "icon", notification.iconBase64) }
    func avatar(for notification: PhoneNotification) -> NSImage? {
        guard notification.avatarBase64 != nil else { return nil }
        return image(notification, "avatar", notification.avatarBase64)
    }
    func picture(for notification: PhoneNotification) -> NSImage? {
        guard notification.pictureBase64 != nil else { return nil }
        return image(notification, "picture", notification.pictureBase64)
    }

    private func image(_ notification: PhoneNotification, _ kind: String, _ base64: String?) -> NSImage? {
        if let cached = images[notification.key]?[kind] { return cached }
        guard let base64, let data = Data(base64Encoded: base64), let image = NSImage(data: data) else { return nil }
        images[notification.key, default: [:]][kind] = image
        return image
    }

    func perform(_ action: NotificationAction, on notification: PhoneNotification) {
        client?.send(["type": "action", "deviceId": notification.deviceId, "id": notification.id, "index": action.index])
        if hudNotification?.key == notification.key { closeHUD() }
    }

    /// Sends a suggested reply as it is.
    func quickReply(_ text: String, to notification: PhoneNotification) {
        let target = notification.replyTarget
        guard drafts[target].isEmpty else {
            closeHUD()
            open(notification)
            return
        }
        drafts[target] = text
        sendDraft(target)
        if hudNotification?.key == notification.key { closeHUD() }
    }

    /// The Mac app for the notification's phone app, opened (or brought forward) through Droppy.
    func openMacApp(_ app: URL, for notification: PhoneNotification? = nil) {
        if let notification, notification.opensChat == true, isConnected {
            client?.send(["type": "conversation.open", "deviceId": notification.deviceId,
                          "id": notification.id, "postedAt": notification.timestamp])
            return
        }
        if host?.workspace.open(app) == true { host?.feedback.play(.success) }
    }

    func openLink(_ url: URL) {
        host?.workspace.open(url)
    }

    @discardableResult
    func copyCode(_ code: String) -> Bool {
        guard host?.workspace.copyToPasteboard(code) == true else { return false }
        host?.feedback.play(.success)
        return true
    }

    /// The newest login code on the phone from the last 15 minutes; an older one has almost always expired.
    var latestCode: (code: String, notification: PhoneNotification)? {
        let cutoff = Date().addingTimeInterval(-15 * 60)
        return visibleNotifications.lazy.filter { $0.date > cutoff }
            .compactMap { notification in notification.otpCode.map { ($0, notification) } }.first
    }

    func copyLatestCode() {
        guard let latest = latestCode else {
            host?.feedback.play(.failure)
            postBanner("mando.code", title: "No recent login code", body: "None arrived on the phone in the last 15 minutes.",
                       symbol: "number")
            return
        }
        guard copyCode(latest.code) else { return }
        postBanner("mando.code", title: "Login code copied", body: "From \(latest.notification.appName)", symbol: "number")
    }

    /// Mando copies the whole text (the row has only its first 500 characters) and moves it to the top.
    func copy(_ entry: ClipboardEntry) {
        client?.send(["type": "clipboard.copy", "id": entry.id])
    }

    func pin(_ entry: ClipboardEntry) {
        client?.send(["type": "clipboard.pin", "id": entry.id, "pinned": !entry.pinned])
    }

    func remove(_ entry: ClipboardEntry) async {
        guard await DropletConfirmationDialog.confirm(title: "Delete clipboard entry?", message: "This removes the copy from the Mac's clipboard history.",
                                                      confirmTitle: "Delete", symbol: "trash", isDestructive: true) else { return }
        client?.send(["type": "clipboard.remove", "id": entry.id])
    }



    // MARK: Media

    func showsHomeMedia(paired: Bool) -> Bool {
        !(paired && droppyControlsPhone) && currentMedia != nil
    }

    /// The phone's session, playing ones first.
    var currentMedia: (deviceID: String, playing: NowPlaying)? {
        // An app that keeps its media session open after it stops has no song to show: no tile, no player, no activity.
        let sessions = nowPlaying.filter { !$0.value.title.trimmingCharacters(in: .whitespaces).isEmpty }
            .sorted { $0.key < $1.key }
        let pick = sessions.first { $0.value.isPlaying } ?? sessions.first
        return pick.map { ($0.key, $0.value) }
    }

    func artwork(for deviceID: String) -> NSImage? { artwork[deviceID] }

    func media(_ action: String) {
        client?.send(["type": "media", "action": action])
    }

    /// Where playback is now: the last reported position, advanced by the time since while it plays.
    func mediaPosition(at date: Date = Date()) -> Int {
        guard let media = currentMedia else { return 0 }
        var position = media.playing.positionMs
        if media.playing.isPlaying, let received = mediaReceivedAt[media.deviceID] {
            position += Int(date.timeIntervalSince(received) * 1000)
        }
        return media.playing.durationMs > 0 ? min(position, media.playing.durationMs) : position
    }

    func seek(toFraction fraction: Double) {
        guard let media = currentMedia, media.playing.durationMs > 0 else { return }
        seek(toMs: Int(Double(media.playing.durationMs) * min(1, max(0, fraction))))
    }

    private func seek(toMs ms: Int) {
        guard let media = currentMedia, media.playing.durationMs > 0 else { return }
        client?.send(["type": "media", "action": media.playing.isPlaying ? "play" : "pause",
                      "seekMs": min(media.playing.durationMs, max(0, ms))])
    }

    /// The phone's song in Droppy's own player (Music widget, floating player, lock screen, lyrics), as Mando's.
    private func publishMediaPlayer() {
        guard let media = currentMedia else {
            mediaPlayerSubject.send(.empty)
            return
        }
        let playing = media.playing
        mediaPlayerSubject.send(DropletMediaPlayerState(
            isShuffleEnabled: playing.shuffle ?? false,
            repeatMode: playing.repeatMode.flatMap(DropletMediaRepeatMode.init(rawValue:)) ?? .off,
            queue: (playing.queue ?? []).map { entry in
                DropletMediaQueueItem(id: entry.id, title: entry.title, artist: entry.artist,
                                      artworkData: entry.art.flatMap { Data(base64Encoded: $0) },
                                      isCurrent: entry.current, isUpcoming: !entry.current)
            },
            queueStatusMessage: playing.queue == nil ? "The phone's player shares no queue" : nil
        ))
    }

    func volume(up: Bool) {
        client?.send(["type": "volume", "direction": up ? "up" : "down"])
    }

    /// The phone's music volume, 0-100.
    func setVolume(_ level: Int) {
        client?.send(["type": "volume", "level": min(100, max(0, level))])
    }

    // MARK: Messages

    /// Refresh the inbox count while at least one Phone widget is visible.
    func messagesVisible(_ visible: Bool) {
        messagesViewers = max(0, messagesViewers + (visible ? 1 : -1))
        if visible, messagesViewers == 1 {
            client?.send(["type": "messages.open"])
        } else if !visible, messagesViewers == 0 {
            client?.send(["type": "messages.close"])
        }
    }

    var openThread: MessageThread? { threads.first { $0.id == openThreadID } }
    var unreadCount: Int { threads.reduce(0) { $0 + $1.unread } }

    func openThread(_ thread: MessageThread?) {
        let height = contentHeight
        composingNew = false
        openThreadID = thread?.id
        conversation = []
        if contentHeight != height { host?.shelf.invalidateLayout(for: Self.widgetID) }
        guard let thread else { return }
        client?.send(["type": "messages.thread", "threadId": thread.id])
        host?.shelf.requestKeyboardFocus()
    }

    func sendMessage() {
        if let smsTarget { sendDraft(smsTarget) }
    }

    /// The new-message composer in place of the list, or back to the list.
    func composeNew(_ composing: Bool) {
        let height = contentHeight
        composingNew = composing
        openThreadID = nil
        recipientQuery = ""
        recipient = nil
        if contentHeight != height { host?.shelf.invalidateLayout(for: Self.widgetID) }
        if composing { host?.shelf.requestKeyboardFocus() }
    }

    /// From Thunderstorm: the composer, addressed to this contact.
    func compose(to contact: PhoneContact) {
        composeNew(true)
        recipient = contact
        reveal(.messages)
        host?.shelf.requestKeyboardFocus()
    }

    /// A number typed in the recipient field, when it reads as one.
    var typedNumber: String? {
        let query = recipientQuery.trimmingCharacters(in: .whitespaces)
        return Self.isPhoneNumber(query) ? query : nil
    }

    nonisolated static func isPhoneNumber(_ text: String) -> Bool {
        text.range(of: #"^\+?[0-9\-() ]{3,20}$"#, options: .regularExpression) != nil && text.contains(where: \.isNumber)
    }

    /// The phone's contacts matching a name or number, at most six, from Mando's copy of them; none after 3 seconds
    /// without an answer (an older Mando doesn't know the question).
    func searchContacts(_ query: String) async -> [PhoneContact] {
        let query = String(query.trimmingCharacters(in: .whitespaces).prefix(100))
        guard !query.isEmpty else { return [] }
        if isSample {
            return Self.sampleContacts.filter { $0.name.localizedCaseInsensitiveContains(query) || $0.number.contains(query) }
        }
        guard let client else { return [] }
        let id = UUID().uuidString
        return await withCheckedContinuation { continuation in
            contactRequests[id] = continuation
            client.send(["type": "messages.contacts", "requestId": id, "query": query])
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(3))
                self?.contactRequests.removeValue(forKey: id)?.resume(returning: [])
            }
        }
    }

    private func answerContactSearches() {
        let waiting = contactRequests.values
        contactRequests = [:]
        waiting.forEach { $0.resume(returning: []) }
    }

    // MARK: Settings

    var announcesNotifications: Bool {
        host?.preferences.value(forKey: "announce", default: true) ?? true
    }

    /// Master switch: off hides the phone's notifications everywhere in the droplet.
    var showsNotifications: Bool {
        host?.preferences.value(forKey: "show", default: true) ?? true
    }

    // MARK: Phone controls

    /// Opens one of the phone's apps in its own Mac window (Mando, over Shizuku), and gets the shelf out of its way.
    func openOnMac(_ package: String) {
        guard let phone else { return }
        client?.send(["type": "app.open", "deviceId": phone.id, "package": package])
        host?.shelf.close()
    }

    /// Whether the app has a launcher icon on the phone, so it can open as a window.
    func canOpenOnMac(_ package: String) -> Bool {
        phoneApps?.contains { $0.package == package } ?? false
    }

    /// The phone's apps that have notified most recently, for the top of the app menu.
    var recentApps: [PhoneApp] {
        var seen = Set<String>()
        return visibleNotifications.compactMap { notification in
            guard seen.insert(notification.appPackage).inserted else { return nil }
            return phoneApps?.first { $0.package == notification.appPackage }
        }
        .prefix(6).map { $0 }
    }

    /// An app's icon at menu size.
    func menuIcon(_ package: String) -> NSImage? {
        if let cached = menuIcons[package] { return cached }
        guard let icon = appIcons[package] else { return nil }
        let small = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            icon.draw(in: rect)
            return true
        }
        menuIcons[package] = small
        return small
    }

    private var menuIcons: [String: NSImage] = [:]
    private var appsRequested = false

    func setPhoneDND(_ enabled: Bool) {
        guard let phone else { return }
        client?.send(["type": "dnd", "deviceId": phone.id, "enabled": enabled])
    }

    /// Asks the phone to lock this Mac when it leaves Bluetooth range, or to stop; the switch follows the phone's answer.
    func setLockOnLeave(_ enabled: Bool) {
        guard let phone else { return }
        client?.send(["type": "lockOnLeave", "deviceId": phone.id, "enabled": enabled])
    }

    /// Opens an http(s) link on the phone: at once with Shizuku there, else from a notification on the phone.
    @discardableResult
    func openOnPhone(_ url: URL) -> Bool {
        guard let phone, phone.online, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host != nil else {
            return false
        }
        client?.send(["type": "url.open", "deviceId": phone.id, "url": url.absoluteString])
        return true
    }

    /// The phone's storage as a read-only volume in Finder, served and mounted by Mando.
    func showFilesInFinder() {
        guard let phone else { return }
        client?.send(["type": "files.show", "deviceId": phone.id])
    }

    /// An http(s) link copied on this Mac, for "Open copied link on the phone".
    var copiedLink: URL? {
        guard let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.contains(where: \.isWhitespace), let url = URL(string: text),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host != nil else { return nil }
        return url
    }

    /// The phone calls the number; the call itself, its audio included, stays on the phone.
    func call(_ number: String) {
        guard let phone, Self.isPhoneNumber(number) else { return }
        client?.send(["type": "phone.dial", "deviceId": phone.id, "number": number])
        host?.feedback.play(.success)
    }

    /// The hotspot state asked for and not yet confirmed; the button waits on it.
    @Published private(set) var hotspotRequested: Bool?

    func toggleHotspot() {
        guard let phone, let hotspot = phone.hotspot, hotspotRequested == nil else { return }
        let enable = !hotspot.enabled
        hotspotRequested = enable
        client?.send(["type": "hotspot", "deviceId": phone.id, "enabled": enable])
        // Bluetooth can fail without an answer; the button comes back either way.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(25))
            if self?.hotspotRequested == enable { self?.hotspotRequested = nil }
        }
    }

    /// Something to read, not act on, in Droppy's banner stack; a newer one with the same id replaces it.
    // MARK: Files

    static let offerBannerPrefix = "mando.file."
    /// What Mando takes in one go.
    static let maxFilesPerDrop = 20

    private func scheduleTransferExpiry() {
        expireTransfers?.cancel()
        guard let next = transfers.filter(\.isFinished).map(\.expiresAt).min() else { return }
        expireTransfers = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(0, next.timeIntervalSinceNow))) } catch { return }
            self?.transfers.removeAll { $0.isFinished && $0.expiresAt <= .now }
            self?.scheduleTransferExpiry()
        }
    }

    nonisolated static func isRegularFile(_ url: URL) -> Bool {
        url.isFileURL && (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }

    /// Files go to the phone, which asks there before saving them; a web link opens on the phone.
    func receiveDrop(_ urls: [URL]) -> Bool {
        guard let phone, isConnected, phone.online else { return false }
        let files = urls.filter(Self.isRegularFile)
        guard files.count <= Self.maxFilesPerDrop else {
            postBanner("mando.file.limit", title: "Send up to \(Self.maxFilesPerDrop) files at once",
                       body: "Split this drop into smaller batches.", symbol: "doc.on.doc")
            return false
        }
        if urls.filter(\.isFileURL).count != files.count {
            postBanner("mando.file.folder", title: "Only files can go to the phone",
                       body: "Compress a folder first, then drop the archive.", symbol: "folder")
            return false
        }
        if !files.isEmpty {
            client?.send(["type": "file.send", "deviceId": phone.id, "paths": files.map(\.path)])
            return true
        }
        return urls.first.map { openOnPhone($0) } ?? false
    }

    /// Answers a file the phone offers; declining is what happens on its own after two minutes.
    func respond(to offer: FileOffer, accept: Bool) {
        fileOffers.removeAll { $0.id == offer.id }
        host?.notifications.withdraw(id: Self.offerBannerPrefix + offer.transferId)
        client?.send(["type": "file.respond", "transferId": offer.transferId, "accept": accept])
    }

    func cancel(_ transfer: FileTransfer) {
        client?.send(["type": "file.cancel", "transferId": transfer.transferId])
    }

    func canRetry(_ transfer: FileTransfer) -> Bool {
        transfer.outgoing && transfer.isFinished && transfer.state != "done" && bridgeVersion >= 2
            && devices.contains { $0.id == transfer.deviceId && $0.online }
    }

    func retry(_ transfer: FileTransfer) {
        guard canRetry(transfer) else { return }
        client?.send(["type": "file.retry", "transferId": transfer.id, "deviceId": transfer.deviceId])
        transferHistory.removeAll { $0.id == transfer.id }
        transfers.removeAll { $0.id == transfer.id }
    }

    func reveal(_ transfer: FileTransfer) {
        guard let path = transfer.path else { return }
        host?.workspace.revealInFinder(URL(fileURLWithPath: path))
    }

    /// A banner's Accept or Decline on a file offer.
    func notificationEvent(_ event: DropletNotificationEvent) {
        guard case .action(let id, let actionID) = event, id.hasPrefix(Self.offerBannerPrefix),
              let offer = fileOffers.first(where: { Self.offerBannerPrefix + $0.transferId == id }) else { return }
        respond(to: offer, accept: actionID == "accept")
    }

    private func phoneName(_ deviceId: String) -> String {
        devices.first { $0.id == deviceId }?.name ?? "Your phone"
    }

    private func postBanner(_ id: String, title: String, body: String?, symbol: String) {
        host?.notifications.post(DropletNotification(id: id, title: title, body: body, systemImage: symbol))
    }

    // MARK: Apps

    /// The phone's launchable apps, `nil` until Mando answers.
    @Published private(set) var phoneApps: [PhoneApp]?
    @Published private(set) var phoneAppsError: String?
    private(set) var appIcons: [String: NSImage] = [:]
    @Published var appQuery = ""
    private var appsViewers = 0

    /// The settings and the apps page ask the phone for a fresh list when they open; Mando keeps sending changes
    /// (new icons, apps installed or removed) for the rest of the connection.
    func appsVisible(_ visible: Bool) {
        appsViewers = max(0, appsViewers + (visible ? 1 : -1))
        if visible, appsViewers == 1, let phone {
            client?.send(["type": "apps", "deviceId": phone.id])
        } else if !visible, appsViewers == 0 {
            appQuery = ""
        }
    }

    /// Every app the settings can name: the phone's launchable ones, and those without a launcher icon (system apps)
    /// that have shown a notification.
    private var appNames: [String: String] {
        var names = knownApps
        for app in phoneApps ?? [] { names[app.package] = app.label }
        return names
    }

    var allApps: [(package: String, name: String)] {
        appNames.map { (package: $0.key, name: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// The apps that do not announce: quiet in the widget only, or hidden from it too. Every other app announces.
    var appExceptions: [(package: String, name: String)] {
        let packages = mutedApps.union(hiddenApps)
        guard !packages.isEmpty else { return [] }
        let names = appNames
        return packages.map { (package: $0, name: names[$0] ?? $0) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var mutedApps: Set<String> {
        Set(host?.preferences.value(forKey: "mutedApps", as: [String].self) ?? [])
    }

    var favoriteApps: Set<String> { Set(host?.preferences.value(forKey: "favoriteApps", as: [String].self) ?? []) }
    var favoriteSenders: Set<String> { Set(host?.preferences.value(forKey: "favoriteSenders", as: [String].self) ?? []) }

    func toggleFavorite(_ value: String, sender: Bool = false) {
        let updated = (sender ? favoriteSenders : favoriteApps).symmetricDifference([value])
        setPreference(updated.sorted(), forKey: sender ? "favoriteSenders" : "favoriteApps")
    }

    var quietMacApps: Bool { host?.preferences.value(forKey: "quietMacApps", default: false) ?? false }

    func mode(_ package: String) -> AppMode {
        isHidden(package) ? .hide : isMuted(package) ? .show : .announce
    }

    func setMode(_ mode: AppMode, for package: String) {
        setHidden(package, mode == .hide)
        setMuted(package, mode != .announce)
        if mode != .announce, hudNotification?.appPackage == package { closeHUD() }
        if mode == .hide, focusedNotification?.appPackage == package { unfocus() }
        if mode != .announce, let key = callHUDKey, notifications.contains(where: { $0.key == key && $0.appPackage == package }) {
            host?.hud.dismiss(id: Self.callHUDID)
            callHUDKey = nil
        }
        publishActivity()
    }

    var hiddenApps: Set<String> {
        Set(host?.preferences.value(forKey: "hiddenApps", as: [String].self) ?? [])
    }

    func isHidden(_ package: String) -> Bool { hiddenApps.contains(package) }

    func setHidden(_ package: String, _ hidden: Bool) {
        var list = hiddenApps
        if hidden { list.insert(package) } else { list.remove(package) }
        setPreference(list.sorted(), forKey: "hiddenApps")
    }

    /// Announcements stay quiet until this moment.
    var announcementsPausedUntil: Date? {
        let seconds = host?.preferences.value(forKey: "pausedUntil", default: 0.0) ?? 0
        let date = Date(timeIntervalSince1970: seconds)
        return date > Date() ? date : nil
    }

    func pauseAnnouncements(for interval: TimeInterval?) {
        setPreference(interval.map { Date().addingTimeInterval($0).timeIntervalSince1970 } ?? 0, forKey: "pausedUntil")
    }

    var hudDuration: Double {
        host?.preferences.value(forKey: "hudDuration", default: 6.0) ?? 6
    }

    /// A HUD each time the phone's clipboard lands on the Mac.
    var alertsClipboard: Bool {
        host?.preferences.value(forKey: "clipboardAlerts", default: true) ?? true
    }

    var alertsLowBattery: Bool {
        host?.preferences.value(forKey: "lowBattery", default: true) ?? true
    }

    /// Apps the phone has shown notifications from, package to name, so the settings can mute each one.
    var knownApps: [String: String] {
        host?.preferences.value(forKey: "knownApps", as: [String: String].self) ?? [:]
    }

    func isMuted(_ package: String) -> Bool { mutedApps.contains(package) }

    func setMuted(_ package: String, _ muted: Bool) {
        var list = mutedApps
        if muted { list.insert(package) } else { list.remove(package) }
        setPreference(list.sorted(), forKey: "mutedApps")
    }

    func setPreference<Value: Codable>(_ value: Value, forKey key: String) {
        objectWillChange.send()
        host?.preferences.setValue(value, forKey: key)
        if key == "show" || key == "announce" || key == "pausedUntil" {
            if !showsNotifications || !announcesNotifications || announcementsPausedUntil != nil {
                closeHUD()
                host?.hud.dismiss(id: Self.callHUDID)
                callHUDKey = nil
            }
            if !showsNotifications, focusedKey != nil { unfocus() }
            publishActivity()
        }
    }

    private func rememberApp(package: String, name: String) {
        var apps = knownApps
        guard apps[package] != name else { return }
        apps[package] = name
        host?.preferences.setValue(apps, forKey: "knownApps")
    }

    // MARK: HUD

    /// The notification on the card in the notch, and whether the user holds it there: clicked open, or under the
    /// pointer. A held card is never replaced by a newer notification; those go to the widget and are counted on it.
    private var hudNotification: PhoneNotification?
    @Published private(set) var hudExpanded = false
    @Published private(set) var hudHovered = false
    @Published private(set) var arrivedWhileHeld = 0
    /// When the hold last changed. The host can take the card away (another surface claims the notch) without the
    /// hover ever ending, so a hold this old no longer holds back announcements.
    private var heldSince = Date.distantPast
    private var lastAnnounced = Date.distantPast

    private var hudHeld: Bool {
        guard hudNotification != nil, hudExpanded || hudHovered else { return false }
        return Date().timeIntervalSince(heldSince) < (hudExpanded ? 30 * 60 : 2 * 60)
    }

    private func announce(_ notification: PhoneNotification) {
        guard host != nil, showsNotifications, announcesNotifications, announcementsPausedUntil == nil,
              !isMuted(notification.appPackage), !isHidden(notification.appPackage) else { return }
        if enabled(.quietNearby), devices.contains(where: { $0.id == notification.deviceId && $0.near == true }) { return }
        if quietMacApps, !favoriteApps.contains(notification.appPackage), !favoriteSenders.contains(notification.senderKey),
           let app = MacCounterpart.app(package: notification.appPackage, name: notification.appName),
           NSWorkspace.shared.runningApplications.contains(where: { $0.bundleURL == app }) { return }
        let burst = hudNotification?.appPackage == notification.appPackage && Date().timeIntervalSince(lastAnnounced) < 3
        if (hudHeld || burst), hudNotification?.key != notification.key {
            arrivedWhileHeld += 1
            return
        }
        if hudNotification?.key != notification.key {
            hudExpanded = false
            hudHovered = false
            arrivedWhileHeld = 0
        }
        lastAnnounced = Date()
        hudNotification = notification
        presentNotificationHUD()
    }

    /// Presents, or updates in place, the card for the current notification in its current shape: compact with a
    /// timer, or open (clicked, or under the pointer) until closed.
    private func presentNotificationHUD(timer: TimeInterval? = nil) {
        guard let host, let original = hudNotification else { return }
        let notification = privatePreviews ? original.privatePreview : original
        let expanded = hudExpanded
        let layout = NotificationCard.layout(for: notification, geometry: host.environment.notchGeometry,
                                             picture: picture(for: notification), expanded: expanded)
        // A longer message stays up a little longer: a second more per line past two, at most six.
        let duration: TimeInterval? = expanded || hudHovered
            ? nil : timer ?? hudDuration + Double(min(6, max(0, layout.measuredLines - 2)))
        let presented = host.hud.present(DropletHUDRequest(
            id: Self.notificationHUDID, duration: duration,
            accessibilityLabel: privatePreviews ? "\(notification.appName): Preview hidden" : "\(notification.appName): \(notification.headline)",
            isExpanded: true, expandedContentHeight: layout.height
        ) { [weak self] in
            if let self { NotificationStrip(droplet: self, notification: notification) }
        } expanded: { [weak self] in
            if let self { NotificationCard(droplet: self, notification: notification, layout: layout, expanded: expanded) }
        })
        if !presented { clearHUD() }
    }

    /// A click on the card opens it (all the text, the picture large, every button) and keeps it until closed; a click
    /// on the open card folds it back with a few seconds left.
    func toggleHUDExpanded() {
        guard let hudNotification else { return }
        if privatePreviews {
            closeHUD()
            open(hudNotification)
            return
        }
        hudExpanded.toggle()
        heldSince = Date()
        if !hudExpanded { arrivedWhileHeld = 0 }
        presentNotificationHUD(timer: 4)
    }

    /// Under the pointer the card does not time out; leaving gives it a few more seconds.
    func hudHover(_ inside: Bool) {
        guard hudNotification != nil, hudHovered != inside else { return }
        hudHovered = inside
        heldSince = Date()
        if !hudExpanded { presentNotificationHUD(timer: 3) }
    }

    /// Takes the card down and leaves the notification on the phone.
    func closeHUD() {
        if hudNotification != nil { host?.hud.dismiss(id: Self.notificationHUDID) }
        clearHUD()
    }

    private func clearHUD() {
        hudNotification = nil
        hudExpanded = false
        hudHovered = false
        arrivedWhileHeld = 0
    }

    static let callHUDID = "mando.call"
    private var callHUDKey: String?

    /// A ringing call stays in the notch until it is answered, declined or gone; one in progress shows its duration.
    private func announceCall(_ original: PhoneNotification) {
        guard let host, showsNotifications, announcesNotifications, announcementsPausedUntil == nil,
              mode(original.appPackage) == .announce else { return }
        var notification = privatePreviews ? original.privatePreview : original
        notification.actions = original.actions
        callHUDKey = notification.key
        let ringing = notification.live?.chronometerDate == nil
        host.hud.present(DropletHUDRequest(
            id: Self.callHUDID, duration: ringing ? nil : 4,
            accessibilityLabel: "Call: \(notification.headline)",
            // The caller's 28pt row, a gap and the 24pt buttons.
            isExpanded: true, expandedContentHeight: 28 + DroppySpacing.sm + DroppyWashSize.row
        ) { [weak self] in
            if let self { NotificationStrip(droplet: self, notification: notification) }
        } expanded: { [weak self] in
            if let self { CallCard(droplet: self, notification: notification) }
        })
    }

    private func checkBattery() {
        for device in devices where device.isPhone {
            guard let battery = device.battery else { continue }
            var latch = batteryLatches[device.id] ?? LowBatteryLatch()
            let alert = latch.update(level: battery.level, charging: battery.charging)
            batteryLatches[device.id] = latch
            guard alert, alertsLowBattery, let host else { continue }
            let name = device.name
            let level = battery.level
            host.hud.present(DropletHUDRequest(
                id: Self.batteryHUDID, duration: 5,
                accessibilityLabel: "\(name) battery at \(level) percent"
            ) {
                BatteryStrip(level: level)
            })
        }
    }

    // MARK: Shortcuts and URLs

    private func registerShortcuts() {
        host?.shortcuts.register(id: "notifications", title: "Show phone notifications", defaultShortcut: nil) { [weak self] in
            self?.revealNotifications()
        }
        host?.shortcuts.register(id: "clipboard", title: "Show phone clipboard", defaultShortcut: nil) { [weak self] in
            self?.reveal(.clipboard)
        }
        host?.shortcuts.register(id: "ring", title: "Ring my phone", defaultShortcut: nil) { [weak self] in
            self?.ringPhone()
        }
        host?.shortcuts.register(id: "messages", title: "Show phone messages", defaultShortcut: nil) { [weak self] in
            self?.reveal(.messages)
        }
        host?.shortcuts.register(id: "code", title: "Copy the phone's latest login code", defaultShortcut: nil) { [weak self] in
            self?.copyLatestCode()
        }
    }

    // MARK: Live activity and lock screen

    /// What the compact activity shows: a call or another live notification. The phone's music has none of its own:
    /// Mando's Mac app makes it this Mac's Now Playing, so it is Droppy's own music row.
    var activityNotification: PhoneNotification? { liveNotifications.first }

    private func publishActivity() {
        activitySubject.send(activityNotification.map { notification in
            let title = "\(notification.appName): \(notification.headline)"
            guard let live = notification.live, live.isCall else {
                return LiveActivityState(priority: .status, accessibilityTitle: title, joinsPersistentActivitySet: true)
            }
            // A call is Droppy's own kind: it stands down beside a call of Droppy's, rings at attention, then counts up.
            guard let started = live.chronometerDate else {
                return LiveActivityState(priority: .attention, kind: .call, accessibilityTitle: "Incoming call: \(notification.headline)",
                                         joinsPersistentActivitySet: true)
            }
            return LiveActivityState(priority: .status, kind: .call, accessibilityTitle: "Call: \(notification.headline)",
                                     accessibilityValue: { Duration.seconds(max(0, Date().timeIntervalSince(started))).formatted(.time(pattern: .minuteSecond)) },
                                     joinsPersistentActivitySet: true)
        })
    }

    private func publishLockScreen() {
        guard let phone, let battery = phone.battery else {
            lockScreenSubject.send(nil)
            return
        }
        lockScreenSubject.send(LockScreenStatusEntry(
            id: "mando.battery",
            systemImage: BatterySymbol.name(level: battery.level, charging: battery.charging),
            text: "\(battery.level)%",
            detail: phone.name,
            roundedCenterText: "\(battery.level)",
            roundedBottomText: "Phone"
        ))
    }
}

// MARK: - Harness sample

extension MandoDroplet {
    /// For the harness: fixed data and no connection.
    public static func sample() -> MandoDroplet {
        let droplet = MandoDroplet(sample: ())
        droplet.isConnected = true
        // `MANDO_SAMPLE_PAGE=messages droppykit run …` shoots another page.
        droplet.page = ProcessInfo.processInfo.environment["MANDO_SAMPLE_PAGE"].flatMap(Page.init(rawValue:)) ?? .home
        let sampleHUD = ProcessInfo.processInfo.environment["MANDO_SAMPLE_HUD"]
        let hudFirst = sampleHUD == "link" || sampleHUD == "long"
        let sampleBody = sampleHUD == "long"
            ? "Oigan, para el sábado: llego a las 3 con las sillas y el proyector. Alguien puede llevar el HDMI largo? "
                + "Diego dijo que traía las bocinas pero no confirmó. Si no, uso las mías. También falta definir quién "
                + "trae comida, yo puedo pasar por pupusas de camino si me dicen cuántas."
            : "🔗 Bill Fanter on Instagram (www.instagram.com/reel/DQx4abcdEfGhIjk/?igsh=MTRmZ2x0)"
        droplet.devices = [MandoDevice(id: "pixel", name: "Pixel 9 Pro XL", type: "android-phone", online: true,
                                        battery: .init(level: 64, charging: false), dnd: true,
                                        hotspot: .init(enabled: false, ssid: nil), near: true, lockOnLeave: false,
                                        network: .init(transport: "wifi", level: 3))]
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        if ProcessInfo.processInfo.environment["MANDO_SAMPLE_LOCATION"] != nil {
            droplet.devices = [MandoDevice(id: "pixel", name: "Pixel 9 Pro XL", type: "android-phone", online: false,
                                            battery: .init(level: 28, charging: false), near: false,
                                            location: .init(latitudeE6: 37_334_900, longitudeE6: -122_009_020,
                                                            accuracy: 1200, timestamp: now - 3_600_000))]
        }
        droplet.notifications = [
            PhoneNotification(deviceId: "pixel", id: "1", appPackage: "com.whatsapp", appName: "WhatsApp", title: "Ana",
                              body: "¿Llegas a las 7?", iconBase64: nil, hasReply: true, timestamp: now - 60_000, replay: nil,
                              actions: [NotificationAction(index: 1, title: "Mark as read")],
                              smartReplies: ["Sí, ahí estaré", "Voy tarde", "👍"]),
            PhoneNotification(deviceId: "pixel", id: "5", appPackage: "com.ubercab.eats", appName: "Uber Eats",
                              title: "Tu pedido va en camino", body: "Llega en 8 min", iconBase64: nil, hasReply: false,
                              timestamp: now - 120_000, replay: nil,
                              live: LiveInfo(category: "progress", progress: 60, progressMax: 100, indeterminate: false,
                                             chronometerBaseMs: nil, countDown: false, promoted: true)),
            PhoneNotification(deviceId: "pixel", id: "4", appPackage: "com.whatsapp", appName: "WhatsApp", title: "Familia",
                              body: "Mamá: ya llegamos", iconBase64: nil, hasReply: true, timestamp: now - 600_000, replay: nil),
            PhoneNotification(deviceId: "pixel", id: "2", appPackage: "com.google.android.gm", appName: "Gmail",
                              title: "Railway", body: "Your deployment succeeded", iconBase64: nil, hasReply: false,
                              timestamp: now - 3_600_000, replay: nil, links: ["https://railway.com/project/mando"]),
            PhoneNotification(deviceId: "pixel", id: "3", appPackage: "com.google.android.apps.messaging",
                              appName: "Messages", title: "+503 7000 0000", body: "Tu código es 482913", iconBase64: nil,
                              hasReply: true, timestamp: now - 7_200_000, replay: nil),
        ]
        if hudFirst {
            droplet.notifications.insert(PhoneNotification(
                deviceId: "pixel", id: "6", appPackage: "org.telegram.messenger", appName: "Telegram", title: "Grupo del viernes: Diego Hernández",
                body: sampleBody, iconBase64: nil,
                hasReply: true, timestamp: now, replay: nil, actions: [NotificationAction(index: 1, title: "Mark as read"),
                                                                     NotificationAction(index: 2, title: "Mute")],
                links: sampleHUD == "link" ? ["https://www.instagram.com/reel/DQx4abcdEfGhIjk/?igsh=MTRmZ2x0"] : nil), at: 0)
        }
        droplet.nowPlaying = ["pixel": NowPlaying(title: "Midnight City", artist: "M83", isPlaying: true, positionMs: 60_000,
                                                  durationMs: 243_000, packageName: "com.spotify.music", artworkBase64: nil,
                                                  volume: 45, shuffle: false, repeatMode: "off",
                                                  queue: [.init(id: "1", title: "Midnight City", artist: "M83", current: true),
                                                          .init(id: "2", title: "Wait", artist: "M83", current: false)])]
        if ProcessInfo.processInfo.environment["MANDO_SAMPLE_DROPPY_PLAYER"] != nil {
            droplet.mediaSessionDidActivate(bundleIdentifier: macAppIDs[0])
        }
        if ProcessInfo.processInfo.environment["MANDO_SAMPLE_NOSONG"] != nil {
            // A media session left open with no song: home shows no player.
            droplet.nowPlaying = ["pixel": NowPlaying(title: "", artist: "", isPlaying: false, positionMs: 0,
                                                      durationMs: 0, packageName: "com.spotify.music", artworkBase64: nil)]
        }
        if ProcessInfo.processInfo.environment["MANDO_SAMPLE_CHAT"] != nil {
            droplet.notifications[0].messages = [
                AppMessage(timestamp: now - 240_000, sender: "Ana", text: "¿Ya saliste?", outgoing: false),
                AppMessage(timestamp: now - 180_000, sender: nil, text: "Sí, voy en camino.", outgoing: true),
                AppMessage(timestamp: now - 60_000, sender: "Ana", text: "¿Llegas a las 7?", outgoing: false),
            ]
            droplet.appChats.receive(droplet.notifications[0])
            droplet.page = .notifications
            droplet.focusedKey = droplet.notifications[0].key
        } else if ProcessInfo.processInfo.environment["MANDO_SAMPLE_FOCUS"] != nil, !droplet.notifications.isEmpty {
            // A portrait picture, like a sticker, on the first notification, shown on its own.
            let image = NSImage(size: NSSize(width: 300, height: 380), flipped: false) { rect in
                NSGradient(starting: .systemPink, ending: .systemIndigo)?.draw(in: rect, angle: 60)
                return true
            }
            if let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                droplet.notifications[0].pictureBase64 = png.base64EncodedString()
            }
            droplet.page = .notifications
            droplet.focusedKey = droplet.notifications[0].key
        }
        let apps = [("com.anthropic.claude", "Claude", NSColor.systemOrange), ("com.google.android.gm", "Gmail", .systemRed),
                    ("com.pizzahut.sv", "Pizza Hut El Salvador", .systemRed), ("com.Slack", "Slack", .systemPurple), ("com.spotify.music", "Spotify", .systemGreen),
                    ("org.telegram.messenger", "Telegram", .systemBlue), ("com.zhiliaoapp.musically", "TikTok", .black),
                    ("com.whatsapp", "WhatsApp", .systemGreen)]
        droplet.phoneApps = apps.map { PhoneApp(package: $0.0, label: $0.1, icon: nil) }
        for (package, _, color) in apps {
            droplet.appIcons[package] = NSImage(size: NSSize(width: 48, height: 48), flipped: false) { rect in
                color.setFill()
                rect.fill()
                return true
            }
        }
        if ProcessInfo.processInfo.environment["MANDO_SAMPLE_QUIET"] != nil {
            // Nothing in progress and nothing playing: home fills with the latest notifications.
            droplet.notifications.removeAll { $0.live != nil }
            droplet.nowPlaying = [:]
        }
        if ProcessInfo.processInfo.environment["MANDO_SAMPLE_FILES"] != nil {
            droplet.fileOffers = [FileOffer(transferId: "f1", deviceId: "pixel", name: "PXL_20261204_1830.mp4", size: 48_200_000)]
            droplet.transfers = [FileTransfer(transferId: "f2", deviceId: "pixel", name: "Presupuesto viaje.pdf", size: 820_000,
                                              outgoing: true, state: "sending", bytes: 530_000)]
        }
        let today = Date().timeIntervalSince1970
        droplet.history = [
            PastNotification(key: "pixel|h1", appPackage: "com.Slack", appName: "Slack", title: "#deploys",
                             body: "Railway: build 1.2.0 is live", date: today - 1_800),
            PastNotification(key: "pixel|h2", appPackage: "org.telegram.messenger", appName: "Telegram", title: "Carlos",
                             body: "Te mando la ubicación", date: today - 9_000),
        ]
        if ProcessInfo.processInfo.environment["MANDO_SAMPLE_SUMMARY"] != nil {
            // The first group's summary at the top of the notifications page (activation reloads the history, so
            // "Earlier" never shows in the harness).
            droplet.notifications.removeAll { $0.live != nil }
            if let group = droplet.notificationGroups().first {
                droplet.summaries[group.id] = NotificationSummary.State(
                    keys: group.notifications.map(\.key),
                    text: "Ana pregunta si llegas a las 7 y Familia confirmó el almuerzo del domingo; Ana espera respuesta.")
            }
        }
        if ProcessInfo.processInfo.environment["MANDO_SAMPLE_COMPOSE"] != nil {
            droplet.page = .messages
            droplet.composingNew = true
            droplet.recipientQuery = "an"
        }
        droplet.threads = [
            MessageThread(id: "t1", phoneId: "pixel", title: "Ana", address: "+50370000001", snippet: "¿Llegas a las 7?",
                          date: today - 60, outgoing: false, unread: droplet.page == .messages ? 100 : 1),
            MessageThread(id: "t2", phoneId: "pixel", title: "Banco", address: "2222", snippet: "Tu código es 482913",
                          date: today - 7200, outgoing: false, unread: 0),
            MessageThread(id: "t3", phoneId: "pixel", title: "Carlos", address: "+50370000002", snippet: "Va, nos vemos",
                          date: today - 90_000, outgoing: true, unread: 0),
        ]
        droplet.clipboardHistory = [
            ClipboardEntry(id: "c1", text: "Calle La Mascota #540, San Salvador", date: today - 86_400, pinned: true),
            ClipboardEntry(id: "c2", text: "https://maps.app.goo.gl/x7Yq2\nnos vemos en la entrada de Multiplaza a las 7",
                           date: today - 30, pinned: false),
            ClipboardEntry(id: "c3", text: "482913", date: today - 400, pinned: false),
            ClipboardEntry(id: "c4", text: "Pupusas: 6 revueltas, 4 de queso con loroco, 2 de frijol", date: today - 5_000,
                           pinned: false),
            ClipboardEntry(id: "c5", text: "ricardo.martinez@gmail.com", date: today - 90_000, pinned: false),
        ]
        return droplet
    }
}

extension MandoDroplet {
    nonisolated static let sampleContacts = [
        PhoneContact(name: "Ana López", number: "+50370000001", phoneId: "pixel"),
        PhoneContact(name: "Andrés Molina", number: "+50370000003", phoneId: "pixel"),
        PhoneContact(name: "Carlos Rivas", number: "+50370000002", phoneId: "pixel"),
    ]
}

// MARK: - Surfaces

extension MandoDroplet: HUDPresenting {}

extension MandoDroplet: ShelfWidgetProviding {
    public var widgetDescriptors: [ShelfWidgetDescriptor] {
        [
            ShelfWidgetDescriptor(
                id: Self.widgetID,
                title: "Phone",
                systemImage: "iphone",
                // Alone, the header rises beside the camera where its controls fit (the camera island's pill; a
                // notch is too wide for them, so the header stays under it there).
                layoutTraits: ShelfWidgetLayoutTraits(
                    preferredSoloWidth: 420, preferredPairedWidth: 220, contentHeight: .fixed(contentHeight + heightNudge),
                    notchWrap: ShelfWidgetNotchWrapTraits(headerHeight: DroppyWidgetMetrics.single.headerHeight,
                                                          besideExtent: PhoneWidget.controlsWidth)
                ),
                focusPolicy: .keyboardFocusable,
                searchKeywords: ["mando", "android", "notifications", "battery", "sms", "messages", "music", "clipboard"]
            ),
        ]
    }

    public func makeWidgetView(_ id: ShelfWidgetID, context: ShelfWidgetContext) -> AnyView {
        AnyView(PhoneWidget(droplet: self, context: context))
    }

    public func makeWidgetSettingsPopover(_ id: ShelfWidgetID) -> AnyView? { nil }
}

extension MandoDroplet: LiveActivityProviding {
    public var liveActivityState: AnyPublisher<LiveActivityState?, Never> {
        activitySubject.eraseToAnyPublisher()
    }

    public func liveActivitySeatDidChange(_ seat: DropletLiveActivitySeat) {}

    public func makeCompactLeading(context: CompactLiveActivityContext) -> AnyView { AnyView(ActivityLeading(droplet: self)) }

    public func makeCompactTrailing(context: CompactLiveActivityContext) -> AnyView {
        AnyView(ActivityTrailing(droplet: self,
                                 ringShift: context.roundEndShift(diameter: DroppyLiveActivityMetrics.progressRingSize)))
    }

    /// Droppy does not mount it: hovering the activity opens the shelf, where the media widget has the controls.
    public func makeExpanded(context: LiveActivityContext) -> AnyView {
        AnyView(
            Text(activityNotification?.headline ?? "")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                .frame(width: context.availableWidth, height: DroppyLiveActivityMetrics.cardContentHeight)
        )
    }

    public var companionMarkShape: DropletCompanionMarkShape { .ring }

    public func makeCompanionCompact(context: CompactLiveActivityContext) -> AnyView {
        AnyView(ActivityCompanion(droplet: self, ringDiameter: context.ringDiameter, slotSize: context.slotSize))
    }

    public func makeCompanionDetail(context: LiveActivityContext) -> AnyView? { nil }
}

extension MandoDroplet: LockScreenStatusProviding {
    public var lockScreenStatus: AnyPublisher<LockScreenStatusEntry?, Never> {
        lockScreenSubject.eraseToAnyPublisher()
    }
}

extension MandoDroplet: MediaPlayerIntegrating {
    /// The Mac app is the phone's Now Playing session on this Mac while this droplet is connected (Droppy's player
    /// follows the system's Now Playing app), so there is no now-playing feed: a second one drew the song twice in the
    /// notch. The droplet fills in the queue, shuffle and repeat, and takes the transport.
    public var mediaPlayerDescriptor: DropletMediaPlayerDescriptor {
        DropletMediaPlayerDescriptor(
            displayName: "Mando",
            bundleIdentifiers: Self.macAppIDs,
            capabilities: [.customTransport, .shuffle, .repeatMode, .repeatOne, .queue, .queuePlayItem],
            symbolName: "iphone"
        )
    }

    public var mediaPlayerState: AnyPublisher<DropletMediaPlayerState, Never> {
        mediaPlayerSubject.eraseToAnyPublisher()
    }

    public func mediaSessionDidActivate(bundleIdentifier: String) {
        droppyControlsPhone = true
    }

    public func mediaSessionDidDeactivate() {
        droppyControlsPhone = false
    }

    public func performMediaTransport(_ command: DropletMediaTransportCommand) -> Bool {
        guard client != nil, let current = currentMedia else { return false }
        switch command {
        case .togglePlayPause: media(current.playing.isPlaying ? "pause" : "play")
        case .play: media("play")
        case .pause: media("pause")
        case .nextTrack: media("next")
        case .previousTrack: media("previous")
        case .seek(let seconds): seek(toMs: Int(seconds * 1000))
        @unknown default: return false
        }
        return true
    }

    public func toggleShuffle() { setShuffle(!(currentMedia?.playing.shuffle ?? false)) }

    public func setShuffle(_ isEnabled: Bool) {
        client?.send(["type": "media.mode", "shuffle": isEnabled])
    }

    public func cycleRepeatMode() {
        let current = currentMedia?.playing.repeatMode ?? "off"
        setRepeatMode(current == "off" ? .all : current == "all" ? .one : .off)
    }

    public func setRepeatMode(_ mode: DropletMediaRepeatMode) {
        client?.send(["type": "media.mode", "repeat": mode.rawValue])
    }

    public func playQueueItem(id: String) {
        client?.send(["type": "media.queue", "queueId": id])
    }
}

extension MandoDroplet: MCPToolProviding {
    /// The phone's notifications, codes and texts reach AI apps only after the user switches this on.
    var offersAITools: Bool {
        host?.preferences.value(forKey: "aiTools", default: false) ?? false
    }

    public var mcpTools: [DropletMCPTool] {
        [
            DropletMCPTool(name: "phone_status", title: "Read the phone's status",
                           summary: "Returns the Android phone's name, whether it is connected, its battery, Do Not Disturb, "
                               + "hotspot, unread SMS count and what it is playing, as JSON."),
            DropletMCPTool(name: "list_notifications", title: "List the phone's notifications",
                           summary: "Returns the phone's current notifications, newest first, as a JSON array of {id, app, "
                               + "title, body, time, canReply}. Takes an optional {\"limit\": 1-50}, default 20.",
                           inputSchemaJSON: #"{"type":"object","properties":{"limit":{"type":"integer","minimum":1,"maximum":50}}}"#),
            DropletMCPTool(name: "latest_code", title: "Read the latest login code",
                           summary: "Returns the newest login or verification code the phone received in the last 15 "
                               + "minutes, as JSON {code, app, time}, or fails when there is none."),
            DropletMCPTool(name: "clipboard_history", title: "Read what was copied on the phone",
                           summary: "Returns text copied on the phone, pinned first then newest, as a JSON array of {text, "
                               + "time, pinned}. Each text is cut to 500 characters. Takes an optional {\"limit\": 1-50}, default 10.",
                           inputSchemaJSON: #"{"type":"object","properties":{"limit":{"type":"integer","minimum":1,"maximum":50}}}"#),
            DropletMCPTool(name: "reply_notification", title: "Reply to a phone notification",
                           summary: "Sends {\"text\"} as a reply to the notification {\"id\"} from list_notifications, through "
                               + "its app on the phone. Only notifications with canReply. The message reaches a real person.",
                           inputSchemaJSON: #"{"type":"object","properties":{"id":{"type":"string"},"text":{"type":"string","minLength":1,"maxLength":2000}},"required":["id","text"]}"#,
                           isDestructive: true),
            DropletMCPTool(name: "send_sms", title: "Send a text from the phone",
                           summary: "Sends an SMS from the phone: {\"to\": a phone number, \"body\": up to 1600 characters}. "
                               + "Returns when requested; delivery is not confirmed.",
                           inputSchemaJSON: #"{"type":"object","properties":{"to":{"type":"string"},"body":{"type":"string","minLength":1,"maxLength":1600}},"required":["to","body"]}"#,
                           isDestructive: true),
            DropletMCPTool(name: "open_on_phone", title: "Open a link on the phone",
                           summary: "Opens {\"url\"}, an http or https link, on the Android phone in its default app.",
                           inputSchemaJSON: #"{"type":"object","properties":{"url":{"type":"string","maxLength":2048}},"required":["url"]}"#),
            DropletMCPTool(name: "call_number", title: "Call a number from the phone",
                           summary: "The phone calls {\"to\"}, a phone number (find_contact gives one). The call rings a real "
                               + "person and its audio stays on the phone.",
                           inputSchemaJSON: #"{"type":"object","properties":{"to":{"type":"string","maxLength":30}},"required":["to"]}"#,
                           isDestructive: true),
            DropletMCPTool(name: "find_contact", title: "Find a contact on the phone",
                           summary: "Searches the phone's contacts by name or number: {\"query\"}. Returns up to 6 matches as "
                               + "a JSON array of {name, number}, for send_sms.",
                           inputSchemaJSON: #"{"type":"object","properties":{"query":{"type":"string","minLength":1,"maxLength":100}},"required":["query"]}"#),
        ]
    }

    public func performMCPTool(named name: String, argumentsJSON: String) async throws -> String {
        guard offersAITools else {
            throw ToolError("Mando's AI tools are off. Switch on \"Offer the phone to AI apps\" in Mando's settings in Droppy.")
        }
        guard isConnected, let phone else { throw ToolError("Mando isn't running on this Mac, or no phone is paired.") }
        let arguments = (try? JSONSerialization.jsonObject(with: Data(argumentsJSON.utf8))) as? [String: Any] ?? [:]
        let iso = ISO8601DateFormatter()
        switch name {
        case "phone_status":
            let media = currentMedia?.playing
            let status: [String: Any?] = [
                "name": phone.name, "connected": phone.online, "throughRelay": phone.relayed ?? false,
                "battery": phone.battery.map { ["level": $0.level, "charging": $0.charging] },
                "doNotDisturb": phone.dnd, "hotspot": phone.hotspot?.enabled,
                "network": phone.network.map { network -> [String: Any] in
                    var value: [String: Any] = ["transport": network.transport]
                    if let level = network.level { value["bars"] = level }
                    return value
                },
                "nearThisMac": phone.near, "locksThisMacWhenItLeaves": phone.lockOnLeave,
                "unreadSMS": unreadCount,
                "playing": media.map { playing -> [String: Any] in
                    var value: [String: Any] = ["title": playing.title, "artist": playing.artist, "isPlaying": playing.isPlaying]
                    if let volume = playing.volume { value["volume"] = volume }
                    return value
                },
            ]
            return try json(status.mapValues { $0 ?? NSNull() })
        case "list_notifications":
            let limit = Self.limit(arguments, default: 20)
            return try json(visibleNotifications.prefix(limit).map { notification in
                ["id": notification.key, "app": notification.appName, "title": notification.title, "body": notification.body,
                 "time": iso.string(from: notification.date), "canReply": notification.hasReply] as [String: Any]
            })
        case "latest_code":
            guard let latest = latestCode else { throw ToolError("No login code arrived on the phone in the last 15 minutes.") }
            return try json(["code": latest.code, "app": latest.notification.appName,
                             "time": iso.string(from: latest.notification.date)])
        case "clipboard_history":
            let limit = Self.limit(arguments, default: 10)
            return try json(clipboardHistory.prefix(limit).map { entry in
                ["text": entry.text, "time": iso.string(from: Date(timeIntervalSince1970: entry.date)), "pinned": entry.pinned]
                    as [String: Any]
            })
        case "reply_notification":
            guard let id = arguments["id"] as? String,
                  let text = (arguments["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty, text.utf16.count <= 2000 else { throw ToolError("Pass {\"id\", \"text\"}, text 1 to 2000 characters.") }
            guard let notification = visibleNotifications.first(where: { $0.key == id }) else {
                throw ToolError("No notification with that id; it may be gone. Call list_notifications again.")
            }
            guard notification.hasReply else { throw ToolError("\(notification.appName) doesn't take replies to this notification.") }
            guard drafts[notification.replyTarget].isEmpty else { throw ToolError("This notification already has a draft or pending reply.") }
            guard devices.contains(where: { $0.id == notification.deviceId && $0.online }) else { throw ToolError("Phone offline.") }
            quickReply(text, to: notification)
            return "Requested a reply through \(notification.appName); delivery is not confirmed."
        case "send_sms":
            guard phone.online else { throw ToolError("Phone offline.") }
            guard let to = (arguments["to"] as? String)?.trimmingCharacters(in: .whitespaces),
                  to.range(of: #"^[0-9+\-() ]{3,20}$"#, options: .regularExpression) != nil,
                  let body = arguments["body"] as? String, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  body.utf16.count <= 1600 else {
                throw ToolError("Pass {\"to\": a phone number, \"body\": 1 to 1600 characters}.")
            }
            let target = Drafts.Target.sms(device: phone.id, address: to)
            guard drafts[target].isEmpty else { throw ToolError("There is already a draft or pending text for that number.") }
            drafts[target] = body
            sendDraft(target)
            return "Requested a text through \(phone.name); delivery is not confirmed."
        case "open_on_phone":
            guard let url = (arguments["url"] as? String).flatMap({ URL(string: $0.trimmingCharacters(in: .whitespaces)) }),
                  openOnPhone(url) else { throw ToolError("Pass {\"url\"}: an http or https link.") }
            return "Opening it on \(phone.name)."
        case "call_number":
            guard let to = (arguments["to"] as? String)?.trimmingCharacters(in: .whitespaces), Self.isPhoneNumber(to) else {
                throw ToolError("Pass {\"to\"}: a phone number.")
            }
            call(to)
            return "\(phone.name) is calling \(to)."
        case "find_contact":
            guard let query = (arguments["query"] as? String)?.trimmingCharacters(in: .whitespaces), !query.isEmpty,
                  query.count <= 100 else { throw ToolError("Pass {\"query\"}: part of a name or a number.") }
            return try json(await searchContacts(query).map { ["name": $0.name, "number": $0.number] })
        default:
            throw ToolError("Unknown tool \(name).")
        }
    }

    private static func limit(_ arguments: [String: Any], default value: Int) -> Int {
        min(50, max(1, (arguments["limit"] as? Int) ?? value))
    }

    private func json(_ value: Any) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]), as: UTF8.self)
    }

    struct ToolError: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}

extension MandoDroplet: MenuBarExtraProviding {
    public func makeMenuBarExtra() -> MenuBarExtraDescriptor? {
        MenuBarExtraDescriptor(title: "Phone", systemImage: "iphone") { [weak self] in
            AnyView(Group { if let self { PhoneMenu(droplet: self) } })
        }
    }
}

extension MandoDroplet: DropletURLHandling {
    /// `droppy://droplet/mando/ring`, `/mirror`, `/messages` and `/pair`, for Shortcuts, Raycast or a hotkey app.
    public func handle(_ request: DropletURLRequest) {
        switch request.path {
        case "ring": ringPhone()
        case "mirror": openInMando("mirror")
        case "pair": openInMando("pair")
        case "messages": reveal(.messages)
        default: host?.log.info("unknown URL path \(request.path)")
        }
    }
}

extension MandoDroplet: SettingsPagesProviding {
    public func makeSettingsPane(context: SettingsPaneContext) -> AnyView {
        // The harness draws no pages of a pane: MANDO_SAMPLE_SETTINGS=apps draws the apps page in its place.
        if isSample, ProcessInfo.processInfo.environment["MANDO_SAMPLE_SETTINGS"] == AppsPage.id {
            return AnyView(AppsPage(droplet: self))
        }
        return AnyView(MandoSettings(droplet: self))
    }

    public func makeSettingsPage(id: String, context: SettingsPaneContext) -> AnyView? {
        id == AppsPage.id ? AnyView(AppsPage(droplet: self)) : nil
    }

    public func makeSettingsPageToolbar(id: String, context: SettingsPaneContext) -> AnyView? {
        id == AppsPage.id ? AnyView(AppsPage.Toolbar(droplet: self)) : nil
    }

    public var settingsSearchEntries: [SettingsSearchEntry] {
        [SettingsSearchEntry(title: "Phone notifications", keywords: ["mando", "android", "mute", "hud"])]
    }
}

/// What a page has under the widget's header, as measured in [PhoneWidget]: the room the lists and home fill.
private struct PageBodyHeightKey: EnvironmentKey {
    static let defaultValue: CGFloat = MandoDroplet.pageHeight - 58
}

extension EnvironmentValues {
    var pageBodyHeight: CGFloat {
        get { self[PageBodyHeightKey.self] }
        set { self[PageBodyHeightKey.self] = newValue }
    }
}
