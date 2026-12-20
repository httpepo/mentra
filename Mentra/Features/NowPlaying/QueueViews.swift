import Combine
import SwiftUI

/// The playing app's queue, in the place where the Now Playing page otherwise shows the song's name and progress.
struct QueuePanel: View {
    /// Nil when the app shares no queue.
    let upNext: UpNext?
    /// The song that plays, whose app the queue belongs to.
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
                if track.bundleID == ScriptablePlayer.spotify.rawValue, upNext == nil {
                    Button { SettingsWindowController.shared.show(pane: .music) } label: {
                        Text("Open Settings")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(.white.opacity(0.14), in: .capsule)
                    }
                    .buttonStyle(PressableStyle())
                    .padding(.top, 6)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Why there are no songs to list.
    private var notice: (title: String, detail: String) {
        let app = track.bundleID
            .flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            .map { FileManager.default.displayName(atPath: $0.path) }
        if upNext != nil {
            return ("The Queue Is Empty", "Songs you queue in \(app ?? "the app") show up here.")
        }
        if track.bundleID == ScriptablePlayer.spotify.rawValue {
            return ("Spotify Isn't Connected", "Connect it in Settings › Music to see its queue.")
        }
        return ("No Queue", "\(app ?? "This app") doesn't share its queue.")
    }
}

/// The songs of the queue, one row each. A click selects a song and a second click on it plays it, a drag moves
/// it, and the button a row shows under the pointer removes it, each as far as the app allows.
///
/// The list scrolls its rows under a clip and reads the pointer itself, where a ScrollView and drag and drop
/// would be the usual way. A ScrollView is an AppKit view, which ImageRenderer leaves blank, so a Debug snapshot
/// would show no songs. AppKit's drag and drop belongs to the files dropped on the island (see IslandHostingView).
private struct QueueList: View {
    let upNext: UpNext
    let tint: Color
    let perform: (QueueCommand) -> Void

    /// How far the rows are scrolled, before `QueueLayout` keeps it within the songs there are.
    @State private var scroll: CGFloat = 0
    @State private var selection: QueueItemID?
    /// Where the pointer is in the viewport, while it is over the list.
    @State private var hover: CGPoint?
    @State private var press: Press?
    /// True from button down to button up, also when a press ends without its release reaching `press`.
    @GestureState private var isPressing = false
    /// The last click that selected a song, which a second click on the same song turns into a double click.
    @State private var lastClick: (id: QueueItemID, time: Date)?

    /// How far the pointer moves before a press carries its row along.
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
                            // Only the part of the row inside the viewport takes a right click. A clipped view
                            // is still hit, so a row scrolled out would take clicks meant for what is around the list.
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
            // A tick for each place a carried row passes, as the island gives for a page flip.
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

    /// The row that `press` carries along, if it has moved far enough to lift one that is still in the queue.
    private func carried(by press: Press?, in layout: QueueLayout) -> CarriedRow? {
        guard let press, let pointer = press.carriedTo, upNext.items.contains(where: { $0.id == press.id }) else { return nil }
        let top = min(max(pointer - press.grip, 0), layout.viewportHeight - QueueLayout.rowHeight)
        let landing = Int(((top + layout.offset) / QueueLayout.rowHeight).rounded())
        return CarriedRow(id: press.id, top: top, landing: min(max(landing, 0), layout.count - 1))
    }

    /// The songs in the order the rows show them: the queue's own, with a carried song where it would land.
    private func arrangement(_ carried: CarriedRow?) -> [QueueItem] {
        guard let carried, let from = upNext.items.firstIndex(where: { $0.id == carried.id }) else { return upNext.items }
        var songs = upNext.items
        songs.insert(songs.remove(at: from), at: carried.landing)
        return songs
    }

    /// The viewport's mask, which clips the rows to it: opaque, fading to clear along an edge that hides more rows.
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

    // MARK: Pointer

    /// One gesture reads the whole press, so a click, a double click and a drag cannot disagree about which
    /// song they are for, and a click here never reaches the island's own tap, which would close it.
    private func pressGesture(layout: QueueLayout, songs: [QueueItem], hovered: QueueItemID?, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isPressing) { _, isPressing, _ in isPressing = true }
            .onChanged { value in
                // The pointer reports no hover while the button is down, so the press keeps `hover` current.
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

    /// A click on a song's remove button removes it. Any other click on a song is remembered, and a second one
    /// on the same song within the system's double-click time plays it.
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

    /// Scrolls toward the edge of the viewport that the pointer holds a carried row against: 60 points a second
    /// from half a row before the edge, rising to 300 points a second 40 points further on.
    private func scrollTowardHeldEdge(_ layout: QueueLayout, for seconds: TimeInterval) {
        guard isPressing, let pointer = press?.carriedTo else { return }
        let reach = QueueLayout.rowHeight / 2
        let past = pointer < reach ? pointer - reach : max(pointer - (layout.viewportHeight - reach), 0)
        guard past != 0 else { return }
        let speed = 60 + 6 * min(abs(past), 40)
        scroll = layout.offset + (past < 0 ? -speed : speed) * min(seconds, 0.1)
    }
}

/// Where the queue's rows are: `count` rows of one height behind a viewport a few rows tall, scrolled down by
/// `offset`.
private struct QueueLayout {
    static let rowHeight: CGFloat = 26
    /// The height over which the rows fade out along an edge that hides more of them.
    static let fade: CGFloat = 12
    /// The viewport of a long queue: four rows and the faded edge of a fifth, which shows that there are more.
    static let tallestViewport: CGFloat = 4 * rowHeight + fade

    let count: Int
    /// How far the rows are scrolled, kept within the rows there are.
    let offset: CGFloat

    init(count: Int, scroll: CGFloat) {
        self.count = count
        offset = min(max(scroll, 0), max(CGFloat(count) * Self.rowHeight - Self.tallestViewport, 0))
    }

    var viewportHeight: CGFloat { min(CGFloat(count) * Self.rowHeight, Self.tallestViewport) }
    var maxOffset: CGFloat { CGFloat(count) * Self.rowHeight - viewportHeight }

    /// The top edge of row `index`, below the top of all the rows.
    func top(ofRow index: Int) -> CGFloat { CGFloat(index) * Self.rowHeight }

    /// The row `y` points below the viewport's top, or nil when no row is there.
    func row(at y: CGFloat) -> Int? {
        guard y >= 0, y < viewportHeight else { return nil }
        let row = Int((y + offset) / Self.rowHeight)
        return row < count ? row : nil
    }

    /// The part of a row the viewport shows, as distances below the row's own top edge, for a row whose top edge
    /// is `top` points below the top of all the rows. Nil when the row is scrolled out of the viewport.
    func visibleSpan(ofRowAt top: CGFloat) -> ClosedRange<CGFloat>? {
        let from = max(offset - top, 0)
        let to = min(offset + viewportHeight - top, Self.rowHeight)
        return from < to ? from...to : nil
    }
}

/// One press of the mouse button on the list, from down to up.
private struct Press {
    /// Where the button went down, which tells this press from the one before it.
    let start: CGPoint
    /// The song under the pointer then.
    let id: QueueItemID
    /// True when the button went down on that song's remove button.
    let isOnRemove: Bool
    /// How far below the row's top edge the pointer took hold of it.
    let grip: CGFloat
    /// How far below the viewport's top the pointer is, once it has moved far enough to carry the row along.
    var carriedTo: CGFloat?
}

/// A song on its way to a new place in the queue.
private struct CarriedRow {
    let id: QueueItemID
    /// The row's top edge below the viewport's top, as it follows the pointer.
    let top: CGFloat
    /// The place in the queue the song takes if it is dropped now.
    let landing: Int
}

private struct QueueRow: View {
    let item: QueueItem
    let tint: Color
    let isSelected: Bool
    let isHovered: Bool
    let isCarried: Bool
    /// Shows the remove button where the duration is.
    let showsRemove: Bool

    /// How much of a row's trailing end is its remove button, for a click.
    static let removeWidth: CGFloat = 30
    /// One width for the duration and for the remove button, so the names do not shift when one replaces the other.
    private static let trailingWidth: CGFloat = 44

    var body: some View {
        HStack(spacing: 8) {
            ArtworkView(artwork: item.artwork, side: 20, cornerRadius: 4)
            HStack(spacing: 6) {
                Text(item.title)
                    .font(.system(size: 12, weight: .semibold))
                    .layoutPriority(1)
                if !item.artist.isEmpty {
                    // A long title leaves the artist room for a few letters, not for a sliver of one.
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

    /// A carried row is opaque, so the rows it passes over do not show through it.
    private var fill: Color {
        if isCarried { return Color(white: 0.24) }
        if isSelected { return tint.opacity(0.24) }
        return .white.opacity(isHovered ? 0.08 : 0)
    }
}

/// How far each turn of the scroll wheel in one of Mentra's windows moves what is under the pointer, in points
/// (positive moves it down). SwiftUI has no scroll-wheel gesture, so this follows the events themselves.
private enum ScrollWheel {
    static let travel: AnyPublisher<CGFloat, Never> = {
        let travel = PassthroughSubject<CGFloat, Never>()
        NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            // A trackpad reports points. A mouse wheel reports lines, and a line moves the list by one row.
            travel.send(event.hasPreciseScrollingDeltas ? event.scrollingDeltaY
                                                        : event.scrollingDeltaY * QueueLayout.rowHeight)
            return event
        }
        return travel.eraseToAnyPublisher()
    }()
}
