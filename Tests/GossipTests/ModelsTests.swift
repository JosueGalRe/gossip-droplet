import DroppyKit
import Foundation
import Testing
@testable import Gossip

struct LowBatteryLatchTests {
    /// Feeds readings in order and returns which ones raised the alert.
    private func alerts(_ readings: [(level: Int, charging: Bool)]) -> [Bool] {
        var latch = LowBatteryLatch()
        return readings.map { latch.update(level: $0.level, charging: $0.charging) }
    }

    @Test func alertsOnceWhenDroppingToThreshold() {
        #expect(alerts([(40, false), (20, false), (18, false), (10, false)]) == [false, true, false, false])
    }

    @Test func rearmsAfterChargingOrClimbingAboveRearmLevel() {
        let readings: [(level: Int, charging: Bool)] = [(15, false), (16, true), (15, false), (26, false), (19, false)]
        #expect(alerts(readings) == [true, false, true, false, true])
    }

    @Test func neverAlertsWhileCharging() {
        #expect(alerts([(5, true)]) == [false])
    }
}

struct OTPCodeTests {
    @Test func findsCodesTheTextCallsCodes() {
        #expect(OTPCode.find(in: "Tu código es 482913") == "482913")
        #expect(OTPCode.find(in: "Your verification code: 123-456") == "123456")
        #expect(OTPCode.find(in: "G-735201 is your Google verification code") == "735201")
        #expect(OTPCode.find(in: "Clave de acceso 8841. No la compartas.") == "8841")
    }

    @Test func ignoresNumbersThatAreNotCodes() {
        #expect(OTPCode.find(in: "Compra por $1,250.00 con tarjeta 4321") == nil)
        #expect(OTPCode.find(in: "Pedido 12345678 en camino") == nil)
        #expect(OTPCode.find(in: "Your code is 12") == nil)
        #expect(OTPCode.find(in: "Shopping list: 4 items, order 99881") == nil)
        #expect(OTPCode.find(in: "Código de descuento: total 1250.50") == nil)
    }
}

struct LiveInfoTests {
    @Test func fractionClampsAndNeedsAMax() {
        let live = { (progress: Int?, max: Int?) in
            LiveInfo(category: nil, progress: progress, progressMax: max, indeterminate: nil,
                     chronometerBaseMs: nil, countDown: nil, promoted: nil)
        }
        #expect(live(30, 120).fraction == 0.25)
        #expect(live(150, 100).fraction == 1)
        #expect(live(5, 0).fraction == nil)
        #expect(live(nil, nil).fraction == nil)
    }
}

struct RelativeTimeTests {
    @Test func formatsShortUnits() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(RelativeTime.short(now.addingTimeInterval(-10), now: now) == "now")
        #expect(RelativeTime.short(now.addingTimeInterval(-5 * 60), now: now) == "5m")
        #expect(RelativeTime.short(now.addingTimeInterval(-3 * 3600), now: now) == "3h")
        #expect(RelativeTime.short(now.addingTimeInterval(-2 * 86_400), now: now) == "2d")
        #expect(RelativeTime.short(now.addingTimeInterval(60), now: now) == "now")
    }
}

struct ListRowsTests {
    @Test func showsEveryRowWhenTheyFit() {
        #expect(GossipDroplet.listRows(3, fitting: 128) == (3, false))
    }

    @Test func leavesRoomForSeeAllWhenTheyDoNot() {
        // 128pt (the declared card) holds three rows and See all; 100pt only two and See all.
        #expect(GossipDroplet.listRows(10, fitting: 128) == (3, true))
        #expect(GossipDroplet.listRows(10, fitting: 100) == (2, true))
        // A shorter card the host settled on still shows one row and the way to the rest.
        #expect(GossipDroplet.listRows(10, fitting: 40) == (1, true))
    }
}

struct PastNotificationTests {
    private func past(_ key: String, _ date: Double) -> PastNotification {
        PastNotification(key: key, appPackage: "app", appName: "App", title: key, body: "", date: date)
    }

    @Test func keepsOneCopyPerKeyNewestFirstWithinADayAndTheLimit() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let t = now.timeIntervalSince1970
        var list = [past("a", t - 10), past("old", t - PastNotification.maxAge - 1)]
        list = PastNotification.adding(past("a", t - 5), to: list, now: now)
        list = PastNotification.adding(past("b", t - 20), to: list, now: now)
        #expect(list.map(\.key) == ["a", "b"])
        #expect(list.first?.date == t - 5)
        for i in 0..<(PastNotification.limit + 10) { list = PastNotification.adding(past("k\(i)", t), to: list, now: now) }
        #expect(list.count == PastNotification.limit)
    }
}

struct MediaExtrasTests {
    @Test func decodesTheForksExtrasAndToleratesTheirAbsence() throws {
        let full = #"{"title":"T","artist":"A","isPlaying":true,"positionMs":0,"durationMs":1,"packageName":"p","volume":40,"shuffle":true,"repeat":"one","queue":[{"id":"1","title":"S","artist":"","current":true,"art":"AAAA"}]}"#
        let playing = try JSONDecoder().decode(NowPlaying.self, from: Data(full.utf8))
        #expect(playing.volume == 40 && playing.shuffle == true && playing.repeatMode == "one")
        #expect(playing.queue?.first?.current == true)
        #expect(playing.queue?.first?.art == "AAAA")
        let bare = #"{"title":"T","artist":"A","isPlaying":false,"positionMs":0,"durationMs":0,"packageName":"p"}"#
        let old = try JSONDecoder().decode(NowPlaying.self, from: Data(bare.utf8))
        #expect(old.volume == nil && old.queue == nil)
    }

    @Test func aNumberIsAPhoneNumberAndANameIsNot() {
        #expect(GossipDroplet.isPhoneNumber("+503 7000-0001"))
        #expect(GossipDroplet.isPhoneNumber("2222"))
        #expect(!GossipDroplet.isPhoneNumber("Ana"))
        #expect(!GossipDroplet.isPhoneNumber("---"))
    }
}

struct NotificationLinkTests {
    @Test func opensOnlyAWebLinkWithAHost() throws {
        let json = #"{"deviceId":"p","id":"1","appPackage":"com.google.android.gm","appName":"Gmail","title":"t","body":"b","hasReply":false,"timestamp":1,"links":["javascript:alert(1)","https:///nohost","https://www.github.com/a/b/issues/1"]}"#
        let notification = try JSONDecoder().decode(PhoneNotification.self, from: Data(json.utf8))
        #expect(notification.link?.absoluteString == "https://www.github.com/a/b/issues/1")
        #expect(notification.link?.siteName == "github.com")
    }

    @Test func noLinksNoButton() throws {
        let json = #"{"deviceId":"p","id":"1","appPackage":"a","appName":"A","title":"t","body":"b","hasReply":false,"timestamp":1,"links":["mailto:a@b.c"]}"#
        #expect(try JSONDecoder().decode(PhoneNotification.self, from: Data(json.utf8)).link == nil)
    }
}

struct FileTransferTests {
    @Test func decodesAReceivedFileAndItsPath() throws {
        let json = #"{"type":"file.transfer","transferId":"t1","deviceId":"p","name":"IMG_1.jpg","size":2000,"outgoing":false,"state":"done","bytes":2000,"path":"/Users/x/Downloads/IMG_1.jpg"}"#
        let transfer = try JSONDecoder().decode(FileTransfer.self, from: Data(json.utf8))
        #expect(transfer.path == "/Users/x/Downloads/IMG_1.jpg")
        #expect(transfer.isFinished)
        #expect(transfer.status == "Received")
    }

    @Test func progressAndHowLongARowStays() throws {
        let json = #"{"transferId":"t2","deviceId":"p","name":"a.zip","size":400,"outgoing":true,"state":"sending","bytes":100}"#
        var transfer = try JSONDecoder().decode(FileTransfer.self, from: Data(json.utf8))
        #expect(transfer.status == "25%")
        let now = Date()
        transfer.updated = now.addingTimeInterval(-3600)
        #expect(GossipDroplet.keepTransfer(transfer, now: now))
        let sent = try JSONDecoder().decode(FileTransfer.self, from: Data(json.replacingOccurrences(of: "sending", with: "done").utf8))
        var old = sent
        old.updated = now.addingTimeInterval(-31)
        #expect(GossipDroplet.keepTransfer(sent, now: now))
        #expect(!GossipDroplet.keepTransfer(old, now: now))
    }
}

struct SentFilesTests {
    private func transfer(_ id: String, _ state: String, bytes: Int64 = 0) -> FileTransfer {
        FileTransfer(transferId: id, deviceId: "p", name: id, size: 100, outgoing: true, state: state, bytes: bytes,
                     updated: Date(timeIntervalSince1970: 0))
    }

    @Test func followsItsOwnFilesUntilAllHaveEnded() {
        var sent = SentFiles(count: 2)
        #expect(sent.status == "Waiting for the phone")
        var changes = [sent.update([transfer("a", "waiting")]), sent.update([transfer("a", "waiting")])]
        changes.append(sent.update([transfer("a", "done", bytes: 100), transfer("b", "sending", bytes: 50)]))
        #expect(sent.fraction == 0.75 && sent.status == "Sending" && sent.outcome == nil)
        // A later drop's file is not this one's.
        changes.append(sent.update([transfer("c", "failed")]))
        changes.append(sent.update([transfer("b", "done", bytes: 100)]))
        #expect(changes == [true, false, true, false, true])
        #expect(sent.outcome == .completed(message: "2 files sent to the phone"))
    }

    @Test func saysHowItFailed() {
        func outcome(_ states: String...) -> DropletFileTrayActionOutcome? {
            var sent = SentFiles(count: states.count)
            _ = sent.update(states.enumerated().map { transfer("\($0)", $1) })
            return sent.outcome
        }
        #expect(outcome("done", "failed") == .failed("Only 1 of 2 files reached the phone."))
        #expect(outcome("rejected") == .failed("Declined on the phone."))
        #expect(outcome("cancelled") == .cancelled)
    }
}

struct NotificationSummaryTests {
    @Test func promptKeepsTheNewestFortyLinesCutShort() {
        let lines = (0..<60).map { "line \($0) " + String(repeating: "x", count: 300) }
        let prompt = NotificationSummary.prompt(lines).split(separator: "\n")
        #expect(prompt.count == 40)
        #expect(prompt[0].hasPrefix("- line 0 "))
        #expect(prompt.allSatisfy { $0.count == 202 })
    }
}
