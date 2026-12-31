import SwiftUI

struct UpdateStatusBox: View {
    let service: UpdateService

    var body: some View {
        GroupBox {
            HStack(spacing: 12) {
                switch service.state {
                case .checking:
                    UpdateStatusText("Checking for updates…")
                    ProgressView().controlSize(.small)
                case .checkFailed:
                    UpdateStatusText("Mentra couldn't check for updates.") {
                        Text("Check your connection and try again.")
                    }
                    Button("Try Again") { service.check() }
                case .upToDate:
                    UpdateStatusText("Mentra is up to date.")
                    Button("Check Again") { service.check() }
                case .available(let release):
                    UpdateStatusText("Mentra \(release.version) is available.") {
                        Text("Mentra downloads, checks and installs it.")
                    }
                    Button("Update") { service.download() }.buttonStyle(.borderedProminent)
                case .downloading(let release, let fraction):
                    UpdateStatusText("Downloading Mentra \(release.version)…") {
                        HStack {
                            ProgressView(value: fraction)
                            Text(fraction, format: .percent.precision(.fractionLength(0)))
                                .monospacedDigit().frame(width: 40, alignment: .trailing)
                        }
                    }
                    Button("Cancel") { service.cancelDownload() }
                case .verifying(let release):
                    UpdateStatusText("Checking Mentra \(release.version)…") {
                        Text("Mentra installs it only if the same developer signed it.")
                    }
                    ProgressView().controlSize(.small)
                case .ready(let staged):
                    UpdateStatusText("Mentra \(staged.release.version) is ready.") {
                        Text("Restart Mentra to finish the update.")
                    }
                    Button("Restart Now") { service.restart() }.buttonStyle(.borderedProminent)
                case .installing(let release):
                    UpdateStatusText("Installing Mentra \(release.version)…") {
                        Text("Mentra closes and opens again by itself.")
                    }
                    ProgressView().controlSize(.small)
                case .failed(let release, let error):
                    UpdateStatusText("Mentra couldn't update.") {
                        Text(error.message)
                    }
                    VStack(alignment: .trailing) {
                        Button("Download from GitHub") { NSWorkspace.shared.open(release.page) }
                        Button("Try Again") { service.download() }
                    }
                }
            }
            .padding(8)
            .frame(minHeight: 81)
        }
        .groupBoxStyle(SettingsGroupBoxStyle())
        .frame(maxWidth: 400)
    }
}

private struct UpdateStatusText<Detail: View>: View {
    let title: String
    let detail: Detail

    init(_ title: String, @ViewBuilder detail: () -> Detail = { EmptyView() }) {
        self.title = title
        self.detail = detail()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).fontWeight(.semibold)
            detail.font(.callout).foregroundStyle(SettingsPalette.note)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
