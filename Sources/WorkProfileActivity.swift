import Foundation
import Darwin

// Read-only check for untracked instances of the official app using this work root.
enum WorkProfileActivity {
    static func candidates(_ listing: String, executable: String) throws -> [Int32] {
        var result: [Int32] = []
        let lines = listing.split(whereSeparator: \.isNewline)
        guard !lines.isEmpty else { throw Failure.processUnknown }
        for line in lines {
            let fields = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard fields.count == 2, let pid = Int32(fields[0]), pid > 0 else { throw Failure.processUnknown }
            if fields[1].trimmingCharacters(in: .whitespaces) == executable { result.append(pid) }
        }
        return result
    }
    static func usesWorkProfile(arguments: [String], environment: [String], root: String) throws -> Bool {
        let work = URL(fileURLWithPath: root).standardizedFileURL.resolvingSymlinksInPath().path
        func overlapsWork(_ path: String) throws -> Bool {
            guard path.hasPrefix("/"), !path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
                throw Failure.processUnknown
            }
            let normalized = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
            return overlap(normalized, work)
        }
        let fields = arguments + environment
        for (index, value) in fields.enumerated() {
            if value == "--user-data-dir" {
                guard index + 1 < fields.count else { throw Failure.processUnknown }
                if try overlapsWork(fields[index + 1]) { return true }
            } else if value.hasPrefix("--user-data-dir=") {
                if try overlapsWork(String(value.dropFirst("--user-data-dir=".count))) { return true }
            }
        }
        for value in fields {
            for key in ["CODEX_HOME=", "CODEX_SQLITE_HOME=", "CODEX_ELECTRON_USER_DATA_PATH="] where value.hasPrefix(key) {
                if try overlapsWork(String(value.dropFirst(key.count))) { return true }
            }
        }
        return false
    }
    static func processUsesWork(pid: Int32, root: String, executable: String) throws -> Bool {
        let before = try WorkProcess.exact(pid)
        guard before.uid == getuid(), before.executable == executable else { throw Failure.processUnknown }
        var bytes = [UInt8](repeating: 0, count: 4 * 1024 * 1024)
        let length = Int(bytes.withUnsafeMutableBytes { cs_process_arguments(pid, $0.baseAddress, Int32($0.count)) })
        guard length > MemoryLayout<Int32>.size, length <= bytes.count else { throw Failure.processUnknown }
        var argc: Int32 = 0
        withUnsafeMutableBytes(of: &argc) { $0.copyBytes(from: bytes.prefix(MemoryLayout<Int32>.size)) }
        guard argc > 0, argc <= 4096 else { throw Failure.processUnknown }
        var index = MemoryLayout<Int32>.size
        func nextString() throws -> String {
            guard index < length, let end = bytes[index..<length].firstIndex(of: 0),
                  let value = String(bytes: bytes[index..<end], encoding: .utf8) else { throw Failure.processUnknown }
            index = end + 1
            return value
        }
        _ = try nextString() // Kernel executable path precedes padded argv.
        while index < length && bytes[index] == 0 { index += 1 }
        var arguments: [String] = []
        for _ in 0..<argc { arguments.append(try nextString()) }
        guard let first = arguments.first,
              first == executable || first == URL(fileURLWithPath: executable).lastPathComponent else { throw Failure.processUnknown }
        var environment: [String] = []
        while index < length && bytes[index] != 0 { environment.append(try nextString()) }
        guard !environment.isEmpty, try WorkProcess.exact(pid) == before else { throw Failure.processUnknown }
        return try usesWorkProfile(arguments: arguments, environment: environment, root: root)
    }
    static func processListing() throws -> String {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-axo", "pid=,comm="]
        process.standardOutput = output; process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, data.count <= 4 * 1024 * 1024,
              let value = String(data: data, encoding: .utf8) else { throw Failure.processUnknown }
        return value
    }
    static func requireIdle(root: String, executable: String, additional: [Int32] = [],
                            listing: () throws -> String = processListing,
                            inspect: (Int32, String, String) throws -> Bool = { try processUsesWork(pid: $0, root: $1, executable: $2) }) throws {
        let pids = Set(try candidates(listing(), executable: executable) + additional)
        for pid in pids {
            guard try !inspect(pid, root, executable) else { throw Failure.processUnknown }
        }
    }
}
