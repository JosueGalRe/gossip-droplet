import DroppyKit
import Foundation

/// "Send to phone" among the quick actions a drag reveals: files go to the phone, a web link opens on it.
extension GossipDroplet: FileTrayActionProviding {
    public var fileTrayActions: [DropletFileTrayAction] {
        [DropletFileTrayAction(id: "send", title: "Send to phone", subtitle: "Sends files to the phone and opens web links on it.",
                               systemImage: "iphone")]
    }

    public func canPerformFileTrayAction(_ actionID: String, for files: [URL]) -> Bool {
        phone?.online == true && (files.isEmpty || files.contains(where: Self.isRegularFile))
    }

    /// Runs until the phone has every file, so the orb shows the real progress.
    public func performFileTrayAction(_ actionID: String, context: DropletFileTrayActionContext) async -> DropletFileTrayActionOutcome {
        guard let phone, phone.online else { return .failed("No phone is connected to Gossip.") }
        guard context.files.count <= Self.maxFilesPerDrop else { return .failed("Send up to \(Self.maxFilesPerDrop) files at once.") }
        let earlier = Set(transfers.map(\.id))
        guard receiveDrop(context.files.isEmpty ? context.links.map(\.url) : context.files) else {
            return .failed("Only files and web links can go to the phone.")
        }
        guard !context.files.isEmpty else { return .completed(message: "Opened on \(phone.name)") }
        var sent = SentFiles(count: context.files.count)
        var lastNews = Date()
        context.reportProgress(0, sent.status)
        // The phone has two minutes to accept; past that with no news, Gossip could not send it at all.
        while isConnected, Date().timeIntervalSince(lastNews) < 150 {
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return .cancelled }
            guard sent.update(transfers.filter { $0.outgoing && !earlier.contains($0.id) }) else { continue }
            lastNews = Date()
            context.reportProgress(sent.fraction, sent.status)
            if let outcome = sent.outcome { return outcome }
        }
        return .failed("\(phone.name) stopped answering.")
    }
}

/// The files of one drop, followed as one.
struct SentFiles {
    let count: Int
    private var transfers: [String: FileTransfer] = [:]

    init(count: Int) { self.count = count }

    /// Takes in what Gossip reports, the first `count` transfers being this drop's; true when something changed.
    mutating func update(_ reported: [FileTransfer]) -> Bool {
        var changed = false
        for transfer in reported where transfers[transfer.id] != transfer && (transfers[transfer.id] != nil || transfers.count < count) {
            transfers[transfer.id] = transfer
            changed = true
        }
        return changed
    }

    var fraction: Double {
        transfers.values.reduce(0) { $0 + ($1.isFinished ? 1 : $1.fraction) } / Double(max(1, count))
    }

    var status: String {
        transfers.values.allSatisfy { ["waiting", "offered"].contains($0.state) } ? "Waiting for the phone" : "Sending"
    }

    /// How it ended, once every file has.
    var outcome: DropletFileTrayActionOutcome? {
        guard transfers.count == count, transfers.values.allSatisfy(\.isFinished) else { return nil }
        let states = transfers.values.map(\.state)
        let done = states.count { $0 == "done" }
        if done == count { return .completed(message: count == 1 ? "Sent to the phone" : "\(count) files sent to the phone") }
        if done > 0 { return .failed("Only \(done) of \(count) files reached the phone.") }
        if states.contains("failed") { return .failed("The phone didn't get it.") }
        return states.contains("rejected") ? .failed("Declined on the phone.") : .cancelled
    }
}
