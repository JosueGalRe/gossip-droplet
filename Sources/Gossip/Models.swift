import Foundation

/// A paired device as the Gossip Mac app reports it.
struct GossipDevice: Decodable, Equatable, Identifiable {
    struct Battery: Decodable, Equatable {
        let level: Int
        let charging: Bool
    }

    let id: String
    let name: String
    let type: String
    let online: Bool
    let battery: Battery?
    /// Online through the internet relay rather than the local network.
    var relayed: Bool? = nil
    /// The phone's Do Not Disturb, when it reports it.
    var dnd: Bool? = nil
    /// The phone's Instant Hotspot, when this Mac can see it (over the mesh or Bluetooth).
    var hotspot: Hotspot? = nil
    /// A phone in Bluetooth range of this Mac.
    var near: Bool? = nil
    /// Whether the phone locks this Mac when it leaves; absent while Lock on Leave is off in Gossip on the Mac.
    var lockOnLeave: Bool? = nil
    /// How the phone is online, when it reports it.
    var network: Network? = nil

    struct Hotspot: Decodable, Equatable {
        let enabled: Bool
        let ssid: String?
    }

    struct Network: Decodable, Equatable {
        /// `wifi`, `cellular`, `ethernet` or `none`.
        let transport: String
        /// Signal bars, 0-4, when known.
        let level: Int?

        var symbol: String {
            switch transport {
            case "wifi": "wifi"
            case "cellular": "cellularbars"
            case "ethernet": "cable.connector"
            default: "wifi.slash"
            }
        }

        /// 0...1 for the symbol's variable value: the bars filled.
        var fraction: Double? { level.map { Double(min(4, max(0, $0))) / 4 } }

        var label: String {
            switch transport {
            case "wifi": "Wi-Fi"
            case "cellular": "Cellular"
            case "ethernet": "Ethernet"
            default: "Offline"
            }
        }
    }

    var isPhone: Bool { type != "mac" }
}

/// One of a notification's own buttons ("Mark as read", "Archive", "Answer"), by its index on the phone.
struct NotificationAction: Decodable, Equatable, Hashable {
    let index: Int
    let title: String
}

/// The live state of an ongoing notification: a call, a timer, a delivery or a download.
struct LiveInfo: Decodable, Equatable {
    let category: String?
    let progress: Int?
    let progressMax: Int?
    let indeterminate: Bool?
    /// Milliseconds since 1970 the chronometer counts from (or down to).
    let chronometerBaseMs: Int64?
    let countDown: Bool?
    let promoted: Bool?

    var isCall: Bool { category == "call" }

    /// 0...1 when the notification shows determinate progress.
    var fraction: Double? {
        guard let progress, let progressMax, progressMax > 0 else { return nil }
        return min(1, max(0, Double(progress) / Double(progressMax)))
    }

    var chronometerDate: Date? {
        chronometerBaseMs.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000) }
    }
}

/// A notification a phone is mirroring.
struct PhoneNotification: Decodable, Equatable {
    let deviceId: String
    let id: String
    let appPackage: String
    let appName: String
    let title: String
    let body: String
    let iconBase64: String?
    let hasReply: Bool
    /// Android's post time, in milliseconds since 1970.
    let timestamp: Int64
    let replay: Bool?
    var avatarBase64: String? = nil
    var pictureBase64: String? = nil
    var actions: [NotificationAction]? = nil
    var smartReplies: [String]? = nil
    var live: LiveInfo? = nil
    /// The `http(s)` links in its text, the app's own (an email's "view it on GitHub") first.
    var links: [String]? = nil

    var key: String { "\(deviceId)|\(id)" }
    var date: Date { Date(timeIntervalSince1970: TimeInterval(timestamp) / 1000) }
    var headline: String { title.isEmpty ? appName : title }
    var otpCode: String? { OTPCode.find(in: "\(title) \(body)") }
    /// The first link worth opening on this Mac: `http` or `https` with a host, nothing else the phone sends.
    var link: URL? {
        links?.lazy.compactMap(URL.init(string:))
            .first { ["http", "https"].contains($0.scheme?.lowercased() ?? "") && $0.host?.isEmpty == false }
    }
}

extension URL {
    /// The site a link opens, for its button: `github.com`, not the whole address.
    var siteName: String {
        let host = host ?? absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// Finds a one-time code in a notification: 4 to 8 digits, only when the text says it is a code, so an amount, a date
/// or an order number is not offered for copying.
enum OTPCode {
    private static let keyword = #"\b(code|c[óo]digo|otp|verification|verificaci[óo]n|pin|clave|token|2fa|passcode|contrase[ñn]a)\b"#
    private static let digits = #"(?<![\d.,])(\d{3}[- ]\d{3}|\d{4,8})(?![\d.,]?\d)"#

    static func find(in text: String) -> String? {
        guard text.range(of: keyword, options: [.regularExpression, .caseInsensitive]) != nil,
              let match = text.range(of: digits, options: .regularExpression) else { return nil }
        return String(text[match]).filter(\.isNumber)
    }
}

/// One app's notifications, newest first, as the widget groups them.
struct NotificationGroup: Identifiable {
    let appPackage: String
    let appName: String
    let notifications: [PhoneNotification]

    var id: String { appPackage }
    var latest: PhoneNotification { notifications[0] }
}

/// What a phone is playing.
struct NowPlaying: Decodable, Equatable {
    let title: String
    let artist: String
    let isPlaying: Bool
    let positionMs: Int
    let durationMs: Int
    let packageName: String
    let artworkBase64: String?
    /// The music stream's volume, 0-100; the rest only when the phone's player reports them.
    var volume: Int? = nil
    var shuffle: Bool? = nil
    var repeatMode: String? = nil
    var queue: [QueueEntry]? = nil

    struct QueueEntry: Decodable, Equatable {
        let id: String
        let title: String
        let artist: String
        let current: Bool
        /// A small cover (48 px JPEG, base64), when the phone's player gives one.
        var art: String? = nil
    }

    private enum CodingKeys: String, CodingKey {
        case title, artist, isPlaying, positionMs, durationMs, packageName, artworkBase64, volume, shuffle, queue
        case repeatMode = "repeat"
    }
}

/// A contact on the phone with a number, as Gossip's contact search finds it.
struct PhoneContact: Decodable, Equatable, Identifiable {
    let name: String
    let number: String
    let phoneId: String

    var id: String { "\(phoneId)|\(number)" }
}

/// A notification that has left the phone, kept so the user can read it again: text only, and only for a day.
struct PastNotification: Codable, Equatable, Identifiable {
    let key: String
    let appPackage: String
    let appName: String
    let title: String
    let body: String
    /// Seconds since 1970, when the phone posted it.
    let date: Double

    var id: String { key }
    var headline: String { title.isEmpty ? appName : title }

    static let limit = 100
    static let maxAge: TimeInterval = 24 * 60 * 60

    /// Newest first, one copy per key, nothing older than a day and at most `limit`.
    static func adding(_ entry: PastNotification, to list: [PastNotification], now: Date = Date()) -> [PastNotification] {
        let cutoff = now.timeIntervalSince1970 - maxAge
        let kept = ([entry] + list.filter { $0.key != entry.key }).filter { $0.date >= cutoff }
        return Array(kept.sorted { $0.date > $1.date }.prefix(limit))
    }
}

/// A conversation in the phone's SMS app.
struct MessageThread: Decodable, Equatable, Identifiable {
    let id: String
    let phoneId: String
    let title: String
    let address: String
    let snippet: String
    /// Seconds since 1970.
    let date: Double
    let outgoing: Bool
    let unread: Int
}

/// One message in the open conversation.
struct ChatMessage: Decodable, Equatable, Identifiable {
    let id: String
    let date: Double
    let outgoing: Bool
    let body: String
    let sending: Bool
    let failed: Bool
}

/// Something copied on the phone, from Gossip's clipboard history on this Mac. `text` is cut to 500 characters; copying
/// it asks Gossip for the whole.
struct ClipboardEntry: Decodable, Equatable, Identifiable {
    let id: String
    let text: String
    /// Seconds since 1970.
    let date: Double
    let pinned: Bool

    /// On one line, for a row.
    var preview: String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
}

enum RelativeTime {
    /// "now", "5m", "3h", "2d": short enough for a notch row.
    static func short(_ date: Date, now: Date = Date()) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        switch seconds {
        case ..<60: return "now"
        case ..<3600: return "\(Int(seconds / 60))m"
        case ..<86_400: return "\(Int(seconds / 3600))h"
        default: return "\(Int(seconds / 86_400))d"
        }
    }
}

/// When the low battery HUD should show: once when the phone drops to `threshold` or below while not charging, then not
/// again until it charges or climbs back above `rearmLevel`.
struct LowBatteryLatch {
    static let threshold = 20
    static let rearmLevel = 25
    private(set) var isArmed = true

    /// Returns true when this reading should raise the alert.
    mutating func update(level: Int, charging: Bool) -> Bool {
        if charging || level > Self.rearmLevel {
            isArmed = true
            return false
        }
        guard isArmed, level <= Self.threshold else { return false }
        isArmed = false
        return true
    }
}

/// An app on the phone that has a launcher icon, as Gossip's app catalog has it.
struct PhoneApp: Decodable, Equatable, Identifiable {
    let package: String
    let label: String
    let icon: String?

    var id: String { package }
}
