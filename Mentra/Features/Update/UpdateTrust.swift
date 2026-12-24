import Foundation
import Security

struct UpdateTrust: Equatable {
    let imageRequirement: String
    let appRequirement: String

    static func ofRunningApp() throws(UpdateError) -> UpdateTrust {
        let running = try copy { SecCodeCopySelf([], $0) }
        let code = try copy { SecCodeCopyStaticCode(running, [], $0) }
        let signature = try copy { SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), $0) }
        guard let team = (signature as NSDictionary)[kSecCodeInfoTeamIdentifier] as? String else {
            throw .untrusted("This copy of Mentra is not signed by a team.")
        }
        let requirement = try copy { SecCodeCopyDesignatedRequirement(code, [], $0) }
        return UpdateTrust(
            imageRequirement: "anchor apple generic and certificate leaf[subject.OU] = \"\(team)\"",
            appRequirement: try copy { SecRequirementCopyString(requirement, [], $0) } as String)
    }

    func checkImage(_ image: URL) throws(UpdateError) {
        try Self.check(image, against: imageRequirement)
    }

    func checkApp(_ app: URL, version: AppVersion) throws(UpdateError) {
        try Self.check(app, against: appRequirement,
                       flags: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        let info = try? NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"), error: ())
        let found = info?["CFBundleShortVersionString"] as? String ?? ""
        guard AppVersion(found) == version else {
            throw .untrusted("The disk image of \(version) holds version \(found).")
        }
    }

    private static func check(_ file: URL, against requirement: String, flags: UInt32 = 0) throws(UpdateError) {
        let code = try copy { SecStaticCodeCreateWithPath(file as CFURL, [], $0) }
        let requirement = try copy { SecRequirementCreateWithString(requirement as CFString, [], $0) }
        let status = SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: flags), requirement)
        guard status == errSecSuccess else { throw untrusted(status) }
    }

    private static func copy<Value>(_ call: (UnsafeMutablePointer<Value?>) -> OSStatus) throws(UpdateError) -> Value {
        var value: Value?
        let status = call(&value)
        guard status == errSecSuccess, let value else { throw untrusted(status) }
        return value
    }

    private static func untrusted(_ status: OSStatus) -> UpdateError {
        .untrusted(SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)")
    }
}
