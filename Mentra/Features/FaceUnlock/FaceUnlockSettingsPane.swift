import AVFoundation
import SwiftUI

struct FaceUnlockSettingsPane: View {
    let service: FaceUnlockService
    @AppStorage(Prefs.faceUnlockEnabled) private var enabled: Bool
    @AppStorage(Prefs.faceUnlockMatchThreshold) private var threshold: Double
    @AppStorage(Prefs.faceUnlockRequireBlink) private var requireBlink: Bool
    @AppStorage(Prefs.faceUnlockRequireHeadTurn) private var requireHeadTurn: Bool
    @AppStorage(Prefs.faceUnlockWindowMinutes) private var windowMinutes: Int
    @AppStorage(Prefs.faceUnlockScanSeconds) private var scanSeconds: Int
    @AppStorage(Prefs.faceUnlockScanOnWake) private var scanOnWake: Bool
    @State private var enrolling = false
    @State private var confirmingForget = false

    var body: some View {
        Form {
            Section {
                Label {
                    Text("A normal camera has no depth sensor. A photo or video of your face might unlock your Mac. "
                         + "Use Face Unlock only where you trust the people around you.")
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(SettingsPalette.caution)
                }
            }

            Section {
                if let notice = service.notice {
                    Text(notice).foregroundStyle(SettingsPalette.caution)
                }
                CameraRow(service: service)
                AccessibilityRow(isGranted: service.setup.accessibility)
                RequirementRow(title: "Face", isMet: service.setup.hasFace,
                               status: service.setup.hasFace ? "Enrolled" : "Not Enrolled") {
                    Button(service.setup.hasFace ? "Enroll Again…" : "Enroll Face…") { enrolling = true }
                        .disabled(service.setup.camera != .authorized)
                }
                PasswordRow(service: service)
            } header: {
                Text("Requirements")
            } footer: {
                Text("Mentra checks the password against your account, then keeps it and your face in your login "
                     + "keychain. It types the password only at the lock screen, after it recognizes you.")
            }

            Section {
                Toggle("Enable Face Unlock", isOn: $enabled)
                    .disabled(!enabled && !service.setup.missing.isEmpty)
                TestRow(service: service, threshold: threshold)
            } footer: {
                Text(statusLine)
            }

            Section {
                LabeledContent("Match Strictness") {
                    Slider(value: Binding(get: { threshold }, set: { threshold = ($0 * 100).rounded() / 100 }),
                           in: FaceUnlockSettings.thresholdRange)
                    Text(threshold, format: .number.precision(.fractionLength(2)))
                        .monospacedDigit()
                        .foregroundStyle(SettingsPalette.note)
                        .frame(width: 34, alignment: .trailing)
                }
                Toggle("Require Blink", isOn: $requireBlink)
                Toggle("Also Require Head Turn", isOn: requireBlink ? $requireHeadTurn : .constant(true))
                    .disabled(!requireBlink)
            } header: {
                Text("Matching")
            } footer: {
                Text("A stricter match needs a closer likeness. Test shows the score your face gets. A still photo "
                     + "cannot blink or turn its head, so without the blink Face Unlock always asks for a head turn.")
            }

            Section {
                Picker("Unlock Window", selection: $windowMinutes) {
                    Text("15 Minutes").tag(15)
                    Text("1 Hour").tag(60)
                    Text("4 Hours").tag(240)
                }
                LabeledContent("Scan Duration") {
                    Stepper(value: $scanSeconds, in: FaceUnlockSettings.scanSecondsRange) {
                        Text("\(scanSeconds) seconds").monospacedDigit()
                    }
                }
                Toggle("Scan When Screen Wakes", isOn: $scanOnWake)
            } header: {
                Text("When It Works")
            } footer: {
                Text("Face Unlock works only this long after your Mac locks. After 3 failed scans, only your "
                     + "password works until the next lock. When the screen wakes with Scan When Screen Wakes on, "
                     + "the camera turns on without a click.")
            }

            Section {
                Button("Forget Face and Password…", role: .destructive) { confirmingForget = true }
                    .disabled(!service.setup.hasFace && !service.setup.hasPassword)
            }
        }
        .formStyle(.settings)
        .sheet(isPresented: $enrolling) { EnrollmentSheet(service: service) }
        .confirmationDialog("Forget your face and password?", isPresented: $confirmingForget) {
            Button("Forget", role: .destructive) { service.forgetFaceAndPassword() }
        } message: {
            Text("Mentra deletes both from your login keychain and turns Face Unlock off.")
        }
    }

    private var statusLine: String {
        if !service.setup.missing.isEmpty { return "Finish the requirements above to turn on Face Unlock." }
        if !enabled { return "Face Unlock is off." }
        if !service.userUnlockedSinceLaunch {
            return "Each time Mentra starts, Face Unlock waits until you unlock your Mac once with your password."
        }
        return "Ready. Lock your Mac, then click Unlock with Face below the notch."
    }
}

private struct RequirementRow<Actions: View>: View {
    let title: String
    let isMet: Bool
    let status: String
    @ViewBuilder let actions: Actions

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 10) {
                actions
                Label {
                    Text(status)
                } icon: {
                    Image(systemName: isMet ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(isMet ? SettingsPalette.good : SettingsPalette.note)
                }
                .frame(minWidth: 110, alignment: .leading)
            }
        }
    }
}

private struct CameraRow: View {
    let service: FaceUnlockService

    var body: some View {
        switch service.setup.camera {
        case .authorized:
            RequirementRow(title: "Camera", isMet: true, status: "Allowed") { EmptyView() }
        case .notDetermined:
            RequirementRow(title: "Camera", isMet: false, status: "Not Allowed") {
                Button("Allow Camera…") { service.requestCameraAccess() }
            }
        default:
            RequirementRow(title: "Camera", isMet: false, status: "Denied") {
                Button("Open Settings…") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
                }
            }
        }
    }
}

private struct AccessibilityRow: View {
    let isGranted: Bool

    var body: some View {
        RequirementRow(title: "Accessibility", isMet: isGranted, status: isGranted ? "Granted" : "Not Granted") {
            if !isGranted {
                Button("Grant Access…") {
                    AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
                }
                Button("Open Settings…") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                }
            }
        }
    }
}

private struct PasswordRow: View {
    let service: FaceUnlockService
    @State private var password = ""
    @State private var isChanging = false
    @State private var isSaving = false
    @State private var message: String?

    var body: some View {
        let saved = service.setup.hasPassword
        RequirementRow(title: "Password", isMet: saved, status: saved ? "Saved" : "Not Saved") {
            if saved && !isChanging {
                Button("Change…") { isChanging = true }
            }
        }
        if !saved || isChanging {
            HStack {
                SecureField("Login Password", text: $password, prompt: Text("Your login password"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(save)
                if isSaving {
                    ProgressView().controlSize(.small)
                }
                Button("Save", action: save)
                    .disabled(password.isEmpty || isSaving)
            }
            if let message {
                Text(message).font(.callout).foregroundStyle(SettingsPalette.caution)
            }
        }
    }

    private func save() {
        guard !password.isEmpty, !isSaving else { return }
        let candidate = password
        password = ""
        isSaving = true
        Task {
            let outcome = await service.savePassword(candidate)
            isSaving = false
            switch outcome {
            case .saved:
                isChanging = false
                message = nil
            case .incorrect:
                message = "That is not the login password for \(NSUserName())."
            case .failed(let reason):
                message = "Mentra couldn't check the password: \(reason)"
            }
        }
    }
}

private struct TestRow: View {
    let service: FaceUnlockService
    let threshold: Double

    var body: some View {
        LabeledContent {
            Button("Test") { service.runTest() }
                .disabled(!service.setup.hasFace || service.setup.camera != .authorized || isRunning)
        } label: {
            Text("Test Face Unlock")
            Text(result).foregroundStyle(SettingsPalette.note)
        }
    }

    private var isRunning: Bool {
        if case .scanning = service.test { return true }
        return false
    }

    private var result: String {
        let needed = "needs \(score(Float(threshold)))"
        switch service.test {
        case .idle:
            return "Scans your face now and shows its score. Nothing is typed."
        case .scanning(let best):
            return "Scanning…" + (best.map { " Best score so far \(score($0)), \(needed)." } ?? "")
        case .finished(let outcome, let best, let passwordReadable):
            let face: String
            switch outcome {
            case .success(let matched):
                face = "Recognized with score \(score(matched)), \(needed). This scan would unlock your Mac."
            case .failure(let failure):
                face = failure.testSummary + (best.map { ". Best score \(score($0)), \(needed)." } ?? ".")
            }
            switch passwordReadable {
            case true?: return face + " The saved password can be read."
            case false?: return face + " Mentra couldn't read the saved password. Save it again."
            case nil: return face
            }
        }
    }

    private func score(_ value: Float) -> String {
        value.formatted(.number.precision(.fractionLength(2)))
    }
}

private extension ScanFailure {
    var testSummary: String {
        switch self {
        case .noFace: "No face found"
        case .notLive: "Recognized, but the scan saw no blink or head turn"
        case .noMatch: "Not recognized"
        case .cameraUnavailable: "The camera did not start"
        case .passwordUnavailable, .interrupted, .passwordRejected: "The test stopped"
        }
    }
}
