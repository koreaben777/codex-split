import AppKit
import Foundation

let arguments = CommandLine.arguments
if arguments.count == 2 && arguments[1] == "configuration" {
    let configuration = WorkEntry.configuration()
    guard !configuration.createsNewApplicationInstance, !configuration.allowsRunningApplicationSubstitution else { exit(1) }
    print("existing instance allowed, different path prohibited")
    exit(0)
}
if arguments.count == 4 && arguments[1] == "verify" {
    do { try WorkEntry.verify(bundle: URL(fileURLWithPath: arguments[2]), identifier: arguments[3]); exit(0) }
    catch { exit(2) }
}
guard arguments.count == 3 else { exit(64) }
var finished = false
var succeeded = false
do {
    try WorkEntry.open(bundle: URL(fileURLWithPath: arguments[1]), identifier: arguments[2]) { result in
        DispatchQueue.main.async {
            if case .success = result { succeeded = true }
            finished = true
        }
    }
    let deadline = Date().addingTimeInterval(10)
    while !finished && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    exit(finished && succeeded ? 0 : 1)
} catch { exit(2) }
