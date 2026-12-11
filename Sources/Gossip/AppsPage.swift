import AppKit
import DroppyKit
import SwiftUI

enum AppMode: String, CaseIterable {
    case announce = "Announce", show = "Show only", hide = "Hidden"

    var symbol: String {
        switch self {
        case .announce: "bell.fill"
        case .show: "eye.fill"
        case .hide: "eye.slash.fill"
        }
    }
}

struct AppControls: View {
    @ObservedObject var droplet: GossipDroplet
    let package: String

    var body: some View {
        let favorite = droplet.favoriteApps.contains(package)
        Button { droplet.toggleFavorite(package) } label: {
            Image(systemName: favorite ? "star.fill" : "star")
                .symbolVariant(.none)
                .foregroundStyle(favorite ? Color.accentColor : Color.secondary)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(favorite ? "Remove favorite" : "Prioritize app")
        .help("Show first in notifications and phone apps")
        DropletLiquidMenuPicker(droplet.appName(package), selection: Binding(
            get: { droplet.mode(package) }, set: { droplet.setMode($0, for: package) }),
            options: AppMode.allCases.map { SettingsPickerOption(id: $0, title: $0.rawValue, icon: $0.symbol) })
            .fixedSize()
    }
}

struct AppsPage: View {
    static let id = "apps"

    @ObservedObject var droplet: GossipDroplet

    var body: some View {
        DropletSettingsPage {
            DropletSettingsSection {
                settingsSectionHeader("Notification preferences")
            } content: {
                DropletSettingsCard {
                    if let error = droplet.phoneAppsError {
                        DropletControlRow(title: error) { EmptyView() }
                    } else if droplet.phoneApps == nil {
                        DropletControlRow(title: droplet.phone == nil ? "No phone paired" : "Loading the phone's apps…") {
                            if droplet.phone != nil { ProgressView().controlSize(.small) }
                        }
                    }
                    ForEach(shown, id: \.package) { app in
                        SettingsAppRow(icon: droplet.appIcons[app.package], name: app.name) {
                            AppControls(droplet: droplet, package: app.package)
                        }
                    }
                }
            }
        }
        .onAppear { droplet.appsVisible(true) }
        .onDisappear { droplet.appsVisible(false) }
    }

    private var shown: [(package: String, name: String)] {
        let query = droplet.appQuery.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return droplet.allApps }
        return droplet.allApps.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    struct Toolbar: View {
        @ObservedObject var droplet: GossipDroplet

        var body: some View {
            DropletSettingsToolbarSearchField(text: $droplet.appQuery, prompt: "Search apps")
        }
    }
}

/// An app in a settings card: its icon and name, then its controls.
struct SettingsAppRow<Accessory: View>: View {
    let icon: NSImage?
    let name: String
    @ViewBuilder let accessory: () -> Accessory

    var body: some View {
        HStack(spacing: DroppySpacing.smd) {
            SettingsAppIcon(image: icon)
            Text(name).lineLimit(1)
            Spacer(minLength: DroppySpacing.sm)
            accessory()
        }
    }
}

/// The phone's icon for an app, or a placeholder until it arrives.
struct SettingsAppIcon: View {
    let image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high)
            } else {
                Image(systemName: "app").font(.system(size: 18)).foregroundStyle(.tertiary)
            }
        }
        .frame(width: 22, height: 22)
        .clipShape(RoundedRectangle(cornerRadius: 22 * DroppyRadius.appIconCornerRatio, style: .continuous))
    }
}
