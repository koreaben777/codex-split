import Foundation
import Darwin
var checks = 0
func check(_ value: @autoclosure () throws -> Bool, _ label: String) {
    checks += 1
    if (try? value()) != true { print("FAIL: " + label); exit(1) }
}
let date = Date(timeIntervalSince1970: 1_790_000_000)
let plan = AppInitialTrialPlan.workSetup(requestedAt: date)
var appVersion = plan.appVersion
var cliVersion = plan.cliVersion
var appHash = plan.appFingerprint
var cliHash = plan.cliFingerprint
var resourceHash: String? = WorkAppPins.current.resourcesSHA256
var signature = SignatureReport(state: "valid-openai", team: "2DC432GLL2", cdhash: "abcd")
var canonical = true
var strict = true
var race = false
var reads = 0
let files = AppBinaryFiles(read: { path in
    if path.hasSuffix("codex-package.json") { return try JSONSerialization.data(withJSONObject: ["version": cliVersion]) }
    let cli = path.contains("CodexCLI.app")
    return try PropertyListSerialization.data(fromPropertyList: [
        "CFBundleIdentifier": cli ? "codex" : "com.openai.codex",
        "CFBundleExecutable": cli ? "codex" : "ChatGPT",
        "CFBundleVersion": cli ? plan.cliBuild : plan.appBuild,
        "CFBundleShortVersionString": cli ? cliVersion : appVersion
    ], format: .xml, options: 0)
}, canonicalPath: { canonical ? $0 : "/unexpected" }, digest: { path in
    if path.hasSuffix("app.asar") { return resourceHash }
    if path == plan.executablePath {
        reads += 1
        return race && reads > 1 ? String(repeating: "f", count: 64) : appHash
    }
    return cliHash
}, signature: { _ in signature })
let inspector = WorkUpdateInspector(files: files, verifySignatures: { _ in if !strict { throw Failure.identityMismatch } }, now: { date })
check(inspector.inspect().status == .pinned, "exact signed identity")
check(!inspector.inspect().launchPermitted, "diagnostics never authorize launch")
appVersion = "new"
check(inspector.inspect().differences.map(\.field) == ["app.version"], "version change reported")
check(inspector.inspect().status == .reviewRequired, "new version requires review")
appVersion = plan.appVersion
appHash = String(repeating: "a", count: 64)
check(inspector.inspect().differences.map(\.field) == ["app.sha256"], "same-version executable change")
appHash = plan.appFingerprint
resourceHash = String(repeating: "b", count: 64)
check(inspector.inspect().differences.map(\.field) == ["resources.sha256"], "resource-only update")
resourceHash = WorkAppPins.current.resourcesSHA256
cliVersion = "new-cli"; cliHash = String(repeating: "c", count: 64)
check(inspector.inspect().differences.map(\.field) == ["cli.version", "cli.sha256"], "CLI-only update")
cliVersion = plan.cliVersion; cliHash = plan.cliFingerprint
strict = false
check(inspector.inspect().status == .unverified, "identifier-specific signature rejects")
strict = true; signature.team = "wrong"
check(inspector.inspect().status == .unverified, "foreign team")
signature.team = "2DC432GLL2"; canonical = false
check(inspector.inspect().status == .unverified, "symlink fails closed")
canonical = true; resourceHash = nil
check(inspector.inspect().status == .unverified, "missing resource")
resourceHash = WorkAppPins.current.resourcesSHA256
race = true; reads = 0
let raced = inspector.inspect()
check(raced.status == .unverified && raced.reason == "changed-during-inspection" && raced.observed == nil, "update during signature verification")
race = false
let review = WorkUpdateReviewPlan(report: inspector.inspect())
check(!review.launchPermitted && !review.recordReplacementPermitted && review.checks.map(\.id) == ["baseline", "release-evidence", "identity", "storage-auth-ipc", "preservation-recovery", "trial-consent"],
      "review template matches the installer's required items and is not approval")
for name in ["update-check", "update-plan"] {
    check(try Command.parse([name, "work", "--json"]).json, "parser supports " + name)
    check((try? Command.parse([name, "personal"])) == nil, "work only")
    check((try? Command.parse([name, "work", "--force"])) == nil, "no force flag")
}
// Only the synthetic root and synthetic child are inspected; no real profile process is queried.
let workRoot = "/synthetic/업무 프로필/work"
let workExecutable = "/synthetic/App.app/Contents/MacOS/App"
func refused(_ operation: () throws -> Void) -> Bool { do { try operation(); return false } catch { return true } }
check(try WorkProfileActivity.usesWorkProfile(arguments: ["App", "--user-data-dir=" + workRoot + "/desktop"], environment: [], root: workRoot), "active work user-data argument blocks")
check(try WorkProfileActivity.usesWorkProfile(arguments: ["App"], environment: ["CODEX_HOME=" + workRoot + "/codex"], root: workRoot), "work environment blocks without a launcher")
check(try WorkProfileActivity.usesWorkProfile(arguments: ["App", "CODEX_HOME=" + workRoot + "/codex"], environment: ["PATH=/usr/bin"], root: workRoot), "work marker blocks even if the kernel argument boundary is ambiguous")
check(try WorkProfileActivity.usesWorkProfile(arguments: ["App"], environment: ["--user-data-dir=" + workRoot + "/desktop"], root: workRoot), "work data argument blocks across an ambiguous boundary")
check(try !WorkProfileActivity.usesWorkProfile(arguments: ["App", "--user-data-dir=/synthetic/personal"], environment: ["CODEX_HOME=/synthetic/personal/codex"], root: workRoot), "personal profile can remain open")
check(try !WorkProfileActivity.usesWorkProfile(arguments: ["App", "--user-data-dir=" + workRoot + "-other"], environment: [], root: workRoot), "similar sibling path is not the work root")
check(try WorkProfileActivity.usesWorkProfile(arguments: ["App"], environment: ["CODEX_SQLITE_HOME=" + workRoot], root: workRoot), "work sqlite directory blocks")
check(refused { _ = try WorkProfileActivity.usesWorkProfile(arguments: ["App", "--user-data-dir=relative"], environment: [], root: workRoot) }, "unclassifiable profile path fails closed")
let listing = "  321 " + workExecutable + "\n  654 /synthetic/Other.app/Contents/MacOS/Other\n"
check(try WorkProfileActivity.candidates(listing, executable: workExecutable) == [321], "only exact executable is selected")
check(refused { _ = try WorkProfileActivity.candidates("bad process row", executable: workExecutable) }, "unreadable process listing fails closed")
check(refused { try WorkProfileActivity.requireIdle(root: workRoot, executable: workExecutable, listing: { listing }, inspect: { _, _, _ in true }) }, "untracked work process blocks auto launch")
check(refused { try WorkProfileActivity.requireIdle(root: workRoot, executable: workExecutable, listing: { listing }, inspect: { _, _, _ in throw Failure.processUnknown }) }, "unverifiable process blocks auto launch")
check((try? WorkProfileActivity.requireIdle(root: workRoot, executable: workExecutable, listing: { listing }, inspect: { _, _, _ in false })) != nil, "verified personal process does not block")
func syntheticProfile(_ home: String) throws -> Bool? {
    let child = Process(), input = Pipe(), output = Pipe()
    child.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    child.arguments = ["-c", "import sys; sys.stdout.write('R'); sys.stdout.flush(); sys.stdin.read()"] + Array(repeating: "", count: 20)
    child.environment = ["PATH": "/usr/bin:/bin", "CODEX_HOME": home]
    child.standardInput = input; child.standardOutput = output; child.standardError = FileHandle.nullDevice
    try child.run()
    let ready = output.fileHandleForReading.readData(ofLength: 1) == Data("R".utf8)
    let executable = try? WorkProcess.exact(child.processIdentifier).executable
    let inspected = executable.flatMap { try? WorkProfileActivity.processUsesWork(pid: child.processIdentifier, root: workRoot, executable: $0) }
    try input.fileHandleForWriting.close()
    child.waitUntilExit()
    return ready && child.terminationStatus == 0 ? inspected : nil
}
check(try syntheticProfile(workRoot + "/codex") == true, "kernel arguments of owned synthetic child identify work without signals")
check(try syntheticProfile("/synthetic/personal/codex") == false, "kernel arguments distinguish an owned personal fixture")

// Progress window text: read-only view of the run's own files.
func progress(_ phase: String?, review: Bool = false, launcher: Bool = false, alive: Bool = true, error: String? = nil, autoOpen: String? = nil) -> WorkUpdateProgress {
    .describe(phase: phase, reviewWritten: review, launcherRunning: launcher, runnerAlive: alive, lastCheck: "12 checks passed", error: error, autoOpen: autoOpen)
}
check(progress(nil).step == 1 && !progress(nil).finished, "progress: before the first record")
check(progress("testing").step == 2 && progress("testing").text.contains("12 checks passed"), "progress: tests show the latest check line")
check(progress("awaiting-compatibility-review").step == 3, "progress: review record pending")
check(progress("awaiting-compatibility-review", review: true, launcher: true).text.contains("Cmd-Q"), "progress: waiting for the launcher to close")
check(progress("awaiting-compatibility-review", review: true).step == 4 && !progress("awaiting-compatibility-review", review: true).finished, "progress: replacing")
check(progress("installed", alive: false).finished && progress("installed", alive: false).text.hasPrefix("완료"), "progress: installed is final")
check(!progress("installed", autoOpen: "pending").finished, "progress: wait while auto open is being requested")
check(progress("installed", alive: false, autoOpen: "pending").finished && progress("installed", alive: false, autoOpen: "pending").text.contains("확인"), "progress: dead runner does not assert launch")
check(progress("installed", autoOpen: "requested").finished && progress("installed", autoOpen: "requested").text.contains("요청"), "progress: request is not a successful launch")
check(progress("installed", autoOpen: "failed").finished && progress("installed", autoOpen: "failed").text.contains("직접"), "progress: failed request retains installation and offers manual path")
check(progress("blocked-install", alive: false, error: "아이콘").text.contains("blocked-install") && progress("blocked-install", alive: false, error: "아이콘").text.contains("아이콘"), "progress: blocked shows the reason")
check(progress("testing", alive: false).finished && progress("testing", alive: false).text.contains("결과 기록 없이"), "progress: a run that vanished is reported, not assumed")
check(progress("recovery-required", alive: false).finished && !progress("recovery-required", alive: false).text.contains("그대로"), "progress: partial publication requires recovery")
check(!progress(nil, alive: false).text.contains("그대로"), "progress: missing result never claims unchanged installation")
check(progress("preflight").text.contains("빌드 전"), "progress: early preflight is visible")
print("Work update checks passed: \(checks)")
