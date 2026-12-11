import DroppyKit
import SwiftUI

/// The phone's SMS conversations: the list, then one conversation with a field to answer in.
struct MessagesPage: View {
    @ObservedObject var droplet: GossipDroplet
    let context: ShelfWidgetContext
    @Environment(\.pageBodyHeight) private var pageBodyHeight

    var body: some View {
        Group {
            if context.isCompact {
                compactBody
            } else if droplet.composingNew {
                NewMessage(droplet: droplet)
            } else if let thread = droplet.openThread {
                VStack(alignment: .leading, spacing: DroppySpacing.sm) {
                    HStack(spacing: DroppySpacing.xsm) {
                        Button { droplet.openThread(nil) } label: { Image(systemName: "chevron.left") }
                            .buttonStyle(DroppyWashCircleButtonStyle(diameter: DroppyWashSize.row))
                            .accessibilityLabel("All conversations")
                        Text(thread.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        CallButton(droplet: droplet, name: thread.title, number: thread.address)
                    }
                    Conversation(droplet: droplet, thread: thread)
                }
            } else {
                VStack(alignment: .leading, spacing: DroppySpacing.xs) {
                    NewMessageRow(droplet: droplet)
                    if droplet.threads.isEmpty {
                        Message(text: droplet.messagesError ?? (droplet.messagesLoading ? "Loading conversations…" : "No conversations"))
                            .padding(.horizontal, DroppySpacing.xs)
                    } else {
                        ThreadList(droplet: droplet)
                    }
                }
            }
        }
    }

    /// Narrow: the newest conversations that fit, each a button to the full widget in that conversation.
    @ViewBuilder private var compactBody: some View {
        let fit = GossipDroplet.listRows(droplet.threads.count, fitting: pageBodyHeight)
        if droplet.threads.isEmpty {
            Message(text: droplet.messagesLoading ? "Loading conversations…" : "No conversations")
        } else {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(droplet.threads.prefix(fit.rows)) { thread in
                    Button { droplet.open(thread) } label: {
                        HStack(spacing: DroppySpacing.sm) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(droplet.privatePreviews ? "Message" : thread.title)
                                    .font(.system(size: 12, weight: thread.unread > 0 ? .bold : .semibold))
                                    .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                                Text(droplet.privatePreviews ? "Preview hidden" : (thread.outgoing ? "You: " : "") + thread.snippet)
                                    .font(.system(size: 11))
                                    .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                            }
                            .lineLimit(1)
                            Spacer(minLength: 0)
                            if thread.unread > 0 { Circle().fill(Color.accentColor).frame(width: 6, height: 6) }
                        }
                        .padding(.horizontal, DroppySpacing.xs)
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                        .hoverHighlight()
                    }
                    .buttonStyle(.plain)
                }
                if fit.seeAll {
                    SeeAllButton(count: droplet.threads.count) { droplet.reveal(.messages) }
                        .padding(.horizontal, DroppySpacing.xs)
                        .padding(.top, 2)
                }
            }
        }
    }
}

/// The first row of the list: a text to someone new, or to anyone not in the list.
private struct NewMessageRow: View {
    @ObservedObject var droplet: GossipDroplet

    var body: some View {
        Button { droplet.composeNew(true) } label: {
            HStack(spacing: DroppySpacing.sm) {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AdaptiveColors.selectionBlueAuto)
                Text("New message")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, DroppySpacing.xs)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
            .hoverHighlight()
        }
        .buttonStyle(.plain)
    }
}

/// A text to a contact or a number: who it goes to, found as it is typed among the phone's contacts, then the message.
private struct NewMessage: View {
    @ObservedObject var droplet: GossipDroplet
    @State private var matches: [PhoneContact] = []
    @FocusState private var focus: Field?

    private enum Field { case recipient, message }

    var body: some View {
        VStack(alignment: .leading, spacing: DroppySpacing.sm) {
            HStack(spacing: DroppySpacing.xsm) {
                Button { droplet.composeNew(false) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(DroppyWashCircleButtonStyle(diameter: DroppyWashSize.row))
                    .help("All conversations")
                    .accessibilityLabel("All conversations")
                Text("New message")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                Spacer(minLength: 0)
            }
            if let recipient = droplet.recipient {
                HStack(spacing: DroppySpacing.sm) {
                    Text("To").foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                    Text(recipient.name).fontWeight(.semibold).foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                    if recipient.name != recipient.number {
                        Text(recipient.number).monospacedDigit().foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                    }
                    Spacer(minLength: 0)
                    CallButton(droplet: droplet, name: recipient.name, number: recipient.number)
                    Button { choose(nil) } label: { Image(systemName: "xmark") }
                        .buttonStyle(DroppyWashCircleButtonStyle(diameter: DroppyWashSize.row))
                        .help("Someone else")
                        .accessibilityLabel("Change the recipient")
                }
                .font(.system(size: 12))
                .lineLimit(1)
                .padding(.horizontal, DroppySpacing.xs)
                Spacer(minLength: 0)
                HStack(spacing: DroppySpacing.sm) {
                    TextField("Text message", text: $droplet.composeText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                        .focused($focus, equals: .message)
                        .disabled(droplet.smsStatus == .sending)
                        .onSubmit { droplet.sendMessage() }
                        .onExitCommand { droplet.composeNew(false) }
                    Button(droplet.smsStatus.rawValue) { droplet.sendMessage() }
                        .buttonStyle(DroppyWashPillButtonStyle(height: DroppyWashSize.row, tone: .accent(AdaptiveColors.selectionBlueAuto)))
                        .disabled(droplet.smsStatus == .sending || droplet.composeText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } else {
                TextField("Name or number", text: $droplet.recipientQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                    .focused($focus, equals: .recipient)
                    .onSubmit { if let first = candidates.first { choose(first) } }
                    .onExitCommand { droplet.composeNew(false) }
                    .padding(.horizontal, DroppySpacing.smd)
                    .frame(height: 28)
                    .background(AdaptiveColors.notchSurfaceCardFill, in: Capsule())
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(candidates) { contact in
                            Button { choose(contact) } label: { ContactRow(contact: contact) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .onAppear { focus = droplet.recipient == nil ? .recipient : .message }
        .task(id: droplet.recipientQuery) {
            // A short pause so a fast typist asks once.
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let found = await droplet.searchContacts(droplet.recipientQuery)
            if !Task.isCancelled { matches = found }
        }
    }

    /// The contacts found, and the number as typed when it is one and no contact has it.
    private var candidates: [PhoneContact] {
        guard let number = droplet.typedNumber, let phone = droplet.phone,
              !matches.contains(where: { $0.number.filter(\.isNumber) == number.filter(\.isNumber) }) else { return matches }
        return matches + [PhoneContact(name: number, number: number, phoneId: phone.id)]
    }

    private func choose(_ contact: PhoneContact?) {
        droplet.recipient = contact
        focus = contact == nil ? .recipient : .message
    }
}

/// Calls the number from the phone; hidden for an address that is not a number (a sender name, an email).
private struct CallButton: View {
    @ObservedObject var droplet: GossipDroplet
    let name: String
    let number: String

    var body: some View {
        if GossipDroplet.isPhoneNumber(number) {
            Button { droplet.call(number) } label: { Image(systemName: "phone.fill") }
                .buttonStyle(DroppyWashCircleButtonStyle(diameter: DroppyWashSize.row))
                .help("Call \(name) from the phone")
                .accessibilityLabel("Call \(name) from the phone")
        }
    }
}

private struct ContactRow: View {
    let contact: PhoneContact

    var body: some View {
        HStack(spacing: DroppySpacing.sm) {
            Image(systemName: contact.name == contact.number ? "number" : "person.crop.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 0) {
                Text(contact.name == contact.number ? "Send to \(contact.number)" : contact.name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                if contact.name != contact.number {
                    Text(contact.number)
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DroppySpacing.xs)
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .hoverHighlight()
    }
}

private struct ThreadList: View {
    @ObservedObject var droplet: GossipDroplet

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: DroppySpacing.xs) {
                    ForEach(droplet.threads) { thread in
                        Button { droplet.openThread(thread) } label: {
                            HStack(spacing: DroppySpacing.sm) {
                                VStack(alignment: .leading, spacing: 0) {
                                    HStack(spacing: DroppySpacing.xs) {
                                        Text(droplet.privatePreviews ? "Message" : thread.title)
                                            .font(.system(size: 12, weight: thread.unread > 0 ? .bold : .semibold))
                                            .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                                        Text(RelativeTime.short(Date(timeIntervalSince1970: thread.date), now: timeline.date))
                                            .font(.system(size: 11))
                                            .monospacedDigit()
                                            .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                                    }
                                    Text(droplet.privatePreviews ? "Preview hidden" : (thread.outgoing ? "You: " : "") + thread.snippet)
                                        .font(.system(size: 11))
                                        .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                                }
                                .lineLimit(1)
                                Spacer(minLength: 0)
                                if thread.unread > 0 {
                                    Circle().fill(Color.accentColor).frame(width: 7, height: 7)
                                        .accessibilityLabel("\(thread.unread) unread")
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

private struct Conversation: View {
    @ObservedObject var droplet: GossipDroplet
    let thread: MessageThread
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: DroppySpacing.sm) {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: DroppySpacing.xs) {
                        if droplet.conversation.isEmpty {
                            Message(text: droplet.messagesError ?? "Loading…")
                        }
                        ForEach(droplet.conversation) { message in
                            Bubble(text: message.body, outgoing: message.outgoing, failed: message.failed,
                                   sending: message.sending, unconfirmed: message.unconfirmed).id(message.id)
                        }
                    }
                }
                .onChange(of: droplet.conversation.last?.id) { _, last in
                    if let last { proxy.scrollTo(last, anchor: .bottom) }
                }
                .onAppear {
                    if let last = droplet.conversation.last?.id { proxy.scrollTo(last, anchor: .bottom) }
                }
            }
            HStack(spacing: DroppySpacing.sm) {
                TextField("Text message", text: $droplet.composeText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                    .focused($focused)
                    .disabled(droplet.smsStatus == .sending)
                    .onSubmit { droplet.sendMessage() }
                    .onExitCommand { droplet.openThread(nil) }
                Button(droplet.smsStatus.rawValue) { droplet.sendMessage() }
                    .buttonStyle(DroppyWashPillButtonStyle(height: DroppyWashSize.row, tone: .accent(AdaptiveColors.selectionBlueAuto)))
                    .disabled(droplet.smsStatus == .sending || droplet.composeText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear { focused = true }
    }
}

struct Bubble: View {
    let text: String
    let outgoing: Bool
    var sender: String? = nil
    var failed = false
    var sending = false
    var unconfirmed: Bool? = nil

    var body: some View {
        HStack {
            if outgoing { Spacer(minLength: 40) }
            VStack(alignment: outgoing ? .trailing : .leading, spacing: 1) {
                if let sender, !outgoing {
                    Text(sender)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                }
                Text(text)
                    .font(.system(size: 12))
                    .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                    .padding(.horizontal, DroppySpacing.sm)
                    .padding(.vertical, DroppySpacing.xs)
                    .background(outgoing ? Color.accentColor.opacity(0.55) : AdaptiveColors.notchSurfaceCardFill,
                                in: RoundedRectangle(cornerRadius: DroppyRadius.ml, style: .continuous))
                if failed || sending {
                    Text(failed ? (unconfirmed == false ? "Not sent" : "Send not confirmed") : "Sending…")
                        .font(.system(size: 10))
                        .foregroundStyle(failed ? Color.red : AdaptiveColors.notchSurfaceTertiaryText)
                }
            }
            if !outgoing { Spacer(minLength: 40) }
        }
    }
}
