import CSableWin
import Foundation

// The window's callbacks are plain C functions, so what they act on lives here. Everything runs on the main thread.
nonisolated(unsafe) let app = App()

let arguments = CommandLine.arguments
let testing = arguments.count > 2 && arguments[1] == "--self-test"
// The checks' picture of the window: the usual look, with something on the page.
let showingSample = arguments.count > 1 && arguments[1] == "--sample"

if !testing && !showingSample { Settings.path = Settings.usualPath }
app.settings = Settings.load()
if testing || showingSample { sable_always_animate() }

var callbacks = SableCallbacks(
    changed: { app.changed() },
    newline: { app.editor.newline() ? 1 : 0 },
    moved: { app.editor.cursorMoved() },
    command: { Commands.run($0, in: app) },
    find: { app.find($0) },
    escape: { app.escape() },
    link: { app.link(at: Int($0), open: $1 != 0) ? 1 : 0 },
    activated: { app.cameToFront() },
    may_close: { app.close() ? 1 : 0 },
    edited: { if app.canWrite { app.editor.edited() } },
    step: { redo in if app.canWrite { app.editor.step(redo: redo != 0) } },
    laid_out: { app.editor.fade() }
)
Commands.build()
Commands.showRecent(app.settings.recent)
let started = app.withLook { look in
    var look = look
    guard let place = app.settings.window else { return sable_start(&callbacks, &look, nil) }
    return place.withUnsafeBufferPointer { sable_start(&callbacks, &look, $0.baseAddress) }
}
guard started != 0 else { exit(2) }
app.applyLook()
sable_set_zoom(Int32(app.settings.zoom))

if testing { exit(SelfTest(app: app, reportPath: arguments[2]).run() ? 0 : 1) }
if showingSample { app.showSample(as: arguments.dropFirst(2).first ?? "") } else {
    app.startEmpty()
    // Double-clicking a file in Explorer starts the app with the file's path.
    if arguments.count > 1 { app.openAndRemember(URL(fileURLWithPath: arguments[1]).path.replacingOccurrences(of: "/", with: "\\")) }
}
exit(sable_loop())
