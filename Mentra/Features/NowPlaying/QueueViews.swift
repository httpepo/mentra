import Combine
import SwiftUI

struct QueuePanel: View {
    let upNext: UpNext?
    let track: Track
    let tint: Color
    let perform: (QueueCommand) -> Void

    var body: some View {
        if let upNext, !upNext.items.isEmpty {
            QueueList(upNext: upNext, tint: tint, perform: perform)
        } else {
            let notice = notice
            VStack(spacing: 3) {
                Text(notice.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.65))
                Text(notice.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.4))
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var notice: (title: String, detail: String) {
        let app = track.bundleID
            .flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            .map { FileManager.default.displayName(atPath: $0.path) }
        if upNext != nil {
            return ("The Queue Is Empty", "Songs you queue in \(app ?? "the app") show up here.")
        }
        return ("No Queue", "\(app ?? "This app") doesn't share its queue.")
    }
}

private struct QueueList: View {
    let upNext: UpNext
    let tint: Color
    let perform: (QueueCommand) -> Void

    @State private var scroll: CGFloat = 0
    @State private var selection: QueueItemID?
    @State private var hover: CGPoint?
    @State private var press: Press?
    @GestureState private var isPressing = false
    @State private var lastClick: (id: QueueItemID, time: Date)?

    private static let carryDistance: CGFloat = 4

    var body: some View {
        let layout = QueueLayout(count: upNext.items.count, scroll: scroll)
        let carried = isPressing ? carried(by: press, in: layout) : nil
        let songs = arrangement(carried)
        let hovered = carried == nil ? hover.flatMap { layout.row(at: $0.y) }.map { songs[$0].id } : nil
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                ForEach(Array(songs.enumerated()), id: \.element.id) { index, item in
                    let isCarried = item.id == carried?.id
                    let top = if let carried, isCarried { carried.top + layout.offset } else { layout.top(ofRow: index) }
                    QueueRow(item: item, tint: tint, isSelected: item.id == selection, isHovered: item.id == hovered,
                             isCarried: isCarried, showsRemove: canRemove && item.id == hovered)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { perform(.play(item.id)) }
                        .allowsHitTesting(false)
                        .overlay(alignment: .top) {
                            if let span = layout.visibleSpan(ofRowAt: top) {
                                Color.clear
                                    .frame(height: span.upperBound - span.lowerBound)
                                    .contentShape(Rectangle())
                                    .contextMenu { menu(for: item, isNext: index == 0) }
                                    .offset(y: span.lowerBound)
                            }
                        }
                        .offset(y: top)
                        .zIndex(isCarried ? 1 : 0)
                        .animation(isCarried ? nil : .snappy(duration: 0.25), value: top)
                        .transition(.opacity)
                }
            }
            .offset(y: -layout.offset)
            .frame(height: layout.viewportHeight, alignment: .top)
            .mask { edgeFades(layout) }
            .contentShape(Rectangle())
            .gesture(pressGesture(layout: layout, songs: songs, hovered: hovered, width: proxy.size.width))
            .onContinuousHover { phase in
                switch phase {
                case .active(let location): hover = location
                case .ended: hover = nil
                }
            }
            .onReceive(ScrollWheel.travel) { travel in
                if hover != nil { scroll = layout.offset - travel }
            }
        }
        .frame(height: layout.viewportHeight)
        .background {
            TimelineView(.animation(paused: carried == nil)) { timeline in
                Color.clear.onChange(of: timeline.date) { before, now in
                    scrollTowardHeldEdge(layout, for: now.timeIntervalSince(before))
                }
            }
        }
        .help(hint)
        .animation(.snappy(duration: 0.25), value: upNext.items.map(\.id))
        .onChange(of: carried?.landing) { before, now in
            if before != nil, now != nil, Prefs.get(Prefs.haptics) {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
        }
    }

    private var canRemove: Bool { upNext.abilities.contains(.remove) }

    private var hint: String {
        switch (upNext.abilities.contains(.play), upNext.abilities.contains(.reorder)) {
        case (true, true): "Double-click a song to play it, or drag it to move it"
        case (true, false): "Double-click a song to play it"
        case (false, true): "Drag a song to move it"
        case (false, false): ""
        }
    }

    private func carried(by press: Press?, in layout: QueueLayout) -> CarriedRow? {
        guard let press, let pointer = press.carriedTo, upNext.items.contains(where: { $0.id == press.id }) else { return nil }
        let top = min(max(pointer - press.grip, 0), layout.viewportHeight - QueueLayout.rowHeight)
        let landing = Int(((top + layout.offset) / QueueLayout.rowHeight).rounded())
        return CarriedRow(id: press.id, top: top, landing: min(max(landing, 0), layout.count - 1))
    }

    private func arrangement(_ carried: CarriedRow?) -> [QueueItem] {
        guard let carried, let from = upNext.items.firstIndex(where: { $0.id == carried.id }) else { return upNext.items }
        var songs = upNext.items
        songs.insert(songs.remove(at: from), at: carried.landing)
        return songs
    }

    private func edgeFades(_ layout: QueueLayout) -> some View {
        let above = min(layout.offset / QueueLayout.fade, 1)
        let below = min((layout.maxOffset - layout.offset) / QueueLayout.fade, 1)
        return VStack(spacing: 0) {
            LinearGradient(colors: [.black.opacity(1 - above), .black], startPoint: .top, endPoint: .bottom)
                .frame(height: QueueLayout.fade)
            Color.black
            LinearGradient(colors: [.black, .black.opacity(1 - below)], startPoint: .top, endPoint: .bottom)
                .frame(height: QueueLayout.fade)
        }
    }

    @ViewBuilder private func menu(for item: QueueItem, isNext: Bool) -> some View {
        let abilities = upNext.abilities
        if abilities.contains(.play) {
            Button("Play Now") { perform(.play(item.id)) }
        }
        if abilities.contains(.reorder), !isNext {
            Button("Play Next") { perform(.move(item.id, after: nil)) }
        }
        if abilities.contains(.remove) {
            if abilities.contains(.play) || (abilities.contains(.reorder) && !isNext) { Divider() }
            Button("Remove from Queue") { perform(.remove(item.id)) }
        }
    }

    private func pressGesture(layout: QueueLayout, songs: [QueueItem], hovered: QueueItemID?, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isPressing) { _, isPressing, _ in isPressing = true }
            .onChanged { value in
                hover = layout.row(at: value.location.y) != nil && (0...width).contains(value.location.x) ? value.location : nil
                if press?.start != value.startLocation {
                    press = nil
                    guard let row = layout.row(at: value.startLocation.y) else { return }
                    let song = songs[row]
                    let isOnRemove = canRemove && song.id == hovered && value.startLocation.x >= width - QueueRow.removeWidth
                    press = Press(start: value.startLocation, id: song.id, isOnRemove: isOnRemove,
                                  grip: value.startLocation.y - layout.top(ofRow: row) + layout.offset)
                    if !isOnRemove { selection = song.id }
                }
                guard let current = press, !current.isOnRemove, upNext.abilities.contains(.reorder),
                      current.carriedTo != nil || abs(value.translation.height) >= Self.carryDistance else { return }
                press?.carriedTo = value.location.y
                lastClick = nil
            }
            .onEnded { value in
                guard var ended = press, ended.start == value.startLocation else { return }
                press = nil
                if ended.carriedTo != nil {
                    ended.carriedTo = value.location.y
                    drop(ended, in: layout)
                } else if hypot(value.translation.width, value.translation.height) < Self.carryDistance {
                    click(ended)
                }
            }
    }

    private func click(_ press: Press) {
        if press.isOnRemove {
            lastClick = nil
            perform(.remove(press.id))
        } else if let lastClick, lastClick.id == press.id,
                  Date().timeIntervalSince(lastClick.time) <= NSEvent.doubleClickInterval {
            self.lastClick = nil
            perform(.play(press.id))
        } else {
            lastClick = (press.id, Date())
        }
    }

    private func drop(_ press: Press, in layout: QueueLayout) {
        guard let carried = carried(by: press, in: layout),
              carried.landing != upNext.items.firstIndex(where: { $0.id == carried.id }) else { return }
        if let command = upNext.move(carried.id, to: carried.landing) { perform(command) }
    }

    private func scrollTowardHeldEdge(_ layout: QueueLayout, for seconds: TimeInterval) {
        guard isPressing, let pointer = press?.carriedTo else { return }
        let reach = QueueLayout.rowHeight / 2
        let past = pointer < reach ? pointer - reach : max(pointer - (layout.viewportHeight - reach), 0)
        guard past != 0 else { return }
        let speed = 60 + 6 * min(abs(past), 40)
        scroll = layout.offset + (past < 0 ? -speed : speed) * min(seconds, 0.1)
    }
}

private struct QueueLayout {
    static let rowHeight: CGFloat = 26
    static let fade: CGFloat = 12
    static let tallestViewport: CGFloat = 4 * rowHeight + fade

    let count: Int
    let offset: CGFloat

    init(count: Int, scroll: CGFloat) {
        self.count = count
        offset = min(max(scroll, 0), max(CGFloat(count) * Self.rowHeight - Self.tallestViewport, 0))
    }

    var viewportHeight: CGFloat { min(CGFloat(count) * Self.rowHeight, Self.tallestViewport) }
    var maxOffset: CGFloat { CGFloat(count) * Self.rowHeight - viewportHeight }

    func top(ofRow index: Int) -> CGFloat { CGFloat(index) * Self.rowHeight }

    func row(at y: CGFloat) -> Int? {
        guard y >= 0, y < viewportHeight else { return nil }
        let row = Int((y + offset) / Self.rowHeight)
        return row < count ? row : nil
    }

    func visibleSpan(ofRowAt top: CGFloat) -> ClosedRange<CGFloat>? {
        let from = max(offset - top, 0)
        let to = min(offset + viewportHeight - top, Self.rowHeight)
        return from < to ? from...to : nil
    }
}

private struct Press {
    let start: CGPoint
    let id: QueueItemID
    let isOnRemove: Bool
    let grip: CGFloat
    var carriedTo: CGFloat?
}

private struct CarriedRow {
    let id: QueueItemID
    let top: CGFloat
    let landing: Int
}

private struct QueueRow: View {
    let item: QueueItem
    let tint: Color
    let isSelected: Bool
    let isHovered: Bool
    let isCarried: Bool
    let showsRemove: Bool

    static let removeWidth: CGFloat = 30
    private static let trailingWidth: CGFloat = 44

    var body: some View {
        HStack(spacing: 8) {
            ArtworkView(artwork: item.artwork, side: 20, cornerRadius: 4)
            HStack(spacing: 6) {
                Text(item.title)
                    .font(.system(size: 12, weight: .semibold))
                    .layoutPriority(1)
                if !item.artist.isEmpty {
                    Text(item.artist)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                        .frame(minWidth: 48, alignment: .leading)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            Group {
                if showsRemove {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.black, .white.opacity(0.85))
                        .accessibilityLabel("Remove from Queue")
                } else if let duration = item.duration {
                    Text(duration.clock)
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .frame(width: Self.trailingWidth, alignment: .trailing)
        }
        .padding(.leading, 6)
        .padding(.trailing, 8)
        .frame(height: QueueLayout.rowHeight - 2)
        .background(fill, in: .rect(cornerRadius: 7))
        .frame(height: QueueLayout.rowHeight)
        .shadow(color: .black.opacity(isCarried ? 0.6 : 0), radius: 6, y: 2)
        .animation(.snappy(duration: 0.15), value: isCarried)
    }

    private var fill: Color {
        if isCarried { return Color(white: 0.24) }
        if isSelected { return tint.opacity(0.24) }
        return .white.opacity(isHovered ? 0.08 : 0)
    }
}

private enum ScrollWheel {
    static let travel: AnyPublisher<CGFloat, Never> = {
        let travel = PassthroughSubject<CGFloat, Never>()
        NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            travel.send(event.hasPreciseScrollingDeltas ? event.scrollingDeltaY
                                                        : event.scrollingDeltaY * QueueLayout.rowHeight)
            return event
        }
        return travel.eraseToAnyPublisher()
    }()
}
