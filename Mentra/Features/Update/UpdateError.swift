enum UpdateError: Error, Equatable {
    case download(String)
    case untrusted(String)
    case unpack(String)
    case install(String)

    var message: String {
        switch self {
        case .download: "Mentra couldn't download the new version. Check your connection and try again."
        case .untrusted: "The new version didn't pass the signature check, so Mentra didn't install it."
        case .unpack: "Mentra couldn't prepare the new version."
        case .install: "Mentra couldn't replace itself with the new version."
        }
    }
}
