import AppKit
import Foundation

if CommandLine.arguments.contains("--run-tests") {
    let report = NeedleTestRunner.runAll()
    print(report.formattedConsoleSummary())
    exit(report.failedCount == 0 ? 0 : 1)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
