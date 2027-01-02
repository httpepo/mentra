import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ClipboardPage: View {
    private static let rowsThatFit = 4

    let service: ClipboardService
    let close: () -> Void
    @State private var answer: ClipAnswer?

    var body: some View {
        let clips = answer?.clips ?? service.history.clips
        VStack(spacing: 3) {
            TimelineView(.everyMinute) { timeline in
                if clips.count > Self.rowsThatFit {
                    scrollingRows(clips, now: timeline.date)
                } else {
                    VStack(spacing: 3) { rows(clips, now: timeline.date) }
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            ClipboardFooter(service: service)
        }
        .animation(.smooth(duration: 0.25), value: clips.map(\.id))
        .task(id: answer) {
            guard let outcome = answer?.outcome,
                  (try? await Task.sleep(for: .seconds(outcome == .copied ? 0.6 : 1.5))) != nil else { return }
            if outcome == .copied { finish() } else { answer = nil }
        }
    }

    private func rows(_ clips: [Clip], now: Date) -> some View {
        ForEach(clips) { clip in
            ClipRow(clip: clip, now: now, outcome: answer?.id == clip.id ? answer?.outcome : nil, service: service,
                    paste: { use(clip, service.paste) }, copy: { use(clip, service.copy) })
                .transition(.opacity)
        }
    }

    private func scrollingRows(_ clips: [Clip], now: Date) -> some View {
        let gap: CGFloat = 5, peek: CGFloat = 8
        return ScrollView(.vertical) { LazyVStack(spacing: 3) { rows(clips, now: now) }.scrollTargetLayout() }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.never)
            .contentMargins(.top, gap, for: .scrollContent)
            .contentMargins(.bottom, peek, for: .scrollContent)
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: gap)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: peek)
                }
            }
            .padding(.top, -gap)
    }

    private func use(_ clip: Clip, _ act: @escaping (Clip.ID) async -> PasteOutcome) {
        guard answer == nil else { return }
        answer = ClipAnswer(id: clip.id, clips: service.history.clips)
        Task {
            let outcome = await act(clip.id)
            if outcome == .pasted { finish() } else { answer?.outcome = outcome }
        }
    }

    private func finish() {
        close()
        Task {
            try? await Task.sleep(for: .seconds(0.4))
            answer = nil
        }
    }
}

private struct ClipAnswer: Equatable {
    let id: Clip.ID
    let clips: [Clip]
    var outcome: PasteOutcome?
}

private struct ClipRow: View {
    let clip: Clip
    let now: Date
    let outcome: PasteOutcome?
    let service: ClipboardService
    let paste: () -> Void
    let copy: () -> Void
    @State private var isHovering = false

    var body: some View {
        let row = HStack(spacing: 8) {
            ClipMark(clip: clip)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: clip.title)
                    .font(.system(size: 12, weight: .semibold))
                if let detail = clip.kind.detail { quiet(detail) }
            }
            Spacer(minLength: 0)
            trailing
        }
        .foregroundStyle(.white)
        .lineLimit(1)
        .padding(.leading, 6)
        .padding(.trailing, 7)
        .frame(height: 26)
        .background(.white.opacity(isHovering ? 0.13 : 0.055), in: .rect(cornerRadius: 9, style: .continuous))
        .contentShape(.rect)
        .onTapGesture(perform: paste)
        .onHover { isHovering = $0 }
        .contextMenu { menu }
        .help(clip.title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([clip.title, clip.kind.detail].compactMap(\.self).joined(separator: ", "))
        .accessibilityValue(isPinned ? "Pinned" : clip.copiedAt.formatted(.relative(presentation: .named)))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, paste)
        .accessibilityAction(named: pinTitle, togglePin)
        .accessibilityAction(named: "Remove", remove)

        if clip.kind.canBeDragged { row.onDrag { service.dragProvider(for: clip) } } else { row }
    }

    @ViewBuilder private var trailing: some View {
        if let outcome {
            HStack(spacing: 4) {
                Image(systemName: outcome == .copied ? "checkmark" : "xmark")
                Text(outcome.label)
            }
            .font(.system(size: 10.5, weight: .semibold))
            .fixedSize()
        } else if isHovering {
            HStack(spacing: 5) {
                CircleButton(symbol: isPinned ? "pin.slash" : "pin", title: pinTitle, action: togglePin)
                CircleButton(symbol: "xmark", title: "Remove", action: remove)
            }
        } else if isPinned {
            Image(systemName: "pin.fill")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
        } else {
            quiet(clip.copiedAt.age(at: now)).monospacedDigit()
        }
    }

    @ViewBuilder private var menu: some View {
        if service.canPaste { Button("Paste", action: paste) }
        Button("Copy", action: copy)
        Button(pinTitle, action: togglePin)
        switch clip.kind {
        case .link(let url): Button("Open Link") { NSWorkspace.shared.open(url) }
        case .files(let files): Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(files) }
        case .text, .image: EmptyView()
        }
        Divider()
        Button("Remove", action: remove)
    }

    private func quiet(_ text: String) -> Text {
        Text(verbatim: text)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(.white.opacity(0.55))
    }

    private var isPinned: Bool { service.history.pinned.contains { $0.id == clip.id } }
    private var pinTitle: String { isPinned ? "Unpin" : "Pin" }

    private func togglePin() { service.setPinned(!isPinned, clip.id) }
    private func remove() { service.remove(clip.id) }
}

private struct ClipMark: View {
    let clip: Clip

    var body: some View {
        if let thumbnail = clip.thumbnail.flatMap(NSImage.init(data:)) {
            Image(nsImage: thumbnail)
                .resizable()
                .scaledToFill()
                .frame(width: 30, height: 18)
                .clipShape(.rect(cornerRadius: 3.5, style: .continuous))
        } else if let icon {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 18, height: 18)
        } else {
            Image(systemName: "doc.on.clipboard")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 18, height: 18)
        }
    }

    private var icon: NSImage? {
        if case .files(let files) = clip.kind { return files[0].typeIcon }
        return clip.source.flatMap(SourceIcons.icon)
    }
}

@MainActor
private enum SourceIcons {
    private static var known: [String: NSImage] = [:]

    static func icon(of app: String) -> NSImage? {
        if let icon = known[app] { return icon }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.resolvingSymlinksInPath().path)
        known[app] = icon
        return icon
    }
}

private struct ClipboardFooter: View {
    let service: ClipboardService
    @State private var isAsking = false

    var body: some View {
        let recent = service.history.recent.count
        HStack(spacing: 8) {
            Text("^[\(service.history.clips.count) copy](inflect: true)")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
            Spacer(minLength: 0)
            if recent > 0 {
                Button {
                    if isAsking { service.clearRecent() }
                    isAsking.toggle()
                } label: {
                    if isAsking { Text("Clear ^[\(recent) Copy](inflect: true)") } else { Text("Clear") }
                }
                .buttonStyle(ShelfButtonStyle())
            }
        }
        .frame(height: 22)
        .task(id: isAsking) {
            if isAsking, (try? await Task.sleep(for: .seconds(3))) != nil { isAsking = false }
        }
    }
}

private extension PasteOutcome {
    var label: String {
        switch self {
        case .pasted, .copied: "Copied"
        case .gone: "No Longer Available"
        case .busy: "Clipboard Busy"
        }
    }
}

private extension Clip.Kind {
    var canBeDragged: Bool {
        if case .files(let files) = self { files.count == 1 } else { true }
    }

    var detail: String? {
        switch self {
        case .text(let lines): lines > 1 ? "\(lines.formatted()) lines" : nil
        case .link: nil
        case .image(let width, let height): "\(width) × \(height)"
        case .files(let files): files.count > 1 ? "and \((files.count - 1).formatted()) more" : nil
        }
    }
}

private extension URL {
    var typeIcon: NSImage {
        let type = UTType(filenameExtension: pathExtension, conformingTo: hasDirectoryPath ? .directory : .data)
        return NSWorkspace.shared.icon(for: type.flatMap { $0.isDynamic ? nil : $0 } ?? (hasDirectoryPath ? .folder : .data))
    }
}

private extension Date {
    func age(at now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(self) / 60)
        return switch minutes {
        case ..<1: "now"
        case ..<60: "\(minutes)m"
        case ..<(24 * 60): "\(minutes / 60)h"
        case ..<(7 * 24 * 60): formatted(.dateTime.weekday(.abbreviated))
        default: formatted(.dateTime.month(.abbreviated).day())
        }
    }
}
