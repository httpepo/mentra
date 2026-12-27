import Foundation
import OpenDirectory

enum LoginPassword {
    enum CheckError: Error {
        case incorrect
        case unavailable(String)
    }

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
