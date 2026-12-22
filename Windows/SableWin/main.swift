import CSableWin
import Foundation

// The window's callbacks are plain C functions, so what they act on lives here. Everything runs on the main thread.
nonisolated(unsafe) let app = App()

let arguments = CommandLine.arguments
let testing = arguments.count > 2 && arguments[1] == "--self-test"

var callbacks = SableCallbacks(
    changed: { app.changed() },
    newline: { app.editor.newline() ? 1 : 0 },
    emphasize: { app.editor.wrap($0 != 0 ? "**" : "*") },
    open: { app.chooseAndOpen() },
    save: { app.save(as: $0 != 0) },
    may_close: { app.mayDiscard() ? 1 : 0 }
)
let started = withUTF16("Georgia") { body, _ in
    withUTF16("Consolas") { mono, _ in
        var look = SableLook(paper: Editor.paper, dark: Editor.theme.dark ? 1 : 0, body_font: body, mono_font: mono)
        return sable_start(&callbacks, &look, 1)
    }
}
guard started != 0 else { exit(2) }

if testing {
    exit(SelfTest(app: app, reportPath: arguments[2]).run() ? 0 : 1)
}
app.showSample()
if arguments.count > 1, let message = app.open(path: arguments[1]) { withUTF16(message) { text, _ in sable_alert(text) } }
exit(sable_loop())
