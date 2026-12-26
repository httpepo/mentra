import SwiftUI

/// The root of every island window: the black notch shape, sized for the current presentation,
/// with that presentation's content inside it.
struct IslandView: View {
    let model: IslandModel
    @AppStorage(Prefs.showNotchOutline) private var showNotchOutline: Bool

    var body: some View {
        let size = model.islandSize
        let body = model.metrics.size(for: size)
        let radii = model.metrics.radii(for: size)
        ZStack(alignment: .top) {
            NotchShape(topRadius: radii.top, bottomRadius: radii.bottom)
                .fill(.black)
                .frame(width: body.width + 2 * radii.top, height: body.height)

            IslandContent(model: model)
                .frame(width: body.width, height: body.height)
                .clipShape(.rect(bottomLeadingRadius: radii.bottom, bottomTrailingRadius: radii.bottom))

            if showNotchOutline {
                let notch = model.metrics.size(for: .notch)
                let notchRadii = model.metrics.radii(for: .notch)
                NotchShape(topRadius: notchRadii.top, bottomRadius: notchRadii.bottom)
                    .stroke(.red, lineWidth: 1.5)
                    .frame(width: notch.width + 2 * notchRadii.top, height: notch.height)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { model.tap() }
        .contextMenu {
            Button("Settings…") { SettingsWindowController.shared.show() }
            Button("Quit Mentra") { NSApp.terminate(nil) }
        }
        .scaleEffect(model.isHovering && size != .expanded ? 1.05 : 1, anchor: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .animation(size == .expanded ? Self.openSpring : Self.closeSpring, value: size)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: model.isHovering)
        .animation(.smooth(duration: 0.28), value: model.presentation.contentID)
    }

    /// Opening overshoots a little, so the island pops out of the notch.
    /// Closing is critically damped, so it tucks back in without wobbling.
    private static let openSpring = Animation.spring(response: 0.42, dampingFraction: 0.72)
    private static let closeSpring = Animation.spring(response: 0.3, dampingFraction: 1.0)
}

private struct IslandContent: View {
    let model: IslandModel

    var body: some View {
        let presentation = model.presentation
        ZStack {
            Group {
                switch presentation {
                case .idle:
                    Color.clear
                case .overlay(let overlay):
                    OverlayView(overlay: overlay, metrics: model.metrics)
                case .activity(let activity):
                    ActivityView(activity: activity, hub: model.hub, metrics: model.metrics)
                case .expanded(let page):
                    ExpandedView(model: model, page: page)
                case .dropping(let zone):
                    FileDropView(zone: zone, metrics: model.metrics)
                }
            }
            .id(presentation.contentID)
            .transition(.blurReplace)
        }
    }
}

/// Routes each overlay to its feature's view.
struct OverlayView: View {
    let overlay: Overlay
    let metrics: NotchMetrics

    var body: some View {
        switch overlay {
        case .volume(let event): VolumeOverlayView(event: event, metrics: metrics)
        case .brightness(let event): BrightnessOverlayView(event: event, metrics: metrics)
        case .power(let event): PowerOverlayView(event: event, metrics: metrics)
        case .airPods(let event): AirPodsOverlayView(event: event, metrics: metrics)
        case .focus(let event): FocusOverlayView(event: event, metrics: metrics)
        case .upNext(let preview): UpNextPreviewView(preview: preview, metrics: metrics)
        }
    }
}

/// Routes each live activity to its feature's compact view.
struct ActivityView: View {
    let activity: LiveActivity
    let hub: Hub
    let metrics: NotchMetrics

    var body: some View {
        switch activity {
        case .nowPlaying: NowPlayingCompactView(service: hub.nowPlaying, metrics: metrics)
        case .agent: AgentCompactView(service: hub.agent, metrics: metrics)
        case .calendar: CalendarCompactView(service: hub.calendar, metrics: metrics)
        }
    }
}

/// Lays compact content out beside the notch: `leading` in the left wing, `trailing` in the right.
/// Views shown in the `hud` size pass `wing: metrics.hudWing`.
struct CompactWings<Leading: View, Trailing: View>: View {
    let metrics: NotchMetrics
    var wing: CGFloat?
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        let width = wing ?? metrics.wing
        HStack(spacing: 0) {
            leading.frame(width: width, height: metrics.notch.height)
            Spacer(minLength: 0)
            trailing.frame(width: width, height: metrics.notch.height)
        }
    }
}

/// An overlay drawn from the generic payload facts: symbol on the left, level or title on the right.
struct GenericOverlayView: View {
    let payload: any OverlayPayload
    let metrics: NotchMetrics

    var body: some View {
        CompactWings(metrics: metrics, wing: metrics.hudWing) {
            Image(systemName: payload.symbolName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
        } trailing: {
            if let meter = payload.meter {
                LevelBar(level: meter).frame(width: metrics.hudWing - 24, height: 5)
            } else {
                Text(payload.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 4)
            }
        }
    }
}

/// A thin rounded progress bar.
struct LevelBar: View {
    var level: Double
    var tint: Color = .white

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                // An empty track at zero, not a dot, so a muted level reads as empty.
                Capsule().fill(tint)
                    .frame(width: level <= 0 ? 0 : max(proxy.size.height, proxy.size.width * min(level, 1)))
            }
        }
        .animation(.snappy(duration: 0.18), value: level)
    }
}
