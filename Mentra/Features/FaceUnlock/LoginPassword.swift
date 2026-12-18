import Foundation
import OpenDirectory

/// Checks a password against the current user's record in the local directory, the account the login
/// window unlocks. Each wrong password counts as a failed login, so only call it when the user saves one.
enum LoginPassword {
    enum CheckError: Error {
        case incorrect
        case unavailable(String)
    }

    /// Blocks for as long as the directory takes. Call it off the main thread.
    static func verify(_ password: String) throws(CheckError) {
        do {
            let node = try ODNode(session: ODSession.default(), type: ODNodeType(kODNodeTypeLocalNodes))
            let record = try node.record(withRecordType: kODRecordTypeUsers, name: NSUserName(), attributes: nil)
            try record.verifyPassword(password)
        } catch let error as NSError where error.domain == ODFrameworkErrorDomain
                    && error.code == Int(kODErrorCredentialsInvalid.rawValue) {
            throw .incorrect
        } catch {
            throw .unavailable(error.localizedDescription)
        }
    }
}
