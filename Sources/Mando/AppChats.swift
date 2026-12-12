import Foundation

struct AppChatID: Hashable {
    let device: String
    let app: String
    let shortcut: String?
    let fallbackID: String?
    let fallbackTitle: String?

    init(_ notification: PhoneNotification) {
        device = notification.deviceId
        app = notification.appPackage
        shortcut = notification.chatId
        fallbackID = shortcut == nil ? notification.id : nil
        fallbackTitle = shortcut == nil ? notification.chatTitle ?? notification.title : nil
    }
}

struct AppMessage: Decodable, Hashable {
    let timestamp: Int64
    let sender: String?
    let text: String
    let outgoing: Bool
}

/// Notifications are overlapping snapshots, not a stream of individual messages.
struct AppChats {
    private var threads: [AppChatID: [AppMessage]] = [:]

    subscript(_ notification: PhoneNotification) -> [AppMessage] {
        threads[AppChatID(notification)] ?? []
    }

    mutating func receive(_ item: PhoneNotification) {
        guard item.isChat else { return }
        var lines = item.messages ?? []
        if lines.isEmpty, !item.body.isEmpty {
            lines = [AppMessage(timestamp: item.timestamp, sender: nil, text: item.body, outgoing: false)]
        }
        let id = AppChatID(item)
        for line in lines where OTPCode.find(in: line.text) == nil {
            append(line, to: id)
        }
    }

    mutating func append(_ message: AppMessage, to id: AppChatID) {
        var lines = threads[id] ?? []
        guard !lines.contains(message) else { return }
        // The phone may echo an outgoing reply before or after the dispatch acknowledgement.
        if message.outgoing, lines.contains(where: {
            $0.outgoing && $0.text == message.text && abs(Double($0.timestamp) - Double(message.timestamp)) < 5000
        }) { return }
        lines.append(message)
        lines.sort { $0.timestamp < $1.timestamp }
        threads[id] = Array(lines.suffix(40))
        if threads.count > 50, let oldest = threads.min(by: { ($0.value.last?.timestamp ?? 0) < ($1.value.last?.timestamp ?? 0) }) {
            threads[oldest.key] = nil
        }
    }
}
