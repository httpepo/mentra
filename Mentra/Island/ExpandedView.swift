import SwiftUI

/// The open island: a header row beside the notch, then the current page.
/// Swipe left or right with two fingers (handled by the window controller) to change page.
struct ExpandedView: View {
    let model: IslandModel
    let page: IslandPage

    var body: some View {
        VStack(spacing: 0) {
            header
                .frame(height: model.metrics.notch.height)
            Group {
                switch page {
                case .nowPlaying:
                    NowPlayingPage(service: model.hub.nowPlaying, isShowingQueue: Bindable(model).isShowingQueue)
                case .calendar: CalendarPage(service: model.hub.calendar, state: Bindable(model).calendarPage,
                                             endNewEvent: model.endNewEvent)
                case .weather: WeatherPage(service: model.hub.weather)
                case .agent: AgentPage(service: model.hub.agent)
                case .shelf: ShelfPage(service: model.hub.shelf)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 22)
            .padding(.top, 8)
            .padding(.bottom, 18)
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Group {
                if let overlay = model.hub.overlays.current {
                    InlineOverlayBadge(payload: overlay.payload)
                } else {
                    Text(page.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: model.metrics.notch.width + 16)

            PageDots(pages: model.pages, current: page) { model.page = $0 }
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 22)
    }
}

/// Shows an overlay inside the open island's header, so a volume key press while it is open
/// does not collapse the panel.
struct InlineOverlayBadge: View {
    let payload: any OverlayPayload

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: payload.symbolName)
                .font(.system(size: 11, weight: .semibold))
            if let meter = payload.meter {
                LevelBar(level: meter).frame(width: 64, height: 4)
            } else {
                Text(payload.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
            }
        }
        .foregroundStyle(.white.opacity(0.9))
        .transition(.opacity)
    }
}

struct PageDots: View {
    let pages: [IslandPage]
    let current: IslandPage
    let select: (IslandPage) -> Void

    var body: some View {
        if pages.count > 1 {
            HStack(spacing: 6) {
                ForEach(pages) { page in
                    Circle()
                        .fill(.white.opacity(page == current ? 0.9 : 0.3))
                        .frame(width: 6, height: 6)
                        .contentShape(Rectangle().inset(by: -4))
                        .onTapGesture { select(page) }
                        .help(page.title)
                }
            }
        }
    }
}
