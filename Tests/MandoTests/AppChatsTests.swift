import DroppyKit
import DroppyKitHarness
import Foundation
import Testing
@testable import Mando

struct AppChatsTests {
    @Test @MainActor func nearbyQuietModeAndPrivacyFollowThePhoneNotOtherPeers() throws {
        let model = MandoDroplet.sample()
        let recorder = HarnessRecorder()
        recorder.grantedCapabilities = [.hud]
        try model.activate(host: .harness(dropletID: MandoDroplet.id, recorder: recorder))
        defer { model.deactivate() }
        func presence(_ near: Bool) {
            model.handle(Data(#"{"type":"state","devices":[{"id":"pc","name":"PC","type":"windows","online":true},{"id":"pixel","name":"Phone","type":"android-phone","online":true,"near":\#(near)}]}"#.utf8))
        }
        presence(true)
        #expect(model.phone?.id == "pixel" && !model.privatePreviews)
        #expect(recorder.currentHUD != nil)
        model.setAutomation(.quietNearby, true)
        #expect(recorder.currentHUD == nil)
        model.setAutomation(.hideAway, true)
        let first = try #require(model.notifications.first)
        model.open(first)
        model.replyText = "draft"
        presence(false)
        #expect(model.privatePreviews && model.focusedNotification == nil)
        #expect(model.previews.allSatisfy { $0.body == "Preview hidden" })
        presence(true)
        #expect(!model.privatePreviews)
        model.open(first)
        #expect(model.replyText == "draft")
    }

    @Test @MainActor func removedChatReopensOnlyForTheSameConversation() throws {
        let model = MandoDroplet.sample()
        func receive(_ key: String, chat: String) {
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            model.handle(Data(#"{"type":"notification.posted","id":"\#(key)","deviceId":"pixel","chatId":"\#(chat)","title":"Ana","body":"Hi","appPackage":"chat","appName":"Chat","hasReply":true,"timestamp":\#(now)}"#.utf8))
        }
        receive("one", chat: "a")
        let first = try #require(model.notifications.first { $0.id == "one" })
        model.open(first)
        model.replyText = "draft"
        model.handle(Data(#"{"type":"notification.removed","deviceId":"pixel","id":"one"}"#.utf8))
        #expect(model.focusedNotification?.hasReply == false)
        #expect(model.appChats[first].last?.text == "Hi")
        let saved = try JSONEncoder().encode(model.visibleHistory)
        #expect(try JSONDecoder().decode([PastNotification].self, from: saved).first?.chat == nil)
        receive("two", chat: "a")
        #expect(model.focusedNotification?.id == "two" && model.replyText == "draft")
        receive("two", chat: "b")
        #expect(model.focusedNotification == nil)
        model.open(try #require(model.notifications.first { $0.id == "two" }))
        #expect(model.replyText.isEmpty)
        model.clearHistory()
        #expect(model.appChats[first].isEmpty && model.visibleHistory.isEmpty)
    }

    private func post(_ key: String, chat: String?, device: String = "phone", title: String = "Ana") -> PhoneNotification {
        PhoneNotification(deviceId: device, id: key, appPackage: "chat", appName: "Chat", title: title,
                          body: "Hello", iconBase64: nil, hasReply: true, timestamp: 120, replay: nil, chatId: chat)
    }

    @Test func snapshotsOverlapWithoutMixingDevicesOrChatIdentities() {
        var chats = AppChats()
        var first = post("n1", chat: "group")
        let a = AppMessage(timestamp: 1, sender: "Ana", text: "One", outgoing: false)
        let b = AppMessage(timestamp: 2, sender: "Bob", text: "Two", outgoing: false)
        first.messages = [a, b]
        var next = post("n2", chat: "group", title: "Bob")
        let c = AppMessage(timestamp: 3, sender: "Bob", text: "Three", outgoing: false)
        next.messages = [b, c]
        chats.receive(first)
        chats.receive(next)
        chats.receive(first)
        #expect(chats[next] == [a, b, c])
        #expect(first.replyTarget == next.replyTarget)
        #expect(chats[post("n1", chat: "different")].isEmpty)
        #expect(chats[post("n1", chat: "group", device: "other")].isEmpty)
        #expect(post("n1", chat: nil).replyTarget != post("n1", chat: nil, title: "Bob").replyTarget)
        #expect(first.privatePreview.chatId == nil && first.privatePreview.messages == nil)
    }

    @Test(arguments: [false, true])
    func ownReplyAppearsOnceEvenWhenThePhoneNamesTheSender(echoFirst: Bool) {
        var chats = AppChats()
        let first = post("n", chat: "dm")
        chats.receive(first)
        let reply = AppMessage(timestamp: 1000, sender: nil, text: first.body, outgoing: true)
        var update = post("n", chat: "dm", title: "You")
        update.messages = [AppMessage(timestamp: 1200, sender: "You", text: reply.text, outgoing: true)]
        if echoFirst { chats.receive(update) }
        chats.append(reply, to: AppChatID(first))
        chats.receive(update)
        #expect(chats[update].map(\.outgoing) == [false, true])
    }

    @Test @MainActor func replyOnlyUpdateKeepsTheRecipientForTheSameChat() throws {
        let model = MandoDroplet.sample()
        model.handle(Data(#"{"type":"notification.posted","id":"n","deviceId":"pixel","chatId":"dm","title":"Ana","body":"Hi","appPackage":"chat","appName":"Chat","hasReply":true,"timestamp":100}"#.utf8))
        model.open(try #require(model.notifications.first { $0.id == "n" }))
        func echo(chat: String) {
            model.handle(Data(#"""
                {"type":"notification.posted","id":"n","deviceId":"pixel","chatId":"\#(chat)","title":"You","body":"OK",
                 "appPackage":"chat","appName":"Chat","hasReply":true,"timestamp":200,
                 "messages":[{"timestamp":190,"sender":"You","text":"OK","outgoing":true}]}
                """#.utf8))
        }
        echo(chat: "dm")
        let focused = try #require(model.focusedNotification)
        #expect((focused.chatTitle ?? focused.headline) == "Ana")
        #expect(focused.timestamp == 200)
        echo(chat: "different")
        #expect(model.focusedNotification == nil)
        #expect(model.notifications.first { $0.id == "n" }?.chatTitle == nil)
    }

    @Test func limitsHistoryAndExcludesCodesAndDuplicateReplyEchoes() {
        var chats = AppChats()
        var item = post("a", chat: "room")
        item.messages = (0..<45).map { AppMessage(timestamp: Int64($0), sender: "Ana", text: "Message \($0)", outgoing: false) }
        chats.receive(item)
        item.messages = [AppMessage(timestamp: 50, sender: "Ana", text: "Login code: 123456", outgoing: false)]
        chats.receive(item)
        chats.append(AppMessage(timestamp: 1000, sender: nil, text: "Hi", outgoing: true), to: AppChatID(item))
        item.messages = [AppMessage(timestamp: 1500, sender: nil, text: "Hi", outgoing: true)]
        chats.receive(item)
        #expect(chats[item].count == 40)
        #expect(chats[item].first?.text == "Message 6")
        #expect(chats[item].last?.text == "Hi")
        #expect(!chats[item].contains { $0.text.contains("123456") })
    }

    @Test func lastFixUsesSignedCoordinatesAndRejectsImpossibleValues() {
        let fix = MandoDevice.LastLocation(latitudeE6: 13_700_000, longitudeE6: -89_200_000, accuracy: 800, timestamp: 5000)
        #expect(fix.mapsURL?.absoluteString == "https://maps.apple.com/?ll=13.7,-89.2&q=Phone")
        #expect(fix.date == Date(timeIntervalSince1970: 5))
        #expect(MandoDevice.LastLocation(latitudeE6: 90_000_001, longitudeE6: 0, accuracy: 1, timestamp: 5000).mapsURL == nil)
    }
}
