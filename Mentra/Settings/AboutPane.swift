import SwiftUI

struct AboutPane: View {
    let service: UpdateService

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            Text("Mentra").font(.title.bold())
            Text(version).foregroundStyle(.secondary)
            Text("A Dynamic Island for your Mac's notch: music, system overlays, your calendar, weather and your coding agents at a glance.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 400)
            UpdateStatusBox(service: service)
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
