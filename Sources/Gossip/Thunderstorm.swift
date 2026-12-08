import DroppyKit
import Foundation

/// The phone in Thunderstorm, Droppy's launcher: its commands, and its contacts and apps as they are typed.
extension GossipDroplet: ThunderstormProviding {
    private static let contactPrefix = "contact:"
    private static let appPrefix = "app:"

    public var thunderstormCommands: [DropletThunderstormCommand] {
        [
            DropletThunderstormCommand(id: "ring", title: "Ring my phone", keywords: ["find", "lost", "android"],
                                       systemImage: "bell.and.waves.left.and.right.fill"),
            DropletThunderstormCommand(id: "code", title: "Copy the phone's latest login code",
                                       keywords: ["otp", "2fa", "verification"], systemImage: "number"),
            DropletThunderstormCommand(id: "messages", title: "Show phone messages", keywords: ["sms", "text"],
                                       systemImage: "message.fill"),
            DropletThunderstormCommand(id: "mirror", title: "Mirror the phone's screen", keywords: ["android"],
                                       systemImage: "rectangle.on.rectangle"),
            DropletThunderstormCommand(id: "files", title: "Show the phone's files in Finder", keywords: ["android", "storage"],
                                       systemImage: "folder.fill"),
        ]
    }

    public func searchThunderstorm(query: String, context: DropletThunderstormSearchContext) async -> [DropletThunderstormResult] {
        let query = context.normalizedQuery
        guard query.count >= 2, isConnected, let phone else { return [] }
        // A short pause so a fast typist asks for contacts once; Thunderstorm cancels this on the next key.
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return [] }
        let contacts = await searchContacts(query)
        guard !Task.isCancelled else { return [] }
        foundContacts = Array(contacts.prefix(3))
        let people = foundContacts.map { contact in
            DropletThunderstormResult(id: Self.contactPrefix + contact.id, title: contact.name,
                                      subtitle: "Text \(contact.number)", icon: .symbol("person.crop.circle.fill"), relevance: 0.5)
        }
        // Below this Mac's own apps of the same name.
        let apps = (phoneApps ?? []).filter { $0.label.localizedCaseInsensitiveContains(query) }.prefix(3).map { app in
            DropletThunderstormResult(id: Self.appPrefix + app.package, title: app.label, subtitle: "Open from \(phone.name)",
                                      icon: app.icon.flatMap { Data(base64Encoded: $0) }.map { .image($0) } ?? .symbol("app.fill"),
                                      relevance: 0.3)
        }
        return people + apps
    }

    public func thunderstormActions(for resultID: String) -> [DropletThunderstormAction] {
        guard resultID.hasPrefix(Self.contactPrefix) else { return [] }
        return [
            DropletThunderstormAction(id: "call", title: "Call from the phone", systemImage: "phone.fill"),
            DropletThunderstormAction(id: "copy", title: "Copy number", systemImage: "doc.on.doc.fill"),
        ]
    }

    public func performThunderstormAction(resultID: String, actionID: String?,
                                          context: DropletThunderstormActionContext) async -> DropletThunderstormOutcome {
        guard isConnected, phone != nil else { return .failed("Gossip isn't running on this Mac, or no phone is paired.") }
        switch resultID {
        case "ring": ringPhone()
        case "code":
            guard let latest = latestCode else { return .failed("No login code arrived on the phone in the last 15 minutes.") }
            return .copy(latest.code)
        case "messages": reveal(.messages)
        case "mirror": openInGossip("mirror")
        case "files": showFilesInFinder()
        case _ where resultID.hasPrefix(Self.appPrefix): openOnMac(String(resultID.dropFirst(Self.appPrefix.count)))
        default:
            guard let contact = foundContacts.first(where: { Self.contactPrefix + $0.id == resultID }) else {
                return .failed("That contact is no longer in the results. Search again.")
            }
            switch actionID {
            case "call": call(contact.number)
            case "copy": return .copy(contact.number)
            default: compose(to: contact)
            }
        }
        return .dismiss
    }
}
