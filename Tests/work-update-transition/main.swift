import Foundation
import Darwin

// Synthetic fixture only: no official app, installed launcher or work profile is read.
// Cross-language fixture: consume the token produced by the Python updater, without launching any app.
if CommandLine.arguments.count == 7 && CommandLine.arguments[1] == "--consume-auto-fixture" {
    do {
        let args = CommandLine.arguments
        let receiptData = try Data(contentsOf: URL(fileURLWithPath: args[2]))
        let receipt = try JSONSerialization.jsonObject(with: receiptData) as! [String: Any]
        let evidence = WorkDailyReplacementEvidence(receiptPath: args[2], receiptSHA256: dailyDataDigest(receiptData),
            fromManifestSHA256: receipt["fromManifestSHA256"] as! String, toManifestSHA256: receipt["toManifestSHA256"] as! String)
        _ = try WorkUpdateAutoOpen.consume(nonce: args[5], evidence: evidence, reviewID: args[3],
                                          launcherSHA256: args[4], now: Date(timeIntervalSince1970: Double(args[6])!))
        exit(0)
    } catch { fputs("fixture rejected: \(error)\n", stderr); exit(1) }
}

var checks = 0
func check(_ value: @autoclosure () throws -> Bool, _ label: String) {
    checks += 1
    if (try? value()) != true { print("실패: " + label); exit(1) }
}
func rejected(_ label: String, _ action: () throws -> Void) {
    checks += 1
    do { try action(); print("실패: " + label); exit(1) } catch {}
}
let t0 = Date(timeIntervalSince1970: 1_790_000_000)
let (toolA, toolB, toolC) = (String(repeating: "a", count: 64), String(repeating: "b", count: 64), String(repeating: "c", count: 64))
let owner = UUID(), boot = UUID().uuidString
let roots = Dictionary(uniqueKeysWithValues: ["", "codex", "desktop", "cwd", "control"].enumerated().map {
    ($0.element, WorkDirectory(device: 1, inode: UInt64($0.offset + 1)))
})
func target(_ fingerprint: String, _ at: Date) -> AppInitialTrialPlan {
    AppInitialTrialPlan(requestID: UUID(), requestedAt: at, domain: .synthetic, root: "/synthetic/work",
        bundlePath: "/synthetic/App.app", executablePath: "/synthetic/App.app/Contents/MacOS/App",
        appVersion: fingerprint, appBuild: "1", appFingerprint: fingerprint,
        cliExecutablePath: "/synthetic/App.app/Contents/MacOS/cli", cliVersion: "fake", cliBuild: "1", cliFingerprint: "fake")
}
let fm = FileManager.default
let fixture = fm.currentDirectoryPath + "/.test-data/work-update-transition-" + UUID().uuidString
try fm.createDirectory(atPath: fixture, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
defer { try? fm.removeItem(atPath: fixture) }
let store = try PrivateStore(root: fixture)

// Completed synthetic setup on v1, the same shape the production setup record has.
let setupPlan = target("v1", t0)
let setup = WorkSetupCoordinator.synthetic(store: store, now: { t0 })
try setup.initialize(plan: setupPlan, approvedAt: t0)
for _ in 0..<2 {
    let receipt = try setup.submit(plan: setupPlan, approval: t0, inspect: {
        WorkSetupVerification(plan: setupPlan, checkedAt: t0, toolFingerprint: toolA, strictIdentityAndPinsVerified: true)
    }, open: { AppInitialTrialReceipt(plan: setupPlan, instanceToken: UUID(), pid: 123, launchedAt: t0, source: .newLaunchCompletion) })
    try setup.report(receipt: receipt, account: .confirmed, personal: .unchanged)
    try setup.exit(AppInitialTrialTerminationReceipt(instance: receipt, observedAt: t0, mainAppExitObservedAfterQuitIntent: true))
}
check(try store.read().workSetup?.completed == true, "합성 setup 완료")

var clock = t0.addingTimeInterval(10)
let daily = WorkDailyCoordinator.synthetic(store: store, now: { clock })
func tick() -> Date { clock = clock.addingTimeInterval(1); return clock }
@discardableResult
func visit(_ fingerprint: String, tool: String, finish: Bool = true, account: AppTrialManualAccount = .confirmed) throws -> UUID {
    let plan = target(fingerprint, tick())
    let submitted = try daily.submit(plan: plan, scope: .acceptance, accepted: true, toolFingerprint: tool, directories: roots,
        owner: owner, bootSession: boot, inspect: {},
        open: { _ in AppInitialTrialReceipt(plan: plan, instanceToken: UUID(), pid: 123, launchedAt: clock, source: .newLaunchCompletion) },
        bind: { receipt in WorkProcess(pid: receipt.pid, uid: getuid(), startSeconds: 1, startMicroseconds: 2, executable: receipt.plan.executablePath) })
    let id = submitted.attemptID
    try daily.transaction { try $0.heartbeat(id, owner: owner, bootSession: boot, now: tick()) }
    try daily.transaction { try $0.report(id, account: account, personal: .unchanged, projectsConnected: true, now: tick()) }
    if finish {
        try daily.transaction { try $0.quitIntent(id, owner: owner, bootSession: boot, now: tick()) }
        try daily.transaction { try $0.exit(id, generation: submitted.generation, owner: owner, bootSession: boot, now: tick()) }
    }
    return id
}
func begin(_ fingerprint: String, tool: String, reviewID: String? = nil, consent: Bool = true, consentAge: TimeInterval = 0,
           directories: [String: WorkDirectory] = roots, inspect: () throws -> Void = {}) throws -> WorkDailyUpdateTransition {
    let plan = target(fingerprint, tick().addingTimeInterval(-consentAge))
    return try daily.beginUpdate(plan: plan, accepted: consent, consentAt: plan.requestedAt, toolFingerprint: tool,
        directories: directories, reviewID: reviewID, replacement: nil, inspect: inspect)
}
let review = "work-update-" + String(repeating: "0", count: 32)
let dailyPath = fixture + "/work-daily.json"
func rewriteDaily(_ change: (inout [String: Any]) -> Void) throws -> Data {
    let original = try Data(contentsOf: URL(fileURLWithPath: dailyPath))
    var update = try JSONSerialization.jsonObject(with: original) as! [String: Any]
    var fields = update["update"] as! [String: Any]
    change(&fields)
    update["update"] = fields
    try JSONSerialization.data(withJSONObject: update).write(to: URL(fileURLWithPath: dailyPath))
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: dailyPath)
    return original
}
func restoreDaily(_ original: Data) throws {
    try original.write(to: URL(fileURLWithPath: dailyPath))
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: dailyPath)
}
func archives() throws -> [String] { try fm.contentsOfDirectory(atPath: fixture).filter { $0.hasPrefix("work-daily-history-") }.sorted() }

try visit("v1", tool: toolA); try visit("v1", tool: toolA)
check(try daily.read().acceptedCount == 2 && daily.read().grant == nil, "기존 구간: 성공 2회, 일상 허용 없음")
let pendingID = try visit("v1", tool: toolA, finish: false)
rejected("미해결 실행 중 전환 차단") { _ = try begin("v1", tool: toolB) }
_ = try daily.transaction { $0.attempts.removeLast() } // fixture only: drop the open visit to continue
check(try daily.read().attempts.allSatisfy { $0.id != pendingID }, "fixture 정리")

let before = try Data(contentsOf: URL(fileURLWithPath: dailyPath))
let newBoot = UUID().uuidString
let anchoredRoots = roots.mapValues { WorkDirectory(device: 2, inode: $0.inode, volumeUUID: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!) }
// Exercise the real transition on a copy, preserving the original archive bytes.
let reanchorDir = fixture + "/reanchor"
try fm.createDirectory(atPath: reanchorDir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
for name in ["state.json", "work-daily.json"] { try fm.copyItem(atPath: fixture + "/" + name, toPath: reanchorDir + "/" + name) }
let reanchor = WorkDailyCoordinator.synthetic(store: try PrivateStore(root: reanchorDir), now: { clock })
func anchor(_ roots: [String: WorkDirectory] = anchoredRoots, accepted: Bool = true, bootSession: String = newBoot) throws -> WorkDailyUpdateTransition {
    let plan = target("v1", clock)
    return try reanchor.beginUpdate(plan: plan, accepted: true, consentAt: clock, toolFingerprint: toolB,
        directories: roots, reviewID: nil, replacement: nil, directoryRebindAccepted: accepted, bootSession: bootSession, inspect: {})
}
rejected("기존 기록 재연결은 명시적 동의 필요") { _ = try anchor(accepted: false) }
rejected("같은 부팅 중 장치 번호 변경은 재연결 불가") { _ = try anchor(bootSession: boot) }
var replacedAnchor = anchoredRoots; replacedAnchor["desktop"] = WorkDirectory(device: 2, inode: 999, volumeUUID: anchoredRoots["desktop"]!.volumeUUID)
rejected("inode가 바뀐 폴더는 동의해도 재연결 불가") { _ = try anchor(replacedAnchor) }
check(try Data(contentsOf: URL(fileURLWithPath: reanchorDir + "/work-daily.json")) == before, "재연결 거부 시 원본 기록 유지")
let anchored = try anchor()
check(try reanchor.read().update?.previousDirectories == roots, "재연결 후 이전 식별자 보존")
check(try Data(contentsOf: URL(fileURLWithPath: reanchorDir + "/work-daily-history-" + anchored.previousArchiveID.uuidString + ".json")) == before, "재연결 시 이전 기록 바이트 보존")
var anchoredState = try reanchor.read()
let remountedRoots = anchoredRoots.mapValues { WorkDirectory(device: 3, inode: $0.inode, volumeUUID: $0.volumeUUID) }
let remountedPlan = target("v1", clock)
check(anchoredState.directoryStatus(remountedRoots, bootSession: newBoot) == "unchanged", "설치 사전 검사는 UUID가 같으면 재마운트 허용")
let otherVolume = remountedRoots.mapValues { WorkDirectory(device: $0.device, inode: $0.inode, volumeUUID: UUID()) }
check(anchoredState.directoryStatus(otherVolume, bootSession: newBoot) == "blocked", "설치 사전 검사는 다른 볼륨 차단")
check(try daily.read().directoryStatus(anchoredRoots, bootSession: newBoot) == "confirmation-required", "설치 사전 검사는 기존 기록 재연결 동의를 요구")
_ = try anchoredState.reserve(plan: remountedPlan, scope: .acceptance, consentAccepted: true, toolFingerprint: toolB,
    directories: remountedRoots, owner: owner, bootSession: UUID().uuidString, now: clock)
check(try WorkDailyState.decode(JSONEncoder().encode(anchoredState), now: clock).pending, "UUID 기록은 다음 재부팅 뒤에도 예약·저장 가능")
var nullVolume = try JSONSerialization.jsonObject(with: JSONEncoder().encode(anchoredState)) as! [String: Any]
var nullAttempts = nullVolume["attempts"] as! [[String: Any]]
var nullDirectories = nullAttempts[0]["directories"] as! [String: [String: Any]]
nullDirectories["desktop"]!["volumeUUID"] = NSNull()
nullAttempts[0]["directories"] = nullDirectories; nullVolume["attempts"] = nullAttempts
rejected("UUID null로 기존 형식으로 낮추는 기록 거부") { _ = try WorkDailyState.decode(JSONSerialization.data(withJSONObject: nullVolume), now: clock) }
let reanchorPath = reanchorDir + "/work-daily.json"
let reanchorBytes = try Data(contentsOf: URL(fileURLWithPath: reanchorPath))
var forgedReanchor = try JSONSerialization.jsonObject(with: reanchorBytes) as! [String: Any]
var forgedUpdate = forgedReanchor["update"] as! [String: Any]
forgedUpdate["directoryRebindBootSession"] = boot; forgedReanchor["update"] = forgedUpdate
try JSONSerialization.data(withJSONObject: forgedReanchor).write(to: URL(fileURLWithPath: reanchorPath))
rejected("보존본의 부팅 세션과 같은 재연결 증거 위조 거부") { _ = try reanchor.read() }
try reanchorBytes.write(to: URL(fileURLWithPath: reanchorPath))
rejected("동의 취소 시 전환 없음") { _ = try begin("v1", tool: toolB, consent: false) }
rejected("120초 지난 동의 거부") { _ = try begin("v1", tool: toolB, consentAge: 121) }
rejected("같은 런처·같은 버전은 전환 대상 아님") { _ = try begin("v1", tool: toolA) }
rejected("버전 변경 없는 검토 ID 거부") { _ = try begin("v1", tool: toolB, reviewID: review) }
rejected("검토 없는 버전 변경 거부") { _ = try begin("v2", tool: toolB) }
rejected("잘못된 검토 ID 거부") { _ = try begin("v2", tool: toolB, reviewID: "work-update-x") }
var changedRoots = roots; changedRoots["desktop"] = WorkDirectory(device: 1, inode: 99)
rejected("업무 root 교체 시 전환 거부") { _ = try begin("v1", tool: toolB, directories: changedRoots) }
rejected("최종 공식 앱·도구 검사 실패") { _ = try begin("v1", tool: toolB, inspect: { throw Failure.identityMismatch }) }
check(try Data(contentsOf: URL(fileURLWithPath: dailyPath)) == before && archives().isEmpty, "거부된 전환은 기록·archive를 바꾸지 않음")
rejected("합성 coordinator는 실제 plan 거부") {
    let real = AppInitialTrialPlan.workSetup(requestedAt: clock)
    _ = try daily.beginUpdate(plan: real, accepted: true, consentAt: clock, toolFingerprint: toolB, directories: roots,
                              reviewID: nil, replacement: nil, inspect: {})
}

let autoWithoutGrant = target("v1", tick())
rejected("자동 전환은 잠금 아래에서 기존 허용을 다시 확인") {
    _ = try daily.beginUpdate(plan: autoWithoutGrant, accepted: true, consentAt: clock, toolFingerprint: toolB,
                              directories: roots, reviewID: nil, replacement: nil, requireDirectCarryOver: true, inspect: {})
}
check(try Data(contentsOf: URL(fileURLWithPath: dailyPath)) == before && archives().isEmpty, "자동 전환 거부 시 기록 불변")

// 1) Launcher-only replacement on the same official target.
let first = try begin("v1", tool: toolB)
var state = try daily.read()
check(state.schemaVersion == 2 && state.attempts.isEmpty && state.acceptedCount == 0 && state.grant == nil, "새 구간은 성공 0회·허용 없음")
check(first.reviewID == nil && !first.versionChanged && first.fromToolFingerprint == toolA && first.setupPlan == setupPlan, "런처만 교체된 전환 기록")
check(try archives().count == 1 && Data(contentsOf: URL(fileURLWithPath: fixture + "/work-daily-history-" + first.previousArchiveID.uuidString + ".json")) == before,
      "이전 구간을 바이트 그대로 불변 보존")
check(first.carryOver == nil && state.requiredAcceptances == 2, "일상 허용이 없던 구간 뒤에는 허용 승계 없음: 수용 2회")
let unforged = try rewriteDaily { $0["carryOver"] = true; $0["directCarryOver"] = true }
rejected("허용 없던 이전 구간에 승계 표시 위조 거부") { _ = try daily.read() }
try restoreDaily(unforged)
rejected("이전 런처로 새 구간 실행 불가") { try visit("v1", tool: toolA) }
rejected("이전 성공으로 일상 허용 불가") {
    try daily.transaction { try $0.approveNormal(toolFingerprint: toolB, directories: roots, accepted: true, now: clock) }
}
try visit("v1", tool: toolB)
rejected("새 구간 1회 성공으로 일상 허용 불가") {
    try daily.transaction { try $0.approveNormal(toolFingerprint: toolB, directories: roots, accepted: true, now: clock) }
}
try visit("v1", tool: toolB)
check(try !daily.read().carriesGrant, "승계 표시 없는 구간은 수용 2회만으로는 허용을 넘기지 않음(별도 허용 동의 필요)")
try daily.transaction { try $0.approveNormal(toolFingerprint: toolB, directories: roots, accepted: true, now: tick()) }
check(try daily.read().grant != nil, "새 구간 수용 2회 뒤 별도 일상 허용")

// Directory rebinding keeps the existing one-visit confirmation even with an earlier grant.
let changedRootDir = fixture + "/changed-root"
try fm.createDirectory(atPath: changedRootDir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
for name in try fm.contentsOfDirectory(atPath: fixture) where name.hasSuffix(".json") {
    try fm.copyItem(atPath: fixture + "/" + name, toPath: changedRootDir + "/" + name)
}
let changedRootDaily = WorkDailyCoordinator.synthetic(store: try PrivateStore(root: changedRootDir), now: { clock })
let changedRootPlan = target("v2", tick())
rejected("자동 전환은 폴더 재연결을 승인할 수 없음") {
    _ = try changedRootDaily.beginUpdate(plan: changedRootPlan, accepted: true, consentAt: clock, toolFingerprint: toolC,
        directories: anchoredRoots, reviewID: review, replacement: nil, directoryRebindAccepted: true,
        bootSession: newBoot, requireDirectCarryOver: true, inspect: {})
}
let changedRootUpdate = try changedRootDaily.beginUpdate(plan: changedRootPlan, accepted: true, consentAt: clock,
    toolFingerprint: toolC, directories: anchoredRoots, reviewID: review, replacement: nil,
    directoryRebindAccepted: true, bootSession: newBoot, inspect: {})
check(try changedRootUpdate.carryOver == true && changedRootDaily.read().grant == nil,
      "폴더 재연결은 기존 허용이 있어도 확인 방문 유지")

// 2) Official update: v1 -> v2 directly re-issues daily use after a reviewed edge and consent.
let second = try begin("v2", tool: toolC, reviewID: review)
state = try daily.read()
check(state.grant != nil && state.attempts.isEmpty && state.acceptedCount == 0,
      "검증된 업데이트 동의 직후 확인 방문 없이 일상 허용")
check(state.grant?.acceptedAttemptIDs.isEmpty == true && state.grant?.toolFingerprint == toolC
      && WorkDailyState.sameTarget(state.grant!.plan, target("v2", clock)), "새 허용은 새 버전·런처에 귀속, 성공 횟수 복사 없음")
var normal = state
let normalPlan = target("v2", tick())
_ = try normal.reserve(plan: normalPlan, scope: .normal, consentAccepted: true, toolFingerprint: toolC,
    directories: roots, owner: owner, bootSession: boot, now: clock)
check(normal.pending, "확인·종료 0회 상태에서 바로 일상 실행 가능")
check(WorkUpdateAutoOpen.eligible(prior: state, directories: roots, automatic: true, launcherAlone: true), "기존 허용과 동일 폴더의 자동 설치만 자동 실행")
check(!WorkUpdateAutoOpen.eligible(prior: normal, directories: roots, automatic: true, launcherAlone: true), "미해결 실행이 있으면 자동 실행 차단")
check(!WorkUpdateAutoOpen.eligible(prior: state, directories: anchoredRoots, automatic: true, launcherAlone: true), "폴더가 바뀌면 자동 실행 차단")
check(!WorkUpdateAutoOpen.eligible(prior: WorkDailyState(), directories: roots, automatic: true, launcherAlone: true), "이전 일상 허용 없으면 자동 실행 차단")
check(!WorkUpdateAutoOpen.eligible(prior: state, directories: roots, automatic: false, launcherAlone: true), "수동 설치는 자동 실행 차단")
check(!WorkUpdateAutoOpen.eligible(prior: state, directories: roots, automatic: true, launcherAlone: false), "다른 런처가 실행 중이면 자동 실행 차단")
rejected("실행 중에는 다음 업데이트 차단") {
    try daily.transaction { $0 = normal }
    _ = try begin("v3", tool: toolA, reviewID: review)
}
try restoreDaily(try JSONEncoder().encode(state))
do {
    let bytes = try JSONEncoder().encode(state)
    var object = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
    var grant = object["grant"] as! [String: Any]
    for key in ["toolFingerprint", "directories", "plan"] {
        grant = object["grant"] as! [String: Any]
        let original = grant[key]
        if key == "toolFingerprint" { grant[key] = toolA }
        if key == "directories" { grant[key] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(anchoredRoots)) }
        if key == "plan" { grant[key] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(target("v1", clock))) }
        object["grant"] = grant
        rejected("즉시 승계 허용의 대상 변조 거부: " + key) { _ = try WorkDailyState.decode(JSONSerialization.data(withJSONObject: object), now: clock) }
        grant[key] = original; object["grant"] = grant
    }
    let directFalse = try rewriteDaily { $0["directCarryOver"] = false }
    rejected("즉시 승계 표시 false 거부") { _ = try daily.read() }
    try restoreDaily(directFalse)
}
// Old carry-over records remain readable and still require their one confirmed visit.
var legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as! [String: Any]
var legacyUpdate = legacy["update"] as! [String: Any]
legacyUpdate["directCarryOver"] = nil; legacy["update"] = legacyUpdate; legacy["grant"] = nil
try restoreDaily(JSONSerialization.data(withJSONObject: legacy))
state = try daily.read()
check(second.versionChanged && second.reviewID == review && second.setupPlan == setupPlan && state.grant == nil && state.acceptedCount == 0,
      "버전 업데이트 구간: 검토 ID 기록, 허용 자체는 넘어오지 않음")
check(second.carryOver == true && state.requiredAcceptances == 1, "직전 구간에 일상 허용이 있으면 확인 1회로 허용 승계")
rejected("승계 구간도 확인 전에는 일상 허용 불가") {
    try daily.transaction { try $0.approveNormal(toolFingerprint: toolC, directories: roots, accepted: true, now: clock) }
}
rejected("이전 버전 target으로 실행 불가") { try visit("v1", tool: toolC) }
rejected("일상 범위 실행 불가") {
    let plan = target("v2", tick())
    _ = try daily.submit(plan: plan, scope: .normal, accepted: true, toolFingerprint: toolC, directories: roots, owner: owner,
        bootSession: boot, inspect: {}, open: { _ in throw Failure.io }, bind: { _ in throw Failure.io })
}
try visit("v2", tool: toolC)
check(try daily.read().acceptedCount == 1, "새 버전 수용 진행")
var carried = try daily.read()
try carried.approveNormal(toolFingerprint: toolC, directories: roots, accepted: true, now: tick())
check(carried.grant?.acceptedAttemptIDs.count == 1 && carried.valid(now: clock), "승계 구간은 확인 1회 뒤 일상 허용")
// An update after the confirmed visit but before the next launch (which issues the grant) still carries over.
let earnedDir = fixture + "/earned"
try fm.createDirectory(atPath: earnedDir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
for name in try fm.contentsOfDirectory(atPath: fixture) where name.hasSuffix(".json") {
    try fm.copyItem(atPath: fixture + "/" + name, toPath: earnedDir + "/" + name)
}
let earnedDaily = WorkDailyCoordinator.synthetic(store: try PrivateStore(root: earnedDir), now: { clock })
check(try earnedDaily.read().carriesGrant && earnedDaily.read().grant == nil, "확인을 마치고 아직 열지 않은 승계 구간은 허용을 넘길 수 있음")
let earnedPlan = target("v2", tick())
let relaunch = try earnedDaily.beginUpdate(plan: earnedPlan, accepted: true, consentAt: earnedPlan.requestedAt, toolFingerprint: toolA,
                                           directories: roots, reviewID: nil, replacement: nil, inspect: {})
check(try relaunch.carryOver == true && earnedDaily.read().grant != nil, "이전 형식에서 확인 완료한 허용도 다음 업데이트에 즉시 승계")
let legacySegment = try rewriteDaily { $0["carryOver"] = nil }
check(try daily.read().requiredAcceptances == 2, "승계 표시가 없던 이전 형식 구간은 그대로 읽고 수용 2회 유지")
try restoreDaily(legacySegment)
_ = try rewriteDaily { $0["carryOver"] = false }
rejected("승계 표시 false 형식 거부") { _ = try daily.read() }
try restoreDaily(legacySegment)

// Archive integrity is re-verified on every read.
let archivePath = fixture + "/work-daily-history-" + second.previousArchiveID.uuidString + ".json"
let archived = try Data(contentsOf: URL(fileURLWithPath: archivePath))
try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: archivePath)
try Data(archived.dropLast()).write(to: URL(fileURLWithPath: archivePath))
rejected("변조된 이전 구간 archive 거부") { _ = try daily.read() }
try archived.write(to: URL(fileURLWithPath: archivePath))
check(try daily.read().acceptedCount == 1, "원래 archive 복원 시 다시 읽기")
var object = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: dailyPath))) as! [String: Any]
var update = object["update"] as! [String: Any]
update["inheritedGrant"] = true
object["update"] = update
rejected("전환 기록의 알 수 없는 필드 거부") { _ = try WorkDailyState.decode(JSONSerialization.data(withJSONObject: object), now: clock) }
var schema1 = object; schema1["schemaVersion"] = 1
rejected("schema와 전환 종류 불일치 거부") { _ = try WorkDailyState.decode(JSONSerialization.data(withJSONObject: schema1), now: clock) }

// A rejected account report blocks any further transition.
let mismatch = try visit("v2", tool: toolC, finish: false, account: .mismatch)
rejected("다른 계정 보고 뒤 종료 준비 거부") { try daily.transaction { try $0.quitIntent(mismatch, owner: owner, bootSession: boot, now: tick()) } }
try daily.transaction {
    try $0.exit(mismatch, generation: WorkProcess(pid: 123, uid: getuid(), startSeconds: 1, startMicroseconds: 2,
        executable: "/synthetic/App.app/Contents/MacOS/App"), owner: owner, bootSession: boot, now: tick())
}
check(try !daily.read().pending, "거부 보고 방문도 종료 관측")
rejected("다른 계정 보고 뒤 전환 차단") { _ = try begin("v3", tool: toolA, reviewID: review) }

// Update before the first launcher visit: no work-daily record yet, the completed setup is the segment.
let freshFixture = fixture + "/fresh"
try fm.createDirectory(atPath: freshFixture, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
let freshStore = try PrivateStore(root: freshFixture)
try freshStore.transaction { $0.workSetup = try store.read().workSetup }
let fresh = WorkDailyCoordinator.synthetic(store: freshStore, now: { clock })
func freshBegin(_ replaced: String?) throws -> WorkDailyUpdateTransition {
    let plan = target("v2", tick())
    return try fresh.beginUpdate(plan: plan, accepted: true, consentAt: plan.requestedAt, toolFingerprint: toolC, directories: roots,
                                 reviewID: review, replacement: nil, replacedToolFingerprint: replaced, inspect: {})
}
rejected("교체된 런처를 모르면 첫 방문 전 전환 불가") { _ = try freshBegin(nil) }
let freshUpdate = try freshBegin(toolA)
check(freshUpdate.fromPlan == setupPlan && freshUpdate.fromToolFingerprint == toolA && freshUpdate.versionChanged && freshUpdate.carryOver == nil,
      "첫 방문 전 업데이트는 setup 대상에서 시작, 허용 승계 없음")
check(try fresh.read().acceptedCount == 0 && fresh.read().schemaVersion == 2, "첫 방문 전 전환 뒤 성공 0회")
let freshArchive = try Data(contentsOf: URL(fileURLWithPath: freshFixture + "/work-daily-history-" + freshUpdate.previousArchiveID.uuidString + ".json"))
check(try WorkDailyState.decode(freshArchive, now: clock).attempts.isEmpty, "빈 이전 구간도 불변 보존")
_ = try { () throws -> UUID in
    let plan = target("v2", tick())
    let submitted = try fresh.submit(plan: plan, scope: .acceptance, accepted: true, toolFingerprint: toolC, directories: roots, owner: owner,
        bootSession: boot, inspect: {}, open: { _ in AppInitialTrialReceipt(plan: plan, instanceToken: UUID(), pid: 123, launchedAt: clock, source: .newLaunchCompletion) },
        bind: { receipt in WorkProcess(pid: receipt.pid, uid: getuid(), startSeconds: 1, startMicroseconds: 2, executable: receipt.plan.executablePath) })
    return submitted.attemptID
}()
check(try fresh.read().pending, "새 버전 첫 수용 방문 예약")

// Production pins: only `current` launches; history is read-only.
let now = Date()
let current = AppInitialTrialPlan.workSetup(requestedAt: now)
check(current == .workTarget(WorkAppPins.current, requestedAt: now, requestID: current.requestID) && current.isRecordedWorkPlan, "현재 target")
check(WorkAppPins.history.isEmpty == (WorkAppPins.updateReviewID == nil) && (WorkAppPins.updateEdgeSource == WorkAppPins.history.first || WorkAppPins.updateReviewID == nil),
      "검토 edge는 최신 이력에서만 시작")
let production = WorkDailyUpdateTransition(reviewID: nil, setupPlan: current, fromPlan: current, toPlan: current,
    fromToolFingerprint: toolA, toToolFingerprint: toolB, directories: roots, previousArchiveID: UUID(),
    previousArchiveSHA256: toolC, replacement: nil, approvedAt: now)
check(!production.valid(now: now), "실제 전환에는 검증된 교체 영수증 필수")

// Installed receipt lookup (fixture directory standing in for ~/Applications).
let apps = fixture + "/Applications"
try fm.createDirectory(atPath: apps, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
let destination = apps + "/CodexSplit-work.app"
let reviewBytes = Data("{\"schemaVersion\":1}".utf8)
@discardableResult
func workspace(_ launcher: String, binding: [String: Any]?, receiptMode: Int = 0o600, extra: [String: Any] = [:],
               backup: Bool = true, review: Data = reviewBytes) throws -> String {
    let directory = apps + "/.CodexSplit-work-replacement-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    try fm.createDirectory(atPath: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    if backup { try fm.createDirectory(atPath: directory + "/previous.app", withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]) }
    try review.write(to: URL(fileURLWithPath: directory + "/REVIEW.json"))
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: directory + "/REVIEW.json")
    var receipt: [String: Any] = ["phase": "verified", "backup": directory + "/previous.app", "staging": directory + "/candidate.app",
        "destination": destination, "oldManifest": ["Contents/MacOS/launcher": [toolA, 493]],
        "newManifest": ["Contents/MacOS/launcher": [launcher, 493]], "stateTransitionPerformed": false,
        "fromManifestSHA256": toolA, "toManifestSHA256": toolB]
    receipt.merge(extra) { $1 }
    try JSONSerialization.data(withJSONObject: receipt).write(to: URL(fileURLWithPath: directory + "/RESULT.json"))
    try fm.setAttributes([.posixPermissions: receiptMode], ofItemAtPath: directory + "/RESULT.json")
    if let binding {
        try JSONSerialization.data(withJSONObject: binding).write(to: URL(fileURLWithPath: directory + "/UPDATE.json"))
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: directory + "/UPDATE.json")
    }
    return directory
}
func binding(_ launcher: String, review: Any = NSNull(), mode: String = "reviewed") -> [String: Any] {
    ["schemaVersion": 1, "reviewID": review, "mode": mode, "launcherSHA256": launcher, "toManifestSHA256": toolB, "reviewSHA256": dailyDataDigest(reviewBytes)]
}
func locate(_ launcher: String) throws -> (evidence: WorkDailyReplacementEvidence, reviewID: String?, replacedLauncherSHA256: String, automatic: Bool) {
    try WorkDailyReplacementEvidence.locateInstalled(launcherSHA256: launcher, root: apps, destination: destination)
}
rejected("교체 영수증 없으면 전환 불가") { _ = try locate(toolC) }
try workspace(toolA, binding: binding(toolA)) // the earlier recovery-style receipt for another launcher
try workspace(toolC, binding: binding(toolC), receiptMode: 0o644)
rejected("공개 권한 영수증은 무시") { _ = try locate(toolC) }
try workspace(toolC, binding: binding(toolC), extra: ["rawLog": "x"])
rejected("알 수 없는 영수증 필드는 무시") { _ = try locate(toolC) }
try workspace(toolC, binding: binding(toolC), extra: ["phase": "published"])
rejected("검증 완료 전 영수증은 무시") { _ = try locate(toolC) }
try workspace(toolC, binding: binding(toolC), backup: false)
rejected("백업이 없는 영수증은 무시") { _ = try locate(toolC) }
let restoredWorkspace = try workspace(toolC, binding: binding(toolC))
try Data("{}".utf8).write(to: URL(fileURLWithPath: restoredWorkspace + "/RESTORE.json"))
rejected("복원된 교체 영수증은 무시") { _ = try locate(toolC) }
try workspace(toolC, binding: binding(toolC, review: review))
let found = try locate(toolC)
check(found.reviewID == review && found.evidence.toManifestSHA256 == toolB && found.evidence.receiptPath.hasPrefix(apps)
      && found.replacedLauncherSHA256 == toolA, "정확한 런처의 영수증·검토 ID·교체된 이전 런처")
try workspace(toolC, binding: binding(toolC))
rejected("일치 영수증이 둘이면 차단") { _ = try locate(toolC) }
let reviewed = toolA.replacingOccurrences(of: "a", with: "e")
try workspace(reviewed, binding: binding(reviewed), review: Data("changed".utf8))
rejected("검토 사본 해시 불일치 차단") { _ = try locate(reviewed) }
let boolVersion = toolA.replacingOccurrences(of: "a", with: "f")
var boolBinding = binding(boolVersion); boolBinding["schemaVersion"] = true
try workspace(boolVersion, binding: boolBinding)
rejected("schemaVersion true 거부") { _ = try locate(boolVersion) }
let automaticLauncher = toolB.replacingOccurrences(of: "b", with: "1")
try workspace(automaticLauncher, binding: binding(automaticLauncher, review: review, mode: "automatic"))
check(try locate(automaticLauncher).automatic && !found.automatic, "자동 대응 설치 여부를 구분")
let autoFound = try locate(automaticLauncher)
let autoDirectory = URL(fileURLWithPath: autoFound.evidence.receiptPath).deletingLastPathComponent().path
let initialConsent = Date(timeIntervalSince1970: 1_790_000_000)
func writeAutoApproval(_ nonce: String, changes: [String: Any] = [:], mode: Int = 0o600) throws {
    var value: [String: Any] = ["schemaVersion": 1, "reviewID": review, "receiptSHA256": autoFound.evidence.receiptSHA256,
        "launcherSHA256": automaticLauncher, "consentedAt": initialConsent.timeIntervalSince1970,
        "issuedAt": initialConsent.addingTimeInterval(10).timeIntervalSince1970]
    value.merge(changes) { $1 }
    let path = autoDirectory + "/AUTO-" + nonce + ".json"
    try JSONSerialization.data(withJSONObject: value).write(to: URL(fileURLWithPath: path))
    try fm.setAttributes([.posixPermissions: mode], ofItemAtPath: path)
}
func consumeAuto(_ nonce: String, at: Date = initialConsent.addingTimeInterval(20)) throws -> Date {
    try WorkUpdateAutoOpen.consume(nonce: nonce, evidence: autoFound.evidence, reviewID: review,
                                   launcherSHA256: automaticLauncher, now: at)
}
let validNonce = String(repeating: "a", count: 32)
try writeAutoApproval(validNonce)
check(try consumeAuto(validNonce) == initialConsent.addingTimeInterval(130), "동의는 영수증에 귀속되고 발급 뒤 120초간 유효")
rejected("자동 실행 동의는 한 번만 사용") { _ = try consumeAuto(validNonce) }
for (index, changes) in [
    ["receiptSHA256": toolA], ["launcherSHA256": toolA], ["reviewID": "work-update-" + String(repeating: "f", count: 32)],
    ["schemaVersion": true], ["unexpected": "x"], ["issuedAt": initialConsent.addingTimeInterval(30).timeIntervalSince1970]
].enumerated() {
    let nonce = String(format: "%032x", index + 1)
    try writeAutoApproval(nonce, changes: changes)
    rejected("다른 교체·런처·검토 또는 잘못된 동의 거부") { _ = try consumeAuto(nonce) }
}
let staleNonce = String(repeating: "b", count: 32)
try writeAutoApproval(staleNonce)
rejected("발급 120초 후에는 만료") { _ = try consumeAuto(staleNonce, at: initialConsent.addingTimeInterval(130)) }
let oldNonce = String(repeating: "c", count: 32)
try writeAutoApproval(oldNonce, changes: ["issuedAt": initialConsent.addingTimeInterval(1790).timeIntervalSince1970])
rejected("처음 동의 30분 후에는 만료") { _ = try consumeAuto(oldNonce, at: initialConsent.addingTimeInterval(1800)) }
let publicNonce = String(repeating: "d", count: 32)
try writeAutoApproval(publicNonce, mode: 0o644)
rejected("공개 권한 동의 거부") { _ = try consumeAuto(publicNonce) }
rejected("잘못된 nonce 거부") { _ = try consumeAuto("../RESULT.json") }
let toolOnlyAutomatic = toolB.replacingOccurrences(of: "b", with: "2")
try workspace(toolOnlyAutomatic, binding: binding(toolOnlyAutomatic, mode: "automatic"))
rejected("런처만 교체는 자동 대응 binding 불가") { _ = try locate(toolOnlyAutomatic) }
let unknownMode = toolB.replacingOccurrences(of: "b", with: "3")
try workspace(unknownMode, binding: binding(unknownMode, mode: "skipped"))
rejected("알 수 없는 검토 방식 거부") { _ = try locate(unknownMode) }
try workspace(toolB, binding: nil)
rejected("binding 없는 교체는 차단") { _ = try locate(toolB) }
let other = toolA.replacingOccurrences(of: "a", with: "d")
try workspace(other, binding: binding(other, review: "work-update-bad"))
rejected("잘못된 검토 ID binding 차단") { _ = try locate(other) }
print("\(checks)개 업데이트 전환 검사 통과 (합성 데이터만 사용)")
