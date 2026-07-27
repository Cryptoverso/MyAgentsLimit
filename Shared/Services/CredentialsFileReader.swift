import Foundation

final class CredentialsFileReader: CredentialsFileReaderProtocol, @unchecked Sendable {

    private let filePath: String

    init() {
        guard let pw = getpwuid(getuid()) else {
            filePath = ""
            return
        }
        let home = String(cString: pw.pointee.pw_dir)
        filePath = home + "/.claude/.credentials.json"
    }

    init(filePath: String) {
        self.filePath = filePath
    }

    func readToken() -> String? {
        readCredentials()?.accessToken
    }

    /// Full credential payload (token + expiry) - see `SecurityCLIReader`.
    func readCredentials() -> ClaudeCredentials? {
        guard let data = FileManager.default.contents(atPath: filePath) else { return nil }
        return ClaudeCredentials.parse(fromJSON: data)
    }

    func tokenExists() -> Bool {
        FileManager.default.fileExists(atPath: filePath)
    }
}
