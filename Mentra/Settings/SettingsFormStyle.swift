import SwiftUI

struct SettingsFormStyle: FormStyle {
    func makeBody(configuration: Configuration) -> some View {
        Form {
            Group(sections: configuration.content) { sections in
                TitleGroupNoteStack {
                    ForEach(sections) { section in
                        SettingsTitle(title: section.header)
                        SettingsGroup(rows: section.content)
                        SettingsNote(note: section.footer)
                    }
                }
                .padding(-inset)
                .background { SystemGroupCover() }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .labelStyle(SettingsLabelStyle())
    }
}

extension FormStyle where Self == SettingsFormStyle {
    static var settings: Self { Self() }
}

private let inset: CGFloat = 10

private struct SettingsTitle: View {
    let title: SubviewsCollection

    var body: some View {
        VStack(alignment: .leading) { title }
            .fontWeight(.semibold)
            .padding(.horizontal, inset)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct SettingsGroup: View {
    let rows: SubviewsCollection

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { row in
                if row.id != rows.first?.id {
                    SettingsPalette.divider
                        .frame(height: 1)
                        .padding(.horizontal, inset)
                }
                row
                    .padding(inset)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .settingsGroupBackground()
    }
}

private struct SettingsNote: View {
    let note: SubviewsCollection

    var body: some View {
        VStack(alignment: .leading) { note }
            .font(.subheadline)
            .foregroundStyle(SettingsPalette.note)
            .padding(.horizontal, inset)
    }
}

private struct SystemGroupCover: View {
    var body: some View {
        SettingsPalette.window.padding(-40)
    }
}

private struct TitleGroupNoteStack: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: width, height: frames(of: subviews, width: width).last?.maxY ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(of: subviews, width: bounds.width)) {
            subview.place(at: CGPoint(x: bounds.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(of subviews: Subviews, width: CGFloat) -> [CGRect] {
        var frames: [CGRect] = []
        var bottom: CGFloat = 0
        var gap: CGFloat = 0
        for start in stride(from: 0, to: subviews.count, by: 3) {
            let heights = subviews[start..<start + 3].map { height(of: $0, width: width) }
            let (title, note) = (heights[0], heights[2])
            if title > 0, start > 0 { gap = 30 }
            for height in heights {
                if height > 0 {
                    bottom += gap
                    gap = inset
                }
                frames.append(CGRect(x: 0, y: bottom, width: width, height: height))
                bottom += height
            }
            if note > 0 { gap = 30 }
        }
        return frames
    }

    private func height(of subview: LayoutSubview, width: CGFloat) -> CGFloat {
        let isEmpty = subview.sizeThatFits(ProposedViewSize(width: width, height: 0)).height == 0
        return isEmpty ? 0 : subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
    }
}
