import AppKit
import PadEngine
import PadKit
import PadMac
import PadUI

let arguments = CommandLine.arguments

// Drawing the pictures needs no app, no trackpad and no window on the screen.
if let i = arguments.firstIndex(of: "--pictures"), arguments.count > i + 1 {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    if arguments.contains("--icon") { do { try Pictures.icon(into: URL(fileURLWithPath: arguments[i + 1])); exit(0) } catch { print(error); exit(1) } }
    if arguments.contains("--film") { do { try Film.draw(into: URL(fileURLWithPath: arguments[i + 1])); exit(0) } catch { print(error); exit(1) } }
    do { try Pictures.all(into: URL(fileURLWithPath: arguments[i + 1])); exit(0) } catch { print(error); exit(1) }
}
if arguments.contains("--self-test") { exit(SelfTest.run()) }
if arguments.contains("--idle-cost") { exit(SelfTest.idleCost()) }
if arguments.contains("--freeze") { SelfTest.freeze(hang: true) }
if arguments.contains("--panel-open") { SelfTest.panelOpen() }
if arguments.contains("--shield") { SelfTest.freeze(hang: false) }
if arguments.contains("--facts") { exit(SelfTest.facts()) }

let app = NSApplication.shared
let main = AppMain(rehearsal: AppMain.mustRehearse || arguments.contains("--rehearsal"))
app.delegate = main
app.setActivationPolicy(.accessory)
app.run()
