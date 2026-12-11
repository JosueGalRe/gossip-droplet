import AppKit
import DroppyKit
import SwiftUI
import Testing
@testable import Gossip

struct AppsPageTests {
    @Test @MainActor func openingALongAppListMountsOnlyNearbyPickers() {
        let apps = (0..<240).map { (package: "example.\($0)", name: "App \($0)") }
        let rows = SettingsAppRows(droplet: GossipDroplet.sample(), apps: apps)
        let page = NSHostingView(rootView: DropletSettingsPage { DropletSettingsCard { rows } })
        page.sizingOptions = []
        page.frame = NSRect(x: 0, y: 0, width: 620, height: 610)
        page.layoutSubtreeIfNeeded()

        // Outside Droppy the SDK backs each Liquid picker with one native pop-up button.
        func pickerCount(_ view: NSView) -> Int {
            if view is NSPopUpButton { return 1 }
            return view.subviews.reduce(0) { $0 + pickerCount($1) }
        }
        let mounted = pickerCount(page)
        #expect(mounted > 0 && mounted < 40)
    }
}
