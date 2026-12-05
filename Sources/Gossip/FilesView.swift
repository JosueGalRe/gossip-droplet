import AppKit
import DroppyKit
import SwiftUI

/// Files on their way to or from the phone, on the Home page: an offer to answer, a transfer in progress, a received file
/// to drag anywhere (Droppy's shelf included) or to show in Finder. At most two rows, offers first.
struct FileRows: View {
    @ObservedObject var droplet: GossipDroplet

    static let rowHeight: CGFloat = 28
    static let maxRows = 2

    static func rows(_ droplet: GossipDroplet) -> Int { min(maxRows, droplet.fileOffers.count + droplet.transfers.count) }
    static func height(rows: Int) -> CGFloat { rows == 0 ? 0 : CGFloat(rows) * rowHeight + CGFloat(rows - 1) * 2 }

    var body: some View {
        let offers = droplet.fileOffers.prefix(Self.maxRows)
        VStack(alignment: .leading, spacing: 2) {
            ForEach(offers) { offer in OfferRow(droplet: droplet, offer: offer) }
            ForEach(droplet.transfers.prefix(Self.maxRows - offers.count)) { transfer in
                TransferRow(droplet: droplet, transfer: transfer)
            }
        }
    }
}

private struct OfferRow: View {
    @ObservedObject var droplet: GossipDroplet
    let offer: FileOffer

    var body: some View {
        HStack(spacing: DroppySpacing.sm) {
            FileName(symbol: "arrow.down.doc", name: offer.name,
                     detail: ByteCountFormatter.string(fromByteCount: offer.size, countStyle: .file))
            Button { droplet.respond(to: offer, accept: false) } label: { Image(systemName: "xmark") }
                .buttonStyle(DroppyWashCircleButtonStyle(diameter: DroppyWashSize.row))
                .help("Decline")
                .accessibilityLabel("Decline \(offer.name)")
            Button("Accept") { droplet.respond(to: offer, accept: true) }
                .buttonStyle(DroppyWashPillButtonStyle(height: DroppyWashSize.row, tone: .accent(AdaptiveColors.selectionBlueAuto)))
                .accessibilityLabel("Accept \(offer.name)")
        }
        .padding(.horizontal, DroppySpacing.xs)
        .frame(height: FileRows.rowHeight)
    }
}

private struct TransferRow: View {
    @ObservedObject var droplet: GossipDroplet
    let transfer: FileTransfer

    var body: some View {
        if let path = transfer.path, transfer.state == "done" {
            // A received file: drag it out, or click to see it in Finder.
            Button { droplet.reveal(transfer) } label: { row }
                .buttonStyle(.plain)
                .help("Show in Finder, or drag it out")
                .draggable(URL(fileURLWithPath: path))
        } else {
            row
        }
    }

    private var row: some View {
        HStack(spacing: DroppySpacing.sm) {
            FileName(symbol: transfer.outgoing ? "arrow.up.doc" : "arrow.down.doc", name: transfer.name, detail: transfer.status)
            if !transfer.isFinished {
                Button { droplet.cancel(transfer) } label: { Image(systemName: "xmark") }
                    .buttonStyle(DroppyWashCircleButtonStyle(diameter: DroppyWashSize.row))
                    .help("Cancel")
                    .accessibilityLabel("Cancel \(transfer.name)")
            }
        }
        .padding(.horizontal, DroppySpacing.xs)
        .frame(height: FileRows.rowHeight)
        .overlay(alignment: .bottom) {
            if !transfer.isFinished, transfer.state != "waiting" {
                ProgressView(value: transfer.fraction)
                    .progressViewStyle(.linear)
                    .tint(AdaptiveColors.selectionBlueAuto)
                    .controlSize(.mini)
                    .padding(.horizontal, DroppySpacing.xs)
            }
        }
        .contentShape(Rectangle())
        .hoverHighlight()
    }
}

private struct FileName: View {
    let symbol: String
    let name: String
    let detail: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13))
            .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
            .frame(width: 20)
        Text(name)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
            .lineLimit(1)
            .truncationMode(.middle)
        Spacer(minLength: 0)
        Text(detail)
            .font(.system(size: 11))
            .monospacedDigit()
            .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
            .lineLimit(1)
    }
}

/// Over the widget while something is dragged onto it: where it goes.
struct DropHint: View {
    let phoneName: String

    var body: some View {
        Label("Send to \(phoneName)", systemImage: "arrow.up.doc")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
            .padding(.horizontal, DroppySpacing.md)
            .padding(.vertical, DroppySpacing.sm)
            .background(AdaptiveColors.notchSurfaceCardFill, in: Capsule())
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
    }
}
