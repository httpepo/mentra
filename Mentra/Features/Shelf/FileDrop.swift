import SwiftUI

enum DropZone: String, CaseIterable, Identifiable {
    case shelf, airDrop
    var id: Self { self }

    var title: String {
        switch self {
        case .shelf: "Shelf"
        case .airDrop: "AirDrop"
        }
    }

    var subtitle: String {
        switch self {
        case .shelf: "Keep files here"
        case .airDrop: "Send to a nearby device"
        }
    }

    /// SF Symbols has no AirDrop symbol, so AirDrop shows radio waves.
    var symbolName: String {
        switch self {
        case .shelf: "tray.and.arrow.down.fill"
        case .airDrop: "dot.radiowaves.up.forward"
        }
    }

    static func at(x: CGFloat, width: CGFloat) -> DropZone {
        x < width / 2 ? .shelf : .airDrop
    }
}

struct FileDropView: View {
    let zone: DropZone
    let metrics: NotchMetrics

    var body: some View {
        VStack(spacing: 0) {
            Color.clear
                .frame(height: metrics.notch.height)
            HStack(spacing: 12) {
                ForEach(DropZone.allCases) { card in
                    DropZoneCard(zone: card, isTargeted: card == zone)
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 8)
            .padding(.bottom, 18)
        }
    }
}

private struct DropZoneCard: View {
    let zone: DropZone
    let isTargeted: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        VStack(spacing: 3) {
            Image(systemName: zone.symbolName)
                .font(.system(size: 22, weight: .medium))
                .frame(height: 32)
            Text(zone.title)
                .font(.system(size: 13, weight: .semibold))
            Text(zone.subtitle)
                .font(.system(size: 11))
                .opacity(0.6)
        }
        .foregroundStyle(.white.opacity(isTargeted ? 1 : 0.6))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white.opacity(isTargeted ? 0.12 : 0), in: shape)
        .overlay(shape.strokeBorder(.white.opacity(isTargeted ? 0.6 : 0.25),
                                    style: StrokeStyle(lineWidth: 1.5, dash: isTargeted ? [] : [5, 4])))
        .animation(.smooth(duration: 0.2), value: isTargeted)
    }
}
