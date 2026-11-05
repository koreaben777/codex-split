import AppKit
import Foundation
import Security
import Darwin

enum WorkEntryFailure: Error { case targetUnverified, launchUnverified }

enum WorkEntry {
    static func configuration() -> NSWorkspace.OpenConfiguration {
        let options = NSWorkspace.OpenConfiguration()
        options.createsNewApplicationInstance = false
        options.allowsRunningApplicationSubstitution = false
        options.activates = true
        options.addsToRecentItems = false
        return options
    }

    static func verify(bundle: URL, identifier: String) throws {
        let path = bundle.path
        let executable = path + "/Contents/MacOS/launcher"
        guard bundle.isFileURL, path.hasPrefix("/"), bundle.standardizedFileURL.path == path,
              bundle.resolvingSymlinksInPath().path == path,
              URL(fileURLWithPath: executable).resolvingSymlinksInPath().path == executable,
              identifier.range(of: "^[A-Za-z0-9.-]+$", options: .regularExpression) != nil,
              let app = Bundle(url: bundle), app.bundleIdentifier == identifier,
              app.executableURL?.path == executable else { throw WorkEntryFailure.targetUnverified }
        var directory = stat(), binary = stat()
        guard lstat(path, &directory) == 0, directory.st_mode & S_IFMT == S_IFDIR,
              directory.st_uid == getuid(), directory.st_mode & 0o022 == 0,
              lstat(executable, &binary) == 0, binary.st_mode & S_IFMT == S_IFREG,
              binary.st_uid == getuid(), binary.st_nlink == 1, binary.st_mode & 0o022 == 0 else { throw WorkEntryFailure.targetUnverified }
        var code: SecStaticCode?, requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(bundle as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString("identifier \"\(identifier)\"" as CFString, [], &requirement) == errSecSuccess,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures), requirement) == errSecSuccess else {
            throw WorkEntryFailure.targetUnverified
        }
    }

    static func open(bundle: URL, identifier: String, completion: @escaping (Result<Void, Error>) -> Void) throws {
        try verify(bundle: bundle, identifier: identifier)
        NSWorkspace.shared.openApplication(at: bundle, configuration: configuration()) { app, error in
            DispatchQueue.main.async {
                guard error == nil, let app, app.bundleIdentifier == identifier,
                      app.bundleURL?.path == bundle.path,
                      app.executableURL?.path == bundle.path + "/Contents/MacOS/launcher" else {
                    completion(.failure(WorkEntryFailure.launchUnverified)); return
                }
                completion(.success(()))
            }
        }
    }
}
