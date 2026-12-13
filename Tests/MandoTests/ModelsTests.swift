import DroppyKit
import Foundation
import Testing
@testable import Mando

struct HomeRowTests {
    @Test @MainActor func sharedRowGivesMusicSpaceBackToNotificationsWhileDroppyControlsThePhone() {
        let droplet = MandoDroplet.sample()
        func rows(paired: Bool) -> HomeRows {
            HomeRows(height: 116, offers: 0, transfers: 0, call: false, activity: false, latest: 3,
                     playing: droplet.showsHomeMedia(paired: paired))
        }

        #expect(rows(paired: true).media)
        droplet.mediaSessionDidActivate(bundleIdentifier: "io.github.josuegalre.mando")
        #expect(!rows(paired: true).media)
        #expect(rows(paired: true).notifications == 3)
        #expect(rows(paired: false).media)
        droplet.mediaSessionDidDeactivate()
        #expect(rows(paired: true).media)
        #expect(rows(paired: true).notifications == 2)
        droplet.mediaSessionDidActivate(bundleIdentifier: "dev.vmd1.gossip.gossip")
        #expect(!rows(paired: true).media)
        droplet.deactivate()
        #expect(rows(paired: true).media)
    }

    @Test func keepsMessagesAheadOfMusicAndNeverSplitsARow() {
        for height in [116.0, 120, 124, 140] {
            let usual = HomeRows(height: height, offers: 0, transfers: 0, call: false, activity: true, latest: 5, playing: true)
            #expect(usual.notifications == 1 && usual.live && usual.media && !usual.expandedPlayer)
            let busy = HomeRows(height: height, offers: 1, transfers: 1, call: false, activity: true, latest: 5, playing: true)
            #expect(busy.files == 2 && busy.notifications == 1 && !busy.live && !busy.media)
            let call = HomeRows(height: height, offers: 2, transfers: 1, call: true, activity: true, latest: 5, playing: true)
            #expect(call.live && call.files == 2 && call.notifications == 0 && !call.media)
        }
    }
}

struct ContinuityTests {
    @Test @MainActor func prefersMandoAndRecognizesBothMacPlayers() {
        let mando = URL(fileURLWithPath: "/Applications/Mando.app")
        let gossip = URL(fileURLWithPath: "/Applications/Gossip.app")
        var installed = ["io.github.josuegalre.mando": mando, "dev.vmd1.gossip.Gossip": gossip]
        let players = MandoDroplet.sample().mediaPlayerDescriptor.bundleIdentifiers
        #expect(Set(players) == Set(installed.keys))
        #expect(MandoDroplet.macAppURL { installed[$0] } == mando)
        installed.removeValue(forKey: "io.github.josuegalre.mando")
        #expect(MandoDroplet.macAppURL { installed[$0] } == gossip)
        #expect(MandoDroplet.macAppURL { _ in nil } == nil)
    }

    @Test @MainActor func openingARedactedPreviewRestoresOnlyItsOwnDraft() throws {
        let droplet = MandoDroplet.sample()
        let notification = try #require(droplet.notifications.first { $0.hasReply })
        let thread = try #require(droplet.threads.first)
        droplet.open(notification.privatePreview)
        #expect(droplet.focusedNotification == notification)
        droplet.replyText = "Draft for this notification"
        droplet.open(thread)
        #expect(droplet.composeText.isEmpty)
        droplet.composeText = "Text draft"
        droplet.open(notification.privatePreview)
        #expect(droplet.replyText == "Draft for this notification")
        droplet.open(thread)
        #expect(droplet.composeText == "Text draft")
    }

    @Test func onlyTheMatchingConfirmationClearsADraft() throws {
        let ana = Drafts.Target.sms(device: "phone", address: "1")
        let carlos = Drafts.Target.sms(device: "phone", address: "2")
        var drafts = Drafts()
        drafts[ana] = "Hello"
        let first = drafts.begin(ana)
        let attempt = try #require(first)
        drafts[carlos] = "Later"
        #expect(drafts.begin(ana) == nil)
        #expect(drafts.complete(attempt, device: "other", ok: true) == nil)
        #expect(drafts.complete(attempt, device: "phone", ok: false) == ana)
        #expect(drafts.status(ana) == .failed && drafts[ana] == "Hello")
        let second = drafts.begin(ana)
        let retry = try #require(second)
        #expect(drafts.complete(attempt, device: "phone", ok: true) == nil)
        #expect(drafts.complete(retry, device: "phone", ok: true) == ana)
        #expect(drafts[ana].isEmpty && drafts[carlos] == "Later")
    }

    @Test func privacyKeepsRoutingButDropsSensitiveFields() throws {
        let original = PhoneNotification(deviceId: "p", id: "n", appPackage: "app", appName: "Chat", title: "Ana",
                                         body: "Código 482913", iconBase64: nil, hasReply: true, timestamp: 0, replay: nil,
                                         avatarBase64: "photo", pictureBase64: "picture", smartReplies: ["Yes"], links: ["https://example.com"])
        let preview = original.privatePreview
        #expect(preview.key == original.key && preview.headline == "Chat")
        #expect(!preview.matches("Ana") && !preview.matches("482913") && preview.otpCode == nil)
        #expect(preview.avatarBase64 == nil && preview.pictureBase64 == nil && preview.smartReplies == nil && preview.link == nil)
        var drafts = Drafts()
        drafts[original.replyTarget] = "Reply"
        let request = drafts.begin(original.replyTarget)
        let attempt = try #require(request)
        #expect(drafts.complete(attempt, device: "p", ok: nil) == original.replyTarget)
        #expect(drafts.status(original.replyTarget) == .unknown && drafts[original.replyTarget] == "Reply")
    }
}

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
        #expect(MandoDroplet.listRows(3, fitting: 128) == (3, false))
    }

    @Test func leavesRoomForSeeAllWhenTheyDoNot() {
        // 128pt (the declared card) holds three rows and See all; 100pt only two and See all.
        #expect(MandoDroplet.listRows(10, fitting: 128) == (3, true))
        #expect(MandoDroplet.listRows(10, fitting: 100) == (2, true))
        // A shorter card the host settled on still shows one row and the way to the rest.
        #expect(MandoDroplet.listRows(10, fitting: 40) == (1, true))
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
        #expect(MandoDroplet.isPhoneNumber("+503 7000-0001"))
        #expect(MandoDroplet.isPhoneNumber("2222"))
        #expect(!MandoDroplet.isPhoneNumber("Ana"))
        #expect(!MandoDroplet.isPhoneNumber("---"))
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
        #expect(MandoDroplet.keepTransfer(transfer, now: now))
        let sent = try JSONDecoder().decode(FileTransfer.self, from: Data(json.replacingOccurrences(of: "sending", with: "done").utf8))
        var old = sent
        old.updated = now.addingTimeInterval(-31)
        #expect(MandoDroplet.keepTransfer(sent, now: now))
        #expect(!MandoDroplet.keepTransfer(old, now: now))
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
