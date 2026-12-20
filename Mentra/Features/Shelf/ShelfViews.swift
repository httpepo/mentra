import AppKit
import QuickLookThumbnailing
import SwiftUI

struct ShelfPage: View {
    let service: ShelfService

    var body: some View {
        VStack(spacing: 8) {
            // A plain grid while the files fit, and a scrolling one once they overflow. ScrollView is AppKit-backed
            // and blank in ImageRenderer snapshots, so the plain grid keeps a short shelf visible in them.
            ViewThatFits(in: .vertical) {
                grid
                ScrollView(.vertical) { grid }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            HStack(spacing: 8) {
                Text("^[\(service.items.count) file](inflect: true)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                Spacer(minLength: 0)
                Button { service.airDrop(service.items.map(\.url)) } label: {
                    Label("AirDrop", systemImage: DropZone.airDrop.symbolName)
                }
                Button("Clear") { service.removeAll() }
            }
            .buttonStyle(ShelfButtonStyle())
            .labelStyle(.titleAndIcon)
        }
        .onAppear { service.refresh() }
    }

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 4)], spacing: 4) {
            ForEach(service.items) { ShelfTile(item: $0, service: service) }
        }
    }
}

private struct ShelfTile: View {
    let item: ShelfItem
    let service: ShelfService
    @Environment(\.displayScale) private var displayScale
    @State private var thumbnail: NSImage?
    @State private var isHovering = false

    private static let iconSide: CGFloat = 44

    var body: some View {
        let name = FileManager.default.displayName(atPath: item.url.path)
        VStack(spacing: 4) {
            Image(nsImage: thumbnail ?? NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable()
                .scaledToFit()
                .frame(width: Self.iconSide, height: Self.iconSide)
            Text(name)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, minHeight: 26, alignment: .top)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
        .background(.white.opacity(isHovering ? 0.08 : 0), in: .rect(cornerRadius: 10))
        .overlay(alignment: .topTrailing) {
            if isHovering {
                Button { service.remove(item) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.black, .white.opacity(0.85))
                }
                .buttonStyle(.plain)
                .padding(2)
                .help("Remove from Shelf")
            }
        }
        .contentShape(.rect)
        .onTapGesture { NSWorkspace.shared.open(item.url) }
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
        .onHover { isHovering = $0 }
        .help(name)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(item.url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button("AirDrop") { service.airDrop([item.url]) }
            Divider()
            Button("Remove from Shelf") { service.remove(item) }
        }
        .task(id: item.url) { thumbnail = await Self.thumbnail(of: item.url, scale: displayScale) }
    }

    private static func thumbnail(of url: URL, scale: CGFloat) async -> NSImage? {
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: iconSide, height: iconSide),
                                                   scale: scale, representationTypes: .thumbnail)
        request.iconMode = true
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
    }
}

private struct ShelfButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(.white.opacity(configuration.isPressed ? 0.22 : 0.12), in: .capsule)
            .contentShape(.capsule)
    }
}
