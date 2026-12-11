import AppKit
import DroppyKit
import SwiftUI

/// Files on their way to or from the phone, on the Home page: an offer to answer, a transfer in progress, a received file
/// to drag anywhere (Droppy's shelf included) or to show in Finder. At most two rows, offers first.
struct FileRows: View {
    @ObservedObject var droplet: GossipDroplet

    let limit: Int
    static let rowHeight: CGFloat = 36

    var body: some View {
        let offers = droplet.fileOffers.prefix(limit)
        VStack(alignment: .leading, spacing: DroppySpacing.xs) {
            ForEach(offers) { offer in OfferRow(droplet: droplet, offer: offer) }
            ForEach(droplet.transfers.prefix(limit - offers.count)) { transfer in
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
            FileName(symbol: "arrow.down.doc", name: droplet.privatePreviews ? "Incoming file" : offer.name,
                     detail: ByteCountFormatter.string(fromByteCount: offer.size, countStyle: .file))
            Button { droplet.respond(to: offer, accept: false) } label: { Image(systemName: "xmark") }
                .buttonStyle(DroppyWashCircleButtonStyle(diameter: DroppyWashSize.row))
                .help("Decline")
                .accessibilityLabel(droplet.privatePreviews ? "Decline file" : "Decline \(offer.name)")
            Button("Accept") { droplet.respond(to: offer, accept: true) }
                .buttonStyle(DroppyWashPillButtonStyle(height: DroppyWashSize.row, tone: .accent(AdaptiveColors.selectionBlueAuto)))
                .accessibilityLabel(droplet.privatePreviews ? "Accept file" : "Accept \(offer.name)")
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
            FileName(symbol: transfer.outgoing ? "arrow.up.doc" : "arrow.down.doc",
                     name: droplet.privatePreviews ? "File transfer" : transfer.name, detail: transfer.status)
            if !transfer.isFinished {
                Button { droplet.cancel(transfer) } label: { Image(systemName: "xmark") }
                    .buttonStyle(DroppyWashCircleButtonStyle(diameter: DroppyWashSize.row))
                    .help("Cancel")
                    .accessibilityLabel(droplet.privatePreviews ? "Cancel transfer" : "Cancel \(transfer.name)")
            } else if transfer.outgoing, transfer.state != "done", droplet.bridgeVersion >= 2 {
                Button { droplet.retry(transfer) } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(DroppyWashCircleButtonStyle(diameter: DroppyWashSize.row))
                    .disabled(!droplet.canRetry(transfer))
                    .help("Retry transfer")
                    .accessibilityLabel("Retry transfer")
            }
        }
        .padding(.horizontal, DroppySpacing.xs)
        .padding(.bottom, transfer.isFinished ? 0 : DroppySpacing.xs)
        .frame(height: FileRows.rowHeight)
        .overlay(alignment: .bottom) {
            if !transfer.isFinished, transfer.state != "waiting" {
                GeometryReader { proxy in
                    Capsule().fill(AdaptiveColors.notchSurfaceCardFill)
                    Capsule().fill(AdaptiveColors.selectionBlueAuto)
                        .frame(width: proxy.size.width * transfer.fraction)
                }
                .frame(height: 2)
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
        VStack(alignment: .leading, spacing: 0) {
            Text(name)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                .truncationMode(.middle)
            Text(detail)
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(name)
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
