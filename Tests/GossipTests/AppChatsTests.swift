import Foundation
import Testing
@testable import Gossip

struct AppChatsTests {
    @Test @MainActor func removedChatReopensOnlyForTheSameConversation() throws {
        let model = GossipDroplet.sample()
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

}
