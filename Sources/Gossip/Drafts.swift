import Foundation

/// In memory only. An acknowledgement can arrive after the user has switched conversations.
struct Drafts {
    enum Target: Hashable {
        case reply(device: String, id: String, title: String)
        case sms(device: String, address: String)

        var device: String {
            switch self {
            case .reply(let id, _, _), .sms(let id, _): id
            }
        }
    }

    enum Status: String { case ready = "Send", sending = "Sending…", failed = "Retry", unknown = "Check phone" }
    private var text: [Target: String] = [:]
    private var attempts: [Target: String] = [:]
    private var results: [Target: Status] = [:]

    subscript(_ target: Target?) -> String {
        get { target.flatMap { text[$0] } ?? "" }
        set {
            guard let target, attempts[target] == nil else { return }
            text[target] = newValue.isEmpty ? nil : newValue
            results[target] = nil
        }
    }

    func status(_ target: Target?) -> Status {
        guard let target else { return .ready }
        return attempts[target] == nil ? results[target] ?? .ready : .sending
    }

    mutating func begin(_ target: Target) -> String? {
        guard attempts[target] == nil, !self[target].isEmpty else { return nil }
        let request = UUID().uuidString
        attempts[target] = request
        return request
    }

    mutating func complete(_ request: String, device: String, ok: Bool?) -> Target? {
        guard let target = attempts.first(where: { $0.value == request && $0.key.device == device })?.key else { return nil }
        attempts[target] = nil
        if ok == true { self[target] = "" }
        else { results[target] = ok == false ? .failed : .unknown }
        return target
    }
}

extension PhoneNotification {
    var replyTarget: Drafts.Target { .reply(device: deviceId, id: id, title: title) }
}
