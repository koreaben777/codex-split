import Foundation
import AppKit

func submitWithinConsent<T>(expiresAt: Date, now: () -> Date, finalCheck: () throws -> Void,
                            submit: () throws -> T) throws -> T {
    try finalCheck()
    guard now() < expiresAt else { throw Failure.approvalRequired }
    return try submit()
}

// One official-app launch target. Neither a plan nor its receipt is login consent or normal-use approval.
struct AppInitialTrialPlan: Codable, Equatable {
    let requestID: UUID
    let requestedAt: Date
    let domain: AppEvidenceDomain
    let root: String
    let bundlePath: String
    let executablePath: String
    let appVersion: String
    let appBuild: String
    let appFingerprint: String
    let cliExecutablePath: String
    let cliVersion: String
    let cliBuild: String
    let cliFingerprint: String
    static func workTarget(_ pins: WorkAppPins, requestedAt: Date, requestID: UUID = UUID()) -> Self {
        Self(requestID: requestID, requestedAt: requestedAt, domain: .production, root: CodexSplitPaths.workRoot,
            bundlePath: CodexSplitPaths.officialBundle, executablePath: CodexSplitPaths.officialExecutable,
            appVersion: pins.appVersion, appBuild: pins.appBuild, appFingerprint: pins.appFingerprint,
            cliExecutablePath: CodexSplitPaths.officialCLI,
            cliVersion: pins.cliVersion, cliBuild: pins.cliBuild, cliFingerprint: pins.cliFingerprint)
    }
    // The only work target that may be launched.
    static func workSetup(requestedAt: Date, requestID: UUID = UUID()) -> Self {
        workTarget(WorkAppPins.current, requestedAt: requestedAt, requestID: requestID)
    }
    // Previously approved targets: preserved records stay readable, never launchable.
    var isHistoricalWorkPlan: Bool {
        domain == .production && WorkAppPins.history.contains { self == .workTarget($0, requestedAt: requestedAt, requestID: requestID) }
    }
    var isRecordedWorkPlan: Bool { self == .workSetup(requestedAt: requestedAt, requestID: requestID) || isHistoricalWorkPlan }
    var isPinnedProductionPlan: Bool { self == .workSetup(requestedAt: requestedAt, requestID: requestID) }
}
// Exact official identities. A candidate changes only the managed block below, in an
// isolated copy (scripts/update-work.py); the edge it adds still needs a verified
// replacement receipt, the user's consent and two new acceptance visits.
struct WorkAppPins: Equatable {
    let appVersion: String
    let appBuild: String
    let appFingerprint: String
    let cliVersion: String
    let cliBuild: String
    let cliFingerprint: String
    let resourcesSHA256: String
    // BEGIN update-work managed pins
    static let current: Self = Self(appVersion: "26.1212.32238", appBuild: "41890", appFingerprint: "572fd016916c5b8ddd25565f89e02430649b8f1dc8be55b11e4bc0fd9a2c19ba", cliVersion: "0.178.0-alpha.5", cliBuild: "1", cliFingerprint: "3b5d27fa797887349bf144e55dfcd1529edb0aee72f073d0f0ec1afacc7a8b56", resourcesSHA256: "2039e630e0478e900e0a8ae00306ef03118d775a2092292279ca840ebbe6f8ca")
    static let history: [Self] = [
        Self(appVersion: "26.1212.21740", appBuild: "41015", appFingerprint: "e45b8f16cee95b844b841b895f08e4fef2b3ea6c2732378880209575f27a6bcd", cliVersion: "0.178.0-alpha.5", cliBuild: "1", cliFingerprint: "3b5d27fa797887349bf144e55dfcd1529edb0aee72f073d0f0ec1afacc7a8b56", resourcesSHA256: "51a569e4bc9be31730acab40f443b1898481d5dce136a3897176fe953a738773"),
        Self(appVersion: "26.1209.41427", appBuild: "40556", appFingerprint: "ae19e61aa40f15481bc7dc6988f3e80807bb0c712a3c04b278824ed8e3bf822f", cliVersion: "0.177.4", cliBuild: "1", cliFingerprint: "f991064ea7a2557d663c68eacc5767a18cf5022217b7e2e0f3d30babcef99b9a", resourcesSHA256: "5263f5ab0f2f08a8648e47b3b80adeada62d7718b75d894d4cca9b9044e5e86e"),
        Self(appVersion: "26.1201.41126", appBuild: "33981", appFingerprint: "4e557f254264da63f3d2a4925a399bab646bd1a2cb875cd8556087e65ba9f347", cliVersion: "0.174.0-alpha.17", cliBuild: "1", cliFingerprint: "fc619f029971ada5ad68194b4fef0155f84d08d24378d8e07fde30ebf240ca30", resourcesSHA256: "05840a4e07133d80d22cb1653841c1679c903090bd230d0f59f523f0be1541ce"),
        Self(appVersion: "26.1123.101703", appBuild: "33106", appFingerprint: "1f9408c4187afaa9429ea888885b2cec55e58e0dc3ff1e0c7d52084caa51c238", cliVersion: "0.173.0-alpha.4.1", cliBuild: "1", cliFingerprint: "07d2b5b341ca6ec990d603d0ad616dfb7722c59e04bdc8bcce0de254ba089f38", resourcesSHA256: "8d05f03fdb181ba648e84dd6f28f8d4dd6a36f6bf6a9d250ec9cd9630c70718b"),
        Self(appVersion: "26.1120.50957", appBuild: "30866", appFingerprint: "c49bb4b804df9c86003d898c9ea13612af5e91599072e174300c959bff912be2", cliVersion: "0.171.0-alpha.13.2", cliBuild: "1", cliFingerprint: "e1c3d034b7fd295d160d6ab412357f9c54241c8ed7a2a861f4730b8a4dd88ddb", resourcesSHA256: "c6488597167abbbeff5a2422cdbe63f7466143b9770a224c9bc6ac2168631f13"),
        Self(appVersion: "26.1120.41243", appBuild: "30607", appFingerprint: "cefff82172976b762444656e45f03f66b76ba3718bdc2c83ac6ee3123251fa6d", cliVersion: "0.171.0-alpha.13.2", cliBuild: "1", cliFingerprint: "e1c3d034b7fd295d160d6ab412357f9c54241c8ed7a2a861f4730b8a4dd88ddb", resourcesSHA256: "e60f32facfaebf94310f18b95e4883799506541356204b9589ac373e192897e6"),
        Self(appVersion: "26.1117.41037", appBuild: "29803", appFingerprint: "8121b5260ee7b5accc840a872c6d43ccb066e0a673be3501d47f8bcb75bd6316", cliVersion: "0.171.0-alpha.13", cliBuild: "1", cliFingerprint: "3b6d00deea5fabc50ad34be1872b8e4ead1638d23c68fabb7837edc07f0cf1e0", resourcesSHA256: "b9e516de7c5ef608bf83a6313c815f5a7ef8819e4f08aef04c69744ecfc59cf8"),
        Self(appVersion: "26.1111.71704", appBuild: "29030", appFingerprint: "2ab4ecacdc858968d59b5c2663b420b9c1bc2bc9224a5c196068ce1132e86ca7", cliVersion: "0.169.1", cliBuild: "1", cliFingerprint: "f69d8040091fc4997fb37e7f5ada428ec2fd06656b66ff5a72b31e12e0e67c20", resourcesSHA256: "10efb2dd0d46bdc11efe687fbb5cc8cdb89dd4f3be24c509f5c9a18fec13f37a"),
        Self(appVersion: "26.1111.71025", appBuild: "28661", appFingerprint: "00305cecf34970bd6fffcd108812bb88888fbb89447ffb7d3bf966a43319a13f", cliVersion: "0.169.0-alpha.11.1", cliBuild: "1", cliFingerprint: "3ea20787e106af94573d3d6c19480aed93a1334b0dd32b6b04e2f780ce82cf4b", resourcesSHA256: "8e84a27e1cade4406a60854d2ae850e330d1de5c3dab5627b2a95c76fe685284"),
        Self(appVersion: "26.1111.21308", appBuild: "27194", appFingerprint: "7f12ca78e61eaf7b4ed6439de80f5848182c08b64552d87979fbfa57a07c099f", cliVersion: "0.169.0-alpha.11.1", cliBuild: "1", cliFingerprint: "3ea20787e106af94573d3d6c19480aed93a1334b0dd32b6b04e2f780ce82cf4b", resourcesSHA256: "64782f30d783c24eb483e92f9a2e884ada6d24dc105fc27659ba16e073da145c"),
        Self(appVersion: "26.1106.51428", appBuild: "26605", appFingerprint: "7efa7738eb06887f95f3b915c085a7a228c437119a1fedaaa7d01c92687cff78", cliVersion: "0.167.0-alpha.4.1", cliBuild: "1", cliFingerprint: "7cb8700a47be3c81bb3c5efbf2d2adc716ce3db4806e9dc992f2925f78b2b194", resourcesSHA256: "3695c17edcab8d66c1e5f2faa03e07826a59a39bf78b369ec87854547d4843c1"),
        Self(appVersion: "26.1103.60933", appBuild: "25894", appFingerprint: "75d42141ee272cd9a3905b04a2009318fa89730becfd8e8af840f5d994f907ad", cliVersion: "0.167.0-alpha.3.2", cliBuild: "1", cliFingerprint: "a636331ed87605efc4cf84028ac2884a75363f9d10ead63cffb57ea0016d486e", resourcesSHA256: "a77588b2dcfa9b394d722dd8c2c8b13d3a09bacd49c839cc715245742dba6048"),
        Self(appVersion: "26.1103.41825", appBuild: "25679", appFingerprint: "d466272a55808ce78c2b5c75521757c900153dd55ff4c31dbe711e1dea2ec126", cliVersion: "0.167.0-alpha.3.2", cliBuild: "1", cliFingerprint: "a636331ed87605efc4cf84028ac2884a75363f9d10ead63cffb57ea0016d486e", resourcesSHA256: "766faa8a3da8f6d6902c751d5b6b29395a6c5bf3c966ef7f8ca3f629d931df85"),
        Self(appVersion: "26.1103.31037", appBuild: "25241", appFingerprint: "edd4c7985f825e6c5a8d2cadea7ada9b12b3e87d9760d43e39195d2eab4bc05f", cliVersion: "0.167.0-alpha.3.2", cliBuild: "1", cliFingerprint: "a636331ed87605efc4cf84028ac2884a75363f9d10ead63cffb57ea0016d486e", resourcesSHA256: "57602118a9890cb62ddfa750996e41440396d0aac2725b6837b5391305c78acf"),
        Self(appVersion: "26.1029.61003", appBuild: "24614", appFingerprint: "e25946854a71aa4ccc6d5dc3d28b22e65c6882bfc28fbb3f10dc809e262b865d", cliVersion: "0.166.0-alpha.6", cliBuild: "1", cliFingerprint: "508388df35319042107560d095b271a98a512f59a542848c908b23ed1bad4b44", resourcesSHA256: "0c951258b7ab381ec601045ffb02159e53f424548dda18e6a4dcfd126557383b"),
        Self(appVersion: "26.1027.61615", appBuild: "24141", appFingerprint: "b3783838c86c3124d4b0fd5fa5c2d2fca327b4b4f52c7c7c369df25cfa879509", cliVersion: "0.166.0-alpha.5.1", cliBuild: "1", cliFingerprint: "58a91f6ea19bea477ae3a2ec48d619f0039afe75d3476260747e11d201fa7cea", resourcesSHA256: "bb88615052255e79b5977885f9a0cc212c268589587c79d4d3b7c4b46e881a95"),
        Self(appVersion: "26.1027.51404", appBuild: "23880", appFingerprint: "0c1cb804f8858c8ab059a26a1640b9a66c9a5071c48f39d6618e8698da370b56", cliVersion: "0.166.0-alpha.5.1", cliBuild: "1", cliFingerprint: "58a91f6ea19bea477ae3a2ec48d619f0039afe75d3476260747e11d201fa7cea", resourcesSHA256: "52e0a65f9fea51f4287bbd98c63343761f9424517bb793652bb554764bc0bcc8"),
        Self(appVersion: "26.1027.30824", appBuild: "22943", appFingerprint: "df23c13298327375ad613bb43d69dab6706591898a026e223316763b0ad7b069", cliVersion: "0.166.0-alpha.5.1", cliBuild: "1", cliFingerprint: "58a91f6ea19bea477ae3a2ec48d619f0039afe75d3476260747e11d201fa7cea", resourcesSHA256: "36bf3d2b35e95e11852074b9ca9459b89efbecd6b8311345d060cf66de8f0ba6"),
        Self(appVersion: "26.1023.51421", appBuild: "22530", appFingerprint: "44342669fea068c3d335eff7cc40ee110b34fa4ff3570bb03cc507bd73fe980d", cliVersion: "0.165.0-alpha.1.2", cliBuild: "1", cliFingerprint: "d84a54b031085f01e3ad915ea7c72ebea4dcf69e90f0d1e0e4a637e8280991d2", resourcesSHA256: "1c8ef1bef66e5fc416ae66eff8e6529972aa3601e27a1c7b5f61d6a292b957d3"),
        Self(appVersion: "26.1023.50603", appBuild: "22391", appFingerprint: "61d8e02c720cebc30bd30cd554efb645ac0a04a46cb0daaa929cb73c8e27bbf7", cliVersion: "0.165.0-alpha.1.2", cliBuild: "1", cliFingerprint: "d84a54b031085f01e3ad915ea7c72ebea4dcf69e90f0d1e0e4a637e8280991d2", resourcesSHA256: "94a7fac7fdf222261170204df0406249822431cf4db3627d5524b6ba033ce3e6"),
        Self(appVersion: "26.1021.31345", appBuild: "21828", appFingerprint: "5b6bb3455461d82b61cbdfd6bf3c0cfc01e84fee502d6f455f22ba7fff0fa3d9", cliVersion: "0.164.0-alpha.11.1", cliBuild: "1", cliFingerprint: "a04752e4d46a4d89e53e6f61c59c5349a638c8ce172ffbf391fd482b4d902a4e", resourcesSHA256: "130145706a912db74e4d260ad7538f10f1e05e88af955f9afba42cdf01e64606"),
        Self(appVersion: "26.1016.62342", appBuild: "21477", appFingerprint: "5b6c523124bb0eff3e0003ac3801069a39b6650cd55b0369b24421c01bdb4ef8", cliVersion: "0.163.0-alpha.11.2", cliBuild: "1", cliFingerprint: "248ff9873b6fb35124a86bdffa013a09e1bd17f106385124e3dda73e9eb157ad", resourcesSHA256: "5b5cf52887cfd4de19cb5862155a8ef6cf58830c0a2fc592b72060cfcc3be869"),
        Self(appVersion: "26.1016.51333", appBuild: "21161", appFingerprint: "e6b318af4339dbfff272513a4da44ae1b5f76da6b26166f00f7e960a5eb2c1c4", cliVersion: "0.163.0-alpha.11", cliBuild: "1", cliFingerprint: "8a6dc3938a2f5d30cc19c50b9ccad83a5aa2ca4a2e3411665430bb78a917220a", resourcesSHA256: "9d0260dd37f9c45546d5a89d9d782b8362c9957b70b992e2c3f91df60a046b07"),
        Self(appVersion: "26.1013.40934", appBuild: "20770", appFingerprint: "0e00971d153a24b34bcba44fce1253d1a68573e09441bb7717585094227966b4", cliVersion: "0.163.0-alpha.10.2", cliBuild: "1", cliFingerprint: "1afb28c01d7d49e892bd75f11076b10f1451e34e0ee308a95e5ab7f69f9c84fe", resourcesSHA256: "5ddc4e48259aa6f979e04529b1a5a4ae54b0f5c4ad6db5c6e004924c10916ddb"),
        Self(appVersion: "26.1007.71326", appBuild: "20398", appFingerprint: "239db1b91fbac28c04c96f19ec9ccfda4fb3c9912a2607b50ffc4591233b552a", cliVersion: "0.162.0-alpha.17.2", cliBuild: "1", cliFingerprint: "0d5ac7aae20c4eda6242428d5e218c55ba96d8763fda2a271088ff37104b9d28", resourcesSHA256: "2f231a64e6dd30111bcd09e03c149cd06c8679b25914842772423251c4608ded"),
        Self(appVersion: "26.1007.30912", appBuild: "20156", appFingerprint: "2053a78d225a1492d0cb6896cfd83254af06c3277547e83d4d23fef88f00426e", cliVersion: "0.162.0-alpha.17.2", cliBuild: "1", cliFingerprint: "0d5ac7aae20c4eda6242428d5e218c55ba96d8763fda2a271088ff37104b9d28", resourcesSHA256: "75e397e2280dde93b70a85aa926f4282c728eacc84dfeb15ba7fb6ddd84628af"),
        Self(appVersion: "26.1007.21159", appBuild: "20052", appFingerprint: "78ea6475fc65222a54d627d637d25e372c755011b8997eb269de7a6c2f2fe544", cliVersion: "0.162.0-alpha.17.2", cliBuild: "1", cliFingerprint: "0d5ac7aae20c4eda6242428d5e218c55ba96d8763fda2a271088ff37104b9d28", resourcesSHA256: "97b8e5fddfced82d782c5f3f3e7c5aba7940b8cb1068dd214ffa3d71687d9fdb"),
        Self(appVersion: "26.1002.52244", appBuild: "13536", appFingerprint: "563768bd5c2525125858f888ffdddf5d02025e455256e67405c995c95b249c76", cliVersion: "0.162.0-alpha.2", cliBuild: "1", cliFingerprint: "cb4e4994627e770800a940b42969c77855a3fc09a6e60b02aa6319f670d6b6ab", resourcesSHA256: "40efd7acdf03a24817fcd7f35684fc2173b154df06774243cb4ab227e36fa915"),
        Self(appVersion: "26.930.61225", appBuild: "13232", appFingerprint: "68e7fa91d6feb7ed8ac86c55fdaf043ef137557ccca9a104cf1ff9fa7ef6af25", cliVersion: "0.160.1", cliBuild: "1", cliFingerprint: "cc0a05e34876414280a79726153d0fe8d55c93f704ef6c292ec409bfe36d5b06", resourcesSHA256: "88b8cce6f627771bf341f5a6bb464ad220749b0d442d44f618d7741c2de7318b"),
    ]
    static let updateReviewID: String? = "work-update-a412c5a166b84619b0e2f8b85dd98827"
    // END update-work managed pins
    // A reviewed version edge always starts at the newest historical target.
    static var updateEdgeSource: Self? { updateReviewID == nil ? nil : history.first }
}
struct AppInitialTrialReceipt: Codable, Equatable {
    enum Source: String, Codable { case newLaunchCompletion }
    let plan: AppInitialTrialPlan
    let instanceToken: UUID
    let pid: Int32
    let launchedAt: Date
    let source: Source
    func matches(_ plan: AppInitialTrialPlan, now: Date) -> Bool {
        self.plan == plan && pid > 0 && launchedAt >= plan.requestedAt && launchedAt <= now
    }
}
enum AppTrialManualAccount: String, Codable { case confirmed, mismatch, loginRequired }
enum AppInitialTrialState: String, Codable { case submitted, ownedUIObserved, accountReported, mainAppExitedAfterQuitIntent }
struct AppInitialTrialTerminationReceipt: Codable, Equatable {
    let instance: AppInitialTrialReceipt
    let observedAt: Date
    // Exit after a user Quit intent, not proof of exit cause or helper cleanup.
    let mainAppExitObservedAfterQuitIntent: Bool
}
struct AppInitialTrialSession: Codable, Equatable {
    let receipt: AppInitialTrialReceipt
    private(set) var state: AppInitialTrialState = .submitted
    private(set) var manualAccount: AppTrialManualAccount?
    private(set) var terminationReceipt: AppInitialTrialTerminationReceipt?
    // No API converts this session into authentication or general execution approval.
    var loginAuthorized: Bool { false }
    var normalUseAuthorized: Bool { false }
    mutating func observeOwnedUI(_ observed: AppInitialTrialReceipt, now: Date) throws {
        guard state == .submitted, observed == receipt, receipt.matches(receipt.plan, now: now) else { throw Failure.processUnknown }
        state = .ownedUIObserved
    }
    mutating func reportAccount(_ report: AppTrialManualAccount, for observed: AppInitialTrialReceipt) throws {
        guard state == .ownedUIObserved, observed == receipt else { throw Failure.processUnknown }
        manualAccount = report
        state = .accountReported
    }
    mutating func recordObservedMainAppExit(_ termination: AppInitialTrialTerminationReceipt, now: Date) throws {
        guard state != .mainAppExitedAfterQuitIntent, termination.instance == receipt,
              termination.mainAppExitObservedAfterQuitIntent, termination.observedAt >= receipt.launchedAt,
              termination.observedAt <= now else { throw Failure.processUnknown }
        terminationReceipt = termination
        state = .mainAppExitedAfterQuitIntent
    }
    func validRecord(now: Date) -> Bool {
        guard receipt.matches(receipt.plan, now: now) else { return false }
        if state == .mainAppExitedAfterQuitIntent {
            guard let terminationReceipt else { return false }
            return terminationReceipt.instance == receipt && terminationReceipt.mainAppExitObservedAfterQuitIntent
                && terminationReceipt.observedAt >= receipt.launchedAt && terminationReceipt.observedAt <= now
        }
        guard terminationReceipt == nil else { return false }
        return (state == .accountReported) == (manualAccount != nil)
    }
}
// Mirrors only the properties of the NSWorkspace completion's NSRunningApplication.
// No process enumeration, activation, launch, or termination operation is exposed here.
protocol AppTrialApplicationObject: AnyObject {
    var trialBundlePath: String? { get }
    var trialExecutablePath: String? { get }
    var trialLaunchDate: Date? { get }
    var trialPID: Int32 { get }
    var trialIsTerminated: Bool { get }
    func isSameApplication(as other: Self) -> Bool
}

// Passive bridge for an object already returned by a future, separately authorized
// NSWorkspace launch completion. No workspace lookup or launch occurs here.
// The owner must keep the main run loop active so AppKit's volatile properties refresh.
extension NSRunningApplication: AppTrialApplicationObject {
    var trialBundlePath: String? { Thread.isMainThread ? bundleURL?.path : nil }
    var trialExecutablePath: String? { Thread.isMainThread ? executableURL?.path : nil }
    var trialLaunchDate: Date? { Thread.isMainThread ? launchDate : nil }
    var trialPID: Int32 { Thread.isMainThread ? processIdentifier : -1 }
    var trialIsTerminated: Bool { Thread.isMainThread && isTerminated }
    func isSameApplication(as other: NSRunningApplication) -> Bool {
        Thread.isMainThread && isEqual(other)
    }
}

final class AppInitialTrialObjectAdapter<Application: AppTrialApplicationObject> {
    let receipt: AppInitialTrialReceipt
    private let application: Application // Retain the completion object through observed exit.
    private var uiConfirmed = false
    private var userQuitAt: Date?
    // 검증된 완료 객체를 관측 수명 동안 유지한다. 이 getter는 앱 제어를 수행하지 않는다.
    var currentApplicationForObservation: Application { application }

    // Observation of a fake completion only; cannot authorize or submit a real launch.
    convenience init(syntheticCompletion application: Application, plan: AppInitialTrialPlan, now: Date) throws {
        guard plan.domain == .synthetic else { throw Failure.capabilityUnknown }
        try self.init(completion: application, plan: plan, now: now)
    }

    private init(completion application: Application, plan: AppInitialTrialPlan, now: Date) throws {
        guard application.trialBundlePath == plan.bundlePath,
              application.trialExecutablePath == plan.executablePath,
              let launchedAt = application.trialLaunchDate,
              !application.trialIsTerminated else { throw Failure.processUnknown }
        let receipt = AppInitialTrialReceipt(plan: plan, instanceToken: UUID(), pid: application.trialPID,
            launchedAt: launchedAt, source: .newLaunchCompletion)
        guard receipt.matches(plan, now: now) else { throw Failure.processUnknown }
        self.application = application
        self.receipt = receipt
    }

    // Passive binding only. The sole production launch call lives behind real preflight
    // and durable reservation in ProductionInitialTrial. No receipt import is exposed.
    static func productionCompletion(_ application: NSRunningApplication, plan: AppInitialTrialPlan,
                                     submittedAt: Date, now: Date) throws -> AppInitialTrialObjectAdapter<NSRunningApplication>
        where Application == NSRunningApplication {
        guard Thread.isMainThread, plan.domain == .production,
              plan.isPinnedProductionPlan,
              let launchedAt = application.launchDate, launchedAt >= submittedAt,
              submittedAt >= plan.requestedAt, submittedAt <= now else { throw Failure.identityMismatch }
        return try AppInitialTrialObjectAdapter<NSRunningApplication>(completion: application, plan: plan, now: now)
    }

    // A future caller supplies NSWorkspace's frontmost object, plus the user's UI confirmation.
    func observeOwnedUI(frontmost: Application?, userConfirmed: Bool, now: Date) throws -> AppInitialTrialReceipt {
        guard userConfirmed, userQuitAt == nil else { throw Failure.processUnknown }
        try requireOwnedFrontmost(frontmost, now: now)
        uiConfirmed = true
        return receipt
    }

    // Records the user's decision to use Quit on the identified frontmost app.
    // It sends no Quit event. A subsequent exit is observed separately.
    func recordUserQuitIntent(frontmost: Application?, now: Date) throws {
        guard uiConfirmed, userQuitAt == nil else { throw Failure.processUnknown }
        try requireOwnedFrontmost(frontmost, now: now)
        userQuitAt = now
    }

    // nil means still waiting; a timeout is unknown and does not clear a durable reservation.
    // This confirms main-app exit after user Quit, not exit cause or absence of helpers.
    func observeTermination(now: Date) throws -> AppInitialTrialTerminationReceipt? {
        guard let userQuitAt, now >= userQuitAt,
              now.timeIntervalSince(userQuitAt) <= 30 else { throw Failure.processUnknown }
        guard application.trialIsTerminated else { return nil }
        // Metadata can disappear after exit; retain the completion's validated receipt.
        return AppInitialTrialTerminationReceipt(instance: receipt, observedAt: now, mainAppExitObservedAfterQuitIntent: true)
    }

    private func requireOwnedFrontmost(_ frontmost: Application?, now: Date) throws {
        guard let frontmost, application.isSameApplication(as: frontmost),
              !application.trialIsTerminated, receipt.matches(receipt.plan, now: now),
              application.trialBundlePath == receipt.plan.bundlePath,
              application.trialExecutablePath == receipt.plan.executablePath,
              application.trialLaunchDate == receipt.launchedAt else { throw Failure.processUnknown }
    }
    func matchesFrontmost(_ application: Application?, now: Date) -> Bool {
        (try? requireOwnedFrontmost(application, now: now)) != nil
    }
}
