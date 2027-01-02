import SwiftUI

struct PermissionRow: View {
    private let permission: Permission

    init(_ permission: Permission) {
        self.permission = permission
    }

    var body: some View {
        let isAllowed = permission.isAllowed
        LabeledContent(permission.name) {
            HStack(spacing: 10) {
                if !isAllowed { PermissionButton(permission) }
                Label {
                    Text(isAllowed ? "Allowed" : "Not Allowed")
                } icon: {
                    Image(systemName: isAllowed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(isAllowed ? SettingsPalette.good : SettingsPalette.caution)
                }
                .frame(minWidth: 110, alignment: .trailing)
            }
        }
        if permission.status == .denied {
            Text(permission.steps).foregroundStyle(SettingsPalette.note)
        }
    }
}

struct PermissionButton: View {
    private let permission: Permission

    init(_ permission: Permission) {
        self.permission = permission
    }

    var body: some View {
        Button("Allow…") { permission.allow() }
    }
}
