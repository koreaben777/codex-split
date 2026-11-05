import AppKit
import Foundation
import Darwin

final class WorkEntryDelegate: NSObject, NSApplicationDelegate {
    private var finished = false
    private func finish(_ error: Bool) {
        guard !finished else { return }
        finished = true
        if error {
            let alert = NSAlert()
            alert.messageText = "업무 런처를 확인할 수 없습니다"
            alert.informativeText = "업데이트가 진행 중이거나 런처 실행 결과를 확인하지 못했습니다. 업무 창과 업데이트 상태를 확인한 뒤 다시 눌러 주세요."
            alert.addButton(withTitle: "확인")
            NSApplication.shared.activate(ignoringOtherApps: true)
            alert.runModal()
        }
        NSApplication.shared.terminate(nil)
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let entry = getpwuid(getuid()), let directory = entry.pointee.pw_dir else { finish(true); return }
        let home = URL(fileURLWithPath: String(cString: directory)).standardizedFileURL
        let target = home.appendingPathComponent("Applications/CodexSplit-work.app")
        do {
            try WorkEntry.open(bundle: target, identifier: "local.codexsplit.work") { [weak self] result in
                if case .success = result { self?.finish(false) } else { self?.finish(true) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in self?.finish(true) }
        } catch { finish(true) }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = WorkEntryDelegate()
app.delegate = delegate
withExtendedLifetime(delegate) { app.run() }
