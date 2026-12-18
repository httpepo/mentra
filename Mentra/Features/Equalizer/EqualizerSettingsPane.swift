import SwiftUI

struct EqualizerSettingsPane: View {
    let service: EqualizerService
    @State private var owner: CurveOwner = .defaultCurve

    var body: some View {
        Form {
            Section {
                Toggle("Equalizer", isOn: Binding(get: { service.isEnabled }, set: { service.setEnabled($0) }))
                EQStatusRow(service: service)
            } footer: {
                Text("Mentra equalizes the app that is playing, with that app's own curve. Audio is processed live on this Mac and never recorded.")
            }

            Section {
                Picker("App", selection: $owner) {
                    Text("Default").tag(CurveOwner.defaultCurve)
                    if !service.pickerApps.isEmpty { Divider() }
                    ForEach(service.pickerApps, id: \.self) { bundleID in
                        let info = service.info(forApp: bundleID)
                        Label {
                            Text(info.name)
                        } icon: {
                            if let icon = info.icon { Image(nsImage: icon) }
                        }
                        .tag(CurveOwner.app(bundleID: bundleID))
                    }
                }
                EQCurveEditor(gains: curve.gains, isInherited: !service.hasOwnCurve(owner)) { band, gain in
                    service.setCurve(curve.setting(band, to: gain), for: owner)
                }
                LabeledContent("Preset") {
                    HStack {
                        Picker("Preset", selection: preset) {
                            ForEach(EQPreset.allCases) { Text($0.title).tag(EQPreset?.some($0)) }
                            if curve.preset == nil {
                                Divider()
                                Text("Custom").tag(EQPreset?.none)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                        Button(owner == .defaultCurve ? "Reset to Flat" : "Use Default Curve") { service.reset(owner) }
                            .disabled(!canReset)
                    }
                }
            } header: {
                Text("Curve")
            } footer: {
                Text(curveFooter)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            if let target = service.target { owner = .app(bundleID: target.bundleID) }
        }
    }

    private var curve: EQCurve { service.curve(for: owner) }

    private var preset: Binding<EQPreset?> {
        Binding(get: { curve.preset }, set: { preset in
            if let preset { service.setCurve(.preset(preset), for: owner) }
        })
    }

    private var canReset: Bool {
        owner == .defaultCurve ? curve != .preset(.flat) : service.hasOwnCurve(owner)
    }

    private var curveFooter: String {
        if case .app(let bundleID) = owner, !service.hasOwnCurve(owner) {
            let name = service.info(forApp: bundleID).name
            return "\(name) uses the Default curve. Changing it gives \(name) a curve of its own."
        }
        let preamp = EQChain(gains: curve.gains, sampleRate: 48_000).preampDecibels
        guard preamp < -0.05 else { return "Drag a point to set its band, from -12 to +12 dB." }
        return "Drag a point to set its band, from -12 to +12 dB. Mentra lowers the volume by the curve's largest boost, \(String(format: "%.1f", -preamp)) dB, so boosts never clip."
    }
}

/// A short status with a dot, the action it calls for, and a line that explains it when it needs explaining.
private struct EQStatusRow: View {
    let service: EqualizerService

    var body: some View {
        LabeledContent("Status") {
            HStack(spacing: 8) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(summary).fixedSize()
                switch service.state {
                case .needsPermission(.denied):
                    Button("Open Privacy Settings") { NSWorkspace.shared.open(CapturePermission.settingsURL) }
                case .needsPermission:
                    Button("Allow…") { service.askForAccess() }
                default:
                    EmptyView()
                }
            }
        }
        if let detail {
            Text(detail).font(.callout).foregroundStyle(.secondary)
        }
    }

    private var summary: String {
        switch service.state {
        case .off: "Off"
        case .needsPermission(.denied): "No audio access"
        case .needsPermission: "Needs audio access"
        case .starting(let target): service.permission == .undetermined ? "Waiting for permission" : "Starting on \(target.name)…"
        case .running(let target): "Running on \(target.name)"
        case .parked(.nothingPlaying): "Waiting for an app to play"
        case .parked(.asleep): "Paused while the Mac sleeps"
        case .parked(.noOutput): "No output device"
        case .parked(.aggregateOutput): "Parked"
        case .parked(.silentApp(let name)): "Waiting for sound from \(name)"
        case .failed: "Couldn't start"
        }
    }

    private var detail: String? {
        switch service.state {
        case .needsPermission(.denied):
            "Allow Mentra to record system audio in Privacy & Security. It only processes the app it equalizes."
        case .needsPermission(.unknown):
            "macOS didn't say whether Mentra may access app audio. Allow it if macOS asks."
        case .needsPermission:
            "macOS asks once. Mentra only processes the sound of the app it equalizes."
        case .starting where service.permission == .undetermined:
            "Choose Allow in the dialog macOS shows."
        case .parked(.aggregateOutput(let device)):
            "\(device) is a multi-output or aggregate device, which the equalizer can't play through. Choose another output to equalize."
        case .failed(let message):
            message
        default:
            nil
        }
    }

    private var color: Color {
        switch service.state {
        case .running: .green
        case .needsPermission, .failed: .orange
        case .starting: .yellow
        case .off, .parked: .secondary
        }
    }
}

/// The curve's response on a log frequency axis, with a point per band that drags between -12 and +12 dB.
struct EQCurveEditor: View {
    let gains: EQGains
    /// The curve belongs to the default, not the app shown, so it draws fainter.
    var isInherited = false
    let setGain: (EQBand, Double) -> Void

    @State private var dragged: EQBand?

    private static let shownRange = 15.0
    private static let lowest = 20.0
    private static let highest = 20_000.0
    private static let sampleRate = 48_000.0

    var body: some View {
        GeometryReader { geometry in
            let plot = CGRect(x: 30, y: 16, width: max(geometry.size.width - 40, 1), height: max(geometry.size.height - 38, 1))
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in draw(in: context, plot: plot) }
                ForEach(EQBand.allCases) { band in
                    handle(band, plot: plot)
                }
            }
            .contentShape(Rectangle())
            .gesture(drag(plot: plot))
        }
        .frame(height: 210)
        .opacity(isInherited ? 0.6 : 1)
    }

    private func draw(in context: GraphicsContext, plot: CGRect) {
        let grid = Color.secondary.opacity(0.25)
        for decibels in [-12.0, -6, 0, 6, 12] {
            let y = self.y(decibels, plot)
            var line = Path()
            line.move(to: CGPoint(x: plot.minX, y: y))
            line.addLine(to: CGPoint(x: plot.maxX, y: y))
            context.stroke(line, with: .color(decibels == 0 ? Color.secondary.opacity(0.5) : grid), lineWidth: 1)
            context.draw(Text(decibels > 0 ? "+\(Int(decibels))" : "\(Int(decibels))").font(.caption2).foregroundStyle(.secondary),
                         at: CGPoint(x: plot.minX - 6, y: y), anchor: .trailing)
        }
        for band in EQBand.allCases {
            let x = self.x(band.frequency, plot)
            var line = Path()
            line.move(to: CGPoint(x: x, y: plot.minY))
            line.addLine(to: CGPoint(x: x, y: plot.maxY))
            context.stroke(line, with: .color(grid), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
            context.draw(Text("\(band.label) Hz").font(.caption2).foregroundStyle(.secondary),
                         at: CGPoint(x: x, y: plot.maxY + 12), anchor: .center)
        }

        let chain = EQChain(gains: gains, sampleRate: Self.sampleRate)
        var response = Path()
        let steps = 160
        for step in 0...steps {
            let frequency = Self.lowest * pow(Self.highest / Self.lowest, Double(step) / Double(steps))
            let decibels = min(max(chain.curveDecibels(at: frequency), -Self.shownRange), Self.shownRange)
            let point = CGPoint(x: x(frequency, plot), y: y(decibels, plot))
            if step == 0 { response.move(to: point) } else { response.addLine(to: point) }
        }
        var fill = response
        fill.addLine(to: CGPoint(x: plot.maxX, y: y(0, plot)))
        fill.addLine(to: CGPoint(x: plot.minX, y: y(0, plot)))
        fill.closeSubpath()
        context.fill(fill, with: .color(Color.accentColor.opacity(0.15)))
        context.stroke(response, with: .color(.accentColor), lineWidth: 2)
    }

    private func handle(_ band: EQBand, plot: CGRect) -> some View {
        let gain = gains[band]
        let center = CGPoint(x: x(band.frequency, plot), y: y(gain, plot))
        return ZStack {
            Circle()
                .fill(Color.accentColor)
                .overlay(Circle().stroke(.white, lineWidth: 1.5))
                .frame(width: dragged == band ? 14 : 11, height: dragged == band ? 14 : 11)
            Text(Self.format(gain))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .offset(y: gain >= 0 ? -14 : 14)
        }
        .position(center)
        .accessibilityElement()
        .accessibilityLabel("\(band.label) hertz")
        .accessibilityValue("\(Self.format(gain)) decibels")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: setGain(band, gain + 1)
            case .decrement: setGain(band, gain - 1)
            @unknown default: break
            }
        }
    }

    /// Dragging anywhere moves the band nearest to where the drag began; a click sets it there at once.
    private func drag(plot: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let band = dragged ?? nearestBand(to: value.startLocation.x, plot: plot)
                dragged = band
                let decibels = (plot.midY - value.location.y) / (plot.height / 2) * Self.shownRange
                let snapped = (min(max(decibels, EQGains.range.lowerBound), EQGains.range.upperBound) * 2).rounded() / 2
                if snapped != gains[band] { setGain(band, snapped) }
            }
            .onEnded { _ in dragged = nil }
    }

    private func nearestBand(to x: CGFloat, plot: CGRect) -> EQBand {
        EQBand.allCases.min { abs(self.x($0.frequency, plot) - x) < abs(self.x($1.frequency, plot) - x) } ?? .mid
    }

    private func x(_ frequency: Double, _ plot: CGRect) -> CGFloat {
        plot.minX + plot.width * log(frequency / Self.lowest) / log(Self.highest / Self.lowest)
    }

    private func y(_ decibels: Double, _ plot: CGRect) -> CGFloat {
        plot.midY - decibels / Self.shownRange * plot.height / 2
    }

    private static func format(_ gain: Double) -> String {
        gain == 0 ? "0" : String(format: "%+.1f", gain)
    }
}
