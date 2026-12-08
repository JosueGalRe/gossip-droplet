import DroppyKit
import SwiftUI

/// The phone in Droppy's Command Center: its battery, which opens the phone's menu, and one tile per control.
extension GossipDroplet: CommandCenterTileProviding {
    public var commandCenterTiles: [DropletCommandCenterTileDescriptor] {
        [
            DropletCommandCenterTileDescriptor(id: "phone", title: "Phone", subtitle: "The phone's battery, and a menu of its controls",
                                               systemImage: "iphone", supportedSizes: [.small, .wide, .large],
                                               supportsIslandCompact: true, supportsDetailPopover: true),
            DropletCommandCenterTileDescriptor(id: "ring", title: "Ring phone", systemImage: "bell.and.waves.left.and.right.fill",
                                               defaultSize: .small),
            DropletCommandCenterTileDescriptor(id: "dnd", title: "Phone Do Not Disturb", systemImage: "moon.fill", defaultSize: .small),
            DropletCommandCenterTileDescriptor(id: "hotspot", title: "Phone hotspot", systemImage: "personalhotspot", defaultSize: .small),
        ]
    }

    public func makeCommandCenterTileView(_ tileID: DropletCommandCenterTileID, context: DropletCommandCenterTileContext) -> AnyView {
        AnyView(PhoneTile(droplet: self, context: context))
    }

    public func makeCommandCenterDetailPopover(_ tileID: DropletCommandCenterTileID,
                                               context: DropletCommandCenterDetailContext) -> AnyView? {
        tileID == "phone" ? AnyView(PhoneMenu(droplet: self).frame(width: context.width, alignment: .leading)) : nil
    }
}

private struct PhoneTile: View {
    @ObservedObject var droplet: GossipDroplet
    let context: DropletCommandCenterTileContext

    var body: some View {
        let phone = droplet.phone
        switch context.tileID {
        case "ring":
            DropletCommandCenterToggleTile(title: "Ring phone", subtitle: droplet.isRingingPhone ? "Ringing" : phone?.name,
                                           systemImage: "bell.and.waves.left.and.right.fill", isOn: droplet.isRingingPhone,
                                           target: context.target, isEditing: context.isEditing) { droplet.ringPhone() }
                .disabled(!isUsable(phone != nil))
        case "dnd":
            DropletCommandCenterToggleTile(title: "Do Not Disturb", subtitle: subtitle(phone?.dnd), systemImage: "moon.fill",
                                           isOn: phone?.dnd == true, accentColor: .indigo, target: context.target,
                                           isEditing: context.isEditing) {
                if let dnd = droplet.phone?.dnd { droplet.setPhoneDND(!dnd) }
            }
            .disabled(!isUsable(phone?.dnd != nil))
        case "hotspot":
            let isOn = droplet.hotspotRequested ?? phone?.hotspot?.enabled
            DropletCommandCenterToggleTile(title: "Hotspot", subtitle: droplet.hotspotRequested == nil ? subtitle(isOn) : "Switching",
                                           systemImage: "personalhotspot", isOn: isOn == true, accentColor: .green,
                                           target: context.target, isEditing: context.isEditing) { droplet.toggleHotspot() }
                .disabled(!isUsable(phone?.hotspot != nil && droplet.hotspotRequested == nil))
        default:
            let battery = phone?.battery ?? (context.isPreview ? GossipDevice.Battery(level: 64, charging: false) : nil)
            let isLow = battery.map { $0.level <= LowBatteryLatch.threshold && !$0.charging } ?? false
            DropletCommandCenterMetricTile(
                title: "Phone", value: battery.map { "\($0.level)" } ?? "–", unit: battery == nil ? nil : "%",
                subtitle: context.size == .large ? phone?.name ?? "Not connected" : nil,
                systemImage: battery.map { BatterySymbol.name(level: $0.level, charging: $0.charging) } ?? "iphone",
                progress: battery.map { Double($0.level) / 100 },
                accentColor: isLow ? .red : battery?.charging == true ? .green : AdaptiveColors.primaryTextAuto,
                target: context.target, isEditing: context.isEditing, action: context.openDetail
            )
        }
    }

    /// The gallery and Edit Mode draw a tile at full strength whatever the phone offers right now.
    private func isUsable(_ available: Bool) -> Bool { available || context.isPreview || context.isEditing }

    private func subtitle(_ isOn: Bool?) -> String? {
        isOn.map { $0 ? "On" : "Off" } ?? (context.isPreview ? "Off" : "Unavailable")
    }
}
